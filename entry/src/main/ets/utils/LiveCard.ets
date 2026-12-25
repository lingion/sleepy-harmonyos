/**
 * LiveCard — 课前实况卡片(Android FluidCloudService 家族的鸿蒙移植)
 *
 * Android 真源(只读):
 *   widget/notification/FluidCloudService.kt        — 投放循环/停止/复用会话
 *   widget/notification/CourseLiveCardState.kt      — 进度/倒计时/detail 文案语义
 *   widget/notification/VendorLiveCardRenderer.kt   — 胶囊/主文案语义(鸿蒙取其通用分支)
 *   widget/notification/CourseNotificationScheduler.kt — reconcileActiveFluidCloud / ensureActiveFluidCloud
 *   widget/notification/FluidNotificationSession.kt — 15s 刷新节拍
 *
 * 平台差异(鸿蒙侧的现实约束, 全部如实降级, 不做假实现):
 *   1. reminderAgentManager 触发提醒时不执行代码(无 BroadcastReceiver 回调),
 *      所以 Android "课前闹钟那一秒拉起服务"的路径在鸿蒙上不存在;
 *      鸿蒙采用 Android 同款的"状态驱动兜底"(Android reconcileActiveFluidCloud 的移植):
 *      每次 app 启动/回前台, 只要 now 落在任一节课的 [notifyEpoch, classEpoch] 窗口内,
 *      就拉起实况卡片; 窗口结束(上课开始)自动停止。
 *      已知损失: 进程被杀且用户不打开 app 时, 实况卡片不会像 Android 前台服务那样自动出现。
 *   2. 实况窗(Live View Kit)是华为受限能力: 需要 AGC"实况窗服务权益"审批(约 5 个工作日),
 *      审批通过的 Profile 打包进 app 后 API 才真正可用, 否则 startLiveView 报
 *      1003500005 (The right of liveView is not enabled)。
 *      因此本文件实现双通道: isLiveViewEnabled() 可用 → 实况窗(SCHEDULE 场景, 进度胶囊);
 *      不可用/报错 → 降级为普通持续通知(notificationManager, isOngoing), 并在日志写明。
 *      到点撤除: 降级通知带 autoDeletedTime 由系统删除; 实况窗数据结构没有过期时间字段,
 *      撤除只靠进程内定时器。应用被挂起时实况窗的进度和文字停在旧值, 过了上课时刻仍残留,
 *      直到应用回前台对账(按挂起机制推断, 未做真机验证)。
 *   3. 通知权限: 鸿蒙发布通知前必须用户授权(requestEnableNotification),
 *      这里补上 Android POST_NOTIFICATIONS 对应的真实申请(见 ensureNotificationPermission)。
 *
 * 数据加载: 本文件自足(不依赖也不修改 widgets/CourseNotificationScheduler.ets):
 *   WidgetTableResolver.resolveCurrentTable() + SleepyDatabase + coursesForDate/courseStartTime,
 *   与提醒调度器读同一批表, 保证"实况卡片显示的课"与"提醒里写的课"同源。
 */

import notificationManager from '@ohos.notificationManager';
import { liveViewManager } from '@kit.LiveViewKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { CourseEntity, NodeTime, TimeTableEntity, parseNodes } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { WidgetTableResolver } from '../widgets/WidgetTableResolver';
import { resolveReminderTableScope } from '../widgets/ReminderTableScope';
import { coursesForDate, courseStartTime } from '../widgets/ReminderPreview';
import { CourseReminderWindow } from '../widgets/CourseReminderWindow';
import { HolidayReminderPolicy } from '../widgets/HolidayReminderPolicy';
import {
  isReminderEnabled, isBeforeClassEnabled, isBeforeClassFluidEnabled,
  getBeforeClassMinutes, getBeforeClassFluidPrimary
} from '../utils/AppPrefs';
import { ensureYearLoaded } from './HolidayManager';

const TAG = 'LiveCard';

/** 实况窗 id / 降级通知 id — 对齐 Android NOTIFY_BEFORE_CLASS_BASE = 2000 槽位语义 */
const LIVE_CARD_ID = 2000;
/** 刷新节拍 15s — 对齐 Android FluidNotificationSession min(15_000, 剩余) */
const TICK_MS = 15000;
const MS_PER_MINUTE = 60000;
/** 测试投放窗口 2 分钟 — 对齐 Android FluidCloudService.TEST_WINDOW_MS */
const TEST_WINDOW_MS = 2 * MS_PER_MINUTE;
/** 测试课次示例时长 45 分钟 — 对齐 Android startFluidTestCast 的示例 endTime */
const TEST_SAMPLE_CLASS_MINUTES = 45;
/** 应用包名 — 与 ReminderWantAgent 保持一致 */
const BUNDLE_NAME = 'com.lingion.sleepy';
/** 实况窗场景 — SCHEDULE(课程提醒): 推送侧"创建实况窗允许的 event"白名单内的场景 */
const LIVE_VIEW_EVENT = 'SCHEDULE';
/** 文案兜底 — Android R.string.default_course_name / R.string.default_room 同名键, 经 Context 资源化读取 */
function defaultCourseName(context: common.Context): string {
  return context.resourceManager.getStringByNameSync('default_course_name');
}
function defaultRoom(context: common.Context): string {
  return context.resourceManager.getStringByNameSync('default_room');
}

/**
 * 单张课程实况卡片的状态 — CourseLiveCardState.kt 的 ArkTS 移植。
 * 展示字段在构造时固化, 时间型字段每次 tick 现算(与 Android 一致)。
 */
export class CourseLiveCardState {
  courseId: number = 0;
  courseName: string = '';
  room: string = '';
  teacher: string = '';
  startTime: string = '';
  endTime: string = '';
  startNode: number = 0;
  /** 课前提醒窗口起点(毫秒) — 对齐 Android notifyEpoch */
  notifyEpoch: number = 0;
  /** 上课时刻(毫秒) — 对齐 Android classEpoch */
  classEpoch: number = 0;
  /** 课次日期 "yyyy-MM-dd", 参与会话身份 */
  dateKey: string = '';

  /** 进度百分比 — 对齐 Android progressPercent(notify, class, now) */
  get progress(): number {
    const now: number = Date.now();
    const total: number = Math.max(this.classEpoch - this.notifyEpoch, 1);
    const elapsed: number = Math.min(Math.max(now - this.notifyEpoch, 0), total);
    return Math.min(Math.max(Math.floor((elapsed * 100) / total), 0), 100);
  }

  /** 是否还在课前窗口内 — 对齐 Android isActive = now < classEpoch */
  get isActive(): boolean {
    return Date.now() < this.classEpoch;
  }

  /** 整分钟倒计时(向上取整, 至少 1) — 对齐 Android CourseLiveCardState.minutesLeft */
  get minutesLeft(): number {
    const left: number = Date.now() < this.classEpoch ? this.classEpoch - Date.now() : 0;
    return Math.max(Math.ceil(left / MS_PER_MINUTE), 1);
  }

  /** "HH:mm - HH:mm" 或 "HH:mm" — 对齐 Android timeRangeText */
  get timeRangeText(): string {
    if (this.endTime !== '' && this.endTime !== this.startTime) {
      return `${this.startTime} - ${this.endTime}`;
    }
    return this.startTime;
  }

  /** "startTime  ·  room  ·  teacher" — 对齐 Android detailText(空字段跳过) */
  get detailText(): string {
    const parts: string[] = [];
    if (this.startTime.trim() !== '') {
      parts.push(this.startTime.trim());
    }
    if (this.room.trim() !== '') {
      parts.push(this.room.trim());
    }
    if (this.teacher.trim() !== '') {
      parts.push(this.teacher.trim());
    }
    return parts.join('  ·  ');
  }

  /** "start - end · room · teacher" — 对齐 Android colorOsDetailText */
  get colorOsDetailText(): string {
    const parts: string[] = [];
    if (this.timeRangeText !== '') {
      parts.push(this.timeRangeText);
    }
    if (this.room.trim() !== '') {
      parts.push(this.room.trim());
    }
    if (this.teacher.trim() !== '') {
      parts.push(this.teacher.trim());
    }
    return parts.join(' · ');
  }

  /** 会话身份 — 对齐 Android FluidNotificationIdentity 的相等语义 */
  get identity(): string {
    return `${this.courseId}@${this.dateKey}@${this.classEpoch}`;
  }

  /** 胶囊/副行文案: 跟随"胶囊主显示内容"设置 — 对齐 Android VendorLiveCardRenderer primaryText */
  primaryText(): string {
    const mode: string = getBeforeClassFluidPrimaryFromContext();
    if (mode === 'name') {
      return this.courseName;
    }
    if (mode === 'time') {
      return this.startTime;
    }
    if (mode === 'countdown') {
      // 倒计时副文案 — Android fluid_coloros_capsule 同名键; Context 未就绪时退化为纯分钟数
      if (primaryContext === null) {
        return `${this.minutesLeft}`;
      }
      return primaryContext.resourceManager.getStringByNameSync('fluid_coloros_capsule', this.minutesLeft);
    }
    return this.room === '' ? this.courseName : this.room;
  }
}

/**
 * 胶囊主显示档位读取 — 经由 AppPrefs(需要 Context),
 * 用模块级中转避免把 Context 塞进状态对象。
 */
let primaryContext: common.Context | null = null;
function getBeforeClassFluidPrimaryFromContext(): string {
  if (primaryContext === null) {
    return 'room';
  }
  return getBeforeClassFluidPrimary(primaryContext);
}

/** 进程内投放状态 — 对齐 Android FluidCastState(casting / testCasting) */
let casting: boolean = false;
/** 测试投放进行中 — 对齐 Android FluidCastState.testCasting */
let testCasting: boolean = false;
/** 本进程是否已清过上一个进程留下的通知和实况窗 */
let orphanCleared: boolean = false;

/** 正在运行的会话数据 — 对齐 Android FluidCloudService 的成员字段 */
class LiveCardSession {
  timerId: number = -1;
  sequence: number = 0;
  identity: string = '';
  useLiveView: boolean = false;
  state: CourseLiveCardState = new CourseLiveCardState();
  clickAgent: WantAgent | null = null;
}

const session: LiveCardSession = new LiveCardSession();
/** 投放序号: 启动与回前台会同时对账, 晚到的异步结果靠它识别并作废 */
let startToken: number = 0;

/**
 * 投放中查询 — 对齐 Android FluidCastState.casting。
 * 供后续设置页对账用(鸿蒙端设置页归其他代理, 这里只暴露事实)。
 */
export function isLiveCardCasting(): boolean {
  return casting;
}

/** 测试投放是否进行中 — 对齐 Android FluidCastState.testCasting(供页面测试态自动复位) */
export function isTestCasting(): boolean {
  return testCasting && casting;
}

// ═══════════════ 测试投放与手动停止(#116 实况测试按钮分裂态) ═══════════════

/** "HH:mm" */
function formatHHmm(epochMs: number): string {
  const d = new Date(epochMs);
  const h: string = String(d.getHours()).padStart(2, '0');
  const m: string = String(d.getMinutes()).padStart(2, '0');
  return `${h}:${m}`;
}

/**
 * 发起测试投放 — 对齐 Android startFluidTestCast:
 *   样例课程态(courseId = -1, 模拟课程/模拟教室, 开始节次 1),
 *   notifyEpoch = now, classEpoch = now + 2 分钟(TEST_WINDOW_MS),
 *   startTime = classEpoch 的 "HH:mm", endTime = 45 分钟后的 "HH:mm"。
 * 投放机制复用正式通道(startCard → 实况窗/降级通知), 2 分钟后随 isActive
 * 失效自动停止 — 对齐 Android 同款"到点自停"。
 *
 * 权限前置不在本函数内(对齐 Android: 权限闸门在设置页点击路径上), 调用方负责。
 *
 * @returns 是否真正投放成功
 */
export async function startTestCast(context: common.UIAbilityContext): Promise<boolean> {
  primaryContext = context;
  const now: number = Date.now();
  const classEpoch: number = now + TEST_WINDOW_MS;
  let name: string = '';
  let room: string = '';
  try {
    name = context.resourceManager.getStringByNameSync('reminder_fluid_test_course');
    room = context.resourceManager.getStringByNameSync('reminder_fluid_test_room');
  } catch (e) {
    console.warn(`${TAG}: test cast strings missing`, e);
  }
  if (name.trim() === '') {
    name = defaultCourseName(context);
  }
  const state = new CourseLiveCardState();
  state.courseId = -1;
  state.courseName = name;
  state.room = room;
  state.teacher = '';
  state.startTime = formatHHmm(classEpoch);
  state.endTime = formatHHmm(classEpoch + TEST_SAMPLE_CLASS_MINUTES * MS_PER_MINUTE);
  state.startNode = 1;
  state.notifyEpoch = now;
  state.classEpoch = classEpoch;
  state.dateKey = CourseReminderWindow.formatDate(new Date(now));
  await startCard(context, state, true);
  return casting;
}

/** 手动结束投放 — 对齐 Android 设置页 stop action → requestStop(reconciliation = false) */
export function stopLiveCard(): void {
  requestStop(false);
}

/**
 * 停止入口 — 对齐 Android FluidCloudService.requestStop:
 * 对账路径(EXTRA_RECONCILE)不杀进行中的测试投放; 测试已过期则一并清标志。
 */
function requestStop(reconciliation: boolean): void {
  if (reconciliation && testCasting) {
    if (session.state.isActive) {
      return;
    }
    testCasting = false;
  }
  stopCard();
}

// ═══════════════ 通知权限申请(硬缺口修补) ═══════════════

/** 防抖: 同一进程内只发一个权限申请对话框 */
let permissionRequestInFlight: boolean = false;

/**
 * 真实申请通知权限 — 补 Android POST_NOTIFICATIONS 首次开启提醒时的申请时机。
 *
 * SDK 签名(已对照本机 DevEco SDK d.ts 核实):
 *   requestEnableNotification(context: UIAbilityContext): Promise<void>  @since 10
 *   (无 context 的 since 9 变体已标 @useinstead 弃用, 不用)
 * 行为: isNotificationEnabled 为假才弹窗; 用户拒绝 → BusinessError 1600004,
 * 永久拒绝后不再弹窗。失败不抛出(对齐 Android: 权限拒绝静默跳过, 不崩)。
 *
 * 时机: 仅当提醒总开关已开(isReminderEnabled)时才在启动/回前台时申请 —
 *       对齐 Android"首次开启提醒时"的申请窗口; 未开提醒时不打扰。
 *
 * @returns 申请后通知是否处于启用状态
 */
export async function ensureNotificationPermission(context: common.UIAbilityContext): Promise<boolean> {
  // 未开提醒时跳过 — 对齐 Android 首次开启提醒的申请时机, 避免冷启动打扰
  if (!isReminderEnabled(context)) {
    return false;
  }
  return requestNotificationPermissionOnce(context);
}

/**
 * 单次通知权限申请 — 不带提醒总开关前置。
 * 对齐 Android startFluidTestCast 的申请路径: 实况测试按钮点击时直接申请,
 * 不受"提醒总开关是否已开"约束(测试投放是用户显式动作)。
 */
export async function requestNotificationPermissionOnce(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const enabled: boolean = await notificationManager.isNotificationEnabled();
    if (enabled) {
      return true;
    }
  } catch (e) {
    const err = e as BusinessError;
    console.warn(`${TAG}: isNotificationEnabled failed code=${err.code}`);
  }
  if (permissionRequestInFlight) {
    return false;
  }
  permissionRequestInFlight = true;
  try {
    await notificationManager.requestEnableNotification(context);
    console.info(`${TAG}: notification permission granted by user`);
    return true;
  } catch (e) {
    const err = e as BusinessError;
    // 1600004 = Notification disabled(用户拒绝); 1600013 = 对话框已在显示
    console.warn(`${TAG}: requestEnableNotification denied code=${err.code} msg=${err.message}`);
    return false;
  } finally {
    permissionRequestInFlight = false;
  }
}

/** 投放闸门判定结果 — 对齐 Android ReminderScreen.checkFluidCastGate 的返回口径 */
export enum FluidCastGate {
  OK = 0,
  /** 通知权限未授予 */
  NOTIFICATION = 1,
  /** 设备实况/浮窗能力不可用(厂商层) */
  VENDOR = 2
}

/**
 * 投放前闸门 — 对齐 Android ReminderScreen.checkFluidCastGate:
 *   1. 通知权限未授予 → NOTIFICATION(对应 Android POST_NOTIFICATIONS 闸)
 *   2. 实况能力不可用(isLiveViewEnabled=false 或 API 抛错) → VENDOR
 *      (对应 Android 厂商浮窗能力闸; Android 的 promoted app 认证闸在鸿蒙
 *       无对应实现, 归并进实况能力检查, 平台差异记档)
 * 闸门是"建议性"的: 页面仍提供"仍要投放"的用户覆盖(与 Android 一致)。
 */
export async function checkFluidCastGate(context: common.UIAbilityContext): Promise<FluidCastGate> {
  try {
    const enabled: boolean = await notificationManager.isNotificationEnabled();
    if (!enabled) {
      return FluidCastGate.NOTIFICATION;
    }
  } catch (e) {
    // 查询失败不拦用户 — 与 Android"权限态拿不到时放行"同口径
    console.warn(`${TAG}: gate isNotificationEnabled failed code=${(e as BusinessError).code}`);
  }
  try {
    const liveViewOk: boolean = await liveViewManager.isLiveViewEnabled();
    if (!liveViewOk) {
      return FluidCastGate.VENDOR;
    }
  } catch (e) {
    // API 异常(权益未开通/设备不支持)归入厂商能力闸
    console.warn(`${TAG}: gate isLiveViewEnabled failed code=${(e as BusinessError).code}`);
    return FluidCastGate.VENDOR;
  }
  return FluidCastGate.OK;
}

// ═══════════════ 对账引擎(Android reconcileActiveFluidCloud 移植) ═══════════════

/**
 * 状态驱动兜底: now 落在任一节课 [notifyEpoch, classEpoch] 窗口内 → 拉起卡片;
 * 否则停止。调用时机 = app 启动/回前台(EntryAbility onCreate/onForeground),
 * 对齐 Android reconcileActiveFluidCloud 的调用点(启动/回前台/数据变更/周期兜底)。
 */
export async function reconcileLiveCard(context: common.Context): Promise<void> {
  primaryContext = context;
  // 测试投放进行中时整个对账不动作 — 对齐 Android ensureActiveFluidCloud:366
  // (if (FluidCastState.testCasting) return true): hit 路径 startCard 会把测试卡
  // 劫持成真实课程卡; miss 路径 requestStop(true) 本就不杀测试投放。
  if (isTestCasting()) {
    return;
  }
  // 进程重启后内存标志归零, 上一个进程发出的卡片只能按固定 id 撤
  if (!orphanCleared && !casting) {
    orphanCleared = true;
    await clearOrphanCard();
  }
  try {
    const hit: CourseLiveCardState | null = await findActiveCourseWindow(context);
    if (hit !== null) {
      await startCard(context, hit);
    } else {
      // 对账路径停投 — 对齐 Android EXTRA_RECONCILE: 进行中的测试投放保留
      requestStop(true);
    }
  } catch (e) {
    const err = e as BusinessError;
    console.error(`${TAG}: reconcileLiveCard failed code=${err.code} msg=${err.message}`);
  }
}

/** 课表数据写入后对账; 本进程还没对账过时不动作, 启动流程自会处理 */
export async function reconcileLiveCardAfterDataChange(): Promise<void> {
  if (primaryContext !== null) {
    await reconcileLiveCard(primaryContext);
  }
}

/**
 * 找当前时刻所在课前窗口的最早一节课 — ensureActiveFluidCloud 的移植。
 * 返回 null = 不在窗口内(或闸门关闭)。
 */
async function findActiveCourseWindow(context: common.Context): Promise<CourseLiveCardState | null> {
  // 闸门对齐 Android ensureActiveFluidCloud 前置三条:
  if (!isReminderEnabled(context) || !isBeforeClassEnabled(context) || !isBeforeClassFluidEnabled(context)) {
    return null;
  }
  const table: TimeTableEntity | null = await WidgetTableResolver.resolveCurrentTable();
  if (table === null) {
    return null;
  }
  const db: SleepyDatabase | null = SleepyDatabase.getInstance();
  if (db === null) {
    return null;
  }
  // 每表独立提醒闸门 — 对齐 Android ensureActiveFluidCloud:
  // getReminderTables().none { it.id == table.id && it.reminderEnabled } → 不投放。
  // 流体云单卡严格跟随当前表, 且当前表必须仍处于提醒范围内(ReminderTableScope)。
  const scopeTables: TimeTableEntity[] = await db.timeTableDao.getAll();
  const scope: Map<number, boolean> = resolveReminderTableScope(scopeTables, table.id);
  if (scope.get(table.id) !== true) {
    return null;
  }

  const today: Date = new Date();
  // 节假日年数据预热 — 同步判定前 await 取数(与调度器同一两级取数口径)
  try {
    await ensureYearLoaded(context, [today.getFullYear()]);
  } catch (e) {
    console.warn(`${TAG}: holiday warm-up failed`, e);
  }
  // 节假日闸门 — 与调度器同一口径(HolidayReminderPolicy.allowsReminder, 按表传 tableId)
  if (!HolidayReminderPolicy.allowsReminder(context, today, table.id)) {
    return null;
  }

  const allCourses: CourseEntity[] = await db.courseDao.getByTable(table.id);
  const nodes: NodeTime[] = parseNodes(table.timeJson);
  const visible: CourseEntity[] = coursesForDate(today, table, allCourses, nodes);

  const minutes: number = getBeforeClassMinutes(context);
  const nowMs: number = Date.now();

  let best: CourseLiveCardState | null = null;
  for (const course of visible) {
    const startStr: string = courseStartTime(course, nodes);
    if (startStr === '') {
      continue;
    }
    const parts: string[] = startStr.split(':');
    const h: number = Number(parts[0]);
    const m: number = Number(parts[1]);
    if (isNaN(h) || isNaN(m) || h < 0 || h > 23 || m < 0 || m > 59) {
      continue;
    }
    const classStart: number = new Date(
      today.getFullYear(), today.getMonth(), today.getDate(), h, m, 0, 0
    ).getTime();
    const notifyMs: number = classStart - minutes * MS_PER_MINUTE;
    if (nowMs < notifyMs || nowMs > classStart) {
      continue;
    }
    const state = new CourseLiveCardState();
    state.courseId = course.id;
    state.courseName = course.courseName.trim() === '' ? defaultCourseName(context) : course.courseName;
    // room 兜底对齐 Android ensureActiveFluidCloud: room.ifBlank { default_room }
    state.room = course.room.trim() === '' ? defaultRoom(context) : course.room;
    state.teacher = course.teacher;
    state.startTime = startStr;
    state.endTime = resolveEndTime(course, nodes);
    state.startNode = course.startNode;
    state.notifyEpoch = notifyMs;
    state.classEpoch = classStart;
    state.dateKey = CourseReminderWindow.formatDate(today);
    // 多课同窗取最早 classStart — 对齐 Android minByOrNull { classStart }
    if (best === null || state.classEpoch < best.classEpoch) {
      best = state;
    }
  }
  return best;
}

/** 结束时间: ownTime 优先, 否则按 (开始节次 + 连上节数 - 1) 查作息表 — 对齐调度器同款逻辑 */
function resolveEndTime(course: CourseEntity, nodes: NodeTime[]): string {
  if (course.ownTime && course.endTime.trim() !== '') {
    return course.endTime.trim();
  }
  const endNode: number = course.startNode + course.step - 1;
  let result: string = '';
  for (const n of nodes) {
    if (n.node === endNode) {
      result = n.end;
      break;
    }
  }
  return result;
}

// ═══════════════ 会话生命周期(FluidCloudService/FluidNotificationSession 移植) ═══════════════

/** 拉起卡片: 展示字段刷新(对齐 Android reuseSession 分支)或全新会话 */
async function startCard(context: common.Context, state: CourseLiveCardState, isTest: boolean = false): Promise<void> {
  if (!state.isActive) {
    stopCard();
    return;
  }
  // 会话复用 — 对齐 Android canReuseFluidSession: 同一课次且未结束 → 只刷新展示字段
  if (casting && session.identity === state.identity) {
    session.state = state;
    if (isTest) {
      testCasting = true;
    }
    return;
  }
  stopCard();
  testCasting = isTest;
  session.state = state;
  session.identity = state.identity;
  session.sequence = 0;
  const token: number = ++startToken;
  const clickAgent: WantAgent | null = await buildClickAgent();
  if (token !== startToken) {
    return;
  }
  session.clickAgent = clickAgent;
  const liveView: boolean = await tryStartLiveView(state);
  if (token !== startToken) {
    // 等待期间又有新的投放或停止: 本次作废, 已拉起的实况窗收掉
    if (liveView) {
      await stopLiveViewQuietly();
    }
    return;
  }
  session.useLiveView = liveView;

  casting = true;
  const shown: boolean = await publishTick();
  if (token !== startToken) {
    return;
  }
  if (!shown) {
    // 两条通道都没有发出去, 不能当作投放成功
    stopCard();
    return;
  }
  if (!session.useLiveView) {
    console.info(`${TAG}: live view unavailable on this device, degraded to ongoing notification`);
  }
  // 15s 节拍 — 对齐 FluidNotificationSession: min(15s, 剩余时间), 到点自停
  scheduleNextTick();
}

function scheduleNextTick(): void {
  if (!casting) {
    return;
  }
  const remaining: number = session.state.classEpoch - Date.now();
  if (remaining <= 0) {
    stopCard();
    return;
  }
  const delay: number = Math.min(TICK_MS, remaining);
  session.timerId = setTimeout((): void => {
    onTick();
  }, delay);
}

async function onTick(): Promise<void> {
  if (!casting) {
    return;
  }
  if (!session.state.isActive) {
    // 到点即停 — 对齐 Android: classEpoch <= now → stopCloudNotification
    stopCard();
    return;
  }
  await publishTick();
  scheduleNextTick();
}

/**
 * 发布一次当前状态: 实况窗走 updateLiveView(sequence 递增),
 * 降级通道走 notificationManager.publish(同 id 原地覆盖)。
 */
async function publishTick(): Promise<boolean> {
  session.sequence = session.sequence + 1;
  if (session.useLiveView) {
    return await updateLiveView();
  }
  return await publishOngoingNotification();
}

/** 停止投放 — 对齐 Android stopCloudNotification: 清计时器 + 撤通知/结束实况窗 */
function stopCard(): void {
  startToken++;
  if (session.timerId >= 0) {
    clearTimeout(session.timerId);
    session.timerId = -1;
  }
  const wasLiveView: boolean = session.useLiveView;
  const wasCasting: boolean = casting;
  casting = false;
  // 测试标志随投放终止一并清除(自然到点/手动停止/被正式投放替换)
  testCasting = false;
  session.identity = '';
  session.sequence = 0;
  session.useLiveView = false;
  if (!wasCasting) {
    return;
  }
  if (wasLiveView) {
    stopLiveViewQuietly();
  } else {
    notificationManager.cancel(LIVE_CARD_ID).catch((e: BusinessError): void => {
      console.warn(`${TAG}: cancel notification failed code=${e.code}`);
    });
  }
}

async function clearOrphanCard(): Promise<void> {
  try {
    await notificationManager.cancel(LIVE_CARD_ID);
  } catch (e) {
    console.warn(`${TAG}: cancel orphan notification code=${(e as BusinessError).code}`);
  }
  await stopLiveViewQuietly();
}

// ═══════════════ 通道一: 实况窗(liveViewManager) ═══════════════

/**
 * 尝试走实况窗通道。返回 false = 设备/权益不支持, 调用方降级普通通知。
 * 检查顺序对齐官方示例: isLiveViewEnabled() → startLiveView()。
 */
async function tryStartLiveView(state: CourseLiveCardState): Promise<boolean> {
  try {
    const enabled: boolean = await liveViewManager.isLiveViewEnabled();
    if (!enabled) {
      console.info(`${TAG}: isLiveViewEnabled=false, fall back to notification`);
      return false;
    }
    await liveViewManager.startLiveView(buildLiveView(state, 1));
    // sequence 从 1 起步(updateLiveView 要求递增), 后续 tick 从 2 开始
    session.sequence = 1;
    console.info(`${TAG}: live view started (SCHEDULE)`);
    return true;
  } catch (e) {
    const err = e as BusinessError;
    // 1003500005 = 实况窗权益未开通; 1003500006 = 已存在(理论到不了, stop 后再 start)
    console.warn(`${TAG}: startLiveView failed code=${err.code} msg=${err.message}, fall back to notification`);
    return false;
  }
}

/** 按 LiveView 结构(本机 SDK d.ts 核实)构建实况窗数据 */
function buildLiveView(state: CourseLiveCardState, seq: number): liveViewManager.LiveView {
  const richText: liveViewManager.RichText = {
    text: state.colorOsDetailText
  };
  const contentArray: Array<liveViewManager.RichText> = [richText];
  const progressLayout: liveViewManager.ProgressLayout = {
    layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_PROGRESS,
    progress: state.progress,
    lineType: liveViewManager.LineType.LINE_TYPE_NORMAL_SOLID_LINE
  };
  const primary: liveViewManager.PrimaryData = {
    title: state.courseName,
    content: contentArray,
    clickAction: session.clickAgent !== null ? session.clickAgent : undefined,
    layoutData: progressLayout
  };
  const capsule: liveViewManager.ProgressCapsule = {
    type: liveViewManager.CapsuleType.CAPSULE_TYPE_PROGRESS,
    status: 1,
    max: 100,
    progress: state.progress,
    // 胶囊副文本跟随"胶囊主显示内容"设置 — 对齐 Android shortCriticalText/胶囊主内容
    content: state.primaryText()
  };
  const data: liveViewManager.LiveViewData = {
    primary: primary,
    capsule: capsule
  };
  const view: liveViewManager.LiveView = {
    id: LIVE_CARD_ID,
    event: LIVE_VIEW_EVENT,
    sequence: seq,
    isMute: true,
    liveViewData: data
  };
  return view;
}

async function updateLiveView(): Promise<boolean> {
  try {
    await liveViewManager.updateLiveView(buildLiveView(session.state, session.sequence));
    return true;
  } catch (e) {
    const err = e as BusinessError;
    console.warn(`${TAG}: updateLiveView failed code=${err.code} msg=${err.message}`);
    // 实况窗半路失效(权益被收回等) → 本次会话降级普通通知, 不中断投放
    session.useLiveView = false;
    return await publishOngoingNotification();
  }
}

async function stopLiveViewQuietly(): Promise<void> {
  try {
    const stopTarget: liveViewManager.LiveView = {
      id: LIVE_CARD_ID,
      event: LIVE_VIEW_EVENT,
      liveViewData: {
        primary: {
          title: ''
        }
      }
    };
    await liveViewManager.stopLiveView(stopTarget);
    console.info(`${TAG}: live view stopped`);
  } catch (e) {
    const err = e as BusinessError;
    // 1003500009 = 实况窗不存在 — 正常竞态, 静默
    console.warn(`${TAG}: stopLiveView code=${err.code}`);
  }
}

// ═══════════════ 通道二: 降级持续通知(notificationManager) ═══════════════

/**
 * 普通持续通知 — Android 实况卡的如实降级形态:
 * isOngoing 常驻, 无进度条(平台通知不支持), 到上课时刻自动删除。
 * 只显示起止时间, 不显示倒计时: 应用挂起后无法刷新。
 */
async function publishOngoingNotification(): Promise<boolean> {
  const state: CourseLiveCardState = session.state;
  const basicContent: notificationManager.NotificationBasicContent = {
    title: state.courseName,
    text: state.colorOsDetailText
  };
  const content: notificationManager.NotificationContent = {
    notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
    normal: basicContent
  };
  const request: notificationManager.NotificationRequest = {
    id: LIVE_CARD_ID,
    content: content,
    notificationSlotType: notificationManager.SlotType.CONTENT_INFORMATION,
    isOngoing: true,
    deliveryTime: Date.now(),
    // 应用挂起后进程内计时器不再走, 到点撤除交给系统
    autoDeletedTime: state.classEpoch,
    wantAgent: session.clickAgent !== null ? session.clickAgent : undefined
  };
  try {
    await notificationManager.publish(request);
    return true;
  } catch (e) {
    const err = e as BusinessError;
    console.warn(`${TAG}: publish notification failed code=${err.code} msg=${err.message}`);
    return false;
  }
}

/** 点击卡片/通知打开 app — 对齐 Android PendingIntent(this, MainActivity) */
async function buildClickAgent(): Promise<WantAgent | null> {
  const info: wantAgent.WantAgentInfo = {
    wants: [{
      bundleName: BUNDLE_NAME,
      abilityName: 'EntryAbility'
    }],
    actionType: wantAgent.OperationType.START_ABILITY,
    requestCode: LIVE_CARD_ID,
    actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
  };
  try {
    const agent: WantAgent = await wantAgent.getWantAgent(info);
    return agent;
  } catch (e) {
    const err = e as BusinessError;
    console.warn(`${TAG}: buildClickAgent failed code=${err.code}`);
    return null;
  }
}

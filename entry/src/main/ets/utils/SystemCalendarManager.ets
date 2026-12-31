/**
 * SystemCalendarManager — 鸿蒙系统日历读写封装
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/data/calendar/SystemCalendarManager.kt (422L)
 *   app/src/main/java/com/lingion/sleepy/data/calendar/LocalCalendarFallback.kt
 *   app/src/main/java/com/lingion/sleepy/data/calendar/AndroidLocalCalendarStore.kt
 *
 * ── 平台差异(必须让调用方知晓) ──────────────────────────────
 *
 * 1. Android 走 ContentResolver(CalendarContract) 直接读写 Events/Reminders 两张表;
 *    鸿蒙走 `@kit.CalendarKit` 的 calendarManager:
 *      - CalendarManager.getAllCalendars()      → 日历列表
 *      - CalendarManager.getCalendar(account)   → 按账户取日历
 *      - CalendarManager.createCalendar()        → 新建本地日历
 *      - Calendar.addEvent / updateEvent / deleteEvent
 *      - Calendar.getEvents(filter)             → 按 id / 时间窗查事件
 *    所需权限: ohos.permission.READ_CALENDAR / WRITE_CALENDAR
 *    (SDK: /Users/lingion_k/Applications/DevEco-Studio.app/Contents/sdk/default/
 *     openharmony/ets/api/@ohos.calendarManager.d.ts, availableLevel=normal,
 *     grantMode=user_grant —— 第三方应用可用)
 *
 * 2. 【闹钟不可移植到日历】Android 的 Reminders.METHOD_ALARM 是"系统日历闹钟";
 *    鸿蒙 calendarManager 没有任何 alarm 方法(SDK 里 grep "alarm" 零命中),
 *    事件只能带 reminderTime(普通提醒, 单位分钟)。
 *    故"第 1 节闹钟"改由本仓库自己的 reminderAgentManager 排
 *    本地闹钟提醒, 见 CalendarAlarmScheduler.ets。
 *
 * 3. 【指纹】Android 用 CalendarContract 事件字段 + Reminders(method,minutes)
 *    拼串做 SHA-256。鸿蒙 Event 读回的字段集不同(事件归属于日历对象本身,
 *    没有 calendarId 字段; 提醒是 reminderTime[] 而不是 (method,minutes)),
 *    故指纹按"鸿蒙可读回的字段"重算。跨端指纹不通用 —— 这是刻意的,
 *    两端的记录各在各自的库里, 不会互相认领。
 *
 * 4. 【调课】与 Android 一致: 开关打开时按课表读用户的调休安排,
 *    放假日的课移到补课日。第一节闹钟直接取预览行, 不另行推算。
 *
 * 5. 【reminderTime 语义】鸿蒙 Event.reminderTime 是 number[], 单位分钟, 提前量。
 *    Android 是 (method, minutes) 二元组。故"普通提醒"在鸿蒙 = reminderTime=[minutes]。
 *
 * 本文件只做日历系统交互 + 事件规格计算, 不碰 UI。
 */

import { calendarManager } from '@kit.CalendarKit';
import { abilityAccessCtrl, common, PermissionRequestResult, Permissions } from '@kit.AbilityKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { systemDateTime } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { effectiveCourseTime } from './TimeTableUtils';
import { CalendarImportRecordEntity } from '../model/CalendarImportRecordData';
import { AppPrefs, getHolidayTransfers } from './AppPrefs';
import { HolidayTransferOps } from './HolidayTransferOps';
import { HolidayTransferEntry } from './WeekDisplayResolver';
import { calendarStableHash, FirstPeriodAlarmRow } from './CalendarAlarmScheduler';
import resourceManager from '@ohos.resourceManager';

const TAG: string = 'SystemCalendarManager';
/** 每日摘要专用日历的账户名; 该日历会整体对账, 不能存放导入的课程 */
export const SUMMARY_CALENDAR_ACCOUNT: string = 'SleepyDailySummary';

/** 事件描述里的 Sleepy 标记前缀 — 对齐 Android SLEEPY_MARKER_PREFIX */
export const SLEEPY_MARKER_PREFIX: string = 'Sleepy import key:';

/** 标记里的事件键: 课表 id:课程 id:日期 */
const MARKER_PATTERN: RegExp = new RegExp('Sleepy import key:(\\d+:\\d+:\\d{4}-\\d{2}-\\d{2})');

/** 导入范围 — 对齐 Android CalendarImportRange */
export enum CalendarImportRange {
  NEXT_WEEK = 0,
  NEXT_MONTH = 1,
  SEMESTER = 2
}

/** 导入范围的显示标签 — 对齐 Android strings.xml calendar_range_*同名键, 经 AppPrefs Context 资源化读取 */
export function calendarRangeLabel(range: CalendarImportRange): string {
  try {
    const rm: resourceManager.ResourceManager = AppPrefs.ctx().resourceManager;
    if (range === CalendarImportRange.NEXT_MONTH) return rm.getStringByNameSync('calendar_range_month');
    if (range === CalendarImportRange.SEMESTER) return rm.getStringByNameSync('calendar_range_semester');
    return rm.getStringByNameSync('calendar_range_week');
  } catch (e) {
    return '';
  }
}

/** 范围名 → 枚举 — 对齐 Android AppPrefs.setCalendarImportRange 的取值集合 */
export function calendarRangeFromName(name: string): CalendarImportRange {
  if (name === 'NEXT_MONTH') return CalendarImportRange.NEXT_MONTH;
  if (name === 'SEMESTER') return CalendarImportRange.SEMESTER;
  return CalendarImportRange.NEXT_WEEK;
}

/** 枚举 → 范围名 — 对齐 Android AppPrefs.getCalendarImportRange */
export function calendarRangeToName(range: CalendarImportRange): string {
  if (range === CalendarImportRange.NEXT_MONTH) return 'NEXT_MONTH';
  if (range === CalendarImportRange.SEMESTER) return 'SEMESTER';
  return 'NEXT_WEEK';
}

/** 一个可写日历 — 对齐 Android SystemCalendarInfo */
export class SystemCalendarInfo {
  /** 鸿蒙日历 id */
  id: number = -1;
  /** 显示名 */
  displayName: string = '';
  /** 账户名(鸿蒙取 CalendarAccount.name) */
  accountName: string = '';
  /** 账户类型(鸿蒙取 CalendarType) */
  accountType: string = '';

  constructor(id: number = -1, displayName: string = '', accountName: string = '', accountType: string = '') {
    this.id = id;
    this.displayName = displayName;
    this.accountName = accountName;
    this.accountType = accountType;
  }

  /** "显示名 · 账户名" — 对齐 Android 的拼接口径 */
  label(): string {
    return `${this.displayName} · ${this.accountName}`;
  }
}

/** 导入选项 — 对齐 Android CalendarImportOptions */
export class CalendarImportOptions {
  calendarId: number = -1;
  range: CalendarImportRange = CalendarImportRange.NEXT_WEEK;
  applyHolidayTransfers: boolean = false;
  /** null = 不加普通提醒 — 对齐 Android Int? */
  reminderMinutes: number | null = 15;
  firstPeriodAlarmEnabled: boolean = false;
  firstPeriodAlarmMinutes: number = 60;

  constructor(init?: CalendarImportOptionsInit) {
    if (init) {
      if (init.calendarId !== undefined) this.calendarId = init.calendarId;
      if (init.range !== undefined) this.range = init.range;
      if (init.applyHolidayTransfers !== undefined) this.applyHolidayTransfers = init.applyHolidayTransfers;
      if (init.reminderMinutes !== undefined) this.reminderMinutes = init.reminderMinutes;
      if (init.firstPeriodAlarmEnabled !== undefined) this.firstPeriodAlarmEnabled = init.firstPeriodAlarmEnabled;
      if (init.firstPeriodAlarmMinutes !== undefined) this.firstPeriodAlarmMinutes = init.firstPeriodAlarmMinutes;
    }
  }
}

/** CalendarImportOptions 的可选构造参数 */
export interface CalendarImportOptionsInit {
  calendarId?: number;
  range?: CalendarImportRange;
  applyHolidayTransfers?: boolean;
  reminderMinutes?: number | null;
  firstPeriodAlarmEnabled?: boolean;
  firstPeriodAlarmMinutes?: number;
}

/** 预览行 — 对齐 Android CalendarImportPreviewRow */
export class CalendarImportPreviewRow implements FirstPeriodAlarmRow {
  /** "yyyy-MM-dd" */
  date: string = '';
  start: string = '';
  end: string = '';
  courseName: string = '';
  teacher: string = '';
  room: string = '';
  week: number = 1;
  transferred: boolean = false;
  firstPeriodAlarm: boolean = false;

  constructor(init?: CalendarImportPreviewRowInit) {
    if (init) {
      if (init.date !== undefined) this.date = init.date;
      if (init.start !== undefined) this.start = init.start;
      if (init.end !== undefined) this.end = init.end;
      if (init.courseName !== undefined) this.courseName = init.courseName;
      if (init.teacher !== undefined) this.teacher = init.teacher;
      if (init.room !== undefined) this.room = init.room;
      if (init.week !== undefined) this.week = init.week;
      if (init.transferred !== undefined) this.transferred = init.transferred;
      if (init.firstPeriodAlarm !== undefined) this.firstPeriodAlarm = init.firstPeriodAlarm;
    }
  }
}

/** CalendarImportPreviewRow 的可选构造参数 */
export interface CalendarImportPreviewRowInit {
  date?: string;
  start?: string;
  end?: string;
  courseName?: string;
  teacher?: string;
  room?: string;
  week?: number;
  transferred?: boolean;
  firstPeriodAlarm?: boolean;
}

/** 预览 — 对齐 Android CalendarImportPreview */
export class CalendarImportPreview {
  rows: CalendarImportPreviewRow[] = [];
  skippedInvalidTime: number = 0;
  /** "yyyy-MM-dd" 起始日 */
  startDate: string = '';
  /** "yyyy-MM-dd" 结束日(不含) */
  endDateExclusive: string = '';

  constructor(init?: CalendarImportPreviewInit) {
    if (init) {
      if (init.rows !== undefined) this.rows = init.rows;
      if (init.skippedInvalidTime !== undefined) this.skippedInvalidTime = init.skippedInvalidTime;
      if (init.startDate !== undefined) this.startDate = init.startDate;
      if (init.endDateExclusive !== undefined) this.endDateExclusive = init.endDateExclusive;
    }
  }
}

/** CalendarImportPreview 的可选构造参数 */
export interface CalendarImportPreviewInit {
  rows?: CalendarImportPreviewRow[];
  skippedInvalidTime?: number;
  startDate?: string;
  endDateExclusive?: string;
}

/** 导入结果 — 对齐 Android CalendarImportResult */
export class CalendarImportResult {
  inserted: number = 0;
  updated: number = 0;
  unchanged: number = 0;
  skippedEdited: number = 0;
  skippedInvalidTime: number = 0;
  alarmFallback: number = 0;
  errors: number = 0;
  /** 课程已删除或改期而清掉的旧日程 */
  deleted: number = 0;

  constructor(init?: CalendarImportResultInit) {
    if (init) {
      if (init.inserted !== undefined) this.inserted = init.inserted;
      if (init.updated !== undefined) this.updated = init.updated;
      if (init.unchanged !== undefined) this.unchanged = init.unchanged;
      if (init.skippedEdited !== undefined) this.skippedEdited = init.skippedEdited;
      if (init.skippedInvalidTime !== undefined) this.skippedInvalidTime = init.skippedInvalidTime;
      if (init.alarmFallback !== undefined) this.alarmFallback = init.alarmFallback;
      if (init.errors !== undefined) this.errors = init.errors;
    }
  }
}

/** CalendarImportResult 的可选构造参数 */
export interface CalendarImportResultInit {
  inserted?: number;
  updated?: number;
  unchanged?: number;
  skippedEdited?: number;
  skippedInvalidTime?: number;
  alarmFallback?: number;
  errors?: number;
}

/** 删除结果 — 对齐 Android CalendarDeleteResult */
export class CalendarDeleteResult {
  deleted: number = 0;
  skippedEdited: number = 0;
  missing: number = 0;
  /** 读取或删除时系统报错的条数, 这些记录会保留以便重试 */
  errors: number = 0;

  constructor(init?: CalendarDeleteResultInit) {
    if (init) {
      if (init.deleted !== undefined) this.deleted = init.deleted;
      if (init.skippedEdited !== undefined) this.skippedEdited = init.skippedEdited;
      if (init.missing !== undefined) this.missing = init.missing;
      if (init.errors !== undefined) this.errors = init.errors;
    }
  }
}

/** CalendarDeleteResult 的可选构造参数 */
export interface CalendarDeleteResultInit {
  deleted?: number;
  skippedEdited?: number;
  missing?: number;
  errors?: number;
}

// ─── 内部: 待写入的事件规格 ─────────────────────────────────

/** 待写入的事件规格 — 对齐 Android 私有 data class EventSpec */
class EventSpec {
  course: CourseEntity = new CourseEntity();
  /** "yyyy-MM-dd" */
  date: string = '';
  week: number = 1;
  /** "HH:mm" */
  start: string = '';
  /** "HH:mm" */
  end: string = '';
  title: string = '';
  location: string = '';
  description: string = '';
  /** 事件唯一键(不含标记前缀) */
  key: string = '';
  reminderMinutes: number | null = null;
  wantsAlarm: boolean = false;
  /** 当天该键对应的开始时间(毫秒), 排序用 */
  startEpochMs: number = 0;
  endEpochMs: number = 0;
}

/** 读回的事件快照 — 用于指纹比对 */
class ExistingEvent {
  id: number = -1;
  title: string = '';
  location: string = '';
  description: string = '';
  startMillis: number = 0;
  endMillis: number = 0;
  timeZone: string = '';
  /** 提醒提前量(分钟)列表 — 鸿蒙 Event.reminderTime */
  reminderTimes: number[] = [];
}

/** 日期范围 */
class DateRange {
  from: Date = new Date();
  until: Date = new Date();
}

/** 规格集合 */
class SpecBundle {
  specs: EventSpec[] = [];
  invalid: number = 0;
  /** 时间无效而没有生成规格的 courseId:date — 课程还在, 旧日程不能当过期清掉 */
  invalidKeys: Set<string> = new Set<string>();
}

// ─── 内部: 工具 ─────────────────────────────────────────────

const MS_PER_DAY: number = 24 * 60 * 60 * 1000;

/** "HH:mm" 合法性正则 — 与 TimeTableUtils.effectiveCourseTime 同一口径 */
const HHMM_PATTERN: RegExp = new RegExp('^(?:[01]\\d|2[0-3]):[0-5]\\d$');

/** 解析 "yyyy-MM-dd" → Date(本地零点)。失败返回 null。 */
function parseDate(text: string): Date | null {
  const parts: string[] = text.split('-');
  if (parts.length < 3) return null;
  const y: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  const d: number = Number(parts[2]);
  if (isNaN(y) || isNaN(m) || isNaN(d)) return null;
  return new Date(y, m - 1, d);
}

/** Date → "yyyy-MM-dd" */
export function formatCalendarDate(date: Date): string {
  const y: number = date.getFullYear();
  const m: string = String(date.getMonth() + 1).padStart(2, '0');
  const d: string = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** 归一到所在周的周一 — 对齐 Android DateUtils.mondayOf */
function mondayOf(date: Date): Date {
  const d: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const dow: number = d.getDay() === 0 ? 7 : d.getDay();
  d.setDate(d.getDate() - (dow - 1));
  return d;
}

/** 学期周次(1-based) — 对齐 Android DateUtils.currentWeek */
function currentWeek(startDate: string, date: Date): number {
  const start: Date | null = parseDate(startDate);
  if (start === null) return 1;
  const s: Date = mondayOf(start);
  const target: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const days: number = Math.round((target.getTime() - s.getTime()) / MS_PER_DAY);
  return Math.max(1, Math.floor(days / 7) + 1);
}

/** 学期状态 — 对齐 Android DateUtils.SemesterStatus */
export enum CalendarSemesterStatus {
  BEFORE_START = 0,
  IN_RANGE = 1,
  AFTER_END = 2
}

/** 学期状态判定 — 对齐 Android DateUtils.semesterStatus */
function semesterStatus(startDate: string, maxWeek: number, date: Date): CalendarSemesterStatus {
  const start: Date | null = parseDate(startDate);
  if (start === null) return CalendarSemesterStatus.IN_RANGE;
  const s: Date = mondayOf(start);
  const target: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  if (target.getTime() < s.getTime()) return CalendarSemesterStatus.BEFORE_START;
  const days: number = Math.round((target.getTime() - s.getTime()) / MS_PER_DAY);
  if (Math.floor(days / 7) + 1 > maxWeek) return CalendarSemesterStatus.AFTER_END;
  return CalendarSemesterStatus.IN_RANGE;
}

/** "HH:mm" → 当天分钟偏移。非法返回 null。 */
function timeToMinutes(text: string): number | null {
  const trimmed: string = text.trim();
  if (!HHMM_PATTERN.test(trimmed)) return null;
  const pieces: string[] = trimmed.split(':');
  return Number(pieces[0]) * 60 + Number(pieces[1]);
}

/** SHA-256 十六进制 — 对齐 Android MessageDigest("SHA-256") 的输出格式 */
function sha256Hex(text: string): string {
  try {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const bytes: Uint8Array = encoder.encodeInto(text);
    const md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
    md.updateSync({ data: bytes });
    const digest: cryptoFramework.DataBlob = md.digestSync();
    let out: string = '';
    for (let i = 0; i < digest.data.length; i++) {
      const byte: number = digest.data[i];
      out += byte.toString(16).padStart(2, '0');
    }
    return out;
  } catch (e) {
    console.error(`${TAG}: sha256 failed, falling back to fnv`, e);
    return `fnv-${calendarStableHash(text).toString(16)}`;
  }
}

// ─── 权限 ────────────────────────────────────────────────────

/** 需要的日历权限 — 对齐 Android READ_CALENDAR + WRITE_CALENDAR */
export const CALENDAR_PERMISSIONS: Permissions[] = [
  'ohos.permission.READ_CALENDAR',
  'ohos.permission.WRITE_CALENDAR'
];

/**
 * 是否已授予日历读写权限。
 *
 * 鸿蒙拿 tokenId 的路径: Context.applicationInfo.accessTokenId (后台重排时没有 UIAbilityContext)。
 * 拿不到就返回 false(调用方应先 requestPermissionsFromUser)。
 */
export function hasCalendarPermissions(context: common.Context): boolean {
  try {
    const tokenId: number = context.applicationInfo.accessTokenId;
    const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
    for (const name of CALENDAR_PERMISSIONS) {
      const status: abilityAccessCtrl.GrantStatus = atManager.checkAccessTokenSync(tokenId, name);
      if (status !== abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) return false;
    }
    return true;
  } catch (e) {
    console.error(`${TAG}: hasCalendarPermissions failed`, e);
    return false;
  }
}

/** 请求日历读写权限, 返回最终是否已授予。用户拒绝过之后系统不再弹授权框, 此时改开系统的权限设置面板 */
export async function requestCalendarPermissions(context: common.UIAbilityContext): Promise<boolean> {
  if (hasCalendarPermissions(context)) return true;
  try {
    const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
    const result: PermissionRequestResult = await atManager.requestPermissionsFromUser(context, CALENDAR_PERMISSIONS);
    const shown: boolean[] = result.dialogShownResults ?? [];
    if (!hasCalendarPermissions(context) && shown.length > 0 && shown.indexOf(true) < 0) {
      await atManager.requestPermissionOnSetting(context, CALENDAR_PERMISSIONS);
    }
  } catch (e) {
    console.error(`${TAG}: request calendar permission failed`, e);
  }
  return hasCalendarPermissions(context);
}

// ─── 主体 ────────────────────────────────────────────────────

/**
 * 鸿蒙系统日历管理器。
 *
 * 用法:
 *   const mgr = new SystemCalendarManager(ctx);
 *   const calendars = await mgr.writableCalendars();
 *   const preview = mgr.buildPreview(table, courses, options);
 *   const result = await mgr.import(table, courses, options, batchId, records, onRecord);
 */
export class SystemCalendarManager {
  private context: common.UIAbilityContext;
  private manager: calendarManager.CalendarManager;
  /** id → Calendar 的缓存(鸿蒙没有按 id 直接取日历的 API) */
  private calendarCache: Map<number, calendarManager.Calendar> = new Map<number, calendarManager.Calendar>();

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.manager = calendarManager.getCalendarManager(context);
  }

  /**
   * 可写日历列表 — 对齐 Android SystemCalendarManager.writableCalendars。
   *
   * 鸿蒙侧 getAllCalendars() 返回权限内的全部日历。这里再排一次序:
   * 本地日历优先(写入最稳), 生日与订阅日历放最后, 避免被默认选中。
   * 一个都没有时, 尝试建一个 "Sleepy" 本地日历
   * (对齐 Android 的 LocalCalendarFallback.insert)。
   * 系统读取失败会抛出, 由调用方提示, 不能当成"没有可写日历"。
   * 每日摘要专用日历不列入: 对账时会删除其中的其他事件。
   */
  async writableCalendars(): Promise<SystemCalendarInfo[]> {
    const all: calendarManager.Calendar[] = await this.manager.getAllCalendars();
    const infos: SystemCalendarInfo[] = [];
    for (const cal of all) {
      const account: calendarManager.CalendarAccount = cal.getAccount();
      if (account.name === SUMMARY_CALENDAR_ACCOUNT) continue;
      const display: string = (account.displayName && account.displayName.length > 0)
        ? account.displayName : account.name;
      infos.push(new SystemCalendarInfo(cal.id, display, account.name, account.type));
      this.calendarCache.set(cal.id, cal);
    }
    if (infos.length === 0) return await this.ensureLocalCalendar();
    infos.sort((a: SystemCalendarInfo, b: SystemCalendarInfo): number =>
      calendarTypeRank(a.accountType) - calendarTypeRank(b.accountType));
    return infos;
  }

  /** 没有可用日历时建一个本地日历 — 对齐 Android LocalCalendarFallback.insert */
  private async ensureLocalCalendar(): Promise<SystemCalendarInfo[]> {
    try {
      const account: calendarManager.CalendarAccount = {
        name: 'Sleepy',
        type: calendarManager.CalendarType.LOCAL,
        displayName: 'Sleepy'
      };
      const created: calendarManager.Calendar = await this.manager.createCalendar(account);
      const acc: calendarManager.CalendarAccount = created.getAccount();
      this.calendarCache.set(created.id, created);
      return [new SystemCalendarInfo(created.id, 'Sleepy', acc.name, acc.type)];
    } catch (e) {
      console.error(`${TAG}: ensureLocalCalendar failed`, e);
      return [];
    }
  }

  /**
   * 生成预览 — 对齐 Android SystemCalendarManager.buildPreview。
   *
   * 纯计算(不写日历): 展开日期范围内的每节课, 校验起止时间合法性,
   * 标出调课行与"第 1 节闹钟"行。
   */
  buildPreview(
    table: TimeTableEntity,
    courses: CourseEntity[],
    options: CalendarImportOptions,
    today: Date = new Date()
  ): CalendarImportPreview {
    // 调休映射 — 对齐 Android SystemCalendarManager.kt:123 (applyHolidayTransfers 闸门)
    const transfers: HolidayTransferEntry[] = options.applyHolidayTransfers
      ? getHolidayTransfers(this.context, table.id) : [];
    const range: DateRange = this.selectedDateRange(table, options.range, today, transfers);
    const built: SpecBundle = this.buildEventSpecs(table, courses, options, range.from, range.until, transfers);
    const alarmKeys: Map<string, string> = firstPeriodAlarmKeys(built.specs);
    const rows: CalendarImportPreviewRow[] = [];
    for (const spec of built.specs) {
      rows.push(new CalendarImportPreviewRow({
        date: spec.date,
        start: spec.start,
        end: spec.end,
        courseName: spec.title,
        teacher: spec.course.teacher,
        room: spec.location,
        week: spec.week,
        transferred: spec.description.indexOf('调课安排：') >= 0,
        firstPeriodAlarm: alarmKeys.get(spec.date) === spec.key
      }));
    }
    return new CalendarImportPreview({
      rows: rows,
      skippedInvalidTime: built.invalid,
      startDate: formatCalendarDate(range.from),
      endDateExclusive: formatCalendarDate(range.until)
    });
  }

  /**
   * 写入日历 — 对齐 Android SystemCalendarManager.import。
   *
   * @param records 该课表已有的导入记录(来自 CalendarImportRecordDao)
   * @param onRecord 新记录回调, 由调用方落库
   * @returns 写入结果
   */
  async import(
    table: TimeTableEntity,
    courses: CourseEntity[],
    options: CalendarImportOptions,
    batchId: string,
    records: CalendarImportRecordEntity[],
    onRecord: (record: CalendarImportRecordEntity) => Promise<void>
  ): Promise<CalendarImportResult> {
    const result: CalendarImportResult = new CalendarImportResult();
    if (!hasCalendarPermissions(this.context)) {
      result.errors = 1;
      return result;
    }

    const calendars: SystemCalendarInfo[] = await this.writableCalendars();
    let target: SystemCalendarInfo | undefined = undefined;
    for (const info of calendars) {
      if (info.id === options.calendarId) {
        target = info;
        break;
      }
    }
    if (target === undefined) {
      result.errors = 1;
      return result;
    }

    const preview: CalendarImportPreview = this.buildPreview(table, courses, options);
    const from: Date | null = parseDate(preview.startDate);
    const until: Date | null = parseDate(preview.endDateExclusive);
    if (from === null || until === null) {
      result.errors = 1;
      return result;
    }

    // 调休映射 — 对齐 Android SystemCalendarManager.kt:378 (applyHolidayTransfers 闸门)
    const transfers: HolidayTransferEntry[] = options.applyHolidayTransfers
      ? getHolidayTransfers(this.context, table.id) : [];
    const built: SpecBundle = this.buildEventSpecs(table, courses, options, from, until, transfers);
    const alarmKeys: Map<string, string> = firstPeriodAlarmKeys(built.specs);
    result.skippedInvalidTime = built.invalid;

    // 已有记录按 (courseId, eventDate) 建索引 — 对齐 Android 的 associateBy
    const existing: Map<string, CalendarImportRecordEntity> = new Map<string, CalendarImportRecordEntity>();
    for (const rec of records) {
      if (rec.calendarId !== target.id) continue;
      if (rec.eventDate < preview.startDate || rec.eventDate >= preview.endDateExclusive) continue;
      existing.set(`${rec.courseId}:${rec.eventDate}`, rec);
    }

    const calendar: calendarManager.Calendar | null = await this.findCalendar(target);
    if (calendar === null) {
      result.errors = 1;
      return result;
    }

    // 按标记索引已有事件, 整次导入只读一遍; 读不到就中止, 否则会重复插入
    let marked: Map<string, ExistingEvent>;
    try {
      marked = await this.eventsByMarker(calendar);
    } catch (e) {
      console.error(`${TAG}: read existing events failed`, e);
      result.errors = built.specs.length > 0 ? built.specs.length : 1;
      return result;
    }

    for (const spec of built.specs) {
      try {
        const key: string = `${spec.course.id}:${spec.date}`;
        const record: CalendarImportRecordEntity | undefined = existing.get(key);
        const wantsAlarm: boolean = alarmKeys.get(spec.date) === spec.key;
        const reminderMinutes: number | null = wantsAlarm
          ? clampReminderMinutes(options.firstPeriodAlarmMinutes)
          : spec.reminderMinutes;

        if (record !== undefined) {
          const old: ExistingEvent | null = await this.readEvent(calendar, record.eventId);
          if (old === null) {
            // 事件已被用户删除 → 清掉孤儿记录, 继续走新增流程
            await onRecord(new CalendarImportRecordEntity({ id: record.id, tableId: record.tableId }));
          } else if (this.fingerprint(old) !== record.fingerprint) {
            // 用户手动改过 → 不动
            result.skippedEdited++;
            continue;
          } else {
            if (this.eventMatchesSpec(old, spec) && this.remindersMatch(old.reminderTimes, reminderMinutes)) {
              result.unchanged++;
              continue;
            }
            const ok: boolean = await this.updateEvent(calendar, old.id, spec, reminderMinutes);
            if (!ok) {
              result.errors++;
              continue;
            }
            const after: ExistingEvent | null = await this.readEvent(calendar, old.id);
            if (after === null) {
              result.errors++;
              continue;
            }
            await onRecord(new CalendarImportRecordEntity({
              id: record.id,
              tableId: record.tableId,
              courseId: record.courseId,
              eventDate: record.eventDate,
              calendarId: record.calendarId,
              eventId: record.eventId,
              batchId: batchId,
              fingerprint: this.fingerprint(after),
              alarmRequested: wantsAlarm,
              createdAt: record.createdAt
            }));
            result.updated++;
            continue;
          }
        }

        // 进程死亡后重启的恢复路径: 按标记找回已插入的事件 — 对齐 Android findEventByMarker
        const recovered: ExistingEvent | null = marked.get(spec.key) ?? null;
        if (recovered !== null) {
          if (!this.eventMatchesSpec(recovered, spec)) {
            result.skippedEdited++;
            continue;
          }
          const restored: boolean = await this.updateEvent(calendar, recovered.id, spec, reminderMinutes);
          const after: ExistingEvent | null = restored ? await this.readEvent(calendar, recovered.id) : null;
          if (after === null) {
            result.errors++;
            continue;
          }
          await onRecord(this.recordFor(table.id, spec, target.id, recovered.id, batchId, this.fingerprint(after), wantsAlarm));
          result.unchanged++;
          continue;
        }

        const eventId: number = await this.insertEvent(calendar, spec, reminderMinutes);
        if (eventId < 0) {
          result.errors++;
          continue;
        }
        const created: ExistingEvent | null = await this.readEvent(calendar, eventId);
        if (created === null) {
          result.errors++;
          continue;
        }
        await onRecord(this.recordFor(table.id, spec, target.id, eventId, batchId, this.fingerprint(created), wantsAlarm));
        result.inserted++;
      } catch (e) {
        // 读取事件或保存记录出错: 只计失败并保留原记录, 不能当成事件不存在
        console.error(`${TAG}: import failed for ${spec.key}`, e);
        result.errors++;
      }
    }

    await this.removeStale(calendar, existing, built, onRecord, result);
    return result;
  }

  /**
   * 清掉本次日期范围内已不在课表里的旧日程 (课程删除, 改期, 调休变化)。
   * 用户手动改过的事件保留; 读取或删除出错时保留记录, 下次再试。
   */
  private async removeStale(
    calendar: calendarManager.Calendar,
    existing: Map<string, CalendarImportRecordEntity>,
    built: SpecBundle,
    onRecord: (record: CalendarImportRecordEntity) => Promise<void>,
    result: CalendarImportResult
  ): Promise<void> {
    const wanted: Set<string> = new Set<string>(built.invalidKeys);
    for (const spec of built.specs) {
      wanted.add(`${spec.course.id}:${spec.date}`);
    }
    const stale: CalendarImportRecordEntity[] = [];
    existing.forEach((record: CalendarImportRecordEntity, key: string): void => {
      if (!wanted.has(key)) stale.push(record);
    });
    for (const record of stale) {
      try {
        const old: ExistingEvent | null = await this.readEvent(calendar, record.eventId);
        if (old !== null) {
          if (this.fingerprint(old) !== record.fingerprint) {
            result.skippedEdited++;
            continue;
          }
          await calendar.deleteEvent(record.eventId);
          result.deleted++;
        }
        // 不带 eventId 的记录 = 删记录
        await onRecord(new CalendarImportRecordEntity({ id: record.id, tableId: record.tableId }));
      } catch (e) {
        console.error(`${TAG}: remove stale event ${record.eventId} failed`, e);
        result.errors++;
      }
    }
  }

  /**
   * 删除本课表由 Sleepy 管理的日历事件 — 对齐 Android deleteManagedForTable。
   *
   * 事件已被用户手动改过 → 保留(计入 skippedEdited);
   * 事件已不存在 → 只清记录(计入 missing);
   * 系统报错 → 保留记录(计入 errors), 日历列表读不到则整体抛出。
   */
  async deleteManagedForTable(
    records: CalendarImportRecordEntity[],
    onDelete: (recordId: number) => Promise<void>
  ): Promise<CalendarDeleteResult> {
    const result: CalendarDeleteResult = new CalendarDeleteResult();
    if (!hasCalendarPermissions(this.context)) return result;
    if (records.length === 0) return result;

    // 先把日历都拉进缓存, 便于按 calendarId 找到 Calendar 对象
    await this.writableCalendars();

    for (const rec of records) {
      const calendar: calendarManager.Calendar | undefined = this.calendarCache.get(rec.calendarId);
      if (calendar === undefined) {
        await onDelete(rec.id);
        result.missing++;
        continue;
      }
      try {
        const event: ExistingEvent | null = await this.readEvent(calendar, rec.eventId);
        if (event === null) {
          await onDelete(rec.id);
          result.missing++;
          continue;
        }
        if (this.fingerprint(event) !== rec.fingerprint) {
          result.skippedEdited++;
          continue;
        }
        await calendar.deleteEvent(rec.eventId);
        await onDelete(rec.id);
        result.deleted++;
      } catch (e) {
        console.error(`${TAG}: deleteEvent failed for ${rec.eventId}`, e);
        result.errors++;
      }
    }
    return result;
  }

  // ─── 内部: 事件读写 ──────────────────────────────────────

  /** 按 id 找 Calendar 对象(鸿蒙只能按账户取, 故走缓存) */
  private async findCalendar(info: SystemCalendarInfo): Promise<calendarManager.Calendar | null> {
    const cached: calendarManager.Calendar | undefined = this.calendarCache.get(info.id);
    if (cached !== undefined) return cached;
    try {
      const cal: calendarManager.Calendar = await this.manager.getCalendar({
        name: info.accountName,
        type: calendarTypeOf(info.accountType)
      });
      this.calendarCache.set(info.id, cal);
      return cal;
    } catch (e) {
      console.error(`${TAG}: findCalendar failed for ${info.id}`, e);
      return null;
    }
  }

  /** 构造写入用的事件对象 */
  private buildEvent(spec: EventSpec, reminderMinutes: number | null): calendarManager.Event {
    const event: calendarManager.Event = {
      type: calendarManager.EventType.NORMAL,
      title: spec.title,
      location: { location: spec.location },
      startTime: spec.startEpochMs,
      endTime: spec.endEpochMs,
      isAllDay: false,
      timeZone: currentTimeZone(),
      description: spec.description
    };
    if (reminderMinutes !== null) {
      event.reminderTime = [reminderMinutes];
    }
    return event;
  }

  private async insertEvent(
    calendar: calendarManager.Calendar,
    spec: EventSpec,
    reminderMinutes: number | null
  ): Promise<number> {
    try {
      const event: calendarManager.Event = this.buildEvent(spec, reminderMinutes);
      return await calendar.addEvent(event);
    } catch (e) {
      console.error(`${TAG}: addEvent failed for ${spec.key}`, e);
      return -1;
    }
  }

  private async updateEvent(
    calendar: calendarManager.Calendar,
    eventId: number,
    spec: EventSpec,
    reminderMinutes: number | null
  ): Promise<boolean> {
    try {
      const event: calendarManager.Event = this.buildEvent(spec, reminderMinutes);
      event.id = eventId;
      await calendar.updateEvent(event);
      return true;
    } catch (e) {
      console.error(`${TAG}: updateEvent failed for ${eventId}`, e);
      return false;
    }
  }

  /** 按 id 读回事件快照。不存在返回 null, 系统读取失败则抛出, 两者不能混为一谈 */
  private async readEvent(
    calendar: calendarManager.Calendar,
    eventId: number
  ): Promise<ExistingEvent | null> {
    const events: calendarManager.Event[] = await calendar.getEvents(
      calendarManager.EventFilter.filterById([eventId]));
    return events.length === 0 ? null : toExisting(events[0]);
  }

  /** 按描述里的标记索引该日历的已有事件 — 对齐 Android findEventByMarker 的找回口径 */
  private async eventsByMarker(calendar: calendarManager.Calendar): Promise<Map<string, ExistingEvent>> {
    const found: Map<string, ExistingEvent> = new Map<string, ExistingEvent>();
    const events: calendarManager.Event[] = await calendar.getEvents();
    for (const ev of events) {
      const match: RegExpMatchArray | null = (ev.description ?? '').match(MARKER_PATTERN);
      if (match !== null && !found.has(match[1])) {
        found.set(match[1], toExisting(ev));
      }
    }
    return found;
  }

  /**
   * 事件指纹 — 鸿蒙字段集版本。
   *
   * Android 是 (calendarId,title,location,description,start,end,timezone,reminders) 的 SHA-256;
   * 鸿蒙读回的 Event 没有 calendarId 字段(事件归属于日历对象本身),
   * 提醒是 reminderTime[] 而不是 (method,minutes), 故重算一份。
   */
  private fingerprint(event: ExistingEvent): string {
    const raw: string = [
      event.title,
      event.location,
      event.description,
      String(event.startMillis),
      String(event.endMillis),
      event.timeZone,
      event.reminderTimes.join(',')
    ].join('\u001f');
    return sha256Hex(raw);
  }

  private eventMatchesSpec(event: ExistingEvent, spec: EventSpec): boolean {
    return event.title === spec.title &&
      event.location === spec.location &&
      event.description === spec.description &&
      event.startMillis === spec.startEpochMs &&
      event.endMillis === spec.endEpochMs;
  }

  private remindersMatch(actual: number[], expectedMinutes: number | null): boolean {
    if (expectedMinutes === null) return actual.length === 0;
    return actual.length === 1 && actual[0] === expectedMinutes;
  }

  private recordFor(
    tableId: number,
    spec: EventSpec,
    calendarId: number,
    eventId: number,
    batchId: string,
    fingerprint: string,
    alarmRequested: boolean
  ): CalendarImportRecordEntity {
    return new CalendarImportRecordEntity({
      tableId: tableId,
      courseId: spec.course.id,
      eventDate: spec.date,
      calendarId: calendarId,
      eventId: eventId,
      batchId: batchId,
      fingerprint: fingerprint,
      alarmRequested: alarmRequested
    });
  }

  // ─── 内部: 事件规格计算 ──────────────────────────────────

  /**
   * 选定日期范围 — 对齐 Android SystemCalendarManager.selectedDateRange (:355-367):
   * 学期范围向补班日 (sourceDate 在学期内的 targetDate) 扩边。
   */
  private selectedDateRange(
    table: TimeTableEntity,
    range: CalendarImportRange,
    today: Date,
    transfers: HolidayTransferEntry[]
  ): DateRange {
    const parsedStart: Date | null = parseDate(table.startDate);
    const semesterStart: Date = parsedStart === null ? new Date(today.getTime()) : mondayOf(parsedStart);
    const semesterEnd: Date = new Date(semesterStart.getTime());
    semesterEnd.setDate(semesterEnd.getDate() + table.maxWeek * 7);

    // validTargets = sourceDate 在学期内的映射补班日 — 对齐 Android :356-358
    let maxTarget: Date | null = null;
    let minTarget: Date | null = null;
    for (const t of transfers) {
      const sd: Date | null = parseDate(t.sourceDate);
      if (sd === null || semesterStatus(table.startDate, table.maxWeek, sd)
        !== CalendarSemesterStatus.IN_RANGE) {
        continue;
      }
      const td: Date | null = parseDate(t.targetDate);
      if (td === null) {
        continue;
      }
      const tdPlus: Date = new Date(td.getTime());
      tdPlus.setDate(tdPlus.getDate() + 1);
      if (maxTarget === null || tdPlus.getTime() > maxTarget.getTime()) {
        maxTarget = tdPlus;
      }
      if (minTarget === null || td.getTime() < minTarget.getTime()) {
        minTarget = td;
      }
    }
    // effectiveEnd = max(学期结束, 最大补班日+1); start 可前探到最早补班日 — Android :359-360
    const effectiveEnd: Date = maxTarget !== null && maxTarget.getTime() > semesterEnd.getTime()
      ? maxTarget : semesterEnd;
    let start: Date = new Date(today.getFullYear(), today.getMonth(), today.getDate());
    const lowerBound: Date = minTarget !== null && minTarget.getTime() < semesterStart.getTime()
      ? minTarget : semesterStart;
    if (start.getTime() < lowerBound.getTime()) {
      start = new Date(lowerBound.getTime());
    }

    let requestedEnd: Date;
    if (range === CalendarImportRange.NEXT_WEEK) {
      requestedEnd = new Date(today.getTime());
      requestedEnd.setDate(requestedEnd.getDate() + 7);
    } else if (range === CalendarImportRange.NEXT_MONTH) {
      requestedEnd = new Date(today.getFullYear(), today.getMonth() + 1, today.getDate());
    } else {
      requestedEnd = new Date(effectiveEnd.getTime());
    }
    const until: Date = requestedEnd.getTime() < effectiveEnd.getTime() ? requestedEnd : effectiveEnd;
    return { from: start, until: until };
  }

  /**
   * 展开事件规格 — 对齐 Android SystemCalendarManager.buildEventSpecs (:369-430):
   * 每日先 ops.courseDateForDate / ops.coursesForDate 按映射取课 (:378-383),
   * courseDate = fixedDate ? 当日 : (sourceDate ?? 当日), week/星期取自 courseDate,
   * 非映射日 (sourceDate != date 且非 fixedDate) 的行加「调课安排」标记。
   */
  private buildEventSpecs(
    table: TimeTableEntity,
    courses: CourseEntity[],
    options: CalendarImportOptions,
    from: Date,
    until: Date,
    transfers: HolidayTransferEntry[]
  ): SpecBundle {
    const specs: EventSpec[] = [];
    let invalid: number = 0;
    const invalidKeys: Set<string> = new Set<string>();
    if (from.getTime() >= until.getTime()) {
      return { specs: specs, invalid: invalid, invalidKeys: invalidKeys };
    }

    const reminder: number | null = options.reminderMinutes === null
      ? null : clampReminderMinutes(options.reminderMinutes);

    const cursor: Date = new Date(from.getTime());
    while (cursor.getTime() < until.getTime()) {
      const dateText: string = formatCalendarDate(cursor);
      // 调休映射取课 — 对齐 Android :379-383 (courseDateForDate + coursesForDate)
      const sourceDate: string | null = HolidayTransferOps.courseDateForDate(dateText, transfers);
      const selected: CourseEntity[] = HolidayTransferOps.coursesForDate(
        dateText, table.startDate, table.maxWeek, courses, transfers);

      for (const course of selected) {
        // courseDate = fixedDate 精确日; 否则映射源日; 再否则当日 — 对齐 Android :385
        const courseDate: string = course.fixedDate !== null && course.fixedDate !== undefined
          ? dateText : (sourceDate !== null ? sourceDate : dateText);
        const courseD: Date | null = parseDate(courseDate);
        const week: number = currentWeek(table.startDate, courseD !== null ? courseD : cursor);
        const classDay: number = (courseD !== null ? courseD : cursor).getDay() === 0
          ? 7 : (courseD !== null ? courseD : cursor).getDay();
        // 与课表显示同一口径: 导入来源的课程只置 ownTime
        const custom: boolean = course.isIrregularTime ||
          (course.ownTime && course.startTime.trim() !== '' && course.endTime.trim() !== '');
        const interval: [string, string] | null = effectiveCourseTime(
          custom, course.startTime, course.endTime,
          course.startNode, course.step, table.timeJson);
        if (interval === null) {
          invalid++;
          invalidKeys.add(`${course.id}:${dateText}`);
          continue;
        }
        const startMin: number | null = timeToMinutes(interval[0]);
        const endMin: number | null = timeToMinutes(interval[1]);
        if (startMin === null || endMin === null || endMin <= startMin) {
          invalid++;
          invalidKeys.add(`${course.id}:${dateText}`);
          continue;
        }

        // 按当地钟面时间取时刻, 夏令时切换日不能用零点加分钟数
        const startEpoch: number = new Date(cursor.getFullYear(), cursor.getMonth(), cursor.getDate(), 0, startMin).getTime();
        const endEpoch: number = new Date(cursor.getFullYear(), cursor.getMonth(), cursor.getDate(), 0, endMin).getTime();

        const marker: string = `${SLEEPY_MARKER_PREFIX}${table.id}:${course.id}:${dateText}`;
        // 非映射日且非 fixedDate → 该行按映射源日课表写入, 加调课标记 — 对齐 Android :398
        const transferred: boolean = (course.fixedDate === null || course.fixedDate === undefined)
          && sourceDate !== dateText;

        const spec: EventSpec = new EventSpec();
        spec.course = course;
        spec.date = dateText;
        spec.week = week;
        spec.start = interval[0];
        spec.end = interval[1];
        spec.title = course.courseName;
        spec.location = course.room;
        spec.description = buildEventDescription(course, week, marker, transferred, classDay);
        spec.key = `${table.id}:${course.id}:${dateText}`;
        spec.reminderMinutes = reminder;
        spec.startEpochMs = startEpoch;
        spec.endEpochMs = endEpoch;
        // 第 1 节课程且开始时间在中午之前 → 尝试闹钟 — 对齐 Android 的判定
        spec.wantsAlarm = options.firstPeriodAlarmEnabled &&
          course.startNode <= 1 && course.startNode + course.step > 1 && startMin < 12 * 60;

        specs.push(spec);
      }
      cursor.setDate(cursor.getDate() + 1);
    }
    return { specs: specs, invalid: invalid, invalidKeys: invalidKeys };
  }
}

// ─── 模块级工具 ─────────────────────────────────────────────

/** 提醒分钟数钳制 — 对齐 Android coerceIn(0, 999) */
export function clampReminderMinutes(minutes: number): number {
  if (isNaN(minutes)) return 15;
  return Math.min(999, Math.max(0, Math.floor(minutes)));
}

/** 鸿蒙 CalendarType 字符串 → 枚举 */
function calendarTypeOf(type: string): calendarManager.CalendarType {
  if (type === calendarManager.CalendarType.EMAIL) return calendarManager.CalendarType.EMAIL;
  if (type === calendarManager.CalendarType.BIRTHDAY) return calendarManager.CalendarType.BIRTHDAY;
  if (type === calendarManager.CalendarType.CALDAV) return calendarManager.CalendarType.CALDAV;
  if (type === calendarManager.CalendarType.SUBSCRIBED) return calendarManager.CalendarType.SUBSCRIBED;
  return calendarManager.CalendarType.LOCAL;
}

/** 日历排序权重: 本地在前, 生日与订阅在后, 同类保持系统顺序 */
function calendarTypeRank(type: string): number {
  if (type === calendarManager.CalendarType.LOCAL) return 0;
  if (type === calendarManager.CalendarType.BIRTHDAY || type === calendarManager.CalendarType.SUBSCRIBED) return 2;
  return 1;
}

/** 系统时区 id — 事件写入用 */
function currentTimeZone(): string {
  try {
    const tz: string = systemDateTime.getTimezoneSync();
    return tz.length > 0 ? tz : 'UTC';
  } catch (e) {
    return 'UTC';
  }
}

/** calendarManager.Event → 内部快照 */
function toExisting(ev: calendarManager.Event): ExistingEvent {
  const snap: ExistingEvent = new ExistingEvent();
  snap.id = ev.id ?? -1;
  snap.title = ev.title ?? '';
  snap.location = ev.location?.location ?? '';
  snap.description = ev.description ?? '';
  snap.startMillis = ev.startTime;
  snap.endMillis = ev.endTime;
  snap.timeZone = ev.timeZone ?? '';
  snap.reminderTimes = ev.reminderTime ?? [];
  return snap;
}

/** 事件描述 — 对齐 Android buildEventSpecs 里的 description 拼装 (含调课标记) */
function buildEventDescription(course: CourseEntity, week: number, marker: string,
  transferred: boolean, classDay: number): string {
  let desc: string = `第${week}周 · 第${course.startNode}—${course.startNode + course.step - 1}节`;
  if (course.teacher.length > 0) desc += `\n教师：${course.teacher}`;
  if (course.note.length > 0) desc += `\n备注：${course.note}`;
  if (transferred) desc += `\n调课安排：按${chineseDay(classDay)}课程`;
  desc += `\n${marker}`;
  return desc;
}

/** 星期几 → 「周一」…「周日」 — 对齐 Android DateUtils.chineseDay */
function chineseDay(day: number): string {
  const names: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return names[(day >= 1 && day <= 7) ? day - 1 : 0];
}

/**
 * 当天"第 1 节闹钟"命中的键 — 对齐 Android firstPeriodAlarmKeys。
 *
 * 同一天多门课都想排闹钟时, 取最早开始的那门(并列则取 course.id 小的)。
 */
function firstPeriodAlarmKeys(specs: EventSpec[]): Map<string, string> {
  const result: Map<string, string> = new Map<string, string>();
  const best: Map<string, EventSpec> = new Map<string, EventSpec>();
  for (const spec of specs) {
    if (!spec.wantsAlarm) continue;
    const current: EventSpec | undefined = best.get(spec.date);
    if (current === undefined) {
      best.set(spec.date, spec);
      continue;
    }
    const earlier: boolean = spec.startEpochMs < current.startEpochMs ||
      (spec.startEpochMs === current.startEpochMs && spec.course.id < current.course.id);
    if (earlier) best.set(spec.date, spec);
  }
  best.forEach((spec: EventSpec, date: string): void => {
    result.set(date, spec.key);
  });
  return result;
}

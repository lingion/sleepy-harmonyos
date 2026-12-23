/**
 * Sleepy 数据模型 — 1:1 翻译自 Kotlin 实体
 *
 * 源文件:
 *   - CourseEntity.kt  (130 lines)
 *   - TimeTableEntity.kt (43 lines)
 *   - SmartPeriodConfig.kt (101 lines)
 *
 * ArkTS API 12 验证语法。所有字段、函数、算法与原 Kotlin 完全一致。
 */

import * as CourseColorUtil from '../utils/CourseColorUtil';
import { Context } from '@kit.AbilityKit';
import { prefsContextOrNull } from '../utils/AppPrefs';

/** model 层资源取值: 上下文或资源缺失时返回空串, 不抛异常 */
function resText(name: string): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) {
    return '';
  }
  try {
    return ctx.resourceManager.getStringByNameSync(name);
  } catch (e) {
    return '';
  }
}

// ─── 默认时间表 JSON (12节) ──────────────────────────────────────────
// 来源: TimeTableUtils.DEFAULT_TIME_JSON
export const DEFAULT_TIME_JSON = `[
  {"node":1,"start":"08:00","end":"08:45"},
  {"node":2,"start":"08:55","end":"09:40"},
  {"node":3,"start":"10:00","end":"10:45"},
  {"node":4,"start":"10:55","end":"11:40"},
  {"node":5,"start":"14:00","end":"14:45"},
  {"node":6,"start":"14:55","end":"15:40"},
  {"node":7,"start":"16:00","end":"16:45"},
  {"node":8,"start":"16:55","end":"17:40"},
  {"node":9,"start":"19:00","end":"19:45"},
  {"node":10,"start":"19:55","end":"20:40"},
  {"node":11,"start":"20:50","end":"21:35"},
  {"node":12,"start":"21:45","end":"22:30"}
]`;

// ─── 类型定义 ────────────────────────────────────────────────────────

/** 时间表节点解析结果 */
export class NodeTime {
  node: number = 0;
  start: string = '';
  end: string = '';
  constructor(node: number = 0, start: string = '', end: string = '') {
    this.node = node;
    this.start = start;
    this.end = end;
  }
}

/** 节次行 (用于 SmartPeriodConfig.derive 和 UI 渲染) */
export class TimeSlotRow {
  node: number = 0;
  start: string = '';
  end: string = '';
  /** 边缘节次方向 (issue#23): ''=标准, 'before'/'after' — timeJson 里写 "edge" 键 */
  edgeClass: string = '';
  /** 编辑期生命周期标志 (Android TimeTableUtils.kt:362-368): 持久化 JSON 只含钟点与
   *  边缘身份, 不含本标志; 构造默认 = 起止任一为空, 完成入序后置 false */
  pendingManualInsertion: boolean = true;
  constructor(node: number = 0, start: string = '', end: string = '', edgeClass: string = '',
    pendingManualInsertion: boolean = start === '' || end === '') {
    this.node = node;
    this.start = start;
    this.end = end;
    this.edgeClass = edgeClass;
    this.pendingManualInsertion = pendingManualInsertion;
  }
}

// ─── 工具函数 ────────────────────────────────────────────────────────

/** 解析 timeJson → 按 node 升序的 NodeTime[] */
export function parseNodes(timeJson: string): NodeTime[] {
  try {
    const arr: NodeTime[] = JSON.parse(timeJson) as NodeTime[];
    return arr.sort((a, b) => a.node - b.node);
  } catch (e) {
    console.error(`[ScheduleData] parseNodes failed: ${e instanceof Error ? e.message : String(e)}`);
    return [];
  }
}

/**
 * 课程节次 → 时间字符串 "08:00-09:40"
 * 若 ownTime=true 且有自定义时间，直接拼接 startTime-endTime
 */
export function courseTimeString(
  courseStartNode: number,
  courseStep: number,
  timeJson: string,
  ownTime: boolean = false,
  startTime: string = '',
  endTime: string = ''
): string | null {
  if (ownTime && startTime.trim() !== '' && endTime.trim() !== '') return `${startTime}-${endTime}`;
  const nodes = parseNodes(timeJson);
  if (!nodes.length) return null;
  const endNode = courseStartNode + courseStep - 1;
  const first = nodes.find(n => n.node === courseStartNode);
  const last = nodes.find(n => n.node === endNode);
  if (!first || !last) return null;
  return `${first.start}-${last.end}`;
}

/**
 * 自定义时间反算等效节次 (startNode, step)
 *
 * 规则 (等同 Kotlin TimeTableUtils.timeToNode):
 *   - startNode = 时间表中 start ≤ courseStart 的最大节点
 *   - endNode   = 时间表中 end   ≥ courseEnd   的最小节点
 *   - step      = endNode - startNode + 1
 *   - 返回 null 表示无法映射
 */
export function timeToNode(startTime: string, endTime: string, timeJson: string): [number, number] | null {
  const nodes = parseNodes(timeJson);
  if (!nodes.length) return null;

  let startNode = nodes[0].node;
  let endNode = nodes[nodes.length - 1].node;

  for (const n of nodes) {
    if (n.start <= startTime) startNode = n.node;
    if (n.end >= endTime) { endNode = n.node; break; }
  }

  if (endNode < startNode) return null;
  return [startNode, endNode - startNode + 1];
}

// ─── HSL → Hex (课程颜色算法) ───────────────────────────────────────

/**
 * HSL → 6-digit hex color
 * 等同 Kotlin 中的 HSL → RGB → Hex 转换逻辑
 */
export function hslToHex(h: number, s: number, l: number): string {
  const c = (1 - Math.abs(2 * l - 1)) * s;
  const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m = l - c / 2;
  let r = 0, g = 0, b = 0;
  if (h < 60) { r = c; g = x; }
  else if (h < 120) { r = x; g = c; }
  else if (h < 180) { g = c; b = x; }
  else if (h < 240) { g = x; b = c; }
  else if (h < 300) { r = x; b = c; }
  else { r = c; b = x; }
  const toHex = (v: number): string =>
    Math.round((v + m) * 255).toString(16).padStart(2, '0');
  return `#${toHex(r)}${toHex(g)}${toHex(b)}`;
}

/**
 * 课程卡片背景色算法 (等同 Kotlin pickCourseColorComposeWithGroupRows)
 *
 * 移植自 Android `util/CourseColorUtil.kt` + 三档模式 spec §5。
 * 决策树 (优先级红线不变):
 *   ① 用户自定义颜色 (非哨兵 #FF6750A4) → 取 RGB 部分 (colorless 不覆盖手动设色)
 *   ② colorless=true → 返回 neutralColor (当前主题 secondaryContainer)
 *   ③ 否则 → 三档模式决定 hue:
 *        CLASSIC      → stableHue(groupId) 黄金角 137.508°
 *        FOLLOW_THEME → persistedHue (course_colors 表), 查无回落 stableHue
 *        CUSTOM       → persistedHue (course_colors 表), 查无回落 stableHue
 *
 * 算法本体在 utils/CourseColorUtil.ets (纯函数, 与 Android 逐值一致)。
 *
 * @param course 目标课程
 * @param isDark 当前主题是否深色
 * @param colorless 是否统一底色
 * @param neutralColor colorless 时的中性底色
 * @param persistedHue 派生档持久色相 (null = CLASSIC 档或查无)
 */
export function pickCourseColor(
  course: CourseEntity,
  isDark: boolean,
  colorless: boolean = false,
  neutralColor: string = '',
  persistedHue: number | null = null
): string {
  const gid: string = course.groupId || String(course.id);
  return CourseColorUtil.pickCourseColorHex(
    gid, course.color, course.colorMode, isDark, neutralColor, colorless, persistedHue);
}

/**
 * 同名课程多地点的逐行取色 (AUTO 模式) — 等同 Kotlin
 * pickCourseColorComposeWithGroupRows 的 AUTO 分支。
 *
 * AUTO 模式按同 groupId 内行的 id 升序序号推进黄金角, 让同名课程的不同地点
 * 拿到不同色相; 其余模式走 [pickCourseColor]。
 *
 * @param course 目标课程行
 * @param groupRows 同 groupId 所有行 (含 course 自身)
 * @param isDark 当前主题是否深色
 * @param colorless 是否统一底色
 * @param neutralColor colorless 时的中性底色
 * @param persistedHue 派生档持久色相 (组级基色)
 */
export function pickCourseColorWithGroupRows(
  course: CourseEntity,
  groupRows: CourseEntity[],
  isDark: boolean,
  colorless: boolean = false,
  neutralColor: string = '',
  persistedHue: number | null = null
): string {
  const gid: string = course.groupId || String(course.id);
  // CUSTOM 模式与 GROUP 模式不随行号变化 → 直接走通用入口
  if (course.colorMode !== CourseColorUtil.COURSE_COLOR_MODE_AUTO) {
    return CourseColorUtil.pickCourseColorHex(
      gid, course.color, course.colorMode, isDark, neutralColor, colorless, persistedHue);
  }
  // AUTO 模式: colorless 优先返回中性底 (Android: colorless 先于 hue 计算)
  if (colorless) return neutralColor;
  // 目标行在同组内的序号 (按 id 升序) — Android: sorted.indexOfFirst { it.id == row.id }
  const sorted: CourseEntity[] = groupRows.slice().sort((a: CourseEntity, b: CourseEntity): number => a.id - b.id);
  let idx: number = -1;
  for (let i = 0; i < sorted.length; i++) {
    if (sorted[i].id === course.id) { idx = i; break; }
  }
  const safeIdx: number = idx < 0 ? 0 : idx;
  // 组色源 = 同组内 colorMode=GROUP 中 id 最小的行的 color
  const source: CourseEntity | null = pickGroupSource(groupRows);
  const sourceHex: string = source !== null ? source.color : '';
  return CourseColorUtil.pickCourseColorAutoHex(
    safeIdx, sourceHex, isDark, neutralColor, false, persistedHue);
}

/** 组色源 — 同 groupId 内 colorMode=GROUP 中 id 最小的行; 无则取组内 id 最小的行 */
function pickGroupSource(groupRows: CourseEntity[]): CourseEntity | null {
  let source: CourseEntity | null = null;
  for (let i = 0; i < groupRows.length; i++) {
    if (groupRows[i].colorMode === CourseColorUtil.COURSE_COLOR_MODE_GROUP) {
      if (source === null || groupRows[i].id < source.id) source = groupRows[i];
    }
  }
  if (source === null) {
    for (let i = 0; i < groupRows.length; i++) {
      if (source === null || groupRows[i].id < source.id) source = groupRows[i];
    }
  }
  return source;
}

interface TimeTableInit {
  id?: number;
  name?: string;
  startDate?: string;
  maxWeek?: number;
  nodesPerDay?: number;
  timeJson?: string;
  color?: string;
  isDefault?: boolean;
  smartConfigJson?: string;
  createdAt?: number;
  periodTableId?: number | null;
  preBindSnapshotJson?: string;
  reminderEnabled?: boolean;
  reminderOverride?: boolean | null;
  importSourceJson?: string;
  jwSchoolSourceJson?: string;
  jwSchoolSourceVerified?: boolean;
}

interface CourseInit {
  id?: number;
  groupId?: string;
  tableId?: number;
  courseName?: string;
  teacher?: string;
  room?: string;
  note?: string;
  alias?: string;
  day?: number;
  startNode?: number;
  step?: number;
  startWeek?: number;
  endWeek?: number;
  type?: number;
  selectedWeeks?: string;
  color?: string;
  colorMode?: number;
  ownTime?: boolean;
  isIrregularNode?: boolean;
  isIrregularTime?: boolean;
  startTime?: string;
  endTime?: string;
  credit?: number;
  level?: number;
  fixedDate?: string | null;
}

interface BreakOptionInit {
  minutes?: number;
  isLong?: boolean;
  label?: string | null;
}

interface DurationOptionInit {
  minutes?: number;
  isLong?: boolean;
  label?: string | null;
}

interface SmartPeriodConfigInit {
  startTime?: string;
  periodMinutes?: number;
  totalPeriods?: number;
  breaks?: BreakOptionInit[];
  transitionAssignments?: Array<number | null>;
  durations?: DurationOptionInit[];
  periodAssignments?: Array<number | null>;
}


// 来源: TimeTableEntity.kt (43 lines)
// 表名: time_tables

export class TimeTableEntity {
  id: number = 0;
  /** 课表名称 */
  name: string = '';
  /** 学期开始日期 yyyy-MM-dd */
  startDate: string = '';
  /** 学期总周数 */
  maxWeek: number = 20;
  /** 一天的节次数 */
  nodesPerDay: number = 12;
  /** 节次时间表 JSON, 默认值等同于 TimeTableUtils.DEFAULT_TIME_JSON */
  timeJson: string = DEFAULT_TIME_JSON;
  /** 颜色主题 (ARGB) */
  color: string = '#FF6750A4';
  /** 是否为默认课表 */
  isDefault: boolean = false;
  /** v1.0.16 智慧节次配置 JSON, 空串 = 手动模式 */
  smartConfigJson: string = '';
  /** 创建时间戳 (毫秒) */
  createdAt: number = Date.now();
  /** 绑定的独立时间节次表 id (period_tables.id)。null = 未绑定 */
  periodTableId: number | null = null;
  /** 换绑前本表作息快照 JSON ({t,n,s})。空串 = 无快照 */
  preBindSnapshotJson: string = '';
  /** 是否参与提醒 */
  reminderEnabled: boolean = true;
  /** 提醒手动覆盖。null = 未做选择 */
  reminderOverride: boolean | null = null;
  /** 导入来源描述 JSON */
  importSourceJson: string = '';
  /** 创建本表的教务学校来源 JSON */
  jwSchoolSourceJson: string = '';
  /** 是否经由应用内教务导入流程创建 */
  jwSchoolSourceVerified: boolean = false;

  constructor(init?: TimeTableInit) {
    if (init) {
      if (init.id !== undefined) this.id = init.id;
      if (init.name !== undefined) this.name = init.name;
      if (init.startDate !== undefined) this.startDate = init.startDate;
      if (init.maxWeek !== undefined) this.maxWeek = init.maxWeek;
      if (init.nodesPerDay !== undefined) this.nodesPerDay = init.nodesPerDay;
      if (init.timeJson !== undefined) this.timeJson = init.timeJson;
      if (init.color !== undefined) this.color = init.color;
      if (init.isDefault !== undefined) this.isDefault = init.isDefault;
      if (init.smartConfigJson !== undefined) this.smartConfigJson = init.smartConfigJson;
      if (init.createdAt !== undefined) this.createdAt = init.createdAt;
      if (init.periodTableId !== undefined) this.periodTableId = init.periodTableId;
      if (init.preBindSnapshotJson !== undefined) this.preBindSnapshotJson = init.preBindSnapshotJson;
      if (init.reminderEnabled !== undefined) this.reminderEnabled = init.reminderEnabled;
      if (init.reminderOverride !== undefined) this.reminderOverride = init.reminderOverride;
      if (init.importSourceJson !== undefined) this.importSourceJson = init.importSourceJson;
      if (init.jwSchoolSourceJson !== undefined) this.jwSchoolSourceJson = init.jwSchoolSourceJson;
      if (init.jwSchoolSourceVerified !== undefined) this.jwSchoolSourceVerified = init.jwSchoolSourceVerified;
    }
  }

  /** 只换节次三项的副本, 其余字段照抄; 不改原对象 */
  withPeriodFields(nodesPerDay: number, timeJson: string, smartConfigJson: string): TimeTableEntity {
    return new TimeTableEntity({
      id: this.id, name: this.name, startDate: this.startDate, maxWeek: this.maxWeek,
      nodesPerDay: nodesPerDay, timeJson: timeJson, color: this.color, isDefault: this.isDefault,
      smartConfigJson: smartConfigJson, createdAt: this.createdAt, periodTableId: this.periodTableId,
      preBindSnapshotJson: this.preBindSnapshotJson,
      reminderEnabled: this.reminderEnabled, reminderOverride: this.reminderOverride,
      importSourceJson: this.importSourceJson, jwSchoolSourceJson: this.jwSchoolSourceJson,
      jwSchoolSourceVerified: this.jwSchoolSourceVerified
    });
  }

  /** 从关系型数据库行构造 (SQLite INTEGER → number, TEXT → string) */
  static fromRow(row: Record<string, Object>): TimeTableEntity {
    const rawPeriodTableId: Object = row['periodTableId'];
    const rawReminderOverride: Object = row['reminderOverride'];
    const rawFixedDate: Object = row['fixedDate'];
    return new TimeTableEntity({
      id: row['id'] as number,
      name: row['name'] as string,
      startDate: row['startDate'] as string,
      maxWeek: row['maxWeek'] as number ?? 20,
      nodesPerDay: row['nodesPerDay'] as number ?? 12,
      timeJson: (row['timeJson'] as string) || DEFAULT_TIME_JSON,
      color: (row['color'] as string) || '#FF6750A4',
      isDefault: Number(row['isDefault']) === 1,
      smartConfigJson: (row['smartConfigJson'] as string) || '',
      createdAt: row['createdAt'] as number ?? Date.now(),
      periodTableId: rawPeriodTableId === null || rawPeriodTableId === undefined
        ? null : (rawPeriodTableId as number),
      preBindSnapshotJson: (row['preBindSnapshotJson'] as string) || '',
      reminderEnabled: row['reminderEnabled'] === undefined || row['reminderEnabled'] === null
        ? true : Number(row['reminderEnabled']) === 1,
      reminderOverride: rawReminderOverride === null || rawReminderOverride === undefined
        ? null : Number(rawReminderOverride) === 1,
      importSourceJson: (row['importSourceJson'] as string) || '',
      jwSchoolSourceJson: (row['jwSchoolSourceJson'] as string) || '',
      jwSchoolSourceVerified: Number(row['jwSchoolSourceVerified']) === 1
    });
  }

  /**
   * C2: 首次绑定(null → 非 null)时产出的新实体 — 兼容列不变,
   * 只写 periodTableId 并把绑定前的 {t,n,s} 三元组存进快照列。
   */
  static snapshotForBind(table: TimeTableEntity, targetId: number): TimeTableEntity {
    const snapshot: TimeTableEntity = new TimeTableEntity({
      id: table.id, name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
      nodesPerDay: table.nodesPerDay, timeJson: table.timeJson, color: table.color,
      isDefault: table.isDefault, smartConfigJson: table.smartConfigJson, createdAt: table.createdAt,
      periodTableId: targetId, preBindSnapshotJson: table.preBindSnapshotJson,
      reminderEnabled: table.reminderEnabled, reminderOverride: table.reminderOverride,
      importSourceJson: table.importSourceJson, jwSchoolSourceJson: table.jwSchoolSourceJson,
      jwSchoolSourceVerified: table.jwSchoolSourceVerified
    });
    snapshot.preBindSnapshotJson = JSON.stringify({
      t: table.timeJson,
      n: table.nodesPerDay,
      s: table.smartConfigJson
    });
    return snapshot;
  }

  /**
   * C2: 解绑(非 null → null)时的新实体 — 快照存在则恢复绑定前兼容列再清空;
   * 快照缺失(空/损坏)按原样解绑。
   */
  static restoredForUnbind(table: TimeTableEntity): TimeTableEntity {
    const restored: TimeTableEntity = new TimeTableEntity({
      id: table.id, name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
      nodesPerDay: table.nodesPerDay, timeJson: table.timeJson, color: table.color,
      isDefault: table.isDefault, smartConfigJson: table.smartConfigJson, createdAt: table.createdAt,
      periodTableId: null, preBindSnapshotJson: '',
      reminderEnabled: table.reminderEnabled, reminderOverride: table.reminderOverride,
      importSourceJson: table.importSourceJson, jwSchoolSourceJson: table.jwSchoolSourceJson,
      jwSchoolSourceVerified: table.jwSchoolSourceVerified
    });
    if (table.preBindSnapshotJson.trim() === '') return restored;
    let snapshot: Object;
    try {
      snapshot = JSON.parse(table.preBindSnapshotJson) as Object;
    } catch (e) {
      console.error('[TimeTableEntity] restoredForUnbind: broken snapshot ignored');
      return restored;
    }
    const bag: Record<string, Object> = snapshot as Record<string, Object>;
    const rawNodes: Object = bag['n'];
    const rawTime: Object = bag['t'];
    const rawSmart: Object = bag['s'];
    if (rawNodes !== undefined && rawNodes !== null) restored.nodesPerDay = rawNodes as number;
    if (rawTime !== undefined && rawTime !== null) restored.timeJson = rawTime as string;
    if (rawSmart !== undefined && rawSmart !== null) restored.smartConfigJson = rawSmart as string;
    return restored;
  }
}

// ─── CourseEntity (课程) ─────────────────────────────────────────────
// 来源: CourseEntity.kt (130 lines)
// 表名: courses
// 外键: tableId → time_tables(id) ON DELETE CASCADE

export class CourseEntity {
  id: number = 0;
  /** 课程组 ID — 同一门课的所有节次共享，编辑/删除时按此操作 */
  groupId: string = '';
  /** 所属课表 ID */
  tableId: number = 0;
  /** 课程名 */
  courseName: string = '';
  /** 教师 */
  teacher: string = '';
  /** 教室 */
  room: string = '';
  /** 备注 */
  note: string = '';
  /** 课程别名 (issue#26)。空串 = 处处显示原名。组级属性 */
  alias: string = '';
  /** 周几 1-7 (周一=1) */
  day: number = 1;
  /** 开始节次 (1-based, 1 = 第 1 节) */
  startNode: number = 1;
  /** 持续节数 (例如 2 节连上) */
  step: number = 1;
  /** 起始周 */
  startWeek: number = 1;
  /** 结束周 */
  endWeek: number = 16;
  /** 周次类型: 0=每周, 1=单周, 2=双周 */
  type: number = 0;
  /** type=3 的显式周集合, 逗号分隔升序周号; 空串 = 未设置 */
  selectedWeeks: string = '';
  /** 颜色 (ARGB Hex, 例如 "#FF6750A4") */
  color: string = '#FF6750A4';
  /** 颜色模式: 0=GROUP 组色, 1=AUTO 自动色, 2=CUSTOM 自定义色 */
  colorMode: number = 0;
  /** 是否自定义时间 (ownTime=true 时使用 startTime/endTime 而非节次) */
  ownTime: boolean = false;
  /** 本卡片是否勾选「非常规节次」(绑定边缘节次槽位) */
  isIrregularNode: boolean = false;
  /** 本卡片是否勾选「非常规时间」(startTime/endTime 为该卡覆盖值) */
  isIrregularTime: boolean = false;
  /** 自定义开始时间 (HH:mm) */
  startTime: string = '';
  /** 自定义结束时间 (HH:mm) */
  endTime: string = '';
  /** 学分 */
  credit: number = 0;
  /** 等级 */
  level: number = 0;
  /** 直接排定的具体日期 (yyyy-MM-dd)。null = 无 */
  fixedDate: string | null = null;

  constructor(init?: CourseInit) {
    if (init) {
      if (init.id !== undefined) this.id = init.id;
      if (init.groupId !== undefined) this.groupId = init.groupId;
      if (init.tableId !== undefined) this.tableId = init.tableId;
      if (init.courseName !== undefined) this.courseName = init.courseName;
      if (init.teacher !== undefined) this.teacher = init.teacher;
      if (init.room !== undefined) this.room = init.room;
      if (init.note !== undefined) this.note = init.note;
      if (init.alias !== undefined) this.alias = init.alias;
      if (init.day !== undefined) this.day = init.day;
      if (init.startNode !== undefined) this.startNode = init.startNode;
      if (init.step !== undefined) this.step = init.step;
      if (init.startWeek !== undefined) this.startWeek = init.startWeek;
      if (init.endWeek !== undefined) this.endWeek = init.endWeek;
      if (init.type !== undefined) this.type = init.type;
      if (init.selectedWeeks !== undefined) this.selectedWeeks = init.selectedWeeks;
      if (init.color !== undefined) this.color = init.color;
      if (init.colorMode !== undefined) this.colorMode = init.colorMode;
      if (init.ownTime !== undefined) this.ownTime = init.ownTime;
      if (init.isIrregularNode !== undefined) this.isIrregularNode = init.isIrregularNode;
      if (init.isIrregularTime !== undefined) this.isIrregularTime = init.isIrregularTime;
      if (init.startTime !== undefined) this.startTime = init.startTime;
      if (init.endTime !== undefined) this.endTime = init.endTime;
      if (init.credit !== undefined) this.credit = init.credit;
      if (init.level !== undefined) this.level = init.level;
      if (init.fixedDate !== undefined) this.fixedDate = init.fixedDate;
    }
  }

  // ── 实例方法 ──────────────────────────────────────

  /** 结束节次 (计算属性) */
  get endNode(): number { return this.startNode + this.step - 1; }

  /** 显式周集合; 未设置或全部非法返回 null。 */
  explicitWeeks(): Set<number> | null {
    const weeks: Set<number> | null = decodeSelectedWeeks(this.selectedWeeks);
    if (weeks === null) {
      return null;
    }
    const explicit: Set<number> = new Set<number>();
    for (const week of weeks) {
      if (week >= this.startWeek && week <= this.endWeek) {
        explicit.add(week);
      }
    }
    return explicit.size > 0 ? explicit : null;
  }

  /**
   * 第 week 周是否上这门课
   * 对齐 Android CourseEntity.inWeek (commit e46c3a889 已移除起止周强制纳入):
   *   - type=0 (每周): startWeek≤week≤endWeek 即 true
   *   - type=1 (单周): 奇数周
   *   - type=2 (双周): 偶数周
   *   - type=3 (按周次列实际指定的周): 区间内全部周
   *   - 其他非法 type: 按每周兜底, 不丢课
   */
  inWeek(week: number): boolean {
    if (week < this.startWeek || week > this.endWeek) return false;
    if (this.type === 3) {
      const explicit: Set<number> | null = this.explicitWeeks();
      if (explicit !== null) return explicit.has(week);
    }
    switch (this.type) {
      case 0: return true;
      case 1: return week % 2 === 1;
      case 2: return week % 2 === 0;
      case 3: return true;
      default: return true;
    }
  }

  /**
   * "第 3-4 节" 或 "18:30-20:55" — 等同 Kotlin nodeString(context)
   *
   * 默认走 Android 同键 course_node_format ("第%1$s节", CourseEntity.kt:152-160):
   * 参数是 "start-end" 区间字符串, 替换 %1$s。course_node_range 是鸿蒙独有旧键,
   * 不再作默认。传入非空 nodeRangeFmt 时按传入值走 (%d-%d 双替换)。
   * 资源不可用时返回空串。
   * @param nodeRangeFmt 节点范围格式, 默认空串表示走资源 course_node_format
   * @param timeRangeFmt 时间范围格式, 默认 "%s-%s" (纯格式代码, 非文案)
   */
  nodeString(nodeRangeFmt: string = '', timeRangeFmt: string = '%s-%s'): string {
    if (this.ownTime && this.startTime.trim() !== '' && this.endTime.trim() !== '') {
      return timeRangeFmt.replace('%s', this.startTime).replace('%s', this.endTime);
    }
    if (nodeRangeFmt !== '') {
      return nodeRangeFmt.replace('%d', String(this.startNode)).replace('%d', String(this.endNode));
    }
    // kt:157-159 — getString(course_node_format, "$startNode-${startNode + step - 1}")
    return resText('course_node_format').replace('%1$s', `${this.startNode}-${this.endNode}`);
  }

  /**
   * "3-4节" 或 "18:30-20:55" — 等同 Kotlin shortNodeString(context)
   *
   * 默认走 Android 同键 course_period_range ("%1$d-%2$d节", CourseEntity.kt:163-171):
   * 两个数字参数分别替换 %1$d / %2$d。short_node_range 是鸿蒙独有旧键, 不再作默认。
   * @param nodeRangeFmt 节点范围格式, 默认空串表示走资源 course_period_range
   * @param timeRangeFmt 时间范围格式, 默认 "%s-%s" (纯格式代码, 非文案)
   */
  shortNodeString(nodeRangeFmt: string = '', timeRangeFmt: string = '%s-%s'): string {
    if (this.ownTime && this.startTime.trim() !== '' && this.endTime.trim() !== '') {
      return timeRangeFmt.replace('%s', this.startTime).replace('%s', this.endTime);
    }
    if (nodeRangeFmt !== '') {
      return nodeRangeFmt.replace('%d', String(this.startNode)).replace('%d', String(this.endNode));
    }
    // kt:168-170 — getString(course_period_range, startNode, startNode + step - 1)
    return resText('course_period_range')
      .replace('%1$d', String(this.startNode))
      .replace('%2$d', String(this.endNode));
  }

  /**
   * ownTime=true 的课根据时间表反算等效 startNode/step，
   * 使其在网格中正确定位。ownTime=false 的课原样返回。
   *
   * 等同 Kotlin CourseEntity.normalizeNode(timeJson)
   * 内部调用 timeToNode() (等同 Kotlin TimeTableUtils.timeToNode)
   */
  normalizeNode(timeJson: string): CourseEntity {
    // 边缘槽位卡的网格位置 = 槽位编号本身, 禁止按时间重映射
    if (this.isIrregularNode) return this;
    if (!this.ownTime || this.startTime.trim() === '' || this.endTime.trim() === '') return this;
    const mapped = timeToNode(this.startTime, this.endTime, timeJson);
    if (!mapped) return this;
    const c = new CourseEntity({
      id: this.id, groupId: this.groupId, tableId: this.tableId,
      courseName: this.courseName, teacher: this.teacher, room: this.room,
      note: this.note, alias: this.alias, day: this.day, startNode: this.startNode, step: this.step,
      startWeek: this.startWeek, endWeek: this.endWeek, type: this.type,
      selectedWeeks: this.selectedWeeks,
      color: this.color, colorMode: this.colorMode, ownTime: this.ownTime,
      isIrregularNode: this.isIrregularNode, isIrregularTime: this.isIrregularTime,
      startTime: this.startTime,
      endTime: this.endTime, credit: this.credit, level: this.level, fixedDate: this.fixedDate
    });
    c.startNode = mapped[0];
    c.step = mapped[1];
    return c;
  }

  // ── 静态工厂 ──────────────────────────────────────

  /** 从关系型数据库行构造 (SQLite INTEGER → number, TEXT → string, REAL → number) */
  static fromRow(row: Record<string, Object>): CourseEntity {
    const rawFixedDate: Object = row['fixedDate'];
    return new CourseEntity({
      id: row['id'] as number,
      groupId: (row['groupId'] as string) || '',
      tableId: row['tableId'] as number,
      courseName: (row['courseName'] as string) || '',
      teacher: (row['teacher'] as string) || '',
      room: (row['room'] as string) || '',
      note: (row['note'] as string) || '',
      alias: (row['alias'] as string) || '',
      day: row['day'] as number ?? 1,
      startNode: row['startNode'] as number ?? 1,
      step: row['step'] as number ?? 1,
      startWeek: row['startWeek'] as number ?? 1,
      endWeek: row['endWeek'] as number ?? 16,
      type: (row['type'] as number) ?? 0,
      selectedWeeks: (row['selectedWeeks'] as string) || '',
      color: (row['color'] as string) || '#FF6750A4',
      colorMode: (row['colorMode'] as number) ?? 0,
      ownTime: Number(row['ownTime']) === 1,
      isIrregularNode: Number(row['isIrregularNode']) === 1,
      isIrregularTime: Number(row['isIrregularTime']) === 1,
      startTime: (row['startTime'] as string) || '',
      endTime: (row['endTime'] as string) || '',
      credit: (row['credit'] as number) ?? 0,
      level: (row['level'] as number) ?? 0,
      fixedDate: rawFixedDate === null || rawFixedDate === undefined
        ? null : (rawFixedDate as string)
    });
  }
}

/** 把周集合编码为存储串: 去重、升序、逗号分隔; 空集合返回空串。 */
export function encodeSelectedWeeks(weeks: Set<number>): string {
  const values: number[] = [];
  for (const week of weeks) {
    if (week > 0 && !values.includes(week)) {
      values.push(week);
    }
  }
  values.sort((a: number, b: number): number => a - b);
  return values.join(',');
}

/** 解码存储串为周集合; 空串或无有效项返回 null。 */
export function decodeSelectedWeeks(raw: string): Set<number> | null {
  if (raw.trim() === '') {
    return null;
  }
  const weeks: Set<number> = new Set<number>();
  for (const item of raw.split(',')) {
    const week: number = Number(item.trim());
    if (!Number.isNaN(week) && week > 0) {
      weeks.add(week);
    }
  }
  return weeks.size > 0 ? weeks : null;
}

// ─── BreakOption (课间休息模板) ──────────────────────────────────────
// 来源: SmartPeriodConfig.kt BreakOption data class (lines 91-101)

export class BreakOption {
  /** 该 break 的分钟数 */
  minutes: number = 0;
  /** true=大课间, false=小课间 (仅用于颜色/标签展示) */
  isLong: boolean = false;
  /** 用户自定义名称 (可选), 默认 null */
  label: string | null = null;

  constructor(init?: BreakOptionInit) {
    if (init) {
      if (init.minutes !== undefined) this.minutes = init.minutes;
      if (init.isLong !== undefined) this.isLong = init.isLong;
      if (init.label !== undefined) this.label = init.label;
    }
  }

  /**
   * 展示标签 — 等同 Kotlin BreakOption.displayLabel(index)
   * @param index break 在列表中的序号
   */
  displayLabel(index: number): string {
    if (this.label !== null && this.label.trim() !== '') return this.label;
    const prefix = this.isLong ? '大课间' : '小课间';
    return `${prefix} ${this.minutes} 分钟`;
  }
}

// ─── DurationOption (时长分组模板) ──────────────────────────────────
// 来源: SmartPeriodConfig.kt DurationOption data class (1:1)

export class DurationOption {
  /** 该分组的分钟数 */
  minutes: number = 0;
  /** true=长课时, false=短课时 (仅用于颜色/标签展示) */
  isLong: boolean = false;
  /** 用户自定义名称 (可选), 默认 null */
  label: string | null = null;

  constructor(init?: DurationOptionInit) {
    if (init) {
      if (init.minutes !== undefined) this.minutes = init.minutes;
      if (init.isLong !== undefined) this.isLong = init.isLong;
      if (init.label !== undefined) this.label = init.label;
    }
  }

  /**
   * 展示标签 — 等同 Kotlin DurationOption.displayLabel(index)
   * @param index 分组在列表中的序号
   */
  displayLabel(index: number): string {
    if (this.label !== null && this.label.trim() !== '') return this.label;
    const prefix = this.isLong ? '长课时' : '短课时';
    return `${prefix} ${this.minutes} 分钟`;
  }
}

// ─── SmartPeriodConfig (智慧节次配置) ────────────────────────────────
// 来源: SmartPeriodConfig.kt (lines 22-83)
//
// 用户输入:
//   - periodMinutes (a)   每节时长
//   - totalPeriods  (N)   总节数
//   - startTime           第一节开始时间 "HH:mm"
//   - breaks              break 模板列表
//   - transitionAssignments  每个 transition 选哪个 break 索引
//                             null = 默认 0 分钟（连续）, 长度 = N - 1
//
// 推导:
//   第 i 节开始时间 = startTime + i × periodMinutes + Σbreaks_before_i
//   transition i 表示第 i 节与第 i+1 节之间的课间

export class SmartPeriodConfig {
  startTime: string = '08:00';
  periodMinutes: number = 45;
  totalPeriods: number = 12;
  breaks: BreakOption[] = [];
  transitionAssignments: (number | null)[] = [];
  /** 每节时长分组 (Android durations): 未指派的节用主时长 periodMinutes */
  durations: DurationOption[] = [];
  /** 逐节时长分组指派 (Android periodAssignments): null/越界 = 用主时长 */
  periodAssignments: (number | null)[] = [];

  constructor(init?: SmartPeriodConfigInit) {
    if (init) {
      // 手动赋值以保证 breaks 是 BreakOption 实例
      if (init.startTime !== undefined) this.startTime = init.startTime;
      if (init.periodMinutes !== undefined) this.periodMinutes = init.periodMinutes;
      if (init.totalPeriods !== undefined) this.totalPeriods = init.totalPeriods;
      if (init.breaks) this.breaks = init.breaks.map(b => new BreakOption(b));
      if (init.transitionAssignments) this.transitionAssignments = init.transitionAssignments;
      if (init.durations) this.durations = init.durations.map(d => new DurationOption(d));
      if (init.periodAssignments) this.periodAssignments = init.periodAssignments;
    }
  }

  /** 从 JSON 字符串反序列化 */
  static fromJson(json: string): SmartPeriodConfig | null {
    try {
      const raw = JSON.parse(json) as SmartPeriodConfigInit;
      return new SmartPeriodConfig(raw);
    } catch (e) {
      console.error('ScheduleData: SmartPeriodConfig.fromJson failed', e);
      return null;
    }
  }

  /** 序列化为 JSON 字符串 */
  toJson(): string {
    return JSON.stringify({
      startTime: this.startTime,
      periodMinutes: this.periodMinutes,
      totalPeriods: this.totalPeriods,
      breaks: this.breaks,
      transitionAssignments: this.transitionAssignments,
      durations: this.durations,
      periodAssignments: this.periodAssignments
    });
  }

  /**
   * 取每个 period 的 duration 索引 (带范围保护 + 默认填充)。
   * null 或越界表示使用主课程时长 [periodMinutes]。
   * 等同 Kotlin SmartPeriodConfig.effectivePeriodAssignments()
   */
  effectivePeriodAssignments(): (number | null)[] {
    const capped: number =
      Math.min(Math.max(this.totalPeriods, 0), SmartPeriodConfig.MAX_PERIODS_PER_DAY);
    const base: (number | null)[] = this.periodAssignments.slice(0, capped);
    const mapped: (number | null)[] = base.map((v: number | null): number | null =>
      (v !== null && v >= 0 && v < this.durations.length) ? v : null
    );
    const deficit: number = capped - mapped.length;
    if (deficit > 0) {
      return mapped.concat(Array(deficit).fill(null));
    }
    return mapped;
  }

  /** 每个 period 的实际分钟数, 未分配时使用主课程时长 (Kotlin effectivePeriodMinutes) */
  effectivePeriodMinutes(): number[] {
    return this.effectivePeriodAssignments().map((index: number | null): number => {
      if (index !== null && index >= 0 && index < this.durations.length) {
        return this.durations[index].minutes;
      }
      return this.periodMinutes;
    });
  }

  /**
   * 校验先行 — 持久化钟点与手动编辑器都止于 23:59 (Kotlin validationError)。
   * 用直接检查 assignments 的方式, 坏的导入计数/时长不会溢出或撑爆预览。
   */
  validationError(): number | null {
    if (this.startMinute() === null) {
      return SmartPeriodConfig.SPV_START_TIME;
    }
    if (this.totalPeriods < 1 || this.totalPeriods > SmartPeriodConfig.MAX_PERIODS_PER_DAY) {
      return SmartPeriodConfig.SPV_PERIOD_COUNT;
    }
    let badDuration: boolean = this.periodMinutes < 1;
    for (const d of this.durations) {
      if (d.minutes < 1) {
        badDuration = true;
      }
    }
    for (const b of this.breaks) {
      if (b.minutes < 0) {
        badDuration = true;
      }
    }
    if (badDuration) {
      return SmartPeriodConfig.SPV_DURATION;
    }
    // 直接逐节累加, 任一节结束越过 23:59 即拒绝 (防溢出/防无限预览)
    let minute: number = this.startMinute() as number;
    for (let index = 0; index < this.totalPeriods; index++) {
      const assign: number | null = index < this.periodAssignments.length
        ? this.periodAssignments[index] : null;
      let duration: number = this.periodMinutes;
      if (assign !== null && assign >= 0 && assign < this.durations.length) {
        duration = this.durations[assign].minutes;
      }
      minute += duration;
      if (minute > SmartPeriodConfig.LAST_MINUTE_OF_DAY) {
        return SmartPeriodConfig.SPV_EXCEEDS_DAY;
      }
      if (index < this.totalPeriods - 1) {
        const tAssign: number | null = index < this.transitionAssignments.length
          ? this.transitionAssignments[index] : null;
        let tMinutes: number = 0;
        if (tAssign !== null && tAssign >= 0 && tAssign < this.breaks.length) {
          tMinutes = this.breaks[tAssign].minutes;
        }
        minute += tMinutes;
      }
    }
    return null;
  }

  /**
   * 取每个 transition 的 break 索引（带范围保护 + 默认填充）
   *
   * 长度 = max(0, totalPeriods - 1)
   * 未填的位置默认 null（即 0 分钟连续）
   *
   * 等同 Kotlin SmartPeriodConfig.effectiveAssignments()
   */
  effectiveAssignments(): (number | null)[] {
    // Android: n = (totalPeriods.coerceIn(0, MAX_PERIODS_PER_DAY) - 1).coerceAtLeast(0)
    const capped: number = Math.min(Math.max(this.totalPeriods, 0), SmartPeriodConfig.MAX_PERIODS_PER_DAY);
    const n: number = Math.max(0, capped - 1);
    const base = this.transitionAssignments.slice(0, n);
    const padded = base.map(v =>
      (v !== null && v >= 0 && v < this.breaks.length) ? v : null
    );
    // 补齐不足的部分
    const deficit = n - padded.length;
    if (deficit > 0) {
      return padded.concat(Array(deficit).fill(null));
    }
    return padded;
  }

  /**
   * 推导所有 transition 的实际分钟数
   * 默认（null 或越界）= 0 分钟
   *
   * 等同 Kotlin SmartPeriodConfig.effectiveTransitionMinutes()
   */
  effectiveTransitionMinutes(): number[] {
    const assigns = this.effectiveAssignments();
    return assigns.map(v => {
      if (v !== null && v >= 0 && v < this.breaks.length) {
        return this.breaks[v].minutes;
      }
      return 0;
    });
  }

  /**
   * 推导节次（不含 transition，仅节本身）
   *
   * 等同 Kotlin SmartPeriodConfig.derive()
   * 返回 TimeSlotRow[] 供 UI 渲染使用
   */
  derive(): TimeSlotRow[] {
    // Kotlin derive: 非法配置不生成或截断作息
    if (this.validationError() !== null) {
      return [];
    }
    const rows: TimeSlotRow[] = [];
    const transMins = this.effectiveTransitionMinutes();
    const startParts: [number, number] | null = this.parseStart();
    if (startParts === null) {
      return [];
    }
    const h0 = startParts[0];
    const m0 = startParts[1];

    let curH = h0;
    let curM = m0;

    for (let i = 0; i < this.totalPeriods; i++) {
      const startStr = `${String(curH).padStart(2, '0')}:${String(curM).padStart(2, '0')}`;

      curM += this.periodMinutes;
      curH += Math.floor(curM / 60);
      curM %= 60;

      const endStr = `${String(curH).padStart(2, '0')}:${String(curM).padStart(2, '0')}`;

      rows.push(new TimeSlotRow(i + 1, startStr, endStr));

      // 在当前节之后累加 transition（如果存在）
      if (i < transMins.length) {
        curM += transMins[i];
        curH += Math.floor(curM / 60);
        curM %= 60;
      }
    }

    return rows;
  }

  /**
   * 解析 startTime "HH:mm" → [hour, minute]
   * 等同 Kotlin SmartPeriodConfig.parseStart()
   */
  private parseStart(): [number, number] | null {
    const parts = this.startTime.split(':');
    if (parts.length === 2 && parts[0].length === 2 && parts[1].length === 2
      && /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(this.startTime)) {
      const h = parseInt(parts[0], 10);
      const m = parseInt(parts[1], 10);
      if (!isNaN(h) && !isNaN(m)) return [h, m];
    }
    return null;
  }

  /** Kotlin startMinute(): 非法 startTime → null */
  private startMinute(): number | null {
    const parts: [number, number] | null = this.parseStart();
    return parts !== null ? parts[0] * 60 + parts[1] : null;
  }

  static LAST_MINUTE_OF_DAY: number = 23 * 60 + 59;
  static MAX_PERIODS_PER_DAY: number = SmartPeriodConfig.LAST_MINUTE_OF_DAY;
  static SPV_START_TIME: number = 0;
  static SPV_PERIOD_COUNT: number = 1;
  static SPV_DURATION: number = 2;
  static SPV_EXCEEDS_DAY: number = 3;
}

/** 删一个时长分组后重映射逐节指派 (Android SmartPeriodConfig.kt:166-179 文件级函数) */
export function remapDurationAssignmentsAfterDeletion(
  assignments: (number | null)[], deletedIndex: number): (number | null)[] {
  return assignments.map((value: number | null): number | null => {
    if (value === deletedIndex) {
      return null;
    }
    if (value !== null && value > deletedIndex) {
      return value - 1;
    }
    return value;
  });
}

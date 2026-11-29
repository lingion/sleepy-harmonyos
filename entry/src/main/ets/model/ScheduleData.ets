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
  constructor(node: number = 0, start: string = '', end: string = '') {
    this.node = node;
    this.start = start;
    this.end = end;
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
 * 课程卡片背景色算法 (等同 Kotlin pickCourseColor)
 *
 * - 用户自定义颜色 (非默认 #FF6750A4) → 取 RGB 部分
 * - 否则用 golden-ratio hue 生成 stable pastel 色
 */
export function pickCourseColor(course: CourseEntity, isDark: boolean, colorless: boolean = false, neutralColor: string = ''): string {
  const userColor = course.color;
  if (userColor && userColor !== '#FF6750A4' && /^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$/.test(userColor)) {
    // ARGB → RGB: strip alpha prefix（对应 hasCustomColor: 自定义色优先，colorless 不覆盖）
    return `#${userColor.slice(userColor.length - 6)}`;
  }
  // colorless → 中性灰 surfaceVariant（对应 pickCourseColorCompose: colorless 返回 neutralColor）
  if (colorless) return neutralColor;
  // golden-ratio hue from groupId (same course → same color across time blocks)
  // Java String.hashCode() 可为负 — Android 原式 ((groupId.hashCode()*137.508f)%360f+360f)%360f
  // 靠双 % 折回正角,不能取 abs(负 hash 会得到不同色相)
  const gid = course.groupId || String(course.id);
  let hash = 0;
  for (let i = 0; i < gid.length; i++) {
    hash = ((hash << 5) - hash + gid.charCodeAt(i)) | 0;
  }
  // JS % 与 Java % 同为保号取余 → 直接复刻原式
  const hue = ((hash * 137.508) % 360 + 360) % 360;
  const s = isDark ? 0.40 : 0.55;
  const l = isDark ? 0.28 : 0.82;
  return hslToHex(hue, s, l);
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
}

interface CourseInit {
  id?: number;
  groupId?: string;
  tableId?: number;
  courseName?: string;
  teacher?: string;
  room?: string;
  note?: string;
  day?: number;
  startNode?: number;
  step?: number;
  startWeek?: number;
  endWeek?: number;
  type?: number;
  color?: string;
  ownTime?: boolean;
  startTime?: string;
  endTime?: string;
  credit?: number;
  level?: number;
}

interface BreakOptionInit {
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
    }
  }

  /** 从关系型数据库行构造 (SQLite INTEGER → number, TEXT → string) */
  static fromRow(row: Record<string, Object>): TimeTableEntity {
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
      createdAt: row['createdAt'] as number ?? Date.now()
    });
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
  /** 颜色 (ARGB Hex, 例如 "#FF6750A4") */
  color: string = '#FF6750A4';
  /** 是否自定义时间 (ownTime=true 时使用 startTime/endTime 而非节次) */
  ownTime: boolean = false;
  /** 自定义开始时间 (HH:mm) */
  startTime: string = '';
  /** 自定义结束时间 (HH:mm) */
  endTime: string = '';
  /** 学分 */
  credit: number = 0;
  /** 等级 */
  level: number = 0;

  constructor(init?: CourseInit) {
    if (init) {
      if (init.id !== undefined) this.id = init.id;
      if (init.groupId !== undefined) this.groupId = init.groupId;
      if (init.tableId !== undefined) this.tableId = init.tableId;
      if (init.courseName !== undefined) this.courseName = init.courseName;
      if (init.teacher !== undefined) this.teacher = init.teacher;
      if (init.room !== undefined) this.room = init.room;
      if (init.note !== undefined) this.note = init.note;
      if (init.day !== undefined) this.day = init.day;
      if (init.startNode !== undefined) this.startNode = init.startNode;
      if (init.step !== undefined) this.step = init.step;
      if (init.startWeek !== undefined) this.startWeek = init.startWeek;
      if (init.endWeek !== undefined) this.endWeek = init.endWeek;
      if (init.type !== undefined) this.type = init.type;
      if (init.color !== undefined) this.color = init.color;
      if (init.ownTime !== undefined) this.ownTime = init.ownTime;
      if (init.startTime !== undefined) this.startTime = init.startTime;
      if (init.endTime !== undefined) this.endTime = init.endTime;
      if (init.credit !== undefined) this.credit = init.credit;
      if (init.level !== undefined) this.level = init.level;
    }
  }

  // ── 实例方法 ──────────────────────────────────────

  /** 结束节次 (计算属性) */
  get endNode(): number { return this.startNode + this.step - 1; }

  /**
   * 第 week 周是否上这门课
   * 完全保留原 Kotlin inWeek() 算法:
   *   - type=0 (每周): startWeek≤week≤endWeek 即 true
   *   - type=1 (单周): 奇数周 OR 边界周
   *   - type=2 (双周): 偶数周 OR 边界周
   */
  inWeek(week: number): boolean {
    if (week < this.startWeek || week > this.endWeek) return false;
    switch (this.type) {
      case 0: return true;
      case 1: return week % 2 === 1 || week === this.startWeek || week === this.endWeek;
      case 2: return week % 2 === 0 || week === this.startWeek || week === this.endWeek;
      default: return true;
    }
  }

  /**
   * "第 3-4 节" 或 "18:30-20:55" — 等同 Kotlin nodeString(context)
   *
   * 在 ArkTS 中，资源字符串不适合在 model 层直接使用，改为参数化格式。
   * @param nodeRangeFmt 节点范围格式，默认 "第%d-%d节"
   * @param timeRangeFmt 时间范围格式，默认 "%s-%s"
   */
  nodeString(nodeRangeFmt: string = '第%d-%d节', timeRangeFmt: string = '%s-%s'): string {
    if (this.ownTime && this.startTime.trim() !== '' && this.endTime.trim() !== '') {
      return timeRangeFmt.replace('%s', this.startTime).replace('%s', this.endTime);
    }
    return nodeRangeFmt.replace('%d', String(this.startNode)).replace('%d', String(this.endNode));
  }

  /**
   * "3-4节" 或 "18:30-20:55" — 等同 Kotlin shortNodeString(context)
   *
   * @param nodeRangeFmt 节点范围格式，默认 "%d-%d节"
   * @param timeRangeFmt 时间范围格式，默认 "%s-%s"
   */
  shortNodeString(nodeRangeFmt: string = '%d-%d节', timeRangeFmt: string = '%s-%s'): string {
    if (this.ownTime && this.startTime.trim() !== '' && this.endTime.trim() !== '') {
      return timeRangeFmt.replace('%s', this.startTime).replace('%s', this.endTime);
    }
    return nodeRangeFmt.replace('%d', String(this.startNode)).replace('%d', String(this.endNode));
  }

  /**
   * ownTime=true 的课根据时间表反算等效 startNode/step，
   * 使其在网格中正确定位。ownTime=false 的课原样返回。
   *
   * 等同 Kotlin CourseEntity.normalizeNode(timeJson)
   * 内部调用 timeToNode() (等同 Kotlin TimeTableUtils.timeToNode)
   */
  normalizeNode(timeJson: string): CourseEntity {
    if (!this.ownTime || this.startTime.trim() === '' || this.endTime.trim() === '') return this;
    const mapped = timeToNode(this.startTime, this.endTime, timeJson);
    if (!mapped) return this;
    const c = new CourseEntity({
      id: this.id, groupId: this.groupId, tableId: this.tableId,
      courseName: this.courseName, teacher: this.teacher, room: this.room,
      note: this.note, day: this.day, startNode: this.startNode, step: this.step,
      startWeek: this.startWeek, endWeek: this.endWeek, type: this.type,
      color: this.color, ownTime: this.ownTime, startTime: this.startTime,
      endTime: this.endTime, credit: this.credit, level: this.level
    });
    c.startNode = mapped[0];
    c.step = mapped[1];
    return c;
  }

  // ── 静态工厂 ──────────────────────────────────────

  /** 从关系型数据库行构造 (SQLite INTEGER → number, TEXT → string, REAL → number) */
  static fromRow(row: Record<string, Object>): CourseEntity {
    return new CourseEntity({
      id: row['id'] as number,
      groupId: (row['groupId'] as string) || '',
      tableId: row['tableId'] as number,
      courseName: (row['courseName'] as string) || '',
      teacher: (row['teacher'] as string) || '',
      room: (row['room'] as string) || '',
      note: (row['note'] as string) || '',
      day: row['day'] as number ?? 1,
      startNode: row['startNode'] as number ?? 1,
      step: row['step'] as number ?? 1,
      startWeek: row['startWeek'] as number ?? 1,
      endWeek: row['endWeek'] as number ?? 16,
      type: (row['type'] as number) ?? 0,
      color: (row['color'] as string) || '#FF6750A4',
      ownTime: Number(row['ownTime']) === 1,
      startTime: (row['startTime'] as string) || '',
      endTime: (row['endTime'] as string) || '',
      credit: (row['credit'] as number) ?? 0,
      level: (row['level'] as number) ?? 0
    });
  }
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

  constructor(init?: SmartPeriodConfigInit) {
    if (init) {
      // 手动赋值以保证 breaks 是 BreakOption 实例
      if (init.startTime !== undefined) this.startTime = init.startTime;
      if (init.periodMinutes !== undefined) this.periodMinutes = init.periodMinutes;
      if (init.totalPeriods !== undefined) this.totalPeriods = init.totalPeriods;
      if (init.breaks) this.breaks = init.breaks.map(b => new BreakOption(b));
      if (init.transitionAssignments) this.transitionAssignments = init.transitionAssignments;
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
      transitionAssignments: this.transitionAssignments
    });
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
    const n = Math.max(0, this.totalPeriods - 1);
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
    const rows: TimeSlotRow[] = [];
    const transMins = this.effectiveTransitionMinutes();
    const startParts = this.parseStart();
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
  private parseStart(): [number, number] {
    const parts = this.startTime.split(':');
    if (parts.length === 2) {
      const h = parseInt(parts[0], 10);
      const m = parseInt(parts[1], 10);
      if (!isNaN(h) && !isNaN(m)) return [h, m];
    }
    return [8, 0];
  }
}
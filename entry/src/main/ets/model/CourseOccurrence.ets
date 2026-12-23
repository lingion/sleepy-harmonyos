/**
 * CourseOccurrence — 单次课 (occurrence) 模型, 1:1 移植自 Android
 * util/CourseOccurrence.kt (99L) 五函数 + 保存管线所需的冲突明细
 * (对齐 util/ConflictDetailReporter.kt, 无调休退化)。
 *
 * 日期口径: Android 用 java.time.LocalDate; 鸿蒙端一律用 'YYYY-MM-DD' 字符串
 * (内部经 DateUtils.currentWeek/dateOfWeek 与 Date 互转)。日期字符串均为本地
 * 日历日, 排序按字典序 = 时间序 (ISO 零填充)。
 *
 * 平台差异 (Android 有、鸿蒙端没有的基础设施):
 *   - 调休映射 (HolidayTransferEntry / HolidayTransferOps): 已在 utils/
 *     HolidayTransferOps.ets 1:1 移植; resolve/dates/conflictDetails 与
 *     Android 同样接收 transfers 参数 (Kotlin CourseOccurrence.kt:49-98)。
 *   - TimeSlotRow.edgeClass (非常规槽位标记): timeJson round-trip 已保留 edge
 *     标记 (utils/TimeTableUtils.ets parse/build), 标准域判定按 1..maxContiguousFromOne。
 *
 * ArkTS 约束: 无 TS enum (常量), 无 regex 字面量, 无嵌套函数声明, 无展开/
 * 解构参数, 无索引签名 (用 Map), 无未类型化对象字面量, catch 走 BusinessError。
 */
import { BusinessError } from '@kit.BasicServicesKit';
import { Context } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity, NodeTime } from './ScheduleData';
import { currentWeek, semesterStatus, SemesterStatus, dateOfWeek } from '../utils/DateUtils';
import { effectiveCourseTime } from '../utils/TimeTableUtils';
import { prefsContextOrNull } from '../utils/AppPrefs';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';

/** Identifies the stored occurrence, independently of its projected day/node. */
export class CourseOccurrence {
  course: CourseEntity;
  /** 'YYYY-MM-DD' — 库里行的实际授课日 (fixedDate 直取 / 周网格投影日) */
  sourceDate: string;
  /** 'YYYY-MM-DD' — 用户看到的展示日 */
  displayDate: string;

  constructor(course: CourseEntity, sourceDate: string, displayDate: string) {
    this.course = course;
    this.sourceDate = sourceDate;
    this.displayDate = displayDate;
  }
}

// ─── 日期助手 (私有) ─────────────────────────────────────────────

/** 'YYYY-MM-DD' → 本地日历日 Date; 非法输入抛错 (对齐 Kotlin LocalDate.parse)。 */
function isoToDate(value: string): Date {
  const parts: string[] = value.split('-');
  if (parts.length === 3 && parts[0].length === 4 && parts[1].length === 2 && parts[2].length === 2) {
    const y: number = Number(parts[0]);
    const m: number = Number(parts[1]);
    const d: number = Number(parts[2]);
    if (!Number.isNaN(y) && !Number.isNaN(m) && !Number.isNaN(d)) {
      return new Date(y, m - 1, d);
    }
  }
  throw new Error(`invalid date: ${value}`);
}

/** Date → 'YYYY-MM-DD' (本地日历日, 零填充)。 */
function dateToIso(d: Date): string {
  const y: string = String(d.getFullYear());
  const m: string = String(d.getMonth() + 1).padStart(2, '0');
  const day: string = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

/** 'YYYY-MM-DD' → 周几 (1=周一..7=周日)。 */
function isoDayOfWeek(value: string): number {
  const d: Date = isoToDate(value);
  const js: number = d.getDay();
  return js === 0 ? 7 : js;
}

// ─── 实体复制 / 相等 / 分组键 ───────────────────────────────────

/** CourseEntity 全字段复制 (对齐 Kotlin data class copy() 无参覆盖)。 */
export function copyCourse(c: CourseEntity): CourseEntity {
  const copy: CourseEntity = new CourseEntity();
  copy.id = c.id;
  copy.groupId = c.groupId;
  copy.tableId = c.tableId;
  copy.courseName = c.courseName;
  copy.teacher = c.teacher;
  copy.room = c.room;
  copy.note = c.note;
  copy.alias = c.alias;
  copy.day = c.day;
  copy.startNode = c.startNode;
  copy.step = c.step;
  copy.startWeek = c.startWeek;
  copy.endWeek = c.endWeek;
  copy.type = c.type;
  copy.selectedWeeks = c.selectedWeeks;
  copy.color = c.color;
  copy.colorMode = c.colorMode;
  copy.ownTime = c.ownTime;
  copy.isIrregularNode = c.isIrregularNode;
  copy.isIrregularTime = c.isIrregularTime;
  copy.startTime = c.startTime;
  copy.endTime = c.endTime;
  copy.credit = c.credit;
  copy.level = c.level;
  copy.fixedDate = c.fixedDate;
  return copy;
}

/** 全字段逐值相等 (对齐 Kotlin data class equals, 含 id)。 */
export function entitiesEqual(a: CourseEntity, b: CourseEntity): boolean {
  return a.id === b.id
    && a.groupId === b.groupId
    && a.tableId === b.tableId
    && a.courseName === b.courseName
    && a.teacher === b.teacher
    && a.room === b.room
    && a.note === b.note
    && a.alias === b.alias
    && a.day === b.day
    && a.startNode === b.startNode
    && a.step === b.step
    && a.startWeek === b.startWeek
    && a.endWeek === b.endWeek
    && a.type === b.type
    && a.selectedWeeks === b.selectedWeeks
    && a.color === b.color
    && a.colorMode === b.colorMode
    && a.ownTime === b.ownTime
    && a.isIrregularNode === b.isIrregularNode
    && a.isIrregularTime === b.isIrregularTime
    && a.startTime === b.startTime
    && a.endTime === b.endTime
    && a.credit === b.credit
    && a.level === b.level
    && a.fixedDate === b.fixedDate;
}

/** 合并分桶键: 除 id / startWeek / endWeek / type 外全部字段。 */
function mergeKeyEx(c: CourseEntity): string {
  return [
    c.groupId, c.tableId, c.courseName, c.teacher, c.room, c.note, c.alias,
    c.day, c.startNode, c.step, c.color, c.colorMode, c.ownTime,
    c.isIrregularNode, c.isIrregularTime, c.startTime, c.endTime,
    c.credit, c.level, c.fixedDate, c.selectedWeeks
  ].join('|');
}

/** [startWeek..endWeek] 区间内 inWeek 实际命中的周列表 (对齐 Kotlin range.filter(inWeek))。 */
function actualWeeks(c: CourseEntity): number[] {
  const weeks: number[] = [];
  for (let w: number = c.startWeek; w <= c.endWeek; w++) {
    if (c.inWeek(w)) {
      weeks.push(w);
    }
  }
  return weeks;
}

/** 升序数字数组相等。 */
function sortedArraysEqual(a: number[], b: number[]): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i: number = 0; i < a.length; i++) {
    if (a[i] !== b[i]) {
      return false;
    }
  }
  return true;
}

// ─── mergeMatchingRows 的单对合并 (模块级, 禁嵌套函数) ──────────

/**
 * 尝试把同组两行合成一行; 合不了一行返回 null。
 * 对齐 Kotlin merge(left, right) (CourseOccurrence.kt:21-32)。
 */
function tryMergeRows(left: CourseEntity, right: CourseEntity): CourseEntity | null {
  const leftWeeks: number[] = actualWeeks(left);
  const rightWeeks: number[] = actualWeeks(right);
  // Do not silently remove duplicate occurrences or repair malformed empty rows.
  const rightSet: Set<number> = new Set<number>(rightWeeks);
  if (leftWeeks.length === 0 || rightWeeks.length === 0) {
    return null;
  }
  for (const w of leftWeeks) {
    if (rightSet.has(w)) {
      return null;
  }
  }
  const union: number[] = leftWeeks.concat(rightWeeks).sort((a: number, b: number): number => a - b);
  // retained = id 较小一行 (id=0 视为最大); 平局取 left (Kotlin minBy 首最小)。
  let retained: CourseEntity = left;
  const leftEff: number = left.id > 0 ? left.id : Number.MAX_SAFE_INTEGER;
  const rightEff: number = right.id > 0 ? right.id : Number.MAX_SAFE_INTEGER;
  if (rightEff < leftEff) {
    retained = right;
  }
  const candidate: CourseEntity = copyCourse(retained);
  candidate.startWeek = Math.min(left.startWeek, right.startWeek);
  candidate.endWeek = Math.max(left.endWeek, right.endWeek);
  // 依 [retained.type, 0, 1, 2] 去重顺序试 type: 第一个使 candidate 区间重新
  // 过滤 inWeek 后恰好等于两侧命中周并集的 type 获胜; 无一匹配 → null。
  const typeOrder: number[] = [retained.type, 0, 1, 2];
  const seenTypes: Set<number> = new Set<number>();
  for (const t of typeOrder) {
    if (seenTypes.has(t)) {
      continue;
    }
    seenTypes.add(t);
    const row: CourseEntity = copyCourse(candidate);
    row.type = t;
    if (sortedArraysEqual(actualWeeks(row), union)) {
      return row;
    }
  }
  return null;
}

// ─── 冲突明细 (对齐 util/ConflictDetailReporter.kt, 无调休退化) ──

/** 一条冲突明细 — 对齐 ConflictDetailReporter.ConflictDetail。 */
export class ConflictDetail {
  readonly existingName: string;
  readonly draftName: string;
  readonly day: number;
  readonly dayText: string;
  readonly nodeRangeText: string;
  readonly weekText: string;

  constructor(existingName: string, draftName: string, day: number,
    dayText: string, nodeRangeText: string, weekText: string) {
    this.existingName = existingName;
    this.draftName = draftName;
    this.day = day;
    this.dayText = dayText;
    this.nodeRangeText = nodeRangeText;
    this.weekText = weekText;
  }
}

/** 'HH:mm' → 当日分钟数; 非法返回 null (禁 regex 字面量, 手工解析)。 */
function parseHmMinutes(value: string): number | null {
  const trimmed: string = value.trim();
  const parts: string[] = trimmed.split(':');
  if (parts.length !== 2 || parts[0].length === 0 || parts[1].length !== 2) {
    return null;
  }
  const h: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  if (Number.isNaN(h) || Number.isNaN(m) || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return h * 60 + m;
}

/** 两课节点区间 (闭区间) 是否重叠。 */
function nodesOverlap(a: CourseEntity, b: CourseEntity): boolean {
  const aEnd: number = a.startNode + a.step - 1;
  const bEnd: number = b.startNode + b.step - 1;
  return a.startNode <= bEnd && b.startNode <= aEnd;
}

/** 课的真实时间区间 (分钟) — ownTime/非常规时间用自身起止, 其余按节次查表。 */
function realIntervalOf(c: CourseEntity, timeJson: string): number[] | null {
  const eff: [string, string] | null = effectiveCourseTime(
    c.isIrregularTime || c.ownTime, c.startTime, c.endTime, c.startNode, c.step, timeJson);
  if (eff === null) {
    return null;
  }
  const s: number | null = parseHmMinutes(eff[0]);
  const e: number | null = parseHmMinutes(eff[1]);
  if (s === null || e === null || e <= s) {
    return null;
  }
  return [s, e];
}

/** 分钟域半开区间相交; 任一解析失败回落节点区间 (脏数据保守)。 */
function coursesOverlap(a: CourseEntity, b: CourseEntity, timeJson: string): boolean {
  const ivA: number[] | null = realIntervalOf(a, timeJson);
  const ivB: number[] | null = realIntervalOf(b, timeJson);
  if (ivA !== null && ivB !== null) {
    return ivA[0] < ivB[1] && ivB[0] < ivA[1];
  }
  return nodesOverlap(a, b);
}

/** 节次交集文案: 单节 "5", 连节 "3-4"; 无交集空串。 */
function nodeRangeTextOf(a: CourseEntity, b: CourseEntity): string {
  const lo: number = Math.max(a.startNode, b.startNode);
  const hi: number = Math.min(a.startNode + a.step - 1, b.startNode + b.step - 1);
  if (lo > hi) {
    return '';
  }
  return lo === hi ? `${lo}` : `${lo}-${hi}`;
}

/** 公共上课周命中结果: weeks 为两侧 inWeek 同时命中的实际周; parity 0=无限定, 1=单周, 2=双周; hasExplicitSelection 表示 type=3 显式周集合。 */
class CommonWeeks {
  weeks: number[];
  parity: number;
  hasExplicitSelection: boolean;

  constructor(weeks: number[], parity: number, hasExplicitSelection: boolean) {
    this.weeks = weeks;
    this.parity = parity;
    this.hasExplicitSelection = hasExplicitSelection;
  }
}

/**
 * 公共上课周 (两侧 inWeek 同时命中的实际周); 无公共周 null。
 * 对齐 Kotlin commonWeeks: 命中统一走 inWeek (含单双周与 type=3 显式周集合);
 * 任一方单周 → 单周限定; 任一方双周 → 双周限定; 单双相斥由命中循环落空兜住。
 */
function commonWeeksOf(a: CourseEntity, b: CourseEntity): CommonWeeks | null {
  const lo: number = Math.max(a.startWeek, b.startWeek);
  const hi: number = Math.min(a.endWeek, b.endWeek);
  if (lo > hi) {
    return null;
  }
  let parity: number = 0;
  if (a.type === 1 || b.type === 1) {
    parity = 1;
  } else if (a.type === 2 || b.type === 2) {
    parity = 2;
  }
  const weeks: number[] = [];
  for (let week: number = lo; week <= hi; week++) {
    if (a.inWeek(week) && b.inWeek(week)) {
      weeks.push(week);
    }
  }
  if (weeks.length === 0) {
    return null;
  }
  const hasExplicitSelection: boolean = (a.type === 3 && a.explicitWeeks() !== null)
    || (b.type === 3 && b.explicitWeeks() !== null);
  return new CommonWeeks(weeks, parity, hasExplicitSelection);
}

/** 周文案: 「第1-16周」/「第5周」/「单周 第1-15周」/「双周 第2-14周」/显式周集「第1,3,5周」。 */
function weekTextOf(common: CommonWeeks): string {
  if (common.hasExplicitSelection) {
    return `第${common.weeks.join(',')}周`;
  }
  const range: string = common.weeks.length === 1
    ? `${common.weeks[0]}`
    : `${common.weeks[0]}-${common.weeks[common.weeks.length - 1]}`;
  let prefix: string = '';
  if (common.parity === 1) {
    prefix = '单周 ';
  } else if (common.parity === 2) {
    prefix = '双周 ';
  }
  return `${prefix}第${range}周`;
}

/** ownTime 课比对前按 timeJson 归一化到真实节点号 (对齐 normalizedForCompare)。 */
function normalizedForCompare(c: CourseEntity, timeJson: string): CourseEntity {
  if (!c.ownTime) {
    return c;
  }
  return c.normalizeNode(timeJson);
}

/**
 * 找出草稿与存量课的全部冲突明细 — 对齐 ConflictDetailReporter.draftConflictDetails
 * (同 day + 真实时间区间相交 + 公共上课周, 每对至多一条, 按存量课真实节点升序)。
 */
function draftConflictDetails(drafts: CourseEntity[], stored: CourseEntity[],
  timeJson: string): ConflictDetail[] {
  if (drafts.length === 0 || stored.length === 0) {
    return [];
  }
  const out: ConflictDetail[] = [];
  for (let idx: number = 0; idx < drafts.length; idx++) {
    const draft: CourseEntity = drafts[idx];
    const nDraft: CourseEntity = normalizedForCompare(draft, timeJson);
    const hits: CourseEntity[] = [];
    for (const s of stored) {
      if (s.day !== nDraft.day) {
        continue;
      }
      const nS: CourseEntity = normalizedForCompare(s, timeJson);
      if (commonWeeksOf(nDraft, nS) !== null && coursesOverlap(nDraft, nS, timeJson)) {
        hits.push(nS);
    }
    }
    hits.sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
    for (const s of hits) {
      const common: CommonWeeks | null = commonWeeksOf(nDraft, s);
      if (common === null) {
        continue;
      }
      out.push(new ConflictDetail(
        s.courseName, draft.courseName, draft.day,
        chineseDayText(draft.day), nodeRangeTextOf(nDraft, s), weekTextOf(common)));
    }
  }
  return out;
}

/** 星期文案 (1=周一..7=周日) — 经 day_names 数组资源按当前语言取。 */
function chineseDayText(day: number): string {
  if (day < 1 || day > 7) {
    return '';
  }
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) {
    return '';
  }
  try {
    const names: string[] = ctx.resourceManager.getStringArrayByNameSync('day_names');
    return names.length >= 7 ? names[day - 1] : '';
  } catch (e) {
    return '';
  }
}

/** 模板拼行: 对齐 Android conflict_detail_line (资源四参数格式化)。 */
function formatDetail(d: ConflictDetail): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) {
    return '';
  }
  return ctx.resourceManager.getStringByNameSync(
    'conflict_detail_line', d.dayText, d.nodeRangeText, d.weekText, d.existingName);
}

// ─── CourseOccurrences ──────────────────────────────────────────

export class CourseOccurrences {
  /**
   * Coalesce identical recurring rows only when their exact teaching weeks fit one row.
   *
   * 算法 (对齐 Kotlin CourseOccurrence.kt:16-47):
   * 1. 分桶: 键 = 除 id/startWeek/endWeek/type 外全部字段 — "同一门课同一时段
   *    同一教室"的行才可能合并 (fixedDate 参与键, 有 fixedDate 的桶整体跳过)。
   * 2. 桶内: fixedDate 行不合 (单日课没有范围); groupId 空白不合 (无组身份)。
   * 3. 桶内行按 (startWeek, id) 排序进入不动点循环: 每轮扫所有 (i<j) 对, 第一对
   *    可合并 → result[i]=合并行、删除 result[j]、重开一轮; 无可合并 → 收敛。
   * 4. 单对合并 tryMergeRows: 各自求 inWeek 实际命中周; 任一空或相交 → 不合
   *    (不静默删重复课, 不修复畸形空行); retained = id 较小行 (id=0 视为最大,
   *    平局取 left), candidate = retained.copy(startWeek=min, endWeek=max); 按
   *    [retained.type, 0, 1, 2] 去重顺序试 type, 第一个使 candidate 区间重新
   *    过滤 inWeek 后恰好等于两侧命中周并集的 type 获胜; 无一匹配 → null。
   *    (parity 保真: 单周+双周只有并集无洞无重时才合成每周行, 否则维持两行。)
   */
  static mergeMatchingRows(rows: CourseEntity[]): CourseEntity[] {
    const buckets: Map<string, CourseEntity[]> = new Map<string, CourseEntity[]>();
    for (const row of rows) {
      const key: string = mergeKeyEx(row);
      const bucket: CourseEntity[] | undefined = buckets.get(key);
      if (bucket === undefined) {
        buckets.set(key, [row]);
      } else {
        bucket.push(row);
      }
    }
    const out: CourseEntity[] = [];
    for (const bucket of buckets.values()) {
      const matching: CourseEntity[] = bucket;
      if (matching.length <= 1) {
        for (const row of matching) {
          out.push(row);
        }
        continue;
      }
      if (matching[0].fixedDate !== null || matching[0].groupId.trim().length === 0) {
        for (const row of matching) {
          out.push(row);
        }
        continue;
      }
      const result: CourseEntity[] = matching.slice().sort(
        (a: CourseEntity, b: CourseEntity): number => {
          if (a.startWeek !== b.startWeek) {
            return a.startWeek - b.startWeek;
          }
          return a.id - b.id;
        });
      let changed: boolean = true;
      while (changed) {
        changed = false;
        search: for (let i: number = 0; i < result.length; i++) {
          for (let j: number = i + 1; result.length > 1 && j < result.length; j++) {
            const merged: CourseEntity | null = tryMergeRows(result[i], result[j]);
            if (merged !== null) {
              result[i] = merged;
              result.splice(j, 1);
              changed = true;
              break search;
            }
          }
        }
      }
      for (const row of result) {
        out.push(row);
      }
    }
    return out;
  }

  /**
   * 解出某一天的单次课 — 对齐 Kotlin resolve (CourseOccurrence.kt:49-54):
   * source = fixedDate ?? courseDateForDate(date, transfers); 均无 → null
   * (该天被调休挪走的放假日没有本次课)。
   */
  static resolve(course: CourseEntity, date: string,
    transfers: HolidayTransferEntry[]): CourseOccurrence | null {
    const source: string | null = course.fixedDate !== null
      ? course.fixedDate
      : HolidayTransferOps.courseDateForDate(date, transfers);
    if (source === null) {
      return null;
    }
    return new CourseOccurrence(course, source, date);
  }

  /**
   * Remove exactly one actual teaching week, retaining parity and all other fields.
   *
   * 算法 (对齐 Kotlin CourseOccurrence.kt:56-68):
   * 1. fixedDate 行: 断言 fixedDate == sourceDate 后返回空表 — 删这一次 = 整行删。
   * 2. 周期行: week = currentWeek(startDate, sourceDate); 断言行 day 与 sourceDate
   *    周几一致且 week 在行 inWeek 内 (断言失败 = 上层传错 → 抛错 → stale 文案)。
   * 3. 切两段: [startWeek..week-1] 与 [week+1..endWeek] — 每段取 inWeek 实际命中
   *    周的首末为新 startWeek/endWeek; 空段丢弃。
   * 4. id 归属: 第一段 (含原起始周一侧) 保留原 id (行身份不变), 第二段 id=0
   *    (新插入行)。
   * (parity 保真: type 等其余字段原样复制, 单双周限定在两段各自维持。)
   */
  static without(course: CourseEntity, sourceDate: string, startDate: string): CourseEntity[] {
    if (course.fixedDate !== null) {
      if (course.fixedDate !== sourceDate) {
        throw new Error('occurrence source date mismatch');
      }
      return [];
    }
    const week: number = currentWeek(startDate, isoToDate(sourceDate));
    if (course.day !== isoDayOfWeek(sourceDate) || !course.inWeek(week)) {
      throw new Error('occurrence not on this course row');
    }
    const out: CourseEntity[] = [];
    const bounds: number[] = [course.startWeek, week - 1, week + 1, course.endWeek];
    for (let seg: number = 0; seg < 2; seg++) {
      const lo: number = bounds[seg * 2];
      const hi: number = bounds[seg * 2 + 1];
      const weeks: number[] = [];
      for (let w: number = lo; w <= hi; w++) {
        if (course.inWeek(w)) {
          weeks.push(w);
        }
      }
      if (weeks.length > 0) {
        const row: CourseEntity = copyCourse(course);
        row.startWeek = weeks[0];
        row.endWeek = weeks[weeks.length - 1];
        row.id = seg === 0 ? course.id : 0;
        out.push(row);
      }
    }
    return out;
  }

  /**
   * 排定一次独立课次 (对齐 Kotlin atDate): id=0 新行, day=当日周几,
   * startWeek=endWeek=当周, type=0 每周; fixed=true 落 fixedDate=当日 (单日固定
   * 课), 否则 fixedDate=null (挂在该周的普通行)。断言当日须在学期范围内。
   */
  static atDate(course: CourseEntity, date: string, table: TimeTableEntity, fixed: boolean): CourseEntity {
    if (semesterStatus(table.startDate, table.maxWeek, isoToDate(date)) !== SemesterStatus.IN_RANGE) {
      throw new Error('date outside semester range');
    }
    const week: number = currentWeek(table.startDate, isoToDate(date));
    const row: CourseEntity = copyCourse(course);
    row.id = 0;
    row.tableId = table.id;
    row.day = isoDayOfWeek(date);
    row.startWeek = week;
    row.endWeek = week;
    row.type = 0;
    row.fixedDate = fixed ? date : null;
    return row;
  }

  /**
   * Dates used by both the save preview and conflict detection, including
   * cross-week transfers — 对齐 Kotlin dates (CourseOccurrence.kt:78-80):
   * 学期 1..maxWeek 全部 7 天 + transfers 的全部 targetDate, 升序去重。
   */
  static dates(table: TimeTableEntity, transfers: HolidayTransferEntry[]): string[] {
    const seen: Set<string> = new Set<string>();
    for (let week: number = 1; week <= table.maxWeek; week++) {
      for (let day: number = 1; day <= 7; day++) {
        seen.add(dateToIso(dateOfWeek(table.startDate, week, day)));
      }
    }
    for (const t of transfers) {
      seen.add(t.targetDate);
    }
    const out: string[] = Array.from(seen);
    out.sort((a: string, b: string): number => {
      if (a < b) {
        return -1;
      }
      return a > b ? 1 : 0;
    });
    return out;
  }

  /**
   * 草稿在整张学期日历上的冲突明细行 — 对齐 Kotlin conflictDetails
   * (CourseOccurrence.kt:82-98, 含调休): 逐日 projected = coursesForDate(date,
   * ..., transfers) 的行投影成单周行 (内容跟映射源日)。
   * 返回逐行文案: 「2026-03-02 · 周一 第3-4节 第1-16周 与「高数」冲突」。
   */
  static conflictDetails(drafts: CourseEntity[], stored: CourseEntity[],
    table: TimeTableEntity, transfers: HolidayTransferEntry[]): string[] {
    const lines: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (const date of CourseOccurrences.dates(table, transfers)) {
      const week: number = currentWeek(table.startDate, isoToDate(date));
      const dow: number = isoDayOfWeek(date);
      const incoming: CourseEntity[] = [];
      const existing: CourseEntity[] = [];
      for (const row of CourseOccurrences.projectedRows(drafts, date, table, transfers, week, dow)) {
        incoming.push(row);
      }
      for (const row of CourseOccurrences.projectedRows(stored, date, table, transfers, week, dow)) {
        existing.push(row);
      }
      const details: ConflictDetail[] = draftConflictDetails(incoming, existing, table.timeJson).slice();
      for (let i: number = 0; i < incoming.length; i++) {
        const rest: CourseEntity[] = [];
        for (let j: number = i + 1; j < incoming.length; j++) {
          rest.push(incoming[j]);
        }
        const inner: ConflictDetail[] = draftConflictDetails([incoming[i]], rest, table.timeJson);
        for (const d of inner) {
          details.push(d);
        }
      }
      for (const d of details) {
        const line: string = `${date} · ${formatDetail(d)}`;
        if (!seen.has(line)) {
          seen.add(line);
          lines.push(line);
        }
      }
    }
    return lines;
  }

  /** projected — 对齐 Kotlin conflictDetails 内的 projected(rows): 映射源日取课投影单周行 */
  private static projectedRows(rows: CourseEntity[], date: string, table: TimeTableEntity,
    transfers: HolidayTransferEntry[], week: number, dow: number): CourseEntity[] {
    const selected: CourseEntity[] = HolidayTransferOps.coursesForDate(
      date, table.startDate, table.maxWeek, rows, transfers);
    const out: CourseEntity[] = [];
    for (const row of selected) {
      out.push(CourseOccurrences.projectAt(row, dow, week));
    }
    return out;
  }

  /** 单周投影行 (对齐 Kotlin projected 的 copy(day/week/type=0))。 */
  private static projectAt(row: CourseEntity, dow: number, week: number): CourseEntity {
    const copy: CourseEntity = copyCourse(row);
    copy.day = dow;
    copy.startWeek = week;
    copy.endWeek = week;
    copy.type = 0;
    return copy;
  }
}

/** 标准域最大节次 = 从 1 起连续存在的最大节点 (对齐 Kotlin maxContiguousFromOne)。 */
export function maxStandardNode(timeJson: string): number {
  let nodes: NodeTime[] = [];
  try {
    nodes = JSON.parse(timeJson) as NodeTime[];
  } catch (e) {
    const err = e as BusinessError;
    console.error(`[CourseOccurrence] maxStandardNode parse failed: ${err.message}`);
    return 0;
  }
  nodes.sort((a: NodeTime, b: NodeTime): number => a.node - b.node);
  const byNode: Set<number> = new Set<number>();
  for (const n of nodes) {
    byNode.add(n.node);
  }
  let max: number = 0;
  let expected: number = 1;
  while (byNode.has(expected)) {
    max = expected;
    expected++;
  }
  return max;
}

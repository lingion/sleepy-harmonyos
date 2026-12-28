/**
 * MealBreakDetector — 长课间检测 (纯逻辑, 无 ArkUI 组件)
 *
 * 1:1 移植自 Android app/src/main/java/com/lingion/sleepy/util/MealBreakDetector.kt (87 行)。
 * Kotlin object → ArkTS 同名 facade 类; 函数签名与 Android 对齐。
 *
 * 鸿蒙差异 (两处, 语义等价):
 *   1. Android 的 LocalTime → 鸿蒙端 "HH:mm" 分钟数 (parseHHmm, Java LocalTime.parse 同严格度:
 *      两位小时 00-23 / 两位分钟 00-59, 可选两位秒截断到分, 非法 → -1 当 null)。
 *   2. Android TimeSlotRow 带 edgeClass 字段; 鸿蒙 TimeTableUtils.parseTimeSlotRows 的
 *      TimeSlotRow 无 edgeClass (ScheduleData.ets:46), 本文件内部 DetectedRow 自带 edgeClass
 *      (直读原始 JSON 的 edge 键), 与 Android detect 的原始 JSON 硬校验 + 行模型两段式一致。
 */

import { CourseEntity, TimeSlotRow } from '../model/ScheduleData';
import { parseTimeSlotRows, effectiveCourseTime } from './TimeTableUtils';

// ─── Zone — Android enum class Zone → const + 联合类型 (ArkTS 禁 TS enum) ──

export const ZONE_MIDDAY: MealBreakZone = 'MIDDAY';
export const ZONE_EVENING: MealBreakZone = 'EVENING';
export type MealBreakZone = 'MIDDAY' | 'EVENING';

/** Break — Android MealBreakDetector.Break data class (kotlin:12) */
export class Break {
  afterRowIndex: number;
  minutes: number;
  zone: MealBreakZone;
  constructor(afterRowIndex: number, minutes: number, zone: MealBreakZone) {
    this.afterRowIndex = afterRowIndex;
    this.minutes = minutes;
    this.zone = zone;
  }
}

// ─── 内部行模型 — 鸿蒙 TimeSlotRow 无 edgeClass, 检测直读原始 JSON ──

class DetectedRow {
  node: number;
  start: string;
  end: string;
  edgeClass: string | null;
  constructor(node: number, start: string, end: string, edgeClass: string | null) {
    this.node = node;
    this.start = start;
    this.end = end;
    this.edgeClass = edgeClass;
  }
}

/** 原始 JSON 行形状 (可选字段, 仅用于 JSON.parse 后的形状探查) */
class RawRowShape {
  node?: number | string;
  start?: string;
  end?: string;
  edge?: string;
}

/**
 * parseHHmm — Java LocalTime.parse 同严格度的 "HH:mm[:ss]" 解析 (禁 regex, 手工校验)。
 * 两位小时 00-23 + 两位分钟 00-59 (+可选两位秒 00-59, 截断到分); 非法 → -1 (当 null 用)。
 */
export function parseHHmm(value: string): number {
  const v: string = value.trim();
  if (v.length !== 5 && v.length !== 8) {
    return -1;
  }
  const sep: number = v.indexOf(':');
  if (sep !== 2) {
    return -1;
  }
  const rest: number = v.indexOf(':', sep + 1);
  if (v.length === 5 && rest !== -1) {
    return -1;
  }
  if (v.length === 8 && rest !== 5) {
    return -1;
  }
  const hh: string = v.substring(0, 2);
  const mm: string = v.substring(3, 5);
  const ss: string = v.length === 8 ? v.substring(6, 8) : '00';
  if (!isTwoDigits(hh) || !isTwoDigits(mm) || !isTwoDigits(ss)) {
    return -1;
  }
  const h: number = Number(hh);
  const m: number = Number(mm);
  const s: number = Number(ss);
  if (h > 23 || m > 59 || s > 59) {
    return -1;
  }
  return h * 60 + m;
}

/** 两位数字校验 (手工, 替代 regex) */
function isTwoDigits(s: string): boolean {
  if (s.length !== 2) {
    return false;
  }
  for (let i = 0; i < 2; i++) {
    const c: string = s.charAt(i);
    if (c < '0' || c > '9') {
      return false;
    }
  }
  return true;
}

// ─── detect — Android MealBreakDetector.kt:32-68 ─────────

/**
 * detect — Android MealBreakDetector.kt:32-68。
 * 返回行下标 (0-based) 列表: 该行与下一行之间应留更宽间隙。
 * 每个时段 (MIDDAY/EVENING) 至多一个候选; 结果按 afterRowIndex 升序。
 */
export function detect(timeJson: string, courses: CourseEntity[]): Break[] {
  // Android kotlin:33 JSONArray(timeJson) 失败 → emptyList
  let raw: RawRowShape[] = [];
  try {
    const parsed: object = JSON.parse(timeJson) as object;
    if (!Array.isArray(parsed)) {
      return [];
    }
    raw = parsed as RawRowShape[];
  } catch (e) {
    return [];
  }
  // Android kotlin:34 length < 2 → emptyList
  if (raw.length < 2) {
    return [];
  }
  // Android kotlin:37-41 逐行硬校验: 必须是对象且 node/start/end 齐全且时间可解析
  const rows: DetectedRow[] = [];
  for (let i = 0; i < raw.length; i++) {
    const el: RawRowShape | null = raw[i];
    if (el === null || el === undefined) {
      return [];
    }
    if (el.node === undefined || el.start === undefined || el.end === undefined) {
      return [];
    }
    const nodeValue: number = coerceNode(el.node);
    if (Number.isNaN(nodeValue)) {
      return [];
    }
    const startMin: number = parseHHmm(el.start);
    const endMin: number = parseHHmm(el.end);
    if (startMin < 0 || endMin < 0) {
      return [];
    }
    rows.push(new DetectedRow(nodeValue, el.start, el.end, coerceEdge(el.edge)));
  }
  // Android kotlin:43-47 rows.size != array.length → emptyList (鸿蒙端两段合一, 恒等长,
  // 该分支退化为端序校验); end 必须晚于 start (isAfter)
  for (let i = 0; i < rows.length; i++) {
    const startMin: number = parseHHmm(rows[i].start);
    const endMin: number = parseHHmm(rows[i].end);
    if (startMin < 0 || endMin < 0 || endMin <= startMin) {
      return [];
    }
  }
  // Android kotlin:48-64 候选循环
  const candidates: Break[] = [];
  for (let i = 0; i + 1 < rows.length; i++) {
    const left: DetectedRow = rows[i];
    const right: DetectedRow = rows[i + 1];
    // Android kotlin:52 edge 行与 node 不相邻对一律跳过
    if (left.edgeClass !== null || right.edgeClass !== null || right.node !== left.node + 1) {
      continue;
    }
    const leftEnd: number = parseHHmm(left.end);
    const rightStart: number = parseHHmm(right.start);
    if (leftEnd < 0 || rightStart < 0) {
      continue;
    }
    // Android kotlin:55 Duration.between(...).toMinutes() (分钟精度数据下即差值)
    const gapMinutes: number = rightStart - leftEnd;
    // Android kotlin:56 45 < gap ≤ 240 且 rightStart.isAfter(leftEnd)
    if (gapMinutes <= 45 || gapMinutes > 240 || rightStart <= leftEnd) {
      continue;
    }
    // Android kotlin:57-61 中点落窗判定 (plusMinutes 跨午夜回绕 → % 1440)
    const midPoint: number = (leftEnd + Math.floor(gapMinutes / 2)) % 1440;
    let zone: MealBreakZone | null = null;
    if (midPoint >= 630 && midPoint <= 870) {
      zone = ZONE_MIDDAY;
    } else if (midPoint >= 990 && midPoint <= 1230) {
      zone = ZONE_EVENING;
    } else {
      continue;
    }
    // Android kotlin:62 课程跨越候选间隙 → 跳过
    if (hasCrossing(courses, left.node, right.node, leftEnd, rightStart, timeJson)) {
      continue;
    }
    candidates.push(new Break(i, gapMinutes, zone));
  }
  // Android kotlin:65-67 每时段仅保留唯一候选 (singleOrNull), 按 afterRowIndex 升序 —
  // 保留原候选 Break 对象 (含真实 minutes)
  const out: Break[] = [];
  let midCount: number = 0;
  let midBreak: Break | null = null;
  let eveCount: number = 0;
  let eveBreak: Break | null = null;
  for (let i = 0; i < candidates.length; i++) {
    const c: Break = candidates[i];
    if (c.zone === ZONE_MIDDAY) {
      midCount++;
      midBreak = c;
    } else {
      eveCount++;
      eveBreak = c;
    }
  }
  if (midCount === 1 && midBreak !== null) {
    out.push(midBreak);
  }
  if (eveCount === 1 && eveBreak !== null) {
    out.push(eveBreak);
  }
  sortByAfterRowIndex(out);
  return out;
}

/** sortByAfterRowIndex — Kotlin sortedBy { it.afterRowIndex } (kotlin:67, 稳定排序) */
function sortByAfterRowIndex(list: Break[]): void {
  list.sort((a: Break, b: Break): number => a.afterRowIndex - b.afterRowIndex);
}

// ─── courseCrosses — Android MealBreakDetector.kt:70-84 ──

/**
 * courseCrosses — Android MealBreakDetector.kt:70-84 (单课程谓词, 与 Android 同形)。
 * 课程是否跨越 (leftNode, rightNode) 之间的间隙 [gapStart, gapEnd] (分钟)。
 */
function courseCrosses(course: CourseEntity, leftNode: number, rightNode: number,
  gapStart: number, gapEnd: number, timeJson: string): boolean {
  // 导入课可能只标了 ownTime, 两个标记任一成立都按课程自己的时间判断
  const ownClock: boolean = course.ownTime || course.isIrregularTime;
  // Android kotlin:78 常规节次整段覆盖 → 直接判跨越
  if (!ownClock && course.startNode <= leftNode && course.startNode + course.step - 1 >= rightNode) {
    return true;
  }
  // Android kotlin:79-80 effectiveCourseTime 取有效时间; 取不到 → 本课程不判跨越
  const interval: [string, string] | null = effectiveCourseTime(
    ownClock, course.startTime, course.endTime,
    course.startNode, course.step, timeJson);
  if (interval === null) {
    return false;
  }
  const startMin: number = parseHHmm(interval[0]);
  const endMin: number = parseHHmm(interval[1]);
  if (startMin < 0 || endMin < 0) {
    return false;
  }
  // Android kotlin:83 start.isBefore(gapEnd) && end.isAfter(gapStart)
  return startMin < gapEnd && endMin > gapStart;
}

/** hasCrossing — Android detect 内 courses.any { courseCrosses(it, ...) } (kotlin:62) */
function hasCrossing(courses: CourseEntity[], leftNode: number, rightNode: number,
  gapStart: number, gapEnd: number, timeJson: string): boolean {
  for (let i = 0; i < courses.length; i++) {
    if (courseCrosses(courses[i], leftNode, rightNode, gapStart, gapEnd, timeJson)) {
      return true;
    }
  }
  return false;
}

/** coerceNode — JSON node 字段容错: number 直用, 数字字符串 parseInt, 其余 NaN */
function coerceNode(v: number | string): number {
  if (typeof v === 'number') {
    return v;
  }
  const parsed: number = parseInt(v, 10);
  return Number.isNaN(parsed) ? NaN : parsed;
}

/** coerceEdge — Android parseEdgeClass (TimeTableUtils.kt:473-477): before/after, 其余 null */
function coerceEdge(v: string | undefined): string | null {
  if (v === undefined) {
    return null;
  }
  const lower: string = v.toLowerCase();
  return lower === 'before' || lower === 'after' ? lower : null;
}

// ─── detectDisplayRowIndexes — Android MealBreakDetector.kt:19-29 ──

/**
 * detectDisplayRowIndexes — Android MealBreakDetector.kt:19-29。
 * 把检测下标 (按 timeJson 数组顺序) 映射进网格实际渲染顺序; 渲染行可排序/过滤,
 * 行下标不可跨边界搬运 — 配置的 node 才是稳定身份。
 */
export function detectDisplayRowIndexes(timeJson: string, courses: CourseEntity[],
  displayedNodeEnds: number[]): Set<number> {
  const configuredRows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
  const detected: Break[] = detect(timeJson, courses);
  const out: Set<number> = new Set<number>();
  for (let i = 0; i < detected.length; i++) {
    const d: Break = detected[i];
    // Android getOrNull(detected.afterRowIndex)?.node ?: return@mapNotNull null
    if (d.afterRowIndex < 0 || d.afterRowIndex >= configuredRows.length) {
      continue;
    }
    const leftNode: number = configuredRows[d.afterRowIndex].node;
    // Android displayedNodeEnds.indexOfLast { it == leftNode }.takeIf { it >= 0 }
    for (let k = displayedNodeEnds.length - 1; k >= 0; k--) {
      if (displayedNodeEnds[k] === leftNode) {
        out.add(k);
        break;
      }
    }
  }
  return out;
}

// ─── Facade — 与 Android MealBreakDetector object 调用形同 ──

export class MealBreakDetector {
  static detect(timeJson: string, courses: CourseEntity[]): Break[] { return detect(timeJson, courses); }
  static detectDisplayRowIndexes(timeJson: string, courses: CourseEntity[],
    displayedNodeEnds: number[]): Set<number> {
    return detectDisplayRowIndexes(timeJson, courses, displayedNodeEnds);
  }
}

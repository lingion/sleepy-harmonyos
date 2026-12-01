/**
 * TimeTable JSON parsing & query utilities.
 * Rewritten from Kotlin TimeTableUtils.kt for ArkTS.
 *
 * TimeTableEntity.timeJson format:
 *   [{"node":1,"start":"08:00","end":"08:45"}, {"node":2,...}, ...]
 *
 * UI rendering uses timeSlotsFor() to convert JSON into individual TimeSlot items.
 * Default 12-slot schedule, user-configurable via nodesPerDay.
 */

import { CourseEntity, TimeSlotRow } from '../model/ScheduleData';

// ─── Default time JSON ────────────────────────────────────

export const DEFAULT_TIME_JSON: string = `[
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

// ─── Internal types ───────────────────────────────────────

class NodeTime {
  node: number;
  start: string;
  end: string;
  constructor(node: number, start: string, end: string) { this.node = node; this.start = start; this.end = end; }
}

export class TimeSlot {
  label: string = '';
  start: string = '';
  end: string = '';
  displayStart: string = '';
  displayEnd: string = '';
  nodeStart: number = 0;
  nodeEnd: number = 0;
}

// ─── Parsing ──────────────────────────────────────────────

/** Parse timeJson -> sorted list by node */
export function parseNodes(timeJson: string): NodeTime[] {
  try {
    const arr: NodeTime[] = JSON.parse(timeJson) as NodeTime[];
    return arr.sort((a, b) => a.node - b.node);
  } catch (e) {
    console.error('TimeTableUtils: parseNodes failed', e);
    return [];
  }
}

// ─── TimeSlot conversion ──────────────────────────────────

/** Convert node timetable to individual TimeSlots */
export function timeSlotsFor(timeJson: string): TimeSlot[] {
  const nodes = parseNodes(timeJson);
  if (nodes.length === 0) {
    return [];
  }

  return nodes.map(n => {
    const slot = new TimeSlot();
    slot.label = `${n.node}`;
    slot.start = n.start;
    slot.end = n.end;
    slot.displayStart = n.start;
    slot.displayEnd = n.end;
    slot.nodeStart = n.node;
    slot.nodeEnd = n.node;
    return slot;
  });
}

/** Convenience: get TimeSlots from a TimeTableEntity-like object */
export class TimeTableLike { timeJson: string = ''; constructor(timeJson: string) { this.timeJson = timeJson; } }
export function timeSlotsForTable(table: TimeTableLike | null | undefined): TimeSlot[] {
  if (!table) {
    return [];
  }
  return timeSlotsFor(table.timeJson);
}

/** Course startNode-endNode mapped to "startTime-endTime".
 *  Uses node start/end directly. Returns null if nodes not found.
 */
export function courseTimeString(
  courseStartNode: number,
  courseStep: number,
  timeJson: string,
  ownTime: boolean = false,
  startTime: string = '',
  endTime: string = ''
): string | null {
  const parts = courseTimeParts(courseStartNode, courseStep, timeJson, ownTime, startTime, endTime);
  return parts ? `${parts[0]}-${parts[1]}` : null;
}

/** 课程的 [开始时间, 结束时间]，用于需要分行渲染的场景。
 * 忠实翻译 Android TimeTableUtils.courseTimeParts (返回 Pair)。
 * 逻辑同 courseTimeString，但返回拆分后的两部分，避免外层再 split。 */
export function courseTimeParts(
  courseStartNode: number,
  courseStep: number,
  timeJson: string,
  ownTime: boolean = false,
  startTime: string = '',
  endTime: string = ''
): [string, string] | null {
  if (ownTime && startTime !== '' && endTime !== '') {
    return [startTime, endTime];
  }
  const nodes = parseNodes(timeJson);
  if (nodes.length === 0) {
    return null;
  }
  const endNode = courseStartNode + courseStep - 1;
  const first = nodes.find(n => n.node === courseStartNode) ?? null;
  const last = nodes.find(n => n.node === endNode) ?? null;
  if (!first || !last) {
    return null;
  }
  return [first.start, last.end];
}

// ─── Time → Node mapping ──────────────────────────────────

/**
 * Reverse-map startTime/endTime to equivalent (startNode, step).
 * For mapping ownTime=true courses onto the slot grid.
 *
 * Rules:
 * - startNode = largest node with start ≤ courseStart
 * - endNode   = smallest node with end ≥ courseEnd
 * - step      = endNode - startNode + 1
 * Returns null if unmappable.
 */
export function timeToNode(startTime: string, endTime: string, timeJson: string): [number, number] | null {
  const nodes = parseNodes(timeJson);
  if (nodes.length === 0) {
    return null;
  }

  let startNode = nodes[0].node;
  let endNode = nodes[nodes.length - 1].node;

  for (const n of nodes) {
    if (n.start <= startTime) {
      startNode = n.node;
    }
  }
  for (const n of nodes) {
    if (n.end >= endTime) {
      endNode = n.node;
      break;
    }
  }

  if (endNode < startNode) {
    return null;
  }
  return [startNode, endNode - startNode + 1];
}

// ─── Edit row model + JSON conversion ─────────────────────

/** Parse timeJson -> editable rows (preserves array order) */
export function parseTimeSlotRows(timeJson: string): TimeSlotRow[] {
  try {
    const arr: NodeTime[] = JSON.parse(timeJson) as NodeTime[];
    return arr.map((o, i) => new TimeSlotRow(
      o.node ?? (i + 1), o.start ?? smartStartDefault(i + 1), o.end ?? smartEndDefault(i + 1)
    ));
  } catch (e) {
    console.error('TimeTableUtils: parseTimeSlotRows failed', e);
    const rows: TimeSlotRow[] = [];
    for (let node = 1; node <= 12; node++) {
      rows.push(new TimeSlotRow(node, smartStartDefault(node), smartEndDefault(node)));
    }
    return rows;
  }
}

/** Rows -> timeJson */
export function buildTimeJsonFromRows(rows: TimeSlotRow[]): string {
  return JSON.stringify(rows.map(r => new NodeTime(r.node, r.start, r.end)));
}

// ─── 导入时的作息合并 (Android TimeTableUtils.mergeMostComplete) ───

/** 分钟制时钟 HH:mm → 当日分钟数; 非法 → -1 (对应 Kotlin parsePeriodClock 返回 null) */
function parsePeriodClock(raw: string): number {
  const value: string = raw.trim();
  if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value)) {
    return -1;
  }
  const parts: string[] = value.split(':');
  return parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10);
}

/** 分钟数 → HH:mm (24 小时制, 跨日返回空串) */
function clockFromMinutes(minutes: number): string {
  if (minutes < 0 || minutes >= 24 * 60) {
    return '';
  }
  const h: number = Math.floor(minutes / 60);
  const m: number = minutes % 60;
  return `${h < 10 ? '0' + String(h) : String(h)}:${m < 10 ? '0' + String(m) : String(m)}`;
}

/**
 * 一行作息是否与相邻行不冲突。
 *
 * 对齐 Android TimeTableUtils.fitsImportedGap:
 *   - 起止都要能解析
 *   - 结束必须晚于开始, 且不能越过下一节的开始
 *   - 有上一节时, 开始必须不早于上一节的结束
 */
function fitsImportedGap(row: TimeSlotRow, previous: TimeSlotRow | null, nextStart: number): boolean {
  const start: number = parsePeriodClock(row.start);
  const end: number = parsePeriodClock(row.end);
  if (start < 0 || end < 0) return false;
  if (end <= start) return false;
  if (nextStart >= 0 && end > nextStart) return false;
  if (previous === null) return true;
  const previousEnd: number = parsePeriodClock(previous.end);
  if (previousEnd < 0) return false;
  return start >= previousEnd;
}

/**
 * 缺失节次的兜底作息。
 *
 * 对齐 Android TimeTableUtils.importedDefault:
 *   - 标准作息行能放下就用标准的
 *   - 否则按上一节结束 +10 分钟起、45 分钟长生成
 *   - 生成行放不下就留空
 */
function importedDefault(
  node: number,
  previous: TimeSlotRow | null,
  standard: TimeSlotRow | null,
  nextStart: number
): TimeSlotRow {
  if (standard !== null && fitsImportedGap(standard, previous, nextStart)) {
    return standard;
  }
  if (previous === null) {
    return new TimeSlotRow(node, '', '');
  }
  const previousEnd: number = parsePeriodClock(previous.end);
  if (previousEnd < 0) {
    return new TimeSlotRow(node, '', '');
  }
  const startMinute: number = previousEnd + 10;
  const endMinute: number = startMinute + 45;
  if (endMinute >= 24 * 60) {
    return new TimeSlotRow(node, '', '');
  }
  const generated: TimeSlotRow = new TimeSlotRow(node, clockFromMinutes(startMinute), clockFromMinutes(endMinute));
  return fitsImportedGap(generated, previous, nextStart) ? generated : new TimeSlotRow(node, '', '');
}

/**
 * 合并两份作息表, 取更完整的一份。
 *
 * 对齐 Android TimeTableUtils.mergeMostComplete:
 *   - incoming 的节次优先, current 补空缺
 *   - 声明的节次数与 requiredNodeCount 取大
 *   - 缺 start/end 的节次用兜底生成, 放不下就留空
 *   - 显式来源的起止时间原样保留(不生成值覆盖有错的来源行)
 */
export function mergeMostComplete(currentJson: string, incomingJson: string, requiredNodeCount: number = 0): string {
  // 空串 = 没声明 — 不能进 parseTimeSlotRows(它会 catch 出 12 行 smart 伪声明,
  // 反过来把有真实作息的一方当"缺省"盖掉)
  const currentRows: TimeSlotRow[] = currentJson.trim().length > 0 ? parseTimeSlotRows(currentJson) : [];
  const incomingRows: TimeSlotRow[] = incomingJson.trim().length > 0 ? parseTimeSlotRows(incomingJson) : [];
  const cur: Map<number, TimeSlotRow> = new Map<number, TimeSlotRow>();
  for (const r of currentRows) {
    cur.set(r.node, r);
  }
  const inc: Map<number, TimeSlotRow> = new Map<number, TimeSlotRow>();
  for (const r of incomingRows) {
    inc.set(r.node, r);
  }
  let declared: number = 0;
  for (const r of currentRows) {
    if (r.node > declared) declared = r.node;
  }
  for (const r of incomingRows) {
    if (r.node > declared) declared = r.node;
  }
  if (declared === 0 && requiredNodeCount <= 0) {
    return DEFAULT_TIME_JSON;
  }
  const count: number = Math.max(declared, requiredNodeCount);
  const defaultRows: Map<number, TimeSlotRow> = new Map<number, TimeSlotRow>();
  for (const r of parseTimeSlotRows(DEFAULT_TIME_JSON)) {
    defaultRows.set(r.node, r);
  }
  // 各节次的来源开始时间(用来判断兜底行会不会越过下一节)
  const sourceStarts: Map<number, number> = new Map<number, number>();
  const nodeKeys: Set<number> = new Set<number>();
  for (const key of Array.from(cur.keys())) {
    nodeKeys.add(key);
  }
  for (const key of Array.from(inc.keys())) {
    nodeKeys.add(key);
  }
  for (const node of Array.from(nodeKeys)) {
    const incomingRow: TimeSlotRow | undefined = inc.get(node);
    const currentRow: TimeSlotRow | undefined = cur.get(node);
    const raw: string = incomingRow && incomingRow.start.trim().length > 0
      ? incomingRow.start
      : (currentRow ? currentRow.start : '');
    const minute: number = parsePeriodClock(raw);
    if (minute >= 0) {
      sourceStarts.set(node, minute);
    }
  }
  const rows: TimeSlotRow[] = [];
  for (let node = 1; node <= count; node++) {
    const incomingRow: TimeSlotRow | undefined = inc.get(node);
    const currentRow: TimeSlotRow | undefined = cur.get(node);
    const start: string | null = incomingRow && incomingRow.start.trim().length > 0
      ? incomingRow.start
      : (currentRow && currentRow.start.trim().length > 0 ? currentRow.start : null);
    const end: string | null = incomingRow && incomingRow.end.trim().length > 0
      ? incomingRow.end
      : (currentRow && currentRow.end.trim().length > 0 ? currentRow.end : null);
    const previous: TimeSlotRow | null = rows.length > 0 ? rows[rows.length - 1] : null;
    // 下一节的来源开始时间
    let nextStart: number = -1;
    for (const entry of Array.from(sourceStarts.entries())) {
      if (entry[0] > node && (nextStart < 0 || entry[1] < nextStart)) {
        nextStart = entry[1];
      }
    }
    const fallback: TimeSlotRow = importedDefault(node, previous, defaultRows.get(node) ?? null, nextStart);
    const candidate: TimeSlotRow = new TimeSlotRow(
      node,
      start !== null ? start : fallback.start,
      end !== null ? end : fallback.end
    );
    // 保留显式的来源时钟(哪怕它有错, 交给确认框的校验器报错);
    // 生成值不能把不完整的来源行变成不可能的区间。
    const usable: boolean = (start !== null && end !== null) || fitsImportedGap(candidate, previous, nextStart);
    rows.push(usable ? candidate : new TimeSlotRow(node, start ?? '', end ?? ''));
  }
  return buildTimeJsonFromRows(rows);
}

/**
 * 课程的有效时间区间 — 对齐 Android TimeTableUtils.effectiveCourseTime。
 *
 * 非常规时间的课用自己声明的起止; 其余按节次从作息表取首节 start 与末节 end。
 * 节次缺失或 step 非法 → null(调用方回退到节次区间比较)。
 */
export function effectiveCourseTime(
  isIrregularTime: boolean,
  startTime: string,
  endTime: string,
  startNode: number,
  step: number,
  timeJson: string
): [string, string] | null {
  if (isIrregularTime) {
    const s: string = startTime.trim();
    const e: string = endTime.trim();
    if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(s)) return null;
    if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(e)) return null;
    return [s, e];
  }
  if (step <= 0) return null;
  const endNode: number = startNode + step - 1;
  const nodes = parseNodes(timeJson);
  if (nodes.length === 0) return null;
  const first: NodeTime | undefined = nodes.find((n: NodeTime): boolean => n.node === startNode);
  const last: NodeTime | undefined = nodes.find((n: NodeTime): boolean => n.node === endNode);
  if (first === undefined || last === undefined) return null;
  return [first.start, last.end];
}

/**
 * 第一门课缺失的节次 — 对齐 Android TimeTableUtils.firstMissingCourseNode。
 *
 * 自定义时间与非法 step 的课不参与(它们不占节次网格)。
 * 返回 null = 所有课都有对应的作息行。
 */
export function firstMissingCourseNode(courses: CourseEntity[], rows: TimeSlotRow[]): number | null {
  const nodes: number[] = Array.from(new Set(rows.map((r: TimeSlotRow): number => r.node))).sort((a: number, b: number): number => a - b);
  if (nodes.length === 0) return null;
  for (const course of courses) {
    if (course.ownTime || course.isIrregularTime || course.step <= 0) continue;
    let expected: number = course.startNode;
    const last: number = expected + course.step - 1;
    for (const node of nodes) {
      if (node < expected) continue;
      if (node > expected) break;
      expected++;
      if (expected > last) break;
    }
    if (expected <= last) return expected;
  }
  return null;
}

/** Delete a node and renumber remaining to 1..N */
export function removeAndRenumber(rows: TimeSlotRow[], node: number): TimeSlotRow[] {
  const filtered = rows.filter(r => r.node !== node);
  return filtered.map((r, idx) => new TimeSlotRow(idx + 1, r.start, r.end));
}

/** Append an empty slot row (node = max+1, times blank) */
export function appendEmptyRow(rows: TimeSlotRow[]): TimeSlotRow[] {
  const maxNode = rows.length > 0 ? Math.max(...rows.map(r => r.node)) : 0;
  const nextNode = maxNode + 1;
  const result = rows.slice();
  result.push(new TimeSlotRow(nextNode, '', ''));
  return result;
}

export class TimeTableUtils {
  static DEFAULT_TIME_JSON: string = DEFAULT_TIME_JSON;
  static parseTimeSlotRows(json: string): TimeSlotRow[] { return parseTimeSlotRows(json); }
  static buildTimeJsonFromRows(rows: TimeSlotRow[]): string { return buildTimeJsonFromRows(rows); }
  static appendEmptyRow(rows: TimeSlotRow[]): TimeSlotRow[] { return appendEmptyRow(rows); }
  static timeSlotsFor(timeJson: string): TimeSlot[] { return timeSlotsFor(timeJson); }
  static removeAndRenumber(rows: TimeSlotRow[], node: number): TimeSlotRow[] { return removeAndRenumber(rows, node); }
}

// ─── Smart defaults for 12-slot schedule ──────────────────

/** Match Android's range-based smart defaults — groups multi-period blocks together. */
function smartStartDefault(node: number): string {
  if (node <= 2) return '08:00';
  if (node <= 4) return '10:00';
  if (node <= 6) return '14:00';
  if (node <= 8) return '16:00';
  if (node <= 10) return '19:00';
  return '20:50';
}

function smartEndDefault(node: number): string {
  if (node <= 2) return '09:40';
  if (node <= 4) return '11:40';
  if (node <= 6) return '15:40';
  if (node <= 8) return '17:40';
  if (node <= 10) return '20:40';
  return '22:30';
}
// ─── 名称占用与撞名顺延 (原 pages/PeriodTablesPage.ets 本地实现上移) ──────
// 仓储层 ScheduleRepository.duplicateTable 也要用 — model 层 import pages/ 会
// 层次倒挂+循环依赖 (PeriodTablesPage 依赖 ScheduleRepository), 故并入本 utils。

/**
 * 名称是否已被占用 — 课表与作息表全域互斥(用户 2026-09-16: 整个系统不能有相同名称)。
 *
 * 等同 Android TimeTableUtils.isTableNameTaken 的简化形态:
 * 名字在课表名列表或作息表名列表里已存在(忽略大小写)就返回 true。
 * 纯函数 — 名单由调用方查好传入, 本函数零库访问。
 */
export function isTableNameTaken(
  name: string,
  existingTableNames: string[],
  existingPeriodTableNames: string[]
): boolean {
  const candidate = name.trim();
  if (candidate === '') {
    return false;
  }
  const lower = candidate.toLowerCase();
  for (const n of existingTableNames) {
    if (n.toLowerCase() === lower) {
      return true;
    }
  }
  for (const n of existingPeriodTableNames) {
    if (n.toLowerCase() === lower) {
      return true;
    }
  }
  return false;
}

/**
 * 撞名自动顺延: 原名 → 原名2 → 原名3…(复制预填名用)。
 * 兼容历史 "名字(2)" 形态, 顺延跳过 plain 与 paren 两种占用。
 * 等同 Android TimeTableUtils.suggestUniqueName。
 */
export function suggestUniqueName(
  base: string,
  existingTableNames: string[],
  existingPeriodTableNames: string[],
  defaultName: string = ''
): string {
  const effective = base.trim() === '' ? defaultName : base;
  if (!isTableNameTaken(effective, existingTableNames, existingPeriodTableNames)) {
    return effective;
  }
  let index = 2;
  while (isTableNameTaken(`${effective}${index}`, existingTableNames, existingPeriodTableNames) ||
    isTableNameTaken(`${effective}(${index})`, existingTableNames, existingPeriodTableNames)) {
    index++;
  }
  return `${effective}${index}`;
}

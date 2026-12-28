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

import { BreakOption, CourseEntity, DurationOption, SmartPeriodConfig, TimeSlotRow } from '../model/ScheduleData';
import { Context } from '@kit.AbilityKit';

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

/** Parse timeJson -> editable rows (preserves array order, edge 元数据一并读出) */
export function parseTimeSlotRows(timeJson: string): TimeSlotRow[] {
  try {
    if (timeJson.trim().length === 0) {
      return [];
    }
    const arr: object[] = JSON.parse(timeJson) as object[];
    return arr.map((o: object, i: number): TimeSlotRow => {
      const rec = o as Record<string, Object>;
      return new TimeSlotRow(
        (rec['node'] as number) ?? (i + 1),
        (rec['start'] as string) ?? smartStartDefault(i + 1),
        (rec['end'] as string) ?? smartEndDefault(i + 1),
        parseEdgeClass((rec['edge'] as string) ?? '')
      );
    });
  } catch (e) {
    console.error('TimeTableUtils: parseTimeSlotRows failed', e);
    const rows: TimeSlotRow[] = [];
    for (let node = 1; node <= 12; node++) {
      rows.push(new TimeSlotRow(node, smartStartDefault(node), smartEndDefault(node)));
    }
    return rows;
  }
}

/** JSON 序列化行 — edge 为 undefined 时 JSON.stringify 自动省略该键 */
class SerializedTimeSlotRow {
  node: number = 0;
  start: string = '';
  end: string = '';
  edge?: string;
}

/** Rows -> timeJson — edge 行带 "edge" 键, 标准行不带 (Android buildTimeJsonFromRows) */
export function buildTimeJsonFromRows(rows: TimeSlotRow[]): string {
  const objs: SerializedTimeSlotRow[] = [];
  for (const r of rows) {
    const obj: SerializedTimeSlotRow = new SerializedTimeSlotRow();
    obj.node = r.node;
    obj.start = r.start.trim();
    obj.end = r.end.trim();
    if (r.edgeClass.length > 0) {
      obj.edge = r.edgeClass;
    }
    objs.push(obj);
  }
  return JSON.stringify(objs);
}

// ─── 显示净化 (Android TimeTableUtils.sanitizeTimeJsonForDisplay, kt:755-781) ───

/** 显示净化缓存 — kt displayCache 同位; 简单容量上限防膨胀 */
const displaySanitizeCache: Map<string, string> = new Map<string, string>();
const DISPLAY_SANITIZE_CACHE_MAX: number = 64;

/**
 * 格式级展示归一化 — 1:1 翻译 kt sanitizeTimeJsonForDisplayUncached (kt:766-781):
 * 只 trim「合法钟点」的 start/end 首尾空白; 非法值原样保留 (可诊断),
 * 绝不修复重叠/猜 AM-PM/编造时长/写存储。无改动 → 返回原串。
 */
export function sanitizeTimeJsonForDisplay(timeJson: string): string {
  const cached: string | undefined = displaySanitizeCache.get(timeJson);
  if (cached !== undefined) {
    return cached;
  }
  const result: string = sanitizeTimeJsonForDisplayUncached(timeJson);
  if (displaySanitizeCache.size >= DISPLAY_SANITIZE_CACHE_MAX) {
    displaySanitizeCache.clear();
  }
  displaySanitizeCache.set(timeJson, result);
  return result;
}

function sanitizeTimeJsonForDisplayUncached(timeJson: string): string {
  let parsed: object;
  try {
    parsed = JSON.parse(timeJson) as object;
  } catch (e) {
    return timeJson;
  }
  // kt JSONArray(timeJson) 对非数组抛错 → runCatching 回落原串
  if (!Array.isArray(parsed)) {
    return timeJson;
  }
  const arr: object[] = parsed as object[];
  let changed: boolean = false;
  for (const item of arr) {
    // kt optJSONObject: 非对象项 (数字/字符串/数组/null) 跳过
    if (item === null || typeof item !== 'object' || Array.isArray(item)) {
      continue;
    }
    const rec = item as Record<string, Object>;
    for (const key of ['start', 'end']) {
      const raw: Object = rec[key];
      if (typeof raw !== 'string') {
        continue;
      }
      const value: string = raw as string;
      if (parsePeriodClock(value) >= 0 && value !== value.trim()) {
        rec[key] = value.trim();
        changed = true;
      }
    }
  }
  return changed ? JSON.stringify(arr) : timeJson;
}

// ─── 课表外节次 (issue#23 / Android TimeTableUtils 边缘节次机制) ───

/** edge 字段解析: 'before'/'after' 之外的值 = 标准行 (Android parseEdgeClass) */
function parseEdgeClass(s: string): string {
  const v: string = s.toLowerCase();
  if (v === 'before' || v === 'after') {
    return v;
  }
  return '';
}

/** timeJson 中 1..N 的最大连续 N — 标准节次上界; edge 行不参与, 全删/异常返回 0 */
export function maxContiguousFromOne(rows: TimeSlotRow[]): number {
  const standardNodes: Set<number> = new Set<number>();
  for (const r of rows) {
    if (r.edgeClass.length === 0) {
      standardNodes.add(r.node);
    }
  }
  if (!standardNodes.has(1)) {
    return 0;
  }
  let n: number = 1;
  while (standardNodes.has(n + 1)) {
    n++;
  }
  return n;
}

/** 标准 1..N 连续节次上界 (edge 行不参与) — 标准卡 startNode/step 取值范围上界 */
export function maxStandardNode(timeJson: string): number {
  return maxContiguousFromOne(parseTimeSlotRows(timeJson));
}

/** 新增边缘节次节点: Before 无前置=0 否则 min-1; After 无后置=maxStd+1 否则 max+1 */
export function insertEdgeNode(timeJson: string, edgeClass: string, start: string, end: string): string {
  const rows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
  let newNode: number;
  if (edgeClass === 'before') {
    let min: number | null = null;
    for (const r of rows) {
      if (r.edgeClass === 'before' && (min === null || r.node < min)) {
        min = r.node;
      }
    }
    newNode = min === null ? 0 : min - 1;
  } else {
    const maxStd: number = maxContiguousFromOne(rows);
    let max: number | null = null;
    for (const r of rows) {
      if (r.edgeClass === 'after' && (max === null || r.node > max)) {
        max = r.node;
      }
    }
    newNode = max === null ? maxStd + 1 : max + 1;
  }
  return buildTimeJsonFromRows([...rows, new TimeSlotRow(newNode, start, end, edgeClass)]);
}

/** 修改边缘槽位默认时间 — 仅 edge 行可改, 节点不存在或为标准行原样返回 */
export function updateEdgeNodeTimes(timeJson: string, node: number, start: string, end: string): string {
  const rows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
  const target: TimeSlotRow | undefined = rows.find((r: TimeSlotRow): boolean => r.node === node);
  if (target === undefined || target.edgeClass.length === 0) {
    return timeJson;
  }
  return buildTimeJsonFromRows(rows.map((r: TimeSlotRow): TimeSlotRow => {
    if (r.node === node) {
      return new TimeSlotRow(r.node, start, end, r.edgeClass);
    }
    return r;
  }));
}

/** 候选节次 (issue#23 §2.2): exists=true=复用已有槽位(带默认时间); false=新建(时间待填) */
export class EdgeCandidate {
  node: number;
  start: string;
  end: string;
  exists: boolean;

  constructor(node: number, start: string, end: string, exists: boolean) {
    this.node = node;
    this.start = start;
    this.end = end;
    this.exists = exists;
  }

  /** 候选归属: Before 组节点 <= 0, After 组节点 > 0 (edgeCandidates 构造保证) */
  get edgeClass(): string {
    return this.node <= 0 ? 'before' : 'after';
  }
}

/** 候选集合: Before 组升序(新建候选在首) + After 组升序(新建候选在尾), 禁止跳号 */
export function edgeCandidates(timeJson: string): EdgeCandidate[] {
  const rows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
  const beforeSlots: TimeSlotRow[] = rows.filter((r: TimeSlotRow): boolean => r.edgeClass === 'before')
    .sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  const afterSlots: TimeSlotRow[] = rows.filter((r: TimeSlotRow): boolean => r.edgeClass === 'after')
    .sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  const maxStd: number = maxContiguousFromOne(rows);
  const minBefore: number | null = beforeSlots.length > 0 ? beforeSlots[0].node : null;
  const maxAfter: number | null = afterSlots.length > 0 ? afterSlots[afterSlots.length - 1].node : null;
  const newBefore: number = (minBefore !== null ? minBefore : 1) - 1;
  const newAfter: number = (maxAfter !== null ? maxAfter : maxStd) + 1;
  const beforeGroup: EdgeCandidate[] = [new EdgeCandidate(newBefore, '', '', false)];
  for (const r of beforeSlots) {
    beforeGroup.push(new EdgeCandidate(r.node, r.start, r.end, true));
  }
  const afterGroup: EdgeCandidate[] = [];
  for (const r of afterSlots) {
    afterGroup.push(new EdgeCandidate(r.node, r.start, r.end, true));
  }
  afterGroup.push(new EdgeCandidate(newAfter, '', '', false));
  return [...beforeGroup, ...afterGroup];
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
  const count: number = Math.max(declared, requiredNodeCount, 1);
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
  // 课前时段(节号 <=0)不在 1..count 内, 原样带过来, 否则导入确认页会丢掉它们
  const edgeKeys: number[] = Array.from(nodeKeys).filter((n: number): boolean => n < 1)
    .sort((a: number, b: number): number => a - b);
  for (const node of edgeKeys) {
    const incomingRow: TimeSlotRow | undefined = inc.get(node);
    const complete: boolean = incomingRow !== undefined &&
      incomingRow.start.trim().length > 0 && incomingRow.end.trim().length > 0;
    const row: TimeSlotRow = (complete ? incomingRow : (cur.get(node) ?? incomingRow)) as TimeSlotRow;
    rows.push(new TimeSlotRow(node, row.start, row.end, row.edgeClass));
  }
  for (let node = 1; node <= count; node++) {
    const incomingRow: TimeSlotRow | undefined = inc.get(node);
    const currentRow: TimeSlotRow | undefined = cur.get(node);
    const start: string | null = incomingRow && incomingRow.start.trim().length > 0
      ? incomingRow.start
      : (currentRow && currentRow.start.trim().length > 0 ? currentRow.start : null);
    const end: string | null = incomingRow && incomingRow.end.trim().length > 0
      ? incomingRow.end
      : (currentRow && currentRow.end.trim().length > 0 ? currentRow.end : null);
    // 兜底时间只接在标准节次之后, 课前时段不算上一节
    const previous: TimeSlotRow | null = rows.length > 0 && rows[rows.length - 1].node >= 1
      ? rows[rows.length - 1] : null;
    const edgeClass: string = incomingRow?.edgeClass || currentRow?.edgeClass || '';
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
      end !== null ? end : fallback.end,
      edgeClass
    );
    // 保留显式的来源时钟(哪怕它有错, 交给确认框的校验器报错);
    // 生成值不能把不完整的来源行变成不可能的区间。
    const usable: boolean = (start !== null && end !== null) || fitsImportedGap(candidate, previous, nextStart);
    rows.push(usable ? candidate : new TimeSlotRow(node, start ?? '', end ?? '', edgeClass));
  }
  return buildTimeJsonFromRows(rows);
}

/**
 * 宽松时钟解析 — 对齐 Android parseFlexibleLocalTime: 接受 "8:00" 与带秒写法。
 * 归一为 "HH:mm"; 秒读不出按 0, 超出范围视为无效。
 */
function flexibleClock(raw: string): string | null {
  const parts: string[] = raw.trim().split(':');
  if (parts.length < 2 || !/^\d+$/.test(parts[0]) || !/^\d+$/.test(parts[1])) return null;
  const hour: number = Number(parts[0]);
  const minute: number = Number(parts[1]);
  const second: number = parts.length > 2 && /^\d+$/.test(parts[2]) ? Number(parts[2]) : 0;
  if (hour > 23 || minute > 59 || second > 59) return null;
  return `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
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
    const s: string | null = flexibleClock(startTime);
    const e: string | null = flexibleClock(endTime);
    if (s === null || e === null) return null;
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

/** 未完成空白卡判定 — Android TimeSlotRow.pendingManualInsertion 字段 */
function isPendingRow(row: TimeSlotRow): boolean {
  return row.pendingManualInsertion;
}

/** 行拷贝 — ArkTS 无 Kotlin copy(), 显式构造保留全部身份字段 (含 pending 标志) */
function copyRow(row: TimeSlotRow): TimeSlotRow {
  return new TimeSlotRow(row.node, row.start, row.end, row.edgeClass, row.pendingManualInsertion);
}

/**
 * 手动行重排 (Android TimeTableUtils.kt:619-628 renumberManualRows): 标准行重编号
 * 1..N, Before 保留原号, After 顺延为 标准行数+序号+1; 输出顺序 = before +
 * 已完成标准行 + after + 未完成卡。
 */
function renumberManualRows(rows: TimeSlotRow[]): TimeSlotRow[] {
  const standard: TimeSlotRow[] = [];
  const before: TimeSlotRow[] = [];
  const after: TimeSlotRow[] = [];
  for (const r of rows) {
    if (r.edgeClass === 'before') {
      before.push(copyRow(r));
    } else if (r.edgeClass === 'after') {
      after.push(copyRow(r));
    } else {
      standard.push(copyRow(r));
    }
  }
  for (let i = 0; i < standard.length; i++) {
    standard[i].node = i + 1;
  }
  before.sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  for (let i = 0; i < after.length; i++) {
    after[i].node = standard.length + i + 1;
  }
  after.sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  const established: TimeSlotRow[] =
    standard.filter((r: TimeSlotRow): boolean => !r.pendingManualInsertion);
  const unfinished: TimeSlotRow[] =
    standard.filter((r: TimeSlotRow): boolean => r.pendingManualInsertion);
  return [...before, ...established, ...after, ...unfinished];
}

/**
 * Android :481-485: 删某 node 后重排 — 保留 Before 身份并顺延 After 节次。
 */
export function removeAndRenumber(rows: TimeSlotRow[], node: number): TimeSlotRow[] {
  return renumberManualRows(rows.filter((r: TimeSlotRow): boolean => r.node !== node));
}

/**
 * Android :611-617: 追加标准节次, 时间留空; 节点 = 标准行计数+1 (不计边缘行);
 * 空白卡挪到视觉尾部 — 即便有边缘行, 用户也在尾部编辑空白卡。
 */
export function appendEmptyRow(rows: TimeSlotRow[]): TimeSlotRow[] {
  const nextNode: number =
    rows.filter((r: TimeSlotRow): boolean => r.edgeClass === '').length + 1;
  const numbered: TimeSlotRow[] =
    renumberManualRows(rows.concat([new TimeSlotRow(nextNode, '', '')]));
  let added: TimeSlotRow | null = null;
  for (const r of numbered) {
    if (r.edgeClass === '' && r.node === nextNode) {
      added = r;
      break;
    }
  }
  // Android single 硬约束的防御式等价: renumber 输出必含该行 (构造保证)
  if (added === null) {
    return numbered;
  }
  return numbered.filter((r: TimeSlotRow): boolean => r !== added).concat([added]);
}

/** Android :630-634 completeManualStart: 双钟点合法 (HH:mm 且 end > start) 才算完成 */
function completeManualStart(row: TimeSlotRow): number | null {
  const first: number = parsePeriodClock(row.start);
  const last: number = parsePeriodClock(row.end);
  if (first < 0 || last < 0 || last <= first) {
    return null;
  }
  return first;
}

/**
 * Android :640-667 updateManualRowTime: 新完成的空白卡双钟点合法即按钟序入位
 * (插入点 = 首个开始时间晚于新卡的已完成行; 等钟点保持既有卡在前);
 * 未完成/倒序输入原地留置; 改已完成卡保持 node 不动。标准身份 1..N,
 * After 顺延并保留元数据。持久化沿用各编辑页既有课程重映射/共享表策略。
 */
export function updateManualRowTime(rows: TimeSlotRow[], node: number,
  start: string | null, end: string | null): TimeSlotRow[] {
  let previous: TimeSlotRow | null = null;
  for (const r of rows) {
    if (r.node === node) {
      previous = r;
      break;
    }
  }
  if (previous === null) {
    return rows;
  }
  const updated: TimeSlotRow = new TimeSlotRow(node,
    start !== null ? start : previous.start,
    end !== null ? end : previous.end,
    previous.edgeClass, previous.pendingManualInsertion);
  const completedStart: number | null =
    previous.edgeClass === '' && previous.pendingManualInsertion
      ? completeManualStart(updated) : null;
  const completed: TimeSlotRow = completedStart !== null
    ? new TimeSlotRow(node, updated.start, updated.end, updated.edgeClass, false)
    : updated;
  const edited: TimeSlotRow[] = rows.map((r: TimeSlotRow): TimeSlotRow =>
    r.node === node ? completed : r);
  if (completedStart === null) {
    return edited;
  }
  const others: TimeSlotRow[] =
    edited.filter((r: TimeSlotRow): boolean => r.edgeClass === '' && r.node !== node);
  const established: TimeSlotRow[] =
    others.filter((r: TimeSlotRow): boolean => !r.pendingManualInsertion);
  const unfinished: TimeSlotRow[] =
    others.filter((r: TimeSlotRow): boolean => r.pendingManualInsertion);
  let insertionIndex: number = established.length;
  for (let i = 0; i < established.length; i++) {
    const st: number = parsePeriodClock(established[i].start);
    if (st >= 0 && st > completedStart) {
      insertionIndex = i;
      break;
    }
  }
  const ordered: TimeSlotRow[] = established.slice(0, insertionIndex)
    .concat([completed], established.slice(insertionIndex), unfinished);
  return renumberManualRows(
    edited.filter((r: TimeSlotRow): boolean => r.edgeClass !== '').concat(ordered));
}

/**
 * Android :951-962 removeEdgeNodeIfUnused: 仅边缘行且无课程引用才回收;
 * 标准节点绝不回收 (edgeClass 硬闸), 仍有引用时原样保留。
 */
export function removeEdgeNodeIfUnused(timeJson: string, edgeNode: number,
  usedNodes: Set<number>): string {
  const rows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
  let target: TimeSlotRow | null = null;
  for (const r of rows) {
    if (r.node === edgeNode) {
      target = r;
      break;
    }
  }
  if (target === null || target.edgeClass === '' || usedNodes.has(edgeNode)) {
    return timeJson;
  }
  return buildTimeJsonFromRows(rows.filter((r: TimeSlotRow): boolean => r.node !== edgeNode));
}

/**
 * Android :964-979 reclaimUnusedEdgeNodes: before + after 双向扫描回收
 * 未被引用的边缘节点。被引用判定: 课的 startNode..startNode+step-1 含该节点号。
 */
export function reclaimUnusedEdgeNodes(timeJson: string, usedNodes: Set<number>): string {
  let json: string = timeJson;
  for (const n of edgeNodesOf(json, 'before')) {
    json = removeEdgeNodeIfUnused(json, n, usedNodes);
  }
  for (const n of edgeNodesOf(json, 'after')) {
    json = removeEdgeNodeIfUnused(json, n, usedNodes);
  }
  return json;
}

/**
 * Android :981-994 edgeNodesOf: 列某方向边缘节点号 — Before 降序 / After 升序
 * (最近插入的在前, 与用户加节习惯一致)。
 */
export function edgeNodesOf(timeJson: string, edgeClass: string): number[] {
  const nodes: number[] = [];
  for (const r of parseTimeSlotRows(timeJson)) {
    if (r.edgeClass === edgeClass) {
      nodes.push(r.node);
    }
  }
  nodes.sort((a: number, b: number): number => edgeClass === 'before' ? b - a : a - b);
  return nodes;
}

// ─── 渲染期槽位方案 (Android TimeTableUtils.kt 用户反馈 2026-09-09/16 1:1) ───

/** 占位行权重可见下限 — 低于它渲染层减 gap/padding 后内容高度不足, 时间文字隐形 (Android PLACEHOLDER_MIN_WEIGHT) */
export const PLACEHOLDER_MIN_WEIGHT: number = 0.36;

/** 解析 "HH:mm" → 当日分钟数; 非法 → null */
function parseHmMinutes(raw: string): number | null {
  const parts: string[] = raw.split(':');
  if (parts.length !== 2) {
    return null;
  }
  const h: number = parseInt(parts[0], 10);
  const m: number = parseInt(parts[1], 10);
  if (Number.isNaN(h) || Number.isNaN(m) || parts[0].length < 2 || parts[1].length < 2) {
    return null;
  }
  return h * 60 + m;
}

/** 当日分钟数 → "HH:mm" */
function hmMinutesToClock(minutes: number): string {
  const h: number = Math.floor(minutes / 60);
  const m: number = minutes - h * 60;
  const hh: string = h < 10 ? '0' + h : '' + h;
  const mm: string = m < 10 ? '0' + m : '' + m;
  return `${hh}:${mm}`;
}

/** 分钟差, 下限 1 (Android minutes coerceAtLeast(1)) */
function minutesBetween(a: number, b: number): number {
  return Math.max(1, b - a);
}

/** 渲染行 — 标准节次行或渲染期合成的占位行 (Android TimeSlot.isPlaceholder 同义) */
export class RenderRow {
  node: number = 0;
  start: string = '';
  end: string = '';
  isPlaceholder: boolean = false;
  constructor(node: number, start: string, end: string, isPlaceholder: boolean) {
    this.node = node;
    this.start = start;
    this.end = end;
    this.isPlaceholder = isPlaceholder;
  }
}

/** 渲染期槽位方案 — 标准行 + 占位行 + 每行渲染权重 (Android RenderSlotPlan 同义) */
export class RenderSlotPlan {
  rows: RenderRow[] = [];
  weights: number[] | null = null;
  constructor(rows: RenderRow[], weights: number[] | null) {
    this.rows = rows;
    this.weights = weights;
  }
}

/**
 * 为当前可见课程合成渲染槽位表 (纯函数, Android buildRenderSlotPlan 1:1):
 *   非常规课(ownTime)结束时间终止在某节次空隙内时, 该空隙合成一个占位行,
 *   范围 = 各溢出课与空隙交集的贪心并包; 连续跨节空隙不合成;
 *   无溢出 → 行表与 baseRows 完全一致 (weights = null)。
 * 占位行权重 = 自身分钟数 / 左邻标准行分钟数, 下限 PLACEHOLDER_MIN_WEIGHT。
 * 渲染期合成物, 绝不写回 timeJson。
 */
export function buildRenderSlotPlan(courses: CourseEntity[], baseRows: TimeSlotRow[]): RenderSlotPlan {
  const out: RenderRow[] = [];
  if (baseRows.length === 0) {
    return new RenderSlotPlan(out, null);
  }
  // 空隙下标 → (占位起点, 占位终点) — 单位: 当日分钟数
  const gapLo: number[] = [];
  const gapHi: number[] = [];
  const hasPh: boolean[] = [];
  for (let i = 0; i < baseRows.length - 1; i++) {
    gapLo.push(0);
    gapHi.push(0);
    hasPh.push(false);
  }
  for (let ci = 0; ci < courses.length; ci++) {
    const c: CourseEntity = courses[ci];
    if (!c.ownTime) {
      continue;
    }
    const st: number | null = parseHmMinutes(c.startTime ?? '');
    const et: number | null = parseHmMinutes(c.endTime ?? '');
    if (st === null || et === null || et <= st) {
      continue;
    }
    for (let gi = 0; gi < baseRows.length - 1; gi++) {
      const leftEnd: number | null = parseHmMinutes(baseRows[gi].end);
      const rightStart: number | null = parseHmMinutes(baseRows[gi + 1].start);
      if (leftEnd === null || rightStart === null) {
        continue;
      }
      if (et > leftEnd && et <= rightStart) {
        if (!hasPh[gi]) {
          hasPh[gi] = true;
          gapLo[gi] = leftEnd;
          gapHi[gi] = et;
        } else {
          gapLo[gi] = Math.min(gapLo[gi], leftEnd);
          gapHi[gi] = Math.max(gapHi[gi], et);
        }
      }
    }
  }
  let any: boolean = false;
  for (let i = 0; i < hasPh.length; i++) {
    if (hasPh[i]) {
      any = true;
      break;
    }
  }
  if (!any) {
    for (let i = 0; i < baseRows.length; i++) {
      const b: TimeSlotRow = baseRows[i];
      out.push(new RenderRow(b.node, b.start, b.end, false));
    }
    return new RenderSlotPlan(out, null);
  }
  const weights: number[] = [];
  for (let i = 0; i < baseRows.length; i++) {
    const b: TimeSlotRow = baseRows[i];
    out.push(new RenderRow(b.node, b.start, b.end, false));
    weights.push(1);
    if (i < hasPh.length && hasPh[i]) {
      out.push(new RenderRow(-1, hmMinutesToClock(gapLo[i]), hmMinutesToClock(gapHi[i]), true));
      const bs: number | null = parseHmMinutes(b.start);
      const be: number | null = parseHmMinutes(b.end);
      const baseMin: number = bs !== null && be !== null ? minutesBetween(bs, be) : 1;
      weights.push(Math.max(minutesBetween(gapLo[i], gapHi[i]) / baseMin, PLACEHOLDER_MIN_WEIGHT));
    }
  }
  return new RenderSlotPlan(out, weights);
}

/**
 * 把课程起止时间映射到「行坐标」: 1.0 = 一整行, 小数 = 该行内按时间的比例
 * (Android timeToFractionalRows 1:1)。不可解析 / 结束≤开始 / 退化 → null,
 * 调用方退回整格吸附。
 */
export function timeToFractionalRows(startTime: string, endTime: string, rows: RenderRow[]): number[] | null {
  if (rows.length === 0) {
    return null;
  }
  const st: number | null = parseHmMinutes(startTime);
  const et: number | null = parseHmMinutes(endTime);
  if (st === null || et === null || et <= st) {
    return null;
  }
  const firstStart: number | null = parseHmMinutes(rows[0].start);
  const lastEnd: number | null = parseHmMinutes(rows[rows.length - 1].end);
  if (firstStart === null || lastEnd === null) {
    return null;
  }
  const fs: number = firstStart as number;
  const le: number = lastEnd as number;
  const pos = (t: number): number => {
    if (t <= fs) {
      return 0;
    }
    if (t >= le) {
      return rows.length;
    }
    for (let i = 0; i < rows.length; i++) {
      const rs: number | null = parseHmMinutes(rows[i].start);
      const re: number | null = parseHmMinutes(rows[i].end);
      if (rs === null || re === null) {
        continue;
      }
      if (t >= rs && t <= re) {
        const dur: number = minutesBetween(rs, re);
        return i + minutesBetween(rs, t) / dur;
      }
    }
    // 空隙: 全部归属下一行顶端
    for (let i = 0; i < rows.length; i++) {
      const rs: number | null = parseHmMinutes(rows[i].start);
      if (rs !== null && rs > t) {
        return i;
      }
    }
    return rows.length;
  };
  const startFrac: number = pos(st);
  const endFrac: number = pos(et);
  if (endFrac <= startFrac) {
    return null;
  }
  const pair: number[] = [startFrac, endFrac];
  return pair;
}

/** 占位行文字适配检测 (Android placeholderTextFits 1:1): 行内容区高放得下要求高度才显示文字 */
export function placeholderTextFits(rowWeight: number, rowHeightDp: number, gapDp: number,
  requiredTextHeightDp: number): boolean {
  return rowHeightDp * rowWeight - gapDp >= requiredTextHeightDp;
}

/** 占位行展开权重 = 正好显示完时间文字, 恒 < 1 (Android placeholderExpandedWeight 1:1) */
export function placeholderExpandedWeight(rowHeightDp: number, gapDp: number,
  requiredTextHeightDp: number): number {
  return Math.min((requiredTextHeightDp + gapDp) / rowHeightDp, 0.99);
}

/** "HH:mm" 严格解析 → 当日分钟数 (Android LocalTime.parse 等价: 两位数字格式); 非法 → null */
function parseHHmmStrict(raw: string): number | null {
  const m: RegExpExecArray | null = /^([01][0-9]|2[0-3]):([0-5][0-9])$/.exec(raw.trim());
  if (m === null) {
    return null;
  }
  return parseInt(m[1], 10) * 60 + parseInt(m[2], 10);
}

/** inferSmartPeriodConfig 行解析产物 */
interface ParsedRow {
  start: number;
  end: number;
  duration: number;
}

/**
 * 从手动标准行推断智慧节次配置 (Android TimeTableUtils.kt:376-438 inferSmartPeriodConfig)。
 * 边缘行忽略; 行畸形/倒序/断号 → null; previous 非空时按分钟承接既有分组对象。
 */
export function inferSmartPeriodConfig(rows: TimeSlotRow[],
  previous: SmartPeriodConfig | null): SmartPeriodConfig | null {
  const standard: TimeSlotRow[] = rows.filter((r: TimeSlotRow): boolean => r.edgeClass.length === 0)
    .sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  if (standard.length === 0 || standard[0].node !== 1) {
    return null;
  }
  for (let i = 0; i < standard.length; i++) {
    if (standard[i].node !== i + 1) {
      return null;
    }
  }
  const parsed: ParsedRow[] = [];
  for (const row of standard) {
    const s: number | null = parseHHmmStrict(row.start);
    const e: number | null = parseHHmmStrict(row.end);
    if (s === null || e === null || e <= s) {
      return null;
    }
    parsed.push({ start: s, end: e, duration: e - s });
  }
  for (let i = 1; i < parsed.length; i++) {
    if (parsed[i].start < parsed[i - 1].end) {
      return null;
    }
  }
  // Kotlin mode(): 众数, 平票取首个出现
  const modeOf = (values: number[]): number => {
    const counts = new Map<number, number>();
    for (const v of values) {
      counts.set(v, (counts.get(v) ?? 0) + 1);
    }
    let best: number = values[0];
    let bestCount: number = 0;
    for (const v of values) {
      const c: number = counts.get(v) ?? 0;
      if (c > bestCount) {
        best = v;
        bestCount = c;
      }
    }
    return best;
  };
  const primaryMinutes: number = modeOf(parsed.map((p: ParsedRow): number => p.duration));
  // 非主流时长 → duration 分组 (首现顺序)
  const durMins: number[] = [];
  for (const d of parsed.map((p: ParsedRow): number => p.duration)) {
    if (d !== primaryMinutes && durMins.indexOf(d) === -1) {
      durMins.push(d);
    }
  }
  const previousDurations: Map<number, DurationOption> = new Map();
  if (previous !== null) {
    for (const opt of previous.durations) {
      previousDurations.set(opt.minutes, opt);
    }
  }
  const durations: DurationOption[] = durMins.map((minutes: number): DurationOption => {
    const reused: DurationOption | undefined = previousDurations.get(minutes);
    return reused !== undefined ? reused
      : new DurationOption({ minutes: minutes, isLong: minutes > primaryMinutes });
  });
  const durationIndex = new Map<number, number>();
  for (let i = 0; i < durations.length; i++) {
    durationIndex.set(durations[i].minutes, i);
  }
  const periodAssignments: Array<number | null> = parsed.map((p: ParsedRow): number | null => {
    const idx: number | undefined = durationIndex.get(p.duration);
    return idx !== undefined ? idx : null;
  });
  // 相邻行间隙 → transition 分钟数
  const transitionMinutes: number[] = [];
  for (let i = 1; i < parsed.length; i++) {
    transitionMinutes.push(parsed[i].start - parsed[i - 1].end);
  }
  const breakMins: number[] = [];
  for (const t of transitionMinutes) {
    if (t > 0 && breakMins.indexOf(t) === -1) {
      breakMins.push(t);
    }
  }
  let minBreak: number = breakMins.length > 0 ? breakMins[0] : 0;
  for (const b of breakMins) {
    if (b < minBreak) {
      minBreak = b;
    }
  }
  const previousBreaks: Map<number, BreakOption> = new Map();
  if (previous !== null) {
    for (const opt of previous.breaks) {
      previousBreaks.set(opt.minutes, opt);
    }
  }
  const breaks: BreakOption[] = breakMins.map((minutes: number): BreakOption => {
    const reused: BreakOption | undefined = previousBreaks.get(minutes);
    return reused !== undefined ? reused
      : new BreakOption({ minutes: minutes, isLong: minutes > minBreak });
  });
  const breakIndex = new Map<number, number>();
  for (let i = 0; i < breaks.length; i++) {
    breakIndex.set(breaks[i].minutes, i);
  }
  const transitionAssignments: Array<number | null> = transitionMinutes.map((m: number): number | null => {
    const idx: number | undefined = breakIndex.get(m);
    return idx !== undefined ? idx : null;
  });
  return new SmartPeriodConfig({
    startTime: `${String(Math.floor(parsed[0].start / 60)).padStart(2, '0')}:${String(parsed[0].start % 60).padStart(2, '0')}`,
    periodMinutes: primaryMinutes,
    totalPeriods: parsed.length,
    breaks: breaks,
    transitionAssignments: transitionAssignments,
    durations: durations,
    periodAssignments: periodAssignments
  });
}

export class TimeTableUtils {
  static DEFAULT_TIME_JSON: string = DEFAULT_TIME_JSON;
  static parseTimeSlotRows(json: string): TimeSlotRow[] { return parseTimeSlotRows(json); }
  static buildTimeJsonFromRows(rows: TimeSlotRow[]): string { return buildTimeJsonFromRows(rows); }
  static appendEmptyRow(rows: TimeSlotRow[]): TimeSlotRow[] { return appendEmptyRow(rows); }
  static timeSlotsFor(timeJson: string): TimeSlot[] { return timeSlotsFor(timeJson); }
  static removeAndRenumber(rows: TimeSlotRow[], node: number): TimeSlotRow[] { return removeAndRenumber(rows, node); }
  // Android TimeTableUtils.kt:640-667: 手动行编辑统一入口 (类包装层, 调用点走 TimeTableUtils.xxx)
  static updateManualRowTime(rows: TimeSlotRow[], node: number,
    start: string | null, end: string | null): TimeSlotRow[] { return updateManualRowTime(rows, node, start, end); }
  // Android TimeSlotEditor.kt:101/:110 调用形态对齐: TimeTableUtils.inferSmartPeriodConfig(...)
  static inferSmartPeriodConfig(rows: TimeSlotRow[],
    previous: SmartPeriodConfig | null): SmartPeriodConfig | null { return inferSmartPeriodConfig(rows, previous); }
  // Android TimeTableUtils.kt:785 findConflictForSlot — 单行编辑实时冲突检测
  static findConflictForSlot(rows: TimeSlotRow[], targetNode: number): PeriodValidationResult | null {
    return findConflictForSlot(rows, targetNode);
  }
  // Android TimeTableUtils.kt:763 sanitizeTimeJsonForDisplay — 显示净化 (类包装层)
  static sanitizeTimeJsonForDisplay(timeJson: string): string { return sanitizeTimeJsonForDisplay(timeJson); }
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

// ─── 节次校验 (对齐 Android TimeTableUtils.PeriodValidationResult / validatePeriodRows / validateTimeJson) ───

/** HH:mm 分钟制时钟解析 — 对齐 Android parsePeriodClock: 严格 HH:mm, 非法返回 -1, 不猜测上下午 */
export function parseClockMinutes(raw: string): number {
  const value: string = raw.trim();
  if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value)) {
    return -1;
  }
  const parts: string[] = value.split(':');
  return parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10);
}

/**
 * 校验结果 — 等同 Android TimeTableUtils.PeriodValidationResult。
 * kind: 'valid' | 'empty' | 'invalidFormat' | 'endBeforeStart' | 'invalidData' | 'duplicateNode' | 'overlap'
 */
export class PeriodValidationResult {
  kind: string = 'valid';
  node: number = 0;
  rawStart: string = '';
  rawEnd: string = '';
  prevNode: number = 0;
  prevEnd: string = '';
  nextNode: number = 0;
  nextStart: string = '';

  constructor(kind: string = 'valid') {
    this.kind = kind;
  }

  /** 错误文案 — 经 Context 取本地化资源, 对齐 Android errorMessage(context); valid 返回空串 */
  errorMessage(ctx: Context): string {
    const rm = ctx.resourceManager;
    if (this.kind === 'empty') {
      return rm.getStringByNameSync('period_validation_empty');
    }
    if (this.kind === 'invalidFormat') {
      return rm.getStringByNameSync('period_validation_invalid_format', this.node);
    }
    if (this.kind === 'endBeforeStart') {
      return rm.getStringByNameSync('period_validation_end_before_start', this.node, this.rawStart, this.rawEnd);
    }
    if (this.kind === 'invalidData') {
      return rm.getStringByNameSync('period_validation_invalid_data');
    }
    if (this.kind === 'duplicateNode') {
      return rm.getStringByNameSync('period_validation_duplicate_node', this.node);
    }
    if (this.kind === 'overlap') {
      return rm.getStringByNameSync('period_validation_overlap', this.prevNode, this.prevEnd, this.nextNode, this.nextStart);
    }
    return '';
  }
}

/**
 * 校验节次行 — 身份、分钟钟点与时序, 不猜授课时长。
 * 等同 Android TimeTableUtils.validatePeriodRows: 重复节次 → 格式 → 结束晚于开始 → 按节次升序检查重叠。
 */
export function validatePeriodRows(rows: TimeSlotRow[]): PeriodValidationResult {
  if (rows.length === 0) {
    return new PeriodValidationResult('empty');
  }
  const seen: Set<number> = new Set<number>();
  const starts: number[] = [];
  const ends: number[] = [];
  const nodes: number[] = [];
  for (const row of rows) {
    if (seen.has(row.node)) {
      const dup = new PeriodValidationResult('duplicateNode');
      dup.node = row.node;
      return dup;
    }
    seen.add(row.node);
    const start: number = parseClockMinutes(row.start);
    const end: number = parseClockMinutes(row.end);
    if (start < 0 || end < 0) {
      const bad = new PeriodValidationResult('invalidFormat');
      bad.node = row.node;
      bad.rawStart = row.start;
      bad.rawEnd = row.end;
      return bad;
    }
    if (end <= start) {
      const bad = new PeriodValidationResult('endBeforeStart');
      bad.node = row.node;
      bad.rawStart = row.start;
      bad.rawEnd = row.end;
      return bad;
    }
    starts.push(start);
    ends.push(end);
    nodes.push(row.node);
  }
  const order: number[] = nodes.map((_v: number, i: number): number => i);
  order.sort((a: number, b: number): number => nodes[a] - nodes[b]);
  for (let i = 0; i < order.length - 1; i++) {
    const prev: number = order[i];
    const next: number = order[i + 1];
    if (starts[next] < ends[prev]) {
      const conflict = new PeriodValidationResult('overlap');
      conflict.prevNode = nodes[prev];
      conflict.prevEnd = rows[prev].end;
      conflict.nextNode = nodes[next];
      conflict.nextStart = rows[next].start;
      return conflict;
    }
  }
  return new PeriodValidationResult('valid');
}

/**
 * 检测指定行与相邻行的节次时间冲突 — 对齐 Android TimeTableUtils.kt:785-812 findConflictForSlot。
 * 空白行 null → 重复节次 DuplicateNode → 格式 InvalidFormat → end<=start → prev/next overlap。
 * 返回 null 表示无冲突。
 */
export function findConflictForSlot(rows: TimeSlotRow[], targetNode: number): PeriodValidationResult | null {
  let target: TimeSlotRow | null = null;
  let sameNodeCount: number = 0;
  for (const r of rows) {
    if (r.node === targetNode) {
      sameNodeCount++;
      if (target === null) {
        target = r;
      }
    }
  }
  if (target === null) {
    return null;
  }
  if (target.start.trim().length === 0 && target.end.trim().length === 0) {
    return null;
  }
  if (sameNodeCount > 1) {
    const dup = new PeriodValidationResult('duplicateNode');
    dup.node = targetNode;
    return dup;
  }
  const start: number = parsePeriodClock(target.start);
  const end: number = parsePeriodClock(target.end);
  if (start < 0 || end < 0) {
    const bad = new PeriodValidationResult('invalidFormat');
    bad.node = target.node;
    bad.rawStart = target.start;
    bad.rawEnd = target.end;
    return bad;
  }
  if (end <= start) {
    const bad = new PeriodValidationResult('endBeforeStart');
    bad.node = target.node;
    bad.rawStart = target.start;
    bad.rawEnd = target.end;
    return bad;
  }
  let prev: TimeSlotRow | null = null;
  let next: TimeSlotRow | null = null;
  for (const r of rows) {
    if (r.node === targetNode || r.start.trim().length === 0 || r.end.trim().length === 0) {
      continue;
    }
    if (r.node < targetNode && (prev === null || r.node > prev.node)) {
      prev = r;
    }
    if (r.node > targetNode && (next === null || r.node < next.node)) {
      next = r;
    }
  }
  if (prev !== null) {
    const pEnd: number = parsePeriodClock(prev.end);
    if (pEnd >= 0 && start < pEnd) {
      const conflict = new PeriodValidationResult('overlap');
      conflict.prevNode = prev.node;
      conflict.prevEnd = prev.end;
      conflict.nextNode = target.node;
      conflict.nextStart = target.start;
      return conflict;
    }
  }
  if (next !== null) {
    const nStart: number = parsePeriodClock(next.start);
    if (nStart >= 0 && nStart < end) {
      const conflict = new PeriodValidationResult('overlap');
      conflict.prevNode = target.node;
      conflict.prevEnd = target.end;
      conflict.nextNode = next.node;
      conflict.nextStart = next.start;
      return conflict;
    }
  }
  return null;
}

/** JSON node 字段 → 整数; 非整数返回 NaN (对齐 Android toIntOrNull 失败分支) */
function parseIntegerNode(v: Object): number {
  if (typeof v === 'number') {
    return Number.isInteger(v) ? v : Number.NaN;
  }
  if (typeof v === 'string' && /^[+-]?\d+$/.test(v)) {
    return parseInt(v, 10);
  }
  return Number.NaN;
}

/**
 * 校验持久化的 timeJson — 对齐 Android TimeTableUtils.validateTimeJson。
 * 不使用编辑器的缺省值补齐: 缺 start/end、非数组、非对象元素一律 invalidData。
 * 无 node 键时按数组序号补 1 起 (兼容旧格式)。
 */
export function validateTimeJson(timeJson: string): PeriodValidationResult {
  if (timeJson.trim().length === 0) {
    return new PeriodValidationResult('empty');
  }
  let parsed: Object[] = [];
  try {
    parsed = JSON.parse(timeJson) as Object[];
  } catch (e) {
    return new PeriodValidationResult('invalidData');
  }
  if (!Array.isArray(parsed)) {
    return new PeriodValidationResult('invalidData');
  }
  const rows: TimeSlotRow[] = [];
  for (let index = 0; index < parsed.length; index++) {
    const raw: Object | null = parsed[index] as Object | null;
    if (raw === null || Array.isArray(raw) || typeof raw !== 'object') {
      return new PeriodValidationResult('invalidData');
    }
    const rec = raw as Record<string, Object | undefined>;
    let node: number = index + 1;
    const nodeRaw: Object | undefined = rec['node'];
    if (nodeRaw !== undefined) {
      node = parseIntegerNode(nodeRaw);
      if (Number.isNaN(node)) {
        return new PeriodValidationResult('invalidData');
      }
    }
    const startRaw: Object | undefined = rec['start'];
    const endRaw: Object | undefined = rec['end'];
    if (typeof startRaw !== 'string' || typeof endRaw !== 'string') {
      return new PeriodValidationResult('invalidData');
    }
    rows.push(new TimeSlotRow(node, startRaw, endRaw));
  }
  return validatePeriodRows(rows);
}

/** 持久化作息是否合法 — 对齐 Android TimeTableUtils.isPeriodTableValid */
export function isPeriodTableValid(timeJson: string): boolean {
  return validateTimeJson(timeJson).kind === 'valid';
}

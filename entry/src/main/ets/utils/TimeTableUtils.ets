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

import { TimeSlotRow } from '../model/ScheduleData';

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
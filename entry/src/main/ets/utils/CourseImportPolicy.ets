/**
 * CourseImportPolicy — 导入策略 (1:1 翻译 Android util/CourseImportPolicy.kt)
 *
 * 预览与落库共用同一套策略, 保证「冲突列表里看到的」和「真正被过滤掉的」完全一致。
 *
 * Android 侧:
 *   - timeJsonForAppend(current, incoming, requiredNodes, bound)
 *       bound = 目标课表绑定了共享作息表 → 共享表原样不动, 导入只加课程。
 *       否则 → 合并两份作息, 取更完整的一份。
 *   - mergeTimeJson(current, incoming, requiredNodes)
 *       保留既有节次(含边缘节次), 导入只补缺失的节次。
 *   - conflicts(a, b, timeJson)
 *       同一周次范围内两门课的实际时间区间重叠 → 冲突。
 *   - selectIncoming(incoming, existing, appendConflicts, timeJson)
 *       appendConflicts = true → 全收; 否则滤掉与现有课冲突的。
 */

import { CourseEntity, TimeSlotRow } from '../model/ScheduleData';
import {
  buildTimeJsonFromRows, effectiveCourseTime, mergeMostComplete, parseTimeSlotRows
} from './TimeTableUtils';

/**
 * 绑定共享作息表时共享表原样不动; 否则合并两份作息。
 * 对齐 Android CourseImportPolicy.timeJsonForAppend。
 */
export function timeJsonForAppend(current: string, incoming: string, requiredNodes: number, bound: boolean): string {
  if (bound) {
    return current;
  }
  return mergeTimeJson(current, incoming, requiredNodes);
}

/**
 * 保留既有节次(含边缘节次), 导入只补缺失的节次。
 * 对齐 Android CourseImportPolicy.mergeTimeJson。
 */
export function mergeTimeJson(current: string, incoming: string, requiredNodes: number): string {
  const currentRows: TimeSlotRow[] = current.trim().length > 0 ? parseTimeSlotRows(current) : [];
  const incomingRows: TimeSlotRow[] = incoming.trim().length > 0 ? parseTimeSlotRows(incoming) : [];
  const extended: string = mergeMostComplete(incoming, current, requiredNodes);
  const merged: Map<number, TimeSlotRow> = new Map<number, TimeSlotRow>();
  for (const row of parseTimeSlotRows(extended)) {
    merged.set(row.node, row);
  }
  for (const row of incomingRows) {
    merged.set(row.node, row);
  }
  for (const row of currentRows) {
    merged.set(row.node, row);
  }
  const rows: TimeSlotRow[] = Array.from(merged.values()).sort(
    (a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  const unchanged: boolean = rows.length === currentRows.length &&
    rows.every((r: TimeSlotRow, idx: number): boolean => {
      const c: TimeSlotRow | undefined = currentRows[idx];
      return c !== undefined && c.node === r.node && c.start === r.start && c.end === r.end;
    });
  return unchanged ? current : buildTimeJsonFromRows(rows);
}

/**
 * 两门课是否冲突 — 对齐 Android CourseImportPolicy.conflicts。
 *
 * 判定顺序:
 *   1. 同一天, 否则不冲突。
 *   2. 周次区间无交集, 或交集内没有任何一周两门课都上, 不冲突。
 *   3. 两门课都能算出实际时间区间 → 按区间重叠判定(自定义时间的课也算)。
 *   4. 算不出区间 → 退回节次区间重叠判定。
 */
export function conflicts(a: CourseEntity, b: CourseEntity, timeJson: string = ''): boolean {
  if (a.day !== b.day) return false;
  const commonStart: number = Math.max(a.startWeek, b.startWeek);
  const commonEnd: number = Math.min(a.endWeek, b.endWeek);
  let sharesWeek: boolean = false;
  for (let week: number = commonStart; week <= commonEnd; week++) {
    if (a.inWeek(week) && b.inWeek(week)) {
      sharesWeek = true;
      break;
    }
  }
  if (!sharesWeek) return false;
  const first: [string, string] | null = effectiveCourseTime(
    a.ownTime || a.isIrregularTime, a.startTime, a.endTime, a.startNode, a.step, timeJson);
  const second: [string, string] | null = effectiveCourseTime(
    b.ownTime || b.isIrregularTime, b.startTime, b.endTime, b.startNode, b.step, timeJson);
  if (first !== null && second !== null) {
    const firstValid: boolean = isClockPairOrdered(first);
    const secondValid: boolean = isClockPairOrdered(second);
    if (!firstValid || !secondValid) {
      // 起止顺序不合法时无法按时间比较, 退回节次区间判定。
      return nodeRangesOverlap(a, b);
    }
    return first[0] < second[1] && second[0] < first[1];
  }
  return nodeRangesOverlap(a, b);
}

/** 区间重叠判定 — 两门课的节次范围有交集 */
function nodeRangesOverlap(a: CourseEntity, b: CourseEntity): boolean {
  return a.startNode <= b.startNode + b.step - 1 && b.startNode <= a.startNode + a.step - 1;
}

/** 起止时钟是否合法且开始早于结束 */
function isClockPairOrdered(pair: [string, string]): boolean {
  const start: string = pair[0];
  const end: string = pair[1];
  if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(start)) return false;
  if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(end)) return false;
  return start < end;
}

/**
 * 过滤掉与现有课冲突的导入课程 — 对齐 Android CourseImportPolicy.selectIncoming。
 * appendConflicts = true → 全收。
 */
export function selectIncoming(
  incoming: CourseEntity[],
  existing: CourseEntity[],
  appendConflicts: boolean,
  timeJson: string
): CourseEntity[] {
  if (appendConflicts) {
    return incoming;
  }
  return incoming.filter((candidate: CourseEntity): boolean =>
    !existing.some((it: CourseEntity): boolean => conflicts(candidate, it, timeJson)));
}

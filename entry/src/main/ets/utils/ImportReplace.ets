/**
 * 覆盖课表的预填规则 — 对齐 Android ImportSheet.kt replacePrefill / replacedMaxWeek。
 * 导入写明的值优先, 没写明的沿用课表原值。
 */
import { TimeTableEntity, TimeSlotRow, CourseEntity } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { TableField } from '../parser/SleepyNativeParser';
import { mergeMostComplete, parseTimeSlotRows } from './TimeTableUtils';

/** 预填要用到的解析结果字段 */
export interface ReplaceSource {
  tableName: string;
  startDate: string;
  /** 解析出的原始作息, 空 = 来源没有写明; 不能传预览里已经兜底过的作息 */
  timeJson?: string;
  nodesPerDay?: number;
  maxWeek?: number;
  courses: CourseEntity[];
  undeclared?: TableField[];
}

export interface ReplacePrefill {
  tableName: string;
  startDate: string;
  timeJson: string;
  /** 非空 = 继续绑定这张共享作息表 */
  bindPeriodTableId: number | null;
}

function isDeclared(source: ReplaceSource, field: TableField, value: string): boolean {
  return value.trim().length > 0 && (source.undeclared ?? []).indexOf(field) < 0;
}

function sameRows(a: TimeSlotRow[], b: TimeSlotRow[]): boolean {
  return a.length === b.length && a.every((row: TimeSlotRow, i: number): boolean =>
    row.node === b[i].node && row.start === b[i].start && row.end === b[i].end && row.edgeClass === b[i].edgeClass);
}

/** 绑定的作息表只在导入写明了不同作息时才解绑 */
export function replacePrefill(
  source: ReplaceSource, table: TimeTableEntity, bound: PeriodTableEntity | null
): ReplacePrefill {
  const incoming: string = source.timeJson ?? '';
  const declared: boolean = incoming.trim().length > 0;
  let timeJson: string = '';
  let bindId: number | null = null;
  if (bound !== null) {
    const rows: TimeSlotRow[] = parseTimeSlotRows(incoming);
    // 分季作息也按今天生效的时间比对: 应用内复制出来的课表带的就是这一份
    if (!declared || sameRows(rows, parseTimeSlotRows(bound.timeJson)) ||
      sameRows(rows, parseTimeSlotRows(bound.effectiveTimeJson()))) {
      bindId = bound.id;
      timeJson = bound.timeJson;
    }
  }
  if (bindId === null) {
    let lastNode: number = 0;
    for (const c of source.courses) { lastNode = Math.max(lastNode, c.startNode + c.step - 1); }
    timeJson = mergeMostComplete(declared ? '' : table.timeJson, incoming,
      Math.max(source.nodesPerDay ?? 0, lastNode));
  }
  return {
    tableName: isDeclared(source, TableField.NAME, source.tableName) ? source.tableName : table.name,
    startDate: isDeclared(source, TableField.START_DATE, source.startDate) ? source.startDate : table.startDate,
    timeJson: timeJson,
    bindPeriodTableId: bindId
  };
}

/** 没写明总周数的导入只会加长课表, 不会缩短 */
export function replacedMaxWeek(source: ReplaceSource, currentMaxWeek: number): number {
  const stated: number = source.maxWeek ?? 0;
  const declared: boolean = stated > 0 && (source.undeclared ?? []).indexOf(TableField.MAX_WEEK) < 0;
  let weeks: number = declared ? stated : currentMaxWeek;
  for (const c of source.courses) { weeks = Math.max(weeks, c.endWeek); }
  return weeks;
}

import { EXPLICIT_SCHEDULE_RESOURCE_BOUND, SourcePeriodRow } from './JwExplicitScheduleBounds';
import { isValidTimeRange, parseJsonOrNull, asJsonObject, jsonOptObject, jsonOptArray, jsonContent } from './JwParserSupport';

/**
 * 对应 Android data/jw/JwAhuParser.kt — JwAhuSourcePeriods
 * (internal object JwAhuSourcePeriods)。ArkTS 无 Kotlin object, 以静态类承载。
 *
 * Source-declared AHU print-data clocks, independent of the nodes used by this import.
 */
export class JwAhuSourcePeriods {
  private constructor() {
  }

  /**
   * 解析 AHU 打印数据里的权威作息表。任一行坏 → 整表作废（Android 同构：
   * "A bad source row invalidates its matrix; never skip it and shift later periods."）。
   */
  static resolve(source: string): SourcePeriodRow[] {
    const parsedRoot: Object | null = parseJsonOrNull(source);
    const root: Record<string, Object> | null = parsedRoot === null ? null : asJsonObject(parsedRoot);
    if (root === null) {
      return [];
    }
    const layout: Record<string, Object> | null = jsonOptObject(root, 'timeTableLayout');
    if (layout === null) {
      return [];
    }
    const units: Object[] | null = jsonOptArray(layout, 'courseUnitList');
    if (units === null) {
      return [];
    }
    if (units.length < 1 || units.length > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
      return [];
    }
    const indices: Set<number> = new Set<number>();
    const periods: SourcePeriodRow[] = [];
    for (const unit of units) {
      const row: Record<string, Object> | null = asJsonObject(unit);
      if (row === null) {
        return [];
      }
      const index: number | null = JwAhuSourcePeriods.integer(row, 'indexNo');
      if (index === null) {
        return [];
      }
      if (index < 1 || index > EXPLICIT_SCHEDULE_RESOURCE_BOUND || indices.has(index)) {
        return [];
      }
      indices.add(index);
      const startValue: number | null = JwAhuSourcePeriods.integer(row, 'startTime');
      if (startValue === null) {
        return [];
      }
      const start: string | null = JwAhuSourcePeriods.clock(startValue);
      if (start === null) {
        return [];
      }
      const endValue: number | null = JwAhuSourcePeriods.integer(row, 'endTime');
      if (endValue === null) {
        return [];
      }
      const end: string | null = JwAhuSourcePeriods.clock(endValue);
      if (end === null) {
        return [];
      }
      if (!isValidTimeRange(start, end)) {
        return [];
      }
      const rowPeriod: SourcePeriodRow = { node: index, start: start, end: end };
      periods.push(rowPeriod);
    }
    periods.sort((a: SourcePeriodRow, b: SourcePeriodRow): number => a.node - b.node);
    return periods;
  }

  private static integer(row: Record<string, Object>, key: string): number | null {
    const text: string | null = jsonContent(row[key]);
    if (text === null) {
      return null;
    }
    const trimmed: string = text.trim();
    const digits: RegExp = new RegExp('^[0-9]+$');
    if (!digits.test(trimmed)) {
      return null;
    }
    const value: number = parseInt(trimmed, 10);
    if (Number.isNaN(value)) {
      return null;
    }
    return value;
  }

  private static clock(value: number): string | null {
    if (value < 0 || value > 2359 || value % 100 < 0 || value % 100 > 59) {
      return null;
    }
    const hour: number = Math.floor(value / 100);
    const minute: number = value % 100;
    return JwAhuSourcePeriods.pad2(hour) + ':' + JwAhuSourcePeriods.pad2(minute);
  }

  private static pad2(value: number): string {
    return value < 10 ? '0' + String(value) : String(value);
  }
}

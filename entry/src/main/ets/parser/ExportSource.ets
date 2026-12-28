/**
 * 导出与分享共用的数据源, 移植自 Android data/parser/ExportSource.kt。
 */
import { TimeTableEntity } from '../model/ScheduleData';
import { PeriodTableEntity, hydrateTable } from '../model/PeriodTableData';
import { todayYmd } from '../model/EffectivePeriodResolver';
import { PeriodTableExport } from './SleepyNativeExporter';

/** 绑定作息表的 P 区块: 节次时间取指定日期生效的那一套 */
export function periodExportOf(period: PeriodTableEntity, date: number = todayYmd()): PeriodTableExport {
  return new PeriodTableExport(period.id, period.name, period.nodesPerDay, period.effectiveTimeJson(date));
}

export class ExportSource {
  /** 套用绑定作息后的课表: 原始课表的兼容列在作息表改动后不会回写, 直接导出会带出过期时间 */
  table: TimeTableEntity;
  periodTable: PeriodTableExport | null;

  constructor(table: TimeTableEntity, bound: PeriodTableEntity | null, date: number = todayYmd()) {
    this.table = hydrateTable(table, bound, date);
    this.periodTable = bound === null ? null : periodExportOf(bound, date);
  }
}

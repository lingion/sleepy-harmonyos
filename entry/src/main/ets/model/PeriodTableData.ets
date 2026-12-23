/**
 * PeriodTableData — 独立时间节次表实体
 *
 * 移植自 Android `data/entity/PeriodTableEntity.kt` (issue#40)。
 *
 * 一张时间节次表可被零张或多张课程表引用 (time_tables.periodTableId 单向指向本表);
 * 修改本表 = 所有引用它的课程表立即按新作息解释节次。
 */

import { DEFAULT_TIME_JSON, TimeTableEntity } from './ScheduleData';
import { resolveEffectiveTimeJson, todayYmd } from './EffectivePeriodResolver';

export interface PeriodTableInit {
  id?: number;
  name?: string;
  nodesPerDay?: number;
  timeJson?: string;
  smartConfigJson?: string;
  comboScheduleJson?: string;
  createdAt?: number;
  updatedAt?: number;
}

export class PeriodTableEntity {
  id: number = 0;
  /** 用户可见名称, 如"春季作息" */
  name: string = '';
  /** 一天的节次数 */
  nodesPerDay: number = 12;
  /** 第几节课的上课时间表 JSON */
  timeJson: string = DEFAULT_TIME_JSON;
  /** 智慧节次配置 JSON。空串表示手动模式(timeJson) */
  smartConfigJson: string = '';
  /** 按日期生效的组合作息 JSON。空串表示不组合 */
  comboScheduleJson: string = '';
  createdAt: number = Date.now();
  updatedAt: number = Date.now();

  constructor(init?: PeriodTableInit) {
    if (init) {
      if (init.id !== undefined) this.id = init.id;
      if (init.name !== undefined) this.name = init.name;
      if (init.nodesPerDay !== undefined) this.nodesPerDay = init.nodesPerDay;
      if (init.timeJson !== undefined) this.timeJson = init.timeJson;
      if (init.smartConfigJson !== undefined) this.smartConfigJson = init.smartConfigJson;
      if (init.comboScheduleJson !== undefined) this.comboScheduleJson = init.comboScheduleJson;
      if (init.createdAt !== undefined) this.createdAt = init.createdAt;
      if (init.updatedAt !== undefined) this.updatedAt = init.updatedAt;
    }
  }

  /**
   * 该日期实际生效的 timeJson。
   *
   * 等同 Kotlin PeriodTableEntity.effectiveTimeJson(date):
   * comboScheduleJson 非空 → 解析组合作息; 解析失败(损坏的存量数据)回退到
   * timeJson 并留日志, 不抛错。
   *
   * @param date yyyyMMdd 整数, 缺省为今天
   */
  effectiveTimeJson(date: number = todayYmd()): string {
    if (this.comboScheduleJson.trim() === '') return this.timeJson;
    try {
      return resolveEffectiveTimeJson(this.timeJson, this.comboScheduleJson, date);
    } catch (e) {
      console.error(
        `[PeriodTableEntity] combo schedule ignored for period table ${this.id}: ${e instanceof Error ? e.message : String(e)}`);
      return this.timeJson;
    }
  }

  /** 从关系型数据库行构造 */
  static fromRow(row: Record<string, Object>): PeriodTableEntity {
    return new PeriodTableEntity({
      id: row['id'] as number,
      name: (row['name'] as string) || '',
      nodesPerDay: (row['nodesPerDay'] as number) ?? 12,
      timeJson: (row['timeJson'] as string) || DEFAULT_TIME_JSON,
      smartConfigJson: (row['smartConfigJson'] as string) || '',
      comboScheduleJson: (row['comboScheduleJson'] as string) || '',
      createdAt: (row['createdAt'] as number) ?? 0,
      updatedAt: (row['updatedAt'] as number) ?? 0
    });
  }
}

/** 套用绑定作息后的课表 — 等同 Kotlin TimeTableEntity.hydratedWith; 未绑定或作息已删时原样返回 */
export function hydrateTable(table: TimeTableEntity, period: PeriodTableEntity | null,
  date: number = todayYmd()): TimeTableEntity {
  return period === null ? table
    : table.withPeriodFields(period.nodesPerDay, period.effectiveTimeJson(date), period.smartConfigJson);
}

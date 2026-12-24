/**
 * PeriodTableData — 独立时间节次表实体
 *
 * 移植自 Android `data/entity/PeriodTableEntity.kt` (issue#40)。
 *
 * 一张时间节次表可被零张或多张课程表引用 (time_tables.periodTableId 单向指向本表);
 * 修改本表 = 所有引用它的课程表立即按新作息解释节次。
 */

import { DEFAULT_TIME_JSON, TimeSlotRow, TimeTableEntity } from './ScheduleData';
import { parseTimeSlotRows } from '../utils/TimeTableUtils';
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

/**
 * 把编辑页新增或改过的节次行并进带季节作息的节次表。
 *
 * before 是编辑页载入时看到的当季作息, after 是编辑后的整串; 只有两者之间有差异的行
 * 才写进基准作息, 某个季节版本对同一节次有差异项时一并改掉, 没有差异项的版本沿用基准。
 * 整串覆盖会把当季钟点写成全年基准, 所以不能直接赋值。
 */
export function mergePeriodRowEdits(period: PeriodTableEntity, before: string, after: string): void {
  const seen: Map<number, TimeSlotRow> = new Map<number, TimeSlotRow>();
  for (const row of parseTimeSlotRows(before)) {
    seen.set(row.node, row);
  }
  const changed: TimeSlotRow[] = parseTimeSlotRows(after).filter((row: TimeSlotRow): boolean => {
    const old: TimeSlotRow | undefined = seen.get(row.node);
    return old === undefined || old.start !== row.start || old.end !== row.end
      || old.edgeClass !== row.edgeClass;
  });
  if (changed.length === 0) {
    return;
  }
  const base: Record<string, Object>[] = nativeBaseRows(period.timeJson);
  const combo: Record<string, Object> = JSON.parse(period.comboScheduleJson) as Record<string, Object>;
  const rules: Record<string, Object>[] =
    (combo['publicSchedules'] as Record<string, Object>[] | undefined) ?? [];
  for (const row of changed) {
    let target: Record<string, Object> | undefined =
      base.find((item: Record<string, Object>): boolean => (item['node'] as number) === row.node);
    if (target === undefined) {
      const added: Record<string, Object> = {};
      added['node'] = row.node;
      base.push(added);
      target = added;
    }
    target['start'] = row.start;
    target['end'] = row.end;
    if (row.edgeClass.length > 0) {
      target['edge'] = row.edgeClass;
    }
    for (const rule of rules) {
      for (const slot of ((rule['timeSlots'] as Record<string, Object>[] | undefined) ?? [])) {
        if ((slot['number'] as number) === row.node) {
          slot['startTime'] = row.start;
          slot['endTime'] = row.end;
        }
      }
    }
  }
  period.timeJson = JSON.stringify(base);
  period.comboScheduleJson = JSON.stringify(combo);
}

/** 基准作息可能是 number/startTime/endTime 写法, 合并前统一成 node/start/end */
function nativeBaseRows(timeJson: string): Record<string, Object>[] {
  return (JSON.parse(timeJson) as Record<string, Object>[])
    .map((item: Record<string, Object>): Record<string, Object> => {
      if (item['number'] === undefined) {
        return item;
      }
      const row: Record<string, Object> = {};
      row['node'] = item['number'];
      row['start'] = item['startTime'];
      row['end'] = item['endTime'];
      return row;
    });
}

/** 基准作息回收节次后, 同步去掉各季节版本里指向已不存在节次的差异项 (否则整个组合失效) */
export function dropOrphanRuleSlots(period: PeriodTableEntity): void {
  if (period.comboScheduleJson.trim() === '') {
    return;
  }
  try {
    const nodes: Set<number> = new Set<number>(
      parseTimeSlotRows(period.timeJson).map((row: TimeSlotRow): number => row.node));
    const combo: Record<string, Object> = JSON.parse(period.comboScheduleJson) as Record<string, Object>;
    for (const rule of ((combo['publicSchedules'] as Record<string, Object>[] | undefined) ?? [])) {
      const slots: Record<string, Object>[] = (rule['timeSlots'] as Record<string, Object>[] | undefined) ?? [];
      rule['timeSlots'] = slots.filter(
        (slot: Record<string, Object>): boolean => nodes.has(slot['number'] as number));
    }
    period.comboScheduleJson = JSON.stringify(combo);
  } catch (e) {
    console.error('[PeriodTableData] combo schedule left untouched', e);
  }
}

/** 套用绑定作息后的课表 — 等同 Kotlin TimeTableEntity.hydratedWith; 未绑定或作息已删时原样返回 */
export function hydrateTable(table: TimeTableEntity, period: PeriodTableEntity | null,
  date: number = todayYmd()): TimeTableEntity {
  return period === null ? table
    : table.withPeriodFields(period.nodesPerDay, period.effectiveTimeJson(date), period.smartConfigJson);
}

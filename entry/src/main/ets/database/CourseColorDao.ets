/**
 * CourseColorDao — 课程持久色相 DAO
 *
 * 移植自 Android `data/dao/CourseColorDao.kt` (spec §4)。
 * 渲染路径只读; 写仅发生在 ViewModel/导入层。
 */

import { relationalStore } from '@kit.ArkData';
import { CourseColorEntity } from '../model/CourseColorData';
import { readAllRows, readFirstRow, TableObserver } from './RdbRowHelpers';

const TABLE: string = 'course_colors';
const CHANNEL: string = 'course_colors';

export class CourseColorDao {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  /** @Insert(onConflict = OnConflictStrategy.REPLACE) upsertAll(rows) — 全表重算落库 */
  async upsertAll(rows: CourseColorEntity[]): Promise<void> {
    for (const row of rows) {
      await this.store.insert(TABLE, this.toRow(row),
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    }
    TableObserver.notify(CHANNEL);
  }

  /** @Insert(onConflict = OnConflictStrategy.REPLACE) upsert(row) — 单课补色, 幂等 */
  async upsert(row: CourseColorEntity): Promise<void> {
    await this.store.insert(TABLE, this.toRow(row),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    TableObserver.notify(CHANNEL);
  }

  /**
   * @Query("SELECT groupId, hue FROM course_colors WHERE tableKey = :tableKey")
   * getHueMap(tableKey) — 渲染取色: groupId → hue 全量映射
   */
  async getHueMap(tableKey: string): Promise<Map<string, number>> {
    const rs = await this.store.querySql(
      `SELECT groupId, hue FROM ${TABLE} WHERE tableKey = ?`, [tableKey]);
    const map: Map<string, number> = new Map<string, number>();
    readAllRows(rs, (row: Record<string, Object>): CourseColorEntity =>
      CourseColorEntity.fromRow(row)).forEach((row: CourseColorEntity): void => {
      map.set(row.groupId, row.hue);
    });
    return map;
  }

  /** 该 tableKey 下的全部配色行 (表清理与重算前盘点用) */
  async getAll(tableKey: string): Promise<CourseColorEntity[]> {
    const rs = await this.store.querySql(
      `SELECT * FROM ${TABLE} WHERE tableKey = ?`, [tableKey]);
    return readAllRows(rs, CourseColorEntity.fromRow);
  }

  /**
   * @Query("SELECT hue FROM course_colors WHERE tableKey = :tableKey AND groupId = :groupId")
   * getHue(tableKey, groupId) — 查无返回 null → 调用方按 safeArcHue 实时算
   */
  async getHue(tableKey: string, groupId: string): Promise<number | null> {
    const rs = await this.store.querySql(
      `SELECT hue FROM ${TABLE} WHERE tableKey = ? AND groupId = ?`, [tableKey, groupId]);
    // 无行 → readFirstRow 返回 null; 有行 → 返回 hue(0 是合法色相, 不与 null 混淆)
    return readFirstRow(rs, (row: Record<string, Object>): number => row['hue'] as number);
  }

  /** @Query("DELETE FROM course_colors WHERE tableKey = :tableKey") clear(tableKey) */
  async clear(tableKey: string): Promise<void> {
    await this.store.executeSql(`DELETE FROM ${TABLE} WHERE tableKey = ?`, [tableKey]);
    TableObserver.notify(CHANNEL);
  }

  private toRow(row: CourseColorEntity): relationalStore.ValuesBucket {
    return {
      tableKey: row.tableKey,
      groupId: row.groupId,
      hue: row.hue,
    };
  }
}

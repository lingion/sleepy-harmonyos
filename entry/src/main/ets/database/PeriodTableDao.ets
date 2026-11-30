/**
 * PeriodTableDao — 独立时间节次表 DAO
 *
 * 移植自 Android `data/dao/PeriodTableDao.kt`。
 *
 * Room 的 Flow 观察在 ArkTS 里用 TableObserver 回调 + 重新查库实现;
 * 订阅时立即推一次当前值, 语义对齐 Flow 的"订阅即拿到最新值"。
 *
 * 主键处理对齐 Room 的 autoGenerate: id = 0 时不写 id 列, 交给 SQLite 自增;
 * id > 0 时显式写入, 保留撤回恢复时的原始 id。
 */

import { relationalStore } from '@kit.ArkData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { readAllRows, readFirstRow, readFirstLong, TableObserver } from './RdbRowHelpers';

const TABLE: string = 'period_tables';
const CHANNEL: string = 'period_tables';

export class PeriodTableDao {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  /** @Insert(onConflict = OnConflictStrategy.REPLACE) insert(table): Long */
  async insert(table: PeriodTableEntity): Promise<number> {
    const id: number = await this.store.insert(TABLE, this.toRow(table),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    TableObserver.notify(CHANNEL);
    return id;
  }

  /** @Insert(onConflict = OnConflictStrategy.REPLACE) insertAll(tables) — 撤回恢复用, 整批重插 */
  async insertAll(tables: PeriodTableEntity[]): Promise<void> {
    for (const table of tables) {
      await this.store.insert(TABLE, this.toRow(table),
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    }
    TableObserver.notify(CHANNEL);
  }

  /** @Update update(table) */
  async update(table: PeriodTableEntity): Promise<void> {
    const pred = new relationalStore.RdbPredicates(TABLE);
    pred.equalTo('id', table.id);
    await this.store.update(this.toRow(table), pred);
    TableObserver.notify(CHANNEL);
  }

  /** @Query("DELETE FROM period_tables WHERE id = :id") deleteById(id) */
  async deleteById(id: number): Promise<void> {
    await this.store.executeSql(`DELETE FROM ${TABLE} WHERE id = ?`, [id]);
    TableObserver.notify(CHANNEL);
  }

  /** @Query("DELETE FROM period_tables") deleteAll() — 撤回恢复用, 清空全表 */
  async deleteAll(): Promise<void> {
    await this.store.executeSql(`DELETE FROM ${TABLE}`);
    TableObserver.notify(CHANNEL);
  }

  /** @Query("SELECT * FROM period_tables WHERE id = :id LIMIT 1") getById(id) */
  async getById(id: number): Promise<PeriodTableEntity | null> {
    const rs = await this.store.querySql(`SELECT * FROM ${TABLE} WHERE id = ? LIMIT 1`, [id]);
    return readFirstRow(rs, PeriodTableEntity.fromRow);
  }

  /** @Query("SELECT * FROM period_tables ORDER BY createdAt DESC") getAll() */
  async getAll(): Promise<PeriodTableEntity[]> {
    const rs = await this.store.querySql(`SELECT * FROM ${TABLE} ORDER BY createdAt DESC`);
    return readAllRows(rs, PeriodTableEntity.fromRow);
  }

  /** @Query("SELECT COUNT(*) FROM period_tables") count() */
  async count(): Promise<number> {
    const rs = await this.store.querySql(`SELECT COUNT(*) AS c FROM ${TABLE}`);
    return readFirstLong(rs, 'c');
  }

  /** @Query("SELECT COUNT(*) FROM time_tables WHERE periodTableId = :id") boundTableCount(id) */
  async boundTableCount(id: number): Promise<number> {
    const rs = await this.store.querySql(
      'SELECT COUNT(*) AS c FROM time_tables WHERE periodTableId = ?', [id]);
    return readFirstLong(rs, 'c');
  }

  /** @Query("SELECT id FROM time_tables WHERE periodTableId = :id") boundTableIds(id) */
  async boundTableIds(id: number): Promise<number[]> {
    const rs = await this.store.querySql('SELECT id FROM time_tables WHERE periodTableId = ?', [id]);
    return readAllRows(rs, (row: Record<string, Object>): number => row['id'] as number);
  }

  /** @Query("SELECT * FROM period_tables WHERE id = :id LIMIT 1") observeById(id) */
  observeById(id: number, onChange: (table: PeriodTableEntity | null) => void): () => void {
    this.getById(id).then(onChange).catch((error: Error): void => {
      console.error(`[PeriodTableDao] observeById failed: ${error.message}`);
      onChange(null);
    });
    return TableObserver.subscribe(CHANNEL, (): void => {
      this.getById(id).then(onChange).catch((error: Error): void => {
        console.error(`[PeriodTableDao] observeById failed: ${error.message}`);
        onChange(null);
      });
    });
  }

  /** @Query("SELECT * FROM period_tables ORDER BY createdAt DESC") observeAll() */
  observeAll(onChange: (tables: PeriodTableEntity[]) => void): () => void {
    this.getAll().then(onChange).catch((error: Error): void => {
      console.error(`[PeriodTableDao] observeAll failed: ${error.message}`);
      onChange([]);
    });
    return TableObserver.subscribe(CHANNEL, (): void => {
      this.getAll().then(onChange).catch((error: Error): void => {
        console.error(`[PeriodTableDao] observeAll failed: ${error.message}`);
        onChange([]);
      });
    });
  }

  private toRow(table: PeriodTableEntity): relationalStore.ValuesBucket {
    const bucket: relationalStore.ValuesBucket = {
      name: table.name,
      nodesPerDay: table.nodesPerDay,
      timeJson: table.timeJson,
      smartConfigJson: table.smartConfigJson,
      comboScheduleJson: table.comboScheduleJson,
      createdAt: table.createdAt,
      updatedAt: table.updatedAt,
    };
    // Room 的 autoGenerate: id = 0 → 让 SQLite 自增; id > 0 → 保留原 id
    if (table.id > 0) {
      bucket['id'] = table.id;
    }
    return bucket;
  }
}

/**
 * ImportDraftDao — 导入草稿 DAO
 *
 * 移植自 Android `data/dao/ImportDraftDao.kt` (issue#39)。
 */

import { relationalStore } from '@kit.ArkData';
import { ImportDraftEntity } from '../model/ImportDraftData';
import { readAllRows, readFirstRow, TableObserver } from './RdbRowHelpers';

const TABLE: string = 'import_drafts';
const CHANNEL: string = 'import_drafts';

export class ImportDraftDao {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  /** @Insert(onConflict = OnConflictStrategy.REPLACE) insert(draft) */
  async insert(draft: ImportDraftEntity): Promise<void> {
    await this.store.insert(TABLE, this.toRow(draft),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    TableObserver.notify(CHANNEL);
  }

  /** @Update update(draft) — 只改 payloadJson/updatedAt, 主键不变 */
  async update(draft: ImportDraftEntity): Promise<void> {
    const pred = new relationalStore.RdbPredicates(TABLE);
    pred.equalTo('id', draft.id);
    await this.store.update(this.toRow(draft), pred);
    TableObserver.notify(CHANNEL);
  }

  /** @Insert(onConflict = OnConflictStrategy.REPLACE) upsert(draft) */
  async upsert(draft: ImportDraftEntity): Promise<void> {
    await this.insert(draft);
  }

  /** @Query("SELECT * FROM import_drafts WHERE id = :id LIMIT 1") getById(id) */
  async getById(id: string): Promise<ImportDraftEntity | null> {
    const rs = await this.store.querySql(`SELECT * FROM ${TABLE} WHERE id = ? LIMIT 1`, [id]);
    return readFirstRow(rs, ImportDraftEntity.fromRow);
  }

  /** @Query("SELECT * FROM import_drafts ORDER BY updatedAt DESC") getAll() */
  async getAll(): Promise<ImportDraftEntity[]> {
    const rs = await this.store.querySql(`SELECT * FROM ${TABLE} ORDER BY updatedAt DESC`);
    return readAllRows(rs, ImportDraftEntity.fromRow);
  }

  /** @Query("DELETE FROM import_drafts WHERE id = :id") deleteById(id) */
  async deleteById(id: string): Promise<void> {
    await this.store.executeSql(`DELETE FROM ${TABLE} WHERE id = ?`, [id]);
    TableObserver.notify(CHANNEL);
  }

  /** @Query("DELETE FROM import_drafts") deleteAll() */
  async deleteAll(): Promise<void> {
    await this.store.executeSql(`DELETE FROM ${TABLE}`);
    TableObserver.notify(CHANNEL);
  }

  /** @Query("SELECT * FROM import_drafts WHERE id = :id LIMIT 1") observeById(id) */
  observeById(id: string, onChange: (draft: ImportDraftEntity | null) => void): () => void {
    this.getById(id).then(onChange).catch((error: Error): void => {
      console.error(`[ImportDraftDao] observeById failed: ${error.message}`);
      onChange(null);
    });
    return TableObserver.subscribe(CHANNEL, (): void => {
      this.getById(id).then(onChange).catch((error: Error): void => {
        console.error(`[ImportDraftDao] observeById failed: ${error.message}`);
        onChange(null);
      });
    });
  }

  /** @Query("SELECT * FROM import_drafts ORDER BY updatedAt DESC") observeAll() */
  observeAll(onChange: (drafts: ImportDraftEntity[]) => void): () => void {
    this.getAll().then(onChange).catch((error: Error): void => {
      console.error(`[ImportDraftDao] observeAll failed: ${error.message}`);
      onChange([]);
    });
    return TableObserver.subscribe(CHANNEL, (): void => {
      this.getAll().then(onChange).catch((error: Error): void => {
        console.error(`[ImportDraftDao] observeAll failed: ${error.message}`);
        onChange([]);
      });
    });
  }

  private toRow(draft: ImportDraftEntity): relationalStore.ValuesBucket {
    return {
      id: draft.id,
      sourceType: draft.sourceType,
      sourceUrl: draft.sourceUrl,
      payloadJson: draft.payloadJson,
      createdAt: draft.createdAt,
      updatedAt: draft.updatedAt,
    };
  }
}

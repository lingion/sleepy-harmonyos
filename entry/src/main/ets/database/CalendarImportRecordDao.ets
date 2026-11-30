/**
 * CalendarImportRecordDao — 系统日历导入记录 DAO
 *
 * 移植自 Android `data/dao/CalendarImportRecordDao.kt`。
 *
 * 只记录由 Sleepy 创建的日历事件, 后续同步据此避免重复创建。
 */

import { relationalStore } from '@kit.ArkData';
import { CalendarImportRecordEntity } from '../model/CalendarImportRecordData';
import { readAllRows, readFirstRow, TableObserver } from './RdbRowHelpers';

const TABLE: string = 'calendar_import_records';
const CHANNEL: string = 'calendar_import_records';

export class CalendarImportRecordDao {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  /** @Insert(onConflict = OnConflictStrategy.REPLACE) upsert(record): Long */
  async upsert(record: CalendarImportRecordEntity): Promise<number> {
    const id: number = await this.store.insert(TABLE, this.toRow(record),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    TableObserver.notify(CHANNEL);
    return id;
  }

  /** @Query("SELECT * FROM calendar_import_records WHERE tableId = :tableId") forTable(tableId) */
  async forTable(tableId: number): Promise<CalendarImportRecordEntity[]> {
    const rs = await this.store.querySql(`SELECT * FROM ${TABLE} WHERE tableId = ?`, [tableId]);
    return readAllRows(rs, CalendarImportRecordEntity.fromRow);
  }

  /**
   * @Query("SELECT * FROM calendar_import_records WHERE tableId = :tableId AND courseId =
   *   :courseId AND eventDate = :eventDate AND calendarId = :calendarId LIMIT 1")
   * find(tableId, courseId, eventDate, calendarId)
   */
  async find(
    tableId: number,
    courseId: number,
    eventDate: string,
    calendarId: number
  ): Promise<CalendarImportRecordEntity | null> {
    const rs = await this.store.querySql(
      `SELECT * FROM ${TABLE} WHERE tableId = ? AND courseId = ? AND eventDate = ? AND calendarId = ? LIMIT 1`,
      [tableId, courseId, eventDate, calendarId]);
    return readFirstRow(rs, CalendarImportRecordEntity.fromRow);
  }

  /** @Query("DELETE FROM calendar_import_records WHERE id = :id") deleteById(id) */
  async deleteById(id: number): Promise<void> {
    await this.store.executeSql(`DELETE FROM ${TABLE} WHERE id = ?`, [id]);
    TableObserver.notify(CHANNEL);
  }

  /** @Query("DELETE FROM calendar_import_records WHERE tableId = :tableId") deleteForTable(tableId) */
  async deleteForTable(tableId: number): Promise<void> {
    await this.store.executeSql(`DELETE FROM ${TABLE} WHERE tableId = ?`, [tableId]);
    TableObserver.notify(CHANNEL);
  }

  private toRow(record: CalendarImportRecordEntity): relationalStore.ValuesBucket {
    const bucket: relationalStore.ValuesBucket = {
      tableId: record.tableId,
      courseId: record.courseId,
      eventDate: record.eventDate,
      calendarId: record.calendarId,
      eventId: record.eventId,
      batchId: record.batchId,
      fingerprint: record.fingerprint,
      alarmRequested: record.alarmRequested ? 1 : 0,
      createdAt: record.createdAt,
    };
    // Room 的 autoGenerate: id = 0 → 让 SQLite 自增; id > 0 → 保留原 id
    if (record.id > 0) {
      bucket['id'] = record.id;
    }
    return bucket;
  }
}

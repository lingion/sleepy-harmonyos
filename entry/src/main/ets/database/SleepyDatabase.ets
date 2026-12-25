/**
 * SleepyDatabase — SDK relationalStore rewrite
 *
 * Matches original Kotlin:
 *   AppDatabase  (version 18, sleepy.db, singleton, 禁止破坏性迁移)
 *   CourseDao    (16 methods, every SQL query preserved)
 *   TimeTableDao (11 methods, every SQL query preserved)
 *   PeriodTableDao / ImportDraftDao / CalendarImportRecordDao / CourseColorDao
 *
 * 版本策略与 Android 一致: 严禁破坏性迁移。
 * 旧版本升级走增量迁移(补列 / 建表), 不 DROP 任何用户数据表。
 *
 * API verified against @ohos.data.relationalStore.d.ts (SDK)
 * All ResultSet instances are properly closed after use.
 */

import { relationalStore } from '@kit.ArkData';
import { CourseEntity, TimeTableEntity, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { PeriodTableDao } from './PeriodTableDao';
import { ImportDraftDao } from './ImportDraftDao';
import { CalendarImportRecordDao } from './CalendarImportRecordDao';
import { CourseColorDao } from './CourseColorDao';
import { readAllRows, readFirstRow, readFirstLong, closeRs } from './RdbRowHelpers';

const DB_NAME = 'sleepy.db';
/** 与 Android AppDatabase.APP_DATABASE_VERSION 一致 */
const DB_VERSION = 19;

// ─── DDL ─────────────────────────────────────────────────
const SQL_CREATE_TIME_TABLES = `CREATE TABLE IF NOT EXISTS time_tables (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  startDate TEXT NOT NULL,
  maxWeek INTEGER NOT NULL DEFAULT 20,
  nodesPerDay INTEGER NOT NULL DEFAULT 12,
  timeJson TEXT NOT NULL DEFAULT '${DEFAULT_TIME_JSON}',
  color TEXT NOT NULL DEFAULT '#FF6750A4',
  isDefault INTEGER NOT NULL DEFAULT 0,
  smartConfigJson TEXT NOT NULL DEFAULT '',
  createdAt INTEGER NOT NULL DEFAULT 0,
  periodTableId INTEGER,
  preBindSnapshotJson TEXT NOT NULL DEFAULT '',
  reminderEnabled INTEGER NOT NULL DEFAULT 1,
  reminderOverride INTEGER DEFAULT NULL,
  importSourceJson TEXT NOT NULL DEFAULT '',
  jwSchoolSourceJson TEXT NOT NULL DEFAULT '',
  jwSchoolSourceVerified INTEGER NOT NULL DEFAULT 0
)`;

const SQL_CREATE_COURSES = `CREATE TABLE IF NOT EXISTS courses (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  groupId TEXT NOT NULL DEFAULT '',
  tableId INTEGER NOT NULL,
  courseName TEXT NOT NULL,
  teacher TEXT NOT NULL DEFAULT '',
  room TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  alias TEXT NOT NULL DEFAULT '',
  day INTEGER NOT NULL DEFAULT 1,
  startNode INTEGER NOT NULL DEFAULT 1,
  step INTEGER NOT NULL DEFAULT 1,
  startWeek INTEGER NOT NULL DEFAULT 1,
  endWeek INTEGER NOT NULL DEFAULT 16,
  type INTEGER NOT NULL DEFAULT 0,
  selectedWeeks TEXT NOT NULL DEFAULT '',
  color TEXT NOT NULL DEFAULT '#FF6750A4',
  colorMode INTEGER NOT NULL DEFAULT 0,
  ownTime INTEGER NOT NULL DEFAULT 0,
  isIrregularNode INTEGER NOT NULL DEFAULT 0,
  isIrregularTime INTEGER NOT NULL DEFAULT 0,
  startTime TEXT NOT NULL DEFAULT '',
  endTime TEXT NOT NULL DEFAULT '',
  credit REAL NOT NULL DEFAULT 0,
  level INTEGER NOT NULL DEFAULT 0,
  fixedDate TEXT DEFAULT NULL,
  FOREIGN KEY (tableId) REFERENCES time_tables(id) ON DELETE CASCADE
)`;

const SQL_CREATE_PERIOD_TABLES = `CREATE TABLE IF NOT EXISTS period_tables (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  nodesPerDay INTEGER NOT NULL DEFAULT 12,
  timeJson TEXT NOT NULL DEFAULT '${DEFAULT_TIME_JSON}',
  smartConfigJson TEXT NOT NULL DEFAULT '',
  comboScheduleJson TEXT NOT NULL DEFAULT '',
  createdAt INTEGER NOT NULL DEFAULT 0,
  updatedAt INTEGER NOT NULL DEFAULT 0
)`;

const SQL_CREATE_IMPORT_DRAFTS = `CREATE TABLE IF NOT EXISTS import_drafts (
  id TEXT PRIMARY KEY,
  sourceType TEXT NOT NULL DEFAULT '',
  sourceUrl TEXT NOT NULL DEFAULT '',
  payloadJson TEXT NOT NULL,
  createdAt INTEGER NOT NULL,
  updatedAt INTEGER NOT NULL
)`;

const SQL_CREATE_CALENDAR_IMPORT_RECORDS = `CREATE TABLE IF NOT EXISTS calendar_import_records (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  tableId INTEGER NOT NULL,
  courseId INTEGER NOT NULL,
  eventDate TEXT NOT NULL,
  calendarId INTEGER NOT NULL,
  eventId INTEGER NOT NULL,
  batchId TEXT NOT NULL,
  fingerprint TEXT NOT NULL,
  alarmRequested INTEGER NOT NULL DEFAULT 0,
  createdAt INTEGER NOT NULL DEFAULT 0
)`;

const SQL_CREATE_COURSE_COLORS = `CREATE TABLE IF NOT EXISTS course_colors (
  tableKey TEXT NOT NULL,
  groupId TEXT NOT NULL,
  hue REAL NOT NULL,
  PRIMARY KEY (tableKey, groupId)
)`;

// ─── 索引 ─────────────────────────────────────────────────
// Android Room 的索引名是 index_*; ArkTS 侧沿用既有 idx_* 命名风格。
// 索引名不影响数据, 只影响查询计划。
const SQL_INDEXES: string[] = [
  'CREATE INDEX IF NOT EXISTS idx_courses_tableId ON courses(tableId)',
  'CREATE INDEX IF NOT EXISTS idx_courses_day ON courses(day)',
  'CREATE INDEX IF NOT EXISTS idx_courses_weeks ON courses(startWeek, endWeek)',
  'CREATE INDEX IF NOT EXISTS idx_courses_tableId_day ON courses(tableId, day)',
  'CREATE INDEX IF NOT EXISTS idx_courses_tableId_groupId ON courses(tableId, groupId)',
  'CREATE INDEX IF NOT EXISTS idx_timetables_created ON time_tables(createdAt)',
  'CREATE INDEX IF NOT EXISTS idx_timetables_periodTableId ON time_tables(periodTableId)',
  'CREATE INDEX IF NOT EXISTS idx_period_tables_createdAt ON period_tables(createdAt)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_calendar_records_unique ON calendar_import_records(tableId, courseId, eventDate, calendarId)',
  'CREATE INDEX IF NOT EXISTS idx_calendar_records_tableId ON calendar_import_records(tableId)',
  'CREATE INDEX IF NOT EXISTS idx_calendar_records_batchId ON calendar_import_records(batchId)',
];

// ─── 增量迁移 ────────────────────────────────────────────
//
// 对齐 Android `data/Migrations.kt` 的最终 schema(version 18)。
// 每一步都幂等: 先查列是否存在, 缺了才 ALTER / CREATE。
// 全程不 DROP 任何表 —— 用户的课表数据必须原样保留。
//
// Android 版本变更记录:
//   v3 → v4 : courses.colorMode
//   v4 → v5 : courses.isIrregularNode / isIrregularTime (ownTime=1 → isIrregularTime=1)
//   v5 → v6 : courses.alias
//   v6 → v7 : 建 import_drafts
//   v7 → v8 : 建 period_tables + time_tables.periodTableId, 并按旧课表回填
//   v8 → v9 : time_tables.preBindSnapshotJson
//   v9 → v10: 建 calendar_import_records + 三个索引
//   v10→ v11: time_tables.reminderEnabled
//   v11→ v12: 建 course_colors
//   v12→ v13: courses.fixedDate
//   v13→ v14: time_tables.reminderOverride
//   v14→ v15: time_tables.importSourceJson
//   v15→ v16: time_tables.jwSchoolSourceJson
//   v16→ v17: time_tables.jwSchoolSourceVerified
//   v17→ v18: period_tables.comboScheduleJson
//   v18→ v19: courses.selectedWeeks

/** 表是否存在 */
async function tableExists(store: relationalStore.RdbStore, table: string): Promise<boolean> {
  const rs = await store.querySql(
    "SELECT name FROM sqlite_master WHERE type='table' AND name = ?", [table]);
  const names: string[] = readAllRows(rs, (row: Record<string, Object>): string => row['name'] as string);
  return names.length > 0;
}

/** 表的列名清单 */
async function columnNames(store: relationalStore.RdbStore, table: string): Promise<string[]> {
  const names: string[] = [];
  try {
    // PRAGMA table_info 只回元信息, 不扫数据
    const rs = await store.querySql(`PRAGMA table_info(${table})`);
    const rows: string[] = readAllRows(rs, (row: Record<string, Object>): string => row['name'] as string);
    for (const row of rows) names.push(row);
    if (names.length > 0) return names;
  } catch (e) {
    // 某些平台不允许在 querySql 里跑 PRAGMA, 退回空结果集取列元信息
  }
  try {
    const rs = await store.querySql(`SELECT * FROM ${table} LIMIT 0`);
    try {
      const count: number = rs.columnCount;
      for (let i = 0; i < count; i++) {
        names.push(rs.getColumnName(i));
      }
    } finally {
      closeRs(rs);
    }
  } catch (e) {
    console.error(`[SleepyDatabase] columnNames(${table}) failed: ${e instanceof Error ? e.message : String(e)}`);
  }
  return names;
}

/** 缺列才补; 返回 true 表示这一列是本次新加的 */
async function addColumnIfMissing(
  store: relationalStore.RdbStore,
  table: string,
  column: string,
  columnDdl: string
): Promise<boolean> {
  const cols: string[] = await columnNames(store, table);
  if (cols.indexOf(column) >= 0) return false;
  await store.executeSql(`ALTER TABLE ${table} ADD COLUMN ${columnDdl}`);
  return true;
}

/**
 * 打开数据库后的修复回调 — 对齐 Android AppDatabase 的 invalidWeekCountRepair。
 *
 * 旧版编辑器允许零周课表。保留其课程与身份, 回填出足够覆盖全部课程的周数。
 */
async function repairInvalidWeekCounts(store: relationalStore.RdbStore): Promise<void> {
  try {
    await store.executeSql(
      `UPDATE time_tables
       SET maxWeek = MAX(1, COALESCE(
           (SELECT MAX(endWeek) FROM courses WHERE tableId = time_tables.id), 1
       ))
       WHERE maxWeek < 1`);
  } catch (e) {
    // 修复失败不应阻断启动
    console.error(`[SleepyDatabase] invalidWeekCountRepair failed: ${e instanceof Error ? e.message : String(e)}`);
  }
}

/** 节次表回填未完成时停留的版本号: 即回填所属迁移之前的版本, 下次启动据此重做 */
const BACKFILL_PENDING_VERSION = 7;

/**
 * 增量迁移: 从 fromVersion 升到 DB_VERSION。
 *
 * 只加列 / 建表 / 回填, 绝不 DROP 已有表。
 */
async function migrateToCurrent(
  store: relationalStore.RdbStore,
  fromVersion: number
): Promise<boolean> {
  // 迁移前先记下哪些表已经存在 —— 回填逻辑依赖这个判断
  const periodTablesExisted: boolean = await tableExists(store, 'period_tables');
  const timeTablesExisted: boolean = await tableExists(store, 'time_tables');
  const backfillNeeded: boolean =
    timeTablesExisted && (!periodTablesExisted || fromVersion === BACKFILL_PENDING_VERSION);
  if (backfillNeeded) {
    // 先落待办标记再建表: 中途被杀时, 下次启动 period_tables 已存在也能认出要重做
    store.version = BACKFILL_PENDING_VERSION;
  }

  // 1) 建齐六张表(已存在的表不受影响, CREATE TABLE IF NOT EXISTS 是空操作)
  await store.executeSql(SQL_CREATE_TIME_TABLES);
  await store.executeSql(SQL_CREATE_COURSES);
  await store.executeSql(SQL_CREATE_PERIOD_TABLES);
  await store.executeSql(SQL_CREATE_IMPORT_DRAFTS);
  await store.executeSql(SQL_CREATE_CALENDAR_IMPORT_RECORDS);
  await store.executeSql(SQL_CREATE_COURSE_COLORS);

  // 2) 补齐 courses 的新列
  await addColumnIfMissing(store, 'courses', 'alias', "alias TEXT NOT NULL DEFAULT ''");
  await addColumnIfMissing(store, 'courses', 'colorMode', 'colorMode INTEGER NOT NULL DEFAULT 0');
  const addedIrregularNode: boolean =
    await addColumnIfMissing(store, 'courses', 'isIrregularNode', 'isIrregularNode INTEGER NOT NULL DEFAULT 0');
  const addedIrregularTime: boolean =
    await addColumnIfMissing(store, 'courses', 'isIrregularTime', 'isIrregularTime INTEGER NOT NULL DEFAULT 0');
  await addColumnIfMissing(store, 'courses', 'fixedDate', 'fixedDate TEXT DEFAULT NULL');
  await addColumnIfMissing(store, 'courses', 'selectedWeeks', "selectedWeeks TEXT NOT NULL DEFAULT ''");

  // v4 → v5: ownTime=1 的旧行并入新的"非常规时间"标志
  if (addedIrregularTime) {
    await store.executeSql('UPDATE courses SET isIrregularTime = 1 WHERE ownTime = 1');
  }
  if (addedIrregularNode) {
    // 边缘节次标志由 startNode 是否为边缘编号推导, 这里只做保守标记
    console.info('[SleepyDatabase] courses.isIrregularNode added; edge flags are rewritten on save');
  }

  // 3) 补齐 time_tables 的新列
  await addColumnIfMissing(store, 'time_tables', 'periodTableId', 'periodTableId INTEGER');
  await addColumnIfMissing(store, 'time_tables', 'preBindSnapshotJson', "preBindSnapshotJson TEXT NOT NULL DEFAULT ''");
  await addColumnIfMissing(store, 'time_tables', 'reminderEnabled', 'reminderEnabled INTEGER NOT NULL DEFAULT 1');
  await addColumnIfMissing(store, 'time_tables', 'reminderOverride', 'reminderOverride INTEGER DEFAULT NULL');
  await addColumnIfMissing(store, 'time_tables', 'importSourceJson', "importSourceJson TEXT NOT NULL DEFAULT ''");
  await addColumnIfMissing(store, 'time_tables', 'jwSchoolSourceJson', "jwSchoolSourceJson TEXT NOT NULL DEFAULT ''");
  await addColumnIfMissing(store, 'time_tables', 'jwSchoolSourceVerified', 'jwSchoolSourceVerified INTEGER NOT NULL DEFAULT 0');

  // 4) 补齐 period_tables 的新列
  await addColumnIfMissing(store, 'period_tables', 'comboScheduleJson', "comboScheduleJson TEXT NOT NULL DEFAULT ''");

  // 5) v7 → v8 回填: 每张旧课表生成一张独立时间节次表, periodTableId 指过去。
  //    旧用户课表不意外共享同一份作息。
  let backfillPending: boolean = false;
  if (backfillNeeded) {
    backfillPending = !(await backfillPeriodTablesFromTimeTables(store));
  }

  // 6) 索引
  for (const sql of SQL_INDEXES) {
    await store.executeSql(sql);
  }

  console.info(`[SleepyDatabase] migration ${fromVersion} → ${DB_VERSION} completed`);
  return backfillPending;
}

/**
 * v7 → v8 的数据回填 — 对齐 Android MIGRATION_7_8。
 *
 * 只处理还没绑定节次表的课表, 整批放进一个事务; 节次表 id 优先沿用课表 id,
 * 已被占用时顺延。返回 false 表示已整批撤销, 需要下次启动重做。
 */
async function backfillPeriodTablesFromTimeTables(store: relationalStore.RdbStore): Promise<boolean> {
  try {
    store.beginTransaction();
    const rs = await store.querySql(
      'SELECT id, name, nodesPerDay, timeJson, smartConfigJson, createdAt FROM time_tables ' +
        'WHERE periodTableId IS NULL ORDER BY id');
    const rows: Record<string, Object>[] = readAllRows(rs, (row: Record<string, Object>): Record<string, Object> => row);
    for (const row of rows) {
      const id: number = row['id'] as number;
      const name: string = (row['name'] as string) || '';
      const nodesPerDay: number = (row['nodesPerDay'] as number) ?? 12;
      const timeJson: string = (row['timeJson'] as string) || DEFAULT_TIME_JSON;
      const smartConfigJson: string = (row['smartConfigJson'] as string) || '';
      const createdAt: number = (row['createdAt'] as number) ?? 0;
      const taken = await store.querySql(
        'SELECT MAX(id) + 1 AS nextId FROM period_tables WHERE EXISTS (SELECT 1 FROM period_tables WHERE id = ?)', [id]);
      const nextIds: number[] = readAllRows(taken, (r: Record<string, Object>): number => (r['nextId'] as number) ?? 0);
      const periodId: number = nextIds.length > 0 && nextIds[0] > 0 ? nextIds[0] : id;
      await store.executeSql(
        `INSERT INTO period_tables (id, name, nodesPerDay, timeJson, smartConfigJson, comboScheduleJson, createdAt, updatedAt)
         VALUES (?, ?, ?, ?, ?, '', ?, ?)`,
        [periodId, name, nodesPerDay, timeJson, smartConfigJson, createdAt, createdAt]);
      await store.executeSql('UPDATE time_tables SET periodTableId = ? WHERE id = ?', [periodId, id]);
    }
    store.commit();
    console.info(`[SleepyDatabase] backfilled ${rows.length} period table(s) from legacy time_tables`);
    return true;
  } catch (e) {
    // 回填失败不阻断启动: 未绑定的课表回退到自身作息列, 版本号保留待办标记
    console.error(`[SleepyDatabase] period table backfill failed: ${e instanceof Error ? e.message : String(e)}`);
    try {
      store.rollBack();
    } catch (rollbackError) {
      console.error(`[SleepyDatabase] backfill rollback failed: ${rollbackError instanceof Error ? rollbackError.message : String(rollbackError)}`);
    }
    return false;
  }
}

// ─── CourseDao ───────────────────────────────────────────
export class CourseDao {
  private store: relationalStore.RdbStore;
  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  // Corresponds to: @Insert(onConflict = OnConflictStrategy.REPLACE)
  // suspend fun insert(course: CourseEntity): Long
  async insert(course: CourseEntity): Promise<number> {
    return await this.store.insert(
      'courses',
      this.toRow(course),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE
    );
  }

  // @Insert(onConflict = OnConflictStrategy.REPLACE)
  // suspend fun insertAll(courses: List<CourseEntity>): List<Long>
  // Individual inserts with REPLACE (API 12 compatible; batchInsertWithConflictResolution is API 18+)
  async insertAll(courses: CourseEntity[]): Promise<number[]> {
    const ids: number[] = [];
    for (const c of courses) {
      ids.push(await this.insert(c));
    }
    return ids;
  }

  /**
   * @Insert(onConflict = OnConflictStrategy.REPLACE)
   * suspend fun insertAll(courses: List<CourseEntity>): List<Long>
   *
   * 撤回恢复用, 整批重插 — 必须保留原 id。
   *
   * 与上面那个 insertAll 的区别: 那个走 toRow(c) 不写 id 列(交给 SQLite 自增),
   * 给「新建行」用; 这个显式写 id(行 id > 0 时), 给「撤回恢复」用 ——
   * 恢复后课程 id 必须与快照一致, 否则课前提醒的 notificationId
   * (2000 + hash(tableId|courseId|dateKey)) 算出来全变, 已排的闹钟对不上。
   */
  async insertAllKeepingIds(courses: CourseEntity[]): Promise<number[]> {
    const ids: number[] = [];
    for (const c of courses) {
      const row: relationalStore.ValuesBucket = this.toRow(c);
      if (c.id > 0) {
        row['id'] = c.id;
      }
      ids.push(await this.store.insert(
        'courses',
        row,
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE
      ));
    }
    return ids;
  }

  // @Update
  // suspend fun update(course: CourseEntity)
  async update(course: CourseEntity): Promise<void> {
    const pred = new relationalStore.RdbPredicates('courses');
    pred.equalTo('id', course.id);
    await this.store.update(this.toRow(course), pred);
  }

  // @Query("DELETE FROM courses") deleteAll() — 撤回恢复用, 清空全表
  async deleteAll(): Promise<void> {
    await this.store.executeSql('DELETE FROM courses');
  }

  // @Query("DELETE FROM courses WHERE id = :id")
  // suspend fun deleteById(id: Long)
  async deleteById(id: number): Promise<void> {
    await this.store.executeSql('DELETE FROM courses WHERE id = ?', [id]);
  }

  // @Query("DELETE FROM courses WHERE tableId = :tableId")
  // suspend fun deleteByTableId(tableId: Long)
  async deleteByTableId(tableId: number): Promise<void> {
    await this.store.executeSql('DELETE FROM courses WHERE tableId = ?', [tableId]);
  }

  // @Query("SELECT * FROM courses WHERE id = :id LIMIT 1")
  // suspend fun getById(id: Long): CourseEntity?
  async getById(id: number): Promise<CourseEntity | null> {
    const rs = await this.store.querySql(
      'SELECT * FROM courses WHERE id = ? LIMIT 1', [id]);
    return readFirstRow(rs, CourseEntity.fromRow);
  }

  // @Query("SELECT * FROM courses WHERE tableId = :tableId ORDER BY day, startNode, startWeek")
  // suspend fun getByTable(tableId: Long): List<CourseEntity>
  async getByTable(tableId: number): Promise<CourseEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM courses WHERE tableId = ? ORDER BY day, startNode, startWeek', [tableId]);
    return readAllRows(rs, CourseEntity.fromRow);
  }

  // @Query("SELECT * FROM courses WHERE tableId = :tableId AND day = :day ORDER BY startNode")
  // suspend fun getByTableAndDayOnce(tableId: Long, day: Int): List<CourseEntity>
  async getByTableAndDayOnce(tableId: number, day: number): Promise<CourseEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM courses WHERE tableId = ? AND day = ? ORDER BY startNode', [tableId, day]);
    return readAllRows(rs, CourseEntity.fromRow);
  }

  // @Query("SELECT * FROM courses WHERE tableId = :tableId AND groupId = :groupId")
  // suspend fun getByGroupId(tableId: Long, groupId: String): List<CourseEntity>
  async getByGroupId(tableId: number, groupId: string): Promise<CourseEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM courses WHERE tableId = ? AND groupId = ?', [tableId, groupId]);
    return readAllRows(rs, CourseEntity.fromRow);
  }

  // @Query("DELETE FROM courses WHERE tableId = :tableId AND groupId = :groupId")
  // suspend fun deleteByGroupId(tableId: Long, groupId: String)
  async deleteByGroupId(tableId: number, groupId: string): Promise<void> {
    await this.store.executeSql(
      'DELETE FROM courses WHERE tableId = ? AND groupId = ?', [tableId, groupId]);
  }

  // @Query("SELECT COUNT(*) FROM courses WHERE tableId = :tableId")
  // suspend fun countByTable(tableId: Long): Int
  async countByTable(tableId: number): Promise<number> {
    const rs = await this.store.querySql(
      'SELECT COUNT(*) AS c FROM courses WHERE tableId = ?', [tableId]);
    return readFirstLong(rs, 'c');
  }

  // @Query("SELECT COUNT(*) FROM courses")
  // suspend fun totalCount(): Int
  async totalCount(): Promise<number> {
    const rs = await this.store.querySql('SELECT COUNT(*) AS c FROM courses');
    return readFirstLong(rs, 'c');
  }

  // @Query("SELECT * FROM courses ORDER BY id")
  // suspend fun getAll(): List<CourseEntity>
  // 认亲名册用: 全库同名课 → 旧 groupId, 颜色跨导入/跨表不变。
  async getAll(): Promise<CourseEntity[]> {
    const rs = await this.store.querySql('SELECT * FROM courses ORDER BY id');
    return readAllRows(rs, CourseEntity.fromRow);
  }

  // @Transaction suspend fun replaceAll(tableId: Long, courses: List<CourseEntity>)
  // Equivalent: DELETE all for tableId, then batch INSERT (no conflict — table empty for this tableId)
  async replaceAll(tableId: number, courses: CourseEntity[]): Promise<void> {
    await this.deleteByTableId(tableId);
    if (courses.length > 0) {
      const rows = courses.map(c => this.toRow(c));
      await this.store.batchInsert('courses', rows);
    }
  }

  private toRow(c: CourseEntity): relationalStore.ValuesBucket {
    return {
      groupId: c.groupId,
      tableId: c.tableId,
      courseName: c.courseName,
      teacher: c.teacher,
      room: c.room,
      note: c.note,
      alias: c.alias,
      day: c.day,
      startNode: c.startNode,
      step: c.step,
      startWeek: c.startWeek,
      endWeek: c.endWeek,
      type: c.type,
      selectedWeeks: c.selectedWeeks,
      color: c.color,
      colorMode: c.colorMode,
      ownTime: c.ownTime ? 1 : 0,
      isIrregularNode: c.isIrregularNode ? 1 : 0,
      isIrregularTime: c.isIrregularTime ? 1 : 0,
      startTime: c.startTime,
      endTime: c.endTime,
      credit: c.credit,
      level: c.level,
      fixedDate: c.fixedDate,
    };
  }
}

// ─── TimeTableDao ────────────────────────────────────────
export class TimeTableDao {
  private store: relationalStore.RdbStore;
  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  // @Insert(onConflict = OnConflictStrategy.REPLACE)
  // suspend fun insert(table: TimeTableEntity): Long
  async insert(table: TimeTableEntity): Promise<number> {
    return await this.store.insert(
      'time_tables',
      this.toRow(table),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE
    );
  }

  // @Update
  // suspend fun update(table: TimeTableEntity)
  async update(table: TimeTableEntity): Promise<void> {
    // Preserve original createdAt — fetch first
    const original = await this.getById(table.id);
    const createdAt = original ? original.createdAt : (table.createdAt || Date.now());

    const pred = new relationalStore.RdbPredicates('time_tables');
    pred.equalTo('id', table.id);
    await this.store.update(this.toRow(table, createdAt), pred);
  }

  // @Insert(onConflict = OnConflictStrategy.REPLACE)
  // suspend fun insertAll(tables: List<TimeTableEntity>) — 撤回恢复用, 整批重插
  async insertAll(tables: TimeTableEntity[]): Promise<void> {
    for (const table of tables) {
      await this.store.insert('time_tables', this.toRow(table, undefined, true),
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    }
  }

  // @Query("DELETE FROM time_tables") deleteAll() — 撤回恢复用, 清空全表
  async deleteAll(): Promise<void> {
    await this.store.executeSql('DELETE FROM time_tables');
  }

  // @Query("DELETE FROM time_tables WHERE id = :id")
  // suspend fun deleteById(id: Long)
  async deleteById(id: number): Promise<void> {
    await this.store.executeSql('DELETE FROM time_tables WHERE id = ?', [id]);
  }

  // @Query("SELECT * FROM time_tables WHERE id = :id LIMIT 1")
  // suspend fun getById(id: Long): TimeTableEntity?
  async getById(id: number): Promise<TimeTableEntity | null> {
    const rs = await this.store.querySql(
      'SELECT * FROM time_tables WHERE id = ? LIMIT 1', [id]);
    return readFirstRow(rs, TimeTableEntity.fromRow);
  }

  // @Query("SELECT * FROM time_tables ORDER BY createdAt DESC")
  // suspend fun getAll(): List<TimeTableEntity>
  async getAll(): Promise<TimeTableEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM time_tables ORDER BY createdAt DESC');
    return readAllRows(rs, TimeTableEntity.fromRow);
  }

  // @Query("SELECT COUNT(*) FROM time_tables")
  // suspend fun count(): Int
  async count(): Promise<number> {
    const rs = await this.store.querySql('SELECT COUNT(*) AS c FROM time_tables');
    return readFirstLong(rs, 'c');
  }

  // @Query("UPDATE time_tables SET isDefault = (id = :id)")
  // suspend fun setDefault(id: Long)
  async setDefault(id: number): Promise<void> {
    await this.store.executeSql('UPDATE time_tables SET isDefault = (id = ?)', [id]);
  }

  // @Query("SELECT * FROM time_tables WHERE isDefault = 1 LIMIT 1")
  // suspend fun getDefault(): TimeTableEntity?
  async getDefault(): Promise<TimeTableEntity | null> {
    const rs = await this.store.querySql(
      'SELECT * FROM time_tables WHERE isDefault = 1 LIMIT 1');
    return readFirstRow(rs, TimeTableEntity.fromRow);
  }

  // @Query("SELECT * FROM time_tables WHERE periodTableId = :periodTableId ORDER BY createdAt DESC")
  // suspend fun getAllBoundTo(periodTableId: Long): List<TimeTableEntity>
  async getAllBoundTo(periodTableId: number): Promise<TimeTableEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM time_tables WHERE periodTableId = ? ORDER BY createdAt DESC', [periodTableId]);
    return readAllRows(rs, TimeTableEntity.fromRow);
  }

  // @Query("UPDATE time_tables SET reminderEnabled = :enabled, reminderOverride = :enabled WHERE id = :id")
  // suspend fun setReminderEnabled(id: Long, enabled: Boolean): Int
  async setReminderEnabled(id: number, enabled: boolean): Promise<number> {
    const pred = new relationalStore.RdbPredicates('time_tables');
    pred.equalTo('id', id);
    // update 返回受影响行数 — 与 Room 的 Int 返回值语义一致
    return await this.store.update({
      reminderEnabled: enabled ? 1 : 0,
      reminderOverride: enabled ? 1 : 0,
    }, pred);
  }

  private toRow(table: TimeTableEntity, createdAt?: number, keepId?: boolean): relationalStore.ValuesBucket {
    const bucket: relationalStore.ValuesBucket = {
      name: table.name,
      startDate: table.startDate,
      maxWeek: table.maxWeek,
      nodesPerDay: table.nodesPerDay,
      timeJson: table.timeJson,
      color: table.color,
      isDefault: table.isDefault ? 1 : 0,
      smartConfigJson: table.smartConfigJson,
      createdAt: createdAt !== undefined ? createdAt : (table.createdAt || Date.now()),
      periodTableId: table.periodTableId,
      preBindSnapshotJson: table.preBindSnapshotJson,
      reminderEnabled: table.reminderEnabled ? 1 : 0,
      reminderOverride: table.reminderOverride,
      importSourceJson: table.importSourceJson,
      jwSchoolSourceJson: table.jwSchoolSourceJson,
      jwSchoolSourceVerified: table.jwSchoolSourceVerified ? 1 : 0,
    };
    // Room 的 autoGenerate: id = 0 → 让 SQLite 自增; id > 0 → 保留原 id
    // (撤回恢复的整批重插必须保留原 id, 否则引用会错位)
    if (keepId === true || table.id > 0) {
      bucket['id'] = table.id;
    }
    return bucket;
  }
}

// ─── SleepyDatabase ──────────────────────────────────────
export class SleepyDatabase {
  private static instance: SleepyDatabase | null = null;
  private static initPromise: Promise<SleepyDatabase> | null = null; // mutex
  private store: relationalStore.RdbStore | null = null;
  private courseDaoValue: CourseDao | null = null;
  private timeTableDaoValue: TimeTableDao | null = null;
  private periodTableDaoValue: PeriodTableDao | null = null;
  private importDraftDaoValue: ImportDraftDao | null = null;
  private calendarImportRecordDaoValue: CalendarImportRecordDao | null = null;
  private courseColorDaoValue: CourseColorDao | null = null;
  get courseDao(): CourseDao { if (this.courseDaoValue === null) throw new Error('Database not initialized'); return this.courseDaoValue; }
  get timeTableDao(): TimeTableDao { if (this.timeTableDaoValue === null) throw new Error('Database not initialized'); return this.timeTableDaoValue; }
  /** 独立时间节次表 DAO (issue#40) */
  get periodTableDao(): PeriodTableDao { if (this.periodTableDaoValue === null) throw new Error('Database not initialized'); return this.periodTableDaoValue; }
  /** 导入草稿 DAO (issue#39) */
  get importDraftDao(): ImportDraftDao { if (this.importDraftDaoValue === null) throw new Error('Database not initialized'); return this.importDraftDaoValue; }
  /** 系统日历导入记录 DAO */
  get calendarImportRecordDao(): CalendarImportRecordDao { if (this.calendarImportRecordDaoValue === null) throw new Error('Database not initialized'); return this.calendarImportRecordDaoValue; }
  /** 课程持久色相 DAO */
  get courseColorDao(): CourseColorDao { if (this.courseColorDaoValue === null) throw new Error('Database not initialized'); return this.courseColorDaoValue; }

  /** Returns the previously initialized instance or null */
  static getInstance(): SleepyDatabase | null {
    return SleepyDatabase.instance;
  }

  /**
   * Initialize the database.
   *
   * Calling a second time with the same context returns the existing instance.
   *
   * @param context - application context (usually from globalThis or getContext())
   * @throws if DB creation / migration fails
   */
  static async init(context: Context): Promise<SleepyDatabase> {
    // 1. Fast path: already initialized
    if (SleepyDatabase.instance?.store) {
      return SleepyDatabase.instance;
    }

    // 2. If another call is in progress, wait for it
    if (SleepyDatabase.initPromise) {
      return SleepyDatabase.initPromise;
    }

    // 3. Create mutex promise
    SleepyDatabase.initPromise = (async (): Promise<SleepyDatabase> => {
      try {
        // Double-check: another caller may have completed while we were creating the promise
        if (SleepyDatabase.instance?.store) {
          return SleepyDatabase.instance;
        }

        const db = new SleepyDatabase();
        const config: relationalStore.StoreConfig = {
          name: DB_NAME,
          securityLevel: relationalStore.SecurityLevel.S1,
        };

        // Open / create
        db.store = await relationalStore.getRdbStore(context, config);

        // 版本处理: 增量迁移, 严禁破坏性迁移(任意版本升级会清空用户课表)
        const currentVersion: number = db.store.version;
        let backfillPending: boolean = false;
        try {
          backfillPending = await migrateToCurrent(db.store, currentVersion);
        } catch (e) {
          // 迁移失败不静默清库, 记日志并向上抛错
          const msg = `[SleepyDatabase] migration from version ${currentVersion} failed: ${e instanceof Error ? e.message : String(e)}`;
          console.error(msg);
          throw new Error(msg);
        }
        const targetVersion: number = backfillPending ? BACKFILL_PENDING_VERSION : DB_VERSION;
        if (db.store.version !== targetVersion) {
          db.store.version = targetVersion;
        }

        // 打开后的修复回调 (对齐 Android invalidWeekCountRepair)
        await repairInvalidWeekCounts(db.store);

        // Wire up DAOs
        db.courseDaoValue = new CourseDao(db.store);
        db.timeTableDaoValue = new TimeTableDao(db.store);
        db.periodTableDaoValue = new PeriodTableDao(db.store);
        db.importDraftDaoValue = new ImportDraftDao(db.store);
        db.calendarImportRecordDaoValue = new CalendarImportRecordDao(db.store);
        db.courseColorDaoValue = new CourseColorDao(db.store);

        // Cache singleton
        SleepyDatabase.instance = db;
        return db;
      } catch (e) {
        const msg = `[SleepyDatabase] init failed: ${e instanceof Error ? e.message : String(e)}`;
        console.error(msg);
        throw new Error(msg);
      } finally {
        SleepyDatabase.initPromise = null; // release mutex
      }
    })();

    return SleepyDatabase.initPromise;
  }

  /**
   * 在同一 RDB 事务中执行复合写入。
   * Android 端由 Room withTransaction 保证课表编辑的原子性；
   * Harmony 端所有 DAO 共享这个 RdbStore，因此在仓库边界集中开启事务。
   */
  async runInTransaction<T>(work: () => Promise<T>): Promise<T> {
    const store: relationalStore.RdbStore | null = this.store;
    if (store === null) {
      throw new Error('Database not initialized');
    }
    store.beginTransaction();
    try {
      const result: T = await work();
      store.commit();
      return result;
    } catch (e) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        console.error(`[SleepyDatabase] transaction rollback failed: ${rollbackError instanceof Error ? rollbackError.message : String(rollbackError)}`);
      }
      throw new Error(e instanceof Error ? e.message : String(e));
    }
  }

  /** Explicitly close the database and release resources */
  async close(): Promise<void> {
    // Wait for any in-flight init() to complete
    if (SleepyDatabase.initPromise) {
      await SleepyDatabase.initPromise;
    }
    this.store = null;
    this.courseDaoValue = null;
    this.timeTableDaoValue = null;
    this.periodTableDaoValue = null;
    this.importDraftDaoValue = null;
    this.calendarImportRecordDaoValue = null;
    this.courseColorDaoValue = null;
    SleepyDatabase.instance = null;
  }
}

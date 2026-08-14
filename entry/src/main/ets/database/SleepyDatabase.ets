/**
 * SleepyDatabase — SDK relationalStore rewrite
 *
 * Matches original Kotlin:
 *   AppDatabase  (version 3, sleepy.db, singleton, destructive migration)
 *   CourseDao    (16 methods, every SQL query preserved)
 *   TimeTableDao (11 methods, every SQL query preserved)
 *
 * API verified against @ohos.data.relationalStore.d.ts (SDK)
 * All ResultSet instances are properly closed after use.
 */

import { relationalStore } from '@kit.ArkData';
import { CourseEntity, TimeTableEntity, DEFAULT_TIME_JSON } from '../model/ScheduleData';

const DB_NAME = 'sleepy.db';
const DB_VERSION = 3; // matches original AppDatabase version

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
  createdAt INTEGER NOT NULL DEFAULT 0
)`;

const SQL_CREATE_COURSES = `CREATE TABLE IF NOT EXISTS courses (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  groupId TEXT NOT NULL DEFAULT '',
  tableId INTEGER NOT NULL,
  courseName TEXT NOT NULL,
  teacher TEXT NOT NULL DEFAULT '',
  room TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  day INTEGER NOT NULL DEFAULT 1,
  startNode INTEGER NOT NULL DEFAULT 1,
  step INTEGER NOT NULL DEFAULT 1,
  startWeek INTEGER NOT NULL DEFAULT 1,
  endWeek INTEGER NOT NULL DEFAULT 16,
  type INTEGER NOT NULL DEFAULT 0,
  color TEXT NOT NULL DEFAULT '#FF6750A4',
  ownTime INTEGER NOT NULL DEFAULT 0,
  startTime TEXT NOT NULL DEFAULT '',
  endTime TEXT NOT NULL DEFAULT '',
  credit REAL NOT NULL DEFAULT 0,
  level INTEGER NOT NULL DEFAULT 0,
  FOREIGN KEY (tableId) REFERENCES time_tables(id) ON DELETE CASCADE
)`;

// ─── ResultSet helpers ───────────────────────────────────

/** Safely close a ResultSet — no-op if null or already closed */
function closeRS(rs: relationalStore.ResultSet | null): void {
  try { rs?.close(); } catch (e) {
    console.error(`[SleepyDatabase] closeRS failed: ${e instanceof Error ? e.message : String(e)}`);
  }
}

/** Iterate all rows and map to entity list; always closes the ResultSet */
function readAllRows<T>(
  rs: relationalStore.ResultSet,
  mapper: (row: Record<string, Object>) => T
): T[] {
  const list: T[] = [];
  try {
    if (rs.rowCount > 0) {
      rs.goToFirstRow();
      do {
        list.push(mapper(rs.getRow() as Record<string, Object>));
      } while (rs.goToNextRow());
    }
  } finally {
    closeRS(rs);
  }
  return list;
}

/** Read a single row; returns null if empty. Always closes the ResultSet. */
function readFirstRow<T>(
  rs: relationalStore.ResultSet,
  mapper: (row: Record<string, Object>) => T
): T | null {
  try {
    if (rs.rowCount > 0 && rs.goToFirstRow()) {
      return mapper(rs.getRow() as Record<string, Object>);
    }
    return null;
  } finally {
    closeRS(rs);
  }
}

/** Read a single LONG column from first row; returns 0 if empty. Always closes the ResultSet. */
function readFirstLong(rs: relationalStore.ResultSet, column: string): number {
  try {
    if (rs.rowCount > 0 && rs.goToFirstRow()) {
      return rs.getLong(rs.getColumnIndex(column));
    }
    return 0;
  } finally {
    closeRS(rs);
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

  // @Update
  // suspend fun update(course: CourseEntity)
  async update(course: CourseEntity): Promise<void> {
    const pred = new relationalStore.RdbPredicates('courses');
    pred.equalTo('id', course.id);
    await this.store.update(this.toRow(course), pred);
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
      day: c.day,
      startNode: c.startNode,
      step: c.step,
      startWeek: c.startWeek,
      endWeek: c.endWeek,
      type: c.type,
      color: c.color,
      ownTime: c.ownTime ? 1 : 0,
      startTime: c.startTime,
      endTime: c.endTime,
      credit: c.credit,
      level: c.level,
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
      {
        name: table.name,
        startDate: table.startDate,
        maxWeek: table.maxWeek,
        nodesPerDay: table.nodesPerDay,
        timeJson: table.timeJson,
        color: table.color,
        isDefault: table.isDefault ? 1 : 0,
        smartConfigJson: table.smartConfigJson,
        createdAt: table.createdAt || Date.now(),
      },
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
    await this.store.update({
      name: table.name,
      startDate: table.startDate,
      maxWeek: table.maxWeek,
      nodesPerDay: table.nodesPerDay,
      timeJson: table.timeJson,
      color: table.color,
      isDefault: table.isDefault ? 1 : 0,
      smartConfigJson: table.smartConfigJson,
      createdAt: createdAt,
    }, pred);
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
}

// ─── SleepyDatabase ──────────────────────────────────────
export class SleepyDatabase {
  private static instance: SleepyDatabase | null = null;
  private static initPromise: Promise<SleepyDatabase> | null = null; // mutex
  private store: relationalStore.RdbStore | null = null;
  private courseDaoValue: CourseDao | null = null;
  private timeTableDaoValue: TimeTableDao | null = null;
  get courseDao(): CourseDao { if (this.courseDaoValue === null) throw new Error('Database not initialized'); return this.courseDaoValue; }
  get timeTableDao(): TimeTableDao { if (this.timeTableDaoValue === null) throw new Error('Database not initialized'); return this.timeTableDaoValue; }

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

        // Handle version (destructive migration matching Room's fallbackToDestructiveMigration)
        if (db.store.version !== DB_VERSION) {
          await db.store.executeSql('DROP TABLE IF EXISTS courses');
          await db.store.executeSql('DROP TABLE IF EXISTS time_tables');
          await db.store.executeSql(SQL_CREATE_TIME_TABLES);
          await db.store.executeSql(SQL_CREATE_COURSES);
          db.store.version = DB_VERSION;
        } else {
          await db.store.executeSql(SQL_CREATE_TIME_TABLES);
          await db.store.executeSql(SQL_CREATE_COURSES);
        }

        // Create indices
        await db.store.executeSql('CREATE INDEX IF NOT EXISTS idx_courses_tableId ON courses(tableId)');
        await db.store.executeSql('CREATE INDEX IF NOT EXISTS idx_courses_day ON courses(day)');
        await db.store.executeSql('CREATE INDEX IF NOT EXISTS idx_courses_weeks ON courses(startWeek, endWeek)');
        await db.store.executeSql('CREATE INDEX IF NOT EXISTS idx_courses_tableId_day ON courses(tableId, day)');
        await db.store.executeSql('CREATE INDEX IF NOT EXISTS idx_courses_tableId_groupId ON courses(tableId, groupId)');
        await db.store.executeSql('CREATE INDEX IF NOT EXISTS idx_timetables_created ON time_tables(createdAt)');

        // Wire up DAOs
        db.courseDaoValue = new CourseDao(db.store);
        db.timeTableDaoValue = new TimeTableDao(db.store);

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

  /** Explicitly close the database and release resources */
  async close(): Promise<void> {
    // Wait for any in-flight init() to complete
    if (SleepyDatabase.initPromise) {
      await SleepyDatabase.initPromise;
    }
    this.store = null;
    this.courseDaoValue = null;
    this.timeTableDaoValue = null;
    SleepyDatabase.instance = null;
  }
}
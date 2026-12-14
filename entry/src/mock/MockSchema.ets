/**
 * MockSchema — Previewer 内存库建表脚本。
 * DDL 逐字取自 src/main/ets/database/SleepyDatabase.ets(v19 终态 schema)。
 * 全新内存库直接建终态表 + 索引, 与真源 migrateToCurrent 的最终结果一致。
 */

import { relationalStore } from '@kit.ArkData';
import { DEFAULT_TIME_JSON } from '../main/ets/model/ScheduleData';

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


export async function migrateMockSchema(store: relationalStore.RdbStore): Promise<void> {
  await store.executeSql(SQL_CREATE_TIME_TABLES);
  await store.executeSql(SQL_CREATE_COURSES);
  await store.executeSql(SQL_CREATE_PERIOD_TABLES);
  await store.executeSql(SQL_CREATE_IMPORT_DRAFTS);
  await store.executeSql(SQL_CREATE_CALENDAR_IMPORT_RECORDS);
  await store.executeSql(SQL_CREATE_COURSE_COLORS);
  for (const sql of SQL_INDEXES) {
    await store.executeSql(sql);
  }
  store.version = 19;
}

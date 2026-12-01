/**
 * BackupArchive — 完整备份包 (导出 / 导入)
 *
 * 对齐 Android MigrationExecutor.export/import 的语义: 备份包含三块
 *   - DATABASE  课表 + 课程 + 独立作息表
 *   - PREFERENCES 偏好设置
 *   - WIDGETS  小组件相关配置(鸿蒙端无独立小组件配置表, 归入 PREFERENCES)
 *
 * 鸿蒙端与 Android 的差异(必须让用户知晓):
 *   - Android 的备份包是 zip 归档(MigrationExecutor 内含 zip);
 *     鸿蒙端没有 zip 写入 API 可直接用, 这里改成单文件 JSON 文本,
 *     后缀仍用 .sleepybackup, 便于用户识别。恢复时按内容解析, 不看后缀。
 *   - Android 的 import 有 OVERWRITE / MERGE 两种模式; 鸿蒙端同样支持两种:
 *       OVERWRITE 清空现有课表后写入备份内容
 *       MERGE     保留现有课表, 把备份里的课表追加进来
 *
 * 备份内容(JSON):
 * {
 *   "format": "sleepy-backup",
 *   "version": 1,
 *   "createdAt": 1712345678901,
 *   "tables": [ … ], "courses": [ … ], "periodTables": [ … ],
 *   "preferences": { "key": value }
 * }
 */
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';

export const BACKUP_FORMAT: string = 'sleepy-backup';
export const BACKUP_VERSION: number = 1;

/** 导入模式 — 对齐 Android MigrationExecutor.ImportMode */
export enum BackupImportMode {
  OVERWRITE = 0,
  MERGE = 1
}

/** 导入结果统计 */
export class BackupImportReport {
  timeTables: number = 0;
  courses: number = 0;
  periodTables: number = 0;
  preferences: number = 0;
}

// ─── JSON 行结构 ──────────────────────────────────────────────────────

interface BackupTableJson {
  id: number;
  name: string;
  startDate: string;
  maxWeek: number;
  nodesPerDay: number;
  timeJson: string;
  color: string;
  isDefault: boolean;
  smartConfigJson: string;
  createdAt: number;
  periodTableId: number | null;
  preBindSnapshotJson: string;
  reminderEnabled: boolean;
  reminderOverride: boolean | null;
  importSourceJson: string;
  jwSchoolSourceJson: string;
  jwSchoolSourceVerified: boolean;
}

interface BackupCourseJson {
  groupId: string;
  tableId: number;
  courseName: string;
  teacher: string;
  room: string;
  note: string;
  alias: string;
  day: number;
  startNode: number;
  step: number;
  startWeek: number;
  endWeek: number;
  type: number;
  color: string;
  colorMode: number;
  ownTime: boolean;
  isIrregularNode: boolean;
  isIrregularTime: boolean;
  startTime: string;
  endTime: string;
  credit: number;
  level: number;
  fixedDate: string | null;
}

interface BackupPeriodJson {
  sourceId: number;
  name: string;
  nodesPerDay: number;
  timeJson: string;
  smartConfigJson: string;
  comboScheduleJson: string;
  createdAt: number;
  updatedAt: number;
}

interface BackupRootJson {
  format: string;
  version: number;
  createdAt: number;
  tables: BackupTableJson[];
  courses: BackupCourseJson[];
  periodTables: BackupPeriodJson[];
  preferences: Record<string, preferences.ValueType>;
}

function jsonStr(s: string): string {
  let out: string = '"';
  for (let i = 0; i < s.length; i++) {
    const ch: string = s.charAt(i);
    const code: number = s.charCodeAt(i);
    if (ch === '"') out += '\\"';
    else if (ch === '\\') out += '\\\\';
    else if (ch === '\n') out += '\\n';
    else if (ch === '\r') out += '\\r';
    else if (ch === '\t') out += '\\t';
    else if (code < 0x20) out += `\\u${code.toString(16).padStart(4, '0')}`;
    else out += ch;
  }
  return out + '"';
}

function jsonNumOrNull(n: number | null): string {
  return n === null ? 'null' : String(n);
}

function jsonBool(b: boolean): string {
  return b ? 'true' : 'false';
}

function readAllPreferences(context: Context): Record<string, preferences.ValueType> {
  const out: Record<string, preferences.ValueType> = {};
  try {
    const prefs: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: 'sleepy_prefs' });
    if (!prefs) return out;
    const all: preferences.ValueType = prefs.getAllSync();
    const record: Record<string, preferences.ValueType> = all as Record<string, preferences.ValueType>;
    for (const key of Object.keys(record)) {
      out[key] = record[key];
    }
  } catch (e) {
    console.error('BackupArchive: readAllPreferences failed', e);
  }
  return out;
}

function writePreferences(context: Context, values: Record<string, preferences.ValueType>): number {
  let count: number = 0;
  try {
    const prefs: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: 'sleepy_prefs' });
    if (!prefs) return 0;
    for (const key of Object.keys(values)) {
      prefs.putSync(key, values[key]);
      count++;
    }
    prefs.flush();
  } catch (e) {
    console.error('BackupArchive: writePreferences failed', e);
  }
  return count;
}

export class BackupArchive {
  /** 采集完整备份, 返回 JSON 文本 */
  static async exportAll(context: Context): Promise<string> {
    const db: SleepyDatabase = await SleepyDatabase.init(context);
    const repo: ScheduleRepository = new ScheduleRepository(db);
    const tables: TimeTableEntity[] = await repo.getAllTables();
    const courses: CourseEntity[] = [];
    for (const table of tables) {
      const list: CourseEntity[] = await repo.getCourses(table.id);
      for (const c of list) courses.push(c);
    }
    const periodTables: PeriodTableEntity[] = await repo.getAllPeriodTables();
    const prefs: Record<string, preferences.ValueType> = readAllPreferences(context);

    const parts: string[] = [];
    parts.push('"format":' + jsonStr(BACKUP_FORMAT));
    parts.push('"version":' + String(BACKUP_VERSION));
    parts.push('"createdAt":' + String(Date.now()));

    const tableItems: string[] = [];
    for (const t of tables) {
      tableItems.push('{' +
        '"id":' + String(t.id) + ',' +
        '"name":' + jsonStr(t.name) + ',' +
        '"startDate":' + jsonStr(t.startDate) + ',' +
        '"maxWeek":' + String(t.maxWeek) + ',' +
        '"nodesPerDay":' + String(t.nodesPerDay) + ',' +
        '"timeJson":' + jsonStr(t.timeJson) + ',' +
        '"color":' + jsonStr(t.color) + ',' +
        '"isDefault":' + jsonBool(t.isDefault) + ',' +
        '"smartConfigJson":' + jsonStr(t.smartConfigJson) + ',' +
        '"createdAt":' + String(t.createdAt) + ',' +
        '"periodTableId":' + jsonNumOrNull(t.periodTableId) + ',' +
        '"preBindSnapshotJson":' + jsonStr(t.preBindSnapshotJson) + ',' +
        '"reminderEnabled":' + jsonBool(t.reminderEnabled) + ',' +
        '"reminderOverride":' + (t.reminderOverride === null ? 'null' : jsonBool(t.reminderOverride)) + ',' +
        '"importSourceJson":' + jsonStr(t.importSourceJson) + ',' +
        '"jwSchoolSourceJson":' + jsonStr(t.jwSchoolSourceJson) + ',' +
        '"jwSchoolSourceVerified":' + jsonBool(t.jwSchoolSourceVerified) +
        '}');
    }
    parts.push('"tables":[' + tableItems.join(',') + ']');

    const courseItems: string[] = [];
    for (const c of courses) {
      courseItems.push('{' +
        '"groupId":' + jsonStr(c.groupId) + ',' +
        '"tableId":' + String(c.tableId) + ',' +
        '"courseName":' + jsonStr(c.courseName) + ',' +
        '"teacher":' + jsonStr(c.teacher) + ',' +
        '"room":' + jsonStr(c.room) + ',' +
        '"note":' + jsonStr(c.note) + ',' +
        '"alias":' + jsonStr(c.alias) + ',' +
        '"day":' + String(c.day) + ',' +
        '"startNode":' + String(c.startNode) + ',' +
        '"step":' + String(c.step) + ',' +
        '"startWeek":' + String(c.startWeek) + ',' +
        '"endWeek":' + String(c.endWeek) + ',' +
        '"type":' + String(c.type) + ',' +
        '"color":' + jsonStr(c.color) + ',' +
        '"colorMode":' + String(c.colorMode) + ',' +
        '"ownTime":' + jsonBool(c.ownTime) + ',' +
        '"isIrregularNode":' + jsonBool(c.isIrregularNode) + ',' +
        '"isIrregularTime":' + jsonBool(c.isIrregularTime) + ',' +
        '"startTime":' + jsonStr(c.startTime) + ',' +
        '"endTime":' + jsonStr(c.endTime) + ',' +
        '"credit":' + String(c.credit) + ',' +
        '"level":' + String(c.level) + ',' +
        '"fixedDate":' + (c.fixedDate === null ? 'null' : jsonStr(c.fixedDate)) +
        '}');
    }
    parts.push('"courses":[' + courseItems.join(',') + ']');

    const periodItems: string[] = [];
    for (const pt of periodTables) {
      periodItems.push('{' +
        '"sourceId":' + String(pt.id) + ',' +
        '"name":' + jsonStr(pt.name) + ',' +
        '"nodesPerDay":' + String(pt.nodesPerDay) + ',' +
        '"timeJson":' + jsonStr(pt.timeJson) + ',' +
        '"smartConfigJson":' + jsonStr(pt.smartConfigJson) + ',' +
        '"comboScheduleJson":' + jsonStr(pt.comboScheduleJson) + ',' +
        '"createdAt":' + String(pt.createdAt) + ',' +
        '"updatedAt":' + String(pt.updatedAt) +
        '}');
    }
    parts.push('"periodTables":[' + periodItems.join(',') + ']');

    const prefItems: string[] = [];
    for (const key of Object.keys(prefs)) {
      prefItems.push(jsonStr(key) + ':' + JSON.stringify(prefs[key]));
    }
    parts.push('"preferences":{' + prefItems.join(',') + '}');

    return '{' + parts.join(',') + '}';
  }

  /** 解析备份文本, 失败抛错 */
  static parse(text: string, context: Context): BackupRootJson {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      throw new Error(context.resourceManager.getStringByNameSync('pg_backup_empty'));
    }
    let root: BackupRootJson;
    try {
      root = JSON.parse(trimmed) as BackupRootJson;
    } catch (e) {
      console.error('BackupArchive: parse failed', e);
      throw new Error(context.resourceManager.getStringByNameSync('pg_backup_invalid_json'));
    }
    if (root.format !== BACKUP_FORMAT) {
      throw new Error(context.resourceManager.getStringByNameSync('pg_backup_not_sleepy'));
    }
    return root;
  }

  /** 从备份文本恢复, 返回统计 */
  static async importFrom(context: Context, text: string, mode: BackupImportMode): Promise<BackupImportReport> {
    const root: BackupRootJson = BackupArchive.parse(text, context);
    const db: SleepyDatabase = await SleepyDatabase.init(context);
    const repo: ScheduleRepository = new ScheduleRepository(db);
    const report: BackupImportReport = new BackupImportReport();

    const tableRows: BackupTableJson[] = root.tables ?? [];
    const courseRows: BackupCourseJson[] = root.courses ?? [];
    const periodRows: BackupPeriodJson[] = root.periodTables ?? [];
    const prefValues: Record<string, preferences.ValueType> = root.preferences ?? {};

    if (mode === BackupImportMode.OVERWRITE) {
      const existing: TimeTableEntity[] = await repo.getAllTables();
      for (const t of existing) {
        await repo.deleteTable(t.id);
      }
      const existingPeriods: PeriodTableEntity[] = await repo.getAllPeriodTables();
      for (const pt of existingPeriods) {
        // 覆盖恢复是全量重建, 走绕过绑定守卫的通道 (对位 Android MigrationExecutor 清库)
        await repo.deletePeriodTable(pt.id, true);
      }
    }

    // 作息表先落库, 课表后面才能按 id 绑定
    // key = 备份里的原始 id, value = 新库里的 id
    const periodIdMap: Map<number, number> = new Map<number, number>();
    for (const r of periodRows) {
      const pt: PeriodTableEntity = new PeriodTableEntity({
        name: r.name && r.name.length > 0 ? r.name : context.resourceManager.getStringByNameSync('pg_imported_period_table'),
        nodesPerDay: r.nodesPerDay ?? 12,
        timeJson: r.timeJson ?? '',
        smartConfigJson: r.smartConfigJson ?? '',
        comboScheduleJson: r.comboScheduleJson ?? '',
        createdAt: r.createdAt ?? Date.now(),
        updatedAt: r.updatedAt ?? Date.now()
      });
      const newId: number = await repo.insertPeriodTable(pt);
      periodIdMap.set(r.sourceId ?? 0, newId);
      report.periodTables++;
    }

    const tableIdMap: Map<number, number> = new Map<number, number>();
    for (const r of tableRows) {
      const oldPeriodId: number | null = r.periodTableId ?? null;
      let newPeriodId: number | null = null;
      if (oldPeriodId !== null && oldPeriodId > 0) {
        newPeriodId = periodIdMap.get(oldPeriodId) ?? null;
      }
      const table: TimeTableEntity = new TimeTableEntity({
        name: r.name && r.name.length > 0 ? r.name : context.resourceManager.getStringByNameSync('pg_imported_table'),
        startDate: r.startDate ?? '',
        maxWeek: r.maxWeek ?? 20,
        nodesPerDay: r.nodesPerDay ?? 12,
        timeJson: r.timeJson ?? '',
        color: r.color && r.color.length > 0 ? r.color : '#FF6750A4',
        isDefault: r.isDefault ?? false,
        smartConfigJson: r.smartConfigJson ?? '',
        createdAt: r.createdAt ?? Date.now(),
        periodTableId: newPeriodId,
        preBindSnapshotJson: r.preBindSnapshotJson ?? '',
        reminderEnabled: r.reminderEnabled ?? true,
        reminderOverride: r.reminderOverride ?? null,
        importSourceJson: r.importSourceJson ?? '',
        jwSchoolSourceJson: r.jwSchoolSourceJson ?? '',
        jwSchoolSourceVerified: r.jwSchoolSourceVerified ?? false
      });
      const newId: number = await repo.insertTable(table);
      tableIdMap.set(r.id ?? 0, newId);
      report.timeTables++;
    }

    const courses: CourseEntity[] = [];
    for (const r of courseRows) {
      const newTableId: number = tableIdMap.get(r.tableId ?? 0) ?? 0;
      if (newTableId === 0) continue;
      const course: CourseEntity = new CourseEntity({
        groupId: r.groupId ?? '',
        tableId: newTableId,
        courseName: r.courseName ?? '',
        teacher: r.teacher ?? '',
        room: r.room ?? '',
        note: r.note ?? '',
        alias: r.alias ?? '',
        day: r.day ?? 1,
        startNode: r.startNode ?? 1,
        step: r.step ?? 1,
        startWeek: r.startWeek ?? 1,
        endWeek: r.endWeek ?? 16,
        type: r.type ?? 0,
        color: r.color && r.color.length > 0 ? r.color : '#FF6750A4',
        colorMode: r.colorMode ?? 0,
        ownTime: r.ownTime ?? false,
        isIrregularNode: r.isIrregularNode ?? false,
        isIrregularTime: r.isIrregularTime ?? false,
        startTime: r.startTime ?? '',
        endTime: r.endTime ?? '',
        credit: r.credit ?? 0,
        level: r.level ?? 0,
        fixedDate: r.fixedDate ?? null
      });
      courses.push(course);
    }
    if (courses.length > 0) {
      await repo.insertCourses(courses);
      report.courses = courses.length;
    }

    report.preferences = writePreferences(context, prefValues);
    return report;
  }
}

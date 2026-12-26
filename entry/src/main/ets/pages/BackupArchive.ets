/**
 * BackupArchive — 完整备份包 (导出 / 导入), 与 Android 备份包互通。
 *
 * 包格式见 utils/MigrationPackage.ets (对齐 Android MigrationBackup / MigrationPackageCodec):
 *   .sleepybackup 为 ZIP: manifest.json + modules/database.json + modules/preferences.json
 *   + modules/widgets.json + modules/persisted_state.json
 *   - database    periodTables / timeTables / courses / importDrafts, 字段名与 Android Room 实体一致
 *   - preferences sleepy_prefs 与 custom_themes 两个文件, 值带 Android 类型信封
 *   - widgets 小组件绑定、开关、今日外观与大尺寸周视图节次列位置
 *   - WebDAV 口令存放在 sleepy_webdav, 不进包 (Android 端凭据同样不进包)
 *   - widget_instance_prefs 与 Android widget_bindings 在数字实例 ID 处互通, 表 ID 导入时重映射
 * 兼容读取: 旧版鸿蒙单文件 JSON 备份仍可恢复。
 *
 * 导入语义对齐 Android MigrationExecutor:
 *   OVERWRITE  草稿 / 课 / 课表 / 作息表全量替换; 偏好按包内文件整文件替换 (设备专用键保留)
 *   MERGE      保留本机数据并追加; 本机已有课表时, 追加的课表不改变默认与提醒选择
 *   包内缺失的偏好文件不动本机数据
 */
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { ImportDraftEntity } from '../model/ImportDraftData';
import { JwImportDraftCodec } from '../jw/JwImportDraft';
import {
  BackupPackageDecoded, BackupPackageEncoded, ERR_NEWER_VERSION, ERR_NOT_SLEEPY,
  PkgCourse, PkgDatabase, PkgImportDraft, PkgPeriodTable, PkgTimeTable, PrefFiles, PrefScalar,
  PREF_FILE_CUSTOM_THEMES, PREF_FILE_SLEEPY_PREFS, PREF_FILE_WIDGET_BINDINGS,
  PREF_FILE_WIDGET_COMPACT, PREF_FILE_WIDGET_INSTANCE, PREF_FILE_WIDGET_SCROLL,
  PREF_FILE_WIDGET_TODAY_APPEARANCE, PREF_FILE_WIDGET_TODAY_NAV, PREF_FILE_WIDGET_WIDE_GRID, decodeBackupPackage, decodeLegacyBackupJson,
  encodeBackupPackage, isExcludedPrefKey, isZipBytes
} from '../utils/MigrationPackage';
import { utf8Decode } from '../utils/MigrationZip';
import { PrefsMirror } from '../utils/PrefsMirror';
import { KEY_CURRENT_TABLE_ID, setHolidayTransfers } from '../utils/AppPrefs';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { UndoManager } from '../model/UndoManager';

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
  importDrafts: number = 0;
  preferences: number = 0;
  /** 覆盖恢复的包里没有课表, 本机课表原样保留 */
  tablesKept: boolean = false;
  /** 课表已写入, 之后的设置或提醒恢复出错 */
  settingsFailed: boolean = false;
  /** 包里本版本认不出的模块名, 已排序 */
  ignoredModules: string[] = [];
}

/** 每张课表的调休安排键前缀, 与 AppPrefs 的 transferKey 一致 */
const HOLIDAY_TRANSFER_PREFIX: string = 'holiday_transfer_';
const DEFAULT_TABLE_COLOR: string = '#FF6750A4';
const ANDROID_WIDGET_BINDING_PREFIX = 'app_widget_';
const HARMONY_WIDGET_BINDING_PREFIX = 'widget_table_binding_';
const ANDROID_SCROLL_PREFIX = 'scroll_';
const ANDROID_COMPACT_PREFIX = 'compact_today_first_';
const HARMONY_SCROLL_PREFIX = 'widget_scroll_enabled_';
const HARMONY_COMPACT_PREFIX = 'widget_compact_today_first_';
const ANDROID_WIDE_SIDE_PREFIX = 'side_';
const HARMONY_WIDE_SIDE_PREFIX = 'widget_wide_grid_label_side_';
const ANDROID_WIDGET_ID_MAX: number = 2147483647;
/* 仅 Android 端使用、鸿蒙不读取的每实例文件: 导入时映射进 widget_instance_prefs 后跳过, 避免写出无用文件。 */
const ANDROID_ONLY_WIDGET_FILES: string[] = [PREF_FILE_WIDGET_BINDINGS, PREF_FILE_WIDGET_SCROLL, PREF_FILE_WIDGET_COMPACT,
  PREF_FILE_WIDGET_WIDE_GRID];

/** Android widgetId → tableId; 鸿蒙用 formId 作键, 数字 formId 与 Android widgetId 对位迁移。 */
function mapAndroidWidgetBindings(values: Record<string, PrefScalar>,
  tableIdMap: Map<number, number>): Record<string, PrefScalar> {
  const mapped: Record<string, PrefScalar> = {};
  for (const key of Object.keys(values)) {
    if (!key.startsWith(ANDROID_WIDGET_BINDING_PREFIX)) continue;
    const rawId = key.substring(ANDROID_WIDGET_BINDING_PREFIX.length);
    if (!/^\d+$/.test(rawId)) continue;
    const oldTableId = Number(values[key]);
    const newTableId = tableIdMap.get(oldTableId);
    if (newTableId === undefined) continue;
    mapped[HARMONY_WIDGET_BINDING_PREFIX + rawId] = newTableId;
  }
  return mapped;
}

/** 鸿蒙导出的 formId 绑定在新库上重映射; 仅数字 formId 可写入 Android 端。 */
function mapHarmonyWidgetBindings(values: Record<string, PrefScalar>,
  tableIdMap: Map<number, number>): Record<string, PrefScalar> {
  const mapped: Record<string, PrefScalar> = {};
  for (const key of Object.keys(values)) {
    if (!key.startsWith(HARMONY_WIDGET_BINDING_PREFIX)) continue;
    const formId = key.substring(HARMONY_WIDGET_BINDING_PREFIX.length);
    const newTableId = tableIdMap.get(Number(values[key]));
    if (newTableId === undefined) continue;
    mapped[key] = newTableId;
  }
  return mapped;
}

/** Android 每 widgetId 的数字键: 仅 Int 范围内的正整数可写入或映射到 Android 端。 */
function isAndroidWidgetIdKey(rawId: string): boolean {
  if (!/^\d+$/.test(rawId)) return false;
  const id: number = Number(rawId);
  return id > 0 && id <= ANDROID_WIDGET_ID_MAX;
}

/** 节次列位置两端键名不同; 取值只认 LEFT / RIGHT, 免得把坏值写进本机。 */
function mapWideGridSides(values: Record<string, PrefScalar>, fromPrefix: string,
  toPrefix: string): Record<string, PrefScalar> {
  const mapped: Record<string, PrefScalar> = {};
  for (const key of Object.keys(values)) {
    if (!key.startsWith(fromPrefix)) continue;
    const rawId: string = key.substring(fromPrefix.length);
    const side: PrefScalar = values[key];
    if (!isAndroidWidgetIdKey(rawId) || (side !== 'LEFT' && side !== 'RIGHT')) continue;
    mapped[toPrefix + rawId] = side;
  }
  return mapped;
}

/** 鸿蒙每实例键 → Android 每 widgetId 键 (绑定 Long / 滚动与紧凑 Boolean / 节次列位置 String), 仅导出 Android 可识别的数字 ID。 */
function deriveAndroidWidgetFiles(widgetInstance: Record<string, PrefScalar>): PrefFiles {
  const bindings: Record<string, PrefScalar> = {};
  const scroll: Record<string, PrefScalar> = {};
  const compact: Record<string, PrefScalar> = {};
  for (const key of Object.keys(widgetInstance)) {
    const value: PrefScalar = widgetInstance[key];
    if (key.startsWith(HARMONY_WIDGET_BINDING_PREFIX)) {
      const rawId: string = key.substring(HARMONY_WIDGET_BINDING_PREFIX.length);
      if (isAndroidWidgetIdKey(rawId) && typeof value === 'number') {
        bindings[ANDROID_WIDGET_BINDING_PREFIX + rawId] = value;
      }
    } else if (key.startsWith(HARMONY_SCROLL_PREFIX)) {
      const rawId: string = key.substring(HARMONY_SCROLL_PREFIX.length);
      if (isAndroidWidgetIdKey(rawId) && typeof value === 'boolean') {
        scroll[ANDROID_SCROLL_PREFIX + rawId] = value;
      }
    } else if (key.startsWith(HARMONY_COMPACT_PREFIX)) {
      const rawId: string = key.substring(HARMONY_COMPACT_PREFIX.length);
      if (isAndroidWidgetIdKey(rawId) && typeof value === 'boolean') {
        compact[ANDROID_COMPACT_PREFIX + rawId] = value;
      }
    }
  }
  const files: PrefFiles = {};
  files[PREF_FILE_WIDGET_BINDINGS] = bindings;
  files[PREF_FILE_WIDGET_SCROLL] = scroll;
  files[PREF_FILE_WIDGET_COMPACT] = compact;
  files[PREF_FILE_WIDGET_WIDE_GRID] = mapWideGridSides(widgetInstance,
    HARMONY_WIDE_SIDE_PREFIX, ANDROID_WIDE_SIDE_PREFIX);
  return files;
}

/** Android 每 widgetId 布尔键 (scroll_* / compact_today_first_*) → 鸿蒙每实例键。 */
function mapAndroidInstanceFlags(values: Record<string, PrefScalar>, androidPrefix: string,
  harmonyPrefix: string): Record<string, PrefScalar> {
  const mapped: Record<string, PrefScalar> = {};
  for (const key of Object.keys(values)) {
    if (!key.startsWith(androidPrefix)) continue;
    const rawId: string = key.substring(androidPrefix.length);
    const flag: PrefScalar = values[key];
    if (!isAndroidWidgetIdKey(rawId) || typeof flag !== 'boolean') continue;
    mapped[harmonyPrefix + rawId] = flag;
  }
  return mapped;
}

/** ArkTS 禁用 Object.assign 与动态键字面量, 手写记录浅拷贝。 */
function mergePrefFiles(source: PrefFiles, targetName: string,
  target: Record<string, PrefScalar>): PrefFiles {
  const merged: PrefFiles = {};
  for (const fileName of Object.keys(source)) {
    const values: Record<string, PrefScalar> = {};
    for (const key of Object.keys(source[fileName])) {
      values[key] = source[fileName][key];
    }
    merged[fileName] = values;
  }
  const targetValues: Record<string, PrefScalar> = {};
  const original: Record<string, PrefScalar> | undefined = merged[targetName];
  if (original !== undefined) {
    for (const key of Object.keys(original)) {
      targetValues[key] = original[key];
    }
  }
  for (const key of Object.keys(target)) {
    targetValues[key] = target[key];
  }
  merged[targetName] = targetValues;
  return merged;
}

function periodToPkg(pt: PeriodTableEntity): PkgPeriodTable {
  return {
    id: pt.id,
    name: pt.name,
    nodesPerDay: pt.nodesPerDay,
    timeJson: pt.timeJson,
    smartConfigJson: pt.smartConfigJson,
    comboScheduleJson: pt.comboScheduleJson,
    createdAt: pt.createdAt,
    updatedAt: pt.updatedAt
  };
}

function tableToPkg(t: TimeTableEntity): PkgTimeTable {
  return {
    id: t.id,
    name: t.name,
    startDate: t.startDate,
    maxWeek: t.maxWeek,
    nodesPerDay: t.nodesPerDay,
    timeJson: t.timeJson,
    color: t.color,
    isDefault: t.isDefault,
    smartConfigJson: t.smartConfigJson,
    createdAt: t.createdAt,
    periodTableId: t.periodTableId,
    preBindSnapshotJson: t.preBindSnapshotJson,
    reminderEnabled: t.reminderEnabled,
    reminderOverride: t.reminderOverride,
    importSourceJson: t.importSourceJson,
    jwSchoolSourceJson: t.jwSchoolSourceJson,
    jwSchoolSourceVerified: t.jwSchoolSourceVerified
  };
}

function courseToPkg(c: CourseEntity): PkgCourse {
  return {
    id: c.id,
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
    ownTime: c.ownTime,
    isIrregularNode: c.isIrregularNode,
    isIrregularTime: c.isIrregularTime,
    startTime: c.startTime,
    endTime: c.endTime,
    credit: c.credit,
    level: c.level,
    fixedDate: c.fixedDate
  };
}

function draftToPkg(d: ImportDraftEntity): PkgImportDraft {
  return {
    id: d.id,
    sourceType: d.sourceType,
    sourceUrl: d.sourceUrl,
    payloadJson: d.payloadJson,
    createdAt: d.createdAt,
    updatedAt: d.updatedAt
  };
}

function toPrefScalar(value: preferences.ValueType): PrefScalar | null {
  if (typeof value === 'boolean') return value;
  if (typeof value === 'number') return value;
  if (typeof value === 'string') return value;
  if (Array.isArray(value)) {
    // 偏好 STRING_SET 的元素全为字符串; 显式类型避免 ArkTS 推断为 any
    const items: string[] = value as string[];
    for (let i: number = 0; i < items.length; i++) {
      if (typeof items[i] !== 'string') return null;
    }
    return items;
  }
  return null;
}

function readPrefFile(context: Context, fileName: string): Record<string, PrefScalar> {
  const out: Record<string, PrefScalar> = {};
  try {
    const prefs: preferences.Preferences = preferences.getPreferencesSync(context, { name: fileName });
    const all: Record<string, preferences.ValueType> = prefs.getAllSync() as Record<string, preferences.ValueType>;
    for (const key of Object.keys(all)) {
      const scalar: PrefScalar | null = toPrefScalar(all[key]);
      if (scalar !== null) out[key] = scalar;
    }
  } catch (e) {
    console.error('BackupArchive: readPrefFile failed', fileName, e);
  }
  // Previewer 原生缺键时补镜像 (真机原生值优先)
  const mirrored: Map<string, preferences.ValueType> = PrefsMirror.entries(fileName);
  mirrored.forEach((v: preferences.ValueType, key: string): void => {
    if (out[key] === undefined) {
      const scalar: PrefScalar | null = toPrefScalar(v);
      if (scalar !== null) out[key] = scalar;
    }
  });
  return out;
}

async function applyPrefFile(context: Context, fileName: string, values: Record<string, PrefScalar>,
  replaceAll: boolean): Promise<number> {
  const prefs: preferences.Preferences = preferences.getPreferencesSync(context, { name: fileName });
  if (replaceAll) {
    const current: Record<string, preferences.ValueType> = prefs.getAllSync() as Record<string, preferences.ValueType>;
    const keep: Record<string, preferences.ValueType> = {};
    for (const key of Object.keys(current)) {
      if (isExcludedPrefKey(key)) keep[key] = current[key];
    }
    PrefsMirror.clear(fileName);
    prefs.clearSync();
    for (const key of Object.keys(keep)) {
      PrefsMirror.set(fileName, key, keep[key]);
      prefs.putSync(key, keep[key]);
    }
  }
  let written: number = 0;
  for (const key of Object.keys(values)) {
    if (isExcludedPrefKey(key)) continue;
    PrefsMirror.set(fileName, key, values[key]);
    prefs.putSync(key, values[key]);
    written++;
  }
  await prefs.flush();
  return written;
}

/**
 * 主偏好里按课表编号存放的内容换成本机新编号。
 * 安卓覆盖恢复保留原编号, 鸿蒙恢复会重新编号, 原样写入会指向不存在的或别的课表。
 * 包里没有对应课表的条目不写; keepCurrent 为真时不改本机当前选中的课表。
 */
function remapTablePrefs(values: Record<string, PrefScalar>, tableIdMap: Map<number, number>,
  keepCurrent: boolean): Record<string, PrefScalar> {
  const out: Record<string, PrefScalar> = {};
  for (const key of Object.keys(values)) {
    if (key === KEY_CURRENT_TABLE_ID) {
      const selected: number | undefined = tableIdMap.get(Number(values[key]));
      if (!keepCurrent && selected !== undefined) out[key] = selected;
    } else if (key.startsWith(HOLIDAY_TRANSFER_PREFIX)) {
      const owner: number | undefined = tableIdMap.get(Number(key.substring(HOLIDAY_TRANSFER_PREFIX.length)));
      if (owner !== undefined) out[`${HOLIDAY_TRANSFER_PREFIX}${owner}`] = values[key];
    } else {
      out[key] = values[key];
    }
  }
  return out;
}

export class BackupArchive {
  /** 采集完整备份, 返回与 Android 同格式的 ZIP 包字节 */
  static async exportAll(context: Context): Promise<Uint8Array> {
    const db: SleepyDatabase = await SleepyDatabase.init(context);
    const repo: ScheduleRepository = new ScheduleRepository(db);
    const tables: TimeTableEntity[] = await repo.getAllTables();
    const courses: CourseEntity[] = [];
    for (const table of tables) {
      const list: CourseEntity[] = await repo.getCourses(table.id);
      for (const c of list) courses.push(c);
    }
    const periods: PeriodTableEntity[] = await repo.getAllPeriodTables();
    const drafts: ImportDraftEntity[] = await db.importDraftDao.getAll();

    const database: PkgDatabase = {
      periodTables: periods.map((pt: PeriodTableEntity): PkgPeriodTable => periodToPkg(pt)),
      timeTables: tables.map((t: TimeTableEntity): PkgTimeTable => tableToPkg(t)),
      courses: courses.map((c: CourseEntity): PkgCourse => courseToPkg(c)),
      importDrafts: drafts.map((d: ImportDraftEntity): PkgImportDraft => draftToPkg(d))
    };
    const prefFiles: PrefFiles = {};
    prefFiles[PREF_FILE_SLEEPY_PREFS] = readPrefFile(context, PREF_FILE_SLEEPY_PREFS);
    prefFiles[PREF_FILE_CUSTOM_THEMES] = readPrefFile(context, PREF_FILE_CUSTOM_THEMES);
    const widgetInstance: Record<string, PrefScalar> = readPrefFile(context, PREF_FILE_WIDGET_INSTANCE);
    prefFiles[PREF_FILE_WIDGET_INSTANCE] = widgetInstance;
    prefFiles[PREF_FILE_WIDGET_TODAY_NAV] = readPrefFile(context, PREF_FILE_WIDGET_TODAY_NAV);
    prefFiles[PREF_FILE_WIDGET_TODAY_APPEARANCE] = readPrefFile(context, PREF_FILE_WIDGET_TODAY_APPEARANCE);
    const androidWidgetFiles: PrefFiles = deriveAndroidWidgetFiles(widgetInstance);
    for (const fileName of Object.keys(androidWidgetFiles)) {
      prefFiles[fileName] = androidWidgetFiles[fileName];
    }
    const encoded: BackupPackageEncoded = encodeBackupPackage(database, prefFiles, Date.now());
    if (encoded.droppedPrefKeys > 0) {
      console.warn(`BackupArchive: ${encoded.droppedPrefKeys} preference values skipped (type differs from Android)`);
    }
    return encoded.bytes;
  }

  /** 解析备份字节 (ZIP 包或旧版 JSON); 失败时抛出可直接展示的错误文案 */
  static parse(bytes: Uint8Array, context: Context): BackupPackageDecoded {
    const zip: boolean = isZipBytes(bytes);
    try {
      return zip ? decodeBackupPackage(bytes) : decodeLegacyBackupJson(utf8Decode(bytes));
    } catch (e) {
      const code: string = e instanceof Error ? e.message : '';
      console.error('BackupArchive: parse failed', code);
      // 与安卓同一归类: 不是 ZIP 又读不出旧版 JSON 的按不是备份, ZIP 读到一半出错的按损坏
      let key: string = zip ? 'settings_migration_import_damaged' : 'settings_migration_import_not_backup';
      if (code === ERR_NOT_SLEEPY) key = 'settings_migration_import_not_backup';
      if (code === ERR_NEWER_VERSION) key = 'settings_migration_import_newer';
      throw new Error(context.resourceManager.getStringByNameSync(key));
    }
  }

  /** 从备份字节恢复, 返回统计 */
  static async importFrom(context: Context, bytes: Uint8Array, mode: BackupImportMode): Promise<BackupImportReport> {
    const decoded: BackupPackageDecoded = BackupArchive.parse(bytes, context);
    const overwrite: boolean = mode === BackupImportMode.OVERWRITE;
    const db: SleepyDatabase = await SleepyDatabase.init(context);
    const repo: ScheduleRepository = new ScheduleRepository(db);
    const report: BackupImportReport = new BackupImportReport();
    const tableIdMap: Map<number, number> = new Map<number, number>();
    // 包里没有课表时覆盖恢复不清任何本机数据, 按追加处理
    const replaceData: boolean = overwrite && (decoded.db.timeTables ?? []).length > 0;
    report.tablesKept = overwrite && !replaceData;
    report.ignoredModules = decoded.ignoredModules;
    // 整次恢复是一个撤回动作, 且要么全部写入要么保持原样
    let keepLocalSelection: boolean = false;
    const replacedTableIds: number[] = replaceData
      ? (await repo.getAllTables()).map((t: TimeTableEntity): number => t.id) : [];
    UndoManager.beginBatch();
    try {
      keepLocalSelection = await db.runInTransaction<boolean>(async (): Promise<boolean> => {
        return await BackupArchive.writeDatabase(context, db, repo, decoded, replaceData, tableIdMap, report);
      });
    } finally {
      UndoManager.endBatch();
    }
    // 数据库已提交, 之后的失败只能报设置恢复失败, 不能让界面说整次导入失败
    try {
      // 提交后才清旧课表的调休安排与闹钟; 放在事务里清, 恢复失败时就找不回来了
      await repo.purgeTableSideData(replacedTableIds);
      await BackupArchive.writePreferences(context, decoded, replaceData, keepLocalSelection,
        tableIdMap, report);
    } catch (e) {
      console.error('BackupArchive: restore settings failed', e);
      report.settingsFailed = true;
    }
    return report;
  }

  /** 写回包内偏好与小组件绑定 */
  private static async writePreferences(context: Context, decoded: BackupPackageDecoded,
    replaceAll: boolean, keepLocalSelection: boolean, tableIdMap: Map<number, number>,
    report: BackupImportReport): Promise<void> {
    const widgetInstance: Record<string, PrefScalar> = decoded.prefFiles[PREF_FILE_WIDGET_INSTANCE] ?? {};
    const androidBindings: Record<string, PrefScalar> = decoded.prefFiles[PREF_FILE_WIDGET_BINDINGS] ?? {};
    const harmonyMapped: Record<string, PrefScalar> = mapHarmonyWidgetBindings(
      widgetInstance, tableIdMap);
    const androidMapped: Record<string, PrefScalar> = mapAndroidWidgetBindings(
      androidBindings, tableIdMap);
    const mappedBindings: Record<string, PrefScalar> = {};
    for (const key of Object.keys(harmonyMapped)) {
      mappedBindings[key] = harmonyMapped[key];
    }
    for (const key of Object.keys(androidMapped)) {
      mappedBindings[key] = androidMapped[key];
    }
    const androidScroll: Record<string, PrefScalar> = decoded.prefFiles[PREF_FILE_WIDGET_SCROLL] ?? {};
    const androidCompact: Record<string, PrefScalar> = decoded.prefFiles[PREF_FILE_WIDGET_COMPACT] ?? {};
    const scrollMapped: Record<string, PrefScalar> = mapAndroidInstanceFlags(
      androidScroll, ANDROID_SCROLL_PREFIX, HARMONY_SCROLL_PREFIX);
    const compactMapped: Record<string, PrefScalar> = mapAndroidInstanceFlags(
      androidCompact, ANDROID_COMPACT_PREFIX, HARMONY_COMPACT_PREFIX);
    for (const key of Object.keys(scrollMapped)) {
      mappedBindings[key] = scrollMapped[key];
    }
    for (const key of Object.keys(compactMapped)) {
      mappedBindings[key] = compactMapped[key];
    }
    const sideMapped: Record<string, PrefScalar> = mapWideGridSides(
      decoded.prefFiles[PREF_FILE_WIDGET_WIDE_GRID] ?? {}, ANDROID_WIDE_SIDE_PREFIX, HARMONY_WIDE_SIDE_PREFIX);
    for (const key of Object.keys(sideMapped)) {
      mappedBindings[key] = sideMapped[key];
    }
    const nextWidgetInstance: Record<string, PrefScalar> = {};
    // 安卓包按文件分别恢复: 包里没带的显示设置保留本机的; 绑定指向已删的旧课表, 不留
    if (replaceAll && decoded.prefFiles[PREF_FILE_WIDGET_INSTANCE] === undefined
      && Object.keys(mappedBindings).length > 0) {
      const local: Record<string, PrefScalar> = readPrefFile(context, PREF_FILE_WIDGET_INSTANCE);
      for (const key of Object.keys(local)) {
        if ((key.startsWith(HARMONY_SCROLL_PREFIX) && decoded.prefFiles[PREF_FILE_WIDGET_SCROLL] === undefined)
          || (key.startsWith(HARMONY_COMPACT_PREFIX) && decoded.prefFiles[PREF_FILE_WIDGET_COMPACT] === undefined)
          || (key.startsWith(HARMONY_WIDE_SIDE_PREFIX) && decoded.prefFiles[PREF_FILE_WIDGET_WIDE_GRID] === undefined)) {
          nextWidgetInstance[key] = local[key];
        }
      }
    }
    for (const key of Object.keys(widgetInstance)) {
      nextWidgetInstance[key] = widgetInstance[key];
    }
    for (const key of Object.keys(mappedBindings)) {
      nextWidgetInstance[key] = mappedBindings[key];
    }
    // 包里没有任何小组件实例数据时不能凭空造出空文件, 否则覆盖恢复会清掉本机的绑定与节次列位置
    const hasWidgetInstance: boolean = decoded.prefFiles[PREF_FILE_WIDGET_INSTANCE] !== undefined
      || Object.keys(nextWidgetInstance).length > 0;
    const nextPrefFiles: PrefFiles = hasWidgetInstance
      ? mergePrefFiles(decoded.prefFiles, PREF_FILE_WIDGET_INSTANCE, nextWidgetInstance)
      : decoded.prefFiles;

    // 包内存在的偏好文件才处理; 覆盖模式整文件替换 (设备专用键保留), 合并模式只写同名键
    for (const fileName of Object.keys(nextPrefFiles)) {
      if (ANDROID_ONLY_WIDGET_FILES.indexOf(fileName) >= 0) continue;
      const values: Record<string, PrefScalar> = fileName === PREF_FILE_SLEEPY_PREFS
        ? remapTablePrefs(nextPrefFiles[fileName], tableIdMap, keepLocalSelection)
        : nextPrefFiles[fileName];
      report.preferences += await applyPrefFile(context, fileName, values, replaceAll);
      if (fileName === PREF_FILE_SLEEPY_PREFS) {
        // 建表通知可能已让进程内缓存记下空的调休安排, 经写入口再写一次并广播
        for (const key of Object.keys(values)) {
          if (!key.startsWith(HOLIDAY_TRANSFER_PREFIX)) continue;
          setHolidayTransfers(context, Number(key.substring(HOLIDAY_TRANSFER_PREFIX.length)),
            HolidayTransferOps.decodeTransfers(String(values[key])));
        }
      }
    }
  }

  /** 写入课表、课程、作息表与草稿, 返回是否保留本机的默认与提醒选择 */
  private static async writeDatabase(context: Context, db: SleepyDatabase, repo: ScheduleRepository,
    decoded: BackupPackageDecoded, overwrite: boolean, tableIdMap: Map<number, number>,
    report: BackupImportReport): Promise<boolean> {
    const periodRows: PkgPeriodTable[] = decoded.db.periodTables ?? [];
    const tableRows: PkgTimeTable[] = decoded.db.timeTables ?? [];
    const courseRows: PkgCourse[] = decoded.db.courses ?? [];
    const draftRows: PkgImportDraft[] = decoded.db.importDrafts ?? [];
    // 对位 Android applyOverwrite: 先清草稿, 再清课表与作息表 (保持外键顺序)
    if (overwrite) {
      await db.importDraftDao.deleteAll();
      const existingTables: TimeTableEntity[] = await repo.getAllTables();
      for (const t of existingTables) {
        await repo.deleteTable(t.id, false);
      }
      const existingPeriods: PeriodTableEntity[] = await repo.getAllPeriodTables();
      for (const pt of existingPeriods) {
        // 覆盖恢复是全量重建, 走绕过绑定守卫的通道
        await repo.deletePeriodTable(pt.id, true);
      }
    }
    // 对位 Android applyMerge: 合并时本机已有课表, 追加的课表不改变默认与提醒选择
    const keepLocalSelection: boolean = !overwrite && (await repo.getAllTables()).length > 0;

    // 作息表先落库, 课表才能按新 ID 绑定; key = 包内原始 id, value = 本机新 id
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
      periodIdMap.set(r.id ?? 0, newId);
      report.periodTables++;
    }

    // 对位 Android recoveredTimeTables: maxWeek 无效时由该课表最晚结束周回填
    const lastCourseWeeks: Map<number, number> = new Map<number, number>();
    for (const c of courseRows) {
      const tableKey: number = c.tableId ?? 0;
      lastCourseWeeks.set(tableKey, Math.max(lastCourseWeeks.get(tableKey) ?? 1, c.endWeek ?? 1));
    }

    for (const r of tableRows) {
      let maxWeek: number = r.maxWeek ?? 20;
      if (maxWeek <= 0) maxWeek = lastCourseWeeks.get(r.id ?? 0) ?? 1;
      const oldPeriodId: number | null = r.periodTableId ?? null;
      const newPeriodId: number | null = oldPeriodId !== null && oldPeriodId > 0
        ? (periodIdMap.get(oldPeriodId) ?? null)
        : null;
      const table: TimeTableEntity = new TimeTableEntity({
        name: r.name && r.name.length > 0 ? r.name : context.resourceManager.getStringByNameSync('pg_imported_table'),
        startDate: r.startDate ?? '',
        maxWeek: maxWeek,
        nodesPerDay: r.nodesPerDay ?? 12,
        timeJson: r.timeJson ?? '',
        color: r.color && r.color.length > 0 ? r.color : DEFAULT_TABLE_COLOR,
        isDefault: keepLocalSelection ? false : (r.isDefault ?? false),
        smartConfigJson: r.smartConfigJson ?? '',
        createdAt: r.createdAt ?? Date.now(),
        periodTableId: newPeriodId,
        preBindSnapshotJson: r.preBindSnapshotJson ?? '',
        reminderEnabled: keepLocalSelection ? false : (r.reminderEnabled ?? true),
        reminderOverride: keepLocalSelection ? null : (r.reminderOverride ?? null),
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
      const newTableId: number | undefined = tableIdMap.get(r.tableId ?? 0);
      if (newTableId === undefined) continue;
      courses.push(new CourseEntity({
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
        selectedWeeks: r.selectedWeeks ?? '',
        color: r.color && r.color.length > 0 ? r.color : DEFAULT_TABLE_COLOR,
        colorMode: r.colorMode ?? 0,
        ownTime: r.ownTime ?? false,
        isIrregularNode: r.isIrregularNode ?? false,
        isIrregularTime: r.isIrregularTime ?? false,
        startTime: r.startTime ?? '',
        endTime: r.endTime ?? '',
        credit: r.credit ?? 0,
        level: r.level ?? 0,
        fixedDate: r.fixedDate ?? null
      }));
    }

    if (courses.length > 0) {
      await repo.insertCourses(courses);
      report.courses = courses.length;
    }

    // 草稿主键是业务字符串 ID, 同 ID 视为同一草稿, 两种模式都是 upsert
    // 课表在两种模式下都换了新编号, 草稿里的目标课表要跟着换
    for (const d of draftRows) {
      const id: string = d.id ?? '';
      if (id.length === 0) continue;
      await db.importDraftDao.upsert(new ImportDraftEntity({
        id: id,
        sourceType: d.sourceType ?? '',
        sourceUrl: d.sourceUrl ?? '',
        payloadJson: JwImportDraftCodec.remapTargetTable(d.payloadJson ?? '', tableIdMap),
        createdAt: d.createdAt ?? Date.now(),
        updatedAt: d.updatedAt ?? Date.now()
      }));
      report.importDrafts++;
    }

    return keepLocalSelection;
  }
}

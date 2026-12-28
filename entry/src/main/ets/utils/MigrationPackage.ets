/**
 * MigrationPackage — .sleepybackup 包内容 (manifest + modules) 的编解码。纯逻辑, 不依赖鸿蒙 API。
 *
 * 对齐 Android 端 (sleepy-readme-refresh/app/src/main/java/com/lingion/sleepy/data/migration/):
 *   MigrationBackup.kt        manifest 字段 format / version / createdAt / modules, 模块名
 *   MigrationPackageCodec.kt  条目布局 manifest.json + modules/<name>.json; 读取时的拒绝规则
 *   MigrationDatabaseCodec.kt database 载荷: periodTables / timeTables / courses / importDrafts
 *   MigrationPrefsCodec.kt    preferences 载荷: {files:{<文件>:{entries:{<键>:{type,...}}}}}
 *   MigrationPrefsFileMap     preferences 覆盖的文件: sleepy_prefs 与 custom_themes
 *
 * 偏好值按 Android 的类型信封编码 (BOOL / INT / LONG / FLOAT / STRING / STRING_SET)。
 * 类型以 Android 源码中 getInt / getFloat / getString 等访问器的声明为准 (见 ANDROID_PREF_TYPE_LINES),
 * 避免 Android 端按错误类型读取时抛 ClassCastException。
 */
import { ZipEntry, utf8Decode, utf8Encode, zipRead, zipStore } from './MigrationZip';

export const MIGRATION_FORMAT: string = 'sleepy-migration';
export const MIGRATION_VERSION: number = 1;
export const MIGRATION_ENTRY_MANIFEST: string = 'manifest.json';
export const MIGRATION_MODULES_DIR: string = 'modules';
export const MODULE_DATABASE: string = 'database';
export const MODULE_PREFERENCES: string = 'preferences';
export const MODULE_WIDGETS: string = 'widgets';
export const MODULE_PERSISTED_STATE: string = 'persisted_state';
export const PREF_FILE_SLEEPY_PREFS: string = 'sleepy_prefs';
export const PREF_FILE_CUSTOM_THEMES: string = 'custom_themes';
export const PREF_FILE_WIDGET_INSTANCE: string = 'widget_instance_prefs';
export const PREF_FILE_WIDGET_BINDINGS: string = 'widget_bindings';
export const PREF_FILE_WIDGET_SCROLL: string = 'widget_scroll_prefs';
export const PREF_FILE_WIDGET_COMPACT: string = 'widget_compact_window_prefs';
export const PREF_FILE_WIDGET_TODAY_NAV: string = 'widget_today_nav';
export const PREF_FILE_WIDGET_TODAY_APPEARANCE: string = 'widget_today_appearance';
export const PREF_FILE_WIDGET_WIDE_GRID: string = 'widget_wide_grid';

export const ERR_NOT_SLEEPY: string = 'MIGRATION_NOT_SLEEPY';
export const ERR_NEWER_VERSION: string = 'MIGRATION_NEWER_VERSION';

const ANDROID_MODULE_NAMES: string[] = ['database', 'preferences', 'widgets', 'persisted_state', 'credentials'];
const APPLIED_PREF_FILES: string[] = [
  PREF_FILE_SLEEPY_PREFS,
  PREF_FILE_CUSTOM_THEMES,
  PREF_FILE_WIDGET_INSTANCE,
  PREF_FILE_WIDGET_BINDINGS,
  PREF_FILE_WIDGET_SCROLL,
  PREF_FILE_WIDGET_COMPACT,
  PREF_FILE_WIDGET_TODAY_NAV,
  PREF_FILE_WIDGET_TODAY_APPEARANCE,
  PREF_FILE_WIDGET_WIDE_GRID
];
/** Android 模块归属 (对位 MigrationPrefsFileMap): preferences = sleepy_prefs + custom_themes; widgets = 小组件文件。 */
const PREFERENCE_MODULE_FILES: string[] = [PREF_FILE_SLEEPY_PREFS, PREF_FILE_CUSTOM_THEMES];
const WIDGET_MODULE_FILES: string[] = [
  PREF_FILE_WIDGET_BINDINGS,
  PREF_FILE_WIDGET_SCROLL,
  PREF_FILE_WIDGET_COMPACT,
  PREF_FILE_WIDGET_TODAY_NAV,
  PREF_FILE_WIDGET_TODAY_APPEARANCE,
  PREF_FILE_WIDGET_WIDE_GRID,
  PREF_FILE_WIDGET_INSTANCE
];
/* Android 端只读取 Long 类型的每实例键 (widget_bindings 的 app_widget_*, 今日导航的 today_nav_*), 写入必须为 LONG 信封。 */
const ANDROID_LONG_KEY_PREFIXES: string[] = ['app_widget_', 'today_nav_sel_', 'today_nav_anchor_'];
const LEGACY_FORMAT: string = 'sleepy-backup';
const LEGACY_VERSION: number = 1;
const INT32_MIN: number = -2147483648;
const INT32_MAX: number = 2147483647;

/** 偏好值的运行时类型 (与鸿蒙 preferences.ValueType 的常用子集一致)。 */
export type PrefScalar = boolean | number | string | string[];
/** 文件名 → 键 → 值。 */
export type PrefFiles = Record<string, Record<string, PrefScalar>>;

export interface PkgManifest {
  format?: string;
  version?: number;
  createdAt?: number;
  modules?: string[];
}

export interface PkgPeriodTable {
  id?: number;
  name?: string;
  nodesPerDay?: number;
  timeJson?: string;
  smartConfigJson?: string;
  comboScheduleJson?: string;
  createdAt?: number;
  updatedAt?: number;
}

export interface PkgTimeTable {
  id?: number;
  name?: string;
  startDate?: string;
  maxWeek?: number;
  nodesPerDay?: number;
  timeJson?: string;
  color?: string;
  isDefault?: boolean;
  smartConfigJson?: string;
  createdAt?: number;
  periodTableId?: number | null;
  preBindSnapshotJson?: string;
  reminderEnabled?: boolean;
  reminderOverride?: boolean | null;
  importSourceJson?: string;
  jwSchoolSourceJson?: string;
  jwSchoolSourceVerified?: boolean;
}

export interface PkgCourse {
  id?: number;
  groupId?: string;
  tableId?: number;
  courseName?: string;
  teacher?: string;
  room?: string;
  note?: string;
  alias?: string;
  day?: number;
  startNode?: number;
  step?: number;
  startWeek?: number;
  endWeek?: number;
  type?: number;
  color?: string;
  colorMode?: number;
  ownTime?: boolean;
  isIrregularNode?: boolean;
  isIrregularTime?: boolean;
  startTime?: string;
  endTime?: string;
  credit?: number;
  level?: number;
  fixedDate?: string | null;
  selectedWeeks?: string;
}

export interface PkgImportDraft {
  id?: string;
  sourceType?: string;
  sourceUrl?: string;
  payloadJson?: string;
  createdAt?: number;
  updatedAt?: number;
}

export interface PkgDatabase {
  periodTables?: PkgPeriodTable[];
  timeTables?: PkgTimeTable[];
  courses?: PkgCourse[];
  importDrafts?: PkgImportDraft[];
}

export interface PkgPrefValue {
  type?: string;
  bool?: boolean;
  number?: number;
  float?: number;
  string?: string;
  stringSet?: string[];
}

export interface PkgPrefFile {
  entries?: Record<string, PkgPrefValue>;
}

export interface PkgPrefs {
  files?: Record<string, PkgPrefFile>;
}

export interface BackupPackageEncoded {
  bytes: Uint8Array;
  droppedPrefKeys: number;
}

export interface BackupPackageDecoded {
  createdAt: number;
  db: PkgDatabase;
  prefFiles: PrefFiles;
  droppedPrefKeys: number;
  ignoredModules: string[];
}

interface PrefsModuleDecoded {
  files: PrefFiles;
  dropped: number;
}

/* Android 端 getInt / getLong / getFloat / getBoolean / getString / getStringSet 的声明类型, 由源码静态扫描生成。 */
const ANDROID_PREF_TYPE_LINES: string[] = [
  'before_class_armed_codes=StringSet;before_class_enabled=Boolean;before_class_fluid=Boolean;',
  'before_class_fluid_fields=String;before_class_fluid_primary=String;before_class_minutes=Int;',
  'before_class_mode=String;calendar_import_apply_transfers=Boolean;calendar_import_first_alarm=Boolean;',
  'calendar_import_first_alarm_minutes=Int;calendar_import_range=String;calendar_import_reminder_minutes=Int;',
  'calendar_import_target_id=Long;class_dnd_enabled=Boolean;compact_window_today_first=Boolean;',
  'conflict_default_top=String;conflict_fold_size=Float;conflict_rail_inset=Float;conflict_stack_inset=Float;',
  'conflict_style=String;conflict_top_inset=Float;course_color_mode=Int;course_color_seed_hue=Float;',
  'course_colorless=Boolean;current_selected_table_id=Long;daily_reminder=Boolean;daily_reminder_time=String;',
  'directory=String;display_mode=String;entered_by_app=Boolean;grid_adaptive_height=Boolean;',
  'grid_auto_hide_empty_evening=Boolean;grid_corner_ratio=Float;grid_evening_start=String;',
  'grid_long_break_spacing=Boolean;grid_name_max_lines=Int;grid_name_pos_x=Float;grid_name_pos_y=Float;',
  'grid_name_text_scale=Float;grid_pinch_zoom=Boolean;grid_row_scale=Float;grid_scale=Float;',
  'grid_show_separators=Boolean;grid_sub_info=String;grid_sub_max_lines=Int;grid_sub_pos_x=Float;',
  'grid_sub_pos_y=Float;grid_sub_text_scale=Float;grid_use_alias=Boolean;high_refresh_rate=Boolean;',
  'holiday_grey_holiday=Boolean;holiday_grey_weekend=Boolean;holiday_ignore_workday=Boolean;',
  'holiday_overrides=String;holiday_reminder_makeup_workday=Boolean;holiday_reminder_ordinary_weekend=Boolean;',
  'holiday_reminder_public_holiday=Boolean;holiday_reminder_rules_enabled=Boolean;',
  'holiday_reminder_transfer_holiday=Boolean;holiday_style=String;language=String;nav_dock=Boolean;',
  'nearest_busy_day=Boolean;nearest_busy_day_schedule=Boolean;nearest_busy_day_today=Boolean;',
  'nearest_busy_day_trigger=String;nearest_busy_day_widget_today=Boolean;nearest_busy_day_widget_twoday=Boolean;',
  'nearest_busy_day_widget_weekgrid=Boolean;nearest_busy_day_widget_weeklist=Boolean;password_cipher_text=String;',
  'password_iv=String;period_header_font_scale=Float;period_header_hanging=Float;period_header_hide_time=Boolean;',
  'period_header_layout=String;period_header_show_x=Boolean;period_header_style=String;',
  'period_header_time_alignment=String;period_header_width_scale=Float;',
  'recent_jw_schools=String;reminder_master=Boolean;saved_filter=Int;server_url=String;show_date=Boolean;',
  'show_view_switcher=Boolean;start_view=String;theme_key=String;theme_mode=String;today_reminder=Boolean;',
  'tomorrow_reminder=Boolean;tomorrow_reminder_time=String;ui_style=String;undo_depth=Int;',
  'update_check_enabled=Boolean;update_notice_dismissed_version=String;username=String;',
  'vert_punct_replace=Boolean;visible_days=String;week_hide_empty_days=Boolean;week_scale=Float;',
  'week_two_column=Boolean;week_two_column_mode=String;week_use_alias=Boolean;widget_colorless=Boolean;',
  'widget_scroll_enabled=Boolean;widget_separator=Boolean;widget_use_alias=Boolean;'
];

function buildAndroidPrefTypes(lines: string[]): Map<string, string> {
  const types: Map<string, string> = new Map<string, string>();
  const parts: string[] = lines.join('').split(';');
  for (const part of parts) {
    const eq: number = part.indexOf('=');
    if (eq > 0) types.set(part.substring(0, eq), part.substring(eq + 1));
  }
  return types;
}

const ANDROID_PREF_TYPES: Map<string, string> = buildAndroidPrefTypes(ANDROID_PREF_TYPE_LINES);

export function androidPrefType(key: string): string {
  const declared: string | undefined = ANDROID_PREF_TYPES.get(key);
  if (declared !== undefined) return declared;
  for (const prefix of ANDROID_LONG_KEY_PREFIXES) {
    if (key.startsWith(prefix)) return 'Long';
  }
  return '';
}

/** 不进包也不由恢复改写的键: 口令与密文、本机对隐私政策的同意版本、设备本地的提醒 ID 账本 (Android 端凭据不进包, 账本不属于备份内容)。 */
export function isExcludedPrefKey(key: string): boolean {
  return key.indexOf('password') >= 0 || key.indexOf('webdav') >= 0 || key.endsWith('_iv') ||
    key.endsWith('cipher_text') || key.endsWith('_reminder_ids') || key === 'privacy_consent_version';
}

function isInt32(value: number): boolean {
  return Math.floor(value) === value && value >= INT32_MIN && value <= INT32_MAX;
}

function encodeNumber(value: number, declared: string): PkgPrefValue | null {
  if (!isFinite(value)) return null;
  if (declared === 'Float') return { type: 'FLOAT', float: value };
  if (declared === 'String') return { type: 'STRING', string: String(value) };
  if (declared === 'Boolean' || declared === 'StringSet') return null;
  if (declared === 'Int') {
    return isInt32(value) ? { type: 'INT', number: value } : null;
  }
  if (declared === 'Long') {
    return Math.floor(value) === value ? { type: 'LONG', number: value } : null;
  }
  if (Math.floor(value) !== value) return { type: 'FLOAT', float: value };
  return isInt32(value) ? { type: 'INT', number: value } : { type: 'LONG', number: value };
}

/**
 * 把一个本机偏好值编码为 Android 类型信封。
 * 声明类型与值的运行时类型不一致时返回 null (计入 droppedPrefKeys), 不写出会让 Android 端类型转换失败的值。
 */
export function encodePrefValue(key: string, value: PrefScalar): PkgPrefValue | null {
  const declared: string = androidPrefType(key);
  if (typeof value === 'boolean') {
    return declared === '' || declared === 'Boolean' ? { type: 'BOOL', bool: value } : null;
  }
  if (typeof value === 'number') {
    return encodeNumber(value, declared);
  }
  if (typeof value === 'string') {
    return declared === '' || declared === 'String' ? { type: 'STRING', string: value } : null;
  }
  const items: string[] = value;
  for (const item of items) {
    if (typeof item !== 'string') return null;
  }
  return declared === '' || declared === 'StringSet' ? { type: 'STRING_SET', stringSet: items.slice() } : null;
}

/** 把 Android 类型信封还原为本机偏好值; 未知类型返回 null。 */
export function decodePrefValue(value: PkgPrefValue): PrefScalar | null {
  const type: string = value.type ?? '';
  if (type === 'BOOL') return value.bool ?? false;
  if (type === 'INT' || type === 'LONG') return value.number ?? 0;
  if (type === 'FLOAT') return value.float ?? 0;
  if (type === 'STRING') return value.string ?? '';
  if (type === 'STRING_SET') return value.stringSet ?? [];
  return null;
}

function modulePath(name: string): string {
  return MIGRATION_MODULES_DIR + '/' + name + '.json';
}

interface PrefModuleEncoded {
  prefs: PkgPrefs;
  dropped: number;
}

/** 按模块归属编码偏好文件; 空文件不进包 (对位 Android collectPrefs)。 */
function encodePrefModule(prefFiles: PrefFiles, fileNames: string[]): PrefModuleEncoded {
  let dropped: number = 0;
  const encodedFiles: Record<string, PkgPrefFile> = {};
  for (const fileName of fileNames) {
    const source: Record<string, PrefScalar> | undefined = prefFiles[fileName];
    if (source === undefined) continue;
    const entries: Record<string, PkgPrefValue> = {};
    let count: number = 0;
    for (const key of Object.keys(source)) {
      if (isExcludedPrefKey(key)) continue;
      const encoded: PkgPrefValue | null = encodePrefValue(key, source[key]);
      if (encoded === null) {
        dropped++;
        continue;
      }
      entries[key] = encoded;
      count++;
    }
    if (count > 0) encodedFiles[fileName] = { entries: entries };
  }
  return { prefs: { files: encodedFiles }, dropped: dropped };
}

/** 编码完整备份包 (manifest + database + preferences + widgets + persisted_state), 条目顺序与 Android 一致。 */
export function encodeBackupPackage(db: PkgDatabase, prefFiles: PrefFiles, createdAt: number): BackupPackageEncoded {
  const preferences: PrefModuleEncoded = encodePrefModule(prefFiles, PREFERENCE_MODULE_FILES);
  const widgets: PrefModuleEncoded = encodePrefModule(prefFiles, WIDGET_MODULE_FILES);
  const manifest: PkgManifest = {
    format: MIGRATION_FORMAT,
    version: MIGRATION_VERSION,
    createdAt: createdAt,
    modules: [MODULE_DATABASE, MODULE_PERSISTED_STATE, MODULE_PREFERENCES, MODULE_WIDGETS]
  };
  const persistedState: PkgPrefs = { files: {} };
  const entries: ZipEntry[] = [
    new ZipEntry(MIGRATION_ENTRY_MANIFEST, utf8Encode(JSON.stringify(manifest))),
    new ZipEntry(modulePath(MODULE_DATABASE), utf8Encode(JSON.stringify(db))),
    new ZipEntry(modulePath(MODULE_PERSISTED_STATE), utf8Encode(JSON.stringify(persistedState))),
    new ZipEntry(modulePath(MODULE_PREFERENCES), utf8Encode(JSON.stringify(preferences.prefs))),
    new ZipEntry(modulePath(MODULE_WIDGETS), utf8Encode(JSON.stringify(widgets.prefs)))
  ];
  return { bytes: zipStore(entries, createdAt), droppedPrefKeys: preferences.dropped + widgets.dropped };
}

function normalizeDatabase(raw: PkgDatabase): PkgDatabase {
  return {
    periodTables: raw.periodTables ?? [],
    timeTables: raw.timeTables ?? [],
    courses: raw.courses ?? [],
    importDrafts: raw.importDrafts ?? []
  };
}

function decodePrefsModule(text: string): PrefsModuleDecoded {
  const raw: PkgPrefs = JSON.parse(text) as PkgPrefs;
  const files: PrefFiles = {};
  let dropped: number = 0;
  const rawFiles: Record<string, PkgPrefFile> = raw.files ?? {};
  for (const fileName of Object.keys(rawFiles)) {
    if (APPLIED_PREF_FILES.indexOf(fileName) < 0) continue;
    const rawEntries: Record<string, PkgPrefValue> = rawFiles[fileName].entries ?? {};
    const values: Record<string, PrefScalar> = {};
    for (const key of Object.keys(rawEntries)) {
      if (isExcludedPrefKey(key)) continue;
      const scalar: PrefScalar | null = decodePrefValue(rawEntries[key]);
      if (scalar === null) {
        dropped++;
        continue;
      }
      values[key] = scalar;
    }
    files[fileName] = values;
  }
  return { files: files, dropped: dropped };
}

/**
 * 读取 Android / 鸿蒙导出的 ZIP 备份包。与 Android MigrationPackageCodec.read 一致:
 * 先完整校验, 任何坏包都在触碰本机数据前失败。
 */
export function decodeBackupPackage(bytes: Uint8Array): BackupPackageDecoded {
  const entries: ZipEntry[] = zipRead(bytes);
  let manifestData: Uint8Array | null = null;
  for (const entry of entries) {
    if (entry.name === MIGRATION_ENTRY_MANIFEST) manifestData = entry.data;
  }
  if (manifestData === null) throw new Error(ERR_NOT_SLEEPY);
  const manifest: PkgManifest = JSON.parse(utf8Decode(manifestData)) as PkgManifest;
  if (manifest.format !== MIGRATION_FORMAT) throw new Error(ERR_NOT_SLEEPY);
  if ((manifest.version ?? 0) > MIGRATION_VERSION) throw new Error(ERR_NEWER_VERSION);

  let db: PkgDatabase = { periodTables: [], timeTables: [], courses: [], importDrafts: [] };
  const prefFiles: PrefFiles = {};
  let dropped: number = 0;
  const ignored: string[] = [];
  const prefix: string = MIGRATION_MODULES_DIR + '/';
  for (const entry of entries) {
    if (!entry.name.startsWith(prefix) || !entry.name.endsWith('.json')) continue;
    const base: string = entry.name.substring(prefix.length, entry.name.length - '.json'.length);
    if (ANDROID_MODULE_NAMES.indexOf(base) < 0) {
      ignored.push(base);
      continue;
    }
    const text: string = utf8Decode(entry.data);
    if (base === MODULE_DATABASE) {
      db = normalizeDatabase(JSON.parse(text) as PkgDatabase);
    } else if (base === MODULE_PREFERENCES || base === MODULE_WIDGETS) {
      const decoded: PrefsModuleDecoded = decodePrefsModule(text);
      for (const fileName of Object.keys(decoded.files)) {
        prefFiles[fileName] = decoded.files[fileName];
      }
      dropped += decoded.dropped;
    }
  }
  ignored.sort();
  return {
    createdAt: manifest.createdAt ?? 0,
    db: db,
    prefFiles: prefFiles,
    droppedPrefKeys: dropped,
    ignoredModules: ignored
  };
}

interface LegacyPeriodRow {
  sourceId?: number;
  id?: number;
  name?: string;
  nodesPerDay?: number;
  timeJson?: string;
  smartConfigJson?: string;
  comboScheduleJson?: string;
  createdAt?: number;
  updatedAt?: number;
}

interface LegacyBackupJson {
  format?: string;
  version?: number;
  createdAt?: number;
  tables?: PkgTimeTable[];
  courses?: PkgCourse[];
  periodTables?: LegacyPeriodRow[];
  preferences?: Record<string, PrefScalar>;
}

/**
 * 读取旧版鸿蒙单文件 JSON 备份 (format = sleepy-backup)。
 * 仅用于恢复历史备份; 新导出一律为 ZIP 包。
 */
export function decodeLegacyBackupJson(text: string): BackupPackageDecoded {
  const raw: LegacyBackupJson = JSON.parse(text) as LegacyBackupJson;
  if (raw.format !== LEGACY_FORMAT) throw new Error(ERR_NOT_SLEEPY);
  if ((raw.version ?? 0) > LEGACY_VERSION) throw new Error(ERR_NEWER_VERSION);
  const periods: PkgPeriodTable[] = [];
  for (const row of raw.periodTables ?? []) {
    periods.push({
      id: row.sourceId ?? row.id ?? 0,
      name: row.name ?? '',
      nodesPerDay: row.nodesPerDay ?? 12,
      timeJson: row.timeJson ?? '',
      smartConfigJson: row.smartConfigJson ?? '',
      comboScheduleJson: row.comboScheduleJson ?? '',
      createdAt: row.createdAt ?? Date.now(),
      updatedAt: row.updatedAt ?? Date.now()
    });
  }
  const legacyPrefs: Record<string, PrefScalar> = raw.preferences ?? {};
  const values: Record<string, PrefScalar> = {};
  let dropped: number = 0;
  for (const key of Object.keys(legacyPrefs)) {
    if (isExcludedPrefKey(key)) continue;
    const value: PrefScalar = legacyPrefs[key];
    if (typeof value === 'boolean' || typeof value === 'number' || typeof value === 'string' || Array.isArray(value)) {
      values[key] = value;
    } else {
      dropped++;
    }
  }
  const prefFiles: PrefFiles = {};
  prefFiles[PREF_FILE_SLEEPY_PREFS] = values;
  return {
    createdAt: raw.createdAt ?? 0,
    db: { periodTables: periods, timeTables: raw.tables ?? [], courses: raw.courses ?? [], importDrafts: [] },
    prefFiles: prefFiles,
    droppedPrefKeys: dropped,
    ignoredModules: []
  };
}

const ANDROID_WIDGET_BINDING_PREFIX = 'app_widget_';
const HARMONY_WIDGET_BINDING_PREFIX = 'widget_table_binding_';

export function isZipBytes(bytes: Uint8Array): boolean {
  return bytes.length >= 4 && bytes[0] === 0x50 && bytes[1] === 0x4B;
}

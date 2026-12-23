/**
 * App-level lightweight preferences — avoiding DataStore dependency.
 * Uses @ohos.data.preferences (verified against SDK .d.ts).
 * Rewritten from Kotlin AppPrefs.kt for ArkTS.
 */

import { preferences } from '@kit.ArkData';
import { common, ConfigurationConstant, Context } from '@kit.AbilityKit';
import { KEY_DEFAULT } from '../theme/ThemePresets';
import { HolidayTransferEntry } from './WeekDisplayResolver';
import { HolidayTransferOps } from './HolidayTransferOps';
import { persistPrefs, PrefsMirror } from './PrefsMirror';

const FILE = 'sleepy_prefs';

/** 卡片只读、由应用进程写入的偏好文件: 主偏好、自定义主题、小组件外观 */
const RELOADABLE_FILES: string[] = [FILE, 'custom_themes', 'widget_today_appearance'];

/** 偏好之上还有内存缓存的模块在此登记清理函数, reloadFromDisk 时一并执行 */
const diskReloadHooks: Array<() => void> = [];
export function registerDiskReloadHook(hook: () => void): void {
  diskReloadHooks.push(hook);
}

// ─── Key constants ────────────────────────────────────────

export const KEY_DARK = 'dark_mode';
export const KEY_REMINDER = 'reminder_master';       // master toggle (default false)
export const KEY_DAILY_ENABLED = 'daily_reminder';   // daily sub-toggle (default true)
export const KEY_DAILY_TIME = 'daily_reminder_time'; // "HH:mm" default "07:00"
export const KEY_BEFORE_CLASS_ENABLED = 'before_class_enabled';       // bool default false
export const KEY_BEFORE_CLASS_MINUTES = 'before_class_minutes';       // int default 10
export const KEY_THEME = 'theme_key';
export const KEY_LANG = 'language';
export const KEY_BEFORE_CLASS_BANNER = 'before_class_banner';         // bool default true
export const KEY_BEFORE_CLASS_FLUID = 'before_class_fluid';           // bool default false
export const KEY_BEFORE_CLASS_FLUID_PRIMARY = 'before_class_fluid_primary'; // name/time/room
export const KEY_BEFORE_CLASS_FLUID_FIELDS = 'before_class_fluid_fields'; // "name,time,room,teacher"
export const KEY_DISPLAY_MODE = 'display_mode'; // "node" or "time"
export const KEY_SHOW_DATE = 'show_date';       // boolean
export const KEY_VISIBLE_DAYS = 'visible_days'; // "1,2,3,4,5,6,7"
export const KEY_VERT_PUNCT = 'vert_punct_replace'; // bool: 全角→半角标点压缩
export const KEY_WIDGET_COLORLESS = 'widget_colorless'; // bool: 小组件不染色
export const KEY_WIDGET_SEPARATOR = 'widget_separator'; // bool: 小组件显示分隔线 — 默认 true (对齐 Android AppPrefs.isWidgetSeparator)
export const KEY_WEEK_USE_ALIAS = 'week_use_alias';   // bool: 周视图显示别名
export const KEY_GRID_USE_ALIAS = 'grid_use_alias';   // bool: 网格视图显示别名
export const KEY_WIDGET_USE_ALIAS = 'widget_use_alias'; // bool: 全部小组件显示别名

// ─── Android parity keys ───────────────────────────────────
// 键名与 Android AppPrefs.kt 完全一致，便于两端偏好数据互通。
export const KEY_TOMORROW_REMINDER_ENABLED = 'tomorrow_reminder';
export const KEY_TOMORROW_REMINDER_TIME = 'tomorrow_reminder_time';
export const KEY_TODAY_REMINDER_ENABLED = 'today_reminder';
export const DEFAULT_TODAY_REMINDER_ENABLED = true;
export const DEFAULT_TOMORROW_REMINDER_ENABLED = false;
export const DEFAULT_TOMORROW_REMINDER_TIME = '22:00';
export const KEY_CLASS_DND_ENABLED = 'class_dnd_enabled';
export const KEY_CALENDAR_TARGET_ID = 'calendar_import_target_id';
export const KEY_CALENDAR_IMPORT_RANGE = 'calendar_import_range';
export const KEY_CALENDAR_APPLY_TRANSFERS = 'calendar_import_apply_transfers';
export const KEY_CALENDAR_REMINDER_MINUTES = 'calendar_import_reminder_minutes';
export const KEY_CALENDAR_FIRST_ALARM = 'calendar_import_first_alarm';
export const KEY_CALENDAR_FIRST_ALARM_MINUTES = 'calendar_import_first_alarm_minutes';
export const KEY_BEFORE_CLASS_MODE = 'before_class_mode';
export const BEFORE_CLASS_MODE_BANNER = 'banner';
export const BEFORE_CLASS_MODE_FLUID = 'fluid';
export const KEY_START_VIEW = 'start_view';
export const KEY_SHOW_VIEW_SWITCHER = 'show_view_switcher';
export const KEY_COMPACT_WINDOW_TODAY_FIRST = 'compact_window_today_first';
export const KEY_COURSE_COLORLESS = 'course_colorless';
export const KEY_UNDO_DEPTH = 'undo_depth';
export const KEY_COURSE_COLOR_MODE = 'course_color_mode';
export const KEY_COURSE_COLOR_SEED_HUE = 'course_color_seed_hue';
export const COURSE_COLOR_MODE_CLASSIC = 0;
export const COURSE_COLOR_MODE_FOLLOW_THEME = 1;
export const COURSE_COLOR_MODE_CUSTOM = 2;
export const COURSE_COLOR_SEED_UNSET = -1;
export const KEY_GRID_SUB_INFO = 'grid_sub_info';
export const KEY_CONFLICT_STYLE = 'conflict_style';
export const KEY_CONFLICT_TOP_INSET = 'conflict_top_inset';
export const CONFLICT_TOP_INSET_DEFAULT = 7;
export const KEY_CONFLICT_STACK_INSET = 'conflict_stack_inset';
export const KEY_CONFLICT_RAIL_INSET = 'conflict_rail_inset';
export const KEY_CONFLICT_FOLD_SIZE = 'conflict_fold_size';
export const CONFLICT_FOLD_SIZE_DEFAULT = 16;
export const KEY_CONFLICT_DEFAULT_TOP = 'conflict_default_top';
/** AppStorage 广播键 — 详情弹层改默认置顶后, 网格同帧换层 (Android conflictDefaultTopFlow 同义) */
export const STORAGE_KEY_CONFLICT_TOP_VERSION = 'sleepy_conflict_top_version';
/** AppStorage 广播键 — 最近一次显式改置顶的簇键 (Android rotationSteps - clusterKey 的让位通道) */
export const STORAGE_KEY_CONFLICT_TOP_LAST = 'sleepy_conflict_top_last';
export const KEY_GRID_SCALE = 'grid_scale';
export const KEY_GRID_AUTO_HIDE_EMPTY_EVENING = 'grid_auto_hide_empty_evening';
export const KEY_GRID_ADAPTIVE_HEIGHT = 'grid_adaptive_height';
export const KEY_GRID_EVENING_START = 'grid_evening_start';
export const KEY_GRID_ROW_SCALE = 'grid_row_scale';
export const KEY_GRID_PINCH_ZOOM = 'grid_pinch_zoom';
export const KEY_GRID_SHOW_SEPARATORS = 'grid_show_separators';
export const KEY_GRID_LONG_BREAK_SPACING = 'grid_long_break_spacing';
export const KEY_NEAREST_BUSY_DAY = 'nearest_busy_day';
export const KEY_NEAREST_BUSY_DAY_TRIGGER = 'nearest_busy_day_trigger';
export const NEAREST_BUSY_DAY_TRIGGER_AFTER_CLASSES = 'after_classes';
export const NEAREST_BUSY_DAY_TRIGGER_EMPTY_DAY = 'empty_day';
export const KEY_NEAREST_BUSY_DAY_SCHEDULE = 'nearest_busy_day_schedule';
export const KEY_NEAREST_BUSY_DAY_TODAY = 'nearest_busy_day_today';
export const KEY_NEAREST_BUSY_DAY_WIDGET_TODAY = 'nearest_busy_day_widget_today';
export const KEY_NEAREST_BUSY_DAY_WIDGET_TWODAY = 'nearest_busy_day_widget_twoday';
export const KEY_NEAREST_BUSY_DAY_WIDGET_WEEKGRID = 'nearest_busy_day_widget_weekgrid';
export const KEY_NEAREST_BUSY_DAY_WIDGET_WEEKLIST = 'nearest_busy_day_widget_weeklist';
export const KEY_WEEK_SCALE = 'week_scale';
export const KEY_GRID_CORNER_RATIO = 'grid_corner_ratio';
export const KEY_WEEK_TWO_COLUMN = 'week_two_column';
export const KEY_WEEK_TWO_COLUMN_MODE = 'week_two_column_mode';
export const KEY_WEEK_HIDE_EMPTY_DAYS = 'week_hide_empty_days';
export const KEY_WIDGET_SCROLL_ENABLED = 'widget_scroll_enabled';
export const KEY_UPDATE_CHECK_ENABLED = 'update_check_enabled';
export const KEY_UPDATE_NOTICE_DISMISSED_VERSION = 'update_notice_dismissed_version';
export const KEY_HIGH_REFRESH = 'high_refresh_rate';
export const KEY_NAV_DOCK = 'nav_dock';
export const KEY_UI_STYLE = 'ui_style';
export const KEY_DOCK_THEME = 'dock_theme';
export const KEY_PERIOD_HEADER_LAYOUT = 'period_header_layout';
export const KEY_PERIOD_HEADER_STYLE = 'period_header_style';
export const KEY_PERIOD_HEADER_HANGING = 'period_header_hanging';
export const KEY_PERIOD_HEADER_SHOW_X = 'period_header_show_x';
export const KEY_PERIOD_HEADER_HIDE_TIME = 'period_header_hide_time';
export const KEY_PERIOD_HEADER_TIME_ALIGNMENT = 'period_header_time_alignment';
export const KEY_THEME_MODE = 'theme_mode';
export const THEME_MODE_LIGHT = 'light';
export const THEME_MODE_DARK = 'dark';
export const THEME_MODE_SYSTEM = 'system';
export const KEY_CURRENT_TABLE_ID = 'current_selected_table_id';
export const KEY_SYSTEM_DARK = 'system_dark'; // 鸿蒙平台桥接键 (Android 无): 系统深浅快照, 三态跟随系统求值与小组件进程消费用
export const KEY_HOLIDAY_GREY_HOLIDAY = 'holiday_grey_holiday';
export const KEY_HOLIDAY_GREY_WEEKEND = 'holiday_grey_weekend';
export const KEY_HOLIDAY_STYLE = 'holiday_style';
export const KEY_HOLIDAY_IGNORE_WORKDAY = 'holiday_ignore_workday';
export const KEY_HOLIDAY_OVERRIDES = 'holiday_overrides';
export const KEY_HOLIDAY_REMINDER_RULES_ENABLED = 'holiday_reminder_rules_enabled';
export const KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY = 'holiday_reminder_public_holiday';
export const KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY = 'holiday_reminder_transfer_holiday';
export const KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY = 'holiday_reminder_makeup_workday';
export const KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND = 'holiday_reminder_ordinary_weekend';
export const KEY_RECENT_JW_SCHOOLS = 'recent_jw_schools';

// ─── Internal helpers ─────────────────────────────────────

function getPrefs(context: Context): preferences.Preferences | undefined {
  // 首次有调用方带着 context 读写偏好时顺手登记: EntryAbility.onCreate 与卡片扩展
  // 都会先走到这里, 之后无 context 的读取入口就有可靠来源, 不依赖某个页面先初始化。
  if (AppPrefs.context === null) {
    AppPrefs.context = context;
  }
  try {
    return preferences.getPreferencesSync(context, { name: FILE });
  } catch (_) {
    console.error('AppPrefs: getPreferencesSync failed', _);
    return undefined;
  }
}

// ─── 内存回写缓存 — 统一走 PrefsMirror (按 FILE 分桶, 与 CustomTheme 等共享语义) ───

export function readPref<T>(context: Context, key: string, fallback: T): T {
  const prefs = getPrefs(context);
  if (prefs) {
    try {
      const value = prefs.getSync(key, fallback as preferences.ValueType);
      return PrefsMirror.resolve<T>(FILE, key, (value as T) ?? fallback, fallback);
    } catch (_) {
      console.error('AppPrefs: readPref failed', _, key);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(FILE, key);
  if (mirrored !== undefined) {
    return mirrored as T;
  }
  return fallback;
}

export function writePref(context: Context, key: string, value: preferences.ValueType): void {
  PrefsMirror.set(FILE, key, value);
  const prefs = getPrefs(context);
  if (!prefs) return;
  try {
    prefs.putSync(key, value);
    persistPrefs(prefs, 'AppPrefs');
  } catch (_) {
    console.error('AppPrefs: writePref failed', _, key);
    // Preview/mock environments can expose an incomplete Preferences implementation.
  }
}

export function containsPref(context: Context, key: string): boolean {
  if (PrefsMirror.has(FILE, key)) return true;
  const prefs = getPrefs(context);
  if (!prefs) return false;
  try {
    return prefs.hasSync(key);
  } catch (_) {
    console.error('AppPrefs: containsPref failed', _, key);
    return false;
  }
}

// ─── Theme mode 三态 (对齐 Android AppPrefs.kt:179-202) ──────────────────
// 旧 boolean dark_mode 键仅在未写过三态 theme_mode 时兜底 (向后兼容, Android
// legacy fallback 同语义: contains 检查用空串哨兵, 合法存值 light/dark/system
// 永不为空串)。
export function resolveDarkMode(context: Context, systemDark: boolean): boolean {
  const stored = readPref<string>(context, KEY_THEME_MODE, '');
  // 旧布尔键只在真的写过时生效; 全新安装两个键都没有, 走默认的跟随系统
  if (stored === '' && containsPref(context, KEY_DARK)) {
    return readPref<boolean>(context, KEY_DARK, false);
  }
  const mode = getThemeMode(context);
  if (mode === THEME_MODE_DARK) return true;
  if (mode === THEME_MODE_LIGHT) return false;
  return systemDark;
}

/**
 * 当前是否显示深色。系统深浅以 context.config 为准, 取不到时依次用
 * 调用方给的值、最近一次落盘的快照。
 */
export function isDarkMode(context: Context, isSystemDark?: boolean): boolean {
  const live: boolean | null = systemDarkFromConfig(context);
  if (live !== null) {
    return resolveDarkMode(context, live);
  }
  return resolveDarkMode(context, isSystemDark !== undefined ? isSystemDark : getSystemDarkSnapshot(context));
}

/**
 * 系统当前深浅 — UIAbilityContext 与 ExtensionContext 都带 config,
 * 系统切换深浅时由框架更新。应用没有调用过 setColorMode, 因此它就是系统的值。
 * 没有 config 或颜色模式未设置时返回 null。
 */
export function systemDarkFromConfig(context: Context): boolean | null {
  try {
    const holder: common.UIAbilityContext = context as common.UIAbilityContext;
    if (!holder.config) return null;
    const mode: ConfigurationConstant.ColorMode | undefined = holder.config.colorMode;
    if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) return true;
    if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) return false;
    return null;
  } catch (e) {
    console.error('AppPrefs: systemDarkFromConfig failed', e);
    return null;
  }
}
export function setDarkMode(context: Context, v: boolean): void { writePref(context, KEY_DARK, v); }

/** theme_mode 读 — 默认 system (Android AppPrefs.kt:196-197 同语义) */
export function getThemeMode(context: Context): string {
  return readPref<string>(context, KEY_THEME_MODE, THEME_MODE_SYSTEM) || THEME_MODE_SYSTEM;
}
/** theme_mode 写 — 非法值忽略并告警 (鸿蒙端对齐 setStartView 的容错口径, 不抛异常) */
export function setThemeMode(context: Context, mode: string): void {
  if (mode !== THEME_MODE_LIGHT && mode !== THEME_MODE_DARK && mode !== THEME_MODE_SYSTEM) {
    console.warn('AppPrefs: setThemeMode 忽略非法值 ' + mode);
    return;
  }
  writePref(context, KEY_THEME_MODE, mode);
  AppStorage.setOrCreate<string>(STORAGE_KEY_THEME_MODE, mode);
}

/** 系统深浅 — context.config 优先, 取不到时用最近一次落盘的快照 */
export function getSystemDarkSnapshot(context: Context): boolean {
  const live: boolean | null = systemDarkFromConfig(context);
  if (live !== null) return live;
  return readPref<boolean>(context, KEY_SYSTEM_DARK, false);
}
export function setSystemDarkSnapshot(context: Context, v: boolean): void {
  const live: boolean | null = systemDarkFromConfig(context);
  writePref(context, KEY_SYSTEM_DARK, live !== null ? live : v);
}

/** AppStorage 键 — 三态切换跨页实时同步 (写入即广播, 同 STORAGE_KEY_START_VIEW 先例) */
export const STORAGE_KEY_THEME_MODE = 'sleepy_theme_mode';

// ─── 底栏形态 (对齐 Android AppPrefs.kt:397-413 isNavDock/setNavDock) ───
// false=贴底通栏, true=悬浮药丸 Dock (Android NavDockSpec 几何同源)
export const STORAGE_KEY_NAV_DOCK = 'sleepy_nav_dock';
export function isNavDock(context: Context): boolean {
  return readPref<boolean>(context, KEY_NAV_DOCK, false);
}
export function setNavDock(context: Context, v: boolean): void {
  writePref(context, KEY_NAV_DOCK, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_NAV_DOCK, v);
}
/** 冷启动发布 — EntryAbility.onCreate 调用, 让 MainPage @StorageProp 首帧拿到初值 */
export function publishNavDockPref(context: Context): void {
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_NAV_DOCK, isNavDock(context));
}

// ─── Theme ─────────────────────────────────────────────────
export function getThemeKey(context: Context): string { return readPref(context, KEY_THEME, KEY_DEFAULT) || KEY_DEFAULT; }
export function setThemeKey(context: Context, key: string): void { writePref(context, KEY_THEME, key); }

// ─── Reminder ──────────────────────────────────────────────
export function isReminderEnabled(context: Context): boolean { return readPref(context, KEY_REMINDER, false); }
export function setReminderEnabled(context: Context, v: boolean): void { writePref(context, KEY_REMINDER, v); }
/** AppStorage 键 — 我的页右侧状态摘要实时同步 */
export const STORAGE_KEY_REMINDER_ENABLED = 'sleepy_reminder_enabled';
export function setReminderEnabledPublished(context: Context, v: boolean): void {
  writePref(context, KEY_REMINDER, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_REMINDER_ENABLED, v);
}
export function isDailyReminderEnabled(context: Context): boolean { return readPref(context, KEY_DAILY_ENABLED, true); }
export function setDailyReminderEnabled(context: Context, v: boolean): void { writePref(context, KEY_DAILY_ENABLED, v); }
export function getDailyReminderTime(context: Context): string { return readPref(context, KEY_DAILY_TIME, '07:00') || '07:00'; }
export function setDailyReminderTime(context: Context, time: string): void { writePref(context, KEY_DAILY_TIME, time); }
export function isBeforeClassEnabled(context: Context): boolean { return readPref(context, KEY_BEFORE_CLASS_ENABLED, false); }
export function setBeforeClassEnabled(context: Context, v: boolean): void { writePref(context, KEY_BEFORE_CLASS_ENABLED, v); }
export function getBeforeClassMinutes(context: Context): number { return readPref(context, KEY_BEFORE_CLASS_MINUTES, 10); }
export function setBeforeClassMinutes(context: Context, minutes: number): void { writePref(context, KEY_BEFORE_CLASS_MINUTES, minutes); }

/**
 * 课前提醒形态(互斥, #105): "banner" 普通可划横幅(手环/手表友好) | "fluid" 实况卡片。
 * 旧版双开关无损迁移: 未写过 mode 键时, 由 KEY_BEFORE_CLASS_FLUID 推导 —
 * 对齐 Android getBeforeClassMode 的 null-合并迁移语义。
 */
export function getBeforeClassMode(context: Context): string {
  try {
    const prefs = getPrefs(context);
    if (prefs) {
      const stored: preferences.ValueType = prefs.getSync(KEY_BEFORE_CLASS_MODE, '');
      if (typeof stored === 'string' && stored !== '') {
        return stored;
      }
    }
  } catch (_) {
    console.error('AppPrefs: getBeforeClassMode read failed', _);
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(FILE, KEY_BEFORE_CLASS_MODE);
  if (typeof mirrored === 'string' && mirrored !== '') {
    return mirrored;
  }
  const legacyFluid: boolean = readPref(context, KEY_BEFORE_CLASS_FLUID, false);
  return legacyFluid ? BEFORE_CLASS_MODE_FLUID : BEFORE_CLASS_MODE_BANNER;
}
export function setBeforeClassMode(context: Context, mode: string): void { writePref(context, KEY_BEFORE_CLASS_MODE, mode); }
export function isBeforeClassBannerEnabled(context: Context): boolean { return getBeforeClassMode(context) === BEFORE_CLASS_MODE_BANNER; }
export function isBeforeClassFluidEnabled(context: Context): boolean { return getBeforeClassMode(context) === BEFORE_CLASS_MODE_FLUID; }
export function getBeforeClassFluidPrimary(context: Context): string { return readPref(context, KEY_BEFORE_CLASS_FLUID_PRIMARY, 'room') || 'room'; }
/**
 * 胶囊主显示档位写入 — 只接受 name/time/room/countdown 白名单(Android require 同口径;
 * 鸿蒙无 require, 非法值拒绝写入并记日志)。只写 PRIMARY, 不覆盖多字段集合,
 * 否则用户配置的多字段组合被冲掉(Android 注释同款约束)。
 */
export function setBeforeClassFluidPrimary(context: Context, value: string): void {
  if (value !== 'name' && value !== 'time' && value !== 'room' && value !== 'countdown') {
    console.error(`AppPrefs: reject invalid before-class fluid primary "${value}"`);
    return;
  }
  writePref(context, KEY_BEFORE_CLASS_FLUID_PRIMARY, value);
}
/** Android getBeforeClassFluidFields — 逗号分隔多字段,默认全选 */
export function getBeforeClassFluidFields(context: Context): string[] {
  const raw: string = readPref(context, KEY_BEFORE_CLASS_FLUID_FIELDS, 'name,time,room,teacher')
    || 'name,time,room,teacher';
  return raw.split(',').filter((s: string): boolean => s !== '');
}
export function setBeforeClassFluidFields(context: Context, fields: string[]): void {
  writePref(context, KEY_BEFORE_CLASS_FLUID_FIELDS, fields.join(','));
}

// ─── Language ──────────────────────────────────────────────
export function getLanguage(context: Context): string { return readPref(context, KEY_LANG, 'zh-CN') || 'zh-CN'; }
export function setLanguage(context: Context, lang: string): void { writePref(context, KEY_LANG, lang); }
export const STORAGE_KEY_LANGUAGE = 'sleepy_language';
export function setLanguagePublished(context: Context, lang: string): void {
  writePref(context, KEY_LANG, lang);
  AppStorage.setOrCreate<string>(STORAGE_KEY_LANGUAGE, lang);
}

// ─── Display mode ───────────────────────────────────────────
// 出厂默认 "time" (用户 2026-09-14 定令: 默认显示时间段) — Android AppPrefs.kt:83/380-381 同口径
export function getDisplayMode(context: Context): string { return readPref(context, KEY_DISPLAY_MODE, 'time') || 'time'; }
export function setDisplayMode(context: Context, mode: string): void { writePref(context, KEY_DISPLAY_MODE, mode); }

// ─── 当前选中课表 (对齐 Android AppPrefs.kt:1119-1130 同名三函数) ───
// 重启恢复上次在课表页浏览的表; 小组件装载与提醒范围同源消费
// (Android ScheduleViewModel / WidgetTableResolver / resolveReminderTableScope 同口径)。
// 无存值或值非法(<=0) → null, 调用方回退默认表启发式。
export function getCurrentTableId(context: Context): number | null {
  const id = readPref<number>(context, KEY_CURRENT_TABLE_ID, -1);
  return id > 0 ? id : null;
}
export function setCurrentTableId(context: Context, tableId: number): void {
  writePref(context, KEY_CURRENT_TABLE_ID, tableId);
}
export function clearCurrentTableId(context: Context): void {
  PrefsMirror.delete(FILE, KEY_CURRENT_TABLE_ID);
  const prefs = getPrefs(context);
  if (!prefs) return;
  try {
    prefs.deleteSync(KEY_CURRENT_TABLE_ID);
    persistPrefs(prefs, 'AppPrefs');
  } catch (e) {
    console.error('AppPrefs: clearCurrentTableId failed', e);
  }
}

// ─── Grid show date ────────────────────────────────────────
export function isShowDate(context: Context): boolean { return readPref(context, KEY_SHOW_DATE, false); }
export function setShowDate(context: Context, v: boolean): void { writePref(context, KEY_SHOW_DATE, v); }

// ─── Visible days ──────────────────────────────────────────
export function getVisibleDays(context: Context): Set<number> {
  const raw = readPref(context, KEY_VISIBLE_DAYS, '1,2,3,4,5,6,7');
  const set = new Set<number>();
  for (const s of raw.split(',')) { const n = parseInt(s.trim()); if (!isNaN(n)) set.add(n); }
  return set;
}
export function setVisibleDays(context: Context, days: Set<number>): void {
  writePref(context, KEY_VISIBLE_DAYS, Array.from(days).sort((a, b) => a - b).join(','));
}

// ─── Vertical punctuation replace ──────────────────────────
export function isVertPunctReplace(context: Context): boolean { return readPref(context, KEY_VERT_PUNCT, false); }
export function setVertPunctReplace(context: Context, v: boolean): void { writePref(context, KEY_VERT_PUNCT, v); }

// ─── Widget options ────────────────────────────────────────
export function isWidgetColorless(context: Context): boolean { return readPref(context, KEY_WIDGET_COLORLESS, false); }
export function setWidgetColorless(context: Context, v: boolean): void { writePref(context, KEY_WIDGET_COLORLESS, v); }
export function isWidgetSeparator(context: Context): boolean { return readPref(context, KEY_WIDGET_SEPARATOR, true); }
export function setWidgetSeparator(context: Context, v: boolean): void { writePref(context, KEY_WIDGET_SEPARATOR, v); }

// ─── 高刷新率 (对齐 Android AppPrefs.isHighRefresh — 默认 true) ───
// Android 用窗口级 preferredDisplayModeId 钉屏幕最高刷率;
// 鸿蒙没有对应 API, 改由 utils/HighRefreshRate.ets 用 displaySync 声明期望帧率。
export function isHighRefresh(context: Context): boolean { return readPref(context, KEY_HIGH_REFRESH, true); }
export function setHighRefresh(context: Context, v: boolean): void { writePref(context, KEY_HIGH_REFRESH, v); }

// ─── 课程配色三档模式 + 种子色相 (Android AppPrefs spec-course-color-harmony §2.1) ───
// 默认 CLASSIC=0 — 不切档则渲染零变化 (stableHue 老路径, 不读 course_colors 表)。
//
// AppStorage 广播键 — 外观页改了档位/种子/统一底色后, 课表页/今日页/小组件
// 必须立刻跟着变 (Android 用 AppPrefs.changeBus + Flow 做同一件事)。
// 鸿蒙没有 Flow, 用 AppStorage 当「变更通知 + 值载体」: 写入即广播。
export const STORAGE_KEY_COURSE_COLOR_MODE = 'sleepy_course_color_mode';
export const STORAGE_KEY_COURSE_COLOR_SEED = 'sleepy_course_color_seed';
export const STORAGE_KEY_COURSE_COLORLESS = 'sleepy_course_colorless';

export function isCourseColorless(context: Context): boolean { return readPref(context, KEY_COURSE_COLORLESS, false); }
export function setCourseColorless(context: Context, v: boolean): void {
  writePref(context, KEY_COURSE_COLORLESS, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_COURSE_COLORLESS, v);
}

/**
 * 课程配色档位 — 0=CLASSIC 不跟随主题 / 1=FOLLOW_THEME 跟随主题 / 2=CUSTOM 自定义种子色。
 * 对齐 Android AppPrefs.getCourseColorMode(ctx)。
 */
export function getCourseColorMode(context: Context): number {
  const v: number = readPref(context, KEY_COURSE_COLOR_MODE, COURSE_COLOR_MODE_CLASSIC);
  // 只接受合法档位, 非法值回落 CLASSIC (Android require() 抛异常的等价降级)
  if (v === COURSE_COLOR_MODE_CLASSIC || v === COURSE_COLOR_MODE_FOLLOW_THEME || v === COURSE_COLOR_MODE_CUSTOM) {
    return v;
  }
  return COURSE_COLOR_MODE_CLASSIC;
}

/**
 * 设置课程配色档位 — 对齐 Android AppPrefs.setCourseColorMode(ctx, v)。
 * 非法档位忽略 (Android require() 抛异常, 鸿蒙端降级为不写, 效果一致: 值不变)。
 */
export function setCourseColorMode(context: Context, v: number): void {
  if (v !== COURSE_COLOR_MODE_CLASSIC && v !== COURSE_COLOR_MODE_FOLLOW_THEME && v !== COURSE_COLOR_MODE_CUSTOM) {
    console.warn('AppPrefs: setCourseColorMode 忽略非法值 ' + v);
    return;
  }
  writePref(context, KEY_COURSE_COLOR_MODE, v);
  AppStorage.setOrCreate<number>(STORAGE_KEY_COURSE_COLOR_MODE, v);
}

/**
 * 用户种子色相 (0..360), -1 = 未初始化 (CUSTOM 档回落主题色相)。
 * 对齐 Android AppPrefs.getCourseColorSeedHue(ctx)。
 *
 * 精度说明: preferences 存 number 是 double; Android 存 Float (32 位)。
 * 读取时用 Math.fround 收敛到 float32, 避免两端色相末位漂移。
 */
export function getCourseColorSeedHue(context: Context): number {
  const v: number = readPref(context, KEY_COURSE_COLOR_SEED_HUE, COURSE_COLOR_SEED_UNSET);
  if (v === COURSE_COLOR_SEED_UNSET) return COURSE_COLOR_SEED_UNSET;
  return Math.fround(v);
}

/**
 * 设置用户种子色相 — 对齐 Android AppPrefs.setCourseColorSeedHue(ctx, hue)。
 * 合法范围 0..360 或 -1 (未初始化); 越界忽略 (Android require() 抛异常的等价降级)。
 */
export function setCourseColorSeedHue(context: Context, hue: number): void {
  if (hue < 0 || hue > 360) {
    console.warn('AppPrefs: setCourseColorSeedHue 忽略越界值 ' + hue);
    return;
  }
  // 收敛到 float32 精度, 与 Android Float 存储一致
  const v: number = Math.fround(hue);
  writePref(context, KEY_COURSE_COLOR_SEED_HUE, v);
  AppStorage.setOrCreate<number>(STORAGE_KEY_COURSE_COLOR_SEED, v);
}

/**
 * 冷启动发布课程配色相关偏好到 AppStorage — 必须在首个页面 build 前调用
 * (EntryAbility.onCreate), 否则 @StorageProp 订阅者拿不到初值。
 * 写入路径 (setCourseColorMode / setCourseColorSeedHue / setCourseColorless)
 * 已自带发布, 这里只负责冷启动时补一次初值。
 */
export function publishCourseColorPrefs(context: Context): void {
  AppStorage.setOrCreate<number>(STORAGE_KEY_COURSE_COLOR_MODE, getCourseColorMode(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_COURSE_COLOR_SEED, getCourseColorSeedHue(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_COURSE_COLORLESS, isCourseColorless(context));
}

/**
 * 课程配色档位 — 无 context 版 (小组件扩展进程用)。
 * 取不到 context → CLASSIC (渲染回落 stableHue 老路径, 零变化)。
 */
export function getCourseColorModeWithoutContext(): number {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return COURSE_COLOR_MODE_CLASSIC;
  return getCourseColorMode(ctx);
}

/**
 * 用户种子色相 — 无 context 版 (小组件扩展进程用)。
 * 取不到 context → UNSET (-1)。
 */
export function getCourseColorSeedHueWithoutContext(): number {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return COURSE_COLOR_SEED_UNSET;
  return getCourseColorSeedHue(ctx);
}

/**
 * 统一底色开关 — 无 context 版 (小组件扩展进程用)。
 * 取不到 context → false。
 */
export function isCourseColorlessWithoutContext(): boolean {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return false;
  return isCourseColorless(ctx);
}

/**
 * 小组件统一课程底色开关 — 无 context 版 (小组件扩展进程用)。
 *
 * 与 isCourseColorlessWithoutContext 是两个独立的键, 作用域不同:
 *   widget_colorless — 只管小组件 (对齐 Android AppPrefs.isWidgetColorless,
 *                       Android 的 widget/ 目录只读它)
 *   course_colorless — 只管 App 内课程胶囊 (对齐 Android AppPrefs.isCourseColorless,
 *                       Android 的 CourseTableView / TodayScreen 只读它)
 */
export function isWidgetColorlessWithoutContext(): boolean {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return false;
  return isWidgetColorless(ctx);
}

// ─── 别名显示开关 (Android AppPrefs) ─────────────────────────
// AppStorage 广播键 — 设置页改了开关后, 课表页/今日页的 @StorageProp 订阅者
// 必须立刻跟着变 (Android 用 AppPrefs.changeBus 做同一件事)。
// 鸿蒙没有 Flow, 用 AppStorage 当「变更通知 + 值载体」: 写入即广播。
export const STORAGE_KEY_WEEK_USE_ALIAS = 'sleepy_week_use_alias';
export const STORAGE_KEY_GRID_USE_ALIAS = 'sleepy_grid_use_alias';
export const STORAGE_KEY_WIDGET_USE_ALIAS = 'sleepy_widget_use_alias';

export function isWeekUseAlias(context: Context): boolean { return readPref(context, KEY_WEEK_USE_ALIAS, false); }
export function setWeekUseAlias(context: Context, v: boolean): void {
  writePref(context, KEY_WEEK_USE_ALIAS, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WEEK_USE_ALIAS, v);
}
export function isGridUseAlias(context: Context): boolean { return readPref(context, KEY_GRID_USE_ALIAS, false); }
export function setGridUseAlias(context: Context, v: boolean): void {
  writePref(context, KEY_GRID_USE_ALIAS, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_USE_ALIAS, v);
}
export function isWidgetUseAlias(context: Context): boolean { return readPref(context, KEY_WIDGET_USE_ALIAS, false); }
export function setWidgetUseAlias(context: Context, v: boolean): void {
  writePref(context, KEY_WIDGET_USE_ALIAS, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WIDGET_USE_ALIAS, v);
}

// ─── 节假日灰显 (对齐 Android util/AppPrefs.kt「===== 节假日灰显 =====」段) ───
//
// 四个键与 Android 完全同名, 默认值也照抄 Android AppPrefs.kt:
//   holiday_grey_holiday      法定节假日课程灰显开关  — Android 默认 true
//   holiday_grey_weekend      周末课程灰显开关        — Android 默认 true
//   holiday_style             灰显样式 grey/strikethrough — Android 默认 "grey"
//   holiday_ignore_workday    忽略补班日开关          — Android 默认 true
//
// Android 出处(逐条核对过):
//   AppPrefs.kt:961  isHolidayGreyHoliday(ctx)  = getBoolean(KEY, true)
//   AppPrefs.kt:969  isHolidayGreyWeekend(ctx)  = getBoolean(KEY, true)
//   AppPrefs.kt:977  getHolidayStyle(ctx)       = getString(KEY, "grey")
//   AppPrefs.kt:991  isHolidayIgnoreWorkday(ctx)= getBoolean(KEY, true)
//
// AppStorage 广播键 — 设置页改了开关后, 课表渲染层(CourseTableView / 小组件)
// 的 @StorageProp 订阅者必须立刻跟着变 (Android 用 AppPrefs.changeBus 做同一件事)。
// 鸿蒙没有 Flow, 用 AppStorage 当「变更通知 + 值载体」: 写入即广播。
export const STORAGE_KEY_HOLIDAY_GREY_HOLIDAY = 'sleepy_holiday_grey_holiday';
export const STORAGE_KEY_HOLIDAY_GREY_WEEKEND = 'sleepy_holiday_grey_weekend';
export const STORAGE_KEY_HOLIDAY_STYLE = 'sleepy_holiday_style';
export const STORAGE_KEY_HOLIDAY_IGNORE_WORKDAY = 'sleepy_holiday_ignore_workday';

/** 灰显样式取值 — 对齐 Android 「grey」/「strikethrough」两档 */
export const HOLIDAY_STYLE_GREY: string = 'grey';
export const HOLIDAY_STYLE_STRIKETHROUGH: string = 'strikethrough';

/**
 * 法定节假日课程灰显开关 — 对齐 Android AppPrefs.isHolidayGreyHoliday(ctx)。
 * Android 默认 true (AppPrefs.kt:961)。
 */
export function isHolidayGreyHoliday(context: Context): boolean {
  return readPref(context, KEY_HOLIDAY_GREY_HOLIDAY, true);
}
export function setHolidayGreyHoliday(context: Context, v: boolean): void {
  writePref(context, KEY_HOLIDAY_GREY_HOLIDAY, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_HOLIDAY_GREY_HOLIDAY, v);
}

/**
 * 周末课程灰显开关 — 对齐 Android AppPrefs.isHolidayGreyWeekend(ctx)。
 * Android 默认 true (AppPrefs.kt:969)。
 */
export function isHolidayGreyWeekend(context: Context): boolean {
  return readPref(context, KEY_HOLIDAY_GREY_WEEKEND, true);
}
export function setHolidayGreyWeekend(context: Context, v: boolean): void {
  writePref(context, KEY_HOLIDAY_GREY_WEEKEND, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_HOLIDAY_GREY_WEEKEND, v);
}

/**
 * 灰显样式 — 对齐 Android AppPrefs.getHolidayStyle(ctx)。
 * Android 默认 "grey" (AppPrefs.kt:977), 只接受 grey / strikethrough 两档。
 */
export function getHolidayStyle(context: Context): string {
  const raw: string = readPref(context, KEY_HOLIDAY_STYLE, HOLIDAY_STYLE_GREY) || HOLIDAY_STYLE_GREY;
  if (raw === HOLIDAY_STYLE_GREY || raw === HOLIDAY_STYLE_STRIKETHROUGH) return raw;
  // 非法值回落 grey (Android getString 拿到脏数据时也走不到 strikethrough 分支)
  return HOLIDAY_STYLE_GREY;
}
export function setHolidayStyle(context: Context, style: string): void {
  // Android setHolidayStyle 用 require() 限制只接受这两个值, 非法值直接抛异常。
  // 鸿蒙端忽略非法值而不抛 — 崩溃换来的约束没有价值, 效果与 Android 一致(值不变)。
  if (style !== HOLIDAY_STYLE_GREY && style !== HOLIDAY_STYLE_STRIKETHROUGH) {
    console.warn('AppPrefs: setHolidayStyle 忽略非法值 ' + style);
    return;
  }
  writePref(context, KEY_HOLIDAY_STYLE, style);
  AppStorage.setOrCreate<string>(STORAGE_KEY_HOLIDAY_STYLE, style);
}

/**
 * 忽略补班日开关 — 对齐 Android AppPrefs.isHolidayIgnoreWorkday(ctx)。
 * Android 默认 true (AppPrefs.kt:991)。语义: 开启周末灰显时, 补班的周六周日不灰显。
 */
export function isHolidayIgnoreWorkday(context: Context): boolean {
  return readPref(context, KEY_HOLIDAY_IGNORE_WORKDAY, true);
}
export function setHolidayIgnoreWorkday(context: Context, v: boolean): void {
  writePref(context, KEY_HOLIDAY_IGNORE_WORKDAY, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_HOLIDAY_IGNORE_WORKDAY, v);
}

/**
 * 冷启动发布节假日灰显偏好到 AppStorage — 必须在首个页面 build 前调用
 * (EntryAbility.onCreate), 否则 @StorageProp 订阅者拿不到初值。
 * 写入路径 (setHolidayGreyHoliday / setHolidayGreyWeekend / setHolidayStyle /
 * setHolidayIgnoreWorkday) 已自带发布, 这里只负责冷启动时补一次初值。
 */
export function publishHolidayGreyPrefs(context: Context): void {
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_HOLIDAY_GREY_HOLIDAY, isHolidayGreyHoliday(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_HOLIDAY_GREY_WEEKEND, isHolidayGreyWeekend(context));
  AppStorage.setOrCreate<string>(STORAGE_KEY_HOLIDAY_STYLE, getHolidayStyle(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_HOLIDAY_IGNORE_WORKDAY, isHolidayIgnoreWorkday(context));
}

/**
 * 节假日灰显开关 — 无 context 版 (小组件扩展进程用)。
 * 取不到 context → 回落 Android 出厂默认 (两个开关都 true, 样式 grey)。
 */
export function getHolidayGreyHolidayWithoutContext(): boolean {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return true;
  return isHolidayGreyHoliday(ctx);
}
export function getHolidayGreyWeekendWithoutContext(): boolean {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return true;
  return isHolidayGreyWeekend(ctx);
}
export function getHolidayStyleWithoutContext(): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return HOLIDAY_STYLE_GREY;
  return getHolidayStyle(ctx);
}
export function getHolidayIgnoreWorkdayWithoutContext(): boolean {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return true;
  return isHolidayIgnoreWorkday(ctx);
}

/**
 * 冷启动发布三个别名开关到 AppStorage — 必须在首个页面 build 前调用
 * (EntryAbility.onCreate), 否则 @StorageProp 订阅者拿不到初值。
 * 写入路径 (setWeekUseAlias / setGridUseAlias / setWidgetUseAlias) 已自带发布,
 * 这里只负责冷启动时补一次初值。
 */
export function publishAliasPrefs(context: Context): void {
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WEEK_USE_ALIAS, isWeekUseAlias(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_USE_ALIAS, isGridUseAlias(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WIDGET_USE_ALIAS, isWidgetUseAlias(context));
}

/**
 * 无 context 的偏好读取 — 用已登记的 context(见 prefsContextOrNull)。
 * 取不到 context 或读取失败 → 返回 fallback(不抛异常, 小组件渲染不能因此崩)。
 */
export function readPrefWithoutContext(key: string, fallback: boolean): boolean {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return fallback;
  return readPref(ctx, key, fallback);
}

/**
 * 已登记的 context — 来源是 AppPrefs.init 或首个带 context 的偏好读写。
 * 还没有任何一方登记时返回 null, 调用方自己降级。
 *
 * 不退到 application.getApplicationContext(): 应用级 context 的 preferencesDir 与
 * 模块级不是同一个目录, 用它打开同名文件读到的是另一份空数据。
 */
export function prefsContextOrNull(): Context | null {
  return AppPrefs.context;
}

/**
 * 无 context 的数值型偏好读取 (number 型 key 用; 小组件扩展进程用)。
 */
export function readNumberPrefWithoutContext(key: string, fallback: number): number {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return fallback;
  return readPref(ctx, key, fallback);
}

/**
 * 主题键 — 无 context 版 (小组件扩展进程 / 后台写侧用)。
 * 取不到 context → 默认主题键。
 */
export function getThemeKeyWithoutContext(): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return KEY_DEFAULT;
  return getThemeKey(ctx);
}

/**
 * 深浅模式 — 无 context 版 (小组件扩展进程 / 后台写侧用)。
 * 三态求值: 系统档读持久化系统深浅快照 (App 进程 MainPage mediaquery 落盘),
 * 取不到 context → false (浅色, 与出厂默认一致)。
 */
export function isDarkModeWithoutContext(): boolean {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return false;
  return isDarkMode(ctx, getSystemDarkSnapshot(ctx));
}

/**
 * 当前选中课表 id — 无 context 版 (小组件扩展进程装载链用)。
 * 取不到 context → null, 装载链回退默认表启发式 (Android WidgetTableResolver 同口径)。
 */
export function getCurrentTableIdWithoutContext(): number | null {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return null;
  return getCurrentTableId(ctx);
}

// ─── issue#44 调休映射(按课表隔离, 放假日→补班日) ─────────────────────
// 对齐 Android util/AppPrefs.kt:1055-1106 同名函数 + :29-30 缓存形态。
//
// 调休映射按课表 ID 单独存 key — 各校补法不同(同一天 A 校补周四、B 校补周一),
// 全局一份会跨表套错。删表时可整键删除 (Android ScheduleRepository.kt:500 同款)。
//
// AppStorage 广播键 — 设置页改了映射后, 课表页的 @StorageProp 订阅者必须立刻
// 跟着变 (Android 用 ScheduleViewModel.refreshTransfer 做同一件事)。
// 鸿蒙没有共享 ViewModel, 用 AppStorage 当「变更通知 + 值载体」: 写入即广播。
export const STORAGE_KEY_HOLIDAY_TRANSFERS = 'sleepy_holiday_transfers';

/** 调休映射按表缓存 — 对齐 Android holidayTransfersCache (ConcurrentHashMap) */
const holidayTransfersCache: Map<number, HolidayTransferEntry[]> = new Map();

/** 某课表的调休映射 key — 对齐 Android transferKey(tableId) */
function transferKey(tableId: number): string {
  return `holiday_transfer_${tableId}`;
}

/** 某课表的调休映射; 无表/未设置 = 空(全部按自然星期取课) — Android :1064-1071 */
export function getHolidayTransfers(context: Context, tableId: number): HolidayTransferEntry[] {
  const cached: HolidayTransferEntry[] | undefined = holidayTransfersCache.get(tableId);
  if (cached !== undefined) {
    return cached;
  }
  const parsed: HolidayTransferEntry[] = HolidayTransferOps.decodeTransfers(
    readPref(context, transferKey(tableId), '[]') || '[]');
  holidayTransfersCache.set(tableId, parsed);
  return parsed;
}

/** 写某课表的调休映射 — Android :1073-1079; 写入即广播刷新 (Android refreshTransfer 口径) */
export function setHolidayTransfers(context: Context, tableId: number, transfers: HolidayTransferEntry[]): void {
  holidayTransfersCache.set(tableId, transfers);
  writePref(context, transferKey(tableId), HolidayTransferOps.encodeTransfers(transfers));
  AppStorage.setOrCreate<number>(STORAGE_KEY_HOLIDAY_TRANSFERS, Date.now());
}

/**
 * 设/改某放假日的映射; [targetDate] = null → 清除该放假日(回到自然星期)。
 * 互斥(后选覆盖前选): 写入前移除同 targetDate 的既有条目 — 一天只能上一次课。
 * 对齐 Android updateHolidayTransfer (AppPrefs.kt:1085-1100)。
 */
export function updateHolidayTransfer(context: Context, tableId: number,
  sourceDate: string, targetDate: string | null, segmentId: string): void {
  const existing: HolidayTransferEntry[] = getHolidayTransfers(context, tableId);
  const next: HolidayTransferEntry[] = targetDate === null
    ? existing.filter((t: HolidayTransferEntry): boolean => t.sourceDate !== sourceDate)
    : HolidayTransferOps.withTargetExclusivity(existing,
      new HolidayTransferEntry(sourceDate, targetDate, segmentId));
  setHolidayTransfers(context, tableId, next);
}

/** 删表时清掉该表映射 — 对齐 Android clearHolidayTransfers (AppPrefs.kt:1103-1106) */
export function clearHolidayTransfers(context: Context, tableId: number): void {
  holidayTransfersCache.delete(tableId);
  PrefsMirror.delete(FILE, transferKey(tableId));
  const prefs: preferences.Preferences | undefined = getPrefs(context);
  if (!prefs) {
    return;
  }
  try {
    prefs.deleteSync(transferKey(tableId));
    persistPrefs(prefs, 'AppPrefs');
  } catch (e) {
    console.error('AppPrefs: clearHolidayTransfers failed', e, tableId);
  }
}

// ─── 启动默认视图 (Android AppPrefs.KEY_START_VIEW) ────────
/** "full" = 完整课表 / "cards" = 卡片课表 / "today" = 今日。出厂默认 cards */
export const START_VIEW_FULL: string = 'full';
export const START_VIEW_CARDS: string = 'cards';
export const START_VIEW_TODAY: string = 'today';

/**
 * AppStorage 键 — 启动视图相关的两项需要跨页实时同步:
 * 设置页改了 start_view / show_view_switcher → 底栏页签顺序与课表视图切换器
 * 必须立刻跟着变 (Android 用 AppPrefs.startViewFlow + changeBus 做同一件事)。
 * 鸿蒙没有 Flow, 用 AppStorage 当「变更通知 + 值载体」: 写入即广播。
 */
export const STORAGE_KEY_START_VIEW = 'sleepy_start_view';
export const STORAGE_KEY_SHOW_VIEW_SWITCHER = 'sleepy_show_view_switcher';

export function getStartView(context: Context): string {
  return readPref(context, KEY_START_VIEW, START_VIEW_CARDS) || START_VIEW_CARDS;
}
export function setStartView(context: Context, value: string): void {
  // Android setStartView 用 require() 限制只接受这三个值, 非法值直接抛异常。
  // 鸿蒙端忽略非法值而不抛 — 崩溃换来的约束没有价值, 效果与 Android 一致(值不变)。
  if (value !== START_VIEW_FULL && value !== START_VIEW_CARDS && value !== START_VIEW_TODAY) {
    console.warn('AppPrefs: setStartView 忽略非法值 ' + value);
    return;
  }
  writePref(context, KEY_START_VIEW, value);
  AppStorage.setOrCreate<string>(STORAGE_KEY_START_VIEW, value);
}

/** 课表顶部是否显示视图切换器 (完整课表 / 卡片课表) */
export function isShowViewSwitcher(context: Context): boolean {
  return readPref(context, KEY_SHOW_VIEW_SWITCHER, true);
}
export function setShowViewSwitcher(context: Context, v: boolean): void {
  writePref(context, KEY_SHOW_VIEW_SWITCHER, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_SHOW_VIEW_SWITCHER, v);
}

/**
 * 把两项启动视图偏好发布到 AppStorage。
 * 必须在首个页面 build 之前调用 (EntryAbility.onCreate), 否则 @StorageProp
 * 订阅者拿不到初值。写入路径 (setStartView / setShowViewSwitcher) 已自带发布,
 * 这里只负责冷启动时补一次初值。
 */
export function publishViewPrefs(context: Context): void {
  AppStorage.setOrCreate<string>(STORAGE_KEY_START_VIEW, getStartView(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_SHOW_VIEW_SWITCHER, isShowViewSwitcher(context));
}

// ─── Preference change listener ────────────────────────────

/**
 * Registers a listener for preference changes.
 * Returns an unsubscribe function. Useful as a lightweight replacement for Kotlin Flow.
 */
export class AppPrefs {
  static context: Context | null = null;
  static async init(context: Context): Promise<void> {
    AppPrefs.context = context;
  }
  /** 进程内 Context 访问器 — 供数据层文件取资源字符串(未初始化时抛错) */
  static ctx(): Context { if (AppPrefs.context === null) throw new Error('AppPrefs not initialized'); return AppPrefs.context; }
  /**
   * 让本进程下一次读取直接来自磁盘。
   *
   * preferences 在每个进程里各有一份内存实例, 应用进程写盘后, 仍存活的卡片进程
   * 继续读到旧值。卡片进程在每次装载数据前调用一次即可。
   * 只清本进程的内存副本, 不改磁盘内容。
   *
   * @param extraFiles 除默认三份以外还要刷新的偏好文件名
   */
  static reloadFromDisk(context: Context, extraFiles: string[] = []): void {
    if (AppPrefs.context === null) {
      AppPrefs.context = context;
    }
    for (const name of RELOADABLE_FILES.concat(extraFiles)) {
      try {
        preferences.removePreferencesFromCacheSync(context, { name: name });
        PrefsMirror.clear(name);
      } catch (e) {
        console.error('AppPrefs: reloadFromDisk failed', name, e);
      }
    }
    holidayTransfersCache.clear();
    for (const hook of diskReloadHooks) {
      hook();
    }
  }
  static isDarkMode(): boolean { return isDarkMode(AppPrefs.ctx()); }
  static setDarkMode(v: boolean): void { setDarkMode(AppPrefs.ctx(), v); }
  static getThemeMode(): string { return getThemeMode(AppPrefs.ctx()); }
  static setThemeMode(mode: string): void { setThemeMode(AppPrefs.ctx(), mode); }
  static isNavDock(): boolean { return isNavDock(AppPrefs.ctx()); }
  static setNavDock(v: boolean): void { setNavDock(AppPrefs.ctx(), v); }
  static getCurrentTableId(): number | null { return getCurrentTableId(AppPrefs.ctx()); }
  static setCurrentTableId(v: number): void { setCurrentTableId(AppPrefs.ctx(), v); }
  static clearCurrentTableId(): void { clearCurrentTableId(AppPrefs.ctx()); }
  static getThemeKey(): string { return getThemeKey(AppPrefs.ctx()); }
  static setThemeKey(k: string): void { setThemeKey(AppPrefs.ctx(), k); }
  static isReminderEnabled(): boolean { return isReminderEnabled(AppPrefs.ctx()); }
  static setReminderEnabled(v: boolean): void { setReminderEnabledPublished(AppPrefs.ctx(), v); }
  static isDailyReminderEnabled(): boolean { return isDailyReminderEnabled(AppPrefs.ctx()); }
  static setDailyReminderEnabled(v: boolean): void { setDailyReminderEnabled(AppPrefs.ctx(), v); }
  static getDailyReminderTime(): string { return getDailyReminderTime(AppPrefs.ctx()); }
  static setDailyReminderTime(v: string): void { setDailyReminderTime(AppPrefs.ctx(), v); }
  static isBeforeClassEnabled(): boolean { return isBeforeClassEnabled(AppPrefs.ctx()); }
  static setBeforeClassEnabled(v: boolean): void { setBeforeClassEnabled(AppPrefs.ctx(), v); }
  static getBeforeClassMinutes(): number { return getBeforeClassMinutes(AppPrefs.ctx()); }
  static setBeforeClassMinutes(v: number): void { setBeforeClassMinutes(AppPrefs.ctx(), v); }
  static isBeforeClassBannerEnabled(): boolean { return isBeforeClassBannerEnabled(AppPrefs.ctx()); }
  static isBeforeClassFluidEnabled(): boolean { return isBeforeClassFluidEnabled(AppPrefs.ctx()); }
  static getBeforeClassMode(): string { return getBeforeClassMode(AppPrefs.ctx()); }
  static setBeforeClassMode(v: string): void { setBeforeClassMode(AppPrefs.ctx(), v); }
  static getBeforeClassFluidPrimary(): string { return getBeforeClassFluidPrimary(AppPrefs.ctx()); }
  static setBeforeClassFluidPrimary(v: string): void { setBeforeClassFluidPrimary(AppPrefs.ctx(), v); }
  static getBeforeClassFluidFields(): string[] { return getBeforeClassFluidFields(AppPrefs.ctx()); }
  static setBeforeClassFluidFields(v: string[]): void { setBeforeClassFluidFields(AppPrefs.ctx(), v); }
  static getLanguage(): string { return getLanguage(AppPrefs.ctx()); }
  static setLanguage(v: string): void { setLanguagePublished(AppPrefs.ctx(), v); }
  static isHighRefresh(): boolean { return isHighRefresh(AppPrefs.ctx()); }
  static setHighRefresh(v: boolean): void { setHighRefresh(AppPrefs.ctx(), v); }
  static getDisplayMode(): string { return getDisplayMode(AppPrefs.ctx()); }
  static setDisplayMode(v: string): void { setDisplayMode(AppPrefs.ctx(), v); }
  static isShowDate(): boolean { return isShowDate(AppPrefs.ctx()); }
  static setShowDate(v: boolean): void { setShowDate(AppPrefs.ctx(), v); }
  static getVisibleDays(): Set<number> { return getVisibleDays(AppPrefs.ctx()); }
  static setVisibleDays(v: Set<number>): void { setVisibleDays(AppPrefs.ctx(), v); }
  static isVertPunctReplace(): boolean { return isVertPunctReplace(AppPrefs.ctx()); }
  static setVertPunctReplace(v: boolean): void { setVertPunctReplace(AppPrefs.ctx(), v); }
  static isWidgetColorless(): boolean { return isWidgetColorless(AppPrefs.ctx()); }
  static setWidgetColorless(v: boolean): void { setWidgetColorless(AppPrefs.ctx(), v); }
  static isWidgetSeparator(): boolean { return isWidgetSeparator(AppPrefs.ctx()); }
  static setWidgetSeparator(v: boolean): void { setWidgetSeparator(AppPrefs.ctx(), v); }
  static isWeekUseAlias(): boolean { return isWeekUseAlias(AppPrefs.ctx()); }
  static setWeekUseAlias(v: boolean): void { setWeekUseAlias(AppPrefs.ctx(), v); }
  static isGridUseAlias(): boolean { return isGridUseAlias(AppPrefs.ctx()); }
  static setGridUseAlias(v: boolean): void { setGridUseAlias(AppPrefs.ctx(), v); }
  static isWidgetUseAlias(): boolean { return isWidgetUseAlias(AppPrefs.ctx()); }
  static setWidgetUseAlias(v: boolean): void { setWidgetUseAlias(AppPrefs.ctx(), v); }
  // 节假日灰显 — 对齐 Android AppPrefs 的同名静态入口
  static isHolidayGreyHoliday(): boolean { return isHolidayGreyHoliday(AppPrefs.ctx()); }
  static setHolidayGreyHoliday(v: boolean): void { setHolidayGreyHoliday(AppPrefs.ctx(), v); }
  static isHolidayGreyWeekend(): boolean { return isHolidayGreyWeekend(AppPrefs.ctx()); }
  static setHolidayGreyWeekend(v: boolean): void { setHolidayGreyWeekend(AppPrefs.ctx(), v); }
  static getHolidayStyle(): string { return getHolidayStyle(AppPrefs.ctx()); }
  static setHolidayStyle(v: string): void { setHolidayStyle(AppPrefs.ctx(), v); }
  static isHolidayIgnoreWorkday(): boolean { return isHolidayIgnoreWorkday(AppPrefs.ctx()); }
  static setHolidayIgnoreWorkday(v: boolean): void { setHolidayIgnoreWorkday(AppPrefs.ctx(), v); }
  static getStartView(): string { return getStartView(AppPrefs.ctx()); }
  static setStartView(v: string): void { setStartView(AppPrefs.ctx(), v); }
  static isShowViewSwitcher(): boolean { return isShowViewSwitcher(AppPrefs.ctx()); }
  static setShowViewSwitcher(v: boolean): void { setShowViewSwitcher(AppPrefs.ctx(), v); }

  // 冲突簇默认置顶 — JSON 地图 {clusterKey: layerRepId} (Android AppPrefs.kt:534-577 同款)
  static getConflictDefaultTop(): Map<string, number> { return getConflictDefaultTop(AppPrefs.ctx()); }
  static setConflictDefaultTop(v: Map<string, number>): void { setConflictDefaultTop(AppPrefs.ctx(), v); }
  static putConflictDefaultTop(clusterKey: string, layerRepId: number | null): void {
    putConflictDefaultTop(AppPrefs.ctx(), clusterKey, layerRepId);
  }

  // 最近忙碌日 — Android AppPrefs.kt:791-797 同款具名读写
  static isNearestBusyDay(): boolean { return isNearestBusyDay(AppPrefs.ctx()); }
  static setNearestBusyDay(v: boolean): void { setNearestBusyDay(AppPrefs.ctx(), v); }
}
// ─── 合并阶段补齐 (2026-11-30): 最近忙碌日 / 更新检查开关 读写层 ───
// Android 真源: util/AppPrefs.kt:791-797 (nearest_busy_day) / :136 (update_check_enabled)。
// 关闭忙碌日代理报告的「AppPrefs 缺口」: 写侧此前无导出函数可写该键。

export function isNearestBusyDay(context: Context): boolean {
  return readPref(context, KEY_NEAREST_BUSY_DAY, false);
}

export function setNearestBusyDay(context: Context, v: boolean): void {
  writePref(context, KEY_NEAREST_BUSY_DAY, v);
}

export function getNearestBusyDayTrigger(context: Context): string {
  return readPref(context, KEY_NEAREST_BUSY_DAY_TRIGGER, NEAREST_BUSY_DAY_TRIGGER_AFTER_CLASSES);
}

export function setNearestBusyDayTrigger(context: Context, v: string): void {
  writePref(context, KEY_NEAREST_BUSY_DAY_TRIGGER, v);
}

export function isNearestBusyDaySchedule(context: Context): boolean {
  return readPref(context, KEY_NEAREST_BUSY_DAY_SCHEDULE, true);
}

export function setNearestBusyDaySchedule(context: Context, v: boolean): void {
  writePref(context, KEY_NEAREST_BUSY_DAY_SCHEDULE, v);
}

export function isNearestBusyDayToday(context: Context): boolean {
  return readPref(context, KEY_NEAREST_BUSY_DAY_TODAY, true);
}

export function setNearestBusyDayToday(context: Context, v: boolean): void {
  writePref(context, KEY_NEAREST_BUSY_DAY_TODAY, v);
}

export function isNearestBusyDayWidgetToday(context: Context): boolean {
  return readPref(context, KEY_NEAREST_BUSY_DAY_WIDGET_TODAY, true);
}

export function setNearestBusyDayWidgetToday(context: Context, v: boolean): void {
  writePref(context, KEY_NEAREST_BUSY_DAY_WIDGET_TODAY, v);
}

export function isNearestBusyDayWidgetTwoDay(context: Context): boolean {
  return readPref(context, KEY_NEAREST_BUSY_DAY_WIDGET_TWODAY, true);
}

export function setNearestBusyDayWidgetTwoDay(context: Context, v: boolean): void {
  writePref(context, KEY_NEAREST_BUSY_DAY_WIDGET_TWODAY, v);
}

export function isNearestBusyDayWidgetWeekGrid(context: Context): boolean {
  return readPref(context, KEY_NEAREST_BUSY_DAY_WIDGET_WEEKGRID, true);
}

export function setNearestBusyDayWidgetWeekGrid(context: Context, v: boolean): void {
  writePref(context, KEY_NEAREST_BUSY_DAY_WIDGET_WEEKGRID, v);
}

export function isNearestBusyDayWidgetWeekList(context: Context): boolean {
  return readPref(context, KEY_NEAREST_BUSY_DAY_WIDGET_WEEKLIST, true);
}

export function setNearestBusyDayWidgetWeekList(context: Context, v: boolean): void {
  writePref(context, KEY_NEAREST_BUSY_DAY_WIDGET_WEEKLIST, v);
}

export function isUpdateCheckEnabled(context: Context): boolean {
  return readPref(context, KEY_UPDATE_CHECK_ENABLED, true);
}

export function setUpdateCheckEnabled(context: Context, v: boolean): void {
  writePref(context, KEY_UPDATE_CHECK_ENABLED, v);
}

// ─── 冲突簇默认置顶 (merge stage) — Android AppPrefs.kt:534-577 同款 ───
// KEY_CONFLICT_DEFAULT_TOP='conflict_default_top' 存 JSON 地图 {"day:startNode:step": layerRepId}。
// ArkTS 无索引签名, 解析用 Record<string, number> 官方模式。

export function getConflictDefaultTop(context: Context): Map<string, number> {
  const raw: string = readPref(context, KEY_CONFLICT_DEFAULT_TOP, '{}');
  const out: Map<string, number> = new Map<string, number>();
  try {
    const obj = JSON.parse(raw.length > 0 ? raw : '{}') as Record<string, number>;
    const keys: string[] = Object.keys(obj);
    for (let i = 0; i < keys.length; i++) {
      const v = obj[keys[i]];
      if (typeof v === 'number') {
        out.set(keys[i], v);
      }
    }
  } catch (e) {
    console.error('AppPrefs: getConflictDefaultTop parse failed');
  }
  return out;
}

export function setConflictDefaultTop(context: Context, map: Map<string, number>): void {
  let raw: string = '{';
  let first = true;
  map.forEach((v: number, k: string) => {
    if (!first) {
      raw += ',';
    }
    first = false;
    const esc: string = k.replace(/"/g, '\\"');
    raw += '"' + esc + '":' + v.toString();
  });
  raw += '}';
  writePref(context, KEY_CONFLICT_DEFAULT_TOP, raw);
  // 写入即广播 — Android AppPrefs.conflictDefaultTopFlow.collectAsState 的同帧刷新通道
  AppStorage.setOrCreate<number>(STORAGE_KEY_CONFLICT_TOP_VERSION, Date.now());
}

export function putConflictDefaultTop(context: Context, clusterKey: string, layerRepId: number | null): void {
  const current: Map<string, number> = getConflictDefaultTop(context);
  if (layerRepId === null) {
    current.delete(clusterKey);
  } else {
    current.set(clusterKey, layerRepId);
  }
  setConflictDefaultTop(context, current);
  // 显式选默认置顶 → 广播簇键, 网格侧同簇轮换态让位 (kt ScheduleScreen:565-572)
  AppStorage.setOrCreate<string>(STORAGE_KEY_CONFLICT_TOP_LAST, clusterKey);
}

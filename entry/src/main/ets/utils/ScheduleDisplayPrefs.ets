/**
 * ScheduleDisplayPrefs — 课表显示设置的偏好读写层
 *
 * 对齐 Android util/AppPrefs.kt 的「课表显示」一族偏好 (issue#8 缩放 + 网格/周视图细项 +
 * 冲突课程样式), 以及 ui/screen/mine/ScheduleDisplayGroups.kt 里对应的开关。
 *
 * 为什么不写在 utils/AppPrefs.ets 里:
 *   AppPrefs.ets 同时被课程别名 / 节假日 / 撤销等多个代理改动, 冲突面太大。
 *   本文件只做「读偏好 + 广播变更」, 键名常量直接复用 AppPrefs.ets 里已有的同名常量,
 *   两端偏好数据互通的口径不变 (键名与 Android 完全一致)。
 *
 * 默认值全部来自 Android util/AppPrefs.kt, 逐个对过:
 *   grid_scale                    1.0   (AppPrefs.kt:742-743, 读时 clamp 0.7~1.3)
 *   week_scale                    1.0   (AppPrefs.kt:815-816, 读时 clamp 0.7~1.3)
 *   grid_corner_ratio             1.0   (AppPrefs.kt:826-827, 读时 clamp 0.0~2.0)
 *   grid_sub_info                 "room"(AppPrefs.kt:458-463, 值域 room/teacher/none)
 *   grid_adaptive_height          false (AppPrefs.kt:758-759)
 *   grid_pinch_zoom               false (AppPrefs.kt:767-768, DEFAULT_GRID_PINCH_ZOOM=false)
 *   grid_show_separators          false (AppPrefs.kt:775-776, DEFAULT_GRID_SHOW_SEPARATORS=false)
 *   grid_long_break_spacing       false (AppPrefs.kt:783-784, DEFAULT_GRID_LONG_BREAK_SPACING=false)
 *   grid_row_scale                1.0   (AppPrefs.kt:807-808, 无 clamp)
 *   week_two_column               false (AppPrefs.kt:901-902)
 *   week_two_column_mode          "days"(AppPrefs.kt:909-910, 值域 days/balance)
 *   week_hide_empty_days          false (AppPrefs.kt:917-918)
 *   conflict_style                "rail"(AppPrefs.kt:473-474, 值域 stack/fold/rail)
 *   conflict_stack_inset          7     (AppPrefs.kt:484-491, CONFLICT_TOP_INSET_DEFAULT=7)
 *   conflict_rail_inset           7     (AppPrefs.kt:499-506, CONFLICT_TOP_INSET_DEFAULT=7)
 *   conflict_fold_size            16    (AppPrefs.kt:517-518, CONFLICT_FOLD_SIZE_DEFAULT=16)
 *
 * 广播机制:
 *   Android 用 AppPrefs.changeBus (SharedFlow) 通知订阅方重新 recompose。
 *   鸿蒙没有 Flow, 用 AppStorage 当「变更通知 + 值载体」: 写入即广播,
 *   渲染层用 @StorageProp 订阅。本文件提供两套入口:
 *     - 自由函数版 (带 context) — 设置页写入
 *     - AppStorage 键常量 — 渲染层订阅
 *   冷启动初值由 publishScheduleDisplayPrefs 发布 (调用方在 EntryAbility.onCreate 里补一次)。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import {
  KEY_GRID_ADAPTIVE_HEIGHT,
  KEY_GRID_CORNER_RATIO,
  KEY_GRID_LONG_BREAK_SPACING,
  KEY_GRID_PINCH_ZOOM,
  KEY_GRID_ROW_SCALE,
  KEY_GRID_SCALE,
  KEY_GRID_SHOW_SEPARATORS,
  KEY_GRID_SUB_INFO,
  KEY_WEEK_HIDE_EMPTY_DAYS,
  KEY_WEEK_SCALE,
  KEY_WEEK_TWO_COLUMN,
  KEY_WEEK_TWO_COLUMN_MODE,
  KEY_CONFLICT_STYLE,
  KEY_CONFLICT_STACK_INSET,
  KEY_CONFLICT_RAIL_INSET,
  KEY_CONFLICT_FOLD_SIZE,
  CONFLICT_TOP_INSET_DEFAULT,
  CONFLICT_FOLD_SIZE_DEFAULT
} from './AppPrefs';
import { PrefsMirror } from './PrefsMirror';

// ─── 键名常量 (与 Android AppPrefs.kt 逐字一致) ──────────────
export const GRID_SCALE_KEY: string = 'grid_scale';
export const WEEK_SCALE_KEY: string = 'week_scale';
export const GRID_CORNER_RATIO_KEY: string = 'grid_corner_ratio';
export const GRID_SUB_INFO_KEY: string = 'grid_sub_info';
export const GRID_ADAPTIVE_HEIGHT_KEY: string = 'grid_adaptive_height';
export const GRID_PINCH_ZOOM_KEY: string = 'grid_pinch_zoom';
export const GRID_SHOW_SEPARATORS_KEY: string = 'grid_show_separators';
export const GRID_LONG_BREAK_SPACING_KEY: string = 'grid_long_break_spacing';
export const GRID_ROW_SCALE_KEY: string = 'grid_row_scale';
export const WEEK_TWO_COLUMN_KEY: string = 'week_two_column';
export const WEEK_TWO_COLUMN_MODE_KEY: string = 'week_two_column_mode';
export const WEEK_HIDE_EMPTY_DAYS_KEY: string = 'week_hide_empty_days';
export const CONFLICT_STYLE_KEY: string = 'conflict_style';
export const CONFLICT_STACK_INSET_KEY: string = 'conflict_stack_inset';
export const CONFLICT_RAIL_INSET_KEY: string = 'conflict_rail_inset';
export const CONFLICT_FOLD_SIZE_KEY: string = 'conflict_fold_size';

// ─── 值域常量 (对齐 Android AppPrefs.kt 的 require / 范围) ───
/** 网格/周视图缩放量程 — 对齐 Android Slider range 0.7f..1.3f */
export const SCALE_MIN: number = 0.7;
export const SCALE_MAX: number = 1.3;
/** 圆角比例量程 — 对齐 Android Slider range 0f..2f */
export const CORNER_RATIO_MIN: number = 0;
export const CORNER_RATIO_MAX: number = 2;
/** 冲突叠层/竖轨让宽量程 — 对齐 Android CONFLICT_TOP_INSET_RANGE = 4f..20f */
export const CONFLICT_INSET_MIN: number = 4;
export const CONFLICT_INSET_MAX: number = 20;
/** 冲突折角幅度量程 — 对齐 Android CONFLICT_FOLD_SIZE_RANGE = 8f..28f */
export const CONFLICT_FOLD_SIZE_MIN: number = 8;
export const CONFLICT_FOLD_SIZE_MAX: number = 28;

/** 副信息档位 — 对齐 Android grid_sub_info 的 room/teacher/none */
export const GRID_SUB_INFO_ROOM: string = 'room';
export const GRID_SUB_INFO_TEACHER: string = 'teacher';
export const GRID_SUB_INFO_NONE: string = 'none';

/** 冲突样式档位 — 对齐 Android conflict_style 的 stack/fold/rail */
export const CONFLICT_STYLE_STACK: string = 'stack';
export const CONFLICT_STYLE_FOLD: string = 'fold';
export const CONFLICT_STYLE_RAIL: string = 'rail';

/** 两栏模式 — 对齐 Android week_two_column_mode 的 days/balance */
export const TWO_COLUMN_MODE_DAYS: string = 'days';
export const TWO_COLUMN_MODE_BALANCE: string = 'balance';

// ─── AppStorage 广播键 ────────────────────────────────────
// 渲染层用 @StorageProp 订阅这些键, 设置页一改即刻重渲染。
// 命名沿用仓库既有习惯 (sleepy_ 前缀), 与偏好文件里的键名分开。
export const STORAGE_KEY_GRID_SCALE: string = 'sleepy_grid_scale';
export const STORAGE_KEY_WEEK_SCALE: string = 'sleepy_week_scale';
export const STORAGE_KEY_GRID_CORNER_RATIO: string = 'sleepy_grid_corner_ratio';
export const STORAGE_KEY_GRID_SUB_INFO: string = 'sleepy_grid_sub_info';
export const STORAGE_KEY_GRID_ADAPTIVE_HEIGHT: string = 'sleepy_grid_adaptive_height';
export const STORAGE_KEY_GRID_PINCH_ZOOM: string = 'sleepy_grid_pinch_zoom';
export const STORAGE_KEY_GRID_SHOW_SEPARATORS: string = 'sleepy_grid_show_separators';
export const STORAGE_KEY_GRID_LONG_BREAK_SPACING: string = 'sleepy_grid_long_break_spacing';
export const STORAGE_KEY_GRID_ROW_SCALE: string = 'sleepy_grid_row_scale';
export const STORAGE_KEY_WEEK_TWO_COLUMN: string = 'sleepy_week_two_column';
export const STORAGE_KEY_WEEK_TWO_COLUMN_MODE: string = 'sleepy_week_two_column_mode';
export const STORAGE_KEY_WEEK_HIDE_EMPTY_DAYS: string = 'sleepy_week_hide_empty_days';
export const STORAGE_KEY_CONFLICT_STYLE: string = 'sleepy_conflict_style';
export const STORAGE_KEY_CONFLICT_STACK_INSET: string = 'sleepy_conflict_stack_inset';
export const STORAGE_KEY_CONFLICT_RAIL_INSET: string = 'sleepy_conflict_rail_inset';
export const STORAGE_KEY_CONFLICT_FOLD_SIZE: string = 'sleepy_conflict_fold_size';

// ─── 底层读写 ────────────────────────────────────────────

const FILE: string = 'sleepy_prefs';

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: FILE });
  } catch (_) {
    console.error('ScheduleDisplayPrefs: getPreferencesSync failed', _);
    return undefined;
  }
}

function readPref<T>(context: Context, key: string, fallback: T): T {
  const prefs = getPrefs(context);
  if (prefs) {
    try {
      const value = prefs.getSync(key, fallback as preferences.ValueType);
      return PrefsMirror.resolve<T>(FILE, key, (value as T) ?? fallback, fallback);
    } catch (_) {
      console.error('ScheduleDisplayPrefs: readPref failed', key);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(FILE, key);
  return mirrored !== undefined ? (mirrored as T) : fallback;
}

function writePref(context: Context, key: string, value: preferences.ValueType): void {
  PrefsMirror.set(FILE, key, value);
  const prefs = getPrefs(context);
  if (!prefs) return;
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (_) {
    console.error('ScheduleDisplayPrefs: writePref failed', _, key);
  }
}

/** 夹到 [min, max] — 对齐 Android coerceIn 的降级口径 (越界值夹住而不是丢弃) */
function clamp(v: number, min: number, max: number): number {
  if (v < min) return min;
  if (v > max) return max;
  return v;
}

// ─── 缩放系 (issue#8) ─────────────────────────────────────

/**
 * 网格视图整体缩放系数 — 对齐 Android AppPrefs.getGridScale(ctx)。
 * 读时 clamp 0.7~1.3 (Android getGridScale 同样 coerceIn)。
 */
export function getGridScale(context: Context): number {
  const v: number = readPref(context, KEY_GRID_SCALE, 1.0);
  return clamp(v, SCALE_MIN, SCALE_MAX);
}

/** 设置网格缩放 — 对齐 Android AppPrefs.setGridScale(ctx, v)。写前 clamp, 同 Android。 */
export function setGridScale(context: Context, v: number): void {
  const clamped: number = clamp(v, SCALE_MIN, SCALE_MAX);
  writePref(context, KEY_GRID_SCALE, clamped);
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_SCALE, clamped);
}

/** 周视图整体缩放系数 — 对齐 Android AppPrefs.getWeekScale(ctx)。clamp 0.7~1.3。 */
export function getWeekScale(context: Context): number {
  const v: number = readPref(context, KEY_WEEK_SCALE, 1.0);
  return clamp(v, SCALE_MIN, SCALE_MAX);
}

/** 设置周视图缩放 — 对齐 Android AppPrefs.setWeekScale(ctx, v)。 */
export function setWeekScale(context: Context, v: number): void {
  const clamped: number = clamp(v, SCALE_MIN, SCALE_MAX);
  writePref(context, KEY_WEEK_SCALE, clamped);
  AppStorage.setOrCreate<number>(STORAGE_KEY_WEEK_SCALE, clamped);
}

/**
 * 圆角比例系数 — 对齐 Android AppPrefs.getGridCornerRatio(ctx)。clamp 0.0~2.0。
 * 0 = 直角, 1 = 默认, 2 = 超圆。网格与周视图共用一个值 (同 Android)。
 */
export function getGridCornerRatio(context: Context): number {
  const v: number = readPref(context, KEY_GRID_CORNER_RATIO, 1.0);
  return clamp(v, CORNER_RATIO_MIN, CORNER_RATIO_MAX);
}

/** 设置圆角比例 — 对齐 Android AppPrefs.setGridCornerRatio(ctx, v)。 */
export function setGridCornerRatio(context: Context, v: number): void {
  const clamped: number = clamp(v, CORNER_RATIO_MIN, CORNER_RATIO_MAX);
  writePref(context, KEY_GRID_CORNER_RATIO, clamped);
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_CORNER_RATIO, clamped);
}

// ─── 网格卡片副信息 (教室 / 教师 / 不显示) ─────────────────

/**
 * 网格卡片副信息档位 — 对齐 Android AppPrefs.getGridSubInfo(ctx)。
 * 非法值回落 "room" (Android setGridSubInfo 用 require 抛异常, 鸿蒙端降级为不写)。
 */
export function getGridSubInfo(context: Context): string {
  const v: string = readPref(context, KEY_GRID_SUB_INFO, GRID_SUB_INFO_ROOM);
  if (v === GRID_SUB_INFO_ROOM || v === GRID_SUB_INFO_TEACHER || v === GRID_SUB_INFO_NONE) {
    return v;
  }
  return GRID_SUB_INFO_ROOM;
}

/** 设置网格卡片副信息 — 对齐 Android AppPrefs.setGridSubInfo(ctx, value)。 */
export function setGridSubInfo(context: Context, value: string): void {
  if (value !== GRID_SUB_INFO_ROOM && value !== GRID_SUB_INFO_TEACHER && value !== GRID_SUB_INFO_NONE) {
    console.warn('ScheduleDisplayPrefs: setGridSubInfo 忽略非法值 ' + value);
    return;
  }
  writePref(context, KEY_GRID_SUB_INFO, value);
  AppStorage.setOrCreate<string>(STORAGE_KEY_GRID_SUB_INFO, value);
}

// ─── 网格实验室开关 ──────────────────────────────────────

/** 网格自适应行高 — 对齐 Android AppPrefs.isGridAdaptiveHeight(ctx)。默认 false。 */
export function isGridAdaptiveHeight(context: Context): boolean {
  return readPref(context, KEY_GRID_ADAPTIVE_HEIGHT, false);
}

/** 设置网格自适应行高 — 对齐 Android AppPrefs.setGridAdaptiveHeight(ctx, v)。 */
export function setGridAdaptiveHeight(context: Context, v: boolean): void {
  writePref(context, KEY_GRID_ADAPTIVE_HEIGHT, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_ADAPTIVE_HEIGHT, v);
}

/** 网格双指缩放 — 对齐 Android AppPrefs.isGridPinchZoom(ctx)。默认 false。 */
export function isGridPinchZoom(context: Context): boolean {
  return readPref(context, KEY_GRID_PINCH_ZOOM, false);
}

/** 设置网格双指缩放 — 对齐 Android AppPrefs.setGridPinchZoom(ctx, v)。 */
export function setGridPinchZoom(context: Context, v: boolean): void {
  writePref(context, KEY_GRID_PINCH_ZOOM, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_PINCH_ZOOM, v);
}

/** 网格显示分隔线 — 对齐 Android AppPrefs.isGridShowSeparators(ctx)。默认 false。 */
export function isGridShowSeparators(context: Context): boolean {
  return readPref(context, KEY_GRID_SHOW_SEPARATORS, false);
}

/** 设置网格显示分隔线 — 对齐 Android AppPrefs.setGridShowSeparators(ctx, v)。 */
export function setGridShowSeparators(context: Context, v: boolean): void {
  writePref(context, KEY_GRID_SHOW_SEPARATORS, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_SHOW_SEPARATORS, v);
}

/** 网格长课间留白 — 对齐 Android AppPrefs.isGridLongBreakSpacing(ctx)。默认 false。 */
export function isGridLongBreakSpacing(context: Context): boolean {
  return readPref(context, KEY_GRID_LONG_BREAK_SPACING, false);
}

/** 设置网格长课间留白 — 对齐 Android AppPrefs.setGridLongBreakSpacing(ctx, v)。 */
export function setGridLongBreakSpacing(context: Context, v: boolean): void {
  writePref(context, KEY_GRID_LONG_BREAK_SPACING, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_LONG_BREAK_SPACING, v);
}

/**
 * 双指缩放确认后的行高比例 — 对齐 Android AppPrefs.getGridRowScale(ctx)。
 * Android 不做 clamp (读写都是裸 Float), 这里照抄不夹。
 */
export function getGridRowScale(context: Context): number {
  return readPref(context, KEY_GRID_ROW_SCALE, 1.0);
}

/** 设置行高比例 — 对齐 Android AppPrefs.setGridRowScale(ctx, v)。 */
export function setGridRowScale(context: Context, v: number): void {
  writePref(context, KEY_GRID_ROW_SCALE, v);
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_ROW_SCALE, v);
}

// ─── 周视图两栏 / 隐藏无课日 ──────────────────────────────

/** 周视图两栏 — 对齐 Android AppPrefs.isWeekTwoColumn(ctx)。默认 false。 */
export function isWeekTwoColumn(context: Context): boolean {
  return readPref(context, KEY_WEEK_TWO_COLUMN, false);
}

/** 设置周视图两栏 — 对齐 Android AppPrefs.setWeekTwoColumn(ctx, v)。 */
export function setWeekTwoColumn(context: Context, v: boolean): void {
  writePref(context, KEY_WEEK_TWO_COLUMN, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WEEK_TWO_COLUMN, v);
}

/**
 * 两栏模式 — 对齐 Android AppPrefs.getWeekTwoColumnMode(ctx)。
 * "days" = 按天对半分, "balance" = 按课程数动态平衡。默认 "days"。
 */
export function getWeekTwoColumnMode(context: Context): string {
  const v: string = readPref(context, KEY_WEEK_TWO_COLUMN_MODE, TWO_COLUMN_MODE_DAYS);
  if (v === TWO_COLUMN_MODE_DAYS || v === TWO_COLUMN_MODE_BALANCE) {
    return v;
  }
  return TWO_COLUMN_MODE_DAYS;
}

/** 设置两栏模式 — 对齐 Android AppPrefs.setWeekTwoColumnMode(ctx, v)。 */
export function setWeekTwoColumnMode(context: Context, value: string): void {
  const v: string = value === TWO_COLUMN_MODE_BALANCE ? TWO_COLUMN_MODE_BALANCE : TWO_COLUMN_MODE_DAYS;
  writePref(context, KEY_WEEK_TWO_COLUMN_MODE, v);
  AppStorage.setOrCreate<string>(STORAGE_KEY_WEEK_TWO_COLUMN_MODE, v);
}

/** 周视图隐藏无课日 — 对齐 Android AppPrefs.isWeekHideEmptyDays(ctx)。默认 false。 */
export function isWeekHideEmptyDays(context: Context): boolean {
  return readPref(context, KEY_WEEK_HIDE_EMPTY_DAYS, false);
}

/** 设置周视图隐藏无课日 — 对齐 Android AppPrefs.setWeekHideEmptyDays(ctx, v)。 */
export function setWeekHideEmptyDays(context: Context, v: boolean): void {
  writePref(context, KEY_WEEK_HIDE_EMPTY_DAYS, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WEEK_HIDE_EMPTY_DAYS, v);
}

// ─── 冲突课程样式 ────────────────────────────────────────

/**
 * 冲突课程样式 — 对齐 Android AppPrefs.getConflictStyle(ctx)。
 * "stack" = 叠层偏移, "fold" = 折角揭示, "rail" = 顶卡收窄。默认 "rail"。
 */
export function getConflictStyle(context: Context): string {
  const v: string = readPref(context, KEY_CONFLICT_STYLE, CONFLICT_STYLE_RAIL);
  if (v === CONFLICT_STYLE_STACK || v === CONFLICT_STYLE_FOLD || v === CONFLICT_STYLE_RAIL) {
    return v;
  }
  return CONFLICT_STYLE_RAIL;
}

/** 设置冲突课程样式 — 对齐 Android AppPrefs.setConflictStyle(ctx, value)。 */
export function setConflictStyle(context: Context, value: string): void {
  if (value !== CONFLICT_STYLE_STACK && value !== CONFLICT_STYLE_FOLD && value !== CONFLICT_STYLE_RAIL) {
    console.warn('ScheduleDisplayPrefs: setConflictStyle 忽略非法值 ' + value);
    return;
  }
  writePref(context, KEY_CONFLICT_STYLE, value);
  AppStorage.setOrCreate<string>(STORAGE_KEY_CONFLICT_STYLE, value);
}

/**
 * 冲突叠层让宽 (dp) — 对齐 Android AppPrefs.getConflictStackInset(ctx)。
 * Android 首次读取时从旧共用键 conflict_top_inset 迁移一次, 缺省 7dp。
 */
export function getConflictStackInset(context: Context): number {
  const legacy: number = readPref(context, 'conflict_top_inset', CONFLICT_TOP_INSET_DEFAULT);
  const v: number = readPref(context, KEY_CONFLICT_STACK_INSET, legacy);
  return v;
}

/** 设置冲突叠层让宽 — 对齐 Android AppPrefs.setConflictStackInset(ctx, value)。 */
export function setConflictStackInset(context: Context, value: number): void {
  writePref(context, KEY_CONFLICT_STACK_INSET, value);
  AppStorage.setOrCreate<number>(STORAGE_KEY_CONFLICT_STACK_INSET, value);
}

/**
 * 冲突竖轨让宽 (dp) — 对齐 Android AppPrefs.getConflictRailInset(ctx)。
 * 同样有旧键迁移, 缺省 7dp。
 */
export function getConflictRailInset(context: Context): number {
  const legacy: number = readPref(context, 'conflict_top_inset', CONFLICT_TOP_INSET_DEFAULT);
  const v: number = readPref(context, KEY_CONFLICT_RAIL_INSET, legacy);
  return v;
}

/** 设置冲突竖轨让宽 — 对齐 Android AppPrefs.setConflictRailInset(ctx, value)。 */
export function setConflictRailInset(context: Context, value: number): void {
  writePref(context, KEY_CONFLICT_RAIL_INSET, value);
  AppStorage.setOrCreate<number>(STORAGE_KEY_CONFLICT_RAIL_INSET, value);
}

/**
 * 冲突折角幅度 (dp) — 对齐 Android AppPrefs.getConflictFoldSize(ctx)。
 * 折痕直角边长, 视觉符号与命中区共用同一真值。默认 16dp。
 */
export function getConflictFoldSize(context: Context): number {
  const v: number = readPref(context, KEY_CONFLICT_FOLD_SIZE, CONFLICT_FOLD_SIZE_DEFAULT);
  return v;
}

/** 设置冲突折角幅度 — 对齐 Android AppPrefs.setConflictFoldSize(ctx, value)。 */
export function setConflictFoldSize(context: Context, value: number): void {
  writePref(context, KEY_CONFLICT_FOLD_SIZE, value);
  AppStorage.setOrCreate<number>(STORAGE_KEY_CONFLICT_FOLD_SIZE, value);
}

// ─── 冷启动发布 ──────────────────────────────────────────

/**
 * 把这批偏好发布到 AppStorage — 必须在首个页面 build 前调用 (EntryAbility.onCreate),
 * 否则 @StorageProp 订阅者拿不到初值。
 * 写入路径 (各个 setXxx) 已自带发布, 这里只负责冷启动时补一次初值。
 */
export function publishScheduleDisplayPrefs(context: Context): void {
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_SCALE, getGridScale(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_WEEK_SCALE, getWeekScale(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_CORNER_RATIO, getGridCornerRatio(context));
  AppStorage.setOrCreate<string>(STORAGE_KEY_GRID_SUB_INFO, getGridSubInfo(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_ADAPTIVE_HEIGHT, isGridAdaptiveHeight(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_PINCH_ZOOM, isGridPinchZoom(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_SHOW_SEPARATORS, isGridShowSeparators(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_LONG_BREAK_SPACING, isGridLongBreakSpacing(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_ROW_SCALE, getGridRowScale(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WEEK_TWO_COLUMN, isWeekTwoColumn(context));
  AppStorage.setOrCreate<string>(STORAGE_KEY_WEEK_TWO_COLUMN_MODE, getWeekTwoColumnMode(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_WEEK_HIDE_EMPTY_DAYS, isWeekHideEmptyDays(context));
  AppStorage.setOrCreate<string>(STORAGE_KEY_CONFLICT_STYLE, getConflictStyle(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_CONFLICT_STACK_INSET, getConflictStackInset(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_CONFLICT_RAIL_INSET, getConflictRailInset(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_CONFLICT_FOLD_SIZE, getConflictFoldSize(context));
}

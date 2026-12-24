/**
 * TodayWidgetAppearance — 小组件外观配置 (透明度/课程小色标/剩余课程胶囊/背景底色)。
 *
 * Android 真源 (worktree /tmp/parity/android-main @ b356e2349, Sleepy v1.1.0):
 *   widget/TodayWidgetAppearance.kt — data class + TodayWidgetAppearanceCore + TodayWidgetAppearanceStore。
 * 语义 1:1:
 *   - opacity 0..100 默认 100; courseColorMarker 默认 false;
 *     showRemainingCourseCapsule 默认 true; backgroundColorHex 默认 null。
 *   - backgroundAlpha = (255 * opacity + 50) / 100 (四舍五入, 0..100 钳制)。
 *   - Core 纯函数: parseHexRgb / formatRgbHex / normalizeHex / blendRgb /
 *     parseCustomColors / serializeCustomColors / addCustomColor / removeCustomColor。
 *   - Store 键名与 Android 一致: preferences 域 "widget_today_appearance",
 *     键 = id 字符串 (opacity)、course_marker_$id、remaining_capsule_$id、
 *     bg_color_$id、custom_bg_colors。鸿蒙 id = formId 字符串 (Form Kit 无 int widgetId)。
 *   - 载体与 WidgetBindingPrefs 同套路: preferences.getPreferencesSync + getSync/putSync/flush。
 */
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { CourseEntity, DEFAULT_TIME_JSON, courseTimeString } from '../model/ScheduleData';
import * as CourseColorUtil from '../utils/CourseColorUtil';
import {
  WidgetScheme, resolveSchemePublic, WidgetColorContext, widgetCourseColor,
  widgetCourseTimeText, dayOfWeek, formatDate, shortDate, localizedDay, STR
} from './WidgetData';
import {
  window as fixedWindow, WindowEntry, WindowResult, WindowStatus, WindowMode,
  FOOTER_H_DP, parseClockRange
} from './FixedWindowCore';
import { weekLaneRows, WeekLaneRow } from '../components/ConflictLayout';
import { displayNameOf } from '../utils/CourseDisplayUtil';
import { PrefsMirror } from '../utils/PrefsMirror';

/** 外观数据 — Android data class TodayWidgetAppearance 同构 */
export class TodayWidgetAppearance {
  opacity: number = 100;
  courseColorMarker: boolean = false;
  showRemainingCourseCapsule: boolean = true;
  backgroundColorHex: string | null = null;

  constructor(opacity: number = 100, courseColorMarker: boolean = false,
    showRemainingCourseCapsule: boolean = true, backgroundColorHex: string | null = null) {
    this.opacity = opacity;
    this.courseColorMarker = courseColorMarker;
    this.showRemainingCourseCapsule = showRemainingCourseCapsule;
    this.backgroundColorHex = backgroundColorHex;
  }
}

function clampInt(v: number, lo: number, hi: number): number {
  return Math.min(Math.max(Math.trunc(v), lo), hi);
}

/** backgroundAlpha — Android TodayWidgetAppearance.backgroundAlpha: (255*opacity+50)/100 */
export function appearanceBackgroundAlpha(opacity: number): number {
  return Math.trunc((255 * clampInt(opacity, 0, 100) + 50) / 100);
}

/** Kotlin String.format("%02X", byte) 同义 */
function hex2(v: number): string {
  const s: string = (v & 0xFF).toString(16).toUpperCase();
  return s.length < 2 ? `0${s}` : s;
}

/** 32 位 ARGB int → "#AARRGGBB" (不透明时 alpha=FF) */
export function argbToHex(argb: number): string {
  return `#${hex2((argb >>> 24) & 0xFF)}${hex2((argb >>> 16) & 0xFF)}${hex2((argb >>> 8) & 0xFF)}${hex2(argb & 0xFF)}`;
}

/** "#AARRGGBB"/"#RRGGBB" → "#RRGGBB" (去 alpha, 大写); 非法输入回退 fallback */
export function stripAlphaHex(hex: string, fallback: string): string {
  const rgb: number | null = TodayWidgetAppearanceCore.parseHexRgb(hex);
  if (rgb === null) { return fallback; }
  return TodayWidgetAppearanceCore.formatRgbHex(rgb);
}

/** int 通道叠 alpha (0..255) — Android applyAlpha(color, alpha): (alpha shl 24) or (color and 0xFFFFFF) */
export function applyAlphaArgb(argb: number, alpha: number): number {
  return (((alpha & 0xFF) << 24) | (argb & 0xFFFFFF)) >>> 0;
}

/** hex 叠 alpha → "#AARRGGBB"; alpha>=255 时保留 "#RRGGBB" (不透明, 与原串等价) */
export function applyAlphaHex(hex: string, alpha: number, fallback: string): string {
  const rgb: number | null = TodayWidgetAppearanceCore.parseHexRgb(hex);
  if (rgb === null) { return fallback; }
  if (alpha >= 255) { return TodayWidgetAppearanceCore.formatRgbHex(rgb); }
  return argbToHex(applyAlphaArgb(rgb, clampInt(alpha, 0, 255)));
}

/** 纯函数域 — Android TodayWidgetAppearanceCore 1:1 (JVM/VM 可测) */
export class TodayWidgetAppearanceCore {
  static readonly MAX_CUSTOM_COLORS: number = 12;

  static readonly PRESET_BACKGROUND_HEXES: string[] = [
    '#FFF6EC',
    '#E3EDF7',
    '#E4EFE4',
    '#262A30',
    '#141619'
  ];

  /** 解析 #RRGGBB / #AARRGGBB → 不透明 ARGB int; 非法 → null (Android parseHexRgb) */
  static parseHexRgb(hex: string | null): number | null {
    if (hex === null || hex === undefined) { return null; }
    const s: string = hex.trim();
    if (!s.startsWith('#') || (s.length !== 7 && s.length !== 9)) { return null; }
    const body: string = s.substring(1);
    // ArkTS 禁 regex 字面量 — 逐字符十六进制校验 (Kotlin toLongOrNull(16) 同义)
    const hexDigits: string = '0123456789abcdefABCDEF';
    for (let i = 0; i < body.length; i++) {
      if (hexDigits.indexOf(body.charAt(i)) < 0) { return null; }
    }
    const parsed: number = parseInt(body, 16);
    if (!Number.isFinite(parsed)) { return null; }
    const rgb: number = parsed & 0xFFFFFF;
    return (0xFF000000 | rgb) >>> 0;
  }

  /** 任意 ARGB int → 大写 "#RRGGBB" (Android formatRgbHex: String.format("#%06X", argb and 0xFFFFFF)) */
  static formatRgbHex(argb: number): string {
    const s: string = (argb & 0xFFFFFF).toString(16).toUpperCase();
    return `#${'000000'.substring(s.length)}${s}`;
  }

  /** 归一化为 "#RRGGBB"; 非法/空白 → null (Android normalizeHex) */
  static normalizeHex(hex: string | null): string | null {
    const parsed: number | null = TodayWidgetAppearanceCore.parseHexRgb(hex);
    if (parsed === null) { return null; }
    return TodayWidgetAppearanceCore.formatRgbHex(parsed);
  }

  /** RGB 线性插值 (强制不透明) — Android blendRgb: roundToInt + coerceIn(0,255), ratio 钳 0..1 */
  static blendRgb(fromArgb: number, toArgb: number, ratio: number): number {
    const t: number = Math.fround(Math.min(Math.max(Math.fround(ratio), 0), 1));
    const inv: number = Math.fround(1 - t);
    const chan = (shift: number): number => {
      const from: number = (fromArgb >>> shift) & 0xFF;
      const to: number = (toArgb >>> shift) & 0xFF;
      const mixed: number = Math.round(Math.fround(Math.fround(from * inv) + Math.fround(to * t)));
      return Math.min(Math.max(mixed, 0), 255);
    };
    const r: number = chan(16);
    const g: number = chan(8);
    const b: number = chan(0);
    return (0xFF000000 | (r << 16) | (g << 8) | b) >>> 0;
  }

  /** 逗号串 → 归一化去重色单 (上限 12) — Android parseCustomColors */
  static parseCustomColors(raw: string | null): string[] {
    if (raw === null || raw === undefined || raw.trim() === '') { return []; }
    const out: string[] = [];
    for (const part of raw.split(',')) {
      const normalized: string | null = TodayWidgetAppearanceCore.normalizeHex(part);
      if (normalized !== null && out.indexOf(normalized) < 0) { out.push(normalized); }
    }
    return out.slice(0, TodayWidgetAppearanceCore.MAX_CUSTOM_COLORS);
  }

  /** 色单 → 逗号串 (归一化去重, 上限 12) — Android serializeCustomColors */
  static serializeCustomColors(colors: string[]): string {
    const out: string[] = [];
    for (const color of colors) {
      const normalized: string | null = TodayWidgetAppearanceCore.normalizeHex(color);
      if (normalized !== null && out.indexOf(normalized) < 0) { out.push(normalized); }
    }
    return out.slice(0, TodayWidgetAppearanceCore.MAX_CUSTOM_COLORS).join(',');
  }

  /** 追加自定义色 — Android addCustomColor: 去重、排除预设、takeLast(12) */
  static addCustomColor(existing: string[], hex: string): string[] {
    const normalized: string | null = TodayWidgetAppearanceCore.normalizeHex(hex);
    if (normalized === null) { return existing; }
    if (existing.indexOf(normalized) >= 0
      || TodayWidgetAppearanceCore.PRESET_BACKGROUND_HEXES.indexOf(normalized) >= 0) {
      return existing;
    }
    const merged: string[] = existing.slice();
    merged.push(normalized);
    return merged.slice(-TodayWidgetAppearanceCore.MAX_CUSTOM_COLORS);
  }

  /** 移除自定义色 — Android removeCustomColor: 忽略大小写匹配 */
  static removeCustomColor(existing: string[], hex: string): string[] {
    const normalized: string | null = TodayWidgetAppearanceCore.normalizeHex(hex);
    if (normalized === null) { return existing; }
    return existing.filter((color: string): boolean => color.toUpperCase() !== normalized.toUpperCase());
  }
}

/** Android TodayWidgetAppearanceStore 的 preferences 域名 */
export const APPEARANCE_PREFS_NAME: string = 'widget_today_appearance';
/** Android KEY_CUSTOM_COLORS */
export const KEY_CUSTOM_COLORS: string = 'custom_bg_colors';
/** Android per-id 键前缀 (opacity 键 = id 字符串本身, 无前缀) */
export const KEY_COURSE_MARKER_PREFIX: string = 'course_marker_';
export const KEY_REMAINING_CAPSULE_PREFIX: string = 'remaining_capsule_';
export const KEY_BG_COLOR_PREFIX: string = 'bg_color_';

function appearancePrefs(context: Context): preferences.Preferences | null {
  try {
    return preferences.getPreferencesSync(context, { name: APPEARANCE_PREFS_NAME });
  } catch (e) {
    console.error('TodayWidgetAppearance: getPreferencesSync failed', e);
    return null;
  }
}

/** Store — Android TodayWidgetAppearanceStore 1:1 (id = formId 字符串) */
export class TodayWidgetAppearanceStore {
  static read(context: Context, id: string): TodayWidgetAppearance {
    const result: TodayWidgetAppearance = new TodayWidgetAppearance();
    const prefs: preferences.Preferences | null = appearancePrefs(context);
    try {
      const opacityRaw: number = prefs !== null ? Number(prefs.getSync(id, 100)) : 100;
      result.opacity = clampInt(PrefsMirror.resolve<number>(APPEARANCE_PREFS_NAME, id, opacityRaw, 100), 0, 100);
      const markerRaw: boolean = prefs !== null ? prefs.getSync(KEY_COURSE_MARKER_PREFIX + id, false) as boolean : false;
      result.courseColorMarker = PrefsMirror.resolve<boolean>(APPEARANCE_PREFS_NAME, KEY_COURSE_MARKER_PREFIX + id, markerRaw, false) === true;
      const capsuleRaw: boolean = prefs !== null ? prefs.getSync(KEY_REMAINING_CAPSULE_PREFIX + id, true) as boolean : true;
      result.showRemainingCourseCapsule = PrefsMirror.resolve<boolean>(APPEARANCE_PREFS_NAME, KEY_REMAINING_CAPSULE_PREFIX + id, capsuleRaw, true) !== false;
      const bgRaw: string = prefs !== null ? prefs.getSync(KEY_BG_COLOR_PREFIX + id, '') as string : '';
      const rawBg: string = PrefsMirror.resolve<string>(APPEARANCE_PREFS_NAME, KEY_BG_COLOR_PREFIX + id, bgRaw, '');
      result.backgroundColorHex = TodayWidgetAppearanceCore.normalizeHex(rawBg === '' ? null : rawBg);
    } catch (e) {
      console.error('TodayWidgetAppearance: read failed', e);
    }
    return result;
  }

  static write(context: Context, id: string, appearance: TodayWidgetAppearance): void {
    const normalizedBg: string | null = TodayWidgetAppearanceCore.normalizeHex(appearance.backgroundColorHex);
    PrefsMirror.set(APPEARANCE_PREFS_NAME, id, clampInt(appearance.opacity, 0, 100));
    PrefsMirror.set(APPEARANCE_PREFS_NAME, KEY_COURSE_MARKER_PREFIX + id, appearance.courseColorMarker);
    PrefsMirror.set(APPEARANCE_PREFS_NAME, KEY_REMAINING_CAPSULE_PREFIX + id, appearance.showRemainingCourseCapsule);
    if (normalizedBg === null) {
      PrefsMirror.delete(APPEARANCE_PREFS_NAME, KEY_BG_COLOR_PREFIX + id);
    } else {
      PrefsMirror.set(APPEARANCE_PREFS_NAME, KEY_BG_COLOR_PREFIX + id, normalizedBg);
    }
    const prefs: preferences.Preferences | null = appearancePrefs(context);
    if (prefs === null) { return; }
    try {
      prefs.putSync(id, clampInt(appearance.opacity, 0, 100));
      prefs.putSync(KEY_COURSE_MARKER_PREFIX + id, appearance.courseColorMarker);
      prefs.putSync(KEY_REMAINING_CAPSULE_PREFIX + id, appearance.showRemainingCourseCapsule);
      if (normalizedBg === null) {
        if (prefs.hasSync(KEY_BG_COLOR_PREFIX + id)) { prefs.deleteSync(KEY_BG_COLOR_PREFIX + id); }
      } else {
        prefs.putSync(KEY_BG_COLOR_PREFIX + id, normalizedBg);
      }
      prefs.flush();
    } catch (e) {
      console.error('TodayWidgetAppearance: write failed', e);
    }
  }

  static remove(context: Context, id: string): void {
    PrefsMirror.delete(APPEARANCE_PREFS_NAME, id);
    PrefsMirror.delete(APPEARANCE_PREFS_NAME, KEY_COURSE_MARKER_PREFIX + id);
    PrefsMirror.delete(APPEARANCE_PREFS_NAME, KEY_REMAINING_CAPSULE_PREFIX + id);
    PrefsMirror.delete(APPEARANCE_PREFS_NAME, KEY_BG_COLOR_PREFIX + id);
    const prefs: preferences.Preferences | null = appearancePrefs(context);
    if (prefs === null) { return; }
    try {
      prefs.deleteSync(id);
      prefs.deleteSync(KEY_COURSE_MARKER_PREFIX + id);
      prefs.deleteSync(KEY_REMAINING_CAPSULE_PREFIX + id);
      prefs.deleteSync(KEY_BG_COLOR_PREFIX + id);
      prefs.flush();
    } catch (e) {
      console.error('TodayWidgetAppearance: remove failed', e);
    }
  }

  static readCustomColors(context: Context): string[] {
    const prefs: preferences.Preferences | null = appearancePrefs(context);
    try {
      const nativeRaw: string = prefs !== null ? prefs.getSync(KEY_CUSTOM_COLORS, '') as string : '';
      const raw: string = PrefsMirror.resolve<string>(APPEARANCE_PREFS_NAME, KEY_CUSTOM_COLORS, nativeRaw, '');
      return TodayWidgetAppearanceCore.parseCustomColors(raw === '' ? null : raw);
    } catch (e) {
      console.error('TodayWidgetAppearance: readCustomColors failed', e);
      return [];
    }
  }

  static addCustomColor(context: Context, hex: string): string[] {
    const updated: string[] = TodayWidgetAppearanceCore.addCustomColor(
      TodayWidgetAppearanceStore.readCustomColors(context), hex);
    TodayWidgetAppearanceStore.writeCustomColors(context, updated);
    return updated;
  }

  static removeCustomColor(context: Context, hex: string): string[] {
    const updated: string[] = TodayWidgetAppearanceCore.removeCustomColor(
      TodayWidgetAppearanceStore.readCustomColors(context), hex);
    TodayWidgetAppearanceStore.writeCustomColors(context, updated);
    return updated;
  }

  private static writeCustomColors(context: Context, colors: string[]): void {
    PrefsMirror.set(APPEARANCE_PREFS_NAME, KEY_CUSTOM_COLORS, TodayWidgetAppearanceCore.serializeCustomColors(colors));
    const prefs: preferences.Preferences | null = appearancePrefs(context);
    if (prefs === null) { return; }
    try {
      prefs.putSync(KEY_CUSTOM_COLORS, TodayWidgetAppearanceCore.serializeCustomColors(colors));
      prefs.flush();
    } catch (e) {
      console.error('TodayWidgetAppearance: writeCustomColors failed', e);
    }
  }
}

/**
 * 外观配色解析 — Android WidgetBitmapRenderers.resolveTodayScheme (v110 增量) 1:1。
 * 返回派生 WidgetScheme + minimal/courseColorMarker/courseFillAlpha 渲染标记:
 *   - appearance null → 原主题 scheme, 无标记;
 *   - opacity==0 → 全透明底 + 米白墨色 #FFF8EB (minimal), surfaceVariant 与两种容器底全透明, fillAlpha=0;
 *   - 无自定义底色 → 原主题底/胶囊底叠 backgroundAlpha, fillAlpha=alpha<255?alpha:null;
 *   - 自定义底色 → 按底色亮度派生墨色/次墨/强调/胶囊底 (blendRgb), isDark=底色亮度<0.5。
 */
export class AppearanceSchemeResult {
  scheme: WidgetScheme;
  minimal: boolean = false;
  courseColorMarker: boolean = false;
  /** null = 不透明整块填充; 数值 = 课程块填充 alpha (0..254) */
  courseFillAlpha: number | null = null;

  constructor(scheme: WidgetScheme) {
    this.scheme = scheme;
  }
}

export function resolveTodayScheme(base: WidgetScheme, appearance: TodayWidgetAppearance | null): AppearanceSchemeResult {
  const result: AppearanceSchemeResult = new AppearanceSchemeResult(base);
  if (appearance === null || appearance === undefined) { return result; }
  const alpha: number = appearanceBackgroundAlpha(appearance.opacity);
  if (appearance.opacity === 0) {
    const ink: string = '#FFFFF8EB';
    const scheme: WidgetScheme = cloneScheme(base);
    scheme.bg = applyAlphaHex(base.bg, 0, base.bg);
    // Android Scheme 无 surface 字段, base.copy 不动 surface — 保持原主题值
    scheme.primary = ink;
    scheme.onSurface = ink;
    scheme.onSurfaceVariant = ink;
    scheme.surfaceVariant = '#00000000';
    // 周列表/周视图的日列底用容器色, 不一起透明会米白字压浅底
    scheme.primaryContainer = '#00000000';
    scheme.surfaceContainer = '#00000000';
    scheme.onPrimaryContainer = ink;
    result.scheme = scheme;
    result.minimal = true;
    result.courseColorMarker = appearance.courseColorMarker;
    result.courseFillAlpha = 0;
    return result;
  }
  const fillAlpha: number | null = alpha < 255 ? alpha : null;
  const customRgb: number | null = TodayWidgetAppearanceCore.parseHexRgb(appearance.backgroundColorHex);
  if (customRgb === null) {
    const scheme: WidgetScheme = cloneScheme(base);
    scheme.bg = applyAlphaHex(base.bg, alpha, base.bg);
    scheme.surfaceVariant = applyAlphaHex(base.surfaceVariant, alpha, base.surfaceVariant);
    scheme.primaryContainer = applyAlphaHex(base.primaryContainer, alpha, base.primaryContainer);
    scheme.surfaceContainer = applyAlphaHex(base.surfaceContainer, alpha, base.surfaceContainer);
    result.scheme = scheme;
    result.minimal = false;
    result.courseColorMarker = appearance.courseColorMarker;
    result.courseFillAlpha = fillAlpha;
    return result;
  }
  const isCustomDark: boolean = CourseColorUtil.luminanceArgb(customRgb) < 0.5;
  const target: number = isCustomDark ? 0xFFFFFFFF : 0xFF000000;
  const blend = (ratio: number): string => TodayWidgetAppearanceCore.formatRgbHex(
    TodayWidgetAppearanceCore.blendRgb(customRgb, target, ratio));
  const ink: string = blend(isCustomDark ? 0.92 : 0.86);
  const inkVariant: string = blend(isCustomDark ? 0.72 : 0.62);
  const accent: string = blend(isCustomDark ? 0.88 : 0.78);
  const btnBg: string = blend(isCustomDark ? 0.16 : 0.10);
  const scheme: WidgetScheme = cloneScheme(base);
  scheme.bg = applyAlphaHex(TodayWidgetAppearanceCore.formatRgbHex(customRgb), alpha, base.bg);
  scheme.primary = accent;
  scheme.onPrimaryContainer = ink;
  scheme.onSurface = ink;
  scheme.onSurfaceVariant = inkVariant;
  scheme.surfaceVariant = applyAlphaHex(btnBg, alpha, base.surfaceVariant);
  scheme.primaryContainer = applyAlphaHex(base.primaryContainer, alpha, base.primaryContainer);
  scheme.surfaceContainer = applyAlphaHex(base.surfaceContainer, alpha, base.surfaceContainer);
  scheme.isDark = isCustomDark;
  result.scheme = scheme;
  result.minimal = false;
  result.courseColorMarker = appearance.courseColorMarker;
  result.courseFillAlpha = fillAlpha;
  return result;
}

function cloneScheme(base: WidgetScheme): WidgetScheme {
  const out: WidgetScheme = new WidgetScheme();
  out.bg = base.bg;
  out.surface = base.surface;
  out.primary = base.primary;
  out.primaryContainer = base.primaryContainer;
  out.secondaryContainer = base.secondaryContainer;
  out.onPrimaryContainer = base.onPrimaryContainer;
  out.onSurface = base.onSurface;
  out.onSurfaceVariant = base.onSurfaceVariant;
  out.surfaceContainer = base.surfaceContainer;
  out.surfaceVariant = base.surfaceVariant;
  out.isDark = base.isDark;
  out.coursePrimary = base.coursePrimary;
  out.courseSecondary = base.courseSecondary;
  out.courseTertiary = base.courseTertiary;
  out.courseEnglish = base.courseEnglish;
  out.courseMilitary = base.courseMilitary;
  out.coursePhysics = base.coursePhysics;
  out.courseHistory = base.courseHistory;
  out.coursePsychology = base.coursePsychology;
  out.coursePractice = base.coursePractice;
  return out;
}

/** 数据层入口 — Android 各 Receiver loadDataSync 末尾 copy(appearance = Store.read(...)) 的取数侧 */
export function appearanceSchemeFor(context: Context, formId: string, themeKey: string, isDark: boolean): AppearanceSchemeResult {
  return resolveTodayScheme(resolveSchemePublic(themeKey, isDark), TodayWidgetAppearanceStore.read(context, formId));
}

/**
 * 课程块填充色 — Android drawCourse 的 courseFillAlpha 分支:
 * fillAlpha 非 null 时 alpha = (fillAlpha * greyAlpha + 127) / 255 (SRC 替换, 不与卡底叠色);
 * null 时保持整块填充 (灰显课 alpha 0x99 由卡片 opacity 表达)。
 */
export function courseFillHex(bgHex: string, fillAlpha: number | null, grey: boolean): string {
  if (fillAlpha === null) { return bgHex; }
  const greyAlpha: number = grey ? 0x99 : 0xFF;
  const alpha: number = Math.trunc((fillAlpha * greyAlpha + 127) / 255);
  return applyAlphaHex(bgHex, alpha, bgHex);
}

/**
 * 中间刷新钮目标日 — Android TodayWidgetReceiver.resolveCenterButtonTarget 1:1:
 * nearest null → null (钮隐藏语义由调用方处理); current==nearest → today; 否则 nearest。
 */
export function resolveCenterButtonTarget(current: Date, nearest: Date | null, today: Date): Date | null {
  if (nearest === null) { return null; }
  if (current.getTime() === nearest.getTime()) { return today; }
  return nearest;
}

/**
 * 底部条宽档放得下判定 — Android TodayWidget.bottomBarWideFits (v110 签名) 1:1:
 * pad(10+10) + 可选胶囊(36+4) + 按钮(无导航 0 / 中钮显示 132 / 否则 80) ≤ wDp;
 * wDp≤0 保守用宽档。showCenterButton 默认 = !isToday。
 */
export function bottomBarWideFits(wDp: number, isToday: boolean, navEnabled: boolean,
  showCapsule: boolean = true, showCenterButton: boolean = !isToday): boolean {
  if (wDp <= 0) { return true; }
  const buttons: number = !navEnabled ? 0 : (showCenterButton ? 132 : 80);
  const capsule: number = showCapsule ? 36 + 4 : 0;
  return 20 + capsule + buttons <= wDp;
}

// ═══════════════════════════════════════════════════════════════
// 卡面渲染标记 payload — Android Scheme.minimal / courseColorMarker /
// courseFillAlpha 的下发通道 (卡片进程读不到 preferences, 随绑定下发)。
// ═══════════════════════════════════════════════════════════════

/** 把外观渲染标记写进 payload (Record 形状, 避免循环依赖 FormBindingPayload) */
export function appearancePayloadFields(result: AppearanceSchemeResult): Record<string, number> {
  const out: Record<string, number> = {
    'courseMarker': result.courseColorMarker ? 1 : 0,
    'minimal': result.minimal ? 1 : 0,
    'courseFillAlpha': result.courseFillAlpha === null ? -1 : result.courseFillAlpha
  };
  return out;
}

/** courseFillAlpha payload 数值 (-1 = null) → number | null */
export function fillAlphaFromPayload(v: number): number | null {
  return v < 0 ? null : v;
}

/**
 * 课程块文字色 — Android drawCourse v110:
 * courseColorMarker || minimal → onSurface; 否则 textColorOn(底色亮度自适应)。
 */
export function courseTextColorFor(bgHex: string, marker: boolean, minimal: boolean,
  isDark: boolean, onSurfaceHex: string): string {
  if (marker || minimal) { return onSurfaceHex; }
  return CourseColorUtil.textColorOnHex(bgHex, isDark, onSurfaceHex);
}

/**
 * 课程块底色 — Android drawCourse v110:
 * marker → 透明 (只画左侧色标条); fillAlpha 非 null → 叠 (fillAlpha*greyAlpha+127)/255;
 * 否则原样 (灰显由卡片 opacity 表达)。
 */
export function courseBlockBg(bgHex: string, marker: boolean, fillAlpha: number | null, grey: boolean): string {
  if (marker) { return '#00000000'; }
  return courseFillHex(bgHex, fillAlpha, grey);
}

/** 色标条高 — Android drawCourse: min(h*0.65, 20dp) */
export function markerHeightVp(rowHVp: number): number {
  return Math.min(rowHVp * 0.65, 20);
}

/** minimal 阴影 — Android setShadowLayer(radius, 0, density, 0x80000000) 的 ArkUI shadow 对应 */
export const MINIMAL_SHADOW_RADIUS: number = 1.25;
export const MINIMAL_SHADOW_COLOR: string = '#80000000';

/** 行分隔线色 — Android sepColor: onSurface RGB 叠 minimal?0x26:0x4D */
export function separatorHex(onSurfaceHex: string, minimal: boolean): string {
  const rgb: string = stripAlphaHex(onSurfaceHex, '#1C1B1F').substring(1);
  return `#${minimal ? '26' : '4D'}${rgb}`;
}

/** 两日列间分隔线色 — Android colDividerPaint: onSurfaceVariant RGB 叠 minimal?0x26:0x20 */
export function columnSeparatorHex(onSurfaceVariantHex: string, minimal: boolean): string {
  const rgb: string = stripAlphaHex(onSurfaceVariantHex, '#79747E').substring(1);
  return `#${minimal ? '26' : '20'}${rgb}`;
}

// ═══════════════════════════════════════════════════════════════
// 双日 FIXED 窗口输入 — Android TwoDayWidgetReceiver.computeTwoDayWindowInputs
// (v110 增量) 1:1: 桌面与编辑预览消费同一份窗口渲染输入。
// ═══════════════════════════════════════════════════════════════

/** 双日单列数据 (装载层口径) */
export class TwoDayWindowDay {
  date: Date = new Date();
  dayOfWeek: number = 1;
  courses: CourseEntity[] = [];
  timeJson: string = DEFAULT_TIME_JSON;
  isToday: boolean = false;
}

/** Android WindowInputs 同构 */
export class TwoDayWindowInputs {
  visibleByCol: CourseEntity[][] | null = null;
  footerTexts: (string | null)[] | null = null;
  statusByCol: (string | null)[] | null = null;
}

/**
 * Android computeTwoDayWindowInputs: !forceScroll && hasTable && IN_RANGE && 任一日有课
 * 才开窗; showCapsule=false 时 footerH=0 (内容填满) 且 footerTexts=null。
 * semesterIn 语义: 数据层 semesterStatus === IN_RANGE。
 */
export function computeTwoDayWindowInputs(
  days: TwoDayWindowDay[], hDp: number, nowMin: number,
  showCapsule: boolean, forceScroll: boolean, hasTable: boolean, semesterInRange: boolean,
  footerTextOf: (hidden: number) => string
): TwoDayWindowInputs {
  const out: TwoDayWindowInputs = new TwoDayWindowInputs();
  const anyCourses: boolean = days.some((day: TwoDayWindowDay): boolean => day.courses.length > 0);
  if (forceScroll || !hasTable || !semesterInRange || !anyCourses) {
    return out;
  }
  const visible: CourseEntity[][] = [];
  const footers: (string | null)[] = [];
  const statuses: (string | null)[] = [];
  for (const day of days) {
    const result: WindowResult = computeTwoDayColumnWindow(
      day, hDp, day.isToday ? nowMin : -1, showCapsule ? FOOTER_H_DP : 0);
    const flat: CourseEntity[] = [];
    for (const entry of result.visible) {
      for (const id of entry.ids) {
        const course: CourseEntity | undefined = day.courses.find((c: CourseEntity): boolean => c.id === id);
        if (course !== undefined) { flat.push(course); }
      }
    }
    visible.push(flat);
    footers.push(showCapsule ? footerTextOf(result.hiddenAheadCourses) : null);
    statuses.push(result.status === WindowStatus.ALL_DONE ? '' : null);
  }
  out.visibleByCol = visible;
  out.footerTexts = showCapsule ? footers : null;
  out.statusByCol = statuses;
  return out;
}

/**
 * 单列窗口 — Android computeTwoDayWindows: availH = hDp - 44,
 * weekLaneRows 行几何 (单行 36, 堆叠 maxStack*36+(maxStack-1)*3), gapDp=6,
 * 今天列 TIME_WINDOW(nowMin) / 其余列 HEAD。
 */
export function computeTwoDayColumnWindow(day: TwoDayWindowDay, hDp: number,
  nowMin: number, footerH: number): WindowResult {
  const availH: number = hDp - 44;
  const rows: WeekLaneRow[] = weekLaneRows(day.courses, day.timeJson);
  const entries: WindowEntry[] = [];
  for (const row of rows) {
    const entry: WindowEntry = new WindowEntry();
    entry.ids = row.courses.map((c: CourseEntity): number => c.id);
    const stacks: number[] = [];
    for (let li = 0; li < row.laneCount; li++) { stacks.push(0); }
    let startMin: number = -1;
    let endMin: number = -1;
    for (const course of row.courses) {
      const lane: number = row.laneCount > 1 ? (row.laneOf.get(course.id) ?? 0) : 0;
      stacks[lane] = stacks[lane] + 1;
      const range: number[] | null = courseWindowRange(course, day.timeJson);
      if (range !== null) {
        if (startMin < 0 || range[0] < startMin) { startMin = range[0]; }
        if (endMin < 0 || range[1] > endMin) { endMin = range[1]; }
      }
    }
    let maxStack: number = 1;
    for (const n of stacks) { if (n > maxStack) { maxStack = n; } }
    entry.heightVp = row.laneCount > 1
      ? maxStack * 36 + (maxStack - 1) * 3
      : 36;
    entry.startMin = startMin;
    entry.endMin = endMin;
    entries.push(entry);
  }
  return fixedWindow(entries, availH,
    nowMin >= 0 ? WindowMode.TIME_WINDOW : WindowMode.HEAD,
    nowMin >= 0 ? nowMin : -1, 6, footerH);
}

/** 课程有效起止分钟 — Android FixedWindowCore.courseStartEndMin (ownTime/非常规时间优先) */
function courseWindowRange(course: CourseEntity, timeJson: string): number[] | null {
  if ((course.isIrregularTime || course.ownTime)
    && course.startTime.trim() !== '' && course.endTime.trim() !== '') {
    return parseClockRange(`${course.startTime.trim()}-${course.endTime.trim()}`);
  }
  const range: string | null = courseTimeString(course.startNode, course.step, timeJson);
  if (range === null) { return null; }
  return parseClockRange(range);
}

// ═══════════════════════════════════════════════════════════════
// 编辑页预览序列化 — Android WidgetAppearancePreview + WidgetBitmapRenderers
// 的 ArkUI 对应物: 预览与真卡共用同一卡片组件 (LocalStorage 注入),
// 这里产出与 ScheduleWidget 相同形状的 payload 字段。
// ═══════════════════════════════════════════════════════════════

/** 预览课程行 — 与 FormCourseData 同形状 (鸭子类型进 JSON) */
export class PreviewCourseRow {
  id: number = 0;
  courseName: string = '';
  alias: string = '';
  room: string = '';
  startNode: number = 0;
  step: number = 0;
  day: number = 0;
  timeStr: string = '';
  winTime: string = '';
  bgColor: string = '';
  grey: number = 0;
}

/** 预览冲突行 — 与 TwoDaySerialRow 同形状 */
export class PreviewLaneRow {
  ids: number[] = [];
  lanes: number[] = [];
  laneCount: number = 1;
}

/** 预览双日列 — 与 TwoDaySerialDay 同形状 */
export class PreviewTwoDayColumn {
  title: string = '';
  dayLabel: string = '';
  isToday: number = 0;
  isTomorrow: number = 0;
  dayOfWeek: number = 0;
  courses: PreviewCourseRow[] = [];
  rows: PreviewLaneRow[] = [];
}

function previewCourseRow(c: CourseEntity, timeJson: string, pool: CourseEntity[],
  colorCtx: WidgetColorContext, grey: number): PreviewCourseRow {
  const row: PreviewCourseRow = new PreviewCourseRow();
  row.id = c.id;
  row.courseName = c.courseName;
  row.alias = c.alias;
  row.room = c.room || '';
  row.startNode = c.startNode;
  row.step = c.step;
  row.day = c.day;
  row.timeStr = widgetCourseTimeText(c, timeJson);
  const ownRange: string = (c.isIrregularTime || c.ownTime)
    && c.startTime.trim() !== '' && c.endTime.trim() !== ''
    ? `${c.startTime.trim()}-${c.endTime.trim()}` : '';
  row.winTime = ownRange !== '' ? ownRange : (courseTimeString(c.startNode, c.step, timeJson) || '');
  row.bgColor = widgetCourseColor(c, pool.filter((p: CourseEntity): boolean => p.groupId === c.groupId), colorCtx);
  row.grey = grey;
  return row;
}

function previewLaneRows(courses: CourseEntity[], timeJson: string): PreviewLaneRow[] {
  const out: PreviewLaneRow[] = [];
  for (const laneRow of weekLaneRows(courses, timeJson)) {
    const row: PreviewLaneRow = new PreviewLaneRow();
    row.laneCount = laneRow.laneCount;
    for (const course of laneRow.courses) {
      row.ids.push(course.id);
      row.lanes.push(laneRow.laneCount > 1 ? (laneRow.laneOf.get(course.id) ?? 0) : 0);
    }
    out.push(row);
  }
  return out;
}

/** 今日预览 payload 字段 — Android WidgetAppearancePreview.loadToday → renderToday(280×120) */
export function buildTodayPreviewFields(courses: CourseEntity[], timeJson: string, date: Date,
  appearance: TodayWidgetAppearance, colorCtx: WidgetColorContext, useAlias: boolean,
  themeKey: string, isDark: boolean): Record<string, string | number> {
  const resolved: AppearanceSchemeResult = resolveTodayScheme(resolveSchemePublic(themeKey, isDark), appearance);
  const scheme: WidgetScheme = resolved.scheme;
  const today: Date = new Date();
  const isToday: boolean = formatDate(date) === formatDate(today);
  const rows: PreviewCourseRow[] = courses.map((c: CourseEntity): PreviewCourseRow =>
    previewCourseRow(c, timeJson, courses, colorCtx, 0));
  const fields: Record<string, string | number> = {
    'loading': 0,
    'hasTable': 1,
    'isDark': scheme.isDark ? 1 : 0,
    'date': formatDate(date),
    'dayName': localizedDay(dayOfWeek(date)),
    'dateLabel': shortDate(date),
    'isToday': isToday ? 1 : 0,
    'todayTitle': '',
    'coursesJson': JSON.stringify(rows),
    'todayRowsJson': JSON.stringify(previewLaneRows(courses, timeJson)),
    'semesterStatus': 0,
    'useAlias': useAlias ? 1 : 0,
    'scrollEnabled': 0,
    'showDate': 1,
    'strike': 0,
    'schemeBg': scheme.bg,
    'schemePrimary': scheme.primary,
    'schemeOnSurface': scheme.onSurface,
    'schemeOnSurfaceVariant': scheme.onSurfaceVariant,
    'schemePrimaryContainer': scheme.primaryContainer,
    'schemeOnPrimaryContainer': scheme.onPrimaryContainer,
    'schemeSurfaceContainer': scheme.surfaceContainer,
    'schemeSurfaceVariant': scheme.surfaceVariant,
    'courseMarker': resolved.courseColorMarker ? 1 : 0,
    'minimal': resolved.minimal ? 1 : 0,
    'courseFillAlpha': resolved.courseFillAlpha === null ? -1 : resolved.courseFillAlpha
  };
  return fields;
}

/** 双日预览 payload 字段 — Android loadTwoDay → computeTwoDayWindowInputs + renderTwoDay(280×120) */
export function buildTwoDayPreviewFields(days: TwoDayWindowDay[], appearance: TodayWidgetAppearance,
  colorCtx: WidgetColorContext, useAlias: boolean, themeKey: string, isDark: boolean,
  scrollEnabled: boolean, footerTextOf: (hidden: number) => string): Record<string, string | number> {
  const resolved: AppearanceSchemeResult = resolveTodayScheme(resolveSchemePublic(themeKey, isDark), appearance);
  const scheme: WidgetScheme = resolved.scheme;
  const pool: CourseEntity[] = [];
  for (const day of days) { for (const c of day.courses) { pool.push(c); } }
  const inputs: TwoDayWindowInputs = computeTwoDayWindowInputs(
    days, 120, new Date().getHours() * 60 + new Date().getMinutes(),
    appearance.showRemainingCourseCapsule, scrollEnabled, true, true, footerTextOf);
  const columns: PreviewTwoDayColumn[] = [];
  for (let colIdx = 0; colIdx < days.length; colIdx++) {
    const day: TwoDayWindowDay = days[colIdx];
    const column: PreviewTwoDayColumn = new PreviewTwoDayColumn();
    const tomorrow: Date = new Date();
    tomorrow.setDate(tomorrow.getDate() + 1);
    column.title = day.isToday ? STR.today_today : (formatDate(day.date) === formatDate(tomorrow) ? STR.tomorrow : localizedDay(day.dayOfWeek));
    column.dayLabel = shortDate(day.date);
    column.isToday = day.isToday ? 1 : 0;
    column.isTomorrow = formatDate(day.date) === formatDate(tomorrow) ? 1 : 0;
    column.dayOfWeek = day.dayOfWeek;
    const visible: CourseEntity[] = inputs.visibleByCol !== null ? inputs.visibleByCol[colIdx] : day.courses;
    column.courses = visible.map((c: CourseEntity): PreviewCourseRow =>
      previewCourseRow(c, day.timeJson, pool, colorCtx, 0));
    column.rows = previewLaneRows(visible, day.timeJson);
    columns.push(column);
  }
  const fields: Record<string, string | number> = {
    'loading': 0,
    'hasTable': 1,
    'isDark': scheme.isDark ? 1 : 0,
    'daysJson': JSON.stringify(columns),
    'schemeJson': JSON.stringify(scheme),
    'semesterStatus': 0,
    'useAlias': useAlias ? 1 : 0,
    'scrollEnabled': scrollEnabled ? 1 : 0,
    'showDate': 1,
    'strike': 0,
    'showCapsule': appearance.showRemainingCourseCapsule ? 1 : 0,
    'courseMarker': resolved.courseColorMarker ? 1 : 0,
    'minimal': resolved.minimal ? 1 : 0,
    'courseFillAlpha': resolved.courseFillAlpha === null ? -1 : resolved.courseFillAlpha
  };
  return fields;
}

/** 预览取色上下文 — 与 ScheduleWidget.buildColorContext 同口径 (由调用方填 hueMap) */
export function previewColorContext(isDark: boolean, themeKey: string, colorless: boolean,
  mode: number, hueMap: Map<string, number>): WidgetColorContext {
  const ctx: WidgetColorContext = new WidgetColorContext();
  ctx.isDark = isDark;
  ctx.neutralColor = resolveSchemePublic(themeKey, isDark).secondaryContainer;
  ctx.colorless = colorless;
  ctx.mode = mode;
  ctx.hueMap = hueMap;
  return ctx;
}

/** 预览课程展示名 — displayNameOf 转发 (预览序列化与卡面同一口径) */
export function previewDisplayName(courseName: string, alias: string, useAlias: boolean): string {
  return displayNameOf(courseName, alias, useAlias);
}

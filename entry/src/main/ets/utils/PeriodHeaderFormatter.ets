/**
 * PeriodHeaderFormatter — 节次表头格式化 (纯逻辑, 无 ArkUI 组件)
 *
 * 1:1 移植自 Android app/src/main/java/com/lingion/sleepy/util/PeriodHeaderFormatter.kt (39 行)。
 * Kotlin object → ArkTS 同名 facade 类静态成员, 调用点与 Android 同形:
 *   PeriodHeaderFormatter.label(12, 'roman') / .range(1, 2, 'arabic') / .fullLabel(...)
 *
 * 后半部分是 period_header_* 六个偏好键的读写层: AppPrefs.ets 只导出键常量
 * (AppPrefs.ets:97-102) 无读写函数, 且 AppPrefs.ets 一行不许改 (任务铁律)。
 * 读写层放本文件沿 ScheduleDisplayPrefs.ets 既有分工模式: 键常量复用 AppPrefs.ets 导出,
 * 偏好文件同名 'sleepy_prefs', 键名/默认值与 Android AppPrefs.kt:838-893 逐项对齐。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { KEY_PERIOD_HEADER_LAYOUT, KEY_PERIOD_HEADER_STYLE, KEY_PERIOD_HEADER_HANGING,
  KEY_PERIOD_HEADER_SHOW_X, KEY_PERIOD_HEADER_HIDE_TIME, KEY_PERIOD_HEADER_TIME_ALIGNMENT
} from './AppPrefs';
import { PrefsMirror } from './PrefsMirror';
import { localizedText } from './LocalizedText';

// period_header_font_scale / period_header_width_scale 是 932c0c43c(#576) 新增的左侧节次栏
// 字号/宽度系数键, AppPrefs.ets 还没有导出这两个常量 (同一条「不许改」铁律), 键常量就近放本文件。
export const KEY_PERIOD_HEADER_FONT_SCALE: string = 'period_header_font_scale';
export const KEY_PERIOD_HEADER_WIDTH_SCALE: string = 'period_header_width_scale';
/** 字号/宽度系数的合法范围 — 对齐 Android AppPrefs.kt PERIOD_HEADER_SIZE_RANGE = 0.7f..1.5f */
export const PERIOD_HEADER_SIZE_RANGE_MIN: number = 0.7;
export const PERIOD_HEADER_SIZE_RANGE_MAX: number = 1.5;

// ─── 纯格式化 (Android PeriodHeaderFormatter.kt:5-38) ─────

const CHINESE_LABELS: string[] = ['一', '二', '三', '四', '五', '六', '七', '八', '九', '十', '十一', '十二', '十三', '十四', '十五', '十六'];
const FINANCIAL_LABELS: string[] = ['壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖', '拾', '拾壹', '拾贰', '拾叁', '拾肆', '拾伍', '拾陆'];
const CIRCLED_LABELS: string[] = ['①', '②', '③', '④', '⑤', '⑥', '⑦', '⑧', '⑨', '⑩', '⑪', '⑫', '⑬', '⑭', '⑮', '⑯'];
const ROMAN_COMPACT: string[] = ['', 'Ⅰ', 'Ⅱ', 'Ⅲ', 'Ⅳ', 'Ⅴ', 'Ⅵ', 'Ⅶ', 'Ⅷ', 'Ⅸ', 'Ⅹ', 'Ⅺ', 'Ⅻ'];
const ROMAN_VALUES: number[] = [10, 9, 5, 4, 1];
const ROMAN_GLYPHS: string[] = ['Ⅹ', 'Ⅸ', 'Ⅴ', 'Ⅳ', 'Ⅰ'];

/** label — Android PeriodHeaderFormatter.kt:9-15 */
export function label(node: number, style: string): string {
  if (style === 'chinese') {
    return node >= 1 && node <= CHINESE_LABELS.length ? CHINESE_LABELS[node - 1] : String(node);
  }
  if (style === 'financial') {
    return node >= 1 && node <= FINANCIAL_LABELS.length ? FINANCIAL_LABELS[node - 1] : String(node);
  }
  if (style === 'circled') {
    return node >= 1 && node <= CIRCLED_LABELS.length ? CIRCLED_LABELS[node - 1] : String(node);
  }
  if (style === 'roman') {
    return roman(node);
  }
  return String(node);
}

/** range — Android PeriodHeaderFormatter.kt:17-22。separator 两分支同值 "-", 仅 arabic 带后缀, 后缀跟随语言 */
export function range(start: number, end: number, style: string): string {
  if (start === end) {
    return label(start, style);
  }
  if (style === 'arabic') {
    return localizedText('course_period_range', `${start}-${end}节`, start, end);
  }
  return `${label(start, style)}-${label(end, style)}`;
}

/** fullLabel — Android PeriodHeaderFormatter.kt:24, 格式跟随语言 */
export function fullLabel(node: number, style: string): string {
  const text: string = label(node, style);
  return localizedText('period_format_node', `第${text}节`, text);
}

/** roman — Android PeriodHeaderFormatter.kt:26-38 (Android private, 鸿蒙侧文件内私有) */
function roman(number: number): string {
  if (number >= 1 && number <= 12) {
    return ROMAN_COMPACT[number];
  }
  if (number < 1 || number > 39) {
    return String(number);
  }
  let remaining: number = number;
  let out: string = '';
  for (let i = 0; i < ROMAN_VALUES.length; i++) {
    while (remaining >= ROMAN_VALUES[i]) {
      out += ROMAN_GLYPHS[i];
      remaining -= ROMAN_VALUES[i];
    }
  }
  return out;
}

// ─── Facade — 与 Android PeriodHeaderFormatter object 调用形同 ──

export class PeriodHeaderFormatter {
  static label(node: number, style: string): string { return label(node, style); }
  static range(start: number, end: number, styleArg: string): string { return range(start, end, styleArg); }
  static fullLabel(node: number, style: string): string { return fullLabel(node, style); }
}

// ─── period_header_* 偏好读写层 (缺键读写函数放本文件, AppPrefs.ets 不动) ──

const PREFS_FILE: string = 'sleepy_prefs';

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: PREFS_FILE });
  } catch (e) {
    console.error('PeriodHeaderFormatter: getPreferencesSync failed', e);
    return undefined;
  }
}

function readPref<T>(context: Context, key: string, fallback: T): T {
  const prefs: preferences.Preferences | undefined = getPrefs(context);
  if (prefs) {
    try {
      const value: preferences.ValueType = prefs.getSync(key, fallback as preferences.ValueType);
      return PrefsMirror.resolve<T>(PREFS_FILE, key, (value as T) ?? fallback, fallback);
    } catch (e) {
      console.error('PeriodHeaderFormatter: readPref failed', e, key);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(PREFS_FILE, key);
  return mirrored !== undefined ? (mirrored as T) : fallback;
}

function writePref(context: Context, key: string, value: preferences.ValueType): void {
  PrefsMirror.set(PREFS_FILE, key, value);
  const prefs: preferences.Preferences | undefined = getPrefs(context);
  if (!prefs) {
    return;
  }
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (e) {
    console.error('PeriodHeaderFormatter: writePref failed', e, key);
  }
}

/** 夹到 [min, max] — 对齐 Android coerceIn */
function clampF(v: number, min: number, max: number): number {
  if (v < min) return min;
  if (v > max) return max;
  return v;
}

// ─── AppStorage 广播键 (写即广播, 渲染层 @StorageProp 订阅; 命名沿仓库 sleepy_ 习惯) ──

export const STORAGE_KEY_PERIOD_HEADER_LAYOUT: string = 'sleepy_period_header_layout';
export const STORAGE_KEY_PERIOD_HEADER_STYLE: string = 'sleepy_period_header_style';
export const STORAGE_KEY_PERIOD_HEADER_HANGING: string = 'sleepy_period_header_hanging';
export const STORAGE_KEY_PERIOD_HEADER_SHOW_X: string = 'sleepy_period_header_show_x';
export const STORAGE_KEY_PERIOD_HEADER_HIDE_TIME: string = 'sleepy_period_header_hide_time';
export const STORAGE_KEY_PERIOD_HEADER_TIME_ALIGNMENT: string = 'sleepy_period_header_time_alignment';
/** 932c0c43c(#576) 新增: 左侧节次栏字号/宽度系数的广播键 */
export const STORAGE_KEY_PERIOD_HEADER_FONT_SCALE: string = 'sleepy_period_header_font_scale';
export const STORAGE_KEY_PERIOD_HEADER_WIDTH_SCALE: string = 'sleepy_period_header_width_scale';

// ─── 读写层 — 与 Android AppPrefs.kt:838-893 逐函数对齐 ──

/**
 * getPeriodHeaderLayout — Android AppPrefs.kt:838-843。
 * 两个持久态 legacy / three_line; 旧版本写入的 horizontal/vertical 在读时映射
 * ("three_line"/"vertical" → three_line, 其余 → legacy), 默认 legacy。
 */
export function getPeriodHeaderLayout(context: Context): string {
  const v: string = readPref<string>(context, KEY_PERIOD_HEADER_LAYOUT, 'legacy');
  return v === 'three_line' || v === 'vertical' ? 'three_line' : 'legacy';
}

/** setPeriodHeaderLayout — Android AppPrefs.kt:845-848 (require → 鸿蒙降级为忽略非法值) */
export function setPeriodHeaderLayout(context: Context, value: string): void {
  if (value !== 'legacy' && value !== 'three_line') {
    console.warn('PeriodHeaderFormatter: setPeriodHeaderLayout 忽略非法值 ' + value);
    return;
  }
  writePref(context, KEY_PERIOD_HEADER_LAYOUT, value);
  AppStorage.setOrCreate<string>(STORAGE_KEY_PERIOD_HEADER_LAYOUT, value);
}

/** getPeriodHeaderStyle — Android AppPrefs.kt:851-852, 默认 arabic */
export function getPeriodHeaderStyle(context: Context): string {
  return readPref<string>(context, KEY_PERIOD_HEADER_STYLE, 'arabic');
}

/** setPeriodHeaderStyle — Android AppPrefs.kt:854-857, 值域 arabic/chinese/financial/circled/roman */
export function setPeriodHeaderStyle(context: Context, value: string): void {
  if (value !== 'arabic' && value !== 'chinese' && value !== 'financial' && value !== 'circled' && value !== 'roman') {
    console.warn('PeriodHeaderFormatter: setPeriodHeaderStyle 写入被忽略(非法值): ' + value);
    return;
  }
  writePref(context, KEY_PERIOD_HEADER_STYLE, value);
  AppStorage.setOrCreate<string>(STORAGE_KEY_PERIOD_HEADER_STYLE, value);
}

/** getPeriodHeaderHanging — Android AppPrefs.kt:860-861, 读时 clamp -1..1, 默认 0 */
export function getPeriodHeaderHanging(context: Context): number {
  return clampF(readPref<number>(context, KEY_PERIOD_HEADER_HANGING, 0), -1, 1);
}

/** setPeriodHeaderHanging — Android AppPrefs.kt:863-866, 写前 clamp */
export function setPeriodHeaderHanging(context: Context, value: number): void {
  const clamped: number = clampF(value, -1, 1);
  writePref(context, KEY_PERIOD_HEADER_HANGING, clamped);
  AppStorage.setOrCreate<number>(STORAGE_KEY_PERIOD_HEADER_HANGING, clamped);
}

/** isPeriodHeaderShowX — Android AppPrefs.kt:868-869, 默认 false */
export function isPeriodHeaderShowX(context: Context): boolean {
  return readPref<boolean>(context, KEY_PERIOD_HEADER_SHOW_X, false);
}

/** setPeriodHeaderShowX — Android AppPrefs.kt:871-873 */
export function setPeriodHeaderShowX(context: Context, value: boolean): void {
  writePref(context, KEY_PERIOD_HEADER_SHOW_X, value);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_PERIOD_HEADER_SHOW_X, value);
}

/** isPeriodHeaderHideTime — Android AppPrefs.kt:876-877, 默认 false (仅 legacy 表头) */
export function isPeriodHeaderHideTime(context: Context): boolean {
  return readPref<boolean>(context, KEY_PERIOD_HEADER_HIDE_TIME, false);
}

/** setPeriodHeaderHideTime — Android AppPrefs.kt:879-881 */
export function setPeriodHeaderHideTime(context: Context, value: boolean): void {
  writePref(context, KEY_PERIOD_HEADER_HIDE_TIME, value);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_PERIOD_HEADER_HIDE_TIME, value);
}

/** getPeriodHeaderTimeAlignment — Android AppPrefs.kt:884-888, "dash"/"center", 默认 dash */
export function getPeriodHeaderTimeAlignment(context: Context): string {
  const v: string = readPref<string>(context, KEY_PERIOD_HEADER_TIME_ALIGNMENT, 'dash');
  return v === 'center' ? 'center' : 'dash';
}

/** setPeriodHeaderTimeAlignment — Android AppPrefs.kt:890-893 */
export function setPeriodHeaderTimeAlignment(context: Context, value: string): void {
  if (value !== 'dash' && value !== 'center') {
    console.warn('PeriodHeaderFormatter: setPeriodHeaderTimeAlignment 忽略非法值 ' + value);
    return;
  }
  writePref(context, KEY_PERIOD_HEADER_TIME_ALIGNMENT, value);
  AppStorage.setOrCreate<string>(STORAGE_KEY_PERIOD_HEADER_TIME_ALIGNMENT, value);
}

/**
 * publishPeriodHeaderPrefs — 冷启动发布, 对齐 ScheduleDisplayPrefs.publishScheduleDisplayPrefs。
 * 合并阶段在 EntryAbility.onCreate 调一次 (渲染层 @StorageProp 才有初值); 写路径已自带发布。
 */
export function publishPeriodHeaderPrefs(context: Context): void {
  AppStorage.setOrCreate<string>(STORAGE_KEY_PERIOD_HEADER_LAYOUT, getPeriodHeaderLayout(context));
  AppStorage.setOrCreate<string>(STORAGE_KEY_PERIOD_HEADER_STYLE, getPeriodHeaderStyle(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_PERIOD_HEADER_HANGING, getPeriodHeaderHanging(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_PERIOD_HEADER_SHOW_X, isPeriodHeaderShowX(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_PERIOD_HEADER_HIDE_TIME, isPeriodHeaderHideTime(context));
  AppStorage.setOrCreate<string>(STORAGE_KEY_PERIOD_HEADER_TIME_ALIGNMENT, getPeriodHeaderTimeAlignment(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_PERIOD_HEADER_FONT_SCALE, getPeriodHeaderFontScale(context));
  AppStorage.setOrCreate<number>(STORAGE_KEY_PERIOD_HEADER_WIDTH_SCALE, getPeriodHeaderWidthScale(context));
}

/** getPeriodHeaderFontScale — Android AppPrefs.kt getPeriodHeaderFontScale, clamp [0.7, 1.5], 默认 1 */
export function getPeriodHeaderFontScale(context: Context): number {
  return clampF(readPref<number>(context, KEY_PERIOD_HEADER_FONT_SCALE, 1), PERIOD_HEADER_SIZE_RANGE_MIN, PERIOD_HEADER_SIZE_RANGE_MAX);
}

/** setPeriodHeaderFontScale — Android AppPrefs.kt setPeriodHeaderFontScale, 写前 clamp */
export function setPeriodHeaderFontScale(context: Context, value: number): void {
  const clamped: number = clampF(value, PERIOD_HEADER_SIZE_RANGE_MIN, PERIOD_HEADER_SIZE_RANGE_MAX);
  writePref(context, KEY_PERIOD_HEADER_FONT_SCALE, clamped);
  AppStorage.setOrCreate<number>(STORAGE_KEY_PERIOD_HEADER_FONT_SCALE, clamped);
}

/** getPeriodHeaderWidthScale — Android AppPrefs.kt getPeriodHeaderWidthScale, clamp [0.7, 1.5], 默认 1 */
export function getPeriodHeaderWidthScale(context: Context): number {
  return clampF(readPref<number>(context, KEY_PERIOD_HEADER_WIDTH_SCALE, 1), PERIOD_HEADER_SIZE_RANGE_MIN, PERIOD_HEADER_SIZE_RANGE_MAX);
}

/** setPeriodHeaderWidthScale — Android AppPrefs.kt setPeriodHeaderWidthScale, 写前 clamp */
export function setPeriodHeaderWidthScale(context: Context, value: number): void {
  const clamped: number = clampF(value, PERIOD_HEADER_SIZE_RANGE_MIN, PERIOD_HEADER_SIZE_RANGE_MAX);
  writePref(context, KEY_PERIOD_HEADER_WIDTH_SCALE, clamped);
  AppStorage.setOrCreate<number>(STORAGE_KEY_PERIOD_HEADER_WIDTH_SCALE, clamped);
}

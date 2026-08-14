/**
 * Sleepy Theme — 完整 Material You (M3) 调色板
 * 1:1 翻译 Theme.kt
 *
 * 包含：
 * - WakeUpColorScheme: 28 色完整 M3 palette
 * - CoursePalette: 课程卡片 10 色
 * - LightScheme / DarkScheme: 默认淡紫 light/dark
 * - LightCoursePalette / DarkCoursePalette: 课程色
 * - Typography 样式常量 + Shape 圆角
 * - SleepyThemeContext: 全局主题上下文
 *
 * 全部颜色值与原 Kotlin 逐一对应。
 */

import { WakeUpColorScheme } from './ColorScheme';
import { THEME_PRESETS, ThemePreset } from './ThemePresets';
export { WakeUpColorScheme };

// ═══════════════════════════════════════════════════════════════
// CoursePalette — 课程卡片 10 色
// ═══════════════════════════════════════════════════════════════
export interface CoursePalette {
  readonly primary: string;
  readonly secondary: string;
  readonly tertiary: string;
  readonly surface: string;
  readonly english: string;
  readonly military: string;
  readonly physics: string;
  readonly history: string;
  readonly psychology: string;
  readonly practice: string;
}

// ═══════════════════════════════════════════════════════════════
// LightScheme — 默认淡紫 Light
// ═══════════════════════════════════════════════════════════════
export const LightScheme: WakeUpColorScheme = {
  primary: '#FF6750A4',
  onPrimary: '#FFFFFFFF',
  primaryContainer: '#FFEADDFF',
  onPrimaryContainer: '#FF21005D',

  secondary: '#FF625B71',
  onSecondary: '#FFFFFFFF',
  secondaryContainer: '#FFE8DEF8',
  onSecondaryContainer: '#FF1D192B',

  tertiary: '#FF7D5260',
  onTertiary: '#FFFFFFFF',
  tertiaryContainer: '#FFFFD8E4',
  onTertiaryContainer: '#FF31111D',

  background: '#FFFEF7FF',
  onBackground: '#FF1D1B20',
  surface: '#FFFFFBFE',
  onSurface: '#FF1D1B20',
  surfaceVariant: '#FFE7E0EC',
  onSurfaceVariant: '#FF49454F',

  surfaceContainerLowest: '#FFFFFFFF',
  surfaceContainerLow: '#FFF7F2FA',
  surfaceContainer: '#FFF3EDF7',
  surfaceContainerHigh: '#FFECE6F0',
  surfaceContainerHighest: '#FFE6E0E9',

  outline: '#FF79747E',
  outlineVariant: '#FFCAC4D0',
  scrim: '#FF000000',

  error: '#FFB3261E',
  onError: '#FFFFFFFF',
  errorContainer: '#FFF9DEDC',
  onErrorContainer: '#FF410E0B',
};

// ═══════════════════════════════════════════════════════════════
// DarkScheme — 默认淡紫 Dark
// ═══════════════════════════════════════════════════════════════
export const DarkScheme: WakeUpColorScheme = {
  primary: '#FFD0BCFF',
  onPrimary: '#FF2D165C',
  primaryContainer: '#FF564092',
  onPrimaryContainer: '#FFF2E8FF',

  secondary: '#FFD8CEE8',
  onSecondary: '#FF2C2638',
  secondaryContainer: '#FF524B61',
  onSecondaryContainer: '#FFF0E7FF',

  tertiary: '#FFF4C3D2',
  onTertiary: '#FF472230',
  tertiaryContainer: '#FF6E4452',
  onTertiaryContainer: '#FFFFEAF1',

  background: '#FF141218',
  onBackground: '#FFF4EEF4',
  surface: '#FF161419',
  onSurface: '#FFF4EEF4',
  surfaceVariant: '#FF4F4A55',
  onSurfaceVariant: '#FFE4DCE8',

  surfaceContainerLowest: '#FF100E13',
  surfaceContainerLow: '#FF1D1A22',
  surfaceContainer: '#FF25212B',
  surfaceContainerHigh: '#FF302C36',
  surfaceContainerHighest: '#FF3B3641',

  outline: '#FFA9A2AE',
  outlineVariant: '#FF5C5661',
  scrim: '#FF000000',

  error: '#FFFFB4AB',
  onError: '#FF690005',
  errorContainer: '#FF93000A',
  onErrorContainer: '#FFFFDAD6',
};

// ═══════════════════════════════════════════════════════════════
// LightCoursePalette
// ═══════════════════════════════════════════════════════════════
export const LightCoursePalette: CoursePalette = {
  primary: '#FFEADDFF',
  secondary: '#FFE8DEF8',
  tertiary: '#FFFFD8E4',
  surface: '#FFF3EDF7',
  english: '#FFD8F2FF',
  military: '#FFE7F3DC',
  physics: '#FFFFE7C7',
  history: '#FFF7D9D9',
  psychology: '#FFE6DDFB',
  practice: '#FFD7F0E8',
};

// ═══════════════════════════════════════════════════════════════
// DarkCoursePalette
// ═══════════════════════════════════════════════════════════════
export const DarkCoursePalette: CoursePalette = {
  primary: '#FF4F378B',
  secondary: '#FF4A4458',
  tertiary: '#FF633B48',
  surface: '#FF211F26',
  english: '#FF1E3A4D',
  military: '#FF2E3F26',
  physics: '#FF4D3A1E',
  history: '#FF4D2828',
  psychology: '#FF352B4D',
  practice: '#FF1E3D32',
};

// ═══════════════════════════════════════════════════════════════
// Typography — M3 type scale
// ═══════════════════════════════════════════════════════════════
export interface TypographyStyle { fontSize: number; lineHeight: number; }
export interface SleepyTypographyData {
  micro: TypographyStyle; smallMeta: TypographyStyle; dayLabel: TypographyStyle;
  sectionHead: TypographyStyle; labelSmall: TypographyStyle; labelMedium: TypographyStyle;
  labelLarge: TypographyStyle; bodySmall: TypographyStyle; bodyMedium: TypographyStyle;
  bodyLarge: TypographyStyle; titleSmall: TypographyStyle; titleMedium: TypographyStyle;
  titleLarge: TypographyStyle; headlineMedium: TypographyStyle; displaySmall: TypographyStyle;
}
export const SleepyTypography: SleepyTypographyData = {
  micro: { fontSize: 9, lineHeight: 11 },
  smallMeta: { fontSize: 10, lineHeight: 14 },
  dayLabel: { fontSize: 13, lineHeight: 18 },
  sectionHead: { fontSize: 15, lineHeight: 22 },
  labelSmall: { fontSize: 11, lineHeight: 14 },
  labelMedium: { fontSize: 12, lineHeight: 16 },
  labelLarge: { fontSize: 14, lineHeight: 20 },
  bodySmall: { fontSize: 12, lineHeight: 18 },
  bodyMedium: { fontSize: 14, lineHeight: 20 },
  bodyLarge: { fontSize: 16, lineHeight: 22 },
  titleSmall: { fontSize: 14, lineHeight: 20 },
  titleMedium: { fontSize: 16, lineHeight: 22 },
  titleLarge: { fontSize: 20, lineHeight: 26 },
  headlineMedium: { fontSize: 22, lineHeight: 28 },
  displaySmall: { fontSize: 28, lineHeight: 36 },
};

// ═══════════════════════════════════════════════════════════════
// Shapes — M3 圆角系统
// ═══════════════════════════════════════════════════════════════
export interface SleepyShapesData {
  extraSmall: number; small: number; medium: number; large: number; extraLarge: number;
}
export const SleepyShapes: SleepyShapesData = {
  extraSmall: 4,
  small: 8,
  medium: 12,
  large: 16,
  extraLarge: 24,
};

// ═══════════════════════════════════════════════════════════════
// themeColors — 获取当前主题 + 预设的颜色方案
// 组件中统一使用此函数替代 (this.isDark ? DarkScheme : LightScheme)
// ═══════════════════════════════════════════════════════════════
export function themeColors(isDark: boolean): WakeUpColorScheme {
  const preset: ThemePreset = THEME_PRESETS.byKey(SleepyThemeContext.themeKey);
  return isDark ? preset.dark : preset.light;
}

/**
 * 响应式取色入口 — 替代内联三元 (cond ? DarkScheme : LightScheme)。
 * 读 SleepyThemeContext.themeKey 取对应预设色，使 5 套预设主题色真正生效。
 * 配合各页面 @StorageProp 订阅 isDark/themeKey，任一变化即重渲染并取到正确预设。
 */
export function colors(isDark: boolean): WakeUpColorScheme {
  return themeColors(isDark);
}

// ═══════════════════════════════════════════════════════════════
// AppStorage keys — 全局响应式主题状态
// 各页面用 @StorageProp('sleepy_is_dark') / @StorageProp('sleepy_theme_key') 订阅
// ═══════════════════════════════════════════════════════════════
export const STORAGE_KEY_IS_DARK = 'sleepy_is_dark';
export const STORAGE_KEY_THEME = 'sleepy_theme_key';

// ═══════════════════════════════════════════════════════════════
// SleepyThemeContext — 全局主题上下文
// 同时维护静态字段（供 widget/非组件代码读）+ AppStorage（驱动组件响应式）
// ═══════════════════════════════════════════════════════════════
export class SleepyThemeContext {
  static isDark: boolean = false;
  static themeKey: string = 'default';

  /** 获取当前 isDark + themeKey 对应的完整 color scheme（包含预设） */
  static get colors(): WakeUpColorScheme {
    return themeColors(SleepyThemeContext.isDark);
  }

  /** 获取当前 isDark 对应的课程调色板 */
  static get palette(): CoursePalette {
    return SleepyThemeContext.isDark ? DarkCoursePalette : LightCoursePalette;
  }

  static fromPrefs(isDark: boolean, themeKey: string): void {
    SleepyThemeContext.isDark = isDark;
    SleepyThemeContext.themeKey = themeKey;
    // 同步到 AppStorage，触发所有 @StorageProp 订阅页面重渲染
    AppStorage.setOrCreate<boolean>(STORAGE_KEY_IS_DARK, isDark);
    AppStorage.setOrCreate<string>(STORAGE_KEY_THEME, themeKey);
  }
}

/**
 * 应用启动时初始化 AppStorage 主题状态（EntryAbility.onCreate 调用）。
 * 在首个页面 build 前写入初值，确保 @StorageProp/@StorageLink 订阅有正确初值。
 */
export function initThemeStorage(isDark: boolean, themeKey: string): void {
  SleepyThemeContext.isDark = isDark;
  SleepyThemeContext.themeKey = themeKey;
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_IS_DARK, isDark);
  AppStorage.setOrCreate<string>(STORAGE_KEY_THEME, themeKey);
}
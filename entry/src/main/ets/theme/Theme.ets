/**
 * Sleepy Theme — 完整 Material You (M3) 调色板
 * 1:1 翻译 Theme.kt
 *
 * 包含：
 * - WakeUpColorScheme: 28 色完整 M3 palette
 * - CoursePalette: 课程卡片 10 色
 * - LightScheme / DarkScheme: 默认淡紫 light/dark(真源在 theme/DefaultScheme.ets, 此处转出)
 * - LightCoursePalette / DarkCoursePalette: 课程色
 * - Typography 样式常量 + Shape 圆角
 * - SleepyThemeContext: 全局主题上下文
 *
 * 全部颜色值与原 Kotlin 逐一对应。
 */

import { WakeUpColorScheme } from './ColorScheme';
import { resolveThemeScheme } from './ThemeResolver';
export { WakeUpColorScheme };
/** 默认淡紫配色的真源在 theme/DefaultScheme.ets(对齐 Android Theme.kt 只有一份) */
export { LightScheme, DarkScheme } from './DefaultScheme';
/** 分段页签/底栏共享的选中色语义 (Android SelectionColors.kt:15-20 的映射, 主题应用路径接线) */
export { SelectionColors, selectionColors } from './SelectionColors';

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
  titleLarge: TypographyStyle; headlineMedium: TypographyStyle; headlineSmall: TypographyStyle; displaySmall: TypographyStyle;
  displayLarge: TypographyStyle; displayMedium: TypographyStyle; headlineLarge: TypographyStyle;
}
export const SleepyTypography: SleepyTypographyData = {
  micro: { fontSize: 9, lineHeight: 11 },
  smallMeta: { fontSize: 10, lineHeight: 14 },
  dayLabel: { fontSize: 13, lineHeight: 18 },
  sectionHead: { fontSize: 15, lineHeight: 22 },
  labelSmall: { fontSize: 11, lineHeight: 16 },
  labelMedium: { fontSize: 12, lineHeight: 16 },
  labelLarge: { fontSize: 14, lineHeight: 20 },
  bodySmall: { fontSize: 12, lineHeight: 16 },
  bodyMedium: { fontSize: 14, lineHeight: 20 },
  bodyLarge: { fontSize: 16, lineHeight: 24 },
  titleSmall: { fontSize: 14, lineHeight: 20 },
  titleMedium: { fontSize: 16, lineHeight: 24 },
  titleLarge: { fontSize: 22, lineHeight: 28 },
  headlineMedium: { fontSize: 28, lineHeight: 36 },
  headlineSmall: { fontSize: 24, lineHeight: 32 },
  displaySmall: { fontSize: 36, lineHeight: 44 },
  displayLarge: { fontSize: 57, lineHeight: 64 },
  displayMedium: { fontSize: 45, lineHeight: 52 },
  headlineLarge: { fontSize: 32, lineHeight: 40 },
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
  extraLarge: 28,
};

// ═══════════════════════════════════════════════════════════════
// Spacing — 统一 4/8vp 间距网格
// 对齐 Android Theme.kt 的 SleepyTheme.Spacing (commit e1b61c5c0 / PR #519),
// 与 Material 3 8dp spacing system 同构。单位: vp (ArkTS 长度单位, 对应 Android 的 dp)。
// 命名保持 xxs/xs/sm/md/lg/xl 与 Android 逐一对应, 便于设置页/子页脚手架跨端对照。
// ═══════════════════════════════════════════════════════════════
export interface SleepySpacingData {
  xxs: number; xs: number; sm: number; md: number; lg: number; xl: number;
}
export const SleepySpacing: SleepySpacingData = {
  xxs: 4,
  xs: 8,
  sm: 12,
  md: 16,
  lg: 24,
  xl: 32,
};

// ═══════════════════════════════════════════════════════════════
// themeColors — 获取当前主题 + 预设的颜色方案
// 组件中统一使用此函数替代 (this.isDark ? DarkScheme : LightScheme)
//
// themeKey 为 "custom:<id>" 时走 CustomSchemeDeriver 派生(对齐 Android
// SleepyThemeProvider), 由 ThemeResolver 统一解析, App 与小组件同源。
// ═══════════════════════════════════════════════════════════════
export function themeColors(isDark: boolean): WakeUpColorScheme {
  return resolveThemeScheme(SleepyThemeContext.themeKey, isDark, null);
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

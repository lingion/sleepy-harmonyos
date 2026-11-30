/**
 * ThemePresets — 5 套主题色预设 + 跟随系统
 * 1:1 翻译 ThemePresets.kt
 *
 * 依赖 theme/DefaultScheme.ets 的默认淡紫配色(不依赖 Theme.ets 的任何导入)。
 *
 * 包含 5 套完整 Light + Dark 的 WakeUpColorScheme:
 *   - default (默认淡紫) — 直接引用 DefaultScheme 的 LightScheme/DarkScheme
 *   - spring  (春绿)
 *   - ocean   (海蓝)
 *   - peach   (蜜桃粉)
 *   - slate   (石板灰)
 *
 * 每套 28 个颜色 × 2 (light+dark) × 5 = 280 + 40 课程色 = 320 颜色值
 */

import { WakeUpColorScheme } from './ColorScheme';
import { LightScheme, DarkScheme } from './DefaultScheme';
import { AppPrefs } from '../utils/AppPrefs';

export class ThemePreset {
  key: string = '';
  light: WakeUpColorScheme;
  dark: WakeUpColorScheme;
  constructor(key: string, light: WakeUpColorScheme, dark: WakeUpColorScheme) {
    this.key = key; this.light = light; this.dark = dark;
  }

  /**
   * 预设主题显示名 — 资源化读取(懒加载, 每次访问现取)。
   * default 用鸿蒙新键 utl_theme_preset_default(base=默认淡紫), 其余四套与
   * Android theme_name_spring/ocean/peach/slate 同名键对齐。Context 未就绪或
   * 读取失败时回落主题 key, 不再内置中文兜底字面量。
   */
  get displayName(): string {
    try {
      return AppPrefs.ctx().resourceManager.getStringByNameSync(presetNameResName(this.key));
    } catch (e) {
      return this.key;
    }
  }
}

/** 预设主题 key → 资源键名映射 — 与 Android ThemePresets.kt nameRes 一一对应 */
function presetNameResName(key: string): string {
  if (key === KEY_DEFAULT) return 'utl_theme_preset_default';
  if (key === KEY_SPRING) return 'theme_name_spring';
  if (key === KEY_OCEAN) return 'theme_name_ocean';
  if (key === KEY_PEACH) return 'theme_name_peach';
  if (key === KEY_SLATE) return 'theme_name_slate';
  return 'utl_theme_preset_default';
}

// ═══════════════════════════════════════════════════════════════
// Keys
// ═══════════════════════════════════════════════════════════════
export const KEY_DEFAULT: string = 'default';
export const KEY_SPRING: string = 'spring';
export const KEY_OCEAN: string  = 'ocean';
export const KEY_PEACH: string  = 'peach';
export const KEY_SLATE: string  = 'slate';
export const KEY_SYSTEM: string = 'system';

// ═══════════════════════════════════════════════════════════════
// Spring (春绿) — 抹茶/植物
// ═══════════════════════════════════════════════════════════════
const SpringLight: WakeUpColorScheme = {
  primary: '#FF386A20',
  onPrimary: '#FFFFFFFF',
  primaryContainer: '#FFB7F397',
  onPrimaryContainer: '#FF002200',

  secondary: '#FF55624C',
  onSecondary: '#FFFFFFFF',
  secondaryContainer: '#FFD9E7CC',
  onSecondaryContainer: '#FF131F0F',

  tertiary: '#FF386666',
  onTertiary: '#FFFFFFFF',
  tertiaryContainer: '#FFBCEBEB',
  onTertiaryContainer: '#FF002020',

  background: '#FFFCFDF6',
  onBackground: '#FF1A1C18',
  surface: '#FFFCFDF6',
  onSurface: '#FF1A1C18',
  surfaceVariant: '#FFDFE4D7',
  onSurfaceVariant: '#FF43483E',

  surfaceContainerLowest: '#FFFFFFFF',
  surfaceContainerLow: '#FFF6F7F0',
  surfaceContainer: '#FFF0F1EA',
  surfaceContainerHigh: '#FFEAEBE5',
  surfaceContainerHighest: '#FFE4E5DF',

  outline: '#FF74796D',
  outlineVariant: '#FFC4C8BC',
  scrim: '#FF000000',

  error: '#FFBA1A1A',
  onError: '#FFFFFFFF',
  errorContainer: '#FFFFDAD6',
  onErrorContainer: '#FF410002',
};

const SpringDark: WakeUpColorScheme = {
  primary: '#FF9CD67D',
  onPrimary: '#FF0A3900',
  primaryContainer: '#FF1E5109',
  onPrimaryContainer: '#FFB7F397',

  secondary: '#FFBDCBB1',
  onSecondary: '#FF273420',
  secondaryContainer: '#FF3D4B35',
  onSecondaryContainer: '#FFD9E7CC',

  tertiary: '#FFA0CFCF',
  onTertiary: '#FF003737',
  tertiaryContainer: '#FF1E4E4E',
  onTertiaryContainer: '#FFBCEBEB',

  background: '#FF1A1C18',
  onBackground: '#FFE3E3DC',
  surface: '#FF1A1C18',
  onSurface: '#FFE3E3DC',
  surfaceVariant: '#FF43483E',
  onSurfaceVariant: '#FFC4C8BC',

  surfaceContainerLowest: '#FF0D0F0C',
  surfaceContainerLow: '#FF22241F',
  surfaceContainer: '#FF262924',
  surfaceContainerHigh: '#FF31332E',
  surfaceContainerHighest: '#FF3C3E39',

  outline: '#FF8E9387',
  outlineVariant: '#FF43483E',
  scrim: '#FF000000',

  error: '#FFFFB4AB',
  onError: '#FF690005',
  errorContainer: '#FF93000A',
  onErrorContainer: '#FFFFDAD6',
};

// ═══════════════════════════════════════════════════════════════
// Ocean (海蓝) — 沉静冷调
// ═══════════════════════════════════════════════════════════════
const OceanLight: WakeUpColorScheme = {
  primary: '#FF0061A4',
  onPrimary: '#FFFFFFFF',
  primaryContainer: '#FFD1E4FF',
  onPrimaryContainer: '#FF001D36',

  secondary: '#FF535F70',
  onSecondary: '#FFFFFFFF',
  secondaryContainer: '#FFD7E3F7',
  onSecondaryContainer: '#FF101C2B',

  tertiary: '#FF6B5778',
  onTertiary: '#FFFFFFFF',
  tertiaryContainer: '#FFF2DAFF',
  onTertiaryContainer: '#FF251431',

  background: '#FFFDFCFF',
  onBackground: '#FF1A1C1E',
  surface: '#FFFDFCFF',
  onSurface: '#FF1A1C1E',
  surfaceVariant: '#FFDFE2EB',
  onSurfaceVariant: '#FF43474E',

  surfaceContainerLowest: '#FFFFFFFF',
  surfaceContainerLow: '#FFF7F8FA',
  surfaceContainer: '#FFEEF0F4',
  surfaceContainerHigh: '#FFE8E9EE',
  surfaceContainerHighest: '#FFE2E3E8',

  outline: '#FF73777F',
  outlineVariant: '#FFC3C7CF',
  scrim: '#FF000000',

  error: '#FFBA1A1A',
  onError: '#FFFFFFFF',
  errorContainer: '#FFFFDAD6',
  onErrorContainer: '#FF410002',
};

const OceanDark: WakeUpColorScheme = {
  primary: '#FF9ECAFF',
  onPrimary: '#FF003258',
  primaryContainer: '#FF00497D',
  onPrimaryContainer: '#FFD1E4FF',

  secondary: '#FFBBC7DB',
  onSecondary: '#FF253140',
  secondaryContainer: '#FF3B4858',
  onSecondaryContainer: '#FFD7E3F7',

  tertiary: '#FFD6BEE4',
  onTertiary: '#FF3B2948',
  tertiaryContainer: '#FF523F5F',
  onTertiaryContainer: '#FFF2DAFF',

  background: '#FF1A1C1E',
  onBackground: '#FFE3E2E6',
  surface: '#FF1A1C1E',
  onSurface: '#FFE3E2E6',
  surfaceVariant: '#FF43474E',
  onSurfaceVariant: '#FFC3C7CF',

  surfaceContainerLowest: '#FF0D0F12',
  surfaceContainerLow: '#FF222426',
  surfaceContainer: '#FF26282C',
  surfaceContainerHigh: '#FF313338',
  surfaceContainerHighest: '#FF3C3E43',

  outline: '#FF8D9199',
  outlineVariant: '#FF43474E',
  scrim: '#FF000000',

  error: '#FFFFB4AB',
  onError: '#FF690005',
  errorContainer: '#FF93000A',
  onErrorContainer: '#FFFFDAD6',
};

// ═══════════════════════════════════════════════════════════════
// Peach (蜜桃粉) — 暖橙
// ═══════════════════════════════════════════════════════════════
const PeachLight: WakeUpColorScheme = {
  primary: '#FF9D4400',
  onPrimary: '#FFFFFFFF',
  primaryContainer: '#FFFFDBC8',
  onPrimaryContainer: '#FF341000',

  secondary: '#FF765848',
  onSecondary: '#FFFFFFFF',
  secondaryContainer: '#FFFFDBC8',
  onSecondaryContainer: '#FF2B160A',

  tertiary: '#FF636032',
  onTertiary: '#FFFFFFFF',
  tertiaryContainer: '#FFE9E4AA',
  onTertiaryContainer: '#FF1E1C00',

  background: '#FFFFFBFF',
  onBackground: '#FF201A17',
  surface: '#FFFFFBFF',
  onSurface: '#FF201A17',
  surfaceVariant: '#FFF4DED4',
  onSurfaceVariant: '#FF52443D',

  surfaceContainerLowest: '#FFFFFFFF',
  surfaceContainerLow: '#FFFFF4ED',
  surfaceContainer: '#FFFCEEE5',
  surfaceContainerHigh: '#FFF6E8DE',
  surfaceContainerHighest: '#FFF0E2D7',

  outline: '#FF85746C',
  outlineVariant: '#FFD7C2B8',
  scrim: '#FF000000',

  error: '#FFBA1A1A',
  onError: '#FFFFFFFF',
  errorContainer: '#FFFFDAD6',
  onErrorContainer: '#FF410002',
};

const PeachDark: WakeUpColorScheme = {
  primary: '#FFFFB689',
  onPrimary: '#FF552100',
  primaryContainer: '#FF783200',
  onPrimaryContainer: '#FFFFDBC8',

  secondary: '#FFE6C0AB',
  onSecondary: '#FF442B1D',
  secondaryContainer: '#FF5D4132',
  onSecondaryContainer: '#FFFFDBC8',

  tertiary: '#FFCCC890',
  onTertiary: '#FF333208',
  tertiaryContainer: '#FF4A481D',
  onTertiaryContainer: '#FFE9E4AA',

  background: '#FF201A17',
  onBackground: '#FFECE0DA',
  surface: '#FF201A17',
  onSurface: '#FFECE0DA',
  surfaceVariant: '#FF52443D',
  onSurfaceVariant: '#FFD7C2B8',

  surfaceContainerLowest: '#FF1A120E',
  surfaceContainerLow: '#FF28221E',
  surfaceContainer: '#FF2D2622',
  surfaceContainerHigh: '#FF38312D',
  surfaceContainerHighest: '#FF433C37',

  outline: '#FFA08D84',
  outlineVariant: '#FF52443D',
  scrim: '#FF000000',

  error: '#FFFFB4AB',
  onError: '#FF690005',
  errorContainer: '#FF93000A',
  onErrorContainer: '#FFFFDAD6',
};

// ═══════════════════════════════════════════════════════════════
// Slate (石板灰) — 中性冷淡
// ═══════════════════════════════════════════════════════════════
const SlateLight: WakeUpColorScheme = {
  primary: '#FF3F4945',
  onPrimary: '#FFFFFFFF',
  primaryContainer: '#FFC3D2CD',
  onPrimaryContainer: '#FF00201C',

  secondary: '#FF4F635E',
  onSecondary: '#FFFFFFFF',
  secondaryContainer: '#FFD2E7E0',
  onSecondaryContainer: '#FF0B1D1A',

  tertiary: '#FF3D6373',
  onTertiary: '#FFFFFFFF',
  tertiaryContainer: '#FFC0E8FA',
  onTertiaryContainer: '#FF001F29',

  background: '#FFFAFDFB',
  onBackground: '#FF191C1B',
  surface: '#FFFAFDFB',
  onSurface: '#FF191C1B',
  surfaceVariant: '#FFDBE5E1',
  onSurfaceVariant: '#FF3F4945',

  surfaceContainerLowest: '#FFFFFFFF',
  surfaceContainerLow: '#FFF4F6F4',
  surfaceContainer: '#FFEEF1EE',
  surfaceContainerHigh: '#FFE8EBE9',
  surfaceContainerHighest: '#FFE2E5E3',

  outline: '#FF6F7975',
  outlineVariant: '#FFBEC9C4',
  scrim: '#FF000000',

  error: '#FFBA1A1A',
  onError: '#FFFFFFFF',
  errorContainer: '#FFFFDAD6',
  onErrorContainer: '#FF410002',
};

const SlateDark: WakeUpColorScheme = {
  primary: '#FFA7C2BD',
  onPrimary: '#FF0E2E29',
  primaryContainer: '#FF25403C',
  onPrimaryContainer: '#FFC3D2CD',

  secondary: '#FFB6CBC4',
  onSecondary: '#FF213530',
  secondaryContainer: '#FF384B47',
  onSecondaryContainer: '#FFD2E7E0',

  tertiary: '#FFA4CCDE',
  onTertiary: '#FF073542',
  tertiaryContainer: '#FF234B5A',
  onTertiaryContainer: '#FFC0E8FA',

  background: '#FF191C1B',
  onBackground: '#FFE0E3E0',
  surface: '#FF191C1B',
  onSurface: '#FFE0E3E0',
  surfaceVariant: '#FF3F4945',
  onSurfaceVariant: '#FFBEC9C4',

  surfaceContainerLowest: '#FF0B0F0E',
  surfaceContainerLow: '#FF212523',
  surfaceContainer: '#FF252927',
  surfaceContainerHigh: '#FF303432',
  surfaceContainerHighest: '#FF3B3F3D',

  outline: '#FF89938F',
  outlineVariant: '#FF3F4945',
  scrim: '#FF000000',

  error: '#FFFFB4AB',
  onError: '#FF690005',
  errorContainer: '#FF93000A',
  onErrorContainer: '#FFFFDAD6',
};

export class ThemePresetDataEntry {
  key: string = '';
  displayName: string = '';
  light: WakeUpColorScheme;
  dark: WakeUpColorScheme;
  constructor(key: string, displayName: string, light: WakeUpColorScheme, dark: WakeUpColorScheme) {
    this.key = key; this.displayName = displayName; this.light = light; this.dark = dark;
  }
}

export class ThemePresetsData {
  all: ThemePreset[] = [];
  constructor() {
    this.all.push(new ThemePreset(KEY_DEFAULT, LightScheme, DarkScheme));
    this.all.push(new ThemePreset(KEY_SPRING, SpringLight, SpringDark));
    this.all.push(new ThemePreset(KEY_OCEAN, OceanLight, OceanDark));
    this.all.push(new ThemePreset(KEY_PEACH, PeachLight, PeachDark));
    this.all.push(new ThemePreset(KEY_SLATE, SlateLight, SlateDark));
  }
  byKey(key: string | null): ThemePreset {
    if (!key) return this.all[0];
    return this.all.find(p => p.key === key) ?? this.all[0];
  }
}

export const THEME_PRESETS: ThemePresetsData = new ThemePresetsData();

export const ALL_PRESETS: ThemePreset[] = THEME_PRESETS.all;
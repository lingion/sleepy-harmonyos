/**
 * DefaultScheme — 默认淡紫 Light/Dark 配色的唯一真源
 *
 * 对齐 Android ui/theme/Theme.kt 的 LightScheme / DarkScheme:
 * Android 全库只有这一份默认配色, 其余模块一律引用它 —
 *   - ui/theme/ThemePresets.kt 的 Default 预设: light = LightScheme, dark = DarkScheme
 *   - ui/theme/CustomSchemeDeriver.kt 的派生模板: if (isDark) DarkScheme else LightScheme
 *
 * 鸿蒙端此前把同一组数值抄了三份(theme/Theme.ets、theme/ThemePresets.ets、
 * utils/CustomTheme.ets), 三份各自漂移过(28 个色值不一致)。本文件是叶子模块
 * (只依赖 theme/ColorScheme.ets 的纯接口), 任何模块都能安全引用, 不产生循环依赖。
 *
 * 颜色值与 Android Theme.kt 逐值对应, 改这里等于改 Android 的同一处。
 */
import { WakeUpColorScheme } from './ColorScheme';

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
  surface: '#FFFEF7FF',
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
  onPrimary: '#FF381E72',
  primaryContainer: '#FF4F378B',
  onPrimaryContainer: '#FFEADDFF',

  secondary: '#FFCCC2DC',
  onSecondary: '#FF332D41',
  secondaryContainer: '#FF4A4458',
  onSecondaryContainer: '#FFE8DEF8',

  tertiary: '#FFEFB8C8',
  onTertiary: '#FF492532',
  tertiaryContainer: '#FF633B48',
  onTertiaryContainer: '#FFFFD8E4',

  background: '#FF141218',
  onBackground: '#FFE6E0E9',
  surface: '#FF141218',
  onSurface: '#FFE6E0E9',
  surfaceVariant: '#FF49454F',
  onSurfaceVariant: '#FFCAC4D0',

  surfaceContainerLowest: '#FF0F0D13',
  surfaceContainerLow: '#FF1D1B20',
  surfaceContainer: '#FF211F26',
  surfaceContainerHigh: '#FF2B2930',
  surfaceContainerHighest: '#FF36343B',

  outline: '#FF938F99',
  outlineVariant: '#FF49454F',
  scrim: '#FF000000',

  error: '#FFF2B8B5',
  onError: '#FF601410',
  errorContainer: '#FF8C1D18',
  onErrorContainer: '#FFF9DEDC',
};

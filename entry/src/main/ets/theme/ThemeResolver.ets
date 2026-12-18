/**
 * ThemeResolver — 主题键 → 完整配色方案的单一解析入口
 *
 * 对齐 Android 两处同源解析:
 *   - app 端:  ui/theme/Theme.kt 的 SleepyThemeProvider
 *               (custom:<id> → CustomSchemeDeriver.derive, 读不到 → 回落默认淡紫)
 *   - 小组件端: widget/WidgetContent.kt 的 resolveSchemePublic
 *               (custom:<id> → CustomSchemeDeriver.derive, 读不到 → 回落默认淡紫)
 *
 * Android 两端共用同一个派生函数, 禁复制算法。鸿蒙端同样把 App 与小组件
 * 收敛到本文件的 resolveThemeScheme(), 保证同一 theme_key 在两端得到同一套色。
 *
 * 平台差异:
 *   - Android 的 "system"(跟随系统)走 Material You 动态取色; 鸿蒙无对应 API,
 *     themeKey='system' 落回默认淡紫预设(与 AppearancePage 的既有说明一致)。
 */
import { Context } from '@kit.AbilityKit';
import abilityDelegatorRegistry from '@ohos.app.ability.abilityDelegatorRegistry';
import { WakeUpColorScheme } from './ColorScheme';
import { THEME_PRESETS, ThemePreset } from './ThemePresets';
import { AppPrefs } from '../utils/AppPrefs';
import { CUSTOM_KEY_PREFIX, CustomTheme, deriveCustomScheme, getCustomThemeById } from '../utils/CustomTheme';

/**
 * 自定义主题的兜底种子 — 与 Android Theme.kt 的 customScheme 回落分支逐值一致:
 *   id="", name="", primary="#6750A4", secondary="#625B71", tertiary="#7D5260",
 *   surfaceHue=265.0, surfaceChroma=8.0, createdAt=0L
 * 已删/损坏的自定义主题回落到这套默认淡紫(不是普通预设的 key 命中)。
 */
const FALLBACK_CUSTOM_THEME: CustomTheme = {
  id: '',
  name: '',
  primary: '#6750A4',
  secondary: '#625B71',
  tertiary: '#7D5260',
  surfaceHue: 265.0,
  surfaceChroma: 8.0,
  createdAt: 0
};

/** themeKey 是否为自定义主题键("custom:<id>") */
export function isCustomThemeKey(themeKey: string): boolean {
  return themeKey.startsWith(CUSTOM_KEY_PREFIX);
}

/**
 * 应用级 Context — 读自定义主题存储(preferences)用。
 * 小组件渲染进程没有页面 context, 用 AbilityDelegator 的 app context。
 * 取不到时返回 null, 调用方按"自定义主题读不到"回落默认淡紫。
 */
export function appContext(): Context | null {
  // 优先用 AppPrefs.context(小组件扩展进程在 ScheduleWidget.onAddForm/onUpdateForm
  // 里已落定), 没有才退到 AbilityDelegator — 后者只在测试工具下才非空,
  // 生产环境必抛 TypeError, 不作为常规兜底路径。
  if (AppPrefs.context !== null) return AppPrefs.context;
  try {
    return abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
  } catch (e) {
    console.error('ThemeResolver: getAppContext failed', e);
    return null;
  }
}

/**
 * 按主题键取完整配色方案。
 *
 * @param themeKey  AppPrefs 的 theme_key 值(预设 key / "custom:<id>" / "system")
 * @param isDark    深浅模式
 * @param context   读自定义主题存储用的 context; null 时自动取 app context, 仍取不到 → 回落默认淡紫
 */
export function resolveThemeScheme(themeKey: string, isDark: boolean, context: Context | null): WakeUpColorScheme {
  // ── 自定义主题: CustomSchemeDeriver 派生, 与 Android 同源 ──
  if (isCustomThemeKey(themeKey)) {
    const id: string = themeKey.substring(CUSTOM_KEY_PREFIX.length);
    const ctx: Context | null = context !== null ? context : appContext();
    let custom: CustomTheme | null = null;
    if (ctx !== null) {
      custom = getCustomThemeById(ctx, id);
    }
    const seed: CustomTheme = custom !== null ? custom : FALLBACK_CUSTOM_THEME;
    return deriveCustomScheme(seed, isDark);
  }

  // ── 预设主题 ──
  const preset: ThemePreset = THEME_PRESETS.byKey(themeKey);
  return isDark ? preset.dark : preset.light;
}

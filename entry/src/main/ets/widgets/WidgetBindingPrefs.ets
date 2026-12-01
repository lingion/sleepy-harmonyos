/**
 * WidgetBindingPrefs — 小组件全局一档配置的读写层 (滚动开关 / 紧凑窗口方向)。
 *
 * Android 真源对照 (只读源: sleepy-parity-source-20261129):
 *   - widget/WidgetScrollStore.kt + WidgetScrollCore.kt
 *     Android 是 per-widgetId 一档 (widget_scroll_prefs 文件, key = scroll_<widgetId>,
 *     显式值 ?: 旧全局 AppPrefs.isWidgetScrollEnabled, 出厂默认 false = FIXED 固定窗口)。
 *   - widget/WidgetCompactWindowStore.kt + WidgetCompactWindowCore.kt
 *     Android 是 per-widgetId 一档 (widget_compact_window_prefs 文件,
 *     key = compact_today_first_<widgetId>, 显式值 ?: 旧全局
 *     AppPrefs.isCompactWindowTodayFirst, 出厂默认 true = 今日居第一位)。
 *
 * 鸿蒙端差异 (已核实): ArkTS Form Kit 没有 per-instance 的应用侧存储载体
 *   (formProvider API 只有 updateForm / getFormsInfo / setFormNextRefreshTime 等,
 *   没有 per-form prefs), 因此两键在鸿蒙端都是全局一档。
 *
 * 存储位置: 与 AppPrefs 同一个 preferences 文件 ('sleepy_prefs')。
 *   - KEY_WIDGET_SCROLL_ENABLED 从 utils/AppPrefs 导入 (那里已有键常量但此前无读写函数,
 *     是死键; 本文件把它接活: 设置页写入 → 本文件读出 → ScheduleWidget 写进 payload →
 *     卡片侧 @LocalStorageProp 订阅, 三段都真实)。
 *   - compact_window_today_first 沿用 Android AppPrefs.kt:98 的键名字符串, 便于两端对齐;
 *     鸿蒙端 AppPrefs 尚无此键的访问器, 先落在这里 (不擅自改 utils/AppPrefs.ets)。
 *
 * 为什么不走 AppPrefs.readPrefWithoutContext: 小组件扩展进程持有 this.context
 *   (FormExtensionAbility context, 与 AppPrefs.isWidgetUseAlias(this.context) 同款),
 *   getPreferencesSync 在扩展进程同样可用, 无需 context 兜底路径。
 */
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { KEY_WIDGET_SCROLL_ENABLED } from '../utils/AppPrefs';

/** 与 utils/AppPrefs.ets 的私有 FILE 常量同值 — 两个键共用同一 preferences 文件 */
const PREFS_FILE = 'sleepy_prefs';

/**
 * 紧凑窗口方向键 — 键名字符串沿用 Android AppPrefs.kt:98
 * (KEY_COMPACT_WINDOW_TODAY_FIRST = "compact_window_today_first", 默认 true)。
 */
export const KEY_COMPACT_TODAY_FIRST = 'compact_window_today_first';

/**
 * payload 键 — 卡片侧 (widgets/WidgetCards.ets) 应订阅的名字:
 *   @LocalStorageProp('scrollEnabled') scrollEnabled: number = 0;
 * 1 = 允许滚动, 0 = FIXED 固定窗口 (与 Android 出厂默认一致)。
 */
export const PAYLOAD_KEY_SCROLL_ENABLED = 'scrollEnabled';

/**
 * payload 键 — 两日卡片窗口方向:
 *   @LocalStorageProp('compactTodayFirst') compactTodayFirst: number = 1;
 * 1 = 今日居第一位 (今天/明天), 0 = 今日居第二位 (昨天/今天)。
 */
export const PAYLOAD_KEY_COMPACT_TODAY_FIRST = 'compactTodayFirst';

function getPrefs(context: Context): preferences.Preferences | null {
  try {
    return preferences.getPreferencesSync(context, { name: PREFS_FILE });
  } catch (e) {
    console.error('WidgetBindingPrefs: getPreferencesSync failed', e);
    return null;
  }
}

/**
 * 强制滚动 (实验) 开关 — 对齐 Android AppPrefs.isWidgetScrollEnabled
 * (AppPrefs.kt:955, getBoolean(KEY_WIDGET_SCROLL_ENABLED, false), 出厂默认 false)。
 */
export function isWidgetScrollEnabled(context: Context): boolean {
  const prefs = getPrefs(context);
  if (prefs === null) return false;
  try {
    const value = prefs.getSync(KEY_WIDGET_SCROLL_ENABLED, false);
    return (value as boolean) === true;
  } catch (e) {
    console.error('WidgetBindingPrefs: read scrollEnabled failed', e);
    return false;
  }
}

export function setWidgetScrollEnabled(context: Context, v: boolean): void {
  const prefs = getPrefs(context);
  if (prefs === null) return;
  try {
    prefs.putSync(KEY_WIDGET_SCROLL_ENABLED, v);
    prefs.flush();
  } catch (e) {
    console.error('WidgetBindingPrefs: write scrollEnabled failed', e);
  }
}

/**
 * 紧凑窗口方向 — 对齐 Android AppPrefs.isCompactWindowTodayFirst
 * (AppPrefs.kt:654, getBoolean(KEY_COMPACT_WINDOW_TODAY_FIRST, true), 出厂默认 true)。
 */
export function isCompactTodayFirst(context: Context): boolean {
  const prefs = getPrefs(context);
  if (prefs === null) return true;
  try {
    const value = prefs.getSync(KEY_COMPACT_TODAY_FIRST, true);
    return (value as boolean) !== false;
  } catch (e) {
    console.error('WidgetBindingPrefs: read compactTodayFirst failed', e);
    return true;
  }
}

export function setCompactTodayFirst(context: Context, v: boolean): void {
  const prefs = getPrefs(context);
  if (prefs === null) return;
  try {
    prefs.putSync(KEY_COMPACT_TODAY_FIRST, v);
    prefs.flush();
  } catch (e) {
    console.error('WidgetBindingPrefs: write compactTodayFirst failed', e);
  }
}

// ═══════════════════════════════════════════════════════════════════
// WeekGrid 宽档日期标签侧 — 对齐 Android WeekGridWideSettingsStore:
//   Android 是 per-widgetId 一档 (widget_wide_grid prefs, key = side_<widgetId>,
//   LEFT/RIGHT 字符串; mode 由 receiver 类名固定, 不持久化)。
//   鸿蒙端与滚动/紧凑窗口同因 (Form Kit 无 per-instance 应用侧存储) 走全局一档;
//   mode 由 form 名固定 (WeekGridWideWidgetCard=竖排, WeekGridWideHWidgetCard=横排)。
// ═══════════════════════════════════════════════════════════════════
export const KEY_WIDE_GRID_LABEL_SIDE = 'wide_grid_label_side';

/** payload 键 — 宽档卡片侧订阅: 1 = 标签在左, 2 = 标签在右 (Android WeekGridWideLabelSide 同构) */
export const PAYLOAD_KEY_WIDE_LABEL_SIDE = 'labelSide';

/** 默认 LEFT — 对齐 Android WeekGridWideLabelSide.LEFT 缺省 */
export function isWideGridLabelRight(context: Context): boolean {
  const prefs = getPrefs(context);
  if (prefs === null) return false;
  try {
    const value = prefs.getSync(KEY_WIDE_GRID_LABEL_SIDE, 'LEFT');
    return (value as string) === 'RIGHT';
  } catch (e) {
    console.error('WidgetBindingPrefs: read wide label side failed', e);
    return false;
  }
}

export function setWideGridLabelRight(context: Context, v: boolean): void {
  const prefs = getPrefs(context);
  if (prefs === null) return;
  try {
    prefs.putSync(KEY_WIDE_GRID_LABEL_SIDE, v ? 'RIGHT' : 'LEFT');
    prefs.flush();
  } catch (e) {
    console.error('WidgetBindingPrefs: write wide label side failed', e);
  }
}

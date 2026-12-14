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
import { PrefsMirror } from '../utils/PrefsMirror';

const PREFS_FILE = 'sleepy_prefs';
const INSTANCE_FILE = 'widget_instance_prefs';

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
    const value = PrefsMirror.resolve<boolean>(PREFS_FILE, KEY_WIDGET_SCROLL_ENABLED,
      prefs.getSync(KEY_WIDGET_SCROLL_ENABLED, false) as boolean, false);
    return value === true;
  } catch (e) {
    console.error('WidgetBindingPrefs: read scrollEnabled failed', e);
    return false;
  }
}

export function setWidgetScrollEnabled(context: Context, v: boolean): void {
  const prefs = getPrefs(context);
  if (prefs === null) return;
  PrefsMirror.set(PREFS_FILE, KEY_WIDGET_SCROLL_ENABLED, v);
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
    const value = PrefsMirror.resolve<boolean>(PREFS_FILE, KEY_COMPACT_TODAY_FIRST,
      prefs.getSync(KEY_COMPACT_TODAY_FIRST, true) as boolean, true);
    return value !== false;
  } catch (e) {
    console.error('WidgetBindingPrefs: read compactTodayFirst failed', e);
    return true;
  }
}

export function setCompactTodayFirst(context: Context, v: boolean): void {
  const prefs = getPrefs(context);
  if (prefs === null) return;
  PrefsMirror.set(PREFS_FILE, KEY_COMPACT_TODAY_FIRST, v);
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
    const value = PrefsMirror.resolve<string>(PREFS_FILE, KEY_WIDE_GRID_LABEL_SIDE,
      prefs.getSync(KEY_WIDE_GRID_LABEL_SIDE, 'LEFT') as string, 'LEFT');
    return value === 'RIGHT';
  } catch (e) {
    console.error('WidgetBindingPrefs: read wide label side failed', e);
    return false;
  }
}

export function setWideGridLabelRight(context: Context, v: boolean): void {
  const prefs = getPrefs(context);
  if (prefs === null) return;
  PrefsMirror.set(PREFS_FILE, KEY_WIDE_GRID_LABEL_SIDE, v ? 'RIGHT' : 'LEFT');
  try {
    prefs.putSync(KEY_WIDE_GRID_LABEL_SIDE, v ? 'RIGHT' : 'LEFT');
    prefs.flush();
  } catch (e) {
    console.error('WidgetBindingPrefs: write wide label side failed', e);
  }
}

// ═══════════════════════════════════════════════════════════════
// 每实例设置 — formId 作 preferences 键，语义对齐 Android per-widgetId stores。
// 缺失值回退旧全局键，保证升级前已放置的小组件行为不变。
// ═══════════════════════════════════════════════════════════════
export const KEY_WIDGET_TABLE_BINDING_PREFIX = 'widget_table_binding_';
export const KEY_WIDGET_SCROLL_PREFIX = 'widget_scroll_enabled_';
export const KEY_WIDGET_COMPACT_PREFIX = 'widget_compact_today_first_';
export const KEY_WIDGET_LABEL_SIDE_PREFIX = 'widget_wide_grid_label_side_';

function getWidgetPrefs(context: Context): preferences.Preferences | null {
  try {
    return preferences.getPreferencesSync(context, { name: 'widget_instance_prefs' });
  } catch (e) {
    console.error('WidgetBindingPrefs: getWidgetPrefs failed', e);
    return null;
  }
}

function readNumber(context: Context, key: string): number | null {
  const prefs = getWidgetPrefs(context);
  let raw: preferences.ValueType = -1;
  if (prefs !== null) {
    try {
      raw = prefs.getSync(key, -1);
    } catch (e) {
      console.error(`WidgetBindingPrefs: read ${key} failed`, e);
    }
  }
  raw = PrefsMirror.resolve<preferences.ValueType>(INSTANCE_FILE, key, raw, -1);
  const value = Number(raw);
  return Number.isFinite(value) && value > 0 ? value : null;
}

function writeNumber(context: Context, key: string, value: number): void {
  PrefsMirror.set(INSTANCE_FILE, key, value);
  const prefs = getWidgetPrefs(context);
  if (prefs === null) return;
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (e) {
    console.error(`WidgetBindingPrefs: write ${key} failed`, e);
  }
}

function readBoolean(context: Context, key: string): boolean | null {
  const prefs = getWidgetPrefs(context);
  if (prefs !== null) {
    try {
      if (prefs.hasSync(key)) {
        const value = prefs.getSync(key, false);
        return (value as boolean) === true;
      }
    } catch (e) {
      console.error(`WidgetBindingPrefs: read ${key} failed`, e);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(INSTANCE_FILE, key);
  return mirrored !== undefined ? mirrored === true : null;
}

function writeBoolean(context: Context, key: string, value: boolean): void {
  PrefsMirror.set(INSTANCE_FILE, key, value);
  const prefs = getWidgetPrefs(context);
  if (prefs === null) return;
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (e) {
    console.error(`WidgetBindingPrefs: write ${key} failed`, e);
  }
}

function readLabelSide(context: Context, key: string): boolean | null {
  const prefs = getWidgetPrefs(context);
  if (prefs !== null) {
    try {
      if (prefs.hasSync(key)) {
        const value = prefs.getSync(key, 'LEFT');
        return (value as string) === 'RIGHT';
      }
    } catch (e) {
      console.error(`WidgetBindingPrefs: read ${key} failed`, e);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(INSTANCE_FILE, key);
  return mirrored !== undefined ? mirrored === 'RIGHT' : null;
}

function writeLabelSide(context: Context, key: string, right: boolean): void {
  PrefsMirror.set(INSTANCE_FILE, key, right ? 'RIGHT' : 'LEFT');
  const prefs = getWidgetPrefs(context);
  if (prefs === null) return;
  try {
    prefs.putSync(key, right ? 'RIGHT' : 'LEFT');
    prefs.flush();
  } catch (e) {
    console.error(`WidgetBindingPrefs: write ${key} failed`, e);
  }
}

export function getWidgetTableBinding(context: Context, formId: string): number | null {
  return readNumber(context, KEY_WIDGET_TABLE_BINDING_PREFIX + formId);
}

export function setWidgetTableBinding(context: Context, formId: string, tableId: number | null): void {
  const key = KEY_WIDGET_TABLE_BINDING_PREFIX + formId;
  if (tableId === null) {
    PrefsMirror.delete(INSTANCE_FILE, key);
    const prefs = getWidgetPrefs(context);
    if (prefs !== null) {
      try {
        prefs.deleteSync(key);
        prefs.flush();
      } catch (e) {
        console.error('WidgetBindingPrefs: delete table binding failed', e);
      }
    }
    return;
  }
  writeNumber(context, key, tableId);
}

export function isWidgetScrollEnabledFor(context: Context, formId: string): boolean {
  const explicit = readBoolean(context, KEY_WIDGET_SCROLL_PREFIX + formId);
  return explicit !== null ? explicit : isWidgetScrollEnabled(context);
}

export function setWidgetScrollEnabledFor(context: Context, formId: string, enabled: boolean): void {
  writeBoolean(context, KEY_WIDGET_SCROLL_PREFIX + formId, enabled);
}

export function isCompactTodayFirstFor(context: Context, formId: string): boolean {
  const explicit = readBoolean(context, KEY_WIDGET_COMPACT_PREFIX + formId);
  return explicit !== null ? explicit : isCompactTodayFirst(context);
}

export function setCompactTodayFirstFor(context: Context, formId: string, enabled: boolean): void {
  writeBoolean(context, KEY_WIDGET_COMPACT_PREFIX + formId, enabled);
}

export function isWideGridLabelRightFor(context: Context, formId: string): boolean {
  const explicit = readLabelSide(context, KEY_WIDGET_LABEL_SIDE_PREFIX + formId);
  return explicit !== null ? explicit : isWideGridLabelRight(context);
}

export function setWideGridLabelRightFor(context: Context, formId: string, right: boolean): void {
  writeLabelSide(context, KEY_WIDGET_LABEL_SIDE_PREFIX + formId, right);
}

/**
 * 实例移除清理 — Android 各 Provider.onDeleted 的并集:
 * WidgetBindingStore.remove + WidgetScrollStore.remove +
 * WidgetCompactWindowStore.remove + WeekGridWideSettingsStore.remove。
 * formId 可能被系统复用, 不清会让新实例继承前任偏好。
 */
export function removeWidgetInstancePrefs(context: Context, formId: string): void {
  const prefs = getWidgetPrefs(context);
  if (prefs === null) return;
  try {
    prefs.deleteSync(KEY_WIDGET_TABLE_BINDING_PREFIX + formId);
    prefs.deleteSync(KEY_WIDGET_SCROLL_PREFIX + formId);
    prefs.deleteSync(KEY_WIDGET_COMPACT_PREFIX + formId);
    prefs.deleteSync(KEY_WIDGET_LABEL_SIDE_PREFIX + formId);
    prefs.flush();
  } catch (e) {
    console.error('WidgetBindingPrefs: remove instance prefs failed', e);
  }
}

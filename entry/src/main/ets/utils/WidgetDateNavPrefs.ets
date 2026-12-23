/**
 * 今日系小组件日期导航存储 — Android TodayDateNavCore/TodayDateNavStore 1:1 (formId 维度)。
 *
 * 状态语义: 每个 formId 存 (selectedEpochDay, anchorEpochDay)。
 * - anchor == 今天的 epochDay → 用户处于导航态, 显示 selected
 * - anchor 已跨天 (stale) → 显示今天 (Android R5: 到新的一天回到今天)
 * 偏移钳制在 ±92 天 (约一学期浏览范围), 防止连点箭头推到荒谬位置。
 *
 * 鸿蒙载体 = preferences (键形状与 Android SharedPreferences 同构, 值为 number)。
 * 渲染端只读 (todayNavTarget), 事件端写 (shiftTodayNav/removeTodayNav)。
 */
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { PrefsMirror } from './PrefsMirror';

const PREFS_NAME: string = 'widget_today_nav';
const KEY_SEL_PREFIX: string = 'today_nav_sel_';
const KEY_ANCHOR_PREFIX: string = 'today_nav_anchor_';
const MAX_ABS_OFFSET_DAYS: number = 92;

/** 一条导航态 — Android TodayDateNavCore.Entry 同义 */
class NavEntry {
  selectedEpochDay: number = 0;
  anchorEpochDay: number = 0;
}

/** 本地零点 epochDay — Android LocalDate.toEpochDay 同义 */
function epochDayOf(date: Date): number {
  const localMidnight: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  return Math.round(localMidnight.getTime() / 86400000);
}

/** epochDay → 本地零点 Date */
function dateOfEpochDay(epoch: number): Date {
  return new Date(epoch * 86400000);
}

/** 读 preferences 全量 → Map<key, number> */
function loadAll(prefs: preferences.Preferences): Map<string, number> {
  const out: Map<string, number> = new Map<string, number>();
  try {
    const all: Record<string, preferences.ValueType> = prefs.getAllSync() as Record<string, preferences.ValueType>;
    for (const k of Object.keys(all)) {
      const v: preferences.ValueType = all[k];
      if (typeof v === 'number') {
        out.set(k, v);
      }
    }
  } catch (e) {
    console.error('WidgetDateNavPrefs: getAllSync failed', e);
  }
  // Previewer 原生缺键时补镜像 (真机原生值优先)
  const mirrored: Map<string, preferences.ValueType> = PrefsMirror.entries(PREFS_NAME);
  mirrored.forEach((v: preferences.ValueType, k: string): void => {
    if (typeof v === 'number' && !out.has(k)) {
      out.set(k, v);
    }
  });
  return out;
}

/** 解析该 formId 的 entry; sel 或 anchor 缺失 → null (Android parseAll/read 同义) */
function readEntry(prefs: preferences.Preferences, formId: string): NavEntry | null {
  const all: Map<string, number> = loadAll(prefs);
  const sel: number | undefined = all.get(KEY_SEL_PREFIX + formId);
  const anchor: number | undefined = all.get(KEY_ANCHOR_PREFIX + formId);
  if (sel === undefined || anchor === undefined) {
    return null;
  }
  const e: NavEntry = new NavEntry();
  e.selectedEpochDay = sel;
  e.anchorEpochDay = anchor;
  return e;
}

/**
 * 决定实际渲染日期 — 无 entry / 锚点失效 → today; 锚点有效 → selected。
 */
function resolveTargetEpochDay(entry: NavEntry | null, todayEpoch: number): number {
  if (entry !== null && entry.anchorEpochDay === todayEpoch) {
    return entry.selectedEpochDay;
  }
  return todayEpoch;
}

function openPrefs(context: Context): preferences.Preferences {
  return preferences.getPreferencesSync(context, { name: PREFS_NAME });
}

/**
 * 丢弃本进程的内存副本, 下次读取直接来自磁盘。
 * 翻页状态由卡片扩展进程写入; 主 App 推送前不刷新的话会把卡面翻回旧日期。
 */
export function reloadTodayNav(context: Context): void {
  try {
    preferences.removePreferencesFromCacheSync(context, { name: PREFS_NAME });
    PrefsMirror.clear(PREFS_NAME);
  } catch (e) {
    console.error('WidgetDateNavPrefs: reload failed', e);
  }
}

/** 渲染端读: 该 formId 应渲染的日期 (无状态 → today) */
export function todayNavTarget(context: Context, formId: string, today: Date): Date {
  const prefs: preferences.Preferences = openPrefs(context);
  const entry: NavEntry | null = readEntry(prefs, formId);
  const todayEpoch: number = epochDayOf(today);
  return dateOfEpochDay(resolveTargetEpochDay(entry, todayEpoch));
}

/**
 * true = 手动导航态仍有效 — Android TodayDateNavStore.hasNavigation (v110 增量):
 * 仅锚点仍属于今天时，手动导航才覆盖自动最近有课日; 跨天后锚点失效不再抑制跳转。
 */
export function hasTodayNavigation(context: Context, formId: string, today: Date): boolean {
  const prefs: preferences.Preferences = openPrefs(context);
  const entry: NavEntry | null = readEntry(prefs, formId);
  return entry !== null && entry.anchorEpochDay === epochDayOf(today);
}

/**
 * 事件端写: 选择显式日期 (含最近有课日/今天往返钮) — Android TodayDateNavStore.select 1:1。
 * selected = target, anchor 刷新为 today。
 */
export function selectTodayNav(context: Context, formId: string, today: Date, target: Date): void {
  const prefs: preferences.Preferences = openPrefs(context);
  PrefsMirror.set(PREFS_NAME, KEY_SEL_PREFIX + formId, epochDayOf(target));
  PrefsMirror.set(PREFS_NAME, KEY_ANCHOR_PREFIX + formId, epochDayOf(today));
  prefs.putSync(KEY_SEL_PREFIX + formId, epochDayOf(target));
  prefs.putSync(KEY_ANCHOR_PREFIX + formId, epochDayOf(today));
  prefs.flush();
}

/** 事件端写: 推进 ±deltaDays (锚点刷新为 today), 钳制 ±92 天 */
export function shiftTodayNav(context: Context, formId: string, today: Date, deltaDays: number): void {
  const prefs: preferences.Preferences = openPrefs(context);
  const entry: NavEntry | null = readEntry(prefs, formId);
  const todayEpoch: number = epochDayOf(today);
  const base: number = resolveTargetEpochDay(entry, todayEpoch);
  let offset: number = base - todayEpoch + deltaDays;
  if (offset > MAX_ABS_OFFSET_DAYS) {
    offset = MAX_ABS_OFFSET_DAYS;
  }
  if (offset < -MAX_ABS_OFFSET_DAYS) {
    offset = -MAX_ABS_OFFSET_DAYS;
  }
  PrefsMirror.set(PREFS_NAME, KEY_SEL_PREFIX + formId, todayEpoch + offset);
  PrefsMirror.set(PREFS_NAME, KEY_ANCHOR_PREFIX + formId, todayEpoch);
  prefs.putSync(KEY_SEL_PREFIX + formId, todayEpoch + offset);
  prefs.putSync(KEY_ANCHOR_PREFIX + formId, todayEpoch);
  prefs.flush();
}

/** 事件端写: 重置为「今天」(删两条键 = 无导航态) */
export function removeTodayNav(context: Context, formId: string): void {
  const prefs: preferences.Preferences = openPrefs(context);
  PrefsMirror.delete(PREFS_NAME, KEY_SEL_PREFIX + formId);
  PrefsMirror.delete(PREFS_NAME, KEY_ANCHOR_PREFIX + formId);
  prefs.deleteSync(KEY_SEL_PREFIX + formId);
  prefs.deleteSync(KEY_ANCHOR_PREFIX + formId);
  prefs.flush();
}

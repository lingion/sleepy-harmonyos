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
  const all: Record<string, preferences.ValueType> = prefs.getAllSync() as Record<string, preferences.ValueType>;
  for (const k of Object.keys(all)) {
    const v: preferences.ValueType = all[k];
    if (typeof v === 'number') {
      out.set(k, v);
    }
  }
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

/** 渲染端读: 该 formId 应渲染的日期 (无状态 → today) */
export function todayNavTarget(context: Context, formId: string, today: Date): Date {
  const prefs: preferences.Preferences = openPrefs(context);
  const entry: NavEntry | null = readEntry(prefs, formId);
  const todayEpoch: number = epochDayOf(today);
  return dateOfEpochDay(resolveTargetEpochDay(entry, todayEpoch));
}

/** true = 用户曾手动翻过日期 (导航态抑制「最近有课日跳转」) */
export function hasTodayNavigation(context: Context, formId: string): boolean {
  const prefs: preferences.Preferences = openPrefs(context);
  return readEntry(prefs, formId) !== null;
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
  prefs.putSync(KEY_SEL_PREFIX + formId, todayEpoch + offset);
  prefs.putSync(KEY_ANCHOR_PREFIX + formId, todayEpoch);
  prefs.flush();
}

/** 事件端写: 重置为「今天」(删两条键 = 无导航态) */
export function removeTodayNav(context: Context, formId: string): void {
  const prefs: preferences.Preferences = openPrefs(context);
  prefs.deleteSync(KEY_SEL_PREFIX + formId);
  prefs.deleteSync(KEY_ANCHOR_PREFIX + formId);
  prefs.flush();
}

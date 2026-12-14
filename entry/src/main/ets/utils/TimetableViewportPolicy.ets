/**
 * TimetableViewportPolicy — 课表视口/行高/缩放策略 (纯逻辑, 无 ArkUI 组件)
 *
 * 1:1 移植自 Android app/src/main/java/com/lingion/sleepy/util/TimetableViewportPolicy.kt (279 行)。
 * Kotlin object → ArkTS 同名 facade 类静态成员, 调用点与 Android 同形:
 *   TimetableViewportPolicy.selectVisibleSlots(...) / .fitRowHeightDp(...) / .capturePinchAnchor(...)
 *
 * 鸿蒙差异 (语义等价, 已注释标注):
 *   - Android LocalTime → 鸿蒙端当日分钟数 (parseEveningStart/courseInterval 走
 *     MealBreakDetector.parseHHmm, Java LocalTime.parse 同严格度, 非法 → -1 当 null)。
 *   - Kotlin Pair<List<TimeSlot>, Int> → VisibleSlots 类; Pair<Int,Int> → [number, number] 元组。
 *   - 文件尾部附 grid_evening_start / grid_auto_hide_empty_evening 两键读写层 —
 *     AppPrefs.ets 只导出键常量无读写函数 (AppPrefs.ets:77/79), AppPrefs.ets 一行不许改 (任务铁律)。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { CourseEntity } from '../model/ScheduleData';
import { TimeSlot, courseTimeParts } from './TimeTableUtils';
import { parseHHmm } from './MealBreakDetector';
import { KEY_GRID_EVENING_START, KEY_GRID_AUTO_HIDE_EMPTY_EVENING } from './AppPrefs';
import { PrefsMirror } from './PrefsMirror';

// ─── 常量 — Android TimetableViewportPolicy.kt:16-25 ─────

export const DEFAULT_ROW_DP: number = 56;
export const FIXED_ROW_DP: number = 52; // 原固定行高 (issue#8 时代 d(52f)) — 实验室自适应关闭时的基座
export const MIN_ROW_DP: number = 36;
export const MAX_ROW_DP: number = 96;
/** 网格行间 gap(与 CourseTableView gapH = 4dp×scale 同值), 占位行几何检测用 (kotlin:22)。 */
export const ROW_GAP_DP: number = 4;
export const VERTICAL_GESTURE_THRESHOLD_DP: number = 8;
export const VERTICAL_DOMINANCE_RATIO: number = 1.25;
/** Android EVENING_START = LocalTime.of(18, 0) (kotlin:25) → 当日分钟数 */
export const EVENING_START_MINUTES: number = 18 * 60;

// ─── 数据模型 ────────────────────────────────────────────

/** VisibleSlots — Android data class VisibleSlots (kotlin:31-34) */
export class VisibleSlots {
  slots: TimeSlot[];
  hiddenEveningCount: number;
  constructor(slots: TimeSlot[], hiddenEveningCount: number = 0) {
    this.slots = slots;
    this.hiddenEveningCount = hiddenEveningCount;
  }
}

/** PinchAnchor — Android data class PinchAnchor (kotlin:179-184) */
export class PinchAnchor {
  /** 手势起点滚动偏移 (px, scrollState.value) */
  startScrollPx: number;
  /** 锚点上方的加权行数 (yOfRows 的 acc 口径, 含长休折权) */
  weightedRowsAbove: number;
  constructor(startScrollPx: number, weightedRowsAbove: number) {
    this.startScrollPx = startScrollPx;
    this.weightedRowsAbove = weightedRowsAbove;
  }
}

/** 夹到 [min, max] — 对齐 Android coerceIn */
function clampF(v: number, min: number, max: number): number {
  if (v < min) return min;
  if (v > max) return max;
  return v;
}

/**
 * parseEveningStart — Android TimetableViewportPolicy.kt:28-29。
 * 用户自定义晚间起始 "HH:mm"; 解析失败回退 18:00 (2026-09-16: 不再机械 18:00)。
 */
export function parseEveningStart(raw: string | null): number {
  if (raw !== null) {
    const parsed: number = parseHHmm(raw);
    if (parsed >= 0) {
      return parsed;
    }
  }
  return EVENING_START_MINUTES;
}

// ─── courseInterval — Android TimetableViewportPolicy.kt:253-278 (文件内私有) ──

/** 课程有效时间区间 [start, end] (当日分钟数); 无法解析 → null */
function courseInterval(course: CourseEntity, timeSlots: TimeSlot[], timeJson: string | null): [number, number] | null {
  // Android kotlin:258-267 mapped = timeJson?.let { TimeTableUtils.courseTimeParts(...) }
  let mapped: [string, string] | null = null;
  if (timeJson !== null) {
    mapped = courseTimeParts(course.startNode, course.step, timeJson,
      course.ownTime, course.startTime, course.endTime);
  }
  let startStr: string | null = null;
  let endStr: string | null = null;
  if (mapped !== null) {
    startStr = mapped[0];
    endStr = mapped[1];
  } else {
    // Android kotlin:268-274 兜底: 按 nodeStart 找 first/last, first.displayStart to last.displayEnd
    const endNode: number = course.startNode + Math.max(course.step, 1) - 1;
    let first: TimeSlot | null = null;
    let last: TimeSlot | null = null;
    for (let i = 0; i < timeSlots.length; i++) {
      const slot: TimeSlot = timeSlots[i];
      if (slot.nodeStart === course.startNode && first === null) {
        first = slot;
      }
      if (slot.nodeStart === endNode && last === null) {
        last = slot;
      }
    }
    if (first === null || last === null) {
      return null;
    }
    startStr = first.displayStart;
    endStr = last.displayEnd;
  }
  if (startStr === null || endStr === null) {
    return null;
  }
  // Android kotlin:275-277 LocalTime.parse(parts.first/second) 失败 → null; end > start 才有效
  const start: number = parseHHmm(startStr);
  const end: number = parseHHmm(endStr);
  if (start < 0 || end < 0) {
    return null;
  }
  return end > start ? [start, end] : null;
}

// ─── 偏好读写层 (grid_evening_start / grid_auto_hide_empty_evening, AppPrefs.ets 不动) ──

const PREFS_FILE: string = 'sleepy_prefs';

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: PREFS_FILE });
  } catch (e) {
    console.error('TimetableViewportPolicy: getPreferencesSync failed', e);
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
      console.error('TimetableViewportPolicy: readPref failed', e, key);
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
    console.error('TimetableViewportPolicy: writePref failed', e, key);
  }
}

// ─── AppStorage 广播键 (写即广播, 渲染层 @StorageProp 订阅) ──

export const STORAGE_KEY_GRID_EVENING_START: string = 'sleepy_grid_evening_start';
export const STORAGE_KEY_GRID_AUTO_HIDE_EMPTY_EVENING: string = 'sleepy_grid_auto_hide_empty_evening';

/** isGridAutoHideEmptyEvening — Android AppPrefs.kt:750-751, 默认 false */
export function isGridAutoHideEmptyEvening(context: Context): boolean {
  return readPref<boolean>(context, KEY_GRID_AUTO_HIDE_EMPTY_EVENING, false);
}

/** setGridAutoHideEmptyEvening — Android AppPrefs.kt:753-756 */
export function setGridAutoHideEmptyEvening(context: Context, v: boolean): void {
  writePref(context, KEY_GRID_AUTO_HIDE_EMPTY_EVENING, v);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_AUTO_HIDE_EMPTY_EVENING, v);
}

/** getGridEveningStart — Android AppPrefs.kt:799-800, 默认 "18:00", 原样返回字符串 */
export function getGridEveningStart(context: Context): string {
  return readPref<string>(context, KEY_GRID_EVENING_START, '18:00');
}

/** setGridEveningStart — Android AppPrefs.kt:802-805 */
export function setGridEveningStart(context: Context, v: string): void {
  writePref(context, KEY_GRID_EVENING_START, v);
  AppStorage.setOrCreate<string>(STORAGE_KEY_GRID_EVENING_START, v);
}

/**
 * publishViewportPolicyPrefs — 冷启动发布, 对齐 ScheduleDisplayPrefs.publishScheduleDisplayPrefs。
 * 合并阶段在 EntryAbility.onCreate 调一次 (渲染层 @StorageProp 才有初值); 写路径已自带发布。
 */
export function publishViewportPolicyPrefs(context: Context): void {
  AppStorage.setOrCreate<string>(STORAGE_KEY_GRID_EVENING_START, getGridEveningStart(context));
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_GRID_AUTO_HIDE_EMPTY_EVENING, isGridAutoHideEmptyEvening(context));
}

// ─── selectVisibleSlots — Android TimetableViewportPolicy.kt:41-70 ──

/**
 * selectVisibleSlots — Android TimetableViewportPolicy.kt:41-70。
 * 仅当整个学期无课程触及晚间时段时, 隐藏 18:00 起的尾部节次;
 * 一门课无法解析 (malformed/unresolvable) 即整表保留 (安全兜底)。
 */
export function selectVisibleSlots(allCourses: CourseEntity[], timeSlots: TimeSlot[], visibleDays: Set<number>,
  timeJson: string | null, autoHideEmptyEvening: boolean, eveningStart: number = EVENING_START_MINUTES): VisibleSlots {
  // kotlin:49
  if (!autoHideEmptyEvening || timeSlots.length === 0) {
    return new VisibleSlots(timeSlots);
  }
  // kotlin:51 firstEvening = timeSlots.indexOfFirst { it.start >= eveningStart }
  // (鸿蒙 TimeSlot.start 是 "HH:mm" 字符串; 解析失败当作未到晚间 — 与整表兜底同精神)
  let firstEvening: number = -1;
  for (let i = 0; i < timeSlots.length; i++) {
    const s: number = parseHHmm(timeSlots[i].start);
    if (s >= 0 && s >= eveningStart) {
      firstEvening = i;
      break;
    }
  }
  // kotlin:52
  if (firstEvening < 0) {
    return new VisibleSlots(timeSlots);
  }
  // kotlin:54 relevantCourses = allCourses.filter { it.day in visibleDays }
  const relevant: CourseEntity[] = [];
  for (let i = 0; i < allCourses.length; i++) {
    if (visibleDays.has(allCourses[i].day)) {
      relevant.push(allCourses[i]);
    }
  }
  // kotlin:55-58 hasUnknownCourse → 整表保留
  let hasUnknown: boolean = false;
  for (let i = 0; i < relevant.length; i++) {
    if (courseInterval(relevant[i], timeSlots, timeJson) === null) {
      hasUnknown = true;
      break;
    }
  }
  if (hasUnknown) {
    return new VisibleSlots(timeSlots);
  }
  // kotlin:60-64 hasEveningCourse (interval.second > eveningStart) → 整表保留
  let hasEvening: boolean = false;
  for (let i = 0; i < relevant.length; i++) {
    const interval: [number, number] | null = courseInterval(relevant[i], timeSlots, timeJson);
    if (interval !== null && interval[1] > eveningStart) {
      hasEvening = true;
      break;
    }
  }
  if (hasEvening) {
    return new VisibleSlots(timeSlots);
  }
  // kotlin:66-69 take(firstEvening) + hiddenEveningCount
  const kept: TimeSlot[] = [];
  for (let i = 0; i < firstEvening; i++) {
    kept.push(timeSlots[i]);
  }
  return new VisibleSlots(kept, timeSlots.length - firstEvening);
}

// ─── 行高三段式 — Android TimetableViewportPolicy.kt:73-108 ──

/**
 * fitRowHeightDp — Android TimetableViewportPolicy.kt:73-89。
 * 可读拟合行高: 短课表不允许过度生长 (上限 defaultRow = 56×scale)。
 */
export function fitRowHeightDp(availableGridHeightDp: number, slotWeights: number[] | null,
  slotCount: number, contentScale: number): number {
  // kotlin:79 safeScale = contentScale.coerceIn(0.7f, 1.3f)
  const safeScale: number = clampF(contentScale, 0.7, 1.3);
  const minRow: number = MIN_ROW_DP * safeScale;
  const defaultRow: number = DEFAULT_ROW_DP * safeScale;
  // kotlin:82-86 totalWeight = weights.sum().coerceAtLeast(1f) 或 slotCount.coerceAtLeast(1)
  let totalWeight: number;
  if (slotWeights === null || slotWeights.length === 0) {
    totalWeight = Math.max(slotCount, 1);
  } else {
    let sum: number = 0;
    for (let i = 0; i < slotWeights.length; i++) {
      sum += slotWeights[i];
    }
    totalWeight = Math.max(sum, 1);
  }
  // kotlin:87-88
  return clampF(availableGridHeightDp / totalWeight, minRow, defaultRow);
}

/**
 * baseRowHeightDp — Android TimetableViewportPolicy.kt:92-100。
 * 行高基座 (2026-09-16 用户令): 实验室自适应开=拟合高度; 默认关=原固定 52dp×scale。
 */
export function baseRowHeightDp(adaptive: boolean, fitRowHeightDp: number, contentScale: number): number {
  if (adaptive) {
    return fitRowHeightDp;
  }
  return FIXED_ROW_DP * clampF(contentScale, 0.7, 1.3);
}

/**
 * manualRowHeightDp — Android TimetableViewportPolicy.kt:103-108。
 * 手动行高 = 基座×手势缩放, 夹在可读上下限内 (缩放可 <1: 允许捏小)。
 */
export function manualRowHeightDp(baseRowHeightDp: number, verticalScale: number,
  minRowHeightDp: number, maxRowHeightDp: number): number {
  return clampF(baseRowHeightDp * verticalScale, minRowHeightDp, maxRowHeightDp);
}

/**
 * expandWeightsForLongBreaks — Android TimetableViewportPolicy.kt:116-134。
 * 长课间留白: 把餐段空隙分钟按 分钟/该左邻行真实课时分钟 折进"餐段前一行"的行权重,
 * 时间轴按分钟比例拉长背景 — 取代固定 mealGapExtra 间隙。
 * weights 与 rows 一一对应; breaksAfter = 餐段后的渲染行下标;
 * enabled=false 或无空隙时原样返回。breakUnitMinutes[锚行] 缺失/≤0 回退 periodMinutes(≤0 再回退 45)。
 */
export function expandWeightsForLongBreaks(weights: number[], breaksAfter: Set<number>,
  breakMinutes: Map<number, number>, breakUnitMinutes: Map<number, number> | null,
  periodMinutes: number, enabled: boolean): number[] {
  // kotlin:124
  if (!enabled || breaksAfter.size === 0 || weights.length === 0) {
    return weights;
  }
  // kotlin:125
  const fallback: number = periodMinutes > 0 ? periodMinutes : 45;
  const out: number[] = [];
  for (let i = 0; i < weights.length; i++) {
    const w: number = weights[i];
    // kotlin:127 if (i !in breaksAfter) w
    if (!breaksAfter.has(i)) {
      out.push(w);
      continue;
    }
    // kotlin:130 unit = breakUnitMinutes?.get(i)?.takeIf { it > 0 } ?: fallback
    let unit: number = fallback;
    if (breakUnitMinutes !== null) {
      const u: number | undefined = breakUnitMinutes.get(i);
      if (u !== undefined && u > 0) {
        unit = u;
      }
    }
    // kotlin:131 w + (breakMinutes[i] ?: 0).toFloat() / unit
    const bm: number | undefined = breakMinutes.get(i);
    const minutes: number = bm !== undefined ? bm : 0;
    out.push(w + minutes / unit);
  }
  return out;
}

/**
 * longBreakCardHeightDp — Android TimetableViewportPolicy.kt:143-144。
 * 长课间薄带卡高: 卡片高度 = natural 跨度 − 普通行隙, 带厚永远不进卡高。
 * minSpanDp: ownTime 比例卡保底 (0.3 标准行, 防过短课塌缩到不可点)。
 */
export function longBreakCardHeightDp(naturalSpanDp: number, gapDp: number, minSpanDp: number = 0): number {
  return Math.max(naturalSpanDp, minSpanDp) - gapDp;
}

/**
 * locksVerticalResize — Android TimetableViewportPolicy.kt:147-159。
 * True only after a two-finger gesture has a clear vertical intent.
 */
export function locksVerticalResize(startVerticalSpan: number, currentVerticalSpan: number,
  startHorizontalSpan: number, currentHorizontalSpan: number,
  thresholdDp: number = VERTICAL_GESTURE_THRESHOLD_DP,
  dominanceRatio: number = VERTICAL_DOMINANCE_RATIO): boolean {
  const verticalDelta: number = Math.abs(currentVerticalSpan - startVerticalSpan);
  const horizontalDelta: number = Math.abs(currentHorizontalSpan - startHorizontalSpan);
  return verticalDelta >= thresholdDp && verticalDelta >= horizontalDelta * dominanceRatio;
}

/**
 * rowHeightFromVerticalSpan — Android TimetableViewportPolicy.kt:161-171。
 */
export function rowHeightFromVerticalSpan(startRowHeightDp: number, startVerticalSpan: number,
  currentVerticalSpan: number, minRowHeightDp: number, maxRowHeightDp: number): number {
  if (startVerticalSpan <= 0) {
    return clampF(startRowHeightDp, minRowHeightDp, maxRowHeightDp);
  }
  // kotlin:169 ratio = (currentVerticalSpan / startVerticalSpan).coerceAtLeast(0.1f)
  const ratio: number = Math.max(currentVerticalSpan / startVerticalSpan, 0.1);
  return clampF(startRowHeightDp * ratio, minRowHeightDp, maxRowHeightDp);
}

// ─── 双指捏合锚点 (2026-11-02 用户令) — Android TimetableViewportPolicy.kt:173-251 ──
// 旧口径: 捏合缩放只改行高, 滚动不补偿 → 全部内容以"顶端第一节课"为基准向下生长,
// 捏在中部时指下内容被拖走。新口径: 基准线 = 两指中间, 缩放同时按锚点滚动补偿,
// 让锚点内容钉在捏合中心下。几何与 CourseTableView yOfRows 同口径 (px 版)。

/**
 * weightedRowsAbove — Android TimetableViewportPolicy.kt:187-194。
 * yOfRows 的 acc 口径: 行坐标 r(0=网格顶) 上方的加权行数。
 */
export function weightedRowsAbove(r: number, weights: number[]): number {
  // kotlin:188
  if (r <= 0 || weights.length === 0) {
    return 0;
  }
  let acc: number = 0;
  // kotlin:190 full = r.toInt().coerceAtMost(weights.size)
  const full: number = Math.min(Math.trunc(r), weights.length);
  for (let i = 0; i < full; i++) {
    acc += weights[i];
  }
  // kotlin:192
  if (full < weights.length && r > full) {
    acc += weights[full] * (r - full);
  }
  return acc;
}

/**
 * crossedMealBreaks — Android TimetableViewportPolicy.kt:197-200。
 * yOfRows 的 crossedBreaks 口径: 行坐标 r 之前跨过的长休带数。
 */
export function crossedMealBreaks(r: number, breakRows: number[]): number {
  // kotlin:198 full = r.toInt().coerceAtLeast(0)
  const full: number = Math.max(Math.trunc(r), 0);
  let count: number = 0;
  for (let i = 0; i < breakRows.length; i++) {
    if (breakRows[i] < full) {
      count++;
    }
  }
  return count;
}

/**
 * bodyYOf — Android rowCoordinateFromBodyY 内 inner fun bodyYOf (kotlin:215-216)。
 * ArkTS 禁嵌套函数, 提升为文件内私有顶层函数 (额外参数传入)。
 */
function bodyYOf(r: number, rowPx: number, mealGapExtraPx: number, breakRows: number[], weights: number[]): number {
  return rowPx * weightedRowsAbove(r, weights) + mealGapExtraPx * crossedMealBreaks(r, breakRows);
}

/**
 * rowCoordinateFromBodyY — Android TimetableViewportPolicy.kt:207-226。
 * 网格体坐标 (bodyY, 不含表头) → 行坐标 r: yOfRows 的逆。
 * bodyYOf 单调不减但有长休带跳变 (带内无精确解, 返回带边界即可),
 * 故用二分而非牛顿 — 饱和度上界处牛顿会震荡 (单测 r=11.99 实测)。
 */
export function rowCoordinateFromBodyY(bodyY: number, rowPx: number, mealGapExtraPx: number,
  breakRows: number[], weights: number[]): number {
  // kotlin:214
  if (rowPx <= 0 || bodyY <= 0 || weights.length === 0) {
    return 0;
  }
  // kotlin:217-218
  const maxR: number = weights.length;
  if (bodyY >= bodyYOf(maxR, rowPx, mealGapExtraPx, breakRows, weights)) {
    return maxR;
  }
  // kotlin:219-225 二分 30 轮
  let lo: number = 0;
  let hi: number = maxR;
  for (let iter = 0; iter < 30; iter++) {
    const mid: number = (lo + hi) / 2;
    if (bodyYOf(mid, rowPx, mealGapExtraPx, breakRows, weights) < bodyY) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (lo + hi) / 2;
}

/**
 * capturePinchAnchor — Android TimetableViewportPolicy.kt:232-244。
 * 手势起点捕获锚点: 捏合中心 (视口 px) + 当前滚动 → 钉住该内容点所需的几何。
 * 中心落在表头区内 (bodyY<0) 时 acc=0 → 退化为"顶端固定"旧行为 (捏表头不平移内容)。
 */
export function capturePinchAnchor(scrollPx: number, centerYPx: number, headerPx: number,
  rowPx: number, mealGapExtraPx: number, breakRows: number[], weights: number[]): PinchAnchor {
  // kotlin:241
  const bodyY: number = Math.max(scrollPx + centerYPx - headerPx, 0);
  const r: number = rowCoordinateFromBodyY(bodyY, rowPx, mealGapExtraPx, breakRows, weights);
  return new PinchAnchor(scrollPx, weightedRowsAbove(r, weights));
}

/**
 * pinchTargetScrollPx — Android TimetableViewportPolicy.kt:250-251。
 * 行高 rowPx0→rowPx1 时锚点内容钉在指下所需的滚动目标 (px)。
 * 表头与长休带厚不随行高缩放, 只有锚点上方的加权行高增长 acc×(row1−row0)。
 */
export function pinchTargetScrollPx(anchor: PinchAnchor, rowPx0: number, rowPx1: number): number {
  return Math.max(anchor.startScrollPx + anchor.weightedRowsAbove * (rowPx1 - rowPx0), 0);
}

// ─── Facade — 与 Android TimetableViewportPolicy object 调用形同 ──

export class TimetableViewportPolicy {
  static DEFAULT_ROW_DP: number = DEFAULT_ROW_DP;
  static FIXED_ROW_DP: number = FIXED_ROW_DP;
  static MIN_ROW_DP: number = MIN_ROW_DP;
  static MAX_ROW_DP: number = MAX_ROW_DP;
  static ROW_GAP_DP: number = ROW_GAP_DP;
  static VERTICAL_GESTURE_THRESHOLD_DP: number = VERTICAL_GESTURE_THRESHOLD_DP;
  static VERTICAL_DOMINANCE_RATIO: number = VERTICAL_DOMINANCE_RATIO;
  static EVENING_START_MINUTES: number = EVENING_START_MINUTES;

  static parseEveningStart(raw: string | null): number { return parseEveningStart(raw); }
  static selectVisibleSlots(allCourses: CourseEntity[], timeSlots: TimeSlot[], visibleDays: Set<number>,
    timeJson: string | null, autoHideEmptyEvening: boolean, eveningStart: number = EVENING_START_MINUTES): VisibleSlots {
    return selectVisibleSlots(allCourses, timeSlots, visibleDays, timeJson, autoHideEmptyEvening, eveningStart);
  }
  static fitRowHeightDp(availableGridHeightDp: number, slotWeights: number[] | null,
    slotCount: number, contentScale: number): number {
    return fitRowHeightDp(availableGridHeightDp, slotWeights, slotCount, contentScale);
  }
  static baseRowHeightDp(adaptive: boolean, fitRowHeightDp: number, contentScale: number): number {
    return baseRowHeightDp(adaptive, fitRowHeightDp, contentScale);
  }
  static manualRowHeightDp(baseRowHeightDp: number, verticalScale: number,
    minRowHeightDp: number, maxRowHeightDp: number): number {
    return manualRowHeightDp(baseRowHeightDp, verticalScale, minRowHeightDp, maxRowHeightDp);
  }
  static expandWeightsForLongBreaks(weights: number[], breaksAfter: Set<number>,
    breakMinutes: Map<number, number>, breakUnitMinutes: Map<number, number> | null,
    periodMinutes: number, enabled: boolean): number[] {
    return expandWeightsForLongBreaks(weights, breaksAfter, breakMinutes, breakUnitMinutes, periodMinutes, enabled);
  }
  static longBreakCardHeightDp(naturalSpanDp: number, gapDp: number, minSpanDp: number = 0): number {
    return longBreakCardHeightDp(naturalSpanDp, gapDp, minSpanDp);
  }
  static locksVerticalResize(startVerticalSpan: number, currentVerticalSpan: number,
    startHorizontalSpan: number, currentHorizontalSpan: number,
    thresholdDp: number = VERTICAL_GESTURE_THRESHOLD_DP,
    dominanceRatio: number = VERTICAL_DOMINANCE_RATIO): boolean {
    return locksVerticalResize(startVerticalSpan, currentVerticalSpan, startHorizontalSpan, currentHorizontalSpan,
      thresholdDp, dominanceRatio);
  }
  static rowHeightFromVerticalSpan(startRowHeightDp: number, startVerticalSpan: number,
    currentVerticalSpan: number, minRowHeightDp: number, maxRowHeightDp: number): number {
    return rowHeightFromVerticalSpan(startRowHeightDp, startVerticalSpan, currentVerticalSpan, minRowHeightDp, maxRowHeightDp);
  }
  static weightedRowsAbove(r: number, weights: number[]): number { return weightedRowsAbove(r, weights); }
  static crossedMealBreaks(r: number, breakRows: number[]): number { return crossedMealBreaks(r, breakRows); }
  static rowCoordinateFromBodyY(bodyY: number, rowPx: number, mealGapExtraPx: number,
    breakRows: number[], weights: number[]): number {
    return rowCoordinateFromBodyY(bodyY, rowPx, mealGapExtraPx, breakRows, weights);
  }
  static capturePinchAnchor(scrollPx: number, centerYPx: number, headerPx: number,
    rowPx: number, mealGapExtraPx: number, breakRows: number[], weights: number[]): PinchAnchor {
    return capturePinchAnchor(scrollPx, centerYPx, headerPx, rowPx, mealGapExtraPx, breakRows, weights);
  }
  static pinchTargetScrollPx(anchor: PinchAnchor, rowPx0: number, rowPx1: number): number {
    return pinchTargetScrollPx(anchor, rowPx0, rowPx1);
  }
}

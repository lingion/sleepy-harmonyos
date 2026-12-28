/**
 * GridPreviewEnvironment — 网格尺寸计算: 真实网格与设置页预览都只从这里取尺寸, 两边不会各算各的。
 *
 * 对齐安卓 ui/component/GridMetrics.kt 的 GridEnvironment.last / rememberGridPreviewMetrics
 * (932c0c43c/#576 系列提交「设置页预览与课表网格采用同一套尺寸」): GridPreviewEnvironment 只记
 * 网格最近一次真实显示时的外部输入(视口高度、内容总宽、节次行与权重、长课间带数量), 不记算好
 * 的尺寸 — 行高、间隙、列宽、缩放和圆角都是"设置", 由预览页按当前设置随时用下面这组纯函数重新
 * 算, 不会被一份连带存了旧设置值的快照钉死: 之后在设置里只改行高、自适应高度、长课间带、圆角
 * 或网格缩放(这些都不影响日列宽的 onAreaChange 触发条件)时, 预览也能跟着变, 不会显示旧值。
 *
 * 网格还没显示过(例如冷启动直接从通知跳进设置页)时取不到快照, sampleGridPreviewEnvironment()
 * 按屏幕尺寸和十二节课退回一份安全样例, 与安卓 GridEnvironment.sample 的屏幕估算同口径。
 */

import { display } from '@kit.ArkUI';
import { RenderRow } from './TimeTableUtils';
import { TimetableViewportPolicy, ROW_GAP_DP, MIN_ROW_DP, MAX_ROW_DP } from './TimetableViewportPolicy';
import { HeaderSlotInput, PERIOD_HEADER_CARD_PAD_DP, resolveGridContentWidthVp } from './PeriodHeaderGeometry';

/** 长课间薄带厚度(未乘 scale) — 与 CourseTableView.BAND_DP、安卓 gridMealBandHeight 的 24f 同值。 */
export const GRID_PREVIEW_MEAL_BAND_DP: number = 24;

/** 网格最近一次真实显示时所处的环境 — 只记外部条件, 不记算好的尺寸。 */
export class GridPreviewEnvironment {
  /** 网格主体视口可用高度(vp) — 与 CourseTableView.viewportH 同口径(Scroll 自身实测高度,
   *  不含星期表头行, fitRowHeightDp 的 availableGridHeightDp 入参扣长课间带前的原始值)。 */
  viewportHeightDp: number = 0;
  /** 持栏 Row 自身实测宽度(vp, 含其自身声明的左右内边距) — 与 CourseTableView.gridRowAreaW
   *  同口径, resolveContentWidthDp()/resolveGridContentWidthVp 的 rawAreaW 入参。 */
  contentAreaWidthDp: number = 0;
  /** 渲染行表(含占位行), 按显示顺序 — 与 CourseTableView.renderRows() 同口径。 */
  renderRows: RenderRow[] = [];
  /** 逐行权重, 长度与 renderRows 一致; 无占位方案时全 1 — 与 CourseTableView.baseWeights() ??
   *  均匀表同口径(存的是展开前的基础权重, 不是占位行展开后的生效权重, 与安卓
   *  naturalWeightsBase 同口径)。 */
  slotWeights: number[] = [];
  /** 长课间带数量 — 与 CourseTableView.bandAfterIndex().size 同口径。 */
  mealBandCount: number = 0;
}

let lastGridPreviewEnvironment: GridPreviewEnvironment | null = null;

/** 真实网格测到的视口高度/内容总宽/节次行与权重/长课间带数量任一变化时调用, 覆盖上一份快照。 */
export function publishGridPreviewEnvironment(env: GridPreviewEnvironment): void {
  lastGridPreviewEnvironment = env;
}

/** 设置页预览读取最近一次真实网格的输入快照; 网格从未显示过时返回 null, 调用方退回
 *  sampleGridPreviewEnvironment()。 */
export function getGridPreviewEnvironment(): GridPreviewEnvironment | null {
  return lastGridPreviewEnvironment;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

function minutesToHHmm(totalMinutes: number): string {
  const h: number = Math.floor(totalMinutes / 60) % 24;
  const m: number = totalMinutes % 60;
  return `${pad2(h)}:${pad2(m)}`;
}

/**
 * 网格从未真实显示过时的样例: 占满屏宽, 十二节课, 均匀权重, 无长课间带 — 对齐安卓
 * GridEnvironment.sample(screenWidthDp, screenHeightDp): 十二节课从 8:00 起, 55 分钟一节
 * (含课间), 每节 45 分钟; 视口高度按屏幕高度减 200(给标题栏/底部导航预留, 与安卓
 * outerHeight = screenHeightDp − 200 同值)夹到不小于 0; 内容总宽直接取屏幕宽度。
 */
export function sampleGridPreviewEnvironment(screenWidthDp: number, screenHeightDp: number): GridPreviewEnvironment {
  const env: GridPreviewEnvironment = new GridPreviewEnvironment();
  const rows: RenderRow[] = [];
  const weights: number[] = [];
  for (let i = 0; i < 12; i++) {
    const startMinute: number = 8 * 60 + 55 * i;
    rows.push(new RenderRow(i + 1, minutesToHHmm(startMinute), minutesToHHmm(startMinute + 45), false));
    weights.push(1);
  }
  env.renderRows = rows;
  env.slotWeights = weights;
  env.mealBandCount = 0;
  env.viewportHeightDp = Math.max(screenHeightDp - 200, 0);
  env.contentAreaWidthDp = screenWidthDp;
  return env;
}

/** 行下标 → 生效权重; 下标越界或权重表为空时回落 1 — 与 CourseTableView.weightAt 同口径。 */
function weightAtOf(weights: number[], i: number): number {
  return i >= 0 && i < weights.length ? weights[i] : 1;
}

/**
 * 设置页预览取数的统一入口: 优先取真实网格最近一次显示时的输入快照; 网格从未真实显示过(例如
 * 冷启动直接从通知跳进设置页)时, 按当前屏幕尺寸退回 sampleGridPreviewEnvironment(), 取不到屏幕
 * 尺寸(极端环境, 理论上不会发生)时再退回一份覆盖常见机型宽度的安全样例 —
 * 两级回退都不再像之前那样写死 110/70/360 这类与屏幕无关的游离常量(932c0c43c/#576 走查补齐)。
 * 两个设置页(GridTextSettingsPage/PeriodHeaderSettingsPage)共用这一个入口, 不各自另写一份。
 */
export function currentOrSampleGridPreviewEnvironment(): GridPreviewEnvironment {
  const published: GridPreviewEnvironment | null = getGridPreviewEnvironment();
  if (published !== null) {
    return published;
  }
  try {
    const d = display.getDefaultDisplaySync();
    return sampleGridPreviewEnvironment(d.width / d.densityPixels, d.height / d.densityPixels);
  } catch (e) {
    return sampleGridPreviewEnvironment(360, 780);
  }
}

/**
 * 最终行高(vp, 已乘 scale): 可用高度拟合基座 → 自适应/固定基座二选一 → 叠加用户行高倍率并夹
 * 上下限 — 与 CourseTableView.slotH() 同口径。长课间带先按数量从视口高度扣掉, 不摊进拟合权重
 * (与 CourseTableView.baseRowH() 的 bandAfterIndex().size × bandH() 扣法同口径)。
 */
export function resolveSlotHeightDp(
  env: GridPreviewEnvironment, scale: number, rowScalePref: number,
  adaptiveHeightPref: boolean, longBreakOn: boolean,
): number {
  const bandHeightDp: number = longBreakOn ? GRID_PREVIEW_MEAL_BAND_DP * scale : 0;
  const availableDp: number = Math.max(0, env.viewportHeightDp - env.mealBandCount * bandHeightDp);
  const fit: number = TimetableViewportPolicy.fitRowHeightDp(availableDp, env.slotWeights, env.renderRows.length, scale);
  const base: number = TimetableViewportPolicy.baseRowHeightDp(adaptiveHeightPref, fit, scale);
  return TimetableViewportPolicy.manualRowHeightDp(base, rowScalePref, MIN_ROW_DP * scale, MAX_ROW_DP * scale);
}

/** 行间间隙(vp, 已乘 scale) — 与 CourseTableView.gapH() 同口径。 */
export function resolveRowGapDp(scale: number): number {
  return ROW_GAP_DP * scale;
}

/** 网格内容总宽(vp, 已扣容器自身左右内边距) — 与 CourseTableView.gridContentWidth() 同口径,
 *  直接复用 resolveGridContentWidthVp, 不另写一份。 */
export function resolveContentWidthDp(env: GridPreviewEnvironment, scale: number): number {
  return resolveGridContentWidthVp(env.contentAreaWidthDp, 8 * scale);
}

/**
 * 单日列宽(vp, 已乘 scale): 内容总宽减节次栏宽度后按可见天数均分。与真实网格里 ArkUI flex 布局
 * 的实测结果同口径 — 网格里"每天一列"的 Stack 全部 layoutWeight(1), 彼此之间和与节次栏之间都
 * 没有声明额外的列间距(不同于安卓 gridDayWidth() 里的 gridColumnGap 项, 这是已知的平台差异:
 * 本端 Row 没有给日列之间加 margin/space, 节次栏变宽时日列宽度的响应也不应该再额外扣一份
 * 安卓才有的列间距)。headerWidthDp 由调用方自己用 periodHeaderColumnSizeVp 求解后传入。
 */
export function resolveDayColumnWidthDp(
  env: GridPreviewEnvironment, scale: number, headerWidthDp: number, dayCount: number,
): number {
  const n: number = Math.max(dayCount, 1);
  const remainingDp: number = Math.max(resolveContentWidthDp(env, scale) - headerWidthDp, 0);
  return remainingDp / n;
}

/** 非占位渲染行 → 表头槽位 — 与 CourseTableView.headerSlots() 同口径。 */
export function resolveHeaderSlots(env: GridPreviewEnvironment): HeaderSlotInput[] {
  const out: HeaderSlotInput[] = [];
  for (const row of env.renderRows) {
    if (row.isPlaceholder) {
      continue;
    }
    const s: HeaderSlotInput = new HeaderSlotInput();
    s.nodeStart = row.node;
    s.nodeEnd = row.node;
    s.displayStart = row.start;
    s.displayEnd = row.end;
    out.push(s);
  }
  return out;
}

/** 最矮一个非占位行的内容高(vp, 已扣内边距) — periodHeaderColumnSizeVp 的 contentHeightDp 入参,
 *  与 CourseTableView.headerMinContentHeight() 同口径。 */
export function resolveHeaderMinContentHeightDp(env: GridPreviewEnvironment, slotHeightDp: number, scale: number): number {
  let minH: number = 52 * scale;
  for (let i = 0; i < env.renderRows.length; i++) {
    if (!env.renderRows[i].isPlaceholder) {
      minH = Math.min(minH, slotHeightDp * weightAtOf(env.slotWeights, i));
    }
  }
  return Math.max(minH - 2 * PERIOD_HEADER_CARD_PAD_DP * scale, 1);
}

/** 占 [periods] 节课的课程卡外高(vp, 已乘 scale) — 与 CourseTableView.cardHOf 等权重行的结果同口径
 *  (cardHOf 的整格路径: n 节连续等权重行, 行间 n-1 道间隙, 末行后面不含间隙 — 即
 *  n × slotHeightDp + (n-1) × rowGapDp; 不处理长课间带/非整节课, 这两项预览不涉及)。 */
export function previewCardOuterHeightDp(slotHeightDp: number, rowGapDp: number, periods: number): number {
  const n: number = Math.max(periods, 1);
  return Math.max(slotHeightDp * n + (n - 1) * rowGapDp, 1);
}

/** 课程卡外宽(vp, 已乘 scale) — 与真实卡片 92% 日列宽同口径(CourseTableView 卡片 .width('92%'))。 */
export function previewCardOuterWidthDp(dayColumnWidthDp: number): number {
  return dayColumnWidthDp * 0.92;
}

/** 喂给 GridCardTextView 的卡片内容可用高度(未乘 scale 的逻辑单位) — 与 cardInnerH 同口径。 */
export function previewCardInnerHeightDp(outerHeightDp: number, scale: number): number {
  return outerHeightDp / scale - 8;
}

/** 喂给 GridCardTextView 的卡片内容可用宽度(未乘 scale 的逻辑单位) — 与 cardInnerW 同口径。 */
export function previewCardInnerWidthDp(outerWidthDp: number, scale: number): number {
  return outerWidthDp / scale - 8;
}

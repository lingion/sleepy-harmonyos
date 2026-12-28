/**
 * GridPreviewEnvironment — 网格最近一次真实显示时的尺寸快照, 供设置页预览取用。
 *
 * 对齐安卓 GridMetrics.kt 的 GridEnvironment.last / rememberGridPreviewMetrics(932c0c43c/#576
 * 系列提交「设置页预览与课表网格采用同一套尺寸」): 真实网格每次测到新的行高/列宽都发布一次,
 * 设置页打开预览时读取同一份数值, 不再各自按一个写死的近似值另算一遍。
 *
 * 网格还没显示过(例如冷启动直接从通知跳进设置页)时取不到快照, 调用方必须自行退回到一个
 * 安全的近似值 — 本模块只负责存/取, 不内置后备值(后备值由各预览页按自己原有的口径决定,
 * 与安卓 GridEnvironment.sample 的屏幕估算分工一致)。
 */

/** 单次快照; 字段均为已经乘过 effScale 的最终显示单位(vp), 与 CourseTableView 的
 *  dayColW/slotH()/gapH() 同口径, 不是 GridCardTextView 用的"未乘 scale 的逻辑单位"。 */
export class GridPreviewEnvironment {
  /** 单位权重(1 节课)行高, 已乘 effScale — 与 CardsGridView.slotH() 同口径 */
  slotHeightDp: number = 0;
  /** 行间间隙, 已乘 effScale — 与 CardsGridView.gapH() 同口径 */
  rowGapDp: number = 0;
  /** 单日列宽, 已乘 effScale — 与 CardsGridView.dayColW 同口径 */
  dayColWidthDp: number = 0;
  /** 网格缩放 effScale() */
  scale: number = 1;
  /** 卡片圆角系数 cornerRatioPref */
  cornerRatio: number = 1;
  /** 网格内容总宽(节次栏+全部日列+列间距), 已乘 effScale — 与 CardsGridView.gridContentWidth()
   *  同口径, 供节次栏设置页预览按真实总宽求解列宽上限(periodHeaderColumnSizeVp 的 totalWidthVp
   *  入参)。 */
  totalContentWidthDp: number = 0;
}

let lastGridPreviewEnvironment: GridPreviewEnvironment | null = null;

/** 真实网格每次测到新尺寸(日列宽 onAreaChange)时调用, 覆盖上一份快照。 */
export function publishGridPreviewEnvironment(env: GridPreviewEnvironment): void {
  lastGridPreviewEnvironment = env;
}

/** 设置页预览读取最近一次真实网格尺寸; 网格从未显示过时返回 null, 调用方需自行退回近似值。 */
export function getGridPreviewEnvironment(): GridPreviewEnvironment | null {
  return lastGridPreviewEnvironment;
}

/** 占 [periods] 节课的课程卡外高(vp, 已乘 scale) — 与 CourseTableView.cardHOf 等权重行的结果同口径
 *  (cardHOf 的整格路径: n 节连续等权重行, 行间 n-1 道间隙, 末行后面不含间隙 — 即
 *  n × slotH + (n-1) × gapH; 不处理长课间带/非整节课, 这两项预览不涉及)。
 *  此前写成 slotH × periods − gapH 是把 CourseTableView 里"行占距(pitch) = slotH + gapH"的
 *  含义, 和安卓 rowHeight "本身含一份间隙"的含义混到了一起 — 本端 slotH() 不含间隙, 套安卓的
 *  公式会在 periods ≥ 2 时算少一份间隙, 1 节课时反而多减了一份不存在的间隙。 */
export function previewCardOuterHeightDp(env: GridPreviewEnvironment, periods: number): number {
  const n: number = Math.max(periods, 1);
  return Math.max(env.slotHeightDp * n + (n - 1) * env.rowGapDp, 1);
}

/** 课程卡外宽(vp, 已乘 scale) — 与真实卡片 92% 日列宽同口径(CourseTableView 卡片 .width('92%'))。 */
export function previewCardOuterWidthDp(env: GridPreviewEnvironment): number {
  return env.dayColWidthDp * 0.92;
}

/** 喂给 GridCardTextView 的卡片内容可用高度(未乘 scale 的逻辑单位) — 与 cardInnerH 同口径。 */
export function previewCardInnerHeightDp(env: GridPreviewEnvironment, periods: number): number {
  return previewCardOuterHeightDp(env, periods) / env.scale - 8;
}

/** 喂给 GridCardTextView 的卡片内容可用宽度(未乘 scale 的逻辑单位) — 与 cardInnerW 同口径。 */
export function previewCardInnerWidthDp(env: GridPreviewEnvironment): number {
  return previewCardOuterWidthDp(env) / env.scale - 8;
}

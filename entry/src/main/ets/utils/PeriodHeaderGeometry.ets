/**
 * PeriodHeaderGeometry — 节次表头几何/自适应字号模型 (纯逻辑, 无 ArkUI 组件)
 *
 * 1:1 移植 Android:
 *   ui/component/PeriodHeaderLayoutModel.kt (396 行, 三行悬挂模型 + 自适应字号 + legacy dash 轴)
 *   ui/component/PeriodHeaderCellContent.kt 的宽度函数
 *     (threeLineWidthDp / legacyLineWidthDp / legacyTimeWidthDp / legacyCenteredColumnPx)
 *
 * 单位契约: 本文件宽度输入/输出全部 vp (Android px/density 同语义), 字号 sp≈vp。
 * 文本实测由调用方以 MeasureFn 注入 (页面/网格用 measureTextSize, 测试用确定性桩)。
 */

import { PeriodHeaderFormatter } from './PeriodHeaderFormatter';

/** 文本宽度实测注入 — (text, fontSizeSp, fontWeight) → vp 宽 */
export type HeaderMeasureFn = (text: string, fontSize: number, fontWeight: number) => number;

/** 三行表头卡片内边距 (Android PERIOD_HEADER_CARD_PAD_DP = 3f, 预览/网格/widget 唯一事实来源) */
export const PERIOD_HEADER_CARD_PAD_DP: number = 3;

/** 基准/可读区间常量 — Android PeriodHeaderAdaptiveFont.Companion */
export const HEADER_MAX_LABEL_SP: number = 16;
export const HEADER_MAX_TIME_SP: number = 14;
export const HEADER_MIN_LABEL_SP: number = 11;
export const HEADER_MIN_TIME_SP: number = 10;
export const HEADER_BASE_LABEL_SP: number = 12;
export const HEADER_BASE_TIME_SP: number = 11;
const HEIGHT_TO_LABEL_RATIO: number = 3.75;

function clampNum(v: number, min: number, max: number): number {
  return Math.min(Math.max(v, min), max);
}

// ─── 表头文字样式基准 (Android headerTimeStyle/headerLabelStyle) ──
// time: fontSize 11×scale, lineHeight 13×scale; label: 12×scale SemiBold, lineHeight 14×scale
export function headerTimeFontSp(scale: number): number { return 11 * scale; }
export function headerLabelFontSp(scale: number): number { return 12 * scale; }
export const HEADER_LABEL_WEIGHT: number = 600;
export const HEADER_TIME_WEIGHT: number = 400;

/** 表头标签口径 — showX 且单节 → fullLabel, 否则 range (Android 同一表达式) */
export function headerLabelFor(nodeStart: number, nodeEnd: number, style: string, showX: boolean): string {
  if (showX && nodeStart === nodeEnd) {
    return PeriodHeaderFormatter.fullLabel(nodeStart, style);
  }
  return PeriodHeaderFormatter.range(nodeStart, nodeEnd, style);
}

// ─── 三行悬挂模型 (Android PeriodHeaderMetrics / solvePlacement / solveColumnPlacement) ──

export class PeriodHeaderMetrics {
  startWidth: number;
  endWidth: number;
  labelWidth: number;
  showX: boolean;

  constructor(startWidth: number, endWidth: number, labelWidth: number, showX: boolean) {
    this.startWidth = startWidth;
    this.endWidth = endWidth;
    this.labelWidth = labelWidth;
    this.showX = showX;
  }

  get timeMax(): number { return Math.max(this.startWidth, this.endWidth); }

  /** u=-1 标签右缘贴时间块左缘; u=+1 标签左缘贴时间块右缘; 线性 */
  private rawLabelLeft(u: number): number {
    return -this.labelWidth + (u + 1) / 2 * (this.timeMax + this.labelWidth);
  }

  /** 当前 u 的元素矩形 (实际墨迹) 宽 */
  inkWidth(u: number): number {
    const labelLeft: number = this.rawLabelLeft(u);
    const left: number = Math.min(0, labelLeft);
    const right: number = Math.max(this.timeMax, labelLeft + this.labelWidth);
    return right - left;
  }
}

export class PeriodHeaderPlacement {
  timeBaseLeft: number = 0;
  labelLeft: number = 0;
  contentWidth: number = 0;
}

export function solvePlacement(m: PeriodHeaderMetrics, u: number): PeriodHeaderPlacement {
  const rawLabelLeft: number = -m.labelWidth + (u + 1) / 2 * (m.timeMax + m.labelWidth);
  const inkLeft: number = Math.min(0, rawLabelLeft);
  const inkRight: number = Math.max(m.timeMax, rawLabelLeft + m.labelWidth);
  const p: PeriodHeaderPlacement = new PeriodHeaderPlacement();
  p.timeBaseLeft = -inkLeft;
  p.labelLeft = rawLabelLeft - inkLeft;
  p.contentWidth = inkRight - inkLeft;
  return p;
}

/** 整列统一排布 — 基准行 = 包络最宽者, 时间中点对时间中点, 标签中点对标签中点 */
export function solveColumnPlacement(rows: PeriodHeaderMetrics[], u: number): PeriodHeaderPlacement[] {
  if (rows.length === 0) {
    return [];
  }
  const perRow: PeriodHeaderPlacement[] = rows.map((m: PeriodHeaderMetrics): PeriodHeaderPlacement => solvePlacement(m, u));
  let baseIdx: number = 0;
  for (let i = 0; i < perRow.length; i++) {
    if (perRow[i].contentWidth > perRow[baseIdx].contentWidth) {
      baseIdx = i;
    }
  }
  const base: PeriodHeaderPlacement = perRow[baseIdx];
  const baseMetrics: PeriodHeaderMetrics = rows[baseIdx];
  const baseTimeMid: number = base.timeBaseLeft + baseMetrics.timeMax / 2;
  const baseLabelMid: number = base.labelLeft + baseMetrics.labelWidth / 2;
  return perRow.map((p: PeriodHeaderPlacement, i: number): PeriodHeaderPlacement => {
    const m: PeriodHeaderMetrics = rows[i];
    const timeMid: number = p.timeBaseLeft + m.timeMax / 2;
    const shift: number = baseTimeMid - timeMid;
    const out: PeriodHeaderPlacement = new PeriodHeaderPlacement();
    out.timeBaseLeft = p.timeBaseLeft + shift;
    out.labelLeft = baseLabelMid - m.labelWidth / 2;
    out.contentWidth = base.contentWidth;
    return out;
  });
}

// ─── 自适应字号 (Android PeriodHeaderAdaptiveFont) ──

export class PeriodHeaderAdaptiveFont {
  timeSize: number;
  labelSize: number;

  constructor(timeSize: number, labelSize: number) {
    this.timeSize = timeSize;
    this.labelSize = labelSize;
  }

  /** 行盒高 = max(time×1.25, time+1) */
  get lineHeightSp(): number {
    return Math.max(this.timeSize * 1.25, this.timeSize + 1);
  }

  /** 按用户的字号系数整体缩放 (Android PeriodHeaderAdaptiveFont.scaledBy) */
  scaledBy(factor: number): PeriodHeaderAdaptiveFont {
    return factor === 1 ? this : new PeriodHeaderAdaptiveFont(this.timeSize * factor, this.labelSize * factor);
  }
}

export class HeaderRowConstraint {
  inkWidthSp: number = 0;
  timeMaxWidthSp: number = 0;
  labelWidthSp: number = 0;
}

/** compute — 高度上限唯一驱动 + 墨迹闸兜底 (Android 同算法, 输入 sp) */
export function computeHeaderFont(
  cardWidthSp: number, cardHeightSp: number,
  inkWidthSp: number, timeMaxWidthSp: number, labelWidthSp: number,
): PeriodHeaderAdaptiveFont {
  const heightCap: number = (Math.max(cardHeightSp, 1) + 2.5) / HEIGHT_TO_LABEL_RATIO;
  const labelSize: number = heightCap >= HEADER_MIN_LABEL_SP
    ? Math.min(heightCap, HEADER_MAX_LABEL_SP)
    : Math.max(heightCap, 0.1);
  const rawTime: number = labelSize - 1;
  const timeSize: number = rawTime >= HEADER_MIN_TIME_SP
    ? Math.min(rawTime, HEADER_MAX_TIME_SP)
    : Math.max(rawTime, 0.1);
  const projectedInk: number = (inkWidthSp > 0 && labelSize > 0)
    ? inkWidthSp * (labelSize / HEADER_BASE_LABEL_SP)
    : inkWidthSp;
  const scale: number = (projectedInk > cardWidthSp && cardWidthSp > 0 && projectedInk > 0)
    ? cardWidthSp / projectedInk : 1;
  return new PeriodHeaderAdaptiveFont(
    Math.max(timeSize * scale, 0.1),
    Math.max(labelSize * scale, 0.1),
  );
}

/** forColumn — 整列最紧约束统一字号 (行内三个 max) */
export function headerFontForColumn(cardWidthSp: number, cardHeightSp: number, rows: HeaderRowConstraint[]): PeriodHeaderAdaptiveFont {
  if (rows.length === 0) {
    return computeHeaderFont(cardWidthSp, cardHeightSp, 0, 0, 0);
  }
  let ink: number = 0;
  let timeMax: number = 0;
  let labelMax: number = 0;
  for (const r of rows) {
    ink = Math.max(ink, r.inkWidthSp);
    timeMax = Math.max(timeMax, r.timeMaxWidthSp);
    labelMax = Math.max(labelMax, r.labelWidthSp);
  }
  return computeHeaderFont(cardWidthSp, cardHeightSp, ink, timeMax, labelMax);
}

/** forPreview — 预览同算法, 跳过墨迹闸 */
export function headerFontForPreview(cardWidthSp: number, cardHeightSp: number): PeriodHeaderAdaptiveFont {
  return computeHeaderFont(cardWidthSp, cardHeightSp, 0, 0, 0);
}

// ─── legacy dash 轴模型 (Android LegacyDashRowInk / legacyDashColumnPx / legacyCenteredColumnPx) ──

export class LegacyDashRowInk {
  labelPx: number = 0;
  timeLeftPx: number = 0;
  dashPx: number = 0;
  timeRightPx: number = 0;
  labelHeightPx: number = 0;
  timeHeightPx: number = 0;
}

export class LegacyDashPlacement {
  labelLeft: number = 0;
  timeLeft: number = 0;
}

export class LegacyDashColumn {
  columnWidthPx: number = 0;
  dashCenterX: number = 0;
  placements: LegacyDashPlacement[] = [];
}

/** 轴 = dash 字形中心 (非盒左缘) — 时间串左缘 = 轴 − timeLeftPx − dashPx/2 */
export function legacyDashColumnPx(rows: LegacyDashRowInk[], padPx: number): LegacyDashColumn {
  const out: LegacyDashColumn = new LegacyDashColumn();
  if (rows.length === 0) {
    return out;
  }
  let leftExtent: number = 0;
  let rightExtent: number = 0;
  for (const r of rows) {
    leftExtent = Math.max(leftExtent, Math.max(r.labelPx / 2, r.timeLeftPx + r.dashPx / 2));
    rightExtent = Math.max(rightExtent, Math.max(r.labelPx / 2, r.dashPx / 2 + r.timeRightPx));
  }
  out.dashCenterX = padPx + leftExtent;
  out.columnWidthPx = leftExtent + rightExtent + 2 * padPx;
  out.placements = rows.map((r: LegacyDashRowInk): LegacyDashPlacement => {
    const p: LegacyDashPlacement = new LegacyDashPlacement();
    p.labelLeft = out.dashCenterX - r.labelPx / 2;
    p.timeLeft = out.dashCenterX - r.timeLeftPx - r.dashPx / 2;
    return p;
  });
  return out;
}

/** center 对齐 — 完整时间串居中而非 dash 居中 */
export function legacyCenteredColumnPx(rows: LegacyDashRowInk[], padPx: number): LegacyDashColumn {
  const out: LegacyDashColumn = new LegacyDashColumn();
  if (rows.length === 0) {
    return out;
  }
  let halfExtent: number = 0;
  for (const r of rows) {
    halfExtent = Math.max(halfExtent, Math.max(r.labelPx / 2, (r.timeLeftPx + r.dashPx + r.timeRightPx) / 2));
  }
  out.dashCenterX = padPx + halfExtent;
  out.columnWidthPx = 2 * halfExtent + 2 * padPx;
  out.placements = rows.map((r: LegacyDashRowInk): LegacyDashPlacement => {
    const p: LegacyDashPlacement = new LegacyDashPlacement();
    p.labelLeft = out.dashCenterX - r.labelPx / 2;
    p.timeLeft = out.dashCenterX - (r.timeLeftPx + r.dashPx + r.timeRightPx) / 2;
    return p;
  });
  return out;
}

// ─── legacy 垂直解 (Android legacyColumnVerticalFit — gap 优先被吞, 吞完才缩字) ──

export class LegacyDashColumnVertical {
  fontScale: number = 1;
  labelTopPx: number = 0;
  timeTopPx: number = 0;
}

export function legacyColumnVerticalFit(
  rows: LegacyDashRowInk[], cardContentHeightPx: number,
  minScale: number = 0.6, rowGapPx: number = 0,
): LegacyDashColumnVertical {
  const out: LegacyDashColumnVertical = new LegacyDashColumnVertical();
  if (rows.length === 0 || cardContentHeightPx <= 0) {
    return out;
  }
  let labelH: number = 0;
  let timeH: number = 0;
  for (const r of rows) {
    labelH = Math.max(labelH, r.labelHeightPx > 0 ? r.labelHeightPx : r.labelPx);
    timeH = Math.max(timeH, r.timeHeightPx > 0 ? r.timeHeightPx : r.timeLeftPx + r.dashPx + r.timeRightPx);
  }
  const gap: number = Math.max(rowGapPx, 0);
  const union: number = labelH + timeH + gap;
  const slack: number = cardContentHeightPx - union;
  let scale: number = 1;
  let effectiveGap: number = gap;
  if (slack >= 0) {
    scale = 1;
    effectiveGap = gap;
  } else if (slack > -gap) {
    scale = 1;
    effectiveGap = gap + slack;
  } else {
    scale = clampNum(cardContentHeightPx / (labelH + timeH), minScale, 1);
    effectiveGap = 0;
  }
  const scaledLabel: number = labelH * scale;
  const top: number = Math.max((cardContentHeightPx - (labelH + timeH) * scale - effectiveGap) / 2, 0);
  out.fontScale = scale;
  out.labelTopPx = top;
  out.timeTopPx = top + scaledLabel + effectiveGap;
  return out;
}

// ─── 宽度函数 (Android threeLineWidthDp / legacyLineWidthDp / legacyTimeWidthDp) ──

/** 表头槽位输入 — 网格与预览共用 (isPlaceholder 缺省 false) */
export class HeaderSlotInput {
  nodeStart: number = 0;
  nodeEnd: number = 0;
  displayStart: string = '';
  displayEnd: string = '';
  isPlaceholder: boolean = false;
}

/** legacy 单行墨迹 — 宽度基准字号实测, 行高按样式行高 (label 14×scale / time 13×scale) */
export function legacyRowInkFor(slot: HeaderSlotInput, label: string, measure: HeaderMeasureFn, scale: number): LegacyDashRowInk {
  const ink: LegacyDashRowInk = new LegacyDashRowInk();
  ink.labelPx = measure(label, headerLabelFontSp(scale), HEADER_LABEL_WEIGHT);
  ink.timeLeftPx = measure(slot.displayStart, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
  ink.dashPx = measure('-', headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
  ink.timeRightPx = measure(slot.displayEnd, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
  ink.labelHeightPx = 14 * scale;
  ink.timeHeightPx = 13 * scale;
  return ink;
}

/** 三行列宽 — inkWidth(u)×(16/12) 投影取最大 + 2×pad×scale */
export function threeLineWidthVp(
  slots: HeaderSlotInput[], headerStyle: string, scale: number, measure: HeaderMeasureFn,
  hangingUnits: number = 0, showX: boolean = false, targetLabelSp: number = 16,
): number {
  const projection: number = targetLabelSp / HEADER_BASE_LABEL_SP;
  let maxGroup: number = 0;
  for (const slot of slots) {
    const label: string = headerLabelFor(slot.nodeStart, slot.nodeEnd, headerStyle, showX);
    const startWidth: number = measure(slot.displayStart, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const endWidth: number = measure(slot.displayEnd, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const labelWidth: number = measure(label, headerLabelFontSp(scale), HEADER_LABEL_WEIGHT);
    const metrics: PeriodHeaderMetrics = new PeriodHeaderMetrics(startWidth, endWidth, labelWidth, showX && slot.nodeStart === slot.nodeEnd);
    maxGroup = Math.max(maxGroup, metrics.inkWidth(hangingUnits) * projection);
  }
  return maxGroup + 2 * PERIOD_HEADER_CARD_PAD_DP * scale;
}

/** legacy 列宽 — dash 轴几何 + 2×pad×scale */
export function legacyLineWidthVp(
  slots: HeaderSlotInput[], headerStyle: string, scale: number, measure: HeaderMeasureFn, showX: boolean = false,
  textScale: number = 1,
): number {
  const rows: LegacyDashRowInk[] = slots.filter((s: HeaderSlotInput): boolean => !s.isPlaceholder)
    .map((slot: HeaderSlotInput): LegacyDashRowInk =>
      legacyRowInkFor(slot, headerLabelFor(slot.nodeStart, slot.nodeEnd, headerStyle, showX), measure, scale * textScale));
  return legacyDashColumnPx(rows, 0).columnWidthPx + 2 * PERIOD_HEADER_CARD_PAD_DP * scale;
}

/** legacy 时间列宽 — hideTime 收口到最长标签+pad 下限 36×scale; center 走整串居中几何 */
export function legacyTimeWidthVp(
  slots: HeaderSlotInput[], headerStyle: string, scale: number, measure: HeaderMeasureFn,
  showX: boolean = false, hideTime: boolean = false, centerTime: boolean = false,
  textScale: number = 1, hiddenTimeMinWidth: number = 36,
): number {
  if (!hideTime) {
    if (centerTime) {
      const rows: LegacyDashRowInk[] = slots.filter((s: HeaderSlotInput): boolean => !s.isPlaceholder)
        .map((slot: HeaderSlotInput): LegacyDashRowInk =>
          legacyRowInkFor(slot, headerLabelFor(slot.nodeStart, slot.nodeEnd, headerStyle, showX), measure, scale * textScale));
      return legacyCenteredColumnPx(rows, 0).columnWidthPx + 2 * PERIOD_HEADER_CARD_PAD_DP * scale;
    }
    return legacyLineWidthVp(slots, headerStyle, scale, measure, showX, textScale);
  }
  let maxLabel: number = 0;
  for (const slot of slots) {
    const label: string = headerLabelFor(slot.nodeStart, slot.nodeEnd, headerStyle, showX);
    maxLabel = Math.max(maxLabel, measure(label, headerLabelFontSp(scale * textScale), HEADER_LABEL_WEIGHT));
  }
  return Math.max(maxLabel + 2 * PERIOD_HEADER_CARD_PAD_DP * scale, hiddenTimeMinWidth * scale);
}

// ─── 节次栏列宽/字号取舍 (Android PeriodHeaderColumnSizing — 932c0c43c/#576) ──
// 字号/宽度两个用户滑杆在这里汇合: 列宽从预留宽度算起, 字号由行高和列宽共同收口,
// 任何取值下实际文字都放得进列宽, 不截断 (见 Android PeriodHeaderColumnSizing.solve 文档注释)。

/** 默认列宽下限 (未乘网格缩放)。 */
export const PERIOD_HEADER_MIN_WIDTH_DP: number = 46;
/** 收窄列宽时文字最多缩到默认的这个比例。 */
export const PERIOD_HEADER_MIN_TEXT_SCALE: number = 0.55;
/** 加宽后最多占网格总宽的比例。 */
export const PERIOD_HEADER_MAX_WIDTH_FRACTION: number = 0.35;
/** legacy 两行间距 (未乘网格缩放) — PeriodHeaderCellContent LEGACY_ROW_GAP_DP 同值。 */
export const LEGACY_ROW_GAP_DP: number = 2;
/** 真实宽度到位前(首帧)的安全回退值 — 大到不会成为 resolveGridContentWidthVp 的实际约束。 */
export const GRID_CONTENT_WIDTH_SAFE_FALLBACK_DP: number = 100000;

/**
 * 网格内容总宽(节次栏 + 全部可见日列 + 列间距), 喂给 solvePeriodHeaderSize 的 totalWidthDp 入参。
 *
 * 对齐安卓 GridMetrics.kt:137 的 totalWidth = contentWidth(BoxWithConstraints 测得的 maxWidth,
 * 是网格外层容器从父级拿到的真实可用宽度) — 只认容器自身实测的宽度, 减去它自己声明的左右内边距,
 * 不从节次栏宽度或日列宽度反推(那样会形成循环依赖: 节次栏变宽 → 日列变窄 → 反推出的总宽跟着
 * 变小 → 宽度滑杆的上限跟着变小, 932c0c43c/#576 走查修复前就是这个问题)。
 * [rawAreaW] 尚未取得真实宽度(容器 onAreaChange 还没触发过)时传 0 或负数, 退化成
 * [GRID_CONTENT_WIDTH_SAFE_FALLBACK_DP], 保证求解器不会在那一帧被过窄的上限钳死。
 */
export function resolveGridContentWidthVp(rawAreaW: number, paddingDp: number): number {
  if (rawAreaW <= 0) {
    return GRID_CONTENT_WIDTH_SAFE_FALLBACK_DP;
  }
  return Math.max(rawAreaW - 2 * paddingDp, 1);
}
/** 与 adaptiveHeaderLabelStyle/adaptiveHeaderTimeStyle 的行高一致: 字号 × 1.25 */
const LEGACY_LABEL_LINE_SP: number = HEADER_BASE_LABEL_SP * 1.25;
const LEGACY_TIME_LINE_SP: number = HEADER_BASE_TIME_SP * 1.25;

/** 列宽/字号取舍的结果。 */
export class PeriodHeaderSizeResult {
  widthDp: number = 0;
  textScale: number = 0;
}

/** solve — Android PeriodHeaderColumnSizing.solve 同算法, 单位 vp */
export function solvePeriodHeaderSize(
  fontScale: number, widthScale: number, maxTextScale: number,
  minWidthDp: number, horizontalPadDp: number, totalWidthDp: number,
  reservedWidthAt: (textScale: number) => number,
  drawnWidthAt: ((textScale: number) => number) | null = null,
): PeriodHeaderSizeResult {
  const fitting: number = maxTextScale >= 0.999 ? 1 : maxTextScale;
  const drawn: number = Math.min(fitting * fontScale, Math.max(fitting, maxTextScale));
  const drawnFn: (textScale: number) => number = drawnWidthAt !== null ? drawnWidthAt : reservedWidthAt;
  const drawnWidth: number = drawnFn(drawn);
  const reserveScale: number = fontScale <= 1 ? fontScale : Math.max(1, drawn);
  const reserved: number = Math.max(Math.max(reservedWidthAt(reserveScale), drawnWidth), minWidthDp);
  const defaultWidth: number = Math.max(reserveScale === 1 ? reserved : reservedWidthAt(1), minWidthDp);
  const widest: number = Math.max(totalWidthDp * PERIOD_HEADER_MAX_WIDTH_FRACTION, defaultWidth);
  const text: number = Math.max(drawnWidth - horizontalPadDp, 0);
  const narrowest: number = horizontalPadDp + text * Math.min(1, PERIOD_HEADER_MIN_TEXT_SCALE / drawn);
  let width: number = reserved * widthScale;
  width = Math.min(width, widest);
  width = Math.max(width, narrowest);
  const room: number = width - horizontalPadDp;
  const shrink: number = room < text ? room / text : 1;
  const out: PeriodHeaderSizeResult = new PeriodHeaderSizeResult();
  out.widthDp = width;
  out.textScale = drawn * shrink;
  return out;
}

/**
 * maxTextScale — 行高装得下的最大文字系数 (Android PeriodHeaderColumnSizing.maxTextScale)。
 * [threeLineLabelSp] 传三行布局的默认标签字号, legacy 传 null。
 */
export function maxHeaderTextScale(
  contentHeightDp: number, scale: number, systemFontScale: number,
  threeLineLabelSp: number | null, hideTime: boolean,
): number {
  const spPerDp: number = scale * systemFontScale;
  if (threeLineLabelSp !== null) {
    const heightSp: number = contentHeightDp / spPerDp;
    const labelSpForHeight: number = (Math.max(heightSp, 1) + 2.5) / 3.75;
    return labelSpForHeight / threeLineLabelSp;
  }
  if (hideTime) {
    return contentHeightDp / (LEGACY_LABEL_LINE_SP * spPerDp);
  }
  const lines: number = (LEGACY_LABEL_LINE_SP + LEGACY_TIME_LINE_SP) * spPerDp;
  const withGap: number = (contentHeightDp - LEGACY_ROW_GAP_DP * scale) / lines;
  return withGap >= 1 ? withGap : Math.min(1, contentHeightDp / lines);
}

/**
 * 三行布局按实际绘制字号实测的整列列宽 (Android GridMetrics drawnWidthAt 的 threeLineColumn 分支) —
 * 列内各行按 solveColumnPlacement 对齐后共用同一个 contentWidth, 取第一行即可。
 */
export function threeLineColumnWidthVp(
  slots: HeaderSlotInput[], headerStyle: string, scale: number, measure: HeaderMeasureFn,
  font: PeriodHeaderAdaptiveFont, hangingUnits: number = 0, showX: boolean = false,
): number {
  const rows: PeriodHeaderMetrics[] = slots.filter((s: HeaderSlotInput): boolean => !s.isPlaceholder)
    .map((slot: HeaderSlotInput): PeriodHeaderMetrics => {
      const label: string = headerLabelFor(slot.nodeStart, slot.nodeEnd, headerStyle, showX);
      const startW: number = measure(slot.displayStart, font.timeSize * scale, HEADER_TIME_WEIGHT);
      const endW: number = measure(slot.displayEnd, font.timeSize * scale, HEADER_TIME_WEIGHT);
      const labelW: number = measure(label, font.labelSize * scale, HEADER_LABEL_WEIGHT);
      return new PeriodHeaderMetrics(startW, endW, labelW, showX && slot.nodeStart === slot.nodeEnd);
    });
  if (rows.length === 0) {
    return 2 * PERIOD_HEADER_CARD_PAD_DP * scale;
  }
  const placements: PeriodHeaderPlacement[] = solveColumnPlacement(rows, hangingUnits);
  return placements[0].contentWidth + 2 * PERIOD_HEADER_CARD_PAD_DP * scale;
}

/**
 * periodHeaderColumnSizeVp — Android periodHeaderColumnSize 的顶层入口: 解出列宽与整列共用的字号系数。
 * [threeLineFont] 三行布局的整列默认字号 (headerFontForColumn 的结果); legacy 传 null。
 * [contentHeightDp] 最矮一行的内容高 (已扣内边距); [systemFontScale] 系统字体放大倍率, 默认 1。
 */
export function periodHeaderColumnSizeVp(
  slots: HeaderSlotInput[], headerStyle: string, scale: number, measure: HeaderMeasureFn,
  threeLineFont: PeriodHeaderAdaptiveFont | null, hangingUnits: number, showX: boolean,
  hideTime: boolean, centerTime: boolean, contentHeightDp: number, totalWidthVp: number,
  fontScale: number, widthScale: number, systemFontScale: number = 1,
): PeriodHeaderSizeResult {
  const maxTextScale: number = maxHeaderTextScale(
    contentHeightDp, scale, systemFontScale, threeLineFont !== null ? threeLineFont.labelSize : null, hideTime,
  );
  const minWidthDp: number = PERIOD_HEADER_MIN_WIDTH_DP * scale;
  const horizontalPadDp: number = 2 * PERIOD_HEADER_CARD_PAD_DP * scale;
  const reservedWidthAt = (textScale: number): number => threeLineFont !== null
    ? threeLineWidthVp(slots, headerStyle, scale, measure, hangingUnits, showX, HEADER_MAX_LABEL_SP * textScale)
    : legacyTimeWidthVp(slots, headerStyle, scale, measure, showX, hideTime, centerTime, textScale, 0);
  const baseFont: PeriodHeaderAdaptiveFont = threeLineFont !== null ? threeLineFont : new PeriodHeaderAdaptiveFont(0, 0);
  const drawnWidthAt = (textScale: number): number => threeLineFont !== null
    ? threeLineColumnWidthVp(slots, headerStyle, scale, measure, baseFont.scaledBy(textScale), hangingUnits, showX)
    : legacyTimeWidthVp(slots, headerStyle, scale, measure, showX, hideTime, centerTime, textScale, 0);
  return solvePeriodHeaderSize(fontScale, widthScale, maxTextScale, minWidthDp, horizontalPadDp, totalWidthVp, reservedWidthAt, drawnWidthAt);
}

/**
 * resolveHeaderColumnBaseFont — 三行布局整列基准字号(未叠加字号滑杆的 textScale), 与
 * CourseTableView.headerColumnBaseFont 同口径; legacy 布局不需要, 直接返回 null。
 * 真实网格与设置页预览共用这一份, 不另写一份(932c0c43c/#576 走查补齐: 此前只有 CourseTableView
 * 私有方法这一份实现, 设置页预览读不到, 只能各自按近似值瞎算)。
 */
export function resolveHeaderColumnBaseFont(
  slots: HeaderSlotInput[], layout: string, style: string, scale: number, measure: HeaderMeasureFn,
  showX: boolean, contentHeightDp: number,
): PeriodHeaderAdaptiveFont | null {
  if (layout !== 'three_line') {
    return null;
  }
  const constraints: HeaderRowConstraint[] = slots.map((s: HeaderSlotInput): HeaderRowConstraint => {
    const label: string = headerLabelFor(s.nodeStart, s.nodeEnd, style, showX);
    const startW: number = measure(s.displayStart, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const endW: number = measure(s.displayEnd, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const labelW: number = measure(label, headerLabelFontSp(scale), HEADER_LABEL_WEIGHT);
    const c: HeaderRowConstraint = new HeaderRowConstraint();
    c.timeMaxWidthSp = Math.max(startW, endW);
    c.labelWidthSp = labelW;
    c.inkWidthSp = c.timeMaxWidthSp + labelW;
    return c;
  });
  return headerFontForColumn(240, contentHeightDp, constraints);
}

/**
 * resolveHeaderColumnWidthDp — 节次栏真实列宽(vp, 已乘 scale), 与 CourseTableView.headerColWidth
 * 同口径: 内部用 resolveHeaderColumnBaseFont 求三行布局的基准字号, 再喂给 periodHeaderColumnSizeVp。
 * 只要列宽本身(不要连带的 textScale)时用这个, 真实网格与设置页预览共用。
 */
export function resolveHeaderColumnWidthDp(
  slots: HeaderSlotInput[], layout: string, style: string, scale: number, measure: HeaderMeasureFn,
  hanging: number, showX: boolean, hideTime: boolean, timeAlignmentCenter: boolean,
  contentHeightDp: number, totalWidthDp: number, fontScale: number, widthScale: number,
): number {
  const threeLineFont: PeriodHeaderAdaptiveFont | null =
    resolveHeaderColumnBaseFont(slots, layout, style, scale, measure, showX, contentHeightDp);
  return periodHeaderColumnSizeVp(
    slots, style, scale, measure, threeLineFont, hanging, showX, hideTime, timeAlignmentCenter,
    contentHeightDp, totalWidthDp, fontScale, widthScale,
  ).widthDp;
}

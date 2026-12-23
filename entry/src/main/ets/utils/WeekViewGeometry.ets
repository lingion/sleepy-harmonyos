/**
 * 周视图几何换算 — 对应安卓 CourseTableView.kt 的 WeekStrip、DaySummaryCell 与 ConflictLaneRow。
 * 全部为纯函数, 便于在 Node 里直接执行验证。
 */

/** 冲突栏字体满档所需的栏宽 */
export const WEEK_LANE_SCALE_BASE: number = 150;
/** 冲突栏字体压缩下限 */
export const WEEK_LANE_SCALE_FLOOR: number = 0.6;
/** 栏宽低于此值时隐藏侧栏与副信息 */
const WEEK_LANE_HIDE_SIDE_W: number = 110;
/** 摘要格最小高 */
const STRIP_MIN_H: number = 132;

/** 单栏宽 = (行宽 - 栏距 * (栏数 - 1)) / 栏数; 尚未量到行宽时按满档 */
export function weekLaneWidth(rowW: number, gap: number, count: number): number {
  if (rowW <= 0 || count <= 0) {
    return WEEK_LANE_SCALE_BASE;
  }
  return Math.max(0, (rowW - gap * (count - 1)) / count);
}

export function weekLaneScale(laneW: number): number {
  if (laneW >= WEEK_LANE_SCALE_BASE) {
    return 1;
  }
  return Math.max(laneW / WEEK_LANE_SCALE_BASE, WEEK_LANE_SCALE_FLOOR);
}

export function weekLaneHidesSide(laneW: number): boolean {
  return laneW < WEEK_LANE_HIDE_SIDE_W;
}

/** 摘要格内容宽 = (条宽 - 两侧 16 - 栏距) / 天数 - 格内左右边距 */
export function weekStripCellInner(stripW: number, scale: number, days: number): number {
  if (stripW <= 0 || days <= 0) {
    return 0;
  }
  return Math.max(0, (stripW - 32 - 6 * scale * (days - 1)) / days - 12 * scale);
}

/** 完整的课程数文字放不下时只显示数字 */
export function weekBadgeText(full: string, count: number, fullTextW: number, available: number): string {
  return fullTextW <= available ? full : `${count}`;
}

/** 七格等高: 取可见各天内容自然高的最大值加上下边距, 不低于 132 */
export function weekStripMinHeight(scale: number, naturalHeights: number[], days: number[]): number {
  let content: number = 0;
  for (let i = 0; i < days.length; i++) {
    content = Math.max(content, naturalHeights[days[i]] ?? 0);
  }
  return Math.max(STRIP_MIN_H * scale, content + 16 * scale);
}

/** 定高卡片里一段文字最多能放几行: 扣掉预留高度后按行高取整, 至少一行 */
export function linesThatFit(innerH: number, lineH: number, reservedH: number, maxLines: number): number {
  const lines: number = Math.floor((innerH - reservedH) / lineH);
  return Math.max(1, Math.min(maxLines, lines));
}

/** 按字宽估算一段文字的行数: 全角按一个字号宽, 半角按 0.56 个字号宽 */
export function estimatedLines(text: string, fontSize: number, width: number, maxLines: number): number {
  if (width <= 0) {
    return 1;
  }
  let w: number = 0;
  for (let i = 0; i < text.length; i++) {
    w += text.charCodeAt(i) > 0xFF ? fontSize : fontSize * 0.56;
  }
  return Math.max(1, Math.min(maxLines, Math.ceil(w / width)));
}

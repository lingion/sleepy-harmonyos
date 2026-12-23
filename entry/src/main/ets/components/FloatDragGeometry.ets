/**
 * FloatDragGeometry — 拖拽几何与落点换算 (纯数学, 无 UI)
 * 对齐 Android ui/component/FloatDragGeometry.kt + FloatOccurrence.kt 的几何职责。
 *
 * 网格真实几何 (列宽、行表、滚动偏移) 由 CardsGridView 经 FloatGridMetrics 提供,
 * 缩放、行高、占位行、长课间带与晚间收起都已折算在内。下面的常量只在网格
 * 尚未就绪时兜底。
 *
 * 坐标系约定:
 *   - wrapper 坐标: 手势包裹层 (ScheduleGridGestureLayer) 本地坐标, 单位 vp
 *   - content 坐标: 网格滚动内容坐标 (第一行行顶 = 0)
 *   - 换算: contentY = wrapperY - gridTop + scrollOffset
 */

// ── 布局常量 (只读镜像 CourseTableView.ets 头部, 单位 vp) ──
export const FLOAT_SLOT_H: number = 52;
export const FLOAT_GAP_H: number = 4;
export const FLOAT_ROW_H: number = 56; // SLOT_H + GAP_H
export const FLOAT_TIME_W: number = 68;
export const FLOAT_GRID_PAD: number = 8;      // 网格根 Column padding
export const FLOAT_ROW_PAD: number = 8;       // 滚动内容 Row 左右 padding
export const FLOAT_HEAD_PAD_TOP: number = 4;  // 表头 Row padding top
export const FLOAT_HEAD_H: number = 52;       // 无日期表头高
export const FLOAT_HEAD_H_DATE: number = 56;  // 带日期表头高
export const FLOAT_CARD_INSET_RATIO: number = 0.04; // 卡片 x = 4% 列宽
export const FLOAT_CARD_WIDTH_RATIO: number = 0.92; // 卡宽 = 92% 列宽

/** 单个吸附候选格 — 列下标 (对 visibleDays) + 目标起始节次 */
export class FloatDropCell {
  dayIndex: number = 0;
  node: number = 1;
}

/** 触摸目标矩形匹配结果 */
export class FloatTargetMatch {
  /** 命中的课程行 (display 空间, id 即库中行 id); 空串 = 未命中课程 */
  courseId: number = -1;
  /** 锚定后的滚动偏移 (vp) */
  scrollOffset: number = 0;
  /** 命中的节次 (空格背景行匹配时有效, 否则 0) */
  rowNode: number = 0;
  /** 是否命中了网格容器兜底 (滚动偏移保持原估) */
  containerFallback: boolean = false;
}

/** 网格真实几何快照 — 由 CardsGridView 按当前渲染结果填写, 单位 vp */
export class FloatGridMetrics {
  /** 滚动视口顶 (包裹层坐标) */
  gridTop: number = 0;
  /** 第一个日列左缘 (包裹层坐标) */
  dayLeft: number = 0;
  dayColW: number = 0;
  viewportH: number = 0;
  contentH: number = 0;
  scrollY: number = 0;
  /** 真实节次行 (不含占位行): 节号、行顶、行高, 三表同下标 */
  rowNodes: number[] = [];
  rowTops: number[] = [];
  rowHeights: number[] = [];
  /** 已画出的课程卡: 课程编号、卡顶、卡高, 三表同下标 (自定时间课不按整格) */
  cardIds: number[] = [];
  cardTops: number[] = [];
  cardHeights: number[] = [];
}

/** 网格几何 — 由手势层按当前页面尺寸构造 */
export class GridGeometry {
  private readonly wrapW: number;
  private readonly wrapH: number;
  private readonly dayCnt: number;
  private readonly maxNd: number;
  private readonly withDate: boolean;

  private readonly metrics: FloatGridMetrics | null;

  constructor(wrapW: number, wrapH: number, dayCnt: number, maxNd: number, withDate: boolean,
    metrics: FloatGridMetrics | null = null) {
    this.metrics = metrics !== null && metrics.dayColW > 0 && metrics.rowNodes.length > 0 ? metrics : null;
    this.wrapW = wrapW;
    this.wrapH = wrapH;
    this.dayCnt = Math.max(1, dayCnt);
    this.maxNd = Math.max(1, maxNd);
    this.withDate = withDate;
  }

  /** 表头顶 (wrapper 坐标): 外层 padding 8 + 表头 padding top 4 + 表头高 */
  gridTop(): number {
    if (this.metrics !== null) return this.metrics.gridTop;
    return FLOAT_GRID_PAD + FLOAT_HEAD_PAD_TOP + (this.withDate ? FLOAT_HEAD_H_DATE : FLOAT_HEAD_H);
  }

  /** 网格内容总高 */
  contentH(): number {
    if (this.metrics !== null) return this.metrics.contentH;
    return this.maxNd * FLOAT_ROW_H;
  }

  /** 网格视口高 (Scroll 区域): wrapper 高 - 上下外层 padding - 表头 */
  viewportH(): number {
    if (this.metrics !== null) return this.metrics.viewportH;
    const h: number = this.wrapH - FLOAT_GRID_PAD * 2 - FLOAT_HEAD_PAD_TOP
      - (this.withDate ? FLOAT_HEAD_H_DATE : FLOAT_HEAD_H);
    return Math.max(0, h);
  }

  /** 最大可滚动偏移 */
  maxScroll(): number {
    return Math.max(0, this.contentH() - this.viewportH());
  }

  /** 单列宽 */
  dayColW(): number {
    if (this.metrics !== null) return this.metrics.dayColW;
    const contentW: number = this.wrapW - FLOAT_GRID_PAD * 2 - FLOAT_ROW_PAD * 2 - FLOAT_TIME_W;
    return Math.max(1, contentW / this.dayCnt);
  }

  /** 第 i 列 (0-based) 左缘 x (wrapper 坐标) */
  dayColLeft(i: number): number {
    if (this.metrics !== null) return this.metrics.dayLeft + i * this.metrics.dayColW;
    return FLOAT_GRID_PAD + FLOAT_ROW_PAD + FLOAT_TIME_W + i * this.dayColW();
  }

  /** node 行顶的 content y */
  rowTopContentY(node: number): number {
    if (this.metrics !== null) {
      const idx: number = this.metrics.rowNodes.indexOf(node);
      return idx >= 0 ? this.metrics.rowTops[idx] : 0;
    }
    return (node - 1) * FLOAT_ROW_H;
  }

  /** 最后一个可放置的节号 */
  maxNode(): number {
    return this.metrics !== null ? this.metrics.rowNodes[this.metrics.rowNodes.length - 1] : this.maxNd;
  }

  /** 从 startNode 起跨 steps 节的卡高: 末行行底减首行行顶 */
  spanH(startNode: number, steps: number): number {
    if (this.metrics !== null) {
      const first: number = this.metrics.rowNodes.indexOf(startNode);
      if (first >= 0) {
        const last: number = Math.min(first + steps, this.metrics.rowNodes.length) - 1;
        return this.metrics.rowTops[last] + this.metrics.rowHeights[last] - this.metrics.rowTops[first];
      }
    }
    return this.cardH(steps);
  }

  /** 等距兜底的卡高 */
  private cardH(steps: number): number {
    return steps * FLOAT_ROW_H - FLOAT_GAP_H;
  }

  /** 卡片渲染 steps 钳制 (CardsGridView.stepsOf 口径) */
  clampedSteps(startNode: number, step: number): number {
    return Math.max(1, Math.min(step, this.maxNode() - startNode + 1));
  }

  /** x (wrapper) → 列下标, 水平出界钳首/末列 (Android commitFloatDrop 列向钳位口径) */
  dayIndexAtX(x: number): number {
    const w: number = this.dayColW();
    const idx: number = Math.floor((x - this.dayColLeft(0)) / w);
    if (idx < 0) return 0;
    if (idx > this.dayCnt - 1) return this.dayCnt - 1;
    return idx;
  }

  /** x 是否落在日列区域 (节次列/表头不算) */
  insideDayCols(x: number): boolean {
    const left: number = this.dayColLeft(0);
    const right: number = this.dayColLeft(this.dayCnt - 1) + this.dayColW();
    return x >= left && x <= right;
  }

  /** content y → 行号 (向下取整), 钳 [1, maxNode] */
  nodeAtContentY(contentY: number): number {
    if (this.metrics !== null) {
      let hit: number = this.metrics.rowNodes[0];
      for (let i = 0; i < this.metrics.rowNodes.length; i++) {
        if (contentY >= this.metrics.rowTops[i]) hit = this.metrics.rowNodes[i];
      }
      return hit;
    }
    const n: number = Math.floor(contentY / FLOAT_ROW_H) + 1;
    if (n < 1) return 1;
    if (n > this.maxNd) return this.maxNd;
    return n;
  }

  /** content y → 最近的吸附起始节次 (卡顶就近取整), 钳 [1, maxNode - step + 1] */
  snapNodeAtContentY(contentY: number, steps: number): number {
    if (this.metrics !== null) {
      const lastStart: number = Math.max(0, this.metrics.rowNodes.length - steps);
      let best: number = 0;
      for (let i = 1; i <= lastStart; i++) {
        if (Math.abs(this.metrics.rowTops[i] - contentY) < Math.abs(this.metrics.rowTops[best] - contentY)) {
          best = i;
        }
      }
      return this.metrics.rowNodes[best];
    }
    const n: number = Math.round(contentY / FLOAT_ROW_H) + 1;
    const limit: number = Math.max(1, this.maxNd - steps + 1);
    if (n < 1) return 1;
    if (n > limit) return limit;
    return n;
  }

  /** node 行顶的 wrapper y (给定滚动偏移) */
  rowTopVp(node: number, scrollOffset: number): number {
    return this.gridTop() + this.rowTopContentY(node) - scrollOffset;
  }

  /** 课程卡左上角 (wrapper 坐标, 给定列下标与滚动偏移) */
  courseTopLeft(course: CourseEntityLite, dayIndex: number, scrollOffset: number): FloatPoint {
    const steps: number = this.clampedSteps(course.startNode, course.step);
    const p: FloatPoint = new FloatPoint();
    p.x = this.dayColLeft(dayIndex) + this.dayColW() * FLOAT_CARD_INSET_RATIO;
    p.y = this.rowTopVp(course.startNode, scrollOffset);
    p.h = this.spanH(course.startNode, steps);
    p.w = this.dayColW() * FLOAT_CARD_WIDTH_RATIO;
    if (this.metrics !== null) {
      const drawn: number = this.metrics.cardIds.indexOf(course.id);
      if (drawn >= 0) {
        p.y = this.gridTop() + this.metrics.cardTops[drawn] - scrollOffset;
        p.h = this.metrics.cardHeights[drawn];
      }
    }
    return p;
  }

  /** 课程在 visibleDays 中的列下标; 不在返回 -1 */
  dayIndexOf(day: number, visibleDays: number[]): number {
    for (let i = 0; i < visibleDays.length; i++) {
      if (visibleDays[i] === day) return i;
    }
    return -1;
  }
}

/** 轻量点/矩形 — 避免无类型对象字面量 */
export class FloatPoint {
  x: number = 0;
  y: number = 0;
  w: number = 0;
  h: number = 0;
}

// ── 末列长按菜单竖排 (Android v1.1.0 commit 58931ca3d) ──
// CourseTableView.kt:1490-1492 menuStackedEdge = retainedLifted?.day == sortedDays.lastOrNull();
// FloatDragGeometry.kt:75-98 floatOverlayPlacement(stackedPopup) —
//   横排: 整条菜单底缘贴卡顶上方 popupOffset; 竖排: 骨架高 = 卡高 + 2×popupOffset,
//   两枚胶囊贴上下两端 (SpaceBetween), 「调整本次」卡顶、「删除本次」卡底。
/** 菜单距卡留白 — CourseTableView.kt:1498 popupOffset = d(36f), scale=1 时 36vp */
export const FLOAT_POPUP_OFFSET: number = 36;

/**
 * 末列判据 — 只看课程所在日 = 本周可见列排序后的最右一列 (星期日等);
 * 其余列保持完整横向双按钮, 不做任何扩展边界 (kt:1490-1492 注释原义)。
 * liftedDay < 0 / 空列 → false。
 */
export function floatMenuStackedEdge(liftedDay: number, visibleDays: number[]): boolean {
  if (liftedDay < 0 || visibleDays.length === 0) {
    return false;
  }
  let last: number = visibleDays[0];
  for (let i = 1; i < visibleDays.length; i++) {
    if (visibleDays[i] > last) {
      last = visibleDays[i];
    }
  }
  return liftedDay === last;
}

/** 竖排定位骨架 (wrapper 坐标): 顶 = 卡顶 - 留白 (钳 0), 高 = 卡高 + 2×留白 */
export function floatStackedPopupFrame(cardTop: number, cardH: number,
  popupOffset: number): FloatPoint {
  const p: FloatPoint = new FloatPoint();
  p.y = Math.max(0, cardTop - popupOffset);
  p.h = Math.max(0, cardH + popupOffset * 2);
  return p;
}

/** 矩形命中 — Android Rect.contains 口径 (左/上含, 右/下不含) */
export function floatRectContains(r: FloatPoint, x: number, y: number): boolean {
  return x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;
}

/** 任一矩形命中 — FloatOccurrence.kt:336 popupBoundsList.any { it.contains(position) } */
export function floatRectsContain(rects: FloatPoint[], x: number, y: number): boolean {
  for (let i = 0; i < rects.length; i++) {
    if (floatRectContains(rects[i], x, y)) {
      return true;
    }
  }
  return false;
}

/**
 * 菜单命中矩形并集包围盒 — FloatOccurrence.kt:185-192 popupBounds 兼容读取口:
 * listOfNotNull(...).reduce { min(left/top), max(right/bottom) }; 空列表 → null。
 */
export function floatPopupBoundsUnion(rects: FloatPoint[]): FloatPoint | null {
  if (rects.length === 0) {
    return null;
  }
  let left: number = rects[0].x;
  let top: number = rects[0].y;
  let right: number = rects[0].x + rects[0].w;
  let bottom: number = rects[0].y + rects[0].h;
  for (let i = 1; i < rects.length; i++) {
    const r: FloatPoint = rects[i];
    left = Math.min(left, r.x);
    top = Math.min(top, r.y);
    right = Math.max(right, r.x + r.w);
    bottom = Math.max(bottom, r.y + r.h);
  }
  const out: FloatPoint = new FloatPoint();
  out.x = left;
  out.y = top;
  out.w = right - left;
  out.h = bottom - top;
  return out;
}

/** 课程几何视图 — 只带换算所需字段 (避免跨模块依赖 CourseEntity) */
export class CourseEntityLite {
  id: number = 0;
  day: number = 1;
  startNode: number = 1;
  step: number = 1;
}

/**
 * 吸附投影 + 合法性判定 (Android applyFloatSnap/projectFloatDrop 口径):
 *   - 水平出界: 钳首/末列 (合法)
 *   - 垂直越界: startNode + steps - 1 > maxNode → 非法 (null)
 *   - 撞不可放区: 目标区间与当前周其他课程行重叠 → 非法 (null)
 * 返回 null = 非法落点 (跟手不吸附, 松手弹回)。
 */
export function snapDropTarget(
  geo: GridGeometry, courses: CourseEntityLite[], draggedId: number,
  visibleDays: number[], dayIndex: number, cardTopContentY: number, steps: number,
): FloatDropCell | null {
  if (steps < 1 || dayIndex < 0 || dayIndex >= visibleDays.length) return null;
  const maxNode: number = geo.maxNode();
  const node: number = geo.snapNodeAtContentY(cardTopContentY, steps);
  if (node + steps - 1 > maxNode) return null;
  const dayNumber: number = visibleDays[dayIndex];
  const end: number = node + steps - 1;
  for (let i = 0; i < courses.length; i++) {
    const c: CourseEntityLite = courses[i];
    if (c.id === draggedId) continue;
    if (c.day !== dayNumber) continue;
    // 节次区间相交即撞不可放区 (任务铁律: 撞不可放区回弹)
    if (end >= c.startNode && node <= c.startNode + c.step - 1) return null;
  }
  const cell: FloatDropCell = new FloatDropCell();
  cell.dayIndex = dayIndex;
  cell.node = node;
  return cell;
}

/**
 * 触摸目标矩形 → 课程命中 (含滚动偏移锚定):
 * 目标矩形(最内层组件, 可能是卡内的 Text)必须完全落在某张卡的渲染矩形内。
 * 多候选 (同列同高卡在滚动窗口内) 时取 scrollHat 最近者。
 */
export function matchCourseByTargetRect(
  geo: GridGeometry, courses: CourseEntityLite[], visibleDays: number[],
  targetTop: number, targetLeft: number, targetW: number, targetH: number,
  scrollHat: number,
): FloatTargetMatch {
  const result: FloatTargetMatch = new FloatTargetMatch();
  const maxScroll: number = geo.maxScroll();
  let best: CourseEntityLite | null = null;
  let bestScore: number = Number.MAX_VALUE;
  let bestScroll: number = scrollHat;
  for (let i = 0; i < courses.length; i++) {
    const c: CourseEntityLite = courses[i];
    const dayIdx: number = geo.dayIndexOf(c.day, visibleDays);
    if (dayIdx < 0) continue;
    const steps: number = geo.clampedSteps(c.startNode, c.step);
    const cardTopContent: number = geo.rowTopContentY(c.startNode);
    const cardH: number = geo.spanH(c.startNode, steps);
    // s 需满足: 卡顶 ≤ targetTop 且 卡底 ≥ targetBottom (容差 2vp)
    const sTop: number = geo.gridTop() + cardTopContent - targetTop - 2;
    const sBottom: number = geo.gridTop() + cardTopContent + cardH - (targetTop + targetH) + 2;
    const sMin: number = Math.max(sTop, sBottom);
    if (sMin > maxScroll + 1) continue;
    // 横向: 目标矩形须落在列的卡带内 (容差 3vp)
    const colLeft: number = geo.dayColLeft(dayIdx);
    const cardLeft: number = colLeft + geo.dayColW() * FLOAT_CARD_INSET_RATIO;
    const cardW: number = geo.dayColW() * FLOAT_CARD_WIDTH_RATIO;
    if (targetLeft < cardLeft - 3 || targetLeft + targetW > cardLeft + cardW + 3) continue;
    // 目标高度不得超过卡高 (容差 4vp) — 排除整列 Stack 兜底命中
    if (targetH > cardH + 4) continue;
    const sMid: number = Math.max(0, sMin);
    const score: number = Math.abs(sMid - scrollHat);
    if (score < bestScore) {
      bestScore = score;
      best = c;
      bestScroll = sMid;
    }
  }
  if (best !== null) {
    result.courseId = best.id;
    result.scrollOffset = bestScroll;
  }
  return result;
}

/**
 * 触摸目标矩形 → 空格背景行命中 (背景行高 SLOT_H, 行距 ROW_H)。
 * 多候选取 scrollHat 最近者; 未命中返回 rowNode = 0。
 */
export function matchRowByTargetRect(
  geo: GridGeometry, slotNodes: number[],
  targetTop: number, targetLeft: number, targetW: number, targetH: number,
  colLeft: number, colW: number, scrollHat: number,
): FloatTargetMatch {
  const result: FloatTargetMatch = new FloatTargetMatch();
  const maxScroll: number = geo.maxScroll();
  let bestNode: number = 0;
  let bestScore: number = Number.MAX_VALUE;
  let bestScroll: number = scrollHat;
  for (let k = 0; k < slotNodes.length; k++) {
    const rowTopContent: number = k * FLOAT_ROW_H;
    // s: 背景行顶 ≤ targetTop 且 行底 ≥ targetBottom (容差 3vp)
    const sTop: number = geo.gridTop() + rowTopContent - targetTop - 3;
    const sBottom: number = geo.gridTop() + rowTopContent + FLOAT_SLOT_H - (targetTop + targetH) + 3;
    const sMin: number = Math.max(sTop, sBottom);
    if (sMin > maxScroll + 1) continue;
    if (targetH > FLOAT_SLOT_H + 4) continue;
    // 横向: 背景行占满整列
    if (targetLeft < colLeft - 3 || targetLeft + targetW > colLeft + colW + 3) continue;
    const sMid: number = Math.max(0, sMin);
    const score: number = Math.abs(sMid - scrollHat);
    if (score < bestScore) {
      bestScore = score;
      bestNode = slotNodes[k];
      bestScroll = sMid;
    }
  }
  if (bestNode > 0) {
    result.rowNode = bestNode;
    result.scrollOffset = bestScroll;
  }
  return result;
}

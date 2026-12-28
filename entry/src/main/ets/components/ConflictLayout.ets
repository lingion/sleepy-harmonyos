/**
 * ConflictLayout — 网格视图冲突课程布局引擎 (纯计算, 无 ArkUI 组件)
 *
 * 1:1 移植 Android util/ConflictLayoutEngine.kt (v7.10.16r) + ConflictCard.kt 的
 * 几何纯函数 (conflictCardRectFrac / conflictMarkRectFrac / markHitArea /
 * foldSwitchHitArea / clusterForm / conflictShowBadge / clusterYOffset /
 * overlayMarkOrder / layoutFor) + TimeTableUtils.timeToFractionalRows。
 *
 * 聚簇规则: 仅同一天内, 节点区间 [startNode, startNode+step-1] (闭区间)相交的课程
 * 经传递闭包归为一簇 (链式相邻亦传播, 如 1-2 / 2-3 / 3-4 三课同簇)。
 * timeJson 非空时重叠判定按真实分钟区间: ownTime 课用自身起止, 常规课用节次起止;
 * 一方时间不可解析时混合域不成簇 (宁可漏报不可误报)。跨天永不聚簇; size<2 不返回。
 *
 * 主课判定序 (primaryOrder): step 降 > startNode 升 > id 升。
 *
 * 变体 (hidden 课标记): NONE=无标记, STACK=叠层偏移, FOLD=折角揭示, RAIL=顶卡收窄。
 * 三种 style (stack/fold/rail) 均按样式直配; fold 永远 FOLD。
 *
 * 图层语义 (v7.8): layers = chainGroups(courses) — 反复从剩余课中提取最大互不重叠
 * 集合 (按右端点贪心), 层内课零重叠可并排。z 序以图层为整体切换单元。
 *
 * ArkTS 约束遵守: 无 enum (const 常量), 无 any/unknown, 无 regex 字面量,
 * 无函数声明式表达式 (仅箭头函数), 无解构/展开, 无嵌套具名函数,
 * Map.keys() 一律 Array.from 包裹。
 */
import { CourseEntity } from '../model/ScheduleData';
import { TimeSlot, timeSlotsFor, effectiveCourseTime } from '../utils/TimeTableUtils';

// ─── 变体常量 (对齐 Android ConflictVariant 枚举; ArkTS 禁 enum, 用 const + number) ──
export const CONFLICT_VARIANT_NONE: number = 0;
export const CONFLICT_VARIANT_STACK: number = 1;
export const CONFLICT_VARIANT_FOLD: number = 2;
export const CONFLICT_VARIANT_RAIL: number = 3;
/** 冲突变体类型 — 取值仅限上面四个 CONFLICT_VARIANT_* 常量 */
export type ConflictVariant = number;

/** 加权行坐标 → dp 映射 (与宿主网格 yOfRows 同一真值; null = 全标准行, 裸 rowH) */
export type SpanDpFn = (fromRow: number, toRow: number) => number;

// ─── 视觉基线常量 (对齐 ConflictCard.kt 视觉常量, 单位 vp, 与 Android dp 同值) ──
/** STACK/FOLD 命中区视觉基准边 */
export const MARK_SQUARE_DP: number = 16;
/** 命中区在视觉区基础上的总内延 — 手指命中容差 */
export const MARK_HIT_PAD_DP: number = 20;
/** STACK 叠卡收缩量测试基线 (实际值跟用户设置走) */
export const STACK_OFFSET_DP: number = 8;
/** FOLD 折痕直角边长默认基线 (实际值跟用户设置走) */
export const FOLD_SIZE_DP: number = 16;
/** RAIL 顶卡收窄量测试基线 */
export const RAIL_INSET_DP: number = 10;
/** N 徽标直径 / 字号 */
export const BADGE_SIZE_DP: number = 14;
export const BADGE_FONT_SP: number = 8;
/** 课程卡圆角 — 与 Android SleepyTheme.shapes.medium(12dp) 同源 */
export const CARD_CORNER_DP: number = 12;
/** 冲突卡描边宽 */
export const CARD_BORDER_DP: number = 1;
/** FOLD 虚线轮廓: 段长/段间隙 */
export const DASH_LEN_DP: number = 4;
export const DASH_GAP_DP: number = 3;

// ─── 数据结构 ──────────────────────────────────────────────

/** 同一天的冲突簇 — 簇内课程区间两两经传递闭包相连 (直接或间接共享节次) */
export class ConflictCluster {
  day: number;
  courses: CourseEntity[];
  constructor(day: number, courses: CourseEntity[]) {
    this.day = day;
    this.courses = courses;
  }
}

/**
 * 单课布局结果 — zRank=0 即该课所在图层为顶层; hidden=零露出;
 * variant 仅 hidden 课非 NONE; chainFront = 该课属于链式多课层且该层当前为顶层。
 */
export class LaidOutCourse {
  course: CourseEntity;
  zRank: number;
  hidden: boolean;
  variant: ConflictVariant;
  chainFront: boolean;
  constructor(course: CourseEntity, zRank: number, hidden: boolean, variant: ConflictVariant, chainFront: boolean) {
    this.course = course;
    this.zRank = zRank;
    this.hidden = hidden;
    this.variant = variant;
    this.chainFront = chainFront;
  }
}

/** 簇内单卡/命中区放置矩形 (vp), 渲染与调用方共用同一份真值 */
export class ConflictRect {
  x: number;
  y: number;
  width: number;
  height: number;
  constructor(x: number, y: number, width: number, height: number) {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
  }
}

/** 命中区尺寸 (宽, 高) */
export class ConflictHitArea {
  w: number;
  h: number;
  constructor(w: number, h: number) {
    this.w = w;
    this.h = h;
  }
}

/** 分钟区间 (自午夜起) */
export class ConflictInterval {
  lo: number;
  hi: number;
  constructor(lo: number, hi: number) {
    this.lo = lo;
    this.hi = hi;
  }
}

/** ownTime 课的小数行坐标 (startFrac/endFrac, 1.0 = 一整行) */
export class FracRows {
  startFrac: number;
  endFrac: number;
  constructor(startFrac: number, endFrac: number) {
    this.startFrac = startFrac;
    this.endFrac = endFrac;
  }
}

/** 并排栏位分配输入 — 一门课的小数行几何 */
export class LaneInput {
  courseId: number;
  startRow: number;
  spanRows: number;
  constructor(courseId: number, startRow: number, spanRows: number) {
    this.courseId = courseId;
    this.startRow = startRow;
    this.spanRows = spanRows;
  }
}

/** 簇内绘制项 — 卡或 Mark (hidden 课的命中区)。 */
export class ConflictDrawCard {
  laid: LaidOutCourse;
  constructor(laid: LaidOutCourse) {
    this.laid = laid;
  }
}

export class ConflictDrawMark {
  hiddenCourseId: number;
  variant: ConflictVariant;
  constructor(hiddenCourseId: number, variant: ConflictVariant) {
    this.hiddenCourseId = hiddenCourseId;
    this.variant = variant;
  }
}

/** 簇内绘制项联合类型 — 消费方用 instanceof 区分 */
export type ConflictDrawItem = ConflictDrawCard | ConflictDrawMark;

/** 簇内单课行几何: 行起点小数 + 行跨度小数 */
class RowGeom {
  start: number;
  span: number;
  constructor(start: number, span: number) {
    this.start = start;
    this.span = span;
  }
}

// ─── 内部工具 ──────────────────────────────────────────────

/**
 * "HH:mm" → 当日分钟数; 非法返回 -1。
 * 不用 regex 字面量 (ArkTS 约束), 手工按位校验两位数字。
 */
export function parseClockMinutes(raw: string): number {
  const v: string = raw.trim();
  const colon: number = v.indexOf(':');
  if (colon <= 0 || colon === v.length - 1) {
    return -1;
  }
  const hourPart: string = v.substring(0, colon);
  const minPart: string = v.substring(colon + 1);
  if (hourPart.length !== 2 || minPart.length !== 2) {
    return -1;
  }
  const h: number = Number(hourPart);
  const m: number = Number(minPart);
  if (Number.isNaN(h) || Number.isNaN(m)) {
    return -1;
  }
  if (!Number.isInteger(h) || !Number.isInteger(m)) {
    return -1;
  }
  if (h < 0 || h > 23 || m < 0 || m > 59) {
    return -1;
  }
  return h * 60 + m;
}

/** 分钟数 → "HH:mm" (当日有效区间内; 越界返回空串) */
export function minutesToClock(minutes: number): string {
  if (minutes < 0 || minutes >= 24 * 60) {
    return '';
  }
  const h: number = Math.floor(minutes / 60);
  const m: number = minutes % 60;
  const hs: string = h < 10 ? '0' + String(h) : String(h);
  const ms: string = m < 10 ? '0' + String(m) : String(m);
  return `${hs}:${ms}`;
}

/**
 * 课的真实时间区间 (分钟, 自午夜起) — ownTime 课用自身起止, 常规课用节次起止
 * (effectiveCourseTime 同一契约)。无法解析 → null, 调用方回落节点区间。
 */
export function realIntervalOf(c: CourseEntity, timeJson: string): ConflictInterval | null {
  const eff: [string, string] | null = effectiveCourseTime(
    c.isIrregularTime || c.ownTime,
    c.startTime, c.endTime,
    c.startNode, c.step, timeJson);
  if (eff === null) {
    return null;
  }
  const s: number = parseClockMinutes(eff[0]);
  const e: number = parseClockMinutes(eff[1]);
  if (s < 0 || e < 0 || e <= s) {
    return null;
  }
  return new ConflictInterval(s, e);
}

/** 主课三分量比较 (step 降 > startNode 升 > id 升), 返回负数表示 a 在前 */
function primaryCompare(a: CourseEntity, b: CourseEntity): number {
  if (a.step !== b.step) {
    return b.step - a.step;
  }
  if (a.startNode !== b.startNode) {
    return a.startNode - b.startNode;
  }
  return a.id - b.id;
}

/**
 * 主课判定序: step 降 > startNode 升 > id 升。
 * 输出顺序 = 簇内消费的第一真值 (聚簇输出 / 簇锚课 / 键公式均以它为准)。
 */
export function primaryOrder(courses: CourseEntity[]): CourseEntity[] {
  return courses.slice().sort((a: CourseEntity, b: CourseEntity): number => primaryCompare(a, b));
}

/**
 * 图层代表 — 对齐 Android g.maxWith(primaryComparator) 的实际语义:
 * 比较器下最大者 = step 最小; 同 step 取 startNode 最大; 再同取 id 最大。
 * (Android KDoc 的「主序最前」文字与 maxWith 代码语义相反, 此处以代码为准。)
 */
function layerRep(layer: CourseEntity[]): CourseEntity {
  let rep: CourseEntity = layer[0];
  for (const c of layer) {
    if (c.step < rep.step) {
      rep = c;
    } else if (c.step === rep.step && c.startNode > rep.startNode) {
      rep = c;
    } else if (c.step === rep.step && c.startNode === rep.startNode && c.id > rep.id) {
      rep = c;
    }
  }
  return rep;
}

/**
 * 图层划分 (v7.8 定版) — 反复从剩余课中提取最大互不重叠集合:
 * 每轮按 startNode 升序排列剩余课, 区间图最大独立集经典算法 (按右端点贪心)
 * 挑出能并排的最多门课作为一个图层, 剩余课继续处理。
 */
export function chainGroups(courses: CourseEntity[]): CourseEntity[][] {
  if (courses.length === 0) {
    return [];
  }
  const remaining: CourseEntity[] = courses.slice();
  const layers: CourseEntity[][] = [];
  while (remaining.length > 0) {
    const sorted: CourseEntity[] = remaining.slice().sort(
      (a: CourseEntity, b: CourseEntity): number => {
        if (a.startNode !== b.startNode) {
          return a.startNode - b.startNode;
        }
        if (a.step !== b.step) {
          return a.step - b.step;
        }
        return a.id - b.id;
      });
    const layer: CourseEntity[] = [];
    let currentEnd: number = -1;
    for (const c of sorted) {
      const inclEnd: number = c.startNode + c.step - 1;
      if (c.startNode > currentEnd) {
        layer.push(c);
        currentEnd = inclEnd;
      }
    }
    layer.sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
    layers.push(layer);
    const layerIds: Set<number> = new Set<number>();
    for (const c of layer) {
      layerIds.add(c.id);
    }
    const kept: CourseEntity[] = [];
    for (const c of remaining) {
      if (!layerIds.has(c.id)) {
        kept.push(c);
      }
    }
    remaining.length = 0;
    for (const c of kept) {
      remaining.push(c);
    }
  }
  return layers;
}

/**
 * 线性扫已按 startNode 排序的区间, 相邻相交则合并为一簇 (传递闭包)。
 * 每个子列表是一个原始簇 (可能 size==1, 由调用方过滤)。
 */
function mergeOverlapping(sorted: CourseEntity[]): CourseEntity[][] {
  if (sorted.length === 0) {
    return [];
  }
  const clusters: CourseEntity[][] = [[sorted[0]]];
  let currentEnd: number = sorted[0].startNode + sorted[0].step - 1;
  for (let i = 1; i < sorted.length; i++) {
    const c: CourseEntity = sorted[i];
    const end: number = c.startNode + c.step - 1;
    if (c.startNode <= currentEnd) {
      clusters[clusters.length - 1].push(c);
      if (end > currentEnd) {
        currentEnd = end;
      }
    } else {
      clusters.push([c]);
      currentEnd = end;
    }
  }
  return clusters;
}


/**
 * 真实时间区间 (分钟级) 聚簇 — 线性扫按 startNode 排序的课, 相邻课真实时间
 * 区间相交则合并为一簇 (传递闭包)。混合域 (一方时间不可解析) 严禁拿节点数与
 * 分钟数直接比较 — 判不相交, 宁可漏报不可误报 (Android 2026-09-09 定规)。
 */
function mergeOverlappingByTime(sorted: CourseEntity[], timeJson: string): CourseEntity[][] {
  if (sorted.length === 0) {
    return [];
  }
  const intervals: (ConflictInterval | null)[] = [];
  for (const c of sorted) {
    intervals.push(realIntervalOf(c, timeJson));
  }
  const clusters: CourseEntity[][] = [[sorted[0]]];
  const firstIv: ConflictInterval | null = intervals[0];
  let currentEnd: number = firstIv !== null ? firstIv.hi : (sorted[0].startNode + sorted[0].step - 1);
  let currentEndIsTime: boolean = firstIv !== null;
  for (let i = 1; i < sorted.length; i++) {
    const c: CourseEntity = sorted[i];
    const iv: ConflictInterval | null = intervals[i];
    let start: number;
    let end: number;
    let isTime: boolean;
    if (iv !== null) {
      start = iv.lo;
      end = iv.hi;
      isTime = true;
    } else {
      start = c.startNode;
      end = c.startNode + c.step - 1;
      isTime = false;
    }
    const overlaps: boolean =
      currentEndIsTime && iv !== null ? start < currentEnd :
      (!currentEndIsTime && iv === null) ? start <= currentEnd :
      false;
    if (overlaps) {
      clusters[clusters.length - 1].push(c);
      if (end > currentEnd) {
        currentEnd = end;
        currentEndIsTime = isTime;
      }
    } else {
      clusters.push([c]);
      currentEnd = end;
      currentEndIsTime = isTime;
    }
  }
  return clusters;
}

/**
 * 找出全部冲突簇。输出簇间按 day 升序, 簇内课程已按主课判定序排好。
 * timeJson 传空串 = 旧节点域行为; 传非空 = 真实时间区间 (分钟级) 聚簇。
 */
/** 周视图行分组结果 — 一行 = 一个渲染行 (Android WeekLaneRow 同义) */
export class WeekLaneRow {
  courses: CourseEntity[] = [];
  laneOf: Map<number, number> = new Map<number, number>();
  laneCount: number = 1;
  constructor(courses: CourseEntity[], laneOf: Map<number, number>, laneCount: number) {
    this.courses = courses;
    this.laneOf = laneOf;
    this.laneCount = laneCount;
  }
}

/**
 * 周视图渲染行分组 (Android ConflictLayoutEngine.weekLaneRows 1:1, 纯函数):
 *   mergeOverlapping 区域是划分 (每课恰属一区域), 冲突区域整区域一行
 *   (横向 laneCount 栏, 同栏多门课纵向堆叠), 无冲突课一行一门全宽。
 *   timeJson 非空时先 normalizeNode, 区域划分按分钟域 (混合域不成簇)。
 *   行序 = 各行行首课 startNode 升序。
 */
export function weekLaneRows(courses: CourseEntity[], timeJson: string): WeekLaneRow[] {
  if (courses.length === 0) {
    return [];
  }
  const prepared: CourseEntity[] = timeJson.length > 0
    ? courses.map((c: CourseEntity): CourseEntity => c.normalizeNode(timeJson))
    : courses;
  const byDay: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
  for (const c of prepared) {
    const list: CourseEntity[] | undefined = byDay.get(c.day);
    if (list === undefined) {
      byDay.set(c.day, [c]);
    } else {
      list.push(c);
    }
  }
  const rows: WeekLaneRow[] = [];
  for (const day of Array.from(byDay.keys()).sort((a: number, b: number): number => a - b)) {
    const dayCourses: CourseEntity[] = byDay.get(day) as CourseEntity[];
    const sorted: CourseEntity[] = dayCourses.slice().sort(
      (a: CourseEntity, b: CourseEntity): number => {
        if (a.startNode !== b.startNode) {
          return a.startNode - b.startNode;
        }
        if (a.step !== b.step) {
          return a.step - b.step;
        }
        return a.id - b.id;
      });
    const regions: CourseEntity[][] = timeJson.length > 0
      ? mergeOverlappingByTime(sorted, timeJson)
      : mergeOverlapping(sorted);
    for (const region of regions) {
      if (region.length < 2) {
        rows.push(new WeekLaneRow([region[0]], new Map<number, number>(), 1));
        continue;
      }
      const lanes: CourseEntity[][] = chainGroups(region);
      const laneOf: Map<number, number> = new Map<number, number>();
      for (let li = 0; li < lanes.length; li++) {
        for (const c of lanes[li]) {
          laneOf.set(c.id, li);
        }
      }
      const rowCourses: CourseEntity[] = region.slice().sort(
        (a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
      rows.push(new WeekLaneRow(rowCourses, laneOf, lanes.length));
    }
  }
  rows.sort((a: WeekLaneRow, b: WeekLaneRow): number => a.courses[0].startNode - b.courses[0].startNode);
  return rows;
}

export function findClusters(courses: CourseEntity[], timeJson: string): ConflictCluster[] {
  const byDay: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
  for (const c of courses) {
    const list: CourseEntity[] | undefined = byDay.get(c.day);
    if (list === undefined) {
      byDay.set(c.day, [c]);
    } else {
      list.push(c);
    }
  }
  const days: number[] = Array.from(byDay.keys()).sort((a: number, b: number): number => a - b);
  const out: ConflictCluster[] = [];
  for (const day of days) {
    const dayCourses: CourseEntity[] = byDay.get(day) as CourseEntity[];
    const sorted: CourseEntity[] = dayCourses.slice().sort(
      (a: CourseEntity, b: CourseEntity): number => {
        if (a.startNode !== b.startNode) {
          return a.startNode - b.startNode;
        }
        if (a.step !== b.step) {
          return a.step - b.step;
        }
        return a.id - b.id;
      });
    const useTime: boolean = timeJson.length > 0;
    const groups: CourseEntity[][] = useTime
      ? mergeOverlappingByTime(sorted, timeJson)
      : mergeOverlapping(sorted);
    for (const g of groups) {
      if (g.length >= 2) {
        out.push(new ConflictCluster(day, primaryOrder(g)));
      }
    }
  }
  return out;
}

/**
 * 并排栏位分配 — 含非常规时间 (ownTime) 课的冲突簇改为并排分栏同时可见。
 * 按起始升序贪心: 每课放进第一个右端不越过它起点的既有栏, 否则新开一栏。
 * 返回 courseId → 栏号 (0 起), 栏数 = 最大值 + 1。
 */

// ═══════════════════════════════════════════════════════════════════
// v7.10.8 WeekGrid 网格小组件冲突分栏 — 与 App 周视图同一引擎, 一份真相源
// (对齐 Android ConflictLayoutEngine.gridDayLanes; WeekGrid 宽档 2*4 用)
// ═══════════════════════════════════════════════════════════════════

/** 网格小组件单日冲突分栏结果 — 每课一段: 横向起点比例与宽度比例 (0..1) */
export class GridLaneRect {
  course: CourseEntity;
  laneStartFraction: number;
  laneWidthFraction: number;
  constructor(course: CourseEntity, laneStartFraction: number, laneWidthFraction: number) {
    this.course = course;
    this.laneStartFraction = laneStartFraction;
    this.laneWidthFraction = laneWidthFraction;
  }
}

/**
 * 网格小组件单日分栏 (纯函数) — WeekGrid 宽档渲染器对每天的课调一次。
 * 输入无须预排序; 输出按 startNode 升序。laneGap 由渲染器自行扣除
 * (本函数只给比例, 像素几何归渲染器)。
 *
 * timeJson 非空: ownTime 课先 normalizeNode, 区域划分按分钟域
 * (mergeOverlappingByTime, 混合域不成簇), 与 App 周视图同一真值。
 */
export function gridDayLanes(courses: CourseEntity[], timeJson: string): GridLaneRect[] {
  if (courses.length === 0) {
    return [];
  }
  const out: GridLaneRect[] = [];
  const prepared: CourseEntity[] = timeJson.length > 0
    ? courses.map((c: CourseEntity): CourseEntity => c.normalizeNode(timeJson))
    : courses;
  const sorted: CourseEntity[] = prepared.slice().sort(
    (a: CourseEntity, b: CourseEntity): number => {
      if (a.startNode !== b.startNode) {
        return a.startNode - b.startNode;
      }
      if (a.step !== b.step) {
        return a.step - b.step;
      }
      return a.id - b.id;
    });
  const useTime: boolean = timeJson.length > 0;
  const regions: CourseEntity[][] = useTime
    ? mergeOverlappingByTime(sorted, timeJson)
    : mergeOverlapping(sorted);
  for (const region of regions) {
    if (region.length < 2) {
      for (const c of region) {
        out.push(new GridLaneRect(c, 0, 1));
      }
      continue;
    }
    const lanes: CourseEntity[][] = chainGroups(region);
    const w: number = 1 / lanes.length;
    for (let laneIdx = 0; laneIdx < lanes.length; laneIdx++) {
      const lane: CourseEntity[] = lanes[laneIdx];
      for (const c of lane) {
        out.push(new GridLaneRect(c, laneIdx * w, w));
      }
    }
  }
  return out.sort((a: GridLaneRect, b: GridLaneRect): number => a.course.startNode - b.course.startNode);
}
export function assignLanes(intervals: LaneInput[]): Map<number, number> {
  const sorted: LaneInput[] = intervals.slice().sort(
    (a: LaneInput, b: LaneInput): number => {
      if (a.startRow !== b.startRow) {
        return a.startRow - b.startRow;
      }
      return b.spanRows - a.spanRows;
    });
  const laneEnds: number[] = [];
  const out: Map<number, number> = new Map<number, number>();
  for (const item of sorted) {
    let lane: number = -1;
    for (let i = 0; i < laneEnds.length; i++) {
      if (laneEnds[i] <= item.startRow + 0.001) {
        lane = i;
        break;
      }
    }
    if (lane >= 0) {
      laneEnds[lane] = item.startRow + item.spanRows;
      out.set(item.courseId, lane);
    } else {
      laneEnds.push(item.startRow + item.spanRows);
      out.set(item.courseId, laneEnds.length - 1);
    }
  }
  return out;
}

/** hidden 课的 variant 映射 — 三种 style 全部直配; fold 永远 FOLD。 */
function variantFor(style: string, chainMode: boolean): number {
  if (style === 'rail') {
    return CONFLICT_VARIANT_RAIL;
  }
  if (chainMode) {
    return style === 'fold' ? CONFLICT_VARIANT_FOLD : CONFLICT_VARIANT_STACK;
  }
  if (style === 'fold') {
    return CONFLICT_VARIANT_FOLD;
  }
  return CONFLICT_VARIANT_STACK;
}

/**
 * 布局一簇: 返回全簇课, 输出顺序 = zRank 升序 (主课判定序; topOverrideId 命中时
 * 该课所在图层整体提到 zRank 0, 其余保持图层间相对顺序, 层内按 startNode 升序拼接)。
 *
 * style ∈ "stack"/"fold"/"rail"。maxNode 传 -1 = 不裁剪; ≥1 时 hidden 与渲染同一
 * 裁剪空间 [1, maxNode]。layerOrderOverride (完整层序, 轮换通道) 优先于 topOverrideId。
 */
export function layoutCluster(
  cluster: ConflictCluster,
  style: string,
  topOverrideId: number | null,
  maxNode: number,
  layerOrderOverride: number[] | null
): LaidOutCourse[] {
  const ordered: CourseEntity[] = primaryOrder(cluster.courses);
  const layers: CourseEntity[][] = chainGroups(cluster.courses);
  const layerOfId: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
  for (const g of layers) {
    for (const c of g) {
      layerOfId.set(c.id, g);
    }
  }
  let hasChainLayer: boolean = false;
  for (const g of layers) {
    if (g.length >= 2) {
      hasChainLayer = true;
      break;
    }
  }

  // 层间默认序: 按层代表 (maxWith 语义) 的 (-step, startNode, id) 升序
  const defaultLayerOrder: CourseEntity[][] = layers.slice().sort(
    (g1: CourseEntity[], g2: CourseEntity[]): number => {
      const t1: CourseEntity = layerRep(g1);
      const t2: CourseEntity = layerRep(g2);
      if (t1.step !== t2.step) {
        return t2.step - t1.step; // -step 升序 = step 降序
      }
      if (t1.startNode !== t2.startNode) {
        return t1.startNode - t2.startNode;
      }
      return t1.id - t2.id;
    });

  const useMaxNode: boolean = maxNode >= 1;
  const orderedLayers: CourseEntity[][] = [];
  if (layerOrderOverride !== null) {
    const byRep: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
    for (const g of defaultLayerOrder) {
      byRep.set(layerRep(g).id, g);
    }
    const seen: Set<number> = new Set<number>();
    for (const repId of layerOrderOverride) {
      const g: CourseEntity[] | undefined = byRep.get(repId);
      if (g === undefined) {
        continue;
      }
      const repIdOfG: number = layerRep(g).id;
      if (seen.has(repIdOfG)) {
        continue; // 去重防御: override 序重复 id 会让同一层被收集两次双绘
      }
      seen.add(repIdOfG);
      orderedLayers.push(g);
    }
    for (const g of defaultLayerOrder) {
      if (orderedLayers.indexOf(g) < 0) {
        orderedLayers.push(g);
      }
    }
  } else if (topOverrideId !== null && layerOfId.has(topOverrideId)) {
    const front: CourseEntity[] = layerOfId.get(topOverrideId) as CourseEntity[];
    orderedLayers.push(front);
    for (const g of defaultLayerOrder) {
      if (g !== front) {
        orderedLayers.push(g);
      }
    }
  } else {
    for (const g of defaultLayerOrder) {
      orderedLayers.push(g);
    }
  }

  const zOrdered: CourseEntity[] = [];
  for (const g of orderedLayers) {
    const inLayer: CourseEntity[] = g.slice().sort(
      (a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
    for (const c of inLayer) {
      zOrdered.push(c);
    }
  }

  // 节点区间 (裁剪空间内): 返回 [lo, hiIncl]; hiIncl < lo 表示空区间
  const nodesLo = (course: CourseEntity): number => {
    return Math.max(course.startNode, 1);
  };
  const nodesHi = (course: CourseEntity): number => {
    const raw: number = course.startNode + course.step - 1;
    return useMaxNode ? Math.min(raw, maxNode) : raw;
  };

  const frontLayer: CourseEntity[] | null = orderedLayers.length > 0 ? orderedLayers[0] : null;
  const out: LaidOutCourse[] = [];
  const layerCount: number = layers.length;
  for (let rank = 0; rank < zOrdered.length; rank++) {
    const course: CourseEntity = zOrdered[rank];
    const ownLo: number = nodesLo(course);
    const ownHi: number = nodesHi(course);
    const ownEmpty: boolean = ownLo > ownHi;
    const ownLayer: CourseEntity[] | undefined = layerOfId.get(course.id);
    const isFrontLayer: boolean = ownLayer !== undefined && ownLayer === frontLayer;
    // v7.10.16n: fold 样式下一切非置顶图层的课一律 hidden (虚线/折角语言)
    const foldSinkToDash: boolean = style === 'fold' && ownLayer !== undefined && !isFrontLayer;
    let hidden: boolean;
    if (foldSinkToDash) {
      hidden = true;
    } else if (hasChainLayer) {
      hidden = ownEmpty; // 裁剪出界 (整课不可见) 仍标 hidden
    } else if (ownEmpty) {
      hidden = true;
    } else if (rank === 0) {
      hidden = false; // 顶层课永不为 hidden
    } else {
      // 本课区间减去所有更高层课的覆盖并集 → 露出集; 全被覆盖 → 零露出
      let allCovered: boolean = true;
      for (let n = ownLo; n <= ownHi; n++) {
        let covered: boolean = false;
        for (let k = 0; k < rank; k++) {
          const earlier: CourseEntity = zOrdered[k];
          if (n >= nodesLo(earlier) && n <= nodesHi(earlier)) {
            covered = true;
            break;
          }
        }
        if (!covered) {
          allCovered = false;
          break;
        }
      }
      hidden = allCovered;
    }
    const chainFront: boolean = hasChainLayer && ownLayer !== undefined
      && ownLayer.length >= 2 && isFrontLayer;
    const variant: number = !hidden
      ? CONFLICT_VARIANT_NONE
      : variantFor(style, hasChainLayer && ownLayer !== undefined && ownLayer.length >= 2);
    out.push(new LaidOutCourse(course, rank, hidden, variant, chainFront));
  }
  return out;
}

/**
 * UI 渲染层便捷入口 — findClusters (节点域, size≥2 簇) 后逐簇 layoutCluster 展平。
 * 对齐 Android ConflictCard.kt 的 layoutFor。
 */
export function layoutFor(courses: CourseEntity[], style: string, topOverrideId: number | null): LaidOutCourse[] {
  const clusters: ConflictCluster[] = findClusters(courses, '');
  const out: LaidOutCourse[] = [];
  for (const cluster of clusters) {
    const laid: LaidOutCourse[] = layoutCluster(cluster, style, topOverrideId, -1, null);
    for (const item of laid) {
      out.push(item);
    }
  }
  return out;
}

/**
 * 簇内原点相对锚点 Box 的垂直偏移 (纯函数, issue#146)。
 * 偏移 = (minStartRow − baseRowFrac) × rowH — 必须是负值 (向上) 或 0;
 * spanDpFn 真值存在时 = spanDpFn(baseRowFrac, minStartRow), 同语义。
 */
export function clusterYOffset(rowH: number, baseRowFrac: number, minStartRow: number, spanDpFn: SpanDpFn | null): number {
  if (spanDpFn !== null) {
    return spanDpFn(baseRowFrac, minStartRow);
  }
  return rowH * (minStartRow - baseRowFrac);
}

/**
 * 簇内单卡放置矩形 — 比例行坐标版 (用户反馈 2026-09-09)。
 * startRowFrac/ownRowsFrac 为行坐标小数 (1.0 = 一整行), 常规课传整数值 = 历史行为。
 * topInset = 顶卡收窄量 (STACK/RAIL 独立配置 4..20, 由调用方按 form 传入)。
 *
 * 锚点规则: 一切锚定都是相对该课自身区间的方位:
 *   STACK 顶卡 = 自身尺寸缩 topInset, 锚自身区间左上;
 *   STACK 非顶卡 = 同样缩 topInset, 锚自身区间右下;
 *   RAIL 顶卡 = 右缘收窄 topInset 的窄卡; 非顶卡全宽;
 *   FOLD/NONE = 全尺寸, 自身节位。
 */
export function conflictCardRectFrac(
  startRowFrac: number,
  ownRowsFrac: number,
  isTop: boolean,
  form: number,
  colW: number,
  rowH: number,
  gapH: number,
  minStartRow: number,
  topInset: number,
  spanDpFn: SpanDpFn | null,
  contentSpanDpFn: SpanDpFn | null
): ConflictRect {
  const heightSpan: SpanDpFn | null = contentSpanDpFn !== null ? contentSpanDpFn : spanDpFn;
  const rawSpan: number = heightSpan !== null
    ? heightSpan(startRowFrac, startRowFrac + ownRowsFrac)
    : rowH * ownRowsFrac;
  const ownSpanDp: number = Math.max(rawSpan, rowH * 0.3);
  const ownH: number = ownSpanDp - gapH;
  const y: number = spanDpFn !== null
    ? spanDpFn(minStartRow, startRowFrac)
    : rowH * (startRowFrac - minStartRow);
  if (isTop && form === CONFLICT_VARIANT_STACK) {
    return new ConflictRect(0, y, colW - topInset, ownH - topInset);
  }
  if (isTop && form === CONFLICT_VARIANT_RAIL) {
    return new ConflictRect(0, y, colW - topInset, ownH);
  }
  if (!isTop && form === CONFLICT_VARIANT_STACK) {
    // 锚自身区间右下: 右缘贴格位右边, 下缘贴自己区间的底
    const h: number = ownH - topInset;
    return new ConflictRect(topInset, y + ownH - h, colW - topInset, h);
  }
  return new ConflictRect(0, y, colW, ownH);
}

/**
 * hidden 课命中区矩形 — 视觉区 + MARK_HIT_PAD 内延, 锚自身区间。
 * RAIL 命中区复用 STACK 风格 (v7.8.4: 自身区间右下见方)。FOLD/NONE → 零矩形。
 */
export function conflictMarkRectFrac(
  startRowFrac: number,
  ownRowsFrac: number,
  form: number,
  colW: number,
  rowH: number,
  gapH: number,
  minStartRow: number,
  spanDpFn: SpanDpFn | null,
  contentSpanDpFn: SpanDpFn | null
): ConflictRect {
  const heightSpan: SpanDpFn | null = contentSpanDpFn !== null ? contentSpanDpFn : spanDpFn;
  const rawSpan: number = heightSpan !== null
    ? heightSpan(startRowFrac, startRowFrac + ownRowsFrac)
    : rowH * ownRowsFrac;
  const ownH: number = Math.max(rawSpan, rowH * 0.3) - gapH;
  const y: number = spanDpFn !== null
    ? spanDpFn(minStartRow, startRowFrac)
    : rowH * (startRowFrac - minStartRow);
  if (form === CONFLICT_VARIANT_STACK || form === CONFLICT_VARIANT_RAIL) {
    const side: number = Math.min(Math.min(MARK_SQUARE_DP + MARK_HIT_PAD_DP, colW), ownH);
    return new ConflictRect(colW - side, y + ownH - side, side, side);
  }
  return new ConflictRect(0, 0, 0, 0);
}

/**
 * 标记命中区尺寸 (宽, 高) — 视觉区 + 总内延, 绝不铺满整卡。
 * NONE 无标记 → (0, 0) 不可点。
 */
export function markHitArea(variant: number, cardWidth: number, cardHeight: number): ConflictHitArea {
  if (variant === CONFLICT_VARIANT_NONE) {
    return new ConflictHitArea(0, 0);
  }
  const side: number = Math.min(Math.min(MARK_SQUARE_DP + MARK_HIT_PAD_DP, cardWidth), cardHeight);
  return new ConflictHitArea(side, side);
}

/**
 * FOLD 折角切换命中区尺寸 — 折痕直角边 foldSize 跟用户设置走,
 * flap 与缺角空白合占 foldSize 见方 + MARK_HIT_PAD 指腹容差。非 FOLD → (0, 0)。
 */
export function foldSwitchHitArea(variant: number, cardWidth: number, cardHeight: number, foldSize: number): ConflictHitArea {
  if (variant !== CONFLICT_VARIANT_FOLD) {
    return new ConflictHitArea(0, 0);
  }
  const side: number = Math.min(Math.min(foldSize + MARK_HIT_PAD_DP, cardWidth), cardHeight);
  return new ConflictHitArea(side, side);
}

/**
 * 簇级形态 (v5) — hidden 课 variant 优先; rail 恒 RAIL;
 * fold 样式回落看 foldEligible (首个非顶课与紧邻上层同起点闸门, 由引擎 chainGroups
 * 第一图层尺寸判定); 其余回落 STACK。
 */
export function clusterForm(style: string, firstHiddenVariant: number, foldEligible: boolean): number {
  if (firstHiddenVariant !== CONFLICT_VARIANT_NONE) {
    return firstHiddenVariant;
  }
  if (style === 'rail') {
    return CONFLICT_VARIANT_RAIL;
  }
  if (style === 'fold' && foldEligible) {
    return CONFLICT_VARIANT_FOLD;
  }
  return CONFLICT_VARIANT_STACK;
}

/** N 徽标可见性 = 图层 N≥3 且存在被盖层 (第二参数 = 层数-2, 按层计) */
export function conflictShowBadge(layerCount: number, hiddenCount: number): boolean {
  return layerCount >= 3 && hiddenCount > 0;
}

/**
 * 簇内绘制序 — 评审 Critical 的核心修复:
 * 非顶层课卡 (zRank 降序, 先画被盖住的) → 顶卡 (zRank 0 最后画)
 * → 全部 hidden 课的 Mark 命中区 (按 zRank 升序, 叠在一切卡之上)。
 * 顶层判定兜底: 簇主课可能出界被调用方过滤, 过滤后无 zRank 0 时取列表首位当顶层。
 */
export function overlayMarkOrder(laid: LaidOutCourse[]): ConflictDrawItem[] {
  if (laid.length === 0) {
    return [];
  }
  let top: LaidOutCourse = laid[0];
  for (const item of laid) {
    if (item.zRank === 0) {
      top = item;
      break;
    }
  }
  const others: LaidOutCourse[] = [];
  for (const item of laid) {
    if (item !== top) {
      others.push(item);
    }
  }
  others.sort((a: LaidOutCourse, b: LaidOutCourse): number => b.zRank - a.zRank);
  const marks: ConflictDrawMark[] = [];
  const hiddenSorted: LaidOutCourse[] = [];
  for (const item of laid) {
    if (item.hidden) {
      hiddenSorted.push(item);
    }
  }
  hiddenSorted.sort((a: LaidOutCourse, b: LaidOutCourse): number => a.zRank - b.zRank);
  for (const item of hiddenSorted) {
    marks.push(new ConflictDrawMark(item.course.id, item.variant));
  }
  const out: ConflictDrawItem[] = [];
  for (const item of others) {
    out.push(new ConflictDrawCard(item));
  }
  out.push(new ConflictDrawCard(top));
  for (const m of marks) {
    out.push(m);
  }
  return out;
}

// ─── v7.10.16r N≥3 轮换置顶 (issue#10) ────────────────────

/**
 * 簇键公式唯一真值 (v7.10.16p) — "day:startNode:step" (锚课三元组)。
 * 键不含 week/tableId — 与置顶偏好 (conflict_default_top) 同一键域。
 */
export function conflictClusterKeyOfCourse(anchor: CourseEntity): string {
  return `${anchor.day}:${anchor.startNode}:${anchor.step}`;
}

/** 簇键 — 取簇内主课判定序首位课的三元组 */
export function conflictClusterKeyOfCluster(cluster: ConflictCluster): string {
  return conflictClusterKeyOfCourse(cluster.courses[0]);
}

/** 排序后的默认图层本体 (每层 = 成员课列表), 层间按层代表 (-step, startNode, id) 升序 */
function orderedDefaultLayers(courses: CourseEntity[]): CourseEntity[][] {
  const groups: CourseEntity[][] = chainGroups(courses);
  return groups.slice().sort((g1: CourseEntity[], g2: CourseEntity[]): number => {
    const t1: CourseEntity = layerRep(g1);
    const t2: CourseEntity = layerRep(g2);
    if (t1.step !== t2.step) {
      return t2.step - t1.step;
    }
    if (t1.startNode !== t2.startNode) {
      return t1.startNode - t2.startNode;
    }
    return t1.id - t2.id;
  });
}

/** 簇的「默认图层序」— 每图层的代表 id 列表 */
export function defaultLayerIdOrder(courses: CourseEntity[]): number[] {
  const out: number[] = [];
  for (const g of orderedDefaultLayers(courses)) {
    out.push(layerRep(g).id);
  }
  return out;
}

/**
 * 置顶感知轮换基准序 — 用户置顶层 (topRepId) 永远排基准首位, 其余层保持默认相对序。
 * topRepId 为 null / 不在簇内 → 退回默认序。
 */
export function overrideAwareLayerOrder(courses: CourseEntity[], topRepId: number | null): number[] {
  const defaultOrder: number[] = defaultLayerIdOrder(courses);
  if (topRepId === null || topRepId < 0) {
    return defaultOrder;
  }
  if (defaultOrder.indexOf(topRepId) < 0) {
    return defaultOrder;
  }
  const out: number[] = [topRepId];
  for (const id of defaultOrder) {
    if (id !== topRepId) {
      out.push(id);
    }
  }
  return out;
}

/** 气泡徽标文案 — 「+N」= 层数 - 2 (默认两层已显示), 按层计; 层数 <2 → 0 (不显示) */
export function hiddenLayerCount(layerCount: number): number {
  return Math.max(layerCount - 2, 0);
}

/** 至少有一周的重叠层数超过默认显示层数的星期, 升序。导入前用来提示, 课程可以还没有 id。 */
export function daysWithHiddenLayers(courses: CourseEntity[], timeJson: string): number[] {
  const byDay: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
  for (let i = 0; i < courses.length; i++) {
    // 分层按 id 区分课程, 未落库的课 id 全是 0, 用副本编号
    const copy: CourseEntity = withId(courses[i], i + 1);
    const list: CourseEntity[] | undefined = byDay.get(copy.day);
    if (list === undefined) {
      byDay.set(copy.day, [copy]);
    } else {
      list.push(copy);
    }
  }
  const out: number[] = [];
  for (const day of Array.from(byDay.keys()).sort((a: number, b: number): number => a - b)) {
    if (hasHiddenLayerWeek(byDay.get(day) as CourseEntity[], timeJson)) {
      out.push(day);
    }
  }
  return out;
}

/** 同时上课的一组课, 必在其中某门课的首周、次周(单双周)或列出的周次里同时出现 */
function hasHiddenLayerWeek(dayCourses: CourseEntity[], timeJson: string): boolean {
  const weeks: Set<number> = new Set<number>();
  for (const c of dayCourses) {
    const explicit: Set<number> | null = c.explicitWeeks();
    if (explicit !== null) {
      for (const w of Array.from(explicit.values())) {
        weeks.add(w);
      }
    }
    weeks.add(c.startWeek);
    weeks.add(c.startWeek + 1);
  }
  return Array.from(weeks.values()).some((week: number): boolean => {
    const active: CourseEntity[] = dayCourses.filter((c: CourseEntity): boolean => c.inWeek(week));
    return findClusters(active, timeJson).some((cluster: ConflictCluster): boolean =>
      hiddenLayerCount(chainGroups(cluster.courses).length) > 0);
  });
}

function withId(c: CourseEntity, id: number): CourseEntity {
  return new CourseEntity({
    id: id, groupId: c.groupId, tableId: c.tableId, courseName: c.courseName, day: c.day,
    startNode: c.startNode, step: c.step, startWeek: c.startWeek, endWeek: c.endWeek,
    type: c.type, selectedWeeks: c.selectedWeeks, ownTime: c.ownTime,
    isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
    startTime: c.startTime, endTime: c.endTime, fixedDate: c.fixedDate
  });
}

/**
 * 成员课 id → 其所在图层的代表 id (maxWith 语义)。
 * 气泡弹窗点选任意成员时反查该层在轮换序中的位置。
 */
export function memberToLayerRep(courses: CourseEntity[]): Map<number, number> {
  const out: Map<number, number> = new Map<number, number>();
  for (const layer of orderedDefaultLayers(courses)) {
    const rep: number = layerRep(layer).id;
    for (const c of layer) {
      out.set(c.id, rep);
    }
  }
  return out;
}

/**
 * 会话轮换步数 → 完整轮换层序 (循环左移 steps 位)。steps 取模, 负数同余处理。
 * 步数 ≡ 0 mod N (含整周期) → 返回基准序本身。
 */
export function applyLayerRotation(baselineOrder: number[], steps: number): number[] {
  const n: number = baselineOrder.length;
  if (n < 2 || steps % n === 0) {
    return baselineOrder;
  }
  const k: number = ((steps % n) + n) % n;
  const out: number[] = [];
  for (let i = k; i < n; i++) {
    out.push(baselineOrder[i]);
  }
  for (let i = 0; i < k; i++) {
    out.push(baselineOrder[i]);
  }
  return out;
}

/**
 * 清理指向已失效课程的置顶偏好 (v7.10.16p) — 删课后 Room/重放课程集变化后调用:
 *   1. repId 不在现存课里 → 删 (课被删)
 *   2. 键推算不出现存簇键集合 → 删 (锚课被删/簇解体重排/课已不成簇)
 *   3. 其余保留。
 * timeJson 传非空 = 与网格聚簇同一时间域 (旧节点域键会被静默误删, 用户报障 2026-09-10)。
 */
export function pruneConflictDefaultTop(
  stored: Map<string, number>,
  currentCourses: CourseEntity[],
  timeJson: string
): Map<string, number> {
  const out: Map<string, number> = new Map<string, number>();
  if (stored.size === 0 || currentCourses.length === 0) {
    return out;
  }
  const liveIds: Set<number> = new Set<number>();
  for (const c of currentCourses) {
    liveIds.add(c.id);
  }
  const liveKeys: Set<string> = new Set<string>();
  for (const cluster of findClusters(currentCourses, timeJson)) {
    liveKeys.add(conflictClusterKeyOfCluster(cluster));
  }
  for (const entry of Array.from(stored.entries())) {
    const key: string = entry[0];
    const repId: number = entry[1];
    if (liveKeys.has(key) && liveIds.has(repId)) {
      out.set(key, repId);
    }
  }
  return out;
}

// ─── ownTime 小数行坐标 (对齐 Android TimeTableUtils.timeToFractionalRows) ──

/**
 * ownTime 课的小数行坐标映射。
 * 返回 (startFrac, endFrac); 时间不可解析 / 结束≤开始 / 映射退化返回 null,
 * 调用方应退回整格吸附 (normalizeNode / timeToNode)。
 *
 * 规则: 时间落在某槽位 [start, end] 内 → 行下标 + 槽内比例;
 * 落在两槽位空隙 → 归属下一行顶端; 早于首槽位 → 0.0; 晚于末槽位 → 槽位总数。
 */
export function timeToFractionalRows(startTime: string, endTime: string, slots: TimeSlot[]): FracRows | null {
  if (slots.length === 0) {
    return null;
  }
  const st: number = parseClockMinutes(startTime);
  const et: number = parseClockMinutes(endTime);
  if (st < 0 || et < 0 || et <= st) {
    return null;
  }
  const slotStarts: number[] = [];
  const slotEnds: number[] = [];
  for (const s of slots) {
    slotStarts.push(parseClockMinutes(s.start));
    slotEnds.push(parseClockMinutes(s.end));
  }
  const pos = (t: number): number => {
    if (t <= slotStarts[0]) {
      return 0;
    }
    if (t >= slotEnds[slotEnds.length - 1]) {
      return slots.length;
    }
    for (let i = 0; i < slots.length; i++) {
      if (t >= slotStarts[i] && t <= slotEnds[i]) {
        const dur: number = Math.max(slotEnds[i] - slotStarts[i], 1);
        return i + (t - slotStarts[i]) / dur;
      }
    }
    // 空隙: 全部归属下一行顶端
    for (let i = 0; i < slots.length; i++) {
      if (slotStarts[i] > t) {
        return i;
      }
    }
    return slots.length;
  };
  const startFrac: number = pos(st);
  const endFrac: number = pos(et);
  if (endFrac <= startFrac) {
    return null;
  }
  return new FracRows(startFrac, endFrac);
}

/** 便捷重载: 直接传 timeJson 字符串 */
export function timeToFractionalRowsJson(startTime: string, endTime: string, timeJson: string): FracRows | null {
  return timeToFractionalRows(startTime, endTime, timeSlotsFor(timeJson));
}

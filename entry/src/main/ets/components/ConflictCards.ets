/**
 * ConflictCards — 冲突课程卡片渲染 (供课表视图调用)
 *
 * 移植 Android ui/component/ConflictCard.kt 的 ConflictClusterCard (视觉修订 v4 +
 * v7.8 图层语义 + v7.10.16r N≥3 轮换) 与 N 徽标选课弹窗。
 *
 * N≥3 轮换置顶: 会话级 rotationStep 由宿主持有 (簇键 → 步数, 不落盘);
 * 点露出带/折角/沉底卡/Mark = onRotate 推进一位 (N≥3) 或 onPickTop (两节簇);
 * 点 N 徽标 = onBadgeClick, 宿主弹 ConflictCoursePickerSheet 选课换来看。
 *
 * 样式偏好: conflict_style / conflict_stack_inset / conflict_rail_inset /
 * conflict_fold_size — 经 utils/ScheduleDisplayPrefs.ets 发布的 AppStorage 快照读取
 * (@StorageProp, 其内部即读 utils/AppPrefs.ets 的 KEY_CONFLICT_* 同名键,
 * 含 conflict_top_inset 旧键一次性迁移); 接线阶段统一改走
 * utils/ConflictStyleOptions.ets。AppPrefs.ets 一行未改。
 */
import { CourseEntity, pickCourseColorWithGroupRows } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import {
  textColorOnHex, CourseHueStore, STORAGE_KEY_COURSE_HUE_VERSION, COURSE_COLOR_MODE_CLASSIC,
  parseColorInt,
} from '../utils/CourseColorUtil';
import { courseDisplayName } from '../utils/CourseDisplayUtil';
import { TimeSlot } from '../utils/TimeTableUtils';
import {
  CONFLICT_TOP_INSET_DEFAULT, CONFLICT_FOLD_SIZE_DEFAULT,
  STORAGE_KEY_COURSE_COLOR_MODE, STORAGE_KEY_COURSE_COLOR_SEED,
  STORAGE_KEY_COURSE_COLORLESS, STORAGE_KEY_GRID_USE_ALIAS,
} from '../utils/AppPrefs';
import {
  STORAGE_KEY_GRID_SUB_INFO, CONFLICT_STYLE_RAIL,
  STORAGE_KEY_CONFLICT_STYLE, STORAGE_KEY_CONFLICT_STACK_INSET,
  STORAGE_KEY_CONFLICT_RAIL_INSET, STORAGE_KEY_CONFLICT_FOLD_SIZE,
} from '../utils/ScheduleDisplayPrefs';
import {
  ConflictCluster, LaidOutCourse, ConflictRect, ConflictDrawCard, ConflictDrawItem,
  CONFLICT_VARIANT_NONE, CONFLICT_VARIANT_STACK, CONFLICT_VARIANT_FOLD, CONFLICT_VARIANT_RAIL,
  BADGE_SIZE_DP, BADGE_FONT_SP, CARD_CORNER_DP, CARD_BORDER_DP, DASH_LEN_DP, DASH_GAP_DP,
  MARK_HIT_PAD_DP, FOLD_SIZE_DP,
  layoutCluster, chainGroups, overlayMarkOrder, assignLanes, clusterYOffset,
  conflictCardRectFrac, conflictMarkRectFrac,
  clusterForm, conflictShowBadge, memberToLayerRep, overrideAwareLayerOrder,
  applyLayerRotation, hiddenLayerCount, timeToFractionalRows,
  LaneInput, FracRows, SpanDpFn,
} from './ConflictLayout';

// ─── 渲染项 (build DSL 内不声明局部变量, 几何全部经私有类承载) ──

/** 折角 flap 渲染项 */
class FlapItem {
  x: number = 0;
  y: number = 0;
  size: number = 0;
  hex: string = '';
}

/** FOLD 虚线轮廓渲染项 */
class DashItem {
  x: number = 0;
  y: number = 0;
  w: number = 0;
  h: number = 0;
  hex: string = '';
}

/** hidden 课命中区渲染项 */
class MarkHitItem {
  x: number = 0;
  y: number = 0;
  w: number = 0;
  h: number = 0;
  courseId: number = 0;
}

/** flap 切换命中区 (拼条态/无 Mark 时挂在 flap 同锚) */
class FlapSwitchHitItem {
  x: number = 0;
  y: number = 0;
  w: number = 0;
  h: number = 0;
  repId: number = 0;
}

/** N 徽标几何 */
class BadgeItem {
  text: string = '';
  x: number = 0;
  y: number = 0;
  w: number = 0;
  h: number = 0;
}

/** 栏位模式 (ownTime 并排分栏) 渲染项 */
class LaneItem {
  course: CourseEntity = new CourseEntity();
  x: number = 0;
  y: number = 0;
  w: number = 0;
  h: number = 0;
}

/** 簇内单课行几何: 行起点小数 + 行跨度小数 */
class RowGeom {
  start: number = 0;
  span: number = 0;

  constructor(start: number, span: number) {
    this.start = start;
    this.span = span;
  }
}

/** 经典模式卡渲染项: 解析好的几何 + 前后景标志 (build DSL 内禁 const, 几何预算在私有方法) */
class CardGeomItem {
  laid: LaidOutCourse;
  rect: ConflictRect;
  front: boolean;
  constructor(laid: LaidOutCourse, rect: ConflictRect, front: boolean) {
    this.laid = laid;
    this.rect = rect;
    this.front = front;
  }
}

// ─── 颜色派生 (对齐 ConflictCard.kt conflictBorderColor / foldFlapColor) ──

/** hex 颜色 → [r, g, b]; 解析失败返回 null */
function rgbOfHex(hex: string): number[] | null {
  const parsed: number | null = parseColorInt(hex);
  if (parsed === null) {
    return null;
  }
  const r: number = (parsed >> 16) & 0xFF;
  const g: number = (parsed >> 8) & 0xFF;
  const b: number = parsed & 0xFF;
  const out: number[] = [r, g, b];
  return out;
}

function toHex2(v: number): string {
  const s: string = v.toString(16);
  return s.length < 2 ? '0' + s : s;
}

/**
 * 冲突卡描边色 — 由课色自派生: 亮色压暗/暗色提亮。
 * 对齐 Android: luminance > 0.5 → lerp(base, Black, 0.35), 否则 lerp(base, White, 0.45)。
 */
export function conflictBorderColor(baseHex: string): string {
  const rgb: number[] | null = rgbOfHex(baseHex);
  if (rgb === null) {
    return baseHex;
  }
  const lum: number = (0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]) / 255;
  const isLight: boolean = lum > 0.5;
  const target: number[] = isLight ? [0, 0, 0] : [255, 255, 255];
  const t: number = isLight ? 0.35 : 0.45;
  const r: number = Math.round(rgb[0] + (target[0] - rgb[0]) * t);
  const g: number = Math.round(rgb[1] + (target[1] - rgb[1]) * t);
  const b: number = Math.round(rgb[2] + (target[2] - rgb[2]) * t);
  return `#${toHex2(r)}${toHex2(g)}${toHex2(b)}`;
}

/** flap 色 = 课色压暗 (翻面朝里的物理意象) — 对齐 lerp(topColor, Black, 0.28) */
export function foldFlapColor(topHex: string): string {
  const rgb: number[] | null = rgbOfHex(topHex);
  if (rgb === null) {
    return topHex;
  }
  const t: number = 0.28;
  const r: number = Math.round(rgb[0] * (1 - t));
  const g: number = Math.round(rgb[1] * (1 - t));
  const b: number = Math.round(rgb[2] * (1 - t));
  return `#${toHex2(r)}${toHex2(g)}${toHex2(b)}`;
}

// ═══════════════════════════════════════════════════════════
// ConflictClusterCard — 整簇一张, 内部自绘各课
// ═══════════════════════════════════════════════════════════

@Component
export struct ConflictClusterCard {
  /** 所在冲突簇 */
  @Prop cluster: ConflictCluster = new ConflictCluster(1, []);
  /** 冲突样式 stack/fold/rail; 空串 = 走 AppStorage 快照 (conflict_style) */
  @Prop style: string = '';
  /** 置顶 override 课 id (null = 无, 走默认序) */
  @Prop topOverrideId: number | null = null;
  /** 列宽 (vp) */
  @Prop colW: number = 0;
  /** 行高 (vp, 含行隙) */
  @Prop rowH: number = 0;
  /** 行隙 (vp) */
  @Prop gapH: number = 4;
  /** 网格最大节次 */
  @Prop maxNode: number = 12;
  /** 作息槽位 (含占位节次); 空 = 旧行为 (startNode 在 1..maxNode 判定) */
  @Prop timeSlots: TimeSlot[] = [];
  /** 假日灰显 (宿主按 HolidayGrey 计算) */
  @Prop isGrey: boolean = false;
  /** 假日样式 strikethrough 时画删除线 */
  @Prop holidayStyle: string = '';
  /** 网格别名开关 (宿主传) */
  @Prop useAlias: boolean = false;
  /** 会话级轮换步数 (null = 默认序; N≥3 簇轮换通道, 不落盘) */
  @Prop rotationStep: number | null = null;
  /** 暗色态 (宿主按当前主题传; 卡色管线 colors() 与文字色派生需要) */
  @Prop isDark: boolean = false;

  // ── 样式偏好 AppStorage 快照 (@StorageProp, 写侧 ScheduleDisplayPrefs.setXxx 发布) ──
  @StorageProp(STORAGE_KEY_CONFLICT_STYLE) storedStyle: string = CONFLICT_STYLE_RAIL;
  @StorageProp(STORAGE_KEY_CONFLICT_STACK_INSET) stackInset: number = CONFLICT_TOP_INSET_DEFAULT;
  @StorageProp(STORAGE_KEY_CONFLICT_RAIL_INSET) railInset: number = CONFLICT_TOP_INSET_DEFAULT;
  @StorageProp(STORAGE_KEY_CONFLICT_FOLD_SIZE) foldSize: number = CONFLICT_FOLD_SIZE_DEFAULT;
  @StorageProp(STORAGE_KEY_GRID_SUB_INFO) gridSubInfo: string = 'none';

  // ── 课程配色管线 (与宿主网格 CardsGridView 同源) ──
  @StorageProp(STORAGE_KEY_COURSE_COLOR_MODE) courseColorMode: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_SEED) courseColorSeed: number = -1;
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  @StorageProp(STORAGE_KEY_COURSE_HUE_VERSION) hueVersion: number = 0;

  // ── 函数成员 (非响应式, 宿主在初始化处注入一次) ──
  /** 加权行坐标 → dp (与宿主网格 yOfRows 同一真值; null = 全标准行) */
  spanDpOf?: SpanDpFn | null;
  /** 卡高 natural 跨度映射 (长课间两表; null = 回落 spanDpOf) */
  contentSpanDpOf?: SpanDpFn | null;

  // ── 回调 (全部可空, 宿主接线) ──
  /** 点露出带/折角/沉底卡/Mark: 该课所在层置顶 (持久通道) */
  onPickTop?: (courseId: number) => void;
  /** 点顶卡/顶层链组成员/栏位模式卡: 打开课程详情 */
  onCourseClick?: (course: CourseEntity) => void;
  /** N≥3 簇切换类点击: 轮换推进一位 (会话态, 宿主按簇键持有) */
  onRotate?: () => void;
  /** 点 N 徽标: 宿主弹 ConflictCoursePickerSheet 选课换来看 */
  onBadgeClick?: () => void;

  // ── 样式取值与槽位定位 ──

  private styleOf(): string {
    if (this.style.length > 0) {
      return this.style;
    }
    return this.storedStyle;
  }

  private slotIndexOf(node: number): number {
    if (this.timeSlots.length === 0) {
      return node >= 1 && node <= this.maxNode ? node - 1 : -1;
    }
    for (let i = 0; i < this.timeSlots.length; i++) {
      if (this.timeSlots[i].nodeStart === node) {
        return i;
      }
    }
    return -1;
  }

  // ── 轮换与图层 (v7.10.16r) ──

  private baselineOrder(): number[] {
    return overrideAwareLayerOrder(this.cluster.courses, this.topOverrideId);
  }

  private clusterLayerCount(): number {
    return this.baselineOrder().length;
  }

  private rotationActive(): boolean {
    return this.clusterLayerCount() >= 3 && this.rotationStep !== null && this.rotationStep > 0;
  }

  private rotationLayerOrder(): number[] | null {
    return this.rotationActive()
      ? applyLayerRotation(this.baselineOrder(), this.rotationStep as number)
      : null;
  }

  private laid(): LaidOutCourse[] {
    return layoutCluster(this.cluster, this.styleOf(), this.topOverrideId, this.maxNode, this.rotationLayerOrder());
  }

  /** 绘制集: 与宿主单卡循环同一过滤 (节点不在当前 timeJson 的脏数据整课跳过) */
  private drawList(): LaidOutCourse[] {
    const all: LaidOutCourse[] = this.laid();
    const out: LaidOutCourse[] = [];
    for (const item of all) {
      if (this.slotIndexOf(item.course.startNode) >= 0) {
        out.push(item);
      }
    }
    return out;
  }

  private hiddenLayerN(): number {
    return hiddenLayerCount(this.clusterLayerCount());
  }

  private showBadge(): boolean {
    return conflictShowBadge(this.clusterLayerCount(), this.hiddenLayerN());
  }

  private topLaid(): LaidOutCourse | null {
    const list: LaidOutCourse[] = this.drawList();
    if (list.length === 0) {
      return null;
    }
    for (const item of list) {
      if (item.zRank === 0) {
        return item;
      }
    }
    return list[0];
  }

  private hiddenItems(): LaidOutCourse[] {
    const out: LaidOutCourse[] = [];
    for (const item of this.drawList()) {
      if (item.hidden) {
        out.push(item);
      }
    }
    return out;
  }

  /** 卡绘制序: 非顶卡(zRank 降序) → 顶卡 → Mark (Mark 命中区见 markHitItems) */
  private cardItems(): ConflictDrawCard[] {
    const out: ConflictDrawCard[] = [];
    const items: ConflictDrawItem[] = overlayMarkOrder(this.drawList());
    for (const item of items) {
      if (item instanceof ConflictDrawCard) {
        out.push(item);
      }
    }
    return out;
  }

  /** 经典模式卡渲染项: cardItems 预解析几何 (build DSL 内禁 const) */
  private cardGeomItems(): CardGeomItem[] {
    const out: CardGeomItem[] = [];
    const cards: ConflictDrawCard[] = this.cardItems();
    for (const item of cards) {
      const front: boolean = this.isFrontOf(item.laid);
      const rect: ConflictRect = this.rectForLaid(item.laid, front);
      out.push(new CardGeomItem(item.laid, rect, front));
    }
    return out;
  }

  private topLayerSize(): number {
    const groups: CourseEntity[][] = chainGroups(this.cluster.courses);
    return groups.length > 0 ? groups[0].length : 0;
  }

  private foldEligible(): boolean {
    return this.drawList().length > 0 && this.topLayerSize() >= 2;
  }

  private formOf(): number {
    const firstHidden: LaidOutCourse | undefined = this.hiddenItems()[0];
    const v: number = firstHidden !== undefined ? firstHidden.variant : CONFLICT_VARIANT_NONE;
    return clusterForm(this.styleOf(), v, this.foldEligible());
  }

  private topInsetOf(): number {
    return this.formOf() === CONFLICT_VARIANT_RAIL ? this.railInset : this.stackInset;
  }

  // ── 簇几何 (行坐标小数; ownTime 课按真实分钟比例) ──

  private fracRowsOfId(courseId: number): FracRows | null {
    for (const item of this.drawList()) {
      if (item.course.id === courseId) {
        const c: CourseEntity = item.course;
        if (c.ownTime && c.startTime.length > 0 && c.endTime.length > 0) {
          return timeToFractionalRows(c.startTime, c.endTime, this.timeSlots);
        }
        return null;
      }
    }
    return null;
  }

  private rowGeomOfId(courseId: number): RowGeom | null {
    for (const item of this.drawList()) {
      if (item.course.id === courseId) {
        const c: CourseEntity = item.course;
        const frac: FracRows | null = this.fracRowsOfId(courseId);
        if (frac !== null) {
          return new RowGeom(frac.startFrac, frac.endFrac - frac.startFrac);
        }
        const sIdx: number = this.slotIndexOf(c.startNode);
        const maxStep: number = sIdx < 0 ? Math.max(c.step, 1) : Math.max(this.timeSlots.length - sIdx, 1);
        const rows: number = Math.min(Math.max(c.step, 1), maxStep);
        return new RowGeom(sIdx, rows);
      }
    }
    return null;
  }

  private baseRowFrac(): number {
    const anchor: CourseEntity = this.cluster.courses[0];
    const geom: RowGeom | null = this.rowGeomOfId(anchor.id);
    if (geom !== null) {
      return geom.start;
    }
    return Math.max(this.slotIndexOf(anchor.startNode), 0);
  }

  private minStartRow(): number {
    let min: number = Number.MAX_VALUE;
    for (const item of this.drawList()) {
      const g: RowGeom | null = this.rowGeomOfId(item.course.id);
      const s: number = g !== null ? g.start : 0;
      if (s < min) {
        min = s;
      }
    }
    return min === Number.MAX_VALUE ? 0 : min;
  }

  private maxEndRow(): number {
    let max: number = 0;
    for (const item of this.drawList()) {
      const g: RowGeom | null = this.rowGeomOfId(item.course.id);
      if (g !== null) {
        const end: number = g.start + g.span;
        if (end > max) {
          max = end;
        }
      }
    }
    return max;
  }

  private clusterHeight(): number {
    if (this.drawList().length === 0) {
      return 0;
    }
    const raw: number = this.spanDpOf !== null && this.spanDpOf !== undefined
      ? this.spanDpOf(this.minStartRow(), this.maxEndRow())
      : this.rowH * (this.maxEndRow() - this.minStartRow());
    return raw - this.gapH;
  }

  private spanDpFn(): SpanDpFn | null {
    const f: SpanDpFn | null | undefined = this.spanDpOf;
    return f !== null && f !== undefined ? f : null;
  }

  private contentSpanDpFn(): SpanDpFn | null {
    const f: SpanDpFn | null | undefined = this.contentSpanDpOf;
    return f !== null && f !== undefined ? f : null;
  }

  private clusterYOffsetValue(): number {
    return clusterYOffset(this.rowH, this.baseRowFrac(), this.minStartRow(), this.spanDpFn());
  }

  private cardYOfId(courseId: number): number {
    const g: RowGeom | null = this.rowGeomOfId(courseId);
    const start: number = g !== null ? g.start : 0;
    const fn: SpanDpFn | null = this.spanDpFn();
    if (fn !== null) {
      return fn(this.minStartRow(), start);
    }
    return this.rowH * (start - this.minStartRow());
  }

  private cardHOfId(courseId: number): number {
    const g: RowGeom | null = this.rowGeomOfId(courseId);
    if (g === null) {
      return 0;
    }
    const spanFn: SpanDpFn | null = this.contentSpanDpFn() !== null ? this.contentSpanDpFn() : this.spanDpFn();
    const raw: number = spanFn !== null
      ? spanFn(g.start, g.start + g.span)
      : this.rowH * g.span;
    return Math.max(raw, this.rowH * 0.3) - this.gapH;
  }

  // ── 课色管线 (与宿主网格同源) ──

  private persistedHueOf(course: CourseEntity): number | null {
    const version: number = this.hueVersion;
    if (version < 0) {
      return null;
    }
    if (this.courseColorMode === COURSE_COLOR_MODE_CLASSIC) {
      return null;
    }
    return CourseHueStore.hueFor(course.groupId);
  }

  private courseBgOf(course: CourseEntity): string {
    const neutral: string = colors(this.isDark).secondaryContainer;
    return pickCourseColorWithGroupRows(
      course, this.cluster.courses, this.isDark,
      this.courseColorless, neutral, this.persistedHueOf(course));
  }

  private courseFgOf(course: CourseEntity): string {
    return textColorOnHex(this.courseBgOf(course), this.isDark, colors(this.isDark).onSurface);
  }

  private subTextOf(course: CourseEntity): string {
    if (this.gridSubInfo === 'room') {
      return course.room;
    }
    if (this.gridSubInfo === 'teacher') {
      return course.teacher;
    }
    return '';
  }

  private strikeOf(): boolean {
    return this.isGrey && this.holidayStyle === 'strikethrough';
  }

  // ── 渲染项装配 ──

  private rectForLaid(item: LaidOutCourse, isFront: boolean): ConflictRect {
    const g: RowGeom | null = this.rowGeomOfId(item.course.id);
    const start: number = g !== null ? g.start : 0;
    const span: number = g !== null ? g.span : 1;
    const form: number = this.formOf();
    return conflictCardRectFrac(
      start, span, isFront, form,
      this.colW, this.rowH, this.gapH, this.minStartRow(),
      this.topInsetOf(), this.spanDpFn(), this.contentSpanDpFn());
  }

  private isFrontOf(item: LaidOutCourse): boolean {
    return item.chainFront || item.zRank === 0;
  }

  /** hidden 课命中区: STACK/RAIL 锚自身区间右下; FOLD 锚顶卡右上与 flap 同锚 */
  private markHitItems(): MarkHitItem[] {
    const out: MarkHitItem[] = [];
    const form: number = this.formOf();
    const top: LaidOutCourse | null = this.topLaid();
    const topY: number = top !== null ? this.cardYOfId(top.course.id) : 0;
    for (const item of this.hiddenItems()) {
      const hit: MarkHitItem = new MarkHitItem();
      hit.courseId = item.course.id;
      if (form === CONFLICT_VARIANT_FOLD) {
        const side: number = Math.min(Math.min(this.foldSize + MARK_HIT_PAD_DP, this.colW), this.clusterHeight());
        hit.x = this.colW - side;
        hit.y = topY;
        hit.w = side;
        hit.h = side;
      } else if (item.variant === CONFLICT_VARIANT_STACK || item.variant === CONFLICT_VARIANT_RAIL) {
        const geom: RowGeom | null = this.rowGeomOfId(item.course.id);
        const start: number = geom !== null ? geom.start : 0;
        const span: number = geom !== null ? geom.span : 1;
        const r: ConflictRect = conflictMarkRectFrac(
          start, span, item.variant,
          this.colW, this.rowH, this.gapH, this.minStartRow(),
          this.spanDpFn(), this.contentSpanDpFn());
        hit.x = r.x;
        hit.y = r.y;
        hit.w = r.width;
        hit.h = r.height;
      } else {
        continue;
      }
      out.push(hit);
    }
    return out;
  }

  /** flap 渲染项 — 宿主 = 顶层课 (单课层置顶) 或拼条层全体成员 (链组层置顶) */
  private flapItems(): FlapItem[] {
    const out: FlapItem[] = [];
    if (this.formOf() !== CONFLICT_VARIANT_FOLD) {
      return out;
    }
    const top: LaidOutCourse | null = this.topLaid();
    if (top === null) {
      return out;
    }
    const hosts: CourseEntity[] = this.flapHostCourses();
    for (const host of hosts) {
      const f: FlapItem = new FlapItem();
      f.x = this.colW - this.foldSize - 2;
      f.y = this.cardYOfId(host.id) + 2;
      f.size = this.foldSize;
      f.hex = foldFlapColor(this.courseBgOf(host));
      out.push(f);
    }
    return out;
  }

  /** flap 宿主课集合: 拼条态 = 全体可见顶层链组成员; 经典态 = 仅顶课 */
  private flapHostCourses(): CourseEntity[] {
    const hosts: CourseEntity[] = [];
    const top: LaidOutCourse | null = this.topLaid();
    if (top === null) {
      return hosts;
    }
    if (top.chainFront) {
      for (const item of this.drawList()) {
        if ((item.chainFront && !item.hidden) || item.zRank === 0) {
          hosts.push(item.course);
        }
      }
    } else {
      hosts.push(top.course);
    }
    return hosts;
  }

  /** flap 切换命中区 — 挂载条件只看 switchTarget 存在且 Mark 不在场 (双向挂载) */
  private flapSwitchHits(): FlapSwitchHitItem[] {
    const out: FlapSwitchHitItem[] = [];
    if (this.formOf() !== CONFLICT_VARIANT_FOLD) {
      return out;
    }
    if (this.hiddenItems().length > 0) {
      return out;
    }
    const target: number | null = this.nextLayerRepId();
    if (target === null) {
      return out;
    }
    const cellH: number = this.clusterHeight();
    for (const host of this.flapHostCourses()) {
      const hit: FlapSwitchHitItem = new FlapSwitchHitItem();
      const side: number = Math.min(Math.min(this.foldSize + MARK_HIT_PAD_DP, this.colW), Math.max(cellH, 0));
      hit.w = side;
      hit.h = side;
      hit.x = this.colW - side;
      hit.y = this.cardYOfId(host.id);
      hit.repId = target;
      out.push(hit);
    }
    return out;
  }

  /** 下一图层代表 id (层序第 2 位; 不足两层返回 null) */
  private nextLayerRepId(): number | null {
    const repByLayerIdx: Map<number, number> = this.layerRepIdMap();
    const keys: number[] = Array.from(repByLayerIdx.keys()).sort((a: number, b: number): number => a - b);
    if (keys.length < 2) {
      return null;
    }
    const rep: number | undefined = repByLayerIdx.get(keys[1]);
    return rep !== undefined ? rep : null;
  }

  /** 层序号 → 层代表 id (层代表 = memberToLayerRep 反查首位成员) */
  private layerRepIdMap(): Map<number, number> {
    const repOfCourse: Map<number, number> = memberToLayerRep(this.cluster.courses);
    const groups: CourseEntity[][] = chainGroups(this.cluster.courses);
    const out: Map<number, number> = new Map<number, number>();
    for (let gi = 0; gi < groups.length; gi++) {
      const first: CourseEntity = groups[gi][0];
      const rep: number | undefined = repOfCourse.get(first.id);
      out.set(gi, rep !== undefined ? rep : first.id);
    }
    return out;
  }

  /** dash 轮廓渲染项 — FOLD hidden 课的唯一视觉本体 (全遮/部分遮一律画) */
  private outlineItems(): DashItem[] {
    const out: DashItem[] = [];
    if (this.formOf() !== CONFLICT_VARIANT_FOLD) {
      return out;
    }
    for (const item of this.hiddenItems()) {
      const d: DashItem = new DashItem();
      d.x = 2;
      d.y = this.cardYOfId(item.course.id) + 2;
      d.w = this.colW - 4;
      d.h = Math.max(this.cardHOfId(item.course.id) - 4, 0);
      d.hex = conflictBorderColor(this.courseBgOf(item.course));
      out.push(d);
    }
    return out;
  }

  /** N 徽标几何 — 右上, fold 样式左移让位折角 (对齐 Android ConflictBadge 偏移) */
  private badgeItem(): BadgeItem {
    const b: BadgeItem = new BadgeItem();
    const n: number = this.hiddenLayerN();
    b.text = `+${n}`;
    b.w = (n >= 0 && n <= 9) ? BADGE_SIZE_DP : BADGE_SIZE_DP * 1.7;
    b.h = BADGE_SIZE_DP;
    const styleIsFold: boolean = this.formOf() === CONFLICT_VARIANT_FOLD;
    b.x = this.colW - b.w - (styleIsFold ? this.foldSize + 4 : 2);
    b.y = 2;
    return b;
  }

  /** 栏位模式 (ownTime 并排分栏) 渲染项 */
  private laneItems(): LaneItem[] {
    const out: LaneItem[] = [];
    const list: LaidOutCourse[] = this.drawList();
    const inputs: LaneInput[] = [];
    for (const item of list) {
      const g: RowGeom | null = this.rowGeomOfId(item.course.id);
      if (g !== null) {
        inputs.push(new LaneInput(item.course.id, g.start, g.span));
      }
    }
    const laneOf: Map<number, number> = assignLanes(inputs);
    let laneCount: number = 1;
    for (const lane of Array.from(laneOf.values())) {
      if (lane + 1 > laneCount) {
        laneCount = lane + 1;
      }
    }
    const laneW: number = this.colW / laneCount;
    for (const item of list) {
      const li: LaneItem = new LaneItem();
      const lane: number | undefined = laneOf.get(item.course.id);
      li.course = item.course;
      li.x = laneW * (lane !== undefined ? lane : 0);
      li.y = this.cardYOfId(item.course.id);
      li.w = laneW;
      li.h = this.cardHOfId(item.course.id);
      out.push(li);
    }
    return out;
  }

  /** 栏位模式开关 — 簇含 ownTime 小数行坐标成员时并排分栏 (用户报障 2026-10-08) */
  private laneModeActive(): boolean {
    for (const item of this.drawList()) {
      if (this.fracRowsOfId(item.course.id) !== null) {
        return true;
      }
    }
    return false;
  }

  // ── 点击出口 ──

  private fireCourseClick(course: CourseEntity): void {
    const cb: ((course: CourseEntity) => void) | undefined = this.onCourseClick;
    if (cb !== null && cb !== undefined) {
      cb(course);
    }
  }

  /** 切换类点击统一出口: N≥3 簇 = 轮换推进一位; 两节簇 = 该课所在层置顶 */
  private fireSwitchTap(courseId: number): void {
    if (this.clusterLayerCount() >= 3 && this.onRotate !== null && this.onRotate !== undefined) {
      this.onRotate();
      return;
    }
    const rep: number | undefined = memberToLayerRep(this.cluster.courses).get(courseId);
    const target: number = rep !== undefined ? rep : courseId;
    if (this.onPickTop !== null && this.onPickTop !== undefined) {
      this.onPickTop(target);
    }
  }

  private fireBadgeClick(): void {
    if (this.onBadgeClick !== null && this.onBadgeClick !== undefined) {
      this.onBadgeClick();
    }
  }

  build() {
    Column() {
      if (this.drawList().length === 0) {
        Blank()
      } else if (this.laneModeActive()) {
        // ── 栏位模式: ownTime 课并排分栏, 全部真卡同时可见, 点击 = 课程详情 ──
        Stack({ alignContent: Alignment.TopStart }) {
          ForEach(this.laneItems(), (li: LaneItem) => {
            ConflictCourseCardView({
              course: li.course,
              cardW: li.w,
              cardH: li.h,
              bgHex: this.courseBgOf(li.course),
              fgHex: this.courseFgOf(li.course),
              subText: this.subTextOf(li.course),
              isGrey: this.isGrey,
              strike: this.strikeOf(),
              useAlias: this.useAlias,
              onCardTap: (): void => { this.fireCourseClick(li.course); },
            })
              .position({ x: li.x, y: li.y })
          }, (li: LaneItem) => `lane-${li.course.id}`)
        }
          .width(this.colW)
          .height(this.clusterHeight())
          .offset({ x: 0, y: this.clusterYOffsetValue() })
      } else {
        // ── 经典模式: 非顶卡(zRank 降序) → 顶卡 → 沉底/Mark 命中区
        //    → flap 视觉与切换命中区 → 虚线轮廓 → N 徽标 ──
        Stack({ alignContent: Alignment.TopStart }) {
          ForEach(this.cardGeomItems(), (g: CardGeomItem) => {
            if (g.front) {
              // 顶卡 / 顶层链组成员: 点击 = 课程详情
              ConflictCourseCardView({
                course: g.laid.course,
                cardW: g.rect.width,
                cardH: g.rect.height,
                bgHex: this.courseBgOf(g.laid.course),
                fgHex: this.courseFgOf(g.laid.course),
                subText: this.subTextOf(g.laid.course),
                isGrey: this.isGrey,
                strike: this.strikeOf(),
                useAlias: this.useAlias,
                onCardTap: (): void => { this.fireCourseClick(g.laid.course); },
              })
                .position({ x: g.rect.x, y: g.rect.y })
            } else {
              // 沉底卡: FOLD hidden 不画真卡留透明命中区; 其余真卡点击 = 该层置顶
              if (this.formOf() === CONFLICT_VARIANT_FOLD && g.laid.hidden) {
                Column()
                  .width(g.rect.width)
                  .height(g.rect.height)
                  .position({ x: g.rect.x, y: g.rect.y })
                  .onClick((): void => { this.fireSwitchTap(g.laid.course.id); })
              } else {
                ConflictCourseCardView({
                  course: g.laid.course,
                  cardW: g.rect.width,
                  cardH: g.rect.height,
                  bgHex: this.courseBgOf(g.laid.course),
                  fgHex: this.courseFgOf(g.laid.course),
                  subText: this.subTextOf(g.laid.course),
                  isGrey: this.isGrey,
                  strike: this.strikeOf(),
                  useAlias: this.useAlias,
                  onCardTap: (): void => { this.fireSwitchTap(g.laid.course.id); },
                })
                  .position({ x: g.rect.x, y: g.rect.y })
              }
            }
          }, (g: CardGeomItem) => `card-${g.laid.course.id}`)

          ForEach(this.markHitItems(), (hit: MarkHitItem) => {
            Column()
              .width(hit.w)
              .height(hit.h)
              .position({ x: hit.x, y: hit.y })
              .onClick((): void => { this.fireSwitchTap(hit.courseId); })
          }, (hit: MarkHitItem) => `mark-${hit.courseId}`)

          ForEach(this.flapItems(), (f: FlapItem) => {
            ConflictFlapCanvas({ flapSize: f.size, hex: f.hex })
              .position({ x: f.x, y: f.y })
          }, (f: FlapItem) => `flap-${f.x}-${f.y}`)

          ForEach(this.flapSwitchHits(), (hit: FlapSwitchHitItem) => {
            Column()
              .width(hit.w)
              .height(hit.h)
              .position({ x: hit.x, y: hit.y })
              .onClick((): void => { this.fireSwitchTap(hit.repId); })
          }, (hit: FlapSwitchHitItem) => `flaps-${hit.x}-${hit.y}`)

          ForEach(this.outlineItems(), (d: DashItem) => {
            ConflictDashCanvas({ boxW: d.w, boxH: d.h, hex: d.hex })
              .position({ x: d.x, y: d.y })
          }, (d: DashItem) => `dash-${d.x}-${d.y}`)

          if (this.showBadge()) {
            Row() {
              Text(this.badgeItem().text)
                .fontSize(BADGE_FONT_SP)
                .fontColor(colors(this.isDark).onSurface)
                .fontWeight(FontWeight.Medium)
                .textAlign(TextAlign.Center)
                .maxLines(1)
            }
              .width(this.badgeItem().w)
              .height(this.badgeItem().h)
              .borderRadius(50)
              .backgroundColor(colors(this.isDark).surface)
              .border({ width: CARD_BORDER_DP, color: colors(this.isDark).outlineVariant })
              .justifyContent(FlexAlign.Center)
              .position({ x: this.badgeItem().x, y: this.badgeItem().y })
              .onClick((): void => { this.fireBadgeClick(); })
          }
        }
          .width(this.colW)
          .height(this.clusterHeight())
          .offset({ x: 0, y: this.clusterYOffsetValue() })
      }
    }
      .width('100%')
      .height('100%')
  }
}

/** 冲突卡片视觉本体 — 名称 + 可选教室/教师副行; 颜色由宿主 (ConflictClusterCard) 解析传入 */
@Component
struct ConflictCourseCardView {
  @Prop course: CourseEntity | null = null;
  @Prop cardW: number = 0;
  @Prop cardH: number = 0;
  @Prop bgHex: string = '';
  @Prop fgHex: string = '';
  @Prop subText: string = '';
  @Prop isGrey: boolean = false;
  @Prop strike: boolean = false;
  @Prop useAlias: boolean = false;
  onCardTap?: () => void;

  private fireTap(): void {
    const cb: (() => void) | undefined = this.onCardTap;
    if (cb !== null && cb !== undefined) {
      cb();
    }
  }

  private nameText(): string {
    const c: CourseEntity | null = this.course;
    return c !== null ? courseDisplayName(c, this.useAlias) : '';
  }

  build() {
    Column() {
      Column() {
        if (this.subText !== '') {
          Blank()
        }
        Text(this.nameText())
          .fontSize(10)
          .fontWeight(600)
          .fontColor(this.fgHex)
          .textAlign(TextAlign.Center)
          .maxLines(6)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .decoration({
            type: this.strike ? TextDecorationType.LineThrough : TextDecorationType.None,
            color: this.fgHex,
          })
        if (this.subText !== '') {
          Blank()
          Text(this.subText)
            .fontSize(9)
            .fontColor(this.fgHex)
            .opacity(0.8)
            .textAlign(TextAlign.Center)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .borderRadius(CARD_CORNER_DP)
        .backgroundColor(this.bgHex)
        .border({ width: CARD_BORDER_DP, color: conflictBorderColor(this.bgHex) })
        .padding(4)
    }
      .width(this.cardW)
      .height(this.cardH)
      .padding(2)
      .opacity(this.isGrey ? 0.45 : 1)
      .onClick((): void => { this.fireTap(); })
  }
}

/** FOLD 折角 — 三角画布盖在顶层课右上角 (近似 Android FoldCutShape 镂空视觉) */
@Component
struct ConflictFlapCanvas {
  @Prop flapSize: number = FOLD_SIZE_DP;
  @Prop hex: string = '';
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D();

  private draw(): void {
    const f: number = this.ctx.width;
    const corner: number = 6;
    this.ctx.beginPath();
    this.ctx.moveTo(0, 0);
    this.ctx.lineTo(f, f);
    this.ctx.lineTo(corner, f);
    this.ctx.quadraticCurveTo(0, f, 0, f - corner);
    this.ctx.closePath();
    this.ctx.fillStyle = this.hex;
    this.ctx.fill();
  }

  build() {
    Canvas(this.ctx)
      .width(this.flapSize)
      .height(this.flapSize)
      .onReady((): void => { this.draw(); })
  }
}

/** FOLD hidden 课虚线轮廓 — hidden 课的唯一视觉本体 (对应 Android DashBorder) */
@Component
struct ConflictDashCanvas {
  @Prop boxW: number = 0;
  @Prop boxH: number = 0;
  @Prop hex: string = '';
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D();

  private draw(): void {
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    const r: number = CARD_CORNER_DP;
    this.ctx.beginPath();
    this.ctx.moveTo(r, 0);
    this.ctx.lineTo(w - r, 0);
    this.ctx.quadraticCurveTo(w, 0, w, r);
    this.ctx.lineTo(w, h - r);
    this.ctx.quadraticCurveTo(w, h, w - r, h);
    this.ctx.lineTo(r, h);
    this.ctx.quadraticCurveTo(0, h, 0, h - r);
    this.ctx.lineTo(0, r);
    this.ctx.quadraticCurveTo(0, 0, r, 0);
    this.ctx.closePath();
    this.ctx.setLineDash([DASH_LEN_DP, DASH_GAP_DP]);
    this.ctx.strokeStyle = this.hex;
    this.ctx.lineWidth = CARD_BORDER_DP;
    this.ctx.stroke();
    this.ctx.setLineDash([]);
  }

  build() {
    Canvas(this.ctx)
      .width(this.boxW)
      .height(this.boxH)
      .onReady((): void => { this.draw(); })
  }
}

/** N 徽标点开的层选择底部弹层 — 列出簇内全部课程, 点选即把其所在层换到顶层
 *  (Android ConflictCard 内嵌 AlertDialog 提升为页面级 sheet; 宿主持有 topRepId 状态) */
@Component
export struct ConflictCoursePickerSheet {
  @Prop visible: boolean = false;
  @Prop courses: CourseEntity[] = [];
  @Prop isDark: boolean = false;
  @Prop useAlias: boolean = false;
  @Prop topRepId: number | null = null;
  onPick?: (courseId: number) => void;
  onDismiss?: () => void;

  private isTopLayer(course: CourseEntity): boolean {
    const rep: number | undefined = memberToLayerRep(this.courses).get(course.id);
    const top: number | null = this.topRepId;
    return top !== null && rep !== undefined && rep === top;
  }

  private firePick(course: CourseEntity): void {
    const cb: ((courseId: number) => void) | undefined = this.onPick;
    if (cb !== null && cb !== undefined) {
      cb(course.id);
    }
  }

  private fireDismiss(): void {
    const cb: (() => void) | undefined = this.onDismiss;
    if (cb !== null && cb !== undefined) {
      cb();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (!this.visible) {
        Blank()
      } else {
        // 全屏遮罩, 点击关闭
        Column()
          .width('100%')
          .height('100%')
          .onClick((): void => { this.fireDismiss(); })
        Column() {
          Text($r('app.string.import_conflicts'))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSurface)
          Text($r('app.string.cmp_picker_layer_hint'))
            .fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 4 })
          Scroll() {
            Column() {
              ForEach(this.courses, (course: CourseEntity) => {
                Row() {
                  Text(courseDisplayName(course, this.useAlias))
                    .fontSize(14)
                    .fontColor(this.isTopLayer(course)
                      ? colors(this.isDark).onPrimaryContainer
                      : colors(this.isDark).onSurface)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (this.isTopLayer(course)) {
                    Image($r('app.media.ic_check'))
                      .width(18)
                      .height(18)
                      .fillColor(colors(this.isDark).onPrimaryContainer)
                  }
                }
                  .width('100%')
                  .height(44)
                  .borderRadius(12)
                  .padding({ left: 12, right: 12 })
                  .backgroundColor(this.isTopLayer(course)
                    ? colors(this.isDark).primaryContainer
                    : colors(this.isDark).surfaceContainer)
                  .margin({ top: 4 })
                  .onClick((): void => { this.firePick(course); })
              }, (course: CourseEntity) => `pick-${course.id}`)
            }
              .width('100%')
          }
            .height(280)
            .margin({ top: 12 })
        }
          .width('100%')
          .borderRadius({ topLeft: 24, topRight: 24 })
          .backgroundColor(colors(this.isDark).surface)
          .padding({ left: 16, right: 16, top: 16, bottom: 32 })
      }
    }
      .width('100%')
      .height('100%')
      .backgroundColor('#40000000')
  }
}

/**
 * FloatDragLayer — 课表网格手势层 (长按浮起拖拽换位 + 空格长按快捷加课入口)
 * 对齐 Android ui/component/FloatOccurrence.kt (CourseFloatState/FloatingOccurrenceCard)
 * 与 ui/screen/schedule/ScheduleScreen.kt 的拖拽消费点 (commitFloatDrop 管线)。
 *
 * 分工 (任务契约): 手势状态层在本组件 (挂在 SchedulePage 的包裹层),
 * 几何换算在 FloatDragGeometry.ets, CourseTableView.ets 一行不改。
 *
 * 滚动偏移: CourseTableView 内层 Scroll 无外露控制器, 偏移不可直读。每次触摸按下时
 * 用 event.target.area (最内层被触组件矩形, 随内容滚动) 与数据几何匹配重新锚定
 * scrollHat; 同列同高候选的歧义由 scrollHat 就近裁决; 未被本层认领的拖动按手指
 * 增量续track。详见 FloatDragGeometry.ets 头注释。
 *
 * 手势组合 (ArkUI 官方长按拖拽模式):
 *   GestureGroup(GestureMode.Exclusive, LongPressGesture, PanGesture)
 *   — 长按识别成功后拖拽手势仍可识别; 长按前的滚动由内层 Scroll (子手势优先) 抢走。
 */
import { CourseEntity, TimeSlotRow, pickCourseColorWithGroupRows } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import { courseDisplayName } from '../utils/CourseDisplayUtil';
import { releaseBackLayers, syncBackLayer } from '../utils/BackLayers';
import {
  CourseHueStore, STORAGE_KEY_COURSE_HUE_VERSION, COURSE_COLOR_MODE_CLASSIC, textColorOnHex
} from '../utils/CourseColorUtil';
import {
  STORAGE_KEY_COURSE_COLORLESS, STORAGE_KEY_COURSE_COLOR_MODE,
  STORAGE_KEY_COURSE_COLOR_SEED, STORAGE_KEY_GRID_USE_ALIAS
} from '../utils/AppPrefs';
import {
  GridGeometry, FloatGridMetrics, floatRectContains, FloatDropCell, FloatPoint, CourseEntityLite,
  snapDropTarget, matchCourseByTargetRect, matchRowByTargetRect,
  FLOAT_CARD_INSET_RATIO, FloatTargetMatch,
  FLOAT_POPUP_OFFSET, floatMenuStackedEdge, floatStackedPopupFrame, floatRectsContain
} from './FloatDragGeometry';
import {
  FloatEdgePeek, FLOAT_EDGE_ZONE_DP, FLOAT_EDGE_DWELL_MS,
  FLOAT_EDGE_DWELL_STEP_MS, FLOAT_EDGE_SLOP_DP
} from './EdgePeek';
import { courseMenuTransition } from './SleepyMotion';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';

/** 松手落点提交回调 — onDone(saved) 决定收层或弹回 (Android FloatOccurrenceHandler 口径) */
type MoveDone = (saved: boolean) => void;
/** week 为松手周, sourceWeek 为起拖周 */
type MoveCallback = (course: CourseEntity, day: number, node: number, step: number,
  week: number, sourceWeek: number, onDone: MoveDone) => void;
type QuickAddCallback = (day: number, node: number) => void;
type OccurrenceActionCallback = (course: CourseEntity, week: number) => void;

function numOr0(v: number): number {
  if (Number.isFinite(v)) {
    return v;
  }
  return 0;
}

function clampNum(v: number, min: number, max: number): number {
  if (v < min) {
    return min;
  }
  if (v > max) {
    return max;
  }
  return v;
}

/** 竖排胶囊高 — Android labelLarge 行高 16 + 垂直 padding 8×2 = 32 (FloatOccurrence.kt:580/589),
 *  必须 ≤ popupOffset 36, 否则「调整本次」底缘压进卡顶。 */
const FLOAT_STACKED_CAPSULE_H: number = 32;

/** 空内容默认 builder — @BuilderParam 缺省 */
@Builder
function emptyLayerContent() {
  Stack();
}

@Component
export struct ScheduleGridGestureLayer {
  /** 当前周课程 (display 空间, 页面传入 getWeekCourses 结果) */
  @Prop courses: CourseEntity[] = [];
  /** 节次行 — maxNode 与背景行匹配输入 */
  @Prop slots: TimeSlotRow[] = [];
  @Prop visibleDays: number[] = [];
  @Prop showDate: boolean = false;
  @Prop isDark: boolean = false;
  /** 周视图 (FullWeekView) 下关闭手势与视觉层 */
  @Prop gestureEnabled: boolean = true;
  /** 当前周号 — 变化时清浮层 (Android LaunchedEffect(week) dismiss 口径) */
  @Prop @Watch('onExternalChange') week: number = 1;
  /** 内容插槽 — 页面把 Swiper 放进来 */
  @BuilderParam content: () => void = emptyLayerContent;
  /** 当前页网格的真实几何; 未提供或网格未就绪时按默认尺寸推算 */
  gridMetrics?: () => FloatGridMetrics | null;
  /** 空格长按 → 快捷加课 (day/startNode 预填) */
  onQuickAddAt?: QuickAddCallback;
  /** 松手落点提交 — onDone(saved) 决定收层或弹回 (Android FloatOccurrenceHandler 口径) */
  onCommitMove?: MoveCallback;
  onOccurrenceEdit?: OccurrenceActionCallback;
  onOccurrenceDelete?: OccurrenceActionCallback;
  /** 外部浮起通道注册口 — 子网格冲突簇真卡长按经此浮起 (kt:1212 floatAware liftCourse)。
   *  aboutToAppear 注册 / aboutToDisappear 注销; 参数 null = 注销。 */
  onLiftChannelReady?: (lift: ((course: CourseEntity) => void) | null) => void;
  /** 学期最大周数 — 边缘学期边界封锁判据 (Android floatMaxWeek 口径) */
  @Prop maxWeek: number = 20;
  /** 边缘驻留满翻页回调 (Android ScheduleScreen.kt:502 onEdgeDrag 口径) */
  onEdgePageBump?: (dir: number) => void;

  // ── 渲染取色订阅 (与 CardsGridView 同源) ──
  @StorageProp(STORAGE_KEY_COURSE_COLOR_MODE) courseColorMode: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_SEED) courseColorSeed: number = -1;
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  @StorageProp(STORAGE_KEY_COURSE_HUE_VERSION) hueVersion: number = 0;
  @StorageProp(STORAGE_KEY_GRID_USE_ALIAS) useAlias: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  // ── 拖拽视觉状态 (wrapper 坐标, vp) ──
  @State @Watch('syncBackLayers') lifted: CourseEntity | null = null;
  @State dragging: boolean = false;
  @State floatX: number = 0;
  @State floatY: number = 0;
  @State originX: number = 0;
  @State originY: number = 0;
  @State floatW: number = 0;
  @State floatH: number = 0;
  @State snapCell: FloatDropCell | null = null;
  @State gridW: number = 0;
  @State gridH: number = 0;
  // ── 边缘翻页状态 (Android CourseTableView.kt:855-908 单一写入者口径) ──
  @State edgeDir: number = 0;
  @State edgeBlocked: number = 0;
  @State peekProgress: number = 0;
  private edgeTimer: number = -1;
  private edgeHeld: number = 0;
  private edgeElapsed: number = 0;
  /** 翻页引发的 week @Prop 变更抑制一次清层 — Android 无此差异:
   *  Compose 共享 floatState 跨页换宿主 (kt:896-898), ArkUI @Watch 需要显式让行。 */
  private edgeBumping: boolean = false;
  /** 手指坐标有效性 (Android dragPointerRootX null 判据口径) */
  private edgePointerValid: boolean = false;

  // ── 手势簿记 (非渲染态) ──
  private scrollHat: number = 0;
  private downX: number = 0;
  private downY: number = 0;
  private lastTouchY: number = 0;
  private grabOffX: number = 0;
  private grabOffY: number = 0;
  private pressedCourse: CourseEntity | null = null;
  private pressedCellDay: number = 0;
  private pressedCellNode: number = 0;
  private pressedIsCell: boolean = false;
  private lastFingerX: number = 0;
  private lastFingerY: number = 0;
  private pendingCommit: boolean = false;
  private selfWinX: number = 0;
  private selfWinY: number = 0;
  // ── 菜单命中矩形按槽登记 (Android FloatOccurrence.kt:171-192 popup*Bounds) ──
  // 横排整条一枚, 末列竖排上下两枚各一槽; 布局回调直写, 空档判定读同一状态。
  private popupRowRect: FloatPoint | null = null;
  private popupEditRect: FloatPoint | null = null;
  private popupDeleteRect: FloatPoint | null = null;
  // 胶囊实测宽 (onAreaChange 回填; 0 = 未测, 用 90vp 估值定位, 测后一帧内收敛)
  private popupEditW: number = 0;
  private popupDeleteW: number = 0;

  /** popupBoundsList — 非空槽集合 (kt:177-178) */
  private popupRects(): FloatPoint[] {
    const out: FloatPoint[] = [];
    if (this.popupRowRect !== null) {
      out.push(this.popupRowRect);
    }
    if (this.popupEditRect !== null) {
      out.push(this.popupEditRect);
    }
    if (this.popupDeleteRect !== null) {
      out.push(this.popupDeleteRect);
    }
    return out;
  }

  /** clearPopupBounds — lift/dismiss 同点清空 (kt:280/293) */
  private clearPopupRects(): void {
    this.popupRowRect = null;
    this.popupEditRect = null;
    this.popupDeleteRect = null;
    this.popupEditW = 0;
    this.popupDeleteW = 0;
  }

  private onExternalChange(_propName: string): void {
    // 翻周/外部刷新: 拖拽中的弹回, 浮起中的直接收层 (Android dismiss 口径)
    // 边缘驻留翻页引发的 week 变更不算外部变更 — Android 语义是浮层随翻页整体换宿主
    // (CourseTableView.kt:896-898), 这里抑制一次清层, 否则驻留刚翻页就把自己拖的卡清掉。
    if (this.edgeBumping) {
      this.edgeBumping = false;
      return;
    }
    if (this.pendingCommit) {
      this.pendingCommit = false;
    }
    if (this.lifted !== null) {
      this.clearFloat();
    }
  }

  private clearFloat(): void {
    this.stopEdgeDriver();
    this.lifted = null;
    this.dragging = false;
    this.snapCell = null;
    this.pendingCommit = false;
    this.clearPopupRects();
  }

  // ── 几何 ──
  // ── 边缘翻页驱动器 (Android CourseTableView.kt:855-908 LaunchedEffect 1:1) ──
  // 拖拽期 50ms 轮询自当前卡位推导方向并累计驻留, 手指静止压边同样计时;
  // 驻留满 500ms 翻一页, 压住不放每满一驻留再翻一页 (kt:897-900 通性修正)。
  private startEdgeDriver(): void {
    this.stopEdgeDriver();
    if (this.onEdgePageBump === undefined || this.maxWeek <= 0) {
      return;
    }
    this.edgeHeld = 0;
    this.edgeElapsed = 0;
    this.edgeDir = 0;
    this.edgeBlocked = 0;
    this.peekProgress = 0;
    this.edgePointerValid = false;
    this.edgeTimer = setInterval((): void => {
      this.edgeTick();
    }, FLOAT_EDGE_DWELL_STEP_MS);
  }

  private stopEdgeDriver(): void {
    if (this.edgeTimer >= 0) {
      clearInterval(this.edgeTimer);
      this.edgeTimer = -1;
    }
    this.edgeDir = 0;
    this.edgeBlocked = 0;
    this.peekProgress = 0;
    this.edgeHeld = 0;
    this.edgeElapsed = 0;
    this.edgeBumping = false;
    this.edgePointerValid = false;
  }

  /** 每步 50ms: 方向判区 → 边界封锁/驻留计时 → 驻留满翻页 (kt:871-907 逐步对齐) */
  private edgeTick(): void {
    if (!this.dragging) {
      this.stopEdgeDriver();
      return;
    }
    const dir: number = this.currentFloatEdgeDirection();
    if (dir !== this.edgeHeld) {
      this.edgeHeld = dir;
      this.edgeElapsed = 0;
    }
    this.edgeDir = dir;
    if (dir === 0) {
      this.edgeBlocked = 0;
      this.peekProgress = 0;
      return;
    }
    const week: number = this.week;
    const atBoundary: boolean = (dir < 0 && week <= 1) || (dir > 0 && week >= this.maxWeek);
    this.edgeBlocked = atBoundary ? dir : 0;
    if (atBoundary) {
      // 学期边界: 无计时, peek 静止示形, 放手弹回 (kt:886-891)
      this.peekProgress = 1;
      return;
    }
    this.edgeElapsed += FLOAT_EDGE_DWELL_STEP_MS;
    this.peekProgress = clampNum(this.edgeElapsed / FLOAT_EDGE_DWELL_MS, 0, 1);
    if (this.edgeElapsed >= FLOAT_EDGE_DWELL_MS) {
      this.edgeBumping = true;
      this.edgeElapsed = 0;
      this.edgeHeld = 0;
      this.peekProgress = 0;
      const cb: ((dir: number) => void) | undefined = this.onEdgePageBump;
      if (cb !== undefined) {
        cb(dir);
      }
    }
  }

  /** 边缘方向判区 (Android FloatDragGeometry.kt:31 floatEdgeDirection 1:1) */
  private currentFloatEdgeDirection(): number {
    const centerX: number = this.floatX + this.floatW / 2;
    const originCx: number = this.originX + this.floatW / 2;
    if (Math.abs(centerX - originCx) < FLOAT_EDGE_SLOP_DP) {
      return 0;
    }
    const pointerX: number = this.edgePointerValid ? this.lastFingerX - this.selfWinX : centerX;
    const width: number = this.gridW;
    if (Math.min(pointerX, centerX) < FLOAT_EDGE_ZONE_DP) {
      return -1;
    }
    if (Math.max(pointerX, centerX) > width - FLOAT_EDGE_ZONE_DP) {
      return 1;
    }
    return 0;
  }

  private maxNode(): number {
    return this.slots.length > 0 ? this.slots[this.slots.length - 1].node : 12;
  }

  /** 取当前页真实几何, 顺带把滚动偏移对齐到网格实际值 */
  private liveMetrics(): FloatGridMetrics | null {
    const read: (() => FloatGridMetrics | null) | undefined = this.gridMetrics;
    const m: FloatGridMetrics | null = read !== undefined ? read() : null;
    if (m === null || m.dayColW <= 0 || m.rowNodes.length === 0) {
      return null;
    }
    this.scrollHat = m.scrollY;
    return m;
  }

  private geo(): GridGeometry {
    return new GridGeometry(this.gridW, this.gridH, this.visibleDays.length,
      this.maxNode(), this.showDate, this.liveMetrics());
  }

  private lites(): CourseEntityLite[] {
    const out: CourseEntityLite[] = [];
    for (let i = 0; i < this.courses.length; i++) {
      const c: CourseEntity = this.courses[i];
      const l: CourseEntityLite = new CourseEntityLite();
      l.id = c.id;
      l.day = c.day;
      l.startNode = c.startNode;
      l.step = c.step;
      out.push(l);
    }
    return out;
  }

  private slotNodes(): number[] {
    const out: number[] = [];
    for (let i = 0; i < this.slots.length; i++) {
      out.push(this.slots[i].node);
    }
    return out;
  }

  /** 手指位置命中课程 (scrollHat 坐标系兜底判定) */
  private courseAtLocal(x: number, y: number): CourseEntity | null {
    const geo: GridGeometry = this.geo();
    for (let i = 0; i < this.courses.length; i++) {
      const c: CourseEntity = this.courses[i];
      const dayIdx: number = geo.dayIndexOf(c.day, this.visibleDays);
      if (dayIdx < 0) continue;
      const li: CourseEntityLite = new CourseEntityLite();
      li.id = c.id;
      li.day = c.day;
      li.startNode = c.startNode;
      li.step = c.step;
      if (!floatRectContains(geo.courseTopLeft(li, dayIdx, this.scrollHat), x, y)) continue;
      return c;
    }
    return null;
  }

  // ── 触摸簿记 (滚动偏移锚定 + 按下目标解析) ──
  private handleTouch(e: TouchEvent): void {
    if (!this.gestureEnabled) return;
    if (e.touches.length === 0) return;
    const t = e.touches[0];
    if (e.type === TouchType.Down) {
      this.downX = t.x;
      this.downY = t.y;
      this.lastTouchY = t.y;
      this.pressedCourse = null;
      this.pressedIsCell = false;
      this.pressedCellDay = 0;
      this.pressedCellNode = 0;
      // 浮起中的外部按下 → 收层 (Android dismissFloatOnOutsidePress 口径)
      if (this.lifted !== null && !this.dragging && !this.pendingCommit) {
        const insideFloat: boolean = this.downX >= this.floatX - 4
          && this.downX <= this.floatX + this.floatW + 4
          && this.downY >= this.floatY - 4
          && this.downY <= this.floatY + this.floatH + 4;
        // 菜单命中矩形逐槽判定 (kt:336 popupBoundsList.any):
        // 竖排两枚胶囊之间隔着整张卡, 单一包围盒会把卡侧空档误判成菜单。
        const insideMenu: boolean = floatRectsContain(this.popupRects(), this.downX, this.downY);
        if (!insideFloat && !insideMenu) {
          this.clearFloat();
          return;
        }
        // 按在浮卡/菜单上: 允许再次长按抓取或点按钮, 不重算按下目标
        return;
      }
      if (this.pendingCommit) return;
      this.resolvePressTarget(e);
    } else if (e.type === TouchType.Move) {
      // 未被本层认领的移动 = 用户滚动网格: 内容随手指导, 偏移取反向增量
      if (this.lifted === null && !this.dragging && !this.pendingCommit) {
        const dy: number = t.y - this.lastTouchY;
        let next: number = this.scrollHat - dy;
        const cap: number = this.geo().maxScroll();
        if (next < 0) next = 0;
        if (next > cap) next = cap;
        this.scrollHat = next;
      }
      this.lastTouchY = t.y;
    }
  }

  /** 按下目标解析: 课程 / 空格 / 忽略 (表头、节次列) */
  private resolvePressTarget(e: TouchEvent): void {
    const geo: GridGeometry = this.geo();
    if (this.gridW <= 0 || this.gridH <= 0) return;
    // 1) 触摸目标矩形匹配 (权威: 锚定滚动偏移)
    let targetTop: number = -1;
    let targetLeft: number = -1;
    let targetW: number = 0;
    let targetH: number = 0;
    const area: Area | undefined = e.target.area;
    // 真实几何可用时手指坐标即可准确命中, 不必由触摸目标反推滚动偏移
    if (area !== undefined && this.liveMetrics() === null) {
      const gp: Position = area.globalPosition;
      targetTop = numOr0(gp.y as number) - this.selfWinY;
      targetLeft = numOr0(gp.x as number) - this.selfWinX;
      targetW = numOr0(area.width as number);
      targetH = numOr0(area.height as number);
    }
    if (targetTop >= 0) {
      const match: FloatTargetMatch = matchCourseByTargetRect(
        geo, this.lites(), this.visibleDays, targetTop, targetLeft, targetW, targetH, this.scrollHat);
      if (match.courseId >= 0) {
        const found: CourseEntity | undefined = this.findById(match.courseId);
        if (found !== undefined) {
          this.pressedCourse = found;
          this.scrollHat = match.scrollOffset;
          const li: CourseEntityLite = new CourseEntityLite();
          li.id = found.id;
          li.day = found.day;
          li.startNode = found.startNode;
          li.step = found.step;
          const dayIdx: number = geo.dayIndexOf(found.day, this.visibleDays);
          if (dayIdx >= 0) {
            const rect: FloatPoint = geo.courseTopLeft(li, dayIdx, this.scrollHat);
            this.grabOffX = clampNum(this.downX - rect.x, 0, rect.w);
            this.grabOffY = clampNum(this.downY - rect.y, 0, rect.h);
          }
          return;
        }
      }
    }
    // 2) 手指位置兜底命中课程 (target 矩形不可靠时, 偏移保持原估)
    const fingerCourse: CourseEntity | null = this.courseAtLocal(this.downX, this.downY);
    if (fingerCourse !== null) {
      this.pressedCourse = fingerCourse;
      const li: CourseEntityLite = new CourseEntityLite();
      li.id = fingerCourse.id;
      li.day = fingerCourse.day;
      li.startNode = fingerCourse.startNode;
      li.step = fingerCourse.step;
      const dayIdx: number = geo.dayIndexOf(fingerCourse.day, this.visibleDays);
      if (dayIdx >= 0) {
        const rect: FloatPoint = geo.courseTopLeft(li, dayIdx, this.scrollHat);
        this.grabOffX = clampNum(this.downX - rect.x, 0, rect.w);
        this.grabOffY = clampNum(this.downY - rect.y, 0, rect.h);
      }
      return;
    }
    // 3) 空格: 先背景行匹配锚定偏移, 再算格子
    if (!geo.insideDayCols(this.downX)) return;
    const dayIdx2: number = geo.dayIndexAtX(this.downX);
    if (targetTop >= 0) {
      const colLeft: number = geo.dayColLeft(dayIdx2);
      const colW: number = geo.dayColW();
      const rowMatch: FloatTargetMatch = matchRowByTargetRect(
        geo, this.slotNodes(), targetTop, targetLeft, targetW, targetH, colLeft, colW, this.scrollHat);
      if (rowMatch.rowNode > 0) {
        this.scrollHat = rowMatch.scrollOffset;
        this.pressedCellNode = rowMatch.rowNode;
      }
    }
    if (this.pressedCellNode <= 0) {
      this.pressedCellNode = geo.nodeAtContentY(this.downY - geo.gridTop() + this.scrollHat);
    }
    this.pressedCellDay = this.visibleDays[dayIdx2];
    this.pressedIsCell = true;
  }

  private findById(id: number): CourseEntity | undefined {
    for (let i = 0; i < this.courses.length; i++) {
      if (this.courses[i].id === id) return this.courses[i];
    }
    return undefined;
  }

  // ── 长按: 浮起或快捷加课 ──
  private onLongPress(): void {
    if (!this.gestureEnabled || this.pendingCommit) return;
    if (this.pressedCourse !== null) {
      const geo: GridGeometry = this.geo();
      const dayIdx: number = geo.dayIndexOf(this.pressedCourse.day, this.visibleDays);
      if (dayIdx < 0 || this.gridW <= 0) return;
      const li: CourseEntityLite = new CourseEntityLite();
      li.id = this.pressedCourse.id;
      li.day = this.pressedCourse.day;
      li.startNode = this.pressedCourse.startNode;
      li.step = this.pressedCourse.step;
      const rect: FloatPoint = geo.courseTopLeft(li, dayIdx, this.scrollHat);
      this.originX = rect.x;
      this.originY = rect.y;
      this.floatW = rect.w;
      this.floatH = rect.h;
      this.floatX = rect.x;
      this.floatY = rect.y;
      this.snapCell = null;
      this.dragging = false;
      this.originWeek = this.week;
      this.lifted = this.pressedCourse;
      this.clearPopupRects();
    } else if (this.pressedIsCell && this.onQuickAddAt) {
      if (this.pressedCellNode >= 1 && this.pressedCellDay >= 1) {
        this.onQuickAddAt(this.pressedCellDay, this.pressedCellNode);
      }
    }
  }

  /** 浮起那一刻的周; 拖到边缘翻页后, 被拖的那一次课仍属于这一周 */
  private originWeek: number = 1;

  // ── 拖拽 ──
  private onPanStart(e: GestureEvent): void {
    if (this.lifted === null || this.pendingCommit) return;
    this.dragging = true;
    this.snapCell = null;
    if (e.fingerList.length > 0) {
      this.lastFingerX = e.fingerList[0].globalX;
      this.lastFingerY = e.fingerList[0].globalY;
    }
    // 边缘翻页驱动器起表 (Android LaunchedEffect(floatState.dragging, ...) 口径)
    this.startEdgeDriver();
    // 起表会清掉指针有效位, 所以放在起表之后置位
    this.edgePointerValid = e.fingerList.length > 0;
  }

  private onPanUpdate(e: GestureEvent): void {
    if (!this.dragging || this.lifted === null) return;
    if (e.fingerList.length === 0) return;
    const fx: number = e.fingerList[0].globalX;
    const fy: number = e.fingerList[0].globalY;
    const dx: number = fx - this.lastFingerX;
    const dy: number = fy - this.lastFingerY;
    this.lastFingerX = fx;
    this.lastFingerY = fy;
    this.floatX += dx;
    this.floatY += dy;
    this.projectSnap();
  }

  private onPanEnd(): void {
    if (this.dragging) {
      this.finishDrag();
    }
  }

  /** 吸附投影 (Android applyFloatSnap 口径): 合法 → 卡随投影走 (磁吸); 非法 → 跟手 */
  private projectSnap(): void {
    const lifted: CourseEntity | null = this.lifted;
    if (lifted === null) return;
    const geo: GridGeometry = this.geo();
    const steps: number = geo.clampedSteps(lifted.startNode, lifted.step);
    const cardTopContentY: number = this.floatY - geo.gridTop() + this.scrollHat;
    const dayIdx: number = geo.dayIndexAtX(this.floatX + this.floatW / 2);
    const cell: FloatDropCell | null = snapDropTarget(
      geo, this.lites(), lifted.id, this.visibleDays, dayIdx, cardTopContentY, steps);
    const same: boolean = cell !== null && this.snapCell !== null
      && cell.dayIndex === this.snapCell.dayIndex && cell.node === this.snapCell.node;
    if (cell !== null && !same) {
      this.getUIContext().animateTo({ duration: 150, curve: Curve.EaseOut }, (): void => {
        this.snapCell = cell;
      });
    } else if (cell === null && this.snapCell !== null) {
      // 退回跟手位不带动画 (Android snap() 口径)
      this.snapCell = null;
    }
  }

  /** 松手: 原位收层 / 合法提交 / 非法弹回 (Android commitFloatDrop 口径) */
  private finishDrag(): void {
    const lifted: CourseEntity | null = this.lifted;
    if (lifted === null) {
      this.dragging = false;
      return;
    }
    this.dragging = false;
    // 边缘指示立即清形 (Android kt:838-842 commitFloatDrop 口径):
    // 防松手后驱动器继续驻留计时/翻页
    this.stopEdgeDriver();
    // 与最后一帧同口径重算投影 (所见即所得)
    const geo: GridGeometry = this.geo();
    const steps: number = geo.clampedSteps(lifted.startNode, lifted.step);
    const cardTopContentY: number = this.floatY - geo.gridTop() + this.scrollHat;
    const dayIdx: number = geo.dayIndexAtX(this.floatX + this.floatW / 2);
    const cell: FloatDropCell | null = snapDropTarget(
      geo, this.lites(), lifted.id, this.visibleDays, dayIdx, cardTopContentY, steps);
    if (cell === null) {
      this.bounceBack();
      return;
    }
    const dayNumber: number = this.visibleDays[cell.dayIndex];
    // 原位松手: 不写库不弹回, 直接收层 (Android geometryChanged 判定口径)
    if (this.week === this.originWeek && dayNumber === lifted.day && cell.node === lifted.startNode && lifted.step === steps) {
      this.clearFloat();
      return;
    }
    const cb: MoveCallback | undefined = this.onCommitMove;
    if (cb === undefined) {
      this.bounceBack();
      return;
    }
    this.pendingCommit = true;
    cb(lifted, dayNumber, cell.node, steps, this.week, this.originWeek, (saved: boolean): void => {
      this.pendingCommit = false;
      if (saved) {
        this.clearFloat();
      } else if (this.lifted !== null) {
        this.bounceBack();
      }
    });
  }

  /** 弹回原位 (Android springFloatBack 口径) */
  private bounceBack(): void {
    const ox: number = this.originX;
    const oy: number = this.originY;
    this.snapCell = null;
    this.getUIContext().animateTo({
      duration: 250,
      curve: Curve.EaseInOut,
      onFinish: (): void => {
        if (!this.dragging && this.snapCell === null) {
          this.clearFloat();
        }
      }
    }, (): void => {
      this.floatX = ox;
      this.floatY = oy;
    });
  }

  // ── 渲染取色 (与 CardsGridView 同源) ──
  private persistedHueOf(course: CourseEntity): number | null {
    const version: number = this.hueVersion;
    if (version < 0) return null;
    if (this.courseColorMode === COURSE_COLOR_MODE_CLASSIC) return null;
    return CourseHueStore.hueFor(course.groupId);
  }

  private groupRowsOf(course: CourseEntity): CourseEntity[] {
    return this.courses.filter((c: CourseEntity): boolean => c.groupId === course.groupId);
  }

  private courseBg(course: CourseEntity): string {
    const neutral: string = colors(this.isDark).secondaryContainer;
    return pickCourseColorWithGroupRows(
      course, this.groupRowsOf(course), this.isDark,
      this.courseColorless, neutral, this.persistedHueOf(course));
  }

  private courseFg(course: CourseEntity): string {
    return textColorOnHex(this.courseBg(course), this.isDark, colors(this.isDark).onSurface);
  }

  /** '#RRGGBB' → '#AARRGGBB' (ArkUI 色串 alpha 在前) */
  private withAlpha(hex: string, alpha: string): string {
    if (hex.length === 7) {
      return '#' + alpha + hex.substring(1);
    }
    return hex;
  }

  private floatName(): string {
    const c: CourseEntity | null = this.lifted;
    if (c === null) {
      return '';
    }
    return courseDisplayName(c, this.useAlias);
  }

  private floatBg(): string {
    const c: CourseEntity | null = this.lifted;
    if (c === null) {
      return colors(this.isDark).surface;
    }
    return this.courseBg(c);
  }

  private floatFg(): string {
    const c: CourseEntity | null = this.lifted;
    if (c === null) {
      return colors(this.isDark).onSurface;
    }
    return this.courseFg(c);
  }

  private floatStepLabel(): string {
    const c: CourseEntity | null = this.lifted;
    if (c === null || c.step <= 1) {
      return '';
    }
    const end: number = c.startNode + c.step - 1;
    return this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.course_period_range').id, c.startNode, end);
  }

  private actionPopupX(): number {
    const popupWidth: number = 180;
    return clampNum(this.floatX + this.floatW / 2 - popupWidth / 2, 0, Math.max(0, this.gridW - popupWidth));
  }

  /**
   * 末列竖排判据 — Android CourseTableView.kt:1492 menuStackedEdge 1:1:
   * 只看课程所在日 = 本周可见列最右一列; 不随浮起后的位置变化扩展边界。
   */
  private menuStackedEdge(): boolean {
    const c: CourseEntity | null = this.lifted;
    if (c === null) {
      return false;
    }
    return floatMenuStackedEdge(c.day, this.visibleDays);
  }

  /** 横排菜单可见性 — 末列改竖排, 其余列保持完整横向双按钮 (kt:1503-1517 else 分支) */
  private menuRowVisibility(): Visibility {
    return this.menuStackedEdge() ? Visibility.None : Visibility.Visible;
  }

  /** 竖排骨架顶 (wrapper y) — floatOverlayPlacement stackedPopup: 卡顶 - 36 钳 0 */
  private stackedFrameTop(): number {
    return floatStackedPopupFrame(this.floatY, this.floatH, FLOAT_POPUP_OFFSET).y;
  }

  /** 竖排骨架高 = 卡高 + 2×36 (kt FloatDragGeometry.kt:97-98) */
  private stackedFrameH(): number {
    return floatStackedPopupFrame(this.floatY, this.floatH, FLOAT_POPUP_OFFSET).h;
  }

  /** 胶囊水平中心 = 卡中心 (SpaceBetween + CenterHorizontally), 左缘按实测宽回折 */
  private capsuleX(width: number): number {
    const w: number = width > 0 ? width : 90;
    return this.floatX + this.floatW / 2 - w / 2;
  }

  /** 「删除本次」胶囊贴骨架底端 (SpaceBetween 下锚), 胶囊高 32 (labelLarge 16 + 8×2) */
  private stackedDeleteY(): number {
    return this.stackedFrameTop() + this.stackedFrameH() - FLOAT_STACKED_CAPSULE_H;
  }

  /** 布局回调直写命中槽 — 横排整条 (kt:594-599: 写 row 槽前清竖排两槽) */
  private registerRowRect(x: number, y: number, area: Area): void {
    this.popupEditRect = null;
    this.popupDeleteRect = null;
    const r: FloatPoint = new FloatPoint();
    r.x = x;
    r.y = y;
    r.w = numOr0(area.width as number);
    r.h = numOr0(area.height as number);
    this.popupRowRect = r;
  }

  /** 布局回调直写竖排上/下胶囊槽 (kt:577/586 onGloballyPositioned) */
  private registerCapsuleRect(edit: boolean, x: number, y: number, area: Area): void {
    this.popupRowRect = null;
    const r: FloatPoint = new FloatPoint();
    r.x = x;
    r.y = y;
    r.w = numOr0(area.width as number);
    r.h = numOr0(area.height as number);
    if (edit) {
      this.popupEditRect = r;
    } else {
      this.popupDeleteRect = r;
    }
  }

  /** 浮卡的渲染位置 (吸附时取投影位, 否则跟手位) */
  private renderX(): number {
    if (this.snapCell !== null) {
      const geo: GridGeometry = this.geo();
      return geo.dayColLeft(this.snapCell.dayIndex) + geo.dayColW() * FLOAT_CARD_INSET_RATIO;
    }
    return this.floatX;
  }

  private renderY(): number {
    if (this.snapCell !== null) {
      const geo: GridGeometry = this.geo();
      return geo.rowTopVp(this.snapCell.node, this.scrollHat);
    }
    return this.floatY;
  }

  /** 浮起与收层时更新返回键登记; 等待确认落库期间吃掉返回键但不收层, 由确认结果收尾 */
  private syncBackLayers(): void {
    syncBackLayer(this, 'float', this.lifted !== null, (): void => {
      if (!this.pendingCommit) {
        this.clearFloat();
      }
    });
  }

  aboutToDisappear(): void {
    releaseBackLayers(this);
    this.stopEdgeDriver();
    if (this.onLiftChannelReady) {
      this.onLiftChannelReady(null);
    }
  }

  aboutToAppear(): void {
    if (this.onLiftChannelReady) {
      this.onLiftChannelReady((course: CourseEntity): void => { this.liftExternal(course); });
    }
  }

  /** 外部浮起 — kt liftCourse: 按课实体几何浮起 (整格口径), quickAdd 收层, 不依赖按下簿记 */
  private liftExternal(course: CourseEntity): void {
    if (!this.gestureEnabled || this.pendingCommit || this.lifted !== null) return;
    const geo: GridGeometry = this.geo();
    const dayIdx: number = geo.dayIndexOf(course.day, this.visibleDays);
    if (dayIdx < 0 || this.gridW <= 0) return;
    const li: CourseEntityLite = new CourseEntityLite();
    li.id = course.id;
    li.day = course.day;
    li.startNode = course.startNode;
    li.step = course.step;
    const rect: FloatPoint = geo.courseTopLeft(li, dayIdx, this.scrollHat);
    this.originX = rect.x;
    this.originY = rect.y;
    this.floatW = rect.w;
    this.floatH = rect.h;
    this.floatX = rect.x;
    this.floatY = rect.y;
    this.snapCell = null;
    this.dragging = false;
    this.originWeek = this.week;
    this.lifted = course;
    this.clearPopupRects();
  }

  build() {
    Stack() {
      // 内容 (Swiper)
      this.content();

      // ── 拖拽视觉层 ──
      if (this.gestureEnabled && this.lifted !== null) {
        // 原格压暗 (Android dragDimmed 口径)
        // Theme.kt:400 dragDim=0.38 (M3 disabled-content 档); CourseTableView.kt:1759
        // 原占位卡保留课程配色仅 graphicsLayer alpha=0.38。鸿蒙用 surface 蒙层等效:
        // 蒙层 alpha = 1 - 0.38 = 0.62。旧 0.55 无 Android 出处。
        // 翻到别的周后原格不在当前页, 不再压暗
        if (this.dragging && this.week === this.originWeek) {
          Column()
            .width(this.floatW)
            .height(this.floatH)
            .backgroundColor(colors(this.isDark).surface)
            .opacity(0.62)
            .borderRadius(12)
            .position({ x: this.originX, y: this.originY });
        }
        // 落点高亮
        // Android 无独立虚线高亮层 — 磁吸浮卡本身即落点投影 (CourseTableView.kt:704-757
        // applyFloatSnap), 浮卡圆角 CourseTableView.kt:1735 = 12dp。鸿蒙高亮为浮卡外扩
        // 4dp 描边盒, 同心圆角 = 12 + 4 = 16; 旧 14 与两者都不对齐。
        if (this.dragging && this.snapCell !== null) {
          Column()
            .width(this.floatW + 8)
            .height(this.floatH + 8)
            .backgroundColor(this.withAlpha(colors(this.isDark).primary, '29'))
            .borderRadius(16)
            .border({ width: 1.5, color: colors(this.isDark).primary, style: BorderStyle.Dashed })
            .position({ x: this.renderX() - 4, y: this.renderY() - 4 });
        }
        // ── 边缘翻页预览条 (Android CourseTableView.kt:1469/1477 FloatEdgePeek) ──
        if (this.dragging && (this.edgeDir < 0 || this.edgeBlocked < 0)) {
          Stack() {
            FloatEdgePeek({
              dir: -1,
              progress: this.peekProgress,
              weekLabel: this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.schedule_week_prefix').id, clampNum(this.week - 1, 1, this.maxWeek)),
              blocked: this.edgeBlocked === -1,
              peekScale: 1,
              isDark: this.isDark
            });
          }
          .width(56)
          .height('100%')
          .position({ x: 0, y: 0 });
        }
        if (this.dragging && (this.edgeDir > 0 || this.edgeBlocked > 0)) {
          Stack() {
            FloatEdgePeek({
              dir: 1,
              progress: this.peekProgress,
              weekLabel: this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.schedule_week_prefix').id, clampNum(this.week + 1, 1, this.maxWeek)),
              blocked: this.edgeBlocked === 1,
              peekScale: 1,
              isDark: this.isDark
            });
          }
          .width(56)
          .height('100%')
          .position({ x: Math.max(0, this.gridW - 56), y: 0 });
        }
        // 捕获层: 浮起中拦截底层点击; 拖拽中纯拦截
        Column()
          .width('100%')
          .height('100%')
          .onClick((): void => {
            if (!this.dragging && !this.pendingCommit) {
              this.clearFloat();
            }
          });
        if (!this.dragging && !this.pendingCommit) {
          Row() {
            Text($r('app.string.occurrence_adjust'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).primary)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .onClick((): void => {
                const course: CourseEntity | null = this.lifted;
                if (course !== null && this.onOccurrenceEdit !== undefined) {
                  this.clearFloat();
                  this.onOccurrenceEdit(course, this.originWeek);
                }
              });
            Column().width(1).height(20).backgroundColor(colors(this.isDark).outlineVariant);
            Text($r('app.string.occurrence_delete'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).error)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .onClick((): void => {
                const course: CourseEntity | null = this.lifted;
                if (course !== null && this.onOccurrenceDelete !== undefined) {
                  this.clearFloat();
                  this.onOccurrenceDelete(course, this.originWeek);
                }
              });
          }
          .constraintSize({ minWidth: 180 })
          .height(40)
          .justifyContent(FlexAlign.Center)
          .visibility(this.menuRowVisibility())
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .borderRadius(10)
          .border({ width: 1, color: colors(this.isDark).outlineVariant })
          .shadow({ radius: 8, color: '#33000000', offsetX: 0, offsetY: 3 })
          // kt CourseTableView.kt:1493-1496: glass = glassMenuEnter/Exit(origin .5,1),
          // classic = sleepyPopupEnter + 无退场
          .transition(courseMenuTransition(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
          .position({ x: this.actionPopupX(), y: Math.max(0, this.floatY - FLOAT_POPUP_OFFSET - 4) })
          .onAreaChange((_oldArea: Area, newArea: Area): void => {
            this.registerRowRect(this.actionPopupX(), Math.max(0, this.floatY - FLOAT_POPUP_OFFSET - 4), newArea);
          });
        }
        // ── 末列竖排 (Android FloatOccurrence.kt:564-590 stackedEdgeColumn 分支) ──
        // 外层只当定位骨架 (高 = 卡高 + 2×36), 两枚独立胶囊贴上下两端、各自居中,
        // 「调整本次」挂卡顶、「删除本次」挂卡底, 命中矩形分别登记。
        if (!this.dragging && !this.pendingCommit && this.menuStackedEdge()) {
          Text($r('app.string.occurrence_adjust'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).primary)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(10)
            .border({ width: 1, color: colors(this.isDark).outlineVariant })
            .shadow({ radius: 8, color: '#33000000', offsetX: 0, offsetY: 3 })
            .height(FLOAT_STACKED_CAPSULE_H)
            .transition(courseMenuTransition(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .position({ x: this.capsuleX(this.popupEditW), y: this.stackedFrameTop() })
            .onAreaChange((_oldArea: Area, newArea: Area): void => {
              this.popupEditW = numOr0(newArea.width as number);
              this.registerCapsuleRect(true, this.capsuleX(this.popupEditW), this.stackedFrameTop(), newArea);
            })
            .onClick((): void => {
              const course: CourseEntity | null = this.lifted;
              if (course !== null && this.onOccurrenceEdit !== undefined) {
                this.clearFloat();
                this.onOccurrenceEdit(course, this.originWeek);
              }
            });
          Text($r('app.string.occurrence_delete'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).error)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(10)
            .border({ width: 1, color: colors(this.isDark).outlineVariant })
            .shadow({ radius: 8, color: '#33000000', offsetX: 0, offsetY: 3 })
            .height(FLOAT_STACKED_CAPSULE_H)
            .transition(courseMenuTransition(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .position({ x: this.capsuleX(this.popupDeleteW), y: this.stackedDeleteY() })
            .onAreaChange((_oldArea: Area, newArea: Area): void => {
              this.popupDeleteW = numOr0(newArea.width as number);
              this.registerCapsuleRect(false, this.capsuleX(this.popupDeleteW), this.stackedDeleteY(), newArea);
            })
            .onClick((): void => {
              const course: CourseEntity | null = this.lifted;
              if (course !== null && this.onOccurrenceDelete !== undefined) {
                this.clearFloat();
                this.onOccurrenceDelete(course, this.originWeek);
              }
            });
        }
        // 跟手浮卡 (Android FloatingOccurrenceCard 观感: 阴影 + 原卡配色)
        Column() {
          Text(this.floatName())
            .fontSize(10)
            .lineHeight(13)
            .letterSpacing(0.5)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .fontColor(this.floatFg())
            .maxLines(6)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
          if (this.floatStepLabel() !== '') {
            Text(this.floatStepLabel())
              .fontSize(9)
              .fontColor(this.floatFg())
              .opacity(0.65)
              .maxLines(1);
          }
        }
        .width(this.floatW)
        .height(this.floatH)
        .padding(4)
        .borderRadius(12)
        .backgroundColor(this.floatBg())
        .border({ width: 0.5, color: this.withAlpha(colors(this.isDark).outline, '40') })
        .shadow({ radius: 12, color: '#33000000', offsetX: 0, offsetY: 4 })
        .alignItems(HorizontalAlign.Start)
        .position({ x: this.renderX(), y: this.renderY() });
      }
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      this.gridW = numOr0(newArea.width as number);
      this.gridH = numOr0(newArea.height as number);
      this.selfWinX = numOr0(newArea.globalPosition.x as number);
      this.selfWinY = numOr0(newArea.globalPosition.y as number);
    })
    .onTouch((e: TouchEvent): void => {
      this.handleTouch(e);
    })
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        LongPressGesture({ fingers: 1, repeat: false, duration: 500 })
          .onAction((): void => {
            this.onLongPress();
          }),
        PanGesture({ fingers: 1, direction: PanDirection.All, distance: 5 })
          .onActionStart((e: GestureEvent): void => {
            this.onPanStart(e);
          })
          .onActionUpdate((e: GestureEvent): void => {
            this.onPanUpdate(e);
          })
          .onActionEnd((): void => {
            this.onPanEnd();
          })
          .onActionCancel((): void => {
            this.onPanEnd();
          })
      )
    );
  }
}

import { Context } from '@kit.AbilityKit';
import { CourseEntity, TimeSlotRow, pickCourseColorWithGroupRows } from '../model/ScheduleData';
import { SleepyTypography, colors } from '../theme/Theme';
import { SettingsLayout } from './SettingsLayout';
import { courseTimeParts } from '../utils/TimeTableUtils';
import { DateUtils } from '../utils/DateUtils';
import { CourseHueStore, STORAGE_KEY_COURSE_HUE_VERSION, COURSE_COLOR_MODE_CLASSIC, textColorOnHex } from '../utils/CourseColorUtil';
import { courseDisplayName } from '../utils/CourseDisplayUtil';
import {
  STORAGE_KEY_COURSE_COLORLESS, STORAGE_KEY_COURSE_COLOR_MODE, STORAGE_KEY_COURSE_COLOR_SEED,
  STORAGE_KEY_GRID_USE_ALIAS, STORAGE_KEY_WEEK_USE_ALIAS, STORAGE_KEY_HOLIDAY_TRANSFERS,
  STORAGE_KEY_HOLIDAY_GREY_HOLIDAY, STORAGE_KEY_HOLIDAY_GREY_WEEKEND,
  STORAGE_KEY_HOLIDAY_IGNORE_WORKDAY, STORAGE_KEY_HOLIDAY_STYLE,
  STORAGE_KEY_CONFLICT_TOP_VERSION, STORAGE_KEY_CONFLICT_TOP_LAST
} from '../utils/AppPrefs';
import {
  STORAGE_KEY_GRID_SCALE, STORAGE_KEY_WEEK_SCALE, STORAGE_KEY_GRID_CORNER_RATIO,
  STORAGE_KEY_GRID_SUB_INFO, STORAGE_KEY_GRID_ADAPTIVE_HEIGHT, STORAGE_KEY_GRID_PINCH_ZOOM,
  STORAGE_KEY_GRID_SHOW_SEPARATORS, STORAGE_KEY_GRID_LONG_BREAK_SPACING, STORAGE_KEY_GRID_ROW_SCALE,
  STORAGE_KEY_WEEK_TWO_COLUMN, STORAGE_KEY_WEEK_TWO_COLUMN_MODE, STORAGE_KEY_WEEK_HIDE_EMPTY_DAYS,
  GRID_SUB_INFO_ROOM, GRID_SUB_INFO_TEACHER, GRID_SUB_INFO_NONE,
  TWO_COLUMN_MODE_DAYS, TWO_COLUMN_MODE_BALANCE,
  setGridRowScale
} from '../utils/ScheduleDisplayPrefs';
import {
  greyDaysForTableWeek, greyedBackground, greyedForeground, withAlpha
} from '../utils/HolidayGrey';
import {
  TimetableViewportPolicy, VisibleSlots, PinchAnchor,
  MIN_ROW_DP, MAX_ROW_DP, parseEveningStart, getGridEveningStart,
  STORAGE_KEY_GRID_EVENING_START, STORAGE_KEY_GRID_AUTO_HIDE_EMPTY_EVENING,
  capturePinchAnchor, pinchTargetScrollPx, ROW_GAP_DP
} from '../utils/TimetableViewportPolicy';
import {
  weekBadgeText, weekLaneHidesSide, weekLaneScale, weekLaneWidth, weekStripCellInner, weekStripMinHeight,
} from '../utils/WeekViewGeometry';
import { MealBreakDetector } from '../utils/MealBreakDetector';
import { Span, verticalSegments } from '../utils/GridSeparatorGeometry';
import { STORAGE_KEY_PERIOD_HEADER_STYLE,
  STORAGE_KEY_PERIOD_HEADER_LAYOUT, STORAGE_KEY_PERIOD_HEADER_HANGING,
  STORAGE_KEY_PERIOD_HEADER_SHOW_X, STORAGE_KEY_PERIOD_HEADER_HIDE_TIME,
  STORAGE_KEY_PERIOD_HEADER_TIME_ALIGNMENT, STORAGE_KEY_PERIOD_HEADER_FONT_SCALE,
  STORAGE_KEY_PERIOD_HEADER_WIDTH_SCALE } from '../utils/PeriodHeaderFormatter';
import { localizedText } from '../utils/LocalizedText';
import { HeaderSlotInput, HeaderMeasureFn, LegacyDashRowInk, LegacyDashColumn, LegacyDashColumnVertical,
  PeriodHeaderMetrics, PeriodHeaderPlacement, PeriodHeaderAdaptiveFont, HeaderRowConstraint,
  PERIOD_HEADER_CARD_PAD_DP, HEADER_BASE_LABEL_SP, HEADER_BASE_TIME_SP,
  HEADER_LABEL_WEIGHT, HEADER_TIME_WEIGHT, headerLabelFor,
  headerTimeFontSp, headerLabelFontSp, legacyRowInkFor, legacyDashColumnPx, legacyCenteredColumnPx,
  legacyColumnVerticalFit,
  solveColumnPlacement, solvePlacement, computeHeaderFont, headerFontForColumn,
  PeriodHeaderSizeResult, periodHeaderColumnSizeVp, resolveGridContentWidthVp } from '../utils/PeriodHeaderGeometry';
import { GridCardTextSpec, getGridCardText, STORAGE_KEY_GRID_CARD_TEXT_VERSION } from '../utils/GridCardTextSpec';
import { GridCardTextView } from './GridCardTextView';
import { GridPreviewEnvironment, publishGridPreviewEnvironment } from '../utils/GridPreviewEnvironment';
import {
  findClusters, ConflictCluster, pruneConflictDefaultTop, conflictClusterKeyOfCluster,
  weekLaneRows, WeekLaneRow, memberToLayerRep, overrideAwareLayerOrder
} from './ConflictLayout';
import { ConflictClusterCard, ConflictCoursePickerSheet } from './ConflictCards';
import { FloatGridMetrics } from './FloatDragGeometry';
import { QuickAddCapsule } from './QuickAddCapsule';
import { maxStandardNode, timeSlotsFor, TimeSlot, RenderRow, RenderSlotPlan, buildRenderSlotPlan,
  timeToFractionalRows, placeholderTextFits, placeholderExpandedWeight } from '../utils/TimeTableUtils';
import { getConflictDefaultTop, setConflictDefaultTop } from '../utils/AppPrefs';
import { releaseBackLayers, syncBackLayer } from '../utils/BackLayers';

// ─── Layout constants (mirror Android, all in vp) ────────
const HEAD_H: number = 52;
const SLOT_H: number = 52;
const GAP_H: number = 4;
const ROW_H: number = SLOT_H + GAP_H; // 56
// issue#8 行高三档的上下限 (对齐 Android TimetableViewportPolicy)
const ROW_MIN_DP: number = 36;
const ROW_MAX_DP: number = 96;
const ROW_FIT_MAX_DP: number = 56; // 自适应拟合上限 (Android DEFAULT_ROW_DP)
const BAND_DP: number = 24; // 长课间薄带宽 (×scale)
const PLACEHOLDER_TEXT_REQUIRED_DP: number = 19; // 占位行时间文字适配所需高度 (Android 同名常量)

/** 夹到 [min, max] — 对齐 Android coerceIn */
function clampF(v: number, min: number, max: number): number {
  if (v < min) return min;
  if (v > max) return max;
  return v;
}

/** 分隔线竖线段 — band 让位后竖线按段画 (Android GridSeparatorGeometry.Span 等价) */
class YSeg {
  y0: number = 0;
  y1: number = 0;
  constructor(y0: number, y1: number) {
    this.y0 = y0;
    this.y1 = y1;
  }
}

/** 周视图两栏拆分结果 — days=按天对半 / balance=按课程数贪心平衡 */
class DaysSplit {
  left: number[] = [];
  right: number[] = [];
}

/** 星期名 — day_names 资源 (day 1-7 对应下标 0-6), 越界返回空串 */
function dayName(ctx: Context, day: number): string {
  const names: string[] = ctx.resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
  return day >= 1 && day <= 7 && day - 1 < names.length ? names[day - 1] : '';
}

// ── 文案对齐 Android strings.xml (values/ 默认=zh) ──
// no_course: 无课 | course_count_format: %1$d 门
// 表头标签不再套 period_format_node — Android PeriodHeaderCellContent 直用 range/fullLabel
function courseCountLabel(ctx: Context, n: number): string {
  return ctx.resourceManager.getStringSync($r('app.string.course_count_format').id, n);
}
function periodRangeLabel(ctx: Context, a: number, b: number): string {
  return ctx.resourceManager.getStringSync($r('app.string.course_period_range').id, a, b);
}

/** 读屏描述: 卡片靠位置表达的星期与节次要念出来, 停课灰显要用文字说明 */
function courseSpokenText(ctx: Context, course: CourseEntity, day: number, name: string, greyed: boolean): string {
  const timed: boolean = course.ownTime && (course.startTime ?? '') !== '' && (course.endTime ?? '') !== '';
  const parts: string[] = [
    dayName(ctx, day),
    timed ? `${course.startTime}-${course.endTime}`
      : periodRangeLabel(ctx, course.startNode, course.startNode + course.step - 1),
    name,
    course.room ?? '',
    course.teacher ?? '',
    greyed ? ctx.resourceManager.getStringSync($r('app.string.course_a11y_day_off').id) : ''
  ];
  return parts.filter((part: string): boolean => part !== '').join(', ');
}

/** 日卡头部日期, 简体与安卓 DateUtils.shortDateChinese 同格式, 其他语言跟随资源 */
function shortDateChinese(date: Date): string {
  const month: number = date.getMonth() + 1;
  const day: number = date.getDate();
  return localizedText('month_day_format', `${month}月${day}日`, month, day);
}

/** dateOfWeek short label for a given visible-day; '' if unavailable */
function dateLabelForDay(startDate: string, week: number, day: number): string {
  if (!startDate) return '';
  try {
    const d: Date = DateUtils.dateOfWeek(startDate, week, day);
    return d ? DateUtils.shortDate(d) : '';
  } catch (_e) {
    return '';
  }
}

// =====================================================================================
//  CardsGridView — 网格视图 (Android CardsGridView)
//  架构: Stack 绝对定位卡片，Scroll 纵向滚动，节次栏与卡片同 Box 滚动同步
// =====================================================================================
/** 占位行在带位检测里的节号占位 */
const NO_NODE: number = -999999;

@Component
export struct CardsGridView {
  @Prop @Watch('onLayoutInput') courses: CourseEntity[] = [];
  /** 整学期课程: 晚间收起要看全学期有没有晚课, 只看本周会让行数随换周跳变 */
  @Prop @Watch('onLayoutInput') allCourses: CourseEntity[] = [];
  @Prop @Watch('onLayoutInput') slots: TimeSlotRow[] = [];
  @Prop @Watch('onLayoutInput') visibleDays: number[] = [1, 2, 3, 4, 5, 6, 7];
  @Prop showDate: boolean = false;
  @Prop startDate: string = '';
  @Prop currentWeek: number = 1;
  /** issue#44: 课表 id — 灰显豁免按该表调休映射判定 (Android weekGreyDays 的 tableId 同义) */
  @Prop tableId: number = -1;
  @Prop displayMode: string = 'node';
  @Prop @Watch('onLayoutInput') timeJson: string = '';
  @Prop isDark: boolean = false;
  /** 本页是否正在显示; 相邻周的页也常驻, 其弹层不该接返回键 */
  @Prop @Watch('syncBackLayers') pageActive: boolean = true;
  @Prop quickAddActive: boolean = false;
  @Prop quickAddDay: number = 1;
  @Prop quickAddStartNode: number = 1;
  @Prop quickAddEndNode: number = 1;
  onCourseClick?: (course: CourseEntity) => void;
  /** 长按课程 → 单次课编辑入口 (kt ScheduleScreen:438-446 onCourseLongClick;
   *  Cards 模式浮起由 ScheduleGridGestureLayer 手势层承担, 本回调服务冲突簇卡与两节簇) */
  onCourseLongClick?: (course: CourseEntity) => void;
  /** 长按冲突簇真卡 → 浮起拖拽 (kt:1212 floatAware liftCourse; 宿主接手势层浮起通道) */
  onCourseLift?: (course: CourseEntity) => void;
  /** 真实几何读取口: 出现时登记, 消失时以 active=false 注销 */
  onMetricsReady?: (read: () => FloatGridMetrics, active: boolean) => void;
  private readMetrics: () => FloatGridMetrics = (): FloatGridMetrics => this.gridMetrics();
  onQuickAddConfirm?: (day: number, startNode: number, step: number) => void;
  onQuickAddDismiss?: () => void;
  onQuickAddResize?: (top: boolean, node: number) => void;

  // ── 课程配色三档 (spec §5) — 与 Android CourseTableView 同源 ──
  /** issue#44 映射广播 — 设置页改映射后本视图重算灰显豁免 (键含版本号, 变更即重渲染) */
  @StorageProp(STORAGE_KEY_HOLIDAY_TRANSFERS) transfersVersion: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_MODE) courseColorMode: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_SEED) courseColorSeed: number = -1;
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  /** 持久色相快照版本号 — 快照变更时触发重渲染 (对齐 Android StateFlow 订阅) */
  @StorageProp(STORAGE_KEY_COURSE_HUE_VERSION) hueVersion: number = 0;
  /** 网格视图显示别名 — 对齐 Android AppPrefs.isGridUseAlias */
  @StorageProp(STORAGE_KEY_GRID_USE_ALIAS) useAlias: boolean = false;

  private maxNode(): number {
    const rows: TimeSlotRow[] = this.displayedRows();
    return rows.length > 0 ? rows[rows.length - 1].node : 12;
  }

  /** 持久色相 — CLASSIC 档或查无 → null (走 stableHue 老路径, 渲染零变化) */
  private persistedHueOf(course: CourseEntity): number | null {
    // 读 hueVersion 建立依赖链: 快照变更时本组件重渲染
    const version: number = this.hueVersion;
    if (version < 0) return null;
    if (this.courseColorMode === COURSE_COLOR_MODE_CLASSIC) return null;
    return CourseHueStore.hueFor(course.groupId);
  }

  /** 同 groupId 的全部课程行 — AUTO 模式按行号散色用 */
  private groupRowsOf(course: CourseEntity): CourseEntity[] {
    return this.courses.filter((c: CourseEntity) => c.groupId === course.groupId);
  }

  /** 课程卡底色 — 统一取色入口 (决策 D3) */
  private courseBg(course: CourseEntity): string {
    const neutral: string = colors(this.isDark).secondaryContainer;
    return pickCourseColorWithGroupRows(
      course, this.groupRowsOf(course), this.isDark,
      this.courseColorless, neutral, this.persistedHueOf(course));
  }

  /**
   * 课程卡文字色 — 按底色亮度自适应 (决策 D5-13, 对齐 Android CourseColorUtil.textColorOn)。
   * 深色底 → 白字; 浅色底 + 深色主题 → 黑字; 浅色底 + 浅色主题 → onSurface。
   * 派生档把课色推到深色区间时, onSurface 浅色字会糊在深底上, 必须切白字。
   */
  private courseFg(course: CourseEntity): string {
    return textColorOnHex(this.courseBg(course), this.isDark, colors(this.isDark).onSurface);
  }

  // ── 课表显示设置消费点 (网格 9 项) — @StorageProp 订阅广播键, 设置页一改即刻重渲染 ──
  /** issue#8 网格整体缩放 0.7~1.3 — 字号/行高/间距/圆角等比联动 */
  @StorageProp(STORAGE_KEY_GRID_SCALE) gridScalePref: number = 1.0;
  /** 卡片圆角比例 0~2 — 半径 = 基准 × scale × ratio */
  @StorageProp(STORAGE_KEY_GRID_CORNER_RATIO) cornerRatioPref: number = 1.0;
  /** 卡片副信息 room/teacher/none */
  @StorageProp(STORAGE_KEY_GRID_SUB_INFO) subInfoPref: string = GRID_SUB_INFO_ROOM;
  /** 实验室: 自适应行高 — 关 = 固定 52×scale 基座 */
  @StorageProp(STORAGE_KEY_GRID_ADAPTIVE_HEIGHT) adaptiveHeightPref: boolean = false;
  /** 实验室: 双指捏放行高 — 开 = 手势可改行高并落库 */
  @StorageProp(STORAGE_KEY_GRID_PINCH_ZOOM) pinchZoomPref: boolean = false;
  /** 实验室: 显示网格分隔线 — 关 = 无额外网格线, 开 = 横竖分隔线 */
  @StorageProp(STORAGE_KEY_GRID_SHOW_SEPARATORS) separatorsPref: boolean = false;
  /** 实验室: 长课间留白 — 开 = 餐段行后插 24×scale 薄带 */
  @StorageProp(STORAGE_KEY_GRID_LONG_BREAK_SPACING) @Watch('onLayoutInput') longBreakPref: boolean = false;
  /** 双指捏放确认后的行高比例 — 乘在行高基座上, 夹 36~96×scale */
  @StorageProp(STORAGE_KEY_GRID_ROW_SCALE) rowScalePref: number = 1.0;
  /** 实验室: 晚间自动收起 — 开 = 全学期无课触及 18:00 起时截去尾部节次 (selectVisibleSlots) */
  @StorageProp(STORAGE_KEY_GRID_AUTO_HIDE_EMPTY_EVENING) @Watch('onLayoutInput') autoHideEveningPref: boolean = false;
  /** 晚间起始 "HH:mm" — selectVisibleSlots 的截尾起点 */
  @StorageProp(STORAGE_KEY_GRID_EVENING_START) @Watch('onLayoutInput') eveningStartPref: string = '18:00';
  /** 节次表头样式 — PeriodHeaderFormatter 五样式 (arabic/chinese/financial/circled/roman) */
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_STYLE) periodHeaderStyle: string = 'arabic';
  /** 灰显四开关 — 订阅广播使灰日缓存键失效 (Android prefVersion remember 键同义) */
  @StorageProp(STORAGE_KEY_HOLIDAY_GREY_HOLIDAY) holidayGreyHolidayPref: boolean = true;
  @StorageProp(STORAGE_KEY_HOLIDAY_GREY_WEEKEND) holidayGreyWeekendPref: boolean = false;
  @StorageProp(STORAGE_KEY_HOLIDAY_IGNORE_WORKDAY) holidayIgnoreWorkdayPref: boolean = false;
  @StorageProp(STORAGE_KEY_HOLIDAY_STYLE) holidayStylePref: string = 'grey';
  /** 表头布局 legacy / three_line — Android SingleTimeHeadCell 每格直读 AppPrefs, 鸿蒙订阅广播键 */
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_LAYOUT) periodHeaderLayout: string = 'legacy';
  /** 三行悬挂偏移 u ∈ [-1,1] */
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_HANGING) periodHeaderHanging: number = 0;
  /** 显示 "第X节" 完整标签 (单节) */
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_SHOW_X) periodHeaderShowX: boolean = false;
  /** 隐藏时间行 (仅 legacy) */
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_HIDE_TIME) periodHeaderHideTime: boolean = false;
  /** legacy 时间对齐 dash / center */
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_TIME_ALIGNMENT) periodHeaderTimeAlignment: string = 'dash';
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_FONT_SCALE) periodHeaderFontScale: number = 1;
  @StorageProp(STORAGE_KEY_PERIOD_HEADER_WIDTH_SCALE) periodHeaderWidthScale: number = 1;
  @StorageProp(STORAGE_KEY_GRID_CARD_TEXT_VERSION) gridCardTextVersion: number = 0;
  /** 网格主体可用高度 (vp) — 自适应行高拟合输入, onAreaChange 捕获 */
  @State viewportH: number = 0;
  /** 捏放手势起始时刻的 row_scale — 手势中 next = base × event.scale */
  private pinchBase: number = 1.0;
  /** 灰日集合缓存键 (transfers版本#tableId#startDate#week) — 每周算一次, 避免逐帧读偏好 */
  private greyCacheKey: string = '';
  private greyCache: Set<number> = new Set<number>();

  // ── 冲突簇层宿主状态 (对齐 Android CourseTableView.kt:1147-1240) ──
  /** N≥3 簇轮换步数 — 会话级, 簇键 → 步数 (Android rotationSteps 同级持有, 离开课表页即复位) */
  private rotationSteps: Map<string, number> = new Map<string, number>();
  /** 轮换/置顶变化的重渲染触发器 (Map 不被 @State 深观察, 用版本号驱动) */
  @State rotationVersion: number = 0;
  /** 详情弹层改默认置顶 → 同帧换层 (kt ScheduleScreen:565-572 setTopOverride + conflictDefaultTopFlow) */
  @StorageProp(STORAGE_KEY_CONFLICT_TOP_VERSION) @Watch('onConflictTopBroadcast') conflictTopVersion: number = 0;
  /** 最近显式改置顶的簇键 — 同簇轮换态让位 (kt rotationSteps - clusterKey) */
  @StorageProp(STORAGE_KEY_CONFLICT_TOP_LAST) @Watch('onConflictTopBroadcast') conflictTopLastKey: string = '';
  /** 持久置顶覆盖缓存 — 读 AppPrefs KEY_CONFLICT_DEFAULT_TOP 后过 pruneConflictDefaultTop */
  private topCacheKey: string = '';
  private topCache: Map<string, number> = new Map<string, number>();
  /** N 徽标选课弹层 (Android 卡内 AlertDialog 提升为页面级 sheet) */
  @State @Watch('syncBackLayers') pickerVisible: boolean = false;
  @State pickerCourses: CourseEntity[] = [];
  @State pickerTopRepId: number | null = null;
  /** 选课弹层所属簇键 — 挂载时按簇键取持久置顶/会话轮换 (kt:486-495 baselineOrder/rotationStep 同源) */
  @State pickerClusterKey: string = '';
  /** 长按选课模式 — kt:521 pickingOccurrence: chooseOccurrence 置 true 弹层,
   *  点选 = onCourseLongClick(该课) 而非置顶/轮换 (kt:1003-1006) */
  @State pickerOccurrenceMode: boolean = false;
  /** 冲突簇卡宽 (vp) — 每日 Stack onAreaChange 捯获, 各列同宽 */
  @State dayColW: number = 0;
  /** 节次栏+全部日列+列间距的真实总宽 (vp, 含自身 {left,right}:8*scale 内边距) — 持栏 Row 的
   *  onAreaChange 捕获(932c0c43c/#576 走查修复): gridContentWidth() 原先从 dayColW 反推总宽,
   *  而 dayColW 本身又是 headerColWidth() 分走剩余空间后才测出来的, 形成循环依赖(节次栏变宽
   *  → dayColW 变小 → gridContentWidth() 算出的总宽跟着变小 → 宽度滑杆的上限跟着变小,
   *  且低于安卓 GridMetrics.kt:137 的 totalWidth, 用的是网格外层容器收到的真实总宽, 与
   *  header/day 怎么分宽无关)。直接量外层容器自身的宽度, 不再依赖任何子级拆分结果。 */
  @State private gridRowAreaW: number = 0;
  /** 渲染期槽位方案缓存 (随 layoutVersion 失效) — Android renderPlan remember 同义 */
  /** 行表输入的版本号: 读取方借它登记依赖, 输入变化时一起重算 */
  @State private layoutVersion: number = 0;
  private planVersion: number = -1;
  private bandVersion: number = -1;
  private bandCache: Set<number> = new Set<number>();
  private planCache: RenderSlotPlan = new RenderSlotPlan([], null);
  /** 表头列尺寸缓存 (随 headerSizeCacheKey 失效) — headerColumnSize() 被 headerColWidth()/
   *  headerColumnTextScale()/headerColumnFont()/headerColumnPlacements() 间接复用, 同一次
   *  build() 里节次栏每一行的每个 Text 属性都会各自调用一次; periodHeaderColumnSizeVp 内部
   *  还要为多个候选 textScale 反复对每一行文字做真实测量, 是本文件单次调用成本最高的函数,
   *  必须按输入缓存, 不能让同一组输入被重复测量。*/
  private headerSizeCacheKey: string = '';
  private headerSizeCache: PeriodHeaderSizeResult = new PeriodHeaderSizeResult();
  /** 展开的占位行键集 ("HH:mm-HH:mm") — 会话级展开/折叠态 (Android expandedPlaceholders 同义) */
  @State expandedKeys: string[] = [];
  /** 捏合滚动补偿锚点 (视口策略接线) */
  private pinchAnchor: PinchAnchor | null = null;
  /** 捏合起始行高 — pinchTargetScrollPx 的 rowPx0 */
  private pinchStartSlotH: number = 0;
  /** 网格主体 Scroll 控制器 — 捏合滚动补偿 scrollTo 用 */
  private gridScroller: Scroller = new Scroller();
  @State gridScrollY: number = 0;
  private quickDragTop: boolean = false;
  private quickDragBaseBoundary: number = 0;
  private quickDragStartNode: number = 1;
  private quickDragEndNode: number = 1;

  /** 冲突簇列表 — findClusters 全量, 按 day 分桶 (渲染每帧重算, 与 Android 同口径) */
  private conflictClustersFor(day: number): ConflictCluster[] {
    this.rotationVersion;
    this.conflictTopVersion;
    const clusters: ConflictCluster[] = findClusters(this.courses, this.timeJson);
    const out: ConflictCluster[] = [];
    for (let i = 0; i < clusters.length; i++) {
      if (clusters[i].day === day) {
        out.push(clusters[i]);
      }
    }
    return out;
  }

  /** 冲突簇键 — conflictClusterKeyOfCluster (置顶地图与轮换图共用同一键域) */
  keyOfCluster(cluster: ConflictCluster): string {
    return conflictClusterKeyOfCluster(cluster);
  }

  /**
   * 详情弹层「选择默认置顶课程」广播 — Android onDefaultTopChanged 同帧语义:
   * rotationSteps -= clusterKey (显式选默认置顶, 临时轮换让位) + 置顶缓存失效重读。
   */
  onConflictTopBroadcast(): void {
    if (this.conflictTopLastKey !== '') {
      this.rotationSteps.delete(this.conflictTopLastKey);
    }
    this.topCacheKey = '';
    this.rotationVersion++;
  }

  /** 簇内最小起始节 — 簇卡 y 锚 (Android anchor.startNode 同义) */
  clusterAnchorNode(cluster: ConflictCluster): number {
    let minNode: number = Number.MAX_SAFE_INTEGER;
    for (let i = 0; i < cluster.courses.length; i++) {
      const node: number = cluster.courses[i].startNode;
      if (node >= 1 && node < minNode) {
        minNode = node;
      }
    }
    return minNode === Number.MAX_SAFE_INTEGER ? 1 : minNode;
  }

  /** 行表与带位的输入有变化: 版本号递增, 各缓存在下次读取时重算 */
  private onLayoutInput(): void {
    this.layoutVersion++;
    // 节次行、权重或长课间带数量可能跟着变了 (courses/allCourses/slots/visibleDays/timeJson/
    // longBreakPref/autoHideEveningPref/eveningStartPref 任一变化都会走到这里) — 快照里这三项
    // 输入也要跟着刷新, 不然预览页读到的还是变化前的节次行表。
    this.publishPreviewEnvironment();
  }

  /**
   * 发布网格最近一次真实测到的输入快照(视口高度/内容总宽/节次行与权重/长课间带数量) ——
   * 对齐安卓 GridEnvironment.last 的记法: 只记外部输入, 不记算好的尺寸。行高、间隙、列宽、
   * 缩放和圆角都是"设置", 预览页按当前设置用 GridPreviewEnvironment.ets 的纯函数现算,
   * 不跟着这份快照走 —— 这样只改行高/自适应高度/长课间带/圆角/网格缩放(这些都不触发下面
   * 任何一个 onAreaChange)时, 预览也能跟着变, 不会显示发布时刻的旧值。
   * 调用点: viewport 高度、持栏 Row 内容总宽的 onAreaChange, 日列宽的 onAreaChange(顺带刷新,
   * 见调用处注释), 以及 onLayoutInput()(节次行/权重/长课间带数量的全部输入来源)。
   */
  private publishPreviewEnvironment(): void {
    const env: GridPreviewEnvironment = new GridPreviewEnvironment();
    env.viewportHeightDp = this.viewportH;
    env.contentAreaWidthDp = this.gridRowAreaW;
    const rows: RenderRow[] = this.renderRows();
    env.renderRows = rows;
    const base: number[] | null = this.baseWeights();
    const weights: number[] = [];
    for (let i = 0; i < rows.length; i++) {
      weights.push(base !== null && i < base.length ? base[i] : 1);
    }
    env.slotWeights = weights;
    env.mealBandCount = this.bandAfterIndex().size;
    publishGridPreviewEnvironment(env);
  }

  /** 持久置顶覆盖 — 读 AppPrefs 后 prune (删课后失效键清理) */
  private topOverrides(): Map<string, number> {
    const key: string = `${this.startDate}#${this.currentWeek}#${this.layoutVersion}`;
    if (this.topCacheKey !== key) {
      this.topCacheKey = key;
      this.topCache = pruneConflictDefaultTop(
        getConflictDefaultTop(this.hostContext()), this.courses, this.timeJson);
    }
    return this.topCache;
  }

  aboutToAppear(): void {
    this.onMetricsReady?.(this.readMetrics, true);
  }

  /** 选课弹层开合或换周时更新返回键登记 */
  private syncBackLayers(): void {
    syncBackLayer(this, 'picker', this.pickerVisible && this.pageActive, (): void => {
      this.pickerVisible = false;
      this.pickerOccurrenceMode = false;
    });
  }

  aboutToDisappear(): void {
    releaseBackLayers(this);
    this.onMetricsReady?.(this.readMetrics, false);
  }

  private hostContext(): Context {
    return this.getUIContext().getHostContext() as Context;
  }

  /** 簇层列表键: 列宽、行高、带位、置顶与轮换任一变化都要重建簇卡 (簇卡内的跨度回调不可观察) */
  private clusterHostKey(day: number, cluster: ConflictCluster): string {
    const members: string = cluster.courses.map((c: CourseEntity): string => courseKey(c)).join('|');
    return `cluster-${day}-${this.keyOfCluster(cluster)}-${this.dayColW}-${this.pitch()}-${this.gapH()}` +
      `-${this.clusterAnchorY(cluster)}-${this.rowYs().join(',')}-${this.topOverrideFor(cluster)}` +
      `-${this.rotationStepOf(cluster)}-${this.rotationVersion}-${this.isGreyDay(day)}-${this.isStrikethrough()}` +
      `-${this.isDark}-${members}`;
  }

  /** 簇的置顶 repId — 持久 defaultTopMap (Android 会话 radio 遮蔽层在鸿蒙端合并为同一持久通道) */
  topOverrideFor(cluster: ConflictCluster): number | null {
    const fromPrefs: number | undefined = this.topOverrides().get(this.keyOfCluster(cluster));
    return fromPrefs !== undefined ? fromPrefs : null;
  }

  /** 两节簇点露出通道置顶 — 持久化到 KEY_CONFLICT_DEFAULT_TOP (对齐 Android onPickTop → putDefaultTop) */
  private persistTopFor(cluster: ConflictCluster, courseId: number): void {
    const key: string = this.keyOfCluster(cluster);
    this.topCache.set(key, courseId);
    const stored: Map<string, number> = getConflictDefaultTop(this.hostContext());
    stored.set(key, courseId);
    setConflictDefaultTop(this.hostContext(), stored);
    this.rotationVersion++;
  }

  /** N≥3 轮换推进一位 (Android onRotationStep 同口径, 会话级) */
  private rotateCluster(cluster: ConflictCluster): void {
    const key: string = this.keyOfCluster(cluster);
    const cur: number = this.rotationSteps.get(key) ?? 0;
    this.rotationSteps.set(key, cur + 1);
    this.rotationVersion++;
  }

  /** N 徽标点击 → 弹选课换层弹层 (宿主持 topRepId) */
  private openPickerFor(cluster: ConflictCluster): void {
    this.pickerCourses = cluster.courses;
    const key: string = this.keyOfCluster(cluster);
    this.pickerClusterKey = key;
    const rep: number | undefined = this.topOverrides().get(key);
    this.pickerTopRepId = rep !== undefined ? rep : null;
    this.pickerOccurrenceMode = false;
    this.pickerVisible = true;
  }

  /** 长按 Mark/flap/徽标 → chooseOccurrence 选课弹层 (kt:522-524 pickingOccurrence=true) */
  private openOccurrencePickerFor(cluster: ConflictCluster): void {
    this.pickerCourses = cluster.courses;
    this.pickerClusterKey = this.keyOfCluster(cluster);
    const rep: number | undefined = this.topOverrides().get(this.pickerClusterKey);
    this.pickerTopRepId = rep !== undefined ? rep : null;
    this.pickerOccurrenceMode = true;
    this.pickerVisible = true;
  }

  /** 选课弹层持久置顶输入 — 组件内推导置顶感知基准序 (kt:486-488 overrideAwareLayerOrder) */
  private pickerTopOverride(): number | null {
    this.rotationVersion;
    const rep: number | undefined = this.topOverrides().get(this.pickerClusterKey);
    return rep !== undefined ? rep : null;
  }

  /** 选课弹层会话轮换输入 — 组件内推导当前顶层 (kt:492-495 rotationLayerOrder) */
  private pickerRotationStep(): number | null {
    this.rotationVersion;
    const cur: number | undefined = this.rotationSteps.get(this.pickerClusterKey);
    return cur !== undefined ? cur : null;
  }

  /** 选课弹层确认 — 置顶该层并持久化 (对齐 Android picker onPick) */
  private handlePickerPick(courseId: number): void {
    // kt:1003-1006 pickingOccurrence 分支优先: 点选 = 长按通道(该课), 不置顶不轮换
    if (this.pickerOccurrenceMode) {
      const cb: ((course: CourseEntity) => void) | undefined = this.onCourseLongClick;
      if (cb !== null && cb !== undefined) {
        for (const c of this.pickerCourses) {
          if (c.id === courseId) {
            cb(c);
            break;
          }
        }
      }
      this.pickerVisible = false;
      this.pickerCourses = [];
      this.pickerTopRepId = null;
      this.pickerClusterKey = '';
      this.pickerOccurrenceMode = false;
      return;
    }
    if (this.pickerCourses.length > 0) {
      const pseudo: ConflictCluster = new ConflictCluster(this.pickerCourses[0].day, this.pickerCourses);
      this.persistTopFor(pseudo, courseId);
    }
    this.pickerVisible = false;
    this.pickerCourses = [];
    this.pickerTopRepId = null;
    this.pickerClusterKey = '';
    this.pickerOccurrenceMode = false;
  }

  /**
   * N≥3 簇「换来看」— kt CourseTableView.kt:1207-1209 onPickFromBadge(layerPos)
   * → onRotationStep(clusterKey, layerPos) (ScheduleScreen.kt:452-455):
   * step<=0 清轮换回基准, 否则设步数; 会话态不落盘。
   */
  private handlePickerFromBadge(target: number): void {
    // kt:1003-1006 pickingOccurrence 分支优先于 N≥3 轮换分流 — 长按选课点选走长按通道。
    // 组件 firePick 的 target = 被点课所在层代表在基准序中的位置; 层内任一成员都可
    // 代表该层 (kt drawList.firstOrNull { it.course.id == id } 同层语义)。
    if (this.pickerOccurrenceMode) {
      const cb: ((course: CourseEntity) => void) | undefined = this.onCourseLongClick;
      if (cb !== null && cb !== undefined) {
        const repMap: Map<number, number> = memberToLayerRep(this.pickerCourses);
        const base: number[] = overrideAwareLayerOrder(this.pickerCourses, this.pickerTopOverride());
        const repId: number | undefined = target >= 0 && target < base.length ? base[target] : undefined;
        if (repId !== undefined) {
          for (const c of this.pickerCourses) {
            const rep: number | undefined = repMap.get(c.id);
            if ((rep !== undefined ? rep : c.id) === repId) {
              cb(c);
              break;
            }
          }
        }
      }
      this.pickerVisible = false;
      this.pickerCourses = [];
      this.pickerTopRepId = null;
      this.pickerClusterKey = '';
      this.pickerOccurrenceMode = false;
      return;
    }
    if (this.pickerClusterKey !== '') {
      if (target <= 0) {
        this.rotationSteps.delete(this.pickerClusterKey);
      } else {
        this.rotationSteps.set(this.pickerClusterKey, target);
      }
      this.rotationVersion++;
    }
    this.pickerVisible = false;
    this.pickerCourses = [];
    this.pickerTopRepId = null;
    this.pickerClusterKey = '';
    this.pickerOccurrenceMode = false;
  }

  /** 某列簇员 id 集 — 普通卡层过滤掉簇员课, 簇员课由簇层渲染, 避免双重渲染。
   *  按列取: 跨周补班时同一课程 id 会同周出现在两列, 只有成簇的那一列要过滤 */
  private clusteredIds(day: number): Set<number> {
    const out: Set<number> = new Set<number>();
    const clusters: ConflictCluster[] = this.conflictClustersFor(day);
    for (let i = 0; i < clusters.length; i++) {
      const members: CourseEntity[] = clusters[i].courses;
      for (let j = 0; j < members.length; j++) {
        out.add(members[j].id);
      }
    }
    return out;
  }

  /** 某天非簇员课 — 普通卡层 ForEach 的数据源 */
  private dayNormalCourses(day: number): CourseEntity[] {
    const clustered: Set<number> = this.clusteredIds(day);
    const all: CourseEntity[] = this.dayCourses(day);
    const out: CourseEntity[] = [];
    for (let i = 0; i < all.length; i++) {
      const c: CourseEntity = all[i];
      if (!clustered.has(c.id)) {
        out.push(c);
      }
    }
    return out;
  }

  /** 可渲染簇 — 簇内任一课起始节不在渲染行时整簇跳过 (Android inGrid 口径) */
  private renderableClustersFor(day: number): ConflictCluster[] {
    const clusters: ConflictCluster[] = this.conflictClustersFor(day);
    const out: ConflictCluster[] = [];
    for (let i = 0; i < clusters.length; i++) {
      const courses: CourseEntity[] = clusters[i].courses;
      for (let j = 0; j < courses.length; j++) {
        if (this.renderRowIndexOf(courses[j].startNode) >= 0) {
          out.push(clusters[i]);
          break;
        }
      }
    }
    return out;
  }

  /** 簇锚 y — Android anchor (主课判定序首课) 口径: ownTime 锚课按小数行首定位
   *  (不再整格吸附丢小数偏移); 锚课节点数据脏 → 0 行顶 (Android coerceAtLeast(0)) */
  private clusterAnchorY(cluster: ConflictCluster): number {
    if (cluster.courses.length === 0) {
      return this.yOfFrac(0);
    }
    const anchor: CourseEntity = cluster.courses[0];
    if (anchor.ownTime && (anchor.startTime ?? '') !== '' && (anchor.endTime ?? '') !== '') {
      const frac: number[] | null = timeToFractionalRows(anchor.startTime, anchor.endTime, this.renderRows());
      if (frac !== null) {
        return this.yOfFrac(frac[0]);
      }
    }
    const idx: number = this.renderRowIndexOf(anchor.startNode);
    return this.yOfFrac(idx >= 0 ? idx : 0);
  }

  /** 簇轮换步数 (会话级 Map, 供 ConflictClusterCard rotationStep) — 无记录 → null */
  private rotationStepOf(cluster: ConflictCluster): number | null {
    const cur: number | undefined = this.rotationSteps.get(this.keyOfCluster(cluster));
    return cur !== undefined ? cur : null;
  }

  /** 冲突簇卡的节次表: 与网格渲染行同一份 (含占位行、晚间收起), 小数行坐标才能与 y 表对上 */
  private gridTimeSlots(): TimeSlot[] {
    return this.renderRows().map((row: RenderRow): TimeSlot => {
      const slot: TimeSlot = new TimeSlot();
      slot.label = `${row.node}`;
      slot.start = row.start;
      slot.end = row.end;
      slot.displayStart = row.start;
      slot.displayEnd = row.end;
      slot.nodeStart = row.node;
      slot.nodeEnd = row.node;
      return slot;
    });
  }

  /** 晚间自动收起后的展示行 — selectVisibleSlots 整学期课程口径, 有课触晚或解析失败整表保留 */
  private displayedRows(): TimeSlotRow[] {
    if (!this.autoHideEveningPref || this.timeJson.length === 0) {
      return this.slots;
    }
    const ctx: Context = this.hostContext();
    const eveningStart: number = parseEveningStart(getGridEveningStart(ctx));
    const ts: TimeSlot[] = timeSlotsFor(this.timeJson);
    const daySet: Set<number> = new Set<number>();
    for (let i = 0; i < this.visibleDays.length; i++) {
      daySet.add(this.visibleDays[i]);
    }
    const result: VisibleSlots = TimetableViewportPolicy.selectVisibleSlots(
      this.allCourses.length > 0 ? this.allCourses : this.courses, ts, daySet, this.timeJson, true, eveningStart);
    if (result.hiddenEveningCount === 0) {
      return this.slots;
    }
    const keptNodes: Set<number> = new Set<number>();
    for (let i = 0; i < result.slots.length; i++) {
      keptNodes.add(result.slots[i].nodeStart);
    }
    const out: TimeSlotRow[] = [];
    for (let i = 0; i < this.slots.length; i++) {
      if (keptNodes.has(this.slots[i].node)) {
        out.push(this.slots[i]);
      }
    }
    return out;
  }

  /** 表头区高度 (vp) — 捏合锚点把表头从指下坐标扣除用 */
  private headerPx(): number {
    const headH: number = this.showDate ? 56 : HEAD_H;
    return (headH + 4) * this.effScale();
  }

  /** 长课间带行下标数组 (捏合锚点与加权几何入参) */
  private breakRowsArr(): number[] {
    const arr: number[] = [];
    this.bandAfterIndex().forEach((idx: number) => {
      arr.push(idx);
    });
    arr.sort((a: number, b: number): number => a - b);
    return arr;
  }

  /** 渲染期槽位方案 — 标准展示行裁剪后按当前课程合成占位行与分钟加权 (Android buildRenderSlotPlan 1:1) */
  private renderPlan(): RenderSlotPlan {
    if (this.planVersion !== this.layoutVersion) {
      this.planVersion = this.layoutVersion;
      this.planCache = buildRenderSlotPlan(this.courses, this.displayedRows());
    }
    return this.planCache;
  }

  /** 渲染行 (标准 + 占位) */
  private renderRows(): RenderRow[] {
    return this.renderPlan().rows;
  }

  /** 基础每行权重 — 无占位行 → null */
  private baseWeights(): number[] | null {
    return this.renderPlan().weights;
  }

  /** 节点 → 渲染行下标 (占位行不参与); 数据脏 → -1 */
  private renderRowIndexOf(node: number): number {
    const rows: RenderRow[] = this.renderRows();
    for (let i = 0; i < rows.length; i++) {
      if (!rows[i].isPlaceholder && rows[i].node === node) {
        return i;
      }
    }
    return -1;
  }

  /** 课程卡可渲染 — 起始节不在渲染行(数据脏)静默跳过 (Android slotIndexOf<0 continue 口径) */
  private renderableCourse(course: CourseEntity): boolean {
    return course.startNode >= 1 && course.startNode <= this.maxNode()
      && this.renderRowIndexOf(course.startNode) >= 0;
  }

  /** 占位行文字适配 — 占位行按生效权重检测, 标准行恒 true */
  private phTextFits(row: RenderRow, idx: number): boolean {
    if (!row.isPlaceholder) {
      return true;
    }
    return placeholderTextFits(this.weightAt(idx), this.slotH(), ROW_GAP_DP, PLACEHOLDER_TEXT_REQUIRED_DP);
  }

  /** 课程卡小数行坐标 — ownTime 有可解析时间走 frac 首行, 否则整格吸附 (Android cardY 口径) */
  private cardYOf(course: CourseEntity): number {
    if (course.ownTime && (course.startTime ?? '') !== '' && (course.endTime ?? '') !== '') {
      const frac: number[] | null = timeToFractionalRows(course.startTime, course.endTime, this.renderRows());
      if (frac !== null) {
        return this.yOfFrac(frac[0]);
      }
    }
    return this.yOfFrac(this.renderRowIndexOf(course.startNode));
  }

  /** 课程卡高 — frac 路径按分钟加权距离 (保底 0.3 行) 减行间 gap; 整格路径按加权行距减末行 gap+带 */
  private cardHOf(course: CourseEntity): number {
    const nodeIdx: number = this.renderRowIndexOf(course.startNode);
    if (course.ownTime && (course.startTime ?? '') !== '' && (course.endTime ?? '') !== '') {
      const frac: number[] | null = timeToFractionalRows(course.startTime, course.endTime, this.renderRows());
      if (frac !== null) {
        const rawH: number = Math.max(this.yOfFrac(frac[1]) - this.yOfFrac(frac[0]), this.slotH() * 0.3);
        const ei: number = Math.round(frac[1]);
        const gapCut: number = (Math.abs(frac[1] - ei) < 1e-6 && ei > 0)
          ? this.gapAfterRowAt(ei - 1) : this.gapH();
        return rawH - gapCut;
      }
    }
    const steps: number = Math.max(1, Math.min(course.step, this.renderRows().length - nodeIdx));
    return this.yOfFrac(nodeIdx + steps) - this.yOfFrac(nodeIdx)
      - this.gapAfterRowAt(nodeIdx + steps - 1);
  }

  /** 生效每行权重 — 展开的占位行换「正好显示完文字」权重 (Android effectiveWeights 同源) */
  private effectiveWeights(): number[] | null {
    const base: number[] | null = this.baseWeights();
    if (base === null) {
      return null;
    }
    const rows: RenderRow[] = this.renderRows();
    const out: number[] = [];
    for (let i = 0; i < base.length; i++) {
      let w: number = base[i];
      if (i < rows.length && rows[i].isPlaceholder
        && this.expandedKeys.indexOf(`${rows[i].start}-${rows[i].end}`) >= 0) {
        w = Math.max(w, placeholderExpandedWeight(this.slotH(), ROW_GAP_DP, PLACEHOLDER_TEXT_REQUIRED_DP));
      }
      out.push(w);
    }
    return out;
  }

  /** 行下标 → 生效权重 (无占位方案 → 1) */
  private weightAt(i: number): number {
    const ws: number[] | null = this.effectiveWeights();
    return ws !== null && i >= 0 && i < ws.length ? ws[i] : 1;
  }

  /** 行下标 → 行内容高 = slotH × 权重 */
  private rowHeightAt(i: number): number {
    return this.slotH() * this.weightAt(i);
  }

  /** 行下标 → 长课间带厚度 (0 = 无带) */
  private bandAt(i: number): number {
    return this.bandAfterIndex().has(i) ? this.bandH() : 0;
  }

  /** 行下标 → 该行与下一行之间的间隙 = gapH + 长课间带 */
  private gapAfterRowAt(i: number): number {
    return this.gapH() + this.bandAt(i);
  }

  /** 行占距 = 行内容高 + 行间间隙 (加权后非等距) */
  private rowExtentAt(i: number): number {
    return this.rowHeightAt(i) + this.gapAfterRowAt(i);
  }

  /** 捏合锚点权重表 — 无占位方案时全 1 (capturePinchAnchor 需非空数组) */
  private pinchWeights(): number[] {
    const w: number[] | null = this.baseWeights();
    if (w === null) {
      const rows: RenderRow[] = this.renderRows();
      const out: number[] = [];
      for (let i = 0; i < rows.length; i++) {
        out.push(1);
      }
      return out;
    }
    return w;
  }

  /** 本周灰日集合 (HolidayGrey 门面直读, 按 transfers版本#tableId#startDate#week 缓存) */
  private greyDaySet(): Set<number> {
    const key: string =
      `${this.transfersVersion}#${this.tableId}#${this.startDate}#${this.currentWeek}` +
      `#${this.holidayGreyHolidayPref}#${this.holidayGreyWeekendPref}#${this.holidayIgnoreWorkdayPref}`;
    if (this.greyCacheKey !== key) {
      this.greyCache = greyDaysForTableWeek(this.hostContext(), this.startDate, this.currentWeek, this.tableId);
      this.greyCacheKey = key;
    }
    return this.greyCache;
  }

  /** 某天是否灰显 */
  private isGreyDay(day: number): boolean {
    return this.greyDaySet().has(day);
  }

  /** 灰显样式是否删除线 (HolidayGrey 门面) */
  private isStrikethrough(): boolean {
    // 订阅广播值即真值 (设置页一改即刻重渲染; 冷启动由 publishHolidayPrefs 补初值)
    return this.holidayStylePref === 'strikethrough';
  }

  // ─── 网格几何 (对齐 Android issue#8: 常量 × scale, 行高三段式 基座→捏放→夹限) ───
  /** grid_scale 读值夹 0.7~1.3 (偏好层读时也夹, 这里对广播默认值兜底) */
  private effScale(): number {
    return clampF(this.gridScalePref, 0.7, 1.3);
  }

  private gapH(): number {
    return GAP_H * this.effScale();
  }

  /** 行高基座 — 视口策略接线: fitRowHeightDp 拟合 + baseRowHeightDp 基座 (Android TimetableViewportPolicy 1:1) */
  private baseRowH(): number {
    const s: number = this.effScale();
    const fit: number = TimetableViewportPolicy.fitRowHeightDp(
      Math.max(0, this.viewportH - this.bandAfterIndex().size * this.bandH()), this.baseWeights(), this.renderRows().length, s);
    return TimetableViewportPolicy.baseRowHeightDp(this.adaptiveHeightPref, fit, s);
  }

  /** 最终行高 = 基座 × row_scale (manualRowHeightDp, 内部夹 36~96×scale) */
  private slotH(): number {
    const s: number = this.effScale();
    return TimetableViewportPolicy.manualRowHeightDp(this.baseRowH(), this.rowScalePref, MIN_ROW_DP * s, MAX_ROW_DP * s);
  }

  private pitch(): number {
    return this.slotH() + this.gapH();
  }

  /** 长课间薄带宽: 开 = 24×scale, 关 = 0 */
  private bandH(): number {
    return this.longBreakPref ? BAND_DP * this.effScale() : 0;
  }

  /**
   * 餐段锚行集 — 行下标 (0-based), 该行与下一行之间放宽隙。
   * MealBreakDetector.detectDisplayRowIndexes (视口策略接线, Android MealBreakDetector.kt 1:1):
   * 检测直读 timeJson 原始 JSON (含 edge 行跳过), 经节点身份映射回 displayedRows 的渲染行下标,
   * 晚间收起后行集过滤导致下标平移也保持正确。课程跨越判定在检测器内部完成。
   */
  private bandAfterIndex(): Set<number> {
    if (!this.longBreakPref || this.timeJson.length === 0) {
      return new Set<number>();
    }
    if (this.bandVersion !== this.layoutVersion) {
      this.bandVersion = this.layoutVersion;
      const rows: RenderRow[] = this.renderRows();
      const ends: number[] = [];
      for (let i = 0; i < rows.length; i++) {
        // 占位行没有真实节号, 填一个不可能命中的值占住下标
        ends.push(rows[i].isPlaceholder ? NO_NODE : rows[i].node);
      }
      this.bandCache = MealBreakDetector.detectDisplayRowIndexes(this.timeJson, this.courses, ends);
      this.bandCache.delete(rows.length - 1);
    }
    return this.bandCache;
  }

  /** 每行 y 前缀表 — 分钟加权: 行 i 占 [ys[i], ys[i]+slotH×w(i)) 内容 + 间隙 + 长课间带 */
  private rowYs(): number[] {
    const ys: number[] = [];
    const rows: RenderRow[] = this.renderRows();
    let y: number = 0;
    for (let i = 0; i < rows.length; i++) {
      ys.push(y);
      y += this.rowExtentAt(i);
    }
    return ys;
  }

  /** 节号 → 行顶 y (渲染行非占位匹配); 数据脏 (节点不在渲染行) → 旧等距口径兜底 */
  private rowY(node: number): number {
    const idx: number = this.renderRowIndexOf(node);
    if (idx >= 0) {
      return this.rowYAt(idx);
    }
    return (node - 1) * this.pitch();
  }

  /** 行下标 → 行顶 y (时间栏 ForEach 用) */
  private rowYAt(idx: number): number {
    const ys: number[] = this.rowYs();
    return idx >= 0 && idx < ys.length ? ys[idx] : 0;
  }

  /** 小数行坐标 → dp y — Android yOfRows 口径 (1.0 = 一整行), 鸿蒙账本含行间 gap */
  private yOfFrac(r: number): number {
    const rows: RenderRow[] = this.renderRows();
    const n: number = Math.floor(r);
    if (rows.length === 0 || n >= rows.length) {
      return this.gridHeight();
    }
    const f: number = r - n;
    let y: number = this.rowYAt(n);
    if (f > 0) {
      y += this.slotH() * this.weightAt(n) * f;
    }
    return y;
  }

  /** 内容跨度: 终点落在整行边界时扣掉该行后面的长课间带 */
  private contentSpan(fromRow: number, toRow: number): number {
    const end: number = Math.round(toRow);
    const band: number = Math.abs(toRow - end) < 1e-6 && end > 0 ? this.bandAt(end - 1) : 0;
    return this.yOfFrac(toRow) - this.yOfFrac(fromRow) - band;
  }

  /** 网格总高 = 末行占距终点 */
  private gridHeight(): number {
    const rows: RenderRow[] = this.renderRows();
    if (rows.length === 0) {
      return 0;
    }
    const ys: number[] = this.rowYs();
    return ys[rows.length - 1] + this.rowExtentAt(rows.length - 1);
  }

  /** 供拖拽层使用的真实几何: 与本视图渲染用的是同一套行表 */
  private gridMetrics(): FloatGridMetrics {
    const m: FloatGridMetrics = new FloatGridMetrics();
    m.gridTop = this.quickAddClipTop();
    m.dayLeft = 16 * this.effScale() + this.headerColWidth();
    m.dayColW = this.dayColW;
    m.viewportH = this.viewportH;
    m.contentH = this.gridHeight();
    m.scrollY = this.gridScroller.currentOffset()?.yOffset ?? this.gridScrollY;
    const rows: RenderRow[] = this.renderRows();
    const ys: number[] = this.rowYs();
    for (let i = 0; i < rows.length; i++) {
      if (!rows[i].isPlaceholder) {
        m.rowNodes.push(rows[i].node);
        m.rowTops.push(ys[i]);
        m.rowHeights.push(this.rowHeightAt(i));
      }
    }
    for (let i = 0; i < this.courses.length; i++) {
      if (this.renderableCourse(this.courses[i])) {
        m.cardIds.push(this.courses[i].id);
        m.cardTops.push(this.cardYOf(this.courses[i]));
        m.cardHeights.push(this.cardHOf(this.courses[i]));
      }
    }
    return m;
  }

  // ── QuickAdd 胶囊几何 (Android CourseTableView.kt:1330-1400 同构) ──
  /** 胶囊所在列左缘 — 根 8s 外边距 + 网格 Row 8s 内距 + 时间列 + 完整日列宽 */
  private quickAddLeft(): number {
    const dayIdx: number = this.visibleDays.indexOf(this.quickAddDay);
    if (dayIdx < 0 || this.dayColW <= 0) {
      return 0;
    }
    const s: number = this.effScale();
    return 16 * s + this.headerColWidth() + dayIdx * this.dayColW;
  }

  /** 胶囊顶缘 — 表头下缘 + 行顶 - 滚动偏移 */
  private quickAddTop(): number {
    const idx: number = this.renderRowIndexOf(this.quickAddStartNode);
    if (idx < 0) {
      return 0;
    }
    return 8 * this.effScale() + this.headerPx() + this.rowYAt(idx) - this.gridScrollY;
  }

  /** 胶囊高度 — 跨行终点行底减 start 行顶 (Android yOfRows 同口径) */
  private quickAddHeight(): number {
    const startIdx: number = this.renderRowIndexOf(this.quickAddStartNode);
    const endIdx: number = this.renderRowIndexOf(this.quickAddEndNode);
    if (startIdx < 0 || endIdx < startIdx) {
      return 0;
    }
    return this.rowYAt(endIdx) + this.rowHeightAt(endIdx) - this.rowYAt(startIdx);
  }

  /** 网格视口顶缘 (根内距 + 表头) — 胶囊超过此线要裁掉, 不能盖表头 */
  private quickAddClipTop(): number {
    return 8 * this.effScale() + this.headerPx();
  }

  /** 网格视口底缘 */
  private quickAddClipBottom(): number {
    return this.quickAddClipTop() + this.viewportH;
  }

  private quickAddVisible(): boolean {
    if (!this.quickAddActive || this.visibleDays.indexOf(this.quickAddDay) < 0) {
      return false;
    }
    if (this.renderRowIndexOf(this.quickAddStartNode) < 0
      || this.renderRowIndexOf(this.quickAddEndNode) < 0) {
      return false;
    }
    const top: number = this.quickAddTop();
    return top < this.quickAddClipBottom() && top + this.quickAddHeight() > this.quickAddClipTop();
  }

  /** 该槽位是否可调跨度 — Android 边缘节次只允许单槽 */
  private quickAddResizable(): boolean {
    const maxStd: number = maxStandardNode(this.timeJson);
    return this.quickAddStartNode >= 1 && this.quickAddStartNode <= maxStd
      && this.quickAddEndNode >= 1 && this.quickAddEndNode <= maxStd;
  }

  /** 可扩展的上下界 — 从当前选择沿连续非占位节点向外走 (Android renderSlots 口径) */
  private quickAddFirstNode(): number {
    if (!this.quickAddResizable()) {
      return this.quickAddStartNode;
    }
    let node: number = this.quickAddStartNode;
    while (node > 1 && this.renderRowIndexOf(node - 1) >= 0) {
      node -= 1;
    }
    return node;
  }

  private quickAddLastNode(): number {
    if (!this.quickAddResizable()) {
      return this.quickAddEndNode;
    }
    const maxStd: number = maxStandardNode(this.timeJson);
    let node: number = this.quickAddEndNode;
    while (node < maxStd && this.renderRowIndexOf(node + 1) >= 0) {
      node += 1;
    }
    return node;
  }

  /** 拖动起点边界 (vp, 内容坐标) — 上把手取行顶, 下把手取行底 */
  private quickAddBoundary(top: boolean, node: number): number {
    const idx: number = this.renderRowIndexOf(node);
    if (idx < 0) {
      return 0;
    }
    return top ? this.rowYAt(idx) : this.rowYAt(idx) + this.rowHeightAt(idx);
  }

  private quickAddResizeStart(top: boolean): void {
    this.quickDragTop = top;
    this.quickDragStartNode = this.quickAddStartNode;
    this.quickDragEndNode = this.quickAddEndNode;
    this.quickDragBaseBoundary = this.quickAddBoundary(top,
      top ? this.quickAddStartNode : this.quickAddEndNode);
  }

  private quickAddResize(top: boolean, offsetY: number): void {
    if (!this.quickAddResizable() || this.onQuickAddResize === undefined) {
      return;
    }
    const target: number = this.quickDragBaseBoundary + offsetY;
    const firstNode: number = top ? this.quickAddFirstNode() : this.quickAddStartNode;
    const lastNode: number = top ? this.quickAddEndNode : this.quickAddLastNode();
    let bestNode: number = top ? this.quickDragStartNode : this.quickDragEndNode;
    let bestDist: number = Number.MAX_VALUE;
    for (let node = firstNode; node <= lastNode; node++) {
      const dist: number = Math.abs(this.quickAddBoundary(top, node) - target);
      if (dist < bestDist) {
        bestDist = dist;
        bestNode = node;
      }
    }
    this.onQuickAddResize(top, bestNode);
  }

  /** 分隔线横线 y 集合 — 边界0 = y0, 普通格间 = 间隙中点, 长课间带上下边双线 */
  private horizontalLineYs(): number[] {
    const out: number[] = [];
    const rows: RenderRow[] = this.renderRows();
    if (rows.length === 0) {
      return out;
    }
    const ys: number[] = this.rowYs();
    const bands: Set<number> = this.bandAfterIndex();
    out.push(0);
    for (let b = 1; b <= rows.length; b++) {
      if (bands.has(b - 1)) {
        out.push(ys[b - 1] + this.rowExtentAt(b - 1));
      } else {
        out.push(ys[b - 1] + this.rowHeightAt(b - 1) + this.gapH() / 2);
      }
    }
    bands.forEach((idx: number) => {
      out.push(ys[idx] + this.rowHeightAt(idx));
    });
    return out;
  }

  /** 长课间带让位区间 (GridSeparatorGeometry.Span) — Android CourseTableView.kt:1065-1069 同构 */
  private bandSpans(): Span[] {
    const ys: number[] = this.rowYs();
    const out: Span[] = [];
    this.bandAfterIndex().forEach((idx: number) => {
      out.push(new Span(ys[idx] + this.rowHeightAt(idx), ys[idx] + this.rowExtentAt(idx)));
    });
    return out;
  }

  /** 分隔线竖线段 — GridSeparatorGeometry.verticalSegments (视口策略接线), band 区间断开 */
  private verticalSegs(): YSeg[] {
    const out: YSeg[] = [];
    if (this.renderRows().length === 0) {
      return out;
    }
    const segs: Span[] = verticalSegments(0, this.gridHeight(), this.bandSpans());
    for (let i = 0; i < segs.length; i++) {
      out.push(new YSeg(segs[i].start, segs[i].end));
    }
    return out;
  }

  /** 卡片副信息文本 — room/teacher/none */
  private subTextOf(course: CourseEntity): string {
    if (this.subInfoPref === GRID_SUB_INFO_TEACHER) {
      return course.teacher;
    }
    if (this.subInfoPref === GRID_SUB_INFO_NONE) {
      return '';
    }
    return course.room;
  }

  /** 卡片圆角 = 12 × scale × cornerRatio */
  private cardRadius(): number {
    return 12 * this.effScale() * this.cornerRatioPref;
  }

  /** 最后一个可见日 — 分隔线右缘竖线用 */
  private lastDay(): number {
    return this.visibleDays.length > 0 ? this.visibleDays[this.visibleDays.length - 1] : 0;
  }

  private dayCourses(day: number): CourseEntity[] {
    return this.courses.filter((course: CourseEntity) => course.day === day);
  }

  /** 今日高亮按实际日期判定 — 对齐 Android CourseTableView isToday 口径:
   *  startDate 为空不高亮; 显示周的自然日期列等于今天才高亮 (翻到其他周全列不高亮) */
  private isTodayCol(day: number): boolean {
    if (this.startDate === '') {
      return false;
    }
    const date: Date = DateUtils.dateOfWeek(this.startDate, this.currentWeek, day);
    return DateUtils.fullDate(date) === DateUtils.fullDate(new Date());
  }

  private colWidthPx: number = 0;

  // ─── 表头几何 (Android CourseTableView.kt:329-628 timeW/columnFont/legacyAxis/columnPlacements 同构) ───

  private headerMeasure(): HeaderMeasureFn {
    const mu = this.getUIContext().getMeasureUtils();
    return (text: string, fontSize: number, fontWeight: number): number => {
      const size: SizeOptions = mu.measureTextSize({ textContent: text, fontSize: fontSize, fontWeight: fontWeight });
      return this.getUIContext().px2vp(Number(size.width));
    };
  }

  /** 非占位渲染行 → 表头槽位 (Android renderSlots.filter { !it.isPlaceholder } 同口径) */
  private headerSlots(): HeaderSlotInput[] {
    const out: HeaderSlotInput[] = [];
    for (const row of this.renderRows()) {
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

  /** 最矮一个非占位行的内容高 (vp, 已扣内边距) — periodHeaderColumnSizeVp 的 contentHeightDp 入参 */
  private headerMinContentHeight(): number {
    const scale: number = this.effScale();
    const rows: RenderRow[] = this.renderRows();
    let minH: number = 52 * scale;
    for (let i = 0; i < rows.length; i++) {
      if (!rows[i].isPlaceholder) {
        minH = Math.min(minH, this.rowHeightAt(i));
      }
    }
    return Math.max(minH - 2 * PERIOD_HEADER_CARD_PAD_DP * scale, 1);
  }

  /**
   * 网格内容总宽 (vp, 节次栏 + 全部可见日列 + 列间距) — periodHeaderColumnSizeVp 的 totalWidthVp 入参,
   * 只用来算宽度滑杆的上限 (占总宽的比例)。
   *
   * 直接读 gridRowAreaW(持栏 Row 自身的 onAreaChange 实测宽度, 减去它自己声明的
   * {left,right}:8*scale 内边距), 对齐安卓 GridMetrics.kt:137 的 totalWidth = contentWidth
   * (BoxWithConstraints 测得的 maxWidth, 是网格外层容器从父级拿到的真实可用宽度, 与 header/day
   * 怎么分宽无关)。此前的写法从 dayColW 反推总宽, 而 dayColW 本身又是 headerColWidth() 分走
   * 剩余空间后才测出来的, 节次栏变宽 → dayColW 变小 → 这里算出的总宽跟着变小 → 宽度滑杆的上限
   * 跟着变小, 形成循环依赖且上限低于安卓真实值, 现已不再从任何子级拆分结果反推。
   *
   * 首帧(或横竖屏切换后的第一帧) gridRowAreaW 还是初值 0, 真实宽度要等 onAreaChange 回调才有;
   * 这里退化成一个big enough 的安全值, 保证求解器不会在那一帧被过窄的上限钳死
   * (安卓 BoxWithConstraints 首帧就能拿到 maxWidth, 本端 onAreaChange 天然晚一帧, 这是
   * ArkUI 声明式布局与 Compose 的真实差异, 下一帧 gridRowAreaW 到位后会自动纠正)。
   */
  private gridContentWidth(): number {
    const scale: number = this.effScale();
    return resolveGridContentWidthVp(this.gridRowAreaW, 8 * scale);
  }

  /**
   * 节次栏列宽与整列共用字号系数 — Android GridMetrics.gridHeaderColumn 同口径: 字号 (periodHeaderFontScale)
   * 与宽度 (periodHeaderWidthScale) 两个用户滑杆在这里汇合, 由 periodHeaderColumnSizeVp 统一解出。
   * 三行布局传入未缩放的 headerColumnBaseFont() 作为 threeLineFont; legacy 传 null。
   */
  private headerColumnSize(): PeriodHeaderSizeResult {
    const scale: number = this.effScale();
    const slots: HeaderSlotInput[] = this.headerSlots();
    const threeLineFont: PeriodHeaderAdaptiveFont | null = this.periodHeaderLayout === 'three_line'
      ? this.headerColumnBaseFont() : null;
    const contentH: number = this.headerMinContentHeight();
    const totalW: number = this.gridContentWidth();
    const slotsKey: string = slots.map((s: HeaderSlotInput): string =>
      `${s.nodeStart}-${s.nodeEnd}-${s.displayStart}-${s.displayEnd}`).join(',');
    const fontKey: string = threeLineFont !== null ? `${threeLineFont.timeSize}-${threeLineFont.labelSize}` : 'null';
    const key: string = [
      this.periodHeaderLayout, this.periodHeaderStyle, scale, this.periodHeaderHanging,
      this.periodHeaderShowX ? 1 : 0, this.periodHeaderHideTime ? 1 : 0, this.periodHeaderTimeAlignment,
      contentH, totalW, this.periodHeaderFontScale, this.periodHeaderWidthScale, slotsKey, fontKey,
    ].join('|');
    if (this.headerSizeCacheKey !== key) {
      this.headerSizeCacheKey = key;
      const measure: HeaderMeasureFn = this.headerMeasure();
      this.headerSizeCache = periodHeaderColumnSizeVp(
        slots, this.periodHeaderStyle, scale, measure, threeLineFont, this.periodHeaderHanging, this.periodHeaderShowX,
        this.periodHeaderHideTime, this.periodHeaderTimeAlignment === 'center', contentH,
        totalW, this.periodHeaderFontScale, this.periodHeaderWidthScale,
      );
    }
    return this.headerSizeCache;
  }

  /** legacy 布局整列共用的文字系数 (三行布局的系数已经乘进 headerColumnFont() 的字号里, 这里固定 1) */
  private headerColumnTextScale(): number {
    return this.periodHeaderLayout === 'three_line' ? 1 : this.headerColumnSize().textScale;
  }

  /** 时间列宽 — periodHeaderColumnSizeVp 已内置 46×scale 下限 (旧 68dp 硬钉是 Android 明令禁止的) */
  private headerColWidth(): number {
    return this.headerColumnSize().widthDp;
  }

  /** legacy 列级 dash 轴 (vp, 相对卡内容框左缘, pad=0) — three_line/无行返回 -1 */
  private headerLegacyAxis(): number {
    if (this.periodHeaderLayout === 'three_line') {
      return -1;
    }
    const scale: number = this.effScale();
    const measure: HeaderMeasureFn = this.headerMeasure();
    const rows: LegacyDashRowInk[] = this.headerSlots().map((s: HeaderSlotInput): LegacyDashRowInk =>
      legacyRowInkFor(s, headerLabelFor(s.nodeStart, s.nodeEnd, this.periodHeaderStyle, this.periodHeaderShowX), measure, scale));
    const geom: LegacyDashColumn = this.periodHeaderTimeAlignment === 'center'
      ? legacyCenteredColumnPx(rows, 0)
      : legacyDashColumnPx(rows, 0);
    return geom.dashCenterX;
  }

  /** 三行整列统一字号 (未叠加字号滑杆) — cardHeightSp = 最短非占位行高 − 2×pad×scale; cardWidthSp = 240 (Android 同字面量) */
  private headerColumnBaseFont(): PeriodHeaderAdaptiveFont | null {
    if (this.periodHeaderLayout !== 'three_line') {
      return null;
    }
    const scale: number = this.effScale();
    const measure: HeaderMeasureFn = this.headerMeasure();
    const contentH: number = this.headerMinContentHeight();
    const constraints: HeaderRowConstraint[] = this.headerSlots().map((s: HeaderSlotInput): HeaderRowConstraint => {
      const label: string = headerLabelFor(s.nodeStart, s.nodeEnd, this.periodHeaderStyle, this.periodHeaderShowX);
      const startW: number = measure(s.displayStart, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
      const endW: number = measure(s.displayEnd, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
      const labelW: number = measure(label, headerLabelFontSp(scale), HEADER_LABEL_WEIGHT);
      const c: HeaderRowConstraint = new HeaderRowConstraint();
      c.timeMaxWidthSp = Math.max(startW, endW);
      c.labelWidthSp = labelW;
      c.inkWidthSp = c.timeMaxWidthSp + labelW;
      return c;
    });
    return headerFontForColumn(240, contentH, constraints);
  }

  /** 三行整列统一字号 — 在 headerColumnBaseFont() 之上叠加字号滑杆解出的 textScale (Android
   *  gridHeaderColumn: `font = baseFont?.scaledBy(size.textScale)`)。 */
  private headerColumnFont(): PeriodHeaderAdaptiveFont | null {
    const base: PeriodHeaderAdaptiveFont | null = this.headerColumnBaseFont();
    return base !== null ? base.scaledBy(this.headerColumnSize().textScale) : null;
  }

  /** 三行整列统一排布 — 按整列共用的实际字号(已叠加字号滑杆)实测 (Android columnPlacements:
   *  `font?.let { threeLineColumn(..., it, ...) }`, it = baseFont.scaledBy(size.textScale)) */
  private headerColumnPlacements(): PeriodHeaderPlacement[] | null {
    if (this.periodHeaderLayout !== 'three_line') {
      return null;
    }
    const scale: number = this.effScale();
    const measure: HeaderMeasureFn = this.headerMeasure();
    const font: PeriodHeaderAdaptiveFont | null = this.headerColumnFont();
    if (font === null) {
      return null;
    }
    const metrics: PeriodHeaderMetrics[] = this.headerSlots().map((s: HeaderSlotInput): PeriodHeaderMetrics => {
      const label: string = headerLabelFor(s.nodeStart, s.nodeEnd, this.periodHeaderStyle, this.periodHeaderShowX);
      return new PeriodHeaderMetrics(
        measure(s.displayStart, font.timeSize * scale, HEADER_TIME_WEIGHT),
        measure(s.displayEnd, font.timeSize * scale, HEADER_TIME_WEIGHT),
        measure(label, font.labelSize * scale, HEADER_LABEL_WEIGHT),
        this.periodHeaderShowX && s.nodeStart === s.nodeEnd,
      );
    });
    return solveColumnPlacement(metrics, this.periodHeaderHanging);
  }

  build() {
    // 根 Stack: N 徽标选课弹层的全屏遮罩需盖住整卡区域 (Column 直排会把遮罩挤出组件底边)
    Stack() {
      Column() {
      // ── 表头 ──
      Row() {
        Text($r('app.string.settings_display_node'))
          .width(this.headerColWidth())
          .height(HEAD_H * this.effScale())
          .textAlign(TextAlign.Center)
          .fontSize(11 * this.effScale())
          .fontColor(colors(this.isDark).onSurfaceVariant);
        ForEach(this.visibleDays, (day: number) => {
          this.DayHeadCell(day);
        }, (day: number, idx: number) => `head-${day}-${idx}`);
      }
      .width('100%')
      .padding({ left: 8 * this.effScale(), right: 8 * this.effScale(), top: 4 * this.effScale() });

      // ── 网格主体 (可滚动) ──
      // 结构: Row { 时间栏 Column + 每天一列 Stack }，每列内卡片用 position.y 绝对定位
      Scroll(this.gridScroller) {
        Row() {
          // 时间栏 (每节) — Stack 绝对定位, 长课间带让行距非等距; 晚间收起只渲染展示行
          Stack({ alignContent: Alignment.TopStart }) {
            ForEach(this.renderRows(), (row: RenderRow, idx: number) => {
              this.SingleTimeHead(row, idx);
            }, (row: RenderRow, idx: number) => `time-${idx}-${row.isPlaceholder ? 'ph' : row.node}-${row.start}-${row.end}`);
          }
          .width(this.headerColWidth())
          .height(this.gridHeight())
          .backgroundColor(colors(this.isDark).surfaceContainerHigh);

          // 每天一列 — Stack 绝对定位, 分隔线层 + 卡片层共用 rowYs() y 表
          ForEach(this.visibleDays, (day: number) => {
            Stack({ alignContent: Alignment.TopStart }) {
              // 分隔线层 — separators 开才画 (对齐 Android drawBehind)
              if (this.separatorsPref) {
                ForEach(this.horizontalLineYs(), (y: number) => {
                  Column()
                    .width('100%')
                    .height(0.7)
                    .backgroundColor(withAlpha(colors(this.isDark).outlineVariant, 0.42))
                    .position({ x: 0, y: y });
                }, (y: number) => `hline-${day}-${y}`);
                ForEach(this.verticalSegs(), (seg: YSeg) => {
                  Column()
                    .width(0.7)
                    .height(seg.y1 - seg.y0)
                    .backgroundColor(withAlpha(colors(this.isDark).outlineVariant, 0.42))
                    .position({ x: 0, y: seg.y0 });
                }, (seg: YSeg) => `vline-${day}-${seg.y0}-${seg.y1}`);
              }
              // 课程卡片 — 非簇员课走普通卡 (簇员课由下方冲突簇层渲染, 避免双重渲染);
              // steps clamp 在 stepsOf(), y 走 rowY(), 灰显走 HolidayGrey
              ForEach(this.dayNormalCourses(day), (course: CourseEntity) => {
                if (this.renderableCourse(course)) {
                  this.CourseOverlayCard(course);
                }
              }, (course: CourseEntity) => `course-${day}-${this.renderableCourse(course)}-${courseKey(course)}`);
              // 冲突簇层 — ConflictClusterCard 逐簇渲染, 锚在簇内最小起始节行顶
              ForEach(this.dayColW > 0 ? this.renderableClustersFor(day) : [], (cluster: ConflictCluster) => {
                ConflictClusterCard({
                  cluster: cluster,
                  style: '',
                  topOverrideId: this.topOverrideFor(cluster),
                  colW: this.dayColW,
                  // 加权 dp 同一真值 — 簇内一切跨度换算走分钟加权 y 表 (Android spanDpOf 注入)
                  spanDpOf: (fromRow: number, toRow: number): number => {
                    return this.yOfFrac(toRow) - this.yOfFrac(fromRow);
                  },
                  // 卡高不含末行后面的长课间带, 否则簇卡会盖住带区
                  contentSpanDpOf: (fromRow: number, toRow: number): number => {
                    return this.contentSpan(fromRow, toRow);
                  },
                  rowH: this.pitch(),
                  gapH: this.gapH(),
                  maxNode: this.maxNode(),
                  timeSlots: this.gridTimeSlots(),
                  isGrey: this.isGreyDay(day),
                  holidayStyle: this.isStrikethrough() ? 'strikethrough' : '',
                  useAlias: this.useAlias,
                  rotationStep: this.rotationStepOf(cluster),
                  isDark: this.isDark,
                  onCourseClick: (course: CourseEntity): void => {
                    if (this.onCourseClick) {
                      this.onCourseClick(course);
                    }
                  },
                  onPickTop: (courseId: number): void => {
                    this.persistTopFor(cluster, courseId);
                  },
                  onRotate: (): void => {
                    this.rotateCluster(cluster);
                  },
                  onBadgeClick: (): void => {
                    this.openPickerFor(cluster);
                  },
                  onCourseLongClick: (course: CourseEntity): void => {
                    // kt:1212 floatAware → liftCourse(c) 浮起拖拽; 否则 onCourseLongClick 编辑器快捷路径。
                    // 鸿蒙浮起通道 = ScheduleGridGestureLayer (父级手势层), 经 onCourseLift 出口上抛;
                    // 未接线 (周视图/无手势层) 回落编辑器路径, 与 kt !floatAware 分支一致。
                    if (this.onCourseLift) {
                      this.onCourseLift(course);
                    } else if (this.onCourseLongClick) {
                      this.onCourseLongClick(course);
                    }
                  },
                  onChooseOccurrence: (): void => {
                    this.openOccurrencePickerFor(cluster);
                  }
                })
                  .width(this.dayColW)
                  .position({ x: 0, y: this.clusterAnchorY(cluster) })
              }, (cluster: ConflictCluster) => this.clusterHostKey(day, cluster));
            }
            .layoutWeight(1)
            .height(this.gridHeight())
            .onAreaChange((oldArea: Area, newArea: Area) => {
              this.dayColW = newArea.width as number;
              // 日列宽本身不是快照要存的输入(行高/间隙/列宽/缩放/圆角都按当前设置现算, 见
              // publishPreviewEnvironment 注释), 这里只是把输入快照也顺带刷新一次, 不漏掉
              // "日列宽先于视口高度/内容总宽测到"这一帧。
              this.publishPreviewEnvironment();
            });
          }, (day: number) => `grid-${day}-${this.visibleDays.length}`);
        }
        .width('100%')
        .padding({ left: 8 * this.effScale(), right: 8 * this.effScale() })
        .onAreaChange((oldArea: Area, newArea: Area) => {
          this.gridRowAreaW = newArea.width as number;
          this.publishPreviewEnvironment();
        });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .onScroll((_xOffset: number, yOffset: number) => {
        this.gridScrollY = yOffset;
      })
      .onAreaChange((oldArea: Area, newArea: Area) => {
        this.viewportH = newArea.height as number;
        this.publishPreviewEnvironment();
      });
    }
    .width('100%')
    .height('100%')
    .padding(8 * this.effScale())
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .borderRadius(18 * this.effScale())
    .gesture(this.gridPinchGesture());
      // ── QuickAdd 格内胶囊 (Android QuickAddCourse.kt) ──
      if (this.quickAddVisible()) {
        Column()
          .width('100%')
          .height('100%')
          .zIndex(50)
          .onClick(() => {
            if (this.onQuickAddDismiss) {
              this.onQuickAddDismiss();
            }
          });
        Stack() {
          QuickAddCapsule({
            capsuleWidth: this.dayColW,
            capsuleHeight: this.quickAddHeight(),
            startNode: this.quickAddStartNode,
            endNode: this.quickAddEndNode,
            resizable: this.quickAddResizable(),
            onConfirm: (): void => {
              if (this.onQuickAddConfirm) {
                this.onQuickAddConfirm(this.quickAddDay, this.quickAddStartNode,
                  this.quickAddEndNode - this.quickAddStartNode + 1);
              }
            },
            onResizeStart: (top: boolean): void => { this.quickAddResizeStart(top); },
            onResize: (top: boolean, offsetY: number): void => { this.quickAddResize(top, offsetY); }
          })
            .position({
              x: this.quickAddLeft(),
              y: this.quickAddTop() - this.quickAddClipTop()
            });
        }
        .width('100%')
        .height(this.viewportH)
        .zIndex(51)
        .position({ x: 0, y: this.quickAddClipTop() })
        .clip(true);
      }
      // ── N 徽标选课弹层 (页面级遮罩 sheet) — 条件挂载: sheet 的遮罩背景是无条件绘制的,
      // 常挂会在无弹层时也永久压暗整块网格; 挂在根 Stack 内与 Column 平级盖满整卡区域
      if (this.pickerVisible) {
        ConflictCoursePickerSheet({
          visible: this.pickerVisible,
          courses: this.pickerCourses,
          isDark: this.isDark,
          useAlias: this.useAlias,
          topRepId: this.pickerTopRepId,
          topOverrideId: this.pickerTopOverride(),
          rotationStep: this.pickerRotationStep(),
          onPick: (courseId: number): void => {
            this.handlePickerPick(courseId);
          },
          onPickFromBadge: (target: number): void => {
            this.handlePickerFromBadge(target);
          },
          onDismiss: (): void => {
            this.pickerVisible = false;
            this.pickerOccurrenceMode = false;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  /**
   * 双指捏放行高 — grid_pinch_zoom 开才响应; 手势中实时改 row_scale 广播 (行高跟手),
   * 松手落库 grid_row_scale (对齐 Android 手势→tick 确认持久化, 鸿蒙端简化为松手即确认)。
   */
  private gridPinchGesture() {
    return PinchGesture({ fingers: 2 })
      .onActionStart((event: GestureEvent) => {
        if (!this.pinchZoomPref) {
          return;
        }
        this.pinchBase = this.rowScalePref;
        // 滚动补偿锚点 — 手势开始时钉住指下内容点, 行高变化时反向滚动保持指下内容不飘
        this.pinchStartSlotH = this.slotH();
        this.pinchAnchor = capturePinchAnchor(
          this.gridScroller.currentOffset().yOffset,
          event.pinchCenterY,
          this.headerPx(),
          this.pitch(),
          this.bandH(),
          this.breakRowsArr(),
          this.pinchWeights());
      })
      .onActionUpdate((event: GestureEvent) => {
        if (!this.pinchZoomPref) {
          return;
        }
        const next: number = clampF(this.pinchBase * event.scale, 0.5, 2.2);
        AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_ROW_SCALE, next);
        if (this.pinchAnchor !== null) {
          this.gridScroller.scrollTo({
            xOffset: 0,
            yOffset: pinchTargetScrollPx(this.pinchAnchor, this.pinchStartSlotH, this.slotH())
          });
        }
      })
      .onActionEnd((event: GestureEvent) => {
        if (!this.pinchZoomPref) {
          return;
        }
        // 捏合只改会话值(AppStorage), 不落盘; 落盘由顶栏「保留缩放」确认 (对齐 Android 长期手势语义)
      });
  }

  // ── 表头单元格 (Android DayHeadCell) — 灰显日标题降 alpha (HolidayGrey 门面) ──
  /** 表头日期行; 不显示日期时为空串 */
  private headDate(day: number): string {
    return this.showDate ? dateLabelForDay(this.startDate, this.currentWeek, day) : '';
  }

  @Builder
  DayHeadCell(day: number) {
    // 列宽与网格主体相同, 色块宽度取课程卡的 92%, 表头与下方课程上下对齐
    Column() {
      Column() {
        Text(dayName(this.hostContext(), day))
          .fontWeight(FontWeight.Bold)
          .width('100%')
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .minFontSize(8 * this.effScale())
          .maxFontSize(14 * this.effScale())
          .fontColor(this.isGreyDay(day) ? greyedForeground(colors(this.isDark).onSurfaceVariant, true)
            : (this.isTodayCol(day) ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurface));
        if (this.headDate(day) !== '') {
          Text(this.headDate(day))
            .fontSize(10 * this.effScale())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(this.isGreyDay(day) ? greyedForeground(colors(this.isDark).onSurfaceVariant, true)
              : (this.isTodayCol(day) ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant))
            .margin({ top: 2 * this.effScale() });
        } else {
          Text(this.dayCourses(day).length === 0 ? $r('app.string.no_course') : courseCountLabel(this.hostContext(), this.dayCourses(day).length))
            .fontSize(9 * this.effScale())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(this.isGreyDay(day) ? greyedForeground(colors(this.isDark).onSurfaceVariant, true)
              : (this.isTodayCol(day) ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant))
            .margin({ top: 2 * this.effScale() });
        }
      }
      .width('92%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .borderRadius(10 * this.effScale() * Math.min(this.cornerRatioPref, 1))
      .backgroundColor(this.isTodayCol(day) ? colors(this.isDark).primaryContainer : colors(this.isDark).surface);
    }
    .layoutWeight(1)
    .height((this.headDate(day) !== '' ? 56 : HEAD_H) * this.effScale());
  }

  // ── 时间栏单元格 (Android SingleTimeHeadCell:1643-1697) — y/h 由加权 rowYs() 表传入;
  // 卡片层: surfaceContainerLow + 圆角 8×scale×cornerRatio + 唯一一层 3dp 内边距;
  // 占位行半透明底只显时间; 放不下 = 灰块点击展开; 标准行走 PeriodHeaderCellContent 双布局 ──
  @Builder
  SingleTimeHead(row: RenderRow, idx: number) {
    Stack({ alignContent: Alignment.Center }) {
      if (row.isPlaceholder) {
        if (this.phTextFits(row, idx)) {
          Text(`${row.start}-${row.end}`)
            .fontSize(9 * this.effScale())
            .lineHeight(11 * this.effScale())
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
      } else {
        this.PeriodHeaderCell(row, idx);
      }
    }
    .width(this.headerColWidth())
    .height(this.rowHeightAt(idx))
    .padding(PERIOD_HEADER_CARD_PAD_DP * this.effScale())
    .borderRadius(8 * this.effScale() * Math.min(this.cornerRatioPref, 1))
    .backgroundColor(row.isPlaceholder
      ? withAlpha(colors(this.isDark).surfaceContainerLow, 0.5)
      : colors(this.isDark).surfaceContainerLow)
    .position({ x: 0, y: this.rowYAt(idx) })
    .onClick(() => {
      if (row.isPlaceholder) {
        this.togglePlaceholder(row.start + '-' + row.end);
      }
    });
  }

  // ── 表头内容 (Android PeriodHeaderCellContent.kt:230-509 全量移植) ──
  @Builder
  PeriodHeaderCell(row: RenderRow, idx: number) {
    if (this.periodHeaderLayout === 'three_line') {
      this.ThreeLineHead(row, idx);
    } else {
      this.LegacyHead(row, idx);
    }
  }

  /** 三行悬挂 — 整列字号/排布共享, 未共享时逐卡自适应 (预览同径); 缩字守卫兜底不重叠 */
  @Builder
  ThreeLineHead(row: RenderRow, idx: number) {
    Stack({ alignContent: Alignment.Center }) {
      this.ThreeLineInk(row, idx);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  ThreeLineInk(row: RenderRow, idx: number) {
    // 几何解 — build 期一次算好 (ArkTS Builder 内不允许临时函数, 全部走私有方法)
    Column() {
      Text(row.start)
        .fontSize(this.threeTimeSp(row, this.rowHeightAt(idx)) * this.effScale())
        .lineHeight(this.threeTimeSp(row, this.rowHeightAt(idx)) * 1.25 * this.effScale())
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .maxLines(1)
        .position({ x: this.threeTimeLeft(row, this.rowHeightAt(idx)), y: 0 });
      Text(this.headLabel(row))
        .fontSize(this.threeLabelSp(row, this.rowHeightAt(idx)) * this.effScale())
        .lineHeight(this.threeLabelSp(row, this.rowHeightAt(idx)) * 1.25 * this.effScale())
        .fontWeight(HEADER_LABEL_WEIGHT)
        .fontColor(colors(this.isDark).onSurface)
        .maxLines(1)
        .position({ x: this.threeLabelLeft(row, this.rowHeightAt(idx)), y: this.threeTimeSp(row, this.rowHeightAt(idx)) * 1.25 * this.effScale() });
      Text(row.end)
        .fontSize(this.threeTimeSp(row, this.rowHeightAt(idx)) * this.effScale())
        .lineHeight(this.threeTimeSp(row, this.rowHeightAt(idx)) * 1.25 * this.effScale())
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .maxLines(1)
        .position({ x: this.threeTimeLeft(row, this.rowHeightAt(idx)), y: (this.threeTimeSp(row, this.rowHeightAt(idx)) + this.threeLabelSp(row, this.rowHeightAt(idx))) * 1.25 * this.effScale() });
    }
    .width(this.threeInkWidth(row, this.rowHeightAt(idx)))
    .height((2 * this.threeTimeSp(row, this.rowHeightAt(idx)) + this.threeLabelSp(row, this.rowHeightAt(idx))) * 1.25 * this.effScale());
  }

  /** 标准行标签 — Android showX && nodeStart==nodeEnd → fullLabel, 否则 range (无「第X节」包裹) */
  private headLabel(row: RenderRow): string {
    return headerLabelFor(row.node, row.node, this.periodHeaderStyle, this.periodHeaderShowX);
  }

  /** 三行有效字号 — 共享列字号 + 本卡缩字守卫 (Android requiredH>availH → guard) */
  private threeFont(row: RenderRow, h: number): PeriodHeaderAdaptiveFont {
    const scale: number = this.effScale();
    const measure: HeaderMeasureFn = this.headerMeasure();
    const label: string = this.headLabel(row);
    const contentW: number = Math.max(this.headerColWidth() - 2 * PERIOD_HEADER_CARD_PAD_DP * scale, 1);
    const contentH: number = Math.max(h - 2 * PERIOD_HEADER_CARD_PAD_DP * scale, 1);
    const shared: PeriodHeaderAdaptiveFont | null = this.headerColumnFont();
    let font: PeriodHeaderAdaptiveFont = shared !== null ? shared
      : this.threeFallbackFont(row, label, contentW, contentH);
    // 不重叠硬约束: 三行行盒 1.25×(2t+l)×scale > contentH → 等比缩
    const requiredH: number = (2 * font.timeSize + font.labelSize) * 1.25 * scale;
    if (requiredH > contentH && requiredH > 0) {
      const guard: number = contentH / requiredH;
      font = new PeriodHeaderAdaptiveFont(Math.max(font.timeSize * guard, 0.1), Math.max(font.labelSize * guard, 0.1));
    }
    return font;
  }

  /** 逐卡自适应退化 (Android sharedFont 未传时 compute 输入 = 基准字号墨迹) */
  private threeFallbackFont(row: RenderRow, label: string, contentW: number, contentH: number): PeriodHeaderAdaptiveFont {
    const scale: number = this.effScale();
    const measure: HeaderMeasureFn = this.headerMeasure();
    const startW: number = measure(row.start, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const endW: number = measure(row.end, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const labelW: number = measure(label, headerLabelFontSp(scale), HEADER_LABEL_WEIGHT);
    const m: PeriodHeaderMetrics = new PeriodHeaderMetrics(startW, endW, labelW, this.periodHeaderShowX);
    return computeHeaderFont(contentW, contentH, m.inkWidth(this.periodHeaderHanging), m.timeMax, labelW);
  }

  private threeTimeSp(row: RenderRow, h: number): number { return this.threeFont(row, h).timeSize; }
  private threeLabelSp(row: RenderRow, h: number): number { return this.threeFont(row, h).labelSize; }

  /** 三行墨迹解 — 有效字号实测 + 共享排布/逐行退化 (Android placement ?: solvePlacement) */
  private threePlacement(row: RenderRow, h: number): PeriodHeaderPlacement {
    const scale: number = this.effScale();
    const measure: HeaderMeasureFn = this.headerMeasure();
    const font: PeriodHeaderAdaptiveFont = this.threeFont(row, h);
    const startW: number = measure(row.start, font.timeSize * scale, HEADER_TIME_WEIGHT);
    const endW: number = measure(row.end, font.timeSize * scale, HEADER_TIME_WEIGHT);
    const labelW: number = measure(this.headLabel(row), font.labelSize * scale, HEADER_LABEL_WEIGHT);
    const m: PeriodHeaderMetrics = new PeriodHeaderMetrics(startW, endW, labelW,
      this.periodHeaderShowX && row.node === row.node);
    const shared: PeriodHeaderPlacement[] | null = this.headerColumnPlacements();
    const idx: number = this.headerSlotIndexForRow(row);
    if (shared !== null && idx >= 0 && idx < shared.length) {
      // Android sharedPlacement 原样直用 (投影坐标系), 墨迹并集用有效字号实测宽 — 不再换算
      return shared[idx];
    }
    return solvePlacement(m, this.periodHeaderHanging);
  }

  private headerSlotIndexForRow(row: RenderRow): number {
    const rows: RenderRow[] = this.renderRows();
    let k: number = 0;
    for (const r of rows) {
      if (r.isPlaceholder) {
        continue;
      }
      if (r === row || (r.node === row.node && r.start === row.start && r.end === row.end)) {
        return k;
      }
      k++;
    }
    return -1;
  }

  private threeInkLeft(row: RenderRow, h: number): number {
    const p: PeriodHeaderPlacement = this.threePlacement(row, h);
    return Math.min(p.timeBaseLeft, p.labelLeft);
  }

  private threeInkWidth(row: RenderRow, h: number): number {
    const scale: number = this.effScale();
    const measure: HeaderMeasureFn = this.headerMeasure();
    const font: PeriodHeaderAdaptiveFont = this.threeFont(row, h);
    const p: PeriodHeaderPlacement = this.threePlacement(row, h);
    const startW: number = measure(row.start, font.timeSize * scale, HEADER_TIME_WEIGHT);
    const endW: number = measure(row.end, font.timeSize * scale, HEADER_TIME_WEIGHT);
    const labelW: number = measure(this.headLabel(row), font.labelSize * scale, HEADER_LABEL_WEIGHT);
    const timeMaxW: number = Math.max(startW, endW);
    const inkLeft: number = Math.min(p.timeBaseLeft, p.labelLeft);
    const inkRight: number = Math.max(p.timeBaseLeft + timeMaxW, p.labelLeft + labelW);
    return Math.max(inkRight - inkLeft, 0);
  }

  private threeTimeLeft(row: RenderRow, h: number): number {
    return this.threePlacement(row, h).timeBaseLeft - this.threeInkLeft(row, h);
  }

  private threeLabelLeft(row: RenderRow, h: number): number {
    return this.threePlacement(row, h).labelLeft - this.threeInkLeft(row, h);
  }

  /** legacy 两行 — dash 轴对齐 + union 垂直解 (gap 2×scale 优先被吞), hideTime 单行居中 */
  @Builder
  LegacyHead(row: RenderRow, idx: number) {
    if (this.periodHeaderHideTime) {
      Stack({ alignContent: Alignment.Center }) {
        Text(this.headLabel(row))
          .fontSize(HEADER_BASE_LABEL_SP * this.legacyHideScale(this.rowHeightAt(idx)) * this.effScale() * this.headerColumnTextScale())
          .lineHeight(HEADER_BASE_LABEL_SP * 1.25 * this.legacyHideScale(this.rowHeightAt(idx)) * this.effScale() * this.headerColumnTextScale())
          .fontWeight(HEADER_LABEL_WEIGHT)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(1);
      }
      .width('100%')
      .height('100%');
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        Text(this.headLabel(row))
          .fontSize(HEADER_BASE_LABEL_SP * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
          .lineHeight(HEADER_BASE_LABEL_SP * 1.25 * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
          .fontWeight(HEADER_LABEL_WEIGHT)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(1)
          .position({ x: this.legacyLabelLeft(row), y: this.legacyFit(row, this.rowHeightAt(idx)).labelTopPx });
        Row() {
          Text(row.start)
            .fontSize(HEADER_BASE_TIME_SP * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
            .lineHeight(HEADER_BASE_TIME_SP * 1.25 * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(1);
          Text('-')
            .fontSize(HEADER_BASE_TIME_SP * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
            .lineHeight(HEADER_BASE_TIME_SP * 1.25 * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(1);
          Text(row.end)
            .fontSize(HEADER_BASE_TIME_SP * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
            .lineHeight(HEADER_BASE_TIME_SP * 1.25 * this.legacyFit(row, this.rowHeightAt(idx)).fontScale * this.effScale() * this.headerColumnTextScale())
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(1);
        }
        .position({ x: this.legacyTimeLeft(row), y: this.legacyFit(row, this.rowHeightAt(idx)).timeTopPx });
      }
      .width('100%')
      .height('100%');
    }
  }

  private legacyInk(row: RenderRow): LegacyDashRowInk {
    return legacyRowInkFor(this.slotInputOf(row), this.headLabel(row), this.headerMeasure(), this.effScale() * this.headerColumnTextScale());
  }

  private slotInputOf(row: RenderRow): HeaderSlotInput {
    const s: HeaderSlotInput = new HeaderSlotInput();
    s.nodeStart = row.node;
    s.nodeEnd = row.node;
    s.displayStart = row.start;
    s.displayEnd = row.end;
    return s;
  }

  private legacyAxisX(row: RenderRow): number {
    const shared: number = this.headerLegacyAxis();
    if (shared >= 0) {
      return shared;
    }
    const ink: LegacyDashRowInk = this.legacyInk(row);
    if (this.periodHeaderTimeAlignment === 'center') {
      return Math.max(this.headerColWidth() - 2 * PERIOD_HEADER_CARD_PAD_DP * this.effScale(), 0) / 2;
    }
    return Math.max(ink.labelPx / 2, ink.timeLeftPx + ink.dashPx / 2);
  }

  private legacyLabelLeft(row: RenderRow): number {
    return this.legacyAxisX(row) - this.legacyInk(row).labelPx / 2;
  }

  private legacyTimeLeft(row: RenderRow): number {
    const ink: LegacyDashRowInk = this.legacyInk(row);
    const offset: number = this.periodHeaderTimeAlignment === 'center'
      ? (ink.timeLeftPx + ink.dashPx + ink.timeRightPx) / 2
      : ink.timeLeftPx + ink.dashPx / 2;
    return this.legacyAxisX(row) - offset;
  }

  private legacyFit(row: RenderRow, h: number): LegacyDashColumnVertical {
    const scale: number = this.effScale();
    const contentH: number = Math.max(h - 2 * PERIOD_HEADER_CARD_PAD_DP * scale, 1);
    const rows: LegacyDashRowInk[] = [this.legacyInk(row)];
    return legacyColumnVerticalFit(rows, contentH, 0.6, 2 * scale);
  }

  private legacyHideScale(h: number): number {
    const scale: number = this.effScale();
    const contentH: number = h - 2 * PERIOD_HEADER_CARD_PAD_DP * scale;
    const labelH: number = 14 * scale * this.headerColumnTextScale();
    if (labelH > 0 && contentH >= 1 && contentH < labelH) {
      return Math.max(contentH / labelH, 0.6);
    }
    return 1;
  }

  /** 占位行展开/折叠 — 展开 = 该行权重换展开权重, 下方时间轴同帧下移 */
  private togglePlaceholder(key: string): void {
    const idx: number = this.expandedKeys.indexOf(key);
    if (idx >= 0) {
      const out: string[] = [];
      for (let i = 0; i < this.expandedKeys.length; i++) {
        if (i !== idx) {
          out.push(this.expandedKeys[i]);
        }
      }
      this.expandedKeys = out;
    } else {
      this.expandedKeys = this.expandedKeys.concat([key]);
    }
  }

  // ── 课程卡片 (对应安卓 CourseOverlayCard) ──
  // 位置、高度、灰显都在属性里现取, 行高缩放或换周时已有的卡跟着更新。
  // 冲突簇成员由 ConflictClusterCard 画, 这里只画其余课程。
  private cardInnerH(course: CourseEntity): number {
    return this.cardHOf(course) / this.effScale() - 8;
  }

  /** 卡片内容可用宽度, 未乘 scale 的逻辑单位, 与 cardInnerH 同口径; 喂给 GridCardTextView 做
   *  真实文字测量的 constraintWidth(932c0c43c/#576 修复: 原先这里只用来估算"能放几行",
   *  现在行数/高度改由 GridCardTextView 自己对实际测量结果收口, 不再需要 estimatedLines/
   *  linesThatFit 预估, 预估值会把"最多能放几行"的上限误当实际行数, 见 GridCardTextLayout.ets) */
  private cardInnerW(): number {
    return this.dayColW * 0.92 / this.effScale() - 8;
  }

  /** 网格卡片文字设置 — 对齐安卓 AppPrefs.getGridCardText; gridCardTextVersion 只用来触发重渲染 */
  private gridCardTextSpec(): GridCardTextSpec {
    return getGridCardText(this.hostContext());
  }

  private cardStrike(course: CourseEntity): TextDecorationType {
    return this.isStrikethrough() && this.isGreyDay(course.day)
      ? TextDecorationType.LineThrough : TextDecorationType.None;
  }

  @Builder
  CourseOverlayCard(course: CourseEntity) {
    Column() {
      GridCardTextView({
        name: courseDisplayName(course, this.useAlias),
        sub: this.subTextOf(course),
        color: greyedForeground(this.courseFg(course), this.isGreyDay(course.day)),
        subColor: greyedForeground(this.courseFg(course), this.isGreyDay(course.day)),
        subOpacity: 0.8,
        strike: this.cardStrike(course),
        gridScale: this.effScale(),
        innerH: this.cardInnerH(course),
        innerW: this.cardInnerW(),
        nameLines: this.gridCardTextSpec().name.maxLines,
        subLines: this.gridCardTextSpec().sub.maxLines,
        nameScale: this.gridCardTextSpec().name.scale,
        subScale: this.gridCardTextSpec().sub.scale,
        nameX: this.gridCardTextSpec().name.x,
        nameY: this.gridCardTextSpec().name.y,
        subX: this.gridCardTextSpec().sub.x,
        subY: this.gridCardTextSpec().sub.y,
      })
    }
    .width('92%')
    .height(this.cardHOf(course))
    .padding(4 * this.effScale())
    .borderRadius(this.cardRadius())
    .backgroundColor(greyedBackground(this.courseBg(course), this.isGreyDay(course.day)))
    .position({ x: '4%', y: this.cardYOf(course) })
    .accessibilityGroup(true)
    .accessibilityText(courseSpokenText(this.hostContext(), course, course.day,
      courseDisplayName(course, this.useAlias), this.isGreyDay(course.day)))
    .onClick(() => { if (this.onCourseClick) { this.onCourseClick(course); } });
  }

}

// =====================================================================================
//  FullWeekView — 全周列表视图 (Android FullWeekView)
//  上方 WeekStrip (7天摘要) + 下方 DetailPanel (逐天详情)
// =====================================================================================
/** 列表键: 课程任一字段变化都要重建该项, 否则界面停在旧内容 */
export function courseKey(course: CourseEntity): string {
  return JSON.stringify(course);
}

/** 冲突行键: 含每门课的内容与所在栏 */
export function laneRowKey(row: WeekLaneRow): string {
  return row.courses.map((c: CourseEntity): string => `${row.laneOf.get(c.id) ?? 0}:${courseKey(c)}`).join('|');
}

/**
 * 冲突行外框 — 栏间竖线与内容分层: 内容自然定高, 竖线层再取这个高度。
 * 竖线若放进内容行里写百分比高度, 在滚动容器中会反过来撑开整行。
 */
@Component
export struct WeekLaneFrame {
  @Prop laneCount: number = 1;
  @Prop gap: number = 6;
  @Prop lineColor: string = '';
  @State contentH: number = 0;
  @BuilderParam content: () => void;

  private laneIndexes(): number[] {
    const out: number[] = [];
    for (let i = 0; i < this.laneCount; i++) {
      out.push(i);
    }
    return out;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.content()
      }
      .width('100%')
      .onAreaChange((_old: Area, area: Area): void => {
        this.contentH = area.height as number;
      })

      if (this.laneCount > 1) {
        Row({ space: this.gap }) {
          ForEach(this.laneIndexes(), (li: number) => {
            if (li > 0) {
              Column()
                .width(0.5)
                .height(this.contentH)
                .backgroundColor(this.lineColor)
            }
            Column().layoutWeight(1)
          }, (li: number) => `divider-${li}`)
        }
        .width('100%')
        .height(this.contentH)
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
  }
}

@Component
export struct FullWeekView {
  @Prop courses: CourseEntity[] = [];
  @Prop visibleDays: number[] = [1, 2, 3, 4, 5, 6, 7];
  @Prop displayMode: string = 'node';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  onCourseClick?: (course: CourseEntity) => void;
  /** 长按课程行/摘要课名 → 单次课编辑 (kt:1897/2131/2360/2401 onCourseLongClick;
   *  未接线 = 无长按语义, 与 Android 调用方不传时一致) */
  onCourseLongClick?: (course: CourseEntity) => void;

  // ── 课程配色三档 (spec §5) — 与 Android CourseTableView 同源 ──
  @StorageProp(STORAGE_KEY_COURSE_COLOR_MODE) courseColorMode: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_SEED) courseColorSeed: number = -1;
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  @StorageProp(STORAGE_KEY_COURSE_HUE_VERSION) hueVersion: number = 0;
  /** 周视图显示别名 — 对齐 Android AppPrefs.isWeekUseAlias */
  @StorageProp(STORAGE_KEY_WEEK_USE_ALIAS) useAlias: boolean = false;

  // ── 课表显示设置消费点 (周视图 3 项) ──
  /** issue#8 周视图整体缩放 0.7~1.3 — 字号/间距/圆角等比联动 */
  @StorageProp(STORAGE_KEY_WEEK_SCALE) weekScalePref: number = 1.0;
  /** 卡片圆角比例 — 与网格共用 grid_corner_ratio (同 Android 周视图读同一键) */
  @StorageProp(STORAGE_KEY_GRID_CORNER_RATIO) cornerRatioPref: number = 1.0;
  /** 周视图两栏显示 */
  @StorageProp(STORAGE_KEY_WEEK_TWO_COLUMN) twoColumnPref: boolean = false;
  /** 两栏模式 days/balance */
  @StorageProp(STORAGE_KEY_WEEK_TWO_COLUMN_MODE) twoColumnModePref: string = TWO_COLUMN_MODE_DAYS;
  /** 周视图隐藏无课日 */
  @StorageProp(STORAGE_KEY_WEEK_HIDE_EMPTY_DAYS) hideEmptyPref: boolean = false;

  // ── 节假日灰显 (HolidayGrey 门面; 需要调用方传 startDate/currentWeek) ──
  /** 课表起始日期 "yyyy-MM-dd" — 灰日集合按周计算用; 默认空 = 不灰 */
  @Prop startDate: string = '';
  /** 当前周次 — 与 startDate 一起算灰日; 默认 1 */
  @Prop currentWeek: number = 1;
  /** issue#44: 课表 id — 灰显豁免按该表调休映射判定 (Android weekGreyDays 的 tableId 同义) */
  @Prop tableId: number = -1;
  /** 各天按实际日期生效的作息 (下标为星期几), 空串回退 timeJson */
  @Prop timeJsonByDay: string[] = [];
  /** 日卡头部是否附带日期 */
  @Prop showDate: boolean = false;
  /** 尾部留白, 让最后一张卡能滚出悬浮底栏 */
  @Prop navExtra: number = 0;
  /** issue#44 映射广播 — 设置页改映射后本视图重算灰显豁免 (键含版本号, 变更即重渲染) */
  @StorageProp(STORAGE_KEY_HOLIDAY_TRANSFERS) transfersVersionW: number = 0;
  /** 灰显四开关 — 周视图同口径订阅广播 (缓存键失效 + 删除线即时) */
  @StorageProp(STORAGE_KEY_HOLIDAY_GREY_HOLIDAY) holidayGreyHolidayPrefW: boolean = true;
  @StorageProp(STORAGE_KEY_HOLIDAY_GREY_WEEKEND) holidayGreyWeekendPrefW: boolean = false;
  @StorageProp(STORAGE_KEY_HOLIDAY_IGNORE_WORKDAY) holidayIgnoreWorkdayPrefW: boolean = false;
  @StorageProp(STORAGE_KEY_HOLIDAY_STYLE) holidayStylePrefW: string = 'grey';
  /** 灰日集合缓存键 */
  private greyCacheKeyW: string = '';
  private greyCacheW: Set<number> = new Set<number>();

  /** 本周灰日集合 (缓存口径同 CardsGridView) */
  private greyDaySetW(): Set<number> {
    const key: string =
      `${this.transfersVersionW}#${this.tableId}#${this.startDate}#${this.currentWeek}` +
      `#${this.holidayGreyHolidayPrefW}#${this.holidayGreyWeekendPrefW}#${this.holidayIgnoreWorkdayPrefW}`;
    if (this.greyCacheKeyW !== key) {
      this.greyCacheW = greyDaysForTableWeek(this.ctx(), this.startDate, this.currentWeek, this.tableId);
      this.greyCacheKeyW = key;
    }
    return this.greyCacheW;
  }

  private ctx(): Context {
    return this.getUIContext().getHostContext() as Context;
  }

  private sortedDays(): number[] {
    return this.visibleDays.slice().sort((a: number, b: number): number => a - b);
  }

  private timeJsonOf(day: number): string {
    const own: string = this.timeJsonByDay[day] ?? '';
    return own !== '' ? own : this.timeJson;
  }

  private isGreyDayW(day: number): boolean {
    return this.greyDaySetW().has(day);
  }

  private isStrikethroughW(): boolean {
    return this.holidayStylePrefW === 'strikethrough';
  }

  /** 周视图缩放读值夹 0.7~1.3 */
  private effScaleW(): number {
    return clampF(this.weekScalePref, 0.7, 1.3);
  }

  /** 单栏/两栏生效判定 — 两栏需要 ≥2 天 (同 Android DetailPanel) */
  private useTwoColumns(): boolean {
    return this.twoColumnPref && this.detailDays().length >= 2;
  }

  /** 详情面板要显示的天 — hideEmptyPref 开时滤掉无课日 (单栏/两栏都生效) */
  private detailDays(): number[] {
    const arr: number[] = [];
    const days: number[] = this.sortedDays();
    for (let i = 0; i < days.length; i++) {
      const day: number = days[i];
      if (this.hideEmptyPref && this.dayCourses(day).length === 0) {
        continue;
      }
      arr.push(day);
    }
    return arr;
  }

  /** 两栏拆分 — days = 按天对半 ((n+1)/2 落左), balance = 按课程数贪心平衡 */
  private splitDays(): DaysSplit {
    const split: DaysSplit = new DaysSplit();
    const arr: number[] = this.detailDays();
    if (!this.twoColumnPref || arr.length < 2) {
      split.left = arr;
      return split;
    }
    if (this.twoColumnModePref === TWO_COLUMN_MODE_BALANCE) {
      let l: number = 0;
      let r: number = 0;
      for (let i = 0; i < arr.length; i++) {
        const w: number = Math.max(this.dayCourses(arr[i]).length, 1);
        if (l <= r) {
          split.left.push(arr[i]);
          l += w;
        } else {
          split.right.push(arr[i]);
          r += w;
        }
      }
      return split;
    }
    const half: number = Math.trunc((arr.length + 1) / 2);
    for (let i = 0; i < arr.length; i++) {
      if (i < half) {
        split.left.push(arr[i]);
      } else {
        split.right.push(arr[i]);
      }
    }
    return split;
  }

  /** 今日高亮按实际日期判定 — 对齐 Android CourseTableView isToday 口径:
   *  startDate 为空不高亮; 显示周的自然日期列等于今天才高亮 (翻到其他周全列不高亮) */
  private isTodayCol(day: number): boolean {
    if (this.startDate === '') {
      return false;
    }
    const date: Date = DateUtils.dateOfWeek(this.startDate, this.currentWeek, day);
    return DateUtils.fullDate(date) === DateUtils.fullDate(new Date());
  }

  private dayCourses(day: number): CourseEntity[] {
    return this.courses.filter((c: CourseEntity) => c.day === day)
      .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
  }

  /** 持久色相 — CLASSIC 档或查无 → null (走 stableHue 老路径, 渲染零变化) */
  private persistedHueOf(course: CourseEntity): number | null {
    const version: number = this.hueVersion;
    if (version < 0) return null;
    if (this.courseColorMode === COURSE_COLOR_MODE_CLASSIC) return null;
    return CourseHueStore.hueFor(course.groupId);
  }

  /** 同 groupId 的全部课程行 — AUTO 模式按行号散色用 */
  private groupRowsOf(course: CourseEntity): CourseEntity[] {
    return this.courses.filter((c: CourseEntity) => c.groupId === course.groupId);
  }

  /** 课程行底色 — 统一取色入口 (决策 D3) */
  private courseBg(course: CourseEntity): string {
    const neutral: string = colors(this.isDark).secondaryContainer;
    return pickCourseColorWithGroupRows(
      course, this.groupRowsOf(course), this.isDark,
      this.courseColorless, neutral, this.persistedHueOf(course));
  }

  /** 课程行文字色 — 按底色亮度自适应 (决策 D5-13, 对齐 Android textColorOn) */
  private courseFg(course: CourseEntity): string {
    return textColorOnHex(this.courseBg(course), this.isDark, colors(this.isDark).onSurface);
  }

  build() {
    Scroll() {
      Column() {
        // 七天摘要条
        Row({ space: 6 * this.effScaleW() }) {
          ForEach(this.sortedDays(), (day: number) => {
            this.DaySummaryCell(day);
          }, (day: number) => `strip-${day}`);
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        // 顶部间距由课表页头部统一提供 (对齐 Android FullWeekView 的 WeekStrip)
        .padding({ left: 16, right: 16, bottom: 12 })
        .onAreaChange((_old: Area, area: Area): void => {
          this.stripW = area.width as number;
        });

        // 详情面板: 单栏 或 两栏
        if (this.useTwoColumns()) {
          Row({ space: 10 * this.effScaleW() }) {
            this.DayColumnW(false);
            if (this.splitDays().right.length > 0) {
              this.DayColumnW(true);
            }
          }
          .width('100%')
          .padding(12 * this.effScaleW())
          .alignItems(VerticalAlign.Top);
        } else {
          Column({ space: 10 * this.effScaleW() }) {
            ForEach(this.detailDays(), (day: number) => {
              this.DetailDayCard(day);
            }, (day: number) => `detail-${day}`);
          }
          .width('100%')
          .padding(12 * this.effScaleW())
          .borderRadius(16 * this.effScaleW() * this.cornerRatioPref)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh);
        }

        if (this.navExtra > 0) {
          Column().width('100%').height(this.navExtra);
        }
      }
      .width('100%');
    }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off);
  }

  /** 两栏模式的单侧栏 — 半周的天卡片竖排在一个独立面板 */
  @Builder
  DayColumnW(right: boolean) {
    Column({ space: 10 * this.effScaleW() }) {
      ForEach(right ? this.splitDays().right : this.splitDays().left, (day: number) => {
        this.DetailDayCard(day);
      }, (day: number) => `dcol-${day}`);
    }
    .layoutWeight(1)
    .padding(10 * this.effScaleW())
    .borderRadius(16 * this.effScaleW() * this.cornerRatioPref)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh);
  }

  /** 摘要条实测宽 */
  @State stripW: number = 0;
  /** 各天摘要内容的自然高 (下标为星期几), 内容本身不随拉伸变化, 不会形成反馈 */
  @State stripNaturalH: number[] = [0, 0, 0, 0, 0, 0, 0, 0];

  private stripMinHeight(): number {
    return weekStripMinHeight(this.effScaleW(), this.stripNaturalH, this.visibleDays);
  }

  private badgeText(day: number): string {
    const count: number = this.dayCourses(day).length;
    const full: string = courseCountLabel(this.ctx(), count);
    const scale: number = this.effScaleW();
    const available: number =
      weekStripCellInner(this.stripW, scale, this.visibleDays.length) - 14 * scale;
    const size: SizeOptions = this.getUIContext().getMeasureUtils().measureTextSize({
      textContent: full, fontSize: 10 * scale, fontWeight: 600
    });
    return weekBadgeText(full, count, this.getUIContext().px2vp(Number(size.width)), available);
  }

  private stripTitleColor(day: number): string {
    const c = colors(this.isDark);
    if (this.isGreyDayW(day)) {
      return greyedForeground(c.onSurfaceVariant, true);
    }
    return this.isTodayCol(day) ? c.onPrimaryContainer : c.onSurface;
  }

  // 摘要卡 (安卓 DaySummaryCell): 七格等高取自然最大值
  @Builder
  DaySummaryCell(day: number) {
    Column() {
      Column() {
        Text(dayName(this.ctx(), day))
          .lineHeight(18 * this.effScaleW())
          .fontWeight(600)
          .width('100%')
          .maxLines(1)
          .minFontSize(8 * this.effScaleW())
          .maxFontSize(13 * this.effScaleW())
          .textAlign(TextAlign.Center)
          .fontColor(this.stripTitleColor(day));

        if (this.dayCourses(day).length > 0) {
          Text(this.badgeText(day))
            .fontSize(10 * this.effScaleW())
            .lineHeight(14 * this.effScaleW())
            .fontWeight(600)
            .maxLines(1)
            .fontColor(greyedForeground(colors(this.isDark).onSurfaceVariant, this.isGreyDayW(day)))
            .borderRadius(50)
            .backgroundColor(colors(this.isDark).surfaceVariant)
            .padding({
              left: 7 * this.effScaleW(), right: 7 * this.effScaleW(),
              top: 2 * this.effScaleW(), bottom: 2 * this.effScaleW()
            })
            .margin({ top: 6 * this.effScaleW() });

          // mini-list 前 5 门课名
          Column({ space: 2 * this.effScaleW() }) {
            ForEach(this.dayCourses(day).slice(0, 5), (c: CourseEntity) => {
              Text(courseDisplayName(c, this.useAlias))
                .width('100%')
                .fontSize(9 * this.effScaleW())
                .lineHeight(11 * this.effScaleW())
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .opacity(this.isTodayCol(day) ? 0.8 : 1)
                .fontColor(this.isTodayCol(day)
                  ? colors(this.isDark).onPrimaryContainer
                  : colors(this.isDark).onSurfaceVariant)
                .onClick(() => { if (this.onCourseClick) { this.onCourseClick(c); } })
                .gesture(LongPressGesture({ fingers: 1, repeat: false, duration: 500 })
                  .onAction((): void => {
                    if (this.onCourseLongClick) { this.onCourseLongClick(c); }
                  }))
            }, (c: CourseEntity) => `mini-${courseKey(c)}`);
          }
          .width('100%')
          .margin({ top: 4 * this.effScaleW() });
        } else {
          Column()
            .width('100%')
            .height(14 * this.effScaleW())
            .margin({ top: 6 * this.effScaleW() });
        }
      }
      .width('100%')
      .onAreaChange((_old: Area, area: Area): void => {
        this.stripNaturalH[day] = area.height as number;
      });
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: this.stripMinHeight() })
    .padding({ left: 6 * this.effScaleW(), right: 6 * this.effScaleW(), top: 8 * this.effScaleW(), bottom: 8 * this.effScaleW() })
    .borderRadius(12 * this.effScaleW() * this.cornerRatioPref)
    .backgroundColor(this.isTodayCol(day) ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer);
  }

  /** 日卡内容实测宽; 单栏与两栏下各日卡等宽, 共用一个值 */
  @State weekLaneRowW: number = 0;

  /** 周视图渲染行分组 — mergeOverlapping 划分 + chainGroups 分栏 (Android weekLaneRows 1:1) */
  private weekRowsFor(day: number): WeekLaneRow[] {
    return weekLaneRows(this.dayCourses(day), this.timeJsonOf(day));
  }

  /** 栏索引数组 — ForEach 数据源用 */
  private laneIdxArray(count: number): number[] {
    const out: number[] = [];
    for (let i = 0; i < count; i++) {
      out.push(i);
    }
    return out;
  }

  private laneWidthOf(count: number): number {
    return weekLaneWidth(this.weekLaneRowW, 6 * this.effScaleW(), count);
  }

  /** 课程行总缩放 = 周视图缩放 * 冲突栏按实宽压缩 */
  private lessonScale(laneCount: number): number {
    return this.effScaleW() * (laneCount > 1 ? weekLaneScale(this.laneWidthOf(laneCount)) : 1);
  }

  private hideSideLabelOf(laneCount: number): boolean {
    return laneCount > 1 && weekLaneHidesSide(this.laneWidthOf(laneCount));
  }

  /** 日卡头部: 星期 + 今天后缀 + 日期 */
  private dayHeader(day: number): string {
    let text: string = dayName(this.ctx(), day);
    if (this.isTodayCol(day)) {
      text += this.ctx().resourceManager.getStringByNameSync('today_suffix');
    }
    if (this.showDate && this.startDate !== '') {
      text += ` · ${shortDateChinese(DateUtils.dateOfWeek(this.startDate, this.currentWeek, day))}`;
    }
    return text;
  }

  // 详情日卡 (安卓 DetailDayCard)
  @Builder
  DetailDayCard(day: number) {
    Column({ space: 8 * this.effScaleW() }) {
      Text(this.dayHeader(day))
        .width('100%')
        .fontSize(14)
        .lineHeight(20)
        .fontWeight(600)
        .fontColor(this.isGreyDayW(day)
          ? greyedForeground(colors(this.isDark).onSurfaceVariant, true)
          : colors(this.isDark).onSurface);

      if (this.dayCourses(day).length === 0) {
        // 资源值自带分隔点, 独立成行时去掉
        Text(this.ctx().resourceManager.getStringByNameSync('no_course_today').replace(/^[\s·・]+/, ''))
          .width('100%')
          .fontSize(12 * this.effScaleW())
          .lineHeight(16 * this.effScaleW())
          .fontColor(greyedForeground(colors(this.isDark).onSurfaceVariant, this.isGreyDayW(day)));
      } else {
        Column({ space: 7 * this.effScaleW() }) {
          ForEach(this.weekRowsFor(day), (row: WeekLaneRow) => {
            WeekLaneFrame({
              laneCount: row.laneCount,
              gap: 6 * this.effScaleW(),
              lineColor: withAlpha(colors(this.isDark).onSurface, 0.3)
            }) {
              this.WeekLaneRowContent(row, day)
            }
          }, (row: WeekLaneRow) => `wlrow-${day}-${laneRowKey(row)}`);
        }
        .width('100%')
        .onAreaChange((_old: Area, area: Area): void => {
          this.weekLaneRowW = area.width as number;
        });
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(10 * this.effScaleW())
    .borderRadius(12 * this.effScaleW() * this.cornerRatioPref)
    .backgroundColor(this.dayCourses(day).length === 0
      ? colors(this.isDark).surfaceContainerLow : colors(this.isDark).surface);
  }

  /** 一个冲突行: 各栏等宽并排, 顶部对齐; 0.5 宽的空位留给外框画竖线 */
  @Builder
  WeekLaneRowContent(row: WeekLaneRow, day: number) {
    Row({ space: 6 * this.effScaleW() }) {
      ForEach(this.laneIdxArray(row.laneCount), (li: number) => {
        if (li > 0) {
          Column().width(0.5).height(0);
        }
        Column({ space: 5 * this.effScaleW() }) {
          ForEach(row.courses.filter((c: CourseEntity): boolean => (row.laneOf.get(c.id) ?? 0) === li),
            (laneCourse: CourseEntity) => {
              this.LessonRow(laneCourse, day, row.laneCount);
            }, (laneCourse: CourseEntity) => `lane-${courseKey(laneCourse)}`);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);
      }, (li: number) => `laneCol-${li}`);
    }
    .width('100%')
    .alignItems(VerticalAlign.Top);
  }

  private lessonDecoration(day: number): TextDecorationType {
    return this.isStrikethroughW() && this.isGreyDayW(day)
      ? TextDecorationType.LineThrough : TextDecorationType.None;
  }

  private lessonFg(course: CourseEntity, day: number): string {
    return greyedForeground(this.courseFg(course), this.isGreyDayW(day));
  }

  // 课程行 (安卓 LessonRow): 侧栏逐行成 Text, 每行内不再折
  @Builder
  LessonRow(course: CourseEntity, day: number, laneCount: number) {
    Row({ space: 8 * this.lessonScale(laneCount) }) {
      if (!this.hideSideLabelOf(laneCount)) {
        Column() {
          ForEach(this.sideLines(course, day), (line: string) => {
            Text(line)
              .fontSize(12 * this.lessonScale(laneCount))
              .lineHeight(16 * this.lessonScale(laneCount))
              .fontWeight(600)
              .fontColor(this.lessonFg(course, day))
              .decoration({ type: this.lessonDecoration(day), color: this.lessonFg(course, day) })
              .maxLines(1);
          }, (line: string, i: number) => `side-${i}-${line}`);
        }
        .width(42 * this.lessonScale(laneCount))
        .alignItems(HorizontalAlign.Start);
      }
      Column() {
        Text(courseDisplayName(course, this.useAlias))
          .fontSize(12 * this.lessonScale(laneCount))
          .lineHeight(16 * this.lessonScale(laneCount))
          .fontWeight(600)
          .fontColor(this.lessonFg(course, day))
          .decoration({ type: this.lessonDecoration(day), color: this.lessonFg(course, day) })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
        if (!this.hideSideLabelOf(laneCount) && this.teacherRoom(course) !== '') {
          Text(this.teacherRoom(course))
            .fontSize(11 * this.lessonScale(laneCount))
            .lineHeight(14 * this.lessonScale(laneCount))
            .fontColor(this.lessonFg(course, day))
            .decoration({ type: this.lessonDecoration(day), color: this.lessonFg(course, day) })
            .opacity(0.8)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding(9 * this.lessonScale(laneCount))
    .borderRadius(12 * this.lessonScale(laneCount) * this.cornerRatioPref)
    .backgroundColor(greyedBackground(this.courseBg(course), this.isGreyDayW(day)))
    .accessibilityGroup(true)
    .accessibilityText(courseSpokenText(this.ctx(), course, day,
      courseDisplayName(course, this.useAlias), this.isGreyDayW(day)))
    .onClick(() => { if (this.onCourseClick) { this.onCourseClick(course); } })
    .gesture(LongPressGesture({ fingers: 1, repeat: false, duration: 500 })
      .onAction((): void => {
        if (this.onCourseLongClick) { this.onCourseLongClick(course); }
      }));
  }

  /** 侧栏文字: 时间固定拆成起止两行, 节次标签一行 */
  private sideLines(course: CourseEntity, day: number): string[] {
    const tj: string = this.timeJsonOf(day);
    if (this.displayMode === 'time' && tj !== '') {
      const parts: [string, string] | null = courseTimeParts(
        course.startNode, course.step, tj, course.ownTime, course.startTime, course.endTime);
      if (parts !== null) {
        return [`${parts[0]}-`, parts[1]];
      }
    }
    if (course.ownTime && (course.startTime ?? '') !== '' && (course.endTime ?? '') !== '') {
      return [`${course.startTime}-`, `${course.endTime}`];
    }
    return [periodRangeLabel(this.ctx(), course.startNode, course.startNode + course.step - 1)];
  }

  private teacherRoom(course: CourseEntity): string {
    const parts: string[] = [];
    if ((course.teacher ?? '') !== '') parts.push(course.teacher!);
    if ((course.room ?? '') !== '') parts.push(course.room!);
    return parts.join(' · ');
  }
}

// =====================================================================================
//  SectionHead (Android SectionHead)
// =====================================================================================
@Component
export struct SectionHead {
  @Prop title: string = '';
  @Prop action: string = '';
  @Prop isDark: boolean = false;
  build() {
    Row() {
      Text(this.title)
        .fontSize(SettingsLayout.headingStyle.fontSize)
        .lineHeight(SettingsLayout.headingStyle.lineHeight)
        .fontWeight(SettingsLayout.headingStyle.fontWeight)
        .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
        .layoutWeight(1);
      if (this.action) {
        Text(this.action)
          .fontSize(SleepyTypography.labelMedium.fontSize)
          .lineHeight(SleepyTypography.labelMedium.lineHeight)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).primary);
      }
    }
    .width('100%')
    .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset });
  }
}

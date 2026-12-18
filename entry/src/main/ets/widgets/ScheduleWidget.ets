/**
 * ScheduleWidget — FormExtensionAbility: per-card data dispatcher
 *
 * Detects which card type is being updated and sends the correct data.
 * Replaces the old approach of sending today-only data regardless of card type.
 *
 * Card types (matching form_config.json):
 *   TodayWidgetCard    → WidgetData (today's courses)
 *   WeekListWidgetCard → WeekData   (7-day column list)
 *   WeekGridWidgetCard → WeekData   (7-day grid with slots)
 *   TwoDayWidgetCard   → TwoDayData (today + tomorrow)
 *
 * Data loading logic 1:1 from Kotlin:
 *   TodayWidget.loadWidgetData()
 *   WeekListWidget.loadWeekData()
 *   WeekGridWidget.loadWeekData()
 *   TwoDayWidget.loadTwoDayData()
 */

import { formBindingData, FormExtensionAbility, formProvider, formInfo } from '@kit.FormKit';
import { Want, Context } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CourseEntity, TimeTableEntity, DEFAULT_TIME_JSON, courseTimeString, parseNodes } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { GLOBAL_TABLE_KEY } from '../model/CourseColorData';
import {
  WidgetData, DayData, WeekData, TwoDayData, WidgetScheme, WidgetContext,
  AppPrefs, resolveSchemePublic, courseColor, WidgetColorContext, widgetCourseColor,
  todayDate, parseDate, dayOfWeek, todayDayOfWeek,
  currentWeek, dateOfWeekDay, plusDays, formatDate,
  localizedDay, shortDate, STR, initStr, widgetNodeText,
  widgetCourseTimeText,
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';
import {
  WeekDisplayResolver, WeekDisplayContext, WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY
} from '../utils/WeekDisplayResolver';
import * as CourseColorUtil from '../utils/CourseColorUtil';
import {
  getCourseColorModeWithoutContext, getCourseColorSeedHueWithoutContext,
  isCourseColorlessWithoutContext, isWidgetColorlessWithoutContext,
  readPrefWithoutContext, KEY_NEAREST_BUSY_DAY, getHolidayTransfers,
  isNearestBusyDayWidgetToday, isNearestBusyDayWidgetTwoDay,
  isNearestBusyDayWidgetWeekGrid, isNearestBusyDayWidgetWeekList,
  getNearestBusyDayTrigger
} from '../utils/AppPrefs';
import { AppPrefs as GlobalAppPrefs } from '../utils/AppPrefs';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import {
  CardLinkParams, parseCardEvent,
  CARD_TARGET_TODAY, CARD_TARGET_SCHEDULE, WIDE_MODE_VERTICAL, WIDE_MODE_HORIZONTAL,
  TODAY_NAV_PREV, TODAY_NAV_NEXT, TODAY_NAV_RESET,
  WIDGET_CONFIGURE,
  FORM_BUNDLE_NAME, FORM_MODULE_NAME, FORM_ABILITY_NAME
} from './WidgetCards';
import { todayNavTarget, hasTodayNavigation, shiftTodayNav, removeTodayNav, selectTodayNav } from '../utils/WidgetDateNavPrefs';
import { semesterStatus, SemesterStatus, DateUtils } from '../utils/DateUtils';
import {
  isWidgetScrollEnabledFor, isCompactTodayFirstFor, isWideGridLabelRightFor,
  removeWidgetInstancePrefs
} from './WidgetBindingPrefs';
import {
  TodayWidgetAppearance, TodayWidgetAppearanceStore, AppearanceSchemeResult,
  appearanceSchemeFor, appearancePayloadFields, resolveCenterButtonTarget,
  resolveTodayScheme
} from './TodayWidgetAppearance';
import { gridDayLanes, timeToFractionalRowsJson, parseClockMinutes, weekLaneRows } from '../components/ConflictLayout';
import { holidayGreyOptions, holidayOverrides, isStrikethroughStyle } from '../utils/HolidayGrey';
import { shouldGreyDate } from '../utils/HolidayRules';
import { isGridShowSeparators, isGridLongBreakSpacing } from '../utils/ScheduleDisplayPrefs';
import { MealBreakDetector } from '../utils/MealBreakDetector';
import { isVertPunctReplace } from '../utils/AppPrefs';
import { isPeriodHeaderHideTime } from '../utils/PeriodHeaderFormatter';

const TAG = 'ScheduleWidget';
const DOMAIN = 0x0001;

export class FormBindingPayload {
  loading: number = 0; date: string = ''; dayName: string = ''; dateLabel: string = '';
  /**
   * 本卡片实例的 formId — 下发到卡片侧, 让配置按钮能走 postCardAction('router')
   * 直接把 formId 放进 want.parameters 拉起编辑页。
   *
   * 这是配置跳转唯一可行的通道: FormExtensionAbility 与主进程是两个进程, AppStorage
   * 不跨进程 (SDK 文档 arkt-appstorage), 而扩展进程的 FormExtensionContext 没有
   * startAbility, 无法自己拉起页面。卡片侧订阅 @LocalStorageProp('formId')。
   */
  formId: string = '';
  hasTable: number = 0; isDark: number = 0; maxNode: number = 0; dayCount: number = 0; wDp: number = 0; hDp: number = 0; dayW: number = 0; slotH: number = 0; perNodeHeight: number = 0; headerH: number = 0; timeW: number = 0; outerPad: number = 0;
  coursesJson: string = ''; schemeJson: string = ''; daysJson: string = ''; slotsJson: string = '';
  // Individual scheme fields for TodayWidgetCard @LocalStorageProp bindings
  schemeBg: string = ''; schemePrimary: string = ''; schemeOnSurface: string = ''; schemeOnSurfaceVariant: string = '';
  schemePrimaryContainer: string = ''; schemeOnPrimaryContainer: string = ''; schemeSurfaceContainer: string = ''; schemeSurfaceVariant: string = '';
  /** 小组件显示别名 — 1 = 用别名, 0 = 用原名 (对齐 Android AppPrefs.isWidgetUseAlias) */
  useAlias: number = 0;
  /** 周视图小组件课程名之间是否画分隔线 — 对齐 Android AppPrefs.isWidgetSeparator */
  showSeparator: number = 0;
  /**
   * 强制滚动 (实验) — 对齐 Android AppPrefs.isWidgetScrollEnabled (全局一档)。
   * 1 = 允许滚动, 0 = FIXED 固定窗口 (出厂默认)。
   * 卡片侧 (WidgetCards.ets, 竖排代理) 订阅: @LocalStorageProp('scrollEnabled')。
   */
  scrollEnabled: number = 0;
  /**
   * 两日卡片窗口方向 — 对齐 Android AppPrefs.isCompactWindowTodayFirst (全局一档)。
   * 1 = 今日居第一位 (今天/明天), 0 = 今日居第二位 (昨天/今天)。
   * 卡片侧订阅: @LocalStorageProp('compactTodayFirst')。
   */
  compactTodayFirst: number = 1;
  /**
   * 竖排标点形态 — 对齐 Android AppPrefs.isVertPunctReplace (合并阶段补齐的 payload 键)。
   * 卡片侧订阅: @LocalStorageProp('vertPunct')。
   */
  vertPunct: number = 0;
  /**
   * 今日卡标题覆盖 — 对齐 Android TodayWidget.kt:495 + WidgetBitmapRenderers.kt:268
   * (weekDisplayStatus = NEAREST_BUSY_DAY 时 statusText 顶掉默认标题)。
   * 非空 = 显示「最近有课的一天 · 周X」; 空 = 维持现状标题「今天 · 周X」。
   * 卡片侧订阅: @LocalStorageProp('todayTitle')。
   */
  todayTitle: string = '';
  /** Today 冲突聚类行；ids/lanes/laneCount 与 TwoDay 共用同一序列化形状。 */
  todayRowsJson: string = '[]';
  /** 导航态标记 — 1 = 正在看今天, 0 = 看其他日期 (回今天钮显示) */
  isToday: number = 1;
  /** 外观 v110 — 最近有课日目标存在 (Android WidgetData.nearestBusyTargetDate != null): 中钮往返语义 */
  hasNearestBusy: number = 0;
  /** 外观 v110 — 剩余课程胶囊开关 (Android appearance.showRemainingCourseCapsule, 默认 true) */
  showCapsule: number = 1;
  /** 外观 v110 — 课程小色标 (Android Scheme.courseColorMarker) */
  courseMarker: number = 0;
  /** 外观 v110 — 全透明档 (Android Scheme.minimal) */
  minimal: number = 0;
  /** 外观 v110 — 课程块填充 alpha (Android Scheme.courseFillAlpha): -1 = 不透明整块 */
  courseFillAlpha: number = -1;
  /** 学期状态 — 0 在学期内, 1 未开始, 2 已结束 (两日卡学期外屏幕) */
  semesterStatus: number = 0;
  /** WeekGrid 最小档标记 — 1 = 今日脸 (无导航钮), 0 = 常规网格 (Android weekGridMinimumTodayData) */
  minMode: number = 0;
  /** 宽档排布 — 1 = 竖排时间轴 (7天x节次窗), 2 = 横排日期行 (3天x全节次表头)。卡侧订阅 wideMode */
  wideMode: number = 1;
  /** 宽档日期标签侧 — 1 = 左, 2 = 右 (Android WeekGridWideLabelSide, 鸿蒙全局一档) */
  labelSide: number = 1;
  /** 宽档网格分隔线 — 对齐 Android AppPrefs.isGridShowSeparators */
  showSeparators: number = 0;
  /** 宽档灰显删除线样式 — 对齐 Android getHolidayStyle == strikethrough */
  strike: number = 0;
  /** 宽档统一底色 — 对齐 Android AppPrefs.isWidgetColorless (透明度表分支用) */
  colorless: number = 0;
  /** 宽档节次表 — node/起止分钟序列化 (卡侧窗口滚动用) */
  periodsJson: string = '[]';
  /** Today/TwoDay 跟随显示日期设置；普通周网格显示日期或课程数，宽网格恒显示日期。 */
  showDate: number = 1;
  /**
   * 「·小」档双脸列集 — 对齐 Android WidgetBitmapRenderers.renderWeekList / renderWeekView
   * 的 150dp 升档闸 (variant == SMALL && wDp < 150f → compact 脸; 被拖大 ≥150dp → 全量排版)。
   * FormExtensionAbility 侧拿不到卡片实测宽度, 故两套列集同时下发:
   * daysJson = 全量列, compactDaysJson = compact 三天窗口列;
   * 卡内 onAreaChange 实测宽度后按闸选脸 (见 WidgetCards 的 smallVariant / cardW)。
   */
  compactDaysJson: string = '';
  /** 1 = 本实例是「·小」档 (2*2), 卡内才启用 150vp 升档闸 */
  smallVariant: number = 0;
  /**
   * 「显示星期」列集下发 — Android AppPrefs.getVisibleDays (WidgetBitmapRenderers.kt:777/1120)。
   * provider 已按 visibleDays 收窄 daysJson/compactDaysJson, 此键让卡侧可复核列集口径;
   * 空数组 = 全周回退 (Android D5-12 空集防御)。
   */
  visibleDaysJson: string = '[]';
  /** 网格节间隙高 (vp) — 卡片 WidgetCards 订阅; Android gapH 1.5dp 同值下发 */
  gapH: number = 1.5;
  /** 网格列间隙宽 (vp) — Android gapW 2.5dp 同值下发 */
  gapW: number = 2.5;
  /** 长课间薄带行集合 — Android mealBreakAfterRows 序列化 (detectDisplayRowIndexes) */
  mealRowsJson: string = '[]';
  /** legacy 表头隐藏时间行 — 1 = 隐藏 (Android AppPrefs.isPeriodHeaderHideTime, 仅 rowH>18 的时间副行) */
  hideTime: number = 0;
  /** 长课间薄带厚度 (vp) — Android mealBreakBandPx 24dp 恒值下发 */
  mealGapExtra: number = 24;
}
export class FormLoadingData { loading: number = 1; }
export class GenericCourseCard { id: number = 0; name: string = ''; room: string = ''; time: string = ''; color: string = ''; day: number = 0; alias: string = ''; }
export class GenericFallbackPayload {
  loading: number = 0; hasTable: number = 0; title: string = ''; courses: string = ''; weekCourses: string = ''; day1Courses: string = ''; day2Courses: string = ''; day1Label: string = ''; day2Label: string = ''; week: number = 0; schemeJson: string = ''; daysJson: string = ''; slotsJson: string = '';
}
export class FormCourseData {
  id: number = 0; courseName: string = ''; room: string = ''; startNode: number = 0; step: number = 0; timeStr: string = ''; bgColor: string = ''; isDarkOn: number = 0;
  day: number = 0; laneStart: number = 0; laneW: number = 1;
  grey: number = 0;
  /** 课程别名(可选)— 展示名, 空 = 原名。对齐 Android widget_use_alias 语义 */
  alias: string = '';
  /** FIXED 窗口锚点分钟专用真实时间 — 与 displayMode 无关 (Android courseStartEndMin 口径) */
  winTime: string = '';
}
export class TimeSlotEntry { node: number = 0; start: string = ''; end: string = ''; }
export class FormDayData {
  dow: number = 0; isToday: number = 0; dayName: string = ''; dateStr: string = ''; courseCount: number = 0; courses: FormCourseData[] = [];
  dayOfWeek: number = 0; dayLabel: string = ''; coursesJson: string = ''; grey: number = 0;
}
export class FormSlotData { node: number = 0; start: string = ''; period: number = 0; }

// Two-day serialization format matching TwoDayWidgetCard TwoDayJson interface
class TwoDaySerialDay {
  title: string = ''; dayLabel: string = ''; isToday: number = 0; isTomorrow: number = 0;
  dayOfWeek: number = 0; courses: TwoDaySerialCourse[] = []; rows: TwoDaySerialRow[] = [];
}
class TwoDaySerialRow {
  ids: number[] = []; lanes: number[] = []; laneCount: number = 1;
}
class TwoDaySerialCourse {
  grey: number = 0;
  id: number = 0; courseName: string = ''; room: string = ''; timeStr: string = ''; bgColor: string = '';
  day: number = 0; startNode: number = 0;
  /** 课程别名(可选)— 展示名, 空 = 原名 */
  alias: string = '';
  /** FIXED 窗口锚点分钟专用真实时间 — 与 displayMode 无关 (Android courseStartEndMin 口径) */
  winTime: string = '';
}

/** 宽档数据载体 — loadWideData 输出 (Android WeekData 宽档同构) */
class WidePeriodBuild { node: number; startMinute: number; endMinute: number; hasTime: number;
  constructor(node: number, startMinute: number, endMinute: number, hasTime: number) {
    this.node = node; this.startMinute = startMinute; this.endMinute = endMinute; this.hasTime = hasTime;
  }
}
class WideDayBuild {
  date: Date; dayOfWeek: number; courses: CourseEntity[]; timeJson: string; isGrey: boolean;
  constructor(date: Date, dayOfWeek: number, courses: CourseEntity[], timeJson: string, isGrey: boolean) {
    this.date = date; this.dayOfWeek = dayOfWeek; this.courses = courses; this.timeJson = timeJson; this.isGrey = isGrey;
  }
}
class WideDataBuild {
  days: WideDayBuild[]; periods: WidePeriodBuild[]; hasTable: boolean; isDark: boolean; themeKey: string;
  constructor(days: WideDayBuild[], periods: WidePeriodBuild[], hasTable: boolean, isDark: boolean, themeKey: string) {
    this.days = days; this.periods = periods; this.hasTable = hasTable; this.isDark = isDark; this.themeKey = themeKey;
  }
}
/** 宽档序列化 — WeekGridWideWidgetCard.parseDays/parsePeriods 消费格式 */
class WideSerialDay {
  dow: number = 0; dayName: string = ''; dateStr: string = ''; isToday: number = 0; isGrey: number = 0;
  courses: WideSerialCourse[] = [];
}
class WideSerialCourse {
  id: number = 0; courseName: string = ''; alias: string = ''; room: string = ''; bgColor: string = '';
  startSpan: number = 0; spanLen: number = 0; laneStart: number = 0; laneW: number = 1; grey: number = 0;
}
class WideSerialPeriod { node: number = 0; startMinute: number = 0; endMinute: number = 0; hasTime: number = 0; }

export default class ScheduleWidget extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, TAG, 'onAddForm');
    // 扩展进程冷启动即落定 AppPrefs.context, 避免 WithoutContext 系列退化到
    // 仅测试环境可用的 AbilityDelegator 兜底(生产环境必抛 TypeError, 见 hilog)。
    GlobalAppPrefs.init(this.context);
    return formBindingData.createFormBindingData(new FormLoadingData());
  }

  async onUpdateForm(formId: string): Promise<void> {
    hilog.info(DOMAIN, TAG, `onUpdateForm: ${formId}`);
    // 同一扩展进程可能先收到 onUpdateForm(进程被系统复用时 onAddForm 不会重入),
    // 这里再落一次保证 context 就绪, 幂等。
    GlobalAppPrefs.init(this.context);
    try {
      // 字符串资源按当前语言载入 (六语言支持: 卡片 payload 与星期名都从这里来)
      initStr(this.context);
      // ── Detect card type from formId ──
      let formName = '';
      let formDimension = '';
      try {
        const form = await formProvider.getPublishedRunningFormInfoById(formId);
        formName = form.formName;
        formDimension = String(form.dimension || '');
        hilog.info(DOMAIN, TAG, `form found: formName=${formName}, bundleName=${form.bundleName}, dimension=${formDimension}`);
      } catch (err) {
        hilog.warn(DOMAIN, TAG, `getPublishedRunningFormInfoById failed: ${err}, using generic fallback`);
      }

      hilog.info(DOMAIN, TAG, `dispatching: formName=${formName}, dimension=${formDimension}`);

      // ── Dispatch to per‑card loader ──
      switch (formName) {
        case 'TodayWidgetCard':
          await this.updateToday(formId);
          break;
        case 'TodaySmallWidgetCard':
          await this.updateToday(formId, true);
          break;
        case 'TodayWideWidgetCard':
          await this.updateToday(formId);
          break;
        case 'WeekListWidgetCard':
          await this.updateWeekList(formId, formDimension);
          break;
        case 'WeekListSmallWidgetCard':
          await this.updateWeekList(formId, '2');
          break;
        case 'WeekListWideWidgetCard':
          await this.updateWeekList(formId, '3');
          break;
        case 'WeekViewWidgetCard':
          await this.updateWeekView(formId, formDimension);
          break;
        case 'WeekViewSmallWidgetCard':
          await this.updateWeekView(formId, '2');
          break;
        case 'WeekGridWidgetCard':
          await this.updateWeekGrid(formId, formDimension);
          break;
        case 'WeekGridSmallWidgetCard':
          await this.updateWeekGrid(formId, '2');
          break;
        case 'WeekGridWideWidgetCard':
        case 'WeekGridWideHWidgetCard':
          await this.updateWeekGridWide(formId, formName === 'WeekGridWideHWidgetCard' ? 2 : 1);
          break;
        case 'TwoDayWidgetCard':
          await this.updateTwoDay(formId);
          break;
        case 'TwoDaySmallWidgetCard':
        case 'TwoDayWideWidgetCard':
          await this.updateTwoDay(formId);
          break;
        default:
          // Fallback: send generic bundle (all 4 card types can pick what they need)
          hilog.warn(DOMAIN, TAG, 'unknown formName, using generic fallback');
          await this.updateGeneric(formId);
          break;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, `onUpdateForm failed: ${e}`);
    }
  }

  /**
   * 卡片点击事件。
   *
   * ArkUI 卡片组件有两种跳转方式(见 WidgetCards.postCardRoute):
   *   - action 'router': 系统直接拉起目标 UIAbility, 不经过本回调(主路径)
   *   - action 'message': 事件送到这里, 由扩展侧按参数拉起 app(备用路径)
   *
   * 两种都保留: 'router' 不依赖扩展进程存活; 'message' 兜住系统不支持 router 的场景。
   *
   * SDK 查证:
   *   /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.app.form.FormExtensionAbility.d.ts
   *     onFormEvent(formId: string, message: string): void   (since 11)
   */
  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, TAG, `onFormEvent: ${formId}, ${message}`);
    // 导航分支会经 handleTodayNav 读偏好与字符串资源, 同 onUpdateForm 一样先落定 context
    // (扩展进程被复用时 onAddForm 不会重入, 不能假定已初始化)。
    GlobalAppPrefs.init(this.context);
    initStr(this.context);
    try {
      const parsed: CardLinkParams | null = parseCardEvent(message);
      if (parsed === null) return;
      // 今日卡日期导航 (Android handleNav): prev/next/reset 就地重推数据, 不拉起 App
      if (parsed.target === TODAY_NAV_PREV || parsed.target === TODAY_NAV_NEXT
        || parsed.target === TODAY_NAV_RESET) {
        this.handleTodayNav(formId, parsed.target);
        return;
      }
      // 其余 target 由卡片侧 postCardAction 'router' 事件直接拉起 UIAbility, 由系统完成,
      // 不经过本回调 (SDK 文档: message 事件用于「传递消息给应用」, router 才用于跳转)。
      //
      // 旧实现曾在这里借 AbilityDelegator 拉起 want: 该委托器仅在测试工具托管下非空,
      // 生产扩展进程里取到 null, 与 prefsContextOrNull 同一反模式, 必抛 TypeError;
      // 且它写入的 AppStorage 不跨进程, 配置跳转本就无效。现在 formId 由本进程随
      // FormBindingPayload 下发到卡片, 卡片直接用 router 事件带 want.parameters 拉起,
      // 见 CardDeepLink.readDeepLink。这里只记录, 不再尝试拉起, 避免崩溃。
      hilog.info(DOMAIN, TAG, `onFormEvent pass-through target=${parsed.target} (routed by card router event)`);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `onFormEvent handling failed: ${e}`);
    }
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, `onRemoveForm: ${formId}`);
    // Android 各 Provider.onDeleted: 清绑定/滚动/紧凑窗口/宽档标签侧 + 今日导航态。
    // formId 系统可能复用, 残留偏好会让新实例继承前任设置。
    try {
      removeWidgetInstancePrefs(this.context, formId);
      removeTodayNav(this.context, formId);
      // Android 各 Provider.onDeleted v110: TodayWidgetAppearanceStore.remove(context, id)
      TodayWidgetAppearanceStore.remove(this.context, formId);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `onRemoveForm cleanup failed: ${e}`);
    }
  }

  onCastToNormalForm(formId: string): void {
    hilog.info(DOMAIN, TAG, `onCastToNormalForm: ${formId}`);
  }

  // ═══════════════════════════════════════════════════════════════
  // 课程配色三档 (spec §5) — 小组件取色上下文
  // ═══════════════════════════════════════════════════════════════

  /**
   * 构造小组件取色上下文 — 对齐 Android WidgetWeekDataLoader.resolve():
   * 装载点直读 course_colors 表刷新 hue 快照 (保证 Canvas 与渲染同帧一致),
   * 再按档位决定取色语义。
   *
   * 红线 (同 Android): 读表失败 → 空快照 → 全线回落 stableHue 老路径,
   * 配色是增值数据, 任何异常不得让小组件装载失败。
   */
  private async buildColorContext(context: Context, isDark: boolean, themeKey: string): Promise<WidgetColorContext> {
    const ctx = new WidgetColorContext();
    ctx.isDark = isDark;
    ctx.neutralColor = resolveSchemePublic(themeKey, isDark).secondaryContainer;
    try {
      ctx.mode = getCourseColorModeWithoutContext();
      // 小组件取色档 = Android 的 widget_colorless (AppPrefs.isWidgetColorless) —
      // Android 的 widget/ 目录 (WidgetBitmapRenderers / WeekGridWidgetProvider /
      // WeekGridWideRenderer) 只读 widget_colorless, 一个字都不读 course_colorless;
      // course_colorless 由 App 内渲染 (CourseTableView / TodayScreen) 读。
      // 两个键各管各的范围, 不能互换。
      ctx.colorless = isWidgetColorlessWithoutContext();
      const db = SleepyDatabase.getInstance();
      if (db !== null && ctx.mode !== CourseColorUtil.COURSE_COLOR_MODE_CLASSIC) {
        ctx.hueMap = await db.courseColorDao.getHueMap(GLOBAL_TABLE_KEY);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `buildColorContext failed, fallback to stableHue: ${e}`);
      ctx.mode = CourseColorUtil.COURSE_COLOR_MODE_CLASSIC;
      ctx.hueMap = new Map<string, number>();
    }
    return ctx;
  }

  /** 同 groupId 全部行 — AUTO 模式按行号散色用 */
  private groupRowsOf(all: CourseEntity[], course: CourseEntity): CourseEntity[] {
    return all.filter((c: CourseEntity) => c.groupId === course.groupId);
  }

  /**
   * FIXED 窗口锚点分钟的真实时间 — Android FixedWindowCore.courseStartEndMin 走
   * effectiveCourseTime(isIrregularTime||ownTime), 与显示模式无关;
   * widgetCourseTimeText 在 node 档返回 "3-4节", 不可当分钟解析。
   * 解析不出 → 空串 (卡侧回退 timeStr, 与 Android null → HEAD 首行锚同义)。
   */
  private windowTimeRange(c: CourseEntity, timeJson: string): string {
    if ((c.isIrregularTime || c.ownTime) && c.startTime.trim() !== '' && c.endTime.trim() !== '') {
      return `${c.startTime.trim()}-${c.endTime.trim()}`;
    }
    return courseTimeString(c.startNode, c.step, timeJson) || '';
  }

  // ═══════════════════════════════════════════════════════════════
  // 课程边界精确刷新 — 对齐 Android widget/WidgetBoundaryScheduler.kt
  // ═══════════════════════════════════════════════════════════════

  /**
   * 单行课程的"有效结束分钟" (0..1439); 解析不出 → -1 (调用方跳过, 与 Android
   * WidgetBoundaryScheduler.rowEndMins 的 mapNotNull { it.endMin } 同义)。
   *
   * 与 Android 的契约差: Android 的 rowEndMins 先经 ConflictLayoutEngine.weekLaneRows
   * 把重叠课程折进同一行再取行级 max(end)。鸿蒙端不做 lane 合并, 直接取每门课的
   * 有效结束分钟——重叠场景下只会更早触发一次刷新并在链内再排到真正的行尾,
   * 不丢边界, 只是可能多刷一次, 30 分钟 updateDuration 兜底仍在。
   */
  private courseRowEndMinute(c: CourseEntity, timeJson: string): number {
    let endClock: string = '';
    if (c.ownTime && c.endTime.trim() !== '') {
      endClock = c.endTime;
    } else {
      const range = courseTimeString(c.startNode, c.step, timeJson, c.ownTime, c.startTime, c.endTime);
      if (range !== null) {
        const sep = range.lastIndexOf('-');
        if (sep >= 0) endClock = range.substring(sep + 1);
      }
    }
    return parseClockMinute(endClock);
  }

  /**
   * 排下一课程边界刷新 — Android WidgetBoundaryScheduler.armNext 的鸿蒙对应物。
   *
   * Android: 全局最小边界 (今日在屏窗口族全部行 end+1 取 min) 排一颗单次闹钟,
   * 到点 WidgetBoundaryReceiver → notifyDataChanged → 链内自续重排。
   * 鸿蒙: Form Kit 的单次刷新 API 是 formProvider.setFormNextRefreshTime(formId, minute),
   * SDK 查证 (@ohos.app.form.formProvider.d.ts, since 9/11):
   *   minute = "duration minute before next update" — 距下次刷新的**时长**分钟,
   *   不是当天时刻; 文档未写明数值区间, 按 401 参数错误语义取下限 5 分钟。
   * 因此换算: 边界时刻 (今天 0 点 + end+1 分钟) − now, 向上取整, 夹取到 [5, 1440]。
   * 无未来边界 → 排到下一本地午夜 (对齐 Android WidgetUpdater.armMidnightRefresh
   * 的跨天单次链: 午夜重刷换日后链内自续), updateDuration:1 周期兜底继续生效。
   * 失败 (16501001 formId 不存在 / 16501003 无权操作等) → 静默降级, 只打 warn。
   */
  private async scheduleNextBoundary(formId: string, courses: CourseEntity[], timeJson: string): Promise<void> {
    try {
      const now = new Date();
      const nowMin = now.getHours() * 60 + now.getMinutes();
      let nextMin = -1;
      for (const c of courses) {
        const end = this.courseRowEndMinute(c, timeJson);
        if (end < 0) continue;
        const boundary = end + 1; // end+1 分钟才判定"已结束" — 与 Android 同一契约
        if (boundary > nowMin && (nextMin < 0 || boundary < nextMin)) nextMin = boundary;
      }
      const durationMin = nextMin < 0
        ? Math.max(5, Math.min(24 * 60 - nowMin, 24 * 60))
        : Math.max(5, Math.min(nextMin - nowMin, 24 * 60));
      await formProvider.setFormNextRefreshTime(formId, durationMin);
      hilog.info(DOMAIN, TAG, `boundary armed: +${durationMin}min (at minute ${nextMin < 0 ? 'next-midnight' : String(nextMin)}, formId=${formId})`);
    } catch (err) {
      const be = err as BusinessError;
      hilog.warn(DOMAIN, TAG, `boundary arm failed, degrade to 30-min fallback: ${be.code} ${be.message}`);
    }
  }

  /** 竖排宽档可见节次窗 — 对齐 Android WeekGridWideWindowCore.visiblePeriods (count 夹 [4, len], takeWhile 已结束头部节次不越过 len-count)。 */
  private wideWinStart(periods: WidePeriodBuild[], minute: number, capacity: number): number {
    const count: number = Math.min(Math.max(capacity, 4), periods.length);
    let finished: number = 0;
    for (const p of periods) {
      if (p.hasTime === 1 && minute >= p.endMinute) { finished++; } else { break; }
    }
    return Math.min(finished, Math.max(periods.length - count, 0));
  }

  /**
   * 竖排宽档节次窗移位边界 — 对齐 Android WidgetBoundaryScheduler.nextWidePeriodBoundary:
   * 第一个使 visiblePeriods(periods, end, capacity) != 当前窗的节次 end (> now, 按 end 升序)。
   * capacity = floor((hDp-12)/36) 下限 4 (Android WeekGridWideRenderer.capacity, 字号缩放 ArkUI fp 自适应故 font=1),
   * hDp=140 与 updateWeekGridWide 下发 payload 同值。
   */
  private async scheduleWideVerticalBoundary(formId: string, periods: WidePeriodBuild[]): Promise<void> {
    try {
      const now = new Date();
      const nowMin: number = now.getHours() * 60 + now.getMinutes();
      const capacity: number = Math.max(Math.floor((140 - 12) / 36), 4);
      const current: number = this.wideWinStart(periods, nowMin, capacity);
      const ends: number[] = [];
      for (const p of periods) {
        if (p.hasTime === 1 && p.endMinute >= 0 && p.endMinute <= 1439 && p.endMinute > nowMin) { ends.push(p.endMinute); }
      }
      ends.sort((a: number, b: number): number => a - b);
      let nextMin: number = -1;
      for (const end of ends) {
        if (this.wideWinStart(periods, end, capacity) !== current) { nextMin = end; break; }
      }
      const durationMin = nextMin < 0
        ? Math.max(5, Math.min(24 * 60 - nowMin, 24 * 60))
        : Math.max(5, Math.min(nextMin - nowMin, 24 * 60));
      await formProvider.setFormNextRefreshTime(formId, durationMin);
      hilog.info(DOMAIN, TAG, `wide boundary armed: +${durationMin}min (at minute ${nextMin < 0 ? 'next-midnight' : String(nextMin)}, formId=${formId})`);
    } catch (err) {
      const be = err as BusinessError;
      hilog.warn(DOMAIN, TAG, `wide boundary arm failed, degrade to 30-min fallback: ${be.code} ${be.message}`);
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // 「没课时显示最近有课的一天」共用解析 — 对齐 Android WidgetWeekDataLoader.resolve
  // (WidgetWeekDataLoader.kt:80-88): 五个卡片装载点全部经由统一 resolve,
  // enabled = AppPrefs.isNearestBusyDay 闸门 (WidgetWeekDataLoader.kt:86),
  // transfers 由 getHolidayTransfers 提供 (WidgetWeekDataLoader.kt:87 同源)。
  // 小组件扩展进程无页面 context, 读偏好用 readPrefWithoutContext。
  // ═══════════════════════════════════════════════════════════════

  /**
   * 全表课程喂给 resolve 算上下文。开关关 = resolve 的 targetDate/targetWeek/status
   * 恒等于今天/当前周/NORMAL, 调用方照常落回今天口径。
   * transfers — 对齐 Android WidgetWeekDataLoader.kt:87 (resolve 带 transfers)。
   */
  private busyDayContext(table: TimeTableEntity, courses: CourseEntity[], familyEnabled: boolean): WeekDisplayContext {
    // 族闸 — 对齐 Android isNearestBusyDayEnabledForWidgetXxx = 总开关 && 每族键 (默认 true)
    const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false) && familyEnabled;
    const transfers: HolidayTransferEntry[] = getHolidayTransfers(this.context, table.id);
    return WeekDisplayResolver.resolve(
      table.startDate, table.maxWeek, new Date(), courses, table.timeJson, enabled, transfers,
      getNearestBusyDayTrigger(this.context));
  }

  /**
   * 内容日是否应跳到最近有课日 — 开关开且 resolve 落在 NEAREST_BUSY_DAY 才跳
   * (开关关 / 学期外 / 今天还有课 时 status 恒为 NORMAL, 同 Android enabled 闸门)。
   */
  private isBusyDayJump(ctx: WeekDisplayContext): boolean {
    return ctx.enabled && ctx.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY;
  }

  // ═══════════════════════════════════════════════════════════════
  // TodayWidgetCard — 今日课程
  // ═══════════════════════════════════════════════════════════════
  /**
   * 今日卡日期导航 (Android TodayWidget.handleNav 鸿蒙对应物):
   * prev/next 移位 ±1 天 (钳制 ±92) 并把锚点刷新为今天; reset 删除导航态回今天;
   * 写完存储后重推本实例数据。message 事件来自卡面 ◀ / 回今天 / ▶ 钮。
   */
  private async handleTodayNav(formId: string, action: string): Promise<void> {
    try {
      const today = new Date();
      if (action === TODAY_NAV_RESET) {
        // Android v110: ACTION_RESET_DAY → toggleNearestBusyDay (今天⇄最近有课日往返)
        await this.toggleNearestBusyDay(formId);
        hilog.info(DOMAIN, TAG, `today nav center toggle (formId=${formId})`);
      } else {
        shiftTodayNav(this.context, formId, today, action === TODAY_NAV_PREV ? -1 : 1);
        hilog.info(DOMAIN, TAG, `today nav shift ${action} (formId=${formId})`);
      }
      // WeekGrid 最小档内嵌今日脸无导航钮, 但事件仍可能送达 — 族键跟来源卡
      // (Android WeekGrid SMALL: loadWeekData 用 WeekGrid 族键)。
      let isGridSmall: boolean = false;
      try {
        const form = await formProvider.getPublishedRunningFormInfoById(formId);
        isGridSmall = form.formName === 'WeekGridSmallWidgetCard';
      } catch (err) {
        hilog.warn(DOMAIN, TAG, `handleTodayNav form lookup failed: ${err}`);
      }
      await this.updateToday(formId, isGridSmall, isGridSmall);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `today nav failed: ${e}`);
    }
  }

  /**
   * 中间刷新钮 — Android TodayWidgetReceiver.toggleNearestBusyDay (v110) 1:1:
   * 当前内容日 == 最近有课日 → 回今天; 否则 → 跳到最近有课日;
   * 无最近有课日 (null) → 删除导航态 (回今天口径)。
   */
  private async toggleNearestBusyDay(formId: string): Promise<void> {
    const context = this.context;
    const today = new Date();
    const current: WidgetData = await this.loadWidgetData(context, formId,
      hasTodayNavigation(context, formId, today) ? todayNavTarget(context, formId, today) : null,
      isNearestBusyDayWidgetToday(context));
    const table = await WidgetTableResolver.resolveTableForForm(context, formId);
    let nearest: Date | null = null;
    if (table !== null) {
      const db = SleepyDatabase.getInstance();
      if (db !== null) {
        const all = await db.courseDao.getByTable(table.id);
        const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
        const familyEnabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false)
          && isNearestBusyDayWidgetToday(context);
        const ctx: WeekDisplayContext = WeekDisplayResolver.resolve(
          table.startDate, table.maxWeek, today, all, table.timeJson, familyEnabled, transfers,
          getNearestBusyDayTrigger(context));
        if (ctx.enabled && ctx.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY
          && formatDate(ctx.targetDate) !== formatDate(today)
          && HolidayTransferOps.coursesForDate(formatDate(ctx.targetDate), table.startDate, table.maxWeek, all, transfers).length > 0) {
          nearest = ctx.targetDate;
        }
      }
    }
    const target: Date | null = resolveCenterButtonTarget(parseDate(current.date), nearest, today);
    if (target === null) {
      removeTodayNav(context, formId);
    } else {
      selectTodayNav(context, formId, today, target);
    }
  }

  /** 灰显判定 (日期→是否灰) — 对齐 Android HolidayManager.shouldGrey(date, tableId): 节假日/周末按灰显设置, 调休上课日不灰 */
  private async greyDayFn(formId: string): Promise<(d: Date) => boolean> {
    const context = this.context;
    const table = await WidgetTableResolver.resolveTableForForm(context, formId);
    if (!table) {
      return (): boolean => false;
    }
    const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
    const gOpts = holidayGreyOptions(context);
    const gOver = holidayOverrides(context);
    return (d: Date): boolean => shouldGreyDate(d, gOver, gOpts, transfers);
  }

  private async updateToday(formId: string, minMode: boolean = false, weekGridFamily: boolean = false): Promise<void> {
    const context = this.context;
    const today = new Date();
    // 日期导航读态 (Android loadDataSync: manualNavigation 抑制最近有课日自动跳转)
    // v110: 仅锚点仍属于今天时手动导航才覆盖自动最近有课日 (TodayDateNavStore.hasNavigation 新签名)
    const manualNav: boolean = minMode ? false : hasTodayNavigation(context, formId, today);
    const navTarget: Date | null = manualNav ? todayNavTarget(context, formId, today) : null;
    // 族闸 — Android TodayWidget.loadDataForDate 用 WidgetToday 键;
    // WeekGrid 最小档数据经 loadWeekData → WidgetWeekGrid 键
    const familyEnabled: boolean = weekGridFamily
      ? isNearestBusyDayWidgetWeekGrid(context) : isNearestBusyDayWidgetToday(context);
    const data = await this.loadWidgetData(context, formId, navTarget, familyEnabled);
    // 外观 v110 — Android loadDataSync 末尾 copy(appearance = Store.read) + todayScheme 渲染
    const appearance: TodayWidgetAppearance = TodayWidgetAppearanceStore.read(context, formId);
    const appearanceResolved: AppearanceSchemeResult = resolveTodayScheme(
      resolveSchemePublic(data.themeKey, data.isDark), appearance);
    const scheme = appearanceResolved.scheme;
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);
    // Android drawCourse 用 todayScheme.isDark (自定义底色亮度可翻转深浅)
    colorCtx.isDark = scheme.isDark;

    const coursesJson: FormCourseData[] = [];
    const todayRows: TwoDaySerialRow[] = [];
    const todayDow: number = todayDayOfWeek(new Date());
    const todayGreyOf: (d: Date) => boolean = await this.greyDayFn(formId);
    // 灰显按内容日判 — Android loadDataForDate: shouldGrey(effectiveTarget) (跳转日, 不是今天)
    const todayGrey: boolean = todayGreyOf(parseDate(data.date));
    for (const c of data.courses) {
      const item = new FormCourseData(); item.id=c.id; item.courseName=c.courseName; item.room=c.room || ''; item.startNode=c.startNode; item.step=c.step;
      item.timeStr=widgetCourseTimeText(c, data.timeJson);
      item.winTime=this.windowTimeRange(c, data.timeJson);
      item.bgColor=widgetCourseColor(c, this.groupRowsOf(data.courses, c), colorCtx);
      item.day=c.day || todayDow; item.alias=c.alias; item.grey = todayGrey ? 1 : 0; coursesJson.push(item);
    }
    for (const laneRow of weekLaneRows(data.courses, data.timeJson)) {
      const row = new TwoDaySerialRow();
      row.laneCount = laneRow.laneCount;
      for (const course of laneRow.courses) {
        row.ids.push(course.id);
        row.lanes.push(laneRow.laneCount > 1 ? (laneRow.laneOf.get(course.id) ?? 0) : 0);
      }
      todayRows.push(row);
    }
    const payload = new FormBindingPayload(); payload.loading=0; payload.date=data.date; payload.dayName=data.dayName; payload.dateLabel=data.dateLabel; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.coursesJson=JSON.stringify(coursesJson); payload.schemeJson=JSON.stringify(scheme); payload.formId=formId;
    payload.todayRowsJson = JSON.stringify(todayRows);
    // 今日卡标题 — 对齐 Android TodayWidget.kt:495 statusForSelectedDate + WidgetBitmapRenderers.kt:268-274
    // (statusText 顶掉默认「今天 · 周X」); 日期行 dateLabel 已随内容日 (targetDate) 换。
    const todayStr: string = formatDate(new Date());
    // 导航态不套「最近有课的一天」标题 — Android 导航态走 statusForSelectedDate
    // 非 busy 分支: 默认标题 + 目标日期行。内容日 != 今天还不够 —
    // 今天全天无课且之后无课 (findNearestBusyDays 空回 today) 时 Android status=NORMAL 不顶标题。
    if (navTarget === null && data.hasTable && data.date !== todayStr && data.busyJump) {
      payload.todayTitle = context.resourceManager.getStringByNameSync('wc_today_title_nearest_busy', data.dayName);
    } else if (navTarget !== null && data.date !== todayStr) {
      payload.todayTitle = `${data.dateLabel} · ${data.dayName}`;
    }
    // 导航态标记 — 1 = 正在看今天, 0 = 看其他日期 (回今天钮显示; Android data.isToday 取反下发)
    payload.isToday = (data.date === todayStr) ? 1 : 0;
    // 外观 v110 — 最近有课日目标 (Android nearestBusyTargetDate): 中钮今天⇄最近有课日往返
    payload.hasNearestBusy = await this.nearestBusyTargetFor(context, formId, weekGridFamily) !== null ? 1 : 0;
    // 外观 v110 — 胶囊开关 + 渲染标记 (Android configureTodayBar showCapsule / Scheme 三标记)
    payload.showCapsule = appearance.showRemainingCourseCapsule ? 1 : 0;
    payload.courseMarker = appearanceResolved.courseColorMarker ? 1 : 0;
    payload.minimal = appearanceResolved.minimal ? 1 : 0;
    payload.courseFillAlpha = appearanceResolved.courseFillAlpha === null ? -1 : appearanceResolved.courseFillAlpha;
    // 别名开关 — 对齐 Android: 渲染时读全局 widget_use_alias (AppPrefs.isWidgetUseAlias)
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    // 滚动开关 — 死键起活: WidgetBindingPrefs 读 sleepy_prefs/widget_scroll_enabled
    // (对齐 Android AppPrefs.isWidgetScrollEnabled), 卡片侧订阅 payload.scrollEnabled
    payload.scrollEnabled = isWidgetScrollEnabledFor(context, formId) ? 1 : 0;
    // WeekGrid 最小档标记 — WeekGridWidgetCard 2*2 档内嵌今日脸用 (Android 同构)
    payload.minMode = minMode ? 1 : 0;
    // 学期状态 — 数据装载单一口径 (Android WidgetData.semesterStatus, 按映射源日判)
    payload.semesterStatus = data.semesterStatus;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    // 灰显删除线样式 — 对齐 Android getHolidayStyle == strikethrough (Today 灰显课名删除线)
    payload.strike = isStrikethroughStyle(context) ? 1 : 0;
    payload.showDate = AppPrefs.isShowDate(context) ? 1 : 0;
    // Populate individual scheme fields for TodayWidgetCard @LocalStorageProp bindings
    payload.schemeBg = scheme.bg; payload.schemePrimary = scheme.primary; payload.schemeOnSurface = scheme.onSurface; payload.schemeOnSurfaceVariant = scheme.onSurfaceVariant;
    payload.schemePrimaryContainer = scheme.primaryContainer; payload.schemeOnPrimaryContainer = scheme.onPrimaryContainer; payload.schemeSurfaceContainer = scheme.surfaceContainer; payload.schemeSurfaceVariant = scheme.surfaceVariant;
    // 「·小」档双脸 (Android WeekGridWidgetProvider.kt:135 升档闸): WeekGrid 最小档
    // 取不到真实宽时, 今日脸 + 全量网格脸合并进同一份绑定 — updateForm 是整包替换,
    // 分两次推会互相抹字段。卡内 onAreaChange 实测宽 ≥150vp 走网格脸 (gridFullFace)。
    if (minMode && weekGridFamily) {
      const gridFace: FormBindingPayload = await this.publishWeekGridFullFace(formId, '2', null, false);
      payload.maxNode = gridFace.maxNode; payload.dayCount = gridFace.dayCount;
      payload.wDp = gridFace.wDp; payload.hDp = gridFace.hDp; payload.dayW = gridFace.dayW;
      payload.slotH = gridFace.slotH; payload.perNodeHeight = gridFace.perNodeHeight;
      payload.headerH = gridFace.headerH; payload.timeW = gridFace.timeW; payload.outerPad = gridFace.outerPad;
      payload.daysJson = gridFace.daysJson; payload.slotsJson = gridFace.slotsJson;
      payload.hideTime = gridFace.hideTime; payload.showSeparators = gridFace.showSeparators;
      payload.gapH = gridFace.gapH; payload.gapW = gridFace.gapW;
      payload.mealRowsJson = gridFace.mealRowsJson; payload.mealGapExtra = gridFace.mealGapExtra;
      payload.smallVariant = 1;
      payload.visibleDaysJson = gridFace.visibleDaysJson;
    }
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 数据更新完成后排下一课程边界刷新 (Android WidgetBoundaryScheduler.armNext 链内自续)
    await this.scheduleNextBoundary(formId, data.courses, data.timeJson);
    hilog.info(DOMAIN, TAG, `TodayCard updated: hasTable=${data.hasTable}, courses=${data.courses.length}`);
  }

  /**
   * 最近有课日目标 — Android TodayWidget.loadDataForDate 的 nearestBusyTargetDate 字段:
   * resolve 落在 NEAREST_BUSY_DAY 且 target != today 且该日有课 → target; 否则 null。
   */
  private async nearestBusyTargetFor(context: Context, formId: string, weekGridFamily: boolean): Promise<Date | null> {
    try {
      const table = await WidgetTableResolver.resolveTableForForm(context, formId);
      if (table === null) { return null; }
      const db = SleepyDatabase.getInstance();
      if (db === null) { return null; }
      const today = new Date();
      const all = await db.courseDao.getByTable(table.id);
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
      const familyEnabled: boolean = weekGridFamily
        ? isNearestBusyDayWidgetWeekGrid(context) : isNearestBusyDayWidgetToday(context);
      const ctx: WeekDisplayContext = this.busyDayContext(table, all, familyEnabled);
      if (!this.isBusyDayJump(ctx)) { return null; }
      if (formatDate(ctx.targetDate) === formatDate(today)) { return null; }
      const courses: CourseEntity[] = HolidayTransferOps.coursesForDate(
        formatDate(ctx.targetDate), table.startDate, table.maxWeek, all, transfers);
      return courses.length > 0 ? ctx.targetDate : null;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `nearestBusyTargetFor failed: ${e}`);
      return null;
    }
  }

  /**
   * 复刻 Kotlin TodayWidget.loadWidgetData(), 最近有课日跳转对齐 Android
   * TodayWidget.loadDataForDate (TodayWidget.kt:478-497): enabled 闸
   * (WidgetWeekDataLoader.kt:86) 开且 resolve 落在 NEAREST_BUSY_DAY 时,
   * 内容日 = targetDate (最近有课的一天), 标题与日期行随之换;
   * 开关关 = 下方走现状今天口径, 行为与现状逐字节一致。
   */
  private async loadWidgetData(context: Context, formId: string, navTarget: Date | null = null,
    familyEnabled: boolean = true): Promise<WidgetData> {
    const today = new Date();
    const todayStr = formatDate(today);
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);

    try {
      const table = await WidgetTableResolver.resolveTableForForm(context, formId);
      if (!table) {
        return new WidgetData(todayStr, [], DEFAULT_TIME_JSON, false, isDark, themeKey);
      }

      const db = SleepyDatabase.getInstance();
      if (!db) {
        return new WidgetData(todayStr, [], DEFAULT_TIME_JSON, false, isDark, themeKey);
      }

      // 日期导航目标日 (Android loadDataForDate 口径): 有效日 = navTarget 本身,
      // 取课走 source.coursesOn (调休映射 + fixedDate, 放假日无课/补班日上源日课)。
      // 本分支在最近有课日跳转判定之前 return — 导航态抑制自动跳转 (Android 同款)。
      if (navTarget !== null) {
        const allNav = await db.courseDao.getByTable(table.id);
        const navKey: string = formatDate(navTarget);
        const navTransfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
        const visibleNav = HolidayTransferOps.coursesForDate(
          navKey, table.startDate, table.maxWeek, allNav, navTransfers)
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
        // 学期状态按映射源日判 — Android loadDataForDate: semesterStatus(courseDateForDate(target) ?: target)
        const navSourceKey: string = HolidayTransferOps.courseDateForDate(navKey, navTransfers) ?? navKey;
        const navStatus: SemesterStatus = semesterStatus(table.startDate, table.maxWeek, parseDate(navSourceKey));
        return new WidgetData(navKey, visibleNav, table.timeJson, true, isDark, themeKey,
          this.todayStatusNum(navStatus));
      }

      // 「没课时显示最近有课的一天」— 开关关: 原样现状查询; 开关开: 全表课程喂 resolve
      // (同 Android WidgetWeekDataLoader.kt:79 repo.getCourses(table.id))。
      const all = await db.courseDao.getByTable(table.id);
      const ctx: WeekDisplayContext = this.busyDayContext(table, all, familyEnabled);
      const busyJump: boolean = this.isBusyDayJump(ctx);
      const contentDate: Date = busyJump ? ctx.targetDate : today;
      const transfersToday: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
      const contentKey: string = formatDate(contentDate);
      // 学期状态按映射源日判 — Android loadDataForDate: semesterStatus(courseDateForDate(effectiveTarget) ?: effectiveTarget)
      const sourceKey: string = HolidayTransferOps.courseDateForDate(contentKey, transfersToday) ?? contentKey;
      const statusNum: number = this.todayStatusNum(
        semesterStatus(table.startDate, table.maxWeek, parseDate(sourceKey)));
      if (busyJump) {
        // 内容日 = 最近有课日 — 对齐 Android TodayWidget.kt:484 coursesOn(effectiveTarget)
        // → WidgetWeekDataLoader.coursesOn (:33-42): ops.coursesForDate 按映射取课
        // (放假日 → 无课; 补班日 → 源日课), 按起始节次排序。
        const visible: CourseEntity[] = HolidayTransferOps.coursesForDate(
          contentKey, table.startDate, table.maxWeek, all, transfersToday)
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
        return new WidgetData(contentKey, visible, table.timeJson, true, isDark, themeKey, statusNum, busyJump);
      }

      // 今天口径 — 开关关 / 开关开但未跳转 (今天还有课 / 学期外 / 无未来课) 时走这里。
      // 取课对齐 Android source.coursesOn(today): ops.coursesForDate 按调休映射 + fixedDate。
      const visibleToday = HolidayTransferOps.coursesForDate(
        contentKey, table.startDate, table.maxWeek, all, transfersToday)
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      return new WidgetData(contentKey, visibleToday, table.timeJson, true, isDark, themeKey, statusNum, busyJump);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWidgetData failed: ${e}`);
      return new WidgetData(todayStr, [], DEFAULT_TIME_JSON, false, isDark, themeKey);
    }
  }

  /** 学期状态 → payload 数值 (0 IN_RANGE, 1 BEFORE_START, 2 AFTER_END) */
  private todayStatusNum(st: SemesterStatus): number {
    return st === SemesterStatus.IN_RANGE ? 0 : (st === SemesterStatus.BEFORE_START ? 1 : 2);
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekListWidgetCard — 7列日列
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekList(formId: string, formDimension: string): Promise<void> {
    const context = this.context;
    const data = await this.loadWeekData(context, formId, false, isNearestBusyDayWidgetWeekList(context));
    // compact 小档 (Android SMALL 变体 <150dp 紧凑脸): daysJson 只装三天真实日期窗口
    // (compactWindowDates 方向 pref), 卡片按 payload 顺序渲染 3 列 — 列选取在 provider 单一口径。
    const weekDays: DayData[] = this.shownWeekDays(data.days, data.visibleDays);
    // 150vp 升档闸 (Android renderWeekList: variant == SMALL && wDp < 150f)。
    // provider 侧先按 getFormRect 真实宽定档；取不到宽度时仍下发 smallVariant=1，
    // 由卡内 onAreaChange 实测宽兜底判定 (WidgetCards.compactFace)。
    const listRect = await this.formRectVp(formId);
    const isSmall = parseInt(formDimension) === 2
      && !(listRect !== null && listRect.width >= 150);

    // 外观 v110 — Android WeekListWidget.loadDataSync 末尾 copy(appearance = Store.read) + weekScheme
    const appearanceResolved: AppearanceSchemeResult = appearanceSchemeFor(context, formId, data.themeKey, data.isDark);
    const scheme = appearanceResolved.scheme;
    // 课程颜色上下文 — 对齐 Android renderWeekListRegular: 胶囊底色走统一取色入口
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);
    colorCtx.isDark = scheme.isDark;
    const dayLabels = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
      STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];

    // 全周课程 — AUTO 模式按行号散色需要同组全部行 (对齐 Android pickCourseColorIntWithGroupRows)
    const allWeekCourses: CourseEntity[] = [];
    for (const d of weekDays) {
      for (const c of d.courses) allWeekCourses.push(c);
    }
    // 今天高亮按日期判 — 对齐 Android WeekGridWidgetProvider.kt:363 isDateToday(dayData.date):
    // 未跳转时与按星期几判逐字节一致; 跳转到其他周时今天不在内容周, 无列高亮。
    const todayStr: string = formatDate(new Date());
    const greyOf: (d: Date) => boolean = await this.greyDayFn(formId);
    const daysJson: FormDayData[] =
      this.serialWeekColumns(weekDays, dayLabels, todayStr, greyOf, colorCtx, allWeekCourses, true);

    // 「·小」档双脸 (Android renderWeekList 的 150dp 升档闸): 全量列 + compact 窗口列一起下发,
    // 卡内按实测宽度选脸 — 窄于 150vp 走 compact 三天窗口, 拖大到 ≥150vp 回全量排版。
    let compactDaysJson = '';
    if (isSmall) {
      const cdays = this.shownCompactDays(
        await this.loadCompactDays(context, formId, data.nearestBusyAnchor), data.visibleDays);
      if (cdays.length > 0) {
        const cpool: CourseEntity[] = [];
        for (const d of cdays) { for (const c of d.courses) cpool.push(c); }
        compactDaysJson = JSON.stringify(
          this.serialWeekColumns(cdays, dayLabels, todayStr, greyOf, colorCtx, cpool, true));
      }
    }

    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJson); payload.schemeJson=JSON.stringify(scheme); payload.formId=formId;
    payload.compactDaysJson = compactDaysJson;
    payload.smallVariant = isSmall ? 1 : 0;
    // 「显示星期」列集下发 — Android renderWeekListRegular:777 读 AppPrefs.getVisibleDays;
    // daysJson/compactDaysJson 已按 visibleDays 收窄, 此键供卡侧复核同一口径。
    payload.visibleDaysJson = JSON.stringify(data.visibleDays);
    payload.strike = isStrikethroughStyle(context) ? 1 : 0;
    // 别名开关 + 课程间分隔线 — 对齐 Android: 渲染时读全局 widget_use_alias / widget_separator
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    payload.showSeparator = AppPrefs.isWidgetSeparator(context) ? 1 : 0;
    // 滚动开关 — 对齐 Android AppPrefs.isWidgetScrollEnabled, 卡片侧订阅 payload.scrollEnabled
    payload.scrollEnabled = isWidgetScrollEnabledFor(context, formId) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    // semester status for the card status row
    payload.semesterStatus = data.semesterStatus;
    // 外观 v110 — Scheme 三标记 (renderWeekList 走 weekScheme)
    payload.courseMarker = appearanceResolved.courseColorMarker ? 1 : 0;
    payload.minimal = appearanceResolved.minimal ? 1 : 0;
    payload.courseFillAlpha = appearanceResolved.courseFillAlpha === null ? -1 : appearanceResolved.courseFillAlpha;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 无课程边界刷新 — Android WidgetBoundaryScheduler.BOUNDARY_FAMILIES
    // 不含 WeekList (HEAD 列式窗口, 无边界语义), 这里同样只靠 updateDuration 周期兜底。
    const total = weekDays.reduce((s, d) => s + d.courses.length, 0);
    hilog.info(DOMAIN, TAG, `WeekList updated: hasTable=${data.hasTable}, days=${data.days.length}, courses=${total}`);
  }
  // ═══════════════════════════════════════════════════════════════
  // WeekViewWidgetCard — 本周课表 (周视图), 纯主题色文字版
  // Android 真源 WeekViewWidget.kt + renderWeekViewRegular: 与 WeekList 布局同构,
  // 课程名无彩色胶囊 — 纯文字, today 0.82 alpha onPrimaryContainer / 其余 onSurfaceVariant,
  // 分隔线开关在 WeekView 是活的; 取数与状态归一口径同 loadWeekData (AFTER_END-only 归零)。
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekView(formId: string, formDimension: string): Promise<void> {
    const context = this.context;
    const data = await this.loadWeekData(context, formId, false, isNearestBusyDayWidgetWeekList(context));
    // compact 小档 (Android SMALL 变体 <150dp 紧凑脸): daysJson 只装三天真实日期窗口
    // (compactWindowDates 方向 pref), 卡片按 payload 顺序渲染 3 列 — 列选取在 provider 单一口径。
    const weekDays: DayData[] = this.shownWeekDays(data.days, data.visibleDays);
    // 150vp 升档闸 — 与 WeekList 同口径 (Android renderWeekView 的 wDp < 150f)
    const viewRect = await this.formRectVp(formId);
    const isSmall = parseInt(formDimension) === 2
      && !(viewRect !== null && viewRect.width >= 150);

    // 外观 v110 — Android WeekViewWidget.loadDataSync 末尾 copy(appearance = Store.read) + weekScheme
    const appearanceResolved: AppearanceSchemeResult = appearanceSchemeFor(context, formId, data.themeKey, data.isDark);
    const scheme = appearanceResolved.scheme;
    const dayLabels = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
      STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];

    // 今天高亮按日期判 — 对齐 Android WeekGridWidgetProvider.kt:363 isDateToday(dayData.date):
    // 未跳转时与按星期几判逐字节一致; 跳转到其他周时今天不在内容周, 无列高亮。
    const todayStr: string = formatDate(new Date());
    const greyOf: (d: Date) => boolean = await this.greyDayFn(formId);
    // WeekView 无彩色胶囊 (纯主题色文字) — withColor=false, 不取 colorCtx
    const daysJson: FormDayData[] =
      this.serialWeekColumns(weekDays, dayLabels, todayStr, greyOf, new WidgetColorContext(), [], false);

    // 「·小」档双脸 (Android renderWeekView 的 150dp 升档闸): 全量列 + compact 窗口列一起下发,
    // 卡内按实测宽度选脸 — 窄于 150vp 走 compact 三天窗口, 拖大到 ≥150vp 回全量排版。
    let compactDaysJson = '';
    if (isSmall) {
      const cdays = this.shownCompactDays(
        await this.loadCompactDays(context, formId, data.nearestBusyAnchor), data.visibleDays);
      if (cdays.length > 0) {
        compactDaysJson = JSON.stringify(
          this.serialWeekColumns(cdays, dayLabels, todayStr, greyOf, new WidgetColorContext(), [], false));
      }
    }

    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJson); payload.schemeJson=JSON.stringify(scheme); payload.formId=formId;
    payload.compactDaysJson = compactDaysJson;
    payload.smallVariant = isSmall ? 1 : 0;
    // 「显示星期」列集下发 — Android renderWeekViewRegular:1120 读 AppPrefs.getVisibleDays;
    // daysJson/compactDaysJson 已按 visibleDays 收窄, 此键供卡侧复核同一口径。
    payload.visibleDaysJson = JSON.stringify(data.visibleDays);
    payload.strike = isStrikethroughStyle(context) ? 1 : 0;
    // 别名开关 + 课程间分隔线 — 对齐 Android: 渲染时读全局 widget_use_alias / widget_separator
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    payload.showSeparator = AppPrefs.isWidgetSeparator(context) ? 1 : 0;
    // 滚动开关 — 对齐 Android AppPrefs.isWidgetScrollEnabled, 卡片侧订阅 payload.scrollEnabled
    payload.scrollEnabled = isWidgetScrollEnabledFor(context, formId) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    // semester status for the card status row
    payload.semesterStatus = data.semesterStatus;
    // 外观 v110 — Scheme 标记 (renderWeekView 走 weekScheme; 纯文字脸 minimal 阴影/分隔线生效)
    payload.courseMarker = appearanceResolved.courseColorMarker ? 1 : 0;
    payload.minimal = appearanceResolved.minimal ? 1 : 0;
    payload.courseFillAlpha = appearanceResolved.courseFillAlpha === null ? -1 : appearanceResolved.courseFillAlpha;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 无课程边界刷新 — Android WidgetBoundaryScheduler.BOUNDARY_FAMILIES
    // 不含 WeekList (HEAD 列式窗口, 无边界语义), 这里同样只靠 updateDuration 周期兜底。
    const total = weekDays.reduce((s, d) => s + d.courses.length, 0);
    hilog.info(DOMAIN, TAG, `WeekView updated: hasTable=${data.hasTable}, days=${data.days.length}, courses=${total}`);
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekGridWidgetCard — 7列网格
  // ═══════════════════════════════════════════════════════════════
  /**
   * 卡片实测尺寸 (vp) — Android RemoteViewsWidgetHelper.computeSizeDp(opts) 的 provider 侧对应物。
   * HarmonyOS 的 FormExtensionAbility 拿不到 AppWidgetOptions，唯一真实尺寸入口是
   * formProvider.getFormRect (@since 20, SystemCapability.Ability.Form)；本工程
   * compatibleSdkVersion = 6.0.1(21)，可用。低版本 / 预览器 / 801 不支持时返回 null，
   * 调用方按各自回退口径处理（WeekList/WeekView 交给卡内 onAreaChange 实测宽，
   * WeekGrid 保持改动前的「2*2 = 小档」行为，不引入回归）。
   */
  private async formRectVp(formId: string): Promise<formInfo.Rect | null> {
    try {
      const r = await formProvider.getFormRect(formId);
      if (r && r.width > 0 && r.height > 0) {
        return r;
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `getFormRect unavailable: ${e}`);
    }
    return null;
  }

  private async updateWeekGrid(formId: string, formDimension: string): Promise<void> {
    const context = this.context;
    // WeekGrid 最小档 (Android week_grid_small 2x2): 数据 = 最近有课日/今天,
    // 卡面 = 今日课程脸 (无导航钮, 底部条只亮「+N」胶囊) — 复用 updateToday 全管线。
    // 150vp 升档闸逐条移植 Android WeekGridWidgetProvider.kt:135
    // (variant == SMALL && wDp < 150f)：被拖大到 ≥150vp 回全量网格排版。
    // 取不到真实宽时 updateToday(minMode, weekGridFamily) 内部合并全量网格脸
    // 进同一份绑定 (双脸下发), 卡内实测宽 ≥150vp 升档。
    const gridRect = await this.formRectVp(formId);
    if (parseInt(formDimension) === 2 && !(gridRect !== null && gridRect.width >= 150)) {
      await this.updateToday(formId, true, true);
      return;
    }

    await this.publishWeekGridFullFace(formId, formDimension, gridRect);
    // 无课程边界刷新 — Android BOUNDARY_FAMILIES 不含普通 WeekGrid;
    // 最小档(2x2)走 updateToday 管线, 由 Today 分支按族表排界。
  }

  /**
   * WeekGrid 全量网格脸 — 原 updateWeekGrid 主体原样迁入 (REGULAR 档逐字节不变)。
   * 「·小」档双脸: smallVariant=1 时本脸与今日脸 (updateToday minMode=1) 一起下发,
   * 卡内按实测宽选脸 — Android WeekGridWidgetProvider.kt:135 的 wDp<150f 升档闸。
   * 双脸下发时 publish=false: 只构造 payload 交回调用方合并进今日脸绑定 —
   * formProvider.updateForm 是整包替换, 分两次推会把今日脸字段抹掉。
   */
  private async publishWeekGridFullFace(formId: string, formDimension: string = '2',
    gridRect: formInfo.Rect | null = null, publish: boolean = true): Promise<FormBindingPayload> {
    const context = this.context;
    const data = await this.loadWeekData(context, formId, true, isNearestBusyDayWidgetWeekGrid(context));
    const greyOf: (d: Date) => boolean = await this.greyDayFn(formId);

    // 外观 v110 — Android WeekGridWidgetProvider.loadWeekData 末尾 copy(appearance = Store.read)
    // + renderBitmap appearanceScheme (bgSurface/bgContainer/fg 三组取色)
    const appearanceResolved: AppearanceSchemeResult = appearanceSchemeFor(context, formId, data.themeKey, data.isDark);
    const scheme = appearanceResolved.scheme;
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);
    // Android WeekGridWidgetProvider:215/472 — 网格取色用 data.isDark + 原 scheme.secondaryContainer,
    // appearanceScheme 只换 bg/fg, 不翻转取色深浅
    colorCtx.isDark = data.isDark;
    const todayDow = todayDayOfWeek(new Date());

    // Determine widget size from dimension
    // FormDimension enum: 2=2*2, 3=2*4, 4=4*4
    // 优先用 getFormRect 的真实 vp（对齐 Android 按 OPTION_APPWIDGET_SIZES 取实际宽高），
    // 取不到才按档位回退典型值 —— 回退值与改动前逐字节一致。
    let wDp = 320;
    let hDp = 280;
    const dimNum = parseInt(formDimension) || 0;
    if (dimNum === 4) {  // 4*4
      wDp = 320;
      hDp = 280;
    } else if (dimNum === 3) {  // 2*4
      wDp = 640;
      hDp = 140;
    }
    if (gridRect !== null) {
      // 卡侧 designWidth=720 + autoDesignWidth：下发的是布局几何 (vp)，
      // getFormRect 给的也是 vp，同一量纲，可直接替换典型值。
      wDp = Math.round(gridRect.width);
      hDp = Math.round(gridRect.height);
    }

    // maxNode
    const rawMaxNode = data.days.reduce((max, d) => {
      const dayMax = d.courses.reduce((m, c) => Math.max(m, c.startNode + c.step - 1), 0);
      return Math.max(max, dayMax);
    }, 0);
    const maxNode = Math.max(rawMaxNode, 1);

    // Time slots
    const timeJson = data.days.length > 0 ? data.days[0].timeJson : DEFAULT_TIME_JSON;
    const allSlots = parseTimeSlots(timeJson);
    const slots = allSlots.slice(0, maxNode);

    // ── 长课间薄带检测 (Android WeekGridWidgetProvider.kt:255-265 同口径) ──
    // longBreakSpacing 闸控; displayedNodeEnds = 显示行节号 (逐节行 nodeEnd==node)。
    const longBreakSpacing: boolean = isGridLongBreakSpacing(context);
    const displayedNodeEnds: number[] = [];
    for (let i = 0; i < slots.length; i++) { displayedNodeEnds.push(slots[i].node); }
    let mealRowsList: number[] = [];
    if (longBreakSpacing) {
      const allCoursesForMeal: CourseEntity[] = [];
      for (const d of data.days) {
        for (const c of d.courses) { allCoursesForMeal.push(c); }
      }
      MealBreakDetector.detectDisplayRowIndexes(timeJson, allCoursesForMeal, displayedNodeEnds)
        .forEach((v: number) => { mealRowsList.push(v); });
      mealRowsList.sort((a, b) => a - b);
    }
    // 有效餐段带数 — 与 Android mealBreakCount = afterRows.count { it in 0 until maxNode - 1 } 同口径
    let mealBreakCount: number = 0;
    for (const r of mealRowsList) {
      if (r >= 0 && r < maxNode - 1) { mealBreakCount++; }
    }
    // 长课间薄带厚度 (vp) — Android mealBreakBandPx 24dp×density×fontScale; 卡片无 fontScale 通道按 24
    const mealGapExtra: number = 24;

    // Layout
    const outerPad = 6;
    const headerH = 56;
    // legacy 隐藏时间行 — Android WeekGridWidgetProvider: timeW = hideTime ? 36 : 40
    const hideTime: boolean = isPeriodHeaderHideTime(context);
    const timeW = hideTime ? 36 : 40;
    const gapH = 1.5;
    const gapW = 2.5;
    const sortedDays = [...data.visibleDays].sort((a, b) => a - b);
    const dayCount = Math.min(Math.max(sortedDays.length, 1), 7);

    const bodyW = wDp - outerPad * 2;
    // bodyH 地板 20vp — 对齐 Android weekGridBodyGeomPx (hPx - 6dp*2 - 56dp).coerceAtLeast(20dp)
    const bodyH = Math.max(hDp - outerPad * 2 - headerH, 20);
    const totalGapW = gapW * (dayCount + 1);
    const dayW = Math.max((bodyW - timeW - totalGapW) / dayCount, 10);
    const totalGapH = gapH * (maxNode + 1);
    // 餐段薄带先从可用 body 高扣除, 余高均分为等高行 (Android weekGridBodyGeomPx 行高刚性口径)
    const slotH = Math.max((bodyH - totalGapH - mealGapExtra * mealBreakCount) / maxNode, 3);
    const perNodeHeight = Math.max((hDp - 30 - 12) / maxNode, 40);

    // Day data
    // groupRows 取全周同 groupId 行 (对齐 Android WeekGridWidgetProvider 的
    // allCourses.filter { it.groupId == course.groupId }) — AUTO 模式按行号散色
    // 需要同组全部行, 不能只取当天行。
    const allWeekCourses: CourseEntity[] = [];
    for (const d of data.days) {
      for (const c of d.courses) allWeekCourses.push(c);
    }
    const sortedDayData: FormDayData[] = [];
    // 今天高亮按日期判 — 对齐 Android WeekGridWidgetProvider.kt:363 isDateToday(dayData.date):
    // 未跳转时与按星期几判逐字节一致; 跳转到其他周时今天不在内容周, 无列高亮。
    const todayStr: string = formatDate(new Date());
    for (const dow of sortedDays) {
      const dayData = data.days.find(d => d.dayOfWeek === dow);
      const item = new FormDayData();
      item.dow = dow; item.isToday = (dayData !== undefined && formatDate(dayData.date) === todayStr) ? 1 : 0; item.dayName = localizedDay(dow); item.dateStr = data.showDate && dayData ? shortDate(dayData.date) : ''; item.courseCount = dayData?.courses.length || 0;
      if (dayData) { const laneRects = gridDayLanes(dayData.courses, dayData.timeJson); for (const c of dayData.courses) { const fc = new FormCourseData(); fc.id=c.id; fc.courseName=c.courseName; fc.room=c.room || ''; fc.startNode=c.startNode; fc.step=c.step; fc.bgColor=widgetCourseColor(c, this.groupRowsOf(allWeekCourses, c), colorCtx); fc.isDarkOn=isDarkOnColor(fc.bgColor) ? 1 : 0; fc.timeStr=widgetCourseTimeText(c, dayData.timeJson); fc.day=c.day || dow; fc.alias=c.alias; fc.grey=greyOf(dayData.date) ? 1 : 0; const laneRect = laneRects.find(r => r.course.id === c.id); fc.laneStart = laneRect !== undefined ? laneRect.laneStartFraction : 0; fc.laneW = laneRect !== undefined ? laneRect.laneWidthFraction : 1; item.courses.push(fc); } }
      item.dayOfWeek=dow; item.dayLabel=item.dayName; item.coursesJson=JSON.stringify(item.courses); sortedDayData.push(item);
    }

    // Slot data
    const slotsJson: FormSlotData[] = [];
    for (let i = 0; i < slots.length; i++) { const item = new FormSlotData(); item.node=slots[i].node; item.start=slots[i].start; item.period=i+1; slotsJson.push(item); }

    const bindingPayload = new FormBindingPayload(); bindingPayload.formId=formId;
    bindingPayload.loading=0; bindingPayload.hasTable=data.hasTable ? 1 : 0; bindingPayload.isDark=data.isDark ? 1 : 0; bindingPayload.schemeJson=JSON.stringify(scheme); bindingPayload.daysJson=JSON.stringify(sortedDayData);
    bindingPayload.maxNode=maxNode; bindingPayload.dayCount=dayCount; bindingPayload.wDp=wDp; bindingPayload.hDp=hDp; bindingPayload.dayW=dayW; bindingPayload.slotH=slotH; bindingPayload.perNodeHeight=perNodeHeight; bindingPayload.headerH=headerH; bindingPayload.timeW=timeW; bindingPayload.outerPad=outerPad; bindingPayload.slotsJson=JSON.stringify(slotsJson);
    bindingPayload.hideTime = hideTime ? 1 : 0;
    // 分隔线/长课间几何下发 — 卡片侧 WidgetCards 订阅 (commit 0440e106d #159 widget 口径)
    bindingPayload.showSeparators = isGridShowSeparators(context) ? 1 : 0;
    bindingPayload.gapH = gapH;
    bindingPayload.gapW = gapW;
    bindingPayload.mealRowsJson = JSON.stringify(mealRowsList);
    bindingPayload.mealGapExtra = mealGapExtra;
    // 别名开关 — 对齐 Android: 渲染时读全局 widget_use_alias (AppPrefs.isWidgetUseAlias)
    bindingPayload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    // 滚动开关 — 对齐 Android AppPrefs.isWidgetScrollEnabled, 卡片侧订阅 payload.scrollEnabled
    bindingPayload.scrollEnabled = isWidgetScrollEnabledFor(context, formId) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    bindingPayload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    bindingPayload.strike = isStrikethroughStyle(context) ? 1 : 0;
    bindingPayload.semesterStatus = data.semesterStatus;
    // 外观 v110 — Scheme 三标记 (Android WeekGrid appearanceScheme 分支)
    bindingPayload.courseMarker = appearanceResolved.courseColorMarker ? 1 : 0;
    bindingPayload.minimal = appearanceResolved.minimal ? 1 : 0;
    bindingPayload.courseFillAlpha = appearanceResolved.courseFillAlpha === null ? -1 : appearanceResolved.courseFillAlpha;
    // 「·小」档双脸 — 本脸是全量网格; minMode=0 让卡内 gridFullFace 升档时直接画网格
    bindingPayload.minMode = 0;
    bindingPayload.smallVariant = parseInt(formDimension) === 2 ? 1 : 0;
    bindingPayload.visibleDaysJson = JSON.stringify(data.visibleDays);
    if (publish) {
      const binding = formBindingData.createFormBindingData(bindingPayload);
      await formProvider.updateForm(formId, binding);
    }
    const total = data.days.reduce((s, d) => s + d.courses.length, 0);
    hilog.info(DOMAIN, TAG, `WeekGrid updated: hasTable=${data.hasTable}, courses=${total}, maxNode=${maxNode}`);
    return bindingPayload;
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekGridWideWidgetCard — 4x2 宽档双脸 (Android WeekGridWideRenderer 移植)
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekGridWide(formId: string, wideMode: number): Promise<void> {
    const context = this.context;
    const wd: WideDataBuild = await this.loadWideData(context, formId, wideMode);
    // 外观 v110 — Android WeekGridWideWidgetProvider.loadData copy(appearance = Store.read)
    // + WeekGridWideRenderer appearanceScheme (bg / onSurfaceVariant / onSurface)
    const appearanceResolved: AppearanceSchemeResult = appearanceSchemeFor(context, formId, wd.themeKey, wd.isDark);
    const scheme = appearanceResolved.scheme;
    const colorCtx = await this.buildColorContext(context, wd.isDark, wd.themeKey);
    // Android WeekGridWideRenderer:197 取色用 data.isDark (原始主题深浅), 不随自定义底色翻转
    colorCtx.isDark = wd.isDark;
    const today: Date = new Date();
    const todayStr: string = formatDate(today);
    // groupRows = 全窗口日期课程并集 (Android: data.days.flatMap { it.courses })
    const allWide: CourseEntity[] = [];
    for (const d of wd.days) {
      for (const c of d.courses) { allWide.push(c); }
    }
    const daysJsonArr: WideSerialDay[] = [];
    for (const d of wd.days) {
      const dayItem = new WideSerialDay();
      dayItem.dow = d.dayOfWeek;
      dayItem.dayName = localizedDay(d.dayOfWeek);
      dayItem.dateStr = shortDate(d.date);
      dayItem.isToday = (formatDate(d.date) === todayStr) ? 1 : 0;
      dayItem.isGrey = d.isGrey ? 1 : 0;
      const lanes = gridDayLanes(d.courses, d.timeJson);
      for (const lane of lanes) {
        const c = lane.course;
        const fc = new WideSerialCourse();
        fc.id = c.id;
        fc.courseName = c.courseName;
        fc.alias = c.alias;
        fc.room = c.room || '';
        fc.bgColor = widgetCourseColor(c, this.groupRowsOf(allWide, c), colorCtx);
        // 节次区间 — Android renderer 的 first/end 计算; 小数行保留全空间, 交集卡侧算
        const first: number = wd.periods.findIndex((p: WidePeriodBuild): boolean => p.node >= c.startNode);
        let lastIdx: number = -1;
        for (let pi = wd.periods.length - 1; pi >= 0; pi--) {
          if (wd.periods[pi].node < c.startNode + Math.max(c.step, 1)) { lastIdx = pi; break; }
        }
        const endIdx: number = lastIdx + 1;
        if (first < 0 || endIdx <= first) { continue; }
        let spanStart: number = first;
        let spanEnd: number = endIdx;
        if (c.ownTime || c.isIrregularTime) {
          const frac = timeToFractionalRowsJson(c.startTime, c.endTime, d.timeJson);
          if (frac !== null) { spanStart = frac.startFrac; spanEnd = frac.endFrac; }
        }
        fc.startSpan = spanStart;
        fc.spanLen = spanEnd - spanStart;
        fc.laneStart = lane.laneStartFraction;
        fc.laneW = lane.laneWidthFraction;
        fc.grey = d.isGrey ? 1 : 0;
        dayItem.courses.push(fc);
      }
      daysJsonArr.push(dayItem);
    }
    const periodsArr: WideSerialPeriod[] = [];
    for (const p of wd.periods) {
      const sp = new WideSerialPeriod();
      sp.node = p.node; sp.startMinute = p.startMinute; sp.endMinute = p.endMinute; sp.hasTime = p.hasTime;
      periodsArr.push(sp);
    }
    const payload = new FormBindingPayload(); payload.formId=formId;
    payload.loading = 0;
    payload.hasTable = wd.hasTable ? 1 : 0;
    payload.isDark = wd.isDark ? 1 : 0;
    payload.schemeJson = JSON.stringify(scheme);
    payload.wDp = 640;
    payload.hDp = 140;
    payload.daysJson = JSON.stringify(daysJsonArr);
    payload.periodsJson = JSON.stringify(periodsArr);
    payload.wideMode = wideMode;
    payload.labelSide = isWideGridLabelRightFor(context, formId) ? 2 : 1;
    payload.showSeparators = isGridShowSeparators(context) ? 1 : 0;
    payload.colorless = isWidgetColorlessWithoutContext() ? 1 : 0;
    payload.strike = isStrikethroughStyle(context) ? 1 : 0;
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    // 宽网格日期行恒定可见。
    payload.showDate = 1;
    // 外观 v110 — Scheme 三标记 (宽档渲染 bg/onSurfaceVariant 走 appearanceScheme)
    payload.courseMarker = appearanceResolved.courseColorMarker ? 1 : 0;
    payload.minimal = appearanceResolved.minimal ? 1 : 0;
    payload.courseFillAlpha = appearanceResolved.courseFillAlpha === null ? -1 : appearanceResolved.courseFillAlpha;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 边界刷新 — 竖排按节次窗移位边界 (Android armNext 对 WeekGridVertical 走
    // nextWidePeriodBoundary, 按单节 end 而非多节课程行末); 横排全节次窗不滚
    // (Android PeriodWindow(0, periods.size), armNext 候选不含横排) → 只排午夜兜底。
    if (wideMode === WIDE_MODE_VERTICAL) {
      await this.scheduleWideVerticalBoundary(formId, wd.periods);
    } else {
      await this.scheduleNextBoundary(formId, [], '');
    }
    const total = allWide.length;
    hilog.info(DOMAIN, TAG, `WeekGridWide updated: mode=${wideMode}, days=${wd.days.length}, courses=${total}, hasTable=${wd.hasTable}`);
  }

  /** Android WeekGridWideWindowCore.visibleDates: 横排=今日起3天, 竖排=周一整周 */
  private wideVisibleDates(today: Date, wideMode: number): Date[] {
    if (wideMode === WIDE_MODE_HORIZONTAL) {
      return [today, plusDays(today, 1), plusDays(today, 2)];
    }
    const wideDays: Date[] = [];
    for (let i = 0; i < 7; i++) {
      wideDays.push(plusDays(today, i - (dayOfWeek(today) - 1)));
    }
    return wideDays;
  }

  /** 节次表 — parseTimeSlots + parseClockMinutes 得 node/起止分钟 (Android periods() 同构) */
  private widePeriodsOf(timeJson: string): WidePeriodBuild[] {
    const out: WidePeriodBuild[] = [];
    try {
      const slots: TimeSlotEntry[] = parseTimeSlots(timeJson);
      for (const s of slots) {
        const sm: number = parseClockMinutes(s.start);
        const em: number = parseClockMinutes(s.end);
        const ok: boolean = sm >= 0 && em > sm;
        out.push(new WidePeriodBuild(s.node, sm, em, ok ? 1 : 0));
      }
      out.sort((a: WidePeriodBuild, b: WidePeriodBuild): number => a.node - b.node);
    } catch (e) {
      console.error('ScheduleWidget: widePeriodsOf failed', e);
    }
    return out;
  }

  /**
   * Android WeekGridWideWidgetProvider.dataForSource 鸿蒙版:
   * 日期窗 + coursesForDate (调休映射 + 学期前预习行 inWeek(1)) + per-date 灰显。
   * 节次表 = 首日 timeJson (Android renderer periods(data.days.first()) 同源)。
   */
  private async loadWideData(context: Context, formId: string, wideMode: number): Promise<WideDataBuild> {
    const isDark: boolean = AppPrefs.isDarkMode(context);
    const themeKey: string = AppPrefs.getThemeKey(context);
    const table = await WidgetTableResolver.resolveTableForForm(context, formId);
    if (!table) { return new WideDataBuild([], [], false, isDark, themeKey); }
    const db = SleepyDatabase.getInstance();
    if (!db) { return new WideDataBuild([], [], false, isDark, themeKey); }
    const rows: CourseEntity[] = await db.courseDao.getByTable(table.id);
    const transfers = getHolidayTransfers(context, table.id);
    const gOpts = holidayGreyOptions(context);
    const gOver = holidayOverrides(context);
    const today: Date = new Date();
    // 日期窗锚点 — Android dataForSource: NEAREST_BUSY_DAY 时锚 targetDate,
    // 族闸 = WidgetWeekGrid 键 (WeekGridWideWidgetProvider.loadData 同源)。
    const ctx: WeekDisplayContext = this.busyDayContext(table, rows, isNearestBusyDayWidgetWeekGrid(context));
    const anchorDate: Date = this.isBusyDayJump(ctx) ? ctx.targetDate : today;
    const dates: Date[] = this.wideVisibleDates(anchorDate, wideMode);
    const days: WideDayBuild[] = [];
    for (const d of dates) {
      const key: string = formatDate(d);
      const src: string | null = HolidayTransferOps.courseDateForDate(key, transfers);
      const actual = HolidayTransferOps.coursesForDate(key, table.startDate, table.maxWeek, rows, transfers)
        .sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
      const untouched: boolean = transfers.every((t) => t.sourceDate !== key && t.targetDate !== key);
      if (untouched && src === null && semesterStatus(table.startDate, table.maxWeek, d) === SemesterStatus.BEFORE_START) {
        const dow: number = dayOfWeek(d);
        const preview = rows.filter((c: CourseEntity): boolean => c.fixedDate === null && c.day === dow && c.inWeek(1))
          .sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
        for (const c of preview) { actual.push(c); }
      }
      // Android coursesForDate(source, date): (actual + preview).sortedBy { startNode } — 合排
      actual.sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
      const grey: boolean = shouldGreyDate(d, gOver, gOpts, transfers);
      days.push(new WideDayBuild(d, dayOfWeek(d), actual, table.timeJson, grey));
    }
    const tj: string = days.length > 0 ? days[0].timeJson : DEFAULT_TIME_JSON;
    const periods: WidePeriodBuild[] = this.widePeriodsOf(tj);
    return new WideDataBuild(days, periods, true, isDark, themeKey);
  }
  // ═══════════════════════════════════════════════════════════════
  // TwoDayWidgetCard — 今明两天
  // ═══════════════════════════════════════════════════════════════
  private async updateTwoDay(formId: string): Promise<void> {
    const context = this.context;
    // 紧凑窗口方向 — 对齐 Android WidgetCompactWindowStore.isTodayFirst (全局一档):
    // true = 今天/明天, false = 昨天/今天 (鸿蒙两日卡固定两栏, 窗口随之平移)
    const todayFirst = true;
    const data = await this.loadTwoDayData(context, formId, todayFirst);
    // 外观 v110 — Android TwoDayWidget.loadDataSync 末尾 copy(appearance = Store.read)
    const appearance: TodayWidgetAppearance = TodayWidgetAppearanceStore.read(context, formId);
    const appearanceResolved: AppearanceSchemeResult = resolveTodayScheme(
      resolveSchemePublic(data.themeKey, data.isDark), appearance);
    const scheme = appearanceResolved.scheme;
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);
    colorCtx.isDark = scheme.isDark;

    // groupRows 取今明两天全部同 groupId 行 (对齐 Android 两日小组件口径)
    const allTwoDayCourses: CourseEntity[] = [];
    for (const d of data.days) {
      for (const c of d.courses) allTwoDayCourses.push(c);
    }

    // Build TwoDayJson format that TwoDayWidgetCard.parseDays() expects
    const daysJsonArr: TwoDaySerialDay[] = [];
    const twoDayGreyOf: (d: Date) => boolean = await this.greyDayFn(formId);
    for (const d of data.days) {
      const courseItems: TwoDaySerialCourse[] = [];
      for (const c of d.courses) {
        const ci = new TwoDaySerialCourse();
        ci.id = c.id;
        ci.courseName = c.courseName;
        ci.alias = c.alias;
        ci.room = c.room || '';
        ci.timeStr = widgetCourseTimeText(c, d.timeJson);
        ci.winTime = this.windowTimeRange(c, d.timeJson);
        ci.grey = twoDayGreyOf(d.date) ? 1 : 0;
        ci.bgColor = widgetCourseColor(c, this.groupRowsOf(allTwoDayCourses, c), colorCtx);
        ci.day = c.day || d.dayOfWeek;
        ci.startNode = c.startNode;
        courseItems.push(ci);
      }
      const day = new TwoDaySerialDay();
      day.title = d.isToday ? STR.today_today : (d.isTomorrow ? STR.tomorrow : d.dayName);
      day.dayLabel = d.dayLabel;
      day.isToday = d.isToday ? 1 : 0;
      day.isTomorrow = d.isTomorrow ? 1 : 0;
      day.dayOfWeek = d.dayOfWeek;
      day.courses = courseItems;
      for (const laneRow of weekLaneRows(d.courses, d.timeJson)) {
        const serialRow = new TwoDaySerialRow();
        serialRow.laneCount = laneRow.laneCount;
        for (const rowCourse of laneRow.courses) {
          serialRow.ids.push(rowCourse.id);
          serialRow.lanes.push(laneRow.laneCount > 1 ? (laneRow.laneOf.get(rowCourse.id) ?? 0) : 0);
        }
        day.rows.push(serialRow);
      }
      daysJsonArr.push(day);
    }

    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJsonArr); payload.schemeJson=JSON.stringify(scheme); payload.formId=formId;
    // 别名开关 — 对齐 Android: 渲染时读全局 widget_use_alias (AppPrefs.isWidgetUseAlias)
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    // 滚动开关 + 紧凑窗口方向 — 卡片侧订阅 payload.scrollEnabled / payload.compactTodayFirst
    payload.scrollEnabled = isWidgetScrollEnabledFor(context, formId) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    payload.compactTodayFirst = todayFirst ? 1 : 0;
    // 学期外屏幕 + 列头日期闸 — 对齐 Android renderTwoDay 学期外分支 / showDate 门
    payload.semesterStatus = data.semesterStatus;
    payload.showDate = AppPrefs.isShowDate(context) ? 1 : 0;
    payload.strike = isStrikethroughStyle(context) ? 1 : 0;
    // 外观 v110 — 胶囊开关 (computeTwoDayWindowInputs showCapsule) + Scheme 三标记
    payload.showCapsule = appearance.showRemainingCourseCapsule ? 1 : 0;
    payload.courseMarker = appearanceResolved.courseColorMarker ? 1 : 0;
    payload.minimal = appearanceResolved.minimal ? 1 : 0;
    payload.courseFillAlpha = appearanceResolved.courseFillAlpha === null ? -1 : appearanceResolved.courseFillAlpha;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 边界刷新 — 今日列 (窗口方向为今日居第二位时 days[1] 才是今天, 用 isToday 定位最稳)
    const todayDay = data.days.find((d: DayData): boolean => d.isToday);
    if (todayDay) {
      await this.scheduleNextBoundary(formId, todayDay.courses, todayDay.timeJson);
    }
    hilog.info(DOMAIN, TAG, `TwoDay updated: days=${data.days.length}, hasTable=${data.hasTable}, todayFirst=${todayFirst ? 1 : 0}`);
  }

  /**
   * 复刻 Kotlin TwoDayWidget.loadDataSync()：常态窗口固定为今天和明天。
   *
   * 最近有课日跳转对齐 Android TwoDayWidget.loadDataSync (TwoDayWidget.kt:194-209):
   * NEAREST_BUSY_DAY 档两列 = 最近两个未来有课日 (从今天次日起按日历顺序);
   * 不足两个有课日 → [targetDate, targetDate+1] 保持日历相邻;
   * 开关关 / 未跳转 = 今天和明天。
   */
  private async loadTwoDayData(context: Context, formId: string, todayFirst: boolean): Promise<TwoDayData> {
    const today = new Date();
    const windowStart = todayFirst ? today : plusDays(today, -1);
    const windowSecond = todayFirst ? plusDays(today, 1) : today;
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);

    try {
      const table = await WidgetTableResolver.resolveTableForForm(context, formId);
      if (!table) {
        return new TwoDayData([], false, isDark, themeKey);
      }

      const db = SleepyDatabase.getInstance();
      if (!db) return new TwoDayData([], false, isDark, themeKey);

      // 「没课时显示最近有课的一天」— 族闸 WidgetTwoDay 键 + trigger 在 busyDayContext
      const all = await db.courseDao.getByTable(table.id);
      const ctx: WeekDisplayContext = this.busyDayContext(table, all, isNearestBusyDayWidgetTwoDay(context));
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
      if (this.isBusyDayJump(ctx)) {
        // 对齐 Android TwoDayWidget.kt:198 findNearestBusyDays(count=2, transfers):
        // 两列 = 最近两个未来有课日; 不足两个 → targetDate+1 日历相邻 (:207)
        const nearest: Date[] = WeekDisplayResolver.findNearestBusyDays(
          table.startDate, ctx.actualWeek, table.maxWeek, today, all, 2, transfers);
        if (nearest.length >= 2) {
          return await this.twoDayWindowData([nearest[0], nearest[1]], all, table, isDark, themeKey);
        }
        return await this.twoDayWindowData([ctx.targetDate, plusDays(ctx.targetDate, 1)], all, table, isDark, themeKey);
      }

      // 现状窗口口径 (开关关 / 未跳转): 每列取课对齐 Android source.coursesOn(date)
      // — ops.coursesForDate 调休映射 + fixedDate + 源日周次 (放假日无课/补班日上源日课)。
      const startDow = dayOfWeek(windowStart);
      const secondDow = dayOfWeek(windowSecond);
      const startCourses = HolidayTransferOps.coursesForDate(
        formatDate(windowStart), table.startDate, table.maxWeek, all, transfers)
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      const secondCourses = HolidayTransferOps.coursesForDate(
        formatDate(windowSecond), table.startDate, table.maxWeek, all, transfers)
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);

      return new TwoDayData([
        new DayData(windowStart, startDow, startCourses, table.timeJson),
        new DayData(windowSecond, secondDow, secondCourses, table.timeJson),
      ], true, isDark, themeKey, this.twoDayStatusNum(table, windowStart, [
        new DayData(windowStart, startDow, startCourses, table.timeJson),
        new DayData(windowSecond, secondDow, secondCourses, table.timeJson),
      ]));
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadTwoDayData failed: ${e}`);
      return new TwoDayData([], false, isDark, themeKey);
    }
  }

  /**
   * 跳转档两列数据 — 每列取课对齐 Android TwoDayWidget.kt:211 source.coursesOn(date)
   * → WidgetWeekDataLoader.coursesOn: ops.coursesForDate 按映射取课 (放假日 → 无课;
   * 补班日 → 源日课), 从全表课程过滤 (按星期几的单日查询查不到被调课挪来的行),
   * 按起始节次排序。
   */
  private async twoDayWindowData(dates: Date[], allCourses: CourseEntity[], table: TimeTableEntity,
    isDark: boolean, themeKey: string): Promise<TwoDayData> {
    const days: DayData[] = [];
    const transfers: HolidayTransferEntry[] = getHolidayTransfers(this.context, table.id);
    for (const date of dates) {
      const dow: number = dayOfWeek(date);
      const dateKey: string = formatDate(date);
      const courses: CourseEntity[] = HolidayTransferOps.coursesForDate(
        dateKey, table.startDate, table.maxWeek, allCourses, transfers)
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      days.push(new DayData(date, dow, courses, table.timeJson));
    }
    return new TwoDayData(days, true, isDark, themeKey, this.twoDayStatusNum(table, dates[0], days));
  }

  /** 学期状态数值 (Android TwoDayWidget.kt:210/226): 有课一律按在学期内, 无课才暴露未开始/已结束 */
  private twoDayStatusNum(table: TimeTableEntity, firstDate: Date, days: DayData[]): number {
    const st: SemesterStatus = semesterStatus(table.startDate, table.maxWeek, firstDate);
    if (st === SemesterStatus.BEFORE_START) {
      let any = false;
      for (const d of days) {
        if (d.courses.length > 0) {
          any = true;
          break;
        }
      }
      return any ? 0 : 1;
    }
    if (st === SemesterStatus.AFTER_END) {
      let any = false;
      for (const d of days) {
        if (d.courses.length > 0) { any = true; break; }
      }
      return any ? 0 : 2;
    }
    return 0;
  }

  /**
   * 复刻 Kotlin WeekListWidget.loadWeekData() + WeekGridWidget.loadWeekData()。
   *
   * 最近有课日跳转对齐 Android WeekListWidget.kt:183 / WeekGridWidgetProvider.kt:1047:
   * enabled 闸开且 NEAREST_BUSY_DAY 时内容周 = targetWeek, 各列日期锚在
   * targetDate 所在周 (Android source.dateFor = dateOfWeekDay(display.targetDate, dow),
   * 周视图无标题文案分支); 开关关 = 内容周 currentWeek + 日期锚今天, 与现状逐字节一致。
   */
  private async loadWeekData(context: Context, formId: string, useVisibleDays: boolean,
    familyEnabled: boolean): Promise<WeekData> {
    const today = new Date();
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);
    const displayMode = AppPrefs.getDisplayMode(context);
    const showDate = AppPrefs.isShowDate(context);
    const visibleDays = AppPrefs.getVisibleDays(context);

    try {
      // 每实例绑定表优先 — Android WidgetWeekDataLoader.resolve → resolveBoundTable(appWidgetId)
      const table = await WidgetTableResolver.resolveTableForForm(context, formId);
      if (!table) {
        return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
      }

      const db = SleepyDatabase.getInstance();
      if (!db) return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);

      // 「没课时显示最近有课的一天」— 族闸 (WeekGrid/WeekList 各自键) + trigger 在 busyDayContext;
      // 全表课程喂 resolve (Android WidgetWeekDataLoader 单一口径)。
      const all = await db.courseDao.getByTable(table.id);
      const ctx: WeekDisplayContext = this.busyDayContext(table, all, familyEnabled);
      const jump: boolean = this.isBusyDayJump(ctx);
      const anchorDate: Date = jump ? ctx.targetDate : today;
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);

      const daysToLoad = useVisibleDays ? visibleDays : [1, 2, 3, 4, 5, 6, 7];
      const days: DayData[] = [];
      for (const dow of daysToLoad) {
        // 列日期 — Android WidgetWeekSource.dateFor: 学期前且 NORMAL 钳到第 1 周 (预习),
        // 否则锚在 targetDate (跳转) / 今天 (NORMAL) 所在周。
        const date: Date = (ctx.semesterStatus === SemesterStatus.BEFORE_START && !jump)
          ? DateUtils.dateOfWeek(table.startDate, 1, dow)
          : dateOfWeekDay(anchorDate, dow);
        // 取课 — Android source.coursesOn(date, previewBeforeStart=true) 单一口径:
        // 调休映射 (放假日无课/补班日上源日课) + fixedDate + 该日期所在周周次。
        const visible = this.weekColumnCourses(table, all, transfers, date);
        days.push(new DayData(date, dow, visible, table.timeJson));
      }

      hilog.info(DOMAIN, TAG, `loadWeekData: table=${table.id}, week=${ctx.targetWeek}, totalCourses=${days.reduce((s, d) => s + d.courses.length, 0)}`);
      // 学期状态 — 对齐 Android WeekList/WeekView loadDataSync: 仅学期后且有课 → 回 IN_RANGE
      // (学期前预览课保留 BEFORE_START, 状态行照画 — Android renderWeekList 学期外状态行同源)
      const st: SemesterStatus = semesterStatus(table.startDate, table.maxWeek, anchorDate);
      return new WeekData(days, true, isDark, themeKey, displayMode, showDate, visibleDays,
        this.weekStatusNumOf(st, days), jump ? ctx.targetDate : null);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWeekData failed: ${e}`);
      return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
    }
  }

  /**
   * 周族单列取课 — Android WidgetWeekSource.coursesOn(date, previewBeforeStart=true) 1:1:
   * 学期后且该日非补班日 → 清空; 学期前且该日与调休无涉 → 第 1 周预习课;
   * 其余 → ops.coursesForDate (调休映射 + fixedDate + 源日周次), 按起始节次排序。
   */
  private weekColumnCourses(table: TimeTableEntity, all: CourseEntity[],
    transfers: HolidayTransferEntry[], date: Date): CourseEntity[] {
    const key: string = formatDate(date);
    const untouched: boolean = transfers.every((t: HolidayTransferEntry): boolean =>
      t.sourceDate !== key && t.targetDate !== key);
    const st: SemesterStatus = semesterStatus(table.startDate, table.maxWeek, date);
    if (st === SemesterStatus.AFTER_END && transfers.every((t: HolidayTransferEntry): boolean => t.targetDate !== key)) {
      return [];
    }
    if (untouched && st === SemesterStatus.BEFORE_START) {
      const dow: number = dayOfWeek(date);
      return all.filter((c: CourseEntity): boolean => c.fixedDate === null && c.day === dow && c.inWeek(1))
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
    }
    return HolidayTransferOps.coursesForDate(key, table.startDate, table.maxWeek, all, transfers)
      .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
  }

  /**
   * compact 小档三天窗口 — 对齐 Android WidgetCompactWindow.build (「本周课表 · 小」专用):
   * 窗口 = compactWindowDates 三天真实日期 (compact_window_today_first 默认今日居第一位
   * → [t,+1,+2] / 否则 [t-1,t,+1]); 每列按该日期所在周周次过滤课程, 可越出本周;
   * 学期后日期课程清空 (coursesForDate 周次过滤自带), 学期前钳制第 1 周预习口径。
   */
  private async loadCompactDays(context: Context, formId: string, anchorDate: Date | null = null): Promise<DayData[]> {
    const table = await WidgetTableResolver.resolveTableForForm(context, formId);
    if (!table) { return []; }
    const db = SleepyDatabase.getInstance();
    if (!db) { return []; }
    const today = new Date();
    const todayFirst: boolean = isCompactTodayFirstFor(context, formId);
    // 锚点 — Android WidgetCompactWindow.build(displayDate): 最近有课日跳转时窗口锚 targetDate
    const anchor: Date = anchorDate !== null ? anchorDate : today;
    const dates: Date[] = todayFirst
      ? [anchor, plusDays(anchor, 1), plusDays(anchor, 2)]
      : [plusDays(anchor, -1), anchor, plusDays(anchor, 1)];
    const rows = await db.courseDao.getByTable(table.id);
    const transfers = getHolidayTransfers(context, table.id);
    const days: DayData[] = [];
    for (const d of dates) {
      const key: string = formatDate(d);
      let visible: CourseEntity[];
      // 预习口径 — Android WidgetCompactWindow: 该日与调休无涉且学期前 → 按星期几取第 1 周课
      const untouched: boolean = transfers.every((t: HolidayTransferEntry): boolean =>
        t.sourceDate !== key && t.targetDate !== key);
      if (untouched && semesterStatus(table.startDate, table.maxWeek, d) === SemesterStatus.BEFORE_START) {
        const dow: number = dayOfWeek(d);
        visible = rows.filter((c: CourseEntity): boolean => c.fixedDate === null && c.day === dow && c.inWeek(1))
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      } else {
        visible = HolidayTransferOps.coursesForDate(key, table.startDate, table.maxWeek, rows, transfers)
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      }
      days.push(new DayData(d, dayOfWeek(d), visible, table.timeJson));
    }
    return days;
  }

  /**
   * 列集收窄 — 对齐 Android WeekListWidget.kt:59-60 / WeekViewWidget.kt:65-66:
   *   val shownDays = if (visibleDays.isEmpty()) data.days
   *       else data.days.filter { it.dayOfWeek in visibleDays }.sortedBy { it.dayOfWeek }
   * 空集回退全量(Android D5-12 空集回退惯例)。
   */
  private shownWeekDays(days: DayData[], visibleDays: number[]): DayData[] {
    if (visibleDays.length === 0) return days;
    const kept: DayData[] = days.filter((d: DayData): boolean => visibleDays.indexOf(d.dayOfWeek) >= 0);
    if (kept.length === 0) return days;
    return kept.sort((a: DayData, b: DayData): number => a.dayOfWeek - b.dayOfWeek);
  }

  /**
   * compact 三天窗口列集 — 对齐 Android WidgetBitmapRenderers.compactShownDays (:970-980):
   * 窗口非空 → 先按 visibleDays 过滤, 过滤后为空则回退未过滤窗口, 再按真实日期升序
   * (跨周边界日窗口 [日/一/二] 必须按日期序而非星期序, 否则「今日居首」失灵)。
   */
  private shownCompactDays(days: DayData[], visibleDays: number[]): DayData[] {
    if (visibleDays.length === 0) return days;
    const kept: DayData[] = days.filter((d: DayData): boolean => visibleDays.indexOf(d.dayOfWeek) >= 0);
    if (kept.length === 0) return days;
    return kept.sort((a: DayData, b: DayData): number => {
      const ka: string = formatDate(a.date);
      const kb: string = formatDate(b.date);
      return ka < kb ? -1 : (ka > kb ? 1 : 0);
    });
  }

  /**
   * 列式卡(WeekList / WeekView)的列集序列化 — 单一口径, 供全量脸与 compact 脸复用。
   * 字段与 Android renderWeekListRegular / renderWeekViewRegular 的列数据同源:
   * 今天高亮按日期判 (isDateToday), 灰显按列日期判, 取色池按传入 pool 全周行。
   */
  private serialWeekColumns(
    days: DayData[], dayLabels: string[], todayStr: string,
    greyOf: (d: Date) => boolean, colorCtx: WidgetColorContext, pool: CourseEntity[],
    withColor: boolean
  ): FormDayData[] {
    const out: FormDayData[] = [];
    for (const d of days) {
      const item = new FormDayData();
      item.dayOfWeek = d.dayOfWeek;
      item.dayLabel = dayLabels[d.dayOfWeek];
      item.isToday = (formatDate(d.date) === todayStr) ? 1 : 0;
      item.courseCount = d.courses.length;
      item.grey = greyOf(d.date) ? 1 : 0;
      const items: FormCourseData[] = [];
      for (const c of d.courses) {
        const ci = new FormCourseData();
        ci.id = c.id; ci.courseName = c.courseName; ci.room = c.room || '';
        ci.startNode = c.startNode; ci.step = c.step; ci.day = c.day || d.dayOfWeek;
        ci.alias = c.alias; ci.grey = greyOf(d.date) ? 1 : 0;
        ci.timeStr = widgetCourseTimeText(c, d.timeJson);
        if (withColor) {
          ci.bgColor = widgetCourseColor(c, this.groupRowsOf(pool, c), colorCtx);
          ci.isDarkOn = isDarkOnColor(ci.bgColor) ? 1 : 0;
        }
        items.push(ci);
      }
      item.coursesJson = JSON.stringify(items);
      out.push(item);
    }
    return out;
  }

  /** 周域学期状态数值 (Android WeekList/WeekView loadDataSync): 仅学期后且有课归零, 学期前预览保留 BEFORE_START */
  private weekStatusNumOf(st: SemesterStatus, days: DayData[]): number {
    if (st === SemesterStatus.AFTER_END) {
      let any = false;
      for (const d of days) {
        if (d.courses.length > 0) { any = true; break; }
      }
      return any ? 0 : 2;
    }
    return st === SemesterStatus.BEFORE_START ? 1 : 0;
  }

  // ═══════════════════════════════════════════════════════════════
  // Generic fallback — sends data for all 4 card types at once
  // ═══════════════════════════════════════════════════════════════
  private async updateGeneric(formId: string): Promise<void> {
    const context = this.context;
    try {
      const table = await WidgetTableResolver.resolveTableForForm(context, formId);
      if (!table) {
        const emptyPayload = new GenericFallbackPayload();
        emptyPayload.loading=0; emptyPayload.hasTable=0; emptyPayload.title=context.resourceManager.getStringByNameSync('wc_generic_no_table'); emptyPayload.courses='[]'; emptyPayload.weekCourses='[]'; emptyPayload.day1Courses='[]'; emptyPayload.day2Courses='[]'; emptyPayload.daysJson='[]'; emptyPayload.schemeJson='{}'; emptyPayload.slotsJson='[]';
        const binding = formBindingData.createFormBindingData(emptyPayload);
        await formProvider.updateForm(formId, binding);
        return;
      }

      const today = todayDayOfWeek(new Date());
      const week = currentWeek(table.startDate, new Date());
      const db = SleepyDatabase.getInstance();
      if (!db) return;

      const allCourses = await db.courseDao.getByTable(table.id);

      // 「没课时显示最近有课的一天」— 同 Android WidgetWeekDataLoader 口径
      // (generic 兜底无 Android 对应物, 闸门与四卡同款: 总开关 && NEAREST_BUSY_DAY 才换内容日/周)。
      const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
      let contentWeek: number = week;
      let contentDow: number = today;
      let contentKey: string = '';
      if (enabled) {
        const ctx: WeekDisplayContext = this.busyDayContext(table, allCourses, true);
        if (this.isBusyDayJump(ctx)) {
          contentWeek = ctx.targetWeek;
          contentDow = dayOfWeek(ctx.targetDate);
          contentKey = formatDate(ctx.targetDate);
        }
      }
      const contentWeekCourses: CourseEntity[] = allCourses.filter((c: CourseEntity) => c.inWeek(contentWeek));

      const todayCourses = contentKey === ''
        ? contentWeekCourses.filter((c: CourseEntity) => c.day === contentDow)
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode)
        : contentWeekCourses.filter((c: CourseEntity) =>
          ((c.fixedDate === null && c.day === contentDow) || c.fixedDate === contentKey))
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      const tomorrow = contentDow === 7 ? 1 : contentDow + 1;
      const tomorrowCourses = contentWeekCourses.filter((c: CourseEntity) => c.day === tomorrow)
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);

      const scheme = resolveSchemePublic(AppPrefs.getThemeKey(context), AppPrefs.isDarkMode(context));
      const colorCtx = await this.buildColorContext(context, AppPrefs.isDarkMode(context), AppPrefs.getThemeKey(context));

      const cards: GenericCourseCard[] = [];
      for (const c of todayCourses) { const card = new GenericCourseCard(); card.id=c.id; card.name=c.courseName; card.room=c.room || ''; card.time=courseTimeString(c.startNode,c.step,table.timeJson,c.ownTime,c.startTime,c.endTime) || c.shortNodeString(); card.color=widgetCourseColor(c, this.groupRowsOf(contentWeekCourses, c), colorCtx); card.day=c.day; card.alias=c.alias; cards.push(card); }
      const weekCards: GenericCourseCard[] = [];
      for (const c of contentWeekCourses) { const card = new GenericCourseCard(); card.id=c.id; card.name=c.courseName; card.room=c.room || ''; card.time=courseTimeString(c.startNode,c.step,table.timeJson,c.ownTime,c.startTime,c.endTime) || c.shortNodeString(); card.color=widgetCourseColor(c, this.groupRowsOf(contentWeekCourses, c), colorCtx); card.day=c.day; card.alias=c.alias; weekCards.push(card); }
      const tomorrowCards: GenericCourseCard[] = [];
      for (const c of tomorrowCourses) { const card = new GenericCourseCard(); card.id=c.id; card.name=c.courseName; card.room=c.room || ''; card.time=courseTimeString(c.startNode,c.step,table.timeJson,c.ownTime,c.startTime,c.endTime) || c.shortNodeString(); card.color=widgetCourseColor(c, this.groupRowsOf(contentWeekCourses, c), colorCtx); card.day=c.day; card.alias=c.alias; tomorrowCards.push(card); }
      const fallback = new GenericFallbackPayload(); fallback.loading=0; fallback.hasTable=1; fallback.title=context.resourceManager.getStringByNameSync('wc_generic_week_title', contentWeek); fallback.courses=JSON.stringify(cards); fallback.weekCourses=JSON.stringify(weekCards); fallback.day1Courses=JSON.stringify(cards); fallback.day2Courses=JSON.stringify(tomorrowCards); fallback.day1Label=localizedDay(contentDow); fallback.day2Label=localizedDay(tomorrow); fallback.week=contentWeek; fallback.schemeJson=JSON.stringify(scheme); fallback.daysJson='[]'; fallback.slotsJson='[]';
      const binding = formBindingData.createFormBindingData(fallback);
      await formProvider.updateForm(formId, binding);
      // 边界刷新 — generic 兜底同样排 (今日行, 真源表 timeJson)
      await this.scheduleNextBoundary(formId, todayCourses, table.timeJson);
      hilog.info(DOMAIN, TAG, `generic fallback updated for ${formId}`);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `generic fallback failed: ${e}`);
    }
  }
}

// ═══════════════════════════════════════════════════════════════
// Helpers (shared with WeekGridFormAbility)
// ═══════════════════════════════════════════════════════════════

function parseTimeSlots(timeJson: string): TimeSlotEntry[] {
  try {
    const arr: TimeSlotEntry[] = JSON.parse(timeJson) as TimeSlotEntry[];
    return arr.sort((a, b) => a.node - b.node);
  } catch (e) {
    console.error('ScheduleWidget: parseTimeSlots failed', e);
    const result: TimeSlotEntry[] = [];
    for (let i = 1; i <= 12; i++) { const item = new TimeSlotEntry(); item.node=i; item.start=''; item.end=''; result.push(item); }
    return result;
  }
}

function isDarkOnColor(hexColor: string): boolean {
  const cleaned = hexColor.replace(/^#/, '');
  const offset = cleaned.length >= 8 ? 2 : 0;
  const r = parseInt(cleaned.slice(offset, offset + 2), 16);
  const g = parseInt(cleaned.slice(offset + 2, offset + 4), 16);
  const b = parseInt(cleaned.slice(offset + 4, offset + 6), 16);
  if (isNaN(r) || isNaN(g) || isNaN(b)) {
    console.warn(`ScheduleWidget: isDarkOnColor NaN parsing "${hexColor}"`);
    return false; // default to light background
  }
  return (0.299 * r + 0.587 * g + 0.114 * b) / 255 < 0.55;
}

/**
 * "HH:mm" → 当天分钟 (0..1439); 非法 → -1。
 * ArkTS 禁 regex 字面量, 用 split(':') 解析。
 */
function parseClockMinute(clock: string): number {
  const parts = clock.trim().split(':');
  if (parts.length !== 2) return -1;
  const h = parseInt(parts[0], 10);
  const m = parseInt(parts[1], 10);
  if (isNaN(h) || isNaN(m)) return -1;
  if (h < 0 || h > 23 || m < 0 || m > 59) return -1;
  return h * 60 + m;
}

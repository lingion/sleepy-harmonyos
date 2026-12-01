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
import abilityDelegatorRegistry from '@ohos.app.ability.abilityDelegatorRegistry';
import { CourseEntity, TimeTableEntity, DEFAULT_TIME_JSON, courseTimeString, parseNodes } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { GLOBAL_TABLE_KEY } from '../model/CourseColorData';
import {
  WidgetData, DayData, WeekData, TwoDayData, WidgetScheme, WidgetContext,
  AppPrefs, resolveSchemePublic, courseColor, WidgetColorContext, widgetCourseColor,
  todayDate, parseDate, dayOfWeek, todayDayOfWeek,
  currentWeek, dateOfWeekDay, plusDays, formatDate,
  localizedDay, shortDate, STR, initStr, widgetNodeText,
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';
import {
  WeekDisplayResolver, WeekDisplayContext, WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY
} from '../utils/WeekDisplayResolver';
import * as CourseColorUtil from '../utils/CourseColorUtil';
import {
  getCourseColorModeWithoutContext, getCourseColorSeedHueWithoutContext,
  isCourseColorlessWithoutContext, isWidgetColorlessWithoutContext,
  readPrefWithoutContext, KEY_NEAREST_BUSY_DAY, getHolidayTransfers
} from '../utils/AppPrefs';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import {
  CardLinkParams, parseCardEvent,
  CARD_TARGET_TODAY, CARD_TARGET_SCHEDULE, WIDE_MODE_VERTICAL, WIDE_MODE_HORIZONTAL,
  TODAY_NAV_PREV, TODAY_NAV_NEXT, TODAY_NAV_RESET,
  FORM_BUNDLE_NAME, FORM_MODULE_NAME, FORM_ABILITY_NAME
} from './WidgetCards';
import { todayNavTarget, hasTodayNavigation, shiftTodayNav, removeTodayNav } from '../utils/WidgetDateNavPrefs';
import { semesterStatus, SemesterStatus } from '../utils/DateUtils';
import { isWidgetScrollEnabled, isCompactTodayFirst, isWideGridLabelRight } from './WidgetBindingPrefs';
import { gridDayLanes, timeToFractionalRowsJson, parseClockMinutes } from '../components/ConflictLayout';
import { holidayGreyOptions, holidayOverrides, isStrikethroughStyle } from '../utils/HolidayGrey';
import { shouldGreyDate } from '../utils/HolidayRules';
import { isGridShowSeparators } from '../utils/ScheduleDisplayPrefs';
import { isVertPunctReplace } from '../utils/AppPrefs';

const TAG = 'ScheduleWidget';
const DOMAIN = 0x0001;

// Helper interface to access FormInfo fields not exposed in strict ArkTS type
interface FormInfoInternal extends formInfo.FormInfo {
  formId?: string;
  formName?: string;
  dimension?: number;
}

export class FormBindingPayload {
  loading: number = 0; date: string = ''; dayName: string = ''; dateLabel: string = '';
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
  /** 导航态标记 — 1 = 正在看今天, 0 = 看其他日期 (回今天钮显示) */
  isToday: number = 1;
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
  /** 列头日期显示 — 1 = 显示 (对齐 Android AppPrefs.isShowDate) */
  showDate: number = 1;
}
export class FormLoadingData { loading: number = 1; }
export class GenericCourseCard { id: number = 0; name: string = ''; room: string = ''; time: string = ''; color: string = ''; day: number = 0; alias: string = ''; }
export class GenericFallbackPayload {
  loading: number = 0; hasTable: number = 0; title: string = ''; courses: string = ''; weekCourses: string = ''; day1Courses: string = ''; day2Courses: string = ''; day1Label: string = ''; day2Label: string = ''; week: number = 0; schemeJson: string = ''; daysJson: string = ''; slotsJson: string = '';
}
export class FormCourseData {
  id: number = 0; courseName: string = ''; room: string = ''; startNode: number = 0; step: number = 0; timeStr: string = ''; bgColor: string = ''; isDarkOn: number = 0;
  day: number = 0;
  /** 课程别名(可选)— 展示名, 空 = 原名。对齐 Android widget_use_alias 语义 */
  alias: string = '';
}
export class TimeSlotEntry { node: number = 0; start: string = ''; end: string = ''; }
export class FormDayData {
  dow: number = 0; isToday: number = 0; dayName: string = ''; dateStr: string = ''; courseCount: number = 0; courses: FormCourseData[] = [];
  dayOfWeek: number = 0; dayLabel: string = ''; coursesJson: string = '';
}
export class FormSlotData { node: number = 0; start: string = ''; period: number = 0; }

// Two-day serialization format matching TwoDayWidgetCard TwoDayJson interface
class TwoDaySerialDay {
  title: string = ''; dayLabel: string = ''; isToday: number = 0; isTomorrow: number = 0;
  dayOfWeek: number = 0; courses: TwoDaySerialCourse[] = [];
}
class TwoDaySerialCourse {
  id: number = 0; courseName: string = ''; room: string = ''; timeStr: string = ''; bgColor: string = '';
  day: number = 0; startNode: number = 0;
  /** 课程别名(可选)— 展示名, 空 = 原名 */
  alias: string = '';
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
    return formBindingData.createFormBindingData(new FormLoadingData());
  }

  async onUpdateForm(formId: string): Promise<void> {
    hilog.info(DOMAIN, TAG, `onUpdateForm: ${formId}`);
    try {
      // 字符串资源按当前语言载入 (六语言支持: 卡片 payload 与星期名都从这里来)
      initStr(this.context);
      // ── Detect card type from formId ──
      let formName = '';
      let formDimension = '';
      try {
        const forms = await formProvider.getFormsInfo();
        const form = forms.find((f: formInfo.FormInfo) => {
          const fi = f as FormInfoInternal;
          return fi.formId === formId;
        });
        if (form) {
          const fi = form as FormInfoInternal;
          // formName from form_config.json ("TodayWidgetCard", "WeekGridWidgetCard", etc.)
          formName = fi.formName || '';
          formDimension = String(fi.dimension || '');
          hilog.info(DOMAIN, TAG, `formInfo found: formName=${formName}, bundleName=${form.bundleName}, dimension=${formDimension}`);
        } else {
          hilog.warn(DOMAIN, TAG, `form not found in getFormsInfo for formId=${formId}`);
        }
      } catch (err) {
        hilog.warn(DOMAIN, TAG, `getFormsInfo failed: ${err}, using generic fallback`);
      }

      hilog.info(DOMAIN, TAG, `dispatching: formName=${formName}, dimension=${formDimension}`);

      // ── Dispatch to per‑card loader ──
      switch (formName) {
        case 'TodayWidgetCard':
          await this.updateToday(formId);
          break;
        case 'WeekListWidgetCard':
          await this.updateWeekList(formId, formDimension);
          break;
        case 'WeekViewWidgetCard':
          await this.updateWeekView(formId, formDimension);
          break;
        case 'WeekGridWidgetCard':
          await this.updateWeekGrid(formId, formDimension);
          break;
        case 'WeekGridWideWidgetCard':
          await this.updateWeekGridWide(formId, WIDE_MODE_VERTICAL);
          break;
        case 'WeekGridWideHWidgetCard':
          await this.updateWeekGridWide(formId, WIDE_MODE_HORIZONTAL);
          break;
        case 'TwoDayWidgetCard':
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
    try {
      const parsed: CardLinkParams | null = parseCardEvent(message);
      if (parsed === null) return;
      // 今日卡日期导航 (Android handleNav): prev/next/reset 就地重推数据, 不拉起 App
      if (parsed.target === TODAY_NAV_PREV || parsed.target === TODAY_NAV_NEXT
        || parsed.target === TODAY_NAV_RESET) {
        this.handleTodayNav(formId, parsed.target);
        return;
      }
      const want: Want = {
        bundleName: FORM_BUNDLE_NAME,
        moduleName: FORM_MODULE_NAME,
        abilityName: FORM_ABILITY_NAME,
        parameters: {
          target: parsed.target,
          courseId: parsed.courseId,
          day: parsed.day,
          startNode: parsed.startNode
        }
      };
      abilityDelegatorRegistry.getAbilityDelegator().startAbility(want).then(() => {
        hilog.info(DOMAIN, TAG, `card routed: target=${parsed.target}, courseId=${parsed.courseId}`);
      }).catch((err: BusinessError) => {
        hilog.warn(DOMAIN, TAG, `startAbility failed: ${err.code} ${err.message}`);
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `onFormEvent handling failed: ${e}`);
    }
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, `onRemoveForm: ${formId}`);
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
   * 无未来边界 → 不排 (闹钟链自然终止, 周期兜底 updateDuration:1 继续生效)。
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
      if (nextMin < 0) {
        hilog.info(DOMAIN, TAG, `boundary: no future boundary today, skip arm (formId=${formId})`);
        return;
      }
      const durationMin = Math.max(5, Math.min(nextMin - nowMin, 24 * 60));
      await formProvider.setFormNextRefreshTime(formId, durationMin);
      hilog.info(DOMAIN, TAG, `boundary armed: +${durationMin}min (at minute ${nextMin}, formId=${formId})`);
    } catch (err) {
      const be = err as BusinessError;
      hilog.warn(DOMAIN, TAG, `boundary arm failed, degrade to 30-min fallback: ${be.code} ${be.message}`);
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
  private busyDayContext(table: TimeTableEntity, courses: CourseEntity[]): WeekDisplayContext {
    const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
    const transfers: HolidayTransferEntry[] = getHolidayTransfers(this.context, table.id);
    return WeekDisplayResolver.resolve(
      table.startDate, table.maxWeek, new Date(), courses, table.timeJson, enabled, transfers);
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
        removeTodayNav(this.context, formId);
        hilog.info(DOMAIN, TAG, `today nav reset (formId=${formId})`);
      } else {
        shiftTodayNav(this.context, formId, today, action === TODAY_NAV_PREV ? -1 : 1);
        hilog.info(DOMAIN, TAG, `today nav shift ${action} (formId=${formId})`);
      }
      await this.updateToday(formId);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `today nav failed: ${e}`);
    }
  }

  private async updateToday(formId: string, minMode: boolean = false): Promise<void> {
    const context = this.context;
    const today = new Date();
    // 日期导航读态 (Android loadDataSync: manualNavigation 抑制最近有课日自动跳转)
    const manualNav: boolean = minMode ? false : hasTodayNavigation(context, formId);
    const navTarget: Date | null = manualNav ? todayNavTarget(context, formId, today) : null;
    const data = await this.loadWidgetData(context, navTarget);
    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);

    const coursesJson: FormCourseData[] = [];
    const todayDow: number = todayDayOfWeek(new Date());
    for (const c of data.courses) {
      const item = new FormCourseData(); item.id=c.id; item.courseName=c.courseName; item.room=c.room || ''; item.startNode=c.startNode; item.step=c.step;
      item.timeStr=courseTimeString(c.startNode,c.step,data.timeJson,c.ownTime,c.startTime,c.endTime) || widgetNodeText(c.startNode);
      item.bgColor=widgetCourseColor(c, this.groupRowsOf(data.courses, c), colorCtx);
      item.day=c.day || todayDow; item.alias=c.alias; coursesJson.push(item);
    }
    const payload = new FormBindingPayload(); payload.loading=0; payload.date=data.date; payload.dayName=data.dayName; payload.dateLabel=data.dateLabel; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.coursesJson=JSON.stringify(coursesJson); payload.schemeJson=JSON.stringify(scheme);
    // 今日卡标题 — 对齐 Android TodayWidget.kt:495 statusForSelectedDate + WidgetBitmapRenderers.kt:268-274
    // (statusText 顶掉默认「今天 · 周X」); 日期行 dateLabel 已随内容日 (targetDate) 换。
    const todayStr: string = formatDate(new Date());
    // 导航态不套「最近有课的一天」标题 — Android 导航态走 statusForSelectedDate
    // 非 busy 分支: 默认标题 + 目标日期行。
    if (navTarget === null && data.hasTable && data.date !== todayStr) {
      payload.todayTitle = context.resourceManager.getStringByNameSync('wc_today_title_nearest_busy', data.dayName);
    }
    // 导航态标记 — 1 = 正在看今天, 0 = 看其他日期 (回今天钮显示; Android data.isToday 取反下发)
    payload.isToday = (data.date === todayStr) ? 1 : 0;
    // 别名开关 — 对齐 Android: 渲染时读全局 widget_use_alias (AppPrefs.isWidgetUseAlias)
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    // 滚动开关 — 死键起活: WidgetBindingPrefs 读 sleepy_prefs/widget_scroll_enabled
    // (对齐 Android AppPrefs.isWidgetScrollEnabled), 卡片侧订阅 payload.scrollEnabled
    payload.scrollEnabled = isWidgetScrollEnabled(context) ? 1 : 0;
    // WeekGrid 最小档标记 — WeekGridWidgetCard 2*2 档内嵌今日脸用 (Android 同构)
    payload.minMode = minMode ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    // Populate individual scheme fields for TodayWidgetCard @LocalStorageProp bindings
    payload.schemeBg = scheme.bg; payload.schemePrimary = scheme.primary; payload.schemeOnSurface = scheme.onSurface; payload.schemeOnSurfaceVariant = scheme.onSurfaceVariant;
    payload.schemePrimaryContainer = scheme.primaryContainer; payload.schemeOnPrimaryContainer = scheme.onPrimaryContainer; payload.schemeSurfaceContainer = scheme.surfaceContainer; payload.schemeSurfaceVariant = scheme.surfaceVariant;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 数据更新完成后排下一课程边界刷新 (Android WidgetBoundaryScheduler.armNext 链内自续)
    await this.scheduleNextBoundary(formId, data.courses, data.timeJson);
    hilog.info(DOMAIN, TAG, `TodayCard updated: hasTable=${data.hasTable}, courses=${data.courses.length}`);
  }

  /**
   * 复刻 Kotlin TodayWidget.loadWidgetData(), 最近有课日跳转对齐 Android
   * TodayWidget.loadDataForDate (TodayWidget.kt:478-497): enabled 闸
   * (WidgetWeekDataLoader.kt:86) 开且 resolve 落在 NEAREST_BUSY_DAY 时,
   * 内容日 = targetDate (最近有课的一天), 标题与日期行随之换;
   * 开关关 = 下方走现状今天口径, 行为与现状逐字节一致。
   */
  private async loadWidgetData(context: Context, navTarget: Date | null = null): Promise<WidgetData> {
    const today = new Date();
    const todayStr = formatDate(today);
    const dayOfWeekVal = todayDayOfWeek(today);
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);

    try {
      const table = await WidgetTableResolver.resolveCurrentTable();
      if (!table) {
        return new WidgetData(todayStr, [], DEFAULT_TIME_JSON, false, isDark, themeKey);
      }

      const week = currentWeek(table.startDate, today);
      const db = SleepyDatabase.getInstance();
      if (!db) {
        return new WidgetData(todayStr, [], DEFAULT_TIME_JSON, false, isDark, themeKey);
      }

      // 日期导航目标日 (Android loadDataForDate 口径): 学期外 → 无课;
      // 学期内 → 按目标日的有效星期 (调休映射后) + 目标日周次查询。
      // 本分支在最近有课日跳转判定之前 return — 导航态抑制自动跳转 (Android 同款)。
      if (navTarget !== null) {
        const st: SemesterStatus = semesterStatus(table.startDate, table.maxWeek, navTarget);
        if (st !== SemesterStatus.IN_RANGE) {
          return new WidgetData(formatDate(navTarget), [], table.timeJson, true, isDark, themeKey);
        }
        const dow: number = HolidayTransferOps.effectiveDayOfWeek(
          formatDate(navTarget), getHolidayTransfers(context, table.id));
        const navWeek: number = currentWeek(table.startDate, navTarget);
        const allNav = await db.courseDao.getByTableAndDayOnce(table.id, dow);
        const visibleNav = allNav.filter((c: CourseEntity) => c.inWeek(navWeek))
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
        return new WidgetData(formatDate(navTarget), visibleNav, table.timeJson, true, isDark, themeKey);
      }

      // 「没课时显示最近有课的一天」— 开关关: 原样现状查询; 开关开: 全表课程喂 resolve
      // (同 Android WidgetWeekDataLoader.kt:79 repo.getCourses(table.id))。
      const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
      if (enabled) {
        const all = await db.courseDao.getByTable(table.id);
        const ctx: WeekDisplayContext = this.busyDayContext(table, all);
        if (this.isBusyDayJump(ctx)) {
          // 内容日 = 最近有课日 — 对齐 Android TodayWidget.kt:484 coursesOn(effectiveTarget)
          // → WidgetWeekDataLoader.coursesOn (:33-42): ops.coursesForDate 按映射取课
          // (放假日 → 无课; 补班日 → 源日课), 按起始节次排序。
          const targetKey: string = formatDate(ctx.targetDate);
          const visible: CourseEntity[] = HolidayTransferOps.coursesForDate(
            targetKey, table.startDate, table.maxWeek, all,
            getHolidayTransfers(context, table.id))
            .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
          return new WidgetData(formatDate(ctx.targetDate), visible, table.timeJson, true, isDark, themeKey);
        }
      }

      // 今天口径 (现状不动) — 开关关 / 开关开但未跳转 (今天还有课 / 学期外 / 无未来课) 时走这里
      const allToday = await db.courseDao.getByTableAndDayOnce(table.id, dayOfWeekVal);
      const visibleToday = allToday.filter((c: CourseEntity) => c.inWeek(week))
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      return new WidgetData(todayStr, visibleToday, table.timeJson, true, isDark, themeKey);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWidgetData failed: ${e}`);
      return new WidgetData(todayStr, [], DEFAULT_TIME_JSON, false, isDark, themeKey);
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekListWidgetCard — 7列日列
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekList(formId: string, formDimension: string): Promise<void> {
    const context = this.context;
    const data = await this.loadWeekData(context, false);
    // compact 小档 (Android SMALL 变体 <150dp 紧凑脸): daysJson 只装三天真实日期窗口
    // (compactWindowDates 方向 pref), 卡片按 payload 顺序渲染 3 列 — 列选取在 provider 单一口径。
    let weekDays: DayData[] = data.days;
    if (parseInt(formDimension) === 2) {
      const cdays = await this.loadCompactDays(context);
      if (cdays.length > 0) { weekDays = cdays; }
    }

    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
    // 课程颜色上下文 — 对齐 Android renderWeekListRegular: 胶囊底色走统一取色入口
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);
    const todayDow = todayDayOfWeek(new Date());
    const dayLabels = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
      STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];

    // 全周课程 — AUTO 模式按行号散色需要同组全部行 (对齐 Android pickCourseColorIntWithGroupRows)
    const allWeekCourses: CourseEntity[] = [];
    for (const d of weekDays) {
      for (const c of d.courses) allWeekCourses.push(c);
    }
    const daysJson: FormDayData[] = [];
    // 今天高亮按日期判 — 对齐 Android WeekGridWidgetProvider.kt:363 isDateToday(dayData.date):
    // 未跳转时与按星期几判逐字节一致; 跳转到其他周时今天不在内容周, 无列高亮。
    const todayStr: string = formatDate(new Date());
    for (const d of data.days) {
      const item = new FormDayData(); item.dayOfWeek=d.dayOfWeek; item.dayLabel=dayLabels[d.dayOfWeek]; item.isToday=(formatDate(d.date) === todayStr) ? 1 : 0; item.courseCount=d.courses.length;
      const items: FormCourseData[] = [];
      for (const c of d.courses) { const ci=new FormCourseData(); ci.id=c.id; ci.courseName=c.courseName; ci.room=c.room || ''; ci.startNode=c.startNode; ci.step=c.step; ci.day=c.day || d.dayOfWeek; ci.alias=c.alias; ci.bgColor=widgetCourseColor(c, this.groupRowsOf(allWeekCourses, c), colorCtx); ci.isDarkOn=isDarkOnColor(ci.bgColor) ? 1 : 0; items.push(ci); }
      item.coursesJson=JSON.stringify(items); daysJson.push(item);
    }
    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJson); payload.schemeJson=JSON.stringify(scheme);
    // 别名开关 + 课程间分隔线 — 对齐 Android: 渲染时读全局 widget_use_alias / widget_separator
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    payload.showSeparator = AppPrefs.isWidgetSeparator(context) ? 1 : 0;
    // 滚动开关 — 对齐 Android AppPrefs.isWidgetScrollEnabled, 卡片侧订阅 payload.scrollEnabled
    payload.scrollEnabled = isWidgetScrollEnabled(context) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    // semester status for the card status row
    payload.semesterStatus = data.semesterStatus;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 边界刷新 — 本卡今日列的行 end (WeekList 虽是 HEAD 列式, 任务指定四卡全排;
    // Android WidgetBoundaryScheduler 的 BOUNDARY_FAMILIES 不含 WeekList, 刷新多余但无害)
    const todayRow = data.days.find((d: DayData): boolean => d.dayOfWeek === todayDow);
    if (todayRow) {
      await this.scheduleNextBoundary(formId, todayRow.courses, todayRow.timeJson);
    }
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
    const data = await this.loadWeekData(context, false);
    // compact 小档 (Android SMALL 变体 <150dp 紧凑脸): daysJson 只装三天真实日期窗口
    // (compactWindowDates 方向 pref), 卡片按 payload 顺序渲染 3 列 — 列选取在 provider 单一口径。
    let weekDays: DayData[] = data.days;
    if (parseInt(formDimension) === 2) {
      const cdays = await this.loadCompactDays(context);
      if (cdays.length > 0) { weekDays = cdays; }
    }

    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
    const todayDow = todayDayOfWeek(new Date());
    const dayLabels = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
      STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];

    const daysJson: FormDayData[] = [];
    // 今天高亮按日期判 — 对齐 Android WeekGridWidgetProvider.kt:363 isDateToday(dayData.date):
    // 未跳转时与按星期几判逐字节一致; 跳转到其他周时今天不在内容周, 无列高亮。
    const todayStr: string = formatDate(new Date());
    for (const d of weekDays) {
      const item = new FormDayData(); item.dayOfWeek=d.dayOfWeek; item.dayLabel=dayLabels[d.dayOfWeek]; item.isToday=(formatDate(d.date) === todayStr) ? 1 : 0; item.courseCount=d.courses.length;
      const items: FormCourseData[] = [];
      for (const c of d.courses) { const ci=new FormCourseData(); ci.id=c.id; ci.courseName=c.courseName; ci.room=c.room || ''; ci.startNode=c.startNode; ci.step=c.step; ci.day=c.day || d.dayOfWeek; ci.alias=c.alias; items.push(ci); }
      item.coursesJson=JSON.stringify(items); daysJson.push(item);
    }
    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJson); payload.schemeJson=JSON.stringify(scheme);
    // 别名开关 + 课程间分隔线 — 对齐 Android: 渲染时读全局 widget_use_alias / widget_separator
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    payload.showSeparator = AppPrefs.isWidgetSeparator(context) ? 1 : 0;
    // 滚动开关 — 对齐 Android AppPrefs.isWidgetScrollEnabled, 卡片侧订阅 payload.scrollEnabled
    payload.scrollEnabled = isWidgetScrollEnabled(context) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    // semester status for the card status row
    payload.semesterStatus = data.semesterStatus;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 边界刷新 — 本卡今日列的行 end (WeekList 虽是 HEAD 列式, 任务指定四卡全排;
    // Android WidgetBoundaryScheduler 的 BOUNDARY_FAMILIES 不含 WeekList, 刷新多余但无害)
    const todayRow = data.days.find((d: DayData): boolean => d.dayOfWeek === todayDow);
    if (todayRow) {
      await this.scheduleNextBoundary(formId, todayRow.courses, todayRow.timeJson);
    }
    const total = weekDays.reduce((s, d) => s + d.courses.length, 0);
    hilog.info(DOMAIN, TAG, `WeekView updated: hasTable=${data.hasTable}, days=${data.days.length}, courses=${total}`);
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekGridWidgetCard — 7列网格
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekGrid(formId: string, formDimension: string): Promise<void> {
    const context = this.context;
    // WeekGrid 最小档 (Android week_grid_small 2x2): 数据 = 最近有课日/今天,
    // 卡面 = 今日课程脸 (无导航钮, 底部条只亮「+N」胶囊) — 复用 updateToday 全管线。
    if (parseInt(formDimension) === 2) {
      await this.updateToday(formId, true);
      return;
    }

    const data = await this.loadWeekData(context, true);

    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);
    const todayDow = todayDayOfWeek(new Date());

    // Determine widget size from dimension
    // FormDimension enum: 2=2*2, 3=2*4, 4=4*4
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

    // Layout
    const outerPad = 6;
    const headerH = 56;
    const timeW = 40;
    const gapH = 1.5;
    const gapW = 2.5;
    const sortedDays = [...data.visibleDays].sort((a, b) => a - b);
    const dayCount = Math.min(Math.max(sortedDays.length, 1), 7);

    const bodyW = wDp - outerPad * 2;
    const bodyH = hDp - outerPad * 2 - headerH;
    const totalGapW = gapW * (dayCount + 1);
    const dayW = Math.max((bodyW - timeW - totalGapW) / dayCount, 10);
    const totalGapH = gapH * (maxNode + 1);
    const slotH = Math.max((bodyH - totalGapH) / maxNode, 3);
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
      if (dayData) { for (const c of dayData.courses) { const fc = new FormCourseData(); fc.id=c.id; fc.courseName=c.courseName; fc.room=c.room || ''; fc.startNode=c.startNode; fc.step=c.step; fc.bgColor=widgetCourseColor(c, this.groupRowsOf(allWeekCourses, c), colorCtx); fc.isDarkOn=isDarkOnColor(fc.bgColor) ? 1 : 0; fc.timeStr=''; fc.day=c.day || dow; fc.alias=c.alias; item.courses.push(fc); } }
      item.dayOfWeek=dow; item.dayLabel=item.dayName; item.coursesJson=JSON.stringify(item.courses); sortedDayData.push(item);
    }

    // Slot data
    const slotsJson: FormSlotData[] = [];
    for (let i = 0; i < slots.length; i++) { const item = new FormSlotData(); item.node=slots[i].node; item.start=slots[i].start; item.period=i+1; slotsJson.push(item); }

    const bindingPayload = new FormBindingPayload();
    bindingPayload.loading=0; bindingPayload.hasTable=data.hasTable ? 1 : 0; bindingPayload.isDark=data.isDark ? 1 : 0; bindingPayload.schemeJson=JSON.stringify(scheme); bindingPayload.daysJson=JSON.stringify(sortedDayData);
    bindingPayload.maxNode=maxNode; bindingPayload.dayCount=dayCount; bindingPayload.wDp=wDp; bindingPayload.hDp=hDp; bindingPayload.dayW=dayW; bindingPayload.slotH=slotH; bindingPayload.perNodeHeight=perNodeHeight; bindingPayload.headerH=headerH; bindingPayload.timeW=timeW; bindingPayload.outerPad=outerPad; bindingPayload.slotsJson=JSON.stringify(slotsJson);
    // 别名开关 — 对齐 Android: 渲染时读全局 widget_use_alias (AppPrefs.isWidgetUseAlias)
    bindingPayload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    // 滚动开关 — 对齐 Android AppPrefs.isWidgetScrollEnabled, 卡片侧订阅 payload.scrollEnabled
    bindingPayload.scrollEnabled = isWidgetScrollEnabled(context) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    bindingPayload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    const binding = formBindingData.createFormBindingData(bindingPayload);


    await formProvider.updateForm(formId, binding);
    // 边界刷新 — 本卡今日列的行 end (同 WeekList: Android 族表不含网格, 任务指定全排)
    const gridTodayRow = data.days.find((d: DayData): boolean => d.dayOfWeek === todayDow);
    if (gridTodayRow) {
      await this.scheduleNextBoundary(formId, gridTodayRow.courses, gridTodayRow.timeJson);
    }
    const total = data.days.reduce((s, d) => s + d.courses.length, 0);
    hilog.info(DOMAIN, TAG, `WeekGrid updated: hasTable=${data.hasTable}, courses=${total}, maxNode=${maxNode}`);
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekGridWideWidgetCard — 4x2 宽档双脸 (Android WeekGridWideRenderer 移植)
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekGridWide(formId: string, wideMode: number): Promise<void> {
    const context = this.context;
    const wd: WideDataBuild = await this.loadWideData(context, wideMode);
    const scheme = resolveSchemePublic(wd.themeKey, wd.isDark);
    const colorCtx = await this.buildColorContext(context, wd.isDark, wd.themeKey);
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
    const payload = new FormBindingPayload();
    payload.loading = 0;
    payload.hasTable = wd.hasTable ? 1 : 0;
    payload.isDark = wd.isDark ? 1 : 0;
    payload.schemeJson = JSON.stringify(scheme);
    payload.wDp = 640;
    payload.hDp = 140;
    payload.daysJson = JSON.stringify(daysJsonArr);
    payload.periodsJson = JSON.stringify(periodsArr);
    payload.wideMode = wideMode;
    payload.labelSide = isWideGridLabelRight(context) ? 2 : 1;
    payload.showSeparators = isGridShowSeparators(context) ? 1 : 0;
    payload.colorless = isWidgetColorlessWithoutContext() ? 1 : 0;
    payload.strike = isStrikethroughStyle(context) ? 1 : 0;
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    // 边界刷新 — 今日课程行末 (宽档时间窗随节次推进, 对齐 Android WidgetBoundaryScheduler)
    const todayWide = wd.days.find((d: WideDayBuild): boolean => formatDate(d.date) === todayStr);
    if (todayWide && todayWide.courses.length > 0) {
      await this.scheduleNextBoundary(formId, todayWide.courses, todayWide.timeJson);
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
  private async loadWideData(context: Context, wideMode: number): Promise<WideDataBuild> {
    const isDark: boolean = AppPrefs.isDarkMode(context);
    const themeKey: string = AppPrefs.getThemeKey(context);
    const table = await WidgetTableResolver.resolveCurrentTable();
    if (!table) { return new WideDataBuild([], [], false, isDark, themeKey); }
    const db = SleepyDatabase.getInstance();
    if (!db) { return new WideDataBuild([], [], false, isDark, themeKey); }
    const rows: CourseEntity[] = await db.courseDao.getByTable(table.id);
    const transfers = getHolidayTransfers(context, table.id);
    const gOpts = holidayGreyOptions(context);
    const gOver = holidayOverrides(context);
    const today: Date = new Date();
    const dates: Date[] = this.wideVisibleDates(today, wideMode);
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
    const todayFirst = isCompactTodayFirst(context);
    const data = await this.loadTwoDayData(context, todayFirst);
    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
    const colorCtx = await this.buildColorContext(context, data.isDark, data.themeKey);

    // groupRows 取今明两天全部同 groupId 行 (对齐 Android 两日小组件口径)
    const allTwoDayCourses: CourseEntity[] = [];
    for (const d of data.days) {
      for (const c of d.courses) allTwoDayCourses.push(c);
    }

    // Build TwoDayJson format that TwoDayWidgetCard.parseDays() expects
    const daysJsonArr: TwoDaySerialDay[] = [];
    for (const d of data.days) {
      const courseItems: TwoDaySerialCourse[] = [];
      for (const c of d.courses) {
        const ci = new TwoDaySerialCourse();
        ci.id = c.id;
        ci.courseName = c.courseName;
        ci.alias = c.alias;
        ci.room = c.room || '';
        ci.timeStr = courseTimeString(c.startNode, c.step, d.timeJson, c.ownTime, c.startTime, c.endTime) || widgetNodeText(c.startNode);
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
      daysJsonArr.push(day);
    }

    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJsonArr); payload.schemeJson=JSON.stringify(scheme);
    // 别名开关 — 对齐 Android: 渲染时读全局 widget_use_alias (AppPrefs.isWidgetUseAlias)
    payload.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
    // 滚动开关 + 紧凑窗口方向 — 卡片侧订阅 payload.scrollEnabled / payload.compactTodayFirst
    payload.scrollEnabled = isWidgetScrollEnabled(context) ? 1 : 0;
    // 竖排标点形态 — 卡片侧订阅 payload.vertPunct (让 KEY_VERT_PUNCT 开关在真机生效)
    payload.vertPunct = isVertPunctReplace(context) ? 1 : 0;
    payload.compactTodayFirst = todayFirst ? 1 : 0;
    // 学期外屏幕 + 列头日期闸 — 对齐 Android renderTwoDay 学期外分支 / showDate 门
    payload.semesterStatus = data.semesterStatus;
    payload.showDate = AppPrefs.isShowDate(context) ? 1 : 0;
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
   * 复刻 Kotlin TwoDayWidget.loadTwoDayData(), 扩展紧凑窗口方向
   * (对齐 Android WidgetCompactWindowStore: true = 今天/明天, false = 昨天/今天;
   * Android 的 compact 脸是三天窗口 今天/明天/后天 vs 昨天/今天/明天,
   * 鸿蒙两日卡固定两栏, 窗口随之平移为两日版)。
   *
   * 最近有课日跳转对齐 Android TwoDayWidget.loadDataSync (TwoDayWidget.kt:194-209):
   * NEAREST_BUSY_DAY 档两列 = 最近两个未来有课日 (从今天次日起按日历顺序);
   * 不足两个有课日 → [targetDate, targetDate+1] 保持日历相邻;
   * 开关关 / 未跳转 = 现状窗口 (今天/明天 或 昨天/今天), 行为逐字节一致。
   */
  private async loadTwoDayData(context: Context, todayFirst: boolean): Promise<TwoDayData> {
    const today = new Date();
    const windowStart = todayFirst ? today : plusDays(today, -1);
    const windowSecond = todayFirst ? plusDays(today, 1) : today;
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);

    try {
      const table = await WidgetTableResolver.resolveCurrentTable();
      if (!table) {
        return new TwoDayData([], false, isDark, themeKey);
      }

      const week = currentWeek(table.startDate, today);
      const db = SleepyDatabase.getInstance();
      if (!db) return new TwoDayData([], false, isDark, themeKey);

      // 「没课时显示最近有课的一天」— 开关关: 原样现状窗口; 开关开: 全表课程喂 resolve
      const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
      if (enabled) {
        const all = await db.courseDao.getByTable(table.id);
        const ctx: WeekDisplayContext = this.busyDayContext(table, all);
        if (this.isBusyDayJump(ctx)) {
          // 对齐 Android TwoDayWidget.kt:198 findNearestBusyDays(count=2):
          // 两列 = 最近两个未来有课日; 不足两个 → targetDate+1 日历相邻 (:207)
          const nearest: Date[] = WeekDisplayResolver.findNearestBusyDays(
            table.startDate, ctx.actualWeek, table.maxWeek, today, all, 2);
          if (nearest.length >= 2) {
            return await this.twoDayWindowData([nearest[0], nearest[1]], all, table, isDark, themeKey);
          }
          return await this.twoDayWindowData([ctx.targetDate, plusDays(ctx.targetDate, 1)], all, table, isDark, themeKey);
        }
      }

      // 现状窗口口径 (开关关 / 未跳转): 窗口两天各自按星期几 + 当前周次查询
      const startDow = dayOfWeek(windowStart);
      const secondDow = dayOfWeek(windowSecond);
      const startAll = await db.courseDao.getByTableAndDayOnce(table.id, startDow);
      const startCourses = startAll.filter((c: CourseEntity) => c.inWeek(week))
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      const secondAll = await db.courseDao.getByTableAndDayOnce(table.id, secondDow);
      const secondCourses = secondAll.filter((c: CourseEntity) => c.inWeek(week))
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
  private async loadWeekData(context: Context, useVisibleDays: boolean): Promise<WeekData> {
    const today = new Date();
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);
    const displayMode = AppPrefs.getDisplayMode(context);
    const showDate = AppPrefs.isShowDate(context);
    const visibleDays = AppPrefs.getVisibleDays(context);

    try {
      const table = await WidgetTableResolver.resolveCurrentTable();
      if (!table) {
        return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
      }

      const week = currentWeek(table.startDate, today);
      const db = SleepyDatabase.getInstance();
      if (!db) return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);

      // 「没课时显示最近有课的一天」— 开关关: 原样现状周; 开关开: 全表课程喂 resolve
      const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
      let contentWeek: number = week;
      let anchorDate: Date = today;
      let jumpCourses: CourseEntity[] | null = null;
      if (enabled) {
        const all = await db.courseDao.getByTable(table.id);
        const ctx: WeekDisplayContext = this.busyDayContext(table, all);
        if (this.isBusyDayJump(ctx)) {
          contentWeek = ctx.targetWeek;
          anchorDate = ctx.targetDate;
          jumpCourses = all;
        }
      }

      const daysToLoad = useVisibleDays ? visibleDays : [1, 2, 3, 4, 5, 6, 7];
      const days: DayData[] = [];
      for (const dow of daysToLoad) {
        const date = dateOfWeekDay(anchorDate, dow);
        let visible: CourseEntity[];
        if (jumpCourses !== null) {
          // 跳转列 — 对齐 Android WeekListWidget.kt:189 / WeekGridWidgetProvider.kt:1052
          // source.coursesOn(date) → ops.coursesForDate 按映射取课 (放假日无课, 补班日上源日课)。
          const dateKey: string = formatDate(date);
          visible = HolidayTransferOps.coursesForDate(
            dateKey, table.startDate, table.maxWeek, jumpCourses,
            getHolidayTransfers(this.context, table.id))
            .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
        } else {
          const all = await db.courseDao.getByTableAndDayOnce(table.id, dow);
          visible = all.filter((c: CourseEntity) => c.inWeek(contentWeek))
            .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
        }
        days.push(new DayData(date, dow, visible, table.timeJson));
      }

      hilog.info(DOMAIN, TAG, `loadWeekData: table=${table.id}, week=${contentWeek}, totalCourses=${days.reduce((s, d) => s + d.courses.length, 0)}`);
      // 学期状态 — 对齐 Android WeekList/WeekView loadDataSync: 仅学期后且有课 → 回 IN_RANGE
      // (学期前预览课保留 BEFORE_START, 状态行照画 — Android renderWeekList 学期外状态行同源)
      const st: SemesterStatus = semesterStatus(table.startDate, table.maxWeek, anchorDate);
      return new WeekData(days, true, isDark, themeKey, displayMode, showDate, visibleDays,
        this.weekStatusNumOf(st, days));
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWeekData failed: ${e}`);
      return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
    }
  }

  /**
   * compact 小档三天窗口 — 对齐 Android WidgetCompactWindow.build (「本周课表 · 小」专用):
   * 窗口 = compactWindowDates 三天真实日期 (compact_window_today_first 默认今日居第一位
   * → [t,+1,+2] / 否则 [t-1,t,+1]); 每列按该日期所在周周次过滤课程, 可越出本周;
   * 学期后日期课程清空 (coursesForDate 周次过滤自带), 学期前钳制第 1 周预习口径。
   */
  private async loadCompactDays(context: Context): Promise<DayData[]> {
    const table = await WidgetTableResolver.resolveCurrentTable();
    if (!table) { return []; }
    const db = SleepyDatabase.getInstance();
    if (!db) { return []; }
    const today = new Date();
    const todayFirst: boolean = isCompactTodayFirst(context);
    const dates: Date[] = todayFirst
      ? [today, plusDays(today, 1), plusDays(today, 2)]
      : [plusDays(today, -1), today, plusDays(today, 1)];
    const rows = await db.courseDao.getByTable(table.id);
    const transfers = getHolidayTransfers(context, table.id);
    const days: DayData[] = [];
    for (const d of dates) {
      const key: string = formatDate(d);
      const src: string | null = HolidayTransferOps.courseDateForDate(key, transfers);
      const anchor: string = src ?? key;
      const week: number = currentWeek(table.startDate, parseDate(anchor));
      let visible: CourseEntity[];
      if (src === null && semesterStatus(table.startDate, table.maxWeek, d) === SemesterStatus.BEFORE_START) {
        // 预习口径 — 学期前该日无调休映射: 按星期几取第 1 周课 (Android fixedDate==null 同构)
        const dow: number = dayOfWeek(d);
        visible = rows.filter((c: CourseEntity) => c.day === dow && c.inWeek(week))
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      } else {
        visible = HolidayTransferOps.coursesForDate(key, table.startDate, table.maxWeek, rows, transfers)
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      }
      days.push(new DayData(d, dayOfWeek(d), visible, table.timeJson));
    }
    return days;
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
      const table = await WidgetTableResolver.resolveCurrentTable();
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
      // (generic 兜底无 Android 对应物, 闸门与四卡同款: 开且 NEAREST_BUSY_DAY 才换内容日/周)。
      const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
      let contentWeek: number = week;
      let contentDow: number = today;
      let contentKey: string = '';
      if (enabled) {
        const ctx: WeekDisplayContext = this.busyDayContext(table, allCourses);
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

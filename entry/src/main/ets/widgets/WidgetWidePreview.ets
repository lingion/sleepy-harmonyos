/**
 * WidgetWidePreview — 编辑页宽档实时预览的数据装载 (纯逻辑, 无 UI)。
 *
 * Android 对应物: widget/WeekGridWidePreviewLoader.load 的数据侧 +
 * WeekGridWideWidgetProvider.dataForSource 的序列化; 渲染由 pages/WidgetEditPage
 * 内嵌 WeekGridWideWidgetCard (LocalStorage 注入) 完成 — ArkUI 卡片组件无法在
 * 页内直接出位图, 用同一渲染组件保证预览与真卡像素同源。
 *
 * 与 widgets/ScheduleWidget.loadWideData + updateWeekGridWide 同一装载口径:
 * resolveTableForForm → 全表课程 → busy-day 锚点 → wideVisibleDates →
 * coursesForDate(调休 + 学期前预习行) → gridDayLanes → 节次区间/小数行 → 取色。
 */

import { Context } from '@kit.AbilityKit';
import { CourseEntity, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { GLOBAL_TABLE_KEY } from '../model/CourseColorData';
import {
  AppPrefs, WidgetColorContext, widgetCourseColor, resolveSchemePublic,
  dayOfWeek, formatDate, shortDate, localizedDay, parseTimeSlots, TimeSlotData
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';
import {
  WeekDisplayResolver, WeekDisplayContext, HolidayTransferEntry,
  WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY
} from '../utils/WeekDisplayResolver';
import * as CourseColorUtil from '../utils/CourseColorUtil';
import {
  getCourseColorModeWithoutContext, isWidgetColorlessWithoutContext,
  readPrefWithoutContext, KEY_NEAREST_BUSY_DAY, getHolidayTransfers,
  isNearestBusyDayWidgetWeekGrid, getNearestBusyDayTrigger
} from '../utils/AppPrefs';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { gridDayLanes, timeToFractionalRowsJson, parseClockMinutes } from '../components/ConflictLayout';
import { holidayGreyOptions, holidayOverrides, isStrikethroughStyle } from '../utils/HolidayGrey';
import { shouldGreyDate } from '../utils/HolidayRules';
import { isGridShowSeparators } from '../utils/ScheduleDisplayPrefs';
import { semesterStatus, SemesterStatus } from '../utils/DateUtils';
import { WIDE_MODE_VERTICAL } from './WidgetCards';
import { formProvider, formInfo } from '@kit.FormKit';
import { getWidgetTableBinding, isWideGridLabelRightFor } from './WidgetBindingPrefs';
import {
  TodayWidgetAppearance, TodayWidgetAppearanceStore, resolveTodayScheme, AppearanceSchemeResult
} from './TodayWidgetAppearance';

/** Android WideGridPreviewStatus (loader 语义: 无表/空窗/就绪/失败; 装载中由页面态表达) */
export const WIDE_PREVIEW_NO_TABLE: number = 1;
export const WIDE_PREVIEW_EMPTY: number = 2;
export const WIDE_PREVIEW_READY: number = 3;
export const WIDE_PREVIEW_ERROR: number = 4;
export const WIDE_PREVIEW_UNAVAILABLE: number = 5;

/** 预览几何 — Android WeekGridWidePreviewLoader.load: 300×160dp 位图 */
export const WIDE_PREVIEW_W_DP: number = 300;
export const WIDE_PREVIEW_H_DP: number = 160;

class WidePreviewPeriod {
  node: number = 0; startMinute: number = 0; endMinute: number = 0; hasTime: number = 0;
}

class WidePreviewCourse {
  id: number = 0; courseName: string = ''; alias: string = ''; room: string = ''; bgColor: string = '';
  startSpan: number = 0; spanLen: number = 0; laneStart: number = 0; laneW: number = 1; grey: number = 0;
}

class WidePreviewDay {
  dow: number = 0; dayName: string = ''; dateStr: string = ''; isToday: number = 0; isGrey: number = 0;
  courses: WidePreviewCourse[] = [];
}

/** 预览快照 — JSON 字段名与 WeekGridWideWidgetCard @LocalStorageProp 解析格式一致 */
export class WidePreviewSnapshot {
  status: number = WIDE_PREVIEW_ERROR;
  hasTable: number = 0;
  isDark: number = 0;
  schemeJson: string = '{}';
  daysJson: string = '[]';
  periodsJson: string = '[]';
  wideMode: number = WIDE_MODE_VERTICAL;
  labelSide: number = 1;
  showSeparators: number = 0;
  useAlias: number = 0;
  colorless: number = 0;
  strike: number = 0;
  showDate: number = 1;
}

export class WidgetWidePreview {
  private static isPlacedWideForm(forms: formInfo.RunningFormInfo[], formId: string, wideMode: number): boolean {
    const expectedName: string = wideMode === WIDE_MODE_VERTICAL ? 'WeekGridWideWidgetCard' : 'WeekGridWideHWidgetCard';
    return forms.some((form: formInfo.RunningFormInfo): boolean => form.formId === formId && form.formName === expectedName);
  }

  /** 节次表 — Android WeekGridWideRenderer.periods (start/end 解析失败保留节次, hasTime=0) */
  private static periodsOf(timeJson: string): WidePreviewPeriod[] {
    const out: WidePreviewPeriod[] = [];
    const slots: TimeSlotData[] = parseTimeSlots(timeJson);
    for (const slot of slots) {
      const item: WidePreviewPeriod = new WidePreviewPeriod();
      item.node = slot.node;
      item.startMinute = parseClockMinutes(slot.start);
      item.endMinute = parseClockMinutes(slot.end);
      item.hasTime = (item.startMinute >= 0 && item.endMinute > item.startMinute) ? 1 : 0;
      out.push(item);
    }
    out.sort((a: WidePreviewPeriod, b: WidePreviewPeriod): number => a.node - b.node);
    return out;
  }

  /** 日期窗 — Android WeekGridWideWindowCore.visibleDates: 横排=锚日起3天, 竖排=周一整周 */
  private static visibleDates(anchor: Date, wideMode: number): Date[] {
    const start: Date = wideMode === WIDE_MODE_VERTICAL
      ? new Date(anchor.getFullYear(), anchor.getMonth(), anchor.getDate() - (dayOfWeek(anchor) - 1))
      : anchor;
    const count: number = wideMode === WIDE_MODE_VERTICAL ? 7 : 3;
    const dates: Date[] = [];
    for (let index: number = 0; index < count; index++) {
      dates.push(new Date(start.getFullYear(), start.getMonth(), start.getDate() + index));
    }
    return dates;
  }

  /**
   * 装载一帧预览。失败不抛出 (Android loader ERROR 态), 由 status 表达。
   * labelSideRight 仅横排消费 (Android WideGridPreviewContent 仅 HORIZONTAL 显示左右选项)。
   * liveAppearance — Android WeekGridWidePreviewLoader.load(liveAppearance) v110 增量:
   * 编辑页拖动中的外观直接进帧; null 时回落 Store.read (Android liveAppearance ?: Store.read)。
   */
  static async load(context: Context, formId: string, wideMode: number, labelSideRight: boolean,
    liveAppearance: TodayWidgetAppearance | null = null): Promise<WidePreviewSnapshot> {
    const snapshot: WidePreviewSnapshot = new WidePreviewSnapshot();
    try {
      const initialFormsRaw = await formProvider.getPublishedRunningFormInfos();
      const initialForms: formInfo.RunningFormInfo[] = Array.isArray(initialFormsRaw) ? initialFormsRaw : [];
      if (!WidgetWidePreview.isPlacedWideForm(initialForms, formId, wideMode)) {
        snapshot.status = WIDE_PREVIEW_UNAVAILABLE;
        return snapshot;
      }
      const isDark: boolean = AppPrefs.isDarkMode(context);
      const themeKey: string = AppPrefs.getThemeKey(context);
      const binding: number | null = getWidgetTableBinding(context, formId);
      const storedLabelRight: boolean = isWideGridLabelRightFor(context, formId);
      const alias: boolean = AppPrefs.isWidgetUseAlias(context);
      snapshot.isDark = isDark ? 1 : 0;
      // 外观 v110 — Android WeekGridWideRenderer: appearanceScheme.bg / onSurfaceVariant
      const appearance: TodayWidgetAppearance = liveAppearance !== null
        ? liveAppearance : TodayWidgetAppearanceStore.read(context, formId);
      const appearanceResolved: AppearanceSchemeResult = resolveTodayScheme(
        resolveSchemePublic(themeKey, isDark), appearance);
      snapshot.schemeJson = JSON.stringify(appearanceResolved.scheme);
      // Android WeekGridWideRenderer:197 取色用 data.isDark (原始主题深浅), 不随自定义底色翻转
      snapshot.isDark = isDark ? 1 : 0;
      snapshot.wideMode = wideMode;
      snapshot.labelSide = (wideMode !== WIDE_MODE_VERTICAL && labelSideRight) ? 2 : 1;
      snapshot.showSeparators = isGridShowSeparators(context) ? 1 : 0;
      snapshot.useAlias = AppPrefs.isWidgetUseAlias(context) ? 1 : 0;
      snapshot.colorless = isWidgetColorlessWithoutContext() ? 1 : 0;
      snapshot.strike = isStrikethroughStyle(context) ? 1 : 0;
      snapshot.showDate = AppPrefs.isShowDate(context) ? 1 : 0;

      const table = await WidgetTableResolver.resolveTableForForm(context, formId);
      if (!table) { snapshot.status = WIDE_PREVIEW_NO_TABLE; return snapshot; }
      const db = SleepyDatabase.getInstance();
      if (!db) { snapshot.status = WIDE_PREVIEW_NO_TABLE; return snapshot; }
      snapshot.hasTable = 1;
      const rows: CourseEntity[] = await db.courseDao.getByTable(table.id);
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
      const greyOptions = holidayGreyOptions(context);
      const greyOverride = holidayOverrides(context);

      const colorCtx: WidgetColorContext = new WidgetColorContext();
      colorCtx.isDark = isDark;
      colorCtx.neutralColor = resolveSchemePublic(themeKey, isDark).secondaryContainer;
      colorCtx.mode = getCourseColorModeWithoutContext();
      colorCtx.colorless = isWidgetColorlessWithoutContext();
      if (colorCtx.mode !== CourseColorUtil.COURSE_COLOR_MODE_CLASSIC) {
        colorCtx.hueMap = await db.courseColorDao.getHueMap(GLOBAL_TABLE_KEY);
      }

      const today: Date = new Date();
      const todayStr: string = formatDate(today);
      const busyEnabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false)
        && isNearestBusyDayWidgetWeekGrid(context);
      const busyCtx: WeekDisplayContext = WeekDisplayResolver.resolve(
        table.startDate, table.maxWeek, today, rows, table.timeJson, busyEnabled, transfers,
        getNearestBusyDayTrigger(context));
      const anchor: Date = (busyCtx.enabled && busyCtx.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY)
        ? busyCtx.targetDate : today;

      const days: WidePreviewDay[] = [];
      const allCourses: CourseEntity[] = [];
      const dayRows: CourseEntity[][] = [];
      const dates: Date[] = WidgetWidePreview.visibleDates(anchor, wideMode);
      for (const date of dates) {
        const key: string = formatDate(date);
        const source: string | null = HolidayTransferOps.courseDateForDate(key, transfers);
        const actual: CourseEntity[] = HolidayTransferOps.coursesForDate(key, table.startDate, table.maxWeek, rows, transfers);
        const untouched: boolean = transfers.every((entry: HolidayTransferEntry): boolean =>
          entry.sourceDate !== key && entry.targetDate !== key);
        if (untouched && source === null && semesterStatus(table.startDate, table.maxWeek, date) === SemesterStatus.BEFORE_START) {
          const dow: number = dayOfWeek(date);
          const preview: CourseEntity[] = rows.filter((course: CourseEntity): boolean =>
            course.fixedDate === null && course.day === dow && course.inWeek(1));
          for (const course of preview) { actual.push(course); }
        }
        actual.sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
        dayRows.push(actual);
        for (const course of actual) { allCourses.push(course); }

        const day: WidePreviewDay = new WidePreviewDay();
        day.dow = dayOfWeek(date);
        day.dayName = localizedDay(day.dow);
        day.dateStr = shortDate(date);
        day.isToday = key === todayStr ? 1 : 0;
        day.isGrey = shouldGreyDate(date, greyOverride, greyOptions, transfers) ? 1 : 0;
        days.push(day);
      }

      const timeJson: string = dates.length > 0 ? table.timeJson : DEFAULT_TIME_JSON;
      const periods: WidePreviewPeriod[] = WidgetWidePreview.periodsOf(timeJson);
      let total: number = 0;
      for (let dayIdx: number = 0; dayIdx < days.length; dayIdx++) {
        const day: WidePreviewDay = days[dayIdx];
        const lanes = gridDayLanes(dayRows[dayIdx], timeJson);
        for (const lane of lanes) {
          const course: CourseEntity = lane.course;
          const first: number = periods.findIndex((period: WidePreviewPeriod): boolean => period.node >= course.startNode);
          let lastIdx: number = -1;
          for (let periodIdx = periods.length - 1; periodIdx >= 0; periodIdx--) {
            if (periods[periodIdx].node < course.startNode + Math.max(course.step, 1)) { lastIdx = periodIdx; break; }
          }
          const endIdx: number = lastIdx + 1;
          if (first < 0 || endIdx <= first) { continue; }
          let spanStart: number = first;
          let spanEnd: number = endIdx;
          if (course.ownTime || course.isIrregularTime) {
            const frac = timeToFractionalRowsJson(course.startTime, course.endTime, timeJson);
            if (frac !== null) { spanStart = frac.startFrac; spanEnd = frac.endFrac; }
          }
          const item: WidePreviewCourse = new WidePreviewCourse();
          item.id = course.id;
          item.courseName = course.courseName;
          item.alias = course.alias;
          item.room = course.room || '';
          item.bgColor = widgetCourseColor(course,
            allCourses.filter((row: CourseEntity): boolean => row.groupId === course.groupId), colorCtx);
          item.startSpan = spanStart;
          item.spanLen = spanEnd - spanStart;
          item.laneStart = lane.laneStartFraction;
          item.laneW = lane.laneWidthFraction;
          item.grey = day.isGrey;
          day.courses.push(item);
          total++;
        }
      }
      snapshot.daysJson = JSON.stringify(days);
      snapshot.periodsJson = JSON.stringify(periods);
      const currentFormsRaw = await formProvider.getPublishedRunningFormInfos();
      const currentForms: formInfo.RunningFormInfo[] = Array.isArray(currentFormsRaw) ? currentFormsRaw : [];
      if (!WidgetWidePreview.isPlacedWideForm(currentForms, formId, wideMode)) {
        snapshot.status = WIDE_PREVIEW_UNAVAILABLE;
        return snapshot;
      }
      if (binding !== getWidgetTableBinding(context, formId)
        || storedLabelRight !== isWideGridLabelRightFor(context, formId)
        || themeKey !== AppPrefs.getThemeKey(context) || alias !== AppPrefs.isWidgetUseAlias(context)) {
        snapshot.status = WIDE_PREVIEW_ERROR;
        return snapshot;
      }
      snapshot.status = total === 0 ? WIDE_PREVIEW_EMPTY : WIDE_PREVIEW_READY;
      return snapshot;
    } catch (error) {
      console.error('WidgetWidePreview: load failed', error);
      snapshot.status = WIDE_PREVIEW_ERROR;
      return snapshot;
    }
  }
}

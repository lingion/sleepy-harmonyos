/**
 * WidgetAppearancePreview — 编辑页外观分区专用预览数据 (Android ui/screen/widget/
 * WidgetAppearancePreview.kt @ b356e2349 的鸿蒙对应物)。样例课永不进用户课表。
 *
 * Android 用位图渲染器出预览; 鸿蒙 ArkUI 卡片组件无法在页内出位图, 预览与真卡
 * 共用同一卡片组件 (LocalStorage 注入), 本模块产出与 ScheduleWidget 同形状的
 * payload 字段 (buildTodayPreviewFields / buildTwoDayPreviewFields / 周族字段)。
 *
 * 数据口径 1:1:
 *   loadToday   — resolve(nearestBusyDayEnabled=true): 今天有课→今天; 否则最近有课日
 *                 有课→该日; 都无课→样例 (保留真实 isDark/themeKey)。
 *   loadTwoDay  — 真实今明两天; 全空且 NEAREST_BUSY_DAY → 最近两个有课日 (不足两个
 *                 → [target, target+1]); 仍无 → 样例第一天 + 空第二天。
 *   loadOther   — WeekList/WeekView/WeekGrid 真实周数据 + appearance; 展示周七天都没课
 *                 (或没有课表) 时把样例放进日期等于今天的那一列, 并视为已有课表
 *                 (Android WeekData.withSampleFallback); WeekGridSmall
 *                 → 今日脸 160×160 (Android weekGridMinimumTodayData + renderToday)。
 */
import { Context } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { GLOBAL_TABLE_KEY } from '../model/CourseColorData';
import {
  AppPrefs, WidgetColorContext, resolveSchemePublic, WidgetScheme,
  dayOfWeek, formatDate, shortDate, localizedDay, parseTimeSlots, TimeSlotData,
  widgetCourseColor, parseDate
} from './WidgetData';
import { GridLaneRect } from '../components/ConflictLayout';
import { WidgetTableResolver } from './WidgetTableResolver';
import { isCompactTodayFirstFor } from './WidgetBindingPrefs';
import {
  WeekDisplayResolver, WeekDisplayContext, HolidayTransferEntry,
  WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY
} from '../utils/WeekDisplayResolver';
import {
  getCourseColorModeWithoutContext, isWidgetColorlessWithoutContext,
  readPrefWithoutContext, KEY_NEAREST_BUSY_DAY, getHolidayTransfers,
  isNearestBusyDayWidgetToday, isNearestBusyDayWidgetTwoDay,
  isNearestBusyDayWidgetWeekGrid, isNearestBusyDayWidgetWeekList,
  getNearestBusyDayTrigger, isDarkMode, getThemeKey, getSystemDarkSnapshot,
  isWidgetUseAlias, getVisibleDays, isShowDate
} from '../utils/AppPrefs';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { gridDayLanes, timeToFractionalRowsJson, parseClockMinutes } from '../components/ConflictLayout';
import { semesterStatus, SemesterStatus, DateUtils } from '../utils/DateUtils';
import { isGridShowSeparators, isGridLongBreakSpacing } from '../utils/ScheduleDisplayPrefs';
import { MealBreakDetector } from '../utils/MealBreakDetector';
import { isPeriodHeaderHideTime } from '../utils/PeriodHeaderFormatter';
import { isVertPunctReplace } from '../utils/AppPrefs';
import { isStrikethroughStyle } from '../utils/HolidayGrey';
import {
  TodayWidgetAppearance, TodayWidgetAppearanceStore, AppearanceSchemeResult,
  resolveTodayScheme, TwoDayWindowDay, buildTodayPreviewFields, buildTwoDayPreviewFields,
  previewColorContext
} from './TodayWidgetAppearance';
import { STR, initStr } from './WidgetData';

/** 预览几何 — Android WidgetEditAppearanceSection: 今日/双日 280×120, 周族 280×160/250, 网格小 160×160 */
export const APPEARANCE_PREVIEW_W_DP: number = 280;
export const APPEARANCE_PREVIEW_H_DP: number = 120;
export const APPEARANCE_PREVIEW_WEEK_H_DP: number = 160;
export const APPEARANCE_PREVIEW_GRID_H_DP: number = 250;
export const APPEARANCE_PREVIEW_SMALL_DP: number = 160;

/** 样例课程 — Android sampleCourses: 高数 1-2 节 / 英语 3-4 节, 当天, 1-16 周 */
export function sampleCourses(context: Context, today: Date): CourseEntity[] {
  initStr(context);
  const rm = context.resourceManager;
  const dow: number = dayOfWeek(today);
  const math: CourseEntity = new CourseEntity();
  math.id = -1;
  math.groupId = 'preview-1';
  math.tableId = -1;
  math.courseName = rm.getStringByNameSync('widget_preview_sample_math');
  math.room = rm.getStringByNameSync('widget_preview_sample_math_room');
  math.day = dow;
  math.startNode = 1;
  math.step = 2;
  math.startWeek = 1;
  math.endWeek = 16;
  math.color = '#FF6750A4';
  const english: CourseEntity = new CourseEntity();
  english.id = -2;
  english.groupId = 'preview-2';
  english.tableId = -1;
  english.courseName = rm.getStringByNameSync('widget_preview_sample_english');
  english.room = rm.getStringByNameSync('widget_preview_sample_english_room');
  english.day = dow;
  english.startNode = 3;
  english.step = 2;
  english.startWeek = 1;
  english.endWeek = 16;
  english.color = '#FF3D8BCD';
  return [math, english];
}

/** 预览取色上下文 — 与 ScheduleWidget.buildColorContext 同口径 */
async function previewCtx(context: Context, isDark: boolean, themeKey: string): Promise<WidgetColorContext> {
  let hueMap: Map<string, number> = new Map<string, number>();
  const mode: number = getCourseColorModeWithoutContext();
  try {
    const db = await WidgetTableResolver.ensureDatabase(context);
    if (db !== null && mode !== 0) {
      hueMap = await db.courseColorDao.getHueMap(GLOBAL_TABLE_KEY);
    }
  } catch (e) {
    console.warn('WidgetAppearancePreview: hue map fallback', e);
  }
  return previewColorContext(isDark, themeKey, isWidgetColorlessWithoutContext(), mode, hueMap);
}

/** 某日课程 (调休映射 + fixedDate + 周次), 按起始节次排序 — Android source.coursesOn */
function coursesOn(table: TimeTableEntity, all: CourseEntity[], transfers: HolidayTransferEntry[], date: Date): CourseEntity[] {
  return HolidayTransferOps.coursesForDate(formatDate(date), table.startDate, table.maxWeek, all, transfers)
    .sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
}

/** 今日预览 — Android WidgetAppearancePreview.loadToday */
export async function loadTodayPreview(context: Context, formId: string,
  appearance: TodayWidgetAppearance): Promise<Record<string, string | number>> {
  const today: Date = new Date();
  const isDark: boolean = isDarkMode(context, getSystemDarkSnapshot(context));
  const themeKey: string = getThemeKey(context);
  const useAlias: boolean = isWidgetUseAlias(context);
  const colorCtx: WidgetColorContext = await previewCtx(context, isDark, themeKey);
  const stored: TodayWidgetAppearance = TodayWidgetAppearanceStore.read(context, formId);
  const table: TimeTableEntity | null = await WidgetTableResolver.resolveTableForForm(context, formId);
  const db = SleepyDatabase.getInstance();
  if (table === null || db === null) {
    return buildTodayPreviewFields(sampleCourses(context, today), DEFAULT_TIME_JSON, today,
      appearance, colorCtx, useAlias, themeKey, isDark);
  }
  const all: CourseEntity[] = await db.courseDao.getByTable(table.id);
  const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
  const busyEnabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false)
    && isNearestBusyDayWidgetToday(context);
  const ctx: WeekDisplayContext = WeekDisplayResolver.resolve(
    table.startDate, table.maxWeek, today, all, table.timeJson, busyEnabled, transfers,
    getNearestBusyDayTrigger(context));
  let date: Date = today;
  if (coursesOn(table, all, transfers, today).length === 0) {
    if (ctx.enabled && ctx.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY
      && coursesOn(table, all, transfers, ctx.targetDate).length > 0) {
      date = ctx.targetDate;
    }
  }
  const courses: CourseEntity[] = coursesOn(table, all, transfers, date);
  if (courses.length === 0) {
    // Android: 样例但保留真实 data.isDark / themeKey (stored appearance 已被 live 覆盖)
    return buildTodayPreviewFields(sampleCourses(context, today), DEFAULT_TIME_JSON, today,
      appearance, colorCtx, useAlias, themeKey, isDark);
  }
  return buildTodayPreviewFields(courses, table.timeJson, date, appearance, colorCtx, useAlias, themeKey, isDark);
}

/** 双日预览 — Android WidgetAppearancePreview.loadTwoDay */
export async function loadTwoDayPreview(context: Context, formId: string,
  appearance: TodayWidgetAppearance, scrollEnabled: boolean): Promise<Record<string, string | number>> {
  const today: Date = new Date();
  const tomorrow: Date = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1);
  const isDark: boolean = isDarkMode(context, getSystemDarkSnapshot(context));
  const themeKey: string = getThemeKey(context);
  const useAlias: boolean = isWidgetUseAlias(context);
  const colorCtx: WidgetColorContext = await previewCtx(context, isDark, themeKey);
  const footerTextOf = (hidden: number): string => `+${hidden}`;
  const table: TimeTableEntity | null = await WidgetTableResolver.resolveTableForForm(context, formId);
  const db = SleepyDatabase.getInstance();
  const sampleDay = (date: Date, courses: CourseEntity[]): TwoDayWindowDay => {
    const day: TwoDayWindowDay = new TwoDayWindowDay();
    day.date = date;
    day.dayOfWeek = dayOfWeek(date);
    day.courses = courses;
    day.timeJson = DEFAULT_TIME_JSON;
    day.isToday = formatDate(date) === formatDate(today);
    return day;
  };
  if (table === null || db === null) {
    return buildTwoDayPreviewFields(
      [sampleDay(today, sampleCourses(context, today)), sampleDay(tomorrow, [])],
      appearance, colorCtx, useAlias, themeKey, isDark, scrollEnabled, footerTextOf);
  }
  const all: CourseEntity[] = await db.courseDao.getByTable(table.id);
  const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);
  const realDays: TwoDayWindowDay[] = [
    sampleDay(today, coursesOn(table, all, transfers, today)),
    sampleDay(tomorrow, coursesOn(table, all, transfers, tomorrow))
  ];
  for (const day of realDays) { day.timeJson = table.timeJson; }
  if (realDays.some((day: TwoDayWindowDay): boolean => day.courses.length > 0)) {
    return buildTwoDayPreviewFields(realDays, appearance, colorCtx, useAlias, themeKey, isDark, scrollEnabled, footerTextOf);
  }
  const busyEnabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false)
    && isNearestBusyDayWidgetTwoDay(context);
  const ctx: WeekDisplayContext = WeekDisplayResolver.resolve(
    table.startDate, table.maxWeek, today, all, table.timeJson, busyEnabled, transfers,
    getNearestBusyDayTrigger(context));
  if (ctx.enabled && ctx.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY) {
    const target: Date = ctx.targetDate;
    const nearest: Date[] = WeekDisplayResolver.findNearestBusyDays(
      table.startDate, ctx.actualWeek, table.maxWeek, today, all, 2, transfers);
    const dates: Date[] = nearest.length >= 2
      ? [nearest[0], nearest[1]]
      : [target, new Date(target.getFullYear(), target.getMonth(), target.getDate() + 1)];
    if (coursesOn(table, all, transfers, target).length > 0) {
      const busyDays: TwoDayWindowDay[] = dates.map((date: Date): TwoDayWindowDay => {
        const day: TwoDayWindowDay = sampleDay(date, coursesOn(table, all, transfers, date));
        day.timeJson = table.timeJson;
        return day;
      });
      return buildTwoDayPreviewFields(busyDays, appearance, colorCtx, useAlias, themeKey, isDark, scrollEnabled, footerTextOf);
    }
  }
  return buildTwoDayPreviewFields(
    [sampleDay(today, sampleCourses(context, today)), sampleDay(tomorrow, [])],
    appearance, colorCtx, useAlias, themeKey, isDark, scrollEnabled, footerTextOf);
}

/** 周族单列取课 — Android WidgetWeekSource.coursesOn(previewBeforeStart=true) (同 ScheduleWidget.weekColumnCourses) */
function weekColumnCourses(table: TimeTableEntity, all: CourseEntity[],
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
      .sort((a: CourseEntity, b: CourseEntity): number => a.startNode - b.startNode);
  }
  return coursesOn(table, all, transfers, date);
}

/**
 * 周族某星期的展示日期 — Android WidgetWeekSource.dateFor: 学期未开始且没有跳转到最近
 * 有课日时取第 1 周的日期, 其余取锚日所在周的日期。
 */
function previewWeekDate(table: TimeTableEntity | null, ctx: WeekDisplayContext | null,
  jump: boolean, anchor: Date, dow: number): Date {
  return (ctx !== null && ctx.semesterStatus === SemesterStatus.BEFORE_START && !jump && table !== null)
    ? DateUtils.dateOfWeek(table.startDate, 1, dow)
    : DateUtils.dateOfWeekDay(anchor, dow);
}

/** 周族列序列化 — 与 ScheduleWidget.serialWeekColumns 同形状 (FormDayData) */
class PreviewWeekColumn {
  dayOfWeek: number = 0;
  dayLabel: string = '';
  isToday: number = 0;
  courseCount: number = 0;
  grey: number = 0;
  coursesJson: string = '[]';
  dow: number = 0;
  dayName: string = '';
  dateStr: string = '';
  courses: PreviewGridCourse[] = [];
}

class PreviewGridCourse {
  id: number = 0;
  courseName: string = '';
  alias: string = '';
  room: string = '';
  startNode: number = 0;
  step: number = 0;
  bgColor: string = '';
  isDarkOn: number = 0;
  timeStr: string = '';
  day: number = 0;
  grey: number = 0;
  laneStart: number = 0;
  laneW: number = 1;
}

class PreviewSlot {
  node: number = 0;
  start: string = '';
  period: number = 0;
}

function isDarkOnHex(hex: string): boolean {
  const cleaned: string = hex.replace('#', '');
  const offset: number = cleaned.length >= 8 ? 2 : 0;
  const r: number = parseInt(cleaned.substring(offset, offset + 2), 16);
  const g: number = parseInt(cleaned.substring(offset + 2, offset + 4), 16);
  const b: number = parseInt(cleaned.substring(offset + 4, offset + 6), 16);
  if (isNaN(r) || isNaN(g) || isNaN(b)) { return false; }
  return (0.299 * r + 0.587 * g + 0.114 * b) / 255 < 0.55;
}

/** 周族单列序列化; pool = 同一张脸上的全部课程 (AUTO 取色按同组行散色) */
function previewColumn(dow: number, date: Date, courses: CourseEntity[], table: TimeTableEntity | null,
  pool: CourseEntity[], withColor: boolean, colorCtx: WidgetColorContext, showDate: boolean,
  todayStr: string): PreviewWeekColumn {
  const column: PreviewWeekColumn = new PreviewWeekColumn();
  column.dayOfWeek = dow;
  column.dow = dow;
  column.dayLabel = localizedDay(dow);
  column.dayName = localizedDay(dow);
  column.dateStr = showDate ? shortDate(date) : '';
  column.isToday = formatDate(date) === todayStr ? 1 : 0;
  column.courseCount = courses.length;
  const items: PreviewGridCourse[] = [];
  const lanes: GridLaneRect[] = gridDayLanes(courses, table !== null ? table.timeJson : DEFAULT_TIME_JSON);
  for (const c of courses) {
    const fc: PreviewGridCourse = new PreviewGridCourse();
    fc.id = c.id;
    fc.courseName = c.courseName;
    fc.alias = c.alias;
    fc.room = c.room || '';
    fc.startNode = c.startNode;
    fc.step = c.step;
    fc.day = c.day || dow;
    fc.grey = 0;
    fc.bgColor = withColor
      ? widgetCourseColor(c, pool.filter((p: CourseEntity): boolean => p.groupId === c.groupId), colorCtx)
      : '';
    fc.isDarkOn = isDarkOnHex(fc.bgColor) ? 1 : 0;
    const laneRect: GridLaneRect | undefined = lanes.find((r: GridLaneRect): boolean => r.course.id === c.id);
    fc.laneStart = laneRect !== undefined ? laneRect.laneStartFraction : 0;
    fc.laneW = laneRect !== undefined ? laneRect.laneWidthFraction : 1;
    items.push(fc);
  }
  column.courses = items;
  column.coursesJson = JSON.stringify(items);
  return column;
}

/**
 * 其余族预览 — Android WidgetAppearancePreview.loadOtherBitmap 的数据侧:
 * WeekList/WeekView → 周列 280×160; WeekGrid → 全量网格 280×250;
 * WeekGridSmall → 今日脸 160×160 (weekGridMinimumTodayData)。
 * 宽档族 (WeekGridWide*) 返回 null — 预览由 WideGrid 分区承载 (分区顺序不变量)。
 */
export async function loadOtherPreview(context: Context, formId: string, formName: string,
  appearance: TodayWidgetAppearance): Promise<Record<string, string | number> | null> {
  if (formName === 'WeekGridWideWidgetCard' || formName === 'WeekGridWideHWidgetCard') {
    return null;
  }
  const today: Date = new Date();
  const isDark: boolean = isDarkMode(context, getSystemDarkSnapshot(context));
  const themeKey: string = getThemeKey(context);
  const useAlias: boolean = isWidgetUseAlias(context);
  const colorCtx: WidgetColorContext = await previewCtx(context, isDark, themeKey);
  const resolved: AppearanceSchemeResult = resolveTodayScheme(resolveSchemePublic(themeKey, isDark), appearance);
  const scheme: WidgetScheme = resolved.scheme;
  const table: TimeTableEntity | null = await WidgetTableResolver.resolveTableForForm(context, formId);
  const db = SleepyDatabase.getInstance();
  const all: CourseEntity[] = (table !== null && db !== null) ? await db.courseDao.getByTable(table.id) : [];
  const transfers: HolidayTransferEntry[] = table !== null ? getHolidayTransfers(context, table.id) : [];
  const familyEnabled: boolean = formName.startsWith('WeekGrid')
    ? isNearestBusyDayWidgetWeekGrid(context) : isNearestBusyDayWidgetWeekList(context);
  const busyEnabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false) && familyEnabled;
  const ctx: WeekDisplayContext | null = table !== null
    ? WeekDisplayResolver.resolve(table.startDate, table.maxWeek, today, all, table.timeJson,
      busyEnabled, transfers, getNearestBusyDayTrigger(context))
    : null;
  const jump: boolean = ctx !== null && ctx.enabled && ctx.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY;
  const anchor: Date = jump && ctx !== null ? ctx.targetDate : today;

  if (formName === 'WeekGridSmallWidgetCard') {
    // Android weekGridMinimumTodayData: 锚日单日课 → renderToday 160×160
    const date: Date = anchor;
    const courses: CourseEntity[] = table !== null ? weekColumnCourses(table, all, transfers, date) : [];
    const useCourses: CourseEntity[] = courses.length > 0 ? courses : sampleCourses(context, today);
    const useDate: Date = courses.length > 0 ? date : today;
    const fields: Record<string, string | number> = buildTodayPreviewFields(
      useCourses, table !== null ? table.timeJson : DEFAULT_TIME_JSON, useDate,
      appearance, colorCtx, useAlias, themeKey, isDark);
    return fields;
  }

  const visibleDays: number[] = Array.from(getVisibleDays(context));
  const daysToLoad: number[] = visibleDays.length > 0 ? visibleDays : [1, 2, 3, 4, 5, 6, 7];
  const todayStr: string = formatDate(today);
  const showDate: boolean = isShowDate(context);
  const columns: PreviewWeekColumn[] = [];
  const pool: CourseEntity[] = [];
  const dayCourses: CourseEntity[][] = [];
  const dayDates: Date[] = [];
  for (const dow of daysToLoad) {
    const date: Date = previewWeekDate(table, ctx, jump, anchor, dow);
    const courses: CourseEntity[] = table !== null ? weekColumnCourses(table, all, transfers, date) : [];
    dayCourses.push(courses);
    dayDates.push(date);
    for (const c of courses) { pool.push(c); }
  }
  // 样例兜底 — Android WeekData.withSampleFallback: 展示周里任一天有课就原样保留; 整周
  // 没课 (或没有课表) 时, 把样例课放进日期等于今天的那一列, 并视为已有课表。
  // 有没有课看整周七天而不是只看可见列: 安卓数据层恒给周一到周日七天, 可见星期只在
  // 渲染时收窄。所以隐藏的那几天有课时不注入。
  // 学期未开始时展示的是第 1 周, 没有哪一天的日期等于今天, 两端都不注入。
  // 今天不在可见列里时样例课无列可放: WeekList/WeekView 两端都画空列; 全量网格的样例课
  // 仍记在被隐藏的今天名下 (见下方 weekCourses), 两端都画出可见列全空的网格。
  let weekHasCourse: boolean = pool.length > 0;
  if (!weekHasCourse && table !== null) {
    for (let dow = 1; dow <= 7; dow++) {
      const date: Date = previewWeekDate(table, ctx, jump, anchor, dow);
      if (weekColumnCourses(table, all, transfers, date).length > 0) {
        weekHasCourse = true;
        break;
      }
    }
  }
  const sampleFallback: boolean = !weekHasCourse;
  const samples: CourseEntity[] = sampleFallback ? sampleCourses(context, today) : [];
  if (sampleFallback) {
    for (let i = 0; i < dayDates.length; i++) {
      if (formatDate(dayDates[i]) === todayStr) {
        dayCourses[i] = samples;
        for (const c of samples) { pool.push(c); }
      }
    }
  }
  // 兜底之后的整周七天课程, 含被隐藏的星期 — Android WeekGridWidgetProvider.renderBitmap
  // 的占位判定、行数 maxNode、长课间检测都读 data.days 七天全量, 可见星期只收窄列。
  // 可见列直接取上面的结果; 被隐藏的星期在兜底时只有日期等于今天的那天带样例课,
  // 其余情况取该日真实课程。
  const weekCourses: CourseEntity[][] = [];
  for (let dow = 1; dow <= 7; dow++) {
    const shown: number = daysToLoad.indexOf(dow);
    const date: Date = previewWeekDate(table, ctx, jump, anchor, dow);
    let courses: CourseEntity[] = [];
    if (shown >= 0) {
      courses = dayCourses[shown];
    } else if (sampleFallback) {
      if (formatDate(date) === todayStr) { courses = samples; }
    } else if (table !== null) {
      courses = weekColumnCourses(table, all, transfers, date);
    }
    weekCourses.push(courses);
  }
  const weekPool: CourseEntity[] = [];
  for (const courses of weekCourses) {
    for (const c of courses) { weekPool.push(c); }
  }
  const withColor: boolean = formName.startsWith('WeekList');
  for (let i = 0; i < daysToLoad.length; i++) {
    const dow: number = daysToLoad[i];
    const date: Date = dayDates[i];
    const courses: CourseEntity[] = dayCourses[i];
    columns.push(previewColumn(dow, date, courses, table, pool, withColor, colorCtx, showDate, todayStr));
  }

  // 「·小」档紧凑脸 — Android loadOtherBitmap 对 WeekList/WeekView 小档按 140dp 画 SMALL 变体,
  // 列为三天真实日期窗口 (同 WidgetPublisher.loadCompactDays / shownCompactDays)。
  const compact: boolean = formName === 'WeekListSmallWidgetCard' || formName === 'WeekViewSmallWidgetCard';
  const compactColumns: PreviewWeekColumn[] = [];
  if (compact && table !== null) {
    const first: number = isCompactTodayFirstFor(context, formId) ? 0 : -1;
    const windowDates: Date[] = [0, 1, 2].map((i: number): Date =>
      new Date(anchor.getFullYear(), anchor.getMonth(), anchor.getDate() + first + i));
    const kept: Date[] = windowDates.filter((d: Date): boolean => visibleDays.indexOf(dayOfWeek(d)) >= 0);
    const shownDates: Date[] = kept.length > 0 ? kept : windowDates;
    const compactCourses: CourseEntity[][] = [];
    const compactPool: CourseEntity[] = [];
    for (const d of shownDates) {
      const list: CourseEntity[] = weekColumnCourses(table, all, transfers, d);
      compactCourses.push(list);
      for (const c of list) { compactPool.push(c); }
    }
    for (let i = 0; i < shownDates.length; i++) {
      compactColumns.push(previewColumn(dayOfWeek(shownDates[i]), shownDates[i], compactCourses[i], table,
        compactPool, withColor, colorCtx, showDate, todayStr));
    }
  }

  const fields: Record<string, string | number> = {
    'loading': 0,
    'hasTable': (table !== null || sampleFallback) ? 1 : 0,
    'isDark': scheme.isDark ? 1 : 0,
    'schemeJson': JSON.stringify(scheme),
    'daysJson': JSON.stringify(columns),
    'useAlias': useAlias ? 1 : 0,
    'scrollEnabled': 0,
    'showSeparator': AppPrefs.isWidgetSeparator(context) ? 1 : 0,
    'semesterStatus': 0,
    'strike': isStrikethroughStyle(context) ? 1 : 0,
    'smallVariant': compact ? 1 : 0,
    'compactDaysJson': compactColumns.length > 0 ? JSON.stringify(compactColumns) : '',
    'visibleDaysJson': JSON.stringify(daysToLoad),
    'courseMarker': resolved.courseColorMarker ? 1 : 0,
    'minimal': resolved.minimal ? 1 : 0,
    'courseFillAlpha': resolved.courseFillAlpha === null ? -1 : resolved.courseFillAlpha
  };
  if (formName.startsWith('WeekGrid')) {
    // 全量网格几何 — 与 ScheduleWidget.publishWeekGridFullFace 同公式 (280×250)
    const wDp: number = APPEARANCE_PREVIEW_W_DP;
    const hDp: number = APPEARANCE_PREVIEW_GRID_H_DP;
    // 行数取整周七天 — Android maxNode = data.days.flatMap { it.courses }.maxOfOrNull { ... }
    let maxNode: number = 1;
    for (const c of weekPool) { maxNode = Math.max(maxNode, c.startNode + c.step - 1); }
    const timeJson: string = table !== null ? table.timeJson : DEFAULT_TIME_JSON;
    const slots: TimeSlotData[] = parseTimeSlots(timeJson).slice(0, maxNode);
    const outerPad: number = 6;
    const headerH: number = 56;
    const hideTime: boolean = isPeriodHeaderHideTime(context);
    const timeW: number = hideTime ? 36 : 40;
    const gapH: number = 1.5;
    const gapW: number = 2.5;
    const dayCount: number = Math.min(Math.max(daysToLoad.length, 1), 7);
    const bodyW: number = wDp - outerPad * 2;
    const bodyH: number = Math.max(hDp - outerPad * 2 - headerH, 20);
    let mealRowsList: number[] = [];
    if (isGridLongBreakSpacing(context)) {
      const displayedNodeEnds: number[] = slots.map((s: TimeSlotData): number => s.node);
      MealBreakDetector.detectDisplayRowIndexes(timeJson, weekPool, displayedNodeEnds)
        .forEach((v: number): void => { mealRowsList.push(v); });
      mealRowsList.sort((a: number, b: number): number => a - b);
    }
    let mealBreakCount: number = 0;
    for (const r of mealRowsList) { if (r >= 0 && r < maxNode - 1) { mealBreakCount++; } }
    const mealGapExtra: number = 24;
    const totalGapW: number = gapW * (dayCount + 1);
    const dayW: number = Math.max((bodyW - timeW - totalGapW) / dayCount, 10);
    const totalGapH: number = gapH * (maxNode + 1);
    const slotH: number = Math.max((bodyH - totalGapH - mealGapExtra * mealBreakCount) / maxNode, 3);
    const perNodeHeight: number = Math.max((hDp - 30 - 12) / maxNode, 40);
    const slotsJson: PreviewSlot[] = slots.map((s: TimeSlotData, i: number): PreviewSlot => {
      const item: PreviewSlot = new PreviewSlot();
      item.node = s.node;
      item.start = s.start;
      item.period = i + 1;
      return item;
    });
    fields['maxNode'] = maxNode;
    fields['dayCount'] = dayCount;
    fields['wDp'] = wDp;
    fields['hDp'] = hDp;
    fields['dayW'] = dayW;
    fields['slotH'] = slotH;
    fields['perNodeHeight'] = perNodeHeight;
    fields['headerH'] = headerH;
    fields['timeW'] = timeW;
    fields['outerPad'] = outerPad;
    fields['slotsJson'] = JSON.stringify(slotsJson);
    fields['hideTime'] = hideTime ? 1 : 0;
    fields['showSeparators'] = isGridShowSeparators(context) ? 1 : 0;
    fields['gapH'] = gapH;
    fields['gapW'] = gapW;
    fields['mealRowsJson'] = JSON.stringify(mealRowsList);
    fields['mealGapExtra'] = mealGapExtra;
    fields['vertPunct'] = isVertPunctReplace(context) ? 1 : 0;
    fields['minMode'] = 0;
    // 占位判定口径 — Android data.days.all { it.courses.isEmpty() } 的反面, days 为七天全量
    fields['weekHasCourses'] = weekPool.length > 0 ? 1 : 0;
  }
  return fields;
}

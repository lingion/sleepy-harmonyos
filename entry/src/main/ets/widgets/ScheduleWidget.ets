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
import { CourseEntity, TimeTableEntity, DEFAULT_TIME_JSON, courseTimeString, parseNodes } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import {
  WidgetData, DayData, WeekData, TwoDayData, WidgetScheme, WidgetContext,
  AppPrefs, resolveSchemePublic, courseColor,
  todayDate, parseDate, dayOfWeek, todayDayOfWeek,
  currentWeek, dateOfWeekDay, plusDays, formatDate,
  localizedDay, shortDate, STR,
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';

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
}
export class FormLoadingData { loading: number = 1; }
export class GenericCourseCard { id: number = 0; name: string = ''; room: string = ''; time: string = ''; color: string = ''; day: number = 0; }
export class GenericFallbackPayload {
  loading: number = 0; hasTable: number = 0; title: string = ''; courses: string = ''; weekCourses: string = ''; day1Courses: string = ''; day2Courses: string = ''; day1Label: string = ''; day2Label: string = ''; week: number = 0; schemeJson: string = ''; daysJson: string = ''; slotsJson: string = '';
}
export class FormCourseData {
  id: number = 0; courseName: string = ''; room: string = ''; startNode: number = 0; step: number = 0; timeStr: string = ''; bgColor: string = ''; isDarkOn: number = 0;
}
export class TimeSlotEntry { node: number = 0; start: string = ''; end: string = ''; }
export class FormDayData {
  dow: number = 0; isToday: number = 0; dayName: string = ''; dateStr: string = ''; courseCount: number = 0; courses: FormCourseData[] = [];
  dayOfWeek: number = 0; dayLabel: string = ''; coursesJson: string = '';
}
export class FormSlotData { node: number = 0; start: string = ''; period: number = 0; }

// Two-day serialization format matching TwoDayWidgetCard TwoDayJson interface
class TwoDaySerialDay {
  title: string = ''; dayLabel: string = ''; isToday: number = 0; isTomorrow: number = 0; courses: TwoDaySerialCourse[] = [];
}
class TwoDaySerialCourse {
  id: number = 0; courseName: string = ''; room: string = ''; timeStr: string = ''; bgColor: string = '';
}

export default class ScheduleWidget extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, TAG, 'onAddForm');
    return formBindingData.createFormBindingData(new FormLoadingData());
  }

  async onUpdateForm(formId: string): Promise<void> {
    hilog.info(DOMAIN, TAG, `onUpdateForm: ${formId}`);
    try {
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
          await this.updateWeekList(formId);
          break;
        case 'WeekGridWidgetCard':
          await this.updateWeekGrid(formId, formDimension);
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

  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, TAG, `onFormEvent: ${formId}, ${message}`);
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, `onRemoveForm: ${formId}`);
  }

  onCastToNormalForm(formId: string): void {
    hilog.info(DOMAIN, TAG, `onCastToNormalForm: ${formId}`);
  }

  // ═══════════════════════════════════════════════════════════════
  // TodayWidgetCard — 今日课程
  // ═══════════════════════════════════════════════════════════════
  private async updateToday(formId: string): Promise<void> {
    const context = this.context;
    const data = await this.loadWidgetData(context);
    const scheme = resolveSchemePublic(data.themeKey, data.isDark);

    const coursesJson: FormCourseData[] = [];
    for (const c of data.courses) {
      const item = new FormCourseData(); item.id=c.id; item.courseName=c.courseName; item.room=c.room || ''; item.startNode=c.startNode; item.step=c.step;
      item.timeStr=courseTimeString(c.startNode,c.step,data.timeJson,c.ownTime,c.startTime,c.endTime) || `第${c.startNode}节`; item.bgColor=courseColor(c.courseName,scheme); coursesJson.push(item);
    }
    const payload = new FormBindingPayload(); payload.loading=0; payload.date=data.date; payload.dayName=data.dayName; payload.dateLabel=data.dateLabel; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.coursesJson=JSON.stringify(coursesJson); payload.schemeJson=JSON.stringify(scheme);
    // Populate individual scheme fields for TodayWidgetCard @LocalStorageProp bindings
    payload.schemeBg = scheme.bg; payload.schemePrimary = scheme.primary; payload.schemeOnSurface = scheme.onSurface; payload.schemeOnSurfaceVariant = scheme.onSurfaceVariant;
    payload.schemePrimaryContainer = scheme.primaryContainer; payload.schemeOnPrimaryContainer = scheme.onPrimaryContainer; payload.schemeSurfaceContainer = scheme.surfaceContainer; payload.schemeSurfaceVariant = scheme.surfaceVariant;
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    hilog.info(DOMAIN, TAG, `TodayCard updated: hasTable=${data.hasTable}, courses=${data.courses.length}`);
  }

  /** 复刻 Kotlin TodayWidget.loadWidgetData() */
  private async loadWidgetData(context: Context): Promise<WidgetData> {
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

      const all = await db.courseDao.getByTableAndDayOnce(table.id, dayOfWeekVal);
      const visible = all.filter((c: CourseEntity) => c.inWeek(week))
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);

      return new WidgetData(todayStr, visible, table.timeJson, true, isDark, themeKey);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWidgetData failed: ${e}`);
      return new WidgetData(todayStr, [], DEFAULT_TIME_JSON, false, isDark, themeKey);
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekListWidgetCard — 7列日列
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekList(formId: string): Promise<void> {
    const context = this.context;
    const data = await this.loadWeekData(context, false);

    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
    const todayDow = todayDayOfWeek(new Date());
    const dayLabels = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
      STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];

    const daysJson: FormDayData[] = [];
    for (const d of data.days) {
      const item = new FormDayData(); item.dayOfWeek=d.dayOfWeek; item.dayLabel=dayLabels[d.dayOfWeek]; item.isToday=d.dayOfWeek===todayDow ? 1 : 0; item.courseCount=d.courses.length;
      const items: FormCourseData[] = [];
      for (const c of d.courses) { const ci=new FormCourseData(); ci.id=c.id; ci.courseName=c.courseName; ci.room=c.room || ''; ci.startNode=c.startNode; ci.step=c.step; items.push(ci); }
      item.coursesJson=JSON.stringify(items); daysJson.push(item);
    }
    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJson); payload.schemeJson=JSON.stringify(scheme);
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    const total = data.days.reduce((s, d) => s + d.courses.length, 0);
    hilog.info(DOMAIN, TAG, `WeekList updated: hasTable=${data.hasTable}, days=${data.days.length}, courses=${total}`);
  }

  // ═══════════════════════════════════════════════════════════════
  // WeekGridWidgetCard — 7列网格
  // ═══════════════════════════════════════════════════════════════
  private async updateWeekGrid(formId: string, formDimension: string): Promise<void> {
    const context = this.context;
    const data = await this.loadWeekData(context, true);

    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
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
    const sortedDayData: FormDayData[] = [];
    for (const dow of sortedDays) {
      const dayData = data.days.find(d => d.dayOfWeek === dow);
      const item = new FormDayData();
      item.dow = dow; item.isToday = dow === todayDow ? 1 : 0; item.dayName = localizedDay(dow); item.dateStr = data.showDate && dayData ? shortDate(dayData.date) : ''; item.courseCount = dayData?.courses.length || 0;
      if (dayData) { for (const c of dayData.courses) { const fc = new FormCourseData(); fc.id=c.id; fc.courseName=c.courseName; fc.room=c.room || ''; fc.startNode=c.startNode; fc.step=c.step; fc.bgColor=courseColor(c.courseName, scheme); fc.isDarkOn=isDarkOnColor(fc.bgColor) ? 1 : 0; fc.timeStr=''; item.courses.push(fc); } }
      item.dayOfWeek=dow; item.dayLabel=item.dayName; item.coursesJson=JSON.stringify(item.courses); sortedDayData.push(item);
    }

    // Slot data
    const slotsJson: FormSlotData[] = [];
    for (let i = 0; i < slots.length; i++) { const item = new FormSlotData(); item.node=slots[i].node; item.start=slots[i].start; item.period=i+1; slotsJson.push(item); }

    const bindingPayload = new FormBindingPayload();
    bindingPayload.loading=0; bindingPayload.hasTable=data.hasTable ? 1 : 0; bindingPayload.isDark=data.isDark ? 1 : 0; bindingPayload.schemeJson=JSON.stringify(scheme); bindingPayload.daysJson=JSON.stringify(sortedDayData);
    bindingPayload.maxNode=maxNode; bindingPayload.dayCount=dayCount; bindingPayload.wDp=wDp; bindingPayload.hDp=hDp; bindingPayload.dayW=dayW; bindingPayload.slotH=slotH; bindingPayload.perNodeHeight=perNodeHeight; bindingPayload.headerH=headerH; bindingPayload.timeW=timeW; bindingPayload.outerPad=outerPad; bindingPayload.slotsJson=JSON.stringify(slotsJson);
    const binding = formBindingData.createFormBindingData(bindingPayload);


    await formProvider.updateForm(formId, binding);
    const total = data.days.reduce((s, d) => s + d.courses.length, 0);
    hilog.info(DOMAIN, TAG, `WeekGrid updated: hasTable=${data.hasTable}, courses=${total}, maxNode=${maxNode}`);
  }

  // ═══════════════════════════════════════════════════════════════
  // TwoDayWidgetCard — 今明两天
  // ═══════════════════════════════════════════════════════════════
  private async updateTwoDay(formId: string): Promise<void> {
    const context = this.context;
    const data = await this.loadTwoDayData(context);
    const scheme = resolveSchemePublic(data.themeKey, data.isDark);

    // Build TwoDayJson format that TwoDayWidgetCard.parseDays() expects
    const daysJsonArr: TwoDaySerialDay[] = [];
    for (const d of data.days) {
      const courseItems: TwoDaySerialCourse[] = [];
      for (const c of d.courses) {
        const ci = new TwoDaySerialCourse();
        ci.id = c.id;
        ci.courseName = c.courseName;
        ci.room = c.room || '';
        ci.timeStr = courseTimeString(c.startNode, c.step, d.timeJson, c.ownTime, c.startTime, c.endTime) || `第${c.startNode}节`;
        ci.bgColor = courseColor(c.courseName, scheme);
        courseItems.push(ci);
      }
      const day = new TwoDaySerialDay();
      day.title = d.isToday ? '今天' : (d.isTomorrow ? '明天' : d.dayName);
      day.dayLabel = d.dayLabel;
      day.isToday = d.isToday ? 1 : 0;
      day.isTomorrow = d.isTomorrow ? 1 : 0;
      day.courses = courseItems;
      daysJsonArr.push(day);
    }

    const payload = new FormBindingPayload(); payload.loading=0; payload.hasTable=data.hasTable ? 1 : 0; payload.isDark=data.isDark ? 1 : 0; payload.daysJson=JSON.stringify(daysJsonArr); payload.schemeJson=JSON.stringify(scheme);
    const binding = formBindingData.createFormBindingData(payload);

    await formProvider.updateForm(formId, binding);
    hilog.info(DOMAIN, TAG, `TwoDay updated: days=${data.days.length}, hasTable=${data.hasTable}`);
  }

  /** 复刻 Kotlin TwoDayWidget.loadTwoDayData() */
  private async loadTwoDayData(context: Context): Promise<TwoDayData> {
    const today = new Date();
    const tomorrow = plusDays(today, 1);
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);

    try {
      const table = await WidgetTableResolver.resolveCurrentTable();
      if (!table) {
        return new TwoDayData([], false, isDark, themeKey);
      }

      const week = currentWeek(table.startDate, today);
      const todayDow = dayOfWeek(today);
      const tomorrowDow = dayOfWeek(tomorrow);
      const db = SleepyDatabase.getInstance();
      if (!db) return new TwoDayData([], false, isDark, themeKey);

      const todayAll = await db.courseDao.getByTableAndDayOnce(table.id, todayDow);
      const todayCourses = todayAll.filter((c: CourseEntity) => c.inWeek(week))
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      const tomorrowAll = await db.courseDao.getByTableAndDayOnce(table.id, tomorrowDow);
      const tomorrowCourses = tomorrowAll.filter((c: CourseEntity) => c.inWeek(week))
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);

      return new TwoDayData([
        new DayData(today, todayDow, todayCourses, table.timeJson),
        new DayData(tomorrow, tomorrowDow, tomorrowCourses, table.timeJson),
      ], true, isDark, themeKey);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadTwoDayData failed: ${e}`);
      return new TwoDayData([], false, isDark, themeKey);
    }
  }

  /** 复刻 Kotlin WeekListWidget.loadWeekData() + WeekGridWidget.loadWeekData() */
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

      const daysToLoad = useVisibleDays ? visibleDays : [1, 2, 3, 4, 5, 6, 7];
      const days: DayData[] = [];
      for (const dow of daysToLoad) {
        const date = dateOfWeekDay(today, dow);
        const all = await db.courseDao.getByTableAndDayOnce(table.id, dow);
        const visible = all.filter((c: CourseEntity) => c.inWeek(week))
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
        days.push(new DayData(date, dow, visible, table.timeJson));
      }

      hilog.info(DOMAIN, TAG, `loadWeekData: table=${table.id}, week=${week}, totalCourses=${days.reduce((s, d) => s + d.courses.length, 0)}`);
      return new WeekData(days, true, isDark, themeKey, displayMode, showDate, visibleDays);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWeekData failed: ${e}`);
      return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
    }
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
        emptyPayload.loading=0; emptyPayload.hasTable=0; emptyPayload.title='无课表'; emptyPayload.courses='[]'; emptyPayload.weekCourses='[]'; emptyPayload.day1Courses='[]'; emptyPayload.day2Courses='[]'; emptyPayload.daysJson='[]'; emptyPayload.schemeJson='{}'; emptyPayload.slotsJson='[]';
        const binding = formBindingData.createFormBindingData(emptyPayload);
        await formProvider.updateForm(formId, binding);
        return;
      }

      const today = todayDayOfWeek(new Date());
      const week = currentWeek(table.startDate, new Date());
      const db = SleepyDatabase.getInstance();
      if (!db) return;

      const allCourses = await db.courseDao.getByTable(table.id);
      const inWeek = allCourses.filter((c: CourseEntity) => c.inWeek(week));

      const todayCourses = inWeek.filter((c: CourseEntity) => c.day === today)
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
      const tomorrow = today === 7 ? 1 : today + 1;
      const tomorrowCourses = inWeek.filter((c: CourseEntity) => c.day === tomorrow)
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);

      const scheme = resolveSchemePublic(AppPrefs.getThemeKey(context), AppPrefs.isDarkMode(context));

      const cards: GenericCourseCard[] = [];
      for (const c of todayCourses) { const card = new GenericCourseCard(); card.id=c.id; card.name=c.courseName; card.room=c.room || ''; card.time=courseTimeString(c.startNode,c.step,table.timeJson,c.ownTime,c.startTime,c.endTime) || c.shortNodeString(); card.color=courseColor(c.courseName,scheme); card.day=c.day; cards.push(card); }
      const weekCards: GenericCourseCard[] = [];
      for (const c of inWeek) { const card = new GenericCourseCard(); card.id=c.id; card.name=c.courseName; card.room=c.room || ''; card.time=courseTimeString(c.startNode,c.step,table.timeJson,c.ownTime,c.startTime,c.endTime) || c.shortNodeString(); card.color=courseColor(c.courseName,scheme); card.day=c.day; weekCards.push(card); }
      const tomorrowCards: GenericCourseCard[] = [];
      for (const c of tomorrowCourses) { const card = new GenericCourseCard(); card.id=c.id; card.name=c.courseName; card.room=c.room || ''; card.time=courseTimeString(c.startNode,c.step,table.timeJson,c.ownTime,c.startTime,c.endTime) || c.shortNodeString(); card.color=courseColor(c.courseName,scheme); card.day=c.day; tomorrowCards.push(card); }
      const fallback = new GenericFallbackPayload(); fallback.loading=0; fallback.hasTable=1; fallback.title=`今日课表 第${week}周`; fallback.courses=JSON.stringify(cards); fallback.weekCourses=JSON.stringify(weekCards); fallback.day1Courses=JSON.stringify(cards); fallback.day2Courses=JSON.stringify(tomorrowCards); fallback.day1Label=localizedDay(today); fallback.day2Label=localizedDay(tomorrow); fallback.week=week; fallback.schemeJson=JSON.stringify(scheme); fallback.daysJson='[]'; fallback.slotsJson='[]';
      const binding = formBindingData.createFormBindingData(fallback);
      await formProvider.updateForm(formId, binding);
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
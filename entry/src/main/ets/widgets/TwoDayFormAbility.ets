/**
 * TwoDayFormAbility — 完整翻译 TwoDayWidget.kt
 * HarmonyOS FormExtensionAbility — 两天视图小组件（今天 + 明天）
 *
 * Standalone FormAbility kept as reference implementation.
 * ScheduleWidget is the primary dispatcher (registered in module.json5).
 * To use this standalone version, register it in module.json5 + form_config.json.
 *
 * 数据加载逻辑 1:1 保留 Kotlin TwoDayWidget.loadTwoDayData()
 */

import { formBindingData, FormExtensionAbility, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CourseEntity, DEFAULT_TIME_JSON, courseTimeString } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import {
  DayData, TwoDayData, WidgetScheme,
  AppPrefs, resolveSchemePublic, courseColor,
  todayDayOfWeek, currentWeek,
  parseDate, formatDate, plusDays, dayOfWeek,
  STR, initStr, widgetCourseTimeText,
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';
import { weekLaneRows } from '../components/ConflictLayout';

const TAG = 'TwoDayFormAbility';
const DOMAIN = 0x0001;

export default class TwoDayFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, TAG, 'onAddForm');
    initStr(this.context);
    const context = this.context;
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);
    const empty = new TwoDayData([], false, isDark, themeKey);
    const fd = empty.toFormData();
    fd['loading'] = 1;
    return formBindingData.createFormBindingData(fd);
  }

  async onUpdateForm(formId: string): Promise<void> {
    hilog.info(DOMAIN, TAG, `onUpdateForm: ${formId}`);
    try {
      initStr(this.context);
      const data = await this.loadTwoDayData(this.context);
      const scheme = resolveSchemePublic(data.themeKey, data.isDark);

      const daysJson = data.days.map(d => ({
        'isToday': d.isToday ? 1 : 0,
        'isTomorrow': d.isTomorrow ? 1 : 0,
        'dayName': d.dayName,
        'dayLabel': d.dayLabel,
        'title': d.isToday ? STR.today_today : (d.isTomorrow ? STR.tomorrow : d.dayName),
        'courseCount': d.courses.length,
        'courses': d.courses.map(c => ({
          'id': c.id,
          'courseName': c.courseName,
          'room': c.room || '',
          'startNode': c.startNode,
          'step': c.step,
          'timeStr': widgetCourseTimeText(c, d.timeJson),
          'bgColor': courseColor(c.courseName, scheme),
        })),
        'rows': weekLaneRows(d.courses, d.timeJson).map(row => ({
          'ids': row.courses.map(c => c.id),
          'lanes': row.courses.map(c => row.laneCount > 1 ? (row.laneOf.get(c.id) ?? 0) : 0),
          'laneCount': row.laneCount,
        })),
      }));

      const formData: Record<string, Object> = {
        'loading': 0,
        'hasTable': data.hasTable ? 1 : 0,
        'isDark': data.isDark ? 1 : 0,
        'daysJson': JSON.stringify(daysJson),
        'schemeJson': JSON.stringify(scheme),
      };

      const binding = formBindingData.createFormBindingData(formData);
      await formProvider.updateForm(formId, binding);
      hilog.info(DOMAIN, TAG, `updated: days=${data.days.length}, hasTable=${data.hasTable}`);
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

  /**
   * 加载今明两天数据。
   * 完全复刻 Kotlin TwoDayWidget.loadTwoDayData()
   */
  private async loadTwoDayData(context: Object): Promise<TwoDayData> {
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
}

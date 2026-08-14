/**
 * WeekListFormAbility — 完整翻译 WeekListWidget.kt
 * HarmonyOS FormExtensionAbility — 周视图小组件（7 列胶囊列表样式）
 *
 * Standalone FormAbility kept as reference implementation.
 * ScheduleWidget is the primary dispatcher (registered in module.json5).
 *
 * v2: 读取 displayMode / showDate / visibleDays 配置，对齐 WeekGridFormAbility
 * 数据加载逻辑 1:1 保留 Kotlin WeekListWidget.loadWeekData()
 */

import { formBindingData, FormExtensionAbility, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CourseEntity, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import {
  DayData, WeekData, WidgetScheme,
  AppPrefs, resolveSchemePublic,
  todayDayOfWeek, currentWeek, dateOfWeekDay,
  parseDate, formatDate, dayOfWeek,
  STR,
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';

const TAG = 'WeekListFormAbility';
const DOMAIN = 0x0001;

export default class WeekListFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, TAG, 'onAddForm');
    const context = this.context;
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);
    const displayMode = AppPrefs.getDisplayMode(context);
    const showDate = AppPrefs.isShowDate(context);
    const visibleDays = AppPrefs.getVisibleDays(context);
    const empty = new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
    const fd = empty.toFormData();
    fd['loading'] = 1;
    return formBindingData.createFormBindingData(fd);
  }

  async onUpdateForm(formId: string): Promise<void> {
    hilog.info(DOMAIN, TAG, `onUpdateForm: ${formId}`);
    try {
      const data = await this.loadWeekData(this.context);
      const scheme = resolveSchemePublic(data.themeKey, data.isDark);
      const todayDow = todayDayOfWeek(new Date());
      const dayLabels = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
        STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];

      const daysJson = data.days.map(d => ({
        'dayOfWeek': d.dayOfWeek,
        'dayLabel': dayLabels[d.dayOfWeek],
        'isToday': d.dayOfWeek === todayDow ? 1 : 0,
        'courseCount': d.courses.length,
        'coursesJson': JSON.stringify(d.courses.map(c => ({
          'id': c.id,
          'courseName': c.courseName,
          'room': c.room || '',
          'startNode': c.startNode,
          'step': c.step,
        }))),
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

      const totalCourses = data.days.reduce((s, d) => s + d.courses.length, 0);
      const perDay = data.days.map(d => `${d.dayOfWeek}:${d.courses.length}`).join(',');
      hilog.info(DOMAIN, TAG, `updated: hasTable=${data.hasTable}, days=${data.days.length}, courses=${totalCourses}, perDay=${perDay}`);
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
   * 加载周数据。
   * 完全复刻 Kotlin WeekListWidget.loadWeekData()
   * v2: 使用 visibleDays 过滤显示的天数，对齐 WeekGridFormAbility
   */
  async loadWeekData(context: Object): Promise<WeekData> {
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

      const days: DayData[] = [];
      for (const dow of visibleDays) {
        const date = dateOfWeekDay(today, dow);
        const all = await db.courseDao.getByTableAndDayOnce(table.id, dow);
        const visible = all.filter((c: CourseEntity) => c.inWeek(week))
          .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
        days.push(new DayData(date, dow, visible, table.timeJson));
      }

      hilog.info(DOMAIN, TAG, `loadWeekData: table=${table.id}, week=${week}, totalCourses=${days.reduce((s, d) => s + d.courses.length, 0)}, visibleDays=${visibleDays}`);
      return new WeekData(days, true, isDark, themeKey, displayMode, showDate, visibleDays);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWeekData failed: ${e}`);
      return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
    }
  }
}
/**
 * TodayFormAbility — 完整翻译 TodayWidget.kt
 * HarmonyOS FormExtensionAbility — 今日课程小组件
 *
 * This is a standalone FormAbility for the Today card.
 * To use it, register it in module.json5 as a separate extensionAbility
 * and update form_config.json to point to it.
 *
 * It is kept as a reference implementation alongside ScheduleWidget.
 *
 * 数据加载逻辑 1:1 保留 Kotlin TodayWidget.loadWidgetData():
 * 1. WidgetTableResolver 找当前课表
 * 2. currentWeek 算当前周次
 * 3. 拉今天 day-of-week 的所有课程
 * 4. 过滤掉不在当前周次的
 * 5. 按节次排序
 * 6. 读 AppPrefs 深色模式/主题 → 喂给小组件配色
 */

import { formBindingData, FormExtensionAbility, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CourseEntity, DEFAULT_TIME_JSON, courseTimeString } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import {
  WidgetData, WidgetScheme, AppPrefs,
  resolveSchemePublic, courseColor, localizedDay,
  todayDate, parseDate, dayOfWeek, todayDayOfWeek,
  currentWeek, STR, formatDate, initStr, widgetNodeText,
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';

const TAG = 'TodayFormAbility';
const DOMAIN = 0x0001;

export default class TodayFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, TAG, 'onAddForm');
    initStr(this.context);
    const context = this.context;
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);
    const emptyData = new WidgetData(
      todayDate(), [], DEFAULT_TIME_JSON, false, isDark, themeKey
    );
    const formData = emptyData.toFormData();
    formData['loading'] = 1;
    return formBindingData.createFormBindingData(formData);
  }

  async onUpdateForm(formId: string): Promise<void> {
    hilog.info(DOMAIN, TAG, `onUpdateForm: ${formId}`);
    try {
      initStr(this.context);
      const data = await this.loadWidgetData(this.context);
      const scheme = resolveSchemePublic(data.themeKey, data.isDark);

      const coursesJson = data.courses.map(c => ({
        'id': c.id,
        'courseName': c.courseName,
        'room': c.room || '',
        'startNode': c.startNode,
        'step': c.step,
        'startTime': c.startTime || '',
        'endTime': c.endTime || '',
        'ownTime': c.ownTime ? 1 : 0,
        'timeStr': courseTimeString(c.startNode, c.step, data.timeJson, c.ownTime, c.startTime, c.endTime)
          || widgetNodeText(c.startNode),
        'bgColor': courseColor(c.courseName, scheme),
      }));

      const formData: Record<string, Object> = {
        'loading': 0,
        'date': data.date,
        'dayName': data.dayName,
        'dateLabel': data.dateLabel,
        'hasTable': data.hasTable ? 1 : 0,
        'isDark': data.isDark ? 1 : 0,
        'themeKey': data.themeKey,
        'coursesJson': JSON.stringify(coursesJson),
        'timeJson': data.timeJson,
        // Individual scheme props (TodayCard compatibility)
        'schemeBg': scheme.bg,
        'schemePrimary': scheme.primary,
        'schemeOnSurface': scheme.onSurface,
        'schemeOnSurfaceVariant': scheme.onSurfaceVariant,
        'schemePrimaryContainer': scheme.primaryContainer,
        'schemeOnPrimaryContainer': scheme.onPrimaryContainer,
        'schemeSurfaceContainer': scheme.surfaceContainer,
        'schemeSurfaceVariant': scheme.surfaceVariant,
        'schemeJson': JSON.stringify(scheme),
      };

      const binding = formBindingData.createFormBindingData(formData);
      await formProvider.updateForm(formId, binding);
      hilog.info(DOMAIN, TAG, `form updated: hasTable=${data.hasTable}, courses=${data.courses.length}`);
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
   * 拉数据组装 WidgetData。
   * 完全复刻 Kotlin TodayWidget.loadWidgetData()。
   */
  private async loadWidgetData(context: Object): Promise<WidgetData> {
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
}
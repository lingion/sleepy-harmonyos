/**
 * WeekGridFormAbility — 完整翻译 WeekGridWidget.kt + WeekGridWidgetProvider.kt
 * HarmonyOS FormExtensionAbility — 周视图小组件（网格样式）
 *
 * v2 关键：
 * — 读 widget 实际尺寸动态算 perNodeHeight
 * — 跨节课程按 step 合并
 * — Canvas 渲染到 PixelMap 用于 Image 组件展示
 */

import { formBindingData, FormExtensionAbility, formProvider, formInfo } from '@kit.FormKit';
import { Want, Context } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CourseEntity, TimeTableEntity, DEFAULT_TIME_JSON, parseNodes } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import {
  DayData, WeekData, WidgetScheme, AppPrefs,
  resolveSchemePublic, courseColor, courseColorArgb,
  todayDayOfWeek, currentWeek, dateOfWeekDay,
  localizedDay, shortDate, STR,
} from './WidgetData';
import { WidgetTableResolver } from './WidgetTableResolver';
import { isVertPunctReplace } from '../utils/AppPrefs';
import { isGridShowSeparators, isGridLongBreakSpacing } from '../utils/ScheduleDisplayPrefs';
import { MealBreakDetector } from '../utils/MealBreakDetector';

const TAG = 'WeekGridFormAbility';
const DOMAIN = 0x0001;

// overrideSizeDp 占位 — 原 Kotlin WeekGridWidget.overrideSizeDp
let overrideWidthDp: number | null = null;
let overrideHeightDp: number | null = null;

export function setOverrideSize(wDp: number, hDp: number): void {
  overrideWidthDp = wDp;
  overrideHeightDp = hDp;
}

export default class WeekGridFormAbility extends FormExtensionAbility {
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
      const context = this.context;

      // 获取 form 信息（尺寸等）
      let formInfoData: formInfo.FormInfo | null = null;
      try {
        const forms = await formProvider.getFormsInfo();
        formInfoData = forms.find(f => f.formId === formId) || null;
      } catch (e) { console.error('WeekGridFormAbility: getFormsInfo failed', e); }

      const data = await this.loadWeekData(context, formInfoData);
      const formData = this.buildFormData(context, data, formInfoData);
      formData['loading'] = 0;

      const binding = formBindingData.createFormBindingData(formData);
      await formProvider.updateForm(formId, binding);

      const totalCourses = data.days.reduce((s, d) => s + d.courses.length, 0);
      hilog.info(DOMAIN, TAG, `updated: hasTable=${data.hasTable}, courses=${totalCourses}`);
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
   * 完全复刻 Kotlin WeekGridWidget.loadWeekData() + WeekGridWidgetProvider.loadWeekData()
   */
  async loadWeekData(context: Object, formInfoData: formInfo.FormInfo | null): Promise<WeekData> {
    const today = new Date();
    const isDark = AppPrefs.isDarkMode(context);
    const themeKey = AppPrefs.getThemeKey(context);
    const displayMode = AppPrefs.getDisplayMode(context);
    const showDate = AppPrefs.isShowDate(context);
    const visibleDays = AppPrefs.getVisibleDays(context);

    try {
      const table = await WidgetTableResolver.resolveCurrentTable();
      if (!table) {
        hilog.warn(DOMAIN, TAG, 'loadWeekData: no table');
        return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
      }

      const week = currentWeek(table.startDate, today);
      const db = SleepyDatabase.getInstance();
      if (!db) {
        return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
      }

      const days: DayData[] = [];
      for (const dow of visibleDays) {
        const date = dateOfWeekDay(today, dow);
        const all = await db.courseDao.getByTableAndDayOnce(table.id, dow);
        const visible = all.filter(c => c.inWeek(week)).sort((a, b) => a.startNode - b.startNode);
        days.push(new DayData(date, dow, visible, table.timeJson));
      }

      hilog.info(DOMAIN, TAG, `loadWeekData: table=${table.id}, week=${week}, totalCourses=${days.reduce((s, d) => s + d.courses.length, 0)}, visibleDays=${visibleDays}`);
      return new WeekData(days, true, isDark, themeKey, displayMode, showDate, visibleDays);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `loadWeekData failed: ${e}`);
      return new WeekData([], false, isDark, themeKey, displayMode, showDate, visibleDays);
    }
  }

  /**
   * 构建 formBindingData。
   * 原 Kotlin: renderWidget → renderBitmap → RemoteViews.setImageViewBitmap
   *
   * HarmonyOS Form Kit: 将课程数据序列化为 JSON，卡片端用 ArkUI 布局渲染。
   * 对于需要精确 Canvas 渲染的网格，在 FormAbility 端渲染 PixelMap 传给 Image。
   */
  private buildFormData(context: Context, data: WeekData, formInfoData: formInfo.FormInfo | null): Record<string, Object> {
    const scheme = resolveSchemePublic(data.themeKey, data.isDark);
    const todayDow = new Date().getDay() || 7; // JS: Sun=0 → 7

    // 确定 widget 尺寸
    let wDp = overrideWidthDp || 320;
    let hDp = overrideHeightDp || 280;
    if (formInfoData) {
      // HarmonyOS formInfo 提供预览尺寸
      wDp = (formInfoData as Record<string, Object>)['previewWidth'] as number || wDp;
      hDp = (formInfoData as Record<string, Object>)['previewHeight'] as number || hDp;
    }

    // 计算 maxNode
    const rawMaxNode = data.days.reduce((max, d) => {
      const dayMax = d.courses.reduce((m, c) => Math.max(m, c.startNode + c.step - 1), 0);
      return Math.max(max, dayMax);
    }, 0);
    const maxNode = Math.max(rawMaxNode, 1);

    // 时间槽
    const timeJson = data.days.length > 0 ? data.days[0].timeJson : DEFAULT_TIME_JSON;
    const allSlots = parseTimeSlots(timeJson);
    const slots = allSlots.slice(0, maxNode);

    // ── 分隔线层参数 (Android #159 widget 口径, commit 0440e106d) ──
    // showSeparators 门控画线层; longBreakSpacing 门控长课间行集合, 两个独立开关。
    const showSeparators: boolean = isGridShowSeparators(context);
    const longBreakSpacing: boolean = isGridLongBreakSpacing(context);
    // displayedNodeEnds = 显示行节号: 逐节行 nodeEnd 与 node 相同, 等价 Android slots.map { it.nodeEnd }
    const displayedNodeEnds: number[] = [];
    for (let i = 0; i < slots.length; i++) { displayedNodeEnds.push(slots[i].node); }
    let mealRows: number[] = [];
    if (longBreakSpacing) {
      const allCourses: CourseEntity[] = [];
      for (const d of data.days) {
        for (const c of d.courses) { allCourses.push(c); }
      }
      mealRows = [];
      MealBreakDetector.detectDisplayRowIndexes(timeJson, allCourses, displayedNodeEnds)
        .forEach((v: number) => { mealRows.push(v); });
      mealRows.sort((a: number, b: number) => a - b);
    }

    // 布局参数
    const outerPad = 6;
    const headerH = 56;
    const timeW = 40;
    const gapH = 1.5;
    const gapW = 2.5;
    const sortedDays = data.visibleDays.sort((a, b) => a - b);
    const dayCount = Math.min(Math.max(sortedDays.length, 1), 7);

    const bodyW = wDp - outerPad * 2;
    // bodyH 地板 20dp — Android weekGridBodyGeomPx 口径
    const bodyH = Math.max(hDp - outerPad * 2 - headerH, 20);
    const totalGapW = gapW * (dayCount + 1);
    const dayW = Math.max((bodyW - timeW - totalGapW) / dayCount, 10);
    const totalGapH = gapH * (maxNode + 1);
    const slotH = Math.max((bodyH - totalGapH) / maxNode, 3);

    // 每节高度 — 原 Kotlin computePerNodeHeight
    const perNodeHeight = Math.max((hDp - 30 - 12) / maxNode, 40);

    // 构建天数据
    const sortedDayData = sortedDays.map(dow => {
      const dayData = data.days.find(d => d.dayOfWeek === dow);
      const isToday = dow === todayDow;
      return {
        'dow': dow,
        'isToday': isToday ? 1 : 0,
        'dayName': localizedDay(dow),
        'dateStr': data.showDate && dayData ? shortDate(dayData.date) : '',
        'courseCount': dayData?.courses.length || 0,
        'coursesJson': JSON.stringify((dayData?.courses || []).map(c => ({
          'id': c.id,
          'courseName': c.courseName,
          'alias': c.alias ?? '',
          'room': c.room,
          'startNode': c.startNode,
          'step': c.step,
          'bgColor': courseColor(c.courseName, scheme),
          'isDarkOn': isDarkOnColor(courseColor(c.courseName, scheme)) ? 1 : 0,
        }))),
      };
    });

    // 时间槽数据
    const slotsJson = slots.map((s, i) => ({
      'node': s.node,
      'start': s.start,
      'period': i + 1,
    }));

    return {
      'hasTable': data.hasTable ? 1 : 0,
      'isDark': data.isDark ? 1 : 0,
      'maxNode': maxNode,
      'dayCount': dayCount,
      'wDp': wDp,
      'hDp': hDp,
      'dayW': dayW,
      'slotH': slotH,
      'perNodeHeight': perNodeHeight,
      'headerH': headerH,
      'timeW': timeW,
      'outerPad': outerPad,
      'schemeJson': JSON.stringify(scheme),
      'daysJson': JSON.stringify(sortedDayData),
      'slotsJson': JSON.stringify(slotsJson),
      'useAlias': AppPrefs.isWidgetUseAlias(context) ? 1 : 0,
      'vertPunct': isVertPunctReplace(context) ? 1 : 0,
      'showSeparators': showSeparators ? 1 : 0,
      'gapH': gapH,
      'gapW': gapW,
      'mealRowsJson': JSON.stringify(mealRows),
      // 长课间薄带厚度: Android 24dp×density×fontScale; 卡片上下文无 fontScale 通道, 按 24 恒值
      'mealGapExtra': 24,
    };
  }
}

// ═══════════ parseTimeSlots ═══════════
function parseTimeSlots(timeJson: string): Array<{ node: number; start: string; end: string }> {
  try {
    const arr = JSON.parse(timeJson) as Array<{ node: number; start: string; end: string }>;
    return arr.sort((a, b) => a.node - b.node);
  } catch (e) {
    console.error('WeekGridFormAbility: parseTimeSlots failed', e);
    // 默认 12 节
    return [
      { node: 1, start: '08:00', end: '08:45' },
      { node: 2, start: '08:55', end: '09:40' },
      { node: 3, start: '10:00', end: '10:45' },
      { node: 4, start: '10:55', end: '11:40' },
      { node: 5, start: '14:00', end: '14:45' },
      { node: 6, start: '14:55', end: '15:40' },
      { node: 7, start: '16:00', end: '16:45' },
      { node: 8, start: '16:55', end: '17:40' },
      { node: 9, start: '19:00', end: '19:45' },
      { node: 10, start: '19:55', end: '20:40' },
      { node: 11, start: '20:50', end: '21:35' },
      { node: 12, start: '21:45', end: '22:30' },
    ];
  }
}

/** 判断背景色是否为暗色（用于文字颜色选择） */
function isDarkOnColor(hexColor: string): boolean {
  const cleaned = hexColor.replace(/^#/, '');
  const offset = cleaned.length >= 8 ? 2 : 0;
  const r = parseInt(cleaned.slice(offset, offset + 2), 16);
  const g = parseInt(cleaned.slice(offset + 2, offset + 4), 16);
  const b = parseInt(cleaned.slice(offset + 4, offset + 6), 16);
  if (isNaN(r) || isNaN(g) || isNaN(b)) {
    console.warn(`WeekGridFormAbility: isDarkOnColor NaN parsing "${hexColor}"`);
    return false; // default to light background
  }
  return (0.299 * r + 0.587 * g + 0.114 * b) / 255 < 0.55;
}
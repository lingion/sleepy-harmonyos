/**
 * Widget Data Models — rewritten from Kotlin WidgetContent.kt (884L)
 * All data classes, color scheme, course color rules, date utilities.
 * 1:1 preserves original Kotlin logic.
 *
 * Original Kotlin files:
 *   WidgetContent.kt — WidgetData, DayData, WeekData, TwoDayData, WidgetScheme,
 *                       courseColor(), resolveSchemePublic(), parseColor()
 *   TodayWidget.kt / WeekListWidget.kt / WeekGridWidget.kt / TwoDayWidget.kt
 *
 * Theme system: imports real ThemePresets + CoursePalette from theme/.
 * No stub classes — resolveSchemePublic() returns actual user-selected colors.
 */

import { CourseEntity, DEFAULT_TIME_JSON, courseTimeString, parseNodes } from '../model/ScheduleData';
import { THEME_PRESETS, ThemePreset, KEY_DEFAULT } from '../theme/ThemePresets';
import {
  WakeUpColorScheme, LightCoursePalette, DarkCoursePalette, CoursePalette
} from '../theme/Theme';
import { Context } from '@kit.AbilityKit';
import {
  isDarkMode, getThemeKey, getDisplayMode, isShowDate, getVisibleDays,
  isReminderEnabled, isDailyReminderEnabled, isBeforeClassEnabled,
  getDailyReminderTime, getBeforeClassMinutes
} from '../utils/AppPrefs';

export class WidgetContext { id: string = ''; }
export interface TimeSlotData { node: number; start: string; end: string; }
export class CourseJsonData {
  id: number = 0; courseName: string = ''; room: string = ''; startNode: number = 0; step: number = 0;
  startTime: string = ''; endTime: string = ''; ownTime: number = 0; timeStr: string = ''; bgColor: string = '';
  constructor() { this.id=0; this.courseName=''; this.room=''; this.startNode=0; this.step=0; this.startTime=''; this.endTime=''; this.ownTime=0; this.timeStr=''; this.bgColor=''; }
}
export class SchemeJsonDataModel {
  bg: string = ''; primary: string = ''; onSurface: string = ''; onSurfaceVariant: string = '';
  primaryContainer: string = ''; onPrimaryContainer: string = ''; surfaceContainer: string = ''; surfaceVariant: string = '';
}
export class WeekDayJsonData {
  dayOfWeek: number = 0; dayLabel: string = ''; isToday: number = 0; courseCount: number = 0; coursesJson: string = '';
  constructor(dayOfWeek: number, dayLabel: string, isToday: number, courseCount: number, coursesJson: string) { this.dayOfWeek=dayOfWeek; this.dayLabel=dayLabel; this.isToday=isToday; this.courseCount=courseCount; this.coursesJson=coursesJson; }
}
export class WidgetBindingData {
  date: string = ''; dayName: string = ''; dateLabel: string = ''; hasTable: number = 0; isDark: number = 0;
  themeKey: string = ''; coursesJson: string = ''; timeJson: string = ''; daysJson: string = ''; schemeJson: string = '';
  scheme: SchemeJsonDataModel = new SchemeJsonDataModel();
}

// String resources (mapping original R.string values)
// ═══════════════════════════════════════════════════════
export class StringResources {
  today_today: string = ''; today_no_course: string = ''; today_rest: string = ''; today_text: string = ''; tomorrow: string = ''; no_course: string = ''; widget_create_schedule: string = ''; widget_open_sleepy: string = ''; widget_scroll_hint: string = ''; widget_twoday_label: string = ''; section_single: string = ''; n_courses: string = ''; course_node_format: string = ''; day_short_1: string = ''; day_short_2: string = ''; day_short_3: string = ''; day_short_4: string = ''; day_short_5: string = ''; day_short_6: string = ''; day_short_7: string = ''; notif_channel_daily: string = ''; notif_channel_daily_desc: string = ''; notif_channel_before_class: string = ''; notif_channel_before_class_desc: string = ''; notif_daily_title_no_course: string = ''; notif_daily_text_no_course: string = ''; notif_daily_title: string = ''; notif_daily_text_first: string = ''; notif_before_class_title: string = ''; notif_before_class_text: string = ''; notif_room_unknown: string = '';
  constructor() { this.today_today='今天'; this.today_no_course='今天没有课'; this.today_rest='好好休息吧'; this.today_text='今天'; this.tomorrow='明天'; this.no_course='无课'; this.widget_create_schedule='请先创建课表'; this.widget_open_sleepy='打开 Sleepy 创建课表'; this.widget_scroll_hint='上下滑动查看更多课程'; this.widget_twoday_label='今明两天'; this.section_single='第%s节'; this.n_courses='%d门'; this.course_node_format='第%d节'; this.day_short_1='周一'; this.day_short_2='周二'; this.day_short_3='周三'; this.day_short_4='周四'; this.day_short_5='周五'; this.day_short_6='周六'; this.day_short_7='周日'; this.notif_channel_daily='课程提醒'; this.notif_channel_daily_desc='每日课程摘要提醒'; this.notif_channel_before_class='课前提醒'; this.notif_channel_before_class_desc='每节课前提醒'; this.notif_daily_title_no_course='今日 %d 号 今日无课'; this.notif_daily_text_no_course='好好休息吧'; this.notif_daily_title='今日 %d 号 您有 %d 节课'; this.notif_daily_text_first='第一节课 %s 于 %s 在 %s 上课'; this.notif_before_class_title='课程提醒'; this.notif_before_class_text='下节课 %s 于 %s 在 %s 上课'; this.notif_room_unknown='未知教室'; }
}

export const STR: StringResources = new StringResources();

// ═══════════════════════════════════════════════════════
// Date utilities — 1:1 from Kotlin DateUtils
// ═══════════════════════════════════════════════════════

/** 获取当前日期 (ISO yyyy-MM-dd) */
export function todayDate(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

/** 获取日期对象的星期几 (1=周一 ... 7=周日, ISO) */
export function dayOfWeek(date: Date): number {
  // JS: 0=Sun → 7, 1=Mon → 1, ..., 6=Sat → 6
  const d = date.getDay();
  return d === 0 ? 7 : d;
}

/** 解析 yyyy-MM-dd 为 Date */
export function parseDate(str: string): Date {
  const parts: string[] = str.split('-');
  const y: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  const d: number = Number(parts[2]);
  if (isNaN(y) || isNaN(m) || isNaN(d)) {
    console.error(`WidgetData: parseDate got NaN from "${str}"`);
    return new Date(0); // epoch fallback
  }
  return new Date(y, m - 1, d);
}

/** 日期加 N 天 */
export function plusDays(date: Date, n: number): Date {
  const d = new Date(date);
  d.setDate(d.getDate() + n);
  return d;
}

/** 日期格式化 yyyy-MM-dd */
export function formatDate(date: Date): string {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}

/** 短日期: M/d — 复刻 Kotlin DateUtils.shortDate */
export function shortDate(date: Date): string {
  return `${date.getMonth() + 1}/${date.getDate()}`;
}

/** 本地化星期名 — 复刻 Kotlin DateUtils.localizedDay */
export function localizedDay(dow: number): string {
  const labels: string[] = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return labels[dow] || '';
}

/** 当前周次 — 复刻 Kotlin DateUtils.currentWeek */
export function currentWeek(startDateStr: string, today: Date): number {
  const start = parseDate(startDateStr);
  const diffMs = today.getTime() - start.getTime();
  const diffDays = Math.floor(diffMs / (1000 * 60 * 60 * 24));
  return Math.floor(diffDays / 7) + 1;
}

/** 给定周的某一天日期 — 复刻 Kotlin DateUtils.dateOfWeekDay */
export function dateOfWeekDay(today: Date, targetDow: number): Date {
  const currentDow = dayOfWeek(today);
  const diff = targetDow - currentDow;
  return plusDays(today, diff);
}

/** todayDayOfWeek — 复刻 Kotlin DateUtils.todayDayOfWeek */
export function todayDayOfWeek(date: Date): number {
  return dayOfWeek(date);
}

// ═══════════════════════════════════════════════════════
// AppPrefs — runtime context wrapper
// Reads from AppPrefs persistence; defaults shown are for
// the case where no prefs are set (first launch / unit tests).
// ═══════════════════════════════════════════════════════
export class AppPrefs {
  static isDarkMode(context: Context): boolean { return isDarkMode(context); }
  static getThemeKey(context: Context): string { return getThemeKey(context); }
  static getDisplayMode(context: Context): string { return getDisplayMode(context); }
  static isShowDate(context: Context): boolean { return isShowDate(context); }
  static getVisibleDays(context: Context): number[] { return Array.from(getVisibleDays(context)); }
  static isReminderEnabled(context: Context): boolean { return isReminderEnabled(context); }
  static isDailyReminderEnabled(context: Context): boolean { return isDailyReminderEnabled(context); }
  static isBeforeClassEnabled(context: Context): boolean { return isBeforeClassEnabled(context); }
  static getDailyReminderTime(context: Context): string { return getDailyReminderTime(context); }
  static getBeforeClassMinutes(context: Context): number { return getBeforeClassMinutes(context); }
}

// ═══════════════════════════════════════════════════════
// WidgetScheme — 4-tuple color scheme
// 1:1 from Kotlin WidgetContent.WidgetScheme
// surface / primary / onSurface / onSurfaceVariant +
// 9 course colors derived from theme container colors
// ═══════════════════════════════════════════════════════
export class WidgetScheme {
  bg: string = '#FDFCFF';
  surface: string = '#FFFFFBFE';
  primary: string = '#6750A4';
  primaryContainer: string = '#EADDFF';
  onPrimaryContainer: string = '#1C1B1F';
  onSurface: string = '#1C1B1F';
  onSurfaceVariant: string = '#79747E';
  surfaceContainer: string = '#F3EDF7';
  surfaceVariant: string = '#E7E0EC';
  isDark: boolean = false;
  // Course colors — derived from theme container colors
  coursePrimary: string = '#FFEADDFF';
  courseSecondary: string = '#FFE8DEF8';
  courseTertiary: string = '#FFFFD8E4';
  courseEnglish: string = '#FFD8F2FF';
  courseMilitary: string = '#FFE7F3DC';
  coursePhysics: string = '#FFFFE7C7';
  courseHistory: string = '#FFF7D9D9';
  coursePsychology: string = '#FFE6DDFB';
  coursePractice: string = '#FFD7F0E8';
}

/**
 * Derive widget color scheme from themeKey + isDark.
 * 1:1 from Kotlin resolveSchemePublic().
 *
 * Uses real ThemePresets (from theme/ThemePresets.ets) for the
 * M3 surface/primary/onSurface colors, and LightCoursePalette /
 * DarkCoursePalette for course colors (global, not per-theme).
 */
export function resolveSchemePublic(themeKey: string, isDark: boolean): WidgetScheme {
  const preset: ThemePreset = THEME_PRESETS.byKey(themeKey);
  const s = isDark ? preset.dark : preset.light;
  const palette = isDark ? DarkCoursePalette : LightCoursePalette;
  const result: WidgetScheme = new WidgetScheme();
  result.bg = s.surface;
  result.surface = s.surface;
  result.primary = s.primary;
  result.primaryContainer = s.primaryContainer;
  result.onPrimaryContainer = s.onPrimaryContainer;
  result.onSurface = s.onSurface;
  result.onSurfaceVariant = s.onSurfaceVariant;
  result.surfaceContainer = s.surfaceContainer;
  result.surfaceVariant = s.surfaceVariant;
  result.isDark = isDark;
  result.coursePrimary = palette.primary;
  result.courseSecondary = palette.secondary;
  result.courseTertiary = palette.tertiary;
  result.courseEnglish = palette.english;
  result.courseMilitary = palette.military;
  result.coursePhysics = palette.physics;
  result.courseHistory = palette.history;
  result.coursePsychology = palette.psychology;
  result.coursePractice = palette.practice;
  return result;
  /* return {
    bg: s.surface,
    surface: s.surface,
    primary: s.primary,
    primaryContainer: s.primaryContainer,
    onPrimaryContainer: s.onPrimaryContainer,
    onSurface: s.onSurface,
    onSurfaceVariant: s.onSurfaceVariant,
    surfaceContainer: s.surfaceContainer,
    surfaceVariant: s.surfaceVariant,
    isDark: isDark,
    coursePrimary: palette.primary,
    courseSecondary: palette.secondary,
    courseTertiary: palette.tertiary,
    courseEnglish: palette.english,
    courseMilitary: palette.military,
    coursePhysics: palette.physics,
    courseHistory: palette.history,
    coursePsychology: palette.psychology,
    coursePractice: palette.practice,
  } as WidgetScheme; */
}

// ═══════════════════════════════════════════════════════
// Course color rules — 1:1 from Kotlin courseRules / courseColor
// ═══════════════════════════════════════════════════════
export const courseRules: Array<[(name: string) => boolean, (s: WidgetScheme) => string]> = [
  [(s: string) => s.includes('英语'), (s) => s.courseEnglish],
  [(s: string) => s.includes('军事') || s.includes('国防'), (s) => s.courseMilitary],
  [(s: string) => s.includes('物理'), (s) => s.coursePhysics],
  [(s: string) => s.includes('历史') || s.includes('史纲') || s.includes('近代史'), (s) => s.courseHistory],
  [(s: string) => s.includes('心理'), (s) => s.coursePsychology],
  [(s: string) => s.includes('实践') || s.includes('实习') || s.includes('实验'), (s) => s.coursePractice],
  [(s: string) => s.includes('高数') || s.includes('数学') || s.includes('电路'), (s) => s.coursePrimary],
  [(s: string) => s.includes('思政') || s.includes('马原') || s.includes('毛概') || s.includes('形势'), (s) => s.courseTertiary],
];

export const hashPalette: Array<(s: WidgetScheme) => string> = [
  (s) => s.coursePrimary,
  (s) => s.courseSecondary,
  (s) => s.courseTertiary,
  (s) => s.courseEnglish,
  (s) => s.coursePhysics,
  (s) => s.coursePsychology,
];

/**
 * Match course name to color using keyword rules → hash fallback.
 * 1:1 from Kotlin courseColor(name, scheme).
 */
export function courseColor(name: string, scheme: WidgetScheme): string {
  for (let i = 0; i < courseRules.length; i++) {
    const rule = courseRules[i];
    if (rule[0](name)) return rule[1](scheme);
  }
  let hash = 0;
  for (let i = 0; i < name.length; i++) {
    hash = ((hash << 5) - hash) + name.charCodeAt(i);
    hash |= 0; // convert to 32-bit int
  }
  const idx: number = ((hash & 0x7FFFFFFF) >>> 0) % hashPalette.length;
  return hashPalette[idx](scheme);
}

/** Integer-color variant — for Canvas rendering (WeekGrid bitmap path). */
export function courseColorArgb(name: string, palette: Record<string, number>, hashKeys: string[]): number {
  const rulesMap: Record<string, string> = {
    '英语': 'english', '军事': 'military', '国防': 'military',
    '物理': 'physics', '历史': 'history', '史纲': 'history', '近代史': 'history',
    '心理': 'psychology', '实践': 'practice', '实习': 'practice', '实验': 'practice',
    '高数': 'primary', '数学': 'primary', '电路': 'primary',
    '思政': 'tertiary', '马原': 'tertiary', '毛概': 'tertiary', '形势': 'tertiary',
  };
  const keywords: string[] = Object.keys(rulesMap);
  for (let i = 0; i < keywords.length; i++) {
    const kw: string = keywords[i];
    const key: string = rulesMap[kw];
    if (name.includes(kw)) return palette[key];
  }
  let hash = 0;
  for (let i = 0; i < name.length; i++) {
    hash = ((hash << 5) - hash) + name.charCodeAt(i);
    hash |= 0;
  }
  const k = hashKeys[((hash & 0x7FFFFFFF) >>> 0) % hashKeys.length];
  return palette[k];
}

/**
 * Check if a hex background color is "dark" — use white text.
 * Used by WeekGrid card to decide text color on course blocks.
 */
export function isDarkOnColor(hexColor: string): boolean {
  const cleaned = hexColor.replace(/^#/, '');
  // Extract RGB from either 6-char or 8-char (ARGB) format
  const offset = cleaned.length >= 8 ? 2 : 0;
  const r = parseInt(cleaned.slice(offset, offset + 2), 16);
  const g = parseInt(cleaned.slice(offset + 2, offset + 4), 16);
  const b = parseInt(cleaned.slice(offset + 4, offset + 6), 16);
  if (isNaN(r) || isNaN(g) || isNaN(b)) {
    console.warn(`WidgetData: isDarkOnColor NaN parsing "${hexColor}"`);
    return false; // default to light background
  }
  return (0.299 * r + 0.587 * g + 0.114 * b) / 255 < 0.55;
}

// ═══════════════════════════════════════════════════════
// parseColor — #AARRGGBB / #RRGGBB → CSS hex string
// 1:1 from Kotlin private parseColor()
// ═══════════════════════════════════════════════════════
export function parseColor(hex: string): string {
  const cleaned = hex.replace(/^#/, '').replace(/^0x/, '');
  try {
    if (cleaned.length === 8) return `#${cleaned.slice(2)}`; // strip alpha
    if (cleaned.length === 6) return `#${cleaned}`;
    return '#6750A4';
  } catch (e) {
    console.error('WidgetData: parseColor failed', e);
    return '#6750A4';
  }
}

// ═══════════════════════════════════════════════════════
// parseTimeSlots — parse timeJson → sorted slot array
// Used by ScheduleWidget for WeekGrid card rendering.
// ═══════════════════════════════════════════════════════
export function parseTimeSlots(timeJson: string): TimeSlotData[] {
  try {
    const arr: TimeSlotData[] = JSON.parse(timeJson) as TimeSlotData[];
    return arr.sort((a, b) => a.node - b.node);
  } catch (e) {
    console.error('WidgetData: parseTimeSlots failed', e);
    const defaults: TimeSlotData[] = parseNodes(DEFAULT_TIME_JSON) as TimeSlotData[];
    return defaults;
  }
}

// ═══════════════════════════════════════════════════════
// WidgetData — today widget data model
// 1:1 from Kotlin WidgetContent.WidgetData
// ═══════════════════════════════════════════════════════
export class WidgetData {
  /** 今日日期 (yyyy-MM-dd) */
  date: string;
  /** 今日课程（已按当前周次过滤 + 按节次排序） */
  courses: CourseEntity[];
  /** timeJson（用于查开始/结束时间） */
  timeJson: string;
  /** 是否有课表 */
  hasTable: boolean;
  /** 深色模式 */
  isDark: boolean;
  /** 主题 key (ThemePresets key) */
  themeKey: string;

  constructor(date: string, courses: CourseEntity[], timeJson: string, hasTable: boolean,
    isDark: boolean = false, themeKey: string = KEY_DEFAULT) {
    this.date = date;
    this.courses = courses;
    this.timeJson = timeJson;
    this.hasTable = hasTable;
    this.isDark = isDark;
    this.themeKey = themeKey;
  }

  /** 本地化星期名 — 复刻 Kotlin dayName */
  get dayName(): string {
    return localizedDay(dayOfWeek(parseDate(this.date)));
  }

  /** M/d 日期标签 — 复刻 Kotlin dateLabel */
  get dateLabel(): string {
    const d = parseDate(this.date);
    return `${d.getMonth() + 1}/${d.getDate()}`;
  }

  /** 序列化为 formBindingData 兼容格式 */
  toFormData(): WidgetBindingData {
    const result = new WidgetBindingData();
    result.date = this.date; result.dayName = this.dayName; result.dateLabel = this.dateLabel;
    result.hasTable = this.hasTable ? 1 : 0; result.isDark = this.isDark ? 1 : 0;
    result.themeKey = this.themeKey; result.coursesJson = JSON.stringify(this.coursesJson());
    result.timeJson = this.timeJson; result.scheme = this.schemeData();
    return result;
  }

  /** 课程列表 JSON — 预计算 bgColor / timeStr 发给 UI 卡片 */
  coursesJson(): CourseJsonData[] {
    const scheme = resolveSchemePublic(this.themeKey, this.isDark);
    const result: CourseJsonData[] = [];
    for (const c of this.courses) {
      const item = new CourseJsonData(); item.id=c.id; item.courseName=c.courseName; item.room=c.room;
      item.startNode=c.startNode; item.step=c.step; item.startTime=c.startTime; item.endTime=c.endTime; item.ownTime=c.ownTime ? 1 : 0;
      item.timeStr=courseTimeString(c.startNode,c.step,this.timeJson,c.ownTime,c.startTime,c.endTime) || `第${c.startNode}节`;
      item.bgColor=courseColor(c.courseName,scheme); result.push(item);
    }
    return result;
  }

  /** 配色方案数据 */
  schemeData(): SchemeJsonDataModel {
    const s = resolveSchemePublic(this.themeKey, this.isDark);
  const result: SchemeJsonDataModel = new SchemeJsonDataModel();
  result.bg = s.bg; result.primary = s.primary; result.onSurface = s.onSurface;
  result.onSurfaceVariant = s.onSurfaceVariant; result.primaryContainer = s.primaryContainer;
  result.onPrimaryContainer = s.onPrimaryContainer; result.surfaceContainer = s.surfaceContainer;
  result.surfaceVariant = s.surfaceVariant;
  return result;
  }
}

// ═══════════════════════════════════════════════════════
// DayData — single day data for multi-day widgets
// 1:1 from Kotlin WidgetContent.DayData
// ═══════════════════════════════════════════════════════
export class DayData {
  date: Date;
  dayOfWeek: number; // 1=Monday...7=Sunday
  courses: CourseEntity[];
  timeJson: string;

  constructor(date: Date, dayOfWeek: number, courses: CourseEntity[], timeJson: string) {
    this.date = date;
    this.dayOfWeek = dayOfWeek;
    this.courses = courses;
    this.timeJson = timeJson;
  }

  /** 短日期标签 M/d — 复刻 Kotlin dayLabel */
  get dayLabel(): string { return shortDate(this.date); }

  /** 本地化星期名 — 复刻 Kotlin dayName */
  get dayName(): string { return localizedDay(this.dayOfWeek); }

  /** 副标题：今天显示"今天"，否则显示星期名 — 复刻 Kotlin subtitle */
  get subtitle(): string {
    const today = new Date();
    return formatDate(this.date) === formatDate(today) ? STR.today_text : this.dayName;
  }

  /** 是否是今天 — 复刻 Kotlin isToday */
  get isToday(): boolean { return formatDate(this.date) === formatDate(new Date()); }

  /** 是否是明天 — 复刻 Kotlin isTomorrow */
  get isTomorrow(): boolean { return formatDate(this.date) === formatDate(plusDays(new Date(), 1)); }
}

// ═══════════════════════════════════════════════════════
// WeekData — week view data for WeekList / WeekGrid
// 1:1 from Kotlin WidgetContent.WeekData
// ═══════════════════════════════════════════════════════
export class WeekData {
  days: DayData[];
  hasTable: boolean;
  isDark: boolean;
  themeKey: string;
  displayMode: string;
  showDate: boolean;
  visibleDays: number[];

  constructor(days: DayData[], hasTable: boolean, isDark: boolean = false,
    themeKey: string = KEY_DEFAULT, displayMode: string = 'node',
    showDate: boolean = false, visibleDays: number[] = [1, 2, 3, 4, 5, 6, 7]) {
    this.days = days;
    this.hasTable = hasTable;
    this.isDark = isDark;
    this.themeKey = themeKey;
    this.displayMode = displayMode;
    this.showDate = showDate;
    this.visibleDays = visibleDays;
  }

  /** 序列化为 formBindingData */
  toFormData(): WidgetBindingData {
    const scheme = resolveSchemePublic(this.themeKey, this.isDark);
    const dayLabels = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
      STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];
    const todayDow = dayOfWeek(new Date());
    const daysJson: WeekDayJsonData[] = [];
    for (const d of this.days) {
      const dayCourseData: CourseJsonData[] = [];
      for (const c of d.courses) {
        const item = new CourseJsonData(); item.id=c.id; item.courseName=c.courseName; item.room=c.room; item.startNode=c.startNode; item.step=c.step;
        item.timeStr=courseTimeString(c.startNode,c.step,d.timeJson,c.ownTime,c.startTime,c.endTime) || `第${c.startNode}节`; item.bgColor=courseColor(c.courseName,scheme); dayCourseData.push(item);
      }
      const item = new WeekDayJsonData(d.dayOfWeek, dayLabels[d.dayOfWeek], d.dayOfWeek === todayDow ? 1 : 0, d.courses.length, JSON.stringify(dayCourseData));
      daysJson.push(item);
    }
    const result = new WidgetBindingData();
    result.hasTable = this.hasTable ? 1 : 0; result.isDark = this.isDark ? 1 : 0;
    result.daysJson = JSON.stringify(daysJson); result.schemeJson = JSON.stringify(scheme);
    return result;
  }
}

export class TwoDayJsonDataModel {
  isToday: number = 0; isTomorrow: number = 0; title: string = ''; dayLabel: string = ''; dayName: string = ''; courseCount: number = 0; coursesJson: string = '';
}

export class TwoDayData {
  days: DayData[];
  hasTable: boolean;
  isDark: boolean;
  themeKey: string;

  constructor(days: DayData[], hasTable: boolean, isDark: boolean = false,
    themeKey: string = KEY_DEFAULT) {
    this.days = days;
    this.hasTable = hasTable;
    this.isDark = isDark;
    this.themeKey = themeKey;
  }

  /** 序列化为 formBindingData */
  toFormData(): WidgetBindingData {
    const scheme = resolveSchemePublic(this.themeKey, this.isDark);
    const daysJson: TwoDayJsonDataModel[] = [];
    for (const d of this.days) {
      const item = new TwoDayJsonDataModel();
      item.isToday = d.isToday ? 1 : 0;
      item.isTomorrow = d.isTomorrow ? 1 : 0;
      item.dayName = d.dayName;
      item.dayLabel = d.dayLabel;
      item.title = d.isToday ? STR.today_today : (d.isTomorrow ? STR.tomorrow : d.dayName);
      item.courseCount = d.courses.length;
      const courseData: CourseJsonData[] = [];
      for (const c of d.courses) {
        const courseItem = new CourseJsonData(); courseItem.id=c.id; courseItem.courseName=c.courseName; courseItem.room=c.room; courseItem.startNode=c.startNode; courseItem.step=c.step;
        courseItem.timeStr=courseTimeString(c.startNode,c.step,d.timeJson,c.ownTime,c.startTime,c.endTime) || `第${c.startNode}节`; courseItem.bgColor=courseColor(c.courseName,scheme); courseData.push(courseItem);
      }
      item.coursesJson = JSON.stringify(courseData);
      daysJson.push(item);
    }
    const result = new WidgetBindingData();
    result.hasTable = this.hasTable ? 1 : 0; result.isDark = this.isDark ? 1 : 0;
    result.daysJson = JSON.stringify(daysJson); result.schemeJson = JSON.stringify(scheme);
    return result;
  }
}

// ═══════════════════════════════════════════════════════
// autoFitCourseFontSize — adaptive font size for course names
// 1:1 from Kotlin autoFitCourseFontSize()
// ═══════════════════════════════════════════════════════
export function autoFitCourseFontSize(name: string, step: number, dayUnitH: number = 50): number {
  const len = name.length;
  if (len === 0) return 7;
  let asciiCount = 0;
  for (const ch of name) if (ch.charCodeAt(0) < 128) asciiCount++;
  const isAllAscii = asciiCount === len;
  const isAllCjk = (len - asciiCount) === len;

  const charEm = isAllCjk ? len : (isAllAscii ? len * 0.55 : asciiCount * 0.55 + (len - asciiCount));

  let baseSp: number;
  if (charEm <= 2.5) baseSp = 11;
  else if (charEm <= 3.5) baseSp = 10;
  else if (charEm <= 5.0) baseSp = 9;
  else if (charEm <= 7.0) baseSp = 8;
  else if (charEm <= 10.0) baseSp = 7;
  else if (charEm <= 14.0) baseSp = 6;
  else baseSp = 5;

  const boost = Math.min(Math.max(step - 1, 0), 2);
  const unitCap = Math.max(Math.floor(dayUnitH * 0.7), 6);
  return Math.min(Math.max(baseSp + boost, 6), Math.min(unitCap, 12));
}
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

import { CourseEntity, DEFAULT_TIME_JSON, courseTimeString, parseNodes, pickCourseColorWithGroupRows } from '../model/ScheduleData';
import { THEME_PRESETS, ThemePreset, KEY_DEFAULT } from '../theme/ThemePresets';
import { resolveThemeScheme } from '../theme/ThemeResolver';
import {
  WakeUpColorScheme, LightCoursePalette, DarkCoursePalette, CoursePalette
} from '../theme/Theme';
import { Context } from '@kit.AbilityKit';
import { prefsContextOrNull } from '../utils/AppPrefs';
import {
  isDarkMode, getThemeKey, getDisplayMode, isShowDate, getVisibleDays,
  isReminderEnabled, isDailyReminderEnabled, isBeforeClassEnabled,
  getDailyReminderTime, getBeforeClassMinutes,
  isWidgetUseAlias, isWidgetColorless, isWidgetSeparator, getSystemDarkSnapshot
} from '../utils/AppPrefs';
import * as CourseColorUtil from '../utils/CourseColorUtil';

export class WidgetContext { id: string = ''; }
export interface TimeSlotData { node: number; start: string; end: string; }
export class CourseJsonData {
  id: number = 0; courseName: string = ''; room: string = ''; startNode: number = 0; step: number = 0;
  startTime: string = ''; endTime: string = ''; ownTime: number = 0; timeStr: string = ''; bgColor: string = '';
  /** 课程别名(可选)— 展示名, 空 = 原名。对齐 Android widget_use_alias 语义 */
  alias: string = '';
  constructor() { this.id=0; this.courseName=''; this.room=''; this.startNode=0; this.step=0; this.startTime=''; this.endTime=''; this.ownTime=0; this.timeStr=''; this.bgColor=''; this.alias=''; }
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
  today_today: string = ''; today_no_course: string = ''; today_rest: string = ''; today_text: string = ''; tomorrow: string = ''; no_course: string = ''; widget_create_schedule: string = ''; widget_open_sleepy: string = ''; widget_twoday_label: string = ''; section_single: string = ''; n_courses: string = ''; course_node_format: string = ''; wc_today_day_title: string = ''; course_count_format: string = ''; day_short_1: string = ''; day_short_2: string = ''; day_short_3: string = ''; day_short_4: string = ''; day_short_5: string = ''; day_short_6: string = ''; day_short_7: string = ''; notif_channel_daily: string = ''; notif_channel_daily_desc: string = ''; notif_channel_before_class: string = ''; notif_channel_before_class_desc: string = ''; notif_daily_title_no_course: string = ''; notif_daily_text_no_course: string = ''; notif_daily_title: string = ''; notif_daily_text_first: string = ''; notif_before_class_title: string = ''; notif_before_class_text: string = ''; notif_room_unknown: string = '';
  constructor() {
    // 全部字段默认空串 — 运行时值由 initStr(context) 从资源按当前语言载入
    // (base 已有 course_node_format / day_names 由整合波次落库)。
    this.today_today=''; this.today_no_course=''; this.today_rest=''; this.today_text=''; this.tomorrow=''; this.no_course=''; this.widget_create_schedule=''; this.widget_open_sleepy=''; this.widget_twoday_label=''; this.section_single=''; this.n_courses=''; this.course_node_format=''; this.wc_today_day_title=''; this.course_count_format=''; this.day_short_1=''; this.day_short_2=''; this.day_short_3=''; this.day_short_4=''; this.day_short_5=''; this.day_short_6=''; this.day_short_7=''; this.notif_channel_daily=''; this.notif_channel_daily_desc=''; this.notif_channel_before_class=''; this.notif_channel_before_class_desc=''; this.notif_daily_title_no_course=''; this.notif_daily_text_no_course=''; this.notif_daily_title=''; this.notif_daily_text_first=''; this.notif_before_class_title=''; this.notif_before_class_text=''; this.notif_room_unknown='';
  }
}

/**
 * 载入小组件/通知用的字符串资源 — 六语言支持的数据层入口。
 *
 * 有 context 的调用方(FormExtensionAbility / 调度器)直接传 context;
 * 没有的一律走 utils/AppPrefs.prefsContextOrNull 兜底(页面进程读 AppPrefs.context,
 * 小组件扩展进程走 AbilityDelegator 的 app context)。
 * 资源键缺失时保留空串默认值, 不抛异常(小组件渲染不能因此崩)。
 */
export function initStr(context?: Context): void {
  const ctx: Context | null = (context !== undefined ? context : prefsContextOrNull());
  if (ctx === null) {
    console.warn('WidgetData: initStr skipped, no context available');
    return;
  }
  const rm = ctx.resourceManager;
  try {
    STR.today_today = rm.getStringByNameSync('today_today');
    STR.today_no_course = rm.getStringByNameSync('today_no_course');
    STR.today_rest = rm.getStringByNameSync('today_rest');
    STR.today_text = rm.getStringByNameSync('today_today');
    STR.tomorrow = rm.getStringByNameSync('tomorrow');
    STR.no_course = rm.getStringByNameSync('no_course');
    STR.widget_create_schedule = rm.getStringByNameSync('widget_create_schedule');
    STR.widget_open_sleepy = rm.getStringByNameSync('widget_open_sleepy');
    STR.widget_twoday_label = rm.getStringByNameSync('widget_twoday_label');
    STR.section_single = rm.getStringByNameSync('section_single');
    STR.n_courses = rm.getStringByNameSync('n_courses');
    STR.course_node_format = rm.getStringByNameSync('course_node_format');
    // 今日卡标题 / 课程数文案 — 渲染进程 (com.ohos.formrenderservice) 里 getContext(this) 为
    // undefined, 卡片侧取资源必抛 TypeError 并白屏; 一律在此由扩展进程载入后经 STR 下发。
    STR.wc_today_day_title = rm.getStringByNameSync('wc_today_day_title');
    STR.course_count_format = rm.getStringByNameSync('course_count_format');
    // 星期短名走 day_short_1..7 字符串资源 (一..日/M..S), 对齐 Android R.string.day_short_N;
    // 不再用 day_names 全名数组冒充短名
    STR.day_short_1 = rm.getStringByNameSync('day_short_1');
    STR.day_short_2 = rm.getStringByNameSync('day_short_2');
    STR.day_short_3 = rm.getStringByNameSync('day_short_3');
    STR.day_short_4 = rm.getStringByNameSync('day_short_4');
    STR.day_short_5 = rm.getStringByNameSync('day_short_5');
    STR.day_short_6 = rm.getStringByNameSync('day_short_6');
    STR.day_short_7 = rm.getStringByNameSync('day_short_7');
    STR.notif_channel_daily = rm.getStringByNameSync('notif_channel_daily');
    STR.notif_channel_daily_desc = rm.getStringByNameSync('notif_channel_daily_desc');
    STR.notif_channel_before_class = rm.getStringByNameSync('notif_channel_before_class');
    STR.notif_channel_before_class_desc = rm.getStringByNameSync('notif_channel_before_class_desc');
    STR.notif_daily_title_no_course = rm.getStringByNameSync('notif_daily_title_no_course');
    STR.notif_daily_text_no_course = rm.getStringByNameSync('notif_daily_text_no_course');
    STR.notif_daily_title = rm.getStringByNameSync('notif_daily_title');
    STR.notif_daily_text_first = rm.getStringByNameSync('notif_daily_text_first');
    STR.notif_before_class_title = rm.getStringByNameSync('notif_before_class_title');
    STR.notif_before_class_text = rm.getStringByNameSync('notif_before_class_text');
    STR.notif_room_unknown = rm.getStringByNameSync('notif_room_unknown');
  } catch (e) {
    console.warn('WidgetData: initStr failed, keep empty defaults', e);
  }
}

/** 课程节次文案兜底 — courseTimeString 取不到时按 course_node_format 格式化 (base 现有键) */
export function widgetNodeText(node: number): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return '';
  return ctx.resourceManager.getStringByNameSync('course_node_format', node);
}

/** 课程短节次文案 — 对齐 Android CourseEntity.shortNodeString: ownTime 起止时间, 否则 course_period_range「起-止节」 */
export function widgetShortNodeText(c: CourseEntity): string {
  if (c.ownTime && c.startTime.trim() !== '' && c.endTime.trim() !== '') {
    return `${c.startTime}-${c.endTime}`;
  }
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) return '';
  return ctx.resourceManager.getStringByNameSync('course_period_range', c.startNode, c.startNode + Math.max(c.step, 1) - 1);
}

/** 小组件课程时间/节次文案 — 对齐 Android WidgetBitmapRenderers.drawCourse 的 displayMode 分支:
 *  displayMode=time 且有时间表 → 时间段 (取不到回落短节次); 否则 → 短节次 (出厂默认 time, 同 AppPrefs.getDisplayMode)。 */
export function widgetCourseTimeText(c: CourseEntity, timeJson: string): string {
  const ctx: Context | null = prefsContextOrNull();
  const mode: string = ctx === null ? 'time' : getDisplayMode(ctx);
  if (mode === 'time' && timeJson.trim() !== '') {
    const range: string | null = courseTimeString(c.startNode, c.step, timeJson, c.ownTime, c.startTime, c.endTime);
    if (range !== null) {
      return range;
    }
  }
  return widgetShortNodeText(c);
}

export const STR: StringResources = new StringResources();

/**
 * 「今天 · 周X」标题 — 渲染进程可用版本。
 *
 * com.ohos.formrenderservice 里 getContext(this) 返回 undefined, 卡片 build() 直接
 * getContext(this).resourceManager 必抛 TypeError (旧包 hilog: @Component 'TodayWidgetCard'
 * has error in update func: Cannot read property resourceManager of undefined, 3 份日志
 * 共 3774 次), 卡片因此整块白屏。资源模板由扩展进程 initStr(context) 落到 STR, 这里只做
 * 纯字符串替换, 不碰任何 context。STR 未载入时回落 dayName, 保证不抛异常。
 */
export function todayDayTitle(dayName: string): string {
  const tpl: string = STR.wc_today_day_title;
  if (tpl === '') return dayName;
  return tpl.replace('%s', dayName);
}

/**
 * 「N 门」课程数文案 — 渲染进程可用版本, 同上不依赖 context。
 * 模板形如 '%1$d 门' / '%1$d courses'; 用位置占位替换, 兼容 %1$d 与 %d。
 */
export function courseCountText(count: number): string {
  const tpl: string = STR.course_count_format;
  if (tpl === '') return String(count);
  return tpl.replace(/%1\$d|%d/g, String(count));
}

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

/** 本地化星期名 — initStr 载入 day_names 资源数组后按星期几返回; 未初始化返回空串 */
export function localizedDay(dow: number): string {
  const labels: string[] = ['', STR.day_short_1, STR.day_short_2, STR.day_short_3,
    STR.day_short_4, STR.day_short_5, STR.day_short_6, STR.day_short_7];
  return (dow >= 1 && dow <= 7) ? labels[dow] : '';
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
  /** 深色三态 — 对齐 Android isDarkMode(context, isSystemDark): system 档跟系统深浅。
   * 鸿蒙小组件进程拿不到系统 config, 用 MainPage 落盘的系统深浅快照。 */
  static isDarkMode(context: Context): boolean { return isDarkMode(context, getSystemDarkSnapshot(context)); }
  static getThemeKey(context: Context): string { return getThemeKey(context); }
  static getDisplayMode(context: Context): string { return getDisplayMode(context); }
  static isShowDate(context: Context): boolean { return isShowDate(context); }
  static getVisibleDays(context: Context): number[] { return Array.from(getVisibleDays(context)); }
  static isReminderEnabled(context: Context): boolean { return isReminderEnabled(context); }
  static isDailyReminderEnabled(context: Context): boolean { return isDailyReminderEnabled(context); }
  static isBeforeClassEnabled(context: Context): boolean { return isBeforeClassEnabled(context); }
  static getDailyReminderTime(context: Context): string { return getDailyReminderTime(context); }
  static getBeforeClassMinutes(context: Context): number { return getBeforeClassMinutes(context); }
  static isWidgetUseAlias(context: Context): boolean { return isWidgetUseAlias(context); }
  static isWidgetColorless(context: Context): boolean { return isWidgetColorless(context); }
  static isWidgetSeparator(context: Context): boolean { return isWidgetSeparator(context); }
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
  /** 统一底色时的中性底 — 对齐 Android WidgetScheme.secondaryContainer */
  secondaryContainer: string = '#E8DEF8';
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
 *
 * "custom:<id>" 主题走 CustomSchemeDeriver 派生(与 App 端同一个
 * ThemeResolver.resolveThemeScheme), 与 Android 的 App/小组件同源一致。
 */
export function resolveSchemePublic(themeKey: string, isDark: boolean): WidgetScheme {  const s = resolveThemeScheme(themeKey, isDark, null);
  const palette = isDark ? DarkCoursePalette : LightCoursePalette;
  const result: WidgetScheme = new WidgetScheme();
  result.bg = s.surface;
  result.surface = s.surface;
  result.primary = s.primary;
  result.primaryContainer = s.primaryContainer;
  result.secondaryContainer = s.secondaryContainer;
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

// ═══════════════════════════════════════════════════════════════════
// 课程配色三档 · 小组件取色 (spec §5)
// ═══════════════════════════════════════════════════════════════════
//
// Android 端小组件已废弃「按课名关键词分类 + hash 调色板」的老模型
// (widget/WidgetBitmapRenderers.kt 注释: 之前用 resolveCourseColorKey 关键词分类
//  → 与首页/WeekGrid 色系不一致, 已废弃), 统一走
// CourseColorUtil.pickCourseColorIntWithGroupRows(course, groupRows, ...) +
// CourseHueStore.hueFor(groupId)。
//
// 鸿蒙端小组件此前仍在用 courseColor(name, scheme) 老模型 —— 与 App 端不一致。
// 本段把小组件取色收敛到与 App 端同一条决策树:
//
//   ① 用户自定义色 (非哨兵 #FF6750A4) → 直接用
//   ② 统一底色 (course_colorless) → 主题 secondaryContainer
//   ③ 三档模式决定 hue:
//        CLASSIC      → stableHue(groupId) 黄金角 137.508°
//        FOLLOW_THEME → 持久表值 (course_colors 表), 查无回落 stableHue
//        CUSTOM       → 持久表值 (course_colors 表), 查无回落 stableHue
//
// 持久 hue 快照由小组件装载点从 course_colors 表直读 (对齐 Android
// WidgetWeekDataLoader 的 CourseHueStore.refresh(app))。

/** 小组件取色上下文 — 三档模式 + 持久 hue 快照 + 统一底色 */
export class WidgetColorContext {
  /** 档位: 0=CLASSIC 1=FOLLOW_THEME 2=CUSTOM */
  mode: number = CourseColorUtil.COURSE_COLOR_MODE_CLASSIC;
  /** 持久 hue 快照 (groupId → hue) */
  hueMap: Map<string, number> = new Map<string, number>();
  /** 统一底色开关 (course_colorless) */
  colorless: boolean = false;
  /** 主题 secondaryContainer — 统一底色时的中性底 */
  neutralColor: string = '#E8DEF8';
  /** 当前是否深色 (决定 S/L 档) */
  isDark: boolean = false;

  constructor() {
    this.mode = CourseColorUtil.COURSE_COLOR_MODE_CLASSIC;
    this.hueMap = new Map<string, number>();
    this.colorless = false;
    this.neutralColor = '#E8DEF8';
    this.isDark = false;
  }
}

/**
 * 小组件课程底色 — 对齐 Android pickCourseColorIntWithGroupRows 的取色语义。
 *
 * @param course 目标课程行
 * @param groupRows 同 groupId 全部行 (AUTO 模式按行号散色用)
 * @param ctx 小组件取色上下文
 */
export function widgetCourseColor(
  course: CourseEntity,
  groupRows: CourseEntity[],
  ctx: WidgetColorContext
): string {
  const persisted: number | undefined = ctx.hueMap.get(course.groupId);
  const persistedHue: number | null = persisted === undefined ? null : persisted;
  return pickCourseColorWithGroupRows(
    course, groupRows, ctx.isDark, ctx.colorless, ctx.neutralColor, persistedHue);
}

/**
 * 小组件文字色 — 按背景亮度自适应 (对齐 Android CourseColorUtil.textColorOn)。
 * 浅色底 + 浅色主题 → onSurface; 浅色底 + 深色主题 → 黑; 深色底 → 白。
 */
export function widgetTextColor(bg: string, ctx: WidgetColorContext, onSurface: string): string {
  return CourseColorUtil.textColorOnHex(bg, ctx.isDark, onSurface);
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
  /** 学期状态数值 — 0 IN_RANGE, 1 BEFORE_START, 2 AFTER_END (Android WidgetData.semesterStatus) */
  semesterStatus: number;
  /** 内容日是否真跳到最近有课日 (Android weekDisplayStatus == NEAREST_BUSY_DAY),
   * 今日标题只在真跳转时顶掉默认标题 */
  busyJump: boolean;

  constructor(date: string, courses: CourseEntity[], timeJson: string, hasTable: boolean,
    isDark: boolean = false, themeKey: string = KEY_DEFAULT,
    semesterStatus: number = 0, busyJump: boolean = false) {
    this.date = date;
    this.courses = courses;
    this.timeJson = timeJson;
    this.hasTable = hasTable;
    this.isDark = isDark;
    this.themeKey = themeKey;
    this.semesterStatus = semesterStatus;
    this.busyJump = busyJump;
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
      item.timeStr=courseTimeString(c.startNode,c.step,this.timeJson,c.ownTime,c.startTime,c.endTime) || widgetNodeText(c.startNode);
      item.bgColor=courseColor(c.courseName,scheme); item.alias=c.alias; result.push(item);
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
  /** 学期状态数值 — 0 IN_RANGE, 1 BEFORE_START, 2 AFTER_END (Android WeekData.semesterStatus) */
  semesterStatus: number;
  /** 最近有课日锚点 — Android WeekData.nearestBusyTargetDate: 仅 NEAREST_BUSY_DAY 时非 null,
   * compact 小档窗口锚定用 (WidgetCompactWindow.build displayDate) */
  nearestBusyAnchor: Date | null;

  constructor(days: DayData[], hasTable: boolean, isDark: boolean = false,
    themeKey: string = KEY_DEFAULT, displayMode: string = 'node',
    showDate: boolean = false, visibleDays: number[] = [1, 2, 3, 4, 5, 6, 7],
    semesterStatus: number = 0, nearestBusyAnchor: Date | null = null) {
    this.days = days;
    this.hasTable = hasTable;
    this.isDark = isDark;
    this.themeKey = themeKey;
    this.displayMode = displayMode;
    this.showDate = showDate;
    this.visibleDays = visibleDays;
    this.semesterStatus = semesterStatus;
    this.nearestBusyAnchor = nearestBusyAnchor;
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
        item.timeStr=widgetCourseTimeText(c, d.timeJson); item.bgColor=courseColor(c.courseName,scheme); item.alias=c.alias; dayCourseData.push(item);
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
  /** 学期状态数值 — 0 IN_RANGE, 1 BEFORE_START, 2 AFTER_END (Android TwoDayData.semesterStatus) */
  semesterStatus: number;

  constructor(days: DayData[], hasTable: boolean, isDark: boolean = false,
    themeKey: string = KEY_DEFAULT, semesterStatus: number = 0) {
    this.days = days;
    this.hasTable = hasTable;
    this.isDark = isDark;
    this.themeKey = themeKey;
    this.semesterStatus = semesterStatus;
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
        courseItem.timeStr=courseTimeString(c.startNode,c.step,d.timeJson,c.ownTime,c.startTime,c.endTime) || widgetNodeText(c.startNode); courseItem.bgColor=courseColor(c.courseName,scheme); courseItem.alias=c.alias; courseData.push(courseItem);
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

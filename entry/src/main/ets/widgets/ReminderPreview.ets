/**
 * ReminderPreview — 提醒页的真实课程预览
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/ui/screen/mine/ReminderScreen.kt
 *     - 第 110-129 行: ReminderSchedulePreview / ReminderDayPreview / ReminderCoursePreview
 *     - 第 131-181 行: loadReminderSchedulePreview()
 *     - 第 183-190 行: courseStartTime()
 *     - 第 192     行: PREVIEW_TIME_FORMAT("HH:mm")
 *     - 第 194-222 行: buildDailyPreviewText()
 *     - 第 224-247 行: buildBeforeClassPreviewText()
 *
 * 文案逐字来自 Android app/src/main/res/values/strings.xml:
 *     - reminder_preview_today_date                    今日 %1$s（%2$s）
 *     - reminder_preview_tomorrow_date                 明日 %1$s（%2$s）
 *     - reminder_preview_date                          %1$s（%2$s）
 *     - reminder_preview_teacher                       ，老师：%1$s
 *     - reminder_daily_preview_dynamic                 示例：%1$s，您有 %2$d 节课。第一节课是「%3$s」，于 %4$s 在 %5$s 上课%6$s
 *     - reminder_daily_preview_dynamic_no_course       示例：%1$s，暂无课程。
 *     - reminder_before_class_preview_dynamic          示例：%1$s，下节课是「%2$s」，于 %3$s 在 %4$s 上课%5$s
 *     - reminder_before_class_preview_dynamic_no_course 示例：未来没有可提醒的课程。
 *     - default_course_name                            课程
 *     - notif_room_unknown                             未知教室
 *
 * 与 Android 的两处差异(都记在交付报告里):
 *   1. Android 没有课表时整份预览回落到静态示例文案(reminder_daily_preview 等),
 *      鸿蒙端不回落: 没有课表就如实显示「暂无课程」+ 真实日期, 不摆假数据。
 *   2. Android 的 coursesOn 走 HolidayTransferOps.coursesForDate, 带"放假日→补班日"调休映射;
 *      鸿蒙端没有那份映射数据源, 与 SystemCalendarManager.coursesForDate 取同样的退化口径:
 *      fixedDate 精确命中 + 自然星期命中且在周次范围内。
 */

import { CourseEntity, NodeTime, TimeTableEntity, parseNodes } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { WidgetTableResolver } from './WidgetTableResolver';
import { CourseReminderWindow } from './CourseReminderWindow';
import { shortDateSlash } from '../utils/DateUtils';
import { localizedDay } from './WidgetData';
import { prefsContextOrNull } from '../utils/AppPrefs';

/** 课名/教室的兜底与星期名不再用常量: 运行时经资源系统按当前语言取
 *  (default_course_name / notif_room_unknown / day_names), 见下方 build 函数。 */
/** 第一节课开始时间取不到时的占位 — 对齐 Android 的 "--:--" */
const UNKNOWN_TIME: string = '--:--';

/** 排序用的最大时间键 — 对齐 Android 的 LocalTime.MAX(取不到时间的课排最后) */
const SORT_KEY_MAX: string = '99:99';

/** 一门课在某一天的预览条目 — 对齐 Android ReminderCoursePreview */
export class ReminderCoursePreview {
  date: Date = new Date();
  course: CourseEntity | null = null;
  /** 上课开始 "HH:mm"; 取不到时为 "--:--" */
  startTime: string = '';
}

/** 某一天的预览 — 对齐 Android ReminderDayPreview */
export class ReminderDayPreview {
  date: Date = new Date();
  courses: CourseEntity[] = [];
  firstCourse: ReminderCoursePreview | null = null;
}

/** 提醒页需要的整套预览数据 — 对齐 Android ReminderSchedulePreview */
export class ReminderSchedulePreview {
  today: ReminderDayPreview = new ReminderDayPreview();
  tomorrow: ReminderDayPreview = new ReminderDayPreview();
  nextClass: ReminderCoursePreview | null = null;
}

/**
 * "HH:mm" 归一 — 对齐 Android 的 LocalTime.parse("H:mm") + format("HH:mm")。
 * 非法输入返回空串(调用方按"取不到时间"处理)。
 */
function normalizeClock(raw: string): string {
  const text: string = raw.trim();
  if (text === '') return '';
  const parts: string[] = text.split(':');
  if (parts.length < 2) return '';
  const h: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  if (isNaN(h) || isNaN(m)) return '';
  if (h < 0 || h > 23 || m < 0 || m > 59) return '';
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
}

/**
 * 课程开始时间 — 对齐 Android courseStartTime(course, nodes)。
 * ownTime 优先; 否则按开始节次查作息表。取不到返回空串。
 */
export function courseStartTime(course: CourseEntity, nodes: NodeTime[]): string {
  if (course.ownTime && course.startTime.trim() !== '') {
    return normalizeClock(course.startTime);
  }
  const node: NodeTime | undefined = nodes.find((n: NodeTime) => n.node === course.startNode);
  return node ? normalizeClock(node.start) : '';
}

/**
 * 某天的课 — 对齐 Android HolidayTransferOps.coursesForDate 的无调休退化口径
 * (与 SystemCalendarManager.coursesForDate 同款):
 *   fixedDate 精确命中 + 自然星期命中且在周次范围内的课。
 * 排序: 开始时间升序(取不到时间的排最后), 同时间再按开始节次 — 对齐 Android
 *   sortedWith(compareBy { courseStartTime(it, nodes) ?: LocalTime.MAX }.thenBy { it.startNode })
 *
 * 通知正文与提醒页预览都走这一个函数, 保证"预览里写的"和"通知里发的"是同一批课。
 */
export function coursesForDate(
  date: Date,
  table: TimeTableEntity,
  allCourses: CourseEntity[],
  nodes: NodeTime[]
): CourseEntity[] {
  const dateKey: string = CourseReminderWindow.formatDate(date);
  const fixed: CourseEntity[] = [];
  const natural: CourseEntity[] = [];
  for (const c of allCourses) {
    if (c.fixedDate === dateKey) {
      fixed.push(c);
      continue;
    }
    if (c.fixedDate === null || c.fixedDate === undefined) natural.push(c);
  }

  let result: CourseEntity[] = fixed;
  if (CourseReminderWindow.isInSemester(table.startDate, table.maxWeek, date)) {
    const week: number = CourseReminderWindow.currentWeek(table.startDate, date);
    const dow: number = CourseReminderWindow.dayOfWeek(date);
    const matched: CourseEntity[] = [];
    for (const c of natural) {
      if (c.day === dow && c.inWeek(week)) matched.push(c);
    }
    result = matched.concat(fixed);
  }

  result.sort((a: CourseEntity, b: CourseEntity): number => {
    const ka: string = courseStartTime(a, nodes) === '' ? SORT_KEY_MAX : courseStartTime(a, nodes);
    const kb: string = courseStartTime(b, nodes) === '' ? SORT_KEY_MAX : courseStartTime(b, nodes);
    if (ka !== kb) return ka < kb ? -1 : 1;
    return a.startNode - b.startNode;
  });
  return result;
}

/** 某一天的预览 — 对齐 Android dayPreview(date) */
function dayPreview(
  date: Date,
  table: TimeTableEntity | null,
  allCourses: CourseEntity[],
  nodes: NodeTime[]
): ReminderDayPreview {
  const day: ReminderDayPreview = new ReminderDayPreview();
  day.date = date;
  if (table !== null) {
    day.courses = coursesForDate(date, table, allCourses, nodes);
  }
  if (day.courses.length > 0) {
    const first: CourseEntity = day.courses[0];
    const preview: ReminderCoursePreview = new ReminderCoursePreview();
    preview.date = date;
    preview.course = first;
    const start: string = courseStartTime(first, nodes);
    preview.startTime = start === '' ? UNKNOWN_TIME : start;
    day.firstCourse = preview;
  }
  return day;
}

/**
 * 载入整套预览数据 — 对齐 Android loadReminderSchedulePreview()。
 *
 * 与 Android 的差异: Android 在"没有课表 / 课表里一门课都没有"时返回 null,
 * 页面回落到静态示例文案; 鸿蒙端照旧返回一份"今天/明天都无课"的真实数据,
 * 让页面上永远不出现假课程。
 */
export async function loadReminderSchedulePreview(): Promise<ReminderSchedulePreview> {
  const result: ReminderSchedulePreview = new ReminderSchedulePreview();
  const now: Date = new Date();
  const today: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const tomorrow: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);

  let table: TimeTableEntity | null = null;
  let allCourses: CourseEntity[] = [];
  let nodes: NodeTime[] = [];
  try {
    table = await WidgetTableResolver.resolveCurrentTable();
    if (table !== null) {
      const db: SleepyDatabase | null = SleepyDatabase.getInstance();
      if (db !== null) {
        allCourses = await db.courseDao.getByTable(table.id);
      }
      nodes = parseNodes(table.timeJson);
    }
  } catch (e) {
    console.error('ReminderPreview: 读取课表失败', e);
    table = null;
    allCourses = [];
    nodes = [];
  }

  result.today = dayPreview(today, table, allCourses, nodes);
  result.tomorrow = dayPreview(tomorrow, table, allCourses, nodes);

  if (table !== null && allCourses.length > 0) {
    result.nextClass = findNextClass(today, table, allCourses, nodes);
  }
  return result;
}

/**
 * 下一节课 — 对齐 Android loadReminderSchedulePreview() 里的 nextClass 搜索:
 *   从今天起往后最多 maxWeek*7+7 天, 逐天找当天最早的一节课;
 *   今天这一轮里已经上过的课(开始时间不晚于当前时刻)跳过。
 */
function findNextClass(
  today: Date,
  table: TimeTableEntity,
  allCourses: CourseEntity[],
  nodes: NodeTime[]
): ReminderCoursePreview | null {
  const now: Date = new Date();
  const nowClock: string = normalizeClock(`${now.getHours()}:${now.getMinutes()}`);
  const searchDays: number = Math.max(1, table.maxWeek) * 7 + 7;

  for (let offset: number = 0; offset <= searchDays; offset++) {
    const date: Date = new Date(
      today.getFullYear(), today.getMonth(), today.getDate() + offset);
    const dayCourses: CourseEntity[] = coursesForDate(date, table, allCourses, nodes);
    let best: CourseEntity | null = null;
    let bestTime: string = '';
    for (const c of dayCourses) {
      const start: string = courseStartTime(c, nodes);
      if (start === '') continue;
      if (offset === 0 && nowClock !== '' && start <= nowClock) continue;
      if (best === null || start < bestTime) {
        best = c;
        bestTime = start;
      }
    }
    if (best !== null) {
      const preview: ReminderCoursePreview = new ReminderCoursePreview();
      preview.date = date;
      preview.course = best;
      preview.startTime = bestTime;
      return preview;
    }
  }
  return null;
}

/**
 * 每日摘要预览文本 — 对齐 Android buildDailyPreviewText(context, day, dateLabelRes)。
 *
 * @param day 目标日期的预览数据
 * @param dayWord 日期前缀, "今日" 或 "明日"
 *   (Android 用 res id 区分: reminder_preview_today_date / reminder_preview_tomorrow_date)
 */
export function buildDailyPreviewText(day: ReminderDayPreview, dayWord: string): string {
  const dow: number = CourseReminderWindow.dayOfWeek(day.date);
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) {
    // 资源上下文不可用: 返回空串, 页面按无内容处理, 不回落旧中文硬编码
    return '';
  }
  const rm = ctx.resourceManager;
  // 日期格式对齐 Android R.string.reminder_preview_date; 前缀(今日/明日)由调用方传入,
  // 输出与 Android reminder_preview_today_date / reminder_preview_tomorrow_date 逐字一致
  const dateLabel: string = `${dayWord} ` +
    rm.getStringByNameSync('reminder_preview_date', shortDateSlash(day.date), localizedDay(dow));

  const first: ReminderCoursePreview | null = day.firstCourse;
  if (first === null) {
    // 对齐 Android R.string.reminder_daily_preview_dynamic_no_course
    return rm.getStringByNameSync('reminder_daily_preview_dynamic_no_course', dateLabel);
  }
  const course: CourseEntity | null = first.course;
  if (course === null) {
    return rm.getStringByNameSync('reminder_daily_preview_dynamic_no_course', dateLabel);
  }

  // 对齐 Android: courseName.ifBlank { default_course_name } / room.ifBlank { notif_room_unknown }
  const courseName: string = course.courseName.trim() === ''
    ? rm.getStringByNameSync('default_course_name') : course.courseName;
  const room: string = course.room.trim() === ''
    ? rm.getStringByNameSync('notif_room_unknown') : course.room;
  // 对齐 Android: teacher.trim().takeIf { it.isNotEmpty() } → R.string.reminder_preview_teacher
  const teacher: string = course.teacher.trim();
  const teacherPart: string = teacher === '' ? '' : rm.getStringByNameSync('reminder_preview_teacher', teacher);

  // 对齐 Android R.string.reminder_daily_preview_dynamic
  return rm.getStringByNameSync('reminder_daily_preview_dynamic',
    dateLabel, day.courses.length, courseName, first.startTime, room, teacherPart);
}

/**
 * 课前提醒预览文本 — 对齐 Android buildBeforeClassPreviewText(context, preview)。
 */
export function buildBeforeClassPreviewText(preview: ReminderSchedulePreview): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) {
    // 资源上下文不可用: 返回空串, 页面按无内容处理
    return '';
  }
  const rm = ctx.resourceManager;
  const next: ReminderCoursePreview | null = preview.nextClass;
  if (next === null) {
    // 对齐 Android R.string.reminder_before_class_preview_dynamic_no_course
    return rm.getStringByNameSync('reminder_before_class_preview_dynamic_no_course');
  }
  const course: CourseEntity | null = next.course;
  if (course === null) {
    return rm.getStringByNameSync('reminder_before_class_preview_dynamic_no_course');
  }

  const dow: number = CourseReminderWindow.dayOfWeek(next.date);
  // 对齐 Android R.string.reminder_preview_date
  const dateLabel: string =
    rm.getStringByNameSync('reminder_preview_date', shortDateSlash(next.date), localizedDay(dow));

  const courseName: string = course.courseName.trim() === ''
    ? rm.getStringByNameSync('default_course_name') : course.courseName;
  const room: string = course.room.trim() === ''
    ? rm.getStringByNameSync('notif_room_unknown') : course.room;
  const teacher: string = course.teacher.trim();
  const teacherPart: string = teacher === '' ? '' : rm.getStringByNameSync('reminder_preview_teacher', teacher);

  // 对齐 Android R.string.reminder_before_class_preview_dynamic
  return rm.getStringByNameSync('reminder_before_class_preview_dynamic',
    dateLabel, courseName, next.startTime, room, teacherPart);
}

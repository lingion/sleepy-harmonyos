/**
 * WeekDisplayResolver — 展示日期的单一事实来源。
 * 1:1 移植 Android util/WeekDisplayResolver.kt (159 行)。
 *
 * v2 (用户 2026-09-20 改向):
 *   焦点从"切下周"改成"显示最近一个还有课的日子"。
 *   - 今天还有未结束的课 → 落在今天
 *   - 今天之后（学期范围内）还有任何课 → 落在那个日子
 *   - 全空（学期结束/开关关/无课） → 落在今天, 让 UI 用 semesterStatus 画状态文案
 *
 * ArkTS 适配:
 *   - enum WeekDisplayStatus → const 常量 + 字面量联合类型。
 *   - Android LocalDate → JS Date; 相等判断一律 sameDay (y/m/d)。
 *   - HolidayTransferEntry 用 yyyy-MM-dd 字符串 (与 CourseEntity.fixedDate /
 *     CourseReminderWindow.formatDate 同口径)。
 *   - coursesForDate / courseDateForDate 从 Android util/HolidayRange.kt
 *     HolidayTransferOps 1:1 移植 (resolve 与 findNearestBusyDays 的依赖)。
 */

import { CourseEntity } from '../model/ScheduleData';
import { DateUtils, SemesterStatus } from '../utils/DateUtils';
import { effectiveCourseTime } from '../utils/TimeTableUtils';

// ─── WeekDisplayStatus — Android enum 的 ArkTS 表达 ──────────
export type WeekDisplayStatus = 'NORMAL' | 'NEAREST_BUSY_DAY';
/** 落在今天或用户手动选择周, 没有自动跳转。 */
export const WEEK_DISPLAY_STATUS_NORMAL: WeekDisplayStatus = 'NORMAL';
/** 已自动跳到今天之后最近的某一天有课那天。 */
export const WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY: WeekDisplayStatus = 'NEAREST_BUSY_DAY';

// ─── 跳转触发档 — Android NearestBusyDayTrigger enum 的 ArkTS 表达 ──
/** 上完课后: 今天还有未结束的课就不跳 (缺省档, 与旧行为一致)。 */
export const NEAREST_BUSY_TRIGGER_AFTER_CLASSES: string = 'after_classes';
/** 仅全天无课: 今天只要有课(即使已全部上完)就不跳。 */
export const NEAREST_BUSY_TRIGGER_EMPTY_DAY: string = 'empty_day';

// ─── 调课映射条目 — 对齐 Android HolidayRange.kt HolidayTransferEntry ──
export class HolidayTransferEntry {
  /** 被放假挪走课的那天 (yyyy-MM-dd) */
  sourceDate: string = '';
  /** 补班日 (yyyy-MM-dd) */
  targetDate: string = '';
  /** 所属节假日段 id (展示归属, 不参与判定) — 对齐 Android segmentId */
  segmentId: string = '';
  constructor(sourceDate: string, targetDate: string, segmentId: string = '') {
    this.sourceDate = sourceDate;
    this.targetDate = targetDate;
    this.segmentId = segmentId;
  }
}

// ─── 解析结果上下文 — 对齐 Android WeekDisplayContext data class ──
export class WeekDisplayContext {
  /** 当前学期周数（不随开关或跳转变化）。 */
  actualWeek: number = 1;
  /** 默认应该展示的日期（语义: null 已不可能 — 今日或跳到的未来某天）。 */
  targetDate: Date = new Date();
  /** targetDate 所在周（1-based）。 */
  targetWeek: number = 1;
  /** 今天是否还有未结束的课; false 表示今天已空但跳到了之后某天。 */
  todayHasRemaining: boolean = false;
  status: WeekDisplayStatus = WEEK_DISPLAY_STATUS_NORMAL;
  semesterStatus: SemesterStatus = SemesterStatus.IN_RANGE;
  today: Date = new Date();
  enabled: boolean = false;
}

// ─── 模块内日期小工具 ────────────────────────────────────────
function parseYmd(text: string): Date | null {
  const parts: string[] = text.split('-');
  if (parts.length !== 3) {
    return null;
  }
  const y: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  const d: number = Number(parts[2]);
  if (isNaN(y) || isNaN(m) || isNaN(d)) {
    return null;
  }
  if (y < 1970 || m < 1 || m > 12 || d < 1 || d > 31) {
    return null;
  }
  return new Date(y, m - 1, d);
}

function fmtYmd(date: Date): string {
  const y: number = date.getFullYear();
  const m: string = String(date.getMonth() + 1).padStart(2, '0');
  const d: string = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** 具体日历日期相等 (y/m/d), 不比较时分秒 */
function sameDay(a: Date, b: Date): boolean {
  return a.getFullYear() === b.getFullYear()
    && a.getMonth() === b.getMonth()
    && a.getDate() === b.getDate();
}

function addDays(base: Date, days: number): Date {
  const d: Date = new Date(base.getFullYear(), base.getMonth(), base.getDate());
  d.setDate(d.getDate() + days);
  return d;
}

/** 星期几 (1=周一 ... 7=周日) */
function dayOfWeekOf(date: Date): number {
  const dow: number = date.getDay();
  return dow === 0 ? 7 : dow;
}

/** "HH:mm" → 当日分钟数; 非法 → null (对应 Kotlin LocalTime.parse 抛异常分支) */
function parseHm(text: string): number | null {
  const parts: string[] = text.split(':');
  if (parts.length !== 2) {
    return null;
  }
  const h: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  if (isNaN(h) || isNaN(m) || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return h * 60 + m;
}

function clampWeek(week: number, maxWeek: number): number {
  if (week < 1) {
    return 1;
  }
  if (week > maxWeek) {
    return maxWeek;
  }
  return week;
}

// ─── 解析器本体 — 对齐 Android object WeekDisplayResolver ─────
export class WeekDisplayResolver {
  static resolve(startDate: string, maxWeek: number, now: Date, courses: CourseEntity[],
    timeJson: string, enabled: boolean, transfers: HolidayTransferEntry[] = [],
    trigger: string = NEAREST_BUSY_TRIGGER_AFTER_CLASSES): WeekDisplayContext {
    const safeMaxWeek: number = Math.max(1, maxWeek);
    const today: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const semesterStatusValue: SemesterStatus = DateUtils.semesterStatus(startDate, safeMaxWeek, today);
    const actualWeek: number = clampWeek(DateUtils.currentWeek(startDate, today), safeMaxWeek);

    // 今天是否还有未结束的课 — AFTER_CLASSES: 任一课解析不出结束时间按"还有课"算 (Kotlin ?: true);
    // EMPTY_DAY: 今天只要有课就不跳 (Android when(trigger) EMPTY_DAY 分支 todayCourses.isNotEmpty())
    const nowMinutes: number = now.getHours() * 60 + now.getMinutes();
    const todayCourses: CourseEntity[] = WeekDisplayResolver.coursesForDate(today, startDate, safeMaxWeek, courses, transfers);
    let todayHasRemaining: boolean = false;
    if (trigger === NEAREST_BUSY_TRIGGER_EMPTY_DAY) {
      todayHasRemaining = todayCourses.length > 0;
    } else {
      for (const course of todayCourses) {
        const endMinutes: number | null = WeekDisplayResolver.courseEndMinutes(course, timeJson);
        if (endMinutes === null || endMinutes > nowMinutes) {
          todayHasRemaining = true;
          break;
        }
      }
    }

    // targetDate — Android when 链: 关开关 / 学期外 / 今天还有课 → 今天
    let targetDate: Date = today;
    if (enabled && semesterStatusValue === SemesterStatus.IN_RANGE && !todayHasRemaining) {
      const found: Date[] = WeekDisplayResolver.findNearestBusyDays(
        startDate, actualWeek, safeMaxWeek, today, courses, 1, transfers);
      if (found.length > 0) {
        targetDate = found[0];
      }
    }

    // targetWeek — targetDate==today 且没有 targetDate==today 的调课(sourceDate 在学期内)时用 actualWeek
    let targetWeek: number = DateUtils.currentWeek(startDate, targetDate);
    let transferCoversToday: boolean = false;
    for (const t of transfers) {
      const tgt: Date | null = parseYmd(t.targetDate);
      const src: Date | null = parseYmd(t.sourceDate);
      if (tgt !== null && src !== null && sameDay(tgt, today)
        && DateUtils.semesterStatus(startDate, safeMaxWeek, src) === SemesterStatus.IN_RANGE) {
        transferCoversToday = true;
        break;
      }
    }
    if (sameDay(targetDate, today) && !transferCoversToday) {
      targetWeek = actualWeek;
    }

    // status — 关开关 / 学期外 / 落在今天 → NORMAL
    let status: WeekDisplayStatus = WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY;
    if (!enabled || semesterStatusValue !== SemesterStatus.IN_RANGE || sameDay(targetDate, today)) {
      status = WEEK_DISPLAY_STATUS_NORMAL;
    }

    const context: WeekDisplayContext = new WeekDisplayContext();
    context.actualWeek = actualWeek;
    context.targetDate = targetDate;
    context.targetWeek = targetWeek;
    context.todayHasRemaining = todayHasRemaining;
    context.status = status;
    context.semesterStatus = semesterStatusValue;
    context.today = today;
    context.enabled = enabled;
    return context;
  }

  /**
   * 给主界面 / 可手动导航的小组件计算当前展示日的标题状态:
   * 仅当展示日恰好等于自动选中的最近有课日（非今天）时返回 NEAREST_BUSY_DAY,
   * 同周内翻到其他日子 / 其他周 / 今天 / 关闭开关时统一 NORMAL。
   * 按日期而非周次比较 — 同周内其他日子不顶这个标签。
   */
  static statusForSelectedDate(context: WeekDisplayContext, selectedDate: Date): WeekDisplayStatus {
    if (context.enabled !== true) {
      return WEEK_DISPLAY_STATUS_NORMAL;
    }
    if (context.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY
      && sameDay(selectedDate, context.targetDate)) {
      return WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY;
    }
    return WEEK_DISPLAY_STATUS_NORMAL;
  }

  /**
   * 从今天（不含）开始按日历顺序取未来有课日期。结果最多 count 个; 没有结果时
   * 返回 today, 调用方可据此保持原有 NORMAL 降级语义。
   * 关键不变量: 扫描上限是 maxWeek 的周天, 不会跨学期跳出; 日期顺序永远递增。
   * (Android 版循环里算了一个未使用的 cursorWeek — 无行为, 不复刻。)
   */
  static findNearestBusyDays(startDate: string, actualWeek: number, maxWeek: number, today: Date,
    courses: CourseEntity[], count: number = 2, transfers: HolidayTransferEntry[] = []): Date[] {
    if (count <= 0) {
      return [];
    }
    const semesterEnd: Date = DateUtils.dateOfWeek(startDate, maxWeek, 7);
    let endDate: Date = semesterEnd;
    for (const t of transfers) {
      const src: Date | null = parseYmd(t.sourceDate);
      if (src !== null && DateUtils.semesterStatus(startDate, maxWeek, src) === SemesterStatus.IN_RANGE) {
        const tgt: Date | null = parseYmd(t.targetDate);
        if (tgt !== null && tgt.getTime() > endDate.getTime()) {
          endDate = tgt;
        }
      }
    }
    const result: Date[] = [];
    const cursor: Date = addDays(today, 1);
    while (cursor.getTime() <= endDate.getTime() && result.length < count) {
      if (WeekDisplayResolver.coursesForDate(cursor, startDate, maxWeek, courses, transfers).length > 0) {
        const hit: Date = new Date(cursor.getFullYear(), cursor.getMonth(), cursor.getDate());
        result.push(hit);
      }
      cursor.setDate(cursor.getDate() + 1);
    }
    if (result.length === 0) {
      result.push(new Date(today.getFullYear(), today.getMonth(), today.getDate()));
    }
    return result;
  }

  /** 今天是否有未结束的课的结束分钟数; 解析不出 → null (Kotlin Int? 口径) */
  private static courseEndMinutes(course: CourseEntity, timeJson: string): number | null {
    const effective: [string, string] | null = effectiveCourseTime(
      course.isIrregularTime || course.ownTime,
      course.startTime,
      course.endTime,
      course.startNode,
      course.step,
      timeJson
    );
    if (effective === null) {
      return null;
    }
    return parseHm(effective[1]);
  }

  /**
   * 某天的课 — 对齐 Android HolidayTransferOps.coursesForDate:
   * 自然星期 × 周次命中的课拼在前, fixedDate 精确命中的课拼在后。
   */
  private static coursesForDate(date: Date, startDate: string, maxWeek: number,
    courses: CourseEntity[], transfers: HolidayTransferEntry[]): CourseEntity[] {
    const dateKey: string = fmtYmd(date);
    const fixed: CourseEntity[] = courses.filter((c: CourseEntity): boolean => c.fixedDate === dateKey);
    const source: Date | null = WeekDisplayResolver.courseDateWithTransfers(date, transfers);
    if (source === null) {
      return fixed;
    }
    if (DateUtils.semesterStatus(startDate, maxWeek, source) !== SemesterStatus.IN_RANGE) {
      return fixed;
    }
    const week: number = DateUtils.currentWeek(startDate, source);
    const sourceDow: number = dayOfWeekOf(source);
    const natural: CourseEntity[] = courses.filter((c: CourseEntity): boolean => {
      if (c.fixedDate !== null && c.fixedDate !== undefined) {
        return false;
      }
      return c.day === sourceDow && c.inWeek(week);
    });
    return natural.concat(fixed);
  }

  /** Reverse one-step lookup — 对齐 Android HolidayTransferOps.courseDateForDate */
  private static courseDateWithTransfers(date: Date, transfers: HolidayTransferEntry[]): Date | null {
    let hit: HolidayTransferEntry | null = null;
    for (const t of transfers) {
      const tgt: Date | null = parseYmd(t.targetDate);
      if (tgt !== null && sameDay(tgt, date)) {
        hit = t;
      }
    }
    if (hit !== null) {
      const src: Date | null = parseYmd(hit.sourceDate);
      if (src !== null) {
        return src;
      }
    }
    for (const t of transfers) {
      const src: Date | null = parseYmd(t.sourceDate);
      if (src !== null && sameDay(src, date)) {
        return null;
      }
    }
    return date;
  }
}

/**
 * Date/Week utilities — framework-agnostic, unit-test friendly.
 * Rewritten from Kotlin DateUtils.kt for ArkTS.
 */

/** Calculate current week of semester (1-based). Returns 1 if before start. */
export function currentWeek(startDate: string, today?: Date): number {
  try {
    // Android DateUtils.currentWeek: start = mondayOf(parse(startDate)) (issue#5 非周一起始归一)
    const start = mondayOfDate(parseDate(startDate));
    const now = today ?? new Date();
    const days = Math.floor((now.getTime() - start.getTime()) / (1000 * 60 * 60 * 24));
    return Math.max(1, Math.floor(days / 7) + 1);
  } catch (e) {
    console.error('DateUtils: currentWeek parse failed', e);
    return 1;
  }
}

/** 学期状态 — 对应 Kotlin DateUtils.SemesterStatus */
export enum SemesterStatus { BEFORE_START = 0, IN_RANGE = 1, AFTER_END = 2 }

/** 判断今天相对学期的状态 — 对应 Kotlin semesterStatus(startDate, maxWeek, today) */
export function semesterStatus(startDate: string, maxWeek: number, today?: Date): SemesterStatus {
  try {
    const start = mondayOfDate(parseDate(startDate));
    const now = today ?? new Date();
    if (now.getTime() < start.getTime()) {
      return SemesterStatus.BEFORE_START;
    }
    const days = Math.floor((now.getTime() - start.getTime()) / (1000 * 60 * 60 * 24));
    if (Math.floor(days / 7) + 1 > maxWeek) {
      return SemesterStatus.AFTER_END;
    }
    return SemesterStatus.IN_RANGE;
  } catch (e) {
    return SemesterStatus.IN_RANGE;
  }
}

/** Day of week today (1=Monday, 7=Sunday) */
export function todayDayOfWeek(today?: Date): number {
  const d = today ?? new Date();
  // JS getDay: 0=Sun, 1=Mon ... 6=Sat
  return d.getDay() === 0 ? 7 : d.getDay();
}

/** Get specific date from week number and day-of-week */
export function dateOfWeek(startDate: string, week: number, dayOfWeek: number): Date {
  const start = mondayOfDate(parseDate(startDate));
  const d = new Date(start);
  d.setDate(d.getDate() + (week - 1) * 7 + (dayOfWeek - 1));
  return d;
}

/** Date of specified day-of-week within the same week as ref (1=Monday, 7=Sunday) */
export function dateOfWeekDay(ref: Date, dayOfWeek: number): Date {
  const refDow = ref.getDay() === 0 ? 7 : ref.getDay();
  const offset = dayOfWeek - refDow;
  const d = new Date(ref);
  d.setDate(d.getDate() + offset);
  return d;
}

/** ISO week number */
export function isoWeekNumber(date: Date): number {
  const d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
  const dayNum = d.getUTCDay() || 7;
  d.setUTCDate(d.getUTCDate() + 4 - dayNum);
  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  return Math.ceil(((d.getTime() - yearStart.getTime()) / 86400000 + 1) / 7);
}

/** Short date format (MM-dd) */
export function shortDate(date: Date): string {
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${m}-${d}`;
}

/** Full date format (yyyy-MM-dd) */
export function fullDate(date: Date): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}
/** yyyy-MM-dd 且是日历上真实存在的日期; 2026-02-30 这类会被 Date 进位的写法不算 */
export function isValidIsoDate(input: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(input)) { return false; }
  const parts = input.split('-');
  const y = Number(parts[0]);
  const m = Number(parts[1]);
  const d = Number(parts[2]);
  const dt = new Date(y, m - 1, d);
  return dt.getFullYear() === y && dt.getMonth() === m - 1 && dt.getDate() === d;
}
/**
 * yyyy-MM-dd -> snap to that week's Monday (previous-or-same day) -
 * 等同 Android DateUtils.normalizeStartDate。解析失败 -> 原样返回输入, 不猜。
 */
export function normalizeStartDate(input: string): string {
  const parts = input.split('-');
  if (parts.length !== 3) { return input; }
  const y = Number(parts[0]);
  const m = Number(parts[1]);
  const d = Number(parts[2]);
  if (!isFinite(y) || !isFinite(m) || !isFinite(d) || m < 1 || m > 12 || d < 1 || d > 31) {
    return input;
  }
  const dt = new Date(y, m - 1, d);
  if (dt.getFullYear() !== y || dt.getMonth() !== m - 1 || dt.getDate() !== d) {
    return input;
  }
  const dow = dt.getDay(); // 0=Sun..6=Sat
  const daysSinceMonday = dow === 0 ? 6 : dow - 1;
  dt.setDate(dt.getDate() - daysSinceMonday);
  return fullDate(dt);
}

/** Chinese weekday name */
export function chineseDay(dayOfWeek: number): string {
  switch (dayOfWeek) {
    case 1: return '周一';
    case 2: return '周二';
    case 3: return '周三';
    case 4: return '周四';
    case 5: return '周五';
    case 6: return '周六';
    case 7: return '周日';
    default: return '';
  }
}

/** Locale-aware weekday using a day names array */
export function localizedDay(dayOfWeek: number, dayNames: string[]): string {
  const idx = dayOfWeek - 1;
  return (idx >= 0 && idx < dayNames.length) ? dayNames[idx] : '';
}

/** Short date format M/d (no leading zero) */
export function shortDateSlash(date: Date): string {
  return `${date.getMonth() + 1}/${date.getDate()}`;
}

/** Get the Monday of the previous week (for new table start date — matches Android behavior) */
export function fullTimestamp(date: Date): string {
  const pad = (value: number, width: number): string => String(value).padStart(width, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1, 2)}-${pad(date.getDate(), 2)} ` +
    `${pad(date.getHours(), 2)}:${pad(date.getMinutes(), 2)}:${pad(date.getSeconds(), 2)}`;
}

export function lastMondayDate(today?: Date): Date {
  const d = today ?? new Date();
  const dow = d.getDay(); // 0=Sun, 1=Mon ...
  const daysSinceMonday = dow === 0 ? 6 : dow - 1;
  const lastMonday = new Date(d);
  lastMonday.setDate(d.getDate() - daysSinceMonday - 7); // last week's Monday
  return lastMonday;
}

// ─── helpers ──────────────────────────────────────────────

function parseDate(yyyyMMdd: string): Date {
  const parts = yyyyMMdd.split('-');
  const y = Number(parts[0]);
  const m = Number(parts[1]);
  const d = Number(parts[2]);
  if (isNaN(y) || isNaN(m) || isNaN(d)) {
    console.error(`DateUtils: parseDate got NaN from "${yyyyMMdd}"`);
    return new Date(0); // epoch fallback
  }
  return new Date(y, m - 1, d);
}

/** 归一到该日期所在周的周一 (previous-or-same) — Android DateUtils.mondayOf (issue#5) */
function mondayOfDate(date: Date): Date {
  const d = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const dow = d.getDay();
  const daysSinceMonday = dow === 0 ? 6 : dow - 1;
  d.setDate(d.getDate() - daysSinceMonday);
  return d;
}

export class DateUtils {
  static currentWeek(startDate: string, today?: Date): number { return currentWeek(startDate, today); }
  static semesterStatus(startDate: string, maxWeek: number, today?: Date): SemesterStatus { return semesterStatus(startDate, maxWeek, today); }
  static todayDayOfWeek(today?: Date): number { return todayDayOfWeek(today); }
  static dateOfWeek(startDate: string, week: number, day: number): Date { return dateOfWeek(startDate, week, day); }
  static dateOfWeekDay(ref: Date, day: number): Date { return dateOfWeekDay(ref, day); }
  static shortDate(date: Date): string { return shortDate(date); }
  static fullDate(date: Date): string { return fullDate(date); }
  static fullTimestamp(date: Date): string { return fullTimestamp(date); }
  static normalizeStartDate(input: string): string { return normalizeStartDate(input); }
  static isValidIsoDate(input: string): boolean { return isValidIsoDate(input); }
  static chineseDay(day: number): string { return chineseDay(day); }
  static lastMonday(today?: Date): Date { return lastMondayDate(today); }
}

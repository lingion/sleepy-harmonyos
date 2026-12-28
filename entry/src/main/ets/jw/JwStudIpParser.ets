import { JwCourse, jwCourseIsValidTimeRange } from './JwCourse';
import { JwParser } from './JwParser';
import { JwCourseRecord, createCourse } from './JwExplicitScheduleBounds';
import { CalendarDate, dayOfWeekOf, mondayOf, daysBetween, parseJsonOrNull, asJsonObject } from './JwParserSupport';

/**
 * Stud.IP（德语区高校）核心 REST 课表解析器。
 *
 * 对齐安卓 JwStudIpParser.kt（PR #580）。字段语义核实自 Stud.IP 官方 trunk
 * 镜像 tleilax/studip-trunk（GPL-2.0-or-later）的 Schedule.php/schedule.php，
 * 并由三份第三方客户端交叉印证；代码为独立实现，未转抄。
 *
 * tleilax/studip-trunk 49d19b6 的 CalendarScheduleModel 按周一为 0 的列号
 * 筛选显示日, Schedule.php 保留原键, 连续键可能序列化为数组。Semester.php 的
 * seminars_begin 和 seminars_end 是授课期的 Unix 秒数。接口仅提供典型周,
 * 无法区分隔周课和临时停课。
 *
 * 已知限制：本仓库没有用真实 Stud.IP 账号截取过响应验证字段布局。
 */

const WRAPPER_FLAG: string = 'sleepyStudIp';
const KEY_SCHEDULE: string = 'schedule';
const KEY_SEMESTER_BEGIN: string = 'semesterBegin';
const KEY_SEMESTER_END: string = 'semesterEnd';

const CONTENT_NUMBER_PREFIX: RegExp = /^([0-9][0-9.\-]*)\s+(.+)$/;
const TRAILING_PAREN_GROUP: RegExp = /\(([^()]*)\)\s*$/;

export interface StudIpContentSplit {
  name: string;
  teacher: string;
}

export interface StudIpTeachingPeriod {
  monday: CalendarDate;
  firstDay: number;
  lastDay: number;
  weeks: number;
}

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

function isLeapYear(year: number): boolean {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
}

function daysInMonth(year: number, month: number): number {
  const table: number[] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (month === 2 && isLeapYear(year)) {
    return 29;
  }
  return table[month - 1];
}

function calendarDateFromEpochDay(epochDay: number): CalendarDate {
  const d: Date = new Date(epochDay * 86400000);
  const result: CalendarDate = { year: d.getUTCFullYear(), month: d.getUTCMonth() + 1, day: d.getUTCDate() };
  return result;
}

/** 欧盟夏令时规则：3 月最后一个周日 01:00 UTC 起至 10 月最后一个周日 01:00 UTC 止为 CEST（UTC+2）。 */
function lastSundayTransitionEpochSeconds(year: number, month: number): number {
  const lastDay: number = daysInMonth(year, month);
  const lastDayEpoch: number = Math.floor(Date.UTC(year, month - 1, lastDay) / 86400000);
  const dow: number = dayOfWeekOf(calendarDateFromEpochDay(lastDayEpoch));
  const lastSundayEpoch: number = lastDayEpoch - (dow % 7);
  return lastSundayEpoch * 86400 + 3600;
}

/** java.time ZoneId.of("Europe/Berlin") 的本地日期等价（ArkTS 无 IANA 时区表，按欧盟规则手算）。 */
function berlinLocalDate(epochSeconds: number): CalendarDate {
  const year: number = new Date(epochSeconds * 1000).getUTCFullYear();
  const marchTransition: number = lastSundayTransitionEpochSeconds(year, 3);
  const octoberTransition: number = lastSundayTransitionEpochSeconds(year, 10);
  const isSummer: boolean = epochSeconds >= marchTransition && epochSeconds < octoberTransition;
  const offsetSeconds: number = (isSummer ? 2 : 1) * 3600;
  const localEpochDay: number = Math.floor((epochSeconds + offsetSeconds) / 86400);
  return calendarDateFromEpochDay(localEpochDay);
}

/** org.json JSONObject.optBoolean 同构：true/"true"（忽略大小写）才算真，其余一律假。 */
function wrapperFlagTrue(root: Record<string, Object>): boolean {
  const value: Object = root[WRAPPER_FLAG];
  if (typeof value === 'boolean') {
    return value as boolean;
  }
  if (typeof value === 'string') {
    return (value as string).toLowerCase() === 'true';
  }
  return false;
}

/** Kotlin `opt(key)?.toString()?.toIntOrNull()`：数字或纯整数字符串才可解析。 */
function toIntOrNull(value: Object | undefined): number | null {
  if (value === undefined || value === null) {
    return null;
  }
  let text: string;
  if (typeof value === 'number') {
    text = (value as number).toString();
  } else if (typeof value === 'string') {
    text = value as string;
  } else {
    return null;
  }
  if (!/^-?[0-9]+$/.test(text)) {
    return null;
  }
  const parsed: number = parseInt(text, 10);
  return isNaN(parsed) ? null : parsed;
}

/** 对齐 Kotlin hhmmToClock：HHMM 整数（如 915 -> "09:15"），越界返回 null。 */
function hhmmToClock(value: number): string | null {
  if (value < 0) {
    return null;
  }
  const hour: number = Math.floor(value / 100);
  const minute: number = value % 100;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return null;
  }
  return pad2(hour) + ':' + pad2(minute);
}

/** content = "<编号> <课程名> (<教师, ...>)"；编号前缀与教师括号都可能不存在。 */
export function studIpSplitContent(content: string): StudIpContentSplit {
  const prefixMatch: RegExpExecArray | null = CONTENT_NUMBER_PREFIX.exec(content);
  const withoutNumber: string = prefixMatch === null ? content : prefixMatch[2];
  const teacherMatch: RegExpExecArray | null = TRAILING_PAREN_GROUP.exec(withoutNumber);
  let name: string;
  let teacher: string;
  if (teacherMatch === null) {
    name = withoutNumber.trim();
    teacher = '';
  } else {
    name = withoutNumber.substring(0, teacherMatch.index).trim();
    teacher = teacherMatch[1].trim();
  }
  const result: StudIpContentSplit = { name: name, teacher: teacher };
  return result;
}

/** title = "<课型描述>(<教室>)[, (<教室2>)...]"；描述与教室都可能缺失。 */
export function studIpExtractRooms(title: string): string {
  const pattern: RegExp = /\(([^()]*)\)/g;
  const groups: string[] = [];
  let match: RegExpExecArray | null = pattern.exec(title);
  while (match !== null) {
    const value: string = match[1].trim();
    if (value.length > 0) {
      groups.push(value);
    }
    match = pattern.exec(title);
  }
  return groups.join('/');
}

function resolveSchedule(root: Record<string, Object>): Record<string, Object> | null {
  const raw: Object = root[KEY_SCHEDULE];
  if (raw === undefined || raw === null) {
    return null;
  }
  if (Array.isArray(raw)) {
    const arr: Object[] = raw as Object[];
    if (arr.length < 1 || arr.length > 7) {
      return null;
    }
    const converted: Record<string, Object> = {};
    for (let i = 0; i < arr.length; i++) {
      converted[i.toString()] = arr[i];
    }
    return converted;
  }
  if (typeof raw === 'object') {
    return raw as Record<string, Object>;
  }
  return null;
}

/** 星期键须全为 '0'..'6'，且至少一个 bucket 里有一条含 start/end/content/title 的条目。 */
function looksLikeScheduleObject(obj: Record<string, Object>): boolean {
  const keys: string[] = Object.keys(obj);
  for (const key of keys) {
    if (key.length !== 1 || key < '0' || key > '6') {
      return false;
    }
  }
  for (const key of keys) {
    const bucketRaw: Object = obj[key];
    if (typeof bucketRaw !== 'object' || bucketRaw === null || Array.isArray(bucketRaw)) {
      continue;
    }
    const bucket: Record<string, Object> = bucketRaw as Record<string, Object>;
    for (const entryId of Object.keys(bucket)) {
      const entryRaw: Object = bucket[entryId];
      if (typeof entryRaw !== 'object' || entryRaw === null || Array.isArray(entryRaw)) {
        continue;
      }
      const entry: Record<string, Object> = entryRaw as Record<string, Object>;
      if (entry['start'] !== undefined && entry['end'] !== undefined &&
        entry['content'] !== undefined && entry['title'] !== undefined) {
        return true;
      }
    }
  }
  return false;
}

/** 对齐 Kotlin JwStudIpParser.Companion.teachingPeriod：学期边界换算授课周一、首末课日与总周数。 */
export function studIpTeachingPeriod(root: Record<string, Object>): StudIpTeachingPeriod | null {
  if (!wrapperFlagTrue(root)) {
    return null;
  }
  const beginRaw: Object = root[KEY_SEMESTER_BEGIN];
  const endRaw: Object = root[KEY_SEMESTER_END];
  if (typeof beginRaw !== 'number' || typeof endRaw !== 'number') {
    return null;
  }
  const begin: number = beginRaw as number;
  const end: number = endRaw as number;
  if (!Number.isFinite(begin) || !Number.isFinite(end)) {
    return null;
  }
  if (begin <= 0 || end <= begin) {
    return null;
  }
  const first: CalendarDate = berlinLocalDate(begin);
  const last: CalendarDate = berlinLocalDate(end);
  const monday: CalendarDate = mondayOf(first);
  const weeks: number = Math.floor(daysBetween(monday, last) / 7) + 1;
  if (weeks < 1 || weeks > 366) {
    return null;
  }
  const result: StudIpTeachingPeriod = {
    monday: monday,
    firstDay: dayOfWeekOf(first),
    lastDay: dayOfWeekOf(last),
    weeks: weeks
  };
  return result;
}

function parseEntry(entry: Record<string, Object>, day: number, startWeek: number, endWeek: number): JwCourseRecord | null {
  const typeValue: Object = entry['type'];
  if (typeof typeValue !== 'string' || (typeValue as string) !== 'sem') {
    return null;
  }
  const startRaw: number | null = toIntOrNull(entry['start']);
  const endRaw: number | null = toIntOrNull(entry['end']);
  if (startRaw === null || endRaw === null) {
    return null;
  }
  const startTime: string | null = hhmmToClock(startRaw);
  const endTime: string | null = hhmmToClock(endRaw);
  if (startTime === null || endTime === null) {
    return null;
  }
  if (!jwCourseIsValidTimeRange(startTime, endTime)) {
    return null;
  }
  const contentValue: Object = entry['content'];
  if (typeof contentValue !== 'string') {
    return null;
  }
  const content: string = (contentValue as string).trim();
  if (content.length === 0) {
    return null;
  }
  const split: StudIpContentSplit = studIpSplitContent(content);
  if (split.name.length === 0) {
    return null;
  }
  const titleValue: Object = entry['title'];
  const title: string = typeof titleValue === 'string' ? (titleValue as string).trim() : '';
  const room: string = studIpExtractRooms(title);
  return createCourse(split.name, room, split.teacher, day, 1, 2, startWeek, endWeek, 0, startTime, endTime);
}

export class JwStudIpParser extends JwParser {
  private rootCache: Record<string, Object> | null | undefined = undefined;
  private termCache: StudIpTeachingPeriod | null | undefined = undefined;
  private scheduleCache: Record<string, Object> | null | undefined = undefined;

  nameForDiag(): string {
    return 'studip';
  }

  private root(): Record<string, Object> | null {
    if (this.rootCache === undefined) {
      const parsed: Object | null = parseJsonOrNull(this.source);
      const obj: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
      this.rootCache = (obj !== null && wrapperFlagTrue(obj)) ? obj : null;
    }
    return this.rootCache;
  }

  private term(): StudIpTeachingPeriod | null {
    if (this.termCache === undefined) {
      const root: Record<string, Object> | null = this.root();
      this.termCache = root === null ? null : studIpTeachingPeriod(root);
    }
    return this.termCache;
  }

  private schedule(): Record<string, Object> | null {
    if (this.scheduleCache === undefined) {
      const root: Record<string, Object> | null = this.root();
      this.scheduleCache = root === null ? null : resolveSchedule(root);
    }
    return this.scheduleCache;
  }

  confidence(): number {
    const term: StudIpTeachingPeriod | null = this.term();
    const schedule: Record<string, Object> | null = this.schedule();
    if (term !== null && schedule !== null && looksLikeScheduleObject(schedule)) {
      return 90;
    }
    return 0;
  }

  matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['studip:wrapped-schedule-json'] : [];
  }

  generateCourseList(): JwCourse[] {
    const schedule: Record<string, Object> | null = this.schedule();
    const period: StudIpTeachingPeriod | null = this.term();
    if (schedule === null || period === null) {
      return [];
    }
    if (!looksLikeScheduleObject(schedule)) {
      return [];
    }
    const result: JwCourseRecord[] = [];
    for (const key of Object.keys(schedule)) {
      const day: number = parseInt(key, 10) + 1;
      const startWeek: number = day < period.firstDay ? 2 : 1;
      const endWeek: number = period.weeks - (day > period.lastDay ? 1 : 0);
      if (startWeek > endWeek) {
        continue;
      }
      const bucketRaw: Object = schedule[key];
      if (typeof bucketRaw !== 'object' || bucketRaw === null || Array.isArray(bucketRaw)) {
        continue;
      }
      const bucket: Record<string, Object> = bucketRaw as Record<string, Object>;
      for (const entryId of Object.keys(bucket)) {
        const entryRaw: Object = bucket[entryId];
        if (typeof entryRaw !== 'object' || entryRaw === null || Array.isArray(entryRaw)) {
          continue;
        }
        const course: JwCourseRecord | null = parseEntry(entryRaw as Record<string, Object>, day, startWeek, endWeek);
        if (course !== null) {
          result.push(course);
        }
      }
    }
    return result;
  }
}

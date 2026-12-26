/**
 * 课表导出器 — 完整翻译 ScheduleExporter.kt (157L)
 *
 * 支持两种格式：
 * 1. WakeUp 兼容 JSON — 可以被原版 WakeUp app 导入（兼容 schema: name/position/type/day/startNode/step/startWeek/endWeek/color）
 * 2. ICS 日历 — 可以导入到系统日历 / Google Calendar / Apple Calendar
 *
 * 所有函数完整保留：
 *   - exportWakeUpJson / exportWakeUpShareText
 *   - exportIcs
 *   - escapeIcs / dayToIcs / parseNodeTimes
 *   - parseLocalDate / addDays / addWeeks / formatDateCompact / icsTimestamp / hashCode
 */

import { CourseEntity, encodeSelectedWeeks, TimeTableEntity } from '../model/ScheduleData';
import { CourseOccurrences } from '../model/CourseOccurrence';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';

class ExportCourseData {
  name: string = '';
  teacher: string = '';
  position: string = '';
  day: number = 1;
  startNode: number = 1;
  step: number = 1;
  startWeek: number = 1;
  endWeek: number = 20;
  type: number = 0;
  selectedWeeks?: string;
  color: string = '';
  colorMode?: number;
  note?: string;
  alias?: string;
  isIrregularNode?: boolean;
  groupId?: string;
  fixedDate?: string;
  startTime?: string;
  endTime?: string;
}

class ExportTableInfo {
  name: string = '';
  startDate: string = '';
  maxWeek: number = 20;
  nodesPerDay: number = 12;
  time: string = '';
  importSourceJson: string = '';
  jwSchoolSourceJson: string = '';
}

class ExportWakeUpData {
  name: string = '';
  startDate: string = '';
  tableInfo: ExportTableInfo = new ExportTableInfo();
  courses: ExportCourseData[] = [];
}

class ExportShareTableInfo {
  importSourceJson: string = '';
  jwSchoolSourceJson: string = '';
}

class ExportShareData {
  name: string = '';
  startDate: string = '';
  courseDetailJson: string = '';
  tableInfo: ExportShareTableInfo = new ExportShareTableInfo();
}

class TimeNodeData {
  node?: number;
  start: string = '';
  end: string = '';
}

class IcsDayMap {
  day: number = 0;
  code: string = '';
}

function toExportCourse(c: CourseEntity): ExportCourseData {
  const result = new ExportCourseData();
  result.name = c.courseName;
  result.teacher = c.teacher;
  result.position = c.room;
  result.day = c.day;
  result.startNode = c.startNode;
  result.step = c.step;
  result.startWeek = c.startWeek;
  result.endWeek = c.endWeek;
  result.type = c.type;
  if (c.selectedWeeks.trim().length > 0) {
    result.selectedWeeks = c.selectedWeeks;
  }
  result.color = c.color;
  if (c.colorMode !== 0) {
    result.colorMode = c.colorMode;
  }
  if (c.note.length > 0) {
    result.note = c.note;
  }
  if (c.alias.length > 0) {
    result.alias = c.alias;
  }
  if (c.isIrregularNode) {
    result.isIrregularNode = true;
  }
  if (c.groupId.length > 0) {
    result.groupId = c.groupId;
  }
  if (c.fixedDate !== null) {
    result.fixedDate = c.fixedDate;
  }
  if (c.ownTime && c.startTime.trim().length > 0 && c.endTime.trim().length > 0) {
    result.startTime = c.startTime;
    result.endTime = c.endTime;
  }
  return result;
}

/** 对齐 Java URLEncoder.encode(s, "UTF-8")：空格为 +，! ~ ' ( ) 亦被编码 */
function javaUrlEncode(s: string): string {
  return encodeURIComponent(s)
    .replace(/[!'()~]/g, (ch: string): string => '%' + ch.charCodeAt(0).toString(16).toUpperCase())
    .replace(/%20/g, '+');
}

// ─── WakeUp 兼容 JSON 导出 ─────────────────────────────────

/** 导出 WakeUp 兼容 JSON（pretty print，encodeDefaults） */
export function exportWakeUpJson(table: TimeTableEntity, courses: CourseEntity[]): string {
  const courseArr: ExportCourseData[] = courses.map(c => toExportCourse(c));
  const info = new ExportTableInfo();
  info.name = table.name;
  info.startDate = table.startDate;
  info.maxWeek = table.maxWeek;
  info.nodesPerDay = table.nodesPerDay;
  info.time = table.timeJson;
  info.importSourceJson = table.importSourceJson;
  info.jwSchoolSourceJson = table.jwSchoolSourceJson;
  const obj = new ExportWakeUpData();
  obj.name = table.name;
  obj.startDate = table.startDate;
  obj.tableInfo = info;
  obj.courses = courseArr;
  return JSON.stringify(obj, null, 4);
}

/** 导出 WakeUp 分享文本格式 (URL 编码的 JSON 字符串) */
export function exportWakeUpShareText(table: TimeTableEntity, courses: CourseEntity[]): string {
  const courseArr: ExportCourseData[] = courses.map(c => toExportCourse(c));
  const courseDetailJson = JSON.stringify(courseArr, null, 4);
  const root = new ExportShareData();
  root.name = table.name;
  root.startDate = table.startDate;
  root.courseDetailJson = javaUrlEncode(courseDetailJson);
  root.tableInfo.importSourceJson = table.importSourceJson;
  root.tableInfo.jwSchoolSourceJson = table.jwSchoolSourceJson;
  return `【来自Sleepy】\n课程分享：\n\n${JSON.stringify(root, null, 4)}`;
}

// ─── ICS 日历导出 ──────────────────────────────────────────

/**
 * 导出 ICS 日历。
 *
 * 指定周次的课逐周写单次事件, 并用 X-SLEEPY-WEEKS 记下周集合供本应用还原;
 * 其余课用每周或隔周 RRULE。X-SLEEPY-* 扩展字段与安卓端、网页端同名, 其他日历应用会忽略。
 */
export function exportIcs(table: TimeTableEntity, courses: CourseEntity[],
  transfers: HolidayTransferEntry[] = []): string {
  const lines: string[] = [];
  lines.push('BEGIN:VCALENDAR');
  lines.push('VERSION:2.0');
  lines.push('PRODID:-//Sleepy//课程表//ZH');
  lines.push('CALSCALE:GREGORIAN');
  lines.push('METHOD:PUBLISH');
  lines.push(`X-WR-CALNAME:${escapeIcs(table.name)}`);
  lines.push(`X-SLEEPY-START-DATE:${table.startDate}`);
  lines.push(`X-SLEEPY-MAX-WEEK:${table.maxWeek}`);

  const parsedStart: Date | null = parseLocalDate(table.startDate);
  if (parsedStart === null) {
    lines.push('END:VCALENDAR');
    return foldIcsLines(lines);
  }
  const start: Date = mondayOf(parsedStart);
  const nodeTimes: Map<number, [string, string]> = parseNodeTimes(table.timeJson);

  if (transfers.length > 0) {
    // 调休后的实际日期逐次写出; 只有本来就指定日期的课带固定日期标记
    for (const date of CourseOccurrences.dates(table, transfers)) {
      const day: Date | null = parseLocalDate(date);
      if (day === null) {
        continue;
      }
      for (const c of HolidayTransferOps.coursesForDate(date, table.startDate, table.maxWeek, courses, transfers)) {
        pushIcsEvent(lines, nodeTimes, c, day, '', `-${date}`,
          c.fixedDate !== null ? `X-SLEEPY-FIXED-DATE:${date}` : '');
      }
    }
    lines.push('END:VCALENDAR');
    return foldIcsLines(lines);
  }

  for (const c of courses) {
    const fixedDay: Date | null = c.fixedDate !== null ? parseLocalDate(c.fixedDate) : null;
    if (fixedDay !== null) {
      pushIcsEvent(lines, nodeTimes, c, fixedDay, '', `-${c.fixedDate}`, `X-SLEEPY-FIXED-DATE:${c.fixedDate}`);
      continue;
    }
    const explicit: Set<number> | null = c.type === 3 ? c.explicitWeeks() : null;
    if (explicit !== null) {
      const marker: string = `X-SLEEPY-WEEKS:${escapeIcs(encodeSelectedWeeks(explicit))}`;
      const weeks: number[] = Array.from(explicit).sort((a: number, b: number): number => a - b);
      for (const week of weeks) {
        pushIcsEvent(lines, nodeTimes, c, dateOfWeekDay(start, week, c.day), '', `-w${week}`, marker);
      }
      continue;
    }
    // 单双周按起止周奇偶选第一个实际发生周
    let firstWeek: number = c.startWeek;
    if (c.type === 1) {
      firstWeek = c.startWeek % 2 === 1 ? c.startWeek : c.startWeek + 1;
    } else if (c.type === 2) {
      firstWeek = c.startWeek % 2 === 0 ? c.startWeek : c.startWeek + 1;
    }
    if (firstWeek > c.endWeek) {
      continue;
    }
    const byDay: string | null = dayToIcs(c.day);
    const interval: string = (c.type === 1 || c.type === 2) ? ';INTERVAL=2' : '';
    const until: string = `;UNTIL=${formatDateCompact(dateOfWeekDay(start, c.endWeek, c.day))}T235959Z`;
    const rrule: string = `RRULE:FREQ=WEEKLY${byDay !== null ? `;BYDAY=${byDay}` : ''}${interval}${until}`;
    pushIcsEvent(lines, nodeTimes, c, dateOfWeekDay(start, firstWeek, c.day), rrule, '', '');
  }
  lines.push('END:VCALENDAR');
  return foldIcsLines(lines);
}

/** 写一个 VEVENT。rrule 与 extra 为空串时不写该行。 */
function pushIcsEvent(lines: string[], nodeTimes: Map<number, [string, string]>, c: CourseEntity, date: Date,
  rrule: string, uidSuffix: string, extra: string): void {
  // 自定义时间的课用自身时间, 否则按节次号反查(作息表可能稀疏或含第 0 节)
  const own: boolean = c.ownTime && c.startTime.trim().length > 0 && c.endTime.trim().length > 0;
  const nodeStart: string | undefined = nodeTimes.get(c.startNode)?.[0];
  const nodeEnd: string | undefined = nodeTimes.get(c.startNode + c.step - 1)?.[1];
  let startTime: string = '080000';
  let endTime: string = '090000';
  let missing: boolean = false;
  if (own) {
    startTime = compactTime(c.startTime);
    endTime = compactTime(c.endTime);
  } else if (nodeStart !== undefined && nodeEnd !== undefined) {
    startTime = nodeStart;
    endTime = nodeEnd;
  } else {
    missing = true;
  }
  const ymd: string = formatDateCompact(date);
  lines.push('BEGIN:VEVENT');
  lines.push(`UID:${c.id}-${hashCode(c.courseName)}${uidSuffix}@sleepy`);
  lines.push(`DTSTAMP:${icsTimestamp()}`);
  lines.push(`DTSTART:${ymd}T${startTime}`);
  lines.push(`DTEND:${ymd}T${endTime}`);
  if (rrule.length > 0) {
    lines.push(rrule);
  }
  lines.push(`SUMMARY:${escapeIcs(c.courseName)}`);
  if (c.room.trim().length > 0) {
    lines.push(`LOCATION:${escapeIcs(c.room)}`);
  }
  // 布局固定为 节次、教室、教师、自定义时间, 空项保留空行, 与 WakeUp 按行号读取一致
  const ownTimeLine: string = own ? `\\n${c.startTime}-${c.endTime}` : '';
  lines.push(`DESCRIPTION:第${c.startNode} - ${c.startNode + c.step - 1}节\\n${escapeIcs(c.room)}` +
    `\\n${escapeIcs(c.teacher)}${ownTimeLine}`);
  lines.push(`X-SLEEPY-TEACHER:${escapeIcs(c.teacher)}`);
  lines.push(`X-SLEEPY-NOTE:${escapeIcs(c.note)}`);
  if (own) {
    lines.push('X-SLEEPY-OWN-TIME:TRUE');
  }
  // 占位时间不是真实作息, 再导入时不得收进节次表
  if (missing) {
    lines.push('X-SLEEPY-NO-TIME:TRUE');
  }
  if (extra.length > 0) {
    lines.push(extra);
  }
  lines.push('END:VEVENT');
}

/** RFC 5545: 行尾 CRLF, 单行超过 75 字节时折行(续行以空格开头), 不拆开码点。 */
function foldIcsLines(lines: string[]): string {
  let out: string = '';
  for (const line of lines) {
    let bytes: number = 0;
    for (const ch of line) {
      const code: number = ch.codePointAt(0) ?? 0;
      const size: number = code < 0x80 ? 1 : (code < 0x800 ? 2 : (code < 0x10000 ? 3 : 4));
      if (bytes + size > 75) {
        out += '\r\n ';
        bytes = 1;
      }
      out += ch;
      bytes += size;
    }
    out += '\r\n';
  }
  return out;
}

/** 学期第 week 周星期 day 的日期, start 为第一周的周一 */
function dateOfWeekDay(start: Date, week: number, day: number): Date {
  return addDays(addWeeks(start, week - 1), day - 1);
}

/** 学期起始日规范化为所在周一 (对齐 Android .with(DayOfWeek.MONDAY)) */
function mondayOf(d: Date): Date {
  const dow: number = d.getDay() === 0 ? 7 : d.getDay();
  return addDays(d, 1 - dow);
}

/** "HH:mm" → "HHmmss" */
function compactTime(hhmm: string): string {
  const t: string = hhmm.replace(':', '').trim();
  return t.length === 4 ? `${t}00` : t;
}

// ─── ICS 辅助函数 ──────────────────────────────────────────

function escapeIcs(s: string): string {
  return s.replace(/\r\n?/g, '\n').replace(/\\/g, '\\\\').replace(/,/g, '\\,').replace(/;/g, '\\;').replace(/\n/g, '\\n');
}

function dayToIcs(day: number): string | null {
  const maps: IcsDayMap[] = [];
  const a = new IcsDayMap(); a.day = 1; a.code = 'MO'; maps.push(a);
  const b = new IcsDayMap(); b.day = 2; b.code = 'TU'; maps.push(b);
  const c = new IcsDayMap(); c.day = 3; c.code = 'WE'; maps.push(c);
  const d = new IcsDayMap(); d.day = 4; d.code = 'TH'; maps.push(d);
  const e = new IcsDayMap(); e.day = 5; e.code = 'FR'; maps.push(e);
  const f = new IcsDayMap(); f.day = 6; f.code = 'SA'; maps.push(f);
  const g = new IcsDayMap(); g.day = 7; g.code = 'SU'; maps.push(g);
  const found = maps.find(item => item.day === day);
  return found ? found.code : null;
}

/** 解析 timeJson 为 节次号 → [startCompact, endCompact]; 行序不代表节次号(课前节次排在最前) */
function parseNodeTimes(timeJson: string): Map<number, [string, string]> {
  const times: Map<number, [string, string]> = new Map<number, [string, string]>();
  try {
    const arr: TimeNodeData[] = JSON.parse(timeJson);
    if (!Array.isArray(arr)) return times;
    arr.forEach((o: TimeNodeData, i: number): void => {
      const start = (o.start ?? '00:00').replace(':', '');
      const end = (o.end ?? '00:00').replace(':', '');
      const startCompact = start.length === 4 ? `${start}00` : start;
      const endCompact = end.length === 4 ? `${end}00` : end;
      times.set(o.node ?? (i + 1), [startCompact, endCompact] as [string, string]);
    });
  } catch (e) {
    console.error('ScheduleExporter: parseTimePairs failed', e);
  }
  return times;
}

/** 解析 "yyyy-MM-dd" 为 Date */
function parseLocalDate(s: string): Date | null {
  try {
    const d = new Date(s + 'T00:00:00');
    if (isNaN(d.getTime())) return null;
    return d;
  } catch (e) {
    console.error('ScheduleExporter: parseLocalDate failed', e);
    return null;
  }
}

/** 日期 + 天数 */
function addDays(date: Date, days: number): Date {
  const d = new Date(date);
  d.setDate(d.getDate() + days);
  return d;
}

/** 日期 + 周数 */
function addWeeks(date: Date, weeks: number): Date {
  return addDays(date, weeks * 7);
}

/** 格式化为 yyyyMMdd */
function formatDateCompact(d: Date): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}${m}${day}`;
}

/** ICS DTSTAMP 格式 */
function icsTimestamp(): string {
  const now = new Date();
  return now.toISOString().replace(/[^0-9TZ]/g, '').substring(0, 15) + 'Z';
}

/** 简单字符串 hash（保留 Kotlin hashCode 逻辑） */
function hashCode(s: string): number {
  let hash = 0;
  for (let i = 0; i < s.length; i++) {
    const chr = s.charCodeAt(i);
    hash = ((hash << 5) - hash) + chr;
    hash |= 0; // Convert to 32bit integer
  }
  return hash;
}

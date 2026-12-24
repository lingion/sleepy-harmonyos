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

import { BreakOption, CourseEntity, SmartPeriodConfig, TimeSlotRow, TimeTableEntity } from '../model/ScheduleData';
import { copyCourse, CourseOccurrences } from '../model/CourseOccurrence';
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
  note?: string;
  alias?: string;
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
  if (c.note.length > 0) {
    result.note = c.note;
  }
  if (c.alias.length > 0) {
    result.alias = c.alias;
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

/** 导出 ICS 日历 */
export function exportIcs(table: TimeTableEntity, courses: CourseEntity[],
  transfers: HolidayTransferEntry[] = []): string {
  const lines: string[] = [];
  lines.push('BEGIN:VCALENDAR');
  lines.push('VERSION:2.0');
  lines.push('PRODID:-//Sleepy//课程表//ZH');
  lines.push('CALSCALE:GREGORIAN');
  lines.push('METHOD:PUBLISH');
  lines.push(`X-WR-CALNAME:${table.name}`);

  const parsedStart: Date | null = parseLocalDate(table.startDate);
  if (parsedStart === null) {
    lines.push('END:VCALENDAR');
    return lines.join('\n') + '\n';
  }
  const start: Date = mondayOf(parsedStart);
  const nodeTimes: Map<number, [string, string]> = parseNodeTimes(table.timeJson);
  const laterRuns: Set<CourseEntity> = new Set<CourseEntity>();
  const exported: CourseEntity[] = transfers.length === 0
    ? splitExplicitWeeks(courses, laterRuns) : expandTransferred(table, courses, transfers);

  for (const c of exported) {
    let firstWeek: number = c.startWeek;
    if (c.type === 1) {
      firstWeek = c.startWeek % 2 === 1 ? c.startWeek : c.startWeek + 1;
    } else if (c.type === 2) {
      firstWeek = c.startWeek % 2 === 0 ? c.startWeek : c.startWeek + 1;
    }
    if (firstWeek > c.endWeek) {
      continue;
    }

    const fixedDate: string | null = c.fixedDate;
    const fixedParsed: Date | null = fixedDate !== null ? parseLocalDate(fixedDate) : null;
    const startDate: Date = fixedParsed !== null
      ? fixedParsed : addDays(addWeeks(start, firstWeek - 1), c.day - 1);
    const endDate: Date = fixedParsed !== null
      ? fixedParsed : addDays(addWeeks(start, c.endWeek - 1), c.day - 1);

    const hasOwnTime: boolean = c.ownTime && c.startTime.trim().length > 0 && c.endTime.trim().length > 0;
    let startTime: string;
    let endTime: string;
    if (hasOwnTime) {
      startTime = compactTime(c.startTime);
      endTime = compactTime(c.endTime);
    } else {
      startTime = nodeTimes.get(c.startNode)?.[0] ?? '080000';
      endTime = nodeTimes.get(c.startNode + c.step - 1)?.[1] ?? '090000';
    }

    const startDateStr: string = formatDateCompact(startDate);
    const endDateStr: string = formatDateCompact(endDate);
    const dtStart: string = `${startDateStr}T${startTime}`;
    const dtEnd: string = `${startDateStr}T${endTime}`;
    const byDay: string | null = dayToIcs(c.day);
    const interval: string = (c.type === 1 || c.type === 2) ? ';INTERVAL=2' : '';
    const until: string = `;UNTIL=${endDateStr}T235959Z`;
    const uidSuffix: string = fixedDate !== null ? `-${fixedDate}`
      : (laterRuns.has(c) ? `-w${c.startWeek}` : '');

    lines.push('BEGIN:VEVENT');
    lines.push(`UID:${c.id}-${hashCode(c.courseName)}${uidSuffix}@sleepy`);
    lines.push(`DTSTAMP:${icsTimestamp()}`);
    lines.push(`DTSTART:${dtStart}`);
    lines.push(`DTEND:${dtEnd}`);
    if (fixedDate === null) {
      if (byDay !== null) {
        lines.push(`RRULE:FREQ=WEEKLY;BYDAY=${byDay}${interval}${until}`);
      } else {
        lines.push(`RRULE:FREQ=WEEKLY${interval}${until}`);
      }
    }
    lines.push(`SUMMARY:${escapeIcs(c.courseName)}`);
    if (c.room.trim().length > 0) {
      lines.push(`LOCATION:${escapeIcs(c.room)}`);
    }
    // 导入端按行号读: 第 2 行教室、第 3 行教师、第 4 行自定义时间; 后面还有内容时空字段要占位
    const detail: string[] = [`第${c.startNode} - ${c.startNode + c.step - 1}节`,
      c.room.trim().length > 0 ? escapeIcs(c.room) : '',
      c.teacher.trim().length > 0 ? escapeIcs(c.teacher) : '',
      hasOwnTime ? `${c.startTime}-${c.endTime}` : ''];
    while (detail.length > 1 && detail[detail.length - 1].length === 0) {
      detail.pop();
    }
    lines.push(`DESCRIPTION:${detail.join('\\n')}`);
    lines.push('END:VEVENT');
  }
  lines.push('END:VCALENDAR');
  return lines.join('\n') + '\n';
}

/**
 * 指定周次的课程按连续段拆成多条每周课, 否则 RRULE 会覆盖整个起止区间。
 * 第二段起记入 laterRuns, 用来区分同一课程的 UID。
 */
function splitExplicitWeeks(courses: CourseEntity[], laterRuns: Set<CourseEntity>): CourseEntity[] {
  const out: CourseEntity[] = [];
  for (const c of courses) {
    const explicit: Set<number> | null = c.type === 3 && c.fixedDate === null ? c.explicitWeeks() : null;
    if (explicit === null) {
      out.push(c);
      continue;
    }
    const weeks: number[] = Array.from(explicit).sort((a: number, b: number): number => a - b);
    let first: number = 0;
    for (let i: number = 0; i < weeks.length; i++) {
      if (i + 1 < weeks.length && weeks[i + 1] === weeks[i] + 1) {
        continue;
      }
      const run: CourseEntity = copyCourse(c);
      run.type = 0;
      run.selectedWeeks = '';
      run.startWeek = weeks[first];
      run.endWeek = weeks[i];
      if (first > 0) {
        laterRuns.add(run);
      }
      out.push(run);
      first = i + 1;
    }
  }
  return out;
}

/** 调休展开 — 对齐 Android exportIcs: 按 CourseOccurrences.dates 逐日取课并固定为单次事件 */
function expandTransferred(table: TimeTableEntity, courses: CourseEntity[],
  transfers: HolidayTransferEntry[]): CourseEntity[] {
  const out: CourseEntity[] = [];
  for (const date of CourseOccurrences.dates(table, transfers)) {
    const rows: CourseEntity[] = HolidayTransferOps.coursesForDate(
      date, table.startDate, table.maxWeek, courses, transfers);
    for (const row of rows) {
      const copy: CourseEntity = copyCourse(row);
      copy.fixedDate = date;
      out.push(copy);
    }
  }
  return out;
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
  return s.replace(/\\/g, '\\\\').replace(/,/g, '\\,').replace(/;/g, '\\;').replace(/\n/g, '\\n');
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

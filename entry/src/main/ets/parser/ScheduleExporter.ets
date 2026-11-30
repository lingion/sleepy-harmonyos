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

class ExportCourseData {
  name: string = '';
  teacher: string = '';
  position: string = '';
  note: string = '';
  day: number = 1;
  startNode: number = 1;
  step: number = 1;
  startWeek: number = 1;
  endWeek: number = 20;
  type: number = 0;
  color: string = '';
}

class ExportTableInfo {
  name: string = '';
  startDate: string = '';
  maxWeek: number = 20;
  nodesPerDay: number = 12;
  time: string = '';
}

class ExportWakeUpData {
  name: string = '';
  startDate: string = '';
  tableInfo: ExportTableInfo = new ExportTableInfo();
  courses: ExportCourseData[] = [];
}

class ExportShareData {
  name: string = '';
  startDate: string = '';
  courseDetailJson: string = '';
}

class TimeNodeData {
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
  result.note = c.note;
  result.day = c.day;
  result.startNode = c.startNode;
  result.step = c.step;
  result.startWeek = c.startWeek;
  result.endWeek = c.endWeek;
  result.type = c.type;
  result.color = c.color;
  return result;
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
  const obj = new ExportWakeUpData();
  obj.name = table.name;
  obj.startDate = table.startDate;
  obj.tableInfo = info;
  obj.courses = courseArr;
  return JSON.stringify(obj, null, 2);
}

/** 导出 WakeUp 分享文本格式 (URL 编码的 JSON 字符串) */
export function exportWakeUpShareText(table: TimeTableEntity, courses: CourseEntity[]): string {
  const courseArr: ExportCourseData[] = courses.map(c => toExportCourse(c));
  const courseDetailJson = JSON.stringify(courseArr);
  const root = new ExportShareData();
  root.name = table.name;
  root.startDate = table.startDate;
  root.courseDetailJson = encodeURIComponent(courseDetailJson);
  return `【来自Sleepy】\n课程分享：\n\n${JSON.stringify(root)}`;
}

// ─── ICS 日历导出 ──────────────────────────────────────────

/** 导出 ICS 日历 */
export function exportIcs(table: TimeTableEntity, courses: CourseEntity[]): string {
  const lines: string[] = [];
  lines.push('BEGIN:VCALENDAR');
  lines.push('VERSION:2.0');
  lines.push('PRODID:-//Sleepy//课程表//ZH');
  lines.push('CALSCALE:GREGORIAN');
  lines.push('METHOD:PUBLISH');
  lines.push(`X-WR-CALNAME:${table.name}`);

  // 简化：每门课生成一个 VEVENT，根据节次推算时间
  const start = parseLocalDate(table.startDate);
  if (!start) {
    lines.push('END:VCALENDAR');
    return lines.join('\n');
  }

  const nodeStartTimes = parseNodeTimes(table.timeJson);

  for (const c of courses) {
    const startDate = addWeeks(addDays(start, c.day - 1), c.startWeek - 1);
    const endDateLimit = addWeeks(addDays(start, c.day - 1), c.endWeek - 1);

    const startTime = nodeStartTimes[c.startNode - 1]?.[0] ?? '080000';
    const endTime = nodeStartTimes[c.startNode + c.step - 2]?.[1] ?? '090000';

    const startDateStr = formatDateCompact(startDate);
    const endDateStr = formatDateCompact(endDateLimit);
    const dtStart = `${startDateStr}T${startTime}`;
    const dtEnd = `${startDateStr}T${endTime}`;

    const byDay = dayToIcs(c.day);

    lines.push('BEGIN:VEVENT');
    lines.push(`UID:${c.id}-${hashCode(c.courseName)}@wakeup-pure`);
    lines.push(`DTSTAMP:${icsTimestamp()}`);
    lines.push(`DTSTART:${dtStart}`);
    lines.push(`DTEND:${dtEnd}`);
    if (byDay) {
      lines.push(`RRULE:FREQ=WEEKLY;BYDAY=${byDay};UNTIL=${endDateStr}T235959Z`);
    } else {
      lines.push(`RRULE:FREQ=WEEKLY;UNTIL=${endDateStr}T235959Z`);
    }
    lines.push(`SUMMARY:${escapeIcs(c.courseName)}`);
    if (c.room.length > 0) {
      lines.push(`LOCATION:${escapeIcs(c.room)}`);
    }
    if (c.teacher.length > 0) {
      lines.push(`DESCRIPTION:老师：${escapeIcs(c.teacher)}`);
    }
    lines.push('END:VEVENT');
  }
  lines.push('END:VCALENDAR');
  return lines.join('\n');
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

/** 解析 timeJson 为 [startCompact, endCompact][] */
function parseNodeTimes(timeJson: string): [string, string][] {
  try {
    const arr: TimeNodeData[] = JSON.parse(timeJson);
    if (!Array.isArray(arr)) return [];
    return arr.map(o => {
      const start = (o.start ?? '00:00').replace(':', '');
      const end = (o.end ?? '00:00').replace(':', '');
      const startCompact = start.length === 4 ? `${start}00` : start;
      const endCompact = end.length === 4 ? `${end}00` : end;
      return [startCompact, endCompact] as [string, string];
    });
  } catch (e) {
    console.error('ScheduleExporter: parseTimePairs failed', e);
    return [];
  }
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
  return Math.abs(hash);
}
import { CourseEntity, TimeTableEntity, NodeTime, parseNodes } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';

const XIAOAI_H5_URL: string = 'https://i.ai.mi.com/h5/precache/ai-schedule/';
const SOURCE: string = 'sleepy';

export class XiaoaiMissingPeriodTimeException extends Error {
  readonly courseName: string;
  readonly period: number;

  constructor(courseName: string, period: number) {
    super('Missing time for period ' + period + ' used by ' + courseName);
    this.courseName = courseName;
    this.period = period;
  }
}

class XiaoaiSection {
  node: number = 0;
  startTime: string = '';
  endTime: string = '';
}

class XiaoaiParserResource {
  courseInfos: Object[] = [];
  timerRes: Record<string, Object> = {};
}

class XiaoaiCourseInfo {
  name: string = '';
  teacher: string = '';
  position: string = '';
  day: number = 0;
  weeks: number[] = [];
  sections: number[] = [];
}

class XiaoaiSectionOutput {
  section: number = 0;
  startTime: string = '';
  endTime: string = '';
}

export function xiaoaiDeepLink(presetData: string): string {
  return 'voiceassist://aiweb/?source=sleepy&flag=268468224' +
    '&url=' + encodeURIComponent(XIAOAI_H5_URL) +
    '&presetData=' + encodeURIComponent(presetData);
}

export function buildXiaoaiPresetData(table: TimeTableEntity, courses: CourseEntity[],
  periodTable: PeriodTableEntity | null): string {
  const timeJson: string = periodTable === null ? table.timeJson : periodTable.timeJson;
  const sections: XiaoaiSection[] = parseTimerSections(timeJson);
  validate(table, courses, timeJson, sections);
  const counts: number[] = sessionCounts(sections);
  const importData: Record<string, Object> = {
    'isV2': true,
    'errorCode': 0,
    'schoolName': table.name,
    'parserRes': parserResource,
    'timerRes': timerResource(table, sections, counts),
    'feedbackId': 'sleepy_' + Date.now().toString(),
    'source': SOURCE,
    'status': 'native',
    'id': 'sleepy',
    't': Date.now().toString()
  };
  const wrapper: Record<string, Object> = {};
  wrapper['importData'] = JSON.stringify(importData);
  return JSON.stringify(wrapper);
}

function parserResource(courses: CourseEntity[], sections: XiaoaiSection[]): XiaoaiParserResource {
  const resource: XiaoaiParserResource = new XiaoaiParserResource();
  resource.courseInfos = courseInfos(courses, sections);
  return resource;
}

function validate(table: TimeTableEntity, courses: CourseEntity[], sourceTimeJson: string,
  sourceSections: XiaoaiSection[]): void {
  if (table.maxWeek < 1 || table.maxWeek > 30) {
    throw new RangeError('maxWeek');
  }
  if (courses.length === 0 || sourceSections.length === 0) {
    throw new RangeError('empty schedule');
  }
  const sections: XiaoaiSection[] = sourceSections.slice().sort((left: XiaoaiSection,
    right: XiaoaiSection): number => left.node - right.node);
  for (let index = 0; index < sections.length; index++) {
    const current: XiaoaiSection = sections[index];
    const startMinutes: number = clockMinutes(current.startTime);
    if (current.node !== index + 1 || startMinutes < 0 || clockMinutes(current.endTime) <= startMinutes) {
      throw new RangeError('invalid section');
    }
    if (index > 0 && startMinutes < clockMinutes(sections[index - 1].endTime)) {
      throw new RangeError('section overlap');
    }
  }
  const counts: number[] = sessionCounts(sections);
  if (counts[0] < 1 || counts[0] > 10 || counts[1] < 0 || counts[1] > 10 ||
    counts[2] < 0 || counts[2] > 10) {
    throw new RangeError('invalid session split');
  }
  for (const course of courses) {
    if (course.day < 1 || course.day > 7 || course.startWeek < 1 || course.startWeek > 30 ||
      course.endWeek < course.startWeek || course.endWeek > 30 || expandWeeks(course).length === 0) {
      throw new RangeError('invalid course weeks');
    }
    const normalized: CourseEntity = course.normalizeNode(sourceTimeJson);
    const endNode: number = normalized.startNode + normalized.step - 1;
    if (normalized.startNode < 1 || normalized.step < 1 || endNode > sections.length) {
      throw new XiaoaiMissingPeriodTimeException(course.courseName,
        Math.max(normalized.startNode, sections.length + 1));
    }
  }
}

function courseInfos(courses: CourseEntity[], sourceSections: XiaoaiSection[]): Object[] {
  const sections: XiaoaiSection[] = sourceSections.slice().sort((left: XiaoaiSection,
    right: XiaoaiSection): number => left.node - right.node);
  const canonical: string = canonicalTimeJson(sections);
  const output: Object[] = [];
  for (const course of courses) {
    const normalized: CourseEntity = course.normalizeNode(canonical);
    const sectionsForCourse: number[] = [];
    for (let node = normalized.startNode; node <= normalized.startNode + normalized.step - 1; node++) {
      sectionsForCourse.push(node);
    }
    const info: XiaoaiCourseInfo = new XiaoaiCourseInfo();
    info.name = course.courseName;
    info.teacher = course.teacher;
    info.position = course.room;
    info.day = course.day;
    info.weeks = expandWeeks(course);
    info.sections = sectionsForCourse;
    output.push(info);
  }
  return output;
}

function expandWeeks(course: CourseEntity): number[] {
  const weeks: number[] = [];
  for (let week = course.startWeek; week <= course.endWeek; week++) {
    if (course.inWeek(week)) {
      weeks.push(week);
    }
  }
  return weeks;
}

function parseTimerSections(timeJson: string): XiaoaiSection[] {
  if (timeJson.trim().length === 0) {
    return [];
  }
  try {
    const parsed: NodeTime[] = parseNodes(timeJson);
    const output: XiaoaiSection[] = [];
    for (let index = 0; index < parsed.length; index++) {
      const row: NodeTime = parsed[index];
      const section: XiaoaiSection = new XiaoaiSection();
      section.node = row.node > 0 ? row.node : index + 1;
      section.startTime = row.start;
      section.endTime = row.end;
      output.push(section);
    }
    return output;
  } catch (error) {
    return [];
  }
}

function timerResource(table: TimeTableEntity, sourceSections: XiaoaiSection[],
  counts: number[]): Record<string, Object> {
  const sections: XiaoaiSection[] = sourceSections.slice().sort((left: XiaoaiSection,
    right: XiaoaiSection): number => left.node - right.node);
  const sectionOutput: Object[] = [];
  for (const section of sections) {
    const output: XiaoaiSectionOutput = new XiaoaiSectionOutput();
    output.section = section.node;
    output.startTime = section.startTime;
    output.endTime = section.endTime;
    sectionOutput.push(output);
  }
  return {
    'totalWeek': table.maxWeek,
    'startSemester': startSemesterMillis(table.startDate),
    'startWithSunday': false,
    'showWeekend': true,
    'forenoon': counts[0],
    'afternoon': counts[1],
    'night': counts[2],
    'sections': sectionOutput
  };
}

function sessionCounts(sections: XiaoaiSection[]): number[] {
  const morning: Set<number> = new Set<number>();
  const afternoon: Set<number> = new Set<number>();
  const night: Set<number> = new Set<number>();
  for (const section of sections) {
    const minutes: number = clockMinutes(section.startTime);
    if (minutes >= 0 && minutes < 780) {
      morning.add(section.node);
    } else if (minutes >= 780 && minutes < 1080) {
      afternoon.add(section.node);
    } else {
      night.add(section.node);
    }
  }
  return [morning.size, afternoon.size, night.size];
}

function canonicalTimeJson(sections: XiaoaiSection[]): string {
  const rows: Object[] = [];
  for (const section of sections) {
    const row: NodeTime = new NodeTime(section.node, section.startTime, section.endTime);
    rows.push(row);
  }
  return JSON.stringify(rows);
}

function clockMinutes(value: string): number {
  if (!/^[0-9]{2}:[0-9]{2}$/.test(value)) {
    return -1;
  }
  const parts: string[] = value.split(':');
  const hour: number = Number(parts[0]);
  const minute: number = Number(parts[1]);
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return -1;
  }
  return hour * 60 + minute;
}

function startSemesterMillis(startDate: string): string {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(startDate)) {
    throw new RangeError('startDate');
  }
  const date: Date = new Date(startDate + 'T00:00:00+08:00');
  return date.getTime().toString();
}

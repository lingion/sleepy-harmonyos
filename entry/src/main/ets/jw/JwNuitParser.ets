import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent, parseJsonOrNull } from './JwParserSupport';

/**
 * Port of the Android JwNuitParser.kt.
 *
 * NUIT Wisedu course objects and their classDateAndPlace strings.
 */
export class JwNuitParser extends JwParser {

  override nameForDiag(): string {
    return 'JwNuitParser';
  }

  override generateCourseList(): JwCourse[] {
    const root: Record<string, Object> | null = jsonRoot(this.source);
    if (root === null) {
      return [];
    }
    const rows: Object[] | null = asJsonArray(root['datas']);
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of rows) {
      const obj: Record<string, Object> | null = asJsonObject(row);
      if (obj === null) {
        continue;
      }
      const name: string = jsonString(obj, 'courseName');
      const details: string = jsonString(obj, 'classDateAndPlace');
      if (name.length === 0 || details.length === 0) {
        continue;
      }
      for (const appointment of appointments(details)) {
        for (const course of parseDetail(name, appointment)) {
          output.push(course);
        }
      }
    }
    return output;
  }

  override confidence(): number {
    const root: Record<string, Object> | null = jsonRoot(this.source);
    if (root === null) {
      return 0;
    }
    const rows: Object[] | null = asJsonArray(root['datas']);
    if (rows !== null && this.source.indexOf('classDateAndPlace') >= 0) {
      return 90;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const features: string[] = [];
    if (this.source.indexOf('student/courses.do') >= 0) {
      features.push('student/courses.do');
    }
    if (this.source.indexOf('classDateAndPlace') >= 0) {
      features.push('classDateAndPlace');
    }
    if (this.source.indexOf('courseName') >= 0) {
      features.push('courseName');
    }
    return features;
  }
}

/** Parses the source as a JSON object, or null when it is not one. */
function jsonRoot(source: string): Record<string, Object> | null {
  const parsed: Object | null = parseJsonOrNull(source);
  return parsed === null ? null : asJsonObject(parsed);
}

/** The primitive string content of a JSON object field, trimmed. */
function jsonString(obj: Record<string, Object>, key: string): string {
  const content: string | null = jsonContent(obj[key]);
  return content === null ? '' : content.trim();
}

/**
 * Find each complete four-field prefix before considering commas in its room.
 */
function appointments(details: string): string[] {
  const prefix: RegExp = new RegExp(
    '(?:^|[,，])\\s*([0-9][^/]*?)/\\s*星期[一二三四五六日]\\s*/\\s*第\\d+节-第\\d+节\\s*/\\s*[^/]+?\\[主讲]\\s*/');
  const starts: RegExpExecArray[] = [];
  const global: RegExp = new RegExp(prefix.source, 'g');
  let match: RegExpExecArray | null = global.exec(details);
  while (match !== null) {
    starts.push(match);
    match = global.exec(details);
  }
  const result: string[] = [];
  for (let index = 0; index < starts.length; index++) {
    const from: number = starts[index].index;
    const to: number = index + 1 < starts.length ? starts[index + 1].index : details.length;
    result.push(details.substring(from, to).replace(/^[,，]/, '').trim());
  }
  return result;
}

/** One appointment string → the courses it declares. */
function parseDetail(name: string, detail: string): JwCourseRecord[] {
  const pattern: RegExp = new RegExp(
    '(.+?)\\s*/\\s*星期([一二三四五六日])\\s*/\\s*第(\\d+)节-第(\\d+)节\\s*/\\s*(.+?)\\[主讲]\\s*/\\s*(.+)');
  const match: RegExpExecArray | null = new RegExp('^' + pattern.source + '$').exec(detail.trim());
  if (match === null) {
    return [];
  }
  const weeks: number[] = parseWeeks(match[1]);
  const day: number = dayOf(match[2]);
  if (day === 0) {
    return [];
  }
  const start: number = parseInt(match[3], 10);
  const end: number = parseInt(match[4], 10);
  if (isNaN(start) || isNaN(end)) {
    return [];
  }
  if (start < 1 || start > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
    end < start || end > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
    return [];
  }
  const teacher: string = match[5].trim();
  const room: string = match[6].trim();
  const output: JwCourseRecord[] = [];
  for (const week of weeks) {
    output.push(createCourse(name, room, teacher, day, start, end, week, week));
  }
  return output;
}

/** The odd/even week list of a week string. */
function parseWeeks(text: string): number[] {
  const ranges = schoolWeekRanges(text.replace(/\[[^]]*]/g, ''));
  const result: number[] = [];
  for (const range of ranges) {
    for (let week = range.first; week <= range.last; week++) {
      if (range.parity === 0 || week % 2 === range.parity % 2) {
        result.push(week);
      }
    }
  }
  return result;
}

/** The weekday number of a Chinese weekday character. */
function dayOf(label: string): number {
  switch (label) {
    case '一': return 1;
    case '二': return 2;
    case '三': return 3;
    case '四': return 4;
    case '五': return 5;
    case '六': return 6;
    case '日': return 7;
    default: return 0;
  }
}

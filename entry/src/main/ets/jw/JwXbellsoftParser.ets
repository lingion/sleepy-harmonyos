import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND } from './JwExplicitScheduleBounds';
import { mergeCourseWeeks, asJsonArray, asJsonObject, jsonContent, parseJsonOrNull } from './JwParserSupport';

/**
 * Port of the Android JwXbellsoftParser.kt.
 *
 * JZHandCourseInfoItem payload: djj is one period; dsz 1 is odd, 2 is all,
 * others are even.
 */
export class JwXbellsoftParser extends JwParser {

  override nameForDiag(): string {
    return 'JwXbellsoftParser';
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonOrNull(this.source);
    const rows: Object[] | null = parsed === null ? null : asJsonArray(parsed);
    if (rows === null) {
      return [];
    }
    const courses: JwCourseRecord[] = [];
    for (const row of rows) {
      const obj: Record<string, Object> | null = asJsonObject(row);
      if (obj === null) {
        continue;
      }
      const name: string = text(obj, 'kcmc');
      const day: number | null = integer(obj, 'xqj');
      if (day === null) {
        continue;
      }
      const node: number | null = integer(obj, 'djj');
      if (node === null) {
        continue;
      }
      const code: number | null = integer(obj, 'dsz');
      if (code === null) {
        continue;
      }
      if (name.trim().length === 0 || day < 1 || day > 7 ||
        node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      let parity: number = 2;
      if (code === 1) {
        parity = 1;
      } else if (code === 2) {
        parity = 0;
      }
      const tokens: string[] = text(obj, 'qmz').split(';');
      const cleaned: string[] = [];
      for (const token of tokens) {
        if (token.trim().length > 0) {
          cleaned.push(token);
        }
      }
      if (cleaned.length === 0) {
        continue;
      }
      const ranges: number[][] = [];
      let broken: boolean = false;
      for (const token of cleaned) {
        const match: RegExpExecArray | null =
          new RegExp('^\\s*([0-9]+)(?:\\s*-\\s*([0-9]+))?\\s*$').exec(token);
        if (match === null) {
          broken = true;
          break;
        }
        const first: number = parseInt(match[1], 10);
        const lastText: string = match[2];
        const last: number = lastText.length > 0 ? parseInt(lastText, 10) : first;
        if (isNaN(first) || isNaN(last) || first < 1 || first > 366 || last < first || last > 366) {
          broken = true;
          break;
        }
        ranges.push([first, last]);
      }
      if (broken) {
        continue;
      }
      for (const range of ranges) {
        const first: number = range[0];
        const last: number = range[1];
        let matched: boolean = false;
        for (let week = first; week <= last; week++) {
          if (parity === 0 || week % 2 === parity % 2) {
            matched = true;
            break;
          }
        }
        if (!matched) {
          continue;
        }
        courses.push(createCourse(name, text(obj, 'skdd'), text(obj, 'jsxm'),
          day, node, node, first, last, parity));
      }
    }
    return mergeGroups(courses);
  }
}

/** The primitive string content of a JSON object field. */
function text(obj: Record<string, Object>, key: string): string {
  const content: string | null = jsonContent(obj[key]);
  return content === null ? '' : content;
}

/** An integer field, or null when it is not a plain number. */
function integer(obj: Record<string, Object>, key: string): number | null {
  const content: string | null = jsonContent(obj[key]);
  if (content === null) {
    return null;
  }
  const trimmed: string = content.trim();
  if (!new RegExp('^-?[0-9]+$').test(trimmed)) {
    return null;
  }
  const parsed: number = parseInt(trimmed, 10);
  return isNaN(parsed) ? null : parsed;
}

/**
 * Group the courses by their week-independent identity and merge the weeks
 * when every member declares the same set.
 */
function mergeGroups(courses: JwCourseRecord[]): JwCourse[] {
  const groups: Map<string, JwCourseRecord[]> = new Map<string, JwCourseRecord[]>();
  const order: string[] = [];
  for (const course of courses) {
    const key: string = [course.name, course.room, course.teacher, course.day, course.startNode,
      course.endNode, course.startTime, course.endTime, course.credit, course.note].join('|');
    if (!groups.has(key)) {
      groups.set(key, []);
      order.push(key);
    }
    (groups.get(key) as JwCourseRecord[]).push(course);
  }
  const output: JwCourseRecord[] = [];
  for (const key of order) {
    const group: JwCourseRecord[] = groups.get(key) as JwCourseRecord[];
    const weeks: number[] = [];
    let duplicated: boolean = false;
    for (const course of group) {
      for (let week = course.startWeek; week <= course.endWeek; week++) {
        if (course.type !== 0 && week % 2 !== course.type % 2) {
          continue;
        }
        if (weeks.indexOf(week) >= 0) {
          duplicated = true;
        }
        weeks.push(week);
      }
    }
    if (duplicated) {
      for (const course of mergeCourseWeeks(group)) {
        output.push(course);
      }
    } else {
      for (const course of group) {
        output.push(course);
      }
    }
  }
  return output;
}

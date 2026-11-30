import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, distinctCourses, explicitScheduleEnd, schoolWeekRanges,
  substringAfter
} from './JwExplicitScheduleBounds';
import { JwScriptJson, ScriptLiteral, asJsonArray, asJsonObject, jsonContent } from './JwParserSupport';
import { isValidTimeRange } from './JwParserSupport';

/**
 * Port of the Android JwRucParser.kt.
 *
 * RUC's course/schoolHours object: quittingTime is a duration, schoolHours is
 * indexed by period.
 */
export class JwRucParser extends JwParser {

  override nameForDiag(): string {
    return 'JwRucParser';
  }

  private found: ScriptLiteral | null = null;
  private searched: boolean = false;

  /** The embedded course object, or null. */
  private data(): Record<string, Object> | null {
    if (!this.searched) {
      this.searched = true;
      const literal: ScriptLiteral | null = JwScriptJson.find(this.source,
        (candidate: ScriptLiteral): boolean => {
          const root: Record<string, Object> | null = asJsonObject(candidate.value);
          if (root === null) {
            return false;
          }
          return asJsonArray(root['course']) !== null && asJsonArray(root['schoolHours']) !== null;
        });
      this.found = literal;
    }
    if (this.found === null) {
      return null;
    }
    return asJsonObject(this.found.value);
  }

  override generateCourseList(): JwCourse[] {
    const root: Record<string, Object> | null = this.data();
    if (root === null) {
      return [];
    }
    const hours: Object[] | null = asJsonArray(root['schoolHours']);
    if (hours === null) {
      return [];
    }
    const clocks: string[][] = [];
    for (let index = 0; index < hours.length; index++) {
      const content: string | null = jsonContent(hours[index]);
      const parts: string[] = content === null ? [] : content.split('~');
      const padded: string[] = [];
      for (const part of parts) {
        padded.push(part.trim().padStart(5, '0'));
      }
      if (padded.length === 2 && isValidTimeRange(padded[0], padded[1])) {
        clocks.push([padded[0], padded[1]]);
      } else {
        clocks.push(['', '']);
      }
    }
    const courses: Object[] | null = asJsonArray(root['course']);
    if (courses === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const course of courses) {
      const row: Record<string, Object> | null = asJsonObject(course);
      if (row === null) {
        continue;
      }
      const name: string = text(row, 'title').trim();
      const day: number | null = number(row, 'week');
      if (day === null) {
        continue;
      }
      const first: number | null = number(row, 'start');
      if (first === null) {
        continue;
      }
      const length: number | null = number(row, 'quittingTime');
      if (length === null) {
        continue;
      }
      if (name.length === 0 || day < 1 || day > 7) {
        continue;
      }
      const last: number | null = explicitScheduleEnd(first, length);
      if (last === null) {
        continue;
      }
      const start: string = first >= 1 && first <= clocks.length ? clocks[first - 1][0] : '';
      const end: string = last >= 1 && last <= clocks.length ? clocks[last - 1][1] : '';
      let completeClock: boolean = true;
      for (let node = first; node <= last; node++) {
        if (node < 1 || node > clocks.length || clocks[node - 1][0].length === 0) {
          completeClock = false;
          break;
        }
      }
      if (completeClock && !isValidTimeRange(start, end)) {
        completeClock = false;
      }
      const room: string = substringAfter(text(row, 'place'), '地点：').trim();
      const teacher: string = substringAfter(text(row, 'teacher'), '教师：').trim();
      for (const range of schoolWeekRanges(text(row, 'weekly'), true)) {
        output.push(createCourse(name, room, teacher, day, first, last,
          range.first, range.last, range.parity,
          completeClock ? start : '', completeClock ? end : ''));
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.data() !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.data() !== null ? ['ruc-course', 'schoolHours'] : [];
  }
}

/** The primitive string content of a JSON object field. */
function text(obj: Record<string, Object>, key: string): string {
  const content: string | null = jsonContent(obj[key]);
  return content === null ? '' : content;
}

/** An integer field, or null when it is not a number. */
function number(obj: Record<string, Object>, key: string): number | null {
  const content: string | null = jsonContent(obj[key]);
  if (content === null) {
    return null;
  }
  const parsed: number = parseInt(content.trim(), 10);
  return isNaN(parsed) ? null : parsed;
}

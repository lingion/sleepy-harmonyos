import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import { parseJsonArray, asJsonObject, jsonOptString, splitWeekRuns } from './JwParserSupport';
import { mergeCourseWeeks } from './JwParserSupport';

/**
 * Port of the Android JwChaoxingShareParser.kt.
 *
 * Public curriculum share LessonArray, distinct from the authenticated
 * academic rows API.
 */
export class JwChaoxingShareParser extends JwParser {

  override nameForDiag(): string {
    return 'JwChaoxingShareParser';
  }
  override generateCourseList(): JwCourse[] {
    let rows: Object[];
    try {
      rows = parseJsonArray(this.source);
    } catch (error) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const raw of rows) {
      const row: Record<string, Object> | null = asJsonObject(raw);
      if (row === null) {
        continue;
      }
      const name: string = jsonOptString(row, 'name');
      const day: number = parseInt(jsonOptString(row, 'dayOfWeek'), 10);
      const begin: number = parseInt(jsonOptString(row, 'beginNumber'), 10);
      const length: number = parseInt(jsonOptString(row, 'length'), 10);
      if (isNaN(day) || isNaN(begin) || isNaN(length)) {
        continue;
      }
      const end: number = begin + length - 1;
      if (name.trim().length === 0 || day < 1 || day > 7 || begin <= 0 || length <= 0 ||
        end > 2147483647) {
        continue;
      }
      const weeks: number[] = [];
      let invalid: boolean = false;
      for (const token of jsonOptString(row, 'weeks').split(',')) {
        const parsed: number = parseInt(token.trim(), 10);
        if (isNaN(parsed) || parsed < 1 || parsed > 366) {
          invalid = true;
          break;
        }
        weeks.push(parsed);
      }
      if (invalid) {
        continue;
      }
      // The shared run splitter preserves step changes and holes in the explicit week set.
      for (const run of splitWeekRuns(weeks)) {
        output.push(createCourse(name, jsonOptString(row, 'location') + jsonOptString(row, 'onlineLocation'),
          jsonOptString(row, 'teacherName'), day, begin, end, run.startWeek, run.endWeek, run.type));
      }
    }
    return mergeCourseWeeks(output);
  }
}

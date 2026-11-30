import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, explicitScheduleEnd,
  distinctCourses, parseIntOrNull
} from './JwExplicitScheduleBounds';
import {
  parseJsonArray, asJsonObject, jsonOptString, jsonOptText
} from './JwParserSupport';

/**
 * Port of the Android JwAhmuParser.kt.
 *
 * Factory type ahmu uses AHNUInfo fields; skcd is a length and jsz is inclusive.
 */
export class JwAhmuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwAhmuParser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const rows: Object[] = parseJsonArray(this.source);
    for (let index = 0; index < rows.length; index++) {
      const row: Record<string, Object> | null = asJsonObject(rows[index]);
      if (row === null) {
        continue;
      }
      const name: string = jsonOptString(row, 'kcmc').trim();
      if (name.length === 0) {
        continue;
      }
      const readNumber = (key: string): number | null => parseIntOrNull(jsonOptText(row, key));
      const day: number | null = readNumber('xqj');
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      const first: number | null = readNumber('sjd');
      if (first === null || first <= 0) {
        continue;
      }
      const length: number | null = readNumber('skcd');
      if (length === null || length <= 0) {
        continue;
      }
      const last: number | null = explicitScheduleEnd(first, length);
      if (last === null) {
        continue;
      }
      const from: number | null = readNumber('qsz');
      if (from === null || from < 1 || from > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      const to: number | null = readNumber('jsz');
      if (to === null || to < from || to > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      output.push(createCourse(
        name,
        jsonOptString(row, 'jsmc').trim(),
        jsonOptString(row, 'xm').trim(),
        day, first, last, from, to
      ));
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.source.trimStart().startsWith('[') && this.source.indexOf('"qsz"') >= 0 &&
      this.source.indexOf('"skcd"') >= 0 ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['AHNUInfo/qsz/jsz/skcd'] : [];
  }
}

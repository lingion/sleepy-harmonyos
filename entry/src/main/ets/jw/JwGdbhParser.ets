import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, distinctCourses } from './JwExplicitScheduleBounds';
import { parseJsonObject, jsonOptArray, asJsonObject, jsonOptString, jsonOptText, jsonOptCredit } from './JwParserSupport';

/**
 * Port of the Android JwGdbhParser.kt.
 *
 * The week field is the weekday; seq is a two-period slot, not a period number.
 */
export class JwGdbhParser extends JwParser {

  override nameForDiag(): string {
    return 'JwGdbhParser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const root: Record<string, Object> = parseJsonObject(this.source);
    const rows: Object[] | null = jsonOptArray(root, 'data');
    if (rows === null) {
      return distinctCourses(output);
    }
    for (let index = 0; index < rows.length; index++) {
      const row: Record<string, Object> | null = asJsonObject(rows[index]);
      if (row === null) {
        continue;
      }
      const name: string = jsonOptString(row, 'cname').trim();
      if (name.length === 0) {
        continue;
      }
      const day: number = parseInt(jsonOptText(row, 'week'), 10);
      if (isNaN(day) || day < 1 || day > 7) {
        continue;
      }
      const pair: number = parseInt(jsonOptText(row, 'seq'), 10);
      if (isNaN(pair) || pair < 1 || pair > 6) {
        continue;
      }
      const from: number = parseInt(jsonOptText(row, 'startweek'), 10);
      if (isNaN(from) || from < 1 || from > 366) {
        continue;
      }
      const to: number = parseInt(jsonOptText(row, 'endweek'), 10);
      if (isNaN(to) || to < from || to > 366) {
        continue;
      }
      const credit: number = jsonOptCredit(row, 'xf');
      output.push(createCourse(name, jsonOptString(row, 'croomno').trim(),
        jsonOptString(row, 'name').trim(), day, pair * 2 - 1, pair * 2, from, to, 0, '', '', credit));
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.source.indexOf('"cname"') >= 0 && this.source.indexOf('"seq"') >= 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['GDBH/data/seq'] : [];
  }
}

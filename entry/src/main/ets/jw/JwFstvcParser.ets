import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, schoolNodeRanges, distinctCourses } from './JwExplicitScheduleBounds';
import { parseJsonArray, asJsonObject, jsonOptString, jsonOptText } from './JwParserSupport';

/**
 * Port of the Android JwFstvcParser.kt.
 *
 * The serialized keys differ from the upstream model property names. Each row
 * is one week.
 */
export class JwFstvcParser extends JwParser {

  override nameForDiag(): string {
    return 'JwFstvcParser';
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
      const week: number = parseInt(jsonOptText(row, 'zc'), 10);
      if (isNaN(week) || week < 1 || week > 366) {
        continue;
      }
      const day: number = parseInt(jsonOptText(row, 'xqs'), 10);
      if (isNaN(day) || day < 1 || day > 7) {
        continue;
      }
      // _nodesLi is an upstream serialization cache, never an authoritative schedule field.
      const nodes: string = jsonOptString(row, 'jcshow');
      for (const range of schoolNodeRanges(nodes)) {
        output.push(createCourse(name, jsonOptString(row, 'skcdmc').trim(),
          jsonOptString(row, 'skjsxm').trim(), day, range.start, range.end, week, week, 0,
          '', '', 0, jsonOptString(row, 'sknl').trim()));
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.source.indexOf('"jcshow"') >= 0 && this.source.indexOf('"xqs"') >= 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['FSTVC/jcshow/zc/xqs'] : [];
  }
}

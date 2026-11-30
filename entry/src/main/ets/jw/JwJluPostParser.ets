import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, distinctCourses } from './JwExplicitScheduleBounds';
import { parseJsonObject, jsonOptObject, jsonOptArray, asJsonObject, jsonOptString } from './JwParserSupport';

/**
 * Port of the Android JwJluPostParser.kt.
 *
 * Graduate rows contain semicolon-separated, independently scheduled meetings.
 */
const JLU_MEETING_PATTERN: RegExp = /\[?(.+?)\]?\s*星期([一二三四五六日七])\s*\[?([^\[\]]+)节\](.*)/;

export class JwJluPostParser extends JwParser {

  override nameForDiag(): string {
    return 'JwJluPostParser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const root: Record<string, Object> = parseJsonObject(this.source);
    const datas: Record<string, Object> | null = jsonOptObject(root, 'datas');
    if (datas === null) {
      return distinctCourses(output);
    }
    const container: Record<string, Object> | null = jsonOptObject(datas, 'xsjxrwcx');
    if (container === null) {
      return distinctCourses(output);
    }
    const rows: Object[] | null = jsonOptArray(container, 'rows');
    if (rows === null) {
      return distinctCourses(output);
    }
    for (let index = 0; index < rows.length; index++) {
      const row: Record<string, Object> | null = asJsonObject(rows[index]);
      if (row === null) {
        continue;
      }
      const name: string = jsonOptString(row, 'KCMC').trim();
      if (name.length === 0) {
        continue;
      }
      const schedule: string = jsonOptString(row, 'PKSJDD');
      if (schedule.length === 0) {
        continue;
      }
      const teacher: string = jsonOptString(row, 'RKJS').trim();
      for (const raw of schedule.split(/[;；]/)) {
        const match: RegExpExecArray | null = JLU_MEETING_PATTERN.exec(raw.trim());
        if (match === null) {
          continue;
        }
        const weeks = schoolWeekRanges(match[1].trim());
        const day: number = '一二三四五六日'.indexOf(match[2].replace(/七/g, '日')) + 1;
        for (const node of schoolNodeRanges(match[3])) {
          for (const week of weeks) {
            output.push(createCourse(name, match[4].trim(), teacher, day, node.start, node.end,
              week.first, week.last, week.parity));
          }
        }
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.source.indexOf('"xsjxrwcx"') >= 0 && this.source.indexOf('"PKSJDD"') >= 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['datas/xsjxrwcx/rows/PKSJDD'] : [];
  }
}

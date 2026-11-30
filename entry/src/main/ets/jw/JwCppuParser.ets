import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, explicitSchedulePair, distinctCourses, NodeRange } from './JwExplicitScheduleBounds';
import {
  parseJsonObject, jsonOptArray, asJsonObject, jsonOptString, jsonOptText, jsonOptCredit,
  parseSourceDate, mondayOf, daysBetween, dayOfWeekOf, CalendarDate
} from './JwParserSupport';

/**
 * Port of the Android JwCppuParser.kt.
 *
 * CPPU supplies actual lesson dates and a two-period block number before @.
 */
export class JwCppuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwCppuParser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const root: Record<string, Object> = parseJsonObject(this.source);
    const start: CalendarDate | null = parseSourceDate(jsonOptString(root, 'startDate'));
    if (start === null) {
      throw new Error('缺少有效的开学日期');
    }
    const monday: CalendarDate = mondayOf(start);
    const rows: Object[] | null = jsonOptArray(root, 'rows');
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
      const date: CalendarDate | null = parseSourceDate(jsonOptString(row, 'SKRQ'));
      if (date === null) {
        throw new Error('课程缺少有效的上课日期');
      }
      const days: number = daysBetween(monday, date);
      if (days < 0 || days >= 366 * 7) {
        continue;
      }
      const week: number = Math.floor(days / 7) + 1;
      const blockText: string = jsonOptText(row, 'JC').split('@')[0].trim();
      const block: number = parseInt(blockText, 10);
      if (isNaN(block)) {
        continue;
      }
      const nodes: NodeRange | null = explicitSchedulePair(block);
      if (nodes === null) {
        continue;
      }
      const credit: number = jsonOptCredit(row, 'XF');
      output.push(createCourse(name, jsonOptString(row, 'DDMC').trim(),
        jsonOptString(row, 'JS').trim(), dayOfWeekOf(date),
        nodes.start, nodes.end, week, week, 0, '', '', credit));
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.source.indexOf('"startDate"') >= 0 && this.source.indexOf('"SKRQ"') >= 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['CPPU/startDate/SKRQ'] : [];
  }
}

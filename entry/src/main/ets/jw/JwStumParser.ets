import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, distinctCourses } from './JwExplicitScheduleBounds';
import {
  parseJsonArray, asJsonObject, jsonOptObject, jsonOptArray, jsonOptString, jsonOptText,
  jsonOptInt, isValidTimeRange
} from './JwParserSupport';

/**
 * Port of the Android JwStumParser.kt.
 *
 * STUM collects individual weeks; the weekday values themselves contain JSON
 * array strings.
 */
const STUM_DAYS: string[] = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

export class JwStumParser extends JwParser {

  override nameForDiag(): string {
    return 'JwStumParser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const pages: Object[] = parseJsonArray(this.source);
    for (let pageIndex = 0; pageIndex < pages.length; pageIndex++) {
      const page: Record<string, Object> | null = asJsonObject(pages[pageIndex]);
      if (page === null) {
        continue;
      }
      const data: Record<string, Object> | null = jsonOptObject(page, 'data');
      if (data === null) {
        continue;
      }
      const week: number = jsonOptInt(data, 'week', 0);
      if (week < 1 || week > 366) {
        continue;
      }
      const rows: Object[] | null = jsonOptArray(data, 'data');
      if (rows === null) {
        continue;
      }
      for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        const row: Record<string, Object> | null = asJsonObject(rows[rowIndex]);
        if (row === null) {
          continue;
        }
        const rawName: string = jsonOptString(row, 'name');
        let node: number;
        if (rawName === 'A') {
          node = 11;
        } else if (rawName === 'B') {
          node = 12;
        } else if (rawName === 'C') {
          node = 13;
        } else {
          node = parseInt(rawName, 10);
        }
        if (isNaN(node) || node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        const start: string = jsonOptString(row, 'start_time');
        const end: string = jsonOptString(row, 'end_time');
        const hasTime: boolean = isValidTimeRange(start, end);
        for (let index = 0; index < STUM_DAYS.length; index++) {
          const encoded: string = jsonOptString(row, STUM_DAYS[index]);
          if (encoded.length === 0) {
            continue;
          }
          let items: Object[];
          try {
            items = parseJsonArray(encoded);
          } catch (error) {
            continue;
          }
          for (let itemIndex = 0; itemIndex < items.length; itemIndex++) {
            const item: Record<string, Object> | null = asJsonObject(items[itemIndex]);
            if (item === null) {
              continue;
            }
            const name: string = jsonOptString(item, 'f2').trim();
            if (name.length === 0) {
              continue;
            }
            output.push(createCourse(name, jsonOptString(item, 'f4').trim(),
              jsonOptString(item, 'f3').trim(), index + 1, node, node, week, week, 0,
              hasTime ? start : '', hasTime ? end : ''));
          }
        }
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.source.trimStart().startsWith('[') && this.source.indexOf('"week"') >= 0 ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['declared-stum-week-pages'] : [];
  }
}

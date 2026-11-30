import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, regexEntire } from './JwExplicitScheduleBounds';
import {
  parseJsonArray, asJsonObject, asJsonArray, jsonOptArray, jsonOptString, jsonOptCredit,
  weekIntList2WeekBeanList
} from './JwParserSupport';

/**
 * Port of the Android JwKingosoftParser.kt.
 *
 * Kingosoft JSON: the array position is the semester week, week1..week7 are
 * weekdays.
 */
const KINGOSOFT_NODE_PATTERN: RegExp = /^([0-9]+)(?:\s*-\s*([0-9]+))?$/;

export class JwKingosoftParser extends JwParser {

  override nameForDiag(): string {
    return 'JwKingosoftParser';
  }
  override generateCourseList(): JwCourse[] {
    let buckets: Object[];
    try {
      buckets = parseJsonArray(this.source);
    } catch (error) {
      return [];
    }
    const order: string[] = [];
    const weeks: Map<string, number[]> = new Map<string, number[]>();
    const identity: Map<string, JwCourseRecord> = new Map<string, JwCourseRecord>();
    for (let index = 0; index < buckets.length; index++) {
      // Null and empty-string buckets still occupy their week number.
      const bucket: Record<string, Object> | null = asJsonObject(buckets[index]);
      if (bucket === null) {
        continue;
      }
      for (let day = 1; day <= 7; day++) {
        const rows: Object[] | null = jsonOptArray(bucket, 'week' + day);
        if (rows === null) {
          continue;
        }
        for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
          const row: Record<string, Object> | null = asJsonObject(rows[rowIndex]);
          if (row === null) {
            continue;
          }
          const name: string = jsonOptString(row, 'kcmc').trim();
          const nodes: RegExpExecArray | null =
            regexEntire(jsonOptString(row, 'jcxx').trim(), KINGOSOFT_NODE_PATTERN);
          if (nodes === null) {
            continue;
          }
          const first: number = parseInt(nodes[1], 10);
          const lastText: string = nodes[2].length > 0 ? nodes[2] : nodes[1];
          const last: number = parseInt(lastText, 10);
          if (name.length === 0 || isNaN(first) || first <= 0 || isNaN(last) || last < first) {
            continue;
          }
          const credit: number = jsonOptCredit(row, 'xf');
          const course: JwCourseRecord = createCourse(name, jsonOptString(row, 'skdd').trim(),
            jsonOptString(row, 'rkjs').trim(), day, first, last, 0, 0, 0, '', '', credit);
          const key: string = [name, course.room, course.teacher, day, first, last, credit].join('');
          if (!weeks.has(key)) {
            weeks.set(key, []);
            order.push(key);
            identity.set(key, course);
          }
          const list: number[] = weeks.get(key) as number[];
          if (list.indexOf(index + 1) < 0) {
            list.push(index + 1);
          }
        }
      }
    }
    const output: JwCourseRecord[] = [];
    for (const key of order) {
      const course: JwCourseRecord = identity.get(key) as JwCourseRecord;
      const list: number[] = weeks.get(key) as number[];
      for (const range of weekIntList2WeekBeanList(list)) {
        output.push(createCourse(course.name, course.room, course.teacher, course.day,
          course.startNode, course.endNode, range.first, range.last, range.parity,
          course.startTime, course.endTime, course.credit, course.note));
      }
    }
    return output;
  }

  override confidence(): number {
    return /"week[1-7]"\s*:/.test(this.source) && this.source.indexOf('"jcxx"') >= 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['kingosoft-week-array', 'jcxx'] : [];
  }
}

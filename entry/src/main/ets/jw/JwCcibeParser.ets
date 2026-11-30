import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolNodeRanges, distinctCourses } from './JwExplicitScheduleBounds';
import {
  parseJsonObject, jsonOptObject, jsonOptArray, asJsonObject, jsonOptString, jsonOptText, jsonHas
} from './JwParserSupport';

/**
 * Port of the Android JwCcibeParser.kt.
 *
 * ResponseData carries explicit week bounds; absent bounds do not mean week one.
 */
export class JwCcibeParser extends JwParser {

  override nameForDiag(): string {
    return 'JwCcibeParser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const root: Record<string, Object> = parseJsonObject(this.source);
    for (const page of this.pages(root)) {
      const rows: Object[] = page.rows;
      for (let index = 0; index < rows.length; index++) {
        const row: Record<string, Object> | null = asJsonObject(rows[index]);
        if (row === null) {
          continue;
        }
        const name: string = jsonOptString(row, 'kcmc').trim();
        if (name.length === 0) {
          continue;
        }
        const dayText: string = jsonOptString(row, 'xqj').trim();
        const day: number = '一二三四五六日'.indexOf(dayText.replace(/七/g, '日').replace(/天/g, '日')) + 1;
        if (day < 1 || day > 7 || dayText.length !== 1) {
          continue;
        }
        let from: number;
        let to: number;
        if (page.requestWeek !== null) {
          from = page.requestWeek;
          to = page.requestWeek;
        } else {
          const rawFrom: number = parseInt(jsonOptText(row, 'qsz'), 10);
          if (isNaN(rawFrom) || rawFrom < 1 || rawFrom > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
            continue;
          }
          const rawTo: number = parseInt(jsonOptText(row, 'jsz'), 10);
          if (isNaN(rawTo) || rawTo < rawFrom || rawTo > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
            continue;
          }
          from = rawFrom;
          to = rawTo;
        }
        for (const node of schoolNodeRanges(jsonOptString(row, 'jc'))) {
          output.push(createCourse(name, jsonOptString(row, 'jxdd').trim(),
            jsonOptString(row, 'jsxm').trim(), day, node.start, node.end, from, to));
        }
      }
    }
    return distinctCourses(output);
  }

  private pages(root: Record<string, Object>): CcibePage[] {
    if (!jsonHas(root, 'weeks')) {
      const rows: Object[] | null = jsonOptArray(root, 'wdkb');
      return rows !== null ? [{ rows: rows, requestWeek: null }] : [];
    }
    const calendar: Record<string, Object> | null = jsonOptObject(root, 'calendar');
    if (calendar === null) {
      throw new Error('缺少学期日历');
    }
    const count: number = parseInt(jsonOptText(calendar, 'allWeek'), 10);
    if (isNaN(count) || count < 1 || count > 366) {
      throw new Error('缺少有效的学期周数');
    }
    const id: string = jsonOptString(calendar, 'id').trim();
    if (id.length === 0) {
      throw new Error('缺少学期标识');
    }
    const pages: Object[] | null = jsonOptArray(root, 'weeks');
    if (pages === null) {
      throw new Error('逐周课表格式不正确');
    }
    if (pages.length !== count) {
      throw new Error('逐周课表不完整');
    }
    const seen: number[] = [];
    const result: CcibePage[] = [];
    for (let index = 0; index < pages.length; index++) {
      const page: Record<string, Object> | null = asJsonObject(pages[index]);
      if (page === null) {
        throw new Error('课表周次无效');
      }
      const week: number = parseInt(jsonOptText(page, 'week'), 10);
      if (isNaN(week) || week < 1 || week > count) {
        throw new Error('课表周次无效');
      }
      if (seen.indexOf(week) >= 0) {
        throw new Error('逐周课表包含重复周次');
      }
      seen.push(week);
      const data: Record<string, Object> | null = jsonOptObject(page, 'data');
      if (data === null) {
        throw new Error('缺少逐周课表数据');
      }
      const dataCalendar: Record<string, Object> | null = jsonOptObject(data, 'calendar');
      if (dataCalendar !== null && jsonOptString(dataCalendar, 'id') !== id) {
        throw new Error('逐周课表学期不一致');
      }
      const rows: Object[] | null = jsonOptArray(data, 'wdkb');
      if (rows === null) {
        throw new Error('缺少课程数组');
      }
      result.push({ rows: rows, requestWeek: week });
    }
    return result;
  }

  override confidence(): number {
    return this.source.indexOf('"wdkb"') >= 0 && this.source.indexOf('"calendar"') >= 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['CCIBE/calendar/wdkb'] : [];
  }
}

/** One page of the CCIBE weekly payload. */
interface CcibePage {
  rows: Object[];
  requestWeek: number | null;
}

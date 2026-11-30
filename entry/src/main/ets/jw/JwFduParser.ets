import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, NodeRange, WeekRange,
  elementChildren, elementText, selectAll, selectFirstOf, regexEntire, distinctCourses,
  parseIntOrNull, distinctWeekRanges, splitAny
} from './JwExplicitScheduleBounds';
import {
  parseJsonOrNull, asJsonObject, asJsonArray, jsonHas, jsonOptArray, jsonOptObject, jsonOptString,
  jsonOptText, jsonInt, jsonIsNull, jsonIntValue
} from './JwParserSupport';

/**
 * Port of the Android JwFduParser.kt.
 *
 * FDU undergraduate print-data, postgraduate results, and the older HTML
 * course list. Only undergraduate Sunday weeks move back one week: JWGL
 * starts its week on Sunday, while this model starts on Monday.
 */
export class JwFduParser extends JwParser {

  override nameForDiag(): string {
    return 'JwFduParser';
  }
  private document: SimpleHtmlElement | null = null;
  private resolved: boolean = false;

  private documentRoot(): SimpleHtmlElement {
    if (!this.resolved) {
      this.resolved = true;
      this.document = parseHtml(this.source);
    }
    return this.document as SimpleHtmlElement;
  }

  /** The parsed JSON root, or null when the source is not JSON. */
  private jsonRoot(): Record<string, Object> | null {
    const parsed: Object | null = parseJsonOrNull(this.source);
    if (parsed === null) {
      return null;
    }
    return asJsonObject(parsed);
  }

  private isJsonSource(): boolean {
    const root: Record<string, Object> | null = this.jsonRoot();
    if (root !== null) {
      return true;
    }
    const trimmed: string = this.source.trimStart();
    if (trimmed.length === 0) {
      return false;
    }
    const first: string = trimmed.charAt(0);
    return first === '{' || first === '[' || first === '"';
  }

  /** The undergraduate activity list, when the payload is undergraduate print data. */
  private undergraduateActivities(): Object[] | null {
    const root: Record<string, Object> | null = this.jsonRoot();
    if (root === null || jsonHas(root, 'results')) {
      return null;
    }
    const tables: Object[] | null = jsonOptArray(root, 'studentTableVms');
    if (tables === null || tables.length === 0) {
      return null;
    }
    const first: Record<string, Object> | null = asJsonObject(tables[0]);
    if (first === null) {
      return null;
    }
    return jsonOptArray(first, 'activities');
  }

  /** The postgraduate result list, when the payload carries the declared fields. */
  private postgraduateResults(): Object[] | null {
    const root: Record<string, Object> | null = this.jsonRoot();
    if (root === null || jsonHas(root, 'studentTableVms')) {
      return null;
    }
    const rows: Object[] | null = jsonOptArray(root, 'results');
    if (rows === null) {
      return null;
    }
    for (const raw of rows) {
      const row: Record<string, Object> | null = asJsonObject(raw);
      if (row !== null && jsonHas(row, 'KCMC') && jsonHas(row, 'ZCBH') && jsonHas(row, 'XQ') &&
        jsonHas(row, 'KSJCDM')) {
        return rows;
      }
    }
    return null;
  }

  override generateCourseList(): JwCourse[] {
    if (this.isJsonSource()) {
      const undergraduate: Object[] | null = this.undergraduateActivities();
      if (undergraduate !== null) {
        return this.parseUndergraduate(undergraduate);
      }
      const postgraduate: Object[] | null = this.postgraduateResults();
      if (postgraduate !== null) {
        return this.parsePostgraduate(postgraduate);
      }
      return [];
    }
    return this.parseHtml();
  }

  private parseUndergraduate(activities: Object[]): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const raw of activities) {
      const activity: Record<string, Object> | null = asJsonObject(raw);
      if (activity === null) {
        continue;
      }
      const name: string = jsonOptString(activity, 'courseName').trim();
      if (name.length === 0) {
        continue;
      }
      const day: number | null = jsonInt(activity, 'weekday');
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      const first: number | null = jsonInt(activity, 'startUnit');
      if (first === null) {
        continue;
      }
      const last: number | null = jsonInt(activity, 'endUnit');
      if (last === null) {
        continue;
      }
      if (first < 1 || first > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
        last < first || last > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      const rawWeeks: Object[] | null = jsonOptArray(activity, 'weekIndexes');
      if (rawWeeks === null) {
        continue;
      }
      const weeks: number[] = [];
      for (const value of rawWeeks) {
        const week: number | null = jsonIntValue(value);
        if (week === null || week < 1 || week > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        weeks.push(day === 7 ? week - 1 : week);
      }
      const distinct: number[] = [];
      for (const week of weeks) {
        if (week >= 1 && distinct.indexOf(week) < 0) {
          distinct.push(week);
        }
      }
      distinct.sort((left: number, right: number): number => left - right);
      const teacher: string | null = this.teachers(activity, 'teachers');
      if (teacher === null) {
        continue;
      }
      const room: string | null = this.optionalText(activity, 'room');
      if (room === null) {
        continue;
      }
      for (const week of distinct) {
        output.push(createCourse(name, room, teacher, day, first, last, week, week));
      }
    }
    return distinctCourses(output);
  }

  private parsePostgraduate(results: Object[]): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const raw of results) {
      const row: Record<string, Object> | null = asJsonObject(raw);
      if (row === null) {
        continue;
      }
      const name: string = jsonOptString(row, 'KCMC').trim();
      if (name.length === 0) {
        continue;
      }
      const day: number | null = jsonInt(row, 'XQ');
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      const node: number | null = jsonInt(row, 'KSJCDM');
      if (node === null || node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      const bitmap: string = jsonOptString(row, 'ZCBH');
      if (bitmap.length < 1 || bitmap.length > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      let invalid: boolean = false;
      for (let index = 0; index < bitmap.length; index++) {
        const ch: string = bitmap.charAt(index);
        if (ch !== '0' && ch !== '1') {
          invalid = true;
          break;
        }
      }
      if (invalid) {
        continue;
      }
      const teacher: string | null = this.optionalText(row, 'JSXM');
      if (teacher === null) {
        continue;
      }
      const room: string | null = this.optionalText(row, 'JASMC');
      if (room === null) {
        continue;
      }
      for (let index = 0; index < bitmap.length; index++) {
        if (bitmap.charAt(index) === '1') {
          output.push(createCourse(name, room, teacher, day, node, node, index + 1, index + 1));
        }
      }
    }
    return distinctCourses(output);
  }

  private parseHtml(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const table of selectAll(this.documentRoot(), 'table.table.table-hover')) {
      let name: string = '';
      const body: SimpleHtmlElement | null = selectFirstOf(table, 'tbody');
      if (body === null) {
        continue;
      }
      for (const row of elementChildren(body).filter((child: SimpleHtmlElement): boolean => child.tag === 'tr')) {
        const cells: SimpleHtmlElement[] = elementChildren(row).filter(
          (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
        if (cells.length === 6) {
          name = elementText(cells[1]).trim();
        } else if (cells.length === 4) {
          // The name is carried over from the previous six-column row.
        } else {
          name = '';
          continue;
        }
        if (name.length === 0) {
          continue;
        }
        const fields: SimpleHtmlElement[] = cells.slice(Math.max(0, cells.length - 4));
        const timing: RegExpExecArray | null = regexEntire(elementText(fields[1]).trim(),
          /星期\s*([一二三四五六日天])\s*[：:]?\s*第\s*([0-9,，\s-]+)\s*节/);
        if (timing === null) {
          continue;
        }
        let day: number;
        const label: string = timing[1];
        if (label === '一') {
          day = 1;
        } else if (label === '二') {
          day = 2;
        } else if (label === '三') {
          day = 3;
        } else if (label === '四') {
          day = 4;
        } else if (label === '五') {
          day = 5;
        } else if (label === '六') {
          day = 6;
        } else {
          day = 7;
        }
        const weeks = fduWeekRanges(elementText(fields[2]));
        for (const node of fduNodeRanges(timing[2])) {
          for (const week of weeks) {
            output.push(createCourse(name, elementText(fields[0]).trim(), '', day,
              node.start, node.end, week.first, week.last, week.parity));
          }
        }
      }
    }
    return distinctCourses(output);
  }

  /** The joined teacher names, or null when the payload is unusable. */
  private teachers(obj: Record<string, Object>, key: string): string | null {
    const value: Object = obj[key];
    if (value === undefined || value === null) {
      return '';
    }
    const array: Object[] | null = asJsonArray(value);
    if (array === null) {
      return null;
    }
    const parts: string[] = [];
    for (const item of array) {
      if (typeof item !== 'string') {
        return null;
      }
      const text: string = (item as string).trim();
      if (text.length > 0) {
        parts.push(text);
      }
    }
    return parts.join('/');
  }

  /** A trimmed string value, or null when the key is missing. */
  private optionalText(obj: Record<string, Object>, key: string): string | null {
    if (!jsonHas(obj, key)) {
      return null;
    }
    if (jsonIsNull(obj, key)) {
      return '';
    }
    return jsonOptString(obj, key).trim();
  }

  override confidence(): number {
    if (this.undergraduateActivities() !== null || this.postgraduateResults() !== null) {
      return 100;
    }
    if (!this.isJsonSource() && selectAll(this.documentRoot(), 'table.table.table-hover').length > 0) {
      return 100;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    if (this.undergraduateActivities() !== null) {
      return ['fdu-undergraduate-print-data'];
    }
    if (this.postgraduateResults() !== null) {
      return ['fdu-postgraduate-results'];
    }
    if (!this.isJsonSource() && selectAll(this.documentRoot(), 'table.table.table-hover').length > 0) {
      return ['declared-fdu-list'];
    }
    return [];
  }
}

// ─── 私有辅助 ────────────────────────────────────────────────────────────

/**
 * 对应 Android JwSchoolWeekRanges.kt 的 schoolWeekRanges()。
 *
 * 公共库 JwExplicitScheduleBounds.ets 里的同名函数在 ArkTS 上会对未参与匹配的
 * 可选捕获组取 .length, 而未匹配的捕获组在 ArkTS 里是 undefined, 于是任何
 * 不带单双周的周次文本 (例如 "1-16") 都会抛异常。公共文件本批次不允许修改,
 * 所以这里按 Android 的原始语义写一份等价实现。
 */
function fduWeekRanges(raw: string): WeekRange[] {
  let text: string = raw.trim()
    .split('（').join('(')
    .split('）').join(')')
    .replace(/\s+/g, '');
  if (text.length === 0) {
    return [];
  }
  const result: WeekRange[] = [];
  for (const rawToken of splitAny(text, [',', '，'])) {
    const token: string = rawToken.trim();
    const match: RegExpExecArray | null =
      /^第?([0-9]+)(?:-([0-9]+))?([单双])?周?(?:\(([单双])周?\))?$/.exec(token);
    if (match === null) {
      return [];
    }
    const first: number | null = parseIntOrNull(match[1]);
    if (first === null) {
      return [];
    }
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined, 必须兜成空串。
    const secondText: string = match[2] ?? '';
    const lastText: string = secondText.length > 0 ? secondText : match[1];
    const last: number | null = parseIntOrNull(lastText);
    if (last === null) {
      return [];
    }
    if (first < 1 || first > 366 || last < first || last > 366) {
      return [];
    }
    const markers: string[] = [];
    const thirdText: string = match[3] ?? '';
    const fourthText: string = match[4] ?? '';
    for (const marker of [thirdText, fourthText]) {
      if (marker.length > 0 && markers.indexOf(marker) < 0) {
        markers.push(marker);
      }
    }
    if (markers.length > 1) {
      return [];
    }
    const parity: number = markers.length === 0 ? 0 : (markers[0] === '单' ? 1 : (markers[0] === '双' ? 2 : 0));
    result.push({ first: first, last: last, parity: parity });
  }
  return distinctWeekRanges(result);
}

/**
 * 对应 Android JwSchoolWeekRanges.kt 的 schoolNodeRanges()。
 * 同 fduWeekRanges: 公共库的同名函数在 ArkTS 上会因未匹配的可选捕获组抛异常。
 */
function fduNodeRanges(raw: string): NodeRange[] {
  const ranges: NodeRange[] = [];
  for (const rawToken of splitAny(raw, [',', '，'])) {
    const token: string = rawToken.trim();
    const match: RegExpExecArray | null = /^([0-9]+)(?:\s*-\s*([0-9]+))?$/.exec(token);
    if (match === null) {
      return [];
    }
    const first: number | null = parseIntOrNull(match[1]);
    if (first === null) {
      return [];
    }
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined, 必须兜成空串。
    const secondText: string = match[2] ?? '';
    const lastText: string = secondText.length > 0 ? secondText : match[1];
    const last: number | null = parseIntOrNull(lastText);
    if (last === null) {
      return [];
    }
    if (first < 1 || last < first) {
      return [];
    }
    ranges.push({ start: first, end: last });
  }
  const sorted: NodeRange[] = ranges.sort((left: NodeRange, right: NodeRange): number => {
    if (left.start !== right.start) {
      return left.start - right.start;
    }
    return left.end - right.end;
  });
  const result: NodeRange[] = [];
  for (const range of sorted) {
    const previous: NodeRange | null = result.length > 0 ? result[result.length - 1] : null;
    if (previous !== null && range.start <= previous.end + 1) {
      result[result.length - 1] = { start: previous.start, end: Math.max(previous.end, range.end) };
    } else {
      result.push({ start: range.start, end: range.end });
    }
  }
  return result;
}

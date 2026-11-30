import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, selectAll, selectFirstOf, attr, elementText } from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * Port of the Android JwQzIeasParser.kt.
 *
 * 强智 iEAS 网络版 (`/ieas2.1/...`) 解析器。
 *
 * 学校样本: 北京航空航天大学 (jwxt.buaa.edu.cn:7001/ieas2.1)。
 *
 * 数据来源: `GET /ieas2.1/kbcx/queryGrkb` 返回 **HTML 表格** (不是 JSON)。
 *
 * 解析约定：优先读取 iEAS 课表行的 data-* 字段；无字段时回退到五列文本
 * (课程名、教师、教室、周次、时间)。
 */

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

/** A node interval. */
interface NodePair {
  first: number;
  second: number;
}

export class JwQzIeasParser extends JwParser {

  override nameForDiag(): string {
    return 'JwQzIeasParser';
  }

  override generateCourseList(): JwCourse[] {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const table: SimpleHtmlElement | null = selectFirstOf(doc, 'table#queryGrkb') ??
      selectFirstOf(doc, 'table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(table, 'tr')) {
      const cells: SimpleHtmlElement[] = selectAll(row, 'th,td');
      const texts: string[] = [];
      for (const cell of cells) {
        texts.push(elementText(cell).trim());
      }
      const nameAttr: string = attr(row, 'data-course-name').trim();
      const name: string = nameAttr.length > 0 ? nameAttr : (texts.length > 0 ? texts[0] : '').trim();
      if (name.length === 0) {
        continue;
      }
      const teacherAttr: string = attr(row, 'data-teacher').trim();
      const teacher: string = JwQzIeasParser.cleanNull(
        teacherAttr.length > 0 ? teacherAttr : (texts.length > 1 ? texts[1] : '').trim());
      const roomAttr: string = attr(row, 'data-room').trim();
      const room: string = JwQzIeasParser.cleanNull(
        roomAttr.length > 0 ? roomAttr : (texts.length > 2 ? texts[2] : '').trim());
      const weeksAttr: string = attr(row, 'data-weeks');
      const weeks: string = weeksAttr.length > 0 ? weeksAttr : (texts.length > 3 ? texts[3] : '');
      const dayAttr: string = attr(row, 'data-day');
      const dayFromAttr: number | null = JwQzIeasParser.parseInt(dayAttr);
      const timing: string = texts.length > 4 ? texts[4] : '';
      const day: number = dayFromAttr !== null ? dayFromAttr : JwQzIeasParser.parseDay(timing);
      const parsedNodes: NodePair = JwQzIeasParser.parseNodes(timing);
      const startAttr: number | null = JwQzIeasParser.parseInt(attr(row, 'data-start-node'));
      const endAttr: number | null = JwQzIeasParser.parseInt(attr(row, 'data-end-node'));
      const start: number = startAttr !== null ? startAttr : parsedNodes.first;
      const end: number = endAttr !== null ? endAttr : parsedNodes.second;
      if (day < 1 || day > 7 || start < 1 || end < start) {
        continue;
      }
      for (const week of JwQzIeasParser.parseWeeks(weeks)) {
        output.push(createCourse(name, room, teacher, day, start, end,
          week.first, week.last, week.type));
      }
    }
    return output;
  }

  override confidence(): number {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    return selectAll(doc, 'table#queryGrkb').length > 0 ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    const doc: SimpleHtmlElement = parseHtml(this.source);
    if (selectAll(doc, 'table#queryGrkb').length > 0) {
      result.push('table#queryGrkb');
    }
    if (this.source.indexOf('/ieas2.1/') >= 0) {
      result.push('path:/ieas2.1/');
    }
    return result;
  }

  private static parseDay(text: string): number {
    const match: RegExpExecArray | null = /周([一二三四五六日天1-7])/.exec(text);
    if (match === null) {
      return 0;
    }
    const value: string = match[1];
    if (value === '一' || value === '1') {
      return 1;
    }
    if (value === '二' || value === '2') {
      return 2;
    }
    if (value === '三' || value === '3') {
      return 3;
    }
    if (value === '四' || value === '4') {
      return 4;
    }
    if (value === '五' || value === '5') {
      return 5;
    }
    if (value === '六' || value === '6') {
      return 6;
    }
    return 7;
  }

  private static parseNodes(text: string): NodePair {
    const match: RegExpExecArray | null = /第\s*(\d+)(?:\s*[-~,，、]\s*(\d+))?/.exec(text);
    if (match === null) {
      const empty: NodePair = { first: 0, second: 0 };
      return empty;
    }
    const start: number = JwQzIeasParser.parseInt(match[1]) ?? 0;
    const endText: string = match[2] !== undefined ? match[2] : match[1];
    const end: number = JwQzIeasParser.parseInt(endText) ?? start;
    const result: NodePair = { first: start, second: end };
    return result;
  }

  private static parseWeeks(raw: string): WeekTriple[] {
    const normalized: string = raw.replace(/周/g, '').replace(/（/g, '(').replace(/）/g, ')');
    const result: WeekTriple[] = [];
    for (const segment0 of normalized.split(/[,，]/)) {
      const segment: string = segment0.trim();
      if (segment.length === 0) {
        continue;
      }
      let type: number = 0;
      if (segment.indexOf('单') >= 0) {
        type = 1;
      } else if (segment.indexOf('双') >= 0) {
        type = 2;
      }
      const numbers: number[] = [];
      const matcher: RegExp = /\d+/g;
      let found: RegExpExecArray | null = matcher.exec(segment);
      while (found !== null) {
        numbers.push(parseInt(found[0], 10));
        found = matcher.exec(segment);
      }
      if (numbers.length === 0) {
        continue;
      }
      if (segment.indexOf('-') >= 0 && numbers.length >= 2) {
        let start: number = numbers[0];
        if (type === 1) {
          start = numbers[0] % 2 === 0 ? numbers[0] + 1 : numbers[0];
        } else if (type === 2) {
          start = numbers[0] % 2 === 1 ? numbers[0] + 1 : numbers[0];
        }
        result.push({ first: start, last: Math.max(start, numbers[1]), type: type });
      } else {
        result.push({ first: numbers[0], last: numbers[0], type: type });
      }
    }
    return result;
  }

  private static parseInt(value: string): number | null {
    const text: string = value.trim();
    if (text.length === 0) {
      return null;
    }
    const parsed: number = parseInt(text, 10);
    return isNaN(parsed) ? null : parsed;
  }

  private static cleanNull(value: string): string {
    return value.toLowerCase() === 'null' ? '' : value;
  }
}

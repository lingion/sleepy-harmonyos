import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges,
  distinctCourses, elementChildren, elementText, ownText, attr, hasAttr, htmlToText,
  selectAll, selectFirstOf, closestTable, descendantRows, descendantCells, regexAll
} from './JwExplicitScheduleBounds';
import {
  mergeCourseWeeks, umoocWeeks, isValidTimeRange, parseJsonOrNull, asJsonObject, asJsonArray,
  jsonOptArray, jsonOptObject, jsonOptString, jsonOptText, jsonOptInt, jsonHas, jsonInt,
  JwScriptJson, ScriptLiteral
} from './JwParserSupport';
import { JwXbellsoftParser } from './JwXbellsoftParser';
import { JwClassicEamsParser } from './JwClassicEamsParser';

/**
 * Port of the Android JwWakeUpCompatParsers.kt.
 *
 * The Android file holds one internal object (WakeUpCompat) plus the ten marker
 * parsers. The object lives here so the other nine parser files can import it
 * without touching any pre-existing file.
 */

/** A week slot: start, end and parity. */
export interface WeekSlot {
  first: number;
  last: number;
  parity: number;
}

/** A three-number tuple used where Kotlin had Triple<Int,Int,Int>. */
export interface WeekTriple {
  first: number;
  second: number;
  third: number;
}

/** The XJU week slot carries its teacher and room beside the week bounds. */
export interface XjuWeekSlot {
  from: number;
  to: number;
  teacher: string;
  room: string;
  type: number;
}

/** The MTT layout families recognised by the shared item classes. */
export enum JzMttLayout {
  COMMA = 0,
  HQU = 1,
  XJTU = 2
}

/** Jsoup's Element.parents(): the ancestor chain, closest ancestor first. */
export function parentChain(element: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  let current: SimpleHtmlElement | null = element.parent;
  while (current !== null) {
    result.push(current);
    current = current.parent;
  }
  return result;
}

/** Jsoup's Element.text() with the surrounding whitespace removed. */
export function trimmedText(element: SimpleHtmlElement): string {
  return elementText(element).trim();
}

/** Jsoup's parseBodyFragment(value).text().trim(). */
export function fragmentText(value: string): string {
  return htmlToText(value).trim();
}

/** Compatibility parsers for WakeUp protocol variants. */
export class WakeUpCompat {
  /** The marker-driven fallback chain shared by the WakeUp parsers. */
  static parse(source: string, markers: string[], jsonHint: boolean = false): JwCourseRecord[] {
    const root: Object | null = parseJsonOrNull(source);
    if (root !== null) {
      const jsonCourses: JwCourseRecord[] = WakeUpCompat.parseJsonCourses(root);
      if (jsonCourses.length > 0) {
        return jsonCourses;
      }
      const jzJson: JwCourseRecord[] = WakeUpCompat.parseJzJson(root);
      if (jzJson.length > 0) {
        return jzJson;
      }
    }
    const jzSuper: JwCourseRecord[] = WakeUpCompat.parseJzSuper(source);
    if (jzSuper.length > 0) {
      return jzSuper;
    }
    const nativeChain: JwCourseRecord[] = WakeUpCompat.parseJzNativeChain(source);
    if (nativeChain.length > 0) {
      return nativeChain;
    }
    const marked: JwCourseRecord[] = WakeUpCompat.parseMarkedTable(source, markers);
    if (marked.length > 0) {
      return marked;
    }
    return [];
  }

  /** Native variants isolate failures and stop at the first nonempty schedule. */
  static parseJzNativeChain(source: string): JwCourseRecord[] {
    const errors: string[] = [];
    const parsers: ((html: string) => JwCourseRecord[])[] = [
      WakeUpCompat.parseJzHtml,
      WakeUpCompat.parseJzMtt,
      WakeUpCompat.parseJzWist,
      (html: string): JwCourseRecord[] => WakeUpCompat.parseJzMttLayout(html, JzMttLayout.HQU),
      (html: string): JwCourseRecord[] => WakeUpCompat.parseJzMttLayout(html, JzMttLayout.XJTU),
      WakeUpCompat.parseJzX,
      WakeUpCompat.parseJzPost,
      WakeUpCompat.parseJzXTable,
      WakeUpCompat.parseJzXmu
    ];
    const names: string[] = [
      'JinZhiCourseFormTable', 'JinZhiMtt', 'WIST', 'JinZhiHqu', 'JinZhiXjtu',
      'JinZhiX', 'JinZhiPost', 'JinZhiXTable', 'XMU'
    ];
    for (let index = 0; index < parsers.length; index++) {
      try {
        const result: JwCourseRecord[] = parsers[index](source);
        if (result.length > 0) {
          return result;
        }
      } catch (error) {
        errors.push(names[index] + ': ' + (error instanceof Error ? error.message : String(error)));
      }
    }
    if (errors.length > 0) {
      throw new Error(errors.join('\n'));
    }
    return [];
  }

  /** JZHandCourseInfoItem JSON: xqj=day, djj=起始节, qmz="1-8;10-16". */
  static parseJzJson(root: Object): JwCourseRecord[] {
    if (asJsonArray(root) === null) {
      return [];
    }
    return new JwXbellsoftParser(JSON.stringify(root)).generateCourseList() as JwCourseRecord[];
  }

  /** 新强智 Njw2017 SPA (2026-10) HTML parser. */
  static parseJzSuper(source: string, errorList: string[] | null = null): JwCourseRecord[] {
    const errors: string[] = errorList !== null ? errorList : [];
    const doc: SimpleHtmlElement = parseHtml(source);
    let wrapper: SimpleHtmlElement | null = selectFirstOf(doc, '.el-table__body-wrapper');
    if (wrapper === null) {
      wrapper = selectFirstOf(doc, 'div.el-table__body-wrapper');
    }
    if (wrapper === null) {
      errors.push('INV-MARKER-MISS 失败: 未找到 el-table__body-wrapper 容器 (新强智 Njw2017 SPA 主入口)');
      return [];
    }
    const tbody: SimpleHtmlElement | null = selectFirstOf(wrapper, 'tbody');
    if (tbody === null) {
      errors.push('INV-TBODY-MISS 失败: el-table__body-wrapper 缺 tbody');
      return [];
    }
    const rows: SimpleHtmlElement[] = selectAll(tbody, 'tr');
    if (rows.length === 0) {
      errors.push('INV-ROW-COUNT 失败: tbody 无 tr 行');
      return [];
    }
    if (rows.length < 6) {
      errors.push('INV-ROW-COUNT-WARN: tbody tr 数 ' + rows.length + ' (<6 行, 仅用于单元测试)');
    }
    const defaultStartByRow: number[] = [1, 3, 6, 8, 10, 13];
    const defaultEndByRow: number[] = [2, 5, 7, 9, 12, 15];
    const output: JwCourseRecord[] = [];
    const rowSectionPattern: RegExp = /^(\d+)(?:\s*[-~至]\s*(\d+))?节$/;
    const weeksPattern: RegExp = /^(\d{1,2})(?:\s*[-~至]\s*(\d{1,2}))?\s*周?\s*(单|双)?\s*周?$/;
    const positionPattern: RegExp = /(?:^|;)\s*position\s*:\s*relative\s*(?:;|$)/i;
    for (let rowIdx = 0; rowIdx < rows.length; rowIdx++) {
      const tds: SimpleHtmlElement[] = elementChildren(rows[rowIdx]).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      if (tds.length < 8) {
        continue;
      }
      const rowLabel: string = trimmedText(tds[0]);
      let rowFirst: number | null = null;
      let rowLast: number | null = null;
      const rowMatch: RegExpExecArray | null = rowSectionPattern.exec(rowLabel);
      if (rowMatch !== null) {
        const first: number = parseInt(rowMatch[1], 10);
        const last: number = rowMatch[2].length > 0 ? parseInt(rowMatch[2], 10) : first;
        if (first >= 1 && first <= EXPLICIT_SCHEDULE_RESOURCE_BOUND &&
          last >= first && last <= EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          rowFirst = first;
          rowLast = last;
        }
      } else if (rowLabel.length === 0 && rows.length === 6 && rowIdx < defaultStartByRow.length) {
        rowFirst = defaultStartByRow[rowIdx];
        rowLast = defaultEndByRow[rowIdx];
      }
      for (let col = 1; col <= 7; col++) {
        const td: SimpleHtmlElement = tds[col];
        const courseWrappers: SimpleHtmlElement[] = selectAll(td, 'div[style]').filter(
          (item: SimpleHtmlElement): boolean => positionPattern.test(attr(item, 'style')));
        if (courseWrappers.length === 0) {
          continue;
        }
        for (const wrapperEl of courseWrappers) {
          const info: SimpleHtmlElement[] = elementChildren(wrapperEl).filter(
            (child: SimpleHtmlElement): boolean => child.tag === 'div');
          if (info.length < 8) {
            continue;
          }
          const nameRaw: string = trimmedText(info[3]);
          if (nameRaw.trim().length === 0) {
            continue;
          }
          const name: string = nameRaw.startsWith('*') ? nameRaw.substring(1).trim() : nameRaw;
          if (name.trim().length === 0) {
            continue;
          }
          const teacher: string = trimmedText(info[4]);
          const weeksText: string = trimmedText(info[6]);
          const room: string = trimmedText(info[7]);
          let startNode: number;
          let endNode: number;
          if (weeksText.indexOf('节') >= 0) {
            const head: string = weeksText.split('(')[0].split('（')[0].trim();
            const section: RegExpExecArray | null = rowSectionPattern.exec(head);
            if (section === null) {
              continue;
            }
            const parsedFirst: number = parseInt(section[1], 10);
            const parsedLast: number = section[2].length > 0 ? parseInt(section[2], 10) : parsedFirst;
            if (isNaN(parsedFirst) || isNaN(parsedLast)) {
              continue;
            }
            startNode = parsedFirst;
            endNode = parsedLast;
            if (startNode < 1 || startNode > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
              endNode < startNode || endNode > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
              continue;
            }
          } else {
            if (rowFirst === null || rowLast === null) {
              continue;
            }
            startNode = rowFirst;
            endNode = rowLast;
          }
          const weeksRaw: string = WakeUpCompat.extractBracket(weeksText);
          const weeks: WeekTriple[] = [];
          const tokens: string[] = weeksRaw.split(/[,，;；]/);
          for (const raw of tokens) {
            const match: RegExpExecArray | null = weeksPattern.exec(raw.trim());
            if (match === null) {
              continue;
            }
            const from: number = parseInt(match[1], 10);
            const to: number = match[2].length > 0 ? parseInt(match[2], 10) : from;
            if (isNaN(from) || isNaN(to)) {
              continue;
            }
            if (from < 1 || from > 60 || to < from || to > 60) {
              continue;
            }
            let type: number = 0;
            if (match[3] === '单') {
              type = 1;
            } else if (match[3] === '双') {
              type = 2;
            }
            weeks.push({ first: from, second: to, third: type });
          }
          if (weeks.length === 0) {
            continue;
          }
          for (const week of weeks) {
            output.push(createCourse(name, room, teacher, col, startNode, endNode, week.first, week.second, week.third));
          }
        }
      }
    }
    return output;
  }

  /** The text inside the first round or full-width bracket pair. */
  static extractBracket(text: string): string {
    const match: RegExpExecArray | null = /[\(（]([^\)）]+)[\)）]/.exec(text);
    return match !== null ? match[1] : '';
  }

  /** WakeUp 6.6.2 CourseFormTable: gutters do not consume days; rowspan reserves them. */
  static parseJzHtml(source: string): JwCourseRecord[] {
    const doc: SimpleHtmlElement = parseHtml(source);
    let table: SimpleHtmlElement | null = doc.getElementById('1');
    if (table === null) {
      table = selectFirstOf(doc, '.CourseFormTable, #CourseFormTable');
    }
    if (table === null) {
      return [];
    }
    const occupiedUntil: number[] = [0, 0, 0, 0, 0, 0, 0];
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      let dayIndex: number = 0;
      const cells: SimpleHtmlElement[] = elementChildren(rows[rowIndex]).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      for (const td of cells) {
        if (attr(td, 'style').toLowerCase().indexOf('center') >= 0 || hasAttr(td, 'class') &&
          attr(td, 'class').split(/\s+/).indexOf('firstHiddenTd') >= 0) {
          continue;
        }
        const classes: string[] = attr(td, 'class').split(/\s+/);
        if (classes.indexOf('NotFixCourseTableTd') >= 0 || classes.indexOf('commentAlign') >= 0) {
          return output;
        }
        while (dayIndex < 7 && occupiedUntil[dayIndex] > rowIndex) {
          dayIndex++;
        }
        if (dayIndex >= 7) {
          break;
        }
        const day: number = dayIndex + 1;
        const rowspan: number = parseInt(attr(td, 'rowspan'), 10);
        const span: number = isNaN(rowspan) ? 1 : Math.max(1, rowspan);
        occupiedUntil[dayIndex] = rowIndex + span;
        dayIndex++;
        if (trimmedText(td).length === 0) {
          continue;
        }
        const html: string = td.html().replace(new RegExp('&nbsp;\\s*<br\\s*\\/?>|<br\\s*\\/?>\\s*&nbsp;', 'gi'), '<br>');
        const chunks: string[] = html.split(new RegExp('<hr\\b[^>]*>', 'i'));
        for (const chunk of chunks) {
          const rawFields: string[] = chunk.split(new RegExp('<br\\s*\\/?>|&nbsp;| ', 'i'));
          const fields: string[] = [];
          for (const raw of rawFields) {
            fields.push(fragmentText(raw));
          }
          const trimmed: string[] = [];
          for (let index = 0; index < fields.length; index++) {
            if (fields[index].trim().length === 0) {
              continue;
            }
            trimmed.push(fields[index]);
            break;
          }
          let start: number = 0;
          while (start < fields.length && fields[start].trim().length === 0) {
            start++;
          }
          let end: number = fields.length - 1;
          while (end >= start && fields[end].trim().length === 0) {
            end--;
          }
          const kept: string[] = [];
          for (let index = start; index <= end; index++) {
            kept.push(fields[index]);
          }
          if (kept.length < 5) {
            continue;
          }
          const name: string = kept[0].split('[')[0].trim();
          if (name.trim().length === 0) {
            continue;
          }
          let weekIndex: number = 2;
          if (kept[1].length > 0 && kept[1].charAt(0) >= '0' && kept[1].charAt(0) <= '9') {
            weekIndex = 1;
          }
          let nodeIndex: number = -1;
          for (let candidate = 2; candidate <= 3; candidate++) {
            if (kept[candidate].indexOf('节') >= 0) {
              nodeIndex = candidate;
              break;
            }
          }
          if (nodeIndex < 0) {
            continue;
          }
          const nodes: RegExpExecArray | null = /第\s*(\d+)(?:\s*[-~至]\s*(\d+))?\s*节/.exec(kept[nodeIndex]);
          if (nodes === null) {
            continue;
          }
          const fromNode: number = parseInt(nodes[1], 10);
          const toNode: number = nodes[2].length > 0 ? parseInt(nodes[2], 10) : fromNode;
          if (isNaN(fromNode) || isNaN(toNode) || fromNode < 1 || toNode < fromNode) {
            continue;
          }
          let teacherIndex: number = -1;
          for (let candidate = 1; candidate <= 3; candidate++) {
            if (candidate !== weekIndex && candidate !== nodeIndex) {
              teacherIndex = candidate;
              break;
            }
          }
          if (teacherIndex < 0) {
            continue;
          }
          const note: string = WakeUpCompat.afterBracket(kept[nodeIndex]).trim();
          const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(kept[weekIndex]);
          for (const week of weeks) {
            if (week.first > 0 && week.second >= week.first) {
              output.push(createCourse(name, kept[4], kept[teacherIndex], day, fromNode, toNode,
                week.first, week.second, week.third, '', '', 0, note));
            }
          }
        }
      }
    }
    return output;
  }

  /** The text after the first ')' of a node field. */
  static afterBracket(text: string): string {
    const index: number = text.indexOf(')');
    if (index < 0) {
      return '';
    }
    let result: string = text.substring(index + 1);
    if (result.startsWith('(') && result.endsWith(')')) {
      result = result.substring(1, result.length - 1);
    }
    return result.trim();
  }

  /** WakeUp 6.6.2 jz.OooOO0: data-week is the weekday, not the teaching week. */
  static parseJzX(source: string): JwCourseRecord[] {
    const table: SimpleHtmlElement | null = selectFirstOf(parseHtml(source), '.wut_tablex');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const cells: SimpleHtmlElement[] = selectAll(table, 'td[data-role][data-week]');
    for (const cell of cells) {
      const day: number = parseInt(attr(cell, 'data-week'), 10);
      if (isNaN(day) || day < 1 || day > 7) {
        continue;
      }
      const blocks: SimpleHtmlElement[] = elementChildren(cell);
      for (const block of blocks) {
        const children: SimpleHtmlElement[] = elementChildren(block);
        if (children.length < 3) {
          continue;
        }
        const name: string = elementText(children[1]).split('《')[1] ?
          elementText(children[1]).split('《')[1].split('》')[0].trim() :
          elementText(children[1]).split('》')[0].trim();
        const fields: string[] = children[2].html().split(/&nbsp;| /);
        let shift: number = 0;
        if (fields.length > 3 && fields[3].indexOf('节') < 0) {
          shift = 1;
        }
        if (fields.length < 5 - shift || name.trim().length === 0) {
          continue;
        }
        const nodes: WeekPairHelper | null = WakeUpCompat.parseJzNodes(WakeUpCompat.stripMarkup(fields[3 - shift]));
        if (nodes === null) {
          continue;
        }
        const teacher: string = WakeUpCompat.stripMarkup(fields[1 - shift]);
        const rest: string[] = [];
        for (let index = 4 - shift; index < fields.length; index++) {
          rest.push(fields[index]);
        }
        const room: string = WakeUpCompat.stripMarkup(rest.join(''));
        const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(WakeUpCompat.stripMarkup(fields[2 - shift]));
        for (const week of weeks) {
          if (week.first > 0 && week.second >= week.first) {
            output.push(createCourse(name, room, teacher, day, nodes.first, nodes.second,
              week.first, week.second, week.third));
          }
        }
      }
    }
    return output;
  }

  /** WakeUp 6.6.2 jz.OooOO0O: repeated name, teacher, explicit arrangement lines. */
  static parseJzXTable(source: string): JwCourseRecord[] {
    const table: SimpleHtmlElement | null = selectFirstOf(parseHtml(source), '.x-table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const blocks: SimpleHtmlElement[] = selectAll(table, 'div');
    for (const block of blocks) {
      const hasDivChild: boolean = elementChildren(block).some(
        (child: SimpleHtmlElement): boolean => child.tag === 'div');
      if (hasDivChild) {
        continue;
      }
      const fields: string[] = [];
      const rawFields: string[] = block.html().split(new RegExp('<br\\s*\\/?>', 'i'));
      for (const raw of rawFields) {
        fields.push(WakeUpCompat.stripMarkup(raw));
      }
      const limit: number = Math.max(0, fields.length - 2);
      for (let index = 0; index < limit; index++) {
        if (index !== 0 && !fields[index].startsWith(',')) {
          continue;
        }
        const name: string = fields[index].split(',').slice(1).join(',').split('[')[0].trim();
        const arrangement: string[] = [];
        const parts: string[] = fields[index + 2].split('，');
        for (const part of parts) {
          arrangement.push(part.trim());
        }
        if (name.trim().length === 0 || arrangement.length < 4) {
          continue;
        }
        const day: number | null = WakeUpCompat.extractDay(arrangement[1]);
        if (day === null) {
          continue;
        }
        const nodes: WeekPairHelper | null = WakeUpCompat.parseJzNodes(arrangement[2]);
        if (nodes === null) {
          continue;
        }
        const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(arrangement[0]);
        for (const week of weeks) {
          if (week.first > 0 && week.second >= week.first) {
            output.push(createCourse(name, arrangement[arrangement.length - 1], fields[index + 1],
              day, nodes.first, nodes.second, week.first, week.second, week.third));
          }
        }
      }
    }
    return distinctCourses(output);
  }

  /** The node range of a "第N-M节" style text. */
  static parseJzNodes(text: string): WeekPairHelper | null {
    const match: RegExpExecArray | null =
      /^第?\s*([0-9一二三四五六七八九十]+)\s*节?(?:\s*[-~至]\s*第?\s*([0-9一二三四五六七八九十]+)\s*节?)?/
        .exec(text.trim());
    if (match === null) {
      return null;
    }
    const first: number | null = WakeUpCompat.chineseNumber(match[1]);
    if (first === null) {
      return null;
    }
    let last: number = first;
    if (match[2].length > 0) {
      const parsed: number | null = WakeUpCompat.chineseNumber(match[2]);
      if (parsed === null) {
        return null;
      }
      last = parsed;
    }
    if (first <= 0 || last < first) {
      return null;
    }
    const result: WeekPairHelper = { first: first, second: last };
    return result;
  }

  /** Arabic or Chinese numerals up to twenty. */
  static chineseNumber(value: string): number | null {
    const plain: number = parseInt(value, 10);
    if (!isNaN(plain)) {
      return plain;
    }
    const digits: Record<string, number> = {
      '一': 1, '二': 2, '三': 3, '四': 4, '五': 5,
      '六': 6, '七': 7, '八': 8, '九': 9
    };
    if (value === '十') {
      return 10;
    }
    if (value === '二十') {
      return 20;
    }
    if (value.startsWith('十')) {
      const tail: number | undefined = digits[value.substring(1)];
      return tail !== undefined ? tail + 10 : null;
    }
    const digit: number | undefined = digits[value];
    return digit !== undefined ? digit : null;
  }

  static parseJzMtt(source: string): JwCourseRecord[] {
    return WakeUpCompat.parseJzMttLayout(source, JzMttLayout.COMMA);
  }

  /** Shared item classes do not make these layouts additive schedules. */
  static parseJzMttLayout(source: string, layout: JzMttLayout): JwCourseRecord[] {
    const table: SimpleHtmlElement | null =
      selectFirstOf(parseHtml(source.replace(/divclass=/g, 'div class=')), '.wut_table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const cells: SimpleHtmlElement[] = selectAll(table, 'td');
    for (const cell of cells) {
      const items: SimpleHtmlElement[] = selectAll(cell, '.mtt_arrange_item');
      for (const item of items) {
        const nameElement: SimpleHtmlElement | null = selectFirstOf(item, '.mtt_item_kcmc');
        if (nameElement === null) {
          continue;
        }
        const heading: string[] = [];
        const rawHeading: string[] = nameElement.html().split(/&nbsp;| /);
        for (const raw of rawHeading) {
          heading.push(WakeUpCompat.stripMarkup(raw));
        }
        let headingWeeks: string | null = null;
        for (const line of heading) {
          if (/\d周/.test(line)) {
            headingWeeks = line;
            break;
          }
        }
        const roomElement: SimpleHtmlElement | null = selectFirstOf(item, '.mtt_item_room');
        if (roomElement === null) {
          continue;
        }
        const roomText: string = trimmedText(roomElement);
        const spaceLayout: boolean = roomText.indexOf(',') < 0 && headingWeeks === null;
        let itemLayout: JzMttLayout = JzMttLayout.COMMA;
        if (headingWeeks !== null) {
          itemLayout = JzMttLayout.XJTU;
        } else if (spaceLayout) {
          itemLayout = JzMttLayout.HQU;
        }
        if (itemLayout !== layout) {
          continue;
        }
        const arrangement: string[] = spaceLayout ? roomText.split(/\s+/) : roomText.split(',');
        const fields: string[] = [];
        for (const part of arrangement) {
          fields.push(part.trim());
        }
        let dayIndex: number = -1;
        for (let index = 0; index < fields.length; index++) {
          if (fields[index].startsWith('星期')) {
            dayIndex = index;
            break;
          }
        }
        let day: number = parseInt(attr(cell, 'data-week'), 10);
        if (isNaN(day)) {
          if (dayIndex < 0) {
            continue;
          }
          const parsed: number | null = WakeUpCompat.extractDay(fields[dayIndex]);
          if (parsed === null) {
            continue;
          }
          day = parsed;
        }
        let nodeIndex: number = -1;
        for (let index = 0; index < fields.length; index++) {
          if (fields[index].indexOf('节') >= 0 && WakeUpCompat.parseJzNodes(fields[index]) !== null) {
            nodeIndex = index;
            break;
          }
        }
        let nodes: WeekPairHelper | null = null;
        if (nodeIndex >= 0) {
          nodes = WakeUpCompat.parseJzNodes(fields[nodeIndex]);
        } else {
          const from: number = parseInt(attr(cell, 'data-begin-unit'), 10);
          const to: number = parseInt(attr(cell, 'data-end-unit'), 10);
          if (isNaN(from) || isNaN(to) || from <= 0 || to < from) {
            continue;
          }
          nodes = { first: from, second: to };
        }
        if (nodes === null) {
          continue;
        }
        if (day < 1 || day > 7) {
          continue;
        }
        const ownName: string = ownText(nameElement).trim();
        let name: string = '';
        if (headingWeeks !== null) {
          name = fields[0].split(' ').slice(1).join(' ').trim();
        } else if (/^\[\d+]/.test(ownName)) {
          const first: SimpleHtmlElement | null = elementChildren(nameElement).length > 0
            ? elementChildren(nameElement)[0] : null;
          name = first !== null ? elementText(first) : '';
        } else {
          name = ownName.replace(/^\[\d+]\s*/, '');
        }
        let credit: number = 0;
        const creditMatch: RegExpExecArray | null = spaceLayout ? /\(([0-9.]+)学分\)/.exec(name) : null;
        if (creditMatch !== null) {
          const parsed: number = parseFloat(creditMatch[1]);
          credit = isNaN(parsed) || !isFinite(parsed) ? 0 : parsed;
          name = (name.substring(0, creditMatch.index) + name.substring(creditMatch.index + creditMatch[0].length)).trim();
        }
        if (name.trim().length === 0) {
          continue;
        }
        let teacher: string = '';
        if (headingWeeks !== null) {
          teacher = heading[heading.length - 1].split('[')[0].trim();
        } else {
          teacher = elementText(selectAll(item, '.mtt_item_jxbmc')[0] ?? item).trim();
        }
        const weekEnd: number = dayIndex >= 0 ? dayIndex : nodeIndex;
        let weeks: string = '';
        if (headingWeeks !== null) {
          weeks = headingWeeks;
        } else if (spaceLayout) {
          const middle: string[] = [];
          for (let index = 1; index < fields.length - 1; index++) {
            middle.push(fields[index]);
          }
          weeks = middle.join(',');
        } else if (weekEnd > 0) {
          const head: string[] = [];
          for (let index = 0; index < weekEnd; index++) {
            head.push(fields[index]);
          }
          weeks = head.join(',');
        } else if (dayIndex < 0 && nodeIndex < 0) {
          const tail: string[] = [];
          for (let index = 0; index < fields.length - 1; index++) {
            tail.push(fields[index]);
          }
          weeks = tail.join(',');
        } else {
          continue;
        }
        let room: string = '';
        if (spaceLayout) {
          room = fields[0];
        } else if (dayIndex >= 0 && fields.length - dayIndex > 3) {
          room = fields[fields.length - 2];
        } else {
          room = fields[fields.length - 1];
        }
        const parsedWeeks: WeekTriple[] = WakeUpCompat.parseMttWeeks(weeks);
        for (const week of parsedWeeks) {
          if (week.first > 0 && week.second >= week.first) {
            output.push(createCourse(name, room, teacher, day, nodes.first, nodes.second,
              week.first, week.second, week.third, '', '', credit));
          }
        }
      }
    }
    return output;
  }

  static parseMttWeeks(value: string): WeekTriple[] {
    const result: WeekTriple[] = [];
    const raws: string[] = value.split(/[,，]/);
    for (const raw of raws) {
      const token: string = raw.trim().replace(/（/g, '(').replace(/）/g, ')');
      const match: RegExpExecArray | null =
        /^第?([0-9]+)(?:-([0-9]+))?([单双])?周?(?:\(([单双])周?\))?/.exec(token);
      if (match === null) {
        return [];
      }
      const first: number = parseInt(match[1], 10);
      const last: number = match[2].length > 0 ? parseInt(match[2], 10) : first;
      if (isNaN(first) || isNaN(last) || first < 1 || last < first) {
        return [];
      }
      const markers: string[] = [];
      for (const marker of [match[3], match[4]]) {
        if (marker.length > 0 && markers.indexOf(marker) < 0) {
          markers.push(marker);
        }
      }
      if (markers.length > 1) {
        return [];
      }
      let parity: number = 0;
      if (markers.length > 0) {
        parity = markers[0] === '单' ? 1 : (markers[0] === '双' ? 2 : 0);
      }
      result.push({ first: first, second: last, third: parity });
    }
    return result;
  }

  /** jz.OooO0o has two branches reversed in JADX output. */
  static parseJzPost(source: string): JwCourseRecord[] {
    const table: SimpleHtmlElement | null =
      selectFirstOf(parseHtml(source), '[id^=jsTbl_], table.MsoNormalTable.mtt_table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const cells: SimpleHtmlElement[] = selectAll(table, 'td[xq][jc]');
    for (const cell of cells) {
      if (/display\s*:\s*none/i.test(attr(cell, 'style'))) {
        continue;
      }
      const day: number = parseInt(attr(cell, 'xq').trim(), 10);
      const node: number = parseInt(attr(cell, 'jc').trim(), 10);
      const rowspan: number = parseInt(attr(cell, 'rowspan').trim(), 10);
      const span: number = isNaN(rowspan) ? 1 : rowspan;
      if (isNaN(day) || isNaN(node) || day < 1 || day > 7 || node < 1 || span < 1) {
        continue;
      }
      const items: SimpleHtmlElement[] = selectAll(cell, '.arrage');
      for (const item of items) {
        const rawFields: string[] = [];
        for (const child of elementChildren(item)) {
          rawFields.push(trimmedText(child));
        }
        let fields: string[] = rawFields;
        if (rawFields.length > 0 &&
          (rawFields[0] === '' || rawFields[0] === '本' || rawFields[0] === '研' || rawFields[0] === '本研')) {
          fields = rawFields.slice(1);
        }
        if (fields.length < 3) {
          continue;
        }
        const name: string = fields[1].split('(')[0].trim();
        if (name.trim().length === 0) {
          continue;
        }
        const mode: string = fields.length > 3 ? fields[3] : '';
        let teacher: string = '';
        let room: string = '';
        if (mode === '面授讲课') {
          teacher = WakeUpCompat.afterBracket(fields[0]).split(')')[0].trim();
          room = fields[2];
        } else {
          teacher = fields[2];
          room = mode;
        }
        const tokens: string[] = fields[0].split(/[,，、\\]/);
        const weekParts: string[] = [];
        for (const token of tokens) {
          let parity: string = '';
          if (token.indexOf('单') >= 0) {
            parity = '单';
          } else if (token.indexOf('双') >= 0) {
            parity = '双';
          }
          weekParts.push(token.split('(')[0].replace(/研/g, '') + parity);
        }
        const weeksText: string = weekParts.join(',');
        const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(weeksText);
        for (const week of weeks) {
          if (week.first > 0 && week.second >= week.first) {
            output.push(createCourse(name, room, teacher, day, node, node + span - 1,
              week.first, week.second, week.third));
          }
        }
      }
    }
    return output;
  }

  /** WIST uses explicit item coordinates and has two named noon periods. */
  static parseJzWist(source: string): JwCourseRecord[] {
    const numericNodes: RegExp = /^(中?[1-9]\d?)(-(中?[1-9]\d?))?$/;
    const nodeOf = (value: string): number | null => {
      if (value === '中1') {
        return 5;
      }
      if (value === '中2') {
        return 6;
      }
      const parsed: number = parseInt(value, 10);
      return isNaN(parsed) ? null : parsed;
    };
    const collected: JwCourseRecord[] = [];
    const cells: SimpleHtmlElement[] = selectAll(parseHtml(source), 'td[data-role=item]');
    for (const cell of cells) {
      const day: number = parseInt(attr(cell, 'data-week'), 10);
      if (isNaN(day) || day < 1 || day > 7) {
        continue;
      }
      const items: SimpleHtmlElement[] = selectAll(cell, 'div.mtt_arrange_item');
      for (const item of items) {
        const nameElement: SimpleHtmlElement | null = selectFirstOf(item, '.mtt_item_kcmc');
        const name: string = nameElement !== null ? ownText(nameElement).trim() : '';
        if (name.trim().length === 0) {
          continue;
        }
        const teacherElement: SimpleHtmlElement | null = selectFirstOf(item, '.mtt_item_jxbmc');
        const teacher: string = teacherElement !== null ? trimmedText(teacherElement) : '';
        const roomElement: SimpleHtmlElement | null = selectFirstOf(item, '.mtt_item_room');
        if (roomElement === null) {
          continue;
        }
        const fields: string[] = [];
        const rawFields: string[] = trimmedText(roomElement).split(/[,，]/);
        for (const raw of rawFields) {
          fields.push(raw.trim());
        }
        const explicitStart: number = parseInt(attr(cell, 'data-begin-unit'), 10);
        const explicitEnd: number = parseInt(attr(cell, 'data-end-unit'), 10);
        let first: number;
        let last: number;
        if (!isNaN(explicitStart) && !isNaN(explicitEnd)) {
          first = explicitStart;
          last = explicitEnd;
        } else {
          let token: string | null = null;
          for (const field of fields) {
            if (numericNodes.test(field)) {
              token = field;
              break;
            }
          }
          if (token === null) {
            continue;
          }
          const bounds: string[] = token.split('-');
          const head: number | null = nodeOf(bounds[0]);
          const tail: number | null = nodeOf(bounds[bounds.length - 1]);
          if (head === null || tail === null) {
            continue;
          }
          first = head;
          last = tail;
        }
        if (first < 1 || last < first) {
          continue;
        }
        const rooms: string[] = [];
        for (const field of fields) {
          if (field.indexOf('周') < 0 && !numericNodes.test(field)) {
            rooms.push(field);
          }
        }
        let room: string = '';
        for (const candidate of rooms) {
          if (/实验室|教室|机房/.test(candidate)) {
            room = candidate;
            break;
          }
        }
        if (room.length === 0 && rooms.length > 0) {
          room = rooms[0];
        }
        const weekFields: string[] = [];
        for (const field of fields) {
          if (field.indexOf('周') >= 0) {
            weekFields.push(field);
          }
        }
        const weeks: number[] = [];
        const ranges = schoolWeekRanges(weekFields.join(','));
        for (const range of ranges) {
          if (range.first < 1 || range.last < range.first) {
            continue;
          }
          for (let week = range.first; week <= range.last; week++) {
            if (range.parity === 0 || week % 2 === range.parity % 2) {
              if (weeks.indexOf(week) < 0) {
                weeks.push(week);
              }
            }
          }
        }
        weeks.sort((left: number, right: number): number => left - right);
        for (const week of weeks) {
          collected.push(createCourse(name, room, teacher, day, first, last, week, week));
        }
      }
    }
    return distinctCourses(WakeUpCompat.mergeAdjacentJzNodes(collected));
  }

  /** Merges adjacent node ranges of otherwise identical courses. */
  static mergeAdjacentJzNodes(courses: JwCourseRecord[]): JwCourseRecord[] {
    const groups: Map<string, JwCourseRecord[]> = new Map<string, JwCourseRecord[]>();
    const order: string[] = [];
    for (const course of courses) {
      const key: string = [
        course.name, course.room, course.teacher, course.day, course.startWeek, course.endWeek,
        course.type, course.startTime, course.endTime, course.credit, course.note
      ].join('');
      if (!groups.has(key)) {
        groups.set(key, []);
        order.push(key);
      }
      groups.get(key)?.push(course);
    }
    const result: JwCourseRecord[] = [];
    for (const key of order) {
      const group: JwCourseRecord[] = groups.get(key) ?? [];
      group.sort((left: JwCourseRecord, right: JwCourseRecord): number => left.startNode - right.startNode);
      let current: JwCourseRecord | null = null;
      for (const course of group) {
        // The explicit cast keeps the nullable type: the flow analysis would
        // otherwise narrow the variable to its initial null value.
        const previous: JwCourseRecord | null = current as JwCourseRecord | null;
        if (previous !== null && course.startNode <= previous.endNode + 1) {
          current = {
            name: previous.name,
            room: previous.room,
            teacher: previous.teacher,
            day: previous.day,
            startNode: previous.startNode,
            endNode: Math.max(previous.endNode, course.endNode),
            startWeek: previous.startWeek,
            endWeek: previous.endWeek,
            type: previous.type,
            startTime: previous.startTime,
            endTime: previous.endTime,
            credit: previous.credit,
            note: previous.note
          };
        } else {
          if (previous !== null) {
            result.push(previous);
          }
          current = course;
        }
      }
      if (current !== null) {
        result.push(current);
      }
    }
    return result;
  }

  /** XMU embeds an ordinary JSON array. */
  static parseJzXmu(source: string): JwCourseRecord[] {
    const rows: Object[] | null = WakeUpCompat.xmuRows(source);
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const raw of rows) {
      const row: Record<string, Object> | null = asJsonObject(raw);
      if (row === null) {
        continue;
      }
      const name: string = jsonOptString(row, 'KCM');
      const day: number | null = jsonInt(row, 'SKXQ');
      const fromNode: number | null = jsonInt(row, 'KSJC');
      const toNode: number | null = jsonInt(row, 'JSJC');
      if (day === null || fromNode === null || toNode === null) {
        continue;
      }
      if (name.trim().length === 0 || day < 1 || day > 7 || fromNode < 1 || toNode < fromNode) {
        continue;
      }
      let room: string = jsonOptString(row, 'SKDD');
      if (room.trim().length === 0) {
        room = jsonOptString(row, 'YPSJDD');
      }
      const bitmap: string = jsonOptString(row, 'SKZC');
      for (let index = 0; index < bitmap.length; index++) {
        const bit: string = bitmap.charAt(index);
        if (bit !== '0' && bit !== '1') {
          continue;
        }
        if (bit === '1') {
          output.push(createCourse(name, room, jsonOptString(row, 'SKJS'), day, fromNode, toNode,
            index + 1, index + 1));
        }
      }
    }
    return output;
  }

  /** The XMU course array read out of the page's script. */
  static xmuRows(source: string): Object[] | null {
    const literal: ScriptLiteral | null = JwScriptJson.find(source, (item: ScriptLiteral): boolean => {
      const array: Object[] | null = asJsonArray(item.value);
      if (array === null) {
        return false;
      }
      for (const raw of array) {
        const row: Record<string, Object> | null = asJsonObject(raw);
        if (row !== null && jsonHas(row, 'KCM') && jsonHas(row, 'SKXQ') && jsonHas(row, 'KSJC') &&
          jsonHas(row, 'JSJC') && jsonHas(row, 'SKZC')) {
          return true;
        }
      }
      return false;
    });
    if (literal === null) {
      return null;
    }
    return asJsonArray(literal.value);
  }

  static parseChaoxing(source: string): JwCourseRecord[] {
    const root: Object | null = parseJsonOrNull(source);
    if (root === null) {
      return [];
    }
    let rows: Object[] | null = asJsonArray(root);
    if (rows === null) {
      const object: Record<string, Object> | null = asJsonObject(root);
      if (object === null) {
        return [];
      }
      const data: Record<string, Object> | null = jsonOptObject(object, 'data');
      if (data !== null) {
        rows = jsonOptArray(data, 'kckbData');
      }
      if (rows === null) {
        rows = jsonOptArray(object, 'kckbData');
      }
    }
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const raw of rows) {
      const row: Record<string, Object> | null = asJsonObject(raw);
      if (row === null) {
        continue;
      }
      const name: string = WakeUpCompat.stripMarkup(jsonOptString(row, 'kcmc'));
      const day: number = parseInt(jsonOptString(row, 'xq'), 10);
      const node: number = jsonOptInt(row, 'djc', 0);
      if (name.trim().length === 0 || isNaN(day) || day < 1 || day > 7 || node < 1) {
        continue;
      }
      const typeRaw: number = parseInt(jsonOptString(row, 'zctype'), 10);
      const type: number = isNaN(typeRaw) ? 0 : typeRaw;
      const tokens: string[] = jsonOptString(row, 'zc').split(',');
      for (const token of tokens) {
        const head: string = token.split('(')[0].split('（')[0];
        const weeks: number[] = [];
        const matches: RegExpExecArray[] = regexAll(head, /\d+/g);
        for (const match of matches) {
          const parsed: number = parseInt(match[0], 10);
          if (!isNaN(parsed)) {
            weeks.push(parsed);
          }
        }
        if (weeks.length === 0) {
          continue;
        }
        const last: number = weeks.length > 1 ? weeks[1] : weeks[0];
        output.push(createCourse(name, WakeUpCompat.stripMarkup(jsonOptString(row, 'croommc')),
          WakeUpCompat.stripMarkup(jsonOptString(row, 'tmc')), day, node, node, weeks[0], last, type));
      }
    }
    return output;
  }

  static parseCumtb(source: string): JwCourseRecord[] {
    const root: Object | null = parseJsonOrNull(source);
    const object: Record<string, Object> | null = root !== null ? asJsonObject(root) : null;
    if (object === null) {
      return [];
    }
    const payload: Record<string, Object> | null = jsonOptObject(object, 'result');
    if (payload === null) {
      return [];
    }
    const names: Map<number, string> = new Map<number, string>();
    const lessons: Object[] | null = jsonOptArray(payload, 'lessonList');
    if (lessons !== null) {
      for (const raw of lessons) {
        const lesson: Record<string, Object> | null = asJsonObject(raw);
        if (lesson === null) {
          continue;
        }
        const id: number = parseInt(jsonOptText(lesson, 'id'), 10);
        if (isNaN(id)) {
          continue;
        }
        names.set(id, jsonIsNullValue(lesson, 'courseName') ? '' : jsonOptString(lesson, 'courseName'));
      }
    }
    const schedules: Object[] | null = jsonOptArray(payload, 'scheduleList');
    if (schedules === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const raw of schedules) {
      const row: Record<string, Object> | null = asJsonObject(raw);
      if (row === null) {
        continue;
      }
      const lessonId: number = parseInt(jsonOptText(row, 'lessonId'), 10);
      const day: number = parseInt(jsonOptText(row, 'weekday'), 10);
      const week: number = parseInt(jsonOptText(row, 'weekIndex'), 10);
      const startTime: number = parseInt(jsonOptText(row, 'startTime'), 10);
      const endTime: number = parseInt(jsonOptText(row, 'endTime'), 10);
      if (isNaN(lessonId) || isNaN(day) || isNaN(week) || isNaN(startTime) || isNaN(endTime)) {
        continue;
      }
      let name: string = names.get(lessonId) ?? '';
      if (name.trim().length === 0) {
        name = '未知';
      }
      const actualStart: string = WakeUpCompat.clock(startTime);
      const actualEnd: string = WakeUpCompat.clock(endTime);
      if (!isValidTimeRange(actualStart, actualEnd)) {
        continue;
      }
      const start: number = WakeUpCompat.timeToNode(startTime);
      if (day < 1 || day > 7 || week < 1 || start < 1) {
        continue;
      }
      const count: number = WakeUpCompat.durationToNodes(startTime, endTime);
      const roomObject: Record<string, Object> | null = jsonOptObject(row, 'room');
      let room: string = '';
      if (roomObject !== null) {
        room = jsonIsNullValue(roomObject, 'nameZh') ? '' : jsonOptString(roomObject, 'nameZh');
      }
      const teacher: string = jsonIsNullValue(row, 'personName') ? '' : jsonOptString(row, 'personName');
      output.push(createCourse(name, room, teacher, day, start, start + count - 1, week, week,
        0, actualStart, actualEnd));
    }
    return output;
  }

  static parseSouthSoft(source: string): JwCourseRecord[] {
    const body: SimpleHtmlElement | null = selectFirstOf(parseHtml(source), '#kb tbody');
    if (body !== null) {
      const output: JwCourseRecord[] = [];
      const rows: SimpleHtmlElement[] = selectAll(body, 'tr');
      let unnumberedRows: number = 0;
      for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        const cells: SimpleHtmlElement[] = elementChildren(rows[rowIndex]).filter(
          (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
        if (cells.length > 0 && trimmedText(cells[0]).indexOf('无节次') >= 0) {
          unnumberedRows++;
        }
        const node: number = rowIndex + 1 - unnumberedRows;
        if (node < 1) {
          continue;
        }
        for (let day = 0; day < cells.length; day++) {
          if (day < 1 || day > 7) {
            continue;
          }
          const blocks: SimpleHtmlElement[] = selectAll(cells[day], 'div');
          for (const block of blocks) {
            const fields: string[] = [];
            const rawFields: string[] = block.html().split(/(<[/]*((?!br).)*?> *)+/);
            for (const raw of rawFields) {
              fields.push(fragmentText(raw));
            }
            for (let index = 0; index < fields.length; index++) {
              const weeks: RegExpExecArray | null = /(\d+)-(\d+)周/.exec(fields[index]);
              if (weeks === null) {
                continue;
              }
              const nameAt = (offset: number): string => {
                const position: number = index + offset;
                if (position < 0 || position >= fields.length) {
                  return '';
                }
                return fields[position].split('班级：')[0].split('班级:')[0].trim();
              };
              let name: string = nameAt(-1);
              if (name.trim().length === 0) {
                name = nameAt(-2);
              }
              name = name.split('课程名称:').slice(1).join('课程名称:').replace(/\|\|##/g, '').split('||')[0].trim();
              const teacher: string = (index + 1 < fields.length ? fields[index + 1] : '')
                .replace('(连续周)', '').replace('连续周', '').trim();
              const room: string = index + 2 < fields.length ? fields[index + 2] : '';
              const from: number = parseInt(weeks[1], 10);
              const to: number = parseInt(weeks[2], 10);
              if (name.trim().length > 0 && from >= 1 && to >= from) {
                output.push(createCourse(name, room, teacher, day, node, node, from, to));
              }
            }
          }
        }
      }
      return distinctCourses(output);
    }
    const root: Object | null = parseJsonOrNull(source);
    if (root === null) {
      return [];
    }
    let rows: Object[] | null = asJsonArray(root);
    if (rows === null) {
      const object: Record<string, Object> | null = asJsonObject(root);
      if (object === null) {
        return [];
      }
      rows = jsonOptArray(object, 'value');
      if (rows === null) {
        rows = jsonOptArray(object, 'data');
      }
      if (rows === null) {
        return [];
      }
    }
    const output: JwCourseRecord[] = [];
    for (const raw of rows) {
      const row: Record<string, Object> | null = asJsonObject(raw);
      if (row === null) {
        continue;
      }
      if (jsonOptString(row, 'KEY') === 'bz') {
        continue;
      }
      const dayMatch: RegExpExecArray | null = /xq(\d+)_jc\d+/.exec(jsonOptString(row, 'KEY'));
      if (dayMatch === null) {
        continue;
      }
      const day: number = parseInt(dayMatch[1], 10);
      if (isNaN(day)) {
        continue;
      }
      const fields: string[] = [];
      const matches: RegExpExecArray[] = regexAll(jsonOptString(row, 'SKSJ'), /\[(.*?)\]/g);
      for (const match of matches) {
        fields.push(match[1].trim());
      }
      if (fields.length < 5) {
        continue;
      }
      const nodes: string[] = fields[4].replace('第', '').replace('节', '').split('-');
      const start: number = parseInt(nodes[0], 10);
      if (isNaN(start)) {
        continue;
      }
      const end: number = nodes.length > 1 ? parseInt(nodes[1], 10) : start;
      const tokens: string[] = fields[1].split(',');
      for (const token of tokens) {
        const weeks: number[] = [];
        const weekMatches: RegExpExecArray[] = regexAll(token, /\d+/g);
        for (const match of weekMatches) {
          weeks.push(parseInt(match[0], 10));
        }
        if (weeks.length === 0) {
          continue;
        }
        let type: number = 0;
        if (token.indexOf('单') >= 0) {
          type = 1;
        } else if (token.indexOf('双') >= 0) {
          type = 2;
        }
        const last: number = weeks.length > 1 ? weeks[1] : weeks[0];
        let name: string = jsonOptString(row, 'KCWZSM');
        if (name.trim().length === 0) {
          name = fields[0];
        }
        output.push(createCourse(name, fields[3], fields[2], day, start, end, weeks[0], last, type));
      }
    }
    return output;
  }

  /** New Kingosoft HTML layouts, in upstream OpenWakeUp order. */
  static parseKingoSuperHtml(source: string, errorList: string[] | null = null): JwCourseRecord[] {
    const errors: string[] = errorList !== null ? errorList : [];
    const documents: SimpleHtmlElement[] = [parseHtml(source)];
    const emit = (name: string, teacher: string, room: string, day: number, nodeText: string,
      weeksText: string, credit: number = 0): JwCourseRecord[] => {
      const bounds: WeekPairHelper | null = WakeUpCompat.kingoNodes(nodeText);
      if (bounds === null) {
        return [];
      }
      if (name.trim().length === 0 || day < 1 || day > 7) {
        return [];
      }
      const weekPattern: RegExp = /^([0-9]+)(?:[-~至]([0-9]+))?周?(?:[\(（]([单双])[）\)]|([单双])周?)?$/;
      const weeks: WeekTriple[] = [];
      const rawWeeks: string[] = weeksText.split(/[,，;；]/).map((raw: string): string => raw.replace(/\s/g, ''));
      // 新青果 kbDiv 教学安排的单双周尾标常写在逗号列表末尾 (如 "3-4,8-11,13-18双周"):
      // 整串仅有一个单/双且位于末段时, 传播到所有段 (对齐 Android JwWakeUpCompat #508)。
      let trailingParity: string = '';
      if (weeksText.split('单').length - 1 + weeksText.split('双').length - 1 === 1 && rawWeeks.length > 0) {
        const lastMatch: RegExpExecArray | null = weekPattern.exec(rawWeeks[rawWeeks.length - 1]);
        if (lastMatch !== null) {
          const lastParity: string = lastMatch[3].length > 0 ? lastMatch[3] : lastMatch[4];
          trailingParity = lastParity ? lastParity : '';
        }
      }
      for (const raw of rawWeeks) {
        const match: RegExpExecArray | null = weekPattern.exec(raw);
        if (match === null) {
          return [];
        }
        const first: number = parseInt(match[1], 10);
        let last: number = first;
        if (match[2].length > 0) {
          last = parseInt(match[2], 10);
          if (isNaN(last)) {
            return [];
          }
        }
        if (isNaN(first) || first < 1 || first > 366 || last < first || last > 366) {
          return [];
        }
        const parity: string = match[3].length > 0 ? match[3] : match[4];
        const effectiveParity: string = parity ? parity : trailingParity;
        let type: number = 0;
        if (effectiveParity === '单') {
          type = 1;
        } else if (effectiveParity === '双') {
          type = 2;
        }
        // 过滤掉在单双约束下无匹配周次的空段 (对齐 Android mapNotNull 语义)。
        let hasMatchingWeek: boolean = false;
        for (let value = first; value <= last; value++) {
          if (type === 0 || value % 2 === type % 2) {
            hasMatchingWeek = true;
            break;
          }
        }
        if (!hasMatchingWeek) {
          continue;
        }
        weeks.push({ first: first, second: last, third: type });
      }
      const expanded: number[] = [];
      for (const week of weeks) {
        for (let value = week.first; value <= week.second; value++) {
          if (week.third === 0 || value % 2 === week.third % 2) {
            expanded.push(value);
          }
        }
      }
      let normalized: WeekTriple[] = weeks;
      const hasDuplicate: boolean = expanded.length !== distinctNumbers(expanded).length;
      if (hasDuplicate) {
        const ordered: number[] = distinctNumbers(expanded).sort(
          (left: number, right: number): number => left - right);
        normalized = [];
        let index: number = 0;
        while (index < ordered.length) {
          const step: number = index + 1 < ordered.length && ordered[index + 1] - ordered[index] === 2 ? 2 : 1;
          let end: number = index;
          while (end + 1 < ordered.length && ordered[end + 1] - ordered[end] === step) {
            end++;
          }
          let type: number = 0;
          if (step === 2) {
            type = ordered[index] % 2 === 1 ? 1 : 2;
          }
          normalized.push({ first: ordered[index], second: ordered[end], third: type });
          index = end + 1;
        }
      }
      const result: JwCourseRecord[] = [];
      for (const week of normalized) {
        result.push(createCourse(name, room, teacher, day, bounds.first, bounds.second,
          week.first, week.second, week.third, '', '', credit));
      }
      return result;
    };

    const myTable: JwCourseRecord[] = [];
    for (const doc of documents) {
      const tables: SimpleHtmlElement[] = selectAll(doc, '#mytable');
      for (const table of tables) {
        const rows: SimpleHtmlElement[] = selectAll(table, 'tr').filter(
          (row: SimpleHtmlElement): boolean => closestTable(row) === table);
        const grid: (SimpleHtmlElement | null)[][] = [];
        for (let index = 0; index < rows.length; index++) {
          const rowGrid: (SimpleHtmlElement | null)[] = [];
          grid.push(rowGrid);
        }
        for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
          let column: number = 0;
          const cells: SimpleHtmlElement[] = elementChildren(rows[rowIndex]).filter(
            (cell: SimpleHtmlElement): boolean => cell.tag === 'td' || cell.tag === 'th');
          for (const cell of cells) {
            while (grid[rowIndex][column] !== undefined && grid[rowIndex][column] !== null) {
              column++;
            }
            const rawRowSpan: number = parseInt(attr(cell, 'rowspan'), 10);
            const rowSpan: number = isNaN(rawRowSpan) ? 1 : Math.min(Math.max(1, rawRowSpan), rows.length - rowIndex);
            const rawColSpan: number = parseInt(attr(cell, 'colspan'), 10);
            const colSpan: number = isNaN(rawColSpan) ? 1 : Math.min(Math.max(1, rawColSpan), 1000);
            for (let row = rowIndex; row < rowIndex + rowSpan && row < grid.length; row++) {
              for (let col = column; col < column + colSpan; col++) {
                while (grid[row].length <= col) {
                  grid[row].push(null);
                }
                grid[row][col] = cell;
              }
            }
            column += colSpan;
          }
        }
        const isDayHeader = (text: string, day: number): boolean => {
          const trimmed: string = text.trim();
          if (trimmed.length > 3) {
            return false;
          }
          let name: string = '';
          if (day === 1) {
            name = '一';
          } else if (day === 2) {
            name = '二';
          } else if (day === 3) {
            name = '三';
          } else if (day === 4) {
            name = '四';
          } else if (day === 5) {
            name = '五';
          } else if (day === 6) {
            name = '六';
          } else if (day === 7) {
            name = '日';
          } else {
            return false;
          }
          return trimmed === name || (day === 7 && trimmed === '天') ||
            trimmed.indexOf('星期' + name) >= 0 || (day === 7 && trimmed.indexOf('星期天') >= 0) ||
            trimmed.indexOf('周' + name) >= 0 || (day === 7 && trimmed.indexOf('周天') >= 0) ||
            trimmed.indexOf('星期' + day.toString()) >= 0 || trimmed.indexOf('周' + day.toString()) >= 0;
        };
        const dayColumns: Map<number, number> = new Map<number, number>();
        for (const row of grid) {
          let found: number = 0;
          const candidate: Map<number, number> = new Map<number, number>();
          for (let column = 0; column < row.length; column++) {
            const cell: SimpleHtmlElement | null = row[column];
            if (cell === null) {
              continue;
            }
            const text: string = trimmedText(cell);
            let day: number = 0;
            for (let probe = 1; probe <= 7; probe++) {
              if (isDayHeader(text, probe) && text.length <= 3) {
                day = probe;
                break;
              }
            }
            if (day > 0) {
              candidate.set(column, day);
              found++;
            }
          }
          if (found >= 2) {
            for (const entry of candidate) {
              dayColumns.set(entry[0], entry[1]);
            }
            break;
          }
        }
        const visited: SimpleHtmlElement[] = [];
        for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
          const row: SimpleHtmlElement = rows[rowIndex];
          const rowClasses: string[] = attr(row, 'class').split(/\s+/);
          if (rowClasses.indexOf('H') >= 0) {
            continue;
          }
          if (selectAll(row, 'th').length > 0) {
            continue;
          }
          const rowChildren: SimpleHtmlElement[] = elementChildren(row);
          let hasDayHeader: boolean = false;
          for (const child of rowChildren) {
            if (isDayHeader(elementText(child), 1)) {
              hasDayHeader = true;
              break;
            }
          }
          if (hasDayHeader) {
            continue;
          }
          const allCells: SimpleHtmlElement[] = elementChildren(row).filter(
            (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
          if (allCells.length === 0) {
            continue;
          }
          const rowGrid: (SimpleHtmlElement | null)[] = grid[rowIndex];
          for (let column = 0; column < rowGrid.length; column++) {
            const cell: SimpleHtmlElement | null = rowGrid[column];
            if (cell === null) {
              continue;
            }
            if (visited.indexOf(cell) >= 0) {
              continue;
            }
            visited.push(cell);
            let day: number = 0;
            if (dayColumns.size > 0) {
              const mapped: number | undefined = dayColumns.get(column);
              if (mapped === undefined) {
                continue;
              }
              day = mapped;
            } else {
              let gutters: number = 0;
              for (let probe = 0; probe < rowGrid.length; probe++) {
                const leading: SimpleHtmlElement | null = rowGrid[probe];
                if (leading === null) {
                  break;
                }
                const classes: string[] = attr(leading, 'class').split(/\s+/);
                const text: string = trimmedText(leading);
                const isGutter: boolean = classes.indexOf('td') < 0 &&
                  (text === '节次' || text === '时间' || text === '时段' || text === '上午' ||
                    text === '下午' || text === '晚上' || /^第?\d+(?:[-~至]\d+)?节$/.test(text));
                if (!isGutter) {
                  break;
                }
                gutters++;
              }
              day = column - gutters + 1;
            }
            if (day < 1 || day > 7) {
              continue;
            }
            let compact: boolean = false;
            let blocks: SimpleHtmlElement[] = elementChildren(cell).filter(
              (child: SimpleHtmlElement): boolean => child.tag === 'div');
            if (blocks.length === 0) {
              if (/\[\s*(?:\d+|傍晚)/.test(elementText(cell))) {
                blocks = [cell];
              }
            }
            for (const block of blocks) {
              const blockClasses: string[] = attr(block, 'class').split(/\s+/);
              if (blockClasses.indexOf('div1') >= 0) {
                compact = block.html().indexOf('xkinfo') >= 0 && block.html().indexOf('&nbsp;') >= 0;
                continue;
              }
              const html: string = compact
                ? block.html().replace(new RegExp('(?:&nbsp;)+', 'gi'), '<br>')
                : block.html();
              const lines: string[] = [];
              const rawLines: string[] = html.split(new RegExp('<br\\s*\\/?>', 'i'));
              for (const raw of rawLines) {
                const line: string = fragmentText(raw);
                if (line.length > 0) {
                  lines.push(line);
                }
              }
              let timingIdx: number = -1;
              for (let index = 0; index < lines.length; index++) {
                const line: string = lines[index];
                if (line.indexOf('[') >= 0 && line.indexOf(']') >= 0 && /\[\s*(?:\d+|傍晚)/.test(line)) {
                  timingIdx = index;
                  break;
                }
              }
              if (timingIdx < 0) {
                continue;
              }
              const name: string = lines.length > 0 ? lines[0] : '';
              const detail: string = lines[timingIdx];
              const beforeBracket: string = detail.split('[')[0].trim();
              const nodeText: string = detail.indexOf('[') >= 0
                ? detail.substring(detail.indexOf('[') + 1).split(']')[0].trim()
                : '';
              const compactMode: boolean = compact ||
                (timingIdx === 1 && beforeBracket.indexOf(' ') >= 0 &&
                  beforeBracket.indexOf(',') < 0 && beforeBracket.indexOf('，') < 0);
              let teacher: string = '';
              let weekText: string = '';
              if (compactMode && beforeBracket.indexOf(' ') >= 0) {
                teacher = detail.split(' ')[0].trim();
                weekText = detail.substring(detail.indexOf(' ') + 1).split('[')[0].trim();
              } else {
                const middle: string[] = [];
                for (let index = 1; index < timingIdx; index++) {
                  middle.push(lines[index]);
                }
                teacher = middle.join(' ').trim();
                weekText = beforeBracket;
              }
              const tail: string[] = [];
              for (let index = timingIdx + 1; index < lines.length; index++) {
                tail.push(lines[index]);
              }
              const room: string = tail.join(' ').trim();
              if (name.length > 0 && weekText.length > 0 && nodeText.length > 0) {
                for (const course of emit(name, teacher, room, day, nodeText, weekText)) {
                  myTable.push(course);
                }
              }
            }
          }
        }
      }
    }
    if (myTable.length > 0) {
      return myTable;
    }
    errors.push('chain1 #mytable: no valid weekday cell');

    const formatTwo: JwCourseRecord[] = [];
    for (const doc of documents) {
      const tables: SimpleHtmlElement[] = selectAll(doc, 'table');
      for (const table of tables) {
        const headRow: SimpleHtmlElement | null = selectFirstOf(table, 'thead tr');
        if (headRow === null) {
          continue;
        }
        const headers: string[] = [];
        for (const cell of selectAll(headRow, 'th,td')) {
          headers.push(trimmedText(cell));
        }
        const nameIndex: number = headers.indexOf('课程');
        const nodeIndex: number = headers.findIndex((value: string): boolean => value.indexOf('节次') >= 0);
        if (nameIndex < 0 || nodeIndex < 0) {
          continue;
        }
        const teacherIndex: number = headers.findIndex((value: string): boolean => value.indexOf('教师') >= 0);
        const roomIndex: number = headers.findIndex((value: string): boolean => value.indexOf('地点') >= 0);
        const weeksIndex: number = headers.findIndex((value: string): boolean => value.indexOf('周次') >= 0);
        const parityIndex: number = headers.findIndex((value: string): boolean => value.indexOf('单双周') >= 0);
        const creditIndex: number = headers.indexOf('学分');
        const bodyRows: SimpleHtmlElement[] = selectAll(table, 'tbody tr');
        for (const row of bodyRows) {
          const cells: SimpleHtmlElement[] = elementChildren(row);
          const name: string = cells.length > nameIndex
            ? cells[nameIndex].text().split(']').slice(1).join(']').trim()
            : '';
          const timing: string = cells.length > nodeIndex ? trimmedText(cells[nodeIndex]) : '';
          const day: number | null = WakeUpCompat.extractDay(timing.split('[')[0]);
          if (day === null) {
            continue;
          }
          const nodeText: string = timing.indexOf('[') >= 0
            ? timing.substring(timing.indexOf('[') + 1).split(']')[0]
            : '';
          const weeks: string = weeksIndex >= 0 && cells.length > weeksIndex
            ? trimmedText(cells[weeksIndex])
            : timing.indexOf('(') >= 0 ? timing.substring(timing.indexOf('(') + 1).split('周')[0] : '';
          const parityText: string = parityIndex >= 0 && cells.length > parityIndex
            ? trimmedText(cells[parityIndex]) : '';
          let parity: string = '';
          if (parityText.indexOf('单') >= 0) {
            parity = '单';
          } else if (parityText.indexOf('双') >= 0) {
            parity = '双';
          }
          let credit: number = 0;
          if (creditIndex >= 0 && cells.length > creditIndex) {
            const parsed: number = parseFloat(trimmedText(cells[creditIndex]));
            if (!isNaN(parsed) && isFinite(parsed) && parsed >= 0) {
              credit = parsed;
            }
          }
          const typedWeeks: string[] = [];
          const weekParts: string[] = weeks.replace(/，/g, ',').split(',');
          for (const part of weekParts) {
            const trimmed: string = part.trim();
            if (trimmed.indexOf('单') >= 0 || trimmed.indexOf('双') >= 0 || parity.length === 0) {
              typedWeeks.push(trimmed);
            } else {
              typedWeeks.push(trimmed + parity);
            }
          }
          const teacher: string = teacherIndex >= 0 && cells.length > teacherIndex
            ? cells[teacherIndex].text().split(']').slice(1).join(']')
            : '';
          const room: string = roomIndex >= 0 && cells.length > roomIndex ? trimmedText(cells[roomIndex]) : '';
          for (const course of emit(name, teacher, room, day, nodeText, typedWeeks.join(','), credit)) {
            formatTwo.push(course);
          }
        }
      }
    }
    if (formatTwo.length > 0) {
      return formatTwo;
    }
    errors.push('chain2 thead: no valid course row');

    const kbDiv: JwCourseRecord[] = [];
    const kbDivCellLines = (cell: SimpleHtmlElement): string[] => {
      const raw: string = cell.html();
      if (raw.trim().length === 0) {
        return [trimmedText(cell)].filter((line: string): boolean => line.length > 0);
      }
      const withBreaks: string = raw
        .replace(/<script[^>]*>[\s\S]*?<\/script>/gi, '')
        .replace(/<style[^>]*>[\s\S]*?<\/style>/gi, '')
        .replace(/<(br|hr)\b[^>]*>/gi, '\n')
        .replace(/<\/?(div|p|li)\b[^>]*>/gi, '\n')
        .replace(/<[^>]+>/g, '')
        .replace(/&nbsp;/gi, ' ')
        .replace(/&amp;/gi, '&')
        .replace(/&lt;/gi, '<')
        .replace(/&gt;/gi, '>')
        .replace(/&quot;/gi, '"')
        .replace(/&#39;/gi, "'");
      return withBreaks.split('\n').map((line: string): string => line.trim())
        .filter((line: string): boolean => line.length > 0);
    };
    const addKbDivEntry = (name: string, detail: string, day: number, section: number): void => {
      const parts: string[] = [];
      for (const part of detail.split(/\s+/)) {
        if (part.trim().length > 0) {
          parts.push(part);
        }
      }
      if (name.trim().length === 0 || parts.length === 0) {
        return;
      }
      const room: string = parts.length > 1 ? parts[parts.length - 1] : '';
      for (const course of emit(name, '', room, day, section.toString(), parts[0])) {
        kbDiv.push(course);
      }
    };
    for (const doc of documents) {
      const tables: SimpleHtmlElement[] = selectAll(doc, '#kbDiv');
      for (const table of tables) {
        const bodies: SimpleHtmlElement[] = selectAll(table, 'tbody');
        if (bodies.length === 0) {
          continue;
        }
        const body: SimpleHtmlElement = bodies[bodies.length - 1];
        const rows: SimpleHtmlElement[] = selectAll(body, 'tr').filter((row: SimpleHtmlElement): boolean =>
          selectAll(row, 'th').length === 0 && !trimmedText(row).includes('星期一'));
        for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
          const allCells: SimpleHtmlElement[] = selectAll(rows[rowIndex], 'td');
          const cells: SimpleHtmlElement[] = allCells.slice(Math.max(0, allCells.length - 7));
          for (let dayIndex = 0; dayIndex < cells.length; dayIndex++) {
            for (const line of kbDivCellLines(cells[dayIndex])) {
              const entryPattern: RegExp = new RegExp('(.+?)[(（](\\d[^()（）]*)[)）](?!\\s*[(（]\\d)', 'g');
              const entries: string[][] = [];
              let entry: RegExpExecArray | null = entryPattern.exec(line);
              while (entry !== null) {
                entries.push([entry[1].trim(), entry[2].trim()]);
                entry = entryPattern.exec(line);
              }
              if (entries.length > 0) {
                for (const pair of entries) {
                  addKbDivEntry(pair[0], pair[1], dayIndex + 1, rowIndex + 1);
                }
              } else {
                const open: number = line.lastIndexOf('(');
                const name: string = (open >= 0 ? line.substring(0, open) : line).trim();
                const detail: string = open >= 0 ? line.substring(open + 1).split(')')[0] : '';
                addKbDivEntry(name, detail, dayIndex + 1, rowIndex + 1);
              }
            }
          }
        }
      }
    }
    if (kbDiv.length > 0) {
      return kbDiv;
    }
    errors.push('chain3 #kbDiv: no valid timetable cell');
    return [];
  }

  /** The node bounds of a Kingosoft period label. */
  static kingoNodes(text: string): WeekPairHelper | null {
    if (text.trim() === '傍晚') {
      const dusk: WeekPairHelper = { first: 9, second: 9 };
      return dusk;
    }
    const match: RegExpExecArray | null = /^\s*(\d+)(?:\s*[-~至]\s*(\d+))?\s*(?:节)?\s*$/.exec(text);
    if (match === null) {
      return null;
    }
    const first: number = parseInt(match[1], 10);
    if (isNaN(first)) {
      return null;
    }
    let last: number = first;
    if (match[2].length > 0) {
      last = parseInt(match[2], 10);
      if (isNaN(last)) {
        return null;
      }
    }
    if (first < 1 || first > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
      last < first || last > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
      return null;
    }
    const result: WeekPairHelper = { first: first, second: last };
    return result;
  }

  /** Older catalog declarations may route a classic EAMS page here. */
  static parseKingoTaskActivity(source: string): JwCourseRecord[] {
    return new JwClassicEamsParser(source).generateCourseList() as JwCourseRecord[];
  }

  /** XJU dgData: compatible with two header shapes. */
  static parseXju(source: string): JwCourseRecord[] {
    let table: SimpleHtmlElement | null = selectFirstOf(parseHtml(source), '#ctl00_contentParent_dgData');
    if (table === null) {
      table = selectFirstOf(parseHtml(source), '#contentParent_dgData');
    }
    if (table === null) {
      return [];
    }
    const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
    if (rows.length === 0) {
      return [];
    }
    const ths: SimpleHtmlElement[] = selectAll(rows[0], 'th');
    if (ths.length === 0) {
      return [];
    }
    let firstDayIdx: number = -1;
    for (let index = 0; index < ths.length; index++) {
      if (/星期[一二三四五六日天]/.test(elementText(ths[index]))) {
        firstDayIdx = index;
        break;
      }
    }
    if (firstDayIdx < 0) {
      return [];
    }
    const firstDayLabel: string = elementText(ths[firstDayIdx]);
    let dayOfFirstCol: number = 7;
    if (firstDayLabel.indexOf('星期一') >= 0) {
      dayOfFirstCol = 1;
    } else if (firstDayLabel.indexOf('星期二') >= 0) {
      dayOfFirstCol = 2;
    } else if (firstDayLabel.indexOf('星期三') >= 0) {
      dayOfFirstCol = 3;
    } else if (firstDayLabel.indexOf('星期四') >= 0) {
      dayOfFirstCol = 4;
    } else if (firstDayLabel.indexOf('星期五') >= 0) {
      dayOfFirstCol = 5;
    } else if (firstDayLabel.indexOf('星期六') >= 0) {
      dayOfFirstCol = 6;
    }
    const nodeLabelToInt = (raw: string): number | null => {
      const trimmed: string = raw.trim();
      const plain: number = parseInt(trimmed, 10);
      if (!isNaN(plain)) {
        return plain >= 1 && plain <= 20 ? plain : null;
      }
      const chinese: Record<string, number> = {
        '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6,
        '七': 7, '八': 8, '九': 9, '十': 10, '十一': 11, '十二': 12
      };
      const mapped: number | undefined = chinese[trimmed];
      if (mapped !== undefined) {
        return mapped;
      }
      const range: RegExpExecArray | null = /第(\d+)\s*[-–~]\s*\d+节/.exec(trimmed);
      if (range !== null) {
        const parsed: number = parseInt(range[1], 10);
        if (!isNaN(parsed) && parsed >= 1 && parsed <= 20) {
          return parsed;
        }
      }
      return null;
    };
    const dataRows: SimpleHtmlElement[] = rows.slice(1);
    const rowToNode: number[] = [];
    let lastNode: number = 0;
    for (const row of dataRows) {
      let thisNode: number = 0;
      for (const td of selectAll(row, 'td')) {
        if (attr(td, 'align').toLowerCase() === 'center') {
          const parsed: number | null = nodeLabelToInt(trimmedText(td));
          if (parsed !== null) {
            thisNode = parsed;
            break;
          }
        }
      }
      if (thisNode === 0) {
        thisNode = lastNode;
      } else {
        lastNode = thisNode;
      }
      rowToNode.push(thisNode);
    }
    const cellText: Map<string, string> = new Map<string, string>();
    const colExpire: Map<number, number> = new Map<number, number>();
    for (let rowIdx = 0; rowIdx < dataRows.length; rowIdx++) {
      const occupiedNow: number[] = [];
      for (const entry of Array.from(colExpire.entries())) {
        if (entry[1] >= rowIdx) {
          occupiedNow.push(entry[0]);
        }
      }
      let col: number = 0;
      for (const td of selectAll(dataRows[rowIdx], 'td')) {
        const cs: number = hasAttr(td, 'colspan') ? parseInt(attr(td, 'colspan'), 10) : 1;
        const rs: number = hasAttr(td, 'rowspan') ? parseInt(attr(td, 'rowspan'), 10) : 1;
        if (isNaN(cs) || cs < 1 || cs > ths.length || isNaN(rs) || rs < 1 || rs > dataRows.length - rowIdx) {
          return [];
        }
        while (occupiedNow.indexOf(col) >= 0) {
          col++;
        }
        if (col + cs > ths.length) {
          if (trimmedText(td).length === 0 && cs === 1 && rs === 1) {
            continue;
          }
          return [];
        }
        const isCenter: boolean = attr(td, 'align').toLowerCase() === 'center';
        const raw: string = trimmedText(td).replace(/ /g, ' ').replace(/{/g, '｛').replace(/}/g, '｝');
        for (let index = 0; index < cs; index++) {
          const column: number = col + index;
          if (!isCenter && raw.length > 0) {
            cellText.set(column.toString() + ':' + rowIdx.toString(), raw);
            for (let offset = 1; offset < rs; offset++) {
              cellText.set(column.toString() + ':' + (rowIdx + offset).toString(), raw);
            }
          }
          if (rs > 1) {
            colExpire.set(column, rowIdx + rs - 1);
          }
        }
        col += cs;
      }
    }
    let firstDayCol: number = -1;
    for (let index = 0; index < ths.length; index++) {
      if (/星期[一二三四五六日天]/.test(elementText(ths[index]))) {
        firstDayCol = index;
        break;
      }
    }
    const grid: Map<string, string> = new Map<string, string>();
    for (const entry of Array.from(cellText.entries())) {
      const parts: string[] = entry[0].split(':');
      const col: number = parseInt(parts[0], 10);
      const rowIdx: number = parseInt(parts[1], 10);
      const raw: string = entry[1];
      if (raw.length === 0) {
        continue;
      }
      const node: number = rowToNode[rowIdx];
      if (node < 1 || node > 20) {
        continue;
      }
      if (col < firstDayCol) {
        continue;
      }
      const dayColIdx: number = col - firstDayCol;
      if (dayColIdx < 0 || dayColIdx > 6) {
        continue;
      }
      const day: number = ((dayOfFirstCol - 1 + dayColIdx) % 7) + 1;
      grid.set(day.toString() + ':' + node.toString(), raw);
    }
    if (grid.size === 0) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const emitted: string[] = [];
    for (let node = 1; node <= 20; node++) {
      for (let day = 1; day <= 7; day++) {
        const key: string = day.toString() + ':' + node.toString();
        if (emitted.indexOf(key) >= 0) {
          continue;
        }
        const raw: string | undefined = grid.get(key);
        if (raw === undefined || raw.length === 0) {
          continue;
        }
        let endNode: number = node;
        while (endNode + 1 <= 20) {
          const next: string | undefined = grid.get(day.toString() + ':' + (endNode + 1).toString());
          if (next === undefined || next !== raw) {
            break;
          }
          endNode++;
        }
        for (let index = node; index <= endNode; index++) {
          emitted.push(day.toString() + ':' + index.toString());
        }
        for (const course of WakeUpCompat.extractXjuCourses(raw, day, node, endNode)) {
          output.push(course);
        }
      }
    }
    return output;
  }

  /** Splits a single XJU cell into course records. */
  static extractXjuCourses(cellText: string, day: number, startNode: number, endNode: number): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    if (cellText.length === 0) {
      return output;
    }
    const blocks: string[] = [];
    for (const raw of cellText.split(/[；;]/)) {
      const trimmed: string = raw.trim();
      if (trimmed.length > 0) {
        blocks.push(trimmed);
      }
    }
    for (const block of blocks) {
      if (block.indexOf('｛') >= 0) {
        const matches: RegExpExecArray[] = regexAll(block, /｛([^｝]+)｝/g);
        if (matches.length > 0) {
          const firstInner: string = matches[0][1];
          const namePrefix: string = block.substring(0, matches[0].index).trim();
          const isLegacy: boolean = namePrefix.length === 0 &&
            firstInner.indexOf('(') >= 0 && firstInner.indexOf('[') >= 0;
          if (isLegacy) {
            const name: string = firstInner.split('(')[0].trim();
            const weekMatch: RegExpExecArray | null = /\(([^)]*)\)/.exec(firstInner);
            const weeksSection: string = weekMatch !== null ? weekMatch[1] : '';
            const bracketMatch: RegExpExecArray | null = /\[([^\]]*)\]/.exec(firstInner);
            const bracket: string = bracketMatch !== null ? bracketMatch[1] : '';
            const teacherMatch: RegExpExecArray | null = /教师[:：]([^,，\]]*)/.exec(bracket);
            const roomMatch: RegExpExecArray | null = /地点[:：]([^,，\]]*)/.exec(bracket);
            const teacher: string = teacherMatch !== null ? teacherMatch[1].trim() : '';
            const room: string = roomMatch !== null ? roomMatch[1].trim() : '';
            for (const weekEntry of weeksSection.split(/[、，,]/)) {
              const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(weekEntry);
              for (const week of weeks) {
                output.push(createCourse(name, room, teacher, day, startNode, endNode,
                  week.first, week.second, week.third));
              }
            }
            continue;
          }
          const name: string = namePrefix;
          for (const match of matches) {
            const inner: string = match[1];
            const slots: XjuWeekSlot[] = WakeUpCompat.parseXjuWeeksWithBrackets(inner);
            for (const slot of slots) {
              output.push(createCourse(name, slot.room, slot.teacher, day, startNode, endNode,
                slot.from, slot.to, slot.type));
            }
          }
          continue;
        }
      }
      if (block.startsWith('｛') && block.endsWith('｝')) {
        const inner: string = block.substring(1, block.length - 1);
        const name: string = inner.split('(')[0].trim();
        const weekMatch: RegExpExecArray | null = /\(([^)]*)\)/.exec(inner);
        if (weekMatch === null) {
          continue;
        }
        const weeksSection: string = weekMatch[1];
        const bracketMatch: RegExpExecArray | null = /\[([^\]]*)\]/.exec(inner);
        const bracket: string = bracketMatch !== null ? bracketMatch[1] : '';
        const teacherMatch: RegExpExecArray | null = /教师[:：]([^,，\]]*)/.exec(bracket);
        const roomMatch: RegExpExecArray | null = /地点[:：]([^,，\]]*)/.exec(bracket);
        const teacher: string = teacherMatch !== null ? teacherMatch[1].trim() : '';
        const room: string = roomMatch !== null ? roomMatch[1].trim() : '';
        for (const weekEntry of weeksSection.split(/[、，,]/)) {
          const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(weekEntry);
          for (const week of weeks) {
            output.push(createCourse(name, room, teacher, day, startNode, endNode,
              week.first, week.second, week.third));
          }
        }
      }
    }
    return output;
  }

  /** 形态 B 块内解析: "12-19周[教师:孙冬璞,地点:待定]" */
  static parseXjuWeeksWithBrackets(inner: string): XjuWeekSlot[] {
    const output: XjuWeekSlot[] = [];
    const segments: RegExpExecArray[] = regexAll(inner, /([^\[\]]+)\[([^\[\]]*)\]/g);
    if (segments.length === 0 || inner.substring(segments[segments.length - 1].index +
      segments[segments.length - 1][0].length).trim().length > 0) {
      return output;
    }
    for (const segment of segments) {
      let weeks: string = segment[1].trim();
      while (weeks.length > 0 && (weeks.startsWith('、') || weeks.startsWith('，') || weeks.startsWith(','))) {
        weeks = weeks.substring(1).trim();
      }
      const bracket: string = segment[2];
      const teacherMatch: RegExpExecArray | null = /教师[:：]([^,，\]]*)/.exec(bracket);
      const roomMatch: RegExpExecArray | null = /地点[:：]([^,，\]]*)/.exec(bracket);
      const teacher: string = teacherMatch !== null ? teacherMatch[1].trim() : '';
      const room: string = roomMatch !== null ? roomMatch[1].trim() : '';
      const ranges = schoolWeekRanges(weeks, true);
      for (const range of ranges) {
        const slot: XjuWeekSlot = {
          from: range.first,
          to: range.last,
          teacher: teacher,
          room: room,
          type: range.parity
        };
        output.push(slot);
      }
    }
    return output;
  }

  /** Suzhou graduate grid: non-centered rows are periods, centered cells are gutters. */
  static parseSuda(source: string): JwCourseRecord[] {
    const doc: SimpleHtmlElement = parseHtml(source);
    let table: SimpleHtmlElement | null = doc.getElementById('DataGrid1');
    if (table === null) {
      table = doc.getElementById('MainWork_DataGrid1');
    }
    if (table === null) {
      return [];
    }
    const occupiedUntil: number[] = [0, 0, 0, 0, 0, 0, 0];
    const output: JwCourseRecord[] = [];
    let node: number = 0;
    const rows: SimpleHtmlElement[] = selectAll(table, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestTable(row) === table);
    for (const row of rows) {
      if (attr(row, 'align').toLowerCase() === 'center' ||
        elementChildren(row).some((child: SimpleHtmlElement): boolean => child.tag === 'th')) {
        continue;
      }
      const children: SimpleHtmlElement[] = elementChildren(row);
      let isWeekdayHeader: boolean = false;
      for (const child of children) {
        if (/(?:星期|周)[一二三四五六日天]/.test(trimmedText(child))) {
          isWeekdayHeader = true;
          break;
        }
      }
      if (isWeekdayHeader) {
        continue;
      }
      node++;
      if (node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        break;
      }
      let column: number = 0;
      const cells: SimpleHtmlElement[] = elementChildren(row).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      for (const cell of cells) {
        if (attr(cell, 'align').toLowerCase() === 'center') {
          continue;
        }
        while (column < 7 && occupiedUntil[column] >= node) {
          column++;
        }
        if (column >= 7) {
          break;
        }
        const day: number = column + 1;
        const span: number = hasAttr(cell, 'rowspan') ? parseInt(attr(cell, 'rowspan'), 10) : 1;
        let end: number | null = null;
        if (!isNaN(span)) {
          end = WakeUpCompat.explicitEnd(node, span);
        }
        occupiedUntil[column] = end !== null ? end :
          (isNaN(span) || span > 0 ? EXPLICIT_SCHEDULE_RESOURCE_BOUND : node);
        column++;
        if (end === null || trimmedText(cell).length === 0) {
          continue;
        }
        const blocks: string[] = cell.html().split(new RegExp('(?:<br\\s*\\/?>\\s*){2,}', 'i'));
        for (const block of blocks) {
          const lines: string[] = [];
          for (const raw of block.split(new RegExp('<br\\s*\\/?>', 'i'))) {
            const line: string = fragmentText(raw);
            if (line.length > 0) {
              lines.push(line);
            }
          }
          let name: string = '';
          for (const line of lines) {
            if (line.startsWith('课程:') || line.startsWith('课程：')) {
              name = line.split(':').slice(1).join(':').split('：').slice(1).join('：').trim();
              break;
            }
          }
          if (name.length === 0 && lines.length > 0) {
            name = lines[0];
          }
          let room: string = '';
          for (const line of lines) {
            if (line.startsWith('(') && line.indexOf('辅讲教师') < 0) {
              room = line.substring(line.indexOf('(') + 1).split(')')[0].trim();
              break;
            }
          }
          let teacher: string = '';
          for (const line of lines) {
            if (line.startsWith('主讲教师:') || line.startsWith('主讲教师：')) {
              teacher = line.split(':').slice(1).join(':').split('：').slice(1).join('：').trim();
              break;
            }
          }
          if (name.trim().length === 0) {
            continue;
          }
          for (const line of lines) {
            if (!/\d周/.test(line)) {
              continue;
            }
            for (const token of line.split(/[;；,，]/)) {
              const week: RegExpExecArray | null =
                /第?\s*(\d+)(?:\s*-\s*(\d+))?\s*周(?:单双|[单双])?/.exec(token);
              if (week === null) {
                continue;
              }
              const from: number = parseInt(week[1], 10);
              const to: number = week[2].length > 0 ? parseInt(week[2], 10) : from;
              if (isNaN(from) || isNaN(to)) {
                continue;
              }
              let type: number = 0;
              if (token.indexOf('单双') >= 0) {
                type = 0;
              } else if (token.indexOf('单') >= 0) {
                type = 1;
              } else if (token.indexOf('双') >= 0) {
                type = 2;
              }
              if (from > 0 && to >= from) {
                output.push(createCourse(name, room, teacher, day, node, end, from, to, type));
              }
            }
          }
        }
      }
    }
    return distinctCourses(output);
  }

  /** explicitScheduleEnd: the inclusive end of a declared span. */
  static explicitEnd(first: number, length: number): number | null {
    if (first < 1 || first > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
      return null;
    }
    if (length < 1 || length > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
      return null;
    }
    if (first > EXPLICIT_SCHEDULE_RESOURCE_BOUND - length + 1) {
      return null;
    }
    return first + length - 1;
  }

  static confidence(source: string, markers: string[]): number {
    for (const marker of markers) {
      if (source.toLowerCase().indexOf(marker.toLowerCase()) >= 0) {
        return 90;
      }
    }
    const trimmed: string = source.trimStart();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return 70;
    }
    return 0;
  }

  static features(source: string, markers: string[]): string[] {
    const result: string[] = [];
    for (const marker of markers) {
      if (source.toLowerCase().indexOf(marker.toLowerCase()) >= 0) {
        result.push('marker=' + marker);
      }
    }
    return result;
  }

  static parseShuwei(source: string): JwCourseRecord[] {
    const payload: string = source.indexOf("index.js');") >= 0
      ? source.substring(source.indexOf("index.js');") + "index.js');".length)
      : source;
    const root: Object | null = parseJsonOrNull(payload);
    if (root === null) {
      return [];
    }
    const object: Record<string, Object> | null = asJsonObject(root);
    if (object !== null) {
      const slots: Object[] | null = jsonOptArray(object, 'activities');
      if (slots !== null) {
        let hasArray: boolean = false;
        for (const slot of slots) {
          if (asJsonArray(slot) !== null) {
            hasArray = true;
            break;
          }
        }
        if (hasArray) {
          let units: number = 12;
          if (jsonHas(object, 'unitCount')) {
            units = jsonOptInt(object, 'unitCount', 0);
          } else {
            const courseUnits: Object[] | null = jsonOptArray(object, 'courseUnits');
            units = courseUnits !== null ? courseUnits.length : 12;
          }
          if (units <= 0) {
            return [];
          }
          const output: JwCourseRecord[] = [];
          for (let index = 0; index < slots.length; index++) {
            const day: number = Math.floor(index / units) + 1;
            if (day < 1 || day > 7) {
              continue;
            }
            const node: number = index % units + 1;
            const items: Object[] | null = asJsonArray(slots[index]);
            if (items === null) {
              continue;
            }
            for (const raw of items) {
              const item: Record<string, Object> | null = asJsonObject(raw);
              if (item === null) {
                continue;
              }
              const name: string = jsonOptString(item, 'courseName').trim();
              const bitmap: string = jsonOptString(item, 'vaildWeeks').trim();
              if (name.trim().length === 0) {
                continue;
              }
              let invalid: boolean = false;
              for (let bit = 0; bit < bitmap.length; bit++) {
                const value: string = bitmap.charAt(bit);
                if (value !== '0' && value !== '1') {
                  invalid = true;
                  break;
                }
              }
              if (invalid) {
                continue;
              }
              for (let week = 1; week < bitmap.length; week++) {
                if (bitmap.charAt(week) === '1') {
                  output.push(createCourse(name, jsonOptString(item, 'roomName'),
                    jsonOptString(item, 'teacherName'), day, node, node, week, week));
                }
              }
            }
          }
          return distinctCourses(output);
        }
      }
    }
    const result: JwCourseRecord[] = [];
    WakeUpCompat.visit(root, result, 0);
    return distinctCourses(result);
  }

  /** Walks the JSON tree looking for activity rows. */
  static visit(value: Object, result: JwCourseRecord[], depth: number): void {
    if (depth > 5) {
      return;
    }
    const array: Object[] | null = asJsonArray(value);
    if (array !== null) {
      for (const item of array) {
        const record: Record<string, Object> | null = asJsonObject(item);
        if (record !== null) {
          const courses: JwCourseRecord[] | null = WakeUpCompat.parseActivity(record);
          if (courses !== null) {
            for (const course of courses) {
              result.push(course);
            }
          }
        }
        WakeUpCompat.visit(item, result, depth + 1);
      }
      return;
    }
    const object: Record<string, Object> | null = asJsonObject(value);
    if (object === null) {
      return;
    }
    for (const key of ['activities', 'courseUnits', 'unitList']) {
      const rows: Object[] | null = jsonOptArray(object, key);
      if (rows === null) {
        continue;
      }
      for (const raw of rows) {
        const row: Record<string, Object> | null = asJsonObject(raw);
        if (row === null) {
          continue;
        }
        const courses: JwCourseRecord[] | null = WakeUpCompat.parseActivity(row);
        if (courses !== null) {
          for (const course of courses) {
            result.push(course);
          }
        }
      }
    }
    for (const key of Object.keys(object)) {
      const child: Object = object[key];
      if (child !== undefined && child !== null) {
        WakeUpCompat.visit(child, result, depth + 1);
      }
    }
  }

  /** UMOOC 教务系统 HTML 解析器. */
  static parseUmooc(source: string): JwCourseRecord[] {
    const table: SimpleHtmlElement | null = parseHtml(source).getElementById('timetable');
    if (table === null) {
      return [];
    }
    const collected: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = table.getElementsByClass('infolist_hr_common');
    for (const row of rows) {
      let headerNode: number | null = null;
      const cells: SimpleHtmlElement[] = elementChildren(row);
      for (const cell of cells) {
        if (cell.tag === 'th') {
          const match: RegExpExecArray | null = /第\s*(\d+)\s*节/.exec(elementText(cell));
          if (match !== null) {
            headerNode = parseInt(match[1], 10);
          }
        }
        if (cell.html().indexOf('&lt;&lt;') < 0) {
          continue;
        }
        const identity: string[] = cell.id.split('-');
        if (identity.length !== 2) {
          continue;
        }
        const day: number = parseInt(identity[0].trim(), 10);
        if (isNaN(day)) {
          continue;
        }
        let node: number | null = headerNode;
        if (node === null) {
          const fallback: number = parseInt(identity[1].trim(), 10);
          node = isNaN(fallback) ? null : fallback;
        }
        if (node === null) {
          continue;
        }
        if (day < 1 || day > 7 || node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        const blocks: string[] = cell.html().split('&lt;&lt;').slice(1);
        for (const block of blocks) {
          const lines: string[] = [];
          for (const raw of block.split(new RegExp('<br\\s*\\/?>', 'i'))) {
            lines.push(fragmentText(raw));
          }
          let end: number = lines.length - 1;
          while (end >= 0 && lines[end].trim().length === 0) {
            end--;
          }
          const kept: string[] = [];
          for (let index = 0; index <= end; index++) {
            kept.push(lines[index]);
          }
          if (kept.length < 3) {
            continue;
          }
          const name: string = kept[0].split('>>')[0].trim();
          if (name.length === 0) {
            continue;
          }
          const room: string = kept[1];
          const teacher: string = kept.length < 5 ? kept[1] : kept[2];
          let weeksText: string = '';
          let found: boolean = false;
          for (let index = kept.length - 1; index >= 0; index--) {
            const line: string = kept[index];
            const numeric: boolean = /\d/.test(line) && line.indexOf('学时') < 0 &&
              line.indexOf('补课') < 0 && !/\d.*节|T\d/.test(line);
            const parity: boolean = /[全双单]周/.test(line);
            if (numeric || parity) {
              weeksText = line.split('【')[0].trim();
              found = true;
              break;
            }
          }
          if (!found) {
            continue;
          }
          for (const week of umoocWeeks(weeksText)) {
            collected.push(createCourse(name, room, teacher, day, node, node, week, week));
          }
        }
      }
    }
    return mergeCourseWeeks(collected);
  }

  /** YL uses nested course boxes. The first table column is a period gutter. */
  static parseYl(source: string): JwCourseRecord[] {
    const table: SimpleHtmlElement | null =
      selectFirstOf(parseHtml(source), 'div[class*=app-components-CourseTimeTable-styles-timeTable]');
    if (table === null) {
      return [];
    }
    const body: SimpleHtmlElement | null = selectFirstOf(table, 'tbody');
    if (body === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(body, 'tr');
    for (const row of rows) {
      const cells: SimpleHtmlElement[] = elementChildren(row).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7) {
          continue;
        }
        const boxes: SimpleHtmlElement[] =
          selectAll(cells[day], 'div[class*=app-components-CourseTimeTable-styles-courseBox]');
        for (const box of boxes) {
          const fields: SimpleHtmlElement[] = elementChildren(box);
          if (fields.length < 5) {
            continue;
          }
          const name: string = trimmedText(fields[0]);
          const timing: SimpleHtmlElement[] = elementChildren(fields[1]);
          if (name.length === 0 || timing.length < 3) {
            continue;
          }
          const nodes: number[] = [];
          const matches: RegExpExecArray[] = regexAll(elementText(timing[2]), /\d+/g);
          for (const match of matches) {
            nodes.push(parseInt(match[0], 10));
          }
          if (nodes.length === 0) {
            continue;
          }
          const start: number = nodes[0];
          const end: number = nodes[nodes.length - 1];
          if (start < 1 || end < start) {
            continue;
          }
          const room: string = elementText(fields[3]).split('(')[0].trim();
          const teacher: string = trimmedText(fields[4]);
          const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(elementText(timing[1]));
          for (const week of weeks) {
            if (week.first >= 1 && week.second >= week.first) {
              output.push(createCourse(name, room, teacher, day, start, end,
                week.first, week.second, week.third));
            }
          }
        }
      }
    }
    return distinctCourses(output);
  }

  static parseActivity(row: Record<string, Object>): JwCourseRecord[] | null {
    const name: string = WakeUpCompat.first(row,
      ['courseName', 'course', 'name', 'kcmc', 'KCM']);
    const day: number | null = WakeUpCompat.firstInt(row,
      ['weekday', 'weekDay', 'dayOfWeek', 'classDay', 'xqj', 'day', 'xq']);
    const start: number | null = WakeUpCompat.firstInt(row,
      ['startSection', 'beginSection', 'beginNumber', 'startNode', 'ksjc', 'start']);
    if (name.trim().length === 0 || day === null || day < 1 || day > 7 || start === null || start < 1) {
      return null;
    }
    let end: number = start;
    const parsedEnd: number | null = WakeUpCompat.firstInt(row,
      ['endSection', 'endNumber', 'endNode', 'jsjc', 'end']);
    if (parsedEnd !== null) {
      end = parsedEnd;
    }
    if (end < start) {
      return null;
    }
    let weeks: WeekTriple[] = [];
    if (jsonHas(row, 'startWeek') && jsonHas(row, 'endWeek')) {
      const from: number | null = WakeUpCompat.firstInt(row, ['startWeek']);
      const to: number | null = WakeUpCompat.firstInt(row, ['endWeek']);
      if (from === null || to === null) {
        return null;
      }
      let type: number = 0;
      if (jsonHas(row, 'type')) {
        const parsed: number | null = WakeUpCompat.firstInt(row, ['type']);
        if (parsed === null) {
          return null;
        }
        type = parsed;
      }
      if (type < 0 || type > 3) {
        return null;
      }
      weeks = [{ first: from, second: to, third: type }];
    } else {
      weeks = WakeUpCompat.parseWeekTokens(WakeUpCompat.first(row,
        ['weeksStr', 'weekDescription', 'week', 'weeks', 'zc']));
    }
    for (const week of weeks) {
      if (week.first < 1 || week.second < week.first) {
        return null;
      }
    }
    if (weeks.length === 0) {
      return null;
    }
    const room: string = WakeUpCompat.first(row,
      ['room', 'classroom', 'classroomName', 'location', 'JASMC', 'cdmc']);
    const teacher: string = WakeUpCompat.first(row,
      ['teacher', 'teacherName', 'teachers', 'attendClassTeacher', 'SKJS', 'xm']);
    const output: JwCourseRecord[] = [];
    for (const week of weeks) {
      output.push(createCourse(name, room, teacher, day, start, end, week.first, week.second, week.third));
    }
    return output;
  }

  static parseWeekTokens(value: string): WeekTriple[] {
    if (value.trim().length === 0) {
      return [];
    }
    const output: WeekTriple[] = [];
    const tokens: string[] = value.replace(/周/g, '').split(/[,，;；]/);
    for (const raw of tokens) {
      const token: string = raw.trim();
      if (token.length === 0) {
        continue;
      }
      let type: number = 0;
      if (token.indexOf('单') >= 0) {
        type = 1;
      } else if (token.indexOf('双') >= 0) {
        type = 2;
      }
      const numbers: number[] = [];
      const matches: RegExpExecArray[] = regexAll(token, /\d+/g);
      for (const match of matches) {
        numbers.push(parseInt(match[0], 10));
      }
      if (numbers.length === 0) {
        continue;
      }
      const last: number = numbers.length > 1 ? numbers[1] : numbers[0];
      output.push({ first: numbers[0], second: last, third: type });
    }
    return output;
  }

  static parseJsonCourses(root: Object): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const walk = (value: Object, depth: number): void => {
      if (depth > 5) {
        return;
      }
      const array: Object[] | null = asJsonArray(value);
      if (array !== null) {
        for (const item of array) {
          const record: Record<string, Object> | null = asJsonObject(item);
          if (record !== null) {
            const courses: JwCourseRecord[] | null = WakeUpCompat.parseActivity(record);
            if (courses !== null) {
              for (const course of courses) {
                result.push(course);
              }
            }
          }
          walk(item, depth + 1);
        }
        return;
      }
      const object: Record<string, Object> | null = asJsonObject(value);
      if (object === null) {
        return;
      }
      for (const key of Object.keys(object)) {
        const child: Object = object[key];
        if (child !== undefined && child !== null) {
          walk(child, depth + 1);
        }
      }
    };
    walk(root, 0);
    return result;
  }

  static parseMarkedTable(source: string, markers: string[]): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(parseHtml(source), 'tr');
    for (const row of rows) {
      const cells: SimpleHtmlElement[] = selectAll(row, 'td,th');
      if (cells.length < 3) {
        continue;
      }
      const parts: string[] = [];
      for (const cell of cells) {
        parts.push(trimmedText(cell));
      }
      const text: string = parts.join(' | ');
      let anyMarker: boolean = false;
      for (const marker of markers) {
        if (source.toLowerCase().indexOf(marker.toLowerCase()) >= 0) {
          anyMarker = true;
          break;
        }
      }
      if (markers.length > 0 && !anyMarker && attr(row, 'data-day').trim().length === 0) {
        continue;
      }
      let name: string = attr(row, 'data-course').trim();
      if (name.length === 0) {
        name = cells.length > 0 ? trimmedText(cells[0]) : '';
      }
      let day: number = parseInt(attr(row, 'data-day'), 10);
      if (isNaN(day)) {
        const parsed: number | null = WakeUpCompat.extractDay(text);
        if (parsed === null) {
          continue;
        }
        day = parsed;
      }
      let node: number = parseInt(attr(row, 'data-node'), 10);
      if (isNaN(node)) {
        const parsed: number | null = WakeUpCompat.extractNode(text);
        if (parsed === null) {
          continue;
        }
        node = parsed;
      }
      const weeks: WeekTriple[] = WakeUpCompat.parseWeekTokens(attr(row, 'data-weeks'));
      const endRaw: number = parseInt(attr(row, 'data-end-node'), 10);
      const end: number = isNaN(endRaw) ? node : endRaw;
      if (name.trim().length === 0 || day < 1 || day > 7 || node < 1 || end < node) {
        continue;
      }
      for (const week of weeks) {
        if (week.first > 0 && week.second >= week.first) {
          const room: string = attr(row, 'data-room').trim().length > 0
            ? attr(row, 'data-room')
            : (cells.length > 3 ? trimmedText(cells[3]) : '');
          const teacher: string = attr(row, 'data-teacher').trim().length > 0
            ? attr(row, 'data-teacher')
            : (cells.length > 2 ? trimmedText(cells[2]) : '');
          output.push(createCourse(name, room, teacher, day, node, end,
            week.first, week.second, week.third));
        }
      }
    }
    return output;
  }

  static first(obj: Record<string, Object>, keys: string[]): string {
    for (const key of keys) {
      const value: string = jsonOptString(obj, key);
      if (value.trim().length > 0) {
        return value;
      }
    }
    return '';
  }

  static firstInt(obj: Record<string, Object>, keys: string[]): number | null {
    for (const key of keys) {
      const value: string = jsonOptString(obj, key).trim();
      if (value.length === 0) {
        continue;
      }
      const parsed: number = parseInt(value, 10);
      if (!isNaN(parsed)) {
        return parsed;
      }
    }
    return null;
  }

  static stripMarkup(value: string): string {
    return htmlToText(value).trim();
  }

  static extractDay(text: string): number | null {
    const match: RegExpExecArray | null = /(?:星期|周)\s*([一二三四五六日天1-7])/.exec(text);
    if (match === null) {
      return null;
    }
    const value: string = match[1];
    if (value === '一') {
      return 1;
    }
    if (value === '二') {
      return 2;
    }
    if (value === '三') {
      return 3;
    }
    if (value === '四') {
      return 4;
    }
    if (value === '五') {
      return 5;
    }
    if (value === '六') {
      return 6;
    }
    if (value === '日' || value === '天') {
      return 7;
    }
    const parsed: number = parseInt(value, 10);
    return isNaN(parsed) ? null : parsed;
  }

  static extractNode(text: string): number | null {
    const match: RegExpExecArray | null = /(?:第\s*)?(\d{1,2})\s*(?:[-~至](\d{1,2}))?\s*节/.exec(text);
    if (match === null) {
      return null;
    }
    const parsed: number = parseInt(match[1], 10);
    return isNaN(parsed) ? null : parsed;
  }

  static clock(value: number): string {
    const padded: string = value.toString().padStart(4, '0');
    return padded.substring(0, 2) + ':' + padded.substring(2);
  }

  static timeToNode(time: number): number {
    if (time < 1230) {
      return Math.floor((time - 800) / 100) + 1;
    }
    if (time < 1800) {
      return Math.floor((time - 1400) / 100) + 5;
    }
    return Math.floor((time - 1900) / 100) + 9;
  }

  static durationToNodes(start: number, end: number): number {
    const delta: number = end - start;
    if (delta >= 50 && delta <= 99) {
      return 1;
    }
    if (delta <= 200) {
      return 2;
    }
    if (delta >= 210 && delta <= 340) {
      return 3;
    }
    return 4;
  }
}

/** A two-number tuple where Kotlin had Pair<Int,Int>. */
export interface WeekPairHelper {
  first: number;
  second: number;
}

/** Whether the key holds an explicit JSON null. */
export function jsonIsNullValue(obj: Record<string, Object>, key: string): boolean {
  const value: Object = obj[key];
  return value === null;
}

/** The distinct values of a numeric list, in first-seen order. */
export function distinctNumbers(values: number[]): number[] {
  const result: number[] = [];
  for (const value of values) {
    if (result.indexOf(value) < 0) {
      result.push(value);
    }
  }
  return result;
}

/** The WakeUp marker parser base class. */
export abstract class WakeUpMarkerParser extends JwParser {
  protected readonly markers: string[];

  constructor(source: string, markers: string[]) {
    super(source);
    this.markers = markers;
  }

  override generateCourseList(): JwCourse[] {
    return WakeUpCompat.parse(this.source, this.markers);
  }

  override confidence(): number {
    return WakeUpCompat.confidence(this.source, this.markers);
  }

  override matchedFeatures(): string[] {
    return WakeUpCompat.features(this.source, this.markers);
  }
}

/**
 * Port of the Android JwKingoParser.kt.
 *
 * The Kingosoft super parser lives in WakeUpCompat; this class only adds the
 * Kingosoft specific confidence rules and the fallback chain.
 */
export class JwKingoParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwKingoParser';
  }
  constructor(source: string) {
    super(source, ['kingosoft', 'courseTableForStd', 'courseTableStudent', 'new TaskActivity',
      'CourseTableForStd', 'ScheduleTaskBean', 'xkinfo', 'kbDiv']);
  }

  override confidence(): number {
    if (this.source.indexOf('id="kbDiv"') >= 0 || this.source.indexOf("id='kbDiv'") >= 0) {
      return 95;
    }
    if (this.source.indexOf('<thead') >= 0 && this.source.indexOf('课程') >= 0 &&
      this.source.indexOf('节次') >= 0 && /(?:星期|周)[一二三四五六日天1-7]/.test(this.source)) {
      return 93;
    }
    if (this.source.indexOf('id="mytable"') >= 0 || this.source.indexOf("id='mytable'") >= 0) {
      return 91;
    }
    return super.confidence();
  }

  override generateCourseList(): JwCourse[] {
    const errors: string[] = [];
    const superHtml: JwCourseRecord[] = WakeUpCompat.parseKingoSuperHtml(this.source, errors);
    if (superHtml.length > 0) {
      return superHtml;
    }
    const taskActivity: JwCourseRecord[] = WakeUpCompat.parseKingoTaskActivity(this.source);
    if (taskActivity.length > 0) {
      return taskActivity;
    }
    const parent: JwCourseRecord[] = WakeUpCompat.parse(this.source, this.markers);
    if (parent.length > 0) {
      return parent;
    }
    errors.push('Classic EAMS TaskActivity 回退解析为空');
    errors.push('父类 WakeUpMarkerParser 链 (markers 命中回退) 解析为空');
    throw new Error('JwKingoParser (新青果 super 2026-10) 全链降级失败:\n' + errors.join('\n'));
  }
}

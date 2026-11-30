import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, elementChildren, elementText,
  selectAll, selectFirstOf, regexEntire, regexFirst, regexAll
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks } from './JwParserSupport';

/**
 * Port of the Android JwZptcParser.kt.
 *
 * The x coordinate selects a weekday header, not the weekday number.
 */
const ZPTC_COORDINATE_PATTERN: RegExp = /[^x]*x([0-9]+)_[^\s]+/;
const ZPTC_NODE_PATTERN: RegExp = /^第\s*([0-9]+)\s*-\s*([0-9]+)\s*节?/;
const ZPTC_BRACKET_PATTERN: RegExp = /\[([^\[\]]*)]/g;
const ZPTC_META_PATTERN: RegExp = /【([^【】]*)】/g;

export class JwZptcParser extends JwParser {

  override nameForDiag(): string {
    return 'JwZptcParser';
  }
  private tables: SimpleHtmlElement[] = [];
  private resolved: boolean = false;

  private resolveTables(): SimpleHtmlElement[] {
    if (this.resolved) {
      return this.tables;
    }
    this.resolved = true;
    this.tables = selectAll(parseHtml(this.source), '#kb');
    return this.tables;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const table of this.resolveTables()) {
      const headerRow: SimpleHtmlElement | null = selectAll(table, 'tr').filter(
        (row: SimpleHtmlElement): boolean => selectFirstOf(row, '#kb') === table)[0] ?? null;
      if (headerRow === null) {
        continue;
      }
      const headings: SimpleHtmlElement[] = elementChildren(headerRow);
      for (const block of selectAll(table, '.pbtd')) {
        const nested: SimpleHtmlElement[] = selectAll(block, '.pbtd').filter(
          (item: SimpleHtmlElement): boolean => item !== block);
        if (nested.length > 0) {
          continue;
        }
        const coordinate: RegExpExecArray | null = regexEntire(block.id, ZPTC_COORDINATE_PATTERN);
        if (coordinate === null) {
          continue;
        }
        const column: number = parseInt(coordinate[1], 10);
        if (isNaN(column)) {
          continue;
        }
        const heading: SimpleHtmlElement | undefined = headings[column];
        if (heading === undefined || heading.tag !== 'th') {
          continue;
        }
        const day: number =
          ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'].indexOf(elementText(heading).trim());
        if (day < 1 || day > 7) {
          continue;
        }
        const rawFields: string[] = [];
        const parts: string[] = elementText(block).trim().split('/');
        const limit: number = Math.min(3, parts.length);
        for (let index = 0; index < limit; index++) {
          rawFields.push(parts[index].trim());
        }
        if (rawFields.length !== 3 || rawFields[0].length === 0) {
          continue;
        }
        let parity: number;
        if (rawFields[1] === '每周') {
          parity = 0;
        } else if (rawFields[1] === '单周') {
          parity = 1;
        } else if (rawFields[1] === '双周') {
          parity = 2;
        } else {
          continue;
        }
        const details: string = rawFields[2];
        let cut: number = details.length;
        for (let index = 0; index < details.length; index++) {
          const ch: string = details.charAt(index);
          if (ch === '[' || ch === '【') {
            cut = index;
            break;
          }
        }
        const node: RegExpExecArray | null = regexEntire(details.substring(0, cut).trim(), ZPTC_NODE_PATTERN);
        if (node === null) {
          continue;
        }
        const start: number = parseInt(node[1], 10);
        const end: number = parseInt(node[2], 10);
        if (isNaN(start) || isNaN(end)) {
          continue;
        }
        // The source declares adjacent pairs. A contradictory explicit end must not be ignored.
        if (start < 1 || start > 29 || end !== start + 1) {
          continue;
        }
        const bracketFields: RegExpExecArray[] = regexAll(details, ZPTC_BRACKET_PATTERN);
        if (bracketFields.length < 2) {
          continue;
        }
        const weekText: string = bracketFields[1][1];
        const metadata: RegExpExecArray[] = regexAll(details, ZPTC_META_PATTERN);
        if (metadata.length !== 2) {
          continue;
        }
        const teacher: string = metadata[0][1].trim();
        const room: string = metadata[1][1].trim();
        const weeks = schoolWeekRanges(weekText);
        for (const week of weeks) {
          if (week.parity !== 0 && week.parity !== parity) {
            continue;
          }
        }
        let conflicting: boolean = false;
        for (const week of weeks) {
          if (week.parity !== 0 && week.parity !== parity) {
            conflicting = true;
            break;
          }
        }
        if (conflicting) {
          continue;
        }
        for (const week of weeks) {
          output.push(createCourse(rawFields[0], room, teacher, day, start, end,
            week.first, week.last, parity));
        }
      }
    }
    return mergeCourseWeeks(output);
  }

  override confidence(): number {
    for (const table of this.resolveTables()) {
      if (selectAll(table, '.pbtd').length > 0) {
        return 100;
      }
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['ZPTC/kb-pbtd-header'] : [];
  }
}

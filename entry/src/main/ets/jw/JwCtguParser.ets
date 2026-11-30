import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, closestTable, elementChildren,
  selectAll, regexAll, regexEntire
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks } from './JwParserSupport';

/**
 * Port of the Android JwCtguParser.kt.
 *
 * Legacy CTGU GridScore HTML. The separate jwapp JSON collector has different
 * semantics.
 */
const CTGU_FIELD_SEPARATOR: RegExp = /<br\s*\/?>|&nbsp;| /i;
const CTGU_NUMERIC_WEEK: RegExp = /-?\d[\d.,，、;；\-~～\s]*周?/;
const CTGU_WEEKDAY_LABELS: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日',
  '星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];

export class JwCtguParser extends JwParser {

  override nameForDiag(): string {
    return 'JwCtguParser';
  }
  private table: SimpleHtmlElement | null = null;
  private resolved: boolean = false;

  private resolveTable(): SimpleHtmlElement | null {
    if (this.resolved) {
      return this.table;
    }
    this.resolved = true;
    this.table = parseHtml(this.source).getElementById('ctl00_MainContentPlaceHolder_GridScore');
    return this.table;
  }

  override generateCourseList(): JwCourse[] {
    const grid: SimpleHtmlElement | null = this.resolveTable();
    if (grid === null) {
      return [];
    }
    const rows: SimpleHtmlElement[] = selectAll(grid, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestTable(row) === grid);
    if (rows.length === 0) {
      return [];
    }
    const header: SimpleHtmlElement = rows[0];
    let hasHeader: boolean = false;
    for (const child of header.children) {
      if (child.tag === 'th') {
        hasHeader = true;
        break;
      }
    }
    if (!hasHeader) {
      const others: SimpleHtmlElement[] = header.children.slice(1);
      for (const child of others) {
        if (CTGU_WEEKDAY_LABELS.indexOf(child.text().trim()) >= 0) {
          hasHeader = true;
          break;
        }
      }
    }
    // Without a header there is no evidence for the source's row-minus-one period offset.
    if (!hasHeader) {
      return [];
    }
    // This legacy format provides positions, not a merged-cell grid. Reject unknown layouts.
    for (let index = 1; index < rows.length; index++) {
      for (const cell of rows[index].children) {
        if (cell.tag !== 'td') {
          return [];
        }
        for (const attribute of ['rowspan', 'colspan']) {
          if (cell.attributes[attribute] !== undefined) {
            const parsed: number = parseInt((cell.attributes[attribute] ?? '').trim(), 10);
            if (isNaN(parsed) || parsed !== 1) {
              return [];
            }
          }
        }
      }
    }
    const output: JwCourseRecord[] = [];
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      if (rowIndex < 1 || rowIndex > 15) {
        continue;
      }
      const start: number = rowIndex * 2 - 1;
      const cells: SimpleHtmlElement[] = elementChildren(rows[rowIndex]).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7 || cells[day].text().trim().length === 0) {
          continue;
        }
        // Wrapper-only divs are transparent. Each course container is consumed exactly once.
        const blocks: SimpleHtmlElement[] | null = courseBlocks(cells[day]);
        if (blocks === null) {
          continue;
        }
        for (const block of blocks) {
          const fields: string[] = [];
          for (const raw of block.html().split(CTGU_FIELD_SEPARATOR)) {
            fields.push(parseHtml(raw).text().trim());
          }
          const records: string[][] | null = splitRecords(fields);
          if (records === null) {
            continue;
          }
          for (const record of records) {
            const name: string = record[0].split('(')[0].trim();
            if (name.length === 0) {
              continue;
            }
            const parity: number | null = parityOf(record[3]);
            if (parity === null) {
              continue;
            }
            const weeks = schoolWeekRanges(record[2]);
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
              output.push(createCourse(name, record[1], record[record.length - 1], day,
                start, start + 1, week.first, week.last, parity));
            }
          }
        }
      }
    }
    return mergeCourseWeeks(output);
  }

  override confidence(): number {
    return this.resolveTable() !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTable() !== null ? ['CTGU/GridScore'] : [];
  }
}

/** The course containers of a cell, or null when the layout is unusable. */
function courseBlocks(element: SimpleHtmlElement): SimpleHtmlElement[] | null {
  const children: SimpleHtmlElement[] = elementChildren(element);
  let nested: boolean = false;
  for (const item of selectAll(element, 'div')) {
    if (item !== element) {
      nested = true;
      break;
    }
  }
  if (!nested) {
    return [element];
  }
  let own: string = '';
  for (const child of element.children) {
    if (child.tag === '') {
      own += child.textContent;
    }
  }
  if (own.trim().length > 0) {
    return null;
  }
  for (const child of children) {
    if (child.tag !== 'div') {
      return null;
    }
  }
  const result: SimpleHtmlElement[] = [];
  for (const child of children) {
    const nestedBlocks: SimpleHtmlElement[] | null = courseBlocks(child);
    if (nestedBlocks === null) {
      return null;
    }
    for (const block of nestedBlocks) {
      result.push(block);
    }
  }
  return result;
}

/** The record boundaries of a flattened field list. */
function splitRecords(fields: string[]): string[][] | null {
  if (fields.length < 5) {
    return null;
  }
  const starts: number[] = [0];
  for (let index = 5; index <= fields.length - 5; index++) {
    if (fields[index].trim().length === 0) {
      continue;
    }
    const week: string = fields[index + 2];
    const weekLike: boolean = (week.startsWith('第') && week.endsWith('周')) ||
      schoolWeekRanges(week).length > 0 || regexEntire(week, CTGU_NUMERIC_WEEK) !== null;
    if (!weekLike) {
      if (fields[index + 3].trim().length > 0 && parityOf(fields[index + 3]) !== null) {
        return null;
      }
      continue;
    }
    if (index - starts[starts.length - 1] < 5 || fields[index - 1].trim().length === 0) {
      return null;
    }
    starts.push(index);
  }
  const result: string[][] = [];
  for (let index = 0; index < starts.length; index++) {
    const from: number = starts[index];
    const to: number = index + 1 < starts.length ? starts[index + 1] : fields.length;
    const record: string[] = [];
    for (let position = from; position < to; position++) {
      record.push(fields[position]);
    }
    result.push(record);
  }
  return result;
}

/** The parity of a week label. */
function parityOf(text: string): number | null {
  if (text === '' || text === '每周' || text === '全周') {
    return 0;
  }
  if (text === '单' || text === '单周') {
    return 1;
  }
  if (text === '双' || text === '双周') {
    return 2;
  }
  return null;
}

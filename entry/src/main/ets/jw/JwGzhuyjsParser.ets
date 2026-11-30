import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, elementChildren, elementText,
  selectAll, selectFirstOf, regexEntire
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks, parentChain } from './JwParserSupport';

/**
 * Port of the Android JwGzhuyjsParser.kt.
 *
 * The declared Guangzhou University postgraduate table carries explicit
 * per-course week and period text.
 */
const GZHU_TIME_PATTERN: RegExp = /^(.+?周(?:[（(][单双]周?[）)])?)\s*(.+?)\s*小节$/;

export class JwGzhuyjsParser extends JwParser {

  override nameForDiag(): string {
    return 'JwGzhuyjsParser';
  }
  private table: SimpleHtmlElement | null = null;
  private resolved: boolean = false;

  private resolveTable(): SimpleHtmlElement | null {
    if (this.resolved) {
      return this.table;
    }
    this.resolved = true;
    this.table = selectFirstOf(parseHtml(this.source), 'table.tab_0');
    return this.table;
  }

  override generateCourseList(): JwCourse[] {
    const grid: SimpleHtmlElement | null = this.resolveTable();
    if (grid === null) {
      return [];
    }
    const body: SimpleHtmlElement | null = elementChildren(grid).filter(
      (child: SimpleHtmlElement): boolean => child.tag === 'tbody')[0] ?? null;
    if (body === null) {
      return [];
    }
    const rows: SimpleHtmlElement[] = elementChildren(body).filter(
      (child: SimpleHtmlElement): boolean => child.tag === 'tr');
    const occupied: Map<number, number[]> = new Map<number, number[]>();
    const result: JwCourseRecord[] = [];
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      let column: number = 0;
      for (const cell of elementChildren(rows[rowIndex]).filter(
        (child: SimpleHtmlElement): boolean => child.tag === 'td' || child.tag === 'th')) {
        const rowOccupied: number[] = occupied.get(rowIndex) ?? [];
        while (rowOccupied.indexOf(column) >= 0) {
          column++;
        }
        const width: number | null = positiveSpan(cell, 'colspan');
        if (width === null) {
          return [];
        }
        const height: number | null = positiveSpan(cell, 'rowspan');
        if (height === null) {
          return [];
        }
        if (column > 128 - width || height > 128 - rowIndex) {
          return [];
        }
        const columns: number[] = [];
        for (let index = 0; index < width; index++) {
          columns.push(column + index);
        }
        for (const occupiedColumn of columns) {
          if (rowOccupied.indexOf(occupiedColumn) >= 0) {
            return [];
          }
        }
        for (let coveredRow = rowIndex + 1; coveredRow < rowIndex + height; coveredRow++) {
          const existing: number[] = occupied.get(coveredRow) ?? [];
          for (const occupiedColumn of columns) {
            if (existing.indexOf(occupiedColumn) < 0) {
              existing.push(occupiedColumn);
            }
          }
          occupied.set(coveredRow, existing);
        }
        // A course spanning weekdays has no unambiguous weekday in this source format.
        if (rowIndex >= 4 && rowIndex <= 6 && column >= 1 && column <= 7 && width === 1 &&
          cell.tag === 'td') {
          for (const course of this.coursesInCell(cell, column)) {
            result.push(course);
          }
        }
        column += width;
      }
    }
    return mergeCourseWeeks(result);
  }

  private coursesInCell(cell: SimpleHtmlElement, day: number): JwCourseRecord[] {
    const candidates: SimpleHtmlElement[] = [];
    const parsed: JwCourseRecord[][] = [];
    for (const block of selectAll(cell, 'div')) {
      const rows: JwCourseRecord[] = this.parseBlock(block, day);
      if (rows.length > 0) {
        candidates.push(block);
        parsed.push(rows);
      }
    }
    // Valid inner blocks own their courses. An outer wrapper must not parse them a second time.
    const result: JwCourseRecord[] = [];
    for (let index = 0; index < candidates.length; index++) {
      const block: SimpleHtmlElement = candidates[index];
      let wrapped: boolean = false;
      for (const other of candidates) {
        if (other === block) {
          continue;
        }
        if (parentChain(other).indexOf(block) >= 0) {
          wrapped = true;
          break;
        }
      }
      if (wrapped) {
        continue;
      }
      for (const course of parsed[index]) {
        result.push(course);
      }
    }
    return result;
  }

  private parseBlock(block: SimpleHtmlElement, day: number): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const fields: string[] = [];
    for (const raw of block.html().split(/<br\s*\/?>/i)) {
      fields.push(parseHtml(raw).text().trim());
    }
    if (fields.length < 6 || fields[0].trim().length === 0) {
      return output;
    }
    const time: RegExpExecArray | null = regexEntire(fields[4], GZHU_TIME_PATTERN);
    if (time === null) {
      return output;
    }
    const weeks = schoolWeekRanges(time[1]);
    const nodes = schoolNodeRanges(time[2].trim().replace(/到/g, '-'));
    for (const week of weeks) {
      for (const node of nodes) {
        output.push(createCourse(fields[0], fields[5], fields[3], day, node.start, node.end,
          week.first, week.last, week.parity));
      }
    }
    return output;
  }

  override confidence(): number {
    return this.resolveTable() !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTable() !== null ? ['GZHU-post/tab_0'] : [];
  }
}

/** The declared span of a cell, or null when the attribute is unusable. */
function positiveSpan(cell: SimpleHtmlElement, attribute: string): number | null {
  if (cell.attributes[attribute] === undefined) {
    return 1;
  }
  const text: string = (cell.attributes[attribute] ?? '').trim();
  if (!/^[0-9]+$/.test(text)) {
    return null;
  }
  const parsed: number = parseInt(text, 10);
  if (isNaN(parsed) || parsed < 1 || parsed > 128) {
    return null;
  }
  return parsed;
}

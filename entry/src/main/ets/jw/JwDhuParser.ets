import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, explicitScheduleEnd,
  schoolWeekRanges, elementText, elementChildren, selectAll, selectFirstOf, closestOf,
  courseTableCandidates
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks } from './JwParserSupport';

/**
 * Port of the Android JwDhuParser.kt.
 *
 * The row label, not the number of preceding rows, supplies the period.
 */
export class JwDhuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwDhuParser';
  }
  private document: SimpleHtmlElement | null = null;
  private parsed: boolean = false;
  private courses: JwCourseRecord[] = [];

  private documentRoot(): SimpleHtmlElement {
    if (this.document === null) {
      this.document = parseHtml(this.source);
    }
    return this.document;
  }

  override generateCourseList(): JwCourse[] {
    if (!this.parsed) {
      this.parsed = true;
      const doc: SimpleHtmlElement = this.documentRoot();
      this.courses = courseTableCandidates(selectAll(doc, 'table'), [],
        (table: SimpleHtmlElement): JwCourseRecord[] => this.parseTable(table));
    }
    return this.courses;
  }

  private parseTable(sourceTable: SimpleHtmlElement): JwCourseRecord[] {
    const rows: DhuEcjtuRow[] | null = legacyDhuEcjtuRows(sourceTable);
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of rows) {
      let label: DhuEcjtuCell | undefined = undefined;
      for (const cell of row) {
        if (cell.column === 0) {
          label = cell;
          break;
        }
      }
      if (label === undefined) {
        continue;
      }
      const first: number | null = period(elementText(label.element));
      if (first === null) {
        continue;
      }
      for (const cell of row) {
        if (cell.column < 1 || cell.column > 7 || cell.columnSpan !== 1) {
          continue;
        }
        const last: number | null = explicitScheduleEnd(first, cell.rowSpan);
        if (last === null) {
          continue;
        }
        const fields: string[] = elementText(cell.element).trim().split(/\s+/);
        for (let start = 0; start < fields.length; start += 4) {
          const name: string = fields[start].trim();
          if (name.length === 0) {
            continue;
          }
          const weeks = schoolWeekRanges(start + 1 < fields.length ? fields[start + 1] : '');
          for (const week of weeks) {
            output.push(createCourse(name,
              start + 3 < fields.length ? fields[start + 3] : '',
              start + 2 < fields.length ? fields[start + 2] : '',
              cell.column, first, last, week.first, week.last, week.parity));
          }
        }
      }
    }
    return mergeCourseWeeks(output);
  }

  override confidence(): number {
    const doc: SimpleHtmlElement = this.documentRoot();
    for (const table of selectAll(doc, 'table')) {
      for (const row of selectAll(table, 'tr')) {
        const first: SimpleHtmlElement | null = elementChildren(row)[0] ?? null;
        if (first !== null && period(elementText(first)) !== null) {
          return 80;
        }
      }
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['DHU/chinese-period-grid'] : [];
  }
}

/** One grid cell of the shared DHU/ECJTU layout. */
export interface DhuEcjtuCell {
  element: SimpleHtmlElement;
  column: number;
  rowSpan: number;
  columnSpan: number;
}

/** One grid row of the shared DHU/ECJTU layout. */
export type DhuEcjtuRow = DhuEcjtuCell[];

/**
 * Origin cells only. A row-spanning course is parsed once, while its occupied
 * columns remain reserved.
 */
export function legacyDhuEcjtuRows(table: SimpleHtmlElement): DhuEcjtuRow[] | null {
  const occupiedThrough: number[] = [-1, -1, -1, -1, -1, -1, -1, -1];
  const result: DhuEcjtuRow[] = [];
  const rows: SimpleHtmlElement[] = selectAll(table, 'tr').filter(
    (row: SimpleHtmlElement): boolean => closestOf(row, 'table') === table);
  for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
    let column: number = 0;
    const cells: DhuEcjtuCell[] = [];
    for (const element of elementChildren(rows[rowIndex]).filter(
      (child: SimpleHtmlElement): boolean => child.tag === 'td' || child.tag === 'th')) {
      while (column < 8 && occupiedThrough[column] >= rowIndex) {
        column++;
      }
      const width: number | null = dhuSpan(element, 'colspan', 8);
      if (width === null) {
        return null;
      }
      const height: number | null = dhuSpan(element, 'rowspan', 366);
      if (height === null) {
        return null;
      }
      if (column + width > 8) {
        return null;
      }
      for (let position = column; position < column + width; position++) {
        if (occupiedThrough[position] >= rowIndex) {
          return null;
        }
      }
      cells.push({ element: element, column: column, rowSpan: height, columnSpan: width });
      for (let position = column; position < column + width; position++) {
        occupiedThrough[position] = rowIndex + height - 1;
      }
      column += width;
    }
    // Incomplete rows have no reliable seven-day layout. Do not move their courses into guessed days.
    let complete: boolean = true;
    for (const value of occupiedThrough) {
      if (value < rowIndex) {
        complete = false;
        break;
      }
    }
    if (complete) {
      result.push(cells);
    }
  }
  return result;
}

/** The declared span of a cell, or null when the attribute is unusable. */
function dhuSpan(cell: SimpleHtmlElement, attribute: string, limit: number): number | null {
  if (cell.attributes[attribute] === undefined) {
    return 1;
  }
  const text: string = (cell.attributes[attribute] ?? '').trim();
  if (!/^[0-9]+$/.test(text)) {
    return null;
  }
  const parsed: number = parseInt(text, 10);
  if (isNaN(parsed) || parsed < 1 || parsed > limit) {
    return null;
  }
  return parsed;
}

/** The Chinese period label of a DHU row. */
export function period(raw: string): number | null {
  const text: string = raw.trim().replace(/节$/, '').trim();
  const labels: string[] = ['一', '二', '三', '四', '五', '六', '七', '八', '九', '十',
    '十一', '十二', '十三', '十四', '十五', '十六', '十七', '十八', '十九', '二十'];
  const index: number = labels.indexOf(text);
  return index < 0 ? null : index + 1;
}

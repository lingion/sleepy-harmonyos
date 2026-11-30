import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, ownText, elementText,
  selectAll, selectFirstOf, closestOf, regexEntire, regexFirst, regexReplace
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks } from './JwParserSupport';

/**
 * Port of the Android JwCdutParser.kt.
 *
 * The declared legacy weekly grid has twelve columns per day; the sixth daily
 * column has no verified course meaning.
 */
export interface CdutCourseMetadata {
  name: string;
  teacher: string;
  credit: number;
}

export class JwCdutParser extends JwParser {

  override nameForDiag(): string {
    return 'JwCdutParser';
  }
  private document: SimpleHtmlElement | null = null;
  private table: SimpleHtmlElement | null = null;
  private tableResolved: boolean = false;

  private documentRoot(): SimpleHtmlElement {
    if (this.document === null) {
      this.document = parseHtml(this.source);
    }
    return this.document;
  }

  private resolveTable(): SimpleHtmlElement | null {
    if (this.tableResolved) {
      return this.table;
    }
    this.tableResolved = true;
    this.table = selectFirstOf(this.documentRoot(), '.tab1');
    return this.table;
  }

  override generateCourseList(): JwCourse[] {
    const grid: SimpleHtmlElement | null = this.resolveTable();
    if (grid === null) {
      return [];
    }
    const rows: SimpleHtmlElement[] = selectAll(grid, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestOf(row, '.tab1') === grid);
    // A rowspan changes the next week's coordinates. The source has no rule for this layout.
    for (const row of rows) {
      for (const cell of row.children) {
        if (positiveSpan(cell, 'rowspan') !== 1) {
          return [];
        }
      }
    }
    const metadata: Map<string, CdutCourseMetadata> = this.courseMetadata();
    const output: JwCourseRecord[] = [];
    for (const row of rows) {
      for (const course of this.parseRow(row, metadata)) {
        output.push(course);
      }
    }
    return mergeCourseWeeks(output);
  }

  private parseRow(row: SimpleHtmlElement, metadata: Map<string, CdutCourseMetadata>): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const cells: SimpleHtmlElement[] = row.children.filter(
      (child: SimpleHtmlElement): boolean => child.tag === 'td' || child.tag === 'th');
    if (cells.length === 0) {
      return output;
    }
    const label: SimpleHtmlElement = cells[0];
    if (label.className.split(/\s+/).indexOf('td1') < 0) {
      return output;
    }
    if (positiveSpan(label, 'colspan') !== 1) {
      return output;
    }
    const weekMatch: RegExpExecArray | null =
      regexEntire(elementText(label).trim(), /(?:第\s*)?([0-9]+)\s*周?/);
    if (weekMatch === null) {
      return output;
    }
    const week: number = parseInt(weekMatch[1], 10);
    if (isNaN(week) || week < 1 || week > 366) {
      return output;
    }
    let column: number = 0;
    for (let index = 1; index < cells.length; index++) {
      const cell: SimpleHtmlElement = cells[index];
      const span: number | null = positiveSpan(cell, 'colspan');
      if (span === null) {
        return [];
      }
      if (span > 84 - column) {
        return [];
      }
      const startColumn: number = column;
      column += span;
      // The source reads direct text only. A room element alone is an empty timetable cell.
      const code: string = ownText(cell).trim();
      if (code.length === 0) {
        continue;
      }
      if (Math.floor(startColumn / 12) !== Math.floor((column - 1) / 12)) {
        return [];
      }
      const startInDay: number = startColumn % 12;
      const endInDay: number = (column - 1) % 12;
      // WakeUp maps both the fifth and sixth columns to period five. Do not guess a
      // course spanning that unresolved column; subsequent cells retain their actual positions.
      if (startInDay <= 5 && 5 <= endInDay) {
        continue;
      }
      const startNode: number = startInDay < 5 ? startInDay + 1 : startInDay;
      const endNode: number = endInDay < 5 ? endInDay + 1 : endInDay;
      const info: CdutCourseMetadata | undefined = metadata.get(code);
      const roomElement: SimpleHtmlElement | null = selectFirstOf(cell, '.roomcss');
      output.push(createCourse(
        info !== undefined ? info.name : code,
        roomElement !== null ? elementText(roomElement).trim() : '',
        info !== undefined ? info.teacher : '',
        Math.floor(startColumn / 12) + 1,
        startNode,
        endNode,
        week,
        week,
        0,
        '',
        '',
        info !== undefined ? info.credit : 0
      ));
    }
    return output;
  }

  private courseMetadata(): Map<string, CdutCourseMetadata> {
    const result: Map<string, CdutCourseMetadata> = new Map<string, CdutCourseMetadata>();
    const conflictingCodes: string[] = [];
    const metadataTable: SimpleHtmlElement | null = selectFirstOf(this.documentRoot(), '.tab2');
    if (metadataTable === null) {
      return result;
    }
    for (const cell of selectAll(metadataTable, 'td')) {
      if (closestOf(cell, '.tab2') !== metadataTable) {
        continue;
      }
      const titleElement: SimpleHtmlElement | null = selectFirstOf(cell, 'b');
      if (titleElement === null) {
        continue;
      }
      const header: RegExpExecArray | null = regexFirst(elementText(titleElement), /\(([^()]+)\)\s*(.*?)\(ID/);
      if (header === null) {
        continue;
      }
      const baseCode: string = header[1].trim();
      const name: string = header[2].trim();
      if (name.length === 0) {
        continue;
      }
      const creditMatch: RegExpExecArray | null = regexFirst(elementText(cell), /学分\[([^]]*)]/);
      let credit: number = 0;
      if (creditMatch !== null) {
        const parsed: number = parseFloat(creditMatch[1].trim());
        credit = isNaN(parsed) || !isFinite(parsed) || parsed < 0 ? 0 : parsed;
      }
      const afterBold: string = cell.html().split('</b>').length > 1
        ? cell.html().substring(cell.html().indexOf('</b>') + 4) : '';
      for (const detail of afterBold.split(/<br\s*\/?>/i)) {
        const text: string = parseHtml(detail).text().trim();
        const groupMatch: RegExpExecArray | null = regexFirst(text, /-\s*([^()]+)\(/);
        if (groupMatch === null) {
          continue;
        }
        const group: string = groupMatch[1].trim();
        if (group.length === 0) {
          continue;
        }
        const code: string = baseCode + group.charAt(0) + group.charAt(group.length - 1);
        const teacherMatch: RegExpExecArray | null = regexFirst(text, /师\[([^]]*)]/);
        const teacher: string = teacherMatch !== null ? teacherMatch[1].trim() : '';
        const value: CdutCourseMetadata = { name: name, teacher: teacher, credit: credit };
        if (conflictingCodes.indexOf(code) >= 0) {
          continue;
        }
        const prior: CdutCourseMetadata | undefined = result.get(code);
        if (prior !== undefined && (prior.name !== value.name || prior.teacher !== value.teacher ||
          prior.credit !== value.credit)) {
          result.delete(code);
          conflictingCodes.push(code);
        } else {
          result.set(code, value);
        }
      }
    }
    return result;
  }

  override confidence(): number {
    return this.resolveTable() !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTable() !== null ? ['CDUT/weekly-tab1'] : [];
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
  if (isNaN(parsed) || parsed < 1 || parsed > 84) {
    return null;
  }
  return parsed;
}

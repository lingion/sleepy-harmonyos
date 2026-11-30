import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, distinctCourses,
  closestTable, elementChildren, elementText, selectAll, selectTables, courseTableCandidates
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwBfaParser.kt.
 *
 * The student record table has six explicit fields and may list separate
 * period ranges in the fourth column.
 */
export class JwBfaParser extends JwParser {

  override nameForDiag(): string {
    return 'JwBfaParser';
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

  private parseTable(root: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(root, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestTable(row) === root);
    for (const row of rows) {
      const cells: SimpleHtmlElement[] = elementChildren(row).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      if (cells.length !== 6) {
        continue;
      }
      const name: string = elementText(cells[0]).trim();
      const dayText: string = elementText(cells[3]).trim();
      const day: number = parseInt(dayText, 10);
      if (name.length === 0 || isNaN(day) || day < 1 || day > 7) {
        continue;
      }
      const rawRoom: string = elementText(cells[5]).trim();
      const room: string = rawRoom === '-' ? '' : rawRoom;
      const weeks = schoolWeekRanges(elementText(cells[2]));
      const nodes = schoolNodeRanges(elementText(cells[4]));
      for (const node of nodes) {
        for (const week of weeks) {
          output.push(createCourse(name, room, elementText(cells[1]).trim(), day,
            node.start, node.end, week.first, week.last, week.parity));
        }
      }
    }
    return distinctCourses(output);
  }

  override generateCourseList(): JwCourse[] {
    if (!this.parsed) {
      this.parsed = true;
      const doc: SimpleHtmlElement = this.documentRoot();
      this.courses = courseTableCandidates(selectAll(doc, 'table'),
        selectTables(doc, '#studentRecordTable'), (table: SimpleHtmlElement): JwCourseRecord[] =>
          this.parseTable(table));
    }
    return this.courses;
  }

  override confidence(): number {
    return selectFirstOfStudentRecord(this.documentRoot()) !== null || this.courses.length > 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return selectFirstOfStudentRecord(this.documentRoot()) !== null || this.courses.length > 0
      ? ['studentRecordTable'] : [];
  }
}

/** The Android document.selectFirst("#studentRecordTable") probe. */
function selectFirstOfStudentRecord(document: SimpleHtmlElement): SimpleHtmlElement | null {
  const tables: SimpleHtmlElement[] = selectTables(document, '#studentRecordTable');
  return tables.length > 0 ? tables[0] : null;
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges, distinctCourses,
  closestTable, elementChildren, elementText, selectAll, selectTables, courseTableCandidates
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwSduParser.kt.
 *
 * The ysjddDataTableId table lists single-period teaching arrangements.
 */
export class JwSduParser extends JwParser {

  override nameForDiag(): string {
    return 'JwSduParser';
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
      if (cells.length < 12) {
        continue;
      }
      const name: string = elementText(cells[2]).trim();
      const day: number = parseInt(elementText(cells[9]).trim(), 10);
      const node: number = parseInt(elementText(cells[10]).trim(), 10);
      if (name.length === 0 || isNaN(day) || day < 1 || day > 7 || isNaN(node) || node < 1 ||
        node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      for (const week of schoolWeekRanges(elementText(cells[8]))) {
        output.push(createCourse(name, elementText(cells[cells.length - 1]).trim(),
          elementText(cells[7]).trim(), day, node, node, week.first, week.last, week.parity));
      }
    }
    return distinctCourses(output);
  }

  override generateCourseList(): JwCourse[] {
    if (!this.parsed) {
      this.parsed = true;
      const doc: SimpleHtmlElement = this.documentRoot();
      this.courses = courseTableCandidates(selectAll(doc, 'table'),
        selectTables(doc, '#ysjddDataTableId'), (table: SimpleHtmlElement): JwCourseRecord[] =>
          this.parseTable(table));
    }
    return this.courses;
  }

  override confidence(): number {
    return this.documentRoot().getElementById('ysjddDataTableId') !== null || this.courses.length > 0
      ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.documentRoot().getElementById('ysjddDataTableId') !== null || this.courses.length > 0
      ? ['ysjddDataTableId'] : [];
  }
}

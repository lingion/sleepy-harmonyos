import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, distinctCourses,
  closestTable, elementChildren, elementText, selectAll, selectFirstOf, courseTableCandidates,
  NodeRange, regexEntire, regexReplace
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwGdeiParser.kt.
 *
 * Row periods are defaults only for that row; each course may override them.
 */
export class JwGdeiParser extends JwParser {

  override nameForDiag(): string {
    return 'JwGdeiParser';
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

  private periods(text: string, rowLabel: boolean = false): NodeRange[] {
    const pattern: RegExp = rowLabel
      ? /^第(.+?)节(?:[（(][^()（）]*[）)])?$/
      : /^第(.+?)节$/;
    const match: RegExpExecArray | null = regexEntire(text.trim(), pattern);
    if (match === null) {
      return [];
    }
    return schoolNodeRanges(match[1]);
  }

  private parseTable(root: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(root, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestTable(row) === root);
    for (const row of rows) {
      const cells: SimpleHtmlElement[] = elementChildren(row).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      if (cells.length < 2) {
        continue;
      }
      const defaults: NodeRange[] = this.periods(elementText(cells[0]), true);
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7) {
          continue;
        }
        for (const course of elementChildren(cells[day])) {
          const fields: SimpleHtmlElement[] = elementChildren(course);
          if (fields.length < 5) {
            continue;
          }
          const name: string = elementText(fields[0]).trim();
          if (name.length === 0) {
            continue;
          }
          const time: SimpleHtmlElement[] = selectAll(fields[1], 'span');
          if (time.length === 0) {
            continue;
          }
          const nodes: NodeRange[] = time.length > 1 ? this.periods(elementText(time[1])) : defaults;
          const weeks = schoolWeekRanges(
            elementText(time[0]).replace(/;/g, ',').replace(/；/g, ','));
          const room: string = regexReplace(elementText(fields[3]).trim(), /\([^()]*\)$/, '').trim();
          const teacher: string = elementText(fields[4]).trim();
          for (const node of nodes) {
            for (const week of weeks) {
              output.push(createCourse(name, room, teacher, day, node.start, node.end,
                week.first, week.last, week.parity));
            }
          }
        }
      }
    }
    return distinctCourses(output);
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

  override confidence(): number {
    return selectFirstOf(this.documentRoot(), 'tbody') !== null || this.courses.length > 0 ? 80 : 0;
  }

  override matchedFeatures(): string[] {
    return selectFirstOf(this.documentRoot(), 'tbody') !== null || this.courses.length > 0
      ? ['declared-gdei-tbody'] : [];
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, distinctCourses,
  closestTable, elementChildren, elementText, selectAll, selectFirstOf, courseTableCandidates
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwNuaParser.kt.
 *
 * There is an extra midday period between the printed period numbers 4 and 5.
 */
export class JwNuaParser extends JwParser {

  override nameForDiag(): string {
    return 'JwNuaParser';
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
      if (cells.length < 5) {
        continue;
      }
      const name: string = elementText(cells[0]).trim();
      if (name.length === 0) {
        continue;
      }
      const parts: string[] = elementText(cells[3]).trim().split(/\s+/);
      if (parts.length < 2) {
        continue;
      }
      const weeks = schoolWeekRanges(parts[0]);
      for (let index = 1; index < parts.length; index++) {
        const match: RegExpExecArray | null = /^周([一二三四五六日天])(.+)$/.exec(parts[index]);
        if (match === null) {
          continue;
        }
        const day: number = '一二三四五六日'.indexOf(match[1].replace(/天/g, '日')) + 1;
        const tokens: string[] = match[2].split(/[,，]/);
        const nodes: number[] = [];
        let invalid: boolean = false;
        for (const token of tokens) {
          if (token === '中午') {
            nodes.push(5);
            continue;
          }
          const parsed: number = parseInt(token, 10);
          if (isNaN(parsed) || parsed < 1 || parsed > 29) {
            invalid = true;
            break;
          }
          nodes.push(parsed >= 5 ? parsed + 1 : parsed);
        }
        if (invalid) {
          continue;
        }
        const ranges = schoolNodeRanges(nodes.join(','));
        for (const node of ranges) {
          for (const week of weeks) {
            output.push(createCourse(name, elementText(cells[4]).trim(), elementText(cells[1]).trim(),
              day, node.start, node.end, week.first, week.last, week.parity));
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
    return selectFirstOf(this.documentRoot(), 'table') !== null || this.courses.length > 0 ? 80 : 0;
  }

  override matchedFeatures(): string[] {
    return selectFirstOf(this.documentRoot(), 'table') !== null || this.courses.length > 0
      ? ['declared-nua-last-table'] : [];
  }
}

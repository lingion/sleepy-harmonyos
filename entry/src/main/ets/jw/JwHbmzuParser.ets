import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, explicitSchedulePair, schoolWeekRanges, distinctCourses,
  closestTable, elementChildren, elementText, selectAll, selectFirstOf, NodeRange
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwHbmzuParser.kt.
 *
 * The grid starts at Monday and periods 1-2 without a header offset.
 */
export class JwHbmzuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwHbmzuParser';
  }
  private table: SimpleHtmlElement | null = null;
  private resolved: boolean = false;

  private resolveTable(): SimpleHtmlElement | null {
    if (this.resolved) {
      return this.table;
    }
    this.resolved = true;
    this.table = selectFirstOf(parseHtml(this.source), '.list_table.tac');
    return this.table;
  }

  override generateCourseList(): JwCourse[] {
    const root: SimpleHtmlElement | null = this.resolveTable();
    if (root === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(root, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestTable(row) === root);
    for (let index = 0; index < rows.length; index++) {
      const nodes: NodeRange | null = explicitSchedulePair(index + 1);
      if (nodes === null) {
        continue;
      }
      const cells: SimpleHtmlElement[] = elementChildren(rows[index]).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      for (let column = 0; column < cells.length; column++) {
        const day: number = column + 1;
        if (day < 1 || day > 7) {
          continue;
        }
        for (const item of selectAll(cells[column], 'p')) {
          const spans: SimpleHtmlElement[] = selectAll(item, 'span');
          if (spans.length < 4) {
            continue;
          }
          const name: string = elementText(spans[0]).trim();
          if (name.length === 0) {
            continue;
          }
          for (const week of schoolWeekRanges(elementText(spans[1]))) {
            output.push(createCourse(name, elementText(spans[2]).trim(), elementText(spans[3]).trim(),
              day, nodes.start, nodes.end, week.first, week.last, week.parity));
          }
        }
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.resolveTable() !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTable() !== null ? ['list_table/tac'] : [];
  }
}

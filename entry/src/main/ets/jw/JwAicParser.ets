import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges,
  distinctCourses, closestTable, elementChildren, elementText, selectAll, selectFirstOf
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwAicParser.kt.
 *
 * The semester marker may sit in a script after the table, so the marker is
 * looked for inside the source segment that belongs to the table.
 */
export class JwAicParser extends JwParser {

  override nameForDiag(): string {
    return 'JwAicParser';
  }
  private table: SimpleHtmlElement | null = null;
  private tableResolved: boolean = false;

  private resolveTable(): SimpleHtmlElement | null {
    if (this.tableResolved) {
      return this.table;
    }
    this.tableResolved = true;
    const starts: RegExpExecArray[] = [];
    const pattern: RegExp =
      /<table\b[^>]*\bid\s*=\s*(?:"table"|'table'|table(?=[\s>]))[^>]*>/gi;
    let match: RegExpExecArray | null = pattern.exec(this.source);
    while (match !== null) {
      starts.push(match);
      match = pattern.exec(this.source);
    }
    for (let index = 0; index < starts.length; index++) {
      const begin: number = starts[index].index;
      const end: number = index + 1 < starts.length ? starts[index + 1].index : this.source.length;
      const fragment: string = this.source.substring(begin, end);
      if (fragment.indexOf('getScheduleNew.do') < 0) {
        continue;
      }
      const found: SimpleHtmlElement | null = selectFirstOf(parseHtml(fragment), 'table#table');
      if (found !== null) {
        this.table = found;
        return this.table;
      }
    }
    this.table = null;
    return this.table;
  }

  override generateCourseList(): JwCourse[] {
    const root: SimpleHtmlElement | null = this.resolveTable();
    if (root === null) {
      throw new Error('请选择学期课表后再导入');
    }
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(root, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestTable(row) === root);
    for (let node = 0; node < rows.length; node++) {
      if (node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      const cells: SimpleHtmlElement[] = elementChildren(rows[node]).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7) {
          continue;
        }
        const items: SimpleHtmlElement[] = selectAll(cells[day], '.courseInfo');
        for (const item of items) {
          const children: SimpleHtmlElement[] = elementChildren(item);
          const name: string = children.length > 0 ? elementText(children[0]).trim() : '';
          if (name.length === 0) {
            continue;
          }
          const weekDetail: SimpleHtmlElement | null = selectFirstOf(item, '.weekDetail');
          if (weekDetail === null) {
            throw new Error('请选择学期课表后再导入');
          }
          const weeks = schoolWeekRanges(elementText(weekDetail));
          const teacher: string = elementText(selectAll(item, '.teacher')[0] ?? item).trim();
          const room: string = elementText(selectAll(item, '.place')[0] ?? item).trim();
          for (const week of weeks) {
            output.push(createCourse(name, room, teacher, day + 1, node + 1, node + 1,
              week.first, week.last, week.parity));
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
    return this.resolveTable() !== null ? ['table/getScheduleNew.do'] : [];
  }
}

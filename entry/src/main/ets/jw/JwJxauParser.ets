import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges,
  closestTable, elementChildren, elementText, selectAll, selectFirstOf, selectTables,
  courseTableCandidates
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks } from './JwParserSupport';

/**
 * Port of the Android JwJxauParser.kt.
 */
export class JwJxauParser extends JwParser {

  override nameForDiag(): string {
    return 'JwJxauParser';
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

  private parseTable(grid: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(grid, 'tr').filter(
      (row: SimpleHtmlElement): boolean => closestTable(row) === grid).filter(
      (row: SimpleHtmlElement): boolean => weekdayOf(row) !== null);
    for (const row of rows) {
      for (const cell of row.children) {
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
    for (const row of rows) {
      const day: number | null = weekdayOf(row);
      if (day === null) {
        continue;
      }
      let node: number = 1;
      const cells: SimpleHtmlElement[] = elementChildren(row).filter(
        (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      for (let index = 1; index < cells.length; index++) {
        const position: number = index - 1;
        if (position === 4 || position === 6) {
          continue;
        }
        if (node >= EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          break;
        }
        for (const lesson of selectAll(cells[index], 'dl')) {
          const nameElement: SimpleHtmlElement | null = selectFirstOf(lesson, 'a');
          const name: string = nameElement !== null ? nameElement.text().trim() : '';
          const details: SimpleHtmlElement[] = selectAll(lesson, 'dd');
          if (name.length === 0 || details.length < 2) {
            continue;
          }
          const raw: string = elementText(details[1]).trim().replace(/\(周\)/g, '').replace(/（周）/g, '');
          const weeks = schoolWeekRanges(raw, true);
          const teacher: string = elementText(details[0]).trim();
          const roomElement: SimpleHtmlElement | null = selectFirstOf(lesson, 'b');
          const room: string = roomElement !== null ? roomElement.text().trim() : '';
          for (const week of weeks) {
            output.push(createCourse(name, room, teacher, day, node, node + 1,
              week.first, week.last, week.parity));
          }
        }
        node += 2;
      }
    }
    return output;
  }

  override generateCourseList(): JwCourse[] {
    if (!this.parsed) {
      this.parsed = true;
      const doc: SimpleHtmlElement = this.documentRoot();
      this.courses = mergeCourseWeeks(courseTableCandidates(selectAll(doc, 'table'),
        selectTables(doc, '#KebiaoTable1'), (table: SimpleHtmlElement): JwCourseRecord[] =>
          this.parseTable(table)));
    }
    return this.courses;
  }

  override confidence(): number {
    return this.documentRoot().getElementById('KebiaoTable1') !== null || this.courses.length > 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.documentRoot().getElementById('KebiaoTable1') !== null || this.courses.length > 0
      ? ['JXAU/KebiaoTable1'] : [];
  }
}

/** The weekday of a JXAU row, or null when the row is not a weekday row. */
function weekdayOf(row: SimpleHtmlElement): number | null {
  let label: string | null = null;
  const left: SimpleHtmlElement | null = selectFirstOf(row, '.left1');
  if (left !== null) {
    label = left.text().trim();
  } else {
    const first: SimpleHtmlElement | null = elementChildren(row)[0] ?? null;
    if (first !== null) {
      label = first.text().trim();
    }
  }
  if (label === null) {
    return null;
  }
  let text: string = label;
  if (text.startsWith('星期')) {
    text = text.substring(2);
  } else if (text.startsWith('周')) {
    text = text.substring(1);
  }
  const labels: string[] = ['一', '二', '三', '四', '五', '六', '日', '天'];
  const index: number = labels.indexOf(text);
  if (index < 0) {
    return null;
  }
  return index === 6 ? 7 : index + 1;
}

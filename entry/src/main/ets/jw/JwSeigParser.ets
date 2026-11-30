import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, explicitSchedulePair, distinctCourses, closestTable,
  elementChildren, elementText, selectAll, regexEntire, NodeRange
} from './JwExplicitScheduleBounds';
import { weekIntList2WeekBeanList } from './JwParserSupport';

/**
 * Port of the Android JwSeigParser.kt.
 *
 * The declared grid has a label column and two periods per data row.
 */
export class JwSeigParser extends JwParser {

  override nameForDiag(): string {
    return 'JwSeigParser';
  }
  private tables: SimpleHtmlElement[] = [];
  private resolved: boolean = false;

  private resolveTables(): SimpleHtmlElement[] {
    if (this.resolved) {
      return this.tables;
    }
    this.resolved = true;
    const labels: string[] = ['星期一', '星期二', '星期三'];
    this.tables = selectAll(parseHtml(this.source), 'table').filter((table: SimpleHtmlElement): boolean => {
      const text: string = table.text();
      for (const label of labels) {
        if (text.indexOf(label) < 0) {
          return false;
        }
      }
      return true;
    });
    return this.tables;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const table of this.resolveTables()) {
      // This positional form has no evidence for merged cells; do not shift neighbours by guessing.
      let merged: boolean = false;
      for (const cell of selectAll(table, 'td, th')) {
        for (const attribute of ['rowspan', 'colspan']) {
          if (cell.attributes[attribute] !== undefined &&
            (cell.attributes[attribute] ?? '') !== '1') {
            merged = true;
            break;
          }
        }
        if (merged) {
          break;
        }
      }
      if (merged) {
        continue;
      }
      const rows: SimpleHtmlElement[] = selectAll(table, 'tr').filter(
        (row: SimpleHtmlElement): boolean => closestTable(row) === table);
      for (let index = 0; index < rows.length - 1; index++) {
        const nodes: NodeRange | null = explicitSchedulePair(index + 1);
        if (nodes === null) {
          continue;
        }
        const cells: SimpleHtmlElement[] = elementChildren(rows[index + 1]).filter(
          (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
        for (let day = 0; day < cells.length; day++) {
          if (day < 1 || day > 7) {
            continue;
          }
          const text: string = elementText(cells[day]).trim();
          const opening: number = text.lastIndexOf('(');
          if (opening <= 0 || !text.endsWith(')')) {
            continue;
          }
          const name: string = text.substring(0, opening).trim();
          const fields: string[] = text.substring(opening + 1, text.length - 1).trim().split(/\s+/);
          if (name.length === 0 || fields.length < 4) {
            continue;
          }
          const roomMatch: RegExpExecArray | null = regexEntire(fields[fields.length - 1], /\[(.*)]/);
          if (roomMatch === null) {
            continue;
          }
          const room: string = roomMatch[1];
          const weeks: number[] = [];
          let invalid: boolean = false;
          for (let position = 2; position < fields.length - 1; position++) {
            const weekMatch: RegExpExecArray | null = regexEntire(fields[position], /([0-9]+)周?/);
            if (weekMatch === null) {
              invalid = true;
              break;
            }
            const parsed: number = parseInt(weekMatch[1], 10);
            if (isNaN(parsed) || parsed < 1 || parsed > 366) {
              invalid = true;
              break;
            }
            weeks.push(parsed);
          }
          if (invalid) {
            continue;
          }
          const distinct: number[] = [];
          for (const week of weeks) {
            if (distinct.indexOf(week) < 0) {
              distinct.push(week);
            }
          }
          distinct.sort((left: number, right: number): number => left - right);
          for (const range of weekIntList2WeekBeanList(distinct)) {
            output.push(createCourse(name, room, fields[1], day, nodes.start, nodes.end,
              range.first, range.last, range.parity));
          }
        }
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.resolveTables().length > 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTables().length > 0 ? ['declared-seig-grid'] : [];
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, explicitSchedulePair, schoolWeekRanges, distinctCourses,
  closestTable, elementChildren, selectAll, htmlToText, regexEntire, regexReplace, NodeRange
} from './JwExplicitScheduleBounds';
import { parentChain } from './JwParserSupport';

/**
 * Port of the Android JwGlietParser.kt.
 *
 * The declared legacy grid starts at row index 1; row index 5 is period 11 and
 * row index 6 is period 13.
 */
export class JwGlietParser extends JwParser {

  override nameForDiag(): string {
    return 'JwGlietParser';
  }
  private tables: SimpleHtmlElement[] = [];
  private resolved: boolean = false;

  private resolveTables(): SimpleHtmlElement[] {
    if (this.resolved) {
      return this.tables;
    }
    this.resolved = true;
    this.tables = selectAll(parseHtml(this.source), 'table[role=presentation]').filter(
      (table: SimpleHtmlElement): boolean => table.text().indexOf('第1、2节') >= 0);
    return this.tables;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const table of this.resolveTables()) {
      const rows: SimpleHtmlElement[] = selectAll(table, 'tr').filter(
        (row: SimpleHtmlElement): boolean => closestTable(row) === table);
      for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        const pair: NodeRange | null = explicitSchedulePair(rowIndex + 1);
        if (pair === null) {
          continue;
        }
        const first: number = pair.start;
        const last: number = first > 10 ? first : first + 1;
        const cells: SimpleHtmlElement[] = elementChildren(rows[rowIndex]).filter(
          (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
        for (let day = 0; day < cells.length; day++) {
          if (day < 1 || day > 7) {
            continue;
          }
          const cell: SimpleHtmlElement = cells[day];
          // Each outer course container is flattened once; descendant divs must not be parsed twice.
          for (const block of selectAll(cell, 'div')) {
            let nested: boolean = false;
            for (const ancestor of parentChain(block)) {
              if (ancestor === cell) {
                break;
              }
              if (ancestor.tag === 'div') {
                nested = true;
                break;
              }
            }
            if (nested) {
              continue;
            }
            const lines: string[] = [];
            for (const raw of block.html().split(/<br\s*\/?>/i)) {
              lines.push(htmlToText(raw).trim());
            }
            const starts: number[] = [];
            for (let index = 0; index < lines.length; index++) {
              if (lines[index].startsWith('课号:')) {
                starts.push(index);
              }
            }
            for (let position = 0; position < starts.length; position++) {
              const begin: number = starts[position];
              const end: number = position + 1 < starts.length ? starts[position + 1] : lines.length;
              const fields: string[] = [];
              for (let index = begin; index < end; index++) {
                fields.push(lines[index]);
              }
              const candidate: string = fields.length > 1 ? fields[1].trim() : '';
              if (candidate.length === 0) {
                continue;
              }
              const name: string = candidate;
              const teacher: string = regexReplace(fields[0], /^课号:[0-9]+/, '').trim();
              for (let index = 2; index < fields.length; index++) {
                const match: RegExpExecArray | null = regexEntire(fields[index], /^\(([^()]*)\)(.*)$/);
                if (match === null) {
                  continue;
                }
                for (const week of schoolWeekRanges(match[1])) {
                  output.push(createCourse(name, match[2].trim(), teacher, day, first, last,
                    week.first, week.last, week.parity));
                }
              }
            }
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
    return this.resolveTables().length > 0 ? ['GLIET/presentation-grid'] : [];
  }
}

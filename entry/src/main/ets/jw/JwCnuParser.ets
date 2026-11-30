import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, elementChildren, elementText,
  selectAll, selectFirstOf, regexEntire
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks, parentChain } from './JwParserSupport';

/**
 * Port of the Android JwCnuParser.kt.
 *
 * Eight columns have one gutter, nine have two.
 */
const CNU_TIMING_PATTERN: RegExp = /^(.+)周\[([^\[\]]+)节]$/;

export class JwCnuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwCnuParser';
  }
  private tables: SimpleHtmlElement[] = [];
  private resolved: boolean = false;

  private resolveTables(): SimpleHtmlElement[] {
    if (this.resolved) {
      return this.tables;
    }
    this.resolved = true;
    this.tables = selectAll(parseHtml(this.source), 'tbody').filter(
      (body: SimpleHtmlElement): boolean => selectFirstOf(body, '.curriculum-item') !== null);
    return this.tables;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const table of this.resolveTables()) {
      for (const row of elementChildren(table).filter((child: SimpleHtmlElement): boolean => child.tag === 'tr')) {
        const cells: SimpleHtmlElement[] = elementChildren(row).filter(
          (cell: SimpleHtmlElement): boolean => cell.tag === 'td');
        let gutters: number;
        if (cells.length === 8) {
          gutters = 1;
        } else if (cells.length === 9) {
          gutters = 2;
        } else {
          continue;
        }
        for (let index = 0; index < cells.length; index++) {
          const day: number = index - gutters + 1;
          if (day < 1 || day > 7) {
            continue;
          }
          const cell: SimpleHtmlElement = cells[index];
          for (const item of selectAll(cell, '.curriculum-item')) {
            let nested: boolean = false;
            for (const ancestor of parentChain(item)) {
              if (ancestor === cell) {
                break;
              }
              if (ancestor.className.split(/\s+/).indexOf('curriculum-item') >= 0) {
                nested = true;
                break;
              }
            }
            if (nested) {
              continue;
            }
            // Scope all fields to this item; the APK's whole-cell selection mixes multiple lessons.
            const fields: SimpleHtmlElement[] = selectAll(item, 'div');
            if (fields.length !== 5) {
              continue;
            }
            const name: string = elementText(selectAll(item, 'span')[0] ?? item).split(' 查看更多')[0].trim();
            if (name.length === 0) {
              continue;
            }
            const timing: RegExpExecArray | null =
              regexEntire(elementText(fields[3]).trim(), CNU_TIMING_PATTERN);
            if (timing === null) {
              continue;
            }
            const weeks = schoolWeekRanges(timing[1]);
            const nodes = schoolNodeRanges(timing[2]);
            for (const week of weeks) {
              for (const node of nodes) {
                output.push(createCourse(name, elementText(fields[4]).trim(), elementText(fields[2]).trim(),
                  day, node.start, node.end, week.first, week.last, week.parity));
              }
            }
          }
        }
      }
    }
    return mergeCourseWeeks(output);
  }

  override confidence(): number {
    return this.resolveTables().length > 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTables().length > 0 ? ['CNU/curriculum-item'] : [];
  }
}

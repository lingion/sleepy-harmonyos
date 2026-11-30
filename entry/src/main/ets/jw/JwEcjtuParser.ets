import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, selectAll, selectFirstOf
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks } from './JwParserSupport';
import { legacyDhuEcjtuRows, DhuEcjtuCell } from './JwDhuParser';

/**
 * Port of the Android JwEcjtuParser.kt.
 *
 * The declared table_border layout allows explicit period lists with gaps.
 */
export class JwEcjtuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwEcjtuParser';
  }
  private table: SimpleHtmlElement | null = null;
  private resolved: boolean = false;

  private resolveTable(): SimpleHtmlElement | null {
    if (this.resolved) {
      return this.table;
    }
    this.resolved = true;
    this.table = selectFirstOf(parseHtml(this.source), 'table.table_border');
    return this.table;
  }

  override generateCourseList(): JwCourse[] {
    const sourceTable: SimpleHtmlElement | null = this.resolveTable();
    if (sourceTable === null) {
      return [];
    }
    const rows = legacyDhuEcjtuRows(sourceTable);
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of rows) {
      let label: DhuEcjtuCell | undefined = undefined;
      for (const cell of row) {
        if (cell.column === 0) {
          label = cell;
          break;
        }
      }
      if (label !== undefined && label.element.text().trim() === '节次') {
        continue;
      }
      for (const cell of row) {
        if (cell.column < 1 || cell.column > 7 || cell.columnSpan !== 1) {
          continue;
        }
        const lines: string[] = [];
        for (const raw of cell.element.html().split(/<br\s*\/?>/i)) {
          const line: string = parseHtml(raw).text().trim();
          if (line.length > 0) {
            lines.push(line);
          }
        }
        let blockStart: number = 0;
        for (let index = 0; index < lines.length; index++) {
          const line: string = lines[index];
          if (line.indexOf('@') >= 0 || index === blockStart) {
            continue;
          }
          const fields: string[] = line.split(/\s+/);
          const previous: string = lines[index - 1];
          // Invalid schedule lines still end their own block, so later names cannot inherit it.
          const looksLikeSchedule: boolean = previous.indexOf('@') >= 0 ||
            (fields.length >= 2 && fields.length <= 3 && /\d/.test(fields[fields.length - 1]));
          if (!looksLikeSchedule) {
            continue;
          }
          const name: string = lines[blockStart];
          const oldStart: number = blockStart;
          blockStart = index + 1;
          if (fields.length < 2 || fields.length > 3 || name.trim().length === 0 ||
            name.indexOf('@') >= 0) {
            continue;
          }
          const weeks = schoolWeekRanges(fields[fields.length - 2]);
          const nodes = schoolNodeRanges(fields[fields.length - 1]);
          if (weeks.length === 0 || nodes.length === 0) {
            continue;
          }
          let teacher: string = '';
          let room: string = '';
          if (fields.length === 3) {
            teacher = fields[0];
            room = '';
          } else if (index > oldStart + 1 && previous.indexOf('@') >= 0) {
            teacher = previous.split('@')[0].trim();
            room = previous.substring(previous.indexOf('@') + 1).trim();
          }
          for (const node of nodes) {
            for (const week of weeks) {
              output.push(createCourse(name, room, teacher, cell.column, node.start, node.end,
                week.first, week.last, week.parity));
            }
          }
        }
      }
    }
    return mergeCourseWeeks(output);
  }

  override confidence(): number {
    return this.resolveTable() !== null ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTable() !== null ? ['ECJTU/table_border'] : [];
  }
}

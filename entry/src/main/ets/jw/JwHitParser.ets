import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges,
  elementText, selectAll, selectFirstOf, regexAll, regexFirst, regexReplace, NodeRange
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwHitParser.kt.
 *
 * The page carries several head fragments; each fragment is tried in turn.
 */
const ARRANGEMENT_PATTERN: RegExp = /([^，\[\]]*)\[([0-9,，\-单双周()]+)](?:([单双])?周)?([^，]*)/;
const NODE_PATTERN: RegExp = /第([0-9,，\-]+)节/;

export class JwHitParser extends JwParser {

  override nameForDiag(): string {
    return 'JwHitParser';
  }
  override generateCourseList(): JwCourse[] {
    const fragments: string[] = this.source.split(/<\/?head[^>]*>/i);
    for (const fragment of fragments) {
      const document: SimpleHtmlElement = parseHtml(fragment);
      let table: SimpleHtmlElement | null = selectFirstOf(document, '.xfyq_con');
      if (table === null) {
        table = document.getElementById('xszp');
      }
      if (table === null) {
        continue;
      }
      const output: JwCourseRecord[] = [];
      for (const row of selectAll(table, 'tr')) {
        const cells: SimpleHtmlElement[] = selectAll(row, 'td');
        const nodeColumn: number = cells.length === 8 ? 0 : (cells.length === 9 ? 1 : -1);
        if (nodeColumn < 0) {
          continue;
        }
        const nodeTextMatch: RegExpExecArray | null = regexFirst(elementText(cells[nodeColumn]), NODE_PATTERN);
        if (nodeTextMatch === null) {
          continue;
        }
        const rowNodes: NodeRange[] = schoolNodeRanges(nodeTextMatch[1]);
        for (let dayIndex = 0; dayIndex < cells.length - nodeColumn - 1; dayIndex++) {
          if (dayIndex > 6) {
            continue;
          }
          const cell: SimpleHtmlElement = cells[nodeColumn + 1 + dayIndex];
          const lines: string[] = [];
          for (const raw of cell.html().split(/<br\s*\/?>|◇/i)) {
            const line: string = parseHtml(raw).text().trim();
            if (line.length > 0) {
              lines.push(line);
            }
          }
          const starts: number[] = [];
          for (let index = 0; index < lines.length; index++) {
            const line: string = lines[index];
            if (line.indexOf('[') >= 0 && line.indexOf(']') >= 0 && line.indexOf('周') >= 0) {
              starts.push(index);
            }
          }
          let lastName: string = '';
          for (let arrangementIndex = 0; arrangementIndex < starts.length; arrangementIndex++) {
            const begin: number = starts[arrangementIndex];
            const preceding: string = begin > 0 ? lines[begin - 1] : '';
            if (preceding.length > 0 && !(preceding.indexOf('[') >= 0 && preceding.indexOf(']') >= 0 &&
              preceding.indexOf('周') >= 0)) {
              lastName = preceding;
            }
            if (lastName.length === 0) {
              continue;
            }
            const next: number | null = arrangementIndex + 1 < starts.length ? starts[arrangementIndex + 1] : null;
            const end: number = next !== null && next > begin + 1 ? next - 1 : (next !== null ? next : lines.length);
            const raw: string[] = [];
            for (let index = begin; index < end; index++) {
              raw.push(lines[index]);
            }
            const joined: string = raw.join('');
            const explicitMatch: RegExpExecArray | null = regexFirst(joined, NODE_PATTERN);
            const nodes: NodeRange[] = explicitMatch === null ? rowNodes : schoolNodeRanges(explicitMatch[1]);
            const matches: RegExpExecArray[] = regexAll(joined, ARRANGEMENT_PATTERN);
            if (matches.length === 0) {
              continue;
            }
            for (const match of matches) {
              const teacher: string = match[1].trim();
              const rawWeeks: string = match[2] + match[3];
              const room: string = match[4].split('第')[0].trim().replace(/^\[/, '').replace(/]$/, '');
              for (const node of nodes) {
                for (const week of schoolWeekRanges(rawWeeks)) {
                  let matched: boolean = false;
                  for (let value = week.first; value <= week.last; value++) {
                    if (week.parity === 0 || value % 2 === week.parity % 2) {
                      matched = true;
                      break;
                    }
                  }
                  if (!matched) {
                    continue;
                  }
                  output.push(createCourse(lastName, room, teacher, dayIndex + 1, node.start, node.end,
                    week.first, week.last, week.parity));
                }
              }
            }
          }
        }
      }
      const valid: JwCourseRecord[] = output.filter((course: JwCourseRecord): boolean =>
        course.day >= 1 && course.day <= 7 && course.startNode >= 1 && course.endNode >= course.startNode &&
        course.startWeek >= 1 && course.startWeek <= 366 && course.endWeek >= course.startWeek &&
        course.endWeek <= 366);
      if (valid.length > 0) {
        return valid;
      }
    }
    return [];
  }
}

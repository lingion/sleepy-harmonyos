import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, htmlToText } from './JwExplicitScheduleBounds';
import { selectFirstOf, elementText } from './JwExplicitScheduleBounds';
import { JwUndergradBHtmlParser } from './JwUndergradBHtmlParser';
import { parseHtml } from './SimpleHtml';

/**
 * Port of the Android JwPekingParser.kt.
 *
 * PKU datagrid schedules; each br block carries its own week, day and node coordinates.
 */

/** A week interval without a parity marker. */
interface WeekPair {
  first: number;
  last: number;
}

/** One table cell: its visible text and its raw inner HTML. */
interface JwPekingCell {
  text: string;
  html: string;
}

export class JwPekingParser extends JwParser {

  override nameForDiag(): string {
    return 'JwPekingParser';
  }

  override generateCourseList(): JwCourse[] {
    const result: JwCourseRecord[] = [];
    const doc = parseHtml(this.source);
    const table = selectFirstOf(doc, 'table[class=datagrid]');
    if (table === null) {
      return result;
    }
    const body = selectFirstOf(table, 'tbody');
    if (body === null) {
      return result;
    }
    for (const row of body.getElementsByTag('tr')) {
      const cells: JwPekingCell[] = [];
      for (const cell of row.getElementsByTag('td')) {
        const entry: JwPekingCell = { text: elementText(cell), html: cell.html() };
        cells.push(entry);
      }
      if (cells.length < 11 || cells[8].text.indexOf('未') >= 0) {
        continue;
      }
      const blocks: string[] = cells[7].html.split(/<br\s*\/?>/i);
      for (const block of blocks) {
        const fields: string[] = htmlToText(block).trim().split(/\s+/);
        if (fields.length < 2) {
          continue;
        }
        const rawWeeks: string = fields[0].endsWith('周') ? fields[0].substring(0, fields[0].length - 1)
          : fields[0];
        const parsedWeeks: (WeekPair | null)[] = [];
        for (const part of rawWeeks.split(',')) {
          const m: RegExpExecArray | null = /^([0-9]+)(?:~([0-9]+))?$/.exec(part);
          if (m === null) {
            parsedWeeks.push(null);
            continue;
          }
          const first: number = parseInt(m[1], 10);
          if (isNaN(first)) {
            parsedWeeks.push(null);
            continue;
          }
          const lastText: string = m[2].length > 0 ? m[2] : m[1];
          const last: number = parseInt(lastText, 10);
          if (isNaN(last)) {
            parsedWeeks.push(null);
            continue;
          }
          if (first <= 0 || last < first) {
            parsedWeeks.push(null);
            continue;
          }
          parsedWeeks.push({ first: first, last: last });
        }
        let invalid: boolean = false;
        for (const week of parsedWeeks) {
          if (week === null) {
            invalid = true;
            break;
          }
        }
        if (invalid) {
          continue;
        }
        const timing: string = fields[1];
        const m: RegExpExecArray | null =
          /^周([一二三四五六日天])([0-9]+)(?:~([0-9]+))?节(?:[（(]([^）)]*)[）)])?$/.exec(timing);
        if (m === null) {
          continue;
        }
        const dayChar: string = m[1].replace(/天/g, '日');
        const day: number = '一二三四五六日'.indexOf(dayChar) + 1;
        const firstNode: number = parseInt(m[2], 10);
        if (isNaN(firstNode)) {
          continue;
        }
        const lastText: string = m[3].length > 0 ? m[3] : m[2];
        const lastNode: number = parseInt(lastText, 10);
        if (isNaN(lastNode)) {
          continue;
        }
        const bracket: string = m[4];
        let parity: number = 0;
        if (bracket.indexOf('单') >= 0) {
          parity = 1;
        } else if (bracket.indexOf('双') >= 0) {
          parity = 2;
        }
        let room: string = '';
        if (fields.length > 2) {
          room = fields[2];
        } else if (bracket !== '单' && bracket !== '双' && bracket !== '单周' && bracket !== '双周') {
          room = bracket;
        }
        for (const week of parsedWeeks) {
          if (week === null) {
            continue;
          }
          const course: JwCourseRecord = createCourse(cells[0].text.trim(), room,
            cells[4].text.trim(), day, firstNode, lastNode, week.first, week.last, parity);
          if (JwUndergradBHtmlParser.valid(course)) {
            result.push(course);
          }
        }
      }
    }
    return result;
  }

  override confidence(): number {
    const doc = parseHtml(this.source);
    if (selectFirstOf(doc, 'table[class=datagrid]') !== null) {
      return 100;
    }
    if (this.source.indexOf('elective.pku') >= 0) {
      return 90;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.source.indexOf('datagrid') >= 0) {
      result.push('class=datagrid');
    }
    if (this.source.indexOf('elective.pku') >= 0) {
      result.push('URL=elective.pku');
    }
    return result;
  }
}

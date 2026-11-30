import { SourcePeriodRow } from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * 对应 Android data/jw/JwEcuplSourcePeriods.kt (internal object)。
 * The annual timetable puts one period in each header column after the weekday label.
 */
export class JwEcuplSourcePeriods {
  private constructor() {
  }

  static resolve(source: string): SourcePeriodRow[] {
    const table: SimpleHtmlElement | null = parseHtml(source).selectFirst('table.listTable');
    if (table === null) {
      return [];
    }
    const allRows: SimpleHtmlElement[] = table.getElementsByTag('tr');
    if (allRows.length === 0) {
      return [];
    }
    const row: SimpleHtmlElement = allRows[0];
    const cells: SimpleHtmlElement[] = [];
    for (const child of row.children) {
      if (child.tag === 'td') {
        cells.push(child);
      }
    }
    if (cells.length <= 1) {
      return [];
    }
    cells.shift();
    const timePair: RegExp = new RegExp('^([0-9]{1,2}):([0-9]{2})\\s*-\\s*([0-9]{1,2}):([0-9]{2})$');
    const out: SourcePeriodRow[] = [];
    for (let index = 2; index <= cells.length; index++) {
      const cell: SimpleHtmlElement = cells[index - 1];
      const text: string = cell.text().trim();
      const match: RegExpExecArray | null = timePair.exec(text);
      // Android matchEntire 语义, 用 ^...$ 锚定实现; 不匹配 → 整表作废。
      if (match === null) {
        return [];
      }
      const startHour: number = parseInt(match[1], 10);
      const startMinute: number = parseInt(match[2], 10);
      const endHour: number = parseInt(match[3], 10);
      const cellEndMinute: number = parseInt(match[4], 10);
      if (startHour < 0 || startHour > 23 || endHour < 0 || endHour > 23 ||
        startMinute < 0 || startMinute > 59 || cellEndMinute < 0 || cellEndMinute > 59 ||
        startHour * 60 + startMinute >= endHour * 60 + cellEndMinute) {
        return [];
      }
      const row2: SourcePeriodRow = {
        node: index,
        start: JwEcuplSourcePeriods.clock(startHour, startMinute),
        end: JwEcuplSourcePeriods.clock(endHour, cellEndMinute),
      };
      out.push(row2);
    }
    return out;
  }

  private static clock(hour: number, minute: number): string {
    return JwEcuplSourcePeriods.pad2(hour) + ':' + JwEcuplSourcePeriods.pad2(minute);
  }

  private static pad2(value: number): string {
    return value < 10 ? '0' + String(value) : String(value);
  }
}

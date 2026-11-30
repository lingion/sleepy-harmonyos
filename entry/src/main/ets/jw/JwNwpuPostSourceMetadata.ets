import { SourcePeriodRow } from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * 对应 Android data/jw/JwNwpuPostSourceMetadata.kt (internal object)。
 * School defaults accompany the parsed table; authenticated captured times take priority.
 */
export class JwNwpuPostSourceMetadata {
  private static readonly CHANGAN_PERIODS: string =
    '08:30-09:15 09:25-10:10 10:30-11:15 11:25-12:10 12:20-13:05 13:05-13:50 14:00-14:45 14:55-15:40 16:00-16:45 16:55-17:40 19:00-19:45 19:55-20:40 20:40-21:25';
  private static readonly YOUYI_WINTER_PERIODS: string =
    '08:00-08:50 09:00-09:50 10:10-11:00 11:10-12:00 12:10-13:00 13:10-14:00 14:00-14:50 15:00-15:50 16:10-17:00 17:10-18:00 19:00-19:50 20:00-20:50 20:50-21:25';
  private static readonly YOUYI_SUMMER_PERIODS: string =
    '08:00-08:50 09:00-09:50 10:10-11:00 11:10-12:00 12:10-13:10 13:20-14:20 14:30-15:20 15:30-16:20 16:40-17:30 17:40-18:30 19:30-20:20 20:30-21:20 20:40-21:25';

  private constructor() {
  }

  static periods(source: string, month: number = new Date().getMonth() + 1): SourcePeriodRow[] {
    const table: SimpleHtmlElement | null = parseHtml(source).selectFirst('#sample-table-1');
    if (table === null) {
      return [];
    }
    const thead: SimpleHtmlElement | null = JwNwpuPostSourceMetadata.childByTag(table, 'thead');
    if (thead === null) {
      return [];
    }
    const headerRow: SimpleHtmlElement | null = JwNwpuPostSourceMetadata.childByTag(thead, 'tr');
    if (headerRow === null) {
      return [];
    }
    const headers: string[] = [];
    for (const th of headerRow.children) {
      if (th.tag === 'th') {
        headers.push(th.text());
      }
    }
    let timeColumn: number = -1;
    for (let i = 0; i < headers.length; i++) {
      if (headers[i].includes('上课时间')) {
        timeColumn = i;
        break;
      }
    }
    if (timeColumn < 0) {
      return [];
    }
    const tbody: SimpleHtmlElement | null = JwNwpuPostSourceMetadata.childByTag(table, 'tbody');
    const times: string[] = [];
    if (tbody !== null) {
      // Android table.select("tbody tr") 为后代选择, getElementsByTag 同构。
      for (const tr of tbody.getElementsByTag('tr')) {
        const cells: SimpleHtmlElement[] = tr.getElementsByTag('td');
        if (timeColumn < cells.length) {
          times.push(cells[timeColumn].text());
        }
      }
    }
    if (times.length === 0) {
      return [];
    }
    let changan: number = 0;
    let youyi: number = 0;
    for (const time of times) {
      if (time.includes('长安')) {
        changan++;
      }
      if (!time.includes('长安') && time.includes('友谊')) {
        youyi++;
      }
    }
    let ranges: string;
    if (changan >= youyi) {
      ranges = JwNwpuPostSourceMetadata.CHANGAN_PERIODS;
    } else if (month >= 5 && month <= 9) {
      ranges = JwNwpuPostSourceMetadata.YOUYI_SUMMER_PERIODS;
    } else {
      ranges = JwNwpuPostSourceMetadata.YOUYI_WINTER_PERIODS;
    }
    const parts: string[] = ranges.split(' ');
    const out: SourcePeriodRow[] = [];
    for (let index = 0; index < parts.length; index++) {
      const value: string = parts[index];
      const row: SourcePeriodRow = {
        node: index + 1,
        start: JwNwpuPostSourceMetadata.before(value, '-'),
        end: JwNwpuPostSourceMetadata.after(value, '-'),
      };
      out.push(row);
    }
    return out;
  }

  static tableName(source: string): string | null {
    const document: SimpleHtmlElement = parseHtml(source);
    if (document.selectFirst('#sample-table-1') === null) {
      return null;
    }
    const xq: SimpleHtmlElement | null = document.getElementById('xq');
    if (xq === null) {
      return null;
    }
    for (const option of xq.getElementsByTag('option')) {
      const selected: string | undefined = option.attributes['selected'];
      if (selected !== undefined) {
        const text: string = option.text().trim();
        if (text.length > 0) {
          return '西工大研 ' + text;
        }
      }
    }
    return null;
  }

  /** Android selectFirst("thead tr") 的直接子级语义。 */
  private static childByTag(parent: SimpleHtmlElement, tag: string): SimpleHtmlElement | null {
    for (const child of parent.children) {
      if (child.tag === tag) {
        return child;
      }
    }
    return null;
  }

  private static before(text: string, separator: string): string {
    const idx: number = text.indexOf(separator);
    return idx < 0 ? text : text.substring(0, idx);
  }

  private static after(text: string, separator: string): string {
    const idx: number = text.indexOf(separator);
    return idx < 0 ? '' : text.substring(idx + separator.length);
  }
}

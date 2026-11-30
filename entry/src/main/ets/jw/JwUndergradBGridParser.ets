import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, parseIntOrNull, isBlank, substringBefore, substringAfter,
  substringBeforeLast, removeSuffix, regexFirst, regexAll, regexEntire, regexContains, splitBr,
  elementText, selectAll, selectFirstOf, attr, hasAttr, elementChildren, OccupiedSpan, substringAfterOrEmpty
} from './JwExplicitScheduleBounds';
import { JwUndergradBHtmlParser } from './JwUndergradBHtmlParser';

/**
 * Port of the Android JwUndergradBGridParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwUndergradBGridParser.kt
 */
export class JwUndergradBGridParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUndergradBGridParser';
  }
  private readonly protocol: string;
  private doc: SimpleHtmlElement | null = null;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  private document(): SimpleHtmlElement {
    if (this.doc === null) {
      this.doc = parseHtml(this.source);
    }
    return this.doc;
  }

  override generateCourseList(): JwCourse[] {
    let parsed: JwCourseRecord[] = [];
    switch (this.protocol) {
      case 'sicnu':
        parsed = this.sicnu();
        break;
      case 'nuist':
        parsed = this.nuist();
        break;
      case 'sit':
        parsed = this.sit();
        break;
      case 'sysu':
        parsed = this.sysu();
        break;
      default:
        parsed = [];
        break;
    }
    return parsed.filter((course: JwCourseRecord): boolean => JwUndergradBHtmlParser.valid(course));
  }

  private text(raw: string): string {
    return parseHtml(raw).text().trim();
  }

  private lines(raw: string): string[] {
    return splitBr(raw);
  }

  private sicnu(): JwCourseRecord[] {
    const table = selectFirstOf(this.document(), '.PintTableStyle');
    if (table === null) {
      return [];
    }
    const occupied: number[] = [0, 0, 0, 0, 0, 0, 0];
    const output: JwCourseRecord[] = [];
    let node = 1;
    for (const row of selectAll(table, 'tr')) {
      const cells = elementChildren(row).filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
      // The school inserts period separators with colspan; they consume no node.
      let hasColspan = false;
      for (const cell of cells) {
        if (hasAttr(cell, 'colspan')) {
          hasColspan = true;
          break;
        }
      }
      if (hasColspan) {
        continue;
      }
      let column = 0;
      for (const cell of cells) {
        if (hasAttr(cell, 'width')) {
          continue;
        }
        while (column < 7 && occupied[column] >= node) {
          column++;
        }
        if (column >= 7) {
          break;
        }
        const spanText = attr(cell, 'rowspan');
        const span = parseIntOrNull(spanText.length > 0 ? spanText : '1');
        if (span === null) {
          break;
        }
        const lastNode = JwUndergradBHtmlParser.endNode(node, span);
        if (lastNode === null) {
          break;
        }
        const day = column + 1;
        occupied[column] = lastNode;
        column++;
        const spanElement = selectFirstOf(cell, 'span');
        const raw = spanElement === null ? cell.html() : spanElement.html();
        let name = '';
        let parity = 0;
        for (const piece of raw.split(';')) {
          const parts = this.lines(piece.replace(/\[\d+]/g, ''));
          let trimmed = parts.slice();
          while (trimmed.length > 0 && isBlank(trimmed[0])) {
            trimmed = trimmed.slice(1);
          }
          if (trimmed.length === 0) {
            continue;
          }
          let teacher = '';
          let detail = '';
          if (trimmed.length === 1) {
            if (name.length === 0 || trimmed[0].indexOf('[') < 0) {
              continue;
            }
            teacher = substringBefore(trimmed[0], '[');
            detail = substringAfter(trimmed[0], '[');
          } else if (trimmed.length === 2) {
            name = trimmed[0];
            if (name.endsWith('**')) {
              parity = 2;
            } else if (name.endsWith('*')) {
              parity = 1;
            } else {
              parity = 0;
            }
            name = removeSuffix(removeSuffix(name, '**'), '*');
            if (trimmed[1].indexOf('[') < 0) {
              continue;
            }
            teacher = substringBefore(trimmed[1], '[');
            detail = substringAfter(trimmed[1], '[');
          } else {
            name = trimmed[0];
            if (name.endsWith('**')) {
              parity = 2;
            } else if (name.endsWith('*')) {
              parity = 1;
            } else {
              parity = 0;
            }
            name = removeSuffix(removeSuffix(name, '**'), '*');
            teacher = trimmed[1];
            detail = trimmed[2];
          }
          if (detail.indexOf('(') < 0) {
            continue;
          }
          const room = substringBefore(detail, '(');
          const weekText = substringBefore(substringAfter(detail, '('), '周');
          const weekText2 = substringBefore(weekText, ')');
          for (const range of JwUndergradBHtmlParser.weeks(weekText2)) {
            output.push(createCourse(name, room, teacher, day, node, lastNode,
              range.first, range.last, parity, '', '', 0, ''));
          }
        }
      }
      node++;
    }
    return output;
  }

  private nuist(): JwCourseRecord[] {
    const grid = this.document().getElementById('TABLE1');
    if (grid === null) {
      return [];
    }
    const rows = selectAll(grid, 'tr');
    if (rows.length === 0) {
      return [];
    }
    let leading = 0;
    const firstCells = selectAll(rows[0], 'td');
    for (const cell of firstCells) {
      if (!elementText(cell).trim().startsWith('星期')) {
        leading++;
      }
    }
    const output: JwCourseRecord[] = [];
    let doubleRow = false;
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      if (rowIndex === 0) {
        continue;
      }
      const cells = selectAll(rows[rowIndex], 'td');
      for (let column = 0; column < cells.length; column++) {
        if (column < leading) {
          const cellText = elementText(cells[column]);
          if (cellText.indexOf('~') >= 0 || cellText.indexOf('～') >= 0) {
            doubleRow = true;
          }
          continue;
        }
        const day = column - leading + 1;
        for (const piece of cells[column].html().split(/◆|(?:<br\s*\/?>)+/i)) {
          const rawFields = this.text(piece).split('◇').map((item: string): string => item.trim());
          const name = rawFields.length > 0 ? rawFields[0] : '';
          if (name.length === 0 || rawFields.length < 2) {
            continue;
          }
          const field = (index: number): string =>
            index >= 0 && index < rawFields.length ? rawFields[index] : '';
          const parenthesized = (value: string): string =>
            substringBefore(substringAfterOrEmpty(value, '('), ')').trim();
          const teacher = substringBefore(field(1), '(').trim();
          const firstWeeks = parenthesized(field(1));
          let metadataWeeks = firstWeeks;
          if (!/^\d.*\d$/.test(firstWeeks)) {
            metadataWeeks = parenthesized(field(3));
          }
          let room = substringAfterOrEmpty(field(4), '}').trim();
          if (room.length === 0) {
            room = substringAfterOrEmpty(field(2), '}').trim();
          }
          const timings = field(rawFields.length - 1).split(',');
          for (const timing of timings) {
            if (timing.length === 0) {
              continue;
            }
            const encoded = removeSuffix(substringBefore(substringAfterOrEmpty(timing, '{'), '}'), '节');
            const packed = /^[0-9]{1,4}$/.test(encoded) ? encoded : null;
            let start = 0;
            let end = 0;
            if (packed === null) {
              if (doubleRow) {
                start = rowIndex * 2 - 1;
                end = rowIndex * 2;
              } else {
                start = rowIndex;
                end = rowIndex;
              }
            } else if (packed.length === 1 || packed.length === 2) {
              start = parseInt(packed.substring(0, 1), 10);
              end = parseInt(packed.substring(packed.length - 1, packed.length), 10);
            } else if (packed.length === 3) {
              start = parseInt(packed.substring(0, 1), 10);
              end = parseInt(packed.substring(1), 10);
            } else {
              start = parseInt(packed.substring(0, 2), 10);
              end = parseInt(packed.substring(2), 10);
            }
            let rawWeeks = metadataWeeks;
            if (!/^\d.*\d$/.test(metadataWeeks)) {
              rawWeeks = substringBefore(timing, '{');
            }
            let parity = 0;
            if (timing.indexOf('单') >= 0) {
              parity = 1;
            } else if (timing.indexOf('双') >= 0) {
              parity = 2;
            }
            const weekRanges = JwUndergradBHtmlParser.weeks(rawWeeks.replace(/单/g, '').replace(/双/g, ''));
            for (const range of weekRanges) {
              output.push(createCourse(name, room, teacher, day, start, end,
                range.first, range.last, parity, '', '', 0, ''));
            }
          }
        }
      }
    }
    return output;
  }

  private sit(): JwCourseRecord[] {
    const index = this.source.lastIndexOf('<body>');
    const body = parseHtml(index >= 0 ? this.source.substring(index + '<body>'.length) : this.source);
    const form = selectFirstOf(body, 'form');
    if (form === null) {
      return [];
    }
    const table = selectFirstOf(form, 'table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const occupied: number[] = [0, 0, 0, 0, 0, 0, 0];
    const rows = selectAll(table, 'tr');
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      if (rowIndex < 2) {
        continue;
      }
      const cells = elementChildren(rows[rowIndex]).filter(
        (child: SimpleHtmlElement): boolean => child.tag === 'td');
      if (cells.length === 0) {
        continue;
      }
      const node = parseIntOrNull(elementText(cells[0]).trim());
      if (node === null || node <= 0) {
        continue;
      }
      let column = 0;
      for (let index = 1; index < cells.length; index++) {
        const cell = cells[index];
        while (column < 7 && occupied[column] >= node) {
          column++;
        }
        if (column >= 7) {
          break;
        }
        const day = column + 1;
        const spanText = attr(cell, 'rowspan');
        const span = parseIntOrNull(spanText.length > 0 ? spanText : '1');
        if (span === null) {
          break;
        }
        const lastNode = JwUndergradBHtmlParser.endNode(node, span);
        if (lastNode === null) {
          break;
        }
        occupied[column] = lastNode;
        column++;
        for (const entry of selectAll(cell, '[name=d1]')) {
          const fields = elementText(entry).split(' ').filter((item: string): boolean => item.length > 0);
          if (fields.length < 5) {
            continue;
          }
          const raw = fields[1];
          let parity = 0;
          if (raw.indexOf('**') >= 0) {
            parity = 2;
          } else if (raw.indexOf('*') >= 0) {
            parity = 1;
          }
          const stripped = raw.replace(/\*/g, '');
          if (stripped.length === 0) {
            continue;
          }
          const firstChar = stripped.substring(0, 1);
          if (firstChar !== '第' && firstChar !== '(' && firstChar !== '（' && firstChar !== '[') {
            continue;
          }
          const weekText = removeSuffix(stripped.substring(1), '周');
          for (const range of JwUndergradBHtmlParser.weeks(weekText)) {
            output.push(createCourse(fields[0], fields[2], fields[4], day, node, lastNode,
              range.first, range.last, parity, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  private sysu(): JwCourseRecord[] {
    const tables = selectAll(this.document(), '.com-table.class-schedule-table2');
    if (tables.length < 2) {
      return [];
    }
    const headerRows = selectAll(tables[0], 'tr');
    if (headerRows.length === 0) {
      return [];
    }
    const headers = selectAll(headerRows[0], 'th');
    let sunday = -1;
    let monday = -1;
    for (let index = 0; index < headers.length; index++) {
      if (sunday < 0 && elementText(headers[index]).indexOf('星期日') >= 0) {
        sunday = index;
      }
      if (monday < 0 && elementText(headers[index]).indexOf('星期一') >= 0) {
        monday = index;
      }
    }
    const sundayFirst = sunday >= 0 && monday >= 0 && sunday < monday;
    const widths: number[] = [];
    for (const header of headers) {
      if (header.className === 'th2') {
        continue;
      }
      const colspanText = attr(header, 'colspan');
      const value = parseIntOrNull(colspanText.length > 0 ? colspanText : '1');
      if (value === null || value <= 0) {
        return [];
      }
      widths.push(value);
    }
    if (widths.length < 1 || widths.length > 7) {
      return [];
    }
    const boundaries: number[] = [0];
    for (const width of widths) {
      boundaries.push(boundaries[boundaries.length - 1] + width);
    }
    const occupied: OccupiedSpan[] = [];
    const output: JwCourseRecord[] = [];
    const bodies = selectAll(tables[1], 'tbody');
    if (bodies.length === 0) {
      return [];
    }
    const rows = selectAll(bodies[0], 'tr');
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      const node = rowIndex + 1;
      for (let index = occupied.length - 1; index >= 0; index--) {
        if (occupied[index].untilNode < node) {
          occupied.splice(index, 1);
        }
      }
      let offset = 0;
      for (const cell of selectAll(rows[rowIndex], 'td')) {
        if (cell.className === 'td2-1') {
          continue;
        }
        for (;;) {
          let matched: OccupiedSpan | null = null;
          for (const item of occupied) {
            if (offset >= item.first && offset < item.last) {
              matched = item;
              break;
            }
          }
          if (matched === null) {
            break;
          }
          offset = matched.last;
        }
        const colspanText = attr(cell, 'colspan');
        const colspanValue = parseIntOrNull(colspanText.length > 0 ? colspanText : '1');
        if (colspanValue === null || colspanValue <= 0) {
          break;
        }
        const colspan = colspanValue;
        let dayIndex = -1;
        for (let index = 0; index < widths.length; index++) {
          if (offset >= boundaries[index] && offset < boundaries[index + 1]) {
            dayIndex = index;
            break;
          }
        }
        const last = offset + colspan;
        if (dayIndex < 0 || last > boundaries[dayIndex + 1]) {
          break;
        }
        let clash = false;
        for (const item of occupied) {
          if (offset < item.last && last > item.first) {
            clash = true;
            break;
          }
        }
        if (clash) {
          break;
        }
        const spanText = attr(cell, 'rowspan');
        const span = parseIntOrNull(spanText.length > 0 ? spanText : '1');
        if (span === null) {
          break;
        }
        const lastNode = JwUndergradBHtmlParser.endNode(node, span);
        if (lastNode === null) {
          break;
        }
        occupied.push({ first: offset, last: last, untilNode: lastNode });
        offset = last;
        if (cell.className === '11111' || isBlank(elementText(cell))) {
          continue;
        }
        const parts: string[] = [];
        for (const spanElement of selectAll(cell, 'span')) {
          parts.push(elementText(spanElement).trim().replace(/\//g, ''));
        }
        if (parts.length < 4) {
          continue;
        }
        const nameParts = parts[1].split(/[()]/);
        if (nameParts.length < 3) {
          continue;
        }
        const name = nameParts[2];
        const day = sundayFirst ? (dayIndex === 0 ? 7 : dayIndex) : dayIndex + 1;
        let parity = 0;
        if (parts[0].indexOf('单周') >= 0) {
          parity = 1;
        } else if (parts[0].indexOf('双周') >= 0) {
          parity = 2;
        }
        const rawWeeks = parts[0].replace(/每周/g, '').replace(/单周/g, '').replace(/双周/g, '');
        for (const range of JwUndergradBHtmlParser.weeks(rawWeeks)) {
          output.push(createCourse(name, parts[3], parts[2], day, node, lastNode,
            range.first, range.last, parity, '', '', 0, ''));
        }
      }
    }
    return output;
  }
}

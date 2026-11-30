import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges, schoolNodeRanges,
  parseIntOrNull, parseFloatOrNull, isBlank, substringBefore, substringBeforeLast, substringAfter,
  substringAfterLast, substringAfterOrElse, substringAfterOrEmpty, ClockPair,
  removePrefix, removeSuffix, regexFirst, regexAll, regexEntire, splitBr, elementText, ownText,
  selectAll, selectFirstOf, attr, hasAttr, elementChildren, descendantRows, descendantCells,
  closestTable, countChar, NodeRange, WeekRange
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwSchoolTableParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwSchoolTableParser.kt
 */
export class JwSchoolTableParser extends JwParser {

  override nameForDiag(): string {
    return 'JwSchoolTableParser';
  }
  private readonly protocol: string;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  override generateCourseList(): JwCourse[] {
    let parsed: JwCourseRecord[] = [];
    switch (this.protocol) {
      case 'hbut':
        parsed = this.hbut();
        break;
      case 'hnjm':
        parsed = this.hnjm();
        break;
      case 'lz':
        parsed = this.lz();
        break;
      case 'nau':
        parsed = this.nau();
        break;
      case 'nju':
        parsed = this.nju();
        break;
      case 'cqupt':
        parsed = this.cqupt();
        break;
      default:
        parsed = [];
        break;
    }
    return parsed.filter((course: JwCourseRecord): boolean => {
      if (isBlank(course.name) || course.day < 1 || course.day > 7) {
        return false;
      }
      if (course.startNode < 1 || course.endNode < course.startNode) {
        return false;
      }
      if (course.startWeek < 1 || course.startWeek > 366) {
        return false;
      }
      if (course.endWeek < course.startWeek || course.endWeek > 366) {
        return false;
      }
      if (course.type < 0 || course.type > 2) {
        return false;
      }
      for (let week = course.startWeek; week <= course.endWeek; week++) {
        if (course.type === 0 || week % 2 === course.type % 2) {
          return true;
        }
      }
      return false;
    });
  }

  private hbut(): JwCourseRecord[] {
    const document = parseHtml(this.source);
    const output: JwCourseRecord[] = [];
    const table = selectFirstOf(document, '.table-Schedule table');
    if (table !== null) {
      const rows = selectAll(table, 'tr');
      for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        if (rowIndex === 0) {
          continue;
        }
        const cells = selectAll(rows[rowIndex], 'td');
        for (let dayIndex = 0; dayIndex < cells.length; dayIndex++) {
          const parts = cells[dayIndex].html().split(/<br\s*\/?>\s*<br\s*\/?>/i);
          for (const part of parts) {
            const fields = this.lines(part).filter((line: string): boolean => !isBlank(line));
            if (fields.length < 2) {
              continue;
            }
            const last = fields[fields.length - 1].split(/\s+/);
            const weeks: string[] = [];
            for (const item of last) {
              if (item.startsWith('第') && item.endsWith('周')) {
                weeks.push(item);
              }
            }
            let room = '';
            for (const item of last) {
              if (!(item.startsWith('第') && item.endsWith('周'))) {
                room = item;
                break;
              }
            }
            for (const week of weeks) {
              for (const range of schoolWeekRanges(week, true)) {
                output.push(createCourse(fields[0], room, fields.length > 2 ? fields[1] : '',
                  dayIndex + 1, (rowIndex - 1) * 2 + 1, (rowIndex - 1) * 2 + 2,
                  range.first, range.last, range.parity, '', '', 0, ''));
              }
            }
          }
        }
      }
    }
    const weekSchedule = document.getElementById('weekSchedule');
    if (weekSchedule !== null) {
      for (const row of selectAll(weekSchedule, 'tr')) {
        const cells = selectAll(row, 'td');
        if (cells.length < 5) {
          continue;
        }
        const dayRange = elementText(cells[2]).trim().split(/[~～]/);
        if (dayRange.length < 1 || dayRange.length > 2) {
          continue;
        }
        let valid = true;
        for (const item of dayRange) {
          if (!/^(?:星期|周)[一二三四五六日天]$/.test(item.trim())) {
            valid = false;
            break;
          }
        }
        if (!valid) {
          continue;
        }
        const firstDay = this.day(dayRange[0]);
        const lastDay = this.day(dayRange[dayRange.length - 1]);
        if (firstDay < 1 || firstDay > 7 || lastDay < firstDay || lastDay > 7) {
          continue;
        }
        const nodes = schoolNodeRanges(elementText(cells[3]).trim()
          .replace(/^第/, '').replace(/节$/, '').replace(/~/g, '-').replace(/～/g, '-'));
        const weeks = schoolWeekRanges(elementText(cells[1]).trim()
          .replace(/~/g, '-').replace(/～/g, '-'), true);
        for (let weekday = firstDay; weekday <= lastDay; weekday++) {
          for (const node of nodes) {
            for (const range of weeks) {
              output.push(createCourse(
                substringBeforeLast(elementText(cells[0]), ',').trim(),
                substringAfterOrEmpty(elementText(cells[4]), '地点:').trim(),
                '', weekday, node.start, node.end,
                range.first, range.last, range.parity, '', '', 0, ''));
            }
          }
        }
      }
    }
    return output;
  }

  private hnjm(): JwCourseRecord[] {
    const document = parseHtml(this.source);
    const tables = selectAll(document, 'table');
    const output: JwCourseRecord[] = [];
    let tableIndex = 0;
    for (const header of selectAll(document, '.Sub-kcbt')) {
      const sibling = header.parent !== null ? this.nextSiblingOf(header) : null;
      if (sibling !== null && sibling.tag === 'br') {
        continue;
      }
      const weekday = this.day(elementText(header));
      // Kotlin's `tables.getOrNull(tableIndex++)` always advances the counter.
      const table = tableIndex < tables.length ? tables[tableIndex] : null;
      tableIndex++;
      if (table === null) {
        continue;
      }
      if (weekday < 1 || weekday > 7) {
        continue;
      }
      for (const row of selectAll(table, 'tr')) {
        const cells = selectAll(row, 'td');
        if (cells.length < 3) {
          continue;
        }
        const nodes = schoolNodeRanges(elementText(cells[0]).trim().replace(/节$/, ''));
        let oversized = false;
        for (const node of nodes) {
          if (node.end > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
            oversized = true;
            break;
          }
        }
        if (oversized) {
          continue;
        }
        const raw = elementText(cells[1]);
        const week = regexFirst(raw, /([0-9]+(?:-[0-9]+)?)周/);
        if (week === null) {
          continue;
        }
        const name = raw.substring(0, week.index).trim();
        let room = '';
        const roomMatch = regexFirst(raw, /[（(]([图0-9][0-9]{1,3})[）)]/);
        if (roomMatch !== null) {
          room = roomMatch[1];
        } else {
          const fallback = regexFirst(raw, /；([^】]+)】/);
          room = fallback !== null ? fallback[1].trim() : '';
        }
        for (const node of nodes) {
          const clocks: string[] = [];
          let complete = true;
          for (let index = node.start; index <= node.end; index++) {
            const clock = this.hnjmPeriod(index);
            if (clock === null) {
              complete = false;
              clocks.push('');
            } else {
              clocks.push(clock);
            }
          }
          const startTime = complete ? clocks[0].split('|')[0] : '';
          const endTime = complete ? clocks[clocks.length - 1].split('|')[1] : '';
          for (const range of schoolWeekRanges(week[1])) {
            output.push(createCourse(name, room, elementText(cells[2]).trim(), weekday,
              node.start, node.end, range.first, range.last, range.parity,
              startTime, endTime, 0, ''));
          }
        }
      }
    }
    return output;
  }

  private hnjmPeriod(index: number): string | null {
    const periods: string[] = [
      '08:10|08:55', '09:05|09:50', '10:15|11:00', '11:10|11:55',
      '14:40|15:25', '15:35|16:20', '16:40|17:25', '17:35|18:20',
      '19:00|19:45', '19:55|20:40'
    ];
    if (index < 1 || index > periods.length) {
      return null;
    }
    return periods[index - 1];
  }

  private nextSiblingOf(element: SimpleHtmlElement): SimpleHtmlElement | null {
    const parent = element.parent;
    if (parent === null) {
      return null;
    }
    const siblings = elementChildren(parent);
    const index = siblings.indexOf(element);
    if (index < 0 || index + 1 >= siblings.length) {
      return null;
    }
    return siblings[index + 1];
  }

  private lz(): JwCourseRecord[] {
    const table = parseHtml(this.source).getElementById('TableLCRoomOccupy');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(table, 'tr')) {
      const cells = selectAll(row, '.PuTongCell');
      for (let dayIndex = 0; dayIndex < cells.length; dayIndex++) {
        const cell = cells[dayIndex];
        const nodeMatch = regexEntire(cell.id, /jieci([0-9]+)day.*/);
        if (nodeMatch !== null) {
          const node = parseIntOrNull(nodeMatch[1]);
          if (node !== null) {
            const cards = selectAll(cell, 'div').filter((card: SimpleHtmlElement): boolean => {
              for (const child of elementChildren(card)) {
                if (child.tag === 'div') {
                  return false;
                }
              }
              return true;
            });
            for (const card of cards) {
              const fields = this.lines(card.html());
              if (fields.length < 5) {
                continue;
              }
              const room = substringBefore(substringAfterOrEmpty(fields[2], '教室:'), '(教室人数').trim();
              const raw = substringAfterOrEmpty(fields[4], '周次:')
                .replace(/\[([单双])(?:周)?]/g, '($1)');
              for (const range of schoolWeekRanges(raw)) {
                output.push(createCourse(fields[0], room, fields[1], dayIndex + 1, node, node,
                  range.first, range.last, range.parity, '', '', 0, ''));
              }
            }
            continue;
          }
        }
        const fields = this.lines(cell.html());
        if (fields.length < 4) {
          continue;
        }
        const timing = regexEntire(fields[3], /([^\[]+)\[([0-9,，\-]+)节]/);
        if (timing === null) {
          continue;
        }
        const rawWeeks = timing[1].replace(/,单周/g, '(单)').replace(/,双周/g, '(双)');
        for (const node of schoolNodeRanges(timing[2])) {
          for (const range of schoolWeekRanges(rawWeeks)) {
            output.push(createCourse(fields[0], fields[2], fields[1], dayIndex + 1,
              node.start, node.end, range.first, range.last, range.parity, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  private nau(): JwCourseRecord[] {
    const content = parseHtml(this.source).getElementById('content');
    if (content === null) {
      return [];
    }
    const rows = selectAll(content, 'tr');
    if (rows.length === 0) {
      return [];
    }
    const headers: string[] = [];
    for (const header of selectAll(rows[0], 'th')) {
      headers.push(elementText(header).trim());
    }
    const column = (label: string): number => {
      for (let index = 0; index < headers.length; index++) {
        if (headers[index].indexOf(label) >= 0) {
          return index;
        }
      }
      return -1;
    };
    const nameColumn = column('课程名称');
    const timingColumn = column('上课时间及地点');
    const creditColumn = column('学分');
    const teacherColumn = column('任课教师');
    if (nameColumn < 0 || timingColumn < 0 || creditColumn < 0 || teacherColumn < 0) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (let rowIndex = 1; rowIndex < rows.length; rowIndex++) {
      const cells = selectAll(rows[rowIndex], 'td');
      const needed = Math.max(nameColumn, timingColumn, creditColumn, teacherColumn);
      if (cells.length < 8 || cells.length <= needed) {
        continue;
      }
      const creditValue = parseFloatOrNull(elementText(cells[creditColumn]));
      let credit = 0;
      if (creditValue !== null && isFinite(creditValue) && creditValue >= 0) {
        credit = creditValue;
      }
      const parts = elementText(cells[timingColumn]).split('上课地点：');
      for (let partIndex = 1; partIndex < parts.length; partIndex++) {
        const fields = this.splitLimit(parts[partIndex], '上课时间：', 2);
        if (fields.length !== 2) {
          continue;
        }
        const match = regexEntire(fields[1].trim(), /(\S+)\s+\S+\s+([1-7])\s+\S+\s+([0-9,，\-]+)节/);
        if (match === null) {
          continue;
        }
        const rawWeeks = match[1].replace(/之([单双])周/g, '($1)');
        for (const node of schoolNodeRanges(match[3])) {
          for (const range of schoolWeekRanges(rawWeeks)) {
            output.push(createCourse(elementText(cells[nameColumn]).trim(), fields[0].trim(),
              elementText(cells[teacherColumn]).trim(), parseIntOrNull(match[2]) ?? 0,
              node.start, node.end, range.first, range.last, range.parity, '', '', credit, ''));
          }
        }
      }
    }
    return output;
  }

  /** Kotlin's String.split(delimiter, limit = 2). */
  private splitLimit(text: string, delimiter: string, limit: number): string[] {
    const parts: string[] = [];
    let current = '';
    let index = 0;
    while (index < text.length) {
      const found = text.indexOf(delimiter, index);
      if (found < 0) {
        current += text.substring(index);
        break;
      }
      current += text.substring(index, found);
      parts.push(current);
      current = '';
      index = found + delimiter.length;
      if (parts.length >= limit - 1) {
        current += text.substring(index);
        index = text.length;
        break;
      }
    }
    parts.push(current);
    return parts;
  }

  private nju(): JwCourseRecord[] {
    const document = parseHtml(this.source);
    const rows = selectAll(document, '#kcb_container .wut_table tbody tr');
    const trimmed = rows.slice(1);
    const periods = new Map<number, ClockPair>();
    for (const row of trimmed) {
      const label = selectFirstOf(row, 'td.mtt_bgcolor_grey[data-unit]');
      if (label === null) {
        continue;
      }
      const node = parseIntOrNull(attr(label, 'data-unit'));
      if (node === null) {
        continue;
      }
      const match = regexFirst(elementText(label), /\(([0-9]{2}:[0-9]{2})~([0-9]{2}:[0-9]{2})\)/);
      if (match === null) {
        continue;
      }
      if (this.isValidTimeRange(match[1], match[2])) {
        const pair: ClockPair = { start: match[1], end: match[2] };
        periods.set(node, pair);
      }
    }
    const output: JwCourseRecord[] = [];
    for (const row of trimmed) {
      const label = selectFirstOf(row, 'td.mtt_bgcolor_grey[data-unit]');
      if (label === null) {
        continue;
      }
      const node = parseIntOrNull(attr(label, 'data-unit'));
      if (node === null) {
        continue;
      }
      for (const card of selectAll(row, 'td[data-role=item] .mtt_arrange_item')) {
        const nameElement = selectFirstOf(card, '.mtt_item_kcmc');
        const labelText = nameElement === null ? '' :
          elementText(nameElement).replace(/^\S+\s+/, '').trim();
        const nameMatch = regexEntire(labelText, /^(.+?)(?:\s+[0-9]+班|[（(][0-9]+班[）)])$/);
        const name = nameMatch !== null ? nameMatch[1].trim() : labelText;
        const textElement = selectFirstOf(card, '.mtt_item_sksj');
        const text = textElement === null ? '' : elementText(textElement);
        const weekdayMatch = regexFirst(text, /周[一二三四五六日天]/);
        if (weekdayMatch === null) {
          continue;
        }
        const weekday = this.day(weekdayMatch[0]);
        const nodeMatch = regexFirst(text, /(?:第)?([0-9,，\-]+)节/);
        let nodes: NodeRange[] = [];
        if (nodeMatch === null) {
          nodes = [{ start: node, end: node }];
        } else {
          nodes = schoolNodeRanges(nodeMatch[1]);
        }
        let weeksText = text.replace(/周[一二三四五六日天]/g, '');
        if (nodeMatch !== null) {
          weeksText = weeksText.replace(nodeMatch[0], '');
        }
        weeksText = weeksText.trim();
        for (const nodeRange of nodes) {
          for (const range of schoolWeekRanges(weeksText)) {
            const period = periods.get(nodeRange.start);
            const startTime = period === undefined ? '' : period.start;
            const endTime = period === undefined ? '' : period.end;
            const validTime = this.isValidTimeRange(startTime, endTime);
            const roomElement = selectFirstOf(card, '.mtt_item_room');
            const teacherElement = selectFirstOf(card, '.mtt_item_jxbmc');
            output.push(createCourse(name,
              roomElement === null ? '' : elementText(roomElement).trim(),
              teacherElement === null ? '' : elementText(teacherElement).trim(),
              weekday, nodeRange.start, nodeRange.end, range.first, range.last, range.parity,
              validTime ? startTime : '', validTime ? endTime : '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  private isValidTimeRange(start: string, end: string): boolean {
    const clockTime = /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/;
    return clockTime.test(start) && clockTime.test(end) && start < end;
  }

  private cqupt(): JwCourseRecord[] {
    const panel = parseHtml(this.source).getElementById('stuPanel');
    if (panel === null) {
      return [];
    }
    const rows = selectAll(panel, 'tr[style=text-align:center]');
    // Android: mapOf(0 to 1, 1 to 3, 3 to 5, 4 to 7, 6 to 9, 7 to 11) keyed by row index.
    const starts = new Map<number, number>();
    starts.set(0, 1);
    starts.set(1, 3);
    starts.set(3, 5);
    starts.set(4, 7);
    starts.set(6, 9);
    starts.set(7, 11);
    const output: JwCourseRecord[] = [];
    for (let index = 0; index < rows.length; index++) {
      const node = starts.get(index);
      if (node === undefined) {
        continue;
      }
      const cells = selectAll(rows[index], 'td');
      for (let weekday = 0; weekday < cells.length; weekday++) {
        if (weekday < 1 || weekday > 7) {
          continue;
        }
        for (const card of selectAll(cells[weekday], 'div[zc]')) {
          const mask = attr(card, 'zc');
          if (mask.length < 1 || mask.length > 366) {
            continue;
          }
          let valid = true;
          for (let index2 = 0; index2 < mask.length; index2++) {
            if (mask[index2] !== '0' && mask[index2] !== '1') {
              valid = false;
              break;
            }
          }
          if (!valid) {
            continue;
          }
          const weeks: WeekRange[] = [];
          for (const match of regexAll(mask, /1+/)) {
            weeks.push({ first: match.index + 1, last: match.index + match[0].length, parity: 0 });
          }
          const fields = card.html().split(/(<[^>]+>)+/g)
            .map((piece: string): string => parseHtml(piece).text().trim())
            .filter((piece: string): boolean => piece.length > 0);
          if (fields.length < 2) {
            continue;
          }
          const name = substringAfterOrElse(fields[0], '-', fields[0]).trim();
          const room = substringAfterOrElse(fields[1], '地点：', '').trim();
          let creditField: string | null = null;
          for (const field of fields) {
            if (field.indexOf('学分') >= 0) {
              creditField = field;
            }
          }
          const teacher = creditField === null ? '' : substringBefore(creditField, ' ').trim();
          let credit = 0;
          if (creditField !== null) {
            const value = parseFloatOrNull(substringBefore(
              substringAfterLast(creditField, ' '), '学分'));
            if (value !== null && isFinite(value) && value >= 0) {
              credit = value;
            }
          }
          let durationText: string | null = null;
          for (const field of fields) {
            const match = regexEntire(field, /([0-9]+)节连上/);
            if (match !== null) {
              durationText = match[1];
              break;
            }
          }
          let duration = 2;
          if (durationText !== null) {
            const parsed = parseIntOrNull(durationText);
            if (parsed === null) {
              continue;
            }
            duration = parsed;
          }
          if (duration < 1) {
            continue;
          }
          for (const range of weeks) {
            output.push(createCourse(name, room, teacher, weekday, node, node + duration - 1,
              range.first, range.last, range.parity, '', '', credit, ''));
          }
        }
      }
    }
    return output;
  }

  /** Kotlin's substringAfter(delimiter, missingDelimiterValue = this). */
  private substringAfterOrElseDefault(text: string, delimiter: string): string {
    const index = text.indexOf(delimiter);
    return index < 0 ? text : text.substring(index + delimiter.length);
  }

  private lines(html: string): string[] {
    return splitBr(html);
  }

  private day(value: string): number {
    const match = regexFirst(value, /(?:星期|周)([一二三四五六日天])/);
    let token = '';
    if (match !== null) {
      token = match[1];
    } else {
      const trimmed = value.trim();
      if (trimmed.length !== 1 || '一二三四五六日天'.indexOf(trimmed) < 0) {
        return 0;
      }
      token = trimmed;
    }
    const normalized = token.replace(/天/g, '日');
    return '一二三四五六日'.indexOf(normalized) + 1;
  }
}

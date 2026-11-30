import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, distinctCourses, schoolWeekRanges, NodeRange, WeekRange, TextBridge,
  parseIntOrNull, parseFloatOrNull, isBlank, substringBefore, substringBeforeLast,
  substringAfterLast, removePrefix, removeSuffix, regexFirst, regexAll, regexEntire, splitBr,
  elementText, selectAll, selectFirstOf, attr, hasAttr, elementChildren
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwUndergradCParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwUndergradCParser.kt
 */
export class JwUndergradCParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUndergradCParser';
  }
  private readonly layout: string;
  private doc: SimpleHtmlElement | null = null;

  constructor(source: string, layout: string) {
    super(source);
    this.layout = layout;
  }

  private document(): SimpleHtmlElement {
    if (this.doc === null) {
      this.doc = parseHtml(this.source);
    }
    return this.doc;
  }

  override generateCourseList(): JwCourse[] {
    let parsed: JwCourseRecord[] = [];
    switch (this.layout) {
      case 'xhtd':
        parsed = this.xhtd();
        break;
      case 'xytc':
        parsed = this.xytc();
        break;
      case 'cidp':
        parsed = this.cidp();
        break;
      case 'sdpei':
        parsed = this.sdpei();
        break;
      case 'shu':
        parsed = this.shu();
        break;
      case 'cqu':
        parsed = this.cqu();
        break;
      case 'jmpt':
        parsed = this.jmpt();
        break;
      case 'lngd':
        parsed = this.lngd();
        break;
      case 'vatuu':
        parsed = this.vatuu();
        break;
      case 'yzzy':
        parsed = this.yzzy();
        break;
      default:
        parsed = [];
        break;
    }
    return distinctCourses(parsed);
  }

  /** Android confidence(): the structural anchor check for this layout. */
  override confidence(): number {
    const document = this.document();
    let hit = false;
    switch (this.layout) {
      case 'xhtd':
        hit = selectFirstOf(document, '#kbtable div[id]') !== null;
        break;
      case 'xytc':
        hit = document.getElementById('report_tSxsgrkbcx') !== null;
        break;
      case 'cidp':
        hit = selectFirstOf(document, '#scheduleTable .Content') !== null;
        break;
      case 'sdpei':
        hit = document.getElementById('tableMain') !== null;
        break;
      case 'shu':
        hit = selectFirstOf(document, '[name=rowclass]') !== null;
        break;
      case 'cqu':
        hit = this.source.indexOf('print-schedule-table') >= 0 &&
          selectFirstOf(document, '.item-box') !== null;
        break;
      case 'jmpt':
        hit = selectAll(document, '.admintable').length > 1;
        break;
      case 'lngd':
        hit = selectFirstOf(document,
          '#root .kbappTimetableDayColumnRoot___1DlDV, #wdkb-kb .kbappTimetableDayColumnRoot') !== null;
        break;
      case 'vatuu':
        hit = selectFirstOf(document, '.table_border') !== null;
        break;
      case 'yzzy':
        hit = selectFirstOf(document, '#timetable .kbcontent') !== null;
        break;
      default:
        hit = false;
        break;
    }
    return hit ? 100 : 0;
  }

  private slots(output: JwCourseRecord[], name: string, room: string, teacher: string, day: number,
    nodes: string, weeks: string, credit: number = 0, note: string = '', parity: number = 0): void {
    if (isBlank(name) || day < 1 || day > 7 || !isFinite(credit) || credit < 0) {
      return;
    }
    const nodeRanges = this.nodeRanges(nodes);
    const ranges = this.weekRanges(weeks);
    if (nodeRanges.length === 0 || ranges.length === 0) {
      return;
    }
    for (const range of ranges) {
      for (const node of nodeRanges) {
        if (parity !== 0 && range.parity !== 0 && parity !== range.parity) {
          continue;
        }
        const type = parity === 0 ? range.parity : parity;
        let matched = false;
        for (let week = range.first; week <= range.last; week++) {
          if (type === 0 || week % 2 === type % 2) {
            matched = true;
            break;
          }
        }
        if (!matched) {
          continue;
        }
        output.push(createCourse(name.trim(), room.trim(), teacher.trim(), day,
          node.start, node.end, range.first, range.last, type, '', '', credit, note.trim()));
      }
    }
  }

  private nodeRanges(raw: string): NodeRange[] {
    const ranges: NodeRange[] = [];
    for (const token of raw.split(/[,，]/)) {
      const match = regexEntire(token.trim(), /([0-9]+)(?:\s*-\s*([0-9]+))?/);
      if (match === null) {
        return [];
      }
      const first = parseIntOrNull(match[1]);
      if (first === null || first <= 0) {
        return [];
      }
      const lastText = match[2].length > 0 ? match[2] : match[1];
      const last = parseIntOrNull(lastText);
      if (last === null || last < first) {
        return [];
      }
      ranges.push({ start: first, end: last });
    }
    const sorted = ranges.slice().sort((left: NodeRange, right: NodeRange): number => {
      if (left.start !== right.start) {
        return left.start - right.start;
      }
      return left.end - right.end;
    });
    const result: NodeRange[] = [];
    for (const range of sorted) {
      if (result.length > 0) {
        const previous = result[result.length - 1];
        if (range.start <= previous.end + 1) {
          result[result.length - 1] = {
            start: previous.start,
            end: Math.max(previous.end, range.end)
          };
          continue;
        }
      }
      result.push({ start: range.start, end: range.end });
    }
    return result;
  }

  private weekRanges(raw: string): WeekRange[] {
    let text = raw.trim()
      .replace(/（/g, '(')
      .replace(/）/g, ')')
      .replace(/、/g, ',')
      .replace(/\\/g, ',')
      .replace(/~/g, '-')
      .replace(/～/g, '-');
    const stepped = regexEntire(text, /^(.*?)隔([①-⑳])周?$/);
    if (stepped !== null) {
      const base = schoolWeekRanges(removeSuffix(stepped[1].trim(), '周'));
      if (base.length === 0) {
        return [];
      }
      for (const range of base) {
        if (range.parity !== 0) {
          return [];
        }
      }
      const step = stepped[2].charCodeAt(0) - '①'.charCodeAt(0) + 1;
      const result: WeekRange[] = [];
      for (const range of base) {
        for (let week = range.first; week <= range.last; week += step) {
          result.push({ first: week, last: week, parity: 0 });
        }
      }
      return result;
    }
    if (text.indexOf('隔') >= 0) {
      return [];
    }
    // Parentheses around a whole week expression are formatting, not an extra time field.
    if (text.startsWith('(') && text.endsWith(')') && this.countChar(text, '(') === 1) {
      text = text.substring(1, text.length - 1);
    }
    text = text.replace(/\(([单双])\)周$/, '周($1)');
    return schoolWeekRanges(text, true);
  }

  private countChar(text: string, target: string): number {
    let count = 0;
    for (let index = 0; index < text.length; index++) {
      if (text[index] === target) {
        count++;
      }
    }
    return count;
  }

  private text(html: string): string {
    return parseHtml(html).text().trim();
  }

  private lines(html: string): string[] {
    return splitBr(html);
  }

  private day(raw: string): number {
    const value = removePrefix(removePrefix(raw.trim(), '星期'), '周');
    const numeric = parseIntOrNull(value);
    if (numeric !== null) {
      return numeric;
    }
    switch (value) {
      case '一': return 1;
      case '二': return 2;
      case '三': return 3;
      case '四': return 4;
      case '五': return 5;
      case '六': return 6;
      case '七':
      case '日':
      case '天': return 7;
      default: return 0;
    }
  }

  private xhtd(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(this.document(), '#kbtable div[id]')) {
      const coordinate = regexEntire(cell.id, /([0-9]+)-([1-7])/);
      if (coordinate === null) {
        continue;
      }
      if (selectFirstOf(cell, 'nobr') === null) {
        continue;
      }
      const blockValue = parseIntOrNull(coordinate[1]);
      if (blockValue === null || blockValue <= 0 || blockValue > 2147483647 / 2) {
        continue;
      }
      let fields = this.lines(cell.html());
      if (fields.length % 5 === 1 && isBlank(fields[fields.length - 1])) {
        fields = fields.slice(0, fields.length - 1);
      }
      if (fields.length % 5 !== 0) {
        continue;
      }
      for (let chunk = 0; chunk < fields.length; chunk += 5) {
        this.slots(output, fields[chunk], fields[chunk + 4], fields[chunk + 2],
          parseIntOrNull(coordinate[2]) ?? 0,
          `${blockValue * 2 - 1}-${blockValue * 2}`, fields[chunk + 3]);
      }
    }
    return output;
  }

  private bridge(html: string): TextBridge | null {
    const pieces = html.split(/<br\s*\/?>/i);
    if (pieces.length === 2) {
      return { first: pieces[0], second: pieces[1] };
    }
    if (pieces.length === 3) {
      if (pieces[0].length + pieces[1].length < 4) {
        return { first: pieces[0] + pieces[1], second: pieces[2] };
      }
      return { first: pieces[0], second: pieces[1] + pieces[2] };
    }
    return null;
  }

  private xytc(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(this.document(), '#report_tSxsgrkbcx td')) {
      const tokens = cell.html().split('&nbsp;');
      const entries: string[][] = [];
      if (tokens.length === 6) {
        entries.push(tokens);
      } else if (tokens.length === 7) {
        entries.push([tokens[0], tokens[1], tokens[3], tokens[4], tokens[5], tokens[6]]);
      } else if (tokens.length === 11 || tokens.length === 13) {
        const extra = tokens.length === 13 ? 1 : 0;
        const offset = 5 + extra;
        const split = this.bridge(tokens[offset]);
        if (split === null) {
          continue;
        }
        entries.push([tokens[0], tokens[1], tokens[2 + extra], tokens[3 + extra], tokens[4 + extra],
          split.first]);
        entries.push([split.second, tokens[offset + 1], tokens[offset + 2 + extra],
          tokens[offset + 3 + extra], tokens[offset + 4 + extra], tokens[offset + 5 + extra]]);
      }
      for (const entry of entries) {
        const timingLines = this.lines(entry[1]);
        let lastLine = '';
        for (const line of timingLines) {
          if (!isBlank(line)) {
            lastLine = line;
          }
        }
        this.slots(output, this.text(entry[0]), this.text(entry[4]), this.text(entry[5]),
          this.day(this.text(entry[2])), removeSuffix(this.text(entry[3]), '节'), lastLine);
      }
    }
    return output;
  }

  private spanCourse(output: JwCourseRecord[], item: SimpleHtmlElement, weekday: number,
    start: number, end: number): void {
    const nameElement = selectFirstOf(item, '.spLUName');
    const name = nameElement === null ? '' :
      removeSuffix(removePrefix(elementText(nameElement), '《'), '》');
    const building = selectFirstOf(item, '.spBuilding');
    const classroom = selectFirstOf(item, '.spClassroom');
    const teacher = selectFirstOf(item, '.spTeacherName');
    const weekInfo = selectFirstOf(item, '.spWeekInfo');
    this.slots(output, name,
      (building === null ? '' : elementText(building)) + (classroom === null ? '' : elementText(classroom)),
      teacher === null ? '' : elementText(teacher),
      weekday, `${start}-${end}`, weekInfo === null ? '' : elementText(weekInfo));
  }

  private cidp(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(this.document(), '#scheduleTable .Content')) {
      const start = parseIntOrNull(attr(cell, 'data-class'));
      if (start === null || start < 1 || start >= 2147483647) {
        continue;
      }
      const weekday = parseIntOrNull(attr(cell, 'data-week'));
      if (weekday === null) {
        continue;
      }
      for (const item of selectAll(cell, '.divOneClass')) {
        this.spanCourse(output, item, weekday, start, start + 1);
      }
    }
    return output;
  }

  private sdpei(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const table = this.document().getElementById('tableMain');
    if (table === null) {
      return output;
    }
    const occupiedUntil: number[] = [0, 0, 0, 0, 0, 0, 0];
    let node = 0;
    for (const row of selectAll(table, 'tr')) {
      const header = selectFirstOf(row, 'th');
      if (header === null || isBlank(elementText(header))) {
        continue;
      }
      node++;
      let column = 0;
      const cells = elementChildren(row).filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
      for (const cell of cells) {
        if (attr(cell, 'align').toLowerCase() === 'center') {
          continue;
        }
        while (column < 7 && occupiedUntil[column] >= node) {
          column++;
        }
        if (column >= 7) {
          break;
        }
        const rowspanText = attr(cell, 'rowspan');
        const height = parseIntOrNull(rowspanText.length > 0 ? rowspanText : '1');
        if (height === null || height <= 0 || height + node - 1 > 2147483647) {
          break;
        }
        const end = node + height - 1;
        occupiedUntil[column] = end;
        for (const item of selectAll(cell, '.divOneClass')) {
          this.spanCourse(output, item, column + 1, node, end);
        }
        column++;
      }
    }
    return output;
  }

  private shu(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const token = /([一二三四五六七日])([0-9]+-[0-9]+)/;
    for (const row of selectAll(this.document(), '[name=rowclass]')) {
      const fields: string[] = [];
      for (const child of elementChildren(row)) {
        fields.push(elementText(child).trim());
      }
      if (fields.length < 8) {
        continue;
      }
      const creditValue = parseFloatOrNull(fields[3]);
      let credit = 0;
      if (creditValue !== null && isFinite(creditValue) && creditValue >= 0) {
        credit = creditValue;
      }
      const matches = regexAll(fields[6], token);
      for (let index = 0; index < matches.length; index++) {
        const match = matches[index];
        let suffixEnd = fields[6].length;
        if (index + 1 < matches.length) {
          suffixEnd = matches[index + 1].index;
        }
        const suffix = fields[6].substring(match.index + match[0].length, suffixEnd).trim();
        const week = removeSuffix(removePrefix(suffix.replace(/（/g, '(').replace(/）/g, ')'), '('), ')');
        let prefix = 0;
        if (week.length > 0) {
          const firstChar = week.substring(0, 1);
          if (firstChar === '单') {
            prefix = 1;
          } else if (firstChar === '双') {
            prefix = 2;
          }
        }
        this.slots(output, fields[2], fields[7], fields[5], this.day(match[1]), match[2],
          prefix === 0 ? week : week.substring(1), credit, '', prefix);
      }
    }
    return output;
  }

  private cqu(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    if (this.source.indexOf('print-schedule-table') < 0) {
      return output;
    }
    for (const item of selectAll(this.document(), '.item-box')) {
      const timeElement = selectFirstOf(item, '.item-time');
      const time = timeElement === null ? '' : elementText(timeElement).trim();
      const match = regexEntire(time, /^([^\s]+周)\s+([^\s]+)节\s+(星期[一二三四五六七日天1-7])$/);
      if (match === null) {
        continue;
      }
      const nameElement = selectFirstOf(item, '.item-name');
      const locationElement = selectFirstOf(item, '.item-location');
      const instructorElement = selectFirstOf(item, '.item-instr');
      this.slots(output,
        nameElement === null ? '' : substringBeforeLast(elementText(nameElement), '['),
        locationElement === null ? '' : elementText(locationElement),
        instructorElement === null ? '' : substringBefore(elementText(instructorElement), '-'),
        this.day(match[3]), match[2], match[1]);
    }
    return output;
  }

  private jmpt(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const tables = selectAll(this.document(), '.admintable');
    if (tables.length < 2) {
      return output;
    }
    const table = tables[1];
    let carriedDay = 0;
    let remaining = 0;
    for (const row of selectAll(table, 'tr')) {
      const cells = elementChildren(row).filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
      if (cells.length === 0) {
        continue;
      }
      let offset = 0;
      if (hasAttr(cells[0], 'rowspan')) {
        carriedDay = this.day(elementText(cells[0]));
        const value = parseIntOrNull(attr(cells[0], 'rowspan'));
        remaining = value !== null && value > 0 ? value : 0;
        offset = 1;
      } else {
        offset = 0;
      }
      if (remaining <= 0 || cells.length < offset + 9) {
        carriedDay = 0;
        remaining = 0;
        continue;
      }
      remaining--;
      const fields: string[] = [];
      for (let index = offset; index < cells.length; index++) {
        fields.push(elementText(cells[index]).trim());
      }
      const instruction = fields[8];
      let parity = 0;
      if (instruction.indexOf('双') >= 0) {
        parity = instruction.indexOf('不') >= 0 ? 1 : 2;
      } else if (instruction.indexOf('单') >= 0) {
        parity = instruction.indexOf('不') >= 0 ? 2 : 1;
      }
      this.slots(output, fields[3], fields[6], fields[5], carriedDay,
        `${fields[1]}-${fields[2]}`, fields[0], 0, fields[7], parity);
    }
    return output;
  }

  private lngd(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const document = this.document();
    const modern = document.getElementById('root') !== null;
    const columns = modern
      ? selectAll(document, '#root .kbappTimetableDayColumnRoot___1DlDV')
      : selectAll(document, '#wdkb-kb .kbappTimetableContentContainer .kbappTimetableDayColumnRoot');
    for (let columnIndex = 0; columnIndex < columns.length; columnIndex++) {
      if (columnIndex >= 7) {
        break;
      }
      const column = columns[columnIndex];
      const courses = modern
        ? selectAll(column, '.kbappTimetableCourseRenderCourseItem___MgPtp')
        : selectAll(column, '.kbappTimetableCourseRenderCourseItemContainer');
      for (const item of courses) {
        const details = modern
          ? selectAll(item, '.kbappTimetableCourseRenderCourseItemInfoText___2Zmwu')
          : selectAll(item, '.kbappTimetableCourseRenderCourseItemInfoText');
        let title = '';
        if (modern) {
          const titleElement = selectFirstOf(item, '.title___3o2RH');
          title = titleElement === null ? '' : elementText(titleElement);
        } else {
          title = details.length > 0 ? elementText(details[0]) : '';
        }
        let titleMatch = regexEntire(title, /^(.+?)\s+([0-9]+(?:\.[0-9]+)?)\s*学分?$/);
        if (titleMatch === null) {
          titleMatch = regexEntire(title, /^(.+?)\s+([0-9]+(?:\.[0-9]+)?)$/);
        }
        if (titleMatch === null) {
          continue;
        }
        const credit = parseFloatOrNull(titleMatch[2]);
        if (credit === null) {
          continue;
        }
        const detailList = modern ? details : details.slice(1);
        for (const detail of detailList) {
          const content = elementText(detail);
          const node = regexFirst(content, /第([0-9]+)节-第([0-9]+)节/);
          if (node === null) {
            continue;
          }
          const weekParts: string[] = [];
          for (const match of regexAll(content, /[0-9]+(?:-+[0-9]+)?周/)) {
            weekParts.push(match[0].replace(/-+/g, '-'));
          }
          const week = weekParts.join(',');
          const teacherMatch = regexFirst(content, /周([一-龥]+)/);
          const teacher = teacherMatch === null ? '' : teacherMatch[1];
          const fields = content.trim().split(/\s+/);
          const room = fields.length > 2 ? fields[fields.length - 1] : '';
          this.slots(output, titleMatch[1], room, teacher, columnIndex + 1,
            `${node[1]}-${node[2]}`, week, credit);
        }
      }
    }
    return output;
  }

  private vatuu(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const table = selectFirstOf(this.document(), '.table_border');
    if (table === null) {
      return output;
    }
    if (table.id === 'table3') {
      return output;
    }
    const rows = selectAll(table, 'tr');
    if (rows.length === 0) {
      return output;
    }
    const headerCells = selectAll(rows[0], 'td');
    let start = -1;
    for (let index = 0; index < headerCells.length; index++) {
      if (elementText(headerCells[index]).indexOf('星期一') >= 0) {
        start = index;
        break;
      }
    }
    if (start < 0) {
      return output;
    }
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      if (rowIndex < 1) {
        continue;
      }
      const cells = elementChildren(rows[rowIndex]).filter(
        (child: SimpleHtmlElement): boolean => child.tag === 'td');
      for (let column = 0; column < cells.length; column++) {
        const weekday = column - start + 1;
        if (weekday < 1 || weekday > 7) {
          continue;
        }
        const fields = this.lines(cells[column].html().replace(/&nbsp;/g, '<br>'));
        for (let index = 0; index + 3 < fields.length; index++) {
          const nameTeacher = regexEntire(fields[index], /^(.*)[（(]([^()（）]*)[）)]$/);
          if (nameTeacher === null) {
            continue;
          }
          this.slots(output, nameTeacher[1], fields[index + 2], nameTeacher[2], weekday,
            `${rowIndex}`, fields[index + 1]);
        }
      }
    }
    return output;
  }

  private yzzy(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const rows = selectAll(this.document(), '#timetable tr');
    for (let node = 0; node < rows.length; node++) {
      if (node < 1 || node > 13) {
        continue;
      }
      const cells = elementChildren(rows[node]).filter(
        (child: SimpleHtmlElement): boolean => child.tag === 'td');
      for (let column = 0; column < cells.length; column++) {
        for (const item of selectAll(cells[column], '.kbcontent')) {
          let name = '';
          for (const font of selectAll(item, 'font')) {
            if (attr(font, 'onmouseover').replace(/;$/, '') === 'kbtc(this)') {
              name = elementText(font);
              break;
            }
          }
          const weekElement = selectFirstOf(item, 'font[title=周次(节次)]');
          const raw = weekElement === null ? '' : elementText(weekElement);
          const weekMatch = regexEntire(raw, /^([^()]+)\(周\)(?:.*)$/);
          if (weekMatch === null) {
            continue;
          }
          const roomElement = selectFirstOf(item, 'font[title=教室]');
          const teacherElement = selectFirstOf(item, 'font[title=教师]');
          this.slots(output, name,
            roomElement === null ? '' : elementText(roomElement),
            teacherElement === null ? '' : elementText(teacherElement),
            column + 1, `${node}`, weekMatch[1]);
        }
      }
    }
    return output;
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, distinctCourses, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges,
  findScriptJsonLiterals, parseIntOrNull, parseFloatOrNull, isBlank, substringBefore,
  substringAfter, substringAfterLast, removePrefix, removeSuffix, regexFirst, regexAll, regexEntire, substringAfterLastOrEmpty,
  splitBr, elementText, ownText, selectAll, selectFirstOf, attr, elementChildren, OccupiedSpan, NodeRange, WeekRange
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwDeclaredJinZhiParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwDeclaredJinZhiParser.kt
 *
 * The Android file delegates to WakeUpCompat (JwWakeUpCompatParsers.kt). The
 * required WakeUpCompat entry points are reproduced below so this parser keeps
 * the same behaviour without touching any other file.
 */
export class JwDeclaredJinZhiParser extends JwParser {

  override nameForDiag(): string {
    return 'JwDeclaredJinZhiParser';
  }
  private readonly protocol: string;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  override generateCourseList(): JwCourse[] {
    switch (this.protocol) {
      case 'jz_1':
        return this.parseJzHtml(this.source);
      case 'jz_x':
        return this.parseJzX(this.source);
      case 'wist':
        return this.parseJzWist(this.source);
      case 'xmu':
        return this.parseJzXmu(this.source);
      case 'swjtu_post':
        return this.parseJzNativeChain(this.source);
      default:
        return [];
    }
  }

  // Android JwDeclaredJinZhiParser overrides neither confidence() nor matchedFeatures(),
  // so both keep the JwParser base defaults (confidence 0, no features).

  // ─── WakeUp 6.6.2 CourseFormTable: gutters do not consume days; rowspan reserves them. ──

  private parseJzHtml(source: string): JwCourse[] {
    const doc = parseHtml(source);
    let table = doc.getElementById('1');
    if (table === null) {
      table = selectFirstOf(doc, '.CourseFormTable, #CourseFormTable');
    }
    if (table === null) {
      return [];
    }
    const occupiedUntil: number[] = [0, 0, 0, 0, 0, 0, 0];
    const output: JwCourseRecord[] = [];
    const rows = selectAll(table, 'tr');
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      let dayIndex = 0;
      const cells = elementChildren(rows[rowIndex]).filter(
        (child: SimpleHtmlElement): boolean => child.tag === 'td');
      for (const td of cells) {
        if (attr(td, 'style').toLowerCase().indexOf('center') >= 0 ||
          this.hasClass(td, 'firstHiddenTd')) {
          continue;
        }
        if (this.hasClass(td, 'NotFixCourseTableTd') || this.hasClass(td, 'commentAlign')) {
          return output;
        }
        while (dayIndex < 7 && occupiedUntil[dayIndex] > rowIndex) {
          dayIndex++;
        }
        if (dayIndex >= 7) {
          break;
        }
        const day = dayIndex + 1;
        const rowspan = parseIntOrNull(attr(td, 'rowspan'));
        occupiedUntil[dayIndex] = rowIndex + Math.max(rowspan === null ? 1 : rowspan, 1);
        dayIndex++;
        if (isBlank(elementText(td))) {
          continue;
        }
        const html = td.html().replace(/&nbsp;\s*<br\s*\/?>|<br\s*\/?>\s*&nbsp;/gi, '<br>');
        for (const chunk of html.split(/<hr\b[^>]*>/i)) {
          // Keep interior empty fields: a blank teacher must not shift the room.
          const fields = this.splitFields(chunk);
          if (fields.length < 5) {
            continue;
          }
          const name = substringBefore(fields[0], '[').trim();
          if (name.length === 0) {
            continue;
          }
          let weekIndex = 2;
          if (fields.length > 1 && this.isDigit(fields[1].substring(0, 1))) {
            weekIndex = 1;
          }
          let nodeIndex = -1;
          for (let index = 2; index <= 3; index++) {
            if (index < fields.length && fields[index].indexOf('节') >= 0) {
              nodeIndex = index;
              break;
            }
          }
          if (nodeIndex < 0) {
            continue;
          }
          const nodes = regexFirst(fields[nodeIndex], /第\s*(\d+)(?:\s*[-~至]\s*(\d+))?\s*节/);
          if (nodes === null) {
            continue;
          }
          const fromNode = parseIntOrNull(nodes[1]);
          if (fromNode === null) {
            continue;
          }
          const toNode = nodes[2].length > 0 ? parseIntOrNull(nodes[2]) : fromNode;
          if (toNode === null) {
            continue;
          }
          if (fromNode < 1 || toNode < fromNode) {
            continue;
          }
          let teacherIndex = -1;
          for (let index = 1; index <= 3; index++) {
            if (index !== weekIndex && index !== nodeIndex) {
              teacherIndex = index;
              break;
            }
          }
          if (teacherIndex < 0) {
            continue;
          }
          const note = substringAfter(fields[nodeIndex], ')').replace(/^\(/, '').replace(/\)$/, '').trim();
          for (const range of this.parseWeekTokens(fields[weekIndex])) {
            if (range.first > 0 && range.last >= range.first) {
              output.push(createCourse(name, fields[4], fields[teacherIndex], day,
                fromNode, toNode, range.first, range.last, range.parity, '', '', 0, note));
            }
          }
        }
      }
    }
    return output;
  }

  /** Splits a cell chunk on <br> or non-breaking spaces, keeping interior blanks. */
  private splitFields(chunk: string): string[] {
    const parts = chunk.split(/<br\s*\/?>|&nbsp;| /i);
    const result: string[] = [];
    for (const part of parts) {
      result.push(parseHtml(part).text().trim());
    }
    while (result.length > 0 && isBlank(result[0])) {
      result.shift();
    }
    while (result.length > 0 && isBlank(result[result.length - 1])) {
      result.pop();
    }
    return result;
  }

  private hasClass(element: SimpleHtmlElement, className: string): boolean {
    return element.className.split(/\s+/).indexOf(className) >= 0;
  }

  private isDigit(ch: string): boolean {
    return ch.length > 0 && ch >= '0' && ch <= '9';
  }

  // ─── WakeUp 6.6.2 jz.OooOO0: data-week is the weekday, not the teaching week. ──

  private parseJzX(source: string): JwCourse[] {
    const table = selectFirstOf(parseHtml(source), '.wut_tablex');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(table, 'td[data-role][data-week]')) {
      const day = parseIntOrNull(attr(cell, 'data-week'));
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      for (const block of elementChildren(cell)) {
        const children = elementChildren(block);
        if (children.length < 3) {
          continue;
        }
        const name = substringBefore(substringAfter(elementText(children[1]), '《'), '》').trim();
        const fields = children[2].html().split(/&nbsp;| /);
        const shift = fields.length > 3 && fields[3].indexOf('节') >= 0 ? 0 : 1;
        if (fields.length < 5 - shift || name.length === 0) {
          continue;
        }
        const nodes = this.parseJzNodes(this.stripMarkup(fields[3 - shift]));
        if (nodes === null) {
          continue;
        }
        const teacher = this.stripMarkup(fields[1 - shift]);
        const roomParts: string[] = [];
        for (let index = 4 - shift; index < fields.length; index++) {
          roomParts.push(fields[index]);
        }
        const room = this.stripMarkup(roomParts.join(''));
        for (const range of this.parseWeekTokens(this.stripMarkup(fields[2 - shift]))) {
          if (range.first > 0 && range.last >= range.first) {
            output.push(createCourse(name, room, teacher, day, nodes.start, nodes.end,
              range.first, range.last, range.parity, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  // ─── WakeUp 6.6.2 jz.OooOO0O: repeated name, teacher, explicit arrangement lines. ──

  private parseJzXTable(source: string): JwCourse[] {
    const table = selectFirstOf(parseHtml(source), '.x-table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const block of selectAll(table, 'div')) {
      let hasDivChild = false;
      for (const child of elementChildren(block)) {
        if (child.tag === 'div') {
          hasDivChild = true;
          break;
        }
      }
      if (hasDivChild) {
        continue;
      }
      const fields = splitBr(block.html()).map((value: string): string => this.stripMarkup(value));
      for (let i = 0; i < Math.max(0, fields.length - 2); i++) {
        if (i !== 0 && !fields[i].startsWith(',')) {
          continue;
        }
        const name = substringBefore(substringAfter(fields[i], ','), '[').trim();
        const arrangement: string[] = [];
        for (const piece of fields[i + 2].split('，')) {
          arrangement.push(piece.trim());
        }
        if (name.length === 0 || arrangement.length < 4) {
          continue;
        }
        const day = this.extractDay(arrangement[1]);
        if (day === null) {
          continue;
        }
        const nodes = this.parseJzNodes(arrangement[2]);
        if (nodes === null) {
          continue;
        }
        for (const range of this.parseWeekTokens(arrangement[0])) {
          if (range.first > 0 && range.last >= range.first) {
            output.push(createCourse(name, arrangement[arrangement.length - 1], fields[i + 1],
              day, nodes.start, nodes.end, range.first, range.last, range.parity, '', '', 0, ''));
          }
        }
      }
    }
    return distinctCourses(output);
  }

  private parseJzNodes(text: string): NodeRange | null {
    const match = regexEntire(text.trim(),
      /第?\s*([0-9一二三四五六七八九十]+)\s*节?(?:\s*[-~至]\s*第?\s*([0-9一二三四五六七八九十]+)\s*节?)?/);
    if (match === null) {
      return null;
    }
    const first = this.jzNumber(match[1]);
    if (first === null) {
      return null;
    }
    const last = match[2].length === 0 ? first : this.jzNumber(match[2]);
    if (last === null) {
      return null;
    }
    if (first <= 0 || last < first) {
      return null;
    }
    return { start: first, end: last };
  }

  private jzNumber(value: string): number | null {
    const numeric = parseIntOrNull(value);
    if (numeric !== null) {
      return numeric;
    }
    const digits = new Map<string, number>();
    digits.set('一', 1);
    digits.set('二', 2);
    digits.set('三', 3);
    digits.set('四', 4);
    digits.set('五', 5);
    digits.set('六', 6);
    digits.set('七', 7);
    digits.set('八', 8);
    digits.set('九', 9);
    if (value === '十') {
      return 10;
    }
    if (value === '二十') {
      return 20;
    }
    if (value.startsWith('十')) {
      const rest = digits.get(value.substring(1));
      return rest === undefined ? null : rest + 10;
    }
    const single = digits.get(value);
    return single === undefined ? null : single;
  }

  // ─── WIST uses explicit item coordinates and has two named noon periods. ──

  private parseJzWist(source: string): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const numericNodes = /^(中?[1-9]\d?)(-(中?[1-9]\d?))?$/;
    const node = (value: string): number | null => {
      if (value === '中1') {
        return 5;
      }
      if (value === '中2') {
        return 6;
      }
      return parseIntOrNull(value);
    };
    for (const cell of selectAll(parseHtml(source), 'td[data-role=item]')) {
      const day = parseIntOrNull(attr(cell, 'data-week'));
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      for (const item of selectAll(cell, 'div.mtt_arrange_item')) {
        const nameElement = selectFirstOf(item, '.mtt_item_kcmc');
        const name = nameElement === null ? '' : ownText(nameElement).trim();
        if (name.length === 0) {
          continue;
        }
        const teacherElement = selectFirstOf(item, '.mtt_item_jxbmc');
        const teacher = teacherElement === null ? '' : elementText(teacherElement).trim();
        const roomElement = selectFirstOf(item, '.mtt_item_room');
        if (roomElement === null) {
          continue;
        }
        const fields: string[] = [];
        for (const piece of elementText(roomElement).split(/[,，]/)) {
          fields.push(piece.trim());
        }
        const explicitStart = parseIntOrNull(attr(cell, 'data-begin-unit'));
        const explicitEnd = parseIntOrNull(attr(cell, 'data-end-unit'));
        let start = 0;
        let end = 0;
        if (explicitStart !== null && explicitEnd !== null) {
          start = explicitStart;
          end = explicitEnd;
        } else {
          let token = '';
          for (const field of fields) {
            if (regexEntire(field, numericNodes) !== null) {
              token = field;
              break;
            }
          }
          if (token.length === 0) {
            continue;
          }
          const bounds = token.split('-');
          const first = node(bounds[0]);
          if (first === null) {
            continue;
          }
          const last = node(bounds[bounds.length - 1]);
          if (last === null) {
            continue;
          }
          start = first;
          end = last;
        }
        if (start < 1 || end < start) {
          continue;
        }
        const rooms: string[] = [];
        for (const field of fields) {
          if (field.indexOf('周') < 0 && regexEntire(field, numericNodes) === null) {
            rooms.push(field);
          }
        }
        let room = '';
        for (const candidate of rooms) {
          if (/实验室|教室|机房/.test(candidate)) {
            room = candidate;
            break;
          }
        }
        if (room.length === 0 && rooms.length > 0) {
          room = rooms[0];
        }
        const weekFields: string[] = [];
        for (const field of fields) {
          if (field.indexOf('周') >= 0) {
            weekFields.push(field);
          }
        }
        const weeks: number[] = [];
        for (const range of schoolWeekRanges(weekFields.join(','))) {
          if (range.first < 1 || range.last < range.first) {
            continue;
          }
          for (let week = range.first; week <= range.last; week++) {
            if (range.parity === 0 || week % 2 === range.parity % 2) {
              if (weeks.indexOf(week) < 0) {
                weeks.push(week);
              }
            }
          }
        }
        weeks.sort((left: number, right: number): number => left - right);
        for (const week of weeks) {
          output.push(createCourse(name, room, teacher, day, start, end, week, week,
            0, '', '', 0, ''));
        }
      }
    }
    return distinctCourses(this.mergeAdjacentJzNodes(output));
  }

  private mergeAdjacentJzNodes(courses: JwCourseRecord[]): JwCourseRecord[] {
    const groups = new Map<string, JwCourseRecord[]>();
    for (const course of courses) {
      const key = [
        course.name, course.room, course.teacher, course.day, 0, 0,
        course.startWeek, course.endWeek, course.type, course.startTime, course.endTime,
        course.credit, course.note
      ].join('');
      const existing = groups.get(key) ?? [];
      existing.push(course);
      groups.set(key, existing);
    }
    const result: JwCourseRecord[] = [];
    for (const group of groups.values()) {
      const sorted = group.slice().sort((left: JwCourseRecord, right: JwCourseRecord): number =>
        left.startNode - right.startNode);
      let current: JwCourseRecord | null = null;
      for (const course of sorted) {
        if (current !== null) {
          const previous: JwCourseRecord = current;
          if (course.startNode <= previous.endNode + 1) {
            const merged: JwCourseRecord = {
              name: previous.name, room: previous.room, teacher: previous.teacher, day: previous.day,
              startNode: previous.startNode, endNode: Math.max(previous.endNode, course.endNode),
              startWeek: previous.startWeek, endWeek: previous.endWeek, type: previous.type,
              startTime: previous.startTime, endTime: previous.endTime, credit: previous.credit,
              note: previous.note
            };
            current = merged;
            continue;
          }
          result.push(previous);
        }
        current = course;
      }
      if (current !== null) {
        result.push(current);
      }
    }
    return result;
  }

  // ─── jz.OooO0o has two branches reversed in JADX output; field order follows its DEX. ──

  private parseJzPost(source: string): JwCourse[] {
    let table = selectFirstOf(parseHtml(source), '[id^=jsTbl_], table.MsoNormalTable.mtt_table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(table, 'td[xq][jc]')) {
      if (/display\s*:\s*none/i.test(attr(cell, 'style'))) {
        continue;
      }
      const day = parseIntOrNull(attr(cell, 'xq').trim());
      if (day === null) {
        continue;
      }
      const node = parseIntOrNull(attr(cell, 'jc').trim());
      if (node === null) {
        continue;
      }
      const spanValue = parseIntOrNull(attr(cell, 'rowspan').trim());
      const span = spanValue === null ? 1 : spanValue;
      if (day < 1 || day > 7 || node < 1 || span < 1) {
        continue;
      }
      for (const item of selectAll(cell, '.arrage')) {
        const rawFields: string[] = [];
        for (const child of elementChildren(item)) {
          rawFields.push(elementText(child).trim());
        }
        let fields = rawFields;
        const first = rawFields.length > 0 ? rawFields[0] : '';
        if (first === '' || first === '本' || first === '研' || first === '本研') {
          fields = rawFields.slice(1);
        }
        if (fields.length < 3) {
          continue;
        }
        const name = substringBefore(fields[1], '(').trim();
        if (name.length === 0) {
          continue;
        }
        const mode = fields.length > 3 ? fields[3] : '';
        let teacher = '';
        let room = '';
        if (mode === '面授讲课') {
          teacher = substringBefore(substringAfterLastOrEmpty(fields[0], '('), ')');
          room = fields[2];
        } else {
          teacher = fields[2];
          room = mode;
        }
        const weekTokens: string[] = [];
        for (const token of fields[0].split(/[,，、\\]/)) {
          let parity = '';
          if (token.indexOf('单') >= 0) {
            parity = '单';
          } else if (token.indexOf('双') >= 0) {
            parity = '双';
          }
          weekTokens.push(substringBefore(token, '(').replace(/研/g, '') + parity);
        }
        for (const range of this.parseWeekTokens(weekTokens.join(','))) {
          if (range.first > 0 && range.last >= range.first) {
            output.push(createCourse(name, room, teacher, day, node, node + span - 1,
              range.first, range.last, range.parity, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  // ─── XMU embeds an ordinary JSON array; SKZC has no leading week-zero sentinel. ──

  private parseJzXmu(source: string): JwCourse[] {
    const rows = this.xmuRows(source);
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of rows) {
      if (row === null || typeof row !== 'object' || Array.isArray(row)) {
        continue;
      }
      const record = row as Record<string, Object>;
      const name = this.optString(record, 'KCM');
      const day = this.optInt(record, 'SKXQ');
      if (day === null) {
        continue;
      }
      const fromNode = this.optInt(record, 'KSJC');
      if (fromNode === null) {
        continue;
      }
      const toNode = this.optInt(record, 'JSJC');
      if (toNode === null) {
        continue;
      }
      if (name.length === 0 || day < 1 || day > 7 || fromNode < 1 || toNode < fromNode) {
        continue;
      }
      let room = this.optString(record, 'SKDD');
      if (room.length === 0) {
        room = this.optString(record, 'YPSJDD');
      }
      const bitmap = this.optString(record, 'SKZC');
      let invalid = false;
      for (let index = 0; index < bitmap.length; index++) {
        if (bitmap[index] !== '0' && bitmap[index] !== '1') {
          invalid = true;
          break;
        }
      }
      if (invalid) {
        continue;
      }
      const teacher = this.optString(record, 'SKJS');
      for (let index = 0; index < bitmap.length; index++) {
        if (bitmap[index] === '1') {
          output.push(createCourse(name, room, teacher, day, fromNode, toNode, index + 1, index + 1,
            0, '', '', 0, ''));
        }
      }
    }
    return output;
  }

  private xmuRows(source: string): Object[] | null {
    for (const literal of findScriptJsonLiterals(source)) {
      if (!Array.isArray(literal.value)) {
        continue;
      }
      const array = literal.value as Object[];
      let matched = false;
      for (const item of array) {
        if (item === null || typeof item !== 'object' || Array.isArray(item)) {
          continue;
        }
        const record = item as Record<string, Object>;
        const keys: string[] = ['KCM', 'SKXQ', 'KSJC', 'JSJC', 'SKZC'];
        let complete = true;
        for (const key of keys) {
          if (record[key] === undefined) {
            complete = false;
            break;
          }
        }
        if (complete) {
          matched = true;
          break;
        }
      }
      if (matched) {
        return array;
      }
    }
    return null;
  }

  // ─── Native chain: isolate failures and stop at the first nonempty schedule. ──

  private parseJzNativeChain(source: string): JwCourse[] {
    const attempts: (() => JwCourse[])[] = [
      (): JwCourse[] => this.parseJzHtml(source),
      (): JwCourse[] => this.parseJzMtt(source),
      (): JwCourse[] => this.parseJzWist(source),
      (): JwCourse[] => this.parseJzX(source),
      (): JwCourse[] => this.parseJzPost(source),
      (): JwCourse[] => this.parseJzXTable(source),
      (): JwCourse[] => this.parseJzXmu(source)
    ];
    for (const attempt of attempts) {
      try {
        const result = attempt();
        if (result.length > 0) {
          return result;
        }
      } catch (error) {
        console.error('JwDeclaredJinZhiParser: native chain step failed', error);
      }
    }
    return [];
  }

  /** Shared item classes do not make these layouts additive schedules. */
  private parseJzMtt(source: string): JwCourse[] {
    const table = selectFirstOf(parseHtml(source.replace(/divclass=/g, 'div class=')), '.wut_table');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(table, 'td')) {
      for (const item of selectAll(cell, '.mtt_arrange_item')) {
        const nameElement = selectFirstOf(item, '.mtt_item_kcmc');
        if (nameElement === null) {
          continue;
        }
        const heading: string[] = [];
        for (const piece of nameElement.html().split(/&nbsp;| /)) {
          heading.push(this.stripMarkup(piece));
        }
        let headingWeeks: string | null = null;
        for (const piece of heading) {
          if (/\d周/.test(piece)) {
            headingWeeks = piece;
            break;
          }
        }
        const roomElement = selectFirstOf(item, '.mtt_item_room');
        if (roomElement === null) {
          continue;
        }
        const roomText = elementText(roomElement).trim();
        const spaceLayout = roomText.indexOf(',') < 0 && headingWeeks === null;
        if (headingWeeks !== null && !spaceLayout) {
          // The XJTU layout has a week heading; the comma layout must not claim it.
        }
        const arrangement = spaceLayout ? roomText.split(/\s+/) : roomText.split(',');
        const fields: string[] = [];
        for (const piece of arrangement) {
          fields.push(piece.trim());
        }
        let dayIndex = -1;
        for (let index = 0; index < fields.length; index++) {
          if (fields[index].startsWith('星期')) {
            dayIndex = index;
            break;
          }
        }
        const explicitDay = parseIntOrNull(attr(cell, 'data-week'));
        let day = explicitDay;
        if (day === null) {
          if (dayIndex < 0) {
            continue;
          }
          day = this.extractDay(fields[dayIndex]);
          if (day === null) {
            continue;
          }
        }
        let nodeIndex = -1;
        for (let index = 0; index < fields.length; index++) {
          if (fields[index].indexOf('节') >= 0 && this.parseJzNodes(fields[index]) !== null) {
            nodeIndex = index;
            break;
          }
        }
        let start = 0;
        let end = 0;
        if (nodeIndex >= 0) {
          const nodes = this.parseJzNodes(fields[nodeIndex]);
          if (nodes === null) {
            continue;
          }
          start = nodes.start;
          end = nodes.end;
        } else {
          const from = parseIntOrNull(attr(cell, 'data-begin-unit'));
          const to = parseIntOrNull(attr(cell, 'data-end-unit'));
          if (from === null || to === null || from <= 0 || to < from) {
            continue;
          }
          start = from;
          end = to;
        }
        if (day < 1 || day > 7) {
          continue;
        }
        const own = ownText(nameElement).trim();
        let name = '';
        if (headingWeeks !== null) {
          name = substringAfter(fields[0], ' ').trim();
        } else if (/^\[\d+]$/.test(own)) {
          const children = elementChildren(nameElement);
          name = children.length > 0 ? elementText(children[0]) : '';
        } else {
          name = own.replace(/^\[\d+]\s*/, '');
        }
        const creditMatch = spaceLayout ? regexFirst(name, /\(([0-9.]+)学分\)/) : null;
        let credit = 0;
        if (creditMatch !== null) {
          const value = parseFloatOrNull(creditMatch[1]);
          if (value !== null && isFinite(value)) {
            credit = value;
          }
          name = (name.substring(0, creditMatch.index) + name.substring(creditMatch.index + creditMatch[0].length)).trim();
        }
        if (name.length === 0) {
          continue;
        }
        let teacher = '';
        if (headingWeeks !== null) {
          teacher = substringBefore(heading[heading.length - 1], '[').trim();
        } else {
          const jxbmc = selectAll(item, '.mtt_item_jxbmc');
          const parts: string[] = [];
          for (const element of jxbmc) {
            parts.push(elementText(element).trim());
          }
          teacher = parts.join('');
        }
        const weekEnd = dayIndex >= 0 ? dayIndex : nodeIndex;
        let weeks = '';
        if (headingWeeks !== null) {
          weeks = headingWeeks;
        } else if (spaceLayout) {
          weeks = fields.slice(1, fields.length - 1).join(',');
        } else if (weekEnd > 0) {
          weeks = fields.slice(0, weekEnd).join(',');
        } else if (dayIndex < 0 && nodeIndex < 0) {
          weeks = fields.slice(0, fields.length - 1).join(',');
        } else {
          continue;
        }
        let room = '';
        if (spaceLayout) {
          room = fields[0];
        } else if (dayIndex >= 0 && fields.length - dayIndex > 3) {
          room = fields[fields.length - 2];
        } else {
          room = fields[fields.length - 1];
        }
        for (const range of this.parseMttWeeks(weeks)) {
          if (range.first > 0 && range.last >= range.first) {
            output.push(createCourse(name, room, teacher, day, start, end,
              range.first, range.last, range.parity, '', '', credit, ''));
          }
        }
      }
    }
    return output;
  }

  private parseMttWeeks(value: string): WeekRange[] {
    const result: WeekRange[] = [];
    for (const raw of value.split(/[,，]/)) {
      const token = raw.trim().replace(/（/g, '(').replace(/）/g, ')');
      const match = regexEntire(token, /^第?([0-9]+)(?:-([0-9]+))?([单双])?周?(?:\(([单双])周?\))?$/);
      if (match === null) {
        return [];
      }
      const first = parseIntOrNull(match[1]);
      if (first === null) {
        return [];
      }
      const lastText = match[2].length > 0 ? match[2] : match[1];
      const last = parseIntOrNull(lastText);
      if (last === null) {
        return [];
      }
      if (first < 1 || last < first) {
        return [];
      }
      const markers: string[] = [];
      for (const marker of [match[3], match[4]]) {
        if (marker.length > 0 && markers.indexOf(marker) < 0) {
          markers.push(marker);
        }
      }
      if (markers.length > 1) {
        return [];
      }
      const parity = markers.length === 0 ? 0 : (markers[0] === '单' ? 1 : (markers[0] === '双' ? 2 : 0));
      result.push({ first: first, last: last, parity: parity });
    }
    return result;
  }

  // ─── shared helpers ──────────────────────────────────────────────────────

  private parseWeekTokens(value: string): WeekRange[] {
    if (isBlank(value)) {
      return [];
    }
    const result: WeekRange[] = [];
    for (const raw of value.replace(/周/g, '').split(/[,，;；]/)) {
      const token = raw.trim();
      if (token.length === 0) {
        continue;
      }
      let type = 0;
      if (token.indexOf('单') >= 0) {
        type = 1;
      } else if (token.indexOf('双') >= 0) {
        type = 2;
      }
      const numbers: number[] = [];
      for (const match of regexAll(token, /[0-9]+/)) {
        const value2 = parseIntOrNull(match[0]);
        if (value2 !== null) {
          numbers.push(value2);
        }
      }
      if (numbers.length === 0) {
        continue;
      }
      result.push({
        first: numbers[0],
        last: numbers.length > 1 ? numbers[1] : numbers[0],
        parity: type
      });
    }
    return result;
  }

  private stripMarkup(value: string): string {
    return parseHtml(value).text().trim();
  }

  private extractDay(text: string): number | null {
    const match = regexFirst(text, /(?:星期|周)\s*([一二三四五六日天1-7])/);
    if (match === null) {
      return null;
    }
    switch (match[1]) {
      case '一': return 1;
      case '二': return 2;
      case '三': return 3;
      case '四': return 4;
      case '五': return 5;
      case '六': return 6;
      case '日':
      case '天': return 7;
      default: return parseIntOrNull(match[1]);
    }
  }

  private optString(record: Record<string, Object>, key: string): string {
    const value = record[key];
    if (value === undefined || value === null) {
      return '';
    }
    if (typeof value === 'string') {
      return value;
    }
    return String(value);
  }

  private optInt(record: Record<string, Object>, key: string): number | null {
    const value = record[key];
    if (value === undefined || value === null) {
      return null;
    }
    if (typeof value === 'number') {
      return value;
    }
    return parseIntOrNull(String(value).trim());
  }
}

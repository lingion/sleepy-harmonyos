import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, distinctCourses, EXPLICIT_SCHEDULE_RESOURCE_BOUND, explicitScheduleEnd,
  schoolWeekRanges, schoolNodeRanges, NodeRange, WeekRange, ClockWindow,
  parseIntOrNull, parseFloatOrNull, isBlank, substringBefore, substringAfter, substringAfterLast,
  substringBeforeLast, substringAfterOrElse, removePrefix, removeSuffix, regexFirst, regexAll, regexEntire, regexContains,
  splitBr, elementText, ownText, selectAll, selectFirstOf, selectTables, attr, hasAttr,
  elementChildren, closestTable, courseTableCandidates
} from './JwExplicitScheduleBounds';
import { JwScriptSource } from './JwParserSupport';

/** Grid geometry of one table cell. */
interface GridCell {
  cell: SimpleHtmlElement;
  row: number;
  column: number;
  width: number;
  height: number;
}

/** A declared schedule layout from the fixed 6.6.2 baseline. */
export class JwPostgradSchoolParser extends JwParser {

  override nameForDiag(): string {
    return 'JwPostgradSchoolParser';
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
    return distinctCourses(this.readCourses());
  }

  private readCourses(): JwCourseRecord[] {
    switch (this.protocol) {
      case 'xjtu_post': return this.xjtu();
      case 'uestc_post': return this.uestc();
      case 'bfa_post': return this.bfa();
      case 'gdbyxy': return this.gdbyxy();
      case 'cupl_post': return this.cupl();
      case 'ysu_post': return this.ysu();
      case 'whu_post': return this.whu();
      case 'hrbeu_post': return this.hrbeu();
      case 'shtu_post': return this.shtu();
      case 'ustc_post': return this.ustc();
      case 'xauat_post': return this.xauat();
      case 'zju_post': return this.zju();
      case 'csv': return this.csv();
      case 'shuwei_old': return this.shuweiOld();
      default: return [];
    }
  }

  /** The Android confidence() check. */
  override confidence(): number {
    const htmlTypes: string[] = ['xjtu_post', 'uestc_post', 'bfa_post', 'gdbyxy', 'cupl_post',
      'ysu_post', 'whu_post', 'hrbeu_post', 'shtu_post', 'ustc_post', 'zju_post'];
    if (htmlTypes.indexOf(this.protocol) >= 0 && this.generateCourseList().length > 0) {
      return 100;
    }
    const document = this.document();
    switch (this.protocol) {
      case 'xjtu_post':
        for (const cell of selectAll(document, '#tbl td[id]')) {
          if (elementText(cell).indexOf('课程') >= 0) {
            return 100;
          }
        }
        return 0;
      case 'uestc_post':
        for (const cell of selectAll(document, '#tbl td')) {
          let slashes = 0;
          for (let i = 0; i < elementText(cell).length; i++) {
            if (elementText(cell)[i] === '/') {
              slashes++;
            }
          }
          if (slashes >= 7) {
            return 100;
          }
        }
        return 0;
      case 'bfa_post':
        return selectAll(document,
          '#table .pages-sec-student-scheme-pages-student-timetable-query-timetable-index-tableContent td[_nk]').length > 0 ? 100 : 0;
      case 'gdbyxy':
        return document.getElementById('pageRpt') !== null ? 100 : 0;
      case 'cupl_post':
        return document.getElementById('tabCT') !== null ? 100 : 0;
      case 'ysu_post':
        return selectAll(document, '#DataGrid1, #MainWork_DataGrid1').length > 0 ? 100 : 0;
      case 'whu_post':
        return selectAll(document, '.table_con').length > 0 ? 100 : 0;
      case 'hrbeu_post':
        return selectAll(document, '#StuCul_TimetableQry_TimeTable .WtbodyZlistS').length > 0 ? 100 : 0;
      case 'shtu_post':
        return document.getElementById('div-table') !== null ? 100 : 0;
      case 'ustc_post':
        return document.getElementById('tablexskbcx-index-table') !== null ? 100 : 0;
      case 'xauat_post':
        return this.xauat().length > 0 ? 100 : 0;
      case 'zju_post':
        return this.source.indexOf('kcbForm') >= 0 && this.parseJsonArray(this.source) !== null ? 100 : 0;
      case 'csv': {
        const first = this.firstLine();
        return first !== null && first.indexOf('课程名称') >= 0 && first.indexOf('开始节数') >= 0 ? 100 : 0;
      }
      case 'shuwei_old':
        return this.shuweiOld().length > 0 || this.hasShuweiOldStructure() ? 100 : 0;
      default:
        return 0;
    }
  }

  /** The Android matchedFeatures() list. */
  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? [`postgrad/${this.protocol}`] : [];
  }

  // ─── xjtu ────────────────────────────────────────────────────────────────

  private xjtu(): JwCourseRecord[] {
    const document = this.document();
    return courseTableCandidates(selectAll(document, 'table'), selectTables(document, '#tbl'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.xjtuTable(table));
  }

  private xjtuTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(table, 'td[id]')) {
      if (closestTable(cell) !== table) {
        continue;
      }
      const id = cell.id;
      if (id.length < 4) {
        continue;
      }
      const dayText = id.substring(3, 4);
      if (!/^[0-9]$/.test(dayText)) {
        continue;
      }
      const day = parseIntOrNull(dayText);
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      for (const block of this.blocks(cell.html())) {
        let fields = this.lines(block);
        while (fields.length > 0 && isBlank(fields[0])) {
          fields = fields.slice(1);
        }
        if (fields.length < 6 || fields[0].indexOf('课程') < 0) {
          continue;
        }
        const name = this.afterLabel(fields[0]) + this.afterLabel(fields[1]);
        this.addSlots(output, name, this.afterLabel(fields[3]), this.afterLabel(fields[2]), day,
          this.afterLabel(fields[4]), this.afterLabel(fields[5]));
      }
    }
    return output;
  }

  // ─── uestc ───────────────────────────────────────────────────────────────

  private uestc(): JwCourseRecord[] {
    const document = this.document();
    return courseTableCandidates(selectAll(document, 'table'), selectTables(document, '#tbl'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.uestcTable(table));
  }

  private uestcTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(table, 'tr')) {
      if (closestTable(row) !== table) {
        continue;
      }
      const cells = elementChildren(row).filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7) {
          continue;
        }
        for (const entry of elementText(cells[day]).split(/，\s*/)) {
          const fields = entry.split('/');
          if (fields.length < 8 || isBlank(fields[1])) {
            continue;
          }
          const nodeMatch = regexFirst(fields[6], /[（(]([^()（）]+)[）)]/);
          if (nodeMatch === null) {
            continue;
          }
          this.addSlots(output, fields[1], fields[7], fields[4], day,
            nodeMatch[1].replace(/~/g, '-'), fields[5]);
        }
      }
    }
    return output;
  }

  // ─── bfa ─────────────────────────────────────────────────────────────────

  private bfa(): JwCourseRecord[] {
    const document = this.document();
    const selector = '#table .pages-sec-student-scheme-pages-student-timetable-query-timetable-index-tableContent';
    return courseTableCandidates(selectAll(document, 'table'), selectTables(document, selector),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.bfaTable(table));
  }

  private bfaTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(table, 'tr')) {
      if (closestTable(row) !== table) {
        continue;
      }
      // Empty _nk cells occupy a weekday too. Filtering them first shifts later courses.
      const cells = elementChildren(row).filter((child: SimpleHtmlElement): boolean =>
        child.tag === 'td' && hasAttr(child, '_nk'));
      for (let column = 0; column < cells.length; column++) {
        const day = column + 1;
        if (day < 1 || day > 7 || isBlank(attr(cells[column], '_nk'))) {
          continue;
        }
        const body = elementChildren(cells[column])[0];
        if (body === undefined) {
          continue;
        }
        const fields: string[] = [];
        for (const child of elementChildren(body)) {
          fields.push(elementText(child));
        }
        if (fields.length < 5) {
          continue;
        }
        const roomWeeks = regexEntire(fields[4], /^(.*?)\[([^]]+)]\s*$/);
        if (roomWeeks === null) {
          continue;
        }
        const bodyChildren = elementChildren(cells[column]);
        if (bodyChildren.length < 2) {
          continue;
        }
        const nodeLabel = elementText(bodyChildren[1]);
        const numbers: number[] = [];
        for (const match of regexAll(nodeLabel, /[0-9]+/)) {
          const value = parseIntOrNull(match[0]);
          if (value !== null) {
            numbers.push(value);
          }
        }
        if (numbers.length === 0) {
          continue;
        }
        // This source only declares endpoints. Do not treat arbitrary sparse labels as a span.
        let nodeText = '';
        if (regexEntire(nodeLabel, /\s*[0-9]+\s*(?:[-~至到]\s*[0-9]+\s*)?(?:节)?/) !== null) {
          nodeText = `${numbers[0]}-${numbers[numbers.length - 1]}`;
        } else {
          nodeText = removeSuffix(nodeLabel, '节');
        }
        const weekText = roomWeeks[2];
        const weekRanges = this.weeks(weekText);
        const nodeRanges = this.nodes(nodeText);
        // Preserve the baseline's declared derived workload value; it is not a claimed transcript credit.
        let credit = 0;
        if (weekRanges.length === 1 && nodeRanges.length === 1) {
          const week = weekRanges[0];
          const node = nodeRanges[0];
          credit = ((week.last - week.first + 1) * (node.end - node.start + 1)) / 16;
        }
        this.addSlots(output, fields[1], roomWeeks[1], fields[3], day, nodeText, weekText, credit, fields[2]);
      }
    }
    return output;
  }

  // ─── gdbyxy ──────────────────────────────────────────────────────────────

  private gdbyxy(): JwCourseRecord[] {
    for (const fragment of this.source.split(/<\/?head[^>]*>/i)) {
      const doc = parseHtml(fragment);
      // The declared layout explicitly uses its final report table.
      const pageRpt = doc.getElementById('pageRpt');
      let last: SimpleHtmlElement | null = null;
      if (pageRpt !== null) {
        const tables = selectAll(pageRpt, 'table');
        last = tables.length > 0 ? tables[tables.length - 1] : null;
      }
      const result = courseTableCandidates(selectAll(doc, 'table'), [],
        (table: SimpleHtmlElement): JwCourseRecord[] => {
          if (last !== null && table !== last) {
            return [];
          }
          return this.gdbyxyTable(table);
        });
      if (result.length > 0) {
        return result;
      }
    }
    return [];
  }

  private gdbyxyTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const cell of selectAll(table, 'td')) {
      if (closestTable(cell) !== table) {
        continue;
      }
      const fields = this.lines(cell.html());
      for (let index = 0; index < fields.length; index++) {
        const title = regexEntire(fields[index], /^\[[A-Z][0-9]+](.+)$/);
        if (title === null) {
          continue;
        }
        if (index + 2 >= fields.length) {
          continue;
        }
        const timing = regexEntire(fields[index + 2],
          /^\[(.+)周]([一二三四五六日天])\[(.+)节]([单双]?)$/);
        if (timing === null) {
          continue;
        }
        const roomPart = index + 3 < fields.length ? fields[index + 3] : '';
        let room = '';
        if (!isBlank(roomPart)) {
          if (roomPart.indexOf('_') >= 0) {
            const pieces = roomPart.split('_');
            room = pieces.slice(0, 2).join('-');
          } else {
            room = roomPart + (index + 4 < fields.length ? fields[index + 4] : '');
          }
        }
        this.addSlots(output, title[1], room, index + 1 < fields.length ? fields[index + 1] : '',
          this.chineseDay(timing[2]), timing[3], timing[1] + timing[4]);
      }
    }
    return output;
  }

  // ─── cupl ────────────────────────────────────────────────────────────────

  private cupl(): JwCourseRecord[] {
    const document = this.document();
    return courseTableCandidates(selectAll(document, 'table'), selectTables(document, '#tabCT'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.cuplTable(table));
  }

  private cuplTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const grid = this.grid(table);
    if (grid === null) {
      return output;
    }
    const days = this.headerDays(grid);
    const rows = this.periodRows(grid);
    for (const item of grid) {
      const cell = item.cell;
      if (item.width !== 1 || cell.tag !== 'td') {
        continue;
      }
      const node = rows.get(item.row);
      if (node === undefined) {
        continue;
      }
      const day = days.has(item.column) ? (days.get(item.column) as number) : item.column;
      for (const block of cell.html().split(/<b(?:\s[^>]*)?>/i)) {
        const fields = this.lines(block);
        const name = fields.length > 0 ? fields[0].trim() : '';
        for (let index = 0; index < fields.length; index++) {
          const line = fields[index];
          if (!line.startsWith('周次：') && !/^第.+周$/.test(line)) {
            continue;
          }
          const campus = index + 1 < fields.length && fields[index + 1].startsWith('校区');
          const roomIndex = index + (campus ? 2 : 1);
          const teacherIndex = index + (campus ? 3 : 2);
          const room = (roomIndex < fields.length ? fields[roomIndex] : '').replace(/^教室：/, '');
          const teacher = (teacherIndex < fields.length ? fields[teacherIndex] : '').replace(/^教师：/, '');
          this.addSlots(output, name, room, teacher, day,
            `${node}-${node + item.height - 1}`, line.replace(/^周次：/, ''));
        }
      }
    }
    return output;
  }

  // ─── ysu ─────────────────────────────────────────────────────────────────

  private ysu(): JwCourseRecord[] {
    for (const fragment of this.source.split(/<\/?head[^>]*>/i)) {
      const doc = parseHtml(fragment);
      const result = courseTableCandidates(selectAll(doc, 'table'),
        selectTables(doc, '#DataGrid1, #MainWork_DataGrid1'),
        (table: SimpleHtmlElement): JwCourseRecord[] => this.ysuTable(table));
      if (result.length > 0) {
        return result;
      }
    }
    return [];
  }

  private ysuTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const grid = this.grid(table);
    if (grid === null) {
      return [];
    }
    const days = this.headerDays(grid);
    const periodRows = this.periodRows(grid);
    const nodeAtRow = new Map<number, number>();
    let position = 0;
    for (const rowKey of periodRows.keys()) {
      const first = this.firstCellInRow(grid, rowKey);
      let centered = false;
      if (first !== null && first.cell.parent !== null) {
        centered = attr(first.cell.parent, 'align').toLowerCase() === 'center';
      }
      if (!centered) {
        position++;
        nodeAtRow.set(rowKey, position);
      }
    }
    const output: JwCourseRecord[] = [];
    for (const item of grid) {
      if (item.width !== 1 || item.cell.tag !== 'td' ||
        attr(item.cell, 'align').toLowerCase() === 'center') {
        continue;
      }
      const node = nodeAtRow.get(item.row);
      if (node === undefined) {
        continue;
      }
      const day = days.has(item.column) ? (days.get(item.column) as number) : item.column;
      for (const block of this.blocks(item.cell.html())) {
        const fields = this.lines(block);
        for (let index = 0; index < fields.length; index++) {
          const line = fields[index];
          const token = regexFirst(line, /\[([^]]+)周]/);
          if (token === null) {
            continue;
          }
          const name = index - 1 >= 0 ? fields[index - 1] : '';
          const roomMatch = regexFirst(line, /教室[:：]([^)]*)/);
          const room = roomMatch === null ? '' : roomMatch[1];
          const teacherMatch = regexFirst(line, /教师[:：]([^)]*)/);
          const teacher = teacherMatch === null ? '' : teacherMatch[1];
          this.addSlots(output, name, room, teacher, day,
            `${node}-${node + item.height - 1}`, token[1].replace(/单双/g, ''));
        }
      }
    }
    return output;
  }

  private firstCellInRow(grid: GridCell[], row: number): GridCell | null {
    for (const item of grid) {
      if (item.row === row) {
        return item;
      }
    }
    return null;
  }

  // ─── whu ─────────────────────────────────────────────────────────────────

  private whu(): JwCourseRecord[] {
    const document = this.document();
    return courseTableCandidates(selectAll(document, 'table'), selectTables(document, '.table_con'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.whuTable(table));
  }

  private whuTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const grid = this.grid(table);
    if (grid === null) {
      return output;
    }
    for (const item of grid) {
      if (item.width !== 1 || item.cell.tag !== 'td') {
        continue;
      }
      const day = item.column - 1;
      for (const line of this.lines(item.cell.html())) {
        const match = regexEntire(line, /^(.+?)\s+([^\s]+周)([^\s]+)节(?:\s+(.*))?$/);
        if (match === null) {
          continue;
        }
        const extras: string[] = [];
        for (const piece of (match[4] ?? '').split(/\s+/)) {
          if (piece.length > 0) {
            extras.push(piece);
          }
        }
        if (extras.length > 2) {
          continue;
        }
        const room = extras.length === 2 ? extras[0].replace(/，/g, ',') : '';
        const teacher = extras.length > 0 ? extras[extras.length - 1] : '';
        // Digits are part of the explicit course name. The baseline's unconditional trim is lossy.
        this.addSlots(output, match[1].replace(/ /g, ''), room, teacher, day, match[3], match[2]);
      }
    }
    return output;
  }

  // ─── hrbeu ───────────────────────────────────────────────────────────────

  private hrbeu(): JwCourseRecord[] {
    const document = this.document();
    return courseTableCandidates(selectAll(document, 'table'),
      selectTables(document, '#StuCul_TimetableQry_TimeTable .WtbodyZlistS'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.hrbeuTable(table));
  }

  private hrbeuTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const englishDays: string[] = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday',
      'saturday', 'sunday'];
    for (const row of selectAll(table, 'tr')) {
      if (closestTable(row) !== table) {
        continue;
      }
      const cells = elementChildren(row).filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
      for (let column = 0; column < cells.length; column++) {
        if (column === 0) {
          continue;
        }
        const explicit = englishDays.indexOf(attr(cells[column], 'field').toLowerCase()) + 1;
        const day = explicit > 0 ? explicit : column;
        const html = cells[column].html().replace(/[ \t\r\n]*(<br\s*\/?>)[ \t\r\n]*/gi, '$1');
        for (const block of this.blocks(html.replace(/\n\s*\n/g, '<br><br>'))) {
          let original = this.lines(block.replace(/\n/g, '<br>'));
          while (original.length > 0 && isBlank(original[0])) {
            original = original.slice(1);
          }
          while (original.length > 0 && isBlank(original[original.length - 1])) {
            original = original.slice(0, original.length - 1);
          }
          if (original.length < 5) {
            continue;
          }
          const fields: string[] = [];
          for (const value of original) {
            fields.push(this.afterLabel(value));
          }
          const classMatch = regexFirst(fields[1], /[0-9]+班/);
          const classLabel = classMatch === null ? null : classMatch[0];
          const name = fields[0] + (classLabel === null ? '' : `(${classLabel})`);
          const noteParts: string[] = [];
          for (let index = 5; index < original.length; index++) {
            noteParts.push(original[index]);
          }
          const note = noteParts.join(', ');
          if (fields[1].indexOf('一班多师') >= 0) {
            for (const teaching of fields[3].split(/[;；]/)) {
              const teacherMatch = regexFirst(teaching, /[（(]([^()（）]*)[）)]/);
              if (teacherMatch === null) {
                continue;
              }
              const teacher = teacherMatch[1];
              const weekText = substringBefore(substringBefore(teaching, '('), '（');
              this.addSlots(output, name, fields[4], teacher, day, fields[2], weekText, 0, note);
            }
          } else {
            const teacher = fields[1].replace(/\s*[0-9]+班/g, '').trim();
            this.addSlots(output, name, fields[4], teacher, day, fields[2], fields[3], 0, note);
          }
        }
      }
    }
    return output;
  }

  // ─── shtu ────────────────────────────────────────────────────────────────

  private shtu(): JwCourseRecord[] {
    const document = this.document();
    return courseTableCandidates(selectAll(document, 'table'), selectTables(document, '#div-table'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.shtuTable(table));
  }

  private shtuTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const grid = this.grid(table);
    if (grid === null) {
      return output;
    }
    const rows = this.periodRows(grid);
    for (const item of grid) {
      const node = rows.get(item.row);
      if (node === undefined) {
        continue;
      }
      if (node < 1 || node > 13 || item.column < 1 || item.column > 7 ||
        item.width !== 1 || item.cell.tag !== 'td') {
        continue;
      }
      const fields = this.lines(item.cell.html());
      for (let index = 0; index < Math.floor(fields.length / 4); index++) {
        const offset = index * 4;
        const teacher = fields[offset + 1];
        const room = fields[offset + 2];
        const label = fields[offset];
        const nameMatch = regexEntire(label, /^(.+?)(?:\s+[0-9]+班|[（(][0-9]+班[）)])$/);
        const name = nameMatch === null ? label : nameMatch[1];
        const rawWeeks = fields[offset + 3].replace(/（/g, '(').replace(/）/g, ')');
        const included = substringBefore(rawWeeks, '(除');
        let excluded: number[] = [];
        if (rawWeeks.indexOf('(除') >= 0) {
          const excludedMatch = regexFirst(rawWeeks, /\(除(.+)\)$/);
          if (excludedMatch === null) {
            continue;
          }
          const ranges = this.weeks(excludedMatch[1]);
          if (ranges.length === 0) {
            continue;
          }
          excluded = this.expandedWeeks(ranges);
        }
        for (const week of this.expandedWeeks(this.weeks(included))) {
          if (excluded.indexOf(week) >= 0) {
            continue;
          }
          this.addSlots(output, name, room, teacher, item.column,
            `${node}-${node + item.height - 1}`, `${week}`);
        }
      }
    }
    return output;
  }

  // ─── ustc ────────────────────────────────────────────────────────────────

  private ustc(): JwCourseRecord[] {
    const document = this.document();
    return courseTableCandidates(selectAll(document, 'table'),
      selectTables(document, '#tablexskbcx-index-table'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.ustcTable(table));
  }

  private ustcTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const starts: string[] = ['07:50', '08:40', '09:45', '10:35', '11:25', '14:00', '14:50',
      '15:55', '16:45', '17:35', '19:30', '20:20', '21:10'];
    const periods: ClockWindow[] = [];
    for (const start of starts) {
      const value = this.minute(start);
      if (value === null) {
        continue;
      }
      periods.push({ first: value, second: value + 45 });
    }
    for (const row of selectAll(table, 'tr')) {
      if (closestTable(row) !== table) {
        continue;
      }
      const fields: string[] = [];
      for (const cell of elementChildren(row)) {
        if (cell.tag !== 'td') {
          continue;
        }
        const span = selectFirstOf(cell, 'span');
        fields.push(span === null ? elementText(cell) : elementText(span));
      }
      if (fields.length < 9) {
        continue;
      }
      const weekGroups = fields[6].split(';');
      const arrangements = fields[8].split(';');
      if (weekGroups.length !== arrangements.length) {
        continue;
      }
      for (let index = 0; index < arrangements.length; index++) {
        const arrangement = arrangements[index];
        const match = regexEntire(arrangement.trim(), /^(.*?):\s*([1-7])\(([^()]*)\)\s*$/);
        if (match === null) {
          continue;
        }
        const time = match[3].trim();
        const weekText = weekGroups[index].replace(/\(([单双])[^)]*\)/g, '($1)');
        const clock = regexEntire(time, /^([0-9]{1,2}:[0-9]{2})[~～-]([0-9]{1,2}:[0-9]{2})$/);
        if (clock === null) {
          this.addSlots(output, fields[5], match[1], fields[7], parseIntOrNull(match[2]) ?? 0,
            time, weekText, 0, fields[1]);
        } else {
          const start = this.minute(clock[1]);
          if (start === null) {
            continue;
          }
          const end = this.minute(clock[2]);
          if (end === null) {
            continue;
          }
          if (end <= start) {
            continue;
          }
          const covered: number[] = [];
          for (let index2 = 0; index2 < periods.length; index2++) {
            if (periods[index2].first < end && periods[index2].second > start) {
              covered.push(index2);
            }
          }
          if (covered.length === 0 || start < periods[0].first ||
            end > periods[periods.length - 1].second) {
            continue;
          }
          const clockStart = this.formatMinute(start);
          const clockEnd = this.formatMinute(end);
          for (const range of this.weeks(weekText)) {
            output.push(createCourse(fields[5], match[1].trim(), fields[7],
              parseIntOrNull(match[2]) ?? 0,
              covered[0] + 1, covered[covered.length - 1] + 1,
              range.first, range.last, range.parity, clockStart, clockEnd, 0, fields[1]));
          }
        }
      }
    }
    return output;
  }

  // ─── xauat ───────────────────────────────────────────────────────────────

  private xauat(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const script = new JwScriptSource(this.source);
    const cells = new Map<string, NodeRange>();
    const lookup = /(?:document\s*\.\s*)?getElementById\s*\(\s*(.+?)\s*\)/;
    for (const assignment of script.assignments) {
      if (assignment.target.endsWith('.innerHTML')) {
        const coordinate = cells.get(removeSuffix(assignment.target, '.innerHTML'));
        if (coordinate === undefined) {
          continue;
        }
        let html = script.string(assignment.expression);
        if (html === null) {
          html = script.resolveString(assignment.expression, assignment.start, assignment.start);
        }
        if (html === null) {
          continue;
        }
        const fields = this.lines(html);
        if (fields.length < 4 || !fields[0].startsWith('课程:')) {
          continue;
        }
        const timingMatch = regexFirst(fields[3], /\(([^)]+)\)/);
        if (timingMatch === null) {
          continue;
        }
        const timing = timingMatch[1];
        const weekMatch = regexFirst(timing, /第([^周]+)周/);
        if (weekMatch === null) {
          continue;
        }
        const week = weekMatch[1];
        let parity = '';
        if (timing.indexOf('单') >= 0) {
          parity = '单';
        } else if (timing.indexOf('双') >= 0) {
          parity = '双';
        }
        const teacher = substringBefore(
          removePrefix(removePrefix(fields[2], '主讲教师：'), '教师：'), '（');
        const room = substringAfter(substringBefore(fields[3], '('), '-');
        this.addSlots(output, removePrefix(fields[0], '课程:'), room, teacher,
          coordinate.start, `${coordinate.end}`, week + parity);
        continue;
      }
      let id: string | null = null;
      const idMatch = regexEntire(assignment.expression, lookup);
      if (idMatch !== null) {
        id = script.string(idMatch[1]);
      }
      let coordinate: NodeRange | null = null;
      if (id !== null) {
        const cellMatch = regexEntire(id, /td_([1-7])_([0-9]{2})/);
        if (cellMatch !== null) {
          coordinate = {
            start: parseIntOrNull(cellMatch[1]) ?? 0,
            end: (parseIntOrNull(cellMatch[2]) ?? 0) - 40
          };
        }
      }
      if (coordinate === null) {
        coordinate = cells.get(assignment.expression.trim()) ?? null;
      }
      if (coordinate === null) {
        cells.delete(assignment.target);
      } else {
        cells.set(assignment.target, coordinate);
      }
    }
    return output;
  }

  // ─── zju ─────────────────────────────────────────────────────────────────

  private zju(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const pages = this.parseJsonArray(this.source);
    if (pages === null) {
      return output;
    }
    for (let pageIndex = 0; pageIndex < pages.length; pageIndex++) {
      const html = pages[pageIndex];
      if (typeof html !== 'string') {
        continue;
      }
      const doc = parseHtml(html);
      const result = courseTableCandidates(selectAll(doc, 'table'), selectTables(doc, '*:has(> #kcbForm)'),
        (table: SimpleHtmlElement): JwCourseRecord[] => this.zjuTable(table));
      for (const course of result) {
        output.push(course);
      }
    }
    return output;
  }

  private zjuTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const occupiedUntil: number[] = [0, 0, 0, 0, 0, 0, 0];
    let rowIndex = 0;
    for (const row of selectAll(table, 'tr')) {
      if (closestTable(row) !== table) {
        continue;
      }
      const children = elementChildren(row);
      let hasTh = false;
      let hasTd = false;
      for (const child of children) {
        if (child.tag === 'th') {
          hasTh = true;
        }
        if (child.tag === 'td') {
          hasTd = true;
        }
      }
      if (hasTh && !hasTd) {
        continue;
      }
      rowIndex++;
      let column = 0;
      for (const cell of children) {
        if (cell.tag !== 'td' || !isBlank(ownText(cell))) {
          continue;
        }
        while (column < 7 && occupiedUntil[column] > rowIndex) {
          column++;
        }
        if (column >= 7) {
          break;
        }
        let height: number | null = 1;
        if (hasAttr(cell, 'rowspan')) {
          height = parseIntOrNull(attr(cell, 'rowspan'));
        }
        if (height === null) {
          return output;
        }
        const endNode = explicitScheduleEnd(rowIndex, height);
        if (endNode === null) {
          return output;
        }
        occupiedUntil[column] = endNode + 1;
        for (const anchor of selectAll(cell, 'a')) {
          const strong = selectFirstOf(anchor, 'strong');
          const name = strong === null ? '' : elementText(strong);
          const tailParts = anchor.html().split(/<br\s*\/?>\s*<br\s*\/?>/i);
          const tail = tailParts[tailParts.length - 1];
          const fields = this.lines(tail);
          const teacherIndex = fields.length === 4 ? 2 : 3;
          if (fields.length <= teacherIndex + 1) {
            continue;
          }
          const weekSource = substringAfter(fields.length > 1 ? fields[1] : '', '||');
          const token = regexFirst(weekSource, /\(([^()]*)周\)/);
          if (token === null) {
            continue;
          }
          const parts: string[] = [];
          for (const part of token[1].split(/[,，]/)) {
            const trimmed = part.trim();
            if (trimmed === '每') {
              parts.push('1-20');
            } else if (trimmed.startsWith('前')) {
              const value = this.chineseNumber(removePrefix(trimmed, '前'));
              parts.push(value === null ? trimmed : `1-${value}`);
            } else {
              const value = this.chineseNumber(trimmed);
              parts.push(value === null ? trimmed : `${value}`);
            }
          }
          this.addSlots(output, name, fields[teacherIndex + 1], fields[teacherIndex],
            column + 1, `${rowIndex}-${endNode}`, parts.join(','));
        }
        column++;
      }
    }
    return output;
  }

  // ─── csv ─────────────────────────────────────────────────────────────────

  private csv(): JwCourseRecord[] {
    const first = this.firstLine() ?? '';
    let delimiter = ',';
    if (first.indexOf('课程名称;星期') >= 0) {
      delimiter = ';';
    } else if (first.indexOf('课程名称\t星期') >= 0) {
      delimiter = '\t';
    }
    const rows = this.csvRows(this.source.replace(/^﻿/, ''), delimiter);
    if (rows === null || rows.length === 0) {
      return [];
    }
    const header = rows[0];
    if (header.length < 7) {
      return [];
    }
    const expected: string[] = ['课程名称', '星期', '开始节数', '结束节数'];
    for (let index = 0; index < expected.length; index++) {
      if (header[index] !== expected[index]) {
        return [];
      }
    }
    const output: JwCourseRecord[] = [];
    for (let index = 1; index < rows.length; index++) {
      const row = rows[index];
      let allBlank = true;
      for (const value of row) {
        if (!isBlank(value)) {
          allBlank = false;
          break;
        }
      }
      if (allBlank) {
        continue;
      }
      if (row.length < 7 || isBlank(row[0])) {
        continue;
      }
      let day = parseIntOrNull(row[1].trim());
      if (day === null) {
        day = this.chineseDay(row[1]);
      }
      const start = parseIntOrNull(row[2].trim());
      if (start === null || start < 1 || start > 60) {
        continue;
      }
      const end = parseIntOrNull(row[3].trim());
      if (end === null || end < start || end > 60) {
        continue;
      }
      if (day < 1 || day > 7) {
        continue;
      }
      for (const range of this.weeks(row[6])) {
        output.push(createCourse(row[0], row[5], row[4], day, start, end,
          range.first, range.last, range.parity, '', '', 0, ''));
      }
    }
    return output;
  }

  /** Small RFC-style reader: escaped quotes and newlines stay inside their quoted field. */
  private csvRows(text: string, separator: string): string[][] | null {
    const rows: string[][] = [];
    let fields: string[] = [];
    let field = '';
    let quoted = false;
    let closed = false;
    let index = 0;
    const finishField = (): void => {
      fields.push(field);
      field = '';
      closed = false;
    };
    const finishRow = (): void => {
      finishField();
      rows.push(fields);
      fields = [];
    };
    while (index < text.length) {
      const character = text[index];
      if (quoted) {
        if (character === '"') {
          if (index + 1 < text.length && text[index + 1] === '"') {
            field += '"';
            index++;
          } else {
            quoted = false;
            closed = true;
          }
        } else {
          field += character;
        }
      } else if (character === '"') {
        if (field.length > 0 || closed) {
          return null;
        }
        quoted = true;
      } else if (character === separator) {
        finishField();
      } else if (character === '\n' || character === '\r') {
        finishRow();
        if (character === '\r' && index + 1 < text.length && text[index + 1] === '\n') {
          index++;
        }
      } else {
        if (closed) {
          return null;
        }
        field += character;
      }
      index++;
    }
    if (quoted) {
      return null;
    }
    if (field.length > 0 || fields.length > 0 || closed) {
      finishRow();
    }
    return rows;
  }

  // ─── shuwei_old ──────────────────────────────────────────────────────────

  private shuweiOld(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const script = new JwScriptSource(this.source);
    const tasks = script.matches(/new\s+TaskActivity\s*\(/);
    for (let index = 0; index < tasks.length; index++) {
      const task = tasks[index];
      const taskEnd: number = task.index + task[0].length - 1;
      const parsed = script.argumentsWithClose(taskEnd);
      if (parsed === null) {
        continue;
      }
      const args = parsed.values;
      const close = parsed.close;
      if (args.length < 5) {
        continue;
      }
      const nextTask = index + 1 < tasks.length ? tasks[index + 1].index : script.text.length;
      let receiver = '';
      for (const assignment of script.assignments) {
        if (assignment.start < task.index && regexContains(assignment.expression, /^new\s+TaskActivity\s*\(/)) {
          receiver = assignment.target;
        }
      }
      const insertions = script.matches(
        new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*\\.\\s*activities\\s*\\[\\s*(' +
          JS_IDENTIFIER_PATH + ')\\s*](?:\\s*\\[[^]\\r\\n]*])*\\s*=\\s*(' + JS_IDENTIFIER_PATH + ')'))
        .filter((match: RegExpExecArray): boolean => match.index >= close + 1 && match.index < nextTask);
      const tables: string[] = [];
      for (const match of insertions) {
        const value = this.compact(match[3]);
        if (value === receiver && tables.indexOf(value) < 0) {
          tables.push(value);
        }
      }
      let until = nextTask;
      for (const match of script.matches(
        new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*\\.\\s*marshalTable\\s*\\('))) {
        if (match.index >= close + 1 && match.index < nextTask &&
          (tables.length === 0 || tables.indexOf(this.compact(match[1])) >= 0)) {
          until = match.index;
          break;
        }
      }
      const value = (expression: string): string | null => {
        const direct = script.string(expression);
        return direct !== null ? direct : script.resolveString(expression, task.index, until);
      };
      const bitmap = value(args[4]);
      if (bitmap === null) {
        continue;
      }
      if (bitmap.length === 0) {
        continue;
      }
      let invalid = false;
      for (let index2 = 0; index2 < bitmap.length; index2++) {
        if (bitmap[index2] !== '0' && bitmap[index2] !== '1') {
          invalid = true;
          break;
        }
      }
      if (invalid || bitmap[0] === '1') {
        continue;
      }
      const weekList: number[] = [];
      for (let index2 = 1; index2 < bitmap.length; index2++) {
        if (bitmap[index2] === '1') {
          weekList.push(index2);
        }
      }
      let declaredName = '';
      if (script.string(args[1]) === null) {
        declaredName = value(args[1]) ?? '';
      } else {
        const from = (index > 0 ? tasks[index - 1].index : -1) + 1;
        declaredName = this.legacyStringAccumulator(script, from, task.index) ?? '';
      }
      let name = substringBefore(
        substringBefore(isBlank(declaredName) ? (value(args[1]) ?? '') : declaredName, '('), '[');
      const groupIndex = args.length === 11 ? 8 : 6;
      let group = '';
      if (groupIndex < args.length) {
        group = value(args[groupIndex]) ?? '';
      }
      if (isBlank(declaredName) && group.length > 0) {
        name += `(${removeSuffix(group, '组')}组)`;
      }
      const room = value(args[3]);
      if (room === null) {
        continue;
      }
      let teacher = '';
      for (const assignment of script.assignments) {
        if (assignment.start >= task.index) {
          continue;
        }
        const array = this.parseJsonArray(assignment.expression);
        if (array === null || array.length === 0) {
          continue;
        }
        const names: string[] = [];
        let failed = false;
        for (const item of array) {
          if (item === null || typeof item !== 'object' || Array.isArray(item)) {
            failed = true;
            break;
          }
          const record = item as Record<string, Object>;
          const name = record['name'];
          if (typeof name !== 'string') {
            failed = true;
            break;
          }
          names.push(name.trim());
        }
        if (failed) {
          continue;
        }
        teacher = names.join(', ');
      }
      const indices: string[] = [];
      for (const match of insertions) {
        if (match.index < until && this.compact(match[3]) === receiver) {
          const value2 = match[2];
          if (indices.indexOf(value2) < 0) {
            indices.push(value2);
          }
        }
      }
      for (const assignment of script.assignments) {
        if (assignment.start < close + 1 || assignment.start >= until) {
          continue;
        }
        if (insertions.length > 0 && indices.indexOf(assignment.target) < 0) {
          continue;
        }
        // Old snippets omit activity insertion, but retain the explicit coordinate formula.
        const coordinate = regexEntire(assignment.expression,
          new RegExp(`([0-9]+)\\s*\\*\\s*${JS_IDENTIFIER_PATH}\\s*\\+\\s*([0-9]+)`));
        if (coordinate === null) {
          continue;
        }
        const dayValue = parseIntOrNull(coordinate[1]);
        if (dayValue === null) {
          continue;
        }
        const nodeValue = parseIntOrNull(coordinate[2]);
        if (nodeValue === null) {
          continue;
        }
        for (const week of weekList) {
          this.addSlots(output, name, room, teacher, dayValue + 1, `${nodeValue + 1}`, `${week}`);
        }
      }
    }
    return output;
  }

  private compact(value: string): string {
    return value.replace(/\s+/g, '');
  }

  private hasShuweiOldStructure(): boolean {
    const script = new JwScriptSource(this.source);
    if (script.matches(/new\s+TaskActivity\s*\(/).length === 0) {
      return false;
    }
    const hasActivityArray = script.matches(
      new RegExp(`${JS_IDENTIFIER_PATH}\\s*\\.\\s*activities\\s*\\["`)).length > 0;
    const hasMarshal = script.matches(
      new RegExp(`${JS_IDENTIFIER_PATH}\\s*\\.\\s*marshalTable\\s*\\(`)).length > 0;
    return hasActivityArray || hasMarshal;
  }

  private legacyStringAccumulator(script: JwScriptSource, from: number, until: number): string | null {
    const values = new Map<string, string>();
    const accumulatedTargets: string[] = [];
    for (const assignment of script.assignments) {
      if (assignment.start < from || assignment.start >= until) {
        continue;
      }
      if (!/^[A-Za-z_$][A-Za-z0-9_$]*$/.test(assignment.target)) {
        continue;
      }
      const part = script.string(assignment.expression);
      if (part === null) {
        continue;
      }
      let value: string;
      if (assignment.operator === '+=') {
        const previous = values.get(assignment.target);
        if (previous === undefined) {
          continue;
        }
        value = previous + part;
      } else {
        const index = accumulatedTargets.indexOf(assignment.target);
        if (index >= 0) {
          accumulatedTargets.splice(index, 1);
        }
        value = part;
      }
      values.set(assignment.target, value);
      if (assignment.operator === '+=' && accumulatedTargets.indexOf(assignment.target) < 0) {
        accumulatedTargets.push(assignment.target);
      }
    }
    if (accumulatedTargets.length !== 1) {
      return null;
    }
    const result = values.get(accumulatedTargets[0]);
    return result === undefined ? null : result;
  }

  // ─── shared helpers ──────────────────────────────────────────────────────

  private expandedWeeks(ranges: WeekRange[]): number[] {
    const result: number[] = [];
    for (const range of ranges) {
      for (let week = range.first; week <= range.last; week++) {
        if (range.parity === 0 || week % 2 === range.parity % 2) {
          if (result.indexOf(week) < 0) {
            result.push(week);
          }
        }
      }
    }
    result.sort((left: number, right: number): number => left - right);
    return result;
  }

  private minute(time: string): number | null {
    const match = regexEntire(time, /([0-9]{1,2}):([0-9]{2})/);
    if (match === null) {
      return null;
    }
    const hour = parseIntOrNull(match[1]);
    if (hour === null || hour < 0 || hour > 23) {
      return null;
    }
    const minuteValue = parseIntOrNull(match[2]);
    if (minuteValue === null || minuteValue < 0 || minuteValue > 59) {
      return null;
    }
    return hour * 60 + minuteValue;
  }

  private formatMinute(value: number): string {
    const hour = Math.floor(value / 60);
    const minute = value % 60;
    return `${hour < 10 ? '0' + hour : `${hour}`}:${minute < 10 ? '0' + minute : `${minute}`}`;
  }

  private chineseNumber(text: string): number | null {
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
    const numeric = parseIntOrNull(text);
    if (numeric !== null) {
      return numeric;
    }
    if (text.length === 1) {
      if (text === '十') {
        return 10;
      }
      const value = digits.get(text);
      return value === undefined ? null : value;
    }
    const split = text.split('十');
    if (split.length !== 2) {
      return null;
    }
    let tens = 1;
    if (split[0].length > 0) {
      const value = digits.get(split[0]);
      if (value === undefined) {
        return null;
      }
      tens = value;
    }
    let ones = 0;
    if (split[1].length > 0) {
      const value = digits.get(split[1]);
      if (value === undefined) {
        return null;
      }
      ones = value;
    }
    return tens * 10 + ones;
  }

  private grid(table: SimpleHtmlElement): GridCell[] | null {
    const rows: SimpleHtmlElement[] = [];
    for (const row of selectAll(table, 'tr')) {
      if (closestTable(row) === table) {
        rows.push(row);
      }
    }
    const occupied = new Map<number, number[]>();
    const result: GridCell[] = [];
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      let column = 0;
      for (const cell of elementChildren(rows[rowIndex])) {
        if (cell.tag !== 'td' && cell.tag !== 'th') {
          continue;
        }
        const rowOccupied = occupied.get(rowIndex) ?? [];
        while (rowOccupied.indexOf(column) >= 0) {
          column++;
        }
        const span = (key: string): number | null => {
          if (!hasAttr(cell, key)) {
            return 1;
          }
          const value = parseIntOrNull(attr(cell, key).trim());
          if (value === null || value < 1 || value > 128) {
            return null;
          }
          return value;
        };
        const width = span('colspan');
        if (width === null) {
          return null;
        }
        const height = span('rowspan');
        if (height === null) {
          return null;
        }
        if (column + width > 128 || rowIndex + height > 128) {
          return null;
        }
        const columns: number[] = [];
        for (let index = column; index < column + width; index++) {
          columns.push(index);
        }
        for (const index of columns) {
          if (rowOccupied.indexOf(index) >= 0) {
            return null;
          }
        }
        for (let covered = rowIndex + 1; covered < rowIndex + height; covered++) {
          const existing = occupied.get(covered) ?? [];
          for (const index of columns) {
            if (existing.indexOf(index) < 0) {
              existing.push(index);
            }
          }
          occupied.set(covered, existing);
        }
        result.push({ cell: cell, row: rowIndex, column: column, width: width, height: height });
        column += width;
      }
    }
    return result;
  }

  private periodRows(grid: GridCell[]): Map<number, number> {
    const rows = new Map<number, GridCell[]>();
    for (const item of grid) {
      const existing = rows.get(item.row) ?? [];
      existing.push(item);
      rows.set(item.row, existing);
    }
    const result = new Map<number, number>();
    let position = 0;
    const keys: number[] = [];
    for (const key of rows.keys()) {
      keys.push(key);
    }
    keys.sort((left: number, right: number): number => left - right);
    for (const key of keys) {
      const cells = rows.get(key) as GridCell[];
      let anyTd = false;
      let allWeekdayLabels = true;
      for (const item of cells) {
        if (item.cell.tag === 'td') {
          anyTd = true;
        }
        if (!/^(?:星期|周)[一二三四五六日天]$/.test(elementText(item.cell).trim())) {
          allWeekdayLabels = false;
        }
      }
      if (anyTd && !allWeekdayLabels) {
        position++;
        result.set(key, position);
      }
    }
    return result;
  }

  private headerDays(grid: GridCell[]): Map<number, number> {
    const result = new Map<number, number>();
    for (const item of grid) {
      const parent = item.cell.parent;
      const centered = parent !== null && attr(parent, 'align').toLowerCase() === 'center';
      if (item.cell.tag !== 'th' && !centered) {
        continue;
      }
      const day = this.chineseDay(elementText(item.cell));
      if (day < 1 || day > 7) {
        continue;
      }
      result.set(item.column, day);
    }
    return result;
  }

  private addSlots(output: JwCourseRecord[], name: string, room: string, teacher: string, day: number,
    nodeText: string, weekText: string, credit: number = 0, note: string = ''): void {
    if (isBlank(name) || day < 1 || day > 7) {
      return;
    }
    const weeks = this.weeks(weekText);
    const nodes = this.nodes(nodeText);
    for (const week of weeks) {
      for (const node of nodes) {
        output.push(createCourse(name.trim(), room.trim(), teacher.trim(), day,
          node.start, node.end, week.first, week.last, week.parity, '', '', credit, note.trim()));
      }
    }
  }

  private weeks(raw: string): WeekRange[] {
    return schoolWeekRanges(raw
      .replace(/、/g, ',')
      .replace(/;/g, ',')
      .replace(/；/g, ',')
      .replace(/~/g, '-')
      .replace(/～/g, '-'), true);
  }

  private nodes(raw: string): NodeRange[] {
    return schoolNodeRanges(raw
      .replace(/、/g, ',')
      .replace(/~/g, '-')
      .replace(/～/g, '-')
      .replace(/至/g, '-')
      .replace(/到/g, '-')
      .replace(/^第/, '')
      .replace(/节$/, '')
      .trim());
  }

  private lines(html: string): string[] {
    return splitBr(html);
  }

  private blocks(html: string): string[] {
    return html.split(/<br\s*\/?>\s*<br\s*\/?>/i);
  }

  private afterLabel(value: string): string {
    // Kotlin: value.substringAfter('：', value.substringAfter(':', value))
    const inner = substringAfterOrElse(value, ':', value);
    return substringAfterOrElse(value, '：', inner).trim();
  }

  private chineseDay(text: string): number {
    const value = removePrefix(removePrefix(text.trim(), '星期'), '周');
    switch (value) {
      case '一': return 1;
      case '二': return 2;
      case '三': return 3;
      case '四': return 4;
      case '五': return 5;
      case '六': return 6;
      case '日':
      case '天':
      case '七': return 7;
      default: return 0;
    }
  }

  private firstLine(): string | null {
    const match = /\r\n|\n|\r/.exec(this.source);
    return match === null ? this.source : this.source.substring(0, match.index);
  }

  private parseJsonArray(source: string): Object[] | null {
    const trimmed = source.trim();
    if (!trimmed.startsWith('[')) {
      return null;
    }
    try {
      const parsed = JSON.parse(trimmed) as Object[];
      if (!Array.isArray(parsed)) {
        return null;
      }
      return parsed;
    } catch (error) {
      console.error('JwPostgradSchoolParser: JSON array parse failed', error);
      return null;
    }
  }
}

/** The JavaScript identifier path grammar Kotlin builds from \p{L} classes. */
const JS_IDENTIFIER_PATH: string = '[A-Za-z_$\\u0080-\\uFFFF][A-Za-z0-9_$\\u0080-\\uFFFF]*' +
  '(?:\\s*\\.\\s*[A-Za-z_$\\u0080-\\uFFFF][A-Za-z0-9_$\\u0080-\\uFFFF]*)*';

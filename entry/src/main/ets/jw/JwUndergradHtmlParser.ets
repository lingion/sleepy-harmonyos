import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, explicitScheduleEnd,
  explicitSchedulePair, schoolWeekRanges, schoolNodeRanges, parseIntOrNull, isBlank,
  regexAll, regexEntire, regexContains, splitBr, elementText, selectAll, selectFirstOf, attr,
  hasAttr, elementChildren, directRows, descendants, courseTableCandidates, selectTables, NodeRange, WeekRange
} from './JwExplicitScheduleBounds';

const PAIR_LABELS: string[] = ['第一二节', '第三四节', '第五六节', '第七八节'];
const NUA_AJC_COLUMNS: string[] = ['kcm', 'week', 'unit', 'weekly', 'lsjs', 'roomid', 'jsm'];
const JAVTC_SELECTOR: string = 'table[border=1][width=98%]';
const QMU_PARITY: string[] = ['单周', '双周', '全周', '单', '双'];
const BRACKET_PATTERN: RegExp = /\[([^]]*)]/;

/**
 * Port of the Android JwUndergradHtmlParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwUndergradHtmlParser.kt
 */
export class JwUndergradHtmlParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUndergradHtmlParser';
  }
  private readonly protocol: string;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  override generateCourseList(): JwCourse[] {
    switch (this.protocol) {
      case 'jmucy':
        return this.firstSemester('#ctl00_ContentPlaceHolder3_ScheduleTable',
          (table: SimpleHtmlElement): JwCourseRecord[] => this.parseJmucy(table));
      case 'nuaajc': {
        const doc = parseHtml(this.source);
        return courseTableCandidates(selectAll(doc, 'table'), selectTables(doc, '#GrwCourseTablePrint'),
          (table: SimpleHtmlElement): JwCourseRecord[] => this.parseNuaajc(table));
      }
      case 'qmu':
        return this.firstSemester('table[frame=box]',
          (table: SimpleHtmlElement): JwCourseRecord[] => this.parseQmu(table));
      case 'javtc': {
        const doc = parseHtml(this.source);
        return courseTableCandidates(selectAll(doc, 'table'), selectTables(doc, JAVTC_SELECTOR),
          (table: SimpleHtmlElement): JwCourseRecord[] => this.parseJavtc(table));
      }
      case 'hitsz':
        return this.parseHitsz();
      default:
        return [];
    }
  }

  private text(raw: string): string {
    return parseHtml(raw).text().trim();
  }

  private firstSemester(selector: string,
    parse: (table: SimpleHtmlElement) => JwCourseRecord[]): JwCourseRecord[] {
    for (const fragment of this.source.split(/<head>|<\/head>/)) {
      let hasCourses = false;
      const doc = parseHtml(fragment);
      const result = courseTableCandidates(selectAll(doc, 'table'), selectTables(doc, selector),
        (table: SimpleHtmlElement): JwCourseRecord[] => {
          const parsed = parse(table);
          if (parsed.length > 0) {
            hasCourses = true;
          }
          return parsed;
        });
      // Conflicting layouts in this semester must not select a later semester.
      if (hasCourses) {
        return result;
      }
    }
    return [];
  }

  private rows(table: SimpleHtmlElement): SimpleHtmlElement[] {
    return directRows(table);
  }

  private cells(row: SimpleHtmlElement): SimpleHtmlElement[] {
    return elementChildren(row).filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
  }

  private isMerged(cell: SimpleHtmlElement): boolean {
    if (hasAttr(cell, 'rowspan') && parseIntOrNull(attr(cell, 'rowspan')) !== 1) {
      return true;
    }
    if (hasAttr(cell, 'colspan') && parseIntOrNull(attr(cell, 'colspan')) !== 1) {
      return true;
    }
    return false;
  }

  private parseJmucy(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const named = table.id === 'ctl00_ContentPlaceHolder3_ScheduleTable';
    const rows = this.rows(table);
    if (!named) {
      for (let index = 1; index < rows.length; index++) {
        let merged = false;
        for (const cell of this.cells(rows[index])) {
          if (this.isMerged(cell)) {
            merged = true;
            break;
          }
        }
        if (merged) {
          return output;
        }
      }
    }
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      const nodes = explicitSchedulePair(rowIndex);
      if (nodes === null) {
        continue;
      }
      const cells = this.cells(rows[rowIndex]);
      if (cells.length === 0) {
        continue;
      }
      const label = elementText(cells[0]);
      const expectedLabel = rowIndex - 1 >= 0 && rowIndex - 1 < PAIR_LABELS.length ?
        PAIR_LABELS[rowIndex - 1] : null;
      if (!named && label !== '节次' && (expectedLabel === null || label !== expectedLabel)) {
        continue;
      }
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7) {
          continue;
        }
        const cell = cells[day];
        if (selectFirstOf(cell, 'table') !== null) {
          continue;
        }
        for (const block of elementText(cell).split('★')) {
          const fields = block.trim().split(' ');
          if (fields.length < 3 || (!named && fields.length > 4)) {
            continue;
          }
          const room = fields.length > 3 ? fields[1] : '';
          const teacher = fields[fields.length - 2];
          const weeks = fields[fields.length - 1];
          if (!named && weeks.indexOf('周') < 0) {
            continue;
          }
          for (const range of schoolWeekRanges(weeks)) {
            output.push(createCourse(fields[0], room, teacher, day, nodes.start, nodes.end,
              range.first, range.last, range.parity, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  private parseNuaajc(table: SimpleHtmlElement): JwCourseRecord[] {
    const rows = this.rows(table);
    let header: SimpleHtmlElement | null = null;
    for (const row of rows) {
      let matched = false;
      for (const child of elementChildren(row)) {
        if (child.tag === 'th' && NUA_AJC_COLUMNS.indexOf(elementText(child)) >= 0) {
          matched = true;
          break;
        }
      }
      if (matched) {
        if (header !== null) {
          return [];
        }
        header = row;
      }
    }
    if (header === null) {
      return [];
    }
    for (const child of elementChildren(header)) {
      if (this.isMerged(child)) {
        return [];
      }
    }
    const columns = new Map<string, number>();
    const headerChildren = elementChildren(header);
    for (let index = 0; index < headerChildren.length; index++) {
      const cell = headerChildren[index];
      if (cell.tag !== 'th' || selectFirstOf(cell, 'table') !== null) {
        continue;
      }
      const key = elementText(cell);
      if (NUA_AJC_COLUMNS.indexOf(key) >= 0) {
        if (columns.has(key)) {
          return [];
        }
        columns.set(key, index);
      }
    }
    const required: string[] = ['kcm', 'week', 'unit', 'weekly'];
    for (const key of required) {
      if (!columns.has(key)) {
        return [];
      }
    }
    const output: JwCourseRecord[] = [];
    const headerIndex = rows.indexOf(header);
    for (let rowIndex = headerIndex + 1; rowIndex < rows.length; rowIndex++) {
      const row = rows[rowIndex];
      const cells = this.cells(row);
      for (const cell of cells) {
        if (this.isMerged(cell)) {
          return [];
        }
      }
      if (cells.length !== elementChildren(row).length) {
        continue;
      }
      for (const cell of cells) {
        if (selectFirstOf(cell, 'table') !== null) {
          return [];
        }
      }
      const value = (key: string): string => {
        const index = columns.get(key);
        if (index === undefined) {
          return '';
        }
        return index < cells.length ? elementText(cells[index]).trim() : '';
      };
      const name = value('kcm');
      if (name.length === 0) {
        continue;
      }
      const day = parseIntOrNull(value('week'));
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      const node = parseIntOrNull(value('unit'));
      if (node === null) {
        continue;
      }
      const lengthText = value('lsjs');
      const length = parseIntOrNull(lengthText.length > 0 ? lengthText : '1');
      if (length === null) {
        continue;
      }
      const last = explicitScheduleEnd(node, length);
      if (last === null) {
        continue;
      }
      for (const range of schoolWeekRanges(value('weekly'))) {
        output.push(createCourse(name, value('roomid'), value('jsm'), day, node, last,
          range.first, range.last, range.parity, '', '', 0, ''));
      }
    }
    return output;
  }

  private parseQmu(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    let group = 0;
    const named = attr(table, 'frame').toLowerCase() === 'box';
    for (const row of this.rows(table)) {
      const cells = this.cells(row).filter((cell: SimpleHtmlElement): boolean =>
        attr(cell, 'valign').toLowerCase() === 'top');
      if (cells.length === 0) {
        continue;
      }
      if (!named) {
        for (const cell of cells) {
          if (this.isMerged(cell)) {
            return [];
          }
        }
      }
      group++;
      const nodes = explicitSchedulePair(group);
      if (nodes === null) {
        break;
      }
      for (let dayIndex = 0; dayIndex < Math.min(cells.length, 7); dayIndex++) {
        const cell = cells[dayIndex];
        if (selectFirstOf(cell, 'table') !== null) {
          continue;
        }
        // Android splits on the literal lowercase "<br>" here, not the general <br\s*/?> form.
        const lines = cell.html().split('<br>').map((line: string): string => this.text(line));
        for (let index = 3; index < lines.length; index++) {
          const timing = regexEntire(lines[index], /([0-9.\-]+)周\s+([^ ]*)\s+([0-9]+)节/);
          if (timing === null) {
            continue;
          }
          if (lines[index - 3].length === 0) {
            continue;
          }
          if (!named && QMU_PARITY.indexOf(timing[2]) < 0) {
            continue;
          }
          const lengthValue = parseIntOrNull(timing[3]);
          if (lengthValue === null) {
            continue;
          }
          const length = Math.min(lengthValue, 2);
          const last = explicitScheduleEnd(nodes.start, length);
          if (last === null) {
            continue;
          }
          let parity = 0;
          if (timing[2].indexOf('单') >= 0) {
            parity = 1;
          } else if (timing[2].indexOf('双') >= 0) {
            parity = 2;
          }
          for (const range of schoolWeekRanges(timing[1].replace(/\./g, ','))) {
            output.push(createCourse(lines[index - 3], lines[index - 1], lines[index - 2],
              dayIndex + 1, nodes.start, last, range.first, range.last, parity, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  private parseJavtc(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const named = this.isJavtcTable(table);
    const rows = this.rows(table);
    for (let rowIndex = 1; rowIndex < rows.length; rowIndex++) {
      const cells = this.cells(rows[rowIndex]);
      if (!named) {
        for (const cell of cells) {
          if (this.isMerged(cell)) {
            return [];
          }
        }
      }
      if (cells.length < 8) {
        continue;
      }
      let pair = -1;
      for (let index = 0; index < PAIR_LABELS.length; index++) {
        if (elementText(cells[0]).indexOf(PAIR_LABELS[index]) >= 0) {
          pair = index;
          break;
        }
      }
      if (pair < 0) {
        continue;
      }
      for (let day = 1; day <= 7; day++) {
        for (const link of selectAll(cells[day], 'a[title]')) {
          if (this.closestTableOf(link) !== table) {
            continue;
          }
          const fields = attr(link, 'title').split('\n').map((line: string): string => line.trim());
          if (fields.length < 8) {
            continue;
          }
          if (!named && !(fields[2].startsWith('课程名称：') && fields[3].startsWith('授课教师：') &&
            fields[5].startsWith('上课周次：') && fields[6].startsWith('开课地点：'))) {
            continue;
          }
          const name = this.substringAfterLast(fields[2], '课程名称：');
          if (isBlank(name)) {
            continue;
          }
          const teacher = this.substringAfterLast(fields[3], '授课教师：');
          const room = this.substringAfterLast(fields[6], '开课地点：');
          for (const range of schoolWeekRanges(this.substringAfterLast(fields[5], '上课周次：'))) {
            output.push(createCourse(name, room, teacher, day, pair * 2 + 1, pair * 2 + 2,
              range.first, range.last, range.parity, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  private substringAfterLast(text: string, separator: string): string {
    const index = text.lastIndexOf(separator);
    return index < 0 ? text : text.substring(index + separator.length);
  }

  private isJavtcTable(table: SimpleHtmlElement): boolean {
    if (table.tag !== 'table') {
      return false;
    }
    if (attr(table, 'border') !== '1') {
      return false;
    }
    return attr(table, 'width') === '98%';
  }

  private closestTableOf(element: SimpleHtmlElement): SimpleHtmlElement | null {
    let current: SimpleHtmlElement | null = element;
    while (current !== null) {
      if (current.tag === 'table') {
        return current;
      }
      current = current.parent;
    }
    return null;
  }

  private parseHitsz(): JwCourseRecord[] {
    // Each tbody is a complete layout. Give sibling bodies separate tables for candidate selection.
    const doc = parseHtml(this.source);
    const container = new SimpleHtmlElement();
    container.tag = 'div';
    for (const body of selectAll(doc, 'tbody')) {
      const table = new SimpleHtmlElement();
      table.tag = 'table';
      if (this.closestWithClass(body, 'ivu-table-tbody') !== null) {
        table.attributes['class'] = 'ivu-table-tbody';
      }
      body.parent = table;
      table.children.push(body);
      container.children.push(table);
    }
    return courseTableCandidates(selectAll(container, 'table'),
      selectTables(container, 'table.ivu-table-tbody'),
      (table: SimpleHtmlElement): JwCourseRecord[] => this.hitszTable(table));
  }

  private closestWithClass(element: SimpleHtmlElement, className: string): SimpleHtmlElement | null {
    let current: SimpleHtmlElement | null = element;
    while (current !== null) {
      const classes = current.className.split(/\s+/);
      if (classes.indexOf(className) >= 0) {
        return current;
      }
      current = current.parent;
    }
    return null;
  }

  private hitszTable(table: SimpleHtmlElement): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    const rows = this.rows(table);
    const namedBody = table.className.split(/\s+/).indexOf('ivu-table-tbody') >= 0;
    if (!namedBody) {
      for (const row of rows) {
        for (const cell of this.cells(row)) {
          if (this.isMerged(cell)) {
            return [];
          }
        }
      }
    }
    for (const row of rows) {
      const cells = this.cells(row);
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7) {
          continue;
        }
        const cell = cells[day];
        if (selectFirstOf(cell, 'table') !== null) {
          continue;
        }
        for (const card of this.hitszCards(cell)) {
          const namedCard = card.className.split(/\s+/).indexOf('ivu-card-body') >= 0;
          if (!namedCard && elementChildren(card).length !== 0) {
            continue;
          }
          if (card.parent !== null && this.closestWithClass(card.parent, 'ivu-card-body') !== null) {
            continue;
          }
          const fields = elementText(card).split(' ');
          if (fields.length < 3) {
            continue;
          }
          const lab = fields[0].startsWith('【实验】');
          const timing = fields[fields.length - 2];
          const bracketValues: string[] = [];
          for (const match of regexAll(timing, BRACKET_PATTERN)) {
            bracketValues.push(match[1]);
          }
          if (bracketValues.length < 2) {
            continue;
          }
          const nodeText = lab ? bracketValues[0] : fields[fields.length - 1];
          const weekText = lab ? bracketValues[bracketValues.length - 1] : bracketValues[0];
          if (!namedBody || !namedCard) {
            if (!regexContains(timing, /\[[^\[\]]+]\[[^\[\]]*]/) ||
              weekText.indexOf('周') < 0 ||
              !nodeText.startsWith('第') || !nodeText.endsWith('节')) {
              continue;
            }
            if (lab && (fields.length !== 3 ||
              regexEntire(fields[fields.length - 1], BRACKET_PATTERN) === null)) {
              continue;
            }
            if (!lab && (fields.length !== 4 || regexEntire(fields[1], BRACKET_PATTERN) === null)) {
              continue;
            }
          }
          const nodes = schoolNodeRanges(nodeText.replace(/^第/, '').replace(/节$/, ''))
            .filter((node: NodeRange): boolean =>
              node.end <= EXPLICIT_SCHEDULE_RESOURCE_BOUND);
          let room = '';
          if (lab) {
            room = this.removeSurrounding(fields[fields.length - 1], '[', ']');
          } else {
            room = bracketValues[bracketValues.length - 1];
          }
          let teacher = '';
          if (!lab && fields.length >= 3) {
            teacher = this.removeSurrounding(fields[fields.length - 3], '[', ']');
          }
          for (const range of schoolWeekRanges(weekText)) {
            for (const node of nodes) {
              output.push(createCourse(fields[0], room, teacher, day, node.start, node.end,
                range.first, range.last, range.parity, '', '', 0, ''));
            }
          }
        }
      }
    }
    return output;
  }

  /** Jsoup's cell.select(".ivu-card-body, div"): every div plus any card body, document order. */
  private hitszCards(cell: SimpleHtmlElement): SimpleHtmlElement[] {
    const result: SimpleHtmlElement[] = [];
    for (const candidate of descendants(cell)) {
      const classes = candidate.className.split(/\s+/);
      if (candidate.tag === 'div' || classes.indexOf('ivu-card-body') >= 0) {
        result.push(candidate);
      }
    }
    return result;
  }

  private removeSurrounding(text: string, prefix: string, suffix: string): string {
    let result = text;
    if (result.startsWith(prefix)) {
      result = result.substring(prefix.length);
    }
    if (result.endsWith(suffix) && result.length >= suffix.length) {
      result = result.substring(0, result.length - suffix.length);
    }
    return result;
  }
}

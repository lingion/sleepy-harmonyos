import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { SourcePeriodRow } from './JwExplicitScheduleBounds';
import {
  createCourse, JwCourseRecord, parseIntOrNull, parseFloatOrNull,
  isBlank, substringBefore, substringAfter, substringAfterLast, substringBeforeLast, removePrefix,
  removeSuffix, regexFirst, regexAll, regexEntire, regexContains, splitBr, elementText, ownText, selectAll,
  selectFirstOf, attr, hasAttr, elementChildren, NodeRange, WeekRange, TeacherCredit
} from './JwExplicitScheduleBounds';

/** One course plan row of the HQU CoursePlanTable. */
interface Plan {
  name: string;
  teacher: string;
  credit: number;
}

/**
 * Port of the Android JwUndergradBHtmlParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwUndergradBHtmlParser.kt
 */
export class JwUndergradBHtmlParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUndergradBHtmlParser';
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
      case 'huat':
        parsed = this.huat();
        break;
      case 'seu_2017':
        parsed = this.seu2017();
        break;
      case 'shu2024':
        parsed = this.shu2024();
        break;
      case 'tju':
        parsed = this.tju();
        break;
      case 'hqu':
        parsed = this.hqu();
        break;
      case 'changzhou':
        parsed = this.changzhou();
        break;
      default:
        parsed = [];
        break;
    }
    return parsed.filter((course: JwCourseRecord): boolean => JwUndergradBHtmlParser.valid(course));
  }

  private text(html: string): string {
    return parseHtml(html).text().trim();
  }

  private lines(cell: SimpleHtmlElement): string[] {
    return splitBr(cell.html());
  }

  private huat(): JwCourseRecord[] {
    const table = this.document().getElementById('ctl00_ContentPlaceHolder1_CourseTable');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const rows = selectAll(table, '[valign=middle]');
    for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      let day = 0;
      for (const cell of elementChildren(rows[rowIndex])) {
        if (hasAttr(cell, 'align')) {
          continue;
        }
        day++;
        for (const body of selectAll(cell, 'tbody')) {
          const raw = elementText(body);
          const value = raw.replace(/([0-9]+)-([0-9]+周[（）全半]*)$/, '$1 - $2');
          const fields = value.trim().split(' ');
          if (fields.length < 5) {
            continue;
          }
          const startWeek = parseIntOrNull(fields[fields.length - 3]);
          if (startWeek === null) {
            continue;
          }
          const endWeek = parseIntOrNull(fields[fields.length - 1].replace(/[周（）全半]/g, ''));
          if (endWeek === null) {
            continue;
          }
          let teacher = '未知教师';
          let room = '未知教室';
          if (fields.length === 6) {
            if (fields[fields.length - 4].indexOf('H') >= 0) {
              teacher = fields[1];
            } else {
              room = fields[2];
            }
          } else if (fields.length === 7) {
            teacher = fields[1];
            room = fields[3];
          } else if (fields.length > 7) {
            const candidate = fields[fields.length - 4];
            const hasRoom = /^[0-9]{4}$/.test(candidate);
            if (hasRoom) {
              room = candidate;
            }
            const parts: string[] = [];
            const from = hasRoom ? 1 : 1;
            const to = hasRoom ? fields.length - 5 : fields.length - 4;
            for (let index = from; index < to; index++) {
              parts.push(fields[index]);
            }
            teacher = parts.join(' ');
          }
          // Kotlin computes the start index in Long and rejects the overflow case.
          const startWide = rowIndex * 2 + 1;
          if (startWide > 2147483647) {
            continue;
          }
          const start = startWide;
          const end = JwUndergradBHtmlParser.endNode(start, rowIndex === 4 ? 3 : 2);
          if (end === null) {
            continue;
          }
          output.push(createCourse(fields[0], room, teacher, day, start, end, startWeek, endWeek,
            0, '', '', 0, ''));
        }
      }
    }
    return output;
  }

  private seu2017(): JwCourseRecord[] {
    const tables = selectAll(this.document(), '.tableline');
    if (tables.length < 2) {
      return [];
    }
    const teachers = new Map<string, TeacherCredit>();
    const firstRows = selectAll(tables[0], 'tr');
    for (let index = 1; index < firstRows.length; index++) {
      const cells = selectAll(firstRows[index], 'td');
      if (cells.length >= 4) {
        const creditValue = parseFloatOrNull(elementText(cells[3]).trim());
        const entry: TeacherCredit = {
          teacher: elementText(cells[2]).trim(),
          credit: creditValue === null ? 0 : creditValue
        };
        teachers.set(elementText(cells[1]).trim(), entry);
      }
    }
    const output: JwCourseRecord[] = [];
    const headers: string[] = ['时间', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六',
      '星期日', '早晨', '上午', '下午', '晚上'];
    const lastRows = selectAll(tables[tables.length - 1], 'tr');
    for (let index = 1; index < lastRows.length; index++) {
      let day = 0;
      for (const cell of selectAll(lastRows[index], 'td')) {
        if (headers.indexOf(elementText(cell).trim()) >= 0) {
          continue;
        }
        const fields = this.lines(cell);
        for (let chunk = 0; chunk + 2 < fields.length; chunk += 3) {
          const entry: string[] = fields.slice(chunk, chunk + 3);
          if (entry.length !== 3) {
            continue;
          }
          const timing = regexEntire(entry[1], /\[([^]]+)周]([^节]+)节/);
          if (timing === null) {
            continue;
          }
          const nodes = JwUndergradBHtmlParser.range(timing[2]);
          if (nodes === null) {
            continue;
          }
          const name = entry[0];
          const plan = teachers.get(name);
          const teacher = plan === undefined ? '' : plan.teacher;
          const credit = plan === undefined ? 0 : plan.credit;
          let parity = 0;
          if (entry[2].indexOf('(单)') >= 0) {
            parity = 1;
          } else if (entry[2].indexOf('(双)') >= 0) {
            parity = 2;
          }
          const room = entry[2].replace('(单)', '').replace('(双)', '');
          for (const range of JwUndergradBHtmlParser.weeks(timing[1])) {
            output.push(createCourse(name, room, teacher, day, nodes.start, nodes.end,
              range.first, range.last, parity, '', '', credit, ''));
          }
        }
        day++;
      }
    }
    return output;
  }

  private shu2024(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const card of selectAll(this.document(), 'div.arranged-content div.el-card.arranged-course-card')) {
      const fields = new Map<string, string>();
      for (const item of selectAll(card, 'div.card-item.cv-clearfix')) {
        const label = selectFirstOf(item, 'div.label.cv-pull-left');
        const value = selectFirstOf(item, 'div.value.cv-pull-left');
        const key = label === null ? '' : elementText(label).trim().replace(/:$/, '');
        fields.set(key, value === null ? '' : elementText(value).trim());
      }
      const creditValue = parseFloatOrNull(fields.get('学分') ?? '');
      const courses = this.shuCourses(fields.get('课程名') ?? '', fields.get('上课教师') ?? '',
        fields.get('上课地点') ?? '', fields.get('上课时间') ?? '',
        creditValue === null ? 0 : creditValue);
      for (const course of courses) {
        output.push(course);
      }
    }
    if (output.length > 0) {
      return output;
    }
    for (const row of selectAll(this.document(),
      'div.arranged-content table.el-table__body tbody tr.el-table__row')) {
      const cells = selectAll(row, 'td');
      if (cells.length < 11) {
        continue;
      }
      const creditValue = parseFloatOrNull(elementText(cells[3]).trim());
      const courses = this.shuCourses(elementText(cells[1]).trim(), elementText(cells[5]).trim(),
        elementText(cells[7]).trim(), elementText(cells[6]).trim(),
        creditValue === null ? 0 : creditValue);
      for (const course of courses) {
        output.push(course);
      }
    }
    return output;
  }

  private shuCourses(name: string, teacher: string, room: string, timing: string,
    credit: number): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const part of timing.split(/\s+/)) {
      if (isBlank(part)) {
        continue;
      }
      const match = regexEntire(part, /([一二三四五六日])([0-9]+)-([0-9]+)([单双]?)(?:\(([^()]*)\))?([单双]?)/);
      if (match === null) {
        continue;
      }
      if (match[4].length > 0 && match[6].length > 0) {
        continue;
      }
      let parity = 0;
      const parityText = match[4] + match[6];
      if (parityText === '单') {
        parity = 1;
      } else if (parityText === '双') {
        parity = 2;
      }
      const rawWeeks = match[5];
      let parsed: NodeRange[] = [];
      if (rawWeeks.trim().length === 0) {
        parsed = [{ start: 1, end: 10 }];
      } else {
        let failed = false;
        const segments: NodeRange[] = [];
        for (const segment of rawWeeks.split(',')) {
          const token = regexEntire(segment, /(?:第)?([0-9]+(?:[-~][0-9]+)?)(?:周)?/);
          if (token === null) {
            failed = true;
            break;
          }
          const range = JwUndergradBHtmlParser.range(token[1]);
          if (range === null) {
            failed = true;
            break;
          }
          segments.push(range);
        }
        if (failed) {
          continue;
        }
        parsed = segments;
      }
      const day = '一二三四五六日'.indexOf(match[1]) + 1;
      const nodes = JwUndergradBHtmlParser.range(match[2] + '-' + match[3]);
      if (nodes === null) {
        continue;
      }
      // Merge intervals without expanding individual weeks; sparse holes remain absent.
      for (const range of JwUndergradBHtmlParser.mergeRanges(parsed)) {
        output.push(createCourse(name, room, teacher, day, nodes.start, nodes.end,
          range.start, range.end, parity, '', '', credit, ''));
      }
    }
    return output;
  }

  /** The Android tableName(): a derived academic-term label for the SHU variant. */
  tableName(): string | null {
    if (this.protocol !== 'shu2024') {
      return null;
    }
    const spans = selectAll(this.document(), 'a.gologin-btn span.el-link--inner');
    const title = spans.length > 0 ? ownText(spans[0]) : '';
    const match = regexFirst(title, /(\d{4})-(\d{4})学年(\S+)季学期/);
    if (match === null) {
      return null;
    }
    return match[1].slice(match[1].length - 2) + '-' + match[2].slice(match[2].length - 2) + match[3];
  }

  private tju(): JwCourseRecord[] {
    const headerTable = selectFirstOf(this.document(), '.el-table__header');
    if (headerTable === null) {
      return [];
    }
    const headers: string[] = [];
    for (const header of selectAll(headerTable, 'th')) {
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
    const teacherColumn = column('教师');
    if (nameColumn < 0 || teacherColumn < 0) {
      return [];
    }
    const timingColumn = column('上课时间');
    const arrangeColumn = column('教学安排');
    const roomColumn = column('上课地点');
    const creditColumn = column('学分');
    const noteColumn = column('备注');
    const bodyTable = selectFirstOf(this.document(), '.el-table__body');
    const output: JwCourseRecord[] = [];
    if (bodyTable === null) {
      return output;
    }
    for (const row of selectAll(bodyTable, 'tr')) {
      const cells = selectAll(row, 'td');
      const value = (index: number): string =>
        index >= 0 && index < cells.length ? elementText(cells[index]).trim() : '';
      let timing = value(timingColumn);
      if (timing.length === 0) {
        timing = value(arrangeColumn);
      }
      for (const part of timing.split(',星期')) {
        const match = regexEntire(part.trim(),
          /(?:星期)?([一二三四五六日天])\s+(\d+(?:-\d+)?)节\[([^]]+)](.*)/);
        if (match === null) {
          continue;
        }
        const day = '一二三四五六日'.indexOf(match[1].replace(/天/g, '日')) + 1;
        const nodes = JwUndergradBHtmlParser.range(match[2]);
        if (nodes === null) {
          continue;
        }
        const teacherParts: string[] = [];
        for (const piece of value(teacherColumn).split(/\(.*?\)/)) {
          if (piece.length > 0) {
            teacherParts.push(piece);
          }
        }
        const teacher = teacherParts.join(',');
        const room = roomColumn < 0 ? match[4] : value(roomColumn);
        const creditValue = parseFloatOrNull(value(creditColumn));
        for (const range of JwUndergradBHtmlParser.weeks(match[3])) {
          output.push(createCourse(value(nameColumn), room, teacher, day, nodes.start, nodes.end,
            range.first, range.last, range.parity, '', '',
            creditValue === null ? 0 : creditValue, value(noteColumn)));
        }
      }
    }
    return output;
  }

  private hqu(): JwCourseRecord[] {
    const plans: Plan[] = [];
    const planTable = this.document().getElementById('CoursePlanTable');
    if (planTable !== null) {
      for (const row of selectAll(planTable, 'tr')) {
        const cells = selectAll(row, 'td');
        if (cells.length < 3 || isBlank(elementText(cells[0]))) {
          continue;
        }
        const creditValue = parseFloatOrNull(elementText(cells[2]).trim());
        plans.push({
          name: elementText(cells[0]).trim(),
          teacher: elementText(cells[1]).trim(),
          credit: creditValue === null ? 0 : creditValue
        });
      }
    }
    const output: JwCourseRecord[] = [];
    const arrangeTable = this.document().getElementById('ArrangeTable');
    if (arrangeTable === null) {
      return output;
    }
    const rows = selectAll(arrangeTable, 'tr');
    for (let day = 0; day < rows.length; day++) {
      if (day === 0) {
        continue;
      }
      const cells = selectAll(rows[day], 'td');
      for (let column = 0; column < cells.length; column++) {
        if (column === 0) {
          continue;
        }
        const parts: string[] = [];
        for (const div of selectAll(cells[column], 'div')) {
          parts.push(elementText(div).trim());
        }
        if (parts.length === 0) {
          continue;
        }
        const candidates: Plan[] = [];
        for (const plan of plans) {
          if (parts[0].endsWith(plan.name) && candidates.indexOf(plan) < 0) {
            candidates.push(plan);
          }
        }
        let longestName = 0;
        for (const candidate of candidates) {
          if (candidate.name.length > longestName) {
            longestName = candidate.name.length;
          }
        }
        let plan: Plan | null = null;
        let matched = 0;
        for (const candidate of candidates) {
          if (candidate.name.length === longestName) {
            matched++;
            plan = candidate;
          }
        }
        if (matched !== 1) {
          plan = null;
        }
        const name = plan === null ? parts[0] : plan.name;
        let weekIndex = -1;
        for (let index = parts.length - 1; index >= 0; index--) {
          if (regexContains(parts[index], /\d+周/)) {
            weekIndex = index;
            break;
          }
        }
        if (weekIndex < 1) {
          continue;
        }
        let room = parts[weekIndex - 1];
        const start = (column - 1) * 2 + 1;
        const length = regexFirst(room, /\((\d+)节\)/);
        let count = 0;
        if (length !== null) {
          const parsed = parseIntOrNull(length[1]);
          if (parsed === null) {
            continue;
          }
          count = parsed;
        } else if (start < 11) {
          count = 2;
        } else {
          count = 3;
        }
        const end = JwUndergradBHtmlParser.endNode(start, count);
        if (end === null) {
          continue;
        }
        if (length !== null) {
          room = room.replace(length[0], '');
        }
        const cellHtml = cells[column].html();
        let parity = 0;
        if (cellHtml.indexOf('单周') >= 0) {
          parity = 1;
        } else if (cellHtml.indexOf('双周') >= 0) {
          parity = 2;
        }
        for (const range of JwUndergradBHtmlParser.weeks(substringBefore(parts[weekIndex], '周'))) {
          output.push(createCourse(name, room, plan === null ? '' : plan.teacher, day,
            start, end, range.first, range.last, parity, '', '',
            plan === null ? 0 : plan.credit, ''));
        }
      }
    }
    return output;
  }

  private changzhou(): JwCourseRecord[] {
    const teachers = new Map<string, string>();
    const teacherTable = this.document().getElementById('GVxkall');
    if (teacherTable !== null) {
      for (const row of selectAll(teacherTable, '.dg1-item')) {
        const cells = selectAll(row, 'td');
        if (cells.length >= 6) {
          teachers.set(elementText(cells[1]), elementText(cells[5]));
        }
      }
    }
    const output: JwCourseRecord[] = [];
    const grid = this.document().getElementById('GVxkkb');
    if (grid === null) {
      return output;
    }
    const rows = selectAll(grid, '.dg1-item');
    for (let node = 0; node < rows.length; node++) {
      const cells = selectAll(rows[node], 'td');
      for (let day = 0; day < cells.length; day++) {
        if (day === 0) {
          continue;
        }
        let prefix = '';
        for (const part of elementText(cells[day]).split('/')) {
          if (isBlank(part)) {
            continue;
          }
          const fields = part.trim().split(' ');
          if (fields.length !== 4) {
            prefix += part.trim() + '/';
            continue;
          }
          const ranges = JwUndergradBHtmlParser.weeks(fields[3]);
          if (ranges.length === 0) {
            prefix += part.trim() + '/';
            continue;
          }
          let parity = 0;
          if (fields[2] === '单') {
            parity = 1;
          } else if (fields[2] === '双') {
            parity = 2;
          }
          for (const range of ranges) {
            output.push(createCourse(prefix + fields[0], fields[1], teachers.get(fields[0]) ?? '',
              day, node + 1, node + 1, range.first, range.last, parity, '', '', 0, ''));
          }
          prefix = '';
        }
      }
    }
    return output;
  }

  /** Android companion: range(raw). */
  static range(raw: string): NodeRange | null {
    const match = regexEntire(raw.trim(), /([0-9]+)(?:\s*[-~]\s*([0-9]+))?/);
    if (match === null) {
      return null;
    }
    const first = parseIntOrNull(match[1]);
    if (first === null) {
      return null;
    }
    const lastText = match[2].length > 0 ? match[2] : match[1];
    const last = parseIntOrNull(lastText);
    if (last === null) {
      return null;
    }
    if (first <= 0 || last < first) {
      return null;
    }
    return { start: first, end: last };
  }

  /** Android companion: weeks(raw). */
  static weeks(raw: string): WeekRange[] {
    const output: WeekRange[] = [];
    for (const piece of raw.trim().split(/[,，、\\/ ]+/)) {
      const match = regexEntire(piece.trim(),
        /(?:第)?([0-9]+(?:[-~][0-9]+)?)(?:周)?(?:[（(]?([单双])[)）]?(?:周)?)?/);
      if (match === null) {
        return [];
      }
      const range = JwUndergradBHtmlParser.range(match[1]);
      if (range === null) {
        return [];
      }
      let parity = 0;
      if (match[2] === '单') {
        parity = 1;
      } else if (match[2] === '双') {
        parity = 2;
      }
      output.push({ first: range.start, last: range.end, parity: parity });
    }
    return output;
  }

  /** Android companion: endNode(start, length). */
  static endNode(start: number, length: number): number | null {
    if (start <= 0 || length <= 0) {
      return null;
    }
    const value = start + length - 1;
    if (value > 2147483647) {
      return null;
    }
    return value;
  }

  /** Android companion: mergeRanges(values). */
  static mergeRanges(values: NodeRange[]): NodeRange[] {
    const sorted = values.slice().sort((left: NodeRange,
      right: NodeRange): number => {
      if (left.start !== right.start) {
        return left.start - right.start;
      }
      return left.end - right.end;
    });
    const output: NodeRange[] = [];
    for (const value of sorted) {
      if (output.length > 0) {
        const previous = output[output.length - 1];
        if (value.start <= previous.end + 1) {
          output[output.length - 1] = {
            start: previous.start,
            end: Math.max(previous.end, value.end)
          };
          continue;
        }
      }
      output.push({ start: value.start, end: value.end });
    }
    return output;
  }

  /** Android companion: valid(course). */
  static valid(course: JwCourseRecord): boolean {
    if (isBlank(course.name) || course.day < 1 || course.day > 7 || course.startNode <= 0) {
      return false;
    }
    if (course.endNode < course.startNode || course.startWeek <= 0 || course.endWeek < course.startWeek) {
      return false;
    }
    if (course.type < 0 || course.type > 2) {
      return false;
    }
    if (course.type === 0) {
      return true;
    }
    return course.startWeek % 2 === course.type % 2 || course.endWeek > course.startWeek;
  }

  /** Android companion val shuPeriods — SHU2024 的来源作息默认表。 */
  static shuPeriods(): SourcePeriodRow[] {
    const times: string[] = ['08:00-08:45', '08:55-09:40', '10:00-10:45', '10:55-11:40',
      '13:00-13:45', '13:55-14:40', '15:00-15:45', '15:55-16:40', '18:00-18:45', '18:55-19:40',
      '20:00-20:45', '20:55-21:40'];
    const out: SourcePeriodRow[] = [];
    for (let index = 0; index < times.length; index++) {
      const time: string = times[index];
      const dash: number = time.indexOf('-');
      const row: SourcePeriodRow = {
        node: index + 1,
        start: dash < 0 ? time : time.substring(0, dash),
        end: dash < 0 ? '' : time.substring(dash + 1),
      };
      out.push(row);
    }
    return out;
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, parseIntOrNull, parseFloatOrNull,
  isBlank, substringAfter, substringBefore, removePrefix, regexFirst, regexAll, regexEntire,
  splitBr, elementText, selectAll, selectFirstOf, attr, elementChildren, substringAfterOrEmpty, NodeRange, WeekRange
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwSchoolGridParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwSchoolGridParser.kt
 */
export class JwSchoolGridParser extends JwParser {

  override nameForDiag(): string {
    return 'JwSchoolGridParser';
  }
  private readonly protocol: string;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  override generateCourseList(): JwCourse[] {
    let parsed: JwCourseRecord[] = [];
    switch (this.protocol) {
      case 'gxic':
        parsed = this.gxic();
        break;
      case 'gxnu':
        parsed = this.gxnu();
        break;
      case 'jxnu':
        parsed = this.jxnu();
        break;
      case 'nnutc':
        parsed = this.nnutc();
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
      for (let week = course.startWeek; week <= course.endWeek; week++) {
        if (course.type === 0 || week % 2 === course.type % 2) {
          return true;
        }
      }
      return false;
    });
  }

  private gxic(): JwCourseRecord[] {
    const table = selectFirstOf(parseHtml(this.source), 'table[width=98%]');
    if (table === null) {
      return [];
    }
    const headers: string[] = [];
    for (const header of selectAll(table, 'th')) {
      headers.push(elementText(header));
    }
    let sunday = -1;
    let monday = -1;
    for (let index = 0; index < headers.length; index++) {
      if (sunday < 0 && (headers[index].indexOf('星期天') >= 0 || headers[index].indexOf('星期日') >= 0)) {
        sunday = index;
      }
      if (monday < 0 && headers[index].indexOf('星期一') >= 0) {
        monday = index;
      }
    }
    const sundayFirst = sunday >= 0 && monday >= 0 && sunday < monday;
    const sections = new Map<string, number>();
    sections.set('第0102节', 1);
    sections.set('第0304节', 3);
    sections.set('第0506节', 5);
    sections.set('第0708节', 7);
    sections.set('第0910节', 9);
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(table, 'tr')) {
      const cells = selectAll(row, 'td');
      const first = cells.length > 0 ? sections.get(elementText(cells[0]).trim()) : undefined;
      if (first === undefined) {
        continue;
      }
      for (let column = 0; column < cells.length - 1; column++) {
        if (column > 6) {
          continue;
        }
        const day = sundayFirst ? (column === 0 ? 7 : column) : column + 1;
        for (const link of selectAll(cells[column + 1], 'a[title]')) {
          const name = this.linkName(link);
          const fields: string[] = attr(link, 'title').split(/\r\n|\r|\n/).map((line: string): string => line.trim());
          const field = (label: string): string | null => {
            for (const item of fields) {
              if (item.startsWith(label)) {
                return substringAfter(item, label).trim();
              }
            }
            return null;
          };
          const weeks = field('上课周次：');
          if (weeks === null) {
            continue;
          }
          const room = field('开课地点：') ?? '';
          const teacher = field('授课教师：') ?? '';
          for (const range of schoolWeekRanges(weeks)) {
            output.push(createCourse(name, room, teacher, day, first, first + 1,
              range.first, range.last, range.parity,
              this.gxicPeriods[(first - 1) * 2], this.gxicPeriods[(first - 1) * 2 + 1], 0, ''));
          }
        }
      }
    }
    return output;
  }

  /** The text before the first <br> inside the anchor. */
  private linkName(link: SimpleHtmlElement): string {
    const html = link.html();
    const index = html.search(/<br\s*\/?>/i);
    const head = index < 0 ? html : html.substring(0, index);
    return parseHtml(head).text().trim();
  }

  private gxnu(): JwCourseRecord[] {
    const table = parseHtml(this.source).getElementById('xkjbgzszGridIdGrid');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(table, 'tbody tr')) {
      const field = (key: string): string => {
        const cell = selectFirstOf(row, `td[aria-describedby=xkjbgzszGridIdGrid_${key}]`);
        return cell === null ? '' : elementText(cell).trim();
      };
      const name = field('kcmc');
      const teacher = field('rkjs');
      const creditValue = parseFloatOrNull(field('xf'));
      let credit = 0;
      if (creditValue !== null && isFinite(creditValue) && creditValue >= 0) {
        credit = creditValue;
      }
      const arrangements = field('sksjdd').split(/[;；]/);
      for (const arrangement of arrangements) {
        const match = regexEntire(arrangement.trim(),
          /(.+?)\s*星期([一二三四五六日天])\s+([0-9,，\-]+)节\s*【([^】]*)】/);
        if (match === null) {
          continue;
        }
        const day = '一二三四五六日'.indexOf(match[2].replace(/天/g, '日')) + 1;
        const weeks = schoolWeekRanges(match[1].trim().replace(/周$/, ''));
        const nodes = schoolNodeRanges(match[3]);
        for (const node of nodes) {
          for (const range of weeks) {
            output.push(createCourse(name, match[4].trim(), teacher, day, node.start, node.end,
              range.first, range.last, range.parity, '', '', credit, ''));
          }
        }
      }
    }
    return output;
  }

  private jxnu(): JwCourseRecord[] {
    const document = parseHtml(this.source);
    const teachers = new Map<string, string>();
    const grid = document.getElementById('_ctl1_dgStudentLesson');
    if (grid !== null) {
      for (const row of selectAll(grid, 'tr')) {
        const cells = selectAll(row, 'td');
        const name = cells.length > 1 ? elementText(cells[1]).trim() : '';
        if (name.length > 0) {
          let teacher = cells.length > 3 ? elementText(cells[3]).trim() : '';
          if (teacher.length === 0 && cells.length > 4) {
            teacher = elementText(cells[4]).trim();
          }
          teachers.set(name, teacher);
        }
      }
    }
    const table = document.getElementById('_ctl1_NewKcb');
    if (table === null) {
      return [];
    }
    const blocks = new Map<number, NodeRange>();
    blocks.set(1, { start: 1, end: 2 });
    blocks.set(2, { start: 3, end: 3 });
    blocks.set(3, { start: 4, end: 4 });
    blocks.set(4, { start: 5, end: 5 });
    blocks.set(6, { start: 6, end: 7 });
    blocks.set(7, { start: 8, end: 9 });
    blocks.set(8, { start: 10, end: 10 });
    const output: JwCourseRecord[] = [];
    const rows = selectAll(table, 'tr');
    for (let index = 0; index < rows.length; index++) {
      const nodes = blocks.get(index);
      if (nodes === undefined) {
        continue;
      }
      if (attr(rows[index], 'bgcolor').toLowerCase() === '#00ccff') {
        continue;
      }
      let day = 0;
      for (const cell of selectAll(rows[index], 'td')) {
        const bgcolor = attr(cell, 'bgcolor').toLowerCase();
        if (bgcolor === '#00ccff' || bgcolor === '#cccccc') {
          continue;
        }
        day++;
        const cards = selectAll(cell, 'div').filter((card: SimpleHtmlElement): boolean => {
          for (const child of elementChildren(card)) {
            if (child.tag === 'div') {
              return false;
            }
          }
          return true;
        });
        for (const card of cards) {
          const lines = this.lines(card);
          const name = lines.length > 0 ? lines[0] : '';
          let room = '';
          if (lines.length > 1) {
            room = substringBefore(substringAfterOrEmpty(lines[1], '('), ')').trim();
          }
          output.push(createCourse(name, room, teachers.get(name) ?? '', day,
            nodes.start, nodes.end, 1, 20, 0, '', '', 0, ''));
        }
      }
    }
    return output;
  }

  private nnutc(): JwCourseRecord[] {
    const body = selectFirstOf(parseHtml(this.source), 'tbody');
    if (body === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(body, 'tr')) {
      const cells = selectAll(row, 'td');
      for (let day = 0; day < cells.length; day++) {
        if (day < 1 || day > 7) {
          continue;
        }
        const cards = selectAll(cells[day], 'div[class]').filter((card: SimpleHtmlElement): boolean => {
          for (const child of elementChildren(card)) {
            if (child.tag === 'div' && child.attributes['class'] !== undefined) {
              return false;
            }
          }
          return true;
        });
        for (const card of cards) {
          const labels: string[] = [];
          for (const label of selectAll(card, 'label')) {
            labels.push(elementText(label).trim());
          }
          const icons: string[] = [];
          for (const icon of selectAll(card, 'svg')) {
            icons.push(attr(icon, 'data-icon'));
          }
          if (labels.length === 0 || labels.length !== icons.length) {
            continue;
          }
          const rawNodesMatch = regexEntire(labels[labels.length - 1], /第([0-9,，\-]+)节/);
          if (rawNodesMatch === null) {
            continue;
          }
          const nodes = schoolNodeRanges(rawNodesMatch[1]);
          const starts: number[] = [];
          for (let index = 0; index < icons.length; index++) {
            if (icons[index] === 'calculator') {
              starts.push(index);
            }
          }
          for (let segment = 0; segment < starts.length; segment++) {
            const begin = starts[segment];
            const until = segment + 1 < starts.length ? starts[segment + 1] : labels.length;
            let teacher = '';
            for (let index = begin; index < until; index++) {
              if (icons[index] === 'user') {
                teacher = labels[index];
                break;
              }
            }
            for (let index = begin; index < until; index++) {
              if (icons[index] !== 'environment') {
                continue;
              }
              const room = regexEntire(labels[index], /([^\[]*)\[([^]]+)]/);
              if (room === null) {
                continue;
              }
              const weeks = schoolWeekRanges(room[2], true);
              for (const node of nodes) {
                for (const range of weeks) {
                  output.push(createCourse(labels[begin], room[1].trim(), teacher, day,
                    node.start, node.end, range.first, range.last, range.parity, '', '', 0, ''));
                }
              }
            }
          }
        }
      }
    }
    return output;
  }

  private lines(element: SimpleHtmlElement): string[] {
    return splitBr(element.html());
  }

  private readonly gxicPeriods: string[] = [
    '08:40', '09:20', '09:30', '10:10', '10:30', '11:10', '11:20', '12:00',
    '14:30', '15:10', '15:20', '16:00', '16:10', '16:50', '17:00', '17:40',
    '19:40', '20:20', '20:30', '21:10'
  ];
}

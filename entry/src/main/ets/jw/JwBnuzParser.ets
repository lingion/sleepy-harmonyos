import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, selectAll, selectFirstOf, elementText, elementChildren, htmlToText,
  substringAfterLastOrEmpty, substringBeforeLast, substringAfterFirst, substringBefore
} from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * Port of the Android JwBnuzParser.kt.
 *
 * 北京师范大学珠海分校（BNUZ）解析器 — T3。
 *
 * 协议：JwProtocol.TYPE_BNUZ = "bnuz"
 * 上游：dIT8Zv/WakeupSchedule_BUPT (Apache-2.0) BNUZParser.kt
 *
 * 页面结构：table[id=table1]，列=星期(countDay 1..7)，行=节次。
 * 表头行 td="时间"/"星期一".. 被 OTHER_HEADER 跳过；纯数字 td 是节次行头。
 * 课程 td html 形如：
 *   <span>&nbsp;</span>课名<br>教师{1-16周}<br>教室(2节)<br>[教师{周次}<br>教室(2节)<br>]...
 *   substringAfter("</span>").substringBeforeLast("<br>").split("<br>")
 *   → infos[0]=课名, (infos[i], infos[i+1]) i=1,3,5.. = (教师+周次, 教室+节数) 对
 * 周次 item：含 '-' → 范围；单值 → start=end；含'单'→type=1 含'双'→type=2。
 *
 * 对上游偏离：table1 null 返回空；无 </span> 的 td 跳过；step 解析 toIntOrNull 防崩。
 */

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

/** The node number cell. */
const NODE_PATTERN: RegExp = /\d+/;
/** The table header cells that carry no schedule data. */
const OTHER_HEADER: string[] = [
  '时间', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日',
  '早晨', '上午', '下午', '晚上'
];
/** The modern schedule cell. */
const MODERN_CELL: RegExp = /^第?(.+?)周第\s*([0-9]+)(?:\s*-\s*([0-9]+))?\s*节/;
/** The modern room bracket. */
const MODERN_ROOM: RegExp = /\[([^\[\]]*)]/;
/** The modern week token. */
const MODERN_WEEK: RegExp = /^第?\s*([0-9]+)(?:\s*-\s*([0-9]+))?\s*(单|双)?$/;

export class JwBnuzParser extends JwParser {

  override nameForDiag(): string {
    return 'JwBnuzParser';
  }

  override generateCourseList(): JwCourse[] {
    const result: JwCourseRecord[] = [];
    const doc = parseHtml(this.source);
    const modern = selectFirstOf(doc, '#schedule tbody');
    if (modern !== null) {
      return this.parseModern(modern);
    }
    const table1 = doc.getElementById('table1');
    if (table1 === null) {
      return result;
    }
    const trs: SimpleHtmlElement[] = table1.getElementsByTag('tr');
    for (const tr of trs) {
      let node: number = 0;
      let countFlag: boolean = false;
      let countDay: number = 1;
      const tds: SimpleHtmlElement[] = tr.getElementsByTag('td');
      for (const td of tds) {
        const courseValue: string = elementText(td).trim();
        if (OTHER_HEADER.indexOf(courseValue) >= 0) {
          continue;
        }
        if (courseValue.length === 0) {
          if (countFlag) {
            countDay++;
          }
          continue;
        }
        if (NODE_PATTERN.test(courseValue) && /^[0-9]+$/.test(courseValue)) {
          node = parseInt(courseValue, 10);
          countFlag = true;
          continue;
        }

        const tdHtml: string = td.html();
        if (tdHtml.indexOf('</span>') < 0) {
          countDay++;
          continue;
        }
        const infos: string[] = this.infosOf(tdHtml);
        if (infos.length === 0) {
          countDay++;
          continue;
        }
        const courseName: string = infos[0];

        let i: number = 1;
        while (i < infos.length) {
          if (i + 1 >= infos.length) {
            break;
          }
          const teacherAndWeek: string = infos[i];
          const roomStr: string = infos[i + 1];
          if (teacherAndWeek.indexOf('{') < 0 || teacherAndWeek.indexOf('}') < 0) {
            i += 2;
            continue;
          }

          const teacher: string = substringBefore(teacherAndWeek, '{').trim();
          const weekStr: string = substringBefore(substringAfterFirst(teacherAndWeek, '{'), '}').trim();

          // B3 修复：无 "(N节)" 后缀时丢弃该 section（上游抛 NumberFormatException 整表崩）
          const stepText: string = substringBefore(substringAfterLastOrEmpty(roomStr, '('), '节').trim();
          const step: number = parseInt(stepText, 10);
          if (isNaN(step) || step <= 0 || node <= 0 || countDay < 1 || countDay > 7) {
            i += 2;
            continue;
          }
          const room: string = substringBeforeLast(roomStr, '(').trim();

          for (const run of JwBnuzParser.weekRuns(weekStr)) {
            result.push(createCourse(courseName, room, teacher, countDay,
              node, node + step - 1, run.first, run.last, run.type));
          }
          i += 2;
        }
        countDay++;
      }
    }
    return result;
  }

  /** The course name and the teacher/room pairs of one course cell. */
  private infosOf(tdHtml: string): string[] {
    const tail: string = substringBeforeLast(substringAfterFirst(tdHtml, '</span>'), '<br>');
    const parts: string[] = tail.split('<br>');
    const result: string[] = [];
    for (const part of parts) {
      const text: string = htmlToText(part).trim();
      if (text.length > 0) {
        result.push(text);
      }
    }
    return result;
  }

  /** The schedule paragraphs of a course cell: the first li's p[ng-repeat] children. */
  private paragraphsOf(course: SimpleHtmlElement): SimpleHtmlElement[] {
    const items: SimpleHtmlElement[] = selectAll(course, 'li');
    if (items.length === 0) {
      return [];
    }
    const result: SimpleHtmlElement[] = [];
    for (const paragraph of selectAll(items[0], 'p[ng-repeat]')) {
      result.push(paragraph);
    }
    return result;
  }

  /** The modern #schedule table: one row per weekday. */
  private parseModern(body: SimpleHtmlElement): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = elementChildren(body).filter(
      (child: SimpleHtmlElement): boolean => child.tag === 'tr');
    for (let index = 0; index < rows.length; index++) {
      const day: number = index + 1;
      if (day < 1 || day > 7) {
        continue;
      }
      const cells: SimpleHtmlElement[] = selectAll(rows[index], 'td div[ng-repeat="c in s.info"]');
      for (const course of cells) {
        const children: SimpleHtmlElement[] = elementChildren(course);
        const name: string = children.length > 0 ? elementText(children[0]).trim() : '';
        if (name.length === 0) {
          continue;
        }
        const paragraphs: SimpleHtmlElement[] = this.paragraphsOf(course);
        for (const paragraph of paragraphs) {
          const text: string = elementText(paragraph).trim();
          const schedule: RegExpExecArray | null = MODERN_CELL.exec(text);
          if (schedule === null) {
            continue;
          }
          const first: number = parseInt(schedule[2], 10);
          const lastText: string = schedule[3].length > 0 ? schedule[3] : schedule[2];
          const last: number = parseInt(lastText, 10);
          if (isNaN(first) || isNaN(last) || first <= 0 || last < first) {
            continue;
          }
          const roomMatch: RegExpExecArray | null = MODERN_ROOM.exec(text);
          const room: string = roomMatch === null ? '' : roomMatch[1];
          const spans: SimpleHtmlElement[] = selectAll(paragraph, 'span');
          const teacher: string = spans.length > 0 ? elementText(spans[spans.length - 1]).trim() : '';
          for (const run of JwBnuzParser.weekRuns(schedule[1])) {
            result.push(createCourse(name, room, teacher, day, first, last,
              run.first, run.last, run.type));
          }
        }
      }
    }
    return JwBnuzParser.distinct(result);
  }

  private static weekRuns(text: string): WeekTriple[] {
    const result: WeekTriple[] = [];
    for (const token of text.split(/[,，]/)) {
      const match: RegExpExecArray | null = MODERN_WEEK.exec(token.replace(/周/g, '').trim());
      if (match === null) {
        return [];
      }
      const from: number = parseInt(match[1], 10);
      const toText: string = match[2].length > 0 ? match[2] : match[1];
      const to: number = parseInt(toText, 10);
      if (isNaN(from) || isNaN(to) || from <= 0 || to < from) {
        return [];
      }
      const type: number = match[3] === '单' ? 1 : (match[3] === '双' ? 2 : 0);
      result.push({ first: from, last: to, type: type });
    }
    return result;
  }

  /** The distinct courses, keeping the first occurrence of each. */
  private static distinct(courses: JwCourseRecord[]): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const keys: string[] = [];
    for (const course of courses) {
      const key: string = course.name + '' + course.room + '' + course.teacher + '' +
        course.day.toString() + '' + course.startNode.toString() + '' + course.endNode.toString() +
        '' + course.startWeek.toString() + '' + course.endWeek.toString() + '' + course.type.toString();
      if (keys.indexOf(key) >= 0) {
        continue;
      }
      keys.push(key);
      result.push(course);
    }
    return result;
  }

  override confidence(): number {
    try {
      const doc = parseHtml(this.source);
      const table1 = doc.getElementById('table1');
      if (selectFirstOf(doc, '#schedule div[ng-repeat="c in s.info"]') !== null) {
        return 100;
      }
      if (table1 !== null && this.source.indexOf('</span>') >= 0) {
        return 100;
      }
      if (this.source.indexOf('es.bnuz') >= 0) {
        return 90;
      }
      if (table1 !== null) {
        return 70;
      }
      return 0;
    } catch (error) {
      console.error('JwBnuzParser: confidence failed', error);
      return 0;
    }
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    const doc = parseHtml(this.source);
    if (selectFirstOf(doc, '#schedule div[ng-repeat="c in s.info"]') !== null) {
      result.push('schedule-course-paragraphs');
    }
    if (this.source.indexOf('table1') >= 0) {
      result.push('id=table1');
    }
    if (this.source.indexOf('</span>') >= 0) {
      result.push('<span>课程名</span>');
    }
    if (this.source.indexOf('es.bnuz') >= 0) {
      result.push('URL=es.bnuz');
    }
    if (this.source.indexOf('{') >= 0 && this.source.indexOf('周') >= 0) {
      result.push('{N-M周}');
    }
    return result;
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, selectAll, selectFirstOf,
  regexEntire
} from './JwExplicitScheduleBounds';
import { mergeCourseWeeks, isValidTimeRange } from './JwParserSupport';

/**
 * Port of the Android JwNyistParser.kt.
 */
const NYIST_WEEKDAYS: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
const NYIST_WEEK_PATTERN: RegExp = /^第\[([0-9]+(?:-[0-9]+)?)\]周(\([单双]\))?$/;
const NYIST_TIME_PATTERN: RegExp =
  /^(.+?)\s+(周[一二三四五六日])\s+([0-9,，\-]+)节\s+([0-9]{2}:[0-9]{2})\s*[~～-]\s*([0-9]{2}:[0-9]{2})$/;

export class JwNyistParser extends JwParser {

  override nameForDiag(): string {
    return 'JwNyistParser';
  }
  private document: SimpleHtmlElement | null = null;
  private resolved: boolean = false;

  private documentRoot(): SimpleHtmlElement {
    if (!this.resolved) {
      this.resolved = true;
      this.document = parseHtml(this.source);
    }
    return this.document as SimpleHtmlElement;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const group of selectAll(this.documentRoot(), '.course-content')) {
      const nameElement: SimpleHtmlElement | null = selectFirstOf(group, '.name');
      const name: string = nameElement !== null ? nameElement.text().trim() : '';
      if (name.length === 0) {
        continue;
      }
      for (const item of selectAll(group, '.course-item-list')) {
        const timeElement: SimpleHtmlElement | null = selectFirstOf(item, 'div.time > p.content');
        const time: string = timeElement !== null ? timeElement.text().trim() : '';
        const match: RegExpExecArray | null = regexEntire(time, NYIST_TIME_PATTERN);
        if (match === null) {
          continue;
        }
        const day: number = NYIST_WEEKDAYS.indexOf(match[2]) + 1;
        if (day < 1 || day > 7) {
          continue;
        }
        const nodes = schoolNodeRanges(match[3]);
        const startTime: string = match[4];
        const endTime: string = match[5];
        if (!isValidTimeRange(startTime, endTime)) {
          continue;
        }
        const weeks: WeekRangeLocal[] = [];
        for (const token of match[1].trim().split(/\s+/)) {
          const week: RegExpExecArray | null = regexEntire(token, NYIST_WEEK_PATTERN);
          if (week === null) {
            weeks.push({ first: 0, last: 0, parity: 0 });
            continue;
          }
          const ranges = schoolWeekRanges(week[1] + week[2]);
          if (ranges.length === 0) {
            weeks.push({ first: 0, last: 0, parity: 0 });
            continue;
          }
          for (const range of ranges) {
            weeks.push({ first: range.first, last: range.last, parity: range.parity });
          }
        }
        let empty: boolean = false;
        for (const week of weeks) {
          if (week.first === 0) {
            empty = true;
            break;
          }
        }
        if (empty) {
          continue;
        }
        const teacherElement: SimpleHtmlElement | null = selectFirstOf(item, 'div.teacher > p.content');
        const teacher: string = teacherElement !== null ? teacherElement.text().trim() : '';
        const roomElement: SimpleHtmlElement | null = selectFirstOf(item, 'div.address > p.content');
        const room: string = roomElement !== null ? roomElement.text().trim() : '';
        for (const node of nodes) {
          for (const week of weeks) {
            output.push(createCourse(name, room, teacher, day, node.start, node.end,
              week.first, week.last, week.parity, startTime, endTime));
          }
        }
      }
    }
    return mergeCourseWeeks(output);
  }

  override confidence(): number {
    return selectFirstOf(this.documentRoot(), '.course-content .course-item-list') !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['NYIST/course-content'] : [];
  }
}

/** A local week triple used by the NYIST time block. */
interface WeekRangeLocal {
  first: number;
  last: number;
  parity: number;
}

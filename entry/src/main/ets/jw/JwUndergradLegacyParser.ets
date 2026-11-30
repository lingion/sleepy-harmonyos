import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, WeekRange,
  elementText, selectAll, selectFirstOf, regexFirst, regexEntire, regexAll,
  substringAfter, substringAfterLast, substringBefore, substringBeforeLast,
  parseIntOrNull, splitAny, distinctWeekRanges
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwUndergradLegacyParser.kt.
 */
export class JwUndergradLegacyParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUndergradLegacyParser';
  }
  private protocol: string;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  override generateCourseList(): JwCourse[] {
    let courses: JwCourseRecord[] = [];
    if (this.protocol === 'jnu') {
      courses = this.parseJnu();
    } else if (this.protocol === 'swust') {
      courses = this.parseSwust();
    } else if (this.protocol === 'bjtu') {
      courses = this.parseBjtuLegacy();
    } else {
      return [];
    }
    return courses.filter((course: JwCourseRecord): boolean =>
      course.name.trim().length > 0 && course.day >= 1 && course.day <= 7 &&
      course.startNode >= 1 && course.startNode <= EXPLICIT_SCHEDULE_RESOURCE_BOUND &&
      course.endNode >= course.startNode && course.endNode <= EXPLICIT_SCHEDULE_RESOURCE_BOUND &&
      course.startWeek >= 1 && course.startWeek <= 366 &&
      course.endWeek >= course.startWeek && course.endWeek <= 366 &&
      course.type >= 0 && course.type <= 2);
  }

  private parseJnu(): JwCourseRecord[] {
    const boundary: RegExpExecArray | null = /<\/html\s*>/i.exec(this.source);
    const remainder: string = boundary !== null
      ? this.source.substring(boundary.index + boundary[0].length) : '';
    const document: string = remainder.trim().length === 0 ? this.source : remainder;
    const end: RegExpExecArray | null = /<\/html\s*>/i.exec(document);
    if (end !== null && document.substring(end.index + end[0].length).trim().length > 0) {
      return [];
    }
    const doc: SimpleHtmlElement = parseHtml(document);
    const container: SimpleHtmlElement | null = doc.getElementById('oReportCell');
    if (container === null) {
      return [];
    }
    const report: SimpleHtmlElement | null = selectFirstOf(container, '.a8');
    if (report === null) {
      return [];
    }
    const rows: SimpleHtmlElement[] = selectAll(report, 'tr');
    if (rows.length < 10) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (let dayIndex = 3; dayIndex < 10; dayIndex++) {
      const cells: SimpleHtmlElement[] = selectAll(rows[dayIndex], 'td');
      for (let node = 0; node < cells.length; node++) {
        if (node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        // Jsoup 的 cell.select("div").text() 拼接所有命中 div 的文本 (用空格连接);
        // 一个 div 都没有时得到空串, 而不是整格文本。
        const text: string = legacySelectText(cells[node], 'div').trim();
        if (text.length === 0 || text.indexOf('课程：') < 0 || text.indexOf('(') < 0) {
          continue;
        }
        const weeks: RegExpExecArray | null = /从第(\d+)至(\d+)/.exec(text);
        if (text.indexOf('从第') >= 0 && weeks === null) {
          continue;
        }
        const startWeek: number = weeks === null ? 1 : parseInt(weeks[1], 10);
        if (isNaN(startWeek)) {
          continue;
        }
        const endWeek: number = weeks === null ? 18 : parseInt(weeks[2], 10);
        if (isNaN(endWeek)) {
          continue;
        }
        let parity: number = 0;
        if (text.indexOf('单周') >= 0) {
          parity = 1;
        } else if (text.indexOf('双周') >= 0) {
          parity = 2;
        }
        let room: string;
        if (parity !== 0) {
          // Android: text.substringAfterLast("单周").substringAfterLast("双周")
          //           .trim().substringBefore(' ')
          // 分隔符不存在时 Kotlin 返回整串, 所以这里先做"找不到就保留整串"。
          let tail: string = text;
          const single: number = tail.lastIndexOf('单周');
          if (single >= 0) {
            tail = tail.substring(single + 2);
          }
          const double: number = tail.lastIndexOf('双周');
          if (double >= 0) {
            tail = tail.substring(double + 2);
          }
          room = substringBefore(tail.trim(), ' ');
        } else {
          // Android: text.substringBeforeLast(' ').substringAfterLast(' ')
          // 分隔符不存在时 Kotlin 返回整串, 不是空串。
          room = substringAfterLast(substringBeforeLast(text, ' '), ' ');
        }
        // Android: text.substringAfter("课程：").substringBeforeLast('(')
        // substringBeforeLast 在分隔符不存在时返回整串。
        const course: JwCourseRecord = createCourse(
          substringBeforeLast(substringAfter(text, '课程：'), '('),
          room, '', dayIndex - 2, node, node, startWeek, endWeek, parity);
        const previous: JwCourseRecord | undefined = output.length > 0 ? output[output.length - 1] : undefined;
        if (previous !== undefined && previous.name === course.name && previous.day === course.day &&
          previous.room === course.room && previous.teacher === course.teacher &&
          previous.startWeek === course.startWeek && previous.endWeek === course.endWeek &&
          previous.type === course.type && previous.endNode === course.startNode - 1) {
          output[output.length - 1] = createCourse(previous.name, previous.room, previous.teacher,
            previous.day, previous.startNode, node, previous.startWeek, previous.endWeek, previous.type);
        } else {
          output.push(course);
        }
      }
    }
    return output;
  }

  private parseSwust(): JwCourseRecord[] {
    const table: SimpleHtmlElement | null =
      selectFirstOf(parseHtml(this.source), '.UICourseTable tbody');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
    for (let index = 0; index < rows.length; index++) {
      const cells: SimpleHtmlElement[] = selectAll(rows[index], 'td');
      if (cells.length < 7) {
        continue;
      }
      const last: SimpleHtmlElement[] = cells.slice(cells.length - 7);
      for (let column = 0; column < last.length; column++) {
        for (const lecture of selectAll(last[column], '.lecture')) {
          // 同上: 取全部命中元素的合并文本, 没有命中时是空串。
          const name: string = legacySelectText(lecture, '.course').trim();
          const room: string = legacySelectText(lecture, '.place').trim();
          const weeksText: string = legacySelectText(lecture, '.week').trim()
            .split('(')[0].trim();
          if (!/^\d+(?:-\d+)?$/.test(weeksText)) {
            continue;
          }
          const parts: string[] = weeksText.split('-');
          const start: number = parseInt(parts[0].trim(), 10);
          if (isNaN(start)) {
            continue;
          }
          const end: number = parseInt(parts[parts.length - 1].trim(), 10);
          if (isNaN(end)) {
            continue;
          }
          // The pinned page has no independent teacher field.
          output.push(createCourse(name, room, '', column + 1, index + 1, index + 1, start, end));
        }
      }
    }
    return output;
  }

  private parseBjtuLegacy(): JwCourseRecord[] {
    const table: SimpleHtmlElement | null =
      selectFirstOf(parseHtml(this.source), 'table.table.table-bordered');
    if (table === null) {
      return [];
    }
    const blockPattern: RegExp = /\w{7}\s\S+\s[^\[]+\[.\s[^A-Z]+\w{5}/g;
    const output: JwCourseRecord[] = [];
    const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
    for (let node = 0; node < rows.length; node++) {
      let firstNonempty: boolean = true;
      let day: number = 1;
      for (const cell of selectAll(rows[node], 'td')) {
        const text: string = elementText(cell).trim();
        if (firstNonempty && text.length > 0) {
          firstNonempty = false;
          continue;
        }
        for (const block of regexAll(text, blockPattern)) {
          const raw: string = block[0];
          const nameMatch: RegExpExecArray | null = /\]\s.+\s\[/.exec(raw);
          if (nameMatch === null) {
            continue;
          }
          const name: string = nameMatch[0].substring(2, nameMatch[0].length - 2);
          const roomMatch: RegExpExecArray | null = /[A-Z]{2}\d\d\d/.exec(raw);
          const room: string = roomMatch !== null ? roomMatch[0] : '';
          const teacherMatch: RegExpExecArray | null = /\d\d周\s\S+/.exec(raw);
          const teacher: string = teacherMatch !== null
            ? teacherMatch[0].split(' ').slice(1).join(' ') : '';
          const weekMatch: RegExpExecArray | null = /第([0-9,\-]+)周/.exec(raw);
          if (weekMatch === null) {
            continue;
          }
          for (const week of legacyWeekRanges(weekMatch[1])) {
            output.push(createCourse(name, room, teacher, day, node, node,
              week.first, week.last, week.parity));
          }
        }
        day++;
      }
    }
    return output;
  }

  override confidence(): number {
    return 0;
  }

  override matchedFeatures(): string[] {
    return [];
  }
}

/**
 * 对应 Jsoup 的 element.select(selector).text():
 * 拼接所有命中元素的文本 (用空格连接); 一个都没命中时返回空串。
 */
function legacySelectText(root: SimpleHtmlElement, selector: string): string {
  const parts: string[] = [];
  for (const element of selectAll(root, selector)) {
    parts.push(elementText(element));
  }
  return parts.join(' ');
}

/**
 * 对应 Android JwSchoolWeekRanges.kt 的 schoolWeekRanges()。
 *
 * 公共库 JwExplicitScheduleBounds.ets 里的同名函数在 ArkTS 上会对未参与匹配的
 * 可选捕获组取 .length, 而未匹配的捕获组在 ArkTS 里是 undefined, 于是任何
 * 不带单双周的周次文本 (例如 "1-16") 都会抛异常。公共文件本批次不允许修改,
 * 所以这里按 Android 的原始语义写一份等价实现。
 */
function legacyWeekRanges(raw: string): WeekRange[] {
  let text: string = raw.trim()
    .split('（').join('(')
    .split('）').join(')')
    .replace(/\s+/g, '');
  if (text.length === 0) {
    return [];
  }
  const result: WeekRange[] = [];
  for (const rawToken of splitAny(text, [',', '，'])) {
    const token: string = rawToken.trim();
    const match: RegExpExecArray | null =
      /^第?([0-9]+)(?:-([0-9]+))?([单双])?周?(?:\(([单双])周?\))?$/.exec(token);
    if (match === null) {
      return [];
    }
    const first: number | null = parseIntOrNull(match[1]);
    if (first === null) {
      return [];
    }
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined, 必须兜成空串。
    const secondText: string = match[2] ?? '';
    const lastText: string = secondText.length > 0 ? secondText : match[1];
    const last: number | null = parseIntOrNull(lastText);
    if (last === null) {
      return [];
    }
    if (first < 1 || first > 366 || last < first || last > 366) {
      return [];
    }
    const markers: string[] = [];
    const thirdText: string = match[3] ?? '';
    const fourthText: string = match[4] ?? '';
    for (const marker of [thirdText, fourthText]) {
      if (marker.length > 0 && markers.indexOf(marker) < 0) {
        markers.push(marker);
      }
    }
    if (markers.length > 1) {
      return [];
    }
    const parity: number = markers.length === 0 ? 0 : (markers[0] === '单' ? 1 : (markers[0] === '双' ? 2 : 0));
    result.push({ first: first, last: last, parity: parity });
  }
  return distinctWeekRanges(result);
}

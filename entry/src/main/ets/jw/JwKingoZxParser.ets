import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  NodeRange, EXPLICIT_SCHEDULE_RESOURCE_BOUND, createCourse, JwCourseRecord, splitAny,
  regexFirst, regexEntire, selectAll, selectFirstOf, elementChildren, closestTable,
  jsoupText, parseIntOrNull, parseFloatOrNull
} from './JwExplicitScheduleBounds';
import { WakeUpCompat } from './JwKingoParser';

/**
 * Kingosoft positive-selection report and legacy weekday grid.
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwKingoZxParser.kt
 */
export class JwKingoZxParser extends JwParser {

  // 这些成员被文件级辅助函数 kzxParseReport 使用 (Android 里是同一个类的私有字段),
  // ArkTS 不允许文件级函数访问类的 private 成员, 所以这里保持 public readonly。
  readonly weekToken: RegExp = new RegExp('^(\\d+)(?:-(\\d+))?\\s*(单|双)?$');
  readonly sectionToken: RegExp =
    new RegExp('^(?:\\[\\s*)?(?:第)?([0-9]+(?:\\s*[-,]\\s*[0-9]+)*)节\\s*]?');
  readonly bracketSection: RegExp = new RegExp('\\[(\\d+)(?:-(\\d+))?节?]');
  readonly dayToken: RegExp = new RegExp('(?:星期|周)([一二三四五六日天])');
  /** Android 的兜底规则: 行首只有一个星期字, 后面紧跟空白。 */
  readonly bareDayToken: RegExp = new RegExp('^([一二三四五六日天])(?=\\s)');
  readonly dayNumbers: Map<string, number> = new Map<string, number>();

  constructor(source: string) {
    super(source);
    this.dayNumbers.set('一', 1);
    this.dayNumbers.set('二', 2);
    this.dayNumbers.set('三', 3);
    this.dayNumbers.set('四', 4);
    this.dayNumbers.set('五', 5);
    this.dayNumbers.set('六', 6);
    this.dayNumbers.set('日', 7);
    this.dayNumbers.set('天', 7);
  }

  override generateCourseList(): JwCourse[] {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const selectors: string[] = ['#pageRpt', '#reportArea'];
    const timingColumns: number[] = [10, 12];
    for (let index = 0; index < selectors.length; index++) {
      const outer: SimpleHtmlElement | null = selectFirstOf(doc, selectors[index]);
      if (outer === null) {
        continue;
      }
      let reports: JwCourseRecord[] = [];
      for (const table of selectAll(outer, 'table')) {
        for (const course of kzxParseReport(table, timingColumns[index], this)) {
          reports.push(course);
        }
      }
      reports = kzxDistinctRecords(reports);
      if (reports.length > 0) {
        return reports;
      }
    }
    if (selectFirstOf(doc, 'table#mytable') !== null) {
      return WakeUpCompat.parseKingoSuperHtml(this.source);
    }
    let grid: SimpleHtmlElement | null = selectFirstOf(doc, '#xkinfo table');
    if (grid === null) {
      grid = selectFirstOf(doc, '#reportArea table');
    }
    if (grid === null) {
      return [];
    }
    return kzxParseGrid(grid);
  }

  override confidence(): number {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    if (selectFirstOf(doc, '#pageRpt table, #reportArea table') !== null) {
      return 90;
    }
    if (selectFirstOf(doc,
      'table#mytable td.td, #xkinfo table td.td, #reportArea table td.td') !== null) {
      return 85;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const features: string[] = [];
    if (selectFirstOf(doc, '#pageRpt table') !== null) {
      features.push('pageRpt-report');
    }
    if (selectFirstOf(doc, '#reportArea table') !== null) {
      features.push('reportArea-report');
    }
    if (selectFirstOf(doc, 'table#mytable td.td') !== null) {
      features.push('mytable-grid');
    }
    if (selectFirstOf(doc, '#xkinfo table td.td') !== null) {
      features.push('xkinfo-grid');
    }
    if (selectFirstOf(doc, '#reportArea table td.td') !== null) {
      features.push('reportArea-grid');
    }
    return features;
  }

  override nameForDiag(): string {
    return 'JwKingoZxParser';
  }

  /** Android JwKingoZxParser.weekRuns()。 */
  weekRuns(spec: string, singletonIsExplicit: boolean = false,
           parityAppliesToAll: boolean = false): KzxWeekRun[] {
    return kzxWeekRuns(spec, singletonIsExplicit, parityAppliesToAll, this.weekToken);
  }
}

/** 一段连续周次（对应 Android 的 Triple<Int,Int,Int>）。 */
export interface KzxWeekRun {
  first: number;
  last: number;
  type: number;
}

/**
 * 对应 Android JwKingoZxParser.parseReport()。
 * schedule 列里的 <br> 被换成换行后按行拆开逐行解析。
 */
function kzxParseReport(table: SimpleHtmlElement, timingColumn: number,
                        parser: JwKingoZxParser): JwCourseRecord[] {
  const result: JwCourseRecord[] = [];
  const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
  for (const row of rows) {
    if (closestTable(row) !== table) {
      continue;
    }
    const cells: SimpleHtmlElement[] = elementChildren(row)
      .filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
    if (cells.length <= timingColumn) {
      continue;
    }
    const name: string = kzxAfterOr(jsoupText(cells[1]), ']', '').trim();
    if (name.length === 0) {
      continue;
    }
    const teachers: SimpleHtmlElement[] = selectAll(cells[4], 'a');
    let teacher: string = '';
    if (teachers.length === 0) {
      teacher = kzxBefore(jsoupText(cells[4]), '[').trim();
    } else {
      const parts: string[] = [];
      for (const item of teachers) {
        parts.push(kzxBefore(jsoupText(item), '[').trim());
      }
      teacher = parts.join(' & ');
    }
    const creditRaw: number | null = parseFloatOrNull(jsoupText(cells[2]).trim());
    const credit: number = creditRaw !== null && isFinite(creditRaw) && creditRaw >= 0 ? creditRaw : 0;
    const lines: string[] = kzxLines(cells[timingColumn]);
    for (const line of lines) {
      const timing: string = kzxBefore(kzxBefore(line, '/'), ' ').trim();
      // Android: dayToken.find(timing) ?: Regex("^([一二三四五六日天])(?=\\s)").find(timing)
      // 第二个是"没有星期/周前缀、只有一个星期字后跟空格"的兜底规则, 不能漏。
      const dayMatch: RegExpExecArray | null = regexFirst(timing, parser.dayToken) ??
        regexFirst(timing, parser.bareDayToken);
      if (dayMatch === null) {
        continue;
      }
      const dayChar: string = dayMatch[1];
      const day: number | undefined = parser.dayNumbers.get(dayChar);
      if (day === undefined) {
        continue;
      }
      const afterDay: string = timing.substring(dayMatch.index + dayMatch[0].length).trim();
      const section: RegExpExecArray | null = regexFirst(afterDay, parser.sectionToken);
      if (section === null) {
        continue;
      }
      const sections: NodeRange[] = kzxNodeRanges(section[1]);
      if (sections.length === 0) {
        continue;
      }
      let invalid: boolean = false;
      for (const range of sections) {
        if (range.start < 1 || range.start > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
          range.end < range.start || range.end > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          invalid = true;
          break;
        }
      }
      if (invalid) {
        continue;
      }
      // 源码同时支持 [weeks] day [sections] 与 day sections weeks 两种排布。
      const beforeDay: string = kzxTrimBrackets(timing.substring(0, dayMatch.index));
      const beforeHasDigit: boolean = kzxHasDigit(beforeDay);
      const weekSpec: string = beforeHasDigit
        ? beforeDay
        : kzxTrimBrackets(afterDay.substring(section.index + section[0].length));
      let room: string = '';
      if (line.indexOf('/') >= 0) {
        room = kzxAfter(line, '/');
      } else {
        room = kzxAfterOr(line, ' ', '');
      }
      room = room.trim();
      if (room.length === 0) {
        room = name.endsWith('m') ? '在线' : '';
      }
      const runs: KzxWeekRun[] = parser.weekRuns(weekSpec, dayMatch[0].length === 1, beforeHasDigit);
      for (const run of runs) {
        for (const range of sections) {
          result.push(createCourse(name, room, teacher, day, range.start, range.end,
            run.first, run.last, run.type, '', '', credit));
        }
      }
    }
  }
  return result;
}

/**
 * 对应 Android JwKingoZxParser.parseGrid()。
 * 单元格里每个 div 的四行文本依次是 课程名 / 教师 / 周次[节次] / 教室。
 */
function kzxParseGrid(table: SimpleHtmlElement): JwCourse[] {
  const result: JwCourse[] = [];
  const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
  for (const row of rows) {
    const columns: SimpleHtmlElement[] = elementChildren(row)
      .filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
    if (columns.length < 2) {
      continue;
    }
    const first: SimpleHtmlElement = columns[0];
    const firstText: string = jsoupText(first).trim();
    let firstDayIndex: number = 0;
    if (!kzxHasClass(first, 'td') &&
      (firstText.startsWith('第') || firstText === '节次' || firstText === '时间')) {
      firstDayIndex = 1;
    }
    const usable: SimpleHtmlElement[] = columns.slice(firstDayIndex);
    for (let index = 0; index < usable.length; index++) {
      const day: number = index + 1;
      if (day > 7) {
        break;
      }
      const cell: SimpleHtmlElement = usable[index];
      if (!kzxHasClass(cell, 'td')) {
        continue;
      }
      for (const block of elementChildren(cell)) {
        if (block.tag !== 'div') {
          continue;
        }
        const parts: string[] = kzxLines(block);
        if (parts.length !== 4) {
          continue;
        }
        const section: RegExpExecArray | null =
          regexFirst(parts[2], new RegExp('\\[(\\d+)(?:-(\\d+))?节?]'));
        const afterBracket: string = kzxAfterOr(parts[2], '[', '');
        let firstSection: number;
        if (afterBracket.startsWith('傍晚')) {
          firstSection = 9;
        } else if (section !== null) {
          const parsed: number | null = parseIntOrNull(section[1]);
          if (parsed === null) {
            continue;
          }
          firstSection = parsed;
        } else {
          continue;
        }
        let lastSection: number = firstSection;
        // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
        // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
        const secondText: string = section === null ? '' : (section[2] ?? '');
        if (secondText.length > 0) {
          const parsed: number | null = parseIntOrNull(secondText);
          if (parsed === null) {
            continue;
          }
          lastSection = parsed;
        }
        if (firstSection < 1 || firstSection > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
          lastSection < firstSection || lastSection > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        const runs: KzxWeekRun[] = kzxWeekRuns(kzxBefore(parts[2], '['), false, false,
          new RegExp('^(\\d+)(?:-(\\d+))?\\s*(单|双)?$'));
        for (const run of runs) {
          result.push({
            name: parts[0],
            room: parts[3],
            teacher: parts[1],
            day: day,
            startNode: firstSection,
            endNode: lastSection,
            startWeek: run.first,
            endWeek: run.last,
            type: run.type
          });
        }
      }
    }
  }
  return kzxDistinctCourses(result);
}

/**
 * 对应 Android JwKingoZxParser.weekRuns()。
 * 与 JwParserSupport.weekRuns 的语义不同, 所以本地私有实现。
 */
function kzxWeekRuns(spec: string, singletonIsExplicit: boolean, parityAppliesToAll: boolean,
                    weekToken: RegExp): KzxWeekRun[] {
  const weeks: number[] = [];
  let cleanSpec: string = spec.split('周').join('').split('，').join(',');
  let filtered: string = '';
  for (const ch of cleanSpec) {
    if (ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r') {
      continue;
    }
    filtered += ch;
  }
  cleanSpec = filtered.split('[').join('').split(']').join('');
  let markerCount: number = 0;
  for (const ch of cleanSpec) {
    if (ch === '单' || ch === '双') {
      markerCount++;
    }
  }
  let globalParity: string = '';
  if (markerCount === 1) {
    // 前缀周次的报告把单/双标记套在整个周次列表上。
    let marker: string = '';
    if (parityAppliesToAll) {
      for (const ch of cleanSpec) {
        if (ch === '单' || ch === '双') {
          marker = ch;
          break;
        }
      }
    }
    if (marker.length === 0 && cleanSpec.length > 0) {
      const first: string = cleanSpec.substring(0, 1);
      if (first === '单' || first === '双') {
        marker = first;
      }
    }
    if (marker.length === 0 && cleanSpec.length > 0) {
      const last: string = cleanSpec.substring(cleanSpec.length - 1);
      if (last === '单' || last === '双') {
        marker = last;
      }
    }
    if (marker.length > 0) {
      cleanSpec = cleanSpec.split(marker).join('');
      globalParity = marker;
    }
  }
  for (const part of cleanSpec.split(',')) {
    const match: RegExpExecArray | null = regexEntire(part, weekToken);
    if (match === null) {
      return [];
    }
    const first: number | null = parseIntOrNull(match[1]);
    if (first === null) {
      return [];
    }
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
    // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
    const secondText: string = match[2] ?? '';
    let last: number;
    if (secondText.length > 0) {
      const parsed: number | null = parseIntOrNull(secondText);
      if (parsed === null) {
        return [];
      }
      last = parsed;
    } else {
      last = first;
    }
    const thirdText: string = match[3] ?? '';
    let parity: string = '';
    if (singletonIsExplicit && first === last) {
      parity = '';
    } else if (thirdText.length > 0) {
      parity = thirdText;
    } else {
      parity = globalParity;
    }
    if (first < 1 || first > 366 || last < first || last > 366) {
      return [];
    }
    for (let week = first; week <= last; week++) {
      if (parity === '单' && week % 2 === 0) {
        continue;
      }
      if (parity === '双' && week % 2 === 1) {
        continue;
      }
      if (weeks.indexOf(week) < 0) {
        weeks.push(week);
      }
    }
  }
  if (weeks.length === 0) {
    return [];
  }
  weeks.sort((left: number, right: number): number => left - right);
  const runs: KzxWeekRun[] = [];
  let i: number = 0;
  while (i < weeks.length) {
    const step: number = (i + 1 < weeks.length && weeks[i + 1] - weeks[i] === 2) ? 2 : 1;
    let j: number = i;
    while (j + 1 < weeks.length && weeks[j + 1] - weeks[j] === step) {
      j++;
    }
    let type: number = 0;
    if (step === 2) {
      type = weeks[i] % 2 === 1 ? 1 : 2;
    }
    const run: KzxWeekRun = { first: weeks[i], last: weeks[j], type: type };
    runs.push(run);
    i = j + 1;
  }
  return runs;
}

// ─── 文本辅助 ────────────────────────────────────────────────────────────

/** Kotlin 的 substringAfter(delimiter)：没有分隔符时返回整串。 */
function kzxAfter(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(index + separator.length);
}

/** Kotlin 的 substringAfter(delimiter, missingDelimiterValue)。 */
function kzxAfterOr(text: string, separator: string, fallback: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? fallback : text.substring(index + separator.length);
}

/** Kotlin 的 substringBefore(delimiter)：没有分隔符时返回整串。 */
function kzxBefore(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

/** Kotlin 的 trim(vararg chars)：裁掉两端给出的字符集合。 */
function kzxTrimBrackets(text: string): string {
  const chars: string[] = ['[', ']', ' '];
  let start: number = 0;
  let end: number = text.length;
  while (start < end && chars.indexOf(text.substring(start, start + 1)) >= 0) {
    start++;
  }
  while (end > start && chars.indexOf(text.substring(end - 1, end)) >= 0) {
    end--;
  }
  return text.substring(start, end);
}

/** 是否含数字。 */
function kzxHasDigit(text: string): boolean {
  for (const ch of text) {
    const code: number = ch.charCodeAt(0);
    if (code >= 48 && code <= 57) {
      return true;
    }
  }
  return false;
}

/** 元素是否带某个 class。 */
function kzxHasClass(element: SimpleHtmlElement, className: string): boolean {
  const classes: string[] = element.className.split(/\s+/);
  return classes.indexOf(className) >= 0;
}

/**
 * 元素及其后代的原始文本（对应 Jsoup Element.wholeText()，不做空白归一）。
 */
function kzxWholeText(element: SimpleHtmlElement): string {
  let result: string = '';
  for (const child of element.children) {
    if (child.tag === '') {
      result += child.textContent;
    } else if (child.tag === 'br') {
      result += '\n';
    } else {
      result += kzxWholeText(child);
    }
  }
  return result;
}

/**
 * 把元素里的 <br> 当换行后按行拆分（对应 Jsoup 的 br → TextNode("\n") + wholeText().lines()）。
 */
function kzxLines(element: SimpleHtmlElement): string[] {
  const raw: string = kzxWholeText(element);
  const result: string[] = [];
  for (const rawLine of raw.split('\n')) {
    const line: string = rawLine.trim();
    if (line.length > 0) {
      result.push(line);
    }
  }
  return result;
}

/** 课程去重（Android 用 distinct()）。 */
function kzxDistinctCourses(courses: JwCourse[]): JwCourse[] {
  const seen: string[] = [];
  const result: JwCourse[] = [];
  for (const course of courses) {
    const key: string = kzxCourseKey(course);
    if (seen.indexOf(key) < 0) {
      seen.push(key);
      result.push(course);
    }
  }
  return result;
}

/** 课程去重（Android 用 distinct()），保留 JwCourseRecord 类型。 */
function kzxDistinctRecords(courses: JwCourseRecord[]): JwCourseRecord[] {
  const seen: string[] = [];
  const result: JwCourseRecord[] = [];
  for (const course of courses) {
    const key: string = kzxCourseKey(course);
    if (seen.indexOf(key) < 0) {
      seen.push(key);
      result.push(course);
    }
  }
  return result;
}

/** 课程去重键。 */
function kzxCourseKey(course: JwCourse): string {
  return [course.name, course.room, course.teacher, course.day, course.startNode,
    course.endNode, course.startWeek, course.endWeek, course.type].join('|');
}

/**
 * 对应 Android JwSchoolWeekRanges.kt 的 schoolNodeRanges()。
 *
 * 公共库 JwExplicitScheduleBounds.ets 里的同名函数在 ArkTS 上会对未参与匹配的
 * 可选捕获组取 .length, 而未匹配的捕获组在 ArkTS 里是 undefined, 于是任何
 * 单节次的节次文本 (例如 "3") 都会抛异常。公共文件本批次不允许修改,
 * 所以这里按 Android 的原始语义写一份等价实现。
 */
function kzxNodeRanges(raw: string): NodeRange[] {
  const ranges: NodeRange[] = [];
  for (const rawToken of splitAny(raw, [',', '，'])) {
    const token: string = rawToken.trim();
    const match: RegExpExecArray | null = /^([0-9]+)(?:\s*-\s*([0-9]+))?$/.exec(token);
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
    if (first < 1 || last < first) {
      return [];
    }
    ranges.push({ start: first, end: last });
  }
  const sorted: NodeRange[] = ranges.sort((left: NodeRange, right: NodeRange): number => {
    if (left.start !== right.start) {
      return left.start - right.start;
    }
    return left.end - right.end;
  });
  const result: NodeRange[] = [];
  for (const range of sorted) {
    const previous: NodeRange | null = result.length > 0 ? result[result.length - 1] : null;
    if (previous !== null && range.start <= previous.end + 1) {
      result[result.length - 1] = { start: previous.start, end: Math.max(previous.end, range.end) };
    } else {
      result.push({ start: range.start, end: range.end });
    }
  }
  return result;
}

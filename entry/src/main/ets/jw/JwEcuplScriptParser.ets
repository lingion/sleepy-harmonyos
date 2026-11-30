import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, selectAll, elementText, parseFloatOrNull } from './JwExplicitScheduleBounds';
import {
  JwScriptSource, ScriptArguments, ScriptAssignment, JS_IDENTIFIER, JS_IDENTIFIER_PATH, parseSourceDate,
  CalendarDate, daysBetween, scriptBlocks
} from './JwParserSupport';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * Port of the Android JwEcuplScriptParser.kt.
 *
 * ECUPL script timetable parser. OpenWakeUp EcuplParser.kt @ 9c2d0436
 * corroborates an eight-argument activity with teacher, course, room,
 * start date and decimal week bitmap. WakeUp 6.6.2 o00000O0 converts the
 * CourseTable and addActivityByTime values as HHmm, not minutes since midnight.
 * This is an independent implementation of observed protocol facts.
 */

/** R5 — CourseTable 起始日 + 时间矩阵 */
export const RE_COURSE_TABLE: RegExp = new RegExp(
  'new\\s+CourseTable\\s*\\(\\s*[\'"]\\s*([-\\d]+?)\\s*[\'"]\\s*,\\s*\\[([\\d\\[\\],\\s]+)]\\s*\\)', 's');
/** R6 — 时间矩阵 [start_HHmm, end_HHmm] */
const RE_TIME_PAIR: RegExp = /\[(\d+)\s*,\s*(\d+)]/;
/** Five-argument legacy fixture marker; not a verified schedule source. */
const RE_NEW_ACTIVITY_5: RegExp = /newActivity\(\s*"[^"]*"\s*,\s*"[^"]*"\s*,\s*"[^"]*"\s*,\s*"[01-]+"\s*,\s*\d+\s*\)/;
/** R7 — 八参数 newActivity 调用 */
export const RE_NEW_ACTIVITY_8: RegExp = new RegExp(
  'newActivity\\(\\s*"[^"]*"\\s*,\\s*"([^"]*)"\\s*,\\s*"[^"]*"\\s*,\\s*"([^"]*)"\\s*,\\s*"[^"]*"' +
  '\\s*,\\s*"([^"]*)"\\s*,\\s*"([\\d-]+)"\\s*,\\s*(\\d+)\\s*\\)\\s*;?');
/** The eight-argument activity call marker. */
const RE_NEW_ACTIVITY: RegExp = RE_NEW_ACTIVITY_8;
/** The activity call marker. */
const RE_NEW_ACTIVITY_CALL: RegExp = /\bnewActivity\s*\(/;

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

/** One declared period of the CourseTable time matrix. */
interface ScriptPeriod {
  start: number;
  end: number;
}

/** The declared CourseTable plus its script source. */
interface ScriptSource {
  semester: CalendarDate;
  periods: ScriptPeriod[];
  script: JwScriptSource;
}

/** One course metadata row of the ECUPL detail table. */
export interface EcuplDetail {
  name: string;
  teacher: string;
  credit: number;
  note: string;
}

/** One declared period with its node index and its clocks. */
export interface EcuplPeriod {
  node: number;
  start: string;
  end: string;
}

/** The largest signed 64 bit value; a larger bitmap has no Long representation. */
const LONG_MAX_TEXT: string = '9223372036854775807';

export class JwEcuplScriptParser extends JwParser {

  override nameForDiag(): string {
    return 'JwEcuplScriptParser';
  }

  /**
   * The declared periods of the CourseTable time matrix.
   * Each entry carries the node number plus the start and end clock.
   */
  static sourcePeriods(source: string): EcuplPeriod[] {
    const declared: ScriptSource | null = JwEcuplScriptParser.declaredSource(source);
    if (declared === null) {
      return [];
    }
    const result: EcuplPeriod[] = [];
    for (let index = 0; index < declared.periods.length; index++) {
      const period: ScriptPeriod = declared.periods[index];
      result.push({
        node: index + 1,
        start: JwEcuplScriptParser.hhmm(period.start) ?? '',
        end: JwEcuplScriptParser.hhmm(period.end) ?? ''
      });
    }
    return result;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];

    // 协议族验证
    const declared: ScriptSource | null = JwEcuplScriptParser.declaredSource(this.source);
    if (declared === null) {
      return output;
    }
    const script: JwScriptSource = declared.script;
    const starts: RegExpExecArray[] = script.matches(RE_NEW_ACTIVITY_CALL);
    const details: Map<string, EcuplDetail> = ecuplDetails(this.source);
    for (let i = 0; i < starts.length; i++) {
      const match: RegExpExecArray = starts[i];
      const start: number = match.index;
      const end: number = i + 1 < starts.length ? starts[i + 1].index : script.text.length;
      const parsed: ScriptArguments | null = script.argumentsWithClose(match.index + match[0].length - 1);
      if (parsed === null) {
        continue;
      }
      const args: string[] = parsed.values;
      const closing: number = parsed.close;
      if (args.length !== 8) {
        continue;
      }
      const teacherValue: string | null = script.string(args[1]);
      if (teacherValue === null) {
        continue;
      }
      const nameValue: string | null = script.string(args[3]);
      if (nameValue === null) {
        continue;
      }
      const roomValue: string | null = script.string(args[5]);
      if (roomValue === null) {
        continue;
      }
      const dateValue: string | null = script.string(args[6]);
      if (dateValue === null) {
        continue;
      }
      const bound: string = JwEcuplScriptParser.boundName(script, start);
      if (bound.length === 0) {
        continue;
      }
      const slot: RegExp = new RegExp('\\baddActivityByTime\\s*\\(\\s*' +
        JwEcuplScriptParser.escape(bound) + '\\s*,\\s*(\\d)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)\\s*\\)\\s*;?');
      const date: CalendarDate | null = parseSourceDate(dateValue);
      if (date === null) {
        continue;
      }
      if (!JwEcuplScriptParser.isDecimal(args[7])) {
        continue;
      }
      const bitmap: string = args[7].trim();
      if (!JwEcuplScriptParser.fitsLong(bitmap)) {
        continue;
      }
      const offset: number = Math.floor(daysBetween(declared.semester, date) / 7);
      const weeks: number[] = [];
      const bits: boolean[] = JwEcuplScriptParser.decimalBits(bitmap, 64);
      for (let bit = 0; bit < bits.length; bit++) {
        if (bits[bit]) {
          weeks.push(bit + offset);
        }
      }
      if (weeks.length === 0) {
        continue;
      }
      let invalid: boolean = false;
      for (const week of weeks) {
        if (week < 1 || week > 64) {
          invalid = true;
          break;
        }
      }
      if (invalid) {
        continue;
      }
      const rawName: string = nameValue.trim();
      const code: string = JwEcuplScriptParser.codeOf(rawName);
      const detail: EcuplDetail | undefined = details.get(code);
      let name: string = rawName;
      if (detail !== undefined) {
        name = detail.name;
      } else if (rawName.endsWith(')') &&
        /[A-Za-z0-9_.-]*\d[A-Za-z0-9_.-]*/.test(code)) {
        name = JwEcuplScriptParser.beforeLast(rawName, '(').trim();
      }
      const rawTeacher: string = teacherValue.trim();
      let teacher: string = rawTeacher;
      if (detail !== undefined && detail.teacher.trim().length > 0 && rawTeacher !== detail.teacher) {
        teacher = rawTeacher.length === 0 ? detail.teacher : rawTeacher + ' (' + detail.teacher + ')';
      }
      const locationNote: string | null = detail !== undefined &&
        detail.note.indexOf('地点') >= 0 ? detail.note : null;
      const room: string = roomValue.trim() +
        (locationNote === null ? '' : ' (' + locationNote + ')');
      if (name.trim().length === 0) {
        continue;
      }
      for (const slotMatch of script.matches(slot)) {
        if (slotMatch.index <= closing || slotMatch.index >= end) {
          continue;
        }
        const day: number = parseInt(slotMatch[1], 10);
        const startMinute: number = parseInt(slotMatch[2], 10);
        const endMinute: number = parseInt(slotMatch[3], 10);
        if (isNaN(day) || isNaN(startMinute) || isNaN(endMinute)) {
          continue;
        }
        const startNode: number = JwEcuplScriptParser.indexOfStart(declared.periods, startMinute) + 1;
        const endNode: number = JwEcuplScriptParser.indexOfEnd(declared.periods, endMinute) + 1;
        if (day < 1 || day > 7 || startNode <= 0 || endNode < startNode) {
          continue;
        }
        const startClock: string = JwEcuplScriptParser.hhmm(startMinute) ?? '';
        const endClock: string = JwEcuplScriptParser.hhmm(endMinute) ?? '';
        const credit: number = detail === undefined ? 0 : detail.credit;
        const note: string = locationNote === null ? (detail === undefined ? '' : detail.note) : '';
        for (const range of JwEcuplScriptParser.compactWeeks(weeks)) {
          output.push(createCourse(name, room, teacher, day, startNode, endNode,
            range.first, range.last, range.type, startClock, endClock, credit, note));
        }
      }
    }
    return output;
  }

  /**
   * 周次位图 ("0101" 形态) → 周次段。
   */
  static parseWeekBitmap(bitmap: string): WeekTriple | null {
    const bits: string = bitmap.trim();
    if (!/^[01]{1,30}$/.test(bits)) {
      return null;
    }
    const weeks: number[] = [];
    for (let index = 0; index < bits.length; index++) {
      if (bits.charAt(index) === '1') {
        weeks.push(index + 1);
      }
    }
    const runs: WeekTriple[] = JwEcuplScriptParser.compactWeeks(weeks);
    return runs.length === 1 ? runs[0] : null;
  }

  private static compactWeeks(weeks: number[]): WeekTriple[] {
    const pending: number[] = [];
    const sorted: number[] = weeks.slice().sort((left: number, right: number): number => left - right);
    for (const week of sorted) {
      if (pending.indexOf(week) < 0) {
        pending.push(week);
      }
    }
    const result: WeekTriple[] = [];
    while (pending.length > 0) {
      const first: number = pending[0];
      let step: number = 1;
      if (pending.indexOf(first + 1) < 0 && pending.indexOf(first + 2) >= 0) {
        step = 2;
      }
      let last: number = first;
      while (pending.indexOf(last + step) >= 0) {
        last += step;
      }
      for (let week = first; week <= last; week += step) {
        const at: number = pending.indexOf(week);
        if (at >= 0) {
          pending.splice(at, 1);
        }
      }
      const type: number = step === 2 ? (first % 2 === 1 ? 1 : 2) : 0;
      result.push({ first: first, last: last, type: type });
    }
    return result;
  }

  /** The declared source: the script that carries a CourseTable time matrix. */
  private static declaredSource(source: string): ScriptSource | null {
    if (!source.trimStart().startsWith('<')) {
      return null;
    }
    const blocks: string[] = scriptBlocks(source);
    let script: JwScriptSource | null = null;
    for (const block of blocks) {
      const candidate: JwScriptSource = new JwScriptSource(block);
      if (candidate.matches(RE_COURSE_TABLE).length > 0) {
        script = candidate;
        break;
      }
    }
    if (script === null) {
      return null;
    }
    const tables: RegExpExecArray[] = script.matches(RE_COURSE_TABLE);
    if (tables.length === 0) {
      return null;
    }
    const table: RegExpExecArray = tables[0];
    const semester: CalendarDate | null = parseSourceDate(table[1]);
    if (semester === null) {
      return null;
    }
    let rows: Object[] | null = null;
    try {
      rows = JSON.parse('[' + table[2] + ']') as Object[];
    } catch (error) {
      console.error('JwEcuplScriptParser: CourseTable matrix parse failed', error);
      return null;
    }
    if (rows === null || rows.length === 0) {
      return null;
    }
    const periods: ScriptPeriod[] = [];
    for (let index = 0; index < rows.length; index++) {
      const pair: Object[] | null = Array.isArray(rows[index]) ? rows[index] as Object[] : null;
      if (pair === null || pair.length !== 2) {
        return null;
      }
      const start: number | null = JwEcuplScriptParser.toInt(pair[0]);
      const end: number | null = JwEcuplScriptParser.toInt(pair[1]);
      if (start === null || end === null) {
        return null;
      }
      if (start >= end || JwEcuplScriptParser.hhmm(start) === null ||
        JwEcuplScriptParser.hhmm(end) === null) {
        return null;
      }
      periods.push({ start: start, end: end });
    }
    const result: ScriptSource = { semester: semester, periods: periods, script: script };
    return result;
  }

  private static indexOfStart(periods: ScriptPeriod[], value: number): number {
    for (let index = 0; index < periods.length; index++) {
      if (periods[index].start === value) {
        return index;
      }
    }
    return -1;
  }

  private static indexOfEnd(periods: ScriptPeriod[], value: number): number {
    for (let index = 0; index < periods.length; index++) {
      if (periods[index].end === value) {
        return index;
      }
    }
    return -1;
  }

  /**
   * The binding that receives the activity.
   *
   * The nearest preceding assignment whose text up to the call is exactly an
   * identifier path followed by "=" (optionally followed by a member path).
   */
  private static boundName(script: JwScriptSource, before: number): string {
    const pattern: RegExp = new RegExp('^' + JS_IDENTIFIER_PATH + '\\s*=\\s*(?:' +
      JS_IDENTIFIER_PATH + '\\s*\\.\\s*)?$');
    const assignments: ScriptAssignment[] = script.assignments;
    for (let index = assignments.length - 1; index >= 0; index--) {
      const assignment: ScriptAssignment = assignments[index];
      if (assignment.start >= before) {
        continue;
      }
      const between: string = script.text.substring(assignment.start, before);
      if (pattern.test(between)) {
        return assignment.target;
      }
    }
    const declarations: RegExp = new RegExp('(?:var|let|const)\\s+(' + JS_IDENTIFIER + ')\\s*;');
    const matches: RegExpExecArray[] = script.matches(declarations);
    for (let index = matches.length - 1; index >= 0; index--) {
      if (matches[index].index < before) {
        return matches[index][1];
      }
    }
    return '';
  }

  private static hhmm(value: number): string | null {
    if (value < 0 || Math.floor(value / 100) < 0 || Math.floor(value / 100) > 23 ||
      value % 100 < 0 || value % 100 > 59) {
      return null;
    }
    const hour: string = Math.floor(value / 100).toString().padStart(2, '0');
    const minute: string = (value % 100).toString().padStart(2, '0');
    return hour + ':' + minute;
  }

  private static toInt(value: Object): number | null {
    if (typeof value === 'number') {
      return value as number;
    }
    if (typeof value === 'string') {
      const parsed: number = parseInt(value as string, 10);
      return isNaN(parsed) ? null : parsed;
    }
    return null;
  }

  /** Whether the text is a plain decimal integer. */
  private static isDecimal(value: string): boolean {
    return /^[0-9]+$/.test(value.trim());
  }

  /** Whether the decimal text fits into a signed 64 bit Long. */
  private static fitsLong(value: string): boolean {
    const text: string = value.trim();
    if (text.length < LONG_MAX_TEXT.length) {
      return true;
    }
    if (text.length > LONG_MAX_TEXT.length) {
      return false;
    }
    return text <= LONG_MAX_TEXT;
  }

  /**
   * The low-order bits of a decimal integer, without the 32 bit limit.
   * Long division by two keeps the full 64 bit width.
   */
  private static decimalBits(value: string, count: number): boolean[] {
    const result: boolean[] = [];
    let digits: number[] = [];
    const text: string = value.trim();
    for (let index = 0; index < text.length; index++) {
      digits.push(parseInt(text.charAt(index), 10));
    }
    for (let bit = 0; bit < count; bit++) {
      let remainder: number = 0;
      const quotient: number[] = [];
      for (const digit of digits) {
        const current: number = remainder * 10 + digit;
        const half: number = Math.floor(current / 2);
        remainder = current % 2;
        quotient.push(half);
      }
      result.push(remainder === 1);
      while (quotient.length > 0 && quotient[0] === 0) {
        quotient.shift();
      }
      digits = quotient;
      if (digits.length === 0) {
        for (let rest = bit + 1; rest < count; rest++) {
          result.push(false);
        }
        break;
      }
    }
    return result;
  }

  /** The course code: the text after the last "(" with a trailing ")" removed. */
  private static codeOf(value: string): string {
    const open: number = value.lastIndexOf('(');
    const code: string = open < 0 ? '' : value.substring(open + 1);
    return code.endsWith(')') ? code.substring(0, code.length - 1) : code;
  }

  /** The text before the last occurrence of the separator. */
  private static beforeLast(value: string, separator: string): string {
    const index: number = value.lastIndexOf(separator);
    return index < 0 ? value : value.substring(0, index);
  }

  private static escape(value: string): string {
    return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  }

  override confidence(): number {
    let hits: number = 0;
    if (RE_COURSE_TABLE.test(this.source)) {
      hits++;
    }
    const timePairs: string[] = this.source.match(new RegExp(
      RE_TIME_PAIR.source, 'g')) ?? [];
    if (timePairs.length >= 1) {
      hits++;
    }
    if (RE_NEW_ACTIVITY.test(this.source) && this.source.indexOf('addActivityByTime(') >= 0) {
      hits++;
    }
    if (this.source.indexOf('<script') >= 0 && this.source.indexOf('language="JavaScript"') >= 0) {
      hits++;
    }
    if (hits >= 4) {
      return 95;
    }
    if (hits >= 3) {
      return 80;
    }
    if (hits >= 2) {
      return 50;
    }
    if (hits >= 1) {
      return 20;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (RE_COURSE_TABLE.test(this.source)) {
      result.push('ecupl-script:r5-newCourseTable');
    }
    const timePairs: string[] = this.source.match(new RegExp(
      RE_TIME_PAIR.source, 'g')) ?? [];
    if (timePairs.length >= 1) {
      result.push('ecupl-script:r6-timePairs(' + timePairs.length + ')');
    }
    if (RE_NEW_ACTIVITY.test(this.source)) {
      result.push('ecupl-script:r7-newActivity');
    }
    if (this.source.indexOf('<script') >= 0 && this.source.indexOf('language="JavaScript"') >= 0) {
      result.push('ecupl-script:script-language-javascript');
    }
    if (result.length === 0) {
      result.push('guard:no-ecupl-script-markers');
    }
    return result;
  }
}

/**
 * The ECUPL course metadata table (port of JwEcuplDetails.kt).
 *
 * 课程名 / 教师 / 学分 / 备注 come from the listTable detail rows, keyed by the
 * course code in the 课程序号 column.
 */
export function ecuplDetails(source: string): Map<string, EcuplDetail> {
  const result: Map<string, EcuplDetail> = new Map<string, EcuplDetail>();
  const doc = parseHtml(source);
  for (const table of selectAll(doc, 'table.listTable')) {
    const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
    if (rows.length === 0) {
      continue;
    }
    const headers: string[] = [];
    for (const cell of selectAll(rows[0], 'td,th')) {
      headers.push(elementText(cell).trim());
    }
    const code: number = headers.indexOf('课程序号');
    let name: number = -1;
    for (let index = 0; index < headers.length; index++) {
      if (headers[index] === '课程名称' || headers[index] === '课程名') {
        name = index;
        break;
      }
    }
    const teacher: number = headers.indexOf('教师');
    const credit: number = headers.indexOf('学分');
    const note: number = headers.indexOf('备注');
    if (code < 0 || name < 0 || teacher < 0 || credit < 0 || note < 0) {
      continue;
    }
    const last: number = Math.max(code, Math.max(name, Math.max(teacher, Math.max(credit, note))));
    for (let rowIndex = 1; rowIndex < rows.length; rowIndex++) {
      const cells: SimpleHtmlElement[] = selectAll(rows[rowIndex], 'td');
      if (cells.length <= last) {
        continue;
      }
      const id: string = elementText(cells[code]).trim();
      if (id.length === 0) {
        continue;
      }
      const parsed: number | null = parseFloatOrNull(elementText(cells[credit]));
      const detail: EcuplDetail = {
        name: elementText(cells[name]).trim(),
        teacher: elementText(cells[teacher]).trim(),
        credit: parsed === null ? 0 : parsed,
        note: elementText(cells[note]).trim()
      };
      result.set(id, detail);
    }
  }
  return result;
}

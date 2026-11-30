/**
 * Shared helpers for the JW parser port.
 *
 * This file is the ArkTS counterpart of the Android files
 *   JwExplicitScheduleBounds.kt / JwSchoolWeekRanges.kt / JwCourseTableCandidates.kt
 * plus the small string/number helpers that Kotlin gets from the standard library.
 *
 * Everything exported here is intentionally dependency free so that every
 * parser in this folder can share the exact same semantics.
 */
import { JwCourse } from './JwCourse';
import { SimpleHtmlElement, parseHtml } from './SimpleHtml';

// ─── Schedule bounds (port of JwExplicitScheduleBounds.kt) ──────────────────

/** Shared allocation guard for explicit coordinates, not a school's timetable limit. */
export const EXPLICIT_SCHEDULE_RESOURCE_BOUND: number = 366;

/**
 * 一行来源作息（节次号, 开始, 结束）。对应 Android 里贯穿
 * JwSourcePeriods / JwAhuSourcePeriods / JwEcuplSourcePeriods /
 * JwPostgradSourcePeriods / JwUndergradCSourcePeriods 的 Triple<Int,String,String>。
 */
export interface SourcePeriodRow {
  node: number;
  start: string;
  end: string;
}

/** An inclusive node interval. Kotlin used Pair<Int,Int>; ArkTS has no tuple type. */
export interface NodeRange {
  start: number;
  end: number;
}

/** An inclusive week interval plus its parity marker (0=every, 1=odd, 2=even). */
export interface WeekRange {
  first: number;
  last: number;
  parity: number;
}

/** A half-open column span used by the grid geometry helpers. */
export interface ColumnSpan {
  start: number;
  end: number;
}

/** A rowspan occupancy record used by the SYSU grid layout. */
export interface OccupiedSpan {
  first: number;
  last: number;
  untilNode: number;
}

/** A clock window in minutes from midnight, used by the USTC period table. */
export interface ClockWindow {
  first: number;
  second: number;
}

/** Two text fragments produced by the XYTC bridge split. */
export interface TextBridge {
  first: string;
  second: string;
}

/** The exclusive end index of a JavaScript identifier path. */
export interface ScriptPathEnd {
  end: number;
}

/** A start/end clock pair, used by the NJU period table. */
export interface ClockPair {
  start: string;
  end: string;
}

/** A teacher name with its credit, used by the SEU 2017 plan table. */
export interface TeacherCredit {
  teacher: string;
  credit: number;
}

/**
 * The full course record.
 *
 * The HarmonyOS JwCourse interface only carries the scheduling core, while the
 * Android data class also carries the clock time, credit and note fields.
 * This interface extends JwCourse with those extra fields so the port keeps
 * every value the Android parser produced.
 */
export interface JwCourseRecord extends JwCourse {
  /** Actual clock times supplied by the school; empty for period-only schedules. */
  startTime: string;
  endTime: string;
  credit: number;
  note: string;
}

/**
 * Builds a course record using the Android JwCourse parameter order.
 */
export function createCourse(
  name: string,
  room: string = '',
  teacher: string = '',
  day: number,
  startNode: number,
  endNode: number,
  startWeek: number,
  endWeek: number,
  type: number = 0,
  startTime: string = '',
  endTime: string = '',
  credit: number = 0,
  note: string = ''
): JwCourseRecord {
  const course: JwCourseRecord = {
    name: name,
    room: room,
    teacher: teacher,
    day: day,
    startNode: startNode,
    endNode: endNode,
    startWeek: startWeek,
    endWeek: endWeek,
    type: type,
    startTime: startTime,
    endTime: endTime,
    credit: credit,
    note: note
  };
  return course;
}

export function explicitScheduleEnd(first: number, length: number): number | null {
  if (first < 1 || first > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
    return null;
  }
  if (length < 1 || length > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
    return null;
  }
  if (first > EXPLICIT_SCHEDULE_RESOURCE_BOUND - length + 1) {
    return null;
  }
  return first + length - 1;
}

export function explicitSchedulePair(group: number): NodeRange | null {
  if (group < 1 || group > Math.floor(EXPLICIT_SCHEDULE_RESOURCE_BOUND / 2)) {
    return null;
  }
  const range: NodeRange = { start: group * 2 - 1, end: group * 2 };
  return range;
}

// ─── String helpers (Kotlin stdlib replacements) ───────────────────────────

export function parseIntOrNull(value: string): number | null {
  const text = value.trim();
  if (!/^[+-]?[0-9]+$/.test(text)) {
    return null;
  }
  const parsed = parseInt(text, 10);
  return isNaN(parsed) ? null : parsed;
}

export function parseFloatOrNull(value: string): number | null {
  const text = value.trim();
  if (!/^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$/.test(text)) {
    return null;
  }
  const parsed = parseFloat(text);
  return isFinite(parsed) ? parsed : null;
}

export function isFiniteNumber(value: number): boolean {
  return !isNaN(value) && isFinite(value);
}

export function substringBefore(text: string, separator: string): string {
  const index = text.indexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

export function substringAfter(text: string, separator: string): string {
  const index = text.indexOf(separator);
  return index < 0 ? text : text.substring(index + separator.length);
}

/** Kotlin's String.substringAfter(delimiter): text after the FIRST occurrence, or the whole text. */
export function substringAfterFirst(text: string, separator: string): string {
  const index = text.indexOf(separator);
  return index < 0 ? text : text.substring(index + separator.length);
}

export function substringBeforeLast(text: string, separator: string): string {
  const index = text.lastIndexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

export function substringAfterLast(text: string, separator: string): string {
  const index = text.lastIndexOf(separator);
  return index < 0 ? text : text.substring(index + separator.length);
}

export function removePrefix(text: string, prefix: string): string {
  return text.startsWith(prefix) ? text.substring(prefix.length) : text;
}

export function removeSuffix(text: string, suffix: string): string {
  return text.endsWith(suffix) ? text.substring(0, text.length - suffix.length) : text;
}

export function removeSurrounding(text: string, prefix: string, suffix: string): string {
  const firstIndex = text.indexOf(prefix);
  const lastIndex = text.lastIndexOf(suffix);
  if (firstIndex === -1 || lastIndex === -1) {
    return text;
  }
  if (firstIndex > lastIndex - prefix.length) {
    return text;
  }
  if (lastIndex + suffix.length < text.length) {
    return text;
  }
  return text.substring(firstIndex + prefix.length, lastIndex);
}

/** Kotlin's String.substringAfter(delimiter, missingDelimiterValue). */
export function substringAfterOrElse(text: string, separator: string, fallback: string): string {
  const index = text.indexOf(separator);
  return index < 0 ? fallback : text.substring(index + separator.length);
}

/** Kotlin's String.substringAfter(delimiter, "") — empty when the delimiter is absent. */
export function substringAfterOrEmpty(text: string, separator: string): string {
  return substringAfterOrElse(text, separator, '');
}

/** Kotlin's String.substringAfterLast(delimiter, "") — empty when the delimiter is absent. */
export function substringAfterLastOrEmpty(text: string, separator: string): string {
  const index = text.lastIndexOf(separator);
  return index < 0 ? '' : text.substring(index + separator.length);
}

/** Kotlin's String.substringBefore(delimiter, missingDelimiterValue). */
export function substringBeforeOrElse(text: string, separator: string, fallback: string): string {
  const index = text.indexOf(separator);
  return index < 0 ? fallback : text.substring(0, index);
}

export function isBlank(text: string): boolean {
  return text.trim().length === 0;
}

/** Kotlin's String.split(' ') keeps empty fragments; JS behaves the same. */
export function splitChar(text: string, separator: string): string[] {
  return text.split(separator);
}

// ─── Week / node ranges (port of JwSchoolWeekRanges.kt) ────────────────────

/**
 * Explicit week lists for declared school layouts; unknown text invalidates the whole arrangement.
 */
export function schoolWeekRanges(raw: string, trailingParityAppliesToAll: boolean = false): WeekRange[] {
  let text = raw.trim()
    .replace(/（/g, '(')
    .replace(/）/g, ')')
    .replace(/\s+/g, '');
  if (text.length === 0) {
    return [];
  }
  let globalParity: string = '';
  if (trailingParityAppliesToAll && countChar(text, '单') + countChar(text, '双') === 1) {
    const suffix = /(?:\(([单双])周?\)|([单双])周?)$/.exec(text);
    if (suffix !== null) {
      globalParity = suffix[1].length > 0 ? suffix[1] : (suffix[2] ?? '');
      text = text.substring(0, suffix.index);
    }
  }
  const result: WeekRange[] = [];
  for (const rawToken of splitAny(text, [',', '，'])) {
    const match = /^第?([0-9]+)(?:-([0-9]+))?([单双])?周?(?:\(([单双])周?\))?$/.exec(rawToken);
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
    // Resource bound, not a claim about a school's semester length.
    if (first < 1 || first > 366 || last < first || last > 366) {
      return [];
    }
    const markers: string[] = [];
    for (const marker of [globalParity, match[3], match[4]]) {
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
  return distinctWeekRanges(result);
}

export function schoolNodeRanges(raw: string): NodeRange[] {
  const ranges: NodeRange[] = [];
  for (const token of splitAny(raw, [',', '，'])) {
    const match = /^([0-9]+)(?:\s*-\s*([0-9]+))?$/.exec(token.trim());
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
    ranges.push({ start: first, end: last });
  }
  const sorted = ranges.slice().sort((left: NodeRange, right: NodeRange): number => {
    if (left.start !== right.start) {
      return left.start - right.start;
    }
    return left.end - right.end;
  });
  const result: NodeRange[] = [];
  for (const range of sorted) {
    const previous = result.length > 0 ? result[result.length - 1] : null;
    if (previous !== null && range.start <= previous.end + 1) {
      result[result.length - 1] = { start: previous.start, end: Math.max(previous.end, range.end) };
    } else {
      result.push({ start: range.start, end: range.end });
    }
  }
  return result;
}

export function distinctWeekRanges(ranges: WeekRange[]): WeekRange[] {
  const result: WeekRange[] = [];
  for (const range of ranges) {
    let duplicate = false;
    for (const seen of result) {
      if (seen.first === range.first && seen.last === range.last && seen.parity === range.parity) {
        duplicate = true;
        break;
      }
    }
    if (!duplicate) {
      result.push(range);
    }
  }
  return result;
}

// ─── Regex helpers ─────────────────────────────────────────────────────────

/** All non-overlapping matches, mirroring Kotlin's Regex.findAll. */
export function regexAll(text: string, regex: RegExp): RegExpExecArray[] {
  const result: RegExpExecArray[] = [];
  const global = new RegExp(regex.source, regex.flags.indexOf('g') >= 0 ? regex.flags : regex.flags + 'g');
  let match: RegExpExecArray | null = global.exec(text);
  while (match !== null) {
    result.push(match);
    match = global.exec(text);
  }
  return result;
}

/** The first match, mirroring Kotlin's Regex.find. */
export function regexFirst(text: string, regex: RegExp): RegExpExecArray | null {
  const match = regex.exec(text);
  return match;
}

/** A whole-string match, mirroring Kotlin's Regex.matchEntire / matches. */
export function regexEntire(text: string, regex: RegExp): RegExpExecArray | null {
  const match = regex.exec(text);
  if (match === null) {
    return null;
  }
  if (match.index !== 0 || match[0].length !== text.length) {
    return null;
  }
  return match;
}

/** Kotlin's Regex.containsMatchIn. */
export function regexContains(text: string, regex: RegExp): boolean {
  return regex.test(text);
}

/** Kotlin's Regex.replace: every occurrence is replaced. */
export function regexReplace(text: string, regex: RegExp, replacement: string): string {
  const global = new RegExp(regex.source, regex.flags.indexOf('g') >= 0 ? regex.flags : regex.flags + 'g');
  return text.replace(global, replacement);
}

// ─── JavaScript source reading (port of JwScriptMask.kt / JwScriptSource.kt) ──

export interface ScriptMask {
  /** Text with comments and regex literals hidden; string literals stay visible. */
  plain: string;
  /** Text with comments, regex literals and string literals hidden. */
  code: string;
}

export interface ScriptAssignment {
  target: string;
  operator: string;
  expression: string;
  start: number;
}

export interface ScriptMatch {
  /** The whole match. */
  value: string;
  /** Capture groups. */
  groups: string[];
  /** Match start index. */
  start: number;
  /** Match end index, inclusive (Kotlin's MatchResult.range.last). */
  end: number;
}

export interface ScriptArguments {
  values: string[];
  close: number;
}

export interface ScriptJsonLiteral {
  json: string;
  value: Object;
  start: number;
  end: number;
}

/** One open bracket in the JavaScript source. */
export interface ScriptBracket {
  index: number;
  open: string;
}

export function isJsIdentifierStartChar(ch: string): boolean {
  const code = ch.charCodeAt(0);
  if (code >= 0x80) {
    return true;
  }
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || ch === '_' || ch === '$';
}

export function isJsIdentifierPartChar(ch: string): boolean {
  const code = ch.charCodeAt(0);
  if (code >= 0x80) {
    return true;
  }
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) ||
    (code >= 48 && code <= 57) || ch === '_' || ch === '$';
}

function isWhitespaceChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\f' || ch === '\v';
}

/** Preserve offsets while hiding comments, strings and regexes from static data readers. */
export function maskScript(raw: string): ScriptMask {
  const plainChars: string[] = raw.split('');
  const codeChars: string[] = raw.split('');
  const hide = (start: number, end: number, data: boolean): void => {
    for (let n = start; n < end; n++) {
      if (raw[n] !== '\n' && raw[n] !== '\r') {
        codeChars[n] = ' ';
        if (data) {
          plainChars[n] = ' ';
        }
      }
    }
  };
  const controls: boolean[] = [];
  const objects: boolean[] = [];
  let operand = true;
  let token = '';
  let i = 0;
  while (i < raw.length) {
    const c = raw[i];
    const next = i + 1 < raw.length ? raw[i + 1] : '';
    if (isWhitespaceChar(c)) {
      i++;
      continue;
    }
    if (c === '/' && next === '/') {
      const start = i;
      while (i < raw.length && raw[i] !== '\r' && raw[i] !== '\n') {
        i++;
      }
      hide(start, i, true);
      continue;
    }
    if (c === '/' && next === '*') {
      const start = i;
      const close = raw.indexOf('*/', i + 2);
      i = close < 0 ? raw.length : close + 2;
      hide(start, i, true);
      continue;
    }
    if (c === '\'' || c === '"' || c === '`') {
      const start = i;
      i++;
      while (i < raw.length) {
        if (raw[i] === '\\') {
          i = Math.min(i + 2, raw.length);
          continue;
        }
        i++;
        if (raw[i - 1] === c) {
          break;
        }
      }
      hide(start, i, false);
      operand = false;
      token = 'literal';
      continue;
    }
    if (c === '/' && operand && next !== '=') {
      const start = i;
      i++;
      let characterClass = false;
      while (i < raw.length && raw[i] !== '\r' && raw[i] !== '\n') {
        const ch = raw[i];
        i++;
        if (ch === '\\') {
          if (i < raw.length) {
            i++;
          }
          continue;
        }
        if (ch === '[') {
          characterClass = true;
        }
        if (ch === ']') {
          characterClass = false;
        }
        if (ch === '/' && !characterClass) {
          break;
        }
      }
      while (i < raw.length && isJsIdentifierPartChar(raw[i])) {
        i++;
      }
      hide(start, i, true);
      operand = false;
      token = 'literal';
      continue;
    }
    if (isJsIdentifierStartChar(c)) {
      const start = i;
      i++;
      while (i < raw.length && isJsIdentifierPartChar(raw[i])) {
        i++;
      }
      const member = token === '.';
      token = raw.substring(start, i);
      const keywords: string[] = ['return', 'throw', 'case', 'delete', 'void', 'typeof', 'new',
        'in', 'instanceof', 'yield', 'await', 'else', 'do'];
      operand = !member && keywords.indexOf(token) < 0;
      continue;
    }
    if (c >= '0' && c <= '9') {
      i++;
      while (i < raw.length && (/[A-Za-z0-9]/.test(raw[i]) || raw[i] === '.' || raw[i] === '_')) {
        i++;
      }
      token = 'literal';
      operand = false;
      continue;
    }
    if (c === '(') {
      const keywords: string[] = ['if', 'while', 'for', 'with', 'switch', 'catch'];
      controls.push(keywords.indexOf(token) >= 0);
      operand = true;
    } else if (c === ')') {
      operand = controls.length > 0 && controls.pop() === true;
    } else if (c === '{') {
      const keywords: string[] = ['', ';', ')', '=>', 'else', 'try', 'finally', 'do'];
      objects.push(operand && keywords.indexOf(token) < 0);
      operand = true;
    } else if (c === '}') {
      operand = !(objects.length > 0 && objects.pop() === true);
    } else if (c === ']') {
      operand = false;
    } else if (c === '.') {
      operand = false;
    } else if (c === '+' || c === '-') {
      operand = next !== c;
    } else {
      operand = true;
    }
    if (c === '=' && next === '>') {
      i++;
      operand = true;
      token = '=>';
    } else {
      token = c;
    }
    i++;
  }
  const plain: string = plainChars.join('');
  const code: string = codeChars.join('');
  return { plain: plain, code: code };
}

/** Static script text and a same-length lexical mask. No JavaScript is executed. */
export class JwScriptSource {
  text: string = '';
  code: string = '';
  private assignmentCache: ScriptAssignment[] | null = null;

  constructor(source: string) {
    let raw = source;
    if (source.trimStart().startsWith('<')) {
      const scripts: string[] = [];
      const doc = parseHtml(source);
      for (const element of selectAll(doc, 'script')) {
        let data = '';
        for (const child of element.children) {
          if (child.tag === '') {
            data += child.textContent;
          }
        }
        scripts.push(data);
      }
      raw = scripts.join('\n');
    }
    const mask = maskScript(raw);
    this.text = mask.plain;
    this.code = mask.code;
  }

  matches(regex: RegExp): ScriptMatch[] {
    const results: ScriptMatch[] = [];
    const flags = regex.flags.indexOf('g') >= 0 ? regex.flags : regex.flags + 'g';
    const re = new RegExp(regex.source, flags);
    let match: RegExpExecArray | null = re.exec(this.text);
    while (match !== null) {
      const start = match.index;
      if (this.code[start] === this.text[start] && !isWhitespaceChar(this.text[start])) {
        const found: ScriptMatch = {
          value: match[0],
          groups: match.slice(0),
          start: start,
          end: start + match[0].length - 1
        };
        results.push(found);
      }
      if (match[0].length === 0) {
        re.lastIndex++;
      }
      match = re.exec(this.text);
    }
    return results;
  }

  /** Balanced argument/array contents, including nested arrays, objects and calls. */
  arguments(open: number): ScriptArguments | null {
    const stack: string[] = [];
    const values: string[] = [];
    let start = open + 1;
    for (let i = open; i < this.code.length; i++) {
      const c = this.code[i];
      if (c === '(' || c === '[' || c === '{') {
        stack.push(c);
        if (stack.length > 64) {
          return null;
        }
      } else if (c === ')' || c === ']' || c === '}') {
        const expected = c === ')' ? '(' : (c === ']' ? '[' : '{');
        if (stack.length === 0 || stack.pop() !== expected) {
          return null;
        }
        if (stack.length === 0) {
          if (i > start || values.length > 0) {
            values.push(this.text.substring(start, i).trim());
          }
          return { values: values, close: i };
        }
      } else if (c === ',' && stack.length === 1) {
        values.push(this.text.substring(start, i).trim());
        start = i + 1;
      }
    }
    return null;
  }

  get assignments(): ScriptAssignment[] {
    if (this.assignmentCache === null) {
      this.assignmentCache = this.scanAssignments();
    }
    return this.assignmentCache;
  }

  /** The Kotlin regex used a negative lookbehind; ArkTS has none, so this scans manually. */
  private scanAssignments(): ScriptAssignment[] {
    const results: ScriptAssignment[] = [];
    const text = this.text;
    const code = this.code;
    let i = 0;
    while (i < text.length) {
      if (code[i] !== text[i] || isWhitespaceChar(text[i])) {
        i++;
        continue;
      }
      if (!isJsIdentifierStartChar(text[i])) {
        i++;
        continue;
      }
      const path = this.readIdentifierPath(text, i);
      if (path === null) {
        i++;
        continue;
      }
      // Kotlin's lookbehind: the match may not start right after an identifier part.
      if (i > 0 && isJsIdentifierPartChar(text[i - 1])) {
        i = path.end;
        continue;
      }
      let j = path.end;
      while (j < text.length && isWhitespaceChar(text[j])) {
        j++;
      }
      let operator = '';
      if (text[j] === '+' && text[j + 1] === '=') {
        operator = '+=';
        j += 2;
      } else if (text[j] === '=' && text[j + 1] !== '=' && text[j + 1] !== '>') {
        operator = '=';
        j += 1;
      } else {
        i = path.end;
        continue;
      }
      while (j < text.length && isWhitespaceChar(text[j])) {
        j++;
      }
      const start = j;
      let end = start;
      let depth = 0;
      while (end < code.length) {
        const c = code[end];
        if (depth === 0 && (c === ';' || c === ',')) {
          break;
        }
        if (depth === 0 && (c === '\n' || c === '\r')) {
          let left = end - 1;
          while (left >= start && isWhitespaceChar(code[left])) {
            left--;
          }
          let right = end + 1;
          while (right < code.length && isWhitespaceChar(code[right])) {
            right++;
          }
          const previous = left >= start ? code[left] : '';
          const next = right < code.length ? code[right] : '';
          const continued = (previous.length > 0 && '+-*/%=?:&|^!~<>'.indexOf(previous) >= 0) ||
            (next.length > 0 && '.([+-*/%?:&|^<>'.indexOf(next) >= 0);
          if (!continued) {
            break;
          }
        }
        if (c === '(' || c === '[' || c === '{') {
          depth++;
        } else if (c === ')' || c === ']' || c === '}') {
          if (depth === 0) {
            break;
          }
          depth--;
        }
        end++;
      }
      const assignment: ScriptAssignment = {
        target: text.substring(i, path.end).replace(/\s+/g, ''),
        operator: operator,
        expression: text.substring(start, end).trim(),
        start: i
      };
      results.push(assignment);
      i = path.end;
    }
    return results;
  }

  /** Reads a JS identifier path (a.b.c) starting at `from`; returns the exclusive end index. */
  private readIdentifierPath(text: string, from: number): ScriptPathEnd | null {
    let i = from;
    if (i >= text.length || !isJsIdentifierStartChar(text[i])) {
      return null;
    }
    i++;
    while (i < text.length && isJsIdentifierPartChar(text[i])) {
      i++;
    }
    for (;;) {
      let j = i;
      while (j < text.length && isWhitespaceChar(text[j])) {
        j++;
      }
      if (j >= text.length || text[j] !== '.') {
        break;
      }
      j++;
      while (j < text.length && isWhitespaceChar(text[j])) {
        j++;
      }
      if (j >= text.length || !isJsIdentifierStartChar(text[j])) {
        break;
      }
      j++;
      while (j < text.length && isJsIdentifierPartChar(text[j])) {
        j++;
      }
      i = j;
    }
    return { end: i };
  }

  string(expression: string): string | null {
    return this.staticString(expression, new Map<string, string>());
  }

  private staticKey(value: string): string {
    return value.replace(/\s+/g, '').replace(/^this\./, '');
  }

  /** Only string literals, snapshots of bindings, parentheses and string concatenation. */
  private staticString(expression: string, bindings: Map<string, string>): string | null {
    const text = expression;
    let index = 0;
    const spaces = (): void => {
      while (index < text.length && isWhitespaceChar(text[index])) {
        index++;
      }
    };
    const read = (depth: number): string | null => {
      if (depth > 64) {
        return null;
      }
      let result = '';
      for (;;) {
        spaces();
        let value: string | null = null;
        if (index < text.length && (text[index] === '\'' || text[index] === '"')) {
          const quote = text[index];
          const start = index;
          index++;
          while (index < text.length) {
            if (text[index] === '\\') {
              index = Math.min(index + 2, text.length);
              continue;
            }
            index++;
            if (text[index - 1] === quote) {
              break;
            }
          }
          const literal = text.substring(start, index);
          if (literal.length < 2 || literal[literal.length - 1] !== quote) {
            return null;
          }
          // org.json only accepts double quoted strings.
          if (quote !== '"') {
            return null;
          }
          try {
            const parsed = JSON.parse(literal) as Object;
            if (typeof parsed !== 'string') {
              return null;
            }
            value = parsed as string;
          } catch (error) {
            return null;
          }
        } else if (index < text.length && text[index] === '(') {
          index++;
          const nested = read(depth + 1);
          if (nested === null) {
            return null;
          }
          spaces();
          if (index >= text.length || text[index] !== ')') {
            return null;
          }
          index++;
          value = nested;
        } else {
          const path = this.readIdentifierPath(text, index);
          if (path === null) {
            return null;
          }
          const pathText = text.substring(index, path.end);
          index = path.end;
          const bound = bindings.get(this.staticKey(pathText));
          if (bound === undefined) {
            return null;
          }
          value = bound;
        }
        if (result.length + value.length > 1048576) {
          return null;
        }
        result += value;
        spaces();
        if (index >= text.length || text[index] !== '+') {
          return result;
        }
        index++;
      }
    };
    const result = read(0);
    if (result === null) {
      return null;
    }
    spaces();
    return index === text.length ? result : null;
  }

  resolveString(binding: string, before: number, until: number): string | null {
    const name = this.staticKey(binding);
    const deferred = this.readIdentifierPath(binding.trim(), 0) !== null &&
      !this.assignments.some((item: ScriptAssignment): boolean =>
        this.staticKey(item.target) === name && item.start < before);
    const limit = deferred ? until : before;
    const values = new Map<string, string>();
    let expanded = 0;
    for (const item of this.assignments) {
      if (item.start >= limit) {
        break;
      }
      const target = this.staticKey(item.target);
      const value = this.staticString(item.expression, values);
      let result: string | null = null;
      if (item.operator === '+=') {
        const previous = values.get(target);
        if (previous !== undefined && value !== null) {
          result = previous + value;
        }
      } else {
        result = value;
      }
      if (result === null) {
        values.delete(target);
      } else {
        expanded += result.length;
        if (expanded > 1048576) {
          return null;
        }
        values.set(target, result);
      }
    }
    return this.staticString(binding, values);
  }
}

/** Read static JSON literals by schema, without executing scripts. */
export function findScriptJsonLiterals(source: string): ScriptJsonLiteral[] {
  const scripts: string[] = [];
  if (source.trimStart().startsWith('<')) {
    const doc = parseHtml(source);
    for (const element of selectAll(doc, 'script')) {
      let data = '';
      for (const child of element.children) {
        if (child.tag === '') {
          data += child.textContent;
        }
      }
      scripts.push(data);
    }
  } else {
    scripts.push(source);
  }
  const literals: ScriptJsonLiteral[] = [];
  for (const script of scripts) {
    const mask = maskScript(script);
    const code = mask.code;
    const ranges: ColumnSpan[] = [];
    const pending: ColumnSpan[] = [];
    const stack: ScriptBracket[] = [];
    let tooDeep = false;
    for (let index = 0; index < script.length; index++) {
      const ch = code[index];
      if (ch === '[' || ch === '{') {
        stack.push({ index: index, open: ch });
        if (stack.length > 64) {
          tooDeep = true;
        }
      } else if ((ch === ']' || ch === '}') && stack.length > 0) {
        const top = stack.pop() as ScriptBracket;
        if ((top.open === '[') !== (ch === ']')) {
          tooDeep = true;
        }
        if (!tooDeep) {
          pending.push({ start: top.index, end: index });
        }
        if (stack.length === 0) {
          if (!tooDeep) {
            for (const range of pending) {
              ranges.push(range);
            }
          }
          pending.length = 0;
          tooDeep = false;
        }
      }
    }
    ranges.sort((left: NodeRange, right: NodeRange): number =>
      left.start - right.start);
    for (const range of ranges) {
      const json = script.substring(range.start, range.end + 1);
      try {
        const value = JSON.parse(json) as Object;
        literals.push({ json: json, value: value, start: range.start, end: range.end });
      } catch (error) {
        continue;
      }
    }
  }
  return literals;
}

// ─── Small collection helpers ──────────────────────────────────────────────

export function countChar(text: string, target: string): number {
  let count = 0;
  for (let i = 0; i < text.length; i++) {
    if (text[i] === target) {
      count++;
    }
  }
  return count;
}

export function splitAny(text: string, separators: string[]): string[] {
  const parts: string[] = [];
  let current = '';
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (separators.indexOf(ch) >= 0) {
      parts.push(current);
      current = '';
    } else {
      current += ch;
    }
  }
  parts.push(current);
  return parts;
}

/** Kotlin's `List.distinct()` on data classes, expressed as a value key. */
export function courseKey(course: JwCourseRecord): string {
  return [
    course.name, course.room, course.teacher, course.day, course.startNode, course.endNode,
    course.startWeek, course.endWeek, course.type, course.startTime, course.endTime,
    course.credit, course.note
  ].join('');
}

export function distinctCourses(courses: JwCourseRecord[]): JwCourseRecord[] {
  const seen: string[] = [];
  const result: JwCourseRecord[] = [];
  for (const course of courses) {
    const key = courseKey(course);
    if (seen.indexOf(key) < 0) {
      seen.push(key);
      result.push(course);
    }
  }
  return result;
}

function countKeys(courses: JwCourseRecord[]): Map<string, number> {
  const counts = new Map<string, number>();
  for (const course of courses) {
    const key = courseKey(course);
    counts.set(key, (counts.get(key) ?? 0) + 1);
  }
  return counts;
}

function sameCounts(left: Map<string, number>, right: Map<string, number>): boolean {
  if (left.size !== right.size) {
    return false;
  }
  for (const key of left.keys()) {
    if (left.get(key) !== right.get(key)) {
      return false;
    }
  }
  return true;
}

// ─── HTML helpers (Jsoup replacements on top of SimpleHtml) ─────────────────

const BR_PATTERN_IGNORE_CASE: RegExp = /<br\s*\/?>/i;
const BR_PATTERN: RegExp = /<br\s*\/?>/;

const BLOCK_TAGS: string[] = [
  'html', 'head', 'body', 'frameset', 'script', 'noscript', 'style', 'meta', 'link', 'title',
  'frame', 'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'ul', 'ol', 'pre', 'div', 'table', 'tr',
  'td', 'th', 'form', 'fieldset', 'hr', 'article', 'section', 'nav', 'aside', 'hgroup',
  'header', 'footer', 'figure', 'figcaption', 'address', 'main', 'center', 'dir', 'details',
  'summary', 'dialog', 'menu'
];

/** Decodes the HTML entities Jsoup resolves while parsing. */
export function decodeEntities(text: string): string {
  if (text.indexOf('&') < 0) {
    return text;
  }
  return text.replace(/&(#x?[0-9A-Fa-f]+|[a-zA-Z][a-zA-Z0-9]*);/g, (match: string, body: string): string => {
    if (body.startsWith('#')) {
      const isHex = body.charAt(1) === 'x' || body.charAt(1) === 'X';
      const digits = isHex ? body.substring(2) : body.substring(1);
      const code = parseInt(digits, isHex ? 16 : 10);
      if (isNaN(code)) {
        return match;
      }
      return String.fromCharCode(code);
    }
    switch (body) {
      case 'nbsp': return ' ';
      case 'amp': return '&';
      case 'lt': return '<';
      case 'gt': return '>';
      case 'quot': return '"';
      case 'apos': return "'";
      case 'ensp': return ' ';
      case 'emsp': return ' ';
      case 'thinsp': return ' ';
      case 'nbsp;': return ' ';
      default: return match;
    }
  });
}

function isBlankString(text: string): boolean {
  return text.trim().length === 0;
}

function appendJsoupText(element: SimpleHtmlElement, out: string[]): void {
  for (const child of element.children) {
    if (child.tag === '') {
      out.push(child.textContent);
    } else if (child.tag === 'script' || child.tag === 'style') {
      // Jsoup keeps script/style bodies as data nodes, which text() ignores.
    } else {
      const isBlock: boolean = BLOCK_TAGS.indexOf(child.tag) >= 0;
      const current = out.join('');
      if (isBlock && current.length > 0 && !isBlankString(current)) {
        out.push(' ');
      }
      appendJsoupText(child, out);
      const after = out.join('');
      if (isBlock && after.length > 0 && !isBlankString(after)) {
        out.push(' ');
      }
    }
  }
}

/** Jsoup's Element.text() semantics over a SimpleHtml tree. */
export function jsoupText(element: SimpleHtmlElement): string {
  const parts: string[] = [];
  appendJsoupText(element, parts);
  return normaliseWhitespace(decodeEntities(parts.join('')));
}

/** Jsoup's normaliseWhitespace: \r\n\t collapse into single spaces. */
export function normaliseWhitespace(text: string): string {
  return text.replace(/[\r\n\t]/g, ' ').replace(/ /g, ' ').replace(/\s+/g, ' ').trim();
}

/** Jsoup's parseBodyFragment(raw).text().trim() */
export function htmlToText(html: string): string {
  const element = parseHtml(html);
  return jsoupText(element);
}

/** Jsoup's Element.ownText(): direct text nodes only. */
export function ownText(element: SimpleHtmlElement): string {
  let result = '';
  for (const child of element.children) {
    if (child.tag === '') {
      result += child.textContent;
    }
  }
  return result.trim();
}

/** Splits on `<br>` and returns the trimmed text of every fragment. */
export function splitBr(html: string, ignoreCase: boolean = true): string[] {
  const parts: string[] = html.split(ignoreCase ? BR_PATTERN_IGNORE_CASE : BR_PATTERN);
  const result: string[] = [];
  for (const part of parts) {
    result.push(htmlToText(part));
  }
  return result;
}

/** Same as splitBr but for an element's inner HTML. */
export function elementLines(element: SimpleHtmlElement, ignoreCase: boolean = true): string[] {
  return splitBr(element.html(), ignoreCase);
}

/** Direct element children (Jsoup's Element.children()). */
export function elementChildren(element: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const child of element.children) {
    if (child.tag !== '') {
      result.push(child);
    }
  }
  return result;
}

/** All descendant elements in document order. */
export function descendants(element: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const child of element.children) {
    if (child.tag === '') {
      continue;
    }
    result.push(child);
    for (const nested of descendants(child)) {
      result.push(nested);
    }
  }
  return result;
}

/** Jsoup's Element.nextElementSibling() */
export function nextElementSibling(element: SimpleHtmlElement): SimpleHtmlElement | null {
  const parent = element.parent;
  if (parent === null) {
    return null;
  }
  const siblings = elementChildren(parent);
  const index = siblings.indexOf(element);
  if (index < 0 || index + 1 >= siblings.length) {
    return null;
  }
  return siblings[index + 1];
}

/** Element attribute or an empty string (Jsoup's Element.attr). */
export function attr(element: SimpleHtmlElement, name: string): string {
  return element.attributes[name] ?? '';
}

/** Whether the element carries the attribute at all (Jsoup's hasAttr). */
export function hasAttr(element: SimpleHtmlElement, name: string): boolean {
  return element.attributes[name] !== undefined;
}

/** Jsoup's Element.text() */
export function elementText(element: SimpleHtmlElement): string {
  return jsoupText(element);
}

// ─── Minimal CSS selector engine ───────────────────────────────────────────

interface AttrCondition {
  name: string;
  op: string;
  value: string;
}

interface CompoundSelector {
  tag: string;
  id: string;
  classes: string[];
  attrs: AttrCondition[];
  has: HasSelector[];
}

interface HasSelector {
  childOnly: boolean;
  parts: SelectorPart[];
}

interface SelectorPart {
  combinator: string;
  compound: CompoundSelector;
}

function parseAttrCondition(text: string): AttrCondition {
  const condition: AttrCondition = { name: '', op: 'exists', value: '' };
  const match = /^([^\s\]~^$*|=]+)\s*(\^=|\$=|\*=|~=|=)?\s*(.*)$/.exec(text.trim());
  if (match === null) {
    condition.name = text.trim();
    return condition;
  }
  condition.name = match[1];
  condition.op = match[2] ?? 'exists';
  let value = match[3] ?? '';
  if (value.length >= 2 && ((value.startsWith('"') && value.endsWith('"')) ||
    (value.startsWith("'") && value.endsWith("'")))) {
    value = value.substring(1, value.length - 1);
  }
  condition.value = value;
  return condition;
}

function parseCompound(text: string): CompoundSelector {
  const compound: CompoundSelector = {
    tag: '', id: '', classes: [], attrs: [], has: []
  };
  let index = 0;
  const source = text.trim();
  if (source.length === 0) {
    return compound;
  }
  if (source[0] !== '#' && source[0] !== '.' && source[0] !== '[' && source[0] !== ':' &&
    source[0] !== '*') {
    let tag = '';
    while (index < source.length && /[A-Za-z0-9_\-]/.test(source[index])) {
      tag += source[index];
      index++;
    }
    compound.tag = tag.toLowerCase();
  } else if (source[0] === '*') {
    index++;
  }
  while (index < source.length) {
    const ch = source[index];
    if (ch === '#') {
      index++;
      let id = '';
      while (index < source.length && !'.#[(:'.includes(source[index])) {
        id += source[index];
        index++;
      }
      compound.id = id;
    } else if (ch === '.') {
      index++;
      let name = '';
      while (index < source.length && !'.#[(:'.includes(source[index])) {
        name += source[index];
        index++;
      }
      compound.classes.push(name);
    } else if (ch === '[') {
      index++;
      let body = '';
      while (index < source.length && source[index] !== ']') {
        body += source[index];
        index++;
      }
      index++;
      compound.attrs.push(parseAttrCondition(body));
    } else if (ch === ':') {
      index++;
      let name = '';
      while (index < source.length && source[index] !== '(' && source[index] !== ':') {
        name += source[index];
        index++;
      }
      if (name === 'has' && index < source.length && source[index] === '(') {
        index++;
        let body = '';
        let depth = 1;
        while (index < source.length && depth > 0) {
          const inner = source[index];
          if (inner === '(') {
            depth++;
          } else if (inner === ')') {
            depth--;
            if (depth === 0) {
              index++;
              break;
            }
          }
          body += inner;
          index++;
        }
        const trimmed = body.trim();
        const childOnly = trimmed.startsWith('>');
        const inner = childOnly ? trimmed.substring(1).trim() : trimmed;
        compound.has.push({ childOnly: childOnly, parts: parseSelectorParts(inner) });
      }
    } else {
      index++;
    }
  }
  return compound;
}

function splitSelectorParts(source: string): string[] {
  const parts: string[] = [];
  let current = '';
  let depth = 0;
  for (let i = 0; i < source.length; i++) {
    const ch = source[i];
    if (ch === '[' || ch === '(') {
      depth++;
    } else if (ch === ']' || ch === ')') {
      depth--;
    }
    if (depth === 0 && (ch === ' ' || ch === '\t' || ch === '\n' || ch === '>')) {
      if (current.length > 0) {
        parts.push(current);
        current = '';
      }
      if (ch === '>') {
        parts.push('>');
      }
      continue;
    }
    current += ch;
  }
  if (current.length > 0) {
    parts.push(current);
  }
  return parts;
}

function parseSelectorParts(source: string): SelectorPart[] {
  const tokens = splitSelectorParts(source);
  const parts: SelectorPart[] = [];
  let combinator = ' ';
  for (const token of tokens) {
    if (token === '>') {
      combinator = '>';
      continue;
    }
    parts.push({ combinator: combinator, compound: parseCompound(token) });
    combinator = ' ';
  }
  return parts;
}

function parseSelectorList(selector: string): SelectorPart[][] {
  const lists: SelectorPart[][] = [];
  const tokens = splitSelectorParts(selector);
  // A comma always separates whole selectors; re-split on the raw source.
  const rawParts: string[] = [];
  let current = '';
  let depth = 0;
  for (let i = 0; i < selector.length; i++) {
    const ch = selector[i];
    if (ch === '[' || ch === '(') {
      depth++;
    } else if (ch === ']' || ch === ')') {
      depth--;
    }
    if (ch === ',' && depth === 0) {
      rawParts.push(current);
      current = '';
      continue;
    }
    current += ch;
  }
  rawParts.push(current);
  for (const raw of rawParts) {
    const trimmed = raw.trim();
    if (trimmed.length > 0) {
      lists.push(parseSelectorParts(trimmed));
    }
  }
  return lists;
}

function classList(element: SimpleHtmlElement): string[] {
  const raw = element.className;
  if (raw.length === 0) {
    return [];
  }
  return raw.split(/\s+/);
}

function matchesAttrCondition(element: SimpleHtmlElement, condition: AttrCondition): boolean {
  const value = element.attributes[condition.name];
  if (value === undefined) {
    return false;
  }
  switch (condition.op) {
    case 'exists':
      return true;
    case '=':
      return value === condition.value;
    case '*=':
      return value.indexOf(condition.value) >= 0;
    case '^=':
      return value.startsWith(condition.value);
    case '$=':
      return value.endsWith(condition.value);
    case '~=':
      return classList(element).indexOf(condition.value) >= 0;
    default:
      return false;
  }
}

function matchesCompound(element: SimpleHtmlElement, compound: CompoundSelector): boolean {
  if (compound.tag.length > 0 && element.tag !== compound.tag) {
    return false;
  }
  if (compound.id.length > 0 && element.id !== compound.id) {
    return false;
  }
  if (compound.classes.length > 0) {
    const classes = classList(element);
    for (const name of compound.classes) {
      if (classes.indexOf(name) < 0) {
        return false;
      }
    }
  }
  for (const condition of compound.attrs) {
    if (!matchesAttrCondition(element, condition)) {
      return false;
    }
  }
  for (const has of compound.has) {
    const candidates = has.childOnly ? elementChildren(element) : descendants(element);
    let matched = false;
    for (const candidate of candidates) {
      if (matchesSelectorParts(candidate, has.parts)) {
        matched = true;
        break;
      }
    }
    if (!matched) {
      return false;
    }
  }
  return true;
}

function matchesSelectorParts(element: SimpleHtmlElement, parts: SelectorPart[]): boolean {
  if (parts.length === 0) {
    return false;
  }
  if (!matchesCompound(element, parts[parts.length - 1].compound)) {
    return false;
  }
  return matchesAncestors(element, parts.length - 2, parts);
}

function matchesAncestors(element: SimpleHtmlElement, index: number, parts: SelectorPart[]): boolean {
  if (index < 0) {
    return true;
  }
  const part = parts[index];
  if (part.combinator === '>') {
    const parent = element.parent;
    if (parent === null || !matchesCompound(parent, part.compound)) {
      return false;
    }
    return matchesAncestors(parent, index - 1, parts);
  }
  let ancestor = element.parent;
  while (ancestor !== null) {
    if (matchesCompound(ancestor, part.compound) && matchesAncestors(ancestor, index - 1, parts)) {
      return true;
    }
    ancestor = ancestor.parent;
  }
  return false;
}

/** Jsoup's element.select(selector) restricted to the supported selector grammar. */
export function selectAll(root: SimpleHtmlElement, selector: string): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const parts of parseSelectorList(selector)) {
    for (const candidate of descendants(root)) {
      if (matchesSelectorParts(candidate, parts) && result.indexOf(candidate) < 0) {
        result.push(candidate);
      }
    }
  }
  return result;
}

/** Jsoup's element.selectFirst(selector) restricted to the supported selector grammar. */
export function selectFirstOf(root: SimpleHtmlElement, selector: string): SimpleHtmlElement | null {
  for (const parts of parseSelectorList(selector)) {
    for (const candidate of descendants(root)) {
      if (matchesSelectorParts(candidate, parts)) {
        return candidate;
      }
    }
  }
  return null;
}

/**
 * Jsoup's courseTableCandidates flattening: a selected root either is a table
 * itself or contributes the tables it contains.
 */
export function selectTables(root: SimpleHtmlElement, selector: string): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const match of selectAll(root, selector)) {
    if (match.tag === 'table') {
      if (result.indexOf(match) < 0) {
        result.push(match);
      }
    } else {
      for (const table of selectAll(match, 'table')) {
        if (result.indexOf(table) < 0) {
          result.push(table);
        }
      }
    }
  }
  return result;
}

/** Jsoup's element.closest(selector) */
export function closestOf(element: SimpleHtmlElement, selector: string): SimpleHtmlElement | null {
  const lists = parseSelectorList(selector);
  let current: SimpleHtmlElement | null = element;
  while (current !== null) {
    for (const parts of lists) {
      if (matchesSelectorParts(current, parts)) {
        return current;
      }
    }
    current = current.parent;
  }
  return null;
}

/** The nearest ancestor table (Jsoup's element.closest("table")). */
export function closestTable(element: SimpleHtmlElement): SimpleHtmlElement | null {
  let current: SimpleHtmlElement | null = element;
  while (current !== null) {
    if (current.tag === 'table') {
      return current;
    }
    current = current.parent;
  }
  return null;
}

/** Direct rows of a table (Jsoup's "> tr, > thead > tr, > tbody > tr, > tfoot > tr"). */
export function directRows(table: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const child of elementChildren(table)) {
    if (child.tag === 'tr') {
      result.push(child);
    } else if (child.tag === 'thead' || child.tag === 'tbody' || child.tag === 'tfoot') {
      for (const row of elementChildren(child)) {
        if (row.tag === 'tr') {
          result.push(row);
        }
      }
    }
  }
  return result;
}

/** All descendant rows of a table (Jsoup's element.select("tr")). */
export function descendantRows(table: SimpleHtmlElement): SimpleHtmlElement[] {
  return selectAll(table, 'tr');
}

/** All descendant cells of a row (Jsoup's row.select("td")). */
export function descendantCells(row: SimpleHtmlElement): SimpleHtmlElement[] {
  return selectAll(row, 'td');
}

// ─── Candidate table selection (port of JwCourseTableCandidates.kt) ─────────

export type CourseTableParser = (table: SimpleHtmlElement) => JwCourseRecord[];

/**
 * Keep a complete table together. Ambiguous structural fallbacks never combine different layouts.
 */
export function courseTableCandidates(
  allTables: SimpleHtmlElement[],
  preferredTables: SimpleHtmlElement[],
  parse: CourseTableParser
): JwCourseRecord[] {
  const read = (table: SimpleHtmlElement): JwCourseRecord[] => {
    try {
      return parse(table);
    } catch (error) {
      console.error('courseTableCandidates: table parse failed', error);
      return [];
    }
  };
  for (const table of preferredTables) {
    const result = read(table);
    if (result.length > 0) {
      return result;
    }
  }
  const candidates: JwCourseRecord[][] = [];
  for (const table of allTables) {
    if (preferredTables.indexOf(table) >= 0) {
      continue;
    }
    const result = read(table);
    if (result.length > 0) {
      candidates.push(result);
    }
  }
  if (candidates.length === 0) {
    return [];
  }
  const first = candidates[0];
  const contents = countKeys(first);
  for (const candidate of candidates) {
    if (!sameCounts(contents, countKeys(candidate))) {
      return [];
    }
  }
  return first;
}

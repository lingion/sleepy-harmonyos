/**
 * Shared helpers for the Android -> ArkTS parser port.
 *
 * This file is the ArkTS counterpart of the Android files
 *   JwParity.kt / JwUmoocWeeks.kt / JwCourseWeeks.kt /
 *   JwScriptSource.kt / JwScriptMask.kt / JwScriptJson.kt
 * plus the small JSON helpers that Kotlin gets from org.json and
 * kotlinx.serialization.
 *
 * The string / range / HTML helpers live in JwExplicitScheduleBounds.ets;
 * everything exported here is written so that it can be imported by the
 * parser files without touching any pre-existing file.
 */
import { JwCourse } from './JwCourse';
import { JwCourseRecord, WeekRange, EXPLICIT_SCHEDULE_RESOURCE_BOUND } from './JwExplicitScheduleBounds';
import { SimpleHtmlElement, parseHtml } from './SimpleHtml';

// ─── Clock helpers (port of JwCourse.isValidTimeRange) ─────────────────────

const CLOCK_TIME_PATTERN: RegExp = /(?:[01][0-9]|2[0-3]):[0-5][0-9]/;

/** Jsoup-free clock range check; identical to JwCourse.isValidTimeRange. */
export function isValidTimeRange(start: string, end: string): boolean {
  return CLOCK_TIME_PATTERN.test(start) && CLOCK_TIME_PATTERN.test(end) && start < end;
}

/** HHmm integer -> "HH:MM" (port of the inline clockTime helpers). */
export function clockTime(value: number): string {
  if (value === 0) {
    return '';
  }
  const padded: string = value.toString().padStart(4, '0');
  return padded.substring(0, 2) + ':' + padded.substring(2);
}

// ─── Parity helpers (port of JwParity.kt) ─────────────────────────────────

/** A week interval without a parity marker. */
export interface WeekPair {
  first: number;
  last: number;
}

/**
 * 单/双周起点端点修正: 单周起点须奇数 / 双周起点须偶数。
 * 修正后超出 endWeek 时把 end 一并抬到 start。
 */
export function adjustedRange(startWeek: number, endWeek: number, parity: number): WeekPair {
  if (parity !== 1 && parity !== 2) {
    const plain: WeekPair = { first: startWeek, last: endWeek };
    return plain;
  }
  let start: number;
  if (parity === 1) {
    start = startWeek % 2 === 0 ? startWeek + 1 : startWeek;
  } else {
    start = startWeek % 2 !== 0 ? startWeek + 1 : startWeek;
  }
  const result: WeekPair = { first: start, last: Math.max(endWeek, start) };
  return result;
}

// ─── Week run helpers ─────────────────────────────────────────────────────

/** A representable week segment: startWeek..endWeek + type. */
export interface WeekRun {
  startWeek: number;
  endWeek: number;
  type: number;
}

/**
 * 任意周次集合 → 可表示周次段。
 * 步长 1 → 每周段; 步长 2 → 单/双周段; 两种步长混排时在步长切换处断开。
 */
export function splitWeekRuns(weeks: number[]): WeekRun[] {
  const sorted: number[] = [];
  for (const week of weeks) {
    if (week > 0 && sorted.indexOf(week) < 0) {
      sorted.push(week);
    }
  }
  sorted.sort((left: number, right: number): number => left - right);
  if (sorted.length === 0) {
    return [];
  }
  const runs: WeekRun[] = [];
  let runStart: number = 0;
  let prev: number = 0;
  let step: number = 0;
  const flush = (): void => {
    if (runStart === 0) {
      return;
    }
    let type: number = 0;
    if (step === 2) {
      type = runStart % 2 === 1 ? 1 : 2;
    }
    const run: WeekRun = { startWeek: runStart, endWeek: prev, type: type };
    runs.push(run);
  };
  for (const w of sorted) {
    if (runStart === 0) {
      runStart = w;
      prev = w;
      step = 0;
    } else if (w === prev + 1 && step !== 2) {
      prev = w;
      step = 1;
    } else if (w === prev + 2 && step !== 1) {
      prev = w;
      step = 2;
    } else {
      flush();
      runStart = w;
      prev = w;
      step = 0;
    }
  }
  flush();
  return runs;
}

/**
 * 周次列表 → 连续段 (start,end,type)。
 * 单个连续段 → type=0; 整体等差 step=2 → 单周(1)/双周(2); 其余逐段 type=0。
 */
export function weekRuns(weeks: number[]): WeekRun[] {
  if (weeks.length === 0) {
    return [];
  }
  const runs: WeekPair[] = [];
  let start: number = weeks[0];
  let prev: number = weeks[0];
  for (let index = 1; index < weeks.length; index++) {
    const w: number = weeks[index];
    if (w === prev + 1) {
      prev = w;
    } else {
      runs.push({ first: start, last: prev });
      start = w;
      prev = w;
    }
  }
  runs.push({ first: start, last: prev });
  if (runs.length === 1) {
    const single: WeekRun = { startWeek: runs[0].first, endWeek: runs[0].last, type: 0 };
    return [single];
  }
  if (weeks.length >= 2) {
    let allStepTwo: boolean = true;
    for (let index = 1; index < weeks.length; index++) {
      if (weeks[index] - weeks[index - 1] !== 2) {
        allStepTwo = false;
        break;
      }
    }
    if (allStepTwo) {
      const type: number = weeks[0] % 2 === 1 ? 1 : 2;
      const single: WeekRun = { startWeek: weeks[0], endWeek: weeks[weeks.length - 1], type: type };
      return [single];
    }
  }
  const result: WeekRun[] = [];
  for (const run of runs) {
    result.push({ startWeek: run.first, endWeek: run.last, type: 0 });
  }
  return result;
}

/**
 * 周次列表 → (start,end,type) 段, 口径同 JwChengFangParser.weekIntList2WeekBeanList。
 */
export function weekIntList2WeekBeanList(input: number[]): WeekRange[] {
  if (input.length === 0) {
    return [];
  }
  const sorted: number[] = [];
  for (const value of input) {
    if (sorted.indexOf(value) < 0) {
      sorted.push(value);
    }
  }
  sorted.sort((left: number, right: number): number => left - right);
  const list: WeekRange[] = [];
  let reset: number = 0;
  let start: number = 0;
  let end: number = 0;
  let type: number = -1;
  const flush = (): void => {
    list.push({ first: start, last: end, parity: type });
    type = -1;
    reset = 0;
  };
  for (let i = 0; i < sorted.length; i++) {
    if (reset === 1) {
      flush();
    }
    if (i < sorted.length - 1) {
      const gap: number = sorted[i + 1] - sorted[i];
      if (type === -1) {
        start = sorted[i];
        if (gap === 1) {
          type = 0;
          end = sorted[i + 1];
        } else if (gap === 2) {
          type = sorted[i] % 2 !== 0 ? 1 : 2;
          end = sorted[i + 1];
        } else {
          end = sorted[i];
          type = 0;
          reset = 1;
        }
      } else if (type === 0 && gap === 1) {
        end = sorted[i + 1];
      } else if ((type === 1 || type === 2) && gap === 2) {
        end = sorted[i + 1];
      } else {
        reset = 1;
      }
    }
    if (i === sorted.length - 1) {
      if (type === -1) {
        start = sorted[i];
        end = sorted[i];
        type = 0;
      }
      list.push({ first: start, last: end, parity: type });
    }
  }
  return list;
}

// ─── UMOOC weeks (port of JwUmoocWeeks.kt) ─────────────────────────────────

/**
 * UMOOC week expressions. Exclusions must be removed as sets before splitting included ranges.
 */
export function umoocWeeks(raw: string): number[] {
  const text: string = raw.trim().replace(/（/g, '(').replace(/）/g, ')').replace(/\s+/g, '');
  const exclusion: RegExpExecArray | null =
    new RegExp('^(.*?)(?:\\(除([^()]*)\\)|除([^()]*))$').exec(text);
  const include: string = exclusion !== null ? exclusion[1] : text;
  const exclude: string | null = exclusion !== null
    ? (exclusion[2].length > 0 ? exclusion[2] : exclusion[3])
    : null;

  const weekSet = (expression: string, allowSourceDefault: boolean): number[] | null => {
    if (allowSourceDefault && (expression === '全周' || expression === '单周' || expression === '双周')) {
      const result: number[] = [];
      for (let week = 1; week <= 18; week++) {
        if (expression === '全周' || (expression === '单周' && week % 2 === 1)) {
          result.push(week);
        }
      }
      return result;
    }
    const weeks: number[] = [];
    for (const token of expression.split(/[,，、.]/)) {
      const match: RegExpExecArray | null =
        /(?:([单双全])周?)?第?([0-9]+)(?:-([0-9]+))?([单双全])?周?(?:\(([单双全])周?\))?/.exec(token);
      if (match === null) {
        return null;
      }
      const first: number = parseInt(match[2], 10);
      const lastText: string = match[3].length > 0 ? match[3] : match[2];
      const last: number = parseInt(lastText, 10);
      if (isNaN(first) || isNaN(last)) {
        return null;
      }
      if (first < 1 || first > 366 || last < first || last > 366) {
        return null;
      }
      const markers: string[] = [];
      for (const marker of [match[1], match[4], match[5]]) {
        if (marker.length > 0 && markers.indexOf(marker) < 0) {
          markers.push(marker);
        }
      }
      if (markers.length > 1) {
        return null;
      }
      let parity: number = 0;
      if (markers.length > 0) {
        if (markers[0] === '单') {
          parity = 1;
        } else if (markers[0] === '双') {
          parity = 2;
        }
      }
      for (let week = first; week <= last; week++) {
        if (parity === 0 || week % 2 === parity % 2) {
          if (weeks.indexOf(week) < 0) {
            weeks.push(week);
          }
        }
      }
    }
    weeks.sort((left: number, right: number): number => left - right);
    return weeks;
  };

  const included: number[] | null = weekSet(include, true);
  if (included === null) {
    return [];
  }
  let excluded: number[] = [];
  if (exclude !== null) {
    const parsed: number[] | null = weekSet(exclude, false);
    if (parsed === null) {
      return [];
    }
    excluded = parsed;
  }
  const result: number[] = [];
  for (const week of included) {
    if (excluded.indexOf(week) < 0) {
      result.push(week);
    }
  }
  return result;
}

// ─── Course week merging (port of JwCourseWeeks.kt) ────────────────────────

/**
 * Union only identical arrangements; different teachers, rooms, periods or times remain distinct.
 */
export function mergeCourseWeeks(courses: JwCourseRecord[]): JwCourseRecord[] {
  const keys: string[] = [];
  const groups: number[][] = [];
  const sources: JwCourseRecord[] = [];
  for (const course of courses) {
    if (course.startWeek < 1 || course.startWeek > 366 ||
      course.endWeek < course.startWeek || course.endWeek > 366 ||
      course.type < 0 || course.type > 2) {
      continue;
    }
    const key: string = [
      course.name, course.room, course.teacher, course.day, course.startNode, course.endNode,
      course.startTime, course.endTime, course.credit, course.note
    ].join('');
    let index: number = keys.indexOf(key);
    if (index < 0) {
      keys.push(key);
      groups.push([]);
      sources.push(course);
      index = groups.length - 1;
    }
    for (let week = course.startWeek; week <= course.endWeek; week++) {
      if (course.type === 0 || week % 2 === course.type % 2) {
        if (groups[index].indexOf(week) < 0) {
          groups[index].push(week);
        }
      }
    }
  }
  const result: JwCourseRecord[] = [];
  for (let index = 0; index < groups.length; index++) {
    const source: JwCourseRecord = sources[index];
    const runs: WeekRun[] = splitWeekRuns(groups[index]);
    for (const run of runs) {
      const merged: JwCourseRecord = {
        name: source.name,
        room: source.room,
        teacher: source.teacher,
        day: source.day,
        startNode: source.startNode,
        endNode: source.endNode,
        startWeek: run.startWeek,
        endWeek: run.endWeek,
        type: run.type,
        startTime: source.startTime,
        endTime: source.endTime,
        credit: source.credit,
        note: source.note
      };
      result.push(merged);
    }
  }
  return result;
}

// ─── JSON helpers (replacements for org.json / kotlinx.serialization) ──────

/** Narrow an unknown JSON value to an object. */
export function asJsonObject(value: Object): Record<string, Object> | null {
  if (value === undefined || value === null) {
    return null;
  }
  if (typeof value === 'object' && !Array.isArray(value)) {
    return value as Record<string, Object>;
  }
  return null;
}

/** Narrow an unknown JSON value to an array. */
export function asJsonArray(value: Object): Object[] | null {
  if (value === undefined || value === null) {
    return null;
  }
  if (Array.isArray(value)) {
    return value as Object[];
  }
  return null;
}

/** Raw primitive content (kotlinx contentOrNull semantics). */
export function jsonContent(value: Object): string | null {
  if (value === undefined || value === null) {
    return null;
  }
  if (typeof value === 'string') {
    return value as string;
  }
  if (typeof value === 'number' || typeof value === 'boolean') {
    return String(value);
  }
  return null;
}

/** org.json's optString: missing keys become an empty string. */
export function jsonString(obj: Record<string, Object>, key: string): string {
  const content: string | null = jsonContent(obj[key]);
  return content === null ? '' : content;
}

/** org.json's optString with a trimmed value. */
export function jsonStringTrimmed(obj: Record<string, Object>, key: string): string {
  return jsonString(obj, key).trim();
}

/** Reads an int out of a number or a numeric string. */
export function jsonInt(obj: Record<string, Object>, key: string): number | null {
  const value: Object = obj[key];
  if (value === undefined || value === null) {
    return null;
  }
  if (typeof value === 'number') {
    return value as number;
  }
  if (typeof value === 'string') {
    const parsed: number = parseInt(value as string, 10);
    return isNaN(parsed) ? null : parsed;
  }
  return null;
}

/** org.json's opt() cast to String: only an actual string value counts. */
export function jsonOptString(obj: Record<string, Object>, key: string): string {
  const value: Object = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value === 'string') {
    return value as string;
  }
  return '';
}

/** org.json's opt(key)?.toString(): numbers and booleans stringify as well. */
export function jsonOptText(obj: Record<string, Object>, key: string): string {
  const value: Object = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') {
    return String(value);
  }
  return '';
}

/** org.json's opt(key)?.toString()?.toFloatOrNull() with a non-negative, finite guard. */
export function jsonOptCredit(obj: Record<string, Object>, key: string): number {
  const text: string = jsonOptText(obj, key).trim();
  if (text.length === 0) {
    return 0;
  }
  const parsed: number = parseFloat(text);
  if (isNaN(parsed) || !isFinite(parsed) || parsed < 0) {
    return 0;
  }
  return parsed;
}

/** Whether the key holds a value at all (org.json's has). */
export function jsonHas(obj: Record<string, Object>, key: string): boolean {
  const value: Object = obj[key];
  return value !== undefined && value !== null;
}

/** Whether the key holds a JSON null. */
export function jsonIsNull(obj: Record<string, Object>, key: string): boolean {
  return obj[key] === null;
}

/** Parses a JSON document, returning null on failure. */
export function parseJsonOrNull(text: string): Object | null {
  try {
    return JSON.parse(text) as Object;
  } catch (error) {
    console.error('parseJsonOrNull: JSON parse failed', error);
    return null;
  }
}

/** org.json's JSONObject(text): throws when the payload is not a JSON object. */
export function parseJsonObject(text: string): Record<string, Object> {
  const parsed: Object = JSON.parse(text) as Object;
  const object: Record<string, Object> | null = asJsonObject(parsed);
  if (object === null) {
    // 报错文案走资源键 jwb_json_not_object, 六语言随系统切换
    throw new Error(getContext().resourceManager.getStringByNameSync('jwb_json_not_object'));
  }
  return object;
}

/** org.json's JSONArray(text): throws when the payload is not a JSON array. */
export function parseJsonArray(text: string): Object[] {
  const parsed: Object = JSON.parse(text) as Object;
  const array: Object[] | null = asJsonArray(parsed);
  if (array === null) {
    // 报错文案走资源键 jwb_json_not_array, 六语言随系统切换
    throw new Error(getContext().resourceManager.getStringByNameSync('jwb_json_not_array'));
  }
  return array;
}

/** org.json's JSONObject.optJSONArray(key): the array stored under the key, or null. */
export function jsonOptArray(obj: Record<string, Object>, key: string): Object[] | null {
  const value: Object = obj[key];
  if (value === undefined || value === null) {
    return null;
  }
  return asJsonArray(value);
}

/** org.json's JSONObject.optJSONObject(key): the object stored under the key, or null. */
export function jsonOptObject(obj: Record<string, Object>, key: string): Record<string, Object> | null {
  const value: Object = obj[key];
  if (value === undefined || value === null) {
    return null;
  }
  return asJsonObject(value);
}

/** org.json's JSONObject.optInt(key, fallback). */
export function jsonOptInt(obj: Record<string, Object>, key: string, fallback: number): number {
  const value: number | null = jsonInt(obj, key);
  return value === null ? fallback : value;
}

/** org.json's JSONObject.getString(key): throws when the key is missing. */
export function jsonGetString(obj: Record<string, Object>, key: string): string {
  if (!jsonHas(obj, key)) {
    // 报错文案走资源键 jwb_json_missing_field, 字段名照旧拼在文案后面
    throw new Error(getContext().resourceManager.getStringByNameSync('jwb_json_missing_field') + key);
  }
  return jsonString(obj, key);
}

// ─── Script reading (port of JwScriptMask.kt / JwScriptSource.kt / JwScriptJson.kt) ──

/**
 * The raw text of every script block of an HTML document.
 *
 * Jsoup keeps a script body as raw text until the closing tag, so the body is
 * taken from the source itself; the HTML tree would misread a `<` inside the
 * script as a tag.
 */
export function scriptBlocks(source: string): string[] {
  const result: string[] = [];
  const pattern: RegExp = /<script[^>]*>([\s\S]*?)<\/script\s*>/gi;
  let match: RegExpExecArray | null = pattern.exec(source);
  while (match !== null) {
    result.push(match[1]);
    match = pattern.exec(source);
  }
  return result;
}

export const JS_IDENTIFIER_START: string = '[\\p{L}\\p{Nl}_$]';
export const JS_IDENTIFIER_PART: string = '[\\p{L}\\p{Nl}\\p{Mn}\\p{Mc}\\p{Nd}\\p{Pc}$‌‍]';
export const JS_IDENTIFIER: string = JS_IDENTIFIER_START + JS_IDENTIFIER_PART + '*';
export const JS_IDENTIFIER_PATH: string = JS_IDENTIFIER + '(?:\\s*\\.\\s*' + JS_IDENTIFIER + ')*';

const JS_IDENTIFIER_START_REGEX: RegExp = new RegExp('^' + JS_IDENTIFIER_START + '$', 'u');
const JS_IDENTIFIER_PART_REGEX: RegExp = new RegExp('^' + JS_IDENTIFIER_PART + '$', 'u');

/** A masked script text and its same-length lexical mask. */
export interface ScriptMask {
  plain: string;
  code: string;
}

/**
 * Preserve offsets while hiding comments, strings and regexes from static data readers.
 */
export function readScriptMask(raw: string): ScriptMask {
  const plainChars: string[] = raw.split('');
  const codeChars: string[] = raw.split('');
  const controls: boolean[] = [];
  const objects: boolean[] = [];
  let operand: boolean = true;
  let token: string = '';
  let i: number = 0;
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
  const keywords: string[] = ['return', 'throw', 'case', 'delete', 'void', 'typeof', 'new', 'in',
    'instanceof', 'yield', 'await', 'else', 'do'];
  while (i < raw.length) {
    const c: string = raw[i];
    const next: string = i + 1 < raw.length ? raw[i + 1] : '';
    if (c.trim().length === 0) {
      i++;
    } else if (c === '/' && next === '/') {
      const start: number = i;
      while (i < raw.length && raw[i] !== '\r' && raw[i] !== '\n') {
        i++;
      }
      hide(start, i, true);
    } else if (c === '/' && next === '*') {
      const start: number = i;
      const close: number = raw.indexOf('*/', i + 2);
      i = close < 0 ? raw.length : close + 2;
      hide(start, i, true);
    } else if (c === '\'' || c === '"' || c === '`') {
      const start: number = i++;
      while (i < raw.length) {
        if (raw[i] === '\\') {
          i = Math.min(i + 2, raw.length);
          continue;
        }
        if (raw[i++] === c) {
          break;
        }
      }
      hide(start, i, false);
      operand = false;
      token = 'literal';
    } else if (c === '/' && operand && next !== '=') {
      const start: number = i++;
      let characterClass: boolean = false;
      while (i < raw.length && raw[i] !== '\r' && raw[i] !== '\n') {
        const ch: string = raw[i++];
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
      while (i < raw.length && JS_IDENTIFIER_PART_REGEX.test(raw[i])) {
        i++;
      }
      hide(start, i, true);
      operand = false;
      token = 'literal';
    } else if (JS_IDENTIFIER_START_REGEX.test(c)) {
      const start: number = i++;
      while (i < raw.length && JS_IDENTIFIER_PART_REGEX.test(raw[i])) {
        i++;
      }
      const member: boolean = token === '.';
      token = raw.substring(start, i);
      operand = !member && keywords.indexOf(token) < 0;
    } else if (/[0-9]/.test(c)) {
      i++;
      while (i < raw.length && (/[A-Za-z0-9]/.test(raw[i]) || raw[i] === '.' || raw[i] === '_')) {
        i++;
      }
      token = 'literal';
      operand = false;
    } else {
      if (c === '(') {
        controls.push(['if', 'while', 'for', 'with', 'switch', 'catch'].indexOf(token) >= 0);
        operand = true;
      } else if (c === ')') {
        operand = controls.pop() === true;
      } else if (c === '{') {
        const excluded: string[] = ['', ';', ')', '=>', 'else', 'try', 'finally', 'do'];
        objects.push(operand && excluded.indexOf(token) < 0);
        operand = true;
      } else if (c === '}') {
        operand = objects.pop() !== true;
      } else if (c === ']') {
        operand = false;
      } else if (c === '.') {
        operand = false;
      } else if (c === '+' || c === '-') {
        if (next === c) {
          i++;
          operand = false;
        } else {
          operand = true;
        }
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
  }
  return { plain: plainChars.join(''), code: codeChars.join('') };
}

/** One assignment occurrence found in a script. */
export interface ScriptAssignment {
  target: string;
  operator: string;
  expression: string;
  start: number;
}

/** Balanced call arguments plus the index of the closing bracket. */
export interface ScriptArguments {
  values: string[];
  close: number;
}

/** A static script text and its same-length lexical mask. No JavaScript is executed. */
export class JwScriptSource {
  readonly text: string;
  readonly code: string;

  constructor(source: string) {
    let raw: string = source;
    if (source.trimStart().startsWith('<')) {
      const parts: string[] = scriptBlocks(source);
      raw = parts.join('\n');
    }
    const masked: ScriptMask = readScriptMask(raw);
    this.text = masked.plain;
    this.code = masked.code;
  }

  /** Regex matches that are not inside a masked region. */
  matches(regex: RegExp): RegExpExecArray[] {
    const global: RegExp = new RegExp(regex.source, regex.flags.indexOf('g') >= 0 ? regex.flags : regex.flags + 'g');
    const result: RegExpExecArray[] = [];
    let match: RegExpExecArray | null = global.exec(this.text);
    while (match !== null) {
      const at: number = match.index;
      if (this.code[at] === this.text[at] && !/\s/.test(this.code[at])) {
        result.push(match);
      }
      match = global.exec(this.text);
    }
    return result;
  }

  /** Balanced argument/array contents, including nested arrays, objects and calls. */
  arguments(open: number): string[] | null {
    const result: ScriptArguments | null = this.argumentsWithClose(open);
    return result === null ? null : result.values;
  }

  /** Balanced argument/array contents plus the index of the closing bracket. */
  argumentsWithClose(open: number): ScriptArguments | null {
    const stack: string[] = [];
    const values: string[] = [];
    let start: number = open + 1;
    for (let i = open; i < this.code.length; i++) {
      const c: string = this.code[i];
      if (c === '(' || c === '[' || c === '{') {
        stack.push(c);
        if (stack.length > 64) {
          return null;
        }
      } else if (c === ')' || c === ']' || c === '}') {
        const expected: string = c === ')' ? '(' : (c === ']' ? '[' : '{');
        let popped: string = '';
        if (stack.length > 0) {
          popped = stack.pop() as string;
        }
        if (popped !== expected) {
          return null;
        }
        if (stack.length === 0) {
          if (i > start || values.length > 0) {
            values.push(this.text.substring(start, i).trim());
          }
          return { values: values, close: i };
        }
      } else if (c === ',') {
        if (stack.length === 1) {
          values.push(this.text.substring(start, i).trim());
          start = i + 1;
        }
      }
    }
    return null;
  }

  /** Every assignment occurrence in the masked script. */
  get assignments(): ScriptAssignment[] {
    // The Android pattern uses a lookbehind for the identifier part; ArkTS regexes
    // have no lookbehind, so the preceding character is checked separately.
    const regex: RegExp = new RegExp(JS_IDENTIFIER_PATH + '\\s*(\\+=|=(?!=|>))\\s*');
    const result: ScriptAssignment[] = [];
    for (const match of this.matches(regex)) {
      const at: number = match.index;
      const previous: string = at > 0 ? this.text.charAt(at - 1) : '';
      if (previous.length > 0 && JS_IDENTIFIER_PART_REGEX.test(previous)) {
        continue;
      }
      const operator: string = match[1];
      const target: string = match[0].substring(0, match[0].indexOf(operator)).replace(/\s+/g, '');
      const start: number = match.index + match[0].length;
      let end: number = start;
      let depth: number = 0;
      while (end < this.code.length) {
        const c: string = this.code[end];
        if (depth === 0 && (c === ';' || c === ',')) {
          break;
        }
        if (depth === 0 && (c === '\n' || c === '\r')) {
          let left: number = end - 1;
          while (left >= start && /\s/.test(this.code[left])) {
            left--;
          }
          let right: number = end + 1;
          while (right < this.code.length && /\s/.test(this.code[right])) {
            right++;
          }
          const previousChar: string = left >= start ? this.code[left] : '';
          const nextChar: string = right < this.code.length ? this.code[right] : '';
          const continued: boolean =
            (previousChar.length > 0 && '+-*/%=?:&|^!~<>'.indexOf(previousChar) >= 0) ||
            (nextChar.length > 0 && '.([+-*/%?:&|^<>'.indexOf(nextChar) >= 0);
          if (!continued) {
            break;
          }
        }
        if ('([{'.indexOf(c) >= 0) {
          depth++;
        } else if (')]}'.indexOf(c) >= 0) {
          if (depth === 0) {
            break;
          }
          depth--;
        }
        end++;
      }
      const assignment: ScriptAssignment = {
        target: target,
        operator: operator,
        expression: this.text.substring(start, end).trim(),
        start: match.index
      };
      result.push(assignment);
    }
    return result;
  }

  /** Bind marshal parameters to the table that actually receives activities. */
  marshalArguments(): number[] | null {
    const receivers: string[] = [];
    for (const match of this.matches(new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*\\.\\s*activities\\s*\\['))) {
      const value: string = match[1].replace(/\s+/g, '');
      if (receivers.indexOf(value) < 0) {
        receivers.push(value);
      }
    }
    const values: number[][] = [];
    for (const match of this.matches(new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*\\.\\s*marshalTable\\s*\\('))) {
      const receiver: string = match[1].replace(/\s+/g, '');
      if (receivers.length > 0 && receivers.indexOf(receiver) < 0) {
        continue;
      }
      const args: string[] | null = this.arguments(match.index + match[0].length - 1);
      if (args === null || args.length !== 3) {
        continue;
      }
      const numbers: number[] = [];
      let valid: boolean = true;
      for (const arg of args) {
        const parsed: number = parseInt(arg, 10);
        if (isNaN(parsed)) {
          valid = false;
          break;
        }
        numbers.push(parsed);
      }
      if (valid) {
        values.push(numbers);
      }
    }
    if (values.length !== 1) {
      return null;
    }
    return values[0];
  }

  /** Only string literals, snapshots of bindings, parentheses and string concatenation. */
  string(expression: string): string | null {
    return this.staticString(expression, new Map<string, string>());
  }

  private key(value: string): string {
    return value.replace(/\s+/g, '').replace(/^this\./, '');
  }

  private staticString(expression: string, bindings: Map<string, string>): string | null {
    let index: number = 0;
    const spaces = (): void => {
      while (index < expression.length && /\s/.test(expression[index])) {
        index++;
      }
    };
    const read = (depth: number): string | null => {
      if (depth > 64) {
        return null;
      }
      let result: string = '';
      while (true) {
        spaces();
        const ch: string = index < expression.length ? expression[index] : '';
        let value: string | null;
        if (ch === '\'' || ch === '"') {
          const start: number = index++;
          while (index < expression.length) {
            if (expression[index] === '\\') {
              index = Math.min(index + 2, expression.length);
              continue;
            }
            if (expression[index++] === ch) {
              break;
            }
          }
          const literal: string = expression.substring(start, index);
          if (literal.length < 2 || literal.charAt(literal.length - 1) !== ch) {
            return null;
          }
          value = literal.substring(1, literal.length - 1);
        } else if (ch === '(') {
          index++;
          const nested: string | null = read(depth + 1);
          if (nested === null) {
            return null;
          }
          spaces();
          if (expression[index] !== ')') {
            return null;
          }
          index++;
          value = nested;
        } else if (ch.length > 0 && JS_IDENTIFIER_START_REGEX.test(ch)) {
          const start: number = index;
          while (index < expression.length && JS_IDENTIFIER_PART_REGEX.test(expression[index])) {
            index++;
          }
          let end: number = index;
          while (end < expression.length && expression[end] === '.') {
            end++;
            const memberStart: number = end;
            while (end < expression.length && JS_IDENTIFIER_PART_REGEX.test(expression[end])) {
              end++;
            }
            if (end === memberStart) {
              break;
            }
          }
          const binding: string = expression.substring(start, end);
          const resolved: string | undefined = bindings.get(this.key(binding));
          if (resolved === undefined) {
            return null;
          }
          value = resolved;
        } else {
          return null;
        }
        if (value === null) {
          return null;
        }
        if (result.length + value.length > 1048576) {
          return null;
        }
        result += value;
        spaces();
        if (expression[index] !== '+') {
          return result;
        }
        index++;
      }
    };
    const result: string | null = read(0);
    if (result === null) {
      return null;
    }
    spaces();
    return index === expression.length ? result : null;
  }

  /** Resolve a binding to a literal value using the assignments before it. */
  resolveString(binding: string, before: number, until: number): string | null {
    const name: string = this.key(binding);
    const deferred: boolean = new RegExp('^' + JS_IDENTIFIER_PATH + '$').test(binding.trim()) &&
      !this.assignments.some((item: ScriptAssignment): boolean =>
        this.key(item.target) === name && item.start < before);
    const limit: number = deferred ? until : before;
    const values: Map<string, string> = new Map<string, string>();
    let expanded: number = 0;
    for (const item of this.assignments) {
      if (item.start >= limit) {
        break;
      }
      const target: string = this.key(item.target);
      const value: string | null = this.staticString(item.expression, values);
      let result: string | null = value;
      if (item.operator === '+=') {
        const previous: string | undefined = values.get(target);
        if (previous !== undefined && value !== null) {
          result = previous.length + value.length <= 1048576 ? previous + value : null;
        }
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

/** A bracket position in a masked script. */
interface ScriptBracket {
  start: number;
  open: string;
}

/** A literal span in a masked script. */
interface ScriptSpan {
  start: number;
  end: number;
}

/** A static JSON literal read from a script. */
export interface ScriptLiteral {
  json: string;
  value: Object;
  binding: string | null;
}

/**
 * Read static JSON literals by schema, without executing scripts or depending on variable names.
 */
export class JwScriptJson {
  /** Finds the first JSON literal accepted by the predicate. */
  static find(source: string, accepts: (literal: ScriptLiteral) => boolean): ScriptLiteral | null {
    const scripts: string[] = [];
    if (source.trimStart().startsWith('<')) {
      const blocks: string[] = scriptBlocks(source);
      for (const block of blocks) {
        scripts.push(block);
      }
    } else {
      scripts.push(source);
    }
    const bindingPattern: RegExp = new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*=\\s*$');
    for (const script of scripts) {
      let parsedChars: number = 0;
      const ranges: ScriptSpan[] = JwScriptJson.ranges(script).sort((left: ScriptSpan, right: ScriptSpan): number =>
        left.start - right.start);
      for (const range of ranges) {
        const length: number = range.end - range.start + 1;
        if (parsedChars + length > script.length * 3) {
          continue;
        }
        parsedChars += length;
        const json: string = script.substring(range.start, range.end + 1);
        const value: Object | null = parseJsonOrNull(json);
        if (value === null) {
          continue;
        }
        const prefix: string = script.substring(Math.max(0, range.start - 256), range.start);
        const bindingMatch: RegExpExecArray | null = bindingPattern.exec(prefix);
        const binding: string | null = bindingMatch !== null
          ? bindingMatch[1].replace(/\s+/g, '')
          : null;
        const literal: ScriptLiteral = { json: json, value: value, binding: binding };
        if (accepts(literal)) {
          return literal;
        }
      }
    }
    return null;
  }

  private static ranges(script: string): ScriptSpan[] {
    const masked: ScriptMask = readScriptMask(script);
    const code: string = masked.code;
    const result: ScriptSpan[] = [];
    const pending: ScriptSpan[] = [];
    const stack: ScriptBracket[] = [];
    let tooDeep: boolean = false;
    let index: number = 0;
    while (index < script.length) {
      const ch: string = code[index];
      if (ch === '[' || ch === '{') {
        stack.push({ start: index, open: ch });
        if (stack.length > 64) {
          tooDeep = true;
        }
      } else if ((ch === ']' || ch === '}') && stack.length > 0) {
        const open: ScriptBracket = stack.pop() as ScriptBracket;
        if ((open.open === '[') !== (ch === ']')) {
          tooDeep = true;
        }
        if (!tooDeep) {
          pending.push({ start: open.start, end: index });
        }
        if (stack.length === 0) {
          if (!tooDeep) {
            for (const item of pending) {
              result.push(item);
            }
          }
          pending.length = 0;
          tooDeep = false;
        }
      }
      index++;
    }
    return result;
  }
}

// ─── Small shared utilities ────────────────────────────────────────────────

/** Strips a leading prefix when present. */
export function stripPrefix(text: string, prefix: string): string {
  return text.startsWith(prefix) ? text.substring(prefix.length) : text;
}

/** Strips a trailing suffix when present. */
export function stripSuffix(text: string, suffix: string): string {
  return text.endsWith(suffix) ? text.substring(0, text.length - suffix.length) : text;
}

/** Kotlin's String.substringAfter(delimiter, missingDelimiterValue). */
export function afterOrElse(text: string, separator: string, fallback: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? fallback : text.substring(index + separator.length);
}

/** Kotlin's String.substringBefore(delimiter, missingDelimiterValue). */
export function beforeOrElse(text: string, separator: string, fallback: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? fallback : text.substring(0, index);
}

/** Trims the characters from both ends of the text. */
export function trimChars(text: string, chars: string): string {
  let start: number = 0;
  let end: number = text.length;
  while (start < end && chars.indexOf(text.charAt(start)) >= 0) {
    start++;
  }
  while (end > start && chars.indexOf(text.charAt(end - 1)) >= 0) {
    end--;
  }
  return text.substring(start, end);
}

/** The inclusive integer range between two bounds. */
export function intRange(start: number, end: number): number[] {
  const result: number[] = [];
  for (let value = start; value <= end; value++) {
    result.push(value);
  }
  return result;
}

/** Bounds check shared by the explicit-schedule parsers. */
export function withinBound(value: number): boolean {
  return value >= 1 && value <= EXPLICIT_SCHEDULE_RESOURCE_BOUND;
}

// ─── Calendar helpers (port of JwSourceCalendar.kt / DateUtils.mondayOf) ───

/** A plain calendar date, mirroring java.time.LocalDate's fields. */
export interface CalendarDate {
  year: number;
  month: number;
  day: number;
}

const SOURCE_DATE_PATTERN: RegExp = /^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}$/;

/**
 * JwSourceCalendar.parseDate: only a full yyyy-M-d string is a date.
 */
export function parseSourceDate(value: string): CalendarDate | null {
  const text: string = value.trim();
  if (!SOURCE_DATE_PATTERN.test(text)) {
    return null;
  }
  const parts: string[] = text.split('-');
  const year: number = parseInt(parts[0], 10);
  const month: number = parseInt(parts[1], 10);
  const day: number = parseInt(parts[2], 10);
  if (isNaN(year) || isNaN(month) || isNaN(day)) {
    return null;
  }
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }
  const date: CalendarDate = { year: year, month: month, day: day };
  // A strict uuuu-M-d parse rejects impossible calendar days.
  const check: Date = new Date(Date.UTC(year, month - 1, day));
  if (check.getUTCFullYear() !== year || check.getUTCMonth() !== month - 1 || check.getUTCDate() !== day) {
    return null;
  }
  if (year < 1) {
    return null;
  }
  return date;
}

/** The weekday index (1=周一 .. 7=周日) of a calendar date. */
export function dayOfWeekOf(date: CalendarDate): number {
  const js: Date = new Date(Date.UTC(date.year, date.month - 1, date.day));
  const day: number = js.getUTCDay();
  return day === 0 ? 7 : day;
}

/** DateUtils.mondayOf: the Monday of the date's own week. */
export function mondayOf(date: CalendarDate): CalendarDate {
  const day: number = dayOfWeekOf(date);
  const js: Date = new Date(Date.UTC(date.year, date.month - 1, date.day - (day - 1)));
  return { year: js.getUTCFullYear(), month: js.getUTCMonth() + 1, day: js.getUTCDate() };
}

/** ChronoUnit.DAYS.between(start, end). */
export function daysBetween(start: CalendarDate, end: CalendarDate): number {
  const from: number = Date.UTC(start.year, start.month - 1, start.day);
  const to: number = Date.UTC(end.year, end.month - 1, end.day);
  return Math.round((to - from) / 86400000);
}

/** A course record built from the Android JwCourse parameter order. */
export function courseOf(
  name: string,
  room: string,
  teacher: string,
  day: number,
  startNode: number,
  endNode: number,
  startWeek: number,
  endWeek: number,
  type: number,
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

/** Jsoup's Element.parents(): the ancestor chain, closest ancestor first. */
export function parentChain(element: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  let current: SimpleHtmlElement | null = element.parent;
  while (current !== null) {
    result.push(current);
    current = current.parent;
  }
  return result;
}

/** Whether an ancestor before the given boundary carries the class. */
export function hasClassInChain(element: SimpleHtmlElement, boundary: SimpleHtmlElement,
  className: string): boolean {
  for (const ancestor of parentChain(element)) {
    if (ancestor === boundary) {
      return false;
    }
    if (ancestor.className.split(/\s+/).indexOf(className) >= 0) {
      return true;
    }
  }
  return false;
}

/** org.json's opt() cast to Int for a bare value. */
export function jsonIntValue(value: Object): number | null {
  if (typeof value === 'number') {
    return value as number;
  }
  if (typeof value === 'string') {
    const parsed: number = parseInt(value as string, 10);
    return isNaN(parsed) ? null : parsed;
  }
  return null;
}

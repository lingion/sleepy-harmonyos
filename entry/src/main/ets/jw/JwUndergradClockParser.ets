import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, NodeRange, WeekRange, distinctCourses, distinctWeekRanges,
  parseIntOrNull, splitAny
} from './JwExplicitScheduleBounds';
import {
  parseJsonOrNull, asJsonObject, jsonOptArray, jsonOptString, jsonHas, parseSourceDate,
  daysBetween, CalendarDate
} from './JwParserSupport';
import { isValidTimeRange } from './JwParserSupport';

/**
 * Port of the Android JwUndergradClockParser.kt.
 *
 * Date and building-dependent layouts declared by the pinned 6.6.2 school routes.
 */
export const SHSMU_PERIODS: string[][] = [
  ['08:00', '08:40'], ['08:50', '09:30'], ['09:40', '10:20'], ['10:30', '11:10'],
  ['11:20', '12:00'], ['13:30', '14:10'], ['14:20', '15:00'], ['15:10', '15:50'],
  ['16:00', '16:40'], ['16:50', '17:30'], ['17:40', '18:20'], ['18:30', '19:10'], ['19:20', '20:00']
];
const YGU_PERIODS: string[][] = [
  ['08:10', '08:55'], ['09:00', '09:45'], ['10:20', '11:05'], ['11:15', '12:00'],
  ['14:00', '14:45'], ['14:50', '15:35'], ['15:55', '16:40'], ['16:45', '17:30'],
  ['18:30', '19:15'], ['19:20', '20:05'], ['20:10', '20:55']
];
const YGU_SPECIAL_PERIODS: string[][] = [
  ['08:10', '08:55'], ['09:00', '09:45'], ['10:05', '10:50'], ['10:55', '11:40'],
  ['14:00', '14:45'], ['14:50', '15:35'], ['15:55', '16:40'], ['16:45', '17:30'],
  ['18:30', '19:15'], ['19:20', '20:05'], ['20:10', '20:55']
];
export const SHSMU_REFERENCE_DATE: CalendarDate = { year: 2025, month: 9, day: 15 };
const DATE_TIME_PATTERN: RegExp = /\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}/;

export class JwUndergradClockParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUndergradClockParser';
  }
  private protocol: string;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  override generateCourseList(): JwCourse[] {
    const root: Object | null = parseJsonOrNull(this.source);
    if (root === null) {
      return [];
    }
    const object: Record<string, Object> | null = asJsonObject(root);
    if (object === null) {
      return [];
    }
    if (this.protocol === 'shsmu') {
      return this.parseShsmu(object);
    }
    if (this.protocol === 'ygu') {
      return this.parseYgu(object);
    }
    return [];
  }

  private parseShsmu(root: Record<string, Object>): JwCourse[] {
    const referenceDate: CalendarDate | null = this.shsmuReferenceDate(root);
    if (referenceDate === null) {
      return [];
    }
    const list: Object[] | null = jsonOptArray(root, 'list');
    if (list === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (let index = 0; index < list.length; index++) {
      const item: Record<string, Object> | null = asJsonObject(list[index]);
      if (item === null) {
        continue;
      }
      const name: string = jsonOptString(item, 'Curriculum').trim();
      if (name.length === 0) {
        continue;
      }
      const start: DateTimeParts | null = dateTime(jsonOptString(item, 'Start'));
      const end: DateTimeParts | null = dateTime(jsonOptString(item, 'End'));
      if (start === null || end === null) {
        continue;
      }
      if (start.date.year !== end.date.year || start.date.month !== end.date.month ||
        start.date.day !== end.date.day || end.time <= start.time) {
        continue;
      }
      // New dated captures require a confirmed calendar; raw historical payloads keep their pinned baseline.
      const days: number = daysBetween(referenceDate, start.date);
      if (days < 0 || days >= 366 * 7) {
        continue;
      }
      const week: number = Math.floor(days / 7) + 1;
      const startTime: string = start.time;
      const endTime: string = end.time;
      if (!isValidTimeRange(startTime, endTime)) {
        continue;
      }
      let first: number = -1;
      let last: number = -1;
      for (let index = 0; index < SHSMU_PERIODS.length; index++) {
        if (SHSMU_PERIODS[index][0] === startTime) {
          first = index + 1;
        }
        if (SHSMU_PERIODS[index][1] === endTime) {
          last = index + 1;
        }
      }
      const firstNode: number = first > 0 && last >= first ? first : 1;
      const lastNode: number = first > 0 && last >= first ? last : 2;
      // Always retain both actual times.
      output.push(createCourse(name, jsonOptString(item, 'ClassroomAcademy'),
        jsonOptString(item, 'Teacher'), start.weekday, firstNode, lastNode, week, week, 0,
        startTime, endTime));
    }
    return output;
  }

  /** The reference date of the SHSMU payload. */
  private shsmuReferenceDate(root: Record<string, Object>): CalendarDate | null {
    // Android 的 JSONObject.has(key) 对"键存在但值是 JSON null"也返回 true,
    // 所以这里不能用 jsonHas (它把 null 值当成不存在)。
    if (root['sleepyShsmuCapture'] === undefined) {
      return SHSMU_REFERENCE_DATE;
    }
    if (root['sleepyShsmuCapture'] !== true) {
      return null;
    }
    const rangeStart: CalendarDate | null = parseSourceDate(jsonOptString(root, 'rangeStart'));
    const rangeEnd: CalendarDate | null = parseSourceDate(jsonOptString(root, 'rangeEnd'));
    if (rangeStart === null || rangeEnd === null) {
      return null;
    }
    if (daysBetween(rangeStart, rangeEnd) < 0) {
      return null;
    }
    const basis: string = jsonOptString(root, 'semesterStartBasis');
    if (basis !== 'USER_CONFIRMED' && basis !== 'EXISTING_TABLE') {
      return null;
    }
    const start: CalendarDate | null = parseSourceDate(jsonOptString(root, 'semesterStartDate'));
    if (start === null) {
      return null;
    }
    const weekday: number = dayOfWeek(start);
    return weekday === 1 ? start : null;
  }

  private parseYgu(root: Record<string, Object>): JwCourse[] {
    const data: Object[] | null = jsonOptArray(root, 'data');
    if (data === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (let dayIndex = 0; dayIndex < data.length; dayIndex++) {
      const dayObject: Record<string, Object> | null = asJsonObject(data[dayIndex]);
      if (dayObject === null) {
        continue;
      }
      const weeks: Object[] | null = jsonOptArray(dayObject, 'weekList');
      if (weeks === null) {
        continue;
      }
      for (let weekIndex = 0; weekIndex < weeks.length; weekIndex++) {
        const weekObject: Record<string, Object> | null = asJsonObject(weeks[weekIndex]);
        if (weekObject === null) {
          continue;
        }
        const records: Object[] | null = jsonOptArray(weekObject, 'kcbVoList');
        if (records === null) {
          continue;
        }
        for (let recordIndex = 0; recordIndex < records.length; recordIndex++) {
          const record: Record<string, Object> | null = asJsonObject(records[recordIndex]);
          if (record === null) {
            continue;
          }
          // Android 的 JSONObject.text(key) 是 optString(key).trim(),
          // 并且 text("xq").toIntOrNull() 要求整串是整数。
          const name: string = jsonOptString(record, 'kcmc').trim();
          const dayText: string = jsonOptString(record, 'xq').trim();
          if (!/^[+-]?[0-9]+$/.test(dayText)) {
            continue;
          }
          const day: number = parseInt(dayText, 10);
          if (name.length === 0 || isNaN(day) || day < 1 || day > 7) {
            continue;
          }
          const dsz: string = jsonOptString(record, 'dsz').trim();
          let parity: number;
          if (dsz === '' || dsz === '全') {
            parity = 0;
          } else if (dsz === '单') {
            parity = 1;
          } else if (dsz === '双') {
            parity = 2;
          } else {
            continue;
          }
          const nodes = clockNodeRanges(jsonOptString(record, 'jcs').trim());
          const weekRanges = clockWeekRanges(jsonOptString(record, 'zcs').trim());
          if (nodes.length === 0 || weekRanges.length === 0) {
            continue;
          }
          let outOfRange: boolean = false;
          for (const node of nodes) {
            if (node.end > 11) {
              outOfRange = true;
              break;
            }
          }
          if (outOfRange) {
            continue;
          }
          const room: string = jsonOptString(record, 'jsmc').trim().replace(/ /g, '');
          let special: boolean = false;
          for (const marker of ['文科楼', '商学楼', '音艺楼', '行政楼', '操场']) {
            if (room.indexOf(marker) >= 0) {
              special = true;
              break;
            }
          }
          const periods: string[][] = special ? YGU_SPECIAL_PERIODS : YGU_PERIODS;
          for (const node of nodes) {
            for (const range of weekRanges) {
              let matched: boolean = false;
              for (let value = range.first; value <= range.last; value++) {
                if (parity === 0 || value % 2 === parity % 2) {
                  matched = true;
                  break;
                }
              }
              if (!matched) {
                continue;
              }
              output.push(createCourse(name, room, jsonOptString(record, 'rkls').trim(), day,
                node.start, node.end, range.first, range.last, parity,
                periods[node.start - 1][0], periods[node.end - 1][1]));
            }
          }
        }
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return 0;
  }

  override matchedFeatures(): string[] {
    return [];
  }
}

/** The parts of a parsed date and time. */
export interface DateTimeParts {
  date: CalendarDate;
  time: string;
  weekday: number;
}

/**
 * 对应 Android JwSchoolWeekRanges.kt 的 schoolWeekRanges()。
 *
 * 公共库 JwExplicitScheduleBounds.ets 里的同名函数在 ArkTS 上会对未参与匹配的
 * 可选捕获组取 .length, 而未匹配的捕获组在 ArkTS 里是 undefined, 于是任何
 * 不带单双周的周次文本 (例如 "1-16") 都会抛异常。公共文件本批次不允许修改,
 * 所以这里按 Android 的原始语义写一份等价实现。
 */
function clockWeekRanges(raw: string): WeekRange[] {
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

/**
 * 对应 Android JwSchoolWeekRanges.kt 的 schoolNodeRanges()。
 * 同 clockWeekRanges: 公共库的同名函数在 ArkTS 上会因未匹配的可选捕获组抛异常。
 */
function clockNodeRanges(raw: string): NodeRange[] {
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

/** The parts of a date and time: the date, the clock text and the weekday. */
function dateTime(value: string): DateTimeParts | null {
  // Android 用 matchEntire: 整串必须匹配, 尾随字符一律拒绝。
  const match: RegExpExecArray | null = DATE_TIME_PATTERN.exec(value);
  if (match === null || match.index !== 0 || match[0].length !== value.length) {
    return null;
  }
  const text: string = match[0].replace(/ /g, 'T');
  const fields: string[] = text.split(/[-T:]/);
  if (fields.length < 6) {
    return null;
  }
  const year: number = parseInt(fields[0], 10);
  const month: number = parseInt(fields[1], 10);
  const day: number = parseInt(fields[2], 10);
  const hour: number = parseInt(fields[3], 10);
  const minute: number = parseInt(fields[4], 10);
  const second: number = parseInt(fields[5], 10);
  if (isNaN(year) || isNaN(month) || isNaN(day) || isNaN(hour) || isNaN(minute) ||
    isNaN(second)) {
    return null;
  }
  // LocalDateTime.parse 拒绝不存在的日历日期, 这里用同样的严格校验。
  const check: Date = new Date(Date.UTC(year, month - 1, day));
  if (check.getUTCFullYear() !== year || check.getUTCMonth() !== month - 1 ||
    check.getUTCDate() !== day) {
    return null;
  }
  const date: CalendarDate = { year: year, month: month, day: day };
  const weekday: number = dayOfWeek(date);
  const parts: DateTimeParts = {
    date: date,
    time: (hour < 10 ? '0' + hour.toString() : hour.toString()) + ':' +
      (minute < 10 ? '0' + minute.toString() : minute.toString()),
    weekday: weekday
  };
  return parts;
}

/** The ISO weekday index of a date (1=周一 .. 7=周日). */
function dayOfWeek(date: CalendarDate): number {
  const js: Date = new Date(Date.UTC(date.year, date.month - 1, date.day));
  const day: number = js.getUTCDay();
  return day === 0 ? 7 : day;
}

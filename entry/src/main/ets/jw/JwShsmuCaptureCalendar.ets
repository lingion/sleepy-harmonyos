import { JwCourse } from './JwCourse';
import { JwSgSourceMetadata } from './JwSgSourceMetadata';
import {
  parseSourceDate, mondayOf, daysBetween, dayOfWeekOf, CalendarDate,
} from './JwParserSupport';
import { jwErrorText } from './JwErrorText';
import { SHSMU_REFERENCE_DATE } from './JwUndergradClockParser';

/** Android enum Basis 的 ArkTS 形态: const 常量 + 联合类型。 */
export const SHSMU_BASIS_USER_CONFIRMED: string = 'USER_CONFIRMED';
export const SHSMU_BASIS_EXISTING_TABLE: string = 'EXISTING_TABLE';
export type ShsmuBasis = string;

/**
 * 对应 Android data/jw/JwShsmuCaptureCalendar.kt (object)。
 * Absolute SHSMU lesson dates become teaching weeks only after an explicit calendar choice.
 */
export class JwShsmuCaptureCalendar {
  private constructor() {
  }

  /** Android DateTimeFormatter(uuuu-MM-dd, STRICT) 的严格解析。 */
  static date(text: string): CalendarDate | null {
    const shape: RegExp = new RegExp('^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
    if (!shape.test(text)) {
      return null;
    }
    const parsed: CalendarDate | null = parseSourceDate(text);
    if (parsed === null) {
      return null;
    }
    // STRICT 语义: 2 月 30 日之类必须被拒 — 用往返格式化等价实现。
    if (JwSgSourceMetadata.formatDate(parsed) !== text) {
      return null;
    }
    if (parsed.year < 1) {
      return null;
    }
    return parsed;
  }

  static monday(text: string): CalendarDate | null {
    const d: CalendarDate | null = JwShsmuCaptureCalendar.date(text);
    if (d === null) {
      return null;
    }
    return mondayOf(d);
  }

  static isDatedCapture(source: string): boolean {
    const root: Record<string, Object> | null = JwShsmuCaptureCalendar.parseObjectLoose(source);
    if (root === null) {
      return false;
    }
    return root['sleepyShsmuCapture'] === true;
  }

  static resolve(root: Record<string, Object>): CalendarDate | null {
    if (root['sleepyShsmuCapture'] === undefined) {
      return SHSMU_REFERENCE_DATE;
    }
    if (root['sleepyShsmuCapture'] !== true) {
      return null;
    }
    const rangeStartText: string = JwShsmuCaptureCalendar.optText(root, 'rangeStart');
    const rangeStart: CalendarDate | null = JwShsmuCaptureCalendar.date(rangeStartText);
    if (rangeStart === null) {
      return null;
    }
    const rangeEndText: string = JwShsmuCaptureCalendar.optText(root, 'rangeEnd');
    const rangeEnd: CalendarDate | null = JwShsmuCaptureCalendar.date(rangeEndText);
    if (rangeEnd === null) {
      return null;
    }
    if (daysBetween(rangeStart, rangeEnd) < 0) {
      return null;
    }
    const basisText: string = JwShsmuCaptureCalendar.optText(root, 'semesterStartBasis');
    if (basisText !== SHSMU_BASIS_USER_CONFIRMED && basisText !== SHSMU_BASIS_EXISTING_TABLE) {
      return null;
    }
    const start: CalendarDate | null = JwShsmuCaptureCalendar.date(
      JwShsmuCaptureCalendar.optText(root, 'semesterStartDate'));
    if (start === null) {
      return null;
    }
    if (dayOfWeekOf(start) !== 1) {
      return null;
    }
    return start;
  }

  static bind(source: string, firstWeekDate: string, basis: ShsmuBasis): string {
    const root: Record<string, Object> | null = JwShsmuCaptureCalendar.parseObjectStrict(source);
    if (root === null) {
      throw new Error(jwErrorText('不是上海交通大学医学院日期课表'));
    }
    if (root['sleepyShsmuCapture'] !== true) {
      throw new Error(jwErrorText('不是上海交通大学医学院日期课表'));
    }
    const start: CalendarDate | null = JwShsmuCaptureCalendar.monday(firstWeekDate);
    if (start === null) {
      throw new Error(jwErrorText('请确认第一周的日期'));
    }
    const rangeStart: CalendarDate | null = JwShsmuCaptureCalendar.date(
      JwShsmuCaptureCalendar.optText(root, 'rangeStart'));
    if (rangeStart === null) {
      throw new Error(jwErrorText('缺少采集起始日期'));
    }
    const rangeEnd: CalendarDate | null = JwShsmuCaptureCalendar.date(
      JwShsmuCaptureCalendar.optText(root, 'rangeEnd'));
    if (rangeEnd === null) {
      throw new Error(jwErrorText('缺少采集结束日期'));
    }
    if (daysBetween(rangeStart, rangeEnd) < 0) {
      throw new Error(jwErrorText('采集日期范围无效'));
    }
    const listValue: Object | undefined = root['list'];
    if (listValue === undefined || !Array.isArray(listValue)) {
      throw new Error(jwErrorText('缺少日期课程'));
    }
    const list: Object[] = listValue;
    for (const entry of list) {
      const item: Record<string, Object> | null =
        entry === null ? null : entry as Record<string, Object>;
      if (item === null || typeof item !== 'object') {
        continue;
      }
      const curriculum: string = JwShsmuCaptureCalendar.optText(item, 'Curriculum');
      if (curriculum.trim().length === 0) {
        continue;
      }
      const startText: string = JwShsmuCaptureCalendar.optText(item, 'Start');
      const lessonDate: CalendarDate | null = JwShsmuCaptureCalendar.date(
        startText.substring(0, Math.min(10, startText.length)));
      if (lessonDate === null) {
        continue;
      }
      const week: number = Math.floor(daysBetween(start, lessonDate) / 7) + 1;
      if (daysBetween(start, lessonDate) < 0 || week > 366) {
        throw new Error(jwErrorText('第一周日期必须覆盖全部已采集课程，请核对开学日期'));
      }
    }
    root['semesterStartDate'] = JwSgSourceMetadata.formatDate(start);
    root['semesterStartBasis'] = basis;
    return JSON.stringify(root);
  }

  /** Each SHSMU parser row is one absolute dated lesson, never a recurring interval. */
  static rebase(courses: JwCourse[], oldOrigin: string, firstWeekDate: string): JwCourse[] {
    const old: CalendarDate | null = JwShsmuCaptureCalendar.date(oldOrigin);
    if (old === null || dayOfWeekOf(old) !== 1) {
      throw new Error(jwErrorText('日期课程缺少原始学期起点'));
    }
    const next: CalendarDate | null = JwShsmuCaptureCalendar.monday(firstWeekDate);
    if (next === null) {
      throw new Error(jwErrorText('请确认第一周的日期'));
    }
    // Android ChronoUnit.WEEKS.between(next, old): 旧起点相对新第一周的整周数。
    const shift: number = Math.floor(daysBetween(next, old) / 7);
    const out: JwCourse[] = [];
    for (const course of courses) {
      if (course.type !== 0 || course.startWeek !== course.endWeek ||
        course.day < 1 || course.day > 7) {
        throw new Error(jwErrorText('日期课程格式无效，请重新采集'));
      }
      const week: number = course.startWeek + shift;
      if (week < 1 || week > 366) {
        throw new Error(jwErrorText('第一周日期必须覆盖全部已采集课程，请核对开学日期'));
      }
      const moved: JwCourse = {
        name: course.name,
        room: course.room,
        teacher: course.teacher,
        day: course.day,
        startNode: course.startNode,
        endNode: course.endNode,
        startWeek: week,
        endWeek: week,
        type: course.type,
      };
      out.push(moved);
    }
    return out;
  }

  private static optText(root: Record<string, Object>, key: string): string {
    const value: Object | undefined = root[key];
    if (value === undefined || value === null) {
      return '';
    }
    if (typeof value === 'string') {
      return value;
    }
    if (typeof value === 'number' || typeof value === 'boolean') {
      return String(value);
    }
    return '';
  }

  private static parseObjectLoose(text: string): Record<string, Object> | null {
    try {
      return JwShsmuCaptureCalendar.parseObjectStrict(text);
    } catch (e) {
      return null;
    }
  }

  private static parseObjectStrict(text: string): Record<string, Object> | null {
    const parsed: Object | null = JSON.parse(text) as Object | null;
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return null;
    }
    return parsed as Record<string, Object>;
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import {
  asJsonObject, jsonContent, jsonOptArray, parseJsonOrNull, isValidTimeRange
} from './JwParserSupport';
import { JwUndergradBHtmlParser } from './JwUndergradBHtmlParser';

/**
 * 上海工程技术大学 (SUES, south-soft) 课表 JSON 解析器。
 *
 * source 不是 HTML, 而是 south-soft 平台的课表 JSON 响应:
 *   {"studentTableVms":[{"activities":[{…}]}], "studentTableVm":{…}}
 *
 * 行字段映射:
 *   weekday/startUnit/endUnit → day / startNode / endNode
 *   weekIndexes[]              → 周次集合 (只收正整数)
 *   courseName / room / teachers[] → 课名 / 教室 / 教师(逗号连接)
 *   startTime / endTime        → 兜底时钟; 节次 3/4/5 按教室多/中外教室规则覆盖
 *   credits / lessonCode / lessonRemark → 学分 / 备注
 *
 * 节次 3/4/5 的时钟由教室决定 (A/F/J301 多媒体教室 与 D/E/J303 中外教室 起止时间不同),
 * 详见 adjustedTime。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwSuesParser.kt
 */

/** 一条作息区间 (对应 Android 的 Triple<Int,String,String>)。 */
export interface SuesPeriod {
  node: number;
  start: string;
  end: string;
}

export class JwSuesParser extends JwParser {

  constructor(source: string) {
    super(source);
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonOrNull(this.source);
    if (parsed === null) {
      return [];
    }
    const root: Record<string, Object> | null = asJsonObject(parsed);
    if (root === null) {
      return [];
    }
    const tables: Record<string, Object>[] = [];
    const vms: Object[] | null = jsonOptArray(root, 'studentTableVms');
    if (vms !== null) {
      for (const element of vms) {
        const table: Record<string, Object> | null = asJsonObject(element);
        if (table !== null) {
          tables.push(table);
        }
      }
    }
    const single: Record<string, Object> | null = asJsonObject(root['studentTableVm'] as Object);
    if (single !== null) {
      tables.push(single);
    }
    const output: JwCourseRecord[] = [];
    for (const table of tables) {
      const activities: Object[] | null = jsonOptArray(table, 'activities');
      if (activities === null) {
        continue;
      }
      for (const element of activities) {
        const item: Record<string, Object> | null = asJsonObject(element);
        if (item === null) {
          continue;
        }
        const weeksRaw: Object[] | null = jsonOptArray(item, 'weekIndexes');
        if (weeksRaw === null) {
          continue;
        }
        const actualWeeks: number[] = [];
        let hasNullWeek: boolean = false;
        for (const slot of weeksRaw) {
          const content: string | null = jsonContent(slot);
          if (content === null) {
            hasNullWeek = true;
            continue;
          }
          const parsed: number = parseInt(content.trim(), 10);
          if (isNaN(parsed) || parsed <= 0) {
            hasNullWeek = true;
            continue;
          }
          actualWeeks.push(parsed);
        }
        if (actualWeeks.length === 0 || hasNullWeek) {
          continue;
        }
        const day: number | null = suesInteger(item, 'weekday');
        if (day === null) {
          continue;
        }
        const start: number | null = suesInteger(item, 'startUnit');
        if (start === null) {
          continue;
        }
        const end: number | null = suesInteger(item, 'endUnit');
        if (end === null) {
          continue;
        }
        const name: string = suesString(item, 'courseName');
        const room: string = suesString(item, 'room').trim();
        const teacher: string = suesTeachers(item);
        const firstTime: string = JwSuesParser.adjustedTime(room, start, false, suesString(item, 'startTime'));
        const lastTime: string = JwSuesParser.adjustedTime(room, end, true, suesString(item, 'endTime'));
        const validTime: boolean = isValidTimeRange(firstTime, lastTime);
        const credit: number = suesCredit(item);
        const note: string = suesString(item, 'lessonCode') + suesString(item, 'lessonRemark');
        const weeks: number[] = suesDistinctSorted(actualWeeks);
        for (const week of weeks) {
          output.push(createCourse(name, room, teacher, day, start, end, week, week,
            0, validTime ? firstTime : '', validTime ? lastTime : '', credit, note));
        }
      }
    }
    const valid: JwCourseRecord[] = [];
    for (const course of output) {
      if (JwUndergradBHtmlParser.valid(course)) {
        valid.push(course);
      }
    }
    return suesDistinct(valid);
  }

  override nameForDiag(): string {
    return 'JwSuesParser';
  }

  /**
   * 节次 3/4/5 的时钟按教室修正:
   *   A/F/J301 多媒体教室 (room 形如 "A101多") → 早时段
   *   D/E/J303 中外教室 (room 形如 "D201(中外教室）") → 晚时段
   * 其余节次用来源给的 fallback 时间 (HH:mm), 不合法则空串。
   */
  static adjustedTime(room: string, node: number, end: boolean, fallback: string): string {
    const early: boolean = SUES_EARLY_ROOM.test(room);
    const late: boolean = SUES_LATE_ROOM.test(room);
    if (node === 3) {
      return end ? (late ? '10:55' : '10:35') : (late ? '10:15' : '09:55');
    }
    if (node === 4) {
      if (late) {
        return end ? '11:35' : '10:55';
      }
      if (early) {
        return end ? '11:20' : '10:40';
      }
      return end ? '11:15' : '10:35';
    }
    if (node === 5) {
      return end ? (late ? '12:20' : '12:00') : (late ? '11:40' : '11:20');
    }
    const match: RegExpExecArray | null = SUES_CLOCK_PATTERN.exec(fallback.trim());
    if (match === null) {
      return '';
    }
    const hour: number = parseInt(match[1], 10);
    if (isNaN(hour) || hour < 0 || hour > 23) {
      return '';
    }
    const minute: number = parseInt(match[2], 10);
    if (isNaN(minute) || minute < 0 || minute > 59) {
      return '';
    }
    return suesPad2(hour) + ':' + suesPad2(minute);
  }

  /**
   * 平台作息表 (对应 Android 的 JwSuesParser.periods)。
   * Android 侧由 JwSourcePeriods 消费; 本工程暂无对应入口, 仍然导出备用。
   */
  static readonly PERIODS: SuesPeriod[] = [
    { node: 1, start: '08:15', end: '08:55' },
    { node: 2, start: '08:55', end: '09:35' },
    { node: 3, start: '09:55', end: '10:40' },
    { node: 4, start: '10:40', end: '11:35' },
    { node: 5, start: '11:35', end: '12:20' },
    { node: 6, start: '13:20', end: '14:00' },
    { node: 7, start: '14:00', end: '14:40' },
    { node: 8, start: '15:00', end: '15:40' },
    { node: 9, start: '15:40', end: '16:20' },
    { node: 10, start: '16:35', end: '17:15' },
    { node: 11, start: '17:15', end: '17:55' },
    { node: 12, start: '18:10', end: '18:50' },
    { node: 13, start: '18:50', end: '19:30' },
    { node: 14, start: '19:35', end: '20:15' },
    { node: 15, start: '20:20', end: '21:00' }
  ];
}

// ─── 私有辅助 ────────────────────────────────────────────────────────────

/** 早时段教室: A/F 开头三位数字或 J301, 后接"多"。 */
const SUES_EARLY_ROOM: RegExp = new RegExp('^([AF][0-9]{3}|J301)多$');

/** 晚时段教室: D/E 开头三位数字或 J303, 后接"多"或"(中外教室）"。 */
const SUES_LATE_ROOM: RegExp = new RegExp('^([DE][0-9]{3}|J303)(多|\\(中外教室）)$');

/** 兜底时钟格式 HH:mm。 */
const SUES_CLOCK_PATTERN: RegExp = new RegExp('^([0-9]{1,2}):([0-9]{2})$');

/** org.json 的 opt(key)?.toString()?.toIntOrNull()。 */
function suesInteger(obj: Record<string, Object>, key: string): number | null {
  const value: Object | undefined = obj[key];
  if (value === undefined || value === null) {
    return null;
  }
  const content: string | null = jsonContent(value);
  if (content === null) {
    return null;
  }
  const parsed: number = parseInt(content.trim(), 10);
  return isNaN(parsed) ? null : parsed;
}

/** org.json 的 opt(key)?.takeUnless { it == JSONObject.NULL }?.toString().orEmpty()。 */
function suesString(obj: Record<string, Object>, key: string): string {
  const value: Object | undefined = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  const content: string | null = jsonContent(value);
  return content !== null ? content : '';
}

/** 教师数组: 只收字符串元素, 用逗号连接。 */
function suesTeachers(obj: Record<string, Object>): string {
  const values: Object[] | null = jsonOptArray(obj, 'teachers');
  if (values === null) {
    return '';
  }
  const names: string[] = [];
  for (const value of values) {
    if (typeof value === 'string') {
      names.push(value as string);
    }
  }
  return names.join(',');
}

/** 学分: opt("credits")?.toString()?.toFloatOrNull(), 非有限或负值回退 0。 */
function suesCredit(obj: Record<string, Object>): number {
  const value: Object | undefined = obj['credits'];
  if (value === undefined || value === null) {
    return 0;
  }
  const content: string | null = jsonContent(value);
  if (content === null) {
    return 0;
  }
  const parsed: number = parseFloat(content.trim());
  if (isNaN(parsed) || !isFinite(parsed) || parsed < 0) {
    return 0;
  }
  return parsed;
}

/** 去重并升序。 */
function suesDistinctSorted(values: number[]): number[] {
  const result: number[] = [];
  for (const value of values) {
    if (result.indexOf(value) < 0) {
      result.push(value);
    }
  }
  result.sort((left: number, right: number): number => left - right);
  return result;
}

/** 课程去重 (Android 的 distinct(): 数据类相等, 字段全同即视为重复)。 */
function suesDistinct(courses: JwCourseRecord[]): JwCourseRecord[] {
  const seen: string[] = [];
  const result: JwCourseRecord[] = [];
  for (const course of courses) {
    const key: string = suesCourseKey(course);
    if (seen.indexOf(key) < 0) {
      seen.push(key);
      result.push(course);
    }
  }
  return result;
}

/** 课程去重键 (Android JwCourse 数据类的字段全序)。 */
function suesCourseKey(course: JwCourseRecord): string {
  return [
    course.name, course.room, course.teacher, course.day, course.startNode, course.endNode,
    course.startWeek, course.endWeek, course.type, course.startTime, course.endTime,
    course.credit, course.note
  ].join('');
}

/** 两位补零。 */
function suesPad2(value: number): string {
  const text: string = value.toString();
  return text.length >= 2 ? text : '0' + text;
}

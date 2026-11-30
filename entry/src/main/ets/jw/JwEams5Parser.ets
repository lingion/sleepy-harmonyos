import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import {
  asJsonArray, asJsonObject, jsonContent, jsonOptInt, clockTime, isValidTimeRange
} from './JwParserSupport';

/**
 * Port of the Android JwEams5Parser.kt.
 *
 * 金智 EAMS5 与新版数维课表 JSON。
 *
 * HFUT 使用 result.lessonList 与 result.scheduleList，AHU 兼容 data.lessons。
 * studentTableVms 和 studentTableVm 的 activities 全部读取，周次可以是数字数组
 * 或带单双周的范围字符串。每个实际周次都保留，缺少周次不生成默认安排。
 *
 * 学校提供的实际起止时间随课程传递；courseUnitList 可提供节次映射。
 * 没有映射时的节次推断只作为占位，显示与导入仍以实际时间为准。
 * activities 的 credits、lessonCode 和 lessonRemark 一并保留。
 */

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

/** A node interval. */
interface NodePair {
  first: number;
  last: number;
}

export class JwEams5Parser extends JwParser {

  override nameForDiag(): string {
    return 'JwEams5Parser';
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonLoose(this.source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root === null) {
      return [];
    }

    // AHU 形态优先匹配 (5 仓 cross-verified 共识):
    //   1) studentTableVms[].activities[] (print-data) — 真正课表数据 (weekday/startUnit/...)
    //   2) data.lessons[] (get-data) — metadata-only, 含 courseCode/examMode 但缺节次
    const tables: Object[] = [];
    const vms: Object[] | null = asJsonArray(root['studentTableVms']);
    if (vms !== null) {
      for (const table of vms) {
        tables.push(table);
      }
    }
    const single: Record<string, Object> | null = asJsonObject(root['studentTableVm']);
    if (vms !== null || single !== null) {
      if (single !== null) {
        tables.push(single);
      }
      const output: JwCourseRecord[] = [];
      for (const table of tables) {
        const tableObject: Record<string, Object> | null = asJsonObject(table);
        if (tableObject === null) {
          continue;
        }
        const activities: Object[] | null = asJsonArray(tableObject['activities']);
        if (activities === null) {
          continue;
        }
        for (const course of JwEams5Parser.parseAhuPrintDataActivities(activities)) {
          output.push(course);
        }
      }
      return JwEams5Parser.distinct(output);
    }

    const data: Record<string, Object> | null = asJsonObject(root['data']);
    const ahuLessons: Object[] | null = data === null ? null : asJsonArray(data['lessons']);
    if (ahuLessons !== null && ahuLessons.length > 0) {
      return JwEams5Parser.parseAhuLessons(ahuLessons);
    }

    // HFUT 形态: result.lessonList[] + result.scheduleList[] (双层)
    const result: Record<string, Object> | null = asJsonObject(root['result']);
    if (result === null) {
      return [];
    }

    // issue #46: 布局查表 (服务端权威节次表)。
    const unitByStart: Map<number, number> = new Map<number, number>();
    const unitEnds: NodePair[] = [];
    const units: Object[] | null = asJsonArray(root['courseUnitList']);
    if (units !== null) {
      for (const unit of units) {
        const unitObject: Record<string, Object> | null = asJsonObject(unit);
        if (unitObject === null) {
          continue;
        }
        const indexNo: number | null = jsonOptInt(unitObject, 'indexNo', -1);
        if (indexNo === null || indexNo < 0) {
          continue;
        }
        const startTime: number | null = jsonOptInt(unitObject, 'startTime', -1);
        if (startTime === null || startTime < 0) {
          continue;
        }
        const endTime: number | null = jsonOptInt(unitObject, 'endTime', -1);
        if (endTime === null || endTime < 0) {
          continue;
        }
        unitByStart.set(startTime, indexNo);
        unitEnds.push({ first: endTime, last: indexNo });
      }
      unitEnds.sort((left: NodePair, right: NodePair): number => left.first - right.first);
    }

    // lessonList → lessonId (String) → courseName (HFUT 用 String, scheduleList 用 Int — 注意互转)
    const nameMap: Map<string, string> = new Map<string, string>();
    const lessonArr: Object[] | null = asJsonArray(result['lessonList']);
    if (lessonArr !== null) {
      for (const element of lessonArr) {
        const item: Record<string, Object> | null = asJsonObject(element);
        if (item === null) {
          continue;
        }
        const id: string = jsonContent(item['id']) ?? '';
        const name: string = jsonContent(item['courseName']) ?? '';
        if (id.trim().length > 0 && name.trim().length > 0) {
          nameMap.set(id, name);
        }
      }
    }

    const scheduleArr: Object[] | null = asJsonArray(result['scheduleList']);
    if (scheduleArr === null) {
      return [];
    }

    const output: JwCourseRecord[] = [];
    for (const element of scheduleArr) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }
      const lessonIdInt: number | null = jsonOptInt(item, 'lessonId', -1);
      if (lessonIdInt === null || lessonIdInt < 0) {
        continue;
      }
      const lessonIdStr: string = lessonIdInt.toString();
      const name: string = nameMap.has(lessonIdStr) ? (nameMap.get(lessonIdStr) as string) : lessonIdStr;

      const roomObject: Record<string, Object> | null = asJsonObject(item['room']);
      const room: string = roomObject === null ? '' : (jsonContent(roomObject['nameZh']) ?? '').trim();

      const teacher: string = (jsonContent(item['personName']) ?? '').trim();

      const day: number | null = jsonOptInt(item, 'weekday', -1);
      if (day === null || day < 0) {
        continue;
      }
      const weekIndex: number | null = jsonOptInt(item, 'weekIndex', -1);
      if (weekIndex === null || weekIndex < 0) {
        continue;
      }
      if (day < 1 || day > 7 || weekIndex < 1) {
        continue;
      }
      const startTime: number = jsonOptInt(item, 'startTime', 0);
      const endTime: number = jsonOptInt(item, 'endTime', 0);
      const periods: number = jsonOptInt(item, 'periods', 1);
      if (!isValidTimeRange(clockTime(startTime), clockTime(endTime))) {
        continue;
      }

      // 布局查表优先 — schedule.startTime 精确等于 unit.startTime;
      // endUnit = endTime >= unit.endTime 的最大 indexNo。
      // 查表不完整 (start 缺 / end 无覆盖) → 整行走旧 heuristic。
      let inferred: NodePair | null = null;
      if (unitByStart.size > 0) {
        const su: number | undefined = unitByStart.get(startTime);
        let eu: number | undefined = undefined;
        if (su !== undefined) {
          for (const entry of unitEnds) {
            if (entry.first <= endTime) {
              eu = entry.last;
            }
          }
        }
        if (su !== undefined && eu !== undefined && eu >= su) {
          inferred = { first: su, last: eu };
        } else {
          inferred = JwEams5Parser.inferNodes(startTime, endTime, periods);
        }
      } else {
        inferred = JwEams5Parser.inferNodes(startTime, endTime, periods);
      }
      if (inferred === null) {
        continue;
      }

      output.push(createCourse(name.trim(), room, teacher,
        JwEams5Parser.coerce(day, 1, 7),
        Math.max(inferred.first, 1),
        Math.max(inferred.last, inferred.first),
        weekIndex, weekIndex, 0,
        clockTime(startTime), clockTime(endTime)));
    }
    return output;
  }

  /**
   * AHU 形态解析: `data.lessons[]` 扁平结构 (已合并 scheduleList+lessonList)。
   *
   * 字段映射 (qiqqqqq517 ahu.js 实锤):
   *   lesson.id              → lessonId (Int)
   *   lesson.courseName      → name (扁平, 无需二次查表)
   *   lesson.teacher         → teacher (字符串, 非 list)
   *   lesson.room            → room (字符串)
   *   lesson.weekday         → day (1-7)
   *   lesson.weekIndex       → startWeek = endWeek
   *   lesson.startTime (HHmm)→ 推断 startNode
   *   lesson.endTime   (HHmm)→ 推断 endNode
   *   lesson.periods         → 兜底
   */
  private static parseAhuLessons(lessons: Object[]): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const element of lessons) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }
      let lessonId: string | null = jsonContent(item['lessonId']);
      if (lessonId === null) {
        lessonId = jsonContent(item['id']);
      }
      if (lessonId === null || lessonId.trim().length === 0) {
        continue;
      }

      const nameContent: string | null = jsonContent(item['courseName']);
      const name: string = nameContent === null ? lessonId : nameContent;

      const room: string = (jsonContent(item['room']) ?? '').trim();

      let teacherContent: string | null = jsonContent(item['teacher']);
      if (teacherContent === null) {
        teacherContent = jsonContent(item['personName']);
      }
      const teacher: string = teacherContent === null ? '' : teacherContent.trim();

      const day: number | null = jsonOptInt(item, 'weekday', -1);
      if (day === null || day < 0) {
        continue;
      }
      const weekIndex: number | null = jsonOptInt(item, 'weekIndex', -1);
      if (weekIndex === null || weekIndex < 0) {
        continue;
      }
      if (day < 1 || day > 7 || weekIndex < 1) {
        continue;
      }
      const startTime: number = jsonOptInt(item, 'startTime', 0);
      const endTime: number = jsonOptInt(item, 'endTime', 0);
      const periods: number = jsonOptInt(item, 'periods', 1);
      if (!isValidTimeRange(clockTime(startTime), clockTime(endTime))) {
        continue;
      }

      const inferred: NodePair | null = JwEams5Parser.inferNodes(startTime, endTime, periods);
      if (inferred === null) {
        continue;
      }

      output.push(createCourse(name.trim(), room, teacher,
        JwEams5Parser.coerce(day, 1, 7),
        Math.max(inferred.first, 1),
        Math.max(inferred.last, inferred.first),
        weekIndex, weekIndex, 0,
        clockTime(startTime), clockTime(endTime)));
    }
    return output;
  }

  /**
   * AHU print-data 形态解析: `studentTableVms[].activities[]`
   *
   * 字段映射 (Landon-3314 academic_course_api_parser.dart + MoeclubM + abydym 共识):
   *   activity.lessonId (Long)         → ID (备用)
   *   activity.courseName (String)     → name
   *   activity.teacherNames (JsonArray)→ teacher (join "/")
   *   activity.campus+building+room    → room (三段拼接)
   *   activity.weekday (Int 1-7)       → day
   *   activity.weekIndexes (String/Array) → 完整周次范围或显式周次集合
   *   activity.startUnit (Int)         → startNode (直接, 无需推断)
   *   activity.endUnit (Int)           → endNode (直接, 无需推断)
   */
  private static parseAhuPrintDataActivities(activities: Object[]): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const element of activities) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }
      const nameContent: string | null = jsonContent(item['courseName']);
      if (nameContent === null) {
        continue;
      }

      // teacherNames → List<String> → join "/" (5 仓 consensus)
      let teacher: string = JwEams5Parser.teacherOf(item);

      // room: campus + building + room 三段拼接 (Landon-3314 实锤)
      const campus: string = (jsonContent(item['campus']) ?? '').trim();
      const building: string = (jsonContent(item['building']) ?? '').trim();
      let roomNum: string = (jsonContent(item['room']) ?? '').trim();
      if (roomNum.length === 0) {
        roomNum = (jsonContent(item['customPlace']) ?? '').trim();
      }
      const room: string = [campus, building, roomNum].filter((piece: string): boolean =>
        piece.length > 0).join(' ');

      // USTC uses these names for HH:mm; other deployments may use calendar dates.
      const sourceStart: string = (jsonContent(item['startDate']) ?? '').trim();
      const sourceEnd: string = (jsonContent(item['endDate']) ?? '').trim();
      const hasClock: boolean = isValidTimeRange(sourceStart, sourceEnd);
      const startTime: string = hasClock ? sourceStart : '';
      const endTime: string = hasClock ? sourceEnd : '';

      const day: number | null = jsonOptInt(item, 'weekday', -1);
      if (day === null || day < 0) {
        continue;
      }
      const startNode: number | null = jsonOptInt(item, 'startUnit', -1);
      if (startNode === null || startNode < 0) {
        continue;
      }
      const endNode: number | null = jsonOptInt(item, 'endUnit', -1);
      if (endNode === null || endNode < 0) {
        continue;
      }
      if (nameContent.trim().length === 0 || day < 1 || day > 7 || startNode < 1 || endNode < startNode) {
        continue;
      }

      // weekIndexes 周次 完整 RLE 解析 — emit 多 JwCourse (单/双周/区间/离散)
      const weekValue: Object = item['weekIndexes'];
      const weekRanges: WeekTriple[] = JwEams5Parser.weekRangesOf(weekValue);
      const credit: number = JwEams5Parser.creditOf(item);
      const note: string = (jsonContent(item['lessonCode']) ?? '') + (jsonContent(item['lessonRemark']) ?? '');
      for (const range of weekRanges) {
        output.push(createCourse(nameContent.trim(), room, teacher,
          JwEams5Parser.coerce(day, 1, 7),
          Math.max(startNode, 1),
          Math.max(endNode, startNode),
          range.first, range.last, range.type,
          startTime, endTime, credit, note));
      }
    }
    return output;
  }

  private static teacherOf(item: Record<string, Object>): string {
    let names: string[] = [];
    let arr: Object[] | null = asJsonArray(item['teacherNames']);
    if (arr === null) {
      arr = asJsonArray(item['teachers']);
    }
    if (arr === null) {
      arr = asJsonArray(item['teacherList']);
    }
    if (arr !== null) {
      for (const element of arr) {
        const content: string | null = jsonContent(element);
        if (content !== null && content.trim().length > 0) {
          names.push(content.trim());
        }
      }
      if (names.length > 0) {
        return names.join('/');
      }
    }
    const nested: Object[] | null = asJsonArray(item['teacherDeepVms']);
    if (nested !== null) {
      const nestedNames: string[] = [];
      for (const element of nested) {
        const nestedObject: Record<string, Object> | null = asJsonObject(element);
        if (nestedObject === null) {
          continue;
        }
        const person: Record<string, Object> | null = asJsonObject(nestedObject['person']);
        if (person === null) {
          continue;
        }
        const name: string | null = jsonContent(person['nameZh']);
        if (name !== null && name.trim().length > 0) {
          nestedNames.push(name.trim());
        }
      }
      if (nestedNames.length > 0) {
        return nestedNames.join('/');
      }
    }
    // 单字符串字段兜底
    const single: string | null = jsonContent(item['teacher']);
    if (single !== null && single.trim().length > 0) {
      return single.trim();
    }
    const personName: string | null = jsonContent(item['personName']);
    if (personName !== null && personName.trim().length > 0) {
      return personName.trim();
    }
    return '';
  }

  private static weekRangesOf(value: Object): WeekTriple[] {
    const array: Object[] | null = asJsonArray(value);
    if (array !== null) {
      const values: number[] = [];
      for (const element of array) {
        const content: string | null = jsonContent(element);
        if (content === null) {
          return [];
        }
        const parsed: number = parseInt(content.trim(), 10);
        if (isNaN(parsed) || parsed < 1) {
          return [];
        }
        if (values.indexOf(parsed) < 0) {
          values.push(parsed);
        }
      }
      values.sort((left: number, right: number): number => left - right);
      const result: WeekTriple[] = [];
      for (const week of values) {
        result.push({ first: week, last: week, type: 0 });
      }
      return result;
    }
    return JwEams5Parser.parseWeekRanges(jsonContent(value) ?? '');
  }

  private static creditOf(item: Record<string, Object>): number {
    const content: string | null = jsonContent(item['credits']);
    if (content === null) {
      return 0;
    }
    const parsed: number = parseFloat(content.trim());
    if (isNaN(parsed) || !isFinite(parsed) || parsed < 0) {
      return 0;
    }
    return parsed;
  }

  /**
   * Parse the existing textual week extension strictly, including odd/even markers.
   * Empty or malformed tokens never manufacture a fallback week. The first matching
   * parity week must remain inside the declared range; the original end is retained.
   */
  static parseWeekRanges(weekIndexes: string): WeekTriple[] {
    const text: string = weekIndexes.trim().replace(/（/g, '(').replace(/）/g, ')');
    if (text.length === 0) {
      return [];
    }
    const token: RegExp = new RegExp(
      '^第?([0-9]+)(?:\\s*-\\s*([0-9]+))?\\s*(?:([单双]|odd|even)周?|周(?:\\(([单双]|odd|even)周?\\))?|\\(([单双]|odd|even)周?\\))?$',
      'i');
    const output: WeekTriple[] = [];
    for (const part of text.split(/[,，]/)) {
      const match: RegExpExecArray | null = token.exec(part.trim());
      if (match === null) {
        return [];
      }
      const first: number = parseInt(match[1], 10);
      if (isNaN(first)) {
        return [];
      }
      const lastText: string = match[2].length > 0 ? match[2] : match[1];
      const last: number = parseInt(lastText, 10);
      if (isNaN(last)) {
        return [];
      }
      if (first < 1 || last < first) {
        return [];
      }
      const markers: string[] = [];
      for (const candidate of [match[3], match[4], match[5]]) {
        if (candidate.length > 0) {
          markers.push(candidate.toLowerCase());
        }
      }
      const marker: string = markers.length > 0 ? markers[0] : '';
      let parity: number = 0;
      if (marker === '单' || marker === 'odd') {
        parity = 1;
      } else if (marker === '双' || marker === 'even') {
        parity = 2;
      }
      let start: number = first;
      if (parity !== 0 && first % 2 !== parity % 2) {
        start = first + 1;
      }
      if (start > last) {
        continue;
      }
      output.push({ first: start, last: last, type: parity });
    }
    return JwEams5Parser.distinctTriples(output);
  }

  /**
   * 由 startTime/endTime (HHmm) 推断 (startNode, endNode)。
   * 标准 985 布局 (5 节次 × 2 节次 = 10 节点/天), 每节次 ~50 分钟 + 课间/午休/晚饭:
   *   08:00-09:50  (node 1-2)
   *   10:10-12:00  (node 3-4)
   *   14:00-15:50  (node 5-6)
   *   16:10-18:00  (node 7-8)
   *   19:00-20:50  (node 9-10)
   */
  static inferNodes(startTime: number, endTime: number, periods: number): NodePair | null {
    const startSec: number | null = JwEams5Parser.sectionIndex(startTime);
    if (startSec === null) {
      // startTime 不在任何节次段窗口: periods 兜底。
      if (periods <= 0) {
        return null;
      }
      const endNode: number = Math.max(1 + periods - 1, 1);
      const fallback: NodePair = { first: 1, last: endNode };
      return fallback;
    }
    const startNode: number = startSec * 2 + 1;
    const endSec: number | null = JwEams5Parser.sectionIndex(endTime);
    let endNode: number;
    if (endSec === null) {
      endNode = Math.max(startNode + periods - 1, startNode);
    } else if (endSec === startSec) {
      endNode = startNode + 1;
    } else if (endSec > startSec) {
      endNode = endSec * 2;
    } else {
      endNode = startNode;
    }
    const result: NodePair = { first: startNode, last: Math.max(endNode, startNode) };
    return result;
  }

  /**
   * 时间 (HHmm) → 节次段索引 (0..4 = 上午段 1, 上午段 2, 下午段 1, 下午段 2, 晚上段 1)。
   * 段起点 ±10 分钟内吸到该段; 其它返回 null。
   */
  private static sectionIndex(time: number): number | null {
    const hour: number = Math.floor(time / 100);
    const minute: number = time % 100;
    const mins: number = hour * 60 + minute;
    const slots: number[] = [8 * 60, 10 * 60 + 10, 14 * 60, 16 * 60 + 10, 19 * 60];
    for (let index = 0; index < slots.length; index++) {
      if (Math.abs(mins - slots[index]) <= 10) {
        return index;
      }
    }
    return null;
  }

  private static distinctTriples(values: WeekTriple[]): WeekTriple[] {
    const result: WeekTriple[] = [];
    for (const value of values) {
      let duplicate: boolean = false;
      for (const seen of result) {
        if (seen.first === value.first && seen.last === value.last && seen.type === value.type) {
          duplicate = true;
          break;
        }
      }
      if (!duplicate) {
        result.push(value);
      }
    }
    return result;
  }

  private static distinct(values: JwCourseRecord[]): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const keys: string[] = [];
    for (const value of values) {
      const key: string = [value.name, value.room, value.teacher, value.day, value.startNode,
        value.endNode, value.startWeek, value.endWeek, value.type, value.startTime, value.endTime,
        value.credit, value.note].join('|');
      if (keys.indexOf(key) >= 0) {
        continue;
      }
      keys.push(key);
      result.push(value);
    }
    return result;
  }

  private static coerce(value: number, min: number, max: number): number {
    return Math.max(min, Math.min(max, value));
  }

  /** AHU print-data studentTableVms[].activities[] = 100 (含 weekday+节次权威);
   *  AHU get-data data.lessons[] = 85 (metadata-only);
   *  HFUT 双层 = 95; schedule-table/datum = 80
   */
  override confidence(): number {
    if (this.source.indexOf('studentTableVms') >= 0 && this.source.indexOf('activities') >= 0) {
      return 100;
    }
    if (this.source.indexOf('data') >= 0 && this.source.indexOf('"lessons"') >= 0) {
      return 85;
    }
    if (this.source.indexOf('scheduleList') >= 0 && this.source.indexOf('lessonList') >= 0) {
      return 95;
    }
    if (this.source.indexOf('schedule-table/datum') >= 0) {
      return 80;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.source.indexOf('studentTableVms') >= 0) {
      result.push('studentTableVms[].activities (AHU print-data)');
    }
    if (this.source.indexOf('data') >= 0 && this.source.indexOf('"lessons"') >= 0) {
      result.push('data.lessons (AHU get-data metadata)');
    }
    if (this.source.indexOf('scheduleList') >= 0) {
      result.push('result.scheduleList');
    }
    if (this.source.indexOf('lessonList') >= 0) {
      result.push('result.lessonList');
    }
    if (this.source.indexOf('schedule-table/datum') >= 0) {
      result.push('ws/schedule-table/datum');
    }
    return result;
  }
}

/** kotlinx.serialization's lenient JSON read; returns null on a malformed payload. */
function parseJsonLoose(source: string): Object | null {
  try {
    return JSON.parse(source) as Object;
  } catch (error) {
    console.error('JwEams5Parser: JSON parse failed', error);
    return null;
  }
}

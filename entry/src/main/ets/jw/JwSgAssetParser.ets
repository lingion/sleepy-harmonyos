import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import {
  asJsonArray, asJsonObject, jsonContent, jsonIntValue, jsonOptInt, jsonOptText, isValidTimeRange
} from './JwParserSupport';

/**
 * Port of the Android JwSgAssetParser.kt.
 *
 * sg_asset 通路解析器 — 上游协议形态: shiguang_warehouse (MIT, 星河欲转).
 *
 * 拾光适配脚本 (window.shiguangBridgePromise.saveImportedCourses) 提交的是
 * 课程 JSON 数组字符串, 字段合同见 vendor 仓 scripts/types/shiguang-bridge.d.ts:
 *   name / teacher / position / day(1-7) / startSection / endSection /
 *   weeks[int] / isCustomTime / customStartTime / customEndTime / credit
 *
 * 映射规则:
 *   - day → day; startSection/endSection → startNode/endNode
 *   - weeks 集合仅压缩无缺口的区间，不补充原文不存在的周次。
 *   - 自定义时间保留 HH:mm。未提供节次时使用占位节次，显示时按作息表映射。
 *   - 无效星期、节次、时间区间或空周次跳过。
 */

/** A week interval without a parity marker. */
interface WeekPair {
  first: number;
  last: number;
}

export class JwSgAssetParser extends JwParser {

  override nameForDiag(): string {
    return 'JwSgAssetParser';
  }

  override generateCourseList(): JwCourse[] {
    const trimmed: string = this.source.trim();
    let parsed: Object | null = null;
    let rows: Object[] | null = null;
    try {
      if (trimmed.startsWith('{')) {
        const root: Record<string, Object> | null = asJsonObject(JSON.parse(trimmed) as Object);
        if (root === null || root['sleepySgAsset'] !== true) {
          return [];
        }
        const coursesJson: string = jsonContent(root['coursesJson']) ?? '';
        rows = asJsonArray(JSON.parse(coursesJson) as Object);
      } else {
        rows = asJsonArray(JSON.parse(trimmed) as Object);
      }
    } catch (error) {
      console.error('JwSgAssetParser: JSON parse failed', error);
      return [];
    }
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const element of rows) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }
      const name: string = (jsonContent(item['name']) ?? '').trim();
      if (name.length === 0) {
        continue;
      }
      const customTime: boolean = item['isCustomTime'] === true;
      let startTime: string = '';
      let endTime: string = '';
      if (customTime) {
        startTime = (jsonContent(item['customStartTime']) ?? '').trim();
        endTime = (jsonContent(item['customEndTime']) ?? '').trim();
        if (!isValidTimeRange(startTime, endTime)) {
          continue;
        }
      }
      const day: number = jsonOptInt(item, 'day', 0);
      const ps: number = jsonOptInt(item, 'startSection', customTime ? 1 : 0);
      const pe: number = jsonOptInt(item, 'endSection', customTime ? ps : 0);
      if (day < 1 || day > 7) {
        continue;
      }
      if (ps <= 0 || pe <= 0 || pe < ps) {
        continue;
      }
      const weeksArray: Object[] | null = asJsonArray(item['weeks']);
      const weeks: number[] = [];
      if (weeksArray !== null) {
        for (const week of weeksArray) {
          const value: number | null = jsonIntValue(week);
          if (value !== null && value > 0 && weeks.indexOf(value) < 0) {
            weeks.push(value);
          }
        }
      }
      weeks.sort((left: number, right: number): number => left - right);
      if (weeks.length === 0) {
        continue;
      }
      const credit: number = JwSgAssetParser.creditOf(item);
      const teacher: string = jsonOptText(item, 'teacher');
      const room: string = jsonOptText(item, 'position');
      for (const course of JwSgAssetParser.toCourses(name, teacher, room, day, ps, pe, weeks)) {
        const record: JwCourseRecord = {
          name: course.name,
          room: course.room,
          teacher: course.teacher,
          day: course.day,
          startNode: course.startNode,
          endNode: course.endNode,
          startWeek: course.startWeek,
          endWeek: course.endWeek,
          type: course.type,
          startTime: startTime,
          endTime: endTime,
          credit: credit,
          note: course.note
        };
        output.push(record);
      }
    }
    return output;
  }

  private static toCourses(name: string, teacher: string, room: string, day: number, ps: number,
    pe: number, weeks: number[]): JwCourseRecord[] {
    const start: number = weeks[0];
    const end: number = weeks[weeks.length - 1];
    if (weeks.length === end - start + 1) {
      return [JwSgAssetParser.course(name, teacher, room, day, ps, pe, start, end, 0)];
    }
    let allOdd: boolean = true;
    let allEven: boolean = true;
    for (const week of weeks) {
      if (week % 2 !== 1) {
        allOdd = false;
      }
      if (week % 2 !== 0) {
        allEven = false;
      }
    }
    if (weeks.length === Math.floor((end - start) / 2) + 1 && allOdd) {
      return [JwSgAssetParser.course(name, teacher, room, day, ps, pe, start, end, 1)];
    }
    if (weeks.length === Math.floor((end - start) / 2) + 1 && allEven) {
      return [JwSgAssetParser.course(name, teacher, room, day, ps, pe, start, end, 2)];
    }
    const result: JwCourseRecord[] = [];
    for (const run of JwSgAssetParser.contiguousRuns(weeks)) {
      result.push(JwSgAssetParser.course(name, teacher, room, day, ps, pe, run.first, run.last, 0));
    }
    return result;
  }

  private static contiguousRuns(weeks: number[]): WeekPair[] {
    const runs: WeekPair[] = [];
    let runStart: number = weeks[0];
    let runEnd: number = runStart;
    for (let index = 1; index < weeks.length; index++) {
      const w: number = weeks[index];
      if (w === runEnd + 1) {
        runEnd = w;
      } else {
        runs.push({ first: runStart, last: runEnd });
        runStart = w;
        runEnd = w;
      }
    }
    runs.push({ first: runStart, last: runEnd });
    return runs;
  }

  private static course(name: string, teacher: string, room: string, day: number, ps: number,
    pe: number, a: number, b: number, type: number): JwCourseRecord {
    return createCourse(name, room.trim(), teacher.trim(), day, ps, pe, a, b, type);
  }

  private static creditOf(item: Record<string, Object>): number {
    const content: string | null = jsonContent(item['credit']);
    if (content === null) {
      return 0;
    }
    const parsed: number = parseFloat(content.trim());
    if (isNaN(parsed) || !isFinite(parsed)) {
      return 0;
    }
    return parsed;
  }

  override confidence(): number {
    if (JwSgAssetParser.hasAssetMarker(this.source)) {
      return 90;
    }
    const trimmed: string = this.source.trim();
    if (trimmed.startsWith('[') && this.source.indexOf('"day"') >= 0 &&
      this.source.indexOf('"weeks"') >= 0) {
      return 90;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    if (this.confidence() >= 80) {
      return ['sg-asset-courses-json'];
    }
    return [];
  }

  private static hasAssetMarker(source: string): boolean {
    try {
      const root: Record<string, Object> | null = asJsonObject(JSON.parse(source) as Object);
      return root !== null && root['sleepySgAsset'] === true;
    } catch (error) {
      return false;
    }
  }
}

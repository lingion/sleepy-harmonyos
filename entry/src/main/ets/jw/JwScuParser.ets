import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, explicitScheduleEnd } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent, parseJsonOrNull } from './JwParserSupport';

/**
 * Port of the Android JwScuParser.kt.
 *
 * 四川大学 (SCU) 自建门户教务 mobile JSON 解析器。
 *
 * 数据源: scu.edu.cn 移动端 (用户粘 JSON 后 fetch) — 路径 x.dateList[].selectCourseList[]。
 * 每课程下挂 timeAndPlaceList[] (一个课程可能多次出现在不同时间地点)。
 * 字段集 (timeAndPlace): {classroomName, teachingBuildingName, weekDescription,
 *                            classSessions, continuingSession, classDay, campusName,
 *                            coureNumber, coureSequenceNumber, executiveEducationPlanNumber}
 *
 * v1 说明:
 *   - weekDescription 真实含单/双标记 ("3-9周单" / "1-16周（双）", 上游
 *     timetable.json 资产实证)。上游 app 用 replaceAll 剥掉属于上游自身的
 *     显示缺陷 — Sleepy 保留 type=1/2 并按 Sleepy 语义做端点修正。
 *   - upstream day 转换有 `if day==8 day=1` (raw 7 → 1) 罕见死路, 本 parser 不复刻 (按 0..6 → 1..7)。
 */

/** A week interval without a parity marker. */
interface WeekPair {
  first: number;
  last: number;
}

/** The parity marker plus the cleaned week description. */
interface ParityText {
  parity: number;
  text: string;
}

export class JwScuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwScuParser';
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonOrNull(this.source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root === null) {
      return [];
    }
    const dateList: Object[] | null = asJsonArray(root['dateList']);
    if (dateList === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const group of dateList) {
      const groupObject: Record<string, Object> | null = asJsonObject(group);
      if (groupObject === null) {
        continue;
      }
      const selectCourseList: Object[] | null = asJsonArray(groupObject['selectCourseList']);
      if (selectCourseList === null) {
        continue;
      }
      for (const element of selectCourseList) {
        const course: Record<string, Object> | null = asJsonObject(element);
        if (course === null) {
          continue;
        }
        const name: string = JwScuParser.str(course, 'courseName');
        if (name.length === 0) {
          continue;
        }
        const teacher: string = JwScuParser.str(course, 'attendClassTeacher');
        const timeAndPlaceList: Object[] | null = asJsonArray(course['timeAndPlaceList']);
        if (timeAndPlaceList === null) {
          continue;
        }
        for (const placeElement of timeAndPlaceList) {
          const place: Record<string, Object> | null = asJsonObject(placeElement);
          if (place === null) {
            continue;
          }
          const building: string = JwScuParser.str(place, 'teachingBuildingName');
          const classroom: string = JwScuParser.str(place, 'classroomName');
          const room: string = building + classroom;
          const weekDesc: string = JwScuParser.str(place, 'weekDescription');
          const startNode: number | null = JwScuParser.int(place, 'classSessions');
          if (startNode === null) {
            continue;
          }
          let continuing: number = 1;
          if (place['continuingSession'] !== undefined && place['continuingSession'] !== null) {
            const parsedLength: number | null = JwScuParser.int(place, 'continuingSession');
            if (parsedLength === null) {
              continue;
            }
            continuing = parsedLength;
          }
          const endNode: number | null = explicitScheduleEnd(startNode, continuing);
          if (endNode === null) {
            continue;
          }
          const rawDay: number | null = JwScuParser.int(place, 'classDay');
          if (rawDay === null) {
            continue;
          }
          const day: number = rawDay + 1; // 0-indexed Mon..Sun → 1..7
          if (rawDay < 0 || rawDay > 6) {
            continue;
          }
          const parity: ParityText = JwScuParser.extractParity(weekDesc);
          const weeks: WeekPair[] = JwScuParser.parseWeeks(parity.text);
          for (const week of weeks) {
            // 单周(1)起点须奇数/双周(2)起点须偶数, 端点同 ZJU 修正
            let adjustedStart: number = week.first;
            if (parity.parity === 1) {
              adjustedStart = week.first % 2 === 0 ? week.first + 1 : week.first;
            } else if (parity.parity === 2) {
              adjustedStart = week.first % 2 !== 0 ? week.first + 1 : week.first;
            }
            if (adjustedStart > week.last) {
              continue;
            }
            output.push(createCourse(name, room, teacher, day, startNode, endNode,
              adjustedStart, week.last, parity.parity));
          }
        }
      }
    }
    return output;
  }

  /**
   * 提取单/双周限定并剥净: 返回 (parity, 已剥限定词与括号的串)。
   * parity: 0=每周 1=单周 2=双周。真实形态 "3-9周单" / "1-16周（双）" /
   * "1-15周(单)" — ASCII/全角括号与"单/双"标记全部剥除。
   */
  static extractParity(value: string): ParityText {
    let parity: number = 0;
    if (value.indexOf('单') >= 0) {
      parity = 1;
    } else if (value.indexOf('双') >= 0) {
      parity = 2;
    }
    const clean: string = value.replace(/（/g, '(').replace(/）/g, ')')
      .replace('(单)', '').replace('(双)', '');
    const result: ParityText = { parity: parity, text: clean };
    return result;
  }

  /**
   * 解析 weekDescription (已剥单/双标记) — 形如 "1-16周" / "2,4,6,8,10,12,14,16"。
   * 剥非数字/横/逗后展开 (同上游 replaceAll)。
   */
  static parseWeeks(value: string): WeekPair[] {
    if (value.trim().length === 0) {
      return [];
    }
    const clean: string = value.replace(/[^\d\-,]/g, '');
    if (clean.trim().length === 0) {
      return [];
    }
    const output: WeekPair[] = [];
    const segments: string[] = clean.split(',').map((piece: string): string => piece.trim())
      .filter((piece: string): boolean => piece.length > 0);
    for (const segment of segments) {
      if (segment.indexOf('-') >= 0) {
        const parts: string[] = segment.split('-');
        const first: number | null = JwScuParser.parseInt(parts[0]);
        if (first === null) {
          continue;
        }
        const second: number | null = parts.length > 1 ? JwScuParser.parseInt(parts[1]) : null;
        const last: number = second === null ? first : second;
        output.push({ first: first, last: last });
      } else {
        const single: number | null = JwScuParser.parseInt(segment);
        if (single === null) {
          continue;
        }
        output.push({ first: single, last: single });
      }
    }
    return output;
  }

  private static str(item: Record<string, Object>, key: string): string {
    const content: string | null = jsonContent(item[key]);
    return content === null ? '' : content.trim();
  }

  private static int(item: Record<string, Object>, key: string): number | null {
    const content: string | null = jsonContent(item[key]);
    if (content === null) {
      return null;
    }
    return JwScuParser.parseInt(content.trim());
  }

  private static parseInt(value: string): number | null {
    const text: string = value.trim();
    if (text.length === 0) {
      return null;
    }
    const parsed: number = parseInt(text, 10);
    return isNaN(parsed) ? null : parsed;
  }

  override confidence(): number {
    if (this.source.trim().length === 0) {
      return 0;
    }
    return JwScuParser.hasSelectCourseList(this.source) ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    if (JwScuParser.hasSelectCourseList(this.source)) {
      return ['selectCourseList'];
    }
    return [];
  }

  private static hasSelectCourseList(source: string): boolean {
    const parsed: Object | null = parseJsonOrNull(source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root === null) {
      return false;
    }
    const dateList: Object[] | null = asJsonArray(root['dateList']);
    if (dateList === null) {
      return false;
    }
    for (const group of dateList) {
      const groupObject: Record<string, Object> | null = asJsonObject(group);
      if (groupObject === null) {
        continue;
      }
      if (asJsonArray(groupObject['selectCourseList']) !== null) {
        return true;
      }
    }
    return false;
  }
}

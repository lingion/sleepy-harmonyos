import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent } from './JwParserSupport';

/**
 * Port of the Android JwQzAppParser.kt.
 *
 * 强智移动教务 SPA 课表 JSON 解析器 (type=qz_app)。
 *
 * 适配学校: 河北资源环境职业技术学院 (jwpt.hebzyhj.edu.cn:1233)。
 *
 *   POST {ApiUrl}/student/curriculum?week=N&kbjcmsid=   header: token: <JWT>
 *   → {"code":"1","Msg":"success~","data":[{date:[…7 天],courses:[…]}],needClassName,needClassRoomNub}
 *
 * 字段映射 (强智移动教务 → JwCourse):
 *   courseName    → name
 *   teacherName   → teacher
 *   classroomNub  → room (楼-房完整房号, 回退 classroomName → location)
 *   classTime     → day/startNode/endNode — 编码 = 星期+起止节, 如 "10304" =
 *                   周一 3-4 节 (首位=星期 1-7, 后 4 位 = SS EE 各 2 位补零)
 *   classWeek     → 周次集合 "1-4,6-19"
 */

/** A day/node triple from classTime. */
interface TimeSpec {
  day: number;
  start: number;
  end: number;
}

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

export class JwQzAppParser extends JwParser {

  override nameForDiag(): string {
    return 'JwQzAppParser';
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonLoose(this.source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root === null) {
      return [];
    }
    const grids: Record<string, Object>[] = JwQzAppParser.extractGrids(root);
    const seen: string[] = [];
    const result: JwCourseRecord[] = [];
    for (const grid of grids) {
      const rows: Object[] | null = asJsonArray(grid['courses']);
      if (rows === null) {
        continue;
      }
      for (const element of rows) {
        const item: Record<string, Object> | null = asJsonObject(element);
        if (item === null) {
          continue;
        }
        // 逐周抓取后同一行课会在每周响应里重复出现 (classWeek 是全学期位图),
        // 完全相同的行只展开一次; 字段有任何差异的行都保留, 不猜并集
        const dedupKey: string = JSON.stringify(item);
        if (seen.indexOf(dedupKey) >= 0) {
          continue;
        }
        seen.push(dedupKey);

        const name: string = JwQzAppParser.str(item, 'courseName');
        if (name.length === 0) {
          continue;
        }
        const teacher: string = JwQzAppParser.str(item, 'teacherName');
        let room: string = JwQzAppParser.str(item, 'classroomNub');
        if (room.length === 0) {
          room = JwQzAppParser.str(item, 'classroomName');
        }
        if (room.length === 0) {
          room = JwQzAppParser.str(item, 'location');
        }
        const timeSpecs: TimeSpec[] = JwQzAppParser.parseClassTime(
          JwQzAppParser.str(item, 'classTime'));
        if (timeSpecs.length === 0) {
          continue;
        }
        const classWeek: string = JwQzAppParser.str(item, 'classWeek');
        const weeks: number[] = JwQzAppParser.parseWeekSpec(
          classWeek.length > 0 ? classWeek : JwQzAppParser.str(item, 'classWeekDetails'));

        for (const spec of timeSpecs) {
          for (const run of JwQzAppParser.weekRuns(weeks)) {
            result.push(createCourse(name, room, teacher, spec.day, spec.start, spec.end,
              run.first, run.last, run.type));
          }
        }
      }
    }
    return result;
  }

  /**
   * 提取课表网格 (含 courses 数组的对象) 列表。
   * 旧形态: source 就是单次 POST 响应, data[0] 唯一元素。
   * 逐周合并形态: {"weeks":[<单次响应>, …]}
   */
  private static extractGrids(root: Record<string, Object>): Record<string, Object>[] {
    const weeks: Object[] | null = asJsonArray(root['weeks']);
    if (weeks !== null) {
      const result: Record<string, Object>[] = [];
      for (const element of weeks) {
        const response: Record<string, Object> | null = asJsonObject(element);
        if (response === null) {
          continue;
        }
        const data: Object[] | null = asJsonArray(response['data']);
        if (data === null) {
          continue;
        }
        for (const grid of data) {
          const gridObject: Record<string, Object> | null = asJsonObject(grid);
          if (gridObject !== null) {
            result.push(gridObject);
          }
        }
      }
      return result;
    }
    const data: Object[] | null = asJsonArray(root['data']);
    if (data === null) {
      return [];
    }
    const result: Record<string, Object>[] = [];
    for (const grid of data) {
      const gridObject: Record<string, Object> | null = asJsonObject(grid);
      if (gridObject !== null) {
        result.push(gridObject);
      }
    }
    return result;
  }

  /**
   * classTime 编码 → [(day, start, end)] 列表 (一行课可含多段)。
   *
   * 已知形态:
   *   "10304"     → [(1, 3, 4)]
   *   "301020304" → [(3, 1, 2), (3, 3, 4)]
   */
  static parseClassTime(value: string): TimeSpec[] {
    if (value.length === 0) {
      return [];
    }
    for (let index = 0; index < value.length; index++) {
      const ch: string = value.charAt(index);
      if (ch < '0' || ch > '9') {
        return [];
      }
    }
    const day: number = parseInt(value.charAt(0), 10);
    if (day < 1 || day > 7) {
      return [];
    }
    const rest: string = value.substring(1);
    if (rest.length % 2 !== 0) {
      return [];
    }
    if (rest.length === 0) {
      return [];
    }
    // 每 4 位 = (start, end) 各 2 位; 剩 2 位 = 单节 (start == end)
    const specs: TimeSpec[] = [];
    let i: number = 0;
    while (i < rest.length) {
      const start: number = parseInt(rest.substring(i, i + 2), 10);
      if (isNaN(start)) {
        return [];
      }
      let end: number = start;
      if (i + 4 <= rest.length) {
        end = parseInt(rest.substring(i + 2, i + 4), 10);
        if (isNaN(end)) {
          return [];
        }
      }
      if (start < 1 || end < start) {
        return [];
      }
      const spec: TimeSpec = { day: day, start: start, end: end };
      specs.push(spec);
      i += 4;
    }
    return specs;
  }

  /**
   * 周次集合 "1-4,6-19" → 周次列表。区间 "a-b" + 单周 "a" 混合; 域外/非法 token 忽略。
   */
  static parseWeekSpec(spec: string): number[] {
    const weeks: number[] = [];
    const weekToken: RegExp = /^(\d+)-(\d+)$/;
    const single: RegExp = /^(\d+)$/;
    for (const token of spec.split(',')) {
      const t: string = token.trim();
      if (t.length === 0) {
        continue;
      }
      const r: RegExpExecArray | null = weekToken.exec(t);
      if (r !== null) {
        const lo: number = parseInt(r[1], 10);
        const hi: number = parseInt(r[2], 10);
        if (isNaN(lo) || isNaN(hi)) {
          continue;
        }
        if (lo >= 1 && lo <= 30 && hi >= lo && hi <= 30) {
          for (let w = lo; w <= hi; w++) {
            if (weeks.indexOf(w) < 0) {
              weeks.push(w);
            }
          }
        }
      } else {
        const one: RegExpExecArray | null = single.exec(t);
        if (one === null) {
          continue;
        }
        const value: number = parseInt(one[1], 10);
        if (isNaN(value)) {
          continue;
        }
        if (value >= 1 && value <= 30 && weeks.indexOf(value) < 0) {
          weeks.push(value);
        }
      }
    }
    weeks.sort((left: number, right: number): number => left - right);
    return weeks;
  }

  /**
   * 周次列表 → 连续段。语义与 JwWiseduParser.weekRuns 一致.
   */
  static weekRuns(weeks: number[]): WeekTriple[] {
    if (weeks.length === 0) {
      return [];
    }
    const runs: QzAppBlock[] = [];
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
      const single: WeekTriple = { first: runs[0].first, last: runs[0].last, type: 0 };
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
        const single: WeekTriple = { first: weeks[0], last: weeks[weeks.length - 1], type: type };
        return [single];
      }
    }
    const result: WeekTriple[] = [];
    for (const run of runs) {
      result.push({ first: run.first, last: run.last, type: 0 });
    }
    return result;
  }

  private static str(item: Record<string, Object>, key: string): string {
    const content: string | null = jsonContent(item[key]);
    return content === null ? '' : content.trim();
  }

  override confidence(): number {
    if (this.source.indexOf('"classWeekDetails"') >= 0 && this.source.indexOf('"classTime"') >= 0) {
      return 90;
    }
    if (this.source.indexOf('"classWeek"') >= 0 && this.source.indexOf('"classTime"') >= 0) {
      return 85;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.source.indexOf('"classWeekDetails"') >= 0) {
      result.push('classWeekDetails');
    }
    if (this.source.indexOf('"classTime"') >= 0) {
      result.push('classTime');
    }
    if (this.source.indexOf('"courses":[') >= 0) {
      result.push('courses[]');
    }
    if (this.source.indexOf('"code"') >= 0 && this.source.indexOf('"Msg"') >= 0) {
      result.push('code/Msg envelope');
    }
    return result;
  }
}

/** A week interval without a parity marker. */
interface QzAppBlock {
  first: number;
  last: number;
}

/** kotlinx.serialization's lenient JSON read; returns null on a malformed payload. */
function parseJsonLoose(source: string): Object | null {
  try {
    return JSON.parse(source) as Object;
  } catch (error) {
    console.error('JwQzAppParser: JSON parse failed', error);
    return null;
  }
}

import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { asJsonObject, jsonOptArray, parseJsonOrNull } from './JwParserSupport';
import { jsonContent } from './JwParserSupport';

/**
 * 重庆大学 my.cqu.edu.cn 课表 JSON 解析器。
 *
 * 适配学校：重庆大学 (my.cqu.edu.cn)。
 * 与 JwWiseduParser 同类：source 不是 HTML，而是课表 API 的 JSON 响应
 * （在 WebView 内通过 fetch 拿到，见 JwWebViewLoginScreen 的 CQU 分支）。
 *
 * 数据来源：POST /api/timetable/class/timetable/student/my-table-detail?sessionId=…
 *   headers: Authorization: Bearer <cqu_edu_ACCESS_TOKEN>（localStorage 取）
 *   body: JSON 数组 [学号]
 * 返回结构：{"classTimetableVOList":[{…}]}
 *
 * 字段映射（教务 → JwCourse）：
 *   courseName   课程名   → name
 *   instructorName "张三-数学与统计学院" → teacher（取首个 '-' 前段）
 *   position ?: roomName  → room
 *   weekDay      星期(1=周一..7=周日) → day
 *   periodFormat "3-4" / "5" → startNode/endNode
 *   teachingWeek "111…0" bitmap → 周次段
 *   wholeWeekOccupy=true（军训/实习整周占）→ 照常按 periodFormat 输出节次段
 *
 * 外部佐证：时光课程表 cqu.js（茵符草）、321CQU/pymycqu course_timetable.py。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwCquParser.kt
 */

/** 一段周次（对应 Android 的 Triple<Int,Int,Int>）。 */
export interface CquWeekRun {
  first: number;
  last: number;
  type: number;
}

export class JwCquParser extends JwParser {

  constructor(source: string) {
    super(source);
  }

  override generateCourseList(): JwCourse[] {
    const root: Object | null = parseJsonOrNull(this.source);
    if (root === null) {
      return [];
    }
    const rootObject: Record<string, Object> | null = asJsonObject(root);
    if (rootObject === null) {
      return [];
    }
    const rows: Object[] | null = jsonOptArray(rootObject, 'classTimetableVOList');
    if (rows === null) {
      return [];
    }
    const result: JwCourse[] = [];
    for (const element of rows) {
      const o: Record<string, Object> | null = asJsonObject(element);
      if (o === null) {
        continue;
      }
      const name: string = cquStr(o, 'courseName');
      if (name.trim().length === 0) {
        continue;
      }
      // instructorName "张三-数学与统计学院-教授" → "张三"
      const teacherRaw: string = cquStr(o, 'instructorName');
      const teacher: string = teacherRaw.trim().length === 0
        ? '' : cquBefore(teacherRaw, '-').trim();
      // position 优先（我的课表常填），缺位回退 roomName
      const position: string = cquStr(o, 'position').trim();
      const roomName: string = cquStr(o, 'roomName').trim();
      const room: string = position.length > 0 ? position : roomName;
      const day: number | null = cquInt(cquStr(o, 'weekDay'));
      if (day === null) {
        continue;
      }
      // periodFormat "3-4" / "5"（单节起止相同）；非数字整体 → 丢弃该行
      const pf: string = cquStr(o, 'periodFormat');
      let startNode: number;
      let endNode: number;
      if (pf.indexOf('-') >= 0) {
        const parsed: number | null = cquInt(cquBefore(pf, '-').trim());
        if (parsed === null) {
          continue;
        }
        startNode = parsed;
        const parsedEnd: number | null = cquInt(cquAfter(pf, '-').trim());
        endNode = parsedEnd !== null ? parsedEnd : startNode;
      } else {
        const parsed: number | null = cquInt(pf.trim());
        if (parsed === null) {
          continue;
        }
        startNode = parsed;
        endNode = startNode;
      }
      for (const run of this.weekRuns(cquStr(o, 'teachingWeek'))) {
        result.push(createJwCourse(name, cquClamp(day, 1, 7), Math.max(startNode, 1),
          Math.max(endNode, startNode), run.first, run.last, run.type, room, teacher));
      }
    }
    return result;
  }

  /**
   * teachingWeek 周次 bitmap → 连续段列表。
   * 与金智 SKZC 同一套压缩规则（单段 0=每周；整体 step=2 → 1=单周/2=双周；否则拆段）。
   */
  weekRuns(bitmap: string): CquWeekRun[] {
    const weeks: number[] = [];
    for (let index = 0; index < bitmap.length; index++) {
      if (bitmap[index] === '1') {
        weeks.push(index + 1);
      }
    }
    if (weeks.length === 0) {
      return [];
    }
    const runs: CquWeekRun[] = [];
    let start: number = weeks[0];
    let prev: number = weeks[0];
    for (let index = 1; index < weeks.length; index++) {
      const w: number = weeks[index];
      if (w === prev + 1) {
        prev = w;
      } else {
        runs.push({ first: start, last: prev, type: 0 });
        start = w;
        prev = w;
      }
    }
    runs.push({ first: start, last: prev, type: 0 });
    if (runs.length === 1) {
      const single: CquWeekRun[] = [{
        first: runs[0].first, last: runs[0].last, type: 0
      }];
      return single;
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
        const single: CquWeekRun[] = [{
          first: weeks[0], last: weeks[weeks.length - 1], type: type
        }];
        return single;
      }
    }
    return runs;
  }

  /** my-table-detail = 100; classTimetableVOList = 90 */
  override confidence(): number {
    if (this.source.indexOf('classTimetableVOList') >= 0) {
      return 90;
    }
    if (this.source.indexOf('my-table-detail') >= 0) {
      return 80;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const features: string[] = [];
    if (this.source.indexOf('classTimetableVOList') >= 0) {
      features.push('classTimetableVOList.rows');
    }
    if (this.source.indexOf('my-table-detail') >= 0) {
      features.push('my-table-detail');
    }
    return features;
  }

  override nameForDiag(): string {
    return 'JwCquParser';
  }
}

/** 取字符串字段并 trim（对应 Android 的 str(k)）。 */
function cquStr(obj: Record<string, Object>, key: string): string {
  const value: Object | undefined = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  const content: string | null = jsonContent(value);
  return content !== null ? content.trim() : '';
}

/** 字符串转整数，失败返回 null。 */
function cquInt(value: string): number | null {
  const trimmed: string = value.trim();
  if (!/^[+-]?[0-9]+$/.test(trimmed)) {
    return null;
  }
  const parsed: number = parseInt(trimmed, 10);
  return isNaN(parsed) ? null : parsed;
}

/** Kotlin 的 substringBefore(delimiter)。 */
function cquBefore(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

/** Kotlin 的 substringAfter(delimiter)：没有分隔符时返回整串。 */
function cquAfter(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(index + separator.length);
}

/** 数值夹取。 */
function cquClamp(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value));
}

import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';

/**
 * 新版 URP 教务系统解析器。
 *
 * URP 综合教务（新正方/URP/wisedu 等厂商）登录后，课表页用 JS 渲染，
 * 课表数据从后端 `/jwglxt/kbcx/xskbcx` 之类 API 拿 JSON 注入页面。
 *
 * 数据结构（wakeup NewUrpParser 协议）：
 * ```
 * {
 *   "dateList": [
 *     {
 *       "selectCourseList": [
 *         {
 *           "courseName": "...",
 *           "attendClassTeacher": "...",
 *           "timeAndPlaceList": [
 *             {
 *               "classDay": 1,
 *               "classSessions": 3,
 *               "continuingSession": 2,
 *               "classWeek": "11111111111111111111"  // 20 位 0/1，第 i 位 = 是否第 i 周
 *               "campusName": "...",
 *               "teachingBuildingName": "...",
 *               "classroomName": "..."
 *             }
 *           ]
 *         }
 *       ]
 *     }
 *   ]
 * }
 * ```
 *
 * 注意：HTML 源码里这段 JSON 通常被嵌入到某个 <script> 标签的赋值里，
 * 形如 `var kbxx_json = {...};`。需要从 HTML 里把它抠出来再 JSON.parse。
 *
 * 星期映射：1=周一 2=周二 3=周三 4=周四 5=周五 6=周六 7=周日
 * 周次类型：0=每周 1=单周 2=双周
 */
export class JwNewUrpParser extends JwParser {

  override nameForDiag(): string {
    return 'JwNewUrpParser';
  }

  override generateCourseList(): JwCourse[] {
    const result: JwCourse[] = [];

    // 1. 从 HTML 里抠出 JSON 字符串
    const jsonText = extractJsonFromHtml(this.source);
    if (jsonText === null) {
      return result;
    }

    // 2. 解析 JSON
    let root: Record<string, Object>;
    try {
      root = JSON.parse(jsonText) as Record<string, Object>;
    } catch (e) {
      console.error('JwNewUrpParser: JSON parse failed', e);
      return result;
    }

    const dateList = root['dateList'] as Array<Record<string, Object>> | undefined;
    if (dateList === undefined || dateList.length === 0) {
      return result;
    }

    const firstDate = dateList[0];
    const courseList = firstDate['selectCourseList'] as Array<Record<string, Object>> | undefined;
    if (courseList === undefined) {
      return result;
    }

    for (const course of courseList) {
      const name = strVal(course['courseName']).trim();
      const teacher = strVal(course['attendClassTeacher']).trim();
      const timeAndPlaceList = course['timeAndPlaceList'] as Array<Record<string, Object>> | undefined;
      if (timeAndPlaceList === undefined) {
        continue;
      }

      for (const tp of timeAndPlaceList) {
        const day = numVal(tp['classDay'], 1);
        const startNode = numVal(tp['classSessions'], 1);
        const continuing = numVal(tp['continuingSession'], 1);
        const endNode = startNode + continuing - 1;
        const classWeek = strVal(tp['classWeek']);
        const campus = strVal(tp['campusName']);
        const building = strVal(tp['teachingBuildingName']);
        const room = strVal(tp['classroomName']);
        const fullRoom = (campus + building + room).trim();

        // 解析 classWeek: 字符串每位 0/1，从左到右对应第 1..N 周
        const weekBits = parseWeekBits(classWeek);
        if (weekBits.length === 0) {
          continue;
        }

        // 用 wakeup 的 weekIntList2WeekBeanList 思路归并成 (start, end, type) 范围
        const ranges = weekBitsToRanges(weekBits);
        for (const r of ranges) {
          result.push(createJwCourse(
            name, day, startNode, endNode,
            r[0], r[1], r[2], fullRoom, teacher
          ));
        }
      }
    }
    return result;
  }

  /**
   * 从 HTML 源码里抠 JSON（公开方法，用于测试）
   * 对齐 Kotlin extractJsonForTest()
   */
  extractJsonForTest(html: string): string | null {
    return extractJsonFromHtml(html);
  }
}

// ─── JSON 提取 ─────────────────────────────────────────────

/**
 * 从 HTML 中提取嵌入的 JSON 对象。
 * 多种常见嵌入方式：
 *   1. var xxx = {...};
 *   2. <script>...{...}...</script>
 *   3. window.xxx = {...};
 * 启发式：找 `dateList` 关键字，截取最大合法 JSON 对象。
 */
function extractJsonFromHtml(html: string): string | null {
  const marker = "dateList";
  const idx = html.indexOf(marker);
  if (idx < 0) {
    return null;
  }

  // 往前找最近的 '{'（JSON 开始）
  let start = idx;
  while (start > 0 && html[start] !== '{') {
    start--;
  }
  if (html[start] !== '{') {
    return null;
  }

  // 往后数括号配对，找配对的 '}'
  let depth = 0;
  let inString = false;
  let escape = false;
  let end = start;
  for (let i = start; i < html.length; i++) {
    const c = html[i];
    if (escape) {
      escape = false;
      continue;
    }
    if (c === '\\') {
      escape = true;
      continue;
    }
    if (c === '"' && !escape) {
      inString = !inString;
      continue;
    }
    if (inString) {
      continue;
    }
    if (c === '{') {
      depth++;
    } else if (c === '}') {
      depth--;
      if (depth === 0) {
        end = i;
        break;
      }
    }
  }
  if (depth !== 0) {
    return null;
  }
  return html.substring(start, end + 1);
}

/**
 * 解析 classWeek 位图字符串 "1111100000..." → 周次数组
 * 第 i 位(0-indexed)='1' 表示第 (i+1) 周上课
 */
function parseWeekBits(s: string): number[] {
  const out: number[] = [];
  for (let i = 0; i < s.length; i++) {
    if (s[i] === '1') {
      out.push(i + 1);
    }
  }
  return out;
}

/**
 * 把周次数组归并成 (start, end, type) 范围
 * type: 0=每周 1=单周 2=双周
 *
 * 算法：探测步长 — gap=1 为连续周(type=0), gap=2 为单/双周(type=1/2)
 */
function weekBitsToRanges(weeks: number[]): [number, number, number][] {
  if (weeks.length === 0) {
    return [];
  }
  const result: [number, number, number][] = [];
  let i = 0;
  while (i < weeks.length) {
    const start = weeks[i];
    let end = start;

    if (i + 1 < weeks.length) {
      const gap = weeks[i + 1] - start;
      if (gap === 1) {
        // 连续周：type=0
        end = weeks[i + 1];
        let k = i + 1;
        while (k + 1 < weeks.length && weeks[k + 1] - weeks[k] === 1) {
          k++;
          end = weeks[k];
        }
        i = k + 1;
        result.push([start, end, 0]);
      } else if (gap === 2) {
        // 单/双周模式：奇数开头→单周(type=1)，偶数开头→双周(type=2)
        let k = i + 1;
        while (k + 1 < weeks.length && weeks[k + 1] - weeks[k] === 2) {
          k++;
          end = weeks[k];
        }
        const type = start % 2 !== 0 ? 1 : 2;
        i = k + 1;
        result.push([start, end, type]);
      } else {
        result.push([start, end, 0]);
        i++;
      }
    } else {
      result.push([start, end, 0]);
      i++;
    }
  }
  return result;
}

// ─── 辅助函数 ─────────────────────────────────────────────

function strVal(v: Object | undefined): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v);
}

function numVal(v: Object | undefined, defaultVal: number): number {
  if (typeof v === 'number') {
    return v as number;
  }
  if (typeof v === 'string') {
    const n = parseInt(v as string, 10);
    return isNaN(n) ? defaultVal : n;
  }
  return defaultVal;
}
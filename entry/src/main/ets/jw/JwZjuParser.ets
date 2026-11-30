import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, explicitScheduleEnd } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent, parseJsonOrNull } from './JwParserSupport';

/**
 * Port of the Android JwZjuParser.kt.
 *
 * 浙江大学正方新版 UGR 本研课表 JSON 解析器。
 *
 * 数据源: zdbk.zju.edu.cn /classroom-web/classroom/searchTimetable 返回 kbList 数组。
 * 字段集: {xkkh, xqj, dsz, djj, skcd, kcb, xxq} — kcb 是 "课名<br>周次串<br>老师<br>教室"
 *         形式拼接的 HTML 片段, dsz="0"单/"1"双/"2"每周, djj=起始节, skcd=节次长度。
 *
 * 上游协议形态参考: Xecades/zju-ical-py (LGPL-2.1) course/ugrs_course.py
 * 解析逻辑代码自写, 仅复用字段映射 (xkkh/xqj/dsz/djj/skcd/kcb/xxq) 与 kcb
 * 拆分方式 (zwf 截断 + <br> 分段)。
 */

/** A week interval without a parity marker. */
interface WeekPair {
  first: number;
  last: number;
}

export class JwZjuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwZjuParser';
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonOrNull(this.source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root === null) {
      return [];
    }
    const kbList: Object[] | null = asJsonArray(root['kbList']);
    if (kbList === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const element of kbList) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }
      const xqj: number | null = JwZjuParser.int(item, 'xqj');
      if (xqj === null) {
        continue;
      }
      const dsz: string = JwZjuParser.str(item, 'dsz');
      let typeInt: number = 0;
      if (dsz === '0') {
        typeInt = 1;
      } else if (dsz === '1') {
        typeInt = 2;
      }
      const djj: number | null = JwZjuParser.int(item, 'djj');
      if (djj === null) {
        continue;
      }
      let skcd: number = 1;
      if (item['skcd'] !== undefined && item['skcd'] !== null) {
        const parsedLength: number | null = JwZjuParser.int(item, 'skcd');
        if (parsedLength === null) {
          continue;
        }
        skcd = parsedLength;
      }
      const endNode: number | null = explicitScheduleEnd(djj, skcd);
      if (endNode === null) {
        continue;
      }
      if (xqj < 1 || xqj > 7) {
        continue;
      }
      const rawKcb: string = JwZjuParser.str(item, 'kcb');
      const kcb: string[] = rawKcb.split('zwf')[0].split(/<br\s*\/?>/i);
      if (kcb.length === 0) {
        continue;
      }
      const name: string = (kcb[0] ?? '').replace(/\(/g, '（').replace(/\)/g, '）').trim();
      const timeString: string = (kcb[1] ?? '').trim();
      const teacher: string = (kcb[2] ?? '').trim();
      const location: string = (kcb[3] ?? '').trim();
      const segments: WeekPair[] = JwZjuParser.parseWeekSegments(timeString);
      for (const segment of segments) {
        // 单双周端点修正 (共享 helper)。
        let start: number = segment.first;
        if (typeInt === 1 && start % 2 === 0) {
          start = start + 1;
        } else if (typeInt === 2 && start % 2 !== 0) {
          start = start + 1;
        }
        const end: number = Math.max(segment.last, start);
        output.push(createCourse(name, location, teacher, xqj, djj, endNode,
          start, end, typeInt));
      }
    }
    return output;
  }

  /**
   * 解析 "周次串" 字段。形态样例:
   *   "1-16周"         → [(1, 16)]
   *   "2-15周(单)"     → [(2, 15)]
   *   "1-16周(双)"     → [(1, 16)]
   *   "2,4,6,8,10,12,14,16周" → [(2,2),(4,4),...,(16,16)]
   *   "1-8周,10-16周"  → [(1,8),(10,16)]
   * 周数串必带"周"后缀, 端点本身已定型, 不动调整 (单/双周端点修正交 generateCourseList 负责)。
   */
  static parseWeekSegments(value: string): WeekPair[] {
    if (value.trim().length === 0) {
      return [];
    }
    const clean: string = value.replace(/周/g, '').replace('(单)', '').replace('(双)', '').trim();
    const output: WeekPair[] = [];
    const segments: string[] = clean.split(/[,，]/).map((piece: string): string => piece.trim())
      .filter((piece: string): boolean => piece.length > 0);
    for (const segment of segments) {
      if (segment.indexOf('-') >= 0) {
        const parts: string[] = segment.split('-');
        const first: number | null = JwZjuParser.parseInt(parts[0]);
        if (first === null) {
          continue;
        }
        const second: number | null = parts.length > 1 ? JwZjuParser.parseInt(parts[1]) : null;
        const last: number = second === null ? first : second;
        output.push({ first: first, last: last });
      } else {
        const single: number | null = JwZjuParser.parseInt(segment);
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
    return JwZjuParser.parseInt(content.trim());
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
    const parsed: Object | null = parseJsonOrNull(this.source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root === null) {
      return 0;
    }
    return asJsonArray(root['kbList']) !== null ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    const parsed: Object | null = parseJsonOrNull(this.source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root !== null && asJsonArray(root['kbList']) !== null) {
      return ['kbList'];
    }
    return [];
  }
}

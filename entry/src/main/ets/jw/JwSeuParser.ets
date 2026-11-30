import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent, parseJsonOrNull } from './JwParserSupport';

/**
 * Port of the Android JwSeuParser.kt.
 *
 * 东南大学教务（金智 jwapp 网关）课表 JSON 解析器。
 *
 * 数据来源：
 *   - v1（用户粘入）：直接 JSON 数组 `[ {...}, {...} ]`
 *   - v2（WebView fetch）：ehall.seu.edu.cn/jwapp 网关返回 { "datas": { "xskcb": { "rows": [...] } } }
 *
 * 字段映射（SEU JSON → JwCourse）：
 *   KCM 课程名   → name
 *   SKJS 教师     → teacher (null/"null"/"" → "")
 *   JASMC 教室    → room
 *   SKXQ 星期     → day (1=周一..7=周日)
 *   KSJC 起始节   → startNode (Int 直接)
 *   JSJC 结束节   → endNode (Int 直接)
 *   SKZC 周次位图 → 精确周次（优先）
 *   ZCMC 周次串   → 周次段（位图缺失时回退；range/单双周/离散周）
 */

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

export class JwSeuParser extends JwParser {

  override nameForDiag(): string {
    return 'JwSeuParser';
  }

  override generateCourseList(): JwCourse[] {
    const root: Object | null = parseJsonOrNull(this.source.trim());
    if (root === null) {
      return [];
    }

    // 支持两种数据格式：
    //   1. 直接数组（v1 用户粘入）：[ {...}, {...} ]
    //   2. 包装对象（v2 WebView fetch）：{ "datas": { "xskcb": { "rows": [...] } } }
    let rows: Object[] | null = null;
    const direct: Object[] | null = asJsonArray(root);
    if (direct !== null) {
      rows = direct;
    } else {
      const outer: Record<string, Object> | null = asJsonObject(root);
      if (outer === null) {
        return [];
      }
      // 尝试多层解包: datas -> xskcb -> rows
      const datas: Record<string, Object> | null = asJsonObject(outer['datas']);
      if (datas !== null) {
        const xskcb: Record<string, Object> | null = asJsonObject(datas['xskcb']);
        if (xskcb !== null) {
          rows = asJsonArray(xskcb['rows']);
        }
      }
      if (rows === null) {
        rows = asJsonArray(outer['data']);
      }
      if (rows === null) {
        return [];
      }
    }

    const output: JwCourseRecord[] = [];
    for (const element of rows) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }

      const name: string = (jsonContent(item['KCM']) ?? '').trim();
      if (name.length === 0) {
        continue;
      }

      const teacher: string = JwSeuParser.cleanNull((jsonContent(item['SKJS']) ?? '').trim());
      const room: string = JwSeuParser.cleanNull((jsonContent(item['JASMC']) ?? '').trim());

      const day: number | null = JwSeuParser.integer(item, 'SKXQ');
      if (day === null) {
        continue;
      }
      const startNode: number | null = JwSeuParser.integer(item, 'KSJC');
      if (startNode === null) {
        continue;
      }
      const endNodeRaw: number | null = JwSeuParser.integer(item, 'JSJC');
      const endNode: number = endNodeRaw === null ? startNode : endNodeRaw;
      const zcmc: string = jsonContent(item['ZCMC']) ?? '';
      const skzc: string = jsonContent(item['SKZC']) ?? '';

      // 只有由 0/1 构成的非空 SKZC 才是位图；全 0 明确表示无课，不能回退 ZCMC。
      // 缺失或非法位图才回退到 ZCMC 展示文本。
      let weekRanges: WeekTriple[] = [];
      if (skzc.length > 0 && JwSeuParser.isBitmap(skzc)) {
        weekRanges = JwSeuParser.parseWeekBitmap(skzc);
      } else {
        weekRanges = JwSeuParser.parseWeekRanges(zcmc);
      }
      for (const range of weekRanges) {
        output.push(createCourse(name, room, teacher,
          JwSeuParser.coerce(day, 1, 7),
          Math.max(startNode, 1),
          Math.max(endNode, startNode),
          range.first, range.last, range.type));
      }
    }
    return output;
  }

  /** 精确保留服务端 SKZC 位图中的洞与单双周；与金智同族解析器一致。 */
  static parseWeekBitmap(skzc: string): WeekTriple[] {
    const weeks: number[] = [];
    for (let index = 0; index < skzc.length; index++) {
      if (skzc.charAt(index) === '1') {
        weeks.push(index + 1);
      }
    }
    if (weeks.length === 0) {
      return [];
    }
    let allStepTwo: boolean = weeks.length > 1;
    for (let index = 1; index < weeks.length; index++) {
      if (weeks[index] - weeks[index - 1] !== 2) {
        allStepTwo = false;
        break;
      }
    }
    if (allStepTwo) {
      const single: WeekTriple = {
        first: weeks[0],
        last: weeks[weeks.length - 1],
        type: weeks[0] % 2 === 1 ? 1 : 2
      };
      return [single];
    }
    const ranges: WeekTriple[] = [];
    let start: number = weeks[0];
    let end: number = start;
    for (let index = 1; index < weeks.length; index++) {
      const week: number = weeks[index];
      if (week === end + 1) {
        end = week;
      } else {
        ranges.push({ first: start, last: end, type: 0 });
        start = week;
        end = week;
      }
    }
    ranges.push({ first: start, last: end, type: 0 });
    return ranges;
  }

  /**
   * 把 ZCMC 串解析为周次段列表。
   *
   * 支持三形态：
   *   - 范围："1-16周" → [(1,16,0)]
   *   - 单双周："2-15周(单)" → [(3,15,1)]
   *                 "1-16周(双)" → [(2,16,2)]
   *   - 离散："2,4,6周" → [(2,2,0),(4,4,0),(6,6,0)]
   *   - 单值："5周" → [(5,5,0)]
   */
  static parseWeekRanges(zcmc: string): WeekTriple[] {
    if (zcmc.trim().length === 0) {
      return [];
    }
    const output: WeekTriple[] = [];

    // 剥 "周" + 括号形态 "(单)/(双)"; 按逗号拆段 — 单/双标记按段内检测
    const clean: string = zcmc.replace(/周/g, '').replace(/（/g, '(').replace(/）/g, ')');
    const segments: string[] = clean.split(/[,，]/).map((piece: string): string => piece.trim())
      .filter((piece: string): boolean => piece.length > 0);

    for (const segment of segments) {
      let typeInt: number = 0;
      if (segment.indexOf('单') >= 0) {
        typeInt = 1;
      } else if (segment.indexOf('双') >= 0) {
        typeInt = 2;
      }
      const bare: string = segment.replace('(单)', '').replace('(双)', '');
      if (bare.indexOf('-') >= 0) {
        const parts: string[] = bare.split('-');
        const first: number | null = JwSeuParser.parseInt(parts[0]);
        if (first === null) {
          continue;
        }
        const second: number | null = parts.length > 1 ? JwSeuParser.parseInt(parts[1]) : null;
        const last: number = second === null ? first : second;
        // 单双周端点修正 (共享 helper: 端点相等时不产出倒挂区间)
        const start: number = typeInt === 1
          ? (first % 2 === 0 ? first + 1 : first)
          : (typeInt === 2 ? (first % 2 !== 0 ? first + 1 : first) : first);
        const end: number = Math.max(last, start);
        output.push({ first: start, last: end, type: typeInt });
      } else {
        const value: number | null = JwSeuParser.parseInt(bare);
        if (value === null) {
          continue;
        }
        output.push({ first: value, last: value, type: 0 });
      }
    }
    return output;
  }

  private static isBitmap(value: string): boolean {
    for (let index = 0; index < value.length; index++) {
      const ch: string = value.charAt(index);
      if (ch !== '0' && ch !== '1') {
        return false;
      }
    }
    return true;
  }

  private static integer(item: Record<string, Object>, key: string): number | null {
    const content: string | null = jsonContent(item[key]);
    if (content === null) {
      return null;
    }
    return JwSeuParser.parseInt(content.trim());
  }

  private static parseInt(value: string): number | null {
    const text: string = value.trim();
    if (text.length === 0) {
      return null;
    }
    const parsed: number = parseInt(text, 10);
    return isNaN(parsed) ? null : parsed;
  }

  private static coerce(value: number, min: number, max: number): number {
    return Math.max(min, Math.min(max, value));
  }

  private static cleanNull(value: string): string {
    return value.toLowerCase() === 'null' ? '' : value;
  }

  override confidence(): number {
    if (this.source.indexOf('"KCM"') >= 0 && this.source.indexOf('"ZCMC"') >= 0) {
      return 90;
    }
    if (this.source.indexOf('KCM') >= 0 && this.source.indexOf('ZCMC') >= 0) {
      return 70;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.source.indexOf('"KCM"') >= 0) {
      result.push('KCM');
    }
    if (this.source.indexOf('"ZCMC"') >= 0) {
      result.push('ZCMC');
    }
    if (this.source.indexOf('"SKXQ"') >= 0) {
      result.push('SKXQ');
    }
    return result;
  }
}

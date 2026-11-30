import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, explicitScheduleEnd, EXPLICIT_SCHEDULE_RESOURCE_BOUND } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent, JwScriptJson, ScriptLiteral } from './JwParserSupport';

/**
 * Port of the Android JwNewUrpSuperParser.kt.
 *
 * WakeUp `NewUrpSuperParser` 第二变体 (smali 类名 `o0O0o`).
 *
 * 协议特征：
 *  1. WakeUp 6.6.2 输入是二维 JSON 数组，兼容已有一维采集信封。
 *     与第一变体 `o0` 的 `dateList[].selectCourseList[].timeAndPlaceList[]` 嵌套结构互斥。
 *  2. 每项 `NewUrpClassListItem` 含:
 *     - `kcm`: 课名
 *     - `jsm`: 教师
 *     - `jxlm` + `jasm`: 教学楼 + 教室 (拼成 room)
 *     - `cxjc`: 持续节次数 (endSection = skjc + cxjc - 1)
 *     - `id.skxq`: 星期 1..7
 *     - `id.skjc`: 起始节
 *     - `id.skzc`: 周次位图字符串 ('0'/'1' 字符序列, 长度 = 学期周数)
 *  3. 周次位图按 1-based 索引: 第 i 位 (i=1..N) = 是否第 i 周上课.
 */

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

export class JwNewUrpSuperParser extends JwParser {

  override nameForDiag(): string {
    return 'JwNewUrpSuperParser';
  }

  override generateCourseList(): JwCourse[] {
    const result: JwCourseRecord[] = [];

    // 1. 从源里抠出 JSON 数组字符串
    const jsonText: string | null = JwNewUrpSuperParser.extractJsonArray(this.source);
    if (jsonText === null) {
      return result;
    }

    // 2. 解析 JSON 数组
    const parsed: Object | null = parseJsonLoose(jsonText);
    const arr: Object[] | null = parsed === null ? null : asJsonArray(parsed);
    if (arr === null) {
      return result;
    }
    if (arr.length === 0) {
      return result;
    }

    for (const item of JwNewUrpSuperParser.courseRows(arr)) {
      const name: string = (jsonContent(item['kcm']) ?? '').trim();
      if (name.length === 0) {
        continue;
      }

      const teacher: string = (jsonContent(item['jsm']) ?? '').trim();
      const building: string = (jsonContent(item['jxlm']) ?? '').trim();
      const room: string = (jsonContent(item['jasm']) ?? '').trim();
      const fullRoom: string = (building + room).trim();

      const id: Record<string, Object> | null = asJsonObject(item['id']);
      if (id === null) {
        continue;
      }
      const day: number | null = JwNewUrpSuperParser.int(id, 'skxq');
      if (day === null) {
        continue;
      }
      if (day < 1 || day > 7) {
        continue;
      }

      const startNode: number | null = JwNewUrpSuperParser.int(id, 'skjc');
      if (startNode === null) {
        continue;
      }
      const continuing: number | null = JwNewUrpSuperParser.int(item, 'cxjc');
      if (continuing === null) {
        continue;
      }
      const realEndNode: number | null = explicitScheduleEnd(startNode, continuing);
      if (realEndNode === null) {
        continue;
      }

      const skzc: string = jsonContent(id['skzc']) ?? '';
      if (skzc.trim().length === 0) {
        continue;
      }

      // 解析 skzc 位图: '1' 的位置 = 上课的周
      const weekBits: number[] = JwNewUrpSuperParser.parseWeekBits(skzc);
      if (weekBits.length === 0) {
        continue;
      }

      const ranges: WeekTriple[] = JwNewUrpSuperParser.weekBitsToRanges(weekBits);
      for (const range of ranges) {
        result.push(createCourse(name, fullRoom, teacher, day, startNode, realEndNode,
          range.first, range.last, range.type));
      }
    }
    return result;
  }

  private static courseRows(arr: Object[]): Record<string, Object>[] {
    const result: Record<string, Object>[] = [];
    for (const item of arr) {
      const object: Record<string, Object> | null = asJsonObject(item);
      if (object !== null) {
        result.push(object);
        continue;
      }
      const nested: Object[] | null = asJsonArray(item);
      if (nested !== null) {
        for (const inner of nested) {
          const innerObject: Record<string, Object> | null = asJsonObject(inner);
          if (innerObject !== null) {
            result.push(innerObject);
          }
        }
      }
    }
    return result;
  }

  /**
   * 从 HTML/JSON 源里抠顶层 JSON 数组
   * 启发式: 找 `id` + `skzc` 关键字 (新 URP 数组变体的唯一锚点组合), 截取最大合法 JSON 数组.
   * 也兼容裸 JSON 数组文本.
   */
  static extractJsonArrayForTest(source: string): string | null {
    return JwNewUrpSuperParser.extractJsonArray(source);
  }

  /** A timetable frame may be structurally valid while the selected term has no active weeks. */
  hasFlatArraySchema(): boolean {
    return JwNewUrpSuperParser.extractJsonArray(this.source) !== null;
  }

  private static extractJsonArray(source: string): string | null {
    const literal: ScriptLiteral | null = JwScriptJson.find(source, (item: ScriptLiteral): boolean => {
      const array: Object[] | null = asJsonArray(item.value);
      if (array === null) {
        return false;
      }
      for (const row of JwNewUrpSuperParser.courseRows(array)) {
        const id: Record<string, Object> | null = asJsonObject(row['id']);
        if (row['kcm'] !== undefined && id !== null && id['skzc'] !== undefined) {
          return true;
        }
      }
      return false;
    });
    return literal === null ? null : literal.json;
  }

  private static parseWeekBits(value: string): number[] {
    if (value.length === 0 || value.length > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
      return [];
    }
    const result: number[] = [];
    for (let index = 0; index < value.length; index++) {
      const ch: string = value.charAt(index);
      if (ch !== '0' && ch !== '1') {
        return [];
      }
      if (ch === '1') {
        result.push(index + 1);
      }
    }
    return result;
  }

  /**
   * 把周次数组归并成 (start, end, type) 范围 (复制自 JwNewUrpParser)。
   * type: 0=每周 1=单周 2=双周
   */
  private static weekBitsToRanges(weeks: number[]): WeekTriple[] {
    if (weeks.length === 0) {
      return [];
    }
    const result: WeekTriple[] = [];
    let i: number = 0;
    while (i < weeks.length) {
      const start: number = weeks[i];
      let end: number = start;
      if (i + 1 < weeks.length) {
        const gap: number = weeks[i + 1] - start;
        if (gap === 1) {
          let k: number = i + 1;
          end = weeks[k];
          while (k + 1 < weeks.length && weeks[k + 1] - weeks[k] === 1) {
            k++;
            end = weeks[k];
          }
          result.push({ first: start, last: end, type: 0 });
          i = k + 1;
        } else if (gap === 2) {
          let k: number = i + 1;
          end = weeks[k];
          while (k + 1 < weeks.length && weeks[k + 1] - weeks[k] === 2) {
            k++;
            end = weeks[k];
          }
          const type: number = start % 2 !== 0 ? 1 : 2;
          result.push({ first: start, last: end, type: type });
          i = k + 1;
        } else {
          result.push({ first: start, last: end, type: 0 });
          i++;
        }
      } else {
        result.push({ first: start, last: end, type: 0 });
        i++;
      }
    }
    return result;
  }

  private static int(item: Record<string, Object>, key: string): number | null {
    const content: string | null = jsonContent(item[key]);
    if (content === null) {
      return null;
    }
    const parsed: number = parseInt(content.trim(), 10);
    return isNaN(parsed) ? null : parsed;
  }

  /**
   * 置信度 (按锚点强度):
   *  - skzc + id + kcm (三件套) = 100 (变体唯一锚点组合)
   *  - skzc + id = 70 (周次位图 + 嵌套 id 对象, 强信号)
   *  - 仅 skzc = 30 (位图本身不能断言变体归属)
   */
  override confidence(): number {
    const hasSkzc: boolean = this.source.indexOf('"skzc"') >= 0;
    const hasId: boolean = this.source.indexOf('"id"') >= 0;
    const hasKcm: boolean = this.source.indexOf('"kcm"') >= 0;
    if (hasSkzc && hasId && hasKcm) {
      return 100;
    }
    if (hasSkzc && hasId) {
      return 70;
    }
    if (hasSkzc) {
      return 30;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.source.indexOf('"skzc"') >= 0) {
      result.push('skzc');
    }
    if (this.source.indexOf('"id"') >= 0) {
      result.push('id');
    }
    if (this.source.indexOf('"kcm"') >= 0) {
      result.push('kcm');
    }
    if (this.source.indexOf('"jxlm"') >= 0) {
      result.push('jxlm');
    }
    if (this.source.indexOf('"cxjc"') >= 0) {
      result.push('cxjc');
    }
    return result;
  }
}

/** org.json's JSONArray(text): returns null when the payload is not a JSON array. */
function parseJsonLoose(source: string): Object | null {
  try {
    return JSON.parse(source) as Object;
  } catch (error) {
    console.error('JwNewUrpSuperParser: JSON parse failed', error);
    return null;
  }
}

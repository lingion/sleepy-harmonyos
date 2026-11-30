import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { asJsonObject, jsonOptArray, jsonContent, parseJsonOrNull } from './JwParserSupport';
import { EXPLICIT_SCHEDULE_RESOURCE_BOUND, regexEntire } from './JwExplicitScheduleBounds';

/**
 * 西南交通大学 yhxt.swjtu.edu.cn（YETHAN/以专 逐专平台）课表 JSON 解析器。
 *
 * 适配学校：西南交通大学本部 (yhxt.swjtu.edu.cn)。
 * 与 JwCquParser 同类：source 不是 HTML，而是课表 API 的 JSON 响应
 * （在 WebView 内通过 fetch 拿到，见 JwWebViewLoginScreen 的 YETHAN 分支）。
 *
 * 数据来源：GET /yethan/common/course-schedule/student-course-schedule（零参数）
 *   headers: ytoken: <JWT>（cookie 取，localStorage 兜底；有值才发）+ .swjtu.edu.cn cookie
 * 返回结构：{"code":"00000","data":[{…}]}
 *
 * 字段映射（教务 → JwCourse）：
 *   courseName → name
 *   staffName  → teacher（整名保留）
 *   classPlace{N}/classTime{N} 成对数字槽位：
 *     classTime  "7、10-12、14-15周 星期三 5节" → 周次段×星期×节次
 *     classPlace "X30547(犀浦)(教师甲)"        → room（教师括号截掉）
 *
 * classTime 文法（顿号枚举正解，2026-09-15 采集包 85/85 实锤）：
 *   ^([0-9、\-]+)周\s*星期(.)\s*([0-9\-]+)节$
 *
 * classPlace 括号判别（4 形态）：
 *   "X30547(犀浦)(教师甲)" → room=X30547(犀浦)（两个括号=第二个是教师）
 *   "X5218 (Martin Levesley)" → room=X5218（无校区）
 *   "北区田径场(犀浦)" / "X2319(犀浦)" → 原样保留（单括号=校区）
 *   "Online(Anna Murawska)" / "Online" → room=Online
 *
 * 失效码（Arex 跨仓验证）：00000 成功；401/A0230/A0422 登录失效 → 空列表。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwYethanParser.kt
 */

/** 一段周次区间。 */
export interface YethanWeekRun {
  first: number;
  last: number;
}

export class JwYethanParser extends JwParser {

  /** 顿号枚举正解文法：周次列表(顿号/区间) + 共享一个「星期X 节」后缀 */
  readonly classTimeRegex: RegExp = new RegExp('^([0-9、\\-]+)周\\s*星期(.)\\s*([0-9\\-]+)节$');
  private readonly dayCharToNumber: Map<string, number> = new Map<string, number>();

  constructor(source: string) {
    super(source);
    this.dayCharToNumber.set('一', 1);
    this.dayCharToNumber.set('二', 2);
    this.dayCharToNumber.set('三', 3);
    this.dayCharToNumber.set('四', 4);
    this.dayCharToNumber.set('五', 5);
    this.dayCharToNumber.set('六', 6);
    this.dayCharToNumber.set('日', 7);
    this.dayCharToNumber.set('天', 7);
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
    const rows: Object[] | null = jsonOptArray(rootObject, 'data');
    if (rows === null) {
      return [];
    }
    const result: JwCourse[] = [];
    for (const element of rows) {
      const o: Record<string, Object> | null = asJsonObject(element);
      if (o === null) {
        continue;
      }
      const name: string = yethanStr(o, 'courseName');
      if (name.trim().length === 0) {
        continue;
      }
      const teacher: string = yethanStr(o, 'staffName');
      const slots: number[] = yethanSlots(o);
      slots.sort((left: number, right: number): number => left - right);
      for (const slot of slots) {
        const timeRaw: string = yethanStr(o, 'classTime' + slot.toString());
        if (timeRaw.trim().length === 0) {
          continue;
        }
        const place: string = this.roomOf(yethanStr(o, 'classPlace' + slot.toString()));
        const m: RegExpExecArray | null = regexEntire(timeRaw, this.classTimeRegex);
        if (m === null) {
          continue;
        }
        const dayChar: string = m[2].substring(0, 1);
        const day: number | undefined = this.dayCharToNumber.get(dayChar);
        if (day === undefined) {
          continue;
        }
        const nodeStr: string = m[3];
        let startNode: number;
        let endNode: number;
        if (nodeStr.indexOf('-') >= 0) {
          const parsed: number | null = yethanInt(yethanBefore(nodeStr, '-').trim());
          if (parsed === null) {
            continue;
          }
          startNode = parsed;
          const parsedEnd: number | null = yethanInt(yethanAfter(nodeStr, '-').trim());
          if (parsedEnd === null) {
            continue;
          }
          endNode = parsedEnd;
        } else {
          const parsed: number | null = yethanInt(nodeStr.trim());
          if (parsed === null) {
            continue;
          }
          startNode = parsed;
          endNode = startNode;
        }
        if (startNode < 1 || startNode > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
          endNode < startNode || endNode > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        for (const run of this.weekRuns(m[1])) {
          result.push(createJwCourse(name, day, startNode, endNode, run.first, run.last, 0,
            place, teacher));
        }
      }
    }
    return result;
  }

  /**
   * 周次列表（顿号枚举 + 区间混合，如 "7、10-12、14-15"）→ 连续段列表。
   */
  weekRuns(weekList: string): YethanWeekRun[] {
    const runs: YethanWeekRun[] = [];
    for (const part of weekList.split('、')) {
      const p: string = part.trim();
      if (p.length === 0) {
        continue;
      }
      if (p.indexOf('-') >= 0) {
        const s: number | null = yethanInt(yethanBefore(p, '-').trim());
        if (s === null) {
          continue;
        }
        const e: number | null = yethanInt(yethanAfter(p, '-').trim());
        if (e === null) {
          continue;
        }
        if (s >= 1 && s <= 30 && e >= s && e <= 30) {
          runs.push({ first: s, last: e });
        }
      } else {
        const w: number | null = yethanInt(p);
        if (w === null) {
          continue;
        }
        if (w >= 1 && w <= 30) {
          runs.push({ first: w, last: w });
        }
      }
    }
    return runs;
  }

  /**
   * classPlace 括号判别 → room。
   * 两个括号 → 第二个是教师，截掉；单括号 → 校区，原样保留；
   * Online(教师) → Online；空 → ""。
   */
  roomOf(place: string): string {
    const p: string = place.trim();
    if (p.length === 0) {
      return '';
    }
    // 数开括号: >=2 → 尾括号是教师名
    let openCount: number = 0;
    for (const ch of p) {
      if (ch === '(' || ch === '（') {
        openCount++;
      }
    }
    if (openCount >= 2) {
      // 截掉最后一个括号段
      let lastOpen: number = p.lastIndexOf('(');
      if (lastOpen < 0) {
        lastOpen = p.lastIndexOf('（');
      }
      if (lastOpen > 0) {
        return p.substring(0, lastOpen).trim();
      }
    }
    // Online(教师) 特例: 单括号但 Online 无校区语义
    if (p.toLowerCase().startsWith('online')) {
      return 'Online';
    }
    // 编码教室的单括号可能是教师（如 X5218 (Martin Levesley)），
    // 校区单括号则保留（如 X2319(犀浦)）。中文括号内容按校区处理。
    const single: RegExpExecArray | null =
      regexEntire(p, new RegExp('^([A-Za-z0-9]+)\\s*\\(([^()]+)\\)$'));
    if (single !== null && !yethanHasCjk(single[2])) {
      return single[1].trim();
    }
    return p;
  }

  /** student-course-schedule = 90; yethan/common = 80 */
  override confidence(): number {
    if (this.source.indexOf('student-course-schedule') >= 0 ||
      (this.source.indexOf('"code":"00000"') >= 0 && this.source.indexOf('"courseName"') >= 0)) {
      return 90;
    }
    if (this.source.indexOf('classTime1') >= 0 || this.source.indexOf('classPlace1') >= 0) {
      return 80;
    }
    if (this.source.indexOf('"code":"A0422"') >= 0 || this.source.indexOf('"code":"A0230"') >= 0 ||
      this.source.indexOf('yhxt') >= 0) {
      return 60;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const features: string[] = [];
    if (this.source.indexOf('student-course-schedule') >= 0) {
      features.push('student-course-schedule');
    }
    if (this.source.indexOf('"code":"00000"') >= 0) {
      features.push('code.00000');
    }
    if (this.source.indexOf('classTime1') >= 0) {
      features.push('classTime1..40');
    }
    if (this.source.indexOf('classPlace1') >= 0) {
      features.push('classPlace1..40');
    }
    if (this.source.indexOf('staffName') >= 0) {
      features.push('staffName');
    }
    return features;
  }

  override nameForDiag(): string {
    return 'JwYethanParser';
  }
}

/** 取字符串字段并 trim（对应 Android 的 str(k)）。 */
function yethanStr(obj: Record<string, Object>, key: string): string {
  const value: Object | undefined = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  const content: string | null = jsonContent(value);
  return content !== null ? content.trim() : '';
}

/** 字符串转整数，失败返回 null。 */
function yethanInt(value: string): number | null {
  const trimmed: string = value.trim();
  if (!/^[+-]?[0-9]+$/.test(trimmed)) {
    return null;
  }
  const parsed: number = parseInt(trimmed, 10);
  return isNaN(parsed) ? null : parsed;
}

/** Kotlin 的 substringBefore(delimiter)。 */
function yethanBefore(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

/** Kotlin 的 substringAfter(delimiter)：没有分隔符时返回整串。 */
function yethanAfter(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(index + separator.length);
}

/** 是否含中日韩统一表意文字（对应 Kotlin 的 '一'..'鿿'）。 */
function yethanHasCjk(text: string): boolean {
  for (const ch of text) {
    const code: number = ch.charCodeAt(0);
    if (code >= 0x4E00 && code <= 0x9FFF) {
      return true;
    }
  }
  return false;
}

/**
 * 取出 object 里形如 classTime{N} / classPlace{N} 的数字槽位。
 * Android: o.keys.mapNotNull { Regex("""classTime([1-9]\d*)""").matchEntire(it)?.groupValues?.get(1)?.toIntOrNull() }
 */
function yethanSlots(obj: Record<string, Object>): number[] {
  const slots: number[] = [];
  const keys: string[] = Object.keys(obj);
  for (const key of keys) {
    const match: RegExpExecArray | null = regexEntire(key, new RegExp('classTime([1-9]\\d*)'));
    if (match === null) {
      continue;
    }
    const value: number | null = yethanInt(match[1]);
    if (value !== null && slots.indexOf(value) < 0) {
      slots.push(value);
    }
  }
  return slots;
}

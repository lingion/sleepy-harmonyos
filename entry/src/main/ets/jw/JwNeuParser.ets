import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import {
  asJsonArray, asJsonObject, jsonContent, jsonOptArray, parseJsonOrNull, adjustedRange, WeekPair
} from './JwParserSupport';
import { regexAll, regexFirst } from './JwExplicitScheduleBounds';

/**
 * 东北大学 (NEU) 强智新版教务 mobile JSON 解析器。
 *
 * 数据源: jwxt.neu.edu.cn mobile 接口
 *   /jwapp/sys/homeapp/api/home/student/getMyScheduleDetail.do
 * JSON 路径: x.datas.arrangedList[]
 * 字段集: {courseName, dayOfWeek, beginSection, endSection, weeksAndTeachers, titleDetail[], placeName}
 *   weeksAndTeachers: "周数串/老师[主讲]" 形式
 *   titleDetail[0]: 汇总字符串 (无 location 信息)
 *   titleDetail[1..]: "周数串 教室" 形式, 按空格 split 末段为 location
 *   实验课 ([实] 前缀): 教师取 titleDetail[1] 第二段, 地点取 placeName 首段
 *
 * 上游协议形态参考: CreamPig233/neu_wisedu2wakeup (无 license) extract_schedule.js
 * teacher 提取规则 (split "/", 取末段剥 [主讲]) 与 weeksAndTeachers 解析参考,
 * 代码自写, 仅复用字段映射。
 *
 * 单/双周: 线协议 JSON 的周次串自带单/双信息 ("1-16双周" / "1-16周(双)" /
 * "3-15周（单）"), 上游 CSV 导出才 replace(/[()]/g) 剥括号丢弃 — Sleepy 不丢,
 * 保留 type=1/2 并按 Sleepy 语义做端点修正 (单周奇数化/双周偶数化)。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwNeuParser.kt
 */

/** 一对 (周次串, 地点)。 */
export interface NeuEntry {
  weeks: string;
  room: string;
}

export class JwNeuParser extends JwParser {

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
    const datas: Record<string, Object> | null = asJsonObject(rootObject['datas'] as Object);
    if (datas === null) {
      return [];
    }
    const arranged: Object[] | null = jsonOptArray(datas, 'arrangedList');
    if (arranged === null) {
      return [];
    }
    const out: JwCourse[] = [];
    for (const element of arranged) {
      const obj: Record<string, Object> | null = asJsonObject(element);
      if (obj === null) {
        continue;
      }
      const name: string = neuStr(obj, 'courseName');
      if (name.length === 0) {
        continue;
      }
      const day: number | null = neuInt(obj, 'dayOfWeek');
      if (day === null) {
        continue;
      }
      const begin: number | null = neuInt(obj, 'beginSection');
      if (begin === null) {
        continue;
      }
      const endRaw: number | null = neuInt(obj, 'endSection');
      const end: number = endRaw !== null ? endRaw : begin;
      const weeksAndTeachers: string = neuStr(obj, 'weeksAndTeachers');
      const titleDetail: Object[] | null = jsonOptArray(obj, 'titleDetail');
      const cellDetail: Object[] | null = jsonOptArray(obj, 'cellDetail');
      const placeName: string = neuStr(obj, 'placeName');
      const isLab: boolean = name.startsWith('[实]');
      let entries: NeuEntry[] = [];
      if (isLab) {
        // 实验课的接口结构不同：脚本从 titleDetail[1] 取教师，
        // 从 placeName 取地点，并从 weeksAndTeachers 中剥出周次。
        entries = [neuExtractLabWeeksAndRoom(obj, weeksAndTeachers)];
      } else {
        // 普通课程每一条 titleDetail 明细都是独立的周次/地点安排。
        // 优先 cellDetail (BUAA byxt 形态), titleDetail (NEU 形态) 兜底。
        entries = this.extractWeeksAndRooms(titleDetail, weeksAndTeachers, cellDetail, placeName);
      }
      const cellTeacher: string = this.extractTeacherFromCellDetail(cellDetail);
      let teacher: string = '';
      if (isLab) {
        teacher = neuExtractLabTeacher(titleDetail);
      } else if (cellTeacher.length > 0) {
        teacher = cellTeacher;
      } else {
        teacher = this.extractTeacher(weeksAndTeachers);
      }
      for (const entry of entries) {
        if (entry.weeks.length === 0) {
          continue;
        }
        const parityResult: NeuParity = this.extractParity(entry.weeks);
        for (const week of this.parseWeeks(parityResult.cleaned)) {
          // Sleepy 语义: 单周(1)起点须奇数/双周(2)起点须偶数，
          // 同时避免单条周次在修正后出现倒挂区间。
          const adjusted: WeekPair =
            adjustedRange(week.first, week.last, parityResult.parity);
          out.push(createJwCourse(name, day, begin, end, adjusted.first, adjusted.last,
            parityResult.parity, entry.room, teacher));
        }
      }
    }
    return out;
  }

  /**
   * 从 "1-16周/王教授[主讲]" 提取 teacher: 取 "/" 末段, 剥 [主讲] 标记。
   */
  extractTeacher(s: string): string {
    if (s.trim().length === 0) {
      return '';
    }
    const parts: string[] = s.split('/');
    const partsTrimmed: string[] = [];
    for (const part of parts) {
      partsTrimmed.push(part.trim());
    }
    if (partsTrimmed.length === 0) {
      return '';
    }
    const last: string = partsTrimmed[partsTrimmed.length - 1];
    return last.split('[主讲]').join('').split('[主讲 ').join('').trim();
  }

  /**
   * 优先按 cellDetail 形态取 `教师[周次]` / `地点行` 对；
   * cellDetail 缺失/不含周次时回退 NEU titleDetail[1..] 的"周数串 教室"形态。
   */
  extractWeeksAndRooms(titleDetail: Object[] | null, weeksAndTeachers: string,
                        cellDetail: Object[] | null, placeName: string): NeuEntry[] {
    const byCell: NeuEntry[] = neuExtractCellDetailPairs(cellDetail);
    if (byCell.length > 0) {
      return byCell;
    }
    const details: NeuEntry[] = [];
    if (titleDetail !== null) {
      for (let i = 1; i < titleDetail.length; i++) {
        const s: string = neuContent(titleDetail[i]);
        if (s.length === 0 || !neuIsDigit(s.substring(0, 1))) {
          continue;
        }
        const parts: string[] = [];
        for (const raw of s.split(' ')) {
          if (raw.length > 0) {
            parts.push(raw);
          }
        }
        if (parts.length >= 2) {
          const weeks: string = parts[0].trim();
          const rawRoom: string = parts[parts.length - 1].trim();
          const room: string = rawRoom.endsWith('校区') ? '待定' : rawRoom;
          details.push({ weeks: weeks, room: room });
        } else {
          details.push({ weeks: parts[0].trim(), room: '' });
        }
      }
    }
    if (details.length > 0) {
      return details;
    }
    const fallbackWeeks: string = neuFirstSegment(weeksAndTeachers);
    if (fallbackWeeks.length > 0) {
      const entry: NeuEntry = { weeks: fallbackWeeks, room: '' };
      return [entry];
    }
    // cellDetail/titleDetail/weeksAndTeachers 全空 → placeName 兜底 (整学期 1-16 周)
    if (placeName.trim().length > 0) {
      const entry: NeuEntry = { weeks: '1-16周', room: placeName };
      return [entry];
    }
    return [];
  }

  /** 从 cellDetail 取首位教师名。 */
  extractTeacherFromCellDetail(cellDetail: Object[] | null): string {
    if (cellDetail === null || cellDetail.length === 0) {
      return '';
    }
    for (const element of cellDetail) {
      const obj: Record<string, Object> | null = asJsonObject(element);
      if (obj === null) {
        continue;
      }
      const text: string = neuStr(obj, 'text');
      const match: RegExpExecArray | null = regexFirst(text, NEU_TEACHER_WEEK_PATTERN);
      if (match === null) {
        continue;
      }
      return match[1].trim();
    }
    return '';
  }

  /**
   * 提取单/双周限定并剥净: 返回 (parity, 已剥限定词与括号的串)。
   */
  extractParity(s: string): NeuParity {
    let parity: number = 0;
    if (s.indexOf('单') >= 0) {
      parity = 1;
    } else if (s.indexOf('双') >= 0) {
      parity = 2;
    }
    const clean: string = s.split('（').join('(').split('）').join(')')
      .split('(单)').join('').split('(双)').join('');
    const result: NeuParity = { parity: parity, cleaned: clean };
    return result;
  }

  /** 解析周次串 (已剥单/双标记与括号): "1-16周" / "2,4,6,8"。 */
  parseWeeks(s: string): NeuWeek[] {
    if (s.trim().length === 0) {
      return [];
    }
    let clean: string = s.split('周').join('').split('单周').join('').split('双周').join('')
      .split('单').join('').split('双').join('').trim();
    if (clean.length === 0) {
      return [];
    }
    const out: NeuWeek[] = [];
    for (const raw of clean.split(new RegExp('[,，、]'))) {
      const seg: string = raw.trim();
      if (seg.length === 0) {
        continue;
      }
      if (seg.indexOf('-') >= 0) {
        // Kotlin 的 split("-", limit = 2) 只切一刀, 余下的整段留在第二段里;
        // JavaScript 的 split('-') 会切多刀, 第二段因此可能意外解析成合法数字。
        // 这里按 Kotlin 的 limit=2 语义手工切: 第一刀之后的全部内容归第二段。
        const cut: number = seg.indexOf('-');
        const a: number | null = neuParseInt(seg.substring(0, cut).trim());
        if (a === null) {
          continue;
        }
        const rest: string = seg.substring(cut + 1).trim();
        const b: number | null = rest.length > 0 ? neuParseInt(rest) : null;
        const week: NeuWeek = { first: a, last: b !== null ? b : a };
        out.push(week);
      } else {
        const v: number | null = neuParseInt(seg);
        if (v === null) {
          continue;
        }
        const week: NeuWeek = { first: v, last: v };
        out.push(week);
      }
    }
    return out;
  }

  override confidence(): number {
    if (this.source.trim().length === 0) {
      return 0;
    }
    try {
      const root: Object | null = parseJsonOrNull(this.source);
      if (root === null) {
        return 0;
      }
      const rootObject: Record<string, Object> | null = asJsonObject(root);
      if (rootObject === null) {
        return 0;
      }
      const datas: Record<string, Object> | null = asJsonObject(rootObject['datas'] as Object);
      if (datas === null) {
        return 0;
      }
      return asJsonArray(datas['arrangedList'] as Object) !== null ? 90 : 0;
    } catch (error) {
      return 0;
    }
  }

  override matchedFeatures(): string[] {
    const out: string[] = [];
    try {
      const root: Object | null = parseJsonOrNull(this.source);
      if (root !== null) {
        const rootObject: Record<string, Object> | null = asJsonObject(root);
        if (rootObject !== null) {
          const datas: Record<string, Object> | null = asJsonObject(rootObject['datas'] as Object);
          if (datas !== null && asJsonArray(datas['arrangedList'] as Object) !== null) {
            out.push('arrangedList');
          }
        }
      }
    } catch (error) {
      return out;
    }
    return out;
  }

  override nameForDiag(): string {
    return 'JwNeuParser';
  }
}

/** 一段周次区间。 */
export interface NeuWeek {
  first: number;
  last: number;
}

/** 单/双周限定。 */
export interface NeuParity {
  parity: number;
  cleaned: string;
}

/** `教师[周次]` 形态（Android Regex("""([^\[\]]+)\[(\d[^\]]*?周?)\]""")）。 */
const NEU_TEACHER_WEEK_PATTERN: RegExp = new RegExp('([^\\[\\]]+)\\[(\\d[^\\]]*?周?)\\]');

/** 对应 Android 的 JsonObject.str(key)：取字符串值并 trim。 */
function neuStr(obj: Record<string, Object>, key: string): string {
  const value: Object | undefined = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  const content: string | null = jsonContent(value);
  return content !== null ? content.trim() : '';
}

/** 对应 Android 的 str(k).toIntOrNull()。 */
function neuInt(obj: Record<string, Object>, key: string): number | null {
  return neuParseInt(neuStr(obj, key));
}

/** 字符串转整数, 失败返回 null（对应 Kotlin toIntOrNull）。 */
function neuParseInt(value: string): number | null {
  const trimmed: string = value.trim();
  if (!/^[+-]?[0-9]+$/.test(trimmed)) {
    return null;
  }
  const parsed: number = parseInt(trimmed, 10);
  return isNaN(parsed) ? null : parsed;
}

/** JSON 值的字符串内容（对应 kotlinx 的 contentOrNull）。 */
function neuContent(value: Object): string {
  const content: string | null = jsonContent(value);
  return content !== null ? content.trim() : '';
}

/** 是不是数字字符（对应 Kotlin Char.isDigit）。 */
function neuIsDigit(ch: string): boolean {
  if (ch.length === 0) {
    return false;
  }
  const code: number = ch.charCodeAt(0);
  // ASCII 数字。
  if (code >= 48 && code <= 57) {
    return true;
  }
  // Kotlin 的 Char.isDigit 覆盖 Unicode 十进制数字 (Nd), 含全角数字。
  if (code >= 0xFF10 && code <= 0xFF19) {
    return true;
  }
  return false;
}

/** 取 "/" 分割后的首段并 trim（对应 Kotlin split("/").firstOrNull()?.trim()）。 */
function neuFirstSegment(text: string): string {
  const parts: string[] = text.split('/');
  if (parts.length === 0) {
    return '';
  }
  return parts[0].trim();
}

/**
 * 从 cellDetail 提取 (周次, 地点) 配对 — BUAA byxt 形态。
 */
function neuExtractCellDetailPairs(cellDetail: Object[] | null): NeuEntry[] {
  if (cellDetail === null || cellDetail.length === 0) {
    return [];
  }
  const texts: string[] = [];
  for (const element of cellDetail) {
    const obj: Record<string, Object> | null = asJsonObject(element);
    if (obj === null) {
      continue;
    }
    const text: string = neuStr(obj, 'text');
    if (text.length > 0) {
      texts.push(text);
    }
  }
  // 第一趟: 收集全部周次对 (教师[周次] 可能同一行多对)
  const out: NeuEntry[] = [];
  for (const text of texts) {
    for (const match of regexAll(text, NEU_TEACHER_WEEK_PATTERN)) {
      const weeks: string = match[2].trim();
      let hasDigit: boolean = false;
      for (const ch of weeks) {
        if (neuIsDigit(ch)) {
          hasDigit = true;
          break;
        }
      }
      if (hasDigit) {
        out.push({ weeks: weeks, room: '' });
      }
    }
  }
  if (out.length === 0) {
    return [];
  }
  // 第二趟: 地点 = 第一条不含周次方括号的文本
  let room: string = '';
  for (const text of texts) {
    if (regexFirst(text, NEU_TEACHER_WEEK_PATTERN) === null) {
      room = text;
      break;
    }
  }
  const result: NeuEntry[] = [];
  for (const entry of out) {
    result.push({ weeks: entry.weeks, room: room });
  }
  return result;
}

/** 实验课的教师规则：titleDetail[1] 的第二个空白字段。 */
function neuExtractLabTeacher(titleDetail: Object[] | null): string {
  if (titleDetail === null || titleDetail.length < 2) {
    return '';
  }
  const detail: string = neuContent(titleDetail[1]);
  const parts: string[] = detail.split(new RegExp('\\s+')).filter((p: string): boolean => p.length > 0);
  if (parts.length < 2) {
    return '';
  }
  return parts[1];
}

/** 实验课：weeksAndTeachers 取 '[' 前内容，地点取 placeName 的首段。 */
function neuExtractLabWeeksAndRoom(obj: Record<string, Object>,
                                   weeksAndTeachers: string): NeuEntry {
  const rawPlace: string = neuStr(obj, 'placeName');
  const placeParts: string[] = rawPlace.split(new RegExp('\\s+'))
    .filter((p: string): boolean => p.length > 0);
  const place: string = placeParts.length > 0 ? placeParts[0] : '';
  const room: string = place.endsWith(')') ? '暂未安排教室' : place;
  const weeks: string = neuBefore(weeksAndTeachers, '[').trim();
  const entry: NeuEntry = { weeks: weeks, room: room };
  return entry;
}

/** Kotlin 的 substringBefore(delimiter)。 */
function neuBefore(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

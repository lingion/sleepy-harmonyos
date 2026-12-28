/**
 * sleepy-v1 原生格式解析器 — 移植自 Android
 *   app/src/main/java/com/lingion/sleepy/data/parser/SleepyNativeParser.kt (563L)
 *   app/src/main/java/com/lingion/sleepy/data/parser/SleepyNativeFormat.kt
 * 格式规范见 lingion/sleepy 仓库的 docs/sleepy-v1.md。
 *
 * 三态处置: 空=默认(不上报) · 形状合法但越界=钳制+上报 · 形状非法=整行丢弃+上报。
 * 上报双通道: droppedLines(行级) + warnings(表级)。
 * groupId 分区: 非空 token 按分区; 空 token 按归一化课名;
 * 生成的最终 groupId 由 groupIdsAuthoritative=true 声明权威, 落库绕过再分配(§3.4 契约一)。
 */

import { CourseEntity, encodeSelectedWeeks } from '../model/ScheduleData';
import { parserText } from './ParserText';
import { nameUuidV3 } from './NameUuid';
import { crc32Hex, colorFromToken, sleepyUnescape, AUTO_COLOR, ND_PRESET } from './SleepyNativeExporter';

// ─── 解析产物 ────────────────────────────────────────────────────────────────

/** P 区块解析产物: sourceId = 导出时的 period_tables.id(恢复共享关系的键) */
export class ParsedPeriodTable {
  sourceId: number = 0;
  name: string = '';
  nodesPerDay: number = 12;
  timeJson: string = '';

  constructor(sourceId: number, name: string, nodesPerDay: number, timeJson: string) {
    this.sourceId = sourceId;
    this.name = name;
    this.nodesPerDay = nodesPerDay;
    this.timeJson = timeJson;
  }
}

/** 课前时段允许的最小节号, 与 Android MIN_EDGE_NODE 一致 */
const MIN_EDGE_NODE: number = -30;

/** 课表级字段, 用来标出来源没有写明、由解析器补上占位值的那些 (对齐 Android TableField) */
export enum TableField {
  NAME = 'NAME',
  START_DATE = 'START_DATE',
  MAX_WEEK = 'MAX_WEEK'
}

/** sleepy-v1 解析结果 */
export class NativeParseResult {
  tableName: string = '';
  startDate: string = '';
  courses: CourseEntity[] = [];
  /** 作息 JSON(稀疏语义: 只写声明过的节) */
  timeJson: string = '';
  /** timeJson 覆盖的最大节次; 无 → 0 */
  nodesPerDay: number = 0;
  /** 输入里非空但没解析成功的行(前 40 字符) */
  droppedLines: string[] = [];
  /** 表级提示 */
  warnings: string[] = [];
  /** 来源没有写明的课表级字段, 覆盖课表时沿用原值 */
  undeclared: TableField[] = [];
  /** 总周数由解析端声明; 0 = 旧路径未声明 */
  maxWeek: number = 0;
  /** groupId 已由解析端权威生成, 落库必须绕过再分配 */
  groupIdsAuthoritative: boolean = false;
  /** sleepy-v1 P 区块解析出的独立时间节次表 */
  periodTable: ParsedPeriodTable | null = null;
  importSourceJson: string = '';
  comboScheduleJson: string = '';
  jwSchoolSourceJson: string = '';
}

/** 周次规格: start / end / type(0=每周 1=单周 2=双周 3=定) */
export class WeekSpec {
  start: number = 0;
  end: number = 0;
  type: number = 0;

  selected: Set<number> | null = null;

  constructor(start: number, end: number, type: number, selected: Set<number> | null = null) {
    this.start = start;
    this.end = end;
    this.type = type;
    this.selected = selected;
  }
}

/** 逗号分隔的单周或区间, 展开为升序去重周号; 无有效周返回 null。 */
function explicitWeekList(body: string): Set<number> | null {
  const weeks: Set<number> = new Set<number>();
  for (const part of body.split(/[,，、]/)) {
    const values: string[] = part.split('-');
    if (values.length === 0) {
      return null;
    }
    const lo: number | null = parseIntOrNull(values[0]);
    const hi: number | null = parseIntOrNull(values[values.length - 1]);
    if (lo === null || hi === null) {
      return null;
    }
    const left: number = Math.max(Math.min(lo, hi), 1);
    const right: number = Math.min(Math.max(lo, hi), 300);
    for (let week: number = left; week <= right; week++) {
      weeks.add(week);
    }
  }
  return weeks.size > 0 ? weeks : null;
}

/** P 行表级信息(名/源 id/节数) */
class PeriodHeaderInfo {
  name: string = '';
  sourceId: number = 0;
  nodesPerDay: number = 12;

  constructor(name: string, sourceId: number, nodesPerDay: number) {
    this.name = name;
    this.sourceId = sourceId;
    this.nodesPerDay = nodesPerDay;
  }
}

/** 节次时间对 */
class TimePair {
  start: string = '';
  end: string = '';

  constructor(start: string, end: string) {
    this.start = start;
    this.end = end;
  }
}

// ─── 格式层纯函数 (对齐 Android SleepyNativeFormat) ─────────────────────────

/** magic 必须位于前 32 个非空行之一(微信长转发头) */
const MAGIC_WINDOW: number = 32;

/** 代码围栏行: 三个以上反引号, 后面最多一个语言名 */
const CODE_FENCE_REGEX: RegExp = new RegExp('^`{3,}\\s*[^\\s`|]*$');

/**
 * 行首锚定: ≤4 字符引用/空白前缀 + 1-2 个井号(半/全角) + sleepy + 可选拼缝 + v + 数字。
 * 整模式大小写不敏感(#SLEEPY-V1 命中且版本=1)。
 */
const MAGIC_REGEX: RegExp = new RegExp('^[>\\s]{0,4}[#＃]{1,2}\\s*sleepy[\\s\\-_－]*v(\\d+)', 'i');

/** 识别 sleepy-v* 家族。返回版本号(1=本格式), 未命中 -1。 */
export function detectVersion(trimmed: string): number {
  const rawLines: string[] = trimmed.split('\n');
  let seen: number = 0;
  for (const rawLine of rawLines) {
    const line: string = rawLine.replace(/\r$/, '');
    if (line.trim().length === 0) {
      continue;
    }
    seen++;
    if (seen > MAGIC_WINDOW) {
      return -1;
    }
    const t: string = line.trim();
    const m: RegExpExecArray | null = MAGIC_REGEX.exec(t);
    if (m === null) {
      continue;
    }
    const parsed: number = parseInt(m[1], 10);
    return isNaN(parsed) ? -1 : parsed;
  }
  return -1;
}

/** `H:mm` / `HH:mm` / 全角冒号 → "HH:mm"; 越界/非法 → null */
export function parseClock(s: string): string | null {
  const t: string = s.trim().replace(/：/g, ':');
  const m: RegExpExecArray | null = new RegExp('^(\\d{1,2}):(\\d{2})$').exec(t);
  if (m === null) {
    return null;
  }
  const h: number = parseInt(m[1], 10);
  const min: number = parseInt(m[2], 10);
  if (isNaN(h) || isNaN(min) || h < 0 || h > 23 || min < 0 || min > 59) {
    return null;
  }
  return fmtTime(h, min);
}

/** `HH:mm` 格式化(补零) */
export function fmtTime(hour: number, minute: number): string {
  return `${hour < 10 ? '0' + hour.toString() : hour.toString()}:${minute < 10 ? '0' + minute.toString() : minute.toString()}`;
}

/**
 * `YYYY-MM-DD`(/ . 或紧凑) → 归一到所在周一的 `YYYY-MM-DD`; 非法 → null。
 * 本函数不做真实日历校验(月份 13 日等一律按数学规则归一), 对齐 Kotlin 的
 * `LocalDate.of` 抛异常后返回 null 的行为需在调用方区分——这里用宽松解析,
 * 因为 Android 端对非法日期会走 runCatching 返回 null, 这里同样返回 null。
 */
export function parseDate(s: string): string | null {
  const t: string = s.trim();
  const m: RegExpExecArray | null = new RegExp('^(\\d{4})[-/.]?(\\d{1,2})[-/.]?(\\d{1,2})$').exec(t);
  if (m === null) {
    return null;
  }
  const y: number = parseInt(m[1], 10);
  const mo: number = parseInt(m[2], 10);
  const d: number = parseInt(m[3], 10);
  if (isNaN(y) || isNaN(mo) || isNaN(d) || mo < 1 || mo > 12 || d < 1 || d > 31) {
    return null;
  }
  const date: Date = new Date(y, mo - 1, d);
  if (date.getFullYear() !== y || date.getMonth() !== mo - 1 || date.getDate() !== d) {
    return null;
  }
  return mondayOf(date);
}

/** 取所在周的周一, 输出 `YYYY-MM-DD` */
export function mondayOf(date: Date): string {
  const dow: number = date.getDay();   // 0=周日
  const diff: number = dow === 0 ? -6 : 1 - dow;
  const monday: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate() + diff);
  const mo: string = (monday.getMonth() + 1) < 10 ? '0' + (monday.getMonth() + 1).toString() : (monday.getMonth() + 1).toString();
  const day: string = monday.getDate() < 10 ? '0' + monday.getDate().toString() : monday.getDate().toString();
  return `${monday.getFullYear()}-${mo}-${day}`;
}

/** 今天所在周的周一, `YYYY-MM-DD` */
export function todayMonday(): string {
  return mondayOf(new Date());
}

/** `S` / `S-E` → (startNode, endNode); 连接号也接受 U+2013; 形状非法 → null */
export function parseNodeSpan(s: string): [number, number] | null {
  const m: RegExpExecArray | null = new RegExp('^(-?\\d+)\\s*(?:[-\u2013]\\s*(-?\\d+))?$').exec(s.trim());
  if (m === null) {
    return null;
  }
  const a: number = parseInt(m[1], 10);
  return [a, m[2] === undefined ? a : parseInt(m[2], 10)];
}

/** 周次五形态 + 容忍后缀 → WeekSpec; 形状非法 → null。反写区间 (E<S) 交调用方钳制。 */
export function parseWeekSpec(s: string): WeekSpec | null {
  const t: string = s.trim();
  if (t.length === 0) {
    return null;
  }
  const explicitMatch: RegExpExecArray | null =
    new RegExp('^([0-9]+(?:-[0-9]+)?(?:[,，、][0-9]+(?:-[0-9]+)?)+)定$').exec(t);
  if (explicitMatch !== null) {
    const selected: Set<number> | null = explicitWeekList(explicitMatch[1]);
    if (selected === null) {
      return null;
    }
    const values: number[] = Array.from(selected).sort((a: number, b: number): number => a - b);
    return new WeekSpec(values[0], values[values.length - 1], 3, selected);
  }
  // 未知后缀判定: 形如 数字+区间+单字符后缀但后缀不在词表 → null(形状非法, 上报)
  const m: RegExpExecArray | null =
    new RegExp('^(\\d+)(?:([-~–—〜至])(\\d+))?(单|單|双|雙|定|散|奇|偶|o|odd|e|even)?$').exec(t);
  if (m === null) {
    return null;
  }
  const start: number = parseInt(m[1], 10);
  if (isNaN(start)) {
    return null;
  }
  const hasRange: boolean = m[3] !== undefined;
  const end: number = hasRange ? parseInt(m[3], 10) : start;
  if (isNaN(end)) {
    return null;
  }
  const suffix: string = m[4] === undefined ? '' : m[4];
  let type: number = 0;
  if (suffix.length === 0) {
    // 裸单数字=只上这周; 区间无后缀=每周
    type = hasRange ? 0 : 3;
  } else if (suffix === '单' || suffix === '單' || suffix === '奇' || suffix === 'o' || suffix === 'odd') {
    type = 1;
  } else if (suffix === '双' || suffix === '雙' || suffix === '偶' || suffix === 'e' || suffix === 'even') {
    type = 2;
  } else if (suffix === '定' || suffix === '散') {
    type = 3;
  } else {
    return null;
  }
  return new WeekSpec(start, end, type);
}

/** 星期名 → 1..7 */
const DAY_NAMES: Map<string, number> = new Map<string, number>([
  ['一', 1], ['二', 2], ['三', 3], ['四', 4],
  ['五', 5], ['六', 6], ['日', 7], ['天', 7]
]);

/**
 * `1..7` / `周X` / `星期X` / `礼拜X` / 裸`三`; 非法形状 → null。
 * 越界单数字(0/8/9)交调用方钳制。
 */
export function parseDay(s: string): number | null {
  const t: string = s.trim();
  if (t.length === 0) {
    return null;
  }
  // §2 文法 day = DIGIT{1}|周X…: 形状层只认单数字, 多位(13/2026)属形状非法
  if (t.length === 1 && t >= '0' && t <= '9') {
    return t.charCodeAt(0) - 48;
  }
  let stripped: string = t;
  if (stripped.startsWith('礼拜')) {
    stripped = stripped.substring(2);
  } else if (stripped.startsWith('星期')) {
    stripped = stripped.substring(2);
  } else if (stripped.startsWith('周')) {
    stripped = stripped.substring(1);
  }
  const named: number | undefined = DAY_NAMES.get(stripped);
  if (named !== undefined) {
    return named;
  }
  // 周X/星期X 后跟单数字 (§2: ...|"天"|DIGIT{1})
  if (stripped.length === 1 && stripped >= '0' && stripped <= '9') {
    return stripped.charCodeAt(0) - 48;
  }
  return null;
}

// ─── 反斜杠感知的竖线切分 ────────────────────────────────────────────────────

/** 反斜杠感知的竖线切分: `\|` 不是分隔符 */
export function splitRespectingEscape(body: string): string[] {
  const cols: string[] = [];
  let sb: string = '';
  let i: number = 0;
  while (i < body.length) {
    const c: string = body.charAt(i);
    if (c === '\\' && i + 1 < body.length) {
      sb += c;
      sb += body.charAt(i + 1);
      i += 2;
    } else if (c === '|') {
      cols.push(sb);
      sb = '';
      i++;
    } else {
      sb += c;
      i++;
    }
  }
  cols.push(sb);
  return cols;
}

function unescapeCol(col: string | undefined): string {
  if (col === undefined) {
    return '';
  }
  return sleepyUnescape(col.trim());
}

function shorten(line: string): string {
  return line.length <= 40 ? line : line.substring(0, 40);
}

function isMagicLine(line: string): boolean {
  return detectVersion(line) >= 1;
}

/** 已入库行发生过钳制 → 整行原文入 dropped(§7.3) */
function markClamped(line: string, dropped: string[]): void {
  dropped.push(shorten(line));
}

/**
 * 钳制字段值; 越界 → 钳制 + 警告。
 * raw 为 null → 返回 default(不警告)。
 */
function clampField(raw: number | null, def: number | null, lo: number, hi: number,
  label: string, warnings: string[]): number | null {
  if (raw === null) {
    return def;
  }
  if (raw < lo) {
    warnings.push(parserText('parse_warn_too_low', label, raw, lo));
    return lo;
  }
  if (raw > hi) {
    warnings.push(parserText('parse_warn_too_high', label, raw, hi));
    return hi;
  }
  return raw;
}

// ─── 主解析入口 ──────────────────────────────────────────────────────────────

/**
 * 两遍解析: 先扫 T 行(表级), 再解析其余行。
 *
 * @param trimmed 已 trim 的输入文本
 * @param defaultTableId 落库时的默认课表 id
 * @param defaultColor 默认课程色
 * @param sourceText 原文(未 trim), 用于 chk 校验与来源字段的忠实还原
 */
export function parseNative(
  trimmed: string,
  defaultTableId: number,
  defaultColor: string,
  sourceText: string = trimmed
): NativeParseResult {
  const lines: string[] = splitLines(trimmed);
  const originalLines: string[] = splitLines(sourceText);
  const dropped: string[] = [];
  const warnings: string[] = [];

  // ---- pass 1: T 行 ----
  let tSeen: boolean = false;
  let tableName: string = '';
  let startDateStr: string = '';
  let maxWeekRaw: number | null = null;
  let nodesPerDayRaw: number | null = null;
  let declaredCount: number | null = null;
  let importSourceJson: string = '';
  let jwSchoolSourceJson: string = '';
  let bodyStart: number = 0;
  let foundMagic: boolean = false;

  for (let idx: number = 0; idx < lines.length; idx++) {
    const line: string = lines[idx].trim();
    if (line.length === 0) {
      continue;
    }
    if (!foundMagic) {
      if (isMagicLine(line)) {
        foundMagic = true;
        bodyStart = idx + 1;
      }
      continue;
    }
    if (!tSeen && line.toUpperCase().startsWith('T') && !line.toUpperCase().startsWith('ND')) {
      // 显式记录已被 pass1 消化; pass2 走到同前缀时按"二次 T"语义入 dropped
      tSeen = true;
      const cols: string[] = splitRespectingEscape(line.substring(1));
      tableName = unescapeCol(cols[0]);
      startDateStr = cols.length > 1 ? cols[1].trim() : '';
      maxWeekRaw = cols.length > 2 ? parseIntOrNull(cols[2]) : null;
      nodesPerDayRaw = cols.length > 3 ? parseIntOrNull(cols[3]) : null;
      // 扩展键区: key=value
      const originalCols: string[] = splitRespectingEscape(
        originalLines.length > idx ? originalLines[idx].trim().substring(1) : '');
      for (let column: number = 4; column < cols.length; column++) {
        const kv: string = cols[column];
        const eq: number = kv.indexOf('=');
        if (eq > 0) {
          const k: string = kv.substring(0, eq).trim();
          const v: string = kv.substring(eq + 1).trim();
          if (k === 'n') {
            declaredCount = parseIntOrNull(v);
          }
          if (k === 'source') {
            // Do not apply forgiving course-text normalization to provenance.
            const originalKv: string = originalCols.length > column ? originalCols[column] : kv;
            importSourceJson = unescapeCol(originalKv.substring(originalKv.indexOf('=') + 1));
          }
          if (k === 'jw') {
            const originalKv: string = originalCols.length > column ? originalCols[column] : kv;
            jwSchoolSourceJson = unescapeCol(originalKv.substring(originalKv.indexOf('=') + 1));
          }
          // 未知键静默忽略(v2 契约)
        }
      }
    }
  }
  if (!foundMagic) {
    throw new Error('内部错误: sleepy-v1 解析器被无 magic 文本调用');
  }

  // ---- 表级默认与钳制(§3.5) ----
  let startDate: string = '';
  const undeclared: TableField[] = [];
  if (tableName.trim().length === 0) { undeclared.push(TableField.NAME); }
  if (maxWeekRaw === null) { undeclared.push(TableField.MAX_WEEK); }
  if (startDateStr.length === 0) {
    undeclared.push(TableField.START_DATE);
    startDate = todayMonday();
  } else {
    const parsedDate: string | null = parseDate(startDateStr);
    if (parsedDate === null) {
      undeclared.push(TableField.START_DATE);
      warnings.push(parserText('parse_warn_start_date', startDateStr));
      startDate = todayMonday();
    } else {
      startDate = parsedDate;
    }
  }
  const maxWeekClamped: number | null = clampField(maxWeekRaw, 20, 1, 60, parserText('edit_table_max_week'), warnings);
  const declaredNodes: number | null = clampField(nodesPerDayRaw, null, 1, 30, parserText('parse_label_nodes_per_day'), warnings);

  // ---- pass 2: 正文行 ----
  const courses: CourseEntity[] = [];
  const tokenByIndex: Map<number, string> = new Map<number, string>();
  const nodeTimes: Map<number, TimePair> = new Map<number, TimePair>();
  const ndApplied: Set<number> = new Set<number>();
  let ndSeen: boolean = false;
  // issue#40: P 区块解析态
  let pdSeen: boolean = false;
  const periodHeaders: PeriodHeaderInfo[] = [];
  const periodNodeTimes: Map<number, TimePair> = new Map<number, TimePair>();
  const seenExactLines: Set<string> = new Set<string>();
  let seenCourseLines: boolean = false;
  let secondTableHeader: boolean = false;
  let tableRowConsumed: boolean = false;
  // 课前节号(<=0)只有在文件里声明了对应时间行时才保留, 否则仍按原规则钳到第 1 节
  const edgeNodes: Set<number> = declaredEdgeNodes(lines.slice(bodyStart));
  let chkLine: string = '';

  for (let rawIdx: number = bodyStart; rawIdx < lines.length; rawIdx++) {
    const line: string = lines[rawIdx].trim();
    if (line.length === 0) {
      continue;
    }
    if (line.startsWith('#')) {
      // 注释行(非 magic)忽略 — 但 magic 行恰好以 # 开头, 必须先判定
      if (isMagicLine(line)) {
        dropped.push(shorten(line));
        secondTableHeader = true;
      }
      continue;
    }
    if (isMagicLine(line)) {
      // 二次 magic: 不硬拒, 整行上报 + warning(§6.3-P)
      dropped.push(shorten(line));
      secondTableHeader = true;
      continue;
    }
    if (CODE_FENCE_REGEX.test(line)) {
      continue;
    }
    if (seenExactLines.has(line)) {
      dropped.push(shorten(line));
      continue;   // 字节级重复(§7.9)
    }
    const prefix: string = line.substring(0, 1).toUpperCase();

    if (prefix === 'T') {
      // 首次 T 行已被 pass 1 消化, 这里跳过它; 二次 T 行入 dropped 并提示
      if (tSeen && !tableRowConsumed) {
        tableRowConsumed = true;
        continue;
      }
      dropped.push(shorten(line));
      secondTableHeader = true;
    } else if (prefix === 'Z') {
      // z|chk=crc32:xxxxxxxx — 记录, 结束时校验
      chkLine = line;
    } else if (prefix === 'N') {
      if (line.length >= 2 && (line.charAt(1) === 'd' || line.charAt(1) === 'D')) {
        ndSeen = true;
      } else {
        seenExactLines.add(line);
        parseNodeLine(line, nodeTimes, dropped);
      }
    } else if (prefix === 'P') {
      // issue#40 §6: 独立时间节次表区块 — P(头) / Pd(预设) / Pn(逐节)。
      if (line.length >= 2 && (line.charAt(1) === 'd' || line.charAt(1) === 'D')) {
        pdSeen = true;
      } else if (line.length >= 3 && (line.charAt(1) === 'n' || line.charAt(1) === 'N')
        && line.charAt(2) !== '|' && line.charAt(2) !== '\\') {
        parsePeriodNodeLine(line.substring(2), periodNodeTimes, dropped);
      } else if (line.includes('|')) {
        parsePeriodHeader(line, periodHeaders, dropped, warnings);
      } else {
        // 裸 P / Pd 变体残缺 — 上报不硬拒
        dropped.push(shorten(line));
      }
    } else if (prefix === 'C') {
      seenCourseLines = true;
      seenExactLines.add(line);
      parseCourseLine(line, defaultTableId, defaultColor, courses, tokenByIndex, dropped, warnings, edgeNodes);
    } else {
      // 未知行类型(v2 信号)或无前缀垃圾 → dropped(诚实上报)
      dropped.push(shorten(line));
    }
  }

  // Nd 展开(§5: 冻结 12 节常量)
  if (ndSeen) {
    for (let i: number = 0; i < ND_PRESET.length; i++) {
      const node: number = i + 1;
      if (!nodeTimes.has(node) && !ndApplied.has(node)) {
        const pair: string[] = ND_PRESET[i].split('-');
        nodeTimes.set(node, new TimePair(pair[0], pair[1]));
      }
    }
  }

  // issue#40: Pd 展开(同 ND_PRESET 常量) + periodTable 组装
  if (pdSeen && periodHeaders.length > 0) {
    for (let i: number = 0; i < ND_PRESET.length; i++) {
      const node: number = i + 1;
      if (!periodNodeTimes.has(node)) {
        const pair: string[] = ND_PRESET[i].split('-');
        periodNodeTimes.set(node, new TimePair(pair[0], pair[1]));
      }
    }
  }
  let periodTable: ParsedPeriodTable | null = null;
  if (periodHeaders.length > 0 && periodNodeTimes.size > 0) {
    const h: PeriodHeaderInfo = periodHeaders[0];
    periodTable = new ParsedPeriodTable(h.sourceId, h.name, h.nodesPerDay, serializeNodes(periodNodeTimes));
  }

  // chk 校验(§6.3-Q: 警告不硬拒)
  if (chkLine.length > 0) {
    const m: RegExpExecArray | null =
      new RegExp('chk=([a-z0-9]+):([0-9a-fA-F]{8})').exec(chkLine);
    if (m !== null) {
      const algo: string = m[1];
      if (algo === 'crc32') {
        // 校验范围 = magic 行(含)至 z 行(不含)的全部字节
        let zIdx: number = -1;
        for (let i: number = 0; i < lines.length; i++) {
          if (lines[i].trim() === chkLine) {
            zIdx = i;
            break;
          }
        }
        if (zIdx > bodyStart - 1) {
          // 完整性针对导出原文字节，不针对宽容解析时归一化的课程文本。
          const bodyToChk: string = originalLines.slice(0, zIdx).join('\n');
          const actual: string = crc32Hex(bodyToChk);
          if (actual.toLowerCase() !== m[2].toLowerCase()) {
            warnings.push(parserText('parse_warn_checksum'));
          }
        }
      } else {
        warnings.push(parserText('parse_warn_checksum_unknown', algo));
      }
    }
  }

  // n= 计数核对(§8.3: 警告不硬拒)
  if (declaredCount !== null && declaredCount !== courses.length) {
    warnings.push(parserText('parse_warn_course_count', declaredCount, courses.length));
  }
  if (secondTableHeader) {
    warnings.push(parserText('parse_warn_second_header'));
  }

  // nodesPerDay = max(声明, 课程到达)(§5 优先级)
  let courseReach: number = 0;
  for (const c of courses) {
    const reach: number = c.startNode + c.step - 1;
    if (reach > courseReach) {
      courseReach = reach;
    }
  }
  let nodesPerDay: number = declaredNodes !== null ? declaredNodes : Math.max(12, maxNodeOf(nodeTimes));
  if (declaredNodes === null && nodeTimes.size === 0 && courses.length > 0) {
    nodesPerDay = Math.max(12, courseReach);
  }
  if (courseReach > nodesPerDay) {
    nodesPerDay = courseReach;
    warnings.push(parserText('parse_warn_nodes_extended', courseReach));
  }

  // timeJson 序列化(稀疏语义: 只写声明过的节)
  const timeJson: string = nodeTimes.size === 0 ? '' : serializeNodes(nodeTimes);

  // ---- groupId 分区(§3.4) ----
  assignFinalGroupIds(courses, tableName, tokenByIndex);

  // ---- 空表/全丢二分(§7.8) ----
  // 仅在 C 前缀行存在但全部被丢时失败; 0 行 C 前缀 = 空表成功
  if (seenCourseLines && courses.length === 0) {
    const head: string = dropped.slice(0, 3).join(' / ');
    throw new Error(parserText('parse_err_all_dropped', dropped.length, head));
  }

  const result: NativeParseResult = new NativeParseResult();
  result.tableName = tableName;
  result.startDate = startDate;
  result.courses = courses;
  result.timeJson = timeJson;
  result.nodesPerDay = nodesPerDay;
  result.droppedLines = dropped;
  result.warnings = warnings;
  result.maxWeek = maxWeekClamped !== null ? maxWeekClamped : 20;
  result.groupIdsAuthoritative = true;
  result.periodTable = periodTable;
  result.undeclared = undeclared;
  result.importSourceJson = importSourceJson;
  result.jwSchoolSourceJson = jwSchoolSourceJson;
  return result;
}

/** 文件里声明过时间行(N 或 Pn)的课前节号 */
function declaredEdgeNodes(body: string[]): Set<number> {
  const times: Map<number, TimePair> = new Map<number, TimePair>();
  const periodTimes: Map<number, TimePair> = new Map<number, TimePair>();
  const ignored: string[] = [];
  for (const raw of body) {
    const line: string = raw.trim();
    const upper: string = line.toUpperCase();
    if (upper.startsWith('PN')) {
      parsePeriodNodeLine(line.substring(2), periodTimes, ignored);
    } else if (upper.startsWith('N')) {
      parseNodeLine(line, times, ignored);
    }
  }
  const result: Set<number> = new Set<number>();
  for (const node of Array.from(times.keys())) {
    if (node <= 0) {
      result.add(node);
    }
  }
  for (const node of Array.from(periodTimes.keys())) {
    if (node <= 0) {
      result.add(node);
    }
  }
  return result;
}

// ─── N 行 (§5) ──────────────────────────────────────────────────────────────

function parseNodeLine(line: string, nodeTimes: Map<number, TimePair>, dropped: string[]): void {
  const body: string = line.substring(1);
  const cols: string[] = splitRespectingEscape(body);
  const nodeNo: number | null = cols.length > 0 ? parseIntOrNull(cols[0]) : null;
  const start: string | null = cols.length > 1 ? parseClock(cols[1]) : null;
  const end: string | null = cols.length > 2 ? parseClock(cols[2]) : null;
  const ok: boolean = nodeNo !== null && nodeNo >= MIN_EDGE_NODE && start !== null && end !== null && start < end;
  if (!ok) {
    dropped.push(shorten(line));
    return;
  }
  if (nodeTimes.has(nodeNo as number)) {
    dropped.push(shorten(line));   // 重复节号: 首行生效
    return;
  }
  nodeTimes.set(nodeNo as number, new TimePair(start as string, end as string));
}

// ─── P 区块 (issue#40 §6: 独立时间节次表) ───────────────────────────────────

/** P 行表级信息(名/源 id/节数) — 形状非法 → dropped(不硬拒, 退回兼容列) */
function parsePeriodHeader(line: string, into: PeriodHeaderInfo[], dropped: string[], warnings: string[]): void {
  // into 最多收一条 — 二次 P 头 = 形状异常, 丢弃上报
  if (into.length > 0) {
    dropped.push(shorten(line));
    return;
  }
  const body: string = line.substring(1);
  const cols: string[] = splitRespectingEscape(body);
  const name: string = sleepyUnescape(cols.length > 0 ? cols[0].trim() : '');
  const id: number | null = cols.length > 1 ? parseIntOrNull(cols[1]) : null;
  const npd: number | null = cols.length > 2 ? parseIntOrNull(cols[2]) : null;
  if (name.length === 0 || id === null || id < 1) {
    dropped.push(shorten(line));
    warnings.push(parserText('parse_warn_period_block'));
    return;
  }
  into.push(new PeriodHeaderInfo(name, id, npd !== null ? npd : 12));
}

/** Pn 节次行: 同 N 行文法(node|start|end) */
function parsePeriodNodeLine(body: string, nodeTimes: Map<number, TimePair>, dropped: string[]): void {
  const cols: string[] = splitRespectingEscape(body);
  const nodeNo: number | null = cols.length > 0 ? parseIntOrNull(cols[0]) : null;
  const start: string | null = cols.length > 1 ? parseClock(cols[1]) : null;
  const end: string | null = cols.length > 2 ? parseClock(cols[2]) : null;
  const ok: boolean = nodeNo !== null && nodeNo >= MIN_EDGE_NODE && start !== null && end !== null && start < end;
  if (!ok) {
    dropped.push(shorten(`Pn${body}`));
    return;
  }
  if (nodeTimes.has(nodeNo as number)) {
    dropped.push(shorten(`Pn${body}`));   // 重复节号: 首行生效
    return;
  }
  nodeTimes.set(nodeNo as number, new TimePair(start as string, end as string));
}

// ─── C 行 (§3.1, 恒 10 列 + issue#26 可选第 11 列=课程别名) ─────────────────

function parseCourseLine(
  line: string,
  defaultTableId: number,
  defaultColor: string,
  courses: CourseEntity[],
  tokenByIndex: Map<number, string>,
  dropped: string[],
  warnings: string[],
  edgeNodes: Set<number>
): void {
  let cols: string[] = splitRespectingEscape(line.substring(1));
  // 全角｜次级分隔符: 仅当半角切分列数 < 10 且全角重切恰好补齐到规范列数(10 或 11=带别名)时(§7.6)
  if (cols.length < 10) {
    const alt: string[] = splitRespectingEscape(line.substring(1).replace(/｜/g, '|'));
    if (alt.length === 10 || alt.length === 11) {
      cols = alt;
    }
  }

  const col = (i: number): string => (i < cols.length ? cols[i].trim() : '');
  const text = (i: number): string => sleepyUnescape(col(i));

  const name: string = text(0);
  if (name.length === 0) {
    dropped.push(shorten(line));
    return;   // 名称是行存在性唯一充分条件
  }
  if (name.indexOf('�') >= 0) {
    dropped.push(shorten(line));
    return;   // GBK 乱码 → 响亮丢弃(规范 §7.7)
  }

  // day(2列)
  const dayRaw: string = col(1);
  let day: number = 1;
  if (dayRaw.length > 0) {
    const dayParsed: number | null = parseDay(dayRaw);
    if (dayParsed === null) {
      dropped.push(shorten(line));
      return;
    }
    if (dayParsed < 1 || dayParsed > 7) {
      day = Math.max(1, Math.min(7, dayParsed));
      markClamped(line, dropped);
    } else {
      day = dayParsed;
    }
  }

  // nodeSpan(3列)
  const spanRaw: string = col(2);
  let nodeStart: number = 1;
  let nodeEnd: number = 1;
  if (spanRaw.length > 0) {
    const span: [number, number] | null = parseNodeSpan(spanRaw);
    if (span === null) {
      dropped.push(shorten(line));
      return;
    }
    nodeStart = span[0];
    nodeEnd = span[1];
  }
  if (nodeEnd < nodeStart) {
    const t: number = nodeStart;
    nodeStart = nodeEnd;
    nodeEnd = t;
    markClamped(line, dropped);
  }
  if (nodeStart < 1 && !edgeNodes.has(nodeStart)) {
    nodeStart = 1;
    nodeEnd = Math.max(nodeEnd, nodeStart);
    markClamped(line, dropped);
  }
  const step: number = nodeEnd - nodeStart + 1;

  // weekSpec(4列)
  const weekRaw: string = col(3);
  let weekSpec: WeekSpec;
  if (weekRaw.length === 0) {
    weekSpec = new WeekSpec(1, 16, 3);
  } else {
    const parsed: WeekSpec | null = parseWeekSpec(weekRaw);
    if (parsed === null) {
      dropped.push(shorten(line));
      return;
    }
    weekSpec = parsed;
  }
  let wStart: number = weekSpec.start;
  let wEnd: number = weekSpec.end;
  if (wEnd < wStart) {
    const t: number = wStart;
    wStart = wEnd;
    wEnd = t;
    markClamped(line, dropped);
  }
  if (wStart < 1) {
    wStart = 1;
    markClamped(line, dropped);
  }
  if (wEnd > 300) {
    wEnd = 300;
    markClamped(line, dropped);
  }

  // teacher(5) room(6) — 自由文本无非法态
  const teacher: string = text(4);
  const room: string = text(5);

  // color(7)
  const colorRaw: string = col(6);
  let color: string = '';
  if (colorRaw.length === 0 || colorRaw === '0') {
    color = defaultColor.length > 0 ? defaultColor : AUTO_COLOR;
  } else {
    color = colorFromToken(colorRaw);
    const asInt: number | null = parseIntOrNull(colorRaw);
    if (asInt !== null && asInt > 9) {
      markClamped(line, dropped);
    }
  }

  // note(8)
  const note: string = text(7);

  // timeSpan(9)
  const timeRaw: string = col(8);
  let ownTime: boolean = false;
  let startTime: string = '';
  let endTime: string = '';
  if (timeRaw.length > 0) {
    const parts: string[] = timeRaw.split(/[-～~]/);
    if (parts.length === 2) {
      const st: string | null = parseClock(parts[0]);
      const et: string | null = parseClock(parts[1]);
      if (st !== null && et !== null && st < et) {
        ownTime = true;
        startTime = st;
        endTime = et;
      } else {
        markClamped(line, dropped);   // 时间列非法: 课程仍按节点落位
      }
    } else {
      markClamped(line, dropped);
    }
  }

  // group(10)
  const token: string = text(9);

  // issue#26: 可选第 11 列 = 课程别名。缺列/空值 → ""(向后兼容既有 v1 文件)
  const alias: string = cols.length >= 11 ? text(10) : '';

  // 可选第 12 列 = 固定上课日期 (YYYY-MM-DD)。缺列/空值 → null。
  let fixedDate: string | null = null;
  if (cols.length >= 12 && text(11).length > 0) {
    const raw: string = text(11);
    const m: RegExpExecArray | null = new RegExp('^(\\d{4})-(\\d{2})-(\\d{2})$').exec(raw);
    if (m !== null) {
      const y: number = parseInt(m[1], 10);
      const mo: number = parseInt(m[2], 10);
      const d: number = parseInt(m[3], 10);
      const probe: Date = new Date(y, mo - 1, d);
      if (!isNaN(probe.getTime()) && probe.getFullYear() === y
        && probe.getMonth() === mo - 1 && probe.getDate() === d) {
        fixedDate = raw;
      }
    }
    if (fixedDate === null) {
      markClamped(line, dropped);   // 日期非法: 课程仍按周次导入
    }
  }

  const course: CourseEntity = new CourseEntity();
  course.id = 0;
  course.groupId = '';   // 分区在 pass 结束后统一分配
  course.tableId = defaultTableId;
  course.courseName = name;
  course.alias = alias;
  course.fixedDate = fixedDate;
  course.teacher = teacher;
  course.room = room;
  course.note = note;
  course.day = day;
  course.startNode = nodeStart;
  course.step = step;
  course.isIrregularNode = nodeStart <= 0;
  course.startWeek = wStart;
  course.endWeek = wEnd;
  course.type = weekSpec.type;
  course.selectedWeeks = encodeSelectedWeeks(weekSpec.selected ?? new Set<number>());
  course.color = color;
  course.ownTime = ownTime;
  course.startTime = startTime;
  course.endTime = endTime;
  courses.push(course);
  if (dayRaw.length === 0 && spanRaw.length === 0) {
    warnings.push(parserText('parse_warn_no_day_node', name));
  } else if (dayRaw.length === 0) {
    warnings.push(parserText('parse_warn_no_day', name));
  } else if (spanRaw.length === 0) {
    warnings.push(parserText('parse_warn_no_node', name));
  }
  // token 存到临时通道 — 见下方 tokenByIndex
  tokenByIndex.set(courses.length - 1, token);
}

/**
 * §3.4: 非空 token 按分区; 空 token 按归一化课名; 确定性 UUID。
 *
 * 与 Android 一样用名称型 UUID v3, 同一文本两端得到相同的 groupId。
 */
function assignFinalGroupIds(courses: CourseEntity[], tableName: string, tokenByIndex: Map<number, string>): void {
  const tokenGroups: Map<string, string> = new Map<string, string>();
  const nameGroups: Map<string, string> = new Map<string, string>();
  for (let idx: number = 0; idx < courses.length; idx++) {
    const c: CourseEntity = courses[idx];
    const token: string = tokenByIndex.has(idx) ? (tokenByIndex.get(idx) as string) : '';
    let gid: string = '';
    if (token.length > 0) {
      const existing: string | undefined = tokenGroups.get(token);
      if (existing !== undefined) {
        gid = existing;
      } else {
        gid = nameUuidV3(tableName + '|' + token);
        tokenGroups.set(token, gid);
      }
    } else {
      const key: string = c.courseName.trim().replace(new RegExp('\\s+', 'g'), ' ').toLowerCase();
      const existing: string | undefined = nameGroups.get(key);
      if (existing !== undefined) {
        gid = existing;
      } else {
        gid = nameUuidV3(tableName + '|' + key);
        nameGroups.set(key, gid);
      }
    }
    c.groupId = gid;
  }
  tokenByIndex.clear();
}

// ─── 工具 ────────────────────────────────────────────────────────────────────

/** 拆行(去掉行尾 \r) */
function splitLines(text: string): string[] {
  const raw: string[] = text.split('\n');
  const out: string[] = [];
  for (const line of raw) {
    out.push(line.replace(/\r$/, ''));
  }
  return out;
}

function parseIntOrNull(value: string | undefined): number | null {
  if (value === undefined) {
    return null;
  }
  const text: string = value.trim();
  if (!new RegExp('^[+-]?[0-9]+$').test(text)) {
    return null;
  }
  const parsed: number = parseInt(text, 10);
  return isNaN(parsed) ? null : parsed;
}

function maxNodeOf(nodeTimes: Map<number, TimePair>): number {
  let max: number = 0;
  const keys: number[] = Array.from(nodeTimes.keys());
  for (const k of keys) {
    if (k > max) {
      max = k;
    }
  }
  return max;
}

/** 节次时间表 → timeJson(稀疏语义: 只写声明过的节) */
function serializeNodes(nodeTimes: Map<number, TimePair>): string {
  const keys: number[] = Array.from(nodeTimes.keys()).sort((a: number, b: number): number => a - b);
  const parts: string[] = [];
  for (const node of keys) {
    const pair: TimePair = nodeTimes.get(node) as TimePair;
    const edge: string = node <= 0 ? ',"edge":"before"' : '';
    parts.push(`{"node":${node},"start":"${pair.start}","end":"${pair.end}"${edge}}`);
  }
  return `[${parts.join(',')}]`;
}

/**
 * sleepy-v1 原生格式导出器 — 移植自 Android
 *   app/src/main/java/com/lingion/sleepy/data/parser/SleepyNativeExporter.kt
 *   app/src/main/java/com/lingion/sleepy/data/parser/SleepyNativeFormat.kt
 *
 * 规范行式竖线分列：
 *   magic 行 `#sleepy-v1` + T(表) / N(作息) / Nd(预设) / C(课程) / z(校验) 行。
 *   文件形态末尾追加 `z|chk=crc32:xxxxxxxx`；分享形态 marker 包裹且无 chk。
 *
 * 导出永不出现裸危险字符；字段编码紧凑；调色板走索引；同名异组强制 token。
 */
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';

/** TimeTableUtils 内部的节次时间结构（该模块未导出此 class，此处按同形声明） */
interface NodeTime {
  node: number;
  start: string;
  end: string;
}

// ─── SleepyNativeFormat（纯函数层）──────────────────────────────────────────

/** 导出端转义 8 字符：\ | " \n \t < { ( */
export function sleepyEscape(value: string): string {
  // 回车会被导入端当作换行切断整行; 归一为换行再转义, 不引入旧版本不认识的新转义
  const s: string = value.indexOf('\r') >= 0 ? value.replace(/\r\n/g, '\n').replace(/\r/g, '\n') : value;
  if (s.length === 0) {
    return s;
  }
  let needsEscape: boolean = false;
  for (let i = 0; i < s.length; i++) {
    if (isReservedChar(s.charAt(i))) {
      needsEscape = true;
      break;
    }
  }
  if (!needsEscape) {
    return s;
  }
  let out: string = '';
  for (let i = 0; i < s.length; i++) {
    const c: string = s.charAt(i);
    if (c === '\\') {
      out += '\\\\';
    } else if (c === '|') {
      out += '\\|';
    } else if (c === '"') {
      out += '\\"';
    } else if (c === '\n') {
      out += '\\n';
    } else if (c === '\t') {
      out += '\\t';
    } else if (c === '<' || c === '{' || c === '(') {
      out += '\\' + c;
    } else {
      out += c;
    }
  }
  return out;
}

/** 导入端：\n→换行 \t→制表；其余 \x → 字面 x。 */
export function sleepyUnescape(s: string): string {
  if (s.indexOf('\\') < 0) {
    return s;
  }
  let out: string = '';
  let i: number = 0;
  while (i < s.length) {
    const c: string = s.charAt(i);
    if (c === '\\' && i + 1 < s.length) {
      const next: string = s.charAt(i + 1);
      if (next === 'n') {
        out += '\n';
      } else if (next === 't') {
        out += '\t';
      } else {
        out += next;
      }
      i += 2;
    } else {
      out += c;
      i++;
    }
  }
  return out;
}

function isReservedChar(c: string): boolean {
  return c === '\\' || c === '|' || c === '"' || c === '\n' || c === '\t' ||
    c === '<' || c === '{' || c === '(';
}

/** 自动色哨兵 */
export const AUTO_COLOR: string = '#FF6750A4';

/** 9 色冻结 8 位规范形调色板（索引 1..9） */
export const SLEEPY_PALETTE: string[] = [
  '#FFEADDFF', // 1
  '#FFFFD8E4', // 2
  '#FFFFDCC4', // 3
  '#FFFFF2B8', // 4
  '#FFD4F7C5', // 5
  '#FFC5F2E3', // 6
  '#FFC9E8FF', // 7
  '#FFCDD7FF', // 8
  '#FFF2C4DE'  // 9
];

/** 导出：课程色 → token。自动色哨兵→空；调色板命中→索引；FF alpha 其他→#RRGGBB；非 FF→#AARRGGBB；垃圾→空 */
export function colorToToken(color: string): string {
  const norm: string | null = normalizeColor(color);
  if (norm === null) {
    return '';
  }
  if (norm === AUTO_COLOR) {
    return '';
  }
  for (let i = 0; i < SLEEPY_PALETTE.length; i++) {
    if (SLEEPY_PALETTE[i] === norm) {
      return String(i + 1);
    }
  }
  if (norm.startsWith('#FF')) {
    return '#' + norm.substring(3);
  }
  return norm;
}

/** 导入：token → 课程色。索引→规范形；#6 位→补 FF；#9 位→原样；空/非法→自动色 */
export function colorFromToken(token: string): string {
  const t: string = token.trim();
  if (t.length === 0) {
    return AUTO_COLOR;
  }
  if (/^[0-9]+$/.test(t)) {
    const idx: number = parseInt(t, 10);
    if (idx >= 1 && idx <= SLEEPY_PALETTE.length) {
      return SLEEPY_PALETTE[idx - 1];
    }
    return AUTO_COLOR;
  }
  if (t.startsWith('#')) {
    const hex: string = t.substring(1).toUpperCase();
    if (hex.length === 6) {
      return '#FF' + hex;
    }
    if (hex.length === 8) {
      for (let i = 0; i < hex.length; i++) {
        const c: string = hex.charAt(i);
        const isDigit: boolean = c >= '0' && c <= '9';
        const isHex: boolean = c >= 'A' && c <= 'F';
        if (!isDigit && !isHex) {
          return AUTO_COLOR;
        }
      }
      return '#' + hex;
    }
    return AUTO_COLOR;
  }
  return AUTO_COLOR;
}

/** 归一为 8 位 #AARRGGBB 大写；非法 → null */
function normalizeColor(color: string): string | null {
  const t: string = color.trim().toUpperCase();
  if (!t.startsWith('#')) {
    return null;
  }
  const hex: string = t.substring(1);
  for (let i = 0; i < hex.length; i++) {
    const c: string = hex.charAt(i);
    const isDigit: boolean = c >= '0' && c <= '9';
    const isHex: boolean = c >= 'A' && c <= 'F';
    if (!isDigit && !isHex) {
      return null;
    }
  }
  if (hex.length === 6) {
    return '#FF' + hex;
  }
  if (hex.length === 8) {
    return '#' + hex;
  }
  return null;
}

/** (S,E,type) → 规范形 token。type 0 恒带横线；type 3 恒带后缀（单值写 S定）。 */
export function weekSpecToToken(startWeek: number, endWeek: number, type: number,
  selected: Set<number> | null = null): string {
  const range: string = `${startWeek}-${endWeek}`;
  if (type === 3 && selected !== null && selected.size > 0) {
    const values: number[] = Array.from(selected).sort((a: number, b: number): number => a - b);
    if (values.length === 1) {
      return `${values[0]}定`;
    }
    const parts: string[] = [];
    let index: number = 0;
    while (index < values.length) {
      let last: number = index;
      while (last + 1 < values.length && values[last + 1] === values[last] + 1) {
        last++;
      }
      parts.push(index === last ? String(values[index]) : `${values[index]}-${values[last]}`);
      index = last + 1;
    }
    return `${parts.join(',')}定`;
  }
  if (type === 1) {
    return `${range}单`;
  }
  if (type === 2) {
    return `${range}双`;
  }
  if (type === 3) {
    return startWeek === endWeek ? `${startWeek}定` : `${range}定`;
  }
  return range;
}

/** Nd 冻结预设：(start,end) 对，节号 = 下标 + 1 */
export const ND_PRESET: string[] = [
  '08:00-08:45', '08:55-09:40', '10:00-10:45', '10:55-11:40',
  '14:00-14:45', '14:55-15:40', '16:00-16:45', '16:55-17:40',
  '19:00-19:45', '19:55-20:40', '20:50-21:35', '21:45-22:30'
];

/** 节次时刻须为严格 HH:mm（对齐 Android TimeTableUtils.parsePeriodClock） */
const MINUTE_CLOCK_PATTERN: RegExp = /^(?:[01]\d|2[0-3]):[0-5]\d$/;

interface RawNodeTime {
  node?: number;
  start?: string;
  end?: string;
}

/** 导出端节次解析，对齐 Android TimeTableUtils.parseNodes：缺省 node 按数组序号补（从 1 起）；任一时刻不合法或节次重复则整体判空，不做部分保留 */
function parseNodes(timeJson: string): NodeTime[] {
  try {
    const parsed: RawNodeTime[] = JSON.parse(timeJson) as RawNodeTime[];
    if (!Array.isArray(parsed)) {
      return [];
    }
    const nodes: NodeTime[] = [];
    for (let i = 0; i < parsed.length; i++) {
      const raw: RawNodeTime = parsed[i];
      const node: number = raw.node === undefined ? i + 1 : Number(raw.node);
      const start: string = String(raw.start ?? '').trim();
      const end: string = String(raw.end ?? '').trim();
      if (!Number.isInteger(node) || !MINUTE_CLOCK_PATTERN.test(start) || !MINUTE_CLOCK_PATTERN.test(end)) {
        return [];
      }
      nodes.push({ node: node, start: start, end: end });
    }
    nodes.sort((a: NodeTime, b: NodeTime): number => a.node - b.node);
    for (let i = 1; i < nodes.length; i++) {
      if (nodes[i].node === nodes[i - 1].node) {
        return [];
      }
    }
    return nodes;
  } catch (e) {
    return [];
  }
}

/** 作息逐值等于冻结预设？决定写 Nd 还是逐节 N 行。 */
export function matchesNdPreset(timeJson: string): boolean {
  const nodes: NodeTime[] = parseNodes(timeJson);
  if (nodes.length !== ND_PRESET.length) {
    return false;
  }
  for (let i = 0; i < nodes.length; i++) {
    const n: NodeTime = nodes[i];
    if (n.node !== i + 1) {
      return false;
    }
    if (`${n.start}-${n.end}` !== ND_PRESET[i]) {
      return false;
    }
  }
  return true;
}

/** crc32（8 位小写 hex）— 纯 JS 实现，避免依赖平台特有 API */
export function crc32Hex(text: string): string {
  const bytes: number[] = utf8Bytes(text);
  let crc: number = 0xFFFFFFFF;
  for (let i = 0; i < bytes.length; i++) {
    crc = crc ^ (bytes[i] & 0xFF);
    for (let bit = 0; bit < 8; bit++) {
      if ((crc & 1) !== 0) {
        crc = (crc >>> 1) ^ 0xEDB88320;
      } else {
        crc = crc >>> 1;
      }
    }
    crc = crc >>> 0;
  }
  const finalCrc: number = (crc ^ 0xFFFFFFFF) >>> 0;
  return finalCrc.toString(16).padStart(8, '0');
}

/** UTF-8 字节数组 */
function utf8Bytes(text: string): number[] {
  const out: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let code: number = text.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      const next: number = text.charCodeAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (next - 0xDC00) + 0x10000;
        i++;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xC0 | (code >> 6));
      out.push(0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      out.push(0xE0 | (code >> 12));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    } else {
      out.push(0xF0 | (code >> 18));
      out.push(0x80 | ((code >> 12) & 0x3F));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    }
  }
  return out;
}

// ─── SleepyNativeExporter ───────────────────────────────────────────────────

/** issue#40 §6：新格式可选 periodTable 区块的数据载体 */
export class PeriodTableExport {
  id: number = 0;
  name: string = '';
  nodesPerDay: number = 12;
  timeJson: string = '';

  constructor(id: number, name: string, nodesPerDay: number, timeJson: string) {
    this.id = id;
    this.name = name;
    this.nodesPerDay = nodesPerDay;
    this.timeJson = timeJson;
  }
}

/** 文件形态：末尾追加 z|chk=crc32:xxxxxxxx */
export function exportNativeFile(
  tableName: string,
  startDate: string,
  maxWeek: number,
  nodesPerDay: number,
  timeJson: string,
  courses: CourseEntity[],
  periodTable: PeriodTableExport | null = null,
  importSourceJson: string = '',
  jwSchoolSourceJson: string = ''
): string {
  const body: string = buildBody(tableName, startDate, maxWeek, nodesPerDay, timeJson, courses,
    periodTable, importSourceJson, jwSchoolSourceJson);
  return `${body}\nz|chk=crc32:${crc32Hex(body)}`;
}

/** 分享文本形态：【来自Sleepy】+ 包裹 marker + 无 chk */
export function exportNativeShareText(
  tableName: string,
  startDate: string,
  maxWeek: number,
  nodesPerDay: number,
  timeJson: string,
  courses: CourseEntity[],
  periodTable: PeriodTableExport | null = null,
  importSourceJson: string = '',
  jwSchoolSourceJson: string = ''
): string {
  const body: string = buildBody(tableName, startDate, maxWeek, nodesPerDay, timeJson, courses,
    periodTable, importSourceJson, jwSchoolSourceJson);
  return `【来自Sleepy】\n课程分享：\n\n<<<SLEEPY-BEGIN>>>\n${body}\n<<<SLEEPY-END>>>`;
}

/** 原始 sleepy-v1 正文 (无 marker、无 chk、不携带私有来源元数据) — 供网页分享链接压缩加密使用 */
export function exportRawBody(
  tableName: string,
  startDate: string,
  maxWeek: number,
  nodesPerDay: number,
  timeJson: string,
  courses: CourseEntity[],
  periodTable: PeriodTableExport | null = null
): string {
  return buildBody(tableName, startDate, maxWeek, nodesPerDay, timeJson, courses,
    periodTable, '', '');
}

/** 从 TimeTableEntity + 课程列表导出文件形态 */
export function exportNativeFileFromTable(
  table: TimeTableEntity,
  courses: CourseEntity[],
  importSourceJson: string = '',
  jwSchoolSourceJson: string = ''
): string {
  return exportNativeFile(table.name, table.startDate, table.maxWeek, table.nodesPerDay,
    table.timeJson, courses, null, importSourceJson, jwSchoolSourceJson);
}

/** 从 TimeTableEntity + 课程列表导出分享文本形态 */
export function exportNativeShareTextFromTable(
  table: TimeTableEntity,
  courses: CourseEntity[],
  importSourceJson: string = '',
  jwSchoolSourceJson: string = ''
): string {
  return exportNativeShareText(table.name, table.startDate, table.maxWeek, table.nodesPerDay,
    table.timeJson, courses, null, importSourceJson, jwSchoolSourceJson);
}

/** 作息表单独导出 — sleepy-v1 纯 P 区块文本（marker 包裹，无 T/C 行） */
export function exportPeriodTableShareText(pt: PeriodTableExport): string {
  return `【来自Sleepy】\n作息分享：\n\n<<<SLEEPY-BEGIN>>>\n${buildPeriodOnlyBody(pt)}\n<<<SLEEPY-END>>>`;
}

/** 作息表单独导出 — JSON 形态 */
export function exportPeriodTableJson(pt: PeriodTableExport): string {
  const nodes: NodeTime[] = parseNodes(pt.timeJson);
  const parts: string[] = [];
  for (const n of nodes) {
    parts.push(`{"node":${n.node},"startTime":"${n.start}","endTime":"${n.end}"}`);
  }
  const timeArr: string = `[${parts.join(',')}]`;
  const nodesPerDay: number = Math.max(pt.nodesPerDay, 1);
  return `{"name":${jsonQuote(pt.name)},"tableInfo":{"nodesPerDay":${nodesPerDay},"timeList":${timeArr}}}`;
}

function jsonQuote(s: string): string {
  let out: string = '"';
  for (let i = 0; i < s.length; i++) {
    const ch: string = s.charAt(i);
    const code: number = s.charCodeAt(i);
    if (ch === '"') {
      out += '\\"';
    } else if (ch === '\\') {
      out += '\\\\';
    } else if (ch === '\n') {
      out += '\\n';
    } else if (ch === '\r') {
      out += '\\r';
    } else if (ch === '\t') {
      out += '\\t';
    } else if (code < 0x20) {
      out += '\\u' + code.toString(16).padStart(4, '0');
    } else {
      out += ch;
    }
  }
  out += '"';
  return out;
}

/** 纯作息 body — magic + P 头 + Pd/Pn 行，无 T/N/C 行 */
function buildPeriodOnlyBody(pt: PeriodTableExport): string {
  const lines: string[] = [];
  lines.push('#sleepy-v1');
  lines.push(`P${sleepyEscape(pt.name)}|${pt.id}|${Math.max(pt.nodesPerDay, 1)}`);
  if (matchesNdPreset(pt.timeJson)) {
    lines.push('Pd');
  } else {
    const nodes: NodeTime[] = parseNodes(pt.timeJson);
    for (const n of nodes) {
      lines.push(`Pn${n.node}|${n.start}|${n.end}`);
    }
  }
  return lines.join('\n');
}

function buildBody(
  tableName: string,
  startDate: string,
  maxWeek: number,
  nodesPerDay: number,
  timeJson: string,
  courses: CourseEntity[],
  periodTable: PeriodTableExport | null,
  importSourceJson: string,
  jwSchoolSourceJson: string
): string {
  const lines: string[] = [];

  // ---- magic 行 (对齐 Android SleepyNativeExporter.buildBody 首行) ----
  // 少了这一行, 导出结果无法被 sleepy-v1 解析器识别(往返断裂)。
  lines.push('#sleepy-v1');

  // ---- T 行 ----
  const name: string = tableName.trim().length > 0 ? tableName : '导入的课表';
  let tLine: string = `T${sleepyEscape(name)}|${startDate}|${maxWeek}|${nodesPerDay}`;
  tLine += `|n=${countAfterPartition(courses)}`;
  if (importSourceJson.length > 0) {
    tLine += `|source=${sleepyEscape(importSourceJson)}`;
  }
  if (jwSchoolSourceJson.length > 0) {
    tLine += `|jw=${sleepyEscape(jwSchoolSourceJson)}`;
  }
  lines.push(tLine);

  // ---- P 行（独立时间节次表，可选区块）----
  if (periodTable !== null) {
    lines.push(`P${sleepyEscape(periodTable.name)}|${periodTable.id}|${periodTable.nodesPerDay}`);
    if (matchesNdPreset(periodTable.timeJson)) {
      lines.push('Pd');
    } else if (periodTable.timeJson.trim().length > 0) {
      const ptNodes: NodeTime[] = parseNodes(periodTable.timeJson);
      for (const n of ptNodes) {
        lines.push(`Pn${n.node}|${n.start}|${n.end}`);
      }
    }
  }

  // ---- 作息（Nd 或逐节 N 行）----
  if (matchesNdPreset(timeJson)) {
    lines.push('Nd');
  } else if (timeJson.trim().length > 0) {
    const nodes: NodeTime[] = parseNodes(timeJson);
    for (const n of nodes) {
      lines.push(`N${n.node}|${n.start}|${n.end}`);
    }
  }

  // ---- 课程行 ----
  const hasSameNameMultiGroup: boolean = hasSameNameMultipleGroups(courses);
  const courseLines: string[] = exportCourses(courses, hasSameNameMultiGroup);
  for (const line of courseLines) {
    lines.push(line);
  }

  return lines.join('\n');
}

/** 按 groupId 排序输出；同名异组强制 token */
function exportCourses(courses: CourseEntity[], forceToken: boolean): string[] {
  const sorted: CourseEntity[] = [...courses].sort((a: CourseEntity, b: CourseEntity) => {
    if (a.groupId < b.groupId) return -1;
    if (a.groupId > b.groupId) return 1;
    if (a.courseName < b.courseName) return -1;
    if (a.courseName > b.courseName) return 1;
    return 0;
  });
  const tokenMap: Map<string, string> = new Map<string, string>();
  const out: string[] = [];
  for (const c of sorted) {
    let token: string = '';
    if (c.groupId.trim().length === 0) {
      token = '';
    } else if (forceToken) {
      token = tokenMap.get(c.groupId) ?? '';
      if (token.length === 0) {
        token = String(tokenMap.size + 1);
        tokenMap.set(c.groupId, token);
      }
    } else {
      let sameGroupCount: number = 0;
      let sameNameCount: number = 0;
      for (const s of sorted) {
        if (s.groupId === c.groupId) sameGroupCount++;
        if (s.courseName.trim() === c.courseName.trim()) sameNameCount++;
      }
      if (sameGroupCount > 0 && sameNameCount > 1) {
        token = tokenMap.get(c.groupId) ?? '';
        if (token.length === 0) {
          token = String(tokenMap.size + 1);
          tokenMap.set(c.groupId, token);
        }
      }
    }
    out.push(buildCourseLine(c, token));
  }
  return out;
}

function buildCourseLine(c: CourseEntity, token: string): string {
  const ownTimePart: string = (c.ownTime && c.startTime.trim().length > 0 && c.endTime.trim().length > 0)
    ? `${c.startTime}-${c.endTime}`
    : '';
  let line: string = `C${sleepyEscape(c.courseName)}|${c.day}|${c.startNode}-${c.startNode + c.step - 1}` +
    `|${weekSpecToToken(c.startWeek, c.endWeek, c.type, c.explicitWeeks())}` +
    `|${sleepyEscape(c.teacher)}|${sleepyEscape(c.room)}|${colorToToken(c.color)}` +
    `|${sleepyEscape(c.note)}|${ownTimePart}|${token}`;
  if (c.alias.trim().length > 0 || c.fixedDate !== null) {
    line += `|${sleepyEscape(c.alias.trim())}`;
  }
  if (c.fixedDate !== null) {
    line += `|${c.fixedDate}`;
  }
  return line;
}

function hasSameNameMultipleGroups(courses: CourseEntity[]): boolean {
  const byName: Map<string, Set<string>> = new Map<string, Set<string>>();
  for (const c of courses) {
    const key: string = c.courseName.trim();
    let set: Set<string> = byName.get(key) ?? new Set<string>();
    set.add(c.groupId);
    byName.set(key, set);
  }
  const keys: string[] = Array.from(byName.keys());
  for (const k of keys) {
    if ((byName.get(k) as Set<string>).size > 1) {
      return true;
    }
  }
  return false;
}

function countAfterPartition(courses: CourseEntity[]): number {
  return courses.length;
}

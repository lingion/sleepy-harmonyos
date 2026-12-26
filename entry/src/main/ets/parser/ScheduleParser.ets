/**
 * 课程表文本解析器 — 完整翻译 ScheduleParser.kt (738L)
 *
 * 支持：
 * 1. WakeUp 课程表分享 JSON（来自 WakeUp app 的导出）
 *    格式: {"name":"...","startDate":"2024-09-02","courses":[...]}
 *
 * 2. ICS 日历 (RFC 5545) — 完整实现 week parsing
 *
 * 3. HTML 课表
 *
 * 4. CSV 格式课表 — 支持所有分隔符（逗号、中文逗号、分号）
 *
 * 5. 简化的纯文本格式 (一行一课，制表符或空格分隔)
 *
 * 所有函数完整保留：
 *   - parseSchedule (入口)
 *   - parseWakeUpShareText / parseWakeUpJson / parseCourseJsonArray / parseCourseJsonArrayRaw
 *   - parseIcs / extractIcsField / extractIcsTime / extractIcsDayOfWeek / extractIcsWeeks
 *   - parseSimpleText / parseRange / parseWeekRanges
 *   - parseCsv / parseCsvRows / parseDay / parseType
 *   - parseHtml / extractHtmlTables / parseHtmlTableRows
 *   - startsWithAnyTag / isLikelyCsv
 *   - parseIcsRruleInt (RRULE integer parameter extraction)
 */

import { CourseEntity, decodeSelectedWeeks, encodeSelectedWeeks, TimeSlotRow } from '../model/ScheduleData';
import { DateUtils } from '../utils/DateUtils';
import { buildTimeJsonFromRows, parseNodes } from '../utils/TimeTableUtils';
import { detectVersion, parseNative, NativeParseResult, ParsedPeriodTable, TableField } from './SleepyNativeParser';
import { parserText } from './ParserText';

interface ParsedCourse {
  name?: string;
  courseName?: string;
  teacher?: string;
  position?: string;
  room?: string;
  note?: string;
  alias?: string;
  groupId?: string;
  day?: number | string;
  startNode?: number | string;
  step?: number | string;
  startWeek?: number | string;
  endWeek?: number | string;
  type?: number | string;
  selectedWeeks?: string;
  color?: string;
  colorMode?: number | string;
  isIrregularNode?: boolean | string;
  fixedDate?: string;
  ownTime?: boolean;
  startTime?: string;
  endTime?: string;
}

interface ParsedTimeListEntry {
  node?: number | string;
  startTime?: string;
  endTime?: string;
}

interface ParsedRoot {
  name?: string;
  startDate?: string;
  courseDetailJson?: string;
  courses?: ParsedCourse[];
  time?: string;
  timeList?: ParsedTimeListEntry[];
  nodesPerDay?: number | string;
  maxWeek?: number | string;
  importSourceJson?: string;
  jwSchoolSourceJson?: string;
  tableInfo?: ParsedRoot;
}
export interface ParseResult {
  tableName: string;
  startDate: string;
  courses: CourseEntity[];
  /** 作息 JSON(ICS/sleepy-v1 收割时非空) */
  timeJson?: string;
  /** timeJson 覆盖的最大节次; 无 → 0 */
  nodesPerDay?: number;
  /** 输入里非空但没解析成功的行(前 40 字符) */
  droppedLines?: string[];
  /** 表级提示 */
  warnings?: string[];
  /** 总周数; 0 = 未声明 */
  maxWeek?: number;
  /** groupId 已由解析端权威生成, 落库必须绕过再分配 */
  groupIdsAuthoritative?: boolean;
  /** sleepy-v1 P 区块解析出的独立时间节次表 */
  periodTable?: ParsedPeriodTable | null;
  importSourceJson?: string;
  comboScheduleJson?: string;
  jwSchoolSourceJson?: string;
  /** 来源没有写明、由解析器补上占位值的课表级字段; 缺省 = 都写明了 */
  undeclared?: TableField[];
}

// ─── 入口 ─────────────────────────────────────────────────
/**
 * 解析课表文本。返回 ParseResult，或抛出异常。
 * 完整保留 Kotlin parse() 逻辑。
 */
export function parseSchedule(
  text: string,
  defaultTableId: number,
  defaultColor: string = '#FF6750A4'
): ParseResult {
  const raw = text.trim();
  if (raw.length === 0) {
    throw new Error(parserText('parse_err_empty'));
  }

  // 防呆: 先统一全角字符(AI 常输出 １－２ / ～), 再提取标识, 再分派 — 对齐 Android ScheduleParser.parse
  const trimmed: string = extractMarkedBody(normalizeFullWidth(raw));
  // 来源元数据是不透明记录(URL/入口标识原样保留), 只剥标识不做全角归一 — 对齐 Android original
  const original: string = extractMarkedBody(raw);
  const originalBody: string = (!original.startsWith('{') && original.includes('{'))
    ? original.substring(original.indexOf('{')) : original;

  // 兼容性：导出端常在 JSON 前加 "【来自Sleepy】\n课程分享：\n\n" 前缀。
  // 如果 trimmed 不以 { 开头但包含 {，剥掉前缀再判别。
  const body = (!trimmed.startsWith('{') && trimmed.includes('{'))
    ? trimmed.substring(trimmed.indexOf('{'))
    : trimmed;

  // sleepy-v1 原生格式 (§6.2: 分派链最顶 — magic 行首锚定, 与其他 5 路判别子串零交集)
  // 显式拒绝 v2: 用户的 "丢 v2 专有字段" 应有升级决策依据, 不静默尽力导入
  const nativeVersion: number = detectVersion(trimmed);
  if (nativeVersion > 1) {
    // 用户可见错误走资源 (wc_native_version_too_new); Android 同位有近似文案但标点不同, 不复用其键
    throw new Error(parserText('wc_native_version_too_new', nativeVersion));
  }
  if (nativeVersion === 1) {
    const native: NativeParseResult = parseNative(trimmed, defaultTableId, defaultColor, original);
    const result: ParseResult = {
      tableName: native.tableName,
      startDate: native.startDate,
      courses: native.courses,
      timeJson: native.timeJson,
      nodesPerDay: native.nodesPerDay,
      droppedLines: native.droppedLines,
      warnings: native.warnings,
      maxWeek: native.maxWeek,
      groupIdsAuthoritative: native.groupIdsAuthoritative,
      periodTable: native.periodTable,
      importSourceJson: native.importSourceJson,
      comboScheduleJson: native.comboScheduleJson,
      jwSchoolSourceJson: native.jwSchoolSourceJson,
      undeclared: native.undeclared
    };
    return result;
  }

  // Excel "另存为网页" 的 Frameset HTML (issue #6): 顶层只有 <frame> 引用, 给出明确指引
  if (isExcelFrameset(trimmed)) {
    throw new Error(excelFramesetError(trimmed));
  }

  if (body.includes('"courseDetailJson"')) {
    return parseWakeUpShareText(body, defaultTableId, originalBody);
  }
  if (body.startsWith('{') && (body.includes('"courses"') || body.includes('"tableInfo"'))) {
    return parseWakeUpJson(body, defaultTableId, defaultColor, originalBody);
  }
  if (body.startsWith('BEGIN:VCALENDAR') || body.startsWith('BEGIN:VEVENT')) {
    return parseIcs(body, defaultTableId, defaultColor);
  }
  // HTML: 必须以 <!DOCTYPE / <html / <table / <body / <div 开头（先 trim 掉 BOM）
  if (startsWithAnyTag(trimmed, 'html', 'body', 'table', 'div', 'section', 'article')) {
    return parseHtml(trimmed, defaultTableId, defaultColor);
  }
  // CSV: 含有 CSV 表头 (课程名/名称/course/name + 教师/teacher 等)，并且至少 1 个换行
  if (isLikelyCsv(trimmed)) {
    return parseCsv(trimmed, defaultTableId, defaultColor);
  }
  return parseSimpleText(trimmed, defaultTableId, defaultColor);
}

/**
 * 提取 <<<SLEEPY-BEGIN>>> 和 <<<SLEEPY-END>>> 之间的内容(纯文本导入的 AI 输出隔离)。
 * 对齐 Android extractMarkedBody: 容忍 2-4 个括号、大小写、横线/空格变体;
 * 只有 BEGIN 取其后全部, 只有 END 取其前全部, 都没有原样返回。
 */
function extractMarkedBody(text: string): string {
  const beginRe: RegExp = new RegExp('[<{(]{2,4}\\s*SLEEPY\\s*[-_ ]?\\s*begin\\s*[>})]{2,4}', 'i');
  const endRe: RegExp = new RegExp('[<{(]{2,4}\\s*SLEEPY\\s*[-_ ]?\\s*end\\s*[>})]{2,4}', 'i');
  const beginM: RegExpMatchArray | null = text.match(beginRe);
  const endM: RegExpMatchArray | null = text.match(endRe);
  let out: string = text;
  if (beginM !== null && endM !== null && endM.index !== undefined && beginM.index !== undefined &&
    endM.index > beginM.index) {
    out = text.substring(beginM.index + beginM[0].length, endM.index);
  } else if (beginM !== null && beginM.index !== undefined) {
    out = text.substring(beginM.index + beginM[0].length);
  } else if (endM !== null && endM.index !== undefined) {
    out = text.substring(0, endM.index);
  }
  return out.trim();
}

/** 识别 Excel "另存为网页" 导出的 Frameset HTML。只认 frameset 不认 meta, 对齐 Android isExcelFrameset。 */
function isExcelFrameset(html: string): boolean {
  const lower: string = html.toLowerCase();
  if (!lower.includes('<frameset')) {
    return false;
  }
  return lower.includes('excel workbook frameset') || new RegExp('\\.files/sheet\\d+\\.html').test(lower);
}

/** 提取 frameset 里 shLink 或 frame src 指向的 sheet 文件引用; 无 → 空串。对齐 Android excelSheetRef。 */
function excelSheetRef(html: string): string {
  const shLinkM: RegExpMatchArray | null = html.match(/<link[^>]*id\s*=\s*"?shLink"?[^>]*>/i);
  const frameM: RegExpMatchArray | null = shLinkM !== null ? null : html.match(/<frame[^>]*src\s*=\s*"?([^">]*)"?"?[^>]*>/i);
  const tag: string = shLinkM !== null ? shLinkM[0] : (frameM !== null ? frameM[0] : '');
  if (tag.length === 0) {
    return '';
  }
  const refM: RegExpMatchArray | null = tag.match(/href\s*=\s*"?([^">\s]+)"?/i)
    ?? tag.match(/src\s*=\s*"?([^">\s]+)"?/i);
  return refM !== null ? refM[1].trim() : '';
}

/** Frameset 识别后的用户指引报错 — 点名 Excel 结构和可行出路。对齐 Android excelFramesetError。 */
function excelFramesetError(html: string): string {
  const ref: string = excelSheetRef(html);
  return ref.length > 0
    ? parserText('parse_err_excel_webpage_ref', ref) : parserText('parse_err_excel_webpage');
}

// ─── 格式检测 ─────────────────────────────────────────────

/**
 * 全角→半角归一: 数字/字母/横线/波浪线/全角空格。
 * 对齐 Android ScheduleParser.normalizeFullWidth: AI 常输出 １－２ 或 1～16,
 * 不归一就静默丢行(parseRange 切不开、parseInt 得 NaN → 丢行无提示)。
 */
function normalizeFullWidth(s: string): string {
  let out: string = '';
  for (let i: number = 0; i < s.length; i++) {
    const c: number = s.charCodeAt(i);
    if (c >= 0xFF10 && c <= 0xFF19) {
      // '０'..'９' → '0'..'9'
      out += String.fromCharCode(c - 0xFF10 + 0x30);
    } else if (c >= 0xFF41 && c <= 0xFF5A) {
      // 'ａ'..'ｚ' → 'a'..'z'
      out += String.fromCharCode(c - 0xFF41 + 0x61);
    } else if (c >= 0xFF21 && c <= 0xFF3A) {
      // 'Ａ'..'Ｚ' → 'A'..'Z'
      out += String.fromCharCode(c - 0xFF21 + 0x41);
    } else if (c === 0xFF0D || c === 0x2014 || c === 0x2015 || c === 0xFE63) {
      // '－' '—' '―' '﹣' → '-'
      out += '-';
    } else if (c === 0xFF5E) {
      // '～' → '~'
      out += '~';
    } else if (c === 0x3000) {
      // '　' → ' '
      out += ' ';
    } else {
      out += s.charAt(i);
    }
  }
  return out;
}

function startsWithAnyTag(s: string, ...tags: string[]): boolean {
  const t = s.toLowerCase();
  if (t.startsWith('<!doctype') || t.startsWith('<?xml')) {
    return true;
  }
  return tags.some(tag => t.startsWith(`<${tag}`));
}

/**
 * 判断是否为 CSV：
 * 1) 第一行包含某种列分隔符 (与切分共用)，且第二行也存在
 * 2) 包含课程列，再加教师列或星期列 (教师列可缺)
 * 首行没有半角逗号、又缺教师列时要求更严：全角标点也常见于普通说明文字，
 * 所以必需的四列都要有，且第二行按同一种分隔符切出的格数与表头相同
 */
function isLikelyCsv(s: string): boolean {
  if ((s.match(/\n/g) || []).length < 1) {
    return false;
  }
  const firstLine = s.split(/\r?\n/)[0]?.toLowerCase();
  if (!firstLine || !/[,，;；]/.test(firstLine)) {
    return false;
  }
  const hasCourse = firstLine.includes('课程') || firstLine.includes('course') || firstLine.includes('name');
  const hasTeacher = firstLine.includes('教师') || firstLine.includes('老师') || firstLine.includes('teacher');
  const hasDay = firstLine.includes('星期') || firstLine.includes('周几') || firstLine.includes('day') || firstLine.includes('周次');
  if (firstLine.includes(',')) {
    return hasCourse && (hasTeacher || hasDay);
  }
  if (hasTeacher) {
    return hasCourse && hasDay;
  }
  const rows = parseCsvRows(s);
  if (rows.length < 2 || rows[0].length !== rows[1].length) {
    return false;
  }
  const required: RegExp[] = [/课程|course|name/i, /星期|周几|day/i, /节|node|class/i, /周次|周数|week/i];
  return rows[0].length >= required.length && required.every(column => rows[0].some(c => column.test(c)));
}

// ─── WakeUp 分享文本格式 ──────────────────────────────────
/**
 * 解析 WakeUp 分享文本格式:
 * ```
 * 【来自WakeUp课程表】
 * 课程分享:
 *
 * {"name":"...","startDate":"...","courseDetailJson":"<URL-encoded JSON>"}
 * ```
 * 或简化版:
 * ```
 * 课程分享:
 * {"name":"...","startDate":"...","courses":[...]}
 * ```
 */
function parseWakeUpShareText(text: string, defaultTableId: number, sourceText: string = text): ParseResult {
  const jsonStart = text.indexOf('{');
  if (jsonStart < 0) {
    throw new Error(parserText('parse_err_no_json'));
  }
  const jsonStr = text.substring(jsonStart);
  const root: ParsedRoot = JSON.parse(jsonStr) as ParsedRoot;

  const name: string = root.name ?? parserText('pg_imported_table');
  const startDate: string = root.startDate
    ?? root.tableInfo?.startDate
    ?? DateUtils.fullDate(new Date());

  const courseDetailJsonStr: string | null = root.courseDetailJson ?? null;
  const harvested: HarvestedTime = harvestTimeFromTableInfo(root, name);
  let parsed: JsonCourses;
  if (courseDetailJsonStr) {
    // courseDetailJson 是 URL-encoded JSON 字符串
    // decodeURIComponent 不处理 + → space，需要手动替换
    const decoded = decodeURIComponent(courseDetailJsonStr.replace(/\+/g, ' '));
    parsed = parseCourseJsonArray(decoded, defaultTableId, harvested.timeJson);
  } else {
    const arr: ParsedCourse[] = root.courses ?? root.tableInfo?.courses ?? [];
    if (!arr || !Array.isArray(arr)) {
      throw new Error(parserText('parse_err_no_course_list'));
    }
    parsed = parseCourseJsonArrayRaw(arr, defaultTableId, harvested.timeJson);
  }

  return losslessWakeUp(name, startDate, parsed, harvested, intOrZero(root.tableInfo?.maxWeek),
    originalImportSource(sourceText), originalJwSchoolSource(sourceText), undeclaredFields(root.name, root.startDate ?? root.tableInfo?.startDate));
}

// ─── WakeUp JSON ──────────────────────────────────────────
function parseWakeUpJson(text: string, defaultTableId: number, defaultColor: string,
  sourceText: string = text): ParseResult {
  const root: ParsedRoot = JSON.parse(text) as ParsedRoot;
  const name: string = root.name ?? parserText('pg_imported_table');
  const startDate: string = root.startDate ?? DateUtils.fullDate(new Date());
  const timeList: ParsedTimeListEntry[] | undefined = root.tableInfo?.timeList;
  const arr: ParsedCourse[] = root.courses ?? (timeList !== undefined && timeList.length > 0 ? [] : []);
  if (root.courses === undefined && (timeList === undefined || timeList.length === 0)) {
    throw new Error(parserText('parse_err_no_course_list'));
  }
  const harvested: HarvestedTime = harvestTimeFromTableInfo(root, name);
  const parsed: JsonCourses = parseCourseJsonArrayRaw(arr, defaultTableId, harvested.timeJson, defaultColor);
  return losslessWakeUp(name, startDate, parsed, harvested, intOrZero(root.tableInfo?.maxWeek),
    originalImportSource(sourceText), originalJwSchoolSource(sourceText), undeclaredFields(root.name, root.startDate));
}

/** JSON 课程数组的解析结果, dropped 为数值越界而未导入的条目 */
interface JsonCourses {
  courses: CourseEntity[];
  dropped: string[];
}

function parseCourseJsonArray(jsonStr: string, tableId: number, timeJson: string): JsonCourses {
  const arr: ParsedCourse[] = JSON.parse(jsonStr) as ParsedCourse[];
  if (!Array.isArray(arr)) {
    throw new Error(parserText('parse_err_no_course_list'));
  }
  return parseCourseJsonArrayRaw(arr, tableId, timeJson);
}

function parseCourseJsonArrayRaw(arr: ParsedCourse[], tableId: number, timeJson: string,
  defaultColor: string = '#FF6750A4'): JsonCourses {
  const declaredNodes: Set<number> = new Set<number>();
  if (timeJson.length > 0) {
    for (const row of parseNodes(timeJson)) declaredNodes.add(row.node);
  }
  const courses: CourseEntity[] = [];
  const dropped: string[] = [];
  for (const el of arr) {
    const ownStart: string = el.startTime ?? '';
    const ownEnd: string = el.endTime ?? '';
    const ownTime: boolean = ownStart.trim().length > 0 && ownEnd.trim().length > 0;
    const irregularNode: boolean = el.isIrregularNode === true || el.isIrregularNode === 'true';
    const day: number = numberOr(el.day, 1);
    const startNode: number = numberOr(el.startNode, 1);
    const step: number = numberOr(el.step, 1);
    const nodeOk: boolean = startNode >= 1 || irregularNode || ownTime || declaredNodes.has(startNode);
    if (day < 1 || day > 7 || step < 1 || !nodeOk) {
      dropped.push(JSON.stringify(el).substring(0, 40));
      continue;
    }
    const colorMode: number = numberOr(el.colorMode, 0);
    courses.push(new CourseEntity({
      id: 0,
      groupId: el.groupId ?? '',
      tableId: tableId,
      fixedDate: parseFixedDate(el.fixedDate),
      courseName: el.name ?? el.courseName ?? parserText('parse_unnamed_course'),
      teacher: el.teacher ?? '',
      room: el.position ?? el.room ?? '',
      note: el.note ?? '',
      alias: el.alias ?? '',
      day: day,
      startNode: startNode,
      step: step,
      startWeek: numberOr(el.startWeek, 1),
      endWeek: numberOr(el.endWeek, 16),
      type: intOrZero(el.type) || 0,
      selectedWeeks: encodeSelectedWeeks(decodeSelectedWeeks(el.selectedWeeks ?? '') ?? new Set<number>()),
      color: el.color ?? defaultColor,
      colorMode: colorMode >= 0 && colorMode <= 2 ? colorMode : 0,
      isIrregularNode: irregularNode,
      ownTime: ownTime,
      startTime: ownTime ? ownStart : '',
      endTime: ownTime ? ownEnd : ''
    }));
  }
  return { courses: courses, dropped: dropped };
}

interface HarvestedTime {
  timeJson: string;
  nodesPerDay: number;
  periodTable: ParsedPeriodTable | null;
}

function losslessWakeUp(name: string, startDate: string, parsed: JsonCourses, harvested: HarvestedTime,
  maxWeek: number, importSourceJson: string, jwSchoolSourceJson: string, undeclared: TableField[]): ParseResult {
  let courseReach: number = 0;
  for (const course of parsed.courses) courseReach = Math.max(courseReach, course.startNode + course.step - 1);
  const declaredNodes: number = harvested.nodesPerDay;
  return {
    tableName: name, startDate: startDate, courses: parsed.courses, timeJson: harvested.timeJson,
    droppedLines: parsed.dropped,
    nodesPerDay: Math.max(declaredNodes, courseReach), maxWeek: maxWeek,
    periodTable: harvested.periodTable, importSourceJson: importSourceJson,
    jwSchoolSourceJson: jwSchoolSourceJson,
    undeclared: undeclared
  };
}

/** 来源里名称或开学日期为空时标为未写明 */
function undeclaredFields(name: string | undefined, startDate: string | undefined): TableField[] {
  const fields: TableField[] = [];
  if ((name ?? '').trim().length === 0) { fields.push(TableField.NAME); }
  if ((startDate ?? '').trim().length === 0) { fields.push(TableField.START_DATE); }
  return fields;
}

function harvestTimeFromTableInfo(root: ParsedRoot, tableName: string): HarvestedTime {
  const info: ParsedRoot | undefined = root.tableInfo;
  if (info === undefined) return { timeJson: '', nodesPerDay: 0, periodTable: null };
  const declared: number = intOrZero(info.nodesPerDay);
  const rawTime: string = info.time ?? '';
  if (rawTime.trim().length > 0) {
    try {
      const rows: TimeSlotRow[] = JSON.parse(rawTime) as TimeSlotRow[];
      let lastNode: number = 0;
      for (const row of rows) lastNode = Math.max(lastNode, intOrZero(row.node));
      if (lastNode > 0) {
        const nodes: number = Math.max(lastNode, declared);
        return { timeJson: rawTime, nodesPerDay: nodes,
          periodTable: new ParsedPeriodTable(0, tableName, nodes, rawTime) };
      }
    } catch (e) { /* WakeUp native timeList remains available below. */ }
  }
  const entries: ParsedTimeListEntry[] = info.timeList ?? [];
  const rows: TimeSlotRow[] = [];
  for (const entry of entries) {
    const node: number = intOrZero(entry.node);
    const start: string = normalizeIcsHm(entry.startTime ?? '');
    const end: string = normalizeIcsHm(entry.endTime ?? '');
    if (node >= 1 && start.length > 0 && end.length > 0 && start < end) {
      rows.push(new TimeSlotRow(node, start, end, ''));
    }
  }
  rows.sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  if (rows.length === 0) return { timeJson: '', nodesPerDay: declared, periodTable: null };
  const timeJson: string = buildTimeJsonFromRows(rows);
  const nodes: number = Math.max(rows[rows.length - 1].node, declared);
  return { timeJson: timeJson, nodesPerDay: nodes,
    periodTable: new ParsedPeriodTable(0, tableName, nodes, timeJson) };
}

function originalImportSource(text: string): string {
  try { return (JSON.parse(text) as ParsedRoot).tableInfo?.importSourceJson ?? ''; } catch (e) { return ''; }
}

function originalJwSchoolSource(text: string): string {
  try {
    const root: ParsedRoot = JSON.parse(text) as ParsedRoot;
    return root.tableInfo?.jwSchoolSourceJson ?? root.jwSchoolSourceJson ?? '';
  } catch (e) { return ''; }
}

function parseFixedDate(value: string | undefined): string | null {
  if (value === undefined || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const date: Date | null = parseIcsCalendarDate(value.replace(/-/g, ''));
  return date === null ? null : value;
}

// ─── ICS 日历解析 (RFC 5545) ──────────────────────────────
/**
 * 解析 ICS 日历文件 (RFC 5545)。
 * 每个 VEVENT 视为一节课，按 RRULE 展开成单双周处理。
 *
 * ICS week 解析完全实现（非 stub）：
 *   - 从 DTSTART 获取第一节课日期
 *   - 从 RRULE INTERVAL 推断周类型（单周/双周/每周）, 三周及以上逐周成行
 *   - 从 RRULE UNTIL 计算结束周
 *   - 从 RRULE COUNT 计算结束周
 */
function parseIcs(text: string, defaultTableId: number, defaultColor: string): ParseResult {
  // 先归一换行并展开折行(RFC 5545 §3.1), 后续按单行读取
  const unfolded: string = text.replace(/\r\n?/g, '\n').replace(/\n[ \t]/g, '');
  const header: string = unfolded.split('BEGIN:VEVENT')[0];
  const isSleepyIcs: boolean = /^PRODID:-\/\/Sleepy\/\//m.test(header);
  const events: IcsEvent[] = [];
  // 东北大学导出把一天分成若干教学块, 午休与晚间间隔不占节次; 节次与作息按块整表重建, 不逐事件收割
  const isNeuIcs: boolean = /^PRODID:.*NEU_Wisedu2Wakeup/im.test(unfolded);
  const neuBlocks: NeuBlock[] = isNeuIcs ? analyzeNeuBlocks(unfolded) : [];
  const nodeTimes: Map<number, [string, string]> = new Map<number, [string, string]>();
  const rawEvents: string[] = unfolded.split('BEGIN:VEVENT').slice(1);
  for (const rawEvent of rawEvents) {
    const end = rawEvent.indexOf('END:VEVENT');
    const block = end > 0 ? rawEvent.substring(0, end) : rawEvent;

    const summary: string = unescapeIcsLines(extractIcsField(block, 'SUMMARY') ?? '').join(' ');
    if (!summary) continue;

    const location: string = unescapeIcsLines(extractIcsField(block, 'LOCATION') ?? '').join(' ');
    const description = extractIcsField(block, 'DESCRIPTION') ?? '';

    // 第 2/3/4 行分别是教室、教师、自定义时间
    const descLines: string[] = unescapeIcsLines(description);
    const explicitNode: [number, number] | null = extractIcsExplicitNode(description);
    const timeInfo: [number, number] | null = explicitNode !== null ? explicitNode :
      (isNeuIcs ? neuSpanFor(neuBlocks, block) : extractIcsTime(block));
    if (!timeInfo) continue;
    const startNode: number = timeInfo[0];
    const step: number = timeInfo[1];

    const day = extractIcsDayOfWeek(block);
    if (day === null) continue;

    const firstDate: Date | null = extractIcsCalendarDate(block);
    if (firstDate === null) continue;
    const rrule: string = extractIcsField(block, 'RRULE') ?? '';
    const interval: number = icsInterval(rrule);
    // 只有起始时间本身是 UTC 时才换算 UNTIL; 本地起始时间配的 UNTIL 日期按字面取
    const utcStart: boolean = (extractIcsField(block, 'DTSTART') ?? '').endsWith('Z');
    const untilMatch: RegExpExecArray | null = /UNTIL=(\d{8}(?:T\d{6}Z?)?)/.exec(rrule);
    const untilDate: Date = untilMatch === null ? icsCountEndDate(rrule, firstDate) :
      (parseIcsCalendarDate((utcStart ? localIcsStamp(untilMatch[1]) : untilMatch[1]).substring(0, 8)) ?? firstDate);
    const deltaDays: number = Math.round((untilDate.getTime() - firstDate.getTime()) / 86400000);
    const lastDate: Date = addLocalDays(firstDate, deltaDays - deltaDays % 7);
    const ownFlag: boolean = icsText(block, 'X-SLEEPY-OWN-TIME') === 'TRUE';
    if (!isNeuIcs && !ownFlag && icsText(block, 'X-SLEEPY-NO-TIME') !== 'TRUE') {
      harvestIcsNodeTimes(block, startNode, step, nodeTimes);
    }

    const sleepyTeacher: string | null = icsText(block, 'X-SLEEPY-TEACHER');
    // 旧版 Sleepy 导出省略空的教室和教师行, 不能按行号读, 改按内容识别
    const legacyRest: string[] | null = isSleepyIcs && sleepyTeacher === null && explicitNode !== null
      ? descLines.slice(1).map((line: string): string => line.trim()).filter((line: string): boolean => line.length > 0)
      : null;
    let teacher: string = '';
    if (sleepyTeacher !== null) {
      teacher = sleepyTeacher;
    } else if (legacyRest !== null) {
      const others: string[] = legacyRest.filter((line: string): boolean => !ICS_TIME_LINE.test(line));
      const roomIndex: number = location.trim().length > 0 ? others.indexOf(location.trim()) : -1;
      if (roomIndex >= 0) others.splice(roomIndex, 1);
      teacher = others.length > 0 ? others[0] : '';
    } else if (descLines.length >= 3) {
      teacher = descLines[2].trim();
    } else if (description.startsWith('老师：') || description.startsWith('老师:')) {
      teacher = descLines.join(' ').substring(3).trim();
    }
    let room: string = location;
    if (isSleepyIcs && (sleepyTeacher !== null || legacyRest !== null)) {
      room = icsText(block, 'LOCATION') ?? '';
    } else if (descLines.length >= 2 && descLines[1].trim().length > 0) {
      room = descLines[1].trim();
    } else if (location.length > 0 && teacher.length > 0 && location.endsWith(teacher)) {
      room = location.substring(0, location.length - teacher.length).trim();
    }
    // 自定义时间: 新版看 X-SLEEPY-OWN-TIME 并取事件起止时间, 旧版看 DESCRIPTION 里的时间行
    let ownMatch: RegExpExecArray | null = null;
    for (const line of legacyRest ?? descLines.slice(3)) {
      ownMatch = ownMatch ?? ICS_TIME_LINE.exec(line.trim());
    }
    let ownStart: string = ownMatch !== null ? ownMatch[1] : '';
    let ownEnd: string = ownMatch !== null ? ownMatch[2] : '';
    // 没写节次的外部日历: 节次只能估算, 实际起止时间按自定义时间保留
    if ((explicitNode === null && !isNeuIcs) || ownFlag) {
      const start: string = normalizeIcsHm(extractIcsDateTime(block, 'DTSTART')?.split('T')[1]?.substring(0, 4) ?? '');
      const end: string = normalizeIcsHm(extractIcsDateTime(block, 'DTEND')?.split('T')[1]?.substring(0, 4) ?? '');
      if (start.length > 0 && end.length > 0 && start < end) {
        ownStart = start;
        ownEnd = end;
      }
    }

    events.push({ name: summary, day: day, startNode: startNode, step: step, teacher: teacher, room: room,
      firstDate: firstDate, lastDate: lastDate, interval: interval,
      ownStart: ownStart, ownEnd: ownEnd, note: icsText(block, 'X-SLEEPY-NOTE') ?? '',
      fixedDate: parseFixedDate(icsText(block, 'X-SLEEPY-FIXED-DATE')?.trim()),
      weeksMarker: icsText(block, 'X-SLEEPY-WEEKS') ?? '' });
  }
  const calendarName: string = (icsText(header, 'X-WR-CALNAME') ?? '').trim();
  if (events.length === 0) {
    return { tableName: parserText('parse_imported_format_table', 'ICS'), startDate: DateUtils.fullDate(new Date()), courses: [],
      undeclared: calendarName.length > 0 ? [] : [TableField.NAME] };
  }
  let earliest: Date = events[0].firstDate;
  for (const event of events) if (event.firstDate.getTime() < earliest.getTime()) earliest = event.firstDate;
  // 锚点: 优先用导出时写下的开学日期, 否则取最早一次课, 归到所在周的周一
  const declaredStart: string | null = parseFixedDate(icsText(header, 'X-SLEEPY-START-DATE')?.trim());
  const anchor: Date = mondayOfDate(
    (declaredStart === null ? null : parseIcsCalendarDate(declaredStart.replace(/-/g, ''))) ?? earliest);
  const groups: Map<string, IcsEvent[]> = new Map<string, IcsEvent[]>();
  // 隔周与每周、备注、固定日期、指定周集合不同的事件各自成组; 带周集合标记的组另按教室区分
  for (const event of events) {
    const key: string = JSON.stringify([event.name, event.day, event.startNode, event.step, event.teacher,
      event.ownStart, event.ownEnd, event.interval, event.note, event.fixedDate, event.weeksMarker,
      event.weeksMarker.length > 0 ? event.room : '']);
    const list: IcsEvent[] = groups.get(key) ?? [];
    list.push(event);
    groups.set(key, list);
  }
  const courses: CourseEntity[] = [];
  for (const group of groups.values()) {
    group.sort((a: IcsEvent, b: IcsEvent): number => {
      const aw: number = icsWeekOf(anchor, a.firstDate);
      const bw: number = icsWeekOf(anchor, b.firstDate);
      return aw - bw || a.lastDate.getTime() - b.lastDate.getTime() || a.room.localeCompare(b.room);
    });
    const emit = (startWeek: number, endWeek: number, type: number, room: string, source: IcsEvent,
      selectedWeeks: string = ''): void => {
      courses.push(new CourseEntity({ id: 0, groupId: '', tableId: defaultTableId, courseName: source.name,
        teacher: source.teacher, room: room, note: source.note, fixedDate: source.fixedDate, day: source.day, startNode: source.startNode,
        step: source.step, startWeek: startWeek, endWeek: endWeek, type: type, color: defaultColor,
        ownTime: source.ownStart.length > 0 && source.ownEnd.length > 0,
        startTime: source.ownStart, endTime: source.ownEnd, selectedWeeks: selectedWeeks }));
    };
    const lead: IcsEvent = group[0];
    if (lead.weeksMarker.length > 0) {
      // 指定周次: 以实际存在的事件周还原
      const weeks: Set<number> = new Set<number>();
      for (const event of group) {
        const week: number = icsWeekOf(anchor, event.firstDate);
        if (week > 0) weeks.add(week);
      }
      if (weeks.size > 0) {
        const marked: number[] = Array.from(weeks);
        emit(marked[0], marked[marked.length - 1], 3, lead.room, lead, encodeSelectedWeeks(weeks));
        continue;
      }
    }
    if (lead.fixedDate !== null) {
      emit(icsWeekOf(anchor, lead.firstDate), icsWeekOf(anchor, group[group.length - 1].lastDate), 0, lead.room, lead);
      continue;
    }
    if (lead.interval === 2) {
      // 隔周事件按起始周奇偶定单双周; 同教室且正好隔两周衔接的段合并, 中间有空档的保持独立行。
      // 合并后仍只发生一次的按普通单周次处理。
      let source: IcsEvent = lead;
      let from: number = icsWeekOf(anchor, lead.firstDate);
      let to: number = icsWeekOf(anchor, lead.lastDate);
      for (const event of group.slice(1)) {
        const nextFrom: number = icsWeekOf(anchor, event.firstDate);
        const nextTo: number = icsWeekOf(anchor, event.lastDate);
        if (event.room === source.room && nextFrom % 2 === from % 2 && nextFrom - to <= 2) {
          to = Math.max(to, nextTo);
          continue;
        }
        emit(from, to, from === to ? 0 : (from % 2 !== 0 ? 1 : 2), source.room, source);
        source = event;
        from = nextFrom;
        to = nextTo;
      }
      emit(from, to, from === to ? 0 : (from % 2 !== 0 ? 1 : 2), source.room, source);
      continue;
    }
    const list: IcsEvent[] = [];
    for (const event of group) {
      const startWeek: number = icsWeekOf(anchor, event.firstDate);
      const endWeek: number = icsWeekOf(anchor, event.lastDate);
      if (event.interval > 2 && endWeek > startWeek) {
        // 周类型表达不了三周及以上的间隔, 逐个发生周成行
        for (let week: number = startWeek; week <= endWeek; week += event.interval) {
          emit(week, week, 0, event.room, event);
        }
      } else {
        list.push(event);
      }
    }
    if (list.length === 0) continue;
    const first: IcsEvent = list[0];
    const spans: [number, number][] = list.map((e: IcsEvent): [number, number] =>
      [icsWeekOf(anchor, e.firstDate), icsWeekOf(anchor, e.lastDate)]);
    let contiguous: boolean = true;
    for (let i: number = 1; i < spans.length; i++) if (spans[i][0] - spans[i - 1][1] !== 1) contiguous = false;
    const allSingleSameParitySpaced2: boolean = spans.every((span: [number, number]): boolean => span[0] === span[1]) &&
      spans.every((span: [number, number]): boolean => span[0] % 2 === spans[0][0] % 2) &&
      spans.every((span: [number, number], index: number): boolean => index === 0 || span[0] - spans[index - 1][0] === 2);
    if (spans.length === 1) emit(spans[0][0], spans[0][1], 0, first.room, first);
    else if (contiguous) emit(spans[0][0], spans[spans.length - 1][1], 0, first.room, first);
    else if (allSingleSameParitySpaced2) {
      emit(spans[0][0], spans[spans.length - 1][0], spans[0][0] % 2 === 1 ? 1 : 2, first.room, first);
    } else {
      let currentRoom: string = '';
      let currentStart: number = 0;
      let currentEnd: number = 0;
      for (let i: number = 0; i < list.length; i++) {
        if (currentStart > 0 && list[i].room === currentRoom && spans[i][0] <= currentEnd + 1) {
          currentEnd = Math.max(currentEnd, spans[i][1]);
        } else {
          if (currentStart > 0) emit(currentStart, currentEnd, 0, currentRoom, first);
          currentRoom = list[i].room; currentStart = spans[i][0]; currentEnd = spans[i][1];
        }
      }
      if (currentStart > 0) emit(currentStart, currentEnd, 0, currentRoom, first);
    }
  }
  const timeRows: TimeSlotRow[] = [];
  const timeMap: Map<number, [string, string]> = isNeuIcs ? buildNeuTimetable(neuBlocks) : nodeTimes;
  const nodes: number[] = Array.from(timeMap.keys()).sort((a: number, b: number): number => a - b);
  for (const node of nodes) {
    const value: [string, string] | undefined = timeMap.get(node);
    if (value !== undefined) timeRows.push(new TimeSlotRow(node, value[0], value[1], ''));
  }
  let declaredNodes: number = nodes.length > 0 ? nodes[nodes.length - 1] : 0;
  let courseReach: number = 0;
  for (const course of courses) courseReach = Math.max(courseReach, course.startNode + course.step - 1);
  // 文件写明总周数时采用, 课程结束周更晚则以课程为准; 没有写明保持 0
  let maxWeek: number = Math.max(0, intOrZero((icsText(header, 'X-SLEEPY-MAX-WEEK') ?? '').trim()));
  if (maxWeek > 0) {
    for (const course of courses) maxWeek = Math.max(maxWeek, course.endWeek);
  }
  return {
    tableName: calendarName.length > 0 ? calendarName : parserText('parse_imported_format_table', 'ICS'),
    maxWeek: maxWeek,
    // 周次按锚点推算, 开学日期不能换成原课表的, 所以不标未写明
    undeclared: calendarName.length > 0 ? [] : [TableField.NAME],
    startDate: localDateText(anchor),
    courses: courses,
    timeJson: buildTimeJsonFromRows(timeRows),
    nodesPerDay: Math.max(declaredNodes, courseReach)
  };
}

export interface IcsSlotKey { name: string; day: number; node: number; step: number; teacher: string; }
interface IcsEvent {
  name: string; day: number; startNode: number; step: number; teacher: string; room: string;
  firstDate: Date; lastDate: Date; interval: number; ownStart: string; ownEnd: string;
  note: string; fixedDate: string | null; weeksMarker: string;
}

/** DESCRIPTION 里单独成行的自定义时间 */
const ICS_TIME_LINE: RegExp = /^(\d{1,2}:\d{2})-(\d{1,2}:\d{2})$/;

function parseIcsCalendarDate(text: string): Date | null {
  if (!/^\d{8}$/.test(text)) return null;
  const year: number = parseInt(text.substring(0, 4), 10);
  const month: number = parseInt(text.substring(4, 6), 10);
  const day: number = parseInt(text.substring(6, 8), 10);
  const date: Date = new Date(year, month - 1, day, 12, 0, 0, 0);
  return date.getFullYear() === year && date.getMonth() === month - 1 && date.getDate() === day ? date : null;
}

function extractIcsCalendarDate(block: string): Date | null {
  const value: string | null = extractIcsDateTime(block, 'DTSTART');
  return value === null ? null : parseIcsCalendarDate(value.split('T')[0].substring(0, 8));
}

/** RRULE 的重复间隔, 缺省或无效时为 1 */
function icsInterval(rrule: string): number {
  const match: RegExpExecArray | null = /(?:^|;)INTERVAL=(\d+)/.exec(rrule);
  return match === null ? 1 : Math.max(1, parseInt(match[1], 10));
}

/** 每周重复且只给 COUNT 时, 推出最后一次所在周的同一星期几; 没有 COUNT 返回首日 */
function icsCountEndDate(rrule: string, firstDate: Date): Date {
  const count: RegExpExecArray | null = /(?:^|;)COUNT=(\d+)/.exec(rrule);
  if (count === null || !/FREQ=WEEKLY/.test(rrule)) return firstDate;
  const byDay: RegExpExecArray | null = /(?:^|;)BYDAY=([^;]+)/.exec(rrule);
  // BYDAY 列多天时 COUNT 按次数计, 要先折算成周数
  const perWeek: number = byDay === null ? 1 : byDay[1].split(',').length;
  const weeks: number = Math.ceil(parseInt(count[1], 10) / perWeek);
  if (weeks < 1) return firstDate;
  return addLocalDays(firstDate, (weeks - 1) * icsInterval(rrule) * 7);
}

/** 带 Z 的 UTC 时间换算成本地 yyyyMMddTHHmmss; 其余原样返回 */
function localIcsStamp(value: string): string {
  const m: RegExpExecArray | null = /^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?Z$/.exec(value);
  if (m === null) return value;
  const date: Date = new Date(Date.UTC(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10),
    parseInt(m[4], 10), parseInt(m[5], 10)));
  const two = (n: number): string => String(n).padStart(2, '0');
  return `${date.getFullYear()}${two(date.getMonth() + 1)}${two(date.getDate())}` +
    `T${two(date.getHours())}${two(date.getMinutes())}00`;
}

/** DTSTART / DTEND 的本地时间文本 */
function extractIcsDateTime(block: string, name: string): string | null {
  const value: string | null = extractIcsField(block, name);
  return value === null ? null : localIcsStamp(value);
}

function addLocalDays(date: Date, days: number): Date {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate() + days, 12, 0, 0, 0);
}

function mondayOfDate(date: Date): Date {
  const day: number = date.getDay() === 0 ? 7 : date.getDay();
  return addLocalDays(date, 1 - day);
}

function icsWeekOf(anchor: Date, date: Date): number {
  return Math.floor((Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) -
    Date.UTC(anchor.getFullYear(), anchor.getMonth(), anchor.getDate())) / 604800000) + 1;
}

function localDateText(date: Date): string {
  return `${String(date.getFullYear()).padStart(4, '0')}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}

function normalizeIcsHm(value: string): string {
  const match: RegExpExecArray | null = /(\d{1,2}):?(\d{2})/.exec(value.trim());
  if (match === null) return '';
  const hour: number = parseInt(match[1], 10);
  const minute: number = parseInt(match[2], 10);
  return hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59
    ? `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}` : '';
}

function harvestIcsNodeTimes(block: string, startNode: number, step: number,
  out: Map<number, [string, string]>): void {
  const dtstart: string | null = extractIcsDateTime(block, 'DTSTART');
  const dtend: string | null = extractIcsDateTime(block, 'DTEND');
  if (dtstart === null || dtend === null) return;
  const start: string = normalizeIcsHm(dtstart.split('T')[1]?.substring(0, 6) ?? '');
  const end: string = normalizeIcsHm(dtend.split('T')[1]?.substring(0, 6) ?? '');
  if (start.length === 0 || end.length === 0 || start >= end) return;
  const endNode: number = startNode + step - 1;
  if (step <= 2) {
    for (let node: number = startNode; node <= endNode; node++) {
      const previous: [string, string] | undefined = out.get(node);
      out.set(node, [node === startNode ? start : (previous?.[0] ?? start),
        node === endNode ? end : (previous?.[1] ?? end)]);
    }
  } else {
    const first: [string, string] | undefined = out.get(startNode);
    const last: [string, string] | undefined = out.get(endNode);
    out.set(startNode, [start, first?.[1] ?? end]);
    out.set(endNode, [last?.[0] ?? start, end]);
  }
}

/** 东北大学教学块: 起止分钟数与它占用的节次 */
interface NeuBlock { start: number; end: number; nodeCount: number; firstNode: number; }

/** 事件起止时刻在当天的分钟数; 缺失或无法解析返回 null */
function icsEventMinutes(block: string): [number, number] | null {
  const dtstart: string | null = extractIcsDateTime(block, 'DTSTART');
  const dtend: string | null = extractIcsDateTime(block, 'DTEND');
  if (dtstart === null || dtend === null) return null;
  try {
    const start: [number, number] = parseIcsTimeOfDay(dtstart.split('T')[1]?.substring(0, 6) ?? '');
    const end: [number, number] = parseIcsTimeOfDay(dtend.split('T')[1]?.substring(0, 6) ?? '');
    return [start[0] * 60 + start[1], end[0] * 60 + end[1]];
  } catch (e) {
    return null;
  }
}

/**
 * 每个开始时刻对应一个原子块, 终点取该时刻最早的结束(更晚的结束属于连排课)。
 * 块宽按每节 50 分钟四舍五入, 节次跨块累加。
 */
function analyzeNeuBlocks(text: string): NeuBlock[] {
  const ends: Map<number, number> = new Map<number, number>();
  for (const rawEvent of text.split('BEGIN:VEVENT').slice(1)) {
    const end: number = rawEvent.indexOf('END:VEVENT');
    const times: [number, number] | null = icsEventMinutes(end > 0 ? rawEvent.substring(0, end) : rawEvent);
    // 起不早于止的事件不参与推导教学块, 但仍按起点块落节次
    if (times === null || times[0] >= times[1]) continue;
    ends.set(times[0], Math.min(ends.get(times[0]) ?? times[1], times[1]));
  }
  const starts: number[] = Array.from(ends.keys()).sort((a: number, b: number): number => a - b);
  const blocks: NeuBlock[] = [];
  let firstNode: number = 1;
  for (const start of starts) {
    const end: number = ends.get(start) ?? start;
    const nodeCount: number = Math.max(1, Math.round((end - start) / 50));
    blocks.push({ start: start, end: end, nodeCount: nodeCount, firstNode: firstNode });
    firstNode += nodeCount;
  }
  return blocks;
}

/** 终点正好是后面某块的终点时跨块取节次, 否则按起点块的每节时长折算 */
function neuSpanFor(blocks: NeuBlock[], block: string): [number, number] | null {
  const times: [number, number] | null = icsEventMinutes(block);
  if (times === null) return null;
  const i: number = blocks.findIndex((b: NeuBlock): boolean => b.start === times[0]);
  if (i < 0) return null;
  const from: NeuBlock = blocks[i];
  const j: number = blocks.findIndex((b: NeuBlock): boolean => b.end === times[1]);
  if (j > i) return [from.firstNode, blocks[j].firstNode + blocks[j].nodeCount - from.firstNode];
  const perNode: number = (from.end - from.start) / from.nodeCount;
  return [from.firstNode, Math.max(1, Math.round((times[1] - times[0]) / perNode))];
}

/** 块内均分出每节起止, 块间空档不产生节次 */
function buildNeuTimetable(blocks: NeuBlock[]): Map<number, [string, string]> {
  const out: Map<number, [string, string]> = new Map<number, [string, string]>();
  const clock = (seconds: number): string => {
    const minutes: number = Math.floor(Math.round(seconds) / 60);
    return `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}`;
  };
  for (const block of blocks) {
    const perNode: number = (block.end - block.start) * 60 / block.nodeCount;
    for (let k: number = 0; k < block.nodeCount; k++) {
      out.set(block.firstNode + k,
        [clock(block.start * 60 + k * perNode), clock(block.start * 60 + (k + 1) * perNode)]);
    }
  }
  return out;
}

function extractIcsField(block: string, name: string): string | null {
  // ICS 字段可能折行 (下一行以空格开头)
  const regex = new RegExp(`^${name}(?:;[^:]*)?:(.*(?:\\n .*)*)`, 'm');
  const match = regex.exec(block);
  if (!match || match.length < 2) return null;
  return match[1].replace(/\n /g, '').trim();
}

/** 取字段并还原转义, 没有该字段返回 null */
function icsText(block: string, name: string): string | null {
  const value: string | null = extractIcsField(block, name);
  return value === null ? null : unescapeIcsLines(value).join('\n');
}

/** 按 ICS 文本规则还原转义 (反斜杠、逗号、分号), 按转义换行切成多行 */
function unescapeIcsLines(value: string): string[] {
  const lines: string[] = [];
  let line: string = '';
  for (let i: number = 0; i < value.length; i++) {
    const c: string = value.charAt(i);
    const next: string = value.charAt(i + 1);
    if (c === '\\' && (next === 'n' || next === 'N')) {
      lines.push(line);
      line = '';
      i++;
    } else if (c === '\\' && (next === '\\' || next === ',' || next === ';')) {
      line += next;
      i++;
    } else {
      line += c;
    }
  }
  lines.push(line);
  return lines;
}

/** DESCRIPTION 里的「第X - Y节」显式节次 (对齐 Android extractIcsNode, 导出端 exportIcs 写入) */
function extractIcsExplicitNode(description: string): [number, number] | null {
  const m: RegExpExecArray | null = /第\s*(\d+)\s*[-~－–]\s*(\d+)\s*节/.exec(description);
  if (m === null) {
    return null;
  }
  const first: number = parseInt(m[1], 10);
  const last: number = parseInt(m[2], 10);
  if (isNaN(first) || isNaN(last) || first < 1 || last < first) {
    return null;
  }
  return [first, last - first + 1];
}

/** 从 DTSTART 提取节次（默认按 55min/节估算，8:00 对应第 1 节） */
function extractIcsTime(block: string): [number, number] | null {
  const dtstart = extractIcsDateTime(block, 'DTSTART');
  if (!dtstart) return null;
  const dtend = extractIcsDateTime(block, 'DTEND');
  if (!dtend) return null;
  try {
    const start = parseIcsTimeOfDay(dtstart.split('T')[1]?.substring(0, 6) ?? '');
    const end = parseIcsTimeOfDay(dtend.split('T')[1]?.substring(0, 6) ?? '');
    const startMin = start[0] * 60 + start[1];
    const endMin = end[0] * 60 + end[1];
    const duration = endMin - startMin;
    const startNode = Math.floor((startMin - 480) / 55) + 1; // 8:00 = 第 1 节
    const step = Math.max(1, Math.floor(duration / 55));
    return [Math.max(1, startNode), step];
  } catch (e) {
    console.error('ScheduleParser: parseIcsTimeNode failed', e);
    return null;
  }
}

function parseIcsTimeOfDay(s: string): [number, number] {
  if (s.length < 4) throw new Error('Invalid time');
  const hour = parseInt(s.substring(0, 2));
  const minute = parseInt(s.substring(2, 4));
  if (isNaN(hour) || isNaN(minute)) throw new Error('Invalid time');
  return [hour, minute];
}

/** 从 DTSTART 或 BYDAY 提取星期几。优先从 DTSTART 推算（最可靠） */
function extractIcsDayOfWeek(block: string): number | null {
  // 1) 优先从 DTSTART 的日期推算星期几
  const dtstart = extractIcsDateTime(block, 'DTSTART');
  if (dtstart) {
    const dateStr = dtstart.split('T')[0]?.substring(0, 8) ?? ''; // yyyyMMdd
    if (dateStr.length === 8) {
      try {
        const y = parseInt(dateStr.substring(0, 4));
        const m = parseInt(dateStr.substring(4, 6));
        const d = parseInt(dateStr.substring(6, 8));
        const date = new Date(y, m - 1, d);
        let dow = date.getDay(); // 0=Sun..6=Sat
        dow = dow === 0 ? 7 : dow; // 1=Mon..7=Sun
        if (dow >= 1 && dow <= 7) return dow;
      } catch (e) {
        console.error('ScheduleParser: parse date/icsDayOfWeek failed', e);
      }
    }
  }
  // 2) 退而求其次：找 RRULE.BYDAY
  const rrule = extractIcsField(block, 'RRULE');
  if (!rrule) return null;
  const match = /BYDAY=([A-Z]{2})/.exec(rrule);
  if (!match || match.length < 2) return null;
  const dayMap: Record<string, number> = {
    'MO': 1, 'TU': 2, 'WE': 3, 'TH': 4,
    'FR': 5, 'SA': 6, 'SU': 7
  };
  return dayMap[match[1]] ?? null;
}

/**
 * 从 ICS VEVENT 块中解析周次信息（完整实现，非 stub）。
 *
 * 逻辑：
 *   1. 解析 DTSTART 日期作为第一节课的锚点日期
 *   2. 解析 RRULE 中的 INTERVAL（重复间隔）→ 推断 type：
 *      - INTERVAL=1 → type=0 (每周)
 *      - INTERVAL=2 → type=1 (单周，默认奇数) 或 type=2 (双周)，
 *        根据 DTSTART 所在的学期周次奇偶性决定
 *   3. 解析 RRULE 中的 UNTIL → 计算 startWeek 与 endWeek 的跨度
 *   4. 解析 RRULE 中的 COUNT → endWeek = startWeek + (COUNT-1) * INTERVAL
 *   5. 若无法解析，默认 startWeek=1, endWeek=16, type=0
 *
 * @returns [startWeek, endWeek, type] 或 null（使用默认值）
 */
function extractIcsWeeks(block: string): [number, number, number] | null {
  const dtstart = extractIcsDateTime(block, 'DTSTART');
  const rrule = extractIcsField(block, 'RRULE');

  let startWeek = 1;
  let endWeek = 16;
  let type = 0;

  // ── 解析 DTSTART 日期（锚点） ──
  let firstDate: Date | null = null;
  if (dtstart) {
    const dateStr = dtstart.split('T')[0]?.substring(0, 8) ?? '';
    if (dateStr.length === 8) {
      try {
        const y = parseInt(dateStr.substring(0, 4));
        const m = parseInt(dateStr.substring(4, 6));
        const d = parseInt(dateStr.substring(6, 8));
        firstDate = new Date(y, m - 1, d);
      } catch (e) {
        console.error('ScheduleParser: parse date/icsDayOfWeek failed', e);
      }
    }
  }

  // ── 解析 RRULE ──
  if (rrule) {
    // 检查 FREQ 是否为 WEEKLY（否则不是课程表 ICS）
    if (!/FREQ[=;]WEEKLY/i.test(rrule)) {
      // 非 WEEKLY 频率（如 DAILY, MONTHLY），使用默认值
      return [startWeek, endWeek, type];
    }

    // 1) INTERVAL → type
    const interval = Math.max(1, parseIcsRruleInt(rrule, 'INTERVAL', 1));

    if (interval === 1) {
      type = 0; // 每周
    } else if (interval === 2) {
      // 双周：需要判断是单周还是双周
      if (firstDate) {
        // 用 DTSTART 日期的 ISO week number 的奇偶性判断
        // 注意：此处使用学期第一周的概念；由于无学期起始日，
        // 用 DTSTART 自身所在周的奇偶性作为启发式
        const weekNum = getISOWeekNumber(firstDate);
        type = (weekNum % 2 === 1) ? 1 : 2; // 奇数周→单周，偶数周→双周
      } else {
        type = 1; // 默认单周
      }
    } else if (interval > 2) {
      type = 0; // 不常见，视为每周
    }

    // 2) UNTIL → endWeek
    const untilMatch = /UNTIL[=;](\d{8})/i.exec(rrule);
    if (untilMatch && firstDate) {
      const uStr = untilMatch[1];
      try {
        const uy = parseInt(uStr.substring(0, 4));
        const um = parseInt(uStr.substring(4, 6));
        const ud = parseInt(uStr.substring(6, 8));
        const untilDate = new Date(uy, um - 1, ud);

        // 计算从 DTSTART 到 UNTIL 跨越了多少个 INTERVAL 周期
        const diffMs = untilDate.getTime() - firstDate.getTime();
        const diffDays = Math.max(0, diffMs) / (1000 * 60 * 60 * 24);
        // 总周数 = 天数/7 + 1（包含首尾周）
        const totalWeeks = Math.floor(diffDays / 7) + 1;
        // 实际发生次数 = ceil(totalWeeks / interval)
        const occurrences = Math.ceil(totalWeeks / interval);
        endWeek = startWeek + (occurrences - 1) * interval;
        endWeek = Math.max(1, endWeek);
      } catch (e) {
        console.error('ScheduleParser: untilDate parse failed, keeping default', e);
      }
    } else {
      // 3) COUNT → endWeek
      const countMatch = /COUNT[=;](\d+)/i.exec(rrule);
      if (countMatch) {
        const count = parseInt(countMatch[1]);
        if (!isNaN(count) && count > 0) {
          endWeek = startWeek + (count - 1) * Math.max(1, interval);
          endWeek = Math.max(1, endWeek);
        }
      }
    }
  }

  return [startWeek, endWeek, type];
}

/**
 * 从 RRULE 字符串中提取整数参数值。
 * 例如: parseIcsRruleInt("FREQ=WEEKLY;INTERVAL=2;COUNT=16", "INTERVAL", 1) → 2
 *
 * @param rrule  RRULE 字段值
 * @param key    参数名（大小写不敏感）
 * @param defaultVal 未找到时的默认值
 * @returns      解析出的整数值或默认值
 */
function parseIcsRruleInt(rrule: string, key: string, defaultVal: number): number {
  const regex = new RegExp(`${key}[=;](\\d+)`, 'i');
  const match = regex.exec(rrule);
  if (match && match.length >= 2) {
    const v = parseInt(match[1]);
    return isNaN(v) ? defaultVal : v;
  }
  return defaultVal;
}

/**
 * 计算日期的 ISO 8601 周数 (1-53)。
 * 用于根据 DTSTART 判断奇偶周。
 */
function getISOWeekNumber(date: Date): number {
  const d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
  const dayNum = d.getUTCDay() || 7; // 周日=7
  d.setUTCDate(d.getUTCDate() + 4 - dayNum);
  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  return Math.ceil(((d.getTime() - yearStart.getTime()) / 86400000 + 1) / 7);
}

// ─── 简化纯文本格式 ───────────────────────────────────────
/**
 * 作息表专用标识 — <<<SLEEPY-TIME-BEGIN>>> / <<<SLEEPY-TIME-END>>> 之间只放作息行。
 * 对齐 Android ScheduleParser.kt timeMarkerRegex: 大小写、2-4 个任意括号、-/_/空格变体都兼容。
 * SLEEPY 后紧跟的是 "-TIME-"，不会被 extractMarkedBody 的主 SLEEPY-BEGIN/END 标识误吞。
 */
function timeMarkerRegex(kind: string): RegExp {
  return new RegExp(`[<{(]{2,4}\\s*SLEEPY\\s*[-_ ]?\\s*TIME\\s*[-_ ]?\\s*${kind}\\s*[>})]{2,4}`, 'i');
}

/**
 * 节次时间表行 — "时间表 1 08:00 09:35" / "第1节 08:00-09:35" / "1 08:00~09:35"。
 * 对齐 Android timeTableRegex：捕获起止节次与起止钟点。
 */
function matchTimeTableLine(line: string): RegExpExecArray | null {
  const regex = new RegExp('^\\s*(?:时间表|节次|第)?\\s*(\\d{1,2})(?:\\s*[-–]\\s*(\\d{1,2}))?\\s*节?\\s*[\\s:：]*\\s*(\\d{1,2}):(\\d{2})\\s*[-–~～至\\s]+\\s*(\\d{1,2}):(\\d{2})\\s*$');
  return regex.exec(line.trim());
}

/**
 * 切出作息块。返回 [剩余课程文本, 作息块文本]。对齐 Android extractTimeBlock:
 * - 有 TIME-BEGIN 且有 TIME-END: 两者之间整段视为作息块。
 * - 只有 TIME-BEGIN: 从标识后连续吞作息行(含空行), 首个不匹配行起归还正文
 *   — 自愈"AI 忘写 TIME-END"的场景, 课程行不会被吃进作息块。
 * - 没有 TIME 标识: 原文整段返回, 作息块为空(走裸行兼容路径)。
 */
function extractTimeBlock(text: string): [string, string] {
  const beginM = timeMarkerRegex('begin').exec(text);
  if (beginM === null) return [text, ''];
  const afterBegin = text.substring(beginM.index + beginM[0].length);
  const endM = timeMarkerRegex('end').exec(afterBegin);
  if (endM !== null) {
    const block = afterBegin.substring(0, endM.index);
    const rest = afterBegin.substring(endM.index + endM[0].length);
    return [rest, block];
  }
  const afterLines = afterBegin.split(/\r?\n/);
  let cut = 0;
  while (cut < afterLines.length) {
    const l = afterLines[cut];
    if (l.trim().length === 0 || matchTimeTableLine(l) !== null) {
      cut++;
    } else {
      break;
    }
  }
  const blockLines: string[] = [];
  const restLines: string[] = [];
  for (let i = 0; i < afterLines.length; i++) {
    if (i < cut) {
      if (afterLines[i].trim().length > 0) blockLines.push(afterLines[i]);
    } else {
      restLines.push(afterLines[i]);
    }
  }
  return [restLines.join('\n'), blockLines.join('\n')];
}

/**
 * "08:00-09:35" / "08:00~09:35" / "08:00 09:35" → [起, 止] "HH:mm"; 非法返回 null。
 * 对齐 Android parseTimeRange，用于课程行的「非标准时间」尾列(issue#55)。
 */
function parseOwnTimeRange(s: string): [string, string] | null {
  const regex = new RegExp('(\\d{1,2}):(\\d{2})\\s*[-–~～至\\s]+\\s*(\\d{1,2}):(\\d{2})');
  const m = regex.exec(s);
  if (m === null) return null;
  const sh = parseInt(m[1]);
  const sm = parseInt(m[2]);
  const eh = parseInt(m[3]);
  const em = parseInt(m[4]);
  if (isNaN(sh) || isNaN(sm) || isNaN(eh) || isNaN(em)) return null;
  if (sh * 60 + sm >= eh * 60 + em) return null;
  const startStr = (sh < 10 ? '0' + sh : String(sh)) + ':' + (sm < 10 ? '0' + sm : String(sm));
  const endStr = (eh < 10 ? '0' + eh : String(eh)) + ':' + (em < 10 ? '0' + em : String(em));
  return [startStr, endStr];
}

/** 区间反写(16-1)自动排序为 (1,16)。对齐 Android sortRange。 */
function sortRange(p: [number, number]): [number, number] {
  return p[0] <= p[1] ? p : [p[1], p[0]];
}

/**
 * 解析简化的纯文本格式：
 * 一行一课，字段间用制表符、全角逗号或空格分隔。
 *
 * 示例:
 * ```
 * 高等数学\t张三\tA101\t1\t1-2\t1-16\t0
 * 大学英语\t李四\tB202\t2\t3-4\t1-16\t0
 * ```
 *
 * 对齐 Android parseSimpleText(738L 版):
 *  - <<<SLEEPY-TIME-BEGIN>>>/<<<SLEEPY-TIME-END>>> 作息块优先切出, 裸作息行兼容
 *  - Markdown 管道表格行(| a | b |)、|---| 分隔行、**加粗**、`反引号` 先剥离
 *  - 星期列 0/8 越界钳到 1..7
 *  - 节次/周次区间反写(16-1)自动排序
 *  - 类型列缺省 = 3(按周次, 不回退到"每周", 保护用户数据)
 *  - 尾列(第 8/9 列)为"非标准时间"钟点, 写入 ownTime/startTime/endTime
 *  - 解析失败的非空行计入 droppedLines, 不静默丢弃
 */
function parseSimpleText(text: string, defaultTableId: number, defaultColor: string): ParseResult {
  const courses: CourseEntity[] = [];
  const dropped: string[] = [];
  const nodeTimes = new Map<number, [string, string]>();

  const splitResult = extractTimeBlock(text);
  const courseText = splitResult[0];
  const timeBlock = splitResult[1];

  const timeBlockLines = timeBlock.split(/\r?\n/);
  for (const tl of timeBlockLines) {
    if (tl.trim().length === 0) continue;
    const tt = matchTimeTableLine(tl);
    if (tt === null) {
      dropped.push(tl.trim().substring(0, 40));
      continue;
    }
    const startNode = parseInt(tt[1]);
    const endNode = tt[2] !== undefined ? parseInt(tt[2]) : startNode;
    const sh = parseInt(tt[3]);
    const sm = parseInt(tt[4]);
    const eh = parseInt(tt[5]);
    const em = parseInt(tt[6]);
    const validTime = !isNaN(sh) && !isNaN(sm) && !isNaN(eh) && !isNaN(em) && (sh * 60 + sm) < (eh * 60 + em);
    if (!isNaN(startNode) && !isNaN(endNode) && endNode >= startNode && validTime) {
      const startStr = (sh < 10 ? '0' + sh : String(sh)) + ':' + (sm < 10 ? '0' + sm : String(sm));
      const endStr = (eh < 10 ? '0' + eh : String(eh)) + ':' + (em < 10 ? '0' + em : String(em));
      for (let node = startNode; node <= endNode; node++) {
        nodeTimes.set(node, [startStr, endStr]);
      }
    } else {
      dropped.push(tl.trim().substring(0, 40));
    }
  }

  const lines = courseText.split(/\r?\n/).filter(l => l.trim().length > 0 && !l.startsWith('#'));

  for (const raw of lines) {
    // 裸作息行兼容: 没写 TIME 标识的输入, "带两个 HH:mm 的行"必是时间表行
    const bareTt = matchTimeTableLine(raw);
    if (bareTt !== null) {
      const startNode = parseInt(bareTt[1]);
      const endNode = bareTt[2] !== undefined ? parseInt(bareTt[2]) : startNode;
      const sh = parseInt(bareTt[3]);
      const sm = parseInt(bareTt[4]);
      const eh = parseInt(bareTt[5]);
      const em = parseInt(bareTt[6]);
      const validTime = !isNaN(sh) && !isNaN(sm) && !isNaN(eh) && !isNaN(em) && (sh * 60 + sm) < (eh * 60 + em);
      if (!isNaN(startNode) && !isNaN(endNode) && endNode >= startNode && validTime) {
        const startStr = (sh < 10 ? '0' + sh : String(sh)) + ':' + (sm < 10 ? '0' + sm : String(sm));
        const endStr = (eh < 10 ? '0' + eh : String(eh)) + ':' + (em < 10 ? '0' + em : String(em));
        for (let node = startNode; node <= endNode; node++) {
          nodeTimes.set(node, [startStr, endStr]);
        }
      }
      continue;
    }

    // 剥 Markdown: 管道表格行 + 表头分隔行 + 星号加粗 + 反引号
    let line = raw.trim();
    if (new RegExp('^\\|?[\\s|:-]+\\|?$').test(line)) continue;
    if (line.startsWith('|') || line.endsWith('|')) {
      const noOuterPipes = line.replace(new RegExp('^\\|+'), '').replace(new RegExp('\\|+$'), '');
      line = noOuterPipes.replace(new RegExp('\\s*\\|\\s*', 'g'), '\t');
    }
    line = line.replace(/\*\*/g, '').replace(/`/g, '').trim();
    if (line.length === 0) continue;

    const parts = line.split(/\s+|，/).map(s => s.trim()).filter(s => s.length > 0);
    if (parts.length < 6) {
      dropped.push(line.substring(0, 40));
      continue;
    }

    const name = parts[0];
    const teacher = parts[1];
    const room = parts[2];

    // day: 纯数字 0/8 越界也收(钳到 1..7), 其余走 parseDay(周一/Monday)
    const rawDayNum = parseInt(parts[3]);
    let day: number | null = !isNaN(rawDayNum) ? rawDayNum : parseDay(parts[3]);
    if (day === null) {
      dropped.push(line.substring(0, 40));
      continue;
    }
    day = Math.min(7, Math.max(1, day));

    const nodeRangeRaw = parseRange(parts[4]);
    if (nodeRangeRaw === null) {
      dropped.push(line.substring(0, 40));
      continue;
    }
    const nodeRange = sortRange(nodeRangeRaw);
    const nodeStart: number = nodeRange[0];
    const nodeEnd: number = nodeRange[1];
    const step = Math.max(1, nodeEnd - nodeStart + 1);

    const weekRangeRaw = parseRange(parts[5]);
    if (weekRangeRaw === null) {
      dropped.push(line.substring(0, 40));
      continue;
    }
    const weekRange = sortRange(weekRangeRaw);
    const startWeek: number = weekRange[0];
    const endWeek: number = weekRange[1];

    // 类型列缺省 = 3(按周次), 不回退到 0(每周), 避免把"单次实验"误标成"每周都上"
    const type = parts.length > 6 ? parseType(parts[6]) : 3;

    // issue#55: 类型之后再跟钟点 → 该行是非标准时间课程, 起止为课程私有。
    // 两种写法都认: "20:50 22:00"(两列) / "20:50-22:00"(一列)。
    const extra7 = parts.length > 7 ? parts[7] : '';
    const extra8 = parts.length > 8 ? parts[8] : '';
    let ownPair: [string, string] | null = null;
    if (extra8.length > 0 && parseOwnTimeRange(extra7 + '-' + extra8) !== null) {
      ownPair = parseOwnTimeRange(extra7 + '-' + extra8);
    } else if (extra7.includes(':')) {
      ownPair = parseOwnTimeRange(extra7);
    }
    const rowOwnTime = ownPair !== null;

    courses.push(new CourseEntity({
      id: 0,
      groupId: '',
      tableId: defaultTableId,
      courseName: name,
      teacher: teacher,
      room: room,
      day: day,
      startNode: nodeStart,
      step: step,
      startWeek: startWeek,
      endWeek: endWeek,
      type: type,
      color: defaultColor,
      ownTime: rowOwnTime,
      startTime: rowOwnTime && ownPair !== null ? ownPair[0] : '',
      endTime: rowOwnTime && ownPair !== null ? ownPair[1] : ''
    }));
  }

  if (courses.length === 0) {
    throw new Error(parserText('parse_err_no_course'));
  }

  // 无损收尾: 节次数 = max(作息声明, 课程到达), 对齐 Android lossless()
  let declaredNodes = 0;
  const rows: TimeSlotRow[] = [];
  const sortedNodes: number[] = Array.from(nodeTimes.keys()).sort((a, b) => a - b);
  for (const node of sortedNodes) {
    const pair = nodeTimes.get(node);
    if (pair !== undefined) {
      rows.push(new TimeSlotRow(node, pair[0], pair[1], ''));
      if (node > declaredNodes) declaredNodes = node;
    }
  }
  let courseReach = 0;
  for (const c of courses) {
    const reach = c.startNode + c.step - 1;
    if (reach > courseReach) courseReach = reach;
  }

  return {
    tableName: parserText('pg_imported_table'),
    startDate: DateUtils.fullDate(new Date()),
    undeclared: [TableField.NAME, TableField.START_DATE],
    courses: courses,
    timeJson: rows.length > 0 ? buildTimeJsonFromRows(rows) : '',
    nodesPerDay: Math.max(declaredNodes, courseReach),
    droppedLines: dropped
  };
}

// ─── 通用范围解析 ─────────────────────────────────────────
/**
 * 解析 "a-b" / "a~b" / "a至b" 格式的范围，返回 [start, end]
 * 单个数字 "5" → [5, 5]
 * 兼容 Spark 格式
 */
function parseRange(s: string): [number, number] | null {
  const parts = s.split(/[-~至]/);
  if (parts.length === 1) {
    const n = parseInt(parts[0].trim());
    if (isNaN(n)) return null;
    return [n, n];
  }
  if (parts.length !== 2) return null;
  const start = parseInt(parts[0]);
  const end = parseInt(parts[1]);
  if (isNaN(start) || isNaN(end)) return null;
  return [start, end];
}

/** 把起止钟点统一成 HH:mm; 任一缺失、不合法或先后颠倒时返回 null */
function parseTimeRange(start: string, end: string): [string, string] | null {
  const m = `${start}-${end}`.match(/(\d{1,2}):(\d{2})\s*[-–~～至\s]+\s*(\d{1,2}):(\d{2})/);
  if (m === null) return null;
  const sh = parseInt(m[1]);
  const sm = parseInt(m[2]);
  const eh = parseInt(m[3]);
  const em = parseInt(m[4]);
  if (sh > 23 || sm > 59 || eh > 23 || em > 59 || sh * 60 + sm >= eh * 60 + em) return null;
  return [`${m[1].padStart(2, '0')}:${m[2]}`, `${m[3].padStart(2, '0')}:${m[4]}`];
}

function isYesCell(value: string): boolean {
  const v = value.toLowerCase();
  return v === '是' || v === 'true' || v === 'yes' || v === '1';
}

// ─── CSV 解析 ─────────────────────────────────────────────
/**
 * 解析 CSV 格式课表。
 * 自动识别表头，常见列名（中文/英文）都可以：
 *   课程名 / 课程 / 名称 / course / name
 *   教师 / 老师 / teacher
 *   教室 / 位置 / 地点 / room / position
 *   星期 / 周几 / day
 *   节次（单列 1-2 格式） / 节点 / node / 节 / class
 *   开始节数 + 结束节数（两列）
 *   周次 / 周数 / weeks / week — 支持多区间 "2-5,7-9,11-14" / 离散周 "11,13,15"
 *   类型 / type
 *   备注 / note
 *
 * 支持的分隔符: 逗号(,)、中文逗号(，)、分号(;)、中文分号(；)
 */
function parseCsv(text: string, defaultTableId: number, defaultColor: string): ParseResult {
  const rows = parseCsvRows(text);
  if (rows.length < 2) {
    throw new Error(parserText('parse_err_csv_rows'));
  }

  const header = rows[0].map(s => s.trim().toLowerCase());

  // 查找列索引
  const findCol = (...keys: string[]): number | undefined => {
    for (const k of keys) {
      const idx = header.findIndex(h => h.includes(k.toLowerCase()));
      if (idx >= 0) return idx;
    }
    return undefined;
  };

  const nameIdx = findCol('课程名', '课程', '名称', 'course', 'name');
  if (nameIdx === undefined) {
    throw new Error(parserText('parse_err_csv_no_name'));
  }
  const teacherIdx = findCol('教师', '老师', 'teacher');
  const roomIdx = findCol('教室', '位置', '地点', 'room', 'position');
  // 时间列 (可选): 开始与结束成对出现时, 按行收下首末节的真实作息
  const timeStartIdx = findCol('开始时间', '上课时间', '開始時間', 'start time', 'starttime', 'hora inicio');
  const timeEndIdx = findCol('结束时间', '下课时间', '結束時間', 'end time', 'endtime', 'hora fin');
  // 自定义时间列 (可选): 标为"是"的行, 时间属于课程自己, 不计入作息
  const ownTimeIdx = findCol('自定义时间', '非标准时间', '自訂時間', '非標準時間', '自定義時間',
    'own time', 'owntime', 'custom time');
  const dayIdx = findCol('星期', '周几', 'day');
  if (dayIdx === undefined) {
    throw new Error(parserText('parse_err_csv_no_day'));
  }
  // 节次列三种兼容模式
  const nodeStartIdx = findCol('开始节数', '开始节次', '起节', '节次起', 'start node');
  const nodeEndIdx = findCol('结束节数', '结束节次', '止节', '节次止', 'end node');
  const nodeIdx = (nodeStartIdx === undefined && nodeEndIdx === undefined)
    ? findCol('节次', '节点', '上课节次', 'node', '节', 'class')
    : undefined;
  const weekIdx = findCol('周次', '周数', 'weeks', 'week');
  if (weekIdx === undefined) {
    throw new Error(parserText('parse_err_csv_no_week'));
  }
  const typeIdx = findCol('类型', 'type', '周类型');
  const noteIdx = findCol('备注', 'note', 'remark');

  if (nodeStartIdx === undefined && nodeEndIdx === undefined && nodeIdx === undefined) {
    throw new Error(parserText('parse_err_csv_no_node'));
  }

  const courses: CourseEntity[] = [];
  const dropped: string[] = [];
  const nodeTimes: Map<number, [string, string]> = new Map<number, [string, string]>();
  for (let i = 1; i < rows.length; i++) {
    const row = rows[i];
    if (row.length === 0 || row.every(cell => cell.trim().length === 0)) continue;

    const cell = (idx: number | undefined): string =>
      idx !== undefined && idx < row.length ? (row[idx]?.trim() ?? '') : '';

    const name = cell(nameIdx);
    if (name.length === 0) {
      dropped.push(droppedRow(row));
      continue;
    }

    const dayRaw = cell(dayIdx);
    const day = parseDay(dayRaw);
    if (day === null) {
      dropped.push(droppedRow(row));
      continue;
    }

    // 解析节次 (start, end)
    let nodeStart: number;
    let nodeEnd: number;
    if (nodeStartIdx !== undefined && nodeEndIdx !== undefined) {
      const s = parseInt(cell(nodeStartIdx));
      const e = parseInt(cell(nodeEndIdx));
      if (isNaN(s) || isNaN(e)) {
        dropped.push(droppedRow(row));
        continue;
      }
      nodeStart = s;
      nodeEnd = e;
    } else if (nodeIdx !== undefined) {
      const range = parseRange(cell(nodeIdx));
      if (!range) {
        dropped.push(droppedRow(row));
        continue;
      }
      nodeStart = range[0];
      nodeEnd = range[1];
    } else {
      dropped.push(droppedRow(row));
      continue;
    }
    const step = Math.max(1, nodeEnd - nodeStart + 1);

    // 中间节留给恰好落在边界上的行补齐
    const rowTime = parseTimeRange(cell(timeStartIdx), cell(timeEndIdx));
    const ownTimeRow: boolean = isYesCell(cell(ownTimeIdx));
    if (!ownTimeRow && rowTime !== null) {
      const first = nodeTimes.get(nodeStart);
      nodeTimes.set(nodeStart, [first !== undefined ? first[0] : rowTime[0],
        nodeEnd === nodeStart || first === undefined ? rowTime[1] : first[1]]);
      if (nodeEnd !== nodeStart) {
        const last = nodeTimes.get(nodeEnd);
        nodeTimes.set(nodeEnd, [last !== undefined ? last[0] : rowTime[0], rowTime[1]]);
      }
    }
    const ownTime: boolean = ownTimeRow && rowTime !== null;

    // 解析周次——支持多区间 "2-5,7-9,11-14" / 离散 "11,13,15" / 单周 "5" / 区间 "2-16"
    const weekRanges = parseWeekRanges(cell(weekIdx));
    if (weekRanges.length === 0) {
      dropped.push(droppedRow(row));
      continue;
    }

    const teacher = cell(teacherIdx);
    const room = cell(roomIdx);
    const note = cell(noteIdx);
    const type = parseType(cell(typeIdx));

    // 每个区间展开为一条 CourseEntity
    for (const range of weekRanges) {
      const startWeek: number = range[0];
      const endWeek: number = range[1];
      courses.push(new CourseEntity({
        id: 0,
        groupId: '',
        tableId: defaultTableId,
        courseName: name,
        teacher: teacher,
        room: room,
        note: note,
        day: day,
        startNode: nodeStart,
        step: step,
        startWeek: startWeek,
        endWeek: endWeek,
        type: type,
        color: defaultColor,
        ownTime: ownTime,
        startTime: ownTime && rowTime !== null ? rowTime[0] : '',
        endTime: ownTime && rowTime !== null ? rowTime[1] : ''
      }));
    }
  }

  if (courses.length === 0) {
    throw new Error(parserText('parse_err_no_course'));
  }

  const timeRows: TimeSlotRow[] = [];
  let nodesPerDay: number = 0;
  for (const node of Array.from(nodeTimes.keys()).sort((a: number, b: number): number => a - b)) {
    const pair = nodeTimes.get(node);
    if (pair !== undefined) {
      timeRows.push(new TimeSlotRow(node, pair[0], pair[1], ''));
      nodesPerDay = Math.max(nodesPerDay, node);
    }
  }
  for (const course of courses) {
    nodesPerDay = Math.max(nodesPerDay, course.startNode + course.step - 1);
  }

  return {
    tableName: parserText('parse_imported_format_table', 'CSV'),
    startDate: DateUtils.fullDate(new Date()),
    undeclared: [TableField.NAME, TableField.START_DATE],
    courses: courses,
    timeJson: timeRows.length > 0 ? buildTimeJsonFromRows(timeRows) : '',
    nodesPerDay: nodesPerDay,
    droppedLines: dropped
  };
}

/**
 * 解析周数字段，支持:
 *   "5"              → [[5, 5]]
 *   "2-16"           → [[2, 16]]
 *   "2-5,7-9,11-14"  → [[2, 5], [7, 9], [11, 14]]
 *   "11,13,15,17"    → [[11, 11], [13, 13], [15, 15], [17, 17]]
 *   "2-5,11"         → [[2, 5], [11, 11]]
 *
 * 支持的分隔符: 逗号(,)、中文逗号(，)、分号(;)、中文分号(；)
 */
function parseWeekRanges(s: string): [number, number][] {
  if (s.trim().length === 0) return [];
  const result: [number, number][] = [];
  s.split(/[,，;；]/).forEach(part => {
    const t = part.trim();
    if (t.length === 0) return;
    const pair = parseRange(t);
    if (pair) result.push(pair);
  });
  return result;
}

/**
 * 解析 CSV 文本为二维字符串数组。
 * 支持引号转义。列分隔符按表头定为唯一一种：逗号(,)、中文逗号(，)、分号(;)、中文分号(；)。
 * 行分隔符：\n 或 \r\n。
 */
function parseCsvRows(text: string): string[][] {
  // 自动检测分隔符：统计第一行中每个候选分隔符的出现次数，取最多的
  const autoDetectDelimiter = (t: string): string => {
    const firstLine = t.split(/\r?\n/)[0] ?? '';
    const candidates = [',', '，', ';', '；'];
    let bestDelim = ',';
    let bestCount = 0;
    for (const d of candidates) {
      const count = (firstLine.match(new RegExp(escapeRegExpForDelim(d), 'g')) || []).length;
      if (count > bestCount) {
        bestCount = count;
        bestDelim = d;
      }
    }
    return bestDelim;
  };
  const delim = autoDetectDelimiter(text);

  const rows: string[][] = [];
  let cur: string[] = [];
  let sb = '';
  let inQuotes = false;
  let i = 0;
  const n = text.length;
  while (i < n) {
    const c = text[i];
    if (inQuotes) {
      if (c === '"' && i + 1 < n && text[i + 1] === '"') {
        sb += '"';
        i += 2;
        continue;
      } else if (c === '"') {
        inQuotes = false;
        i++;
        continue;
      } else {
        sb += c;
        i++;
      }
    } else {
      if (c === '"') {
        inQuotes = true;
        i++;
      } else if (c === delim) {
        cur.push(sb);
        sb = '';
        i++;
      } else if (c === '\n') {
        cur.push(sb);
        sb = '';
        rows.push(cur);
        cur = [];
        i++;
      } else if (c === '\r') {
        i++;
        continue;
      } else {
        sb += c;
        i++;
      }
    }
  }
  if (sb.length > 0 || cur.length > 0) {
    cur.push(sb);
    rows.push(cur);
  }
  return rows;
}

/** 转义正则特殊字符（用于分隔符自动检测） */
function escapeRegExpForDelim(d: string): string {
  return d.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

// ─── 日期/类型解析 ────────────────────────────────────────

/** 解析 "星期" 列：支持 "周一" "星期一" "礼拜一" "一" "1" "Monday" "mon" */
function parseDay(s: string): number | null {
  const t = s.trim().toLowerCase();
  if (t.length === 0) return null;
  // 纯数字
  const num = parseInt(t);
  if (!isNaN(num) && num >= 1 && num <= 7) return num;
  // 星期X / 礼拜X / 周X, 以及只写一个汉字
  const zhDay: RegExpExecArray | null = /(?:星期|礼拜|周)\s*([一二三四五六日天1-7])|^([一二三四五六日天])$/.exec(t);
  if (zhDay !== null) {
    const ch: string = zhDay[1] ?? zhDay[2];
    const zhIndex: number = '一二三四五六日'.indexOf(ch === '天' ? '日' : ch);
    return zhIndex >= 0 ? zhIndex + 1 : parseInt(ch, 10);
  }
  // 包含 "周"
  if (t.includes('周')) {
    const zhDayMap: Record<string, number> = {
      '一': 1, '二': 2, '三': 3, '四': 4,
      '五': 5, '六': 6, '日': 7, '天': 7
    };
    const entries: Array<[string, number]> = Object.entries(zhDayMap) as Array<[string, number]>;
    for (const entry of entries) {
      const k: string = entry[0];
      const v: number = entry[1];
      if (t.includes(k)) return v;
    }
  }
  // 英文
  const enDayMap: Record<string, number> = {
    'mon': 1, 'tue': 2, 'wed': 3, 'thu': 4,
    'fri': 5, 'sat': 6, 'sun': 7
  };
  const entries: Array<[string, number]> = Object.entries(enDayMap) as Array<[string, number]>;
  for (const entry of entries) {
    const k: string = entry[0];
    const v: number = entry[1];
    if (t.startsWith(k)) return v;
  }
  return null;
}

/** 丢弃行的预览文本: 供导入预览列出, 过长截断 */
function droppedRow(row: string[]): string {
  const text: string = row.join(', ').trim();
  return text.length > 80 ? `${text.substring(0, 80)}…` : text;
}

/** 解析 "类型" 列：0=每周 1=单周 2=双周 */
function parseType(s: string): number {
  const t = s.trim().toLowerCase();
  if (t.length === 0) return 3;
  if (t === '0' || t === '每周' || t === '每周都上') return 0;
  if (t.includes('单') || t === '1' || t === 'odd') return 1;
  if (t.includes('双') || t === '2' || t === 'even') return 2;
  if (t === '3' || t.includes('自定义') || t.includes('按周次')) return 3;
  return 3;
}

// ─── HTML 解析 ─────────────────────────────────────────────
function parseHtml(text: string, defaultTableId: number, defaultColor: string): ParseResult {
  const tables = extractHtmlTables(text);
  if (tables.length === 0) {
    throw new Error(parserText('parse_err_html_no_table'));
  }

  const courses: CourseEntity[] = [];
  const dropped: string[] = [];
  for (const rows of tables) {
    if (rows.length === 0) continue;
    courses.push(...parseHtmlTableRows(rows, defaultTableId, defaultColor, dropped));
  }

  if (courses.length === 0) {
    throw new Error(parserText('parse_err_no_course'));
  }

  return {
    tableName: parserText('parse_imported_format_table', 'HTML'),
    startDate: DateUtils.fullDate(new Date()),
    undeclared: [TableField.NAME, TableField.START_DATE],
    courses: courses,
    droppedLines: dropped
  };
}

/** 抽取所有 <table>...</table> 转为 string[][][] */
function extractHtmlTables(html: string): string[][][] {
  const tables: string[][][] = [];
  const tableRegex = /<table[^>]*>([\s\S]*?)<\/table>/gi;
  const trRegexSource = /<tr[^>]*>([\s\S]*?)<\/tr>/gi;
  const cellRegexSource = /<(td|th)[^>]*>([\s\S]*?)<\/\1>/gi;
  const tagRegex = /<[^>]+>/g;

  let tMatch: RegExpExecArray | null;
  while ((tMatch = tableRegex.exec(html)) !== null) {
    const tableBody = tMatch[1];
    const rows: string[][] = [];
    let trMatch: RegExpExecArray | null;
    const trRegex = new RegExp(trRegexSource.source, trRegexSource.flags);
    while ((trMatch = trRegex.exec(tableBody)) !== null) {
      const trBody = trMatch[1];
      const cells: string[] = [];
      const cellRegex = new RegExp(cellRegexSource.source, cellRegexSource.flags);
      let cellMatch: RegExpExecArray | null;
      while ((cellMatch = cellRegex.exec(trBody)) !== null) {
        const cellText = cellMatch[2]
          .replace(tagRegex, '')
          .replace(/&nbsp;/g, ' ')
          .replace(/&amp;/g, '&')
          .replace(/&lt;/g, '<')
          .replace(/&gt;/g, '>')
          .replace(/&quot;/g, '"')
          .trim();
        cells.push(cellText);
      }
      if (cells.length > 0) {
        rows.push(cells);
      }
    }
    if (rows.length > 0) {
      tables.push(rows);
    }
  }
  return tables;
}

/**
 * 解析一个表格的所有行。
 * 先尝试识别表头行（含 "课程"/"教师"/"星期"/"节次" 等关键字），
 * 找到的话按列解析；找不到就把每行作为非结构化文本走 parseSimpleText 逻辑。
 */
function parseHtmlTableRows(rows: string[][], defaultTableId: number, defaultColor: string,
  dropped: string[]): CourseEntity[] {
  // 找表头行
  const headerIdx = rows.findIndex(row => {
    const t = row.join(' ').toLowerCase();
    return t.includes('课程') || t.includes('course') || t.includes('name');
  });
  if (headerIdx < 0) {
    // 退化：按文本行处理
    const text = rows.flat().join('\n');
    try {
      const fallback: ParseResult = parseSimpleText(text, defaultTableId, defaultColor);
      dropped.push(...(fallback.droppedLines ?? []));
      return fallback.courses;
    } catch (e) {
      console.error('ScheduleParser: parseSimpleText fallback failed', e);
      return [];
    }
  }
  const header = rows[headerIdx].map(s => s.trim().toLowerCase());

  const findCol = (...keys: string[]): number | undefined => {
    for (const k of keys) {
      const idx = header.findIndex(h => h.includes(k.toLowerCase()));
      if (idx >= 0) return idx;
    }
    return undefined;
  };

  const nameIdx = findCol('课程', 'course', 'name');
  if (nameIdx === undefined) return [];
  const teacherIdx = findCol('教师', '老师', 'teacher');
  const roomIdx = findCol('教室', '位置', 'room', 'position', '地点');
  const dayIdx = findCol('星期', '周几', 'day');
  const nodeStartIdx = findCol('开始节数', '开始节次', '起节', '节次起', 'start node');
  const nodeEndIdx = findCol('结束节数', '结束节次', '止节', '节次止', 'end node');
  const nodeIdx = (nodeStartIdx === undefined && nodeEndIdx === undefined)
    ? findCol('节次', '节点', 'node', '上课节次')
    : undefined;
  const weekIdx = findCol('周次', '周数', 'weeks', 'week');
  const typeIdx = findCol('类型', 'type');
  const noteIdx = findCol('备注', 'note');
  // 自定义时间列 (可选): 标为"是"的行, 起止时间属于课程自己
  const ownTimeIdx = findCol('自定义时间', '非标准时间', '自訂時間', '非標準時間', '自定義時間',
    'own time', 'owntime', 'custom time');
  const timeStartIdx = findCol('开始时间', '上课时间', '開始時間', 'start time', 'starttime', 'hora inicio');
  const timeEndIdx = findCol('结束时间', '下课时间', '結束時間', 'end time', 'endtime', 'hora fin');

  if (nodeStartIdx === undefined && nodeEndIdx === undefined && nodeIdx === undefined) {
    return [];
  }
  if (weekIdx === undefined) {
    return [];
  }

  const courses: CourseEntity[] = [];
  for (let i = headerIdx + 1; i < rows.length; i++) {
    const row = rows[i];
    if (row.length === 0 || row.every(cell => cell.trim().length === 0)) continue;

    const cell = (idx: number | undefined): string =>
      idx !== undefined && idx < row.length ? (row[idx]?.trim() ?? '') : '';

    const name = cell(nameIdx);
    if (name.length === 0) {
      dropped.push(droppedRow(row));
      continue;
    }

    const day = parseDay(cell(dayIdx));
    if (day === null) {
      dropped.push(droppedRow(row));
      continue;
    }

    // 节点：开始/结束两列 或 单列 range
    let nodeStart: number;
    let nodeEnd: number;
    if (nodeStartIdx !== undefined && nodeEndIdx !== undefined) {
      const s = parseInt(cell(nodeStartIdx));
      const e = parseInt(cell(nodeEndIdx));
      if (isNaN(s) || isNaN(e)) {
        dropped.push(droppedRow(row));
        continue;
      }
      nodeStart = s;
      nodeEnd = e;
    } else if (nodeIdx !== undefined) {
      const range = parseRange(cell(nodeIdx));
      if (!range) {
        dropped.push(droppedRow(row));
        continue;
      }
      nodeStart = range[0];
      nodeEnd = range[1];
    } else {
      dropped.push(droppedRow(row));
      continue;
    }
    const step = Math.max(1, nodeEnd - nodeStart + 1);
    const weekRanges = parseWeekRanges(cell(weekIdx));
    if (weekRanges.length === 0) {
      dropped.push(droppedRow(row));
      continue;
    }
    const type = parseType(cell(typeIdx));

    const teacher = cell(teacherIdx);
    const room = cell(roomIdx);
    const note = cell(noteIdx);
    const ownPair = isYesCell(cell(ownTimeIdx))
      ? parseTimeRange(cell(timeStartIdx), cell(timeEndIdx))
      : null;

    for (const range of weekRanges) {
      const startWeek: number = range[0];
      const endWeek: number = range[1];
      courses.push(new CourseEntity({
        id: 0,
        groupId: '',
        tableId: defaultTableId,
        courseName: name,
        teacher: teacher,
        room: room,
        note: note,
        day: day,
        startNode: nodeStart,
        step: step,
        startWeek: startWeek,
        endWeek: endWeek,
        type: type,
        color: defaultColor,
        ownTime: ownPair !== null,
        startTime: ownPair !== null ? ownPair[0] : '',
        endTime: ownPair !== null ? ownPair[1] : ''
      }));
    }
  }
  return courses;
}

// ─── Helper ────────────────────────────────────────────────
/** 缺省或 null 取默认值, 写了但读不成数字按 0 */
function numberOr(v: Object | undefined, fallback: number): number {
  return v === undefined || v === null ? fallback : intOrZero(v);
}

function intOrZero(v: Object | undefined): number {
  if (v === undefined || v === null) return 0;
  if (typeof v === 'number') return v;
  if (typeof v === 'string') {
    const n = parseInt(v);
    return isNaN(n) ? 0 : n;
  }
  return 0;
}

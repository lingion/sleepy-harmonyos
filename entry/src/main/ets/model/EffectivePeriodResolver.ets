/**
 * EffectivePeriodResolver — 组合作息解析
 *
 * 移植自 Android `util/EffectivePeriodResolver.kt`。
 *
 * 职责: 把一张作息表的"基准作息"(base timeJson) 叠加"按日期生效的差异段"
 * (comboScheduleJson), 得到某一天真正生效的 timeJson。
 *
 * 与 Android 的差异(仅平台相关, 语义一致):
 *   - java.time.LocalDate → 用 yyyyMMdd 整数比较(等价 ISO 日期序数比较)
 *   - java.time.LocalTime → 用 HH:mm 转分钟数比较
 *   - kotlinx.serialization Json → 自写严格 JSON 解析器
 *
 * 严格 JSON 解析器是刻意的: Android 侧用 kotlinx 的 JsonPrimitive.content
 * 保留数字字面量原文, 因此 "1.0" / "1e0" 会被判为"不是整数"而拒绝。
 * ArkTS 的 JSON.parse 会把 1.0 归一成 1, 丢掉这个判据, 所以这里自写解析器
 * 把数字原文保留下来。解析器同时负责重复键检测与尾部垃圾检测。
 *
 * ArkTS 约束: 不支持索引签名与 `in` 运算符, JSON 节点一律用类 + kind 字段区分。
 */

/** JSON 节点种类 */
const KIND_OBJECT: string = 'object';
const KIND_ARRAY: string = 'array';
const KIND_STRING: string = 'string';
const KIND_NUMBER: string = 'number';
const KIND_BOOL: string = 'boolean';
const KIND_NULL: string = 'null';

/** JSON 节点基类 */
export class JsonNode {
  kind: string = KIND_NULL;

  constructor(kind: string) {
    this.kind = kind;
  }
}

/** JSON 对象的键值对 */
export class JsonEntry {
  key: string = '';
  value: JsonNode = new JsonNode(KIND_NULL);

  constructor(key: string, value: JsonNode) {
    this.key = key;
    this.value = value;
  }
}

/** JSON 对象节点 */
export class JsonObjectNode extends JsonNode {
  entries: JsonEntry[] = [];

  constructor() {
    super(KIND_OBJECT);
  }

  /** 取键对应的条目; 不存在返回 null */
  find(key: string): JsonEntry | null {
    for (const entry of this.entries) {
      if (entry.key === key) return entry;
    }
    return null;
  }
}

/** JSON 数组节点 */
export class JsonArrayNode extends JsonNode {
  items: JsonNode[] = [];

  constructor() {
    super(KIND_ARRAY);
  }
}

/** JSON 字符串节点 */
export class JsonStringNode extends JsonNode {
  value: string = '';

  constructor(value: string) {
    super(KIND_STRING);
    this.value = value;
  }
}

/** JSON 数字节点 — raw 保留字面量原文 */
export class JsonNumberNode extends JsonNode {
  raw: string = '';

  constructor(raw: string) {
    super(KIND_NUMBER);
    this.raw = raw;
  }
}

/** JSON 布尔节点 */
export class JsonBoolNode extends JsonNode {
  value: boolean = false;

  constructor(value: boolean) {
    super(KIND_BOOL);
    this.value = value;
  }
}

/** JSON null 节点 */
export class JsonNullNode extends JsonNode {
  constructor() {
    super(KIND_NULL);
  }
}

/** 解析出的一条节次行 */
export class EffectivePeriodRow {
  node: number = 0;
  start: string = '';
  end: string = '';
  /** 空串 = 普通节次; 'before' / 'after' = 边缘节次 */
  edge: string = '';

  constructor(node: number = 0, start: string = '', end: string = '', edge: string = '') {
    this.node = node;
    this.start = start;
    this.end = end;
    this.edge = edge;
  }
}

/** 一条按日期区间生效的差异段 */
export class EffectivePeriodRule {
  name: string = '';
  /** yyyyMMdd 整数, 闭区间下界 */
  startDate: number = 0;
  /** yyyyMMdd 整数, 闭区间上界 */
  endDate: number = 0;
  defaultClassDuration: number = 45;
  defaultBreakDuration: number = 10;
  /** 该差异段声明的差异节次 (原始 source 形状) */
  timeSlots: EffectivePeriodRow[] = [];
  /** 该差异段合并基准作息后的完整 timeJson */
  timeJson: string = '';

  constructor() {
  }
}

/** 校验通过后的完整作息方案 */
export class ValidatedSchedule {
  /** 组合名; null = 组合 JSON 里没写 name */
  name: string | null = null;
  baseTimeJson: string = '';
  /** 差异段列表 — 源顺序即优先级 */
  publicSchedules: EffectivePeriodRule[] = [];

  constructor() {
  }

  /**
   * 源顺序即优先级; 区间闭; 不命中任何区间时用基准作息。
   * date 为 yyyyMMdd 整数。
   */
  resolve(date: number): string {
    for (const rule of this.publicSchedules) {
      if (date >= rule.startDate && date <= rule.endDate) {
        return rule.timeJson;
      }
    }
    return this.baseTimeJson;
  }
}

const MAX_PERIODS: number = 366;
const MAX_SOURCE_INTEGER: number = 9007199254740991;

const CLOCK_PATTERN: RegExp = /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/;
const DATE_PATTERN: RegExp = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const INTEGER_PATTERN: RegExp = /^-?(?:0|[1-9][0-9]*)$/;

const NATIVE_KEYS: string[] = ['node', 'start', 'end'];
const SOURCE_KEYS: string[] = ['number', 'startTime', 'endTime'];

// ─── 严格 JSON 解析器 ──────────────────────────────────────────────

class JsonParser {
  private raw: string = '';
  private pos: number = 0;

  constructor(raw: string) {
    this.raw = raw;
    this.pos = 0;
  }

  parse(): JsonNode {
    this.skipWhitespace();
    const node: JsonNode = this.parseValue();
    this.skipWhitespace();
    if (this.pos !== this.raw.length) {
      throw new Error('trailing content');
    }
    return node;
  }

  private skipWhitespace(): void {
    while (this.pos < this.raw.length) {
      const ch: string = this.raw.charAt(this.pos);
      if (ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r') {
        this.pos++;
        continue;
      }
      break;
    }
  }

  private peek(): string {
    if (this.pos >= this.raw.length) return '';
    return this.raw.charAt(this.pos);
  }

  private parseValue(): JsonNode {
    const ch: string = this.peek();
    if (ch === '{') return this.parseObject();
    if (ch === '[') return this.parseArray();
    if (ch === '"') return new JsonStringNode(this.parseString());
    if (ch === 't') return this.parseLiteral('true', new JsonBoolNode(true));
    if (ch === 'f') return this.parseLiteral('false', new JsonBoolNode(false));
    if (ch === 'n') return this.parseLiteral('null', new JsonNullNode());
    return this.parseNumber();
  }

  private parseLiteral(literal: string, node: JsonNode): JsonNode {
    if (this.raw.substr(this.pos, literal.length) !== literal) {
      throw new Error(`invalid literal at ${this.pos}`);
    }
    this.pos += literal.length;
    return node;
  }

  private parseObject(): JsonObjectNode {
    this.pos++; // consume '{'
    const node: JsonObjectNode = new JsonObjectNode();
    const seen: Set<string> = new Set<string>();
    this.skipWhitespace();
    if (this.peek() === '}') {
      this.pos++;
      return node;
    }
    for (;;) {
      this.skipWhitespace();
      if (this.peek() !== '"') throw new Error(`object key expected at ${this.pos}`);
      const key: string = this.parseString();
      if (seen.has(key)) throw new Error(`duplicate field ${key}`);
      seen.add(key);
      this.skipWhitespace();
      if (this.peek() !== ':') throw new Error(`':' expected at ${this.pos}`);
      this.pos++;
      this.skipWhitespace();
      const value: JsonNode = this.parseValue();
      node.entries.push(new JsonEntry(key, value));
      this.skipWhitespace();
      const ch: string = this.peek();
      if (ch === ',') {
        this.pos++;
        continue;
      }
      if (ch === '}') {
        this.pos++;
        return node;
      }
      throw new Error(`',' or '}' expected at ${this.pos}`);
    }
  }

  private parseArray(): JsonArrayNode {
    this.pos++; // consume '['
    const node: JsonArrayNode = new JsonArrayNode();
    this.skipWhitespace();
    if (this.peek() === ']') {
      this.pos++;
      return node;
    }
    for (;;) {
      this.skipWhitespace();
      node.items.push(this.parseValue());
      this.skipWhitespace();
      const ch: string = this.peek();
      if (ch === ',') {
        this.pos++;
        continue;
      }
      if (ch === ']') {
        this.pos++;
        return node;
      }
      throw new Error(`',' or ']' expected at ${this.pos}`);
    }
  }

  private parseString(): string {
    this.pos++; // consume opening quote
    let out: string = '';
    for (;;) {
      if (this.pos >= this.raw.length) throw new Error('unterminated string');
      const ch: string = this.raw.charAt(this.pos);
      if (ch === '"') {
        this.pos++;
        return out;
      }
      if (ch === '\\') {
        this.pos++;
        const esc: string = this.peek();
        this.pos++;
        switch (esc) {
          case '"': out += '"'; break;
          case '\\': out += '\\'; break;
          case '/': out += '/'; break;
          case 'b': out += '\b'; break;
          case 'f': out += '\f'; break;
          case 'n': out += '\n'; break;
          case 'r': out += '\r'; break;
          case 't': out += '\t'; break;
          case 'u': {
            const hex: string = this.raw.substr(this.pos, 4);
            if (hex.length !== 4) throw new Error('invalid unicode escape');
            this.pos += 4;
            out += String.fromCharCode(parseInt(hex, 16));
            break;
          }
          default:
            throw new Error(`invalid escape \\${esc}`);
        }
        continue;
      }
      if (ch < ' ') throw new Error('control character in string');
      out += ch;
      this.pos++;
    }
  }

  private parseNumber(): JsonNode {
    const start: number = this.pos;
    if (this.peek() === '-') this.pos++;
    while (this.pos < this.raw.length) {
      const ch: string = this.raw.charAt(this.pos);
      if ((ch >= '0' && ch <= '9') || ch === '.' || ch === 'e' || ch === 'E' ||
        ch === '+' || ch === '-') {
        this.pos++;
        continue;
      }
      break;
    }
    const literal: string = this.raw.substring(start, this.pos);
    if (literal.length === 0) throw new Error(`number expected at ${start}`);
    // 严格 JSON 数字文法
    if (!/^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$/.test(literal)) {
      throw new Error(`invalid number literal ${literal}`);
    }
    return new JsonNumberNode(literal);
  }
}

/** 解析严格 JSON; 失败抛错 */
export function parseStrictJson(raw: string, path: string): JsonNode {
  try {
    return new JsonParser(raw).parse();
  } catch (e) {
    throw new Error(`${path} must be valid JSON`);
  }
}

// ─── 基础工具 ──────────────────────────────────────────────────────

function daysInMonth(year: number, month: number): number {
  switch (month) {
    case 1:
    case 3:
    case 5:
    case 7:
    case 8:
    case 10:
    case 12:
      return 31;
    case 4:
    case 6:
    case 9:
    case 11:
      return 30;
    case 2:
      return isLeapYear(year) ? 29 : 28;
    default:
      return 0;
  }
}

function isLeapYear(year: number): boolean {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
}

function parseJsonArray(raw: string, path: string): JsonArrayNode {
  const node: JsonNode = parseStrictJson(raw, path);
  if (node.kind !== KIND_ARRAY) {
    throw new Error(`${path} must be an array`);
  }
  return node as JsonArrayNode;
}

function parseJsonObject(raw: string, path: string): JsonObjectNode {
  const node: JsonNode = parseStrictJson(raw, path);
  if (node.kind !== KIND_OBJECT) {
    throw new Error(`${path} must be an object`);
  }
  return node as JsonObjectNode;
}

/** 取对象的字符串字段 */
function getString(obj: JsonObjectNode, key: string, path: string): string {
  const entry: JsonEntry | null = obj.find(key);
  if (entry === null || entry.value.kind !== KIND_STRING) {
    throw new Error(`${path}.${key} must be a string`);
  }
  return (entry.value as JsonStringNode).value;
}

/** 取对象的整数字段 — 数字字面量必须是严格整数形式 */
function getInteger(obj: JsonObjectNode, key: string, path: string): number {
  const entry: JsonEntry | null = obj.find(key);
  if (entry === null || entry.value.kind !== KIND_NUMBER) {
    throw new Error(`${path}.${key} must be an integer`);
  }
  const raw: string = (entry.value as JsonNumberNode).raw;
  if (!INTEGER_PATTERN.test(raw)) {
    throw new Error(`${path}.${key} must be an integer`);
  }
  const num: number = Number(raw);
  if (!Number.isSafeInteger(num) || num > MAX_SOURCE_INTEGER || num < -MAX_SOURCE_INTEGER) {
    throw new Error(`${path}.${key} must be an integer`);
  }
  return num;
}

function parseClock(raw: string, path: string): number {
  if (raw.length !== 5 || !CLOCK_PATTERN.test(raw)) {
    throw new Error(`${path} clocks must be strict HH:mm`);
  }
  return parseInt(raw.substring(0, 2), 10) * 60 + parseInt(raw.substring(3, 5), 10);
}

function validateClockPair(start: string, end: string, path: string): void {
  const startMinute: number = parseClock(start, path);
  const endMinute: number = parseClock(end, path);
  if (endMinute <= startMinute) {
    throw new Error(`${path} end must be later than start`);
  }
}

/** 严格 YYYY-MM-DD → yyyyMMdd 整数 */
export function parseYmdDate(raw: string, path: string): number {
  if (raw.length !== 10 || !DATE_PATTERN.test(raw)) {
    throw new Error(`${path} must be strict YYYY-MM-DD`);
  }
  const year: number = parseInt(raw.substring(0, 4), 10);
  const month: number = parseInt(raw.substring(5, 7), 10);
  const day: number = parseInt(raw.substring(8, 10), 10);
  if (year < 1) {
    throw new Error(`${path} year must be positive`);
  }
  if (month < 1 || month > 12) {
    throw new Error(`${path} must be an existing calendar date`);
  }
  if (day < 1 || day > daysInMonth(year, month)) {
    throw new Error(`${path} must be an existing calendar date`);
  }
  return year * 10000 + month * 100 + day;
}

/** rows → timeJson (等同 TimeTableUtils.buildTimeJsonFromRows) */
export function buildTimeJsonFromRows(rows: EffectivePeriodRow[]): string {
  const parts: string[] = [];
  for (const row of rows) {
    let obj: string = `{"node":${row.node},"start":"${row.start.trim()}","end":"${row.end.trim()}"`;
    if (row.edge === 'before' || row.edge === 'after') {
      obj += `,"edge":"${row.edge}"`;
    }
    obj += '}';
    parts.push(obj);
  }
  return `[${parts.join(',')}]`;
}

// ─── 行解析 ────────────────────────────────────────────────────────

function intersects(row: JsonObjectNode, keys: string[]): boolean {
  for (const key of keys) {
    if (row.find(key) !== null) return true;
  }
  return false;
}

/**
 * 解析节次行数组。
 * source=true 用 number/startTime/endTime; source=false 用 node/start/end。
 */
function parseRows(array: JsonArrayNode, source: boolean, path: string): EffectivePeriodRow[] {
  const rows: EffectivePeriodRow[] = [];
  for (let index: number = 0; index < array.items.length; index++) {
    const rowPath: string = `${path}[${index}]`;
    const item: JsonNode = array.items[index];
    if (item.kind !== KIND_OBJECT) {
      throw new Error(`${rowPath} must be an object`);
    }
    const row: JsonObjectNode = item as JsonObjectNode;
    if (source) {
      if (intersects(row, NATIVE_KEYS)) {
        throw new Error(`${rowPath} mixes source and native period fields`);
      }
    } else {
      if (intersects(row, SOURCE_KEYS)) {
        throw new Error(`${rowPath} mixes source and native period fields`);
      }
    }
    const nodeKey: string = source ? 'number' : 'node';
    const startKey: string = source ? 'startTime' : 'start';
    const endKey: string = source ? 'endTime' : 'end';
    const node: number = getInteger(row, nodeKey, rowPath);
    const start: string = getString(row, startKey, rowPath);
    const end: string = getString(row, endKey, rowPath);
    validateClockPair(start, end, rowPath);
    let edge: string = '';
    if (!source) {
      const edgeEntry: JsonEntry | null = row.find('edge');
      if (edgeEntry !== null) {
        if (edgeEntry.value.kind !== KIND_STRING) {
          throw new Error(`${rowPath}.edge must be before or after`);
        }
        const rawEdge: string = (edgeEntry.value as JsonStringNode).value;
        if (rawEdge !== 'before' && rawEdge !== 'after') {
          throw new Error(`${rowPath}.edge must be before or after`);
        }
        edge = rawEdge;
      }
    }
    // 课前节次的编号是 0 或负数, 只有带 edge 的行允许
    const minNode: number = edge === '' ? 1 : -MAX_PERIODS;
    if (node < minNode || node > MAX_PERIODS) {
      throw new Error(`${rowPath}.${nodeKey} must be in ${minNode}..${MAX_PERIODS}`);
    }
    rows.push(new EffectivePeriodRow(node, start, end, edge));
  }
  return rows;
}

/** 标准节次不重叠、钟点递增; 课前课后节次是独立槽位, 只校验自身起止 */
function validateCompleteRows(rows: EffectivePeriodRow[], path: string): void {
  let previousEnd: number = -1;
  for (const row of rows) {
    validateClockPair(row.start, row.end, `${path} period ${row.node}`);
    if (row.edge !== '') continue;
    const startMinute: number = parseClock(row.start, `${path} period ${row.node}`);
    if (previousEnd >= 0 && startMinute < previousEnd) {
      throw new Error(`${path} period ${row.node} overlaps or precedes the previous period`);
    }
    previousEnd = parseClock(row.end, `${path} period ${row.node}`);
  }
}

function readDuration(rule: JsonObjectNode, key: string, defaultValue: number,
  minimum: number, path: string): number {
  if (rule.find(key) === null) return defaultValue;
  const value: number = getInteger(rule, key, `${path}.${key}`);
  if (value < minimum || value > MAX_SOURCE_INTEGER) {
    throw new Error(`${path}.${key} must be in ${minimum}..${MAX_SOURCE_INTEGER}`);
  }
  return value;
}

// ─── 主入口 ────────────────────────────────────────────────────────

/**
 * 校验基准作息与组合配置, 返回可按日期解析的方案。
 * 非法输入抛错 — 调用方负责回退, 绝不用宽松默认值修补。
 */
export function validateSchedule(baseJson: string, comboJson: string): ValidatedSchedule {
  const baseNode: JsonNode = parseStrictJson(baseJson, 'base');
  if (baseNode.kind !== KIND_ARRAY) {
    throw new Error('base must be an array');
  }
  const baseArray: JsonArrayNode = baseNode as JsonArrayNode;
  if (baseArray.items.length < 1 || baseArray.items.length > MAX_PERIODS) {
    throw new Error(`base must contain 1..${MAX_PERIODS} periods`);
  }
  const firstItem: JsonNode = baseArray.items[0];
  if (firstItem.kind !== KIND_OBJECT) {
    throw new Error('base[0] must be an object');
  }
  const first: JsonObjectNode = firstItem as JsonObjectNode;
  const sourceBase: boolean = first.find('number') !== null;
  const base: EffectivePeriodRow[] = parseRows(baseArray, sourceBase, 'base');
  let standardCount: number = 0;
  for (const row of base) {
    if (row.edge !== '') continue;
    standardCount++;
    if (row.node !== standardCount) {
      throw new Error('base period numbers must be ordered and consecutive from 1');
    }
  }
  validateCompleteRows(base, 'base');
  const baseTimeJson: string = buildTimeJsonFromRows(base);

  const comboNode: JsonNode = parseStrictJson(comboJson, 'combination');
  if (comboNode.kind !== KIND_OBJECT) {
    throw new Error('combination must be an object');
  }
  const combo: JsonObjectNode = comboNode as JsonObjectNode;
  const schedule: ValidatedSchedule = new ValidatedSchedule();
  schedule.baseTimeJson = baseTimeJson;
  const nameEntry: JsonEntry | null = combo.find('name');
  if (nameEntry !== null) {
    if (nameEntry.value.kind !== KIND_STRING) {
      throw new Error('combination.name must be a string');
    }
    schedule.name = (nameEntry.value as JsonStringNode).value;
  }

  const rulesEntry: JsonEntry | null = combo.find('publicSchedules');
  if (rulesEntry === null || rulesEntry.value.kind !== KIND_ARRAY) {
    throw new Error('combination.publicSchedules must be an array');
  }
  const rulesArray: JsonArrayNode = rulesEntry.value as JsonArrayNode;

  for (let index: number = 0; index < rulesArray.items.length; index++) {
    const path: string = `publicSchedules[${index}]`;
    const ruleItem: JsonNode = rulesArray.items[index];
    if (ruleItem.kind !== KIND_OBJECT) {
      throw new Error(`${path} must be an object`);
    }
    const ruleJson: JsonObjectNode = ruleItem as JsonObjectNode;
    const rule: EffectivePeriodRule = new EffectivePeriodRule();
    rule.name = getString(ruleJson, 'name', path);
    rule.startDate = parseYmdDate(getString(ruleJson, 'startDate', path), `${path}.startDate`);
    rule.endDate = parseYmdDate(getString(ruleJson, 'endDate', path), `${path}.endDate`);
    if (rule.endDate < rule.startDate) {
      throw new Error(`${path}.endDate must not precede startDate`);
    }
    rule.defaultClassDuration = readDuration(ruleJson, 'defaultClassDuration', 45, 1, path);
    rule.defaultBreakDuration = readDuration(ruleJson, 'defaultBreakDuration', 10, 0, path);

    const slotsEntry: JsonEntry | null = ruleJson.find('timeSlots');
    if (slotsEntry === null || slotsEntry.value.kind !== KIND_ARRAY) {
      throw new Error(`${path}.timeSlots must be an array`);
    }
    const differencesArray: JsonArrayNode = slotsEntry.value as JsonArrayNode;
    if (differencesArray.items.length > base.length) {
      throw new Error(`${path} contains too many difference periods`);
    }
    const differences: EffectivePeriodRow[] = parseRows(differencesArray, true, `${path}.timeSlots`);
    rule.timeSlots = differences;

    const seen: Set<number> = new Set<number>();
    for (const difference of differences) {
      if (seen.has(difference.node)) {
        throw new Error(`${path} contains duplicate difference period numbers`);
      }
      seen.add(difference.node);
      if (!base.some((row: EffectivePeriodRow): boolean => row.node === difference.node)) {
        throw new Error(`${path} difference period numbers must exist in the base`);
      }
    }

    const merged: EffectivePeriodRow[] = [];
    for (const row of base) {
      let replaced: EffectivePeriodRow | null = null;
      for (const difference of differences) {
        if (difference.node === row.node) {
          replaced = difference;
          break;
        }
      }
      if (replaced === null) {
        merged.push(new EffectivePeriodRow(row.node, row.start, row.end, row.edge));
      } else {
        merged.push(new EffectivePeriodRow(row.node, replaced.start, replaced.end, row.edge));
      }
    }
    validateCompleteRows(merged, path);
    rule.timeJson = buildTimeJsonFromRows(merged);
    schedule.publicSchedules.push(rule);
  }

  return schedule;
}

/**
 * 解析某一天生效的 timeJson。
 * date 为 yyyyMMdd 整数; 非法输入抛错。
 */
export function resolveEffectiveTimeJson(baseJson: string, comboJson: string, date: number): string {
  return validateSchedule(baseJson, comboJson).resolve(date);
}

/**
 * 解析某一天生效的 timeJson — 日期用 "YYYY-MM-DD" 字符串。
 */
export function resolveEffectiveTimeJsonByDateString(
  baseJson: string, comboJson: string, date: string): string {
  return resolveEffectiveTimeJson(baseJson, comboJson, parseYmdDate(date, 'date'));
}

/** Date → yyyyMMdd 整数 (本地时区, 等同 LocalDate.now()) */
export function dateToYmd(date: Date): number {
  const year: number = date.getFullYear();
  const month: number = date.getMonth() + 1;
  const day: number = date.getDate();
  return year * 10000 + month * 100 + day;
}

/** 今天的 yyyyMMdd 整数 */
export function todayYmd(): number {
  return dateToYmd(new Date());
}

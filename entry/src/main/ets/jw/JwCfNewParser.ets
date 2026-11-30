import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import {
  asJsonObject, jsonOptArray, jsonOptInt, jsonOptText, parseJsonOrNull, isValidTimeRange,
  weekIntList2WeekBeanList
} from './JwParserSupport';
import {
  parseHtml, SimpleHtmlElement
} from './SimpleHtml';
import {
  attr, decodeEntities, elementText, regexEntire, removeSuffix, selectAll
} from './JwExplicitScheduleBounds';

/**
 * 新青果 NTSS (FullCalendar 形态) 课表 JSON 解析器 (type=cf_new)。
 *
 * 登记学校：江西中医药大学 (jiaowu.jxutcm.edu.cn)。原采集包未归档，当前用合成响应验证。
 * 与其它 JwParser 子类不同：source 不是 HTML，而是抓取侧 (CF_NEW_FETCH_JS) 组装的
 * 组合 JSON 信封 —
 *
 *   {"sleepyCfNtss":true,"xnxqdm":"202601","startDate":"2026-09-07",
 *    "weeks":[{"week":1,"rows":[{…}]},…],
 *    "periods":[{"node":1,"start":"08:30","end":"09:10"},…]}
 *
 * rows 为 POST /new/student/xsgrkb/getCalendarWeekDatas 原始行（JS 只透传不解码，
 * 跨语言 invariant）。现有适配的字段约定：
 *   kcmc=课名  teaxms=教师  jxcdmc=教学场地  xq=星期(1-7)  ps/pe=起止节（**零填充且可为空串**，
 *   空串时以行内 qssj/jssj 对 periods 节次时间反推节点）
 *   zc=**单周次**（"2"，与所在请求周一致 — 全学期周次归属由逐周请求的 week 决定；
 *   兼容旧假设的全学期串形态：zc 展开多于 1 个周次时以其为准）
 *   kcbh=课号  jxbmc=教学班  bapjxcd='1'=排课不用场地（jxcdmc 空）
 *
 * 抓取侧按页面明确周次逐周采集，兼容历史 bucket week=0 输入。同一门课在其 occurring
 * 的每周各有一行，本 parser 按唯一键 (kcbh|kcmc|teaxms|jxcdmc|xq|ps|pe|jxbmc) 聚合
 * **合并周次集合**，周次归属优先取行自身 zc（两种形态下都正确），缺失才回退所在请求周；
 * 复用 weekIntList2WeekBeanList 折叠为 (start,end,type) 三元组。
 *
 * 另有一条 HTML 通路: 页面 [lay-tips] 属性内嵌课表 HTML (Android 的 JwCfNewHtmlParser)。
 * 本工程没有同名文件, 按移植约定在本文件内私有实现一个等价类 (见 JwCfNewHtmlParserLike)。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwCfNewParser.kt
 *       + app/src/main/java/com/lingion/sleepy/data/jw/JwCfNewHtmlParser.kt
 */

/** 节次时间 (periods 行, JS 透传 businessHours)。 */
interface CfPeriod {
  node: number;
  start: string;
  end: string;
}

/** 跨周聚合桶：同 key 行共享课务元数据, 周次集合逐周累加。 */
interface CfAcc {
  name: string;
  room: string;
  teacher: string;
  day: number;
  startNode: number;
  endNode: number;
  startTime: string;
  endTime: string;
  weeks: number[];
}

/** 扁平化的一行 (row + 所属请求周)。 */
interface CfFlatRow {
  row: Record<string, Object>;
  weekNo: number;
}

/** 周次段 (start,end,type)。 */
interface CfWeekRun {
  first: number;
  last: number;
  type: number;
}

export class JwCfNewParser extends JwParser {

  constructor(source: string) {
    super(source);
  }

  override generateCourseList(): JwCourse[] {
    const htmlParser: JwCfNewHtmlParserLike = new JwCfNewHtmlParserLike(this.source);
    if (htmlParser.confidence() > 0) {
      return htmlParser.generateCourseList();
    }
    const parsed: Object | null = parseJsonOrNull(this.source);
    if (parsed === null) {
      return [];
    }
    const root: Record<string, Object> | null = asJsonObject(parsed);
    if (root === null) {
      return [];
    }
    if (root['requestedWeeks'] !== undefined && root['requestedWeeks'] !== null) {
      this.validateCapture(root);
    }
    const weeksArr: Object[] | null = jsonOptArray(root, 'weeks');
    if (weeksArr === null) {
      return [];
    }
    const periods: CfPeriod[] = this.parsePeriods(jsonOptArray(root, 'periods'));

    // 两遍扫描。第一遍: 收集全部行 + 从行自身派生 节次时间→节点 回退映射 —
    // ps/pe 空串的行 (如 操作系统) 依赖 periods (businessHours) 反推, 但真机上
    // 该变量可能抠不到; 此时用同响应里带 ps+qssj / pe+jssj 的行锚定时间→节点。
    const flatRows: CfFlatRow[] = [];
    const startByTime: Map<string, number[]> = new Map<string, number[]>();
    const endByTime: Map<string, number[]> = new Map<string, number[]>();
    for (const period of periods) {
      cfRemember(startByTime, period.start, period.node);
      cfRemember(endByTime, period.end, period.node);
    }
    for (const element of weeksArr) {
      const week: Record<string, Object> | null = asJsonObject(element);
      if (week === null) {
        continue;
      }
      // week=0 → 单请求全量 bucket, 周次全部来自行 zc
      const weekNo: number = jsonOptInt(week, 'week', 0);
      const rows: Object[] | null = jsonOptArray(week, 'rows');
      if (rows === null) {
        continue;
      }
      for (const rowElement of rows) {
        const o: Record<string, Object> | null = asJsonObject(rowElement);
        if (o === null) {
          continue;
        }
        const flat: CfFlatRow = { row: o, weekNo: weekNo };
        flatRows.push(flat);
        const xq: number | null = cfIntOrNull(jsonOptText(o, 'xq').trim());
        if (xq === null || xq < 1 || xq > 7) {
          continue;
        }
        const ps: number | null = cfIntOrNull(jsonOptText(o, 'ps').trim());
        const qssj: string = cfNormTime(jsonOptText(o, 'qssj'));
        const pe: number | null = cfIntOrNull(jsonOptText(o, 'pe').trim());
        const jssj: string = cfNormTime(jsonOptText(o, 'jssj'));
        if (ps !== null && pe !== null && ps > 0 && pe >= ps && isValidTimeRange(qssj, jssj)) {
          cfRemember(startByTime, qssj, ps);
          cfRemember(endByTime, jssj, pe);
        }
      }
    }

    const acc: Map<string, CfAcc> = new Map<string, CfAcc>();
    const accOrder: string[] = [];
    for (const flat of flatRows) {
      const o: Record<string, Object> = flat.row;
      const name: string = jsonOptText(o, 'kcmc').trim();
      if (name.trim().length === 0) {
        continue;
      }
      const teacher: string = jsonOptText(o, 'teaxms').trim();
      let room: string = jsonOptText(o, 'jxcdmc').trim();
      if (room.length === 0) {
        room = jsonOptText(o, 'bapjxcd') === '1' ? '不用场地' : '';
      }
      const day: number | null = cfIntOrNull(jsonOptText(o, 'xq').trim());
      if (day === null) {
        continue;
      }
      if (day < 1 || day > 7) {
        continue;
      }
      // ps/pe 零填充且可为空串 — 空串时反推节点: businessHours periods →
      // 同响应行自锚定映射 (仍失败则丢行)
      const qssjN: string = cfNormTime(jsonOptText(o, 'qssj'));
      const jssjN: string = cfNormTime(jsonOptText(o, 'jssj'));
      if (jsonOptText(o, 'qssj').trim().length > 0 && qssjN.length === 0) {
        continue;
      }
      if (jsonOptText(o, 'jssj').trim().length > 0 && jssjN.length === 0) {
        continue;
      }
      if (qssjN.length > 0 && jssjN.length > 0 && !isValidTimeRange(qssjN, jssjN)) {
        continue;
      }
      const psText: string = jsonOptText(o, 'ps').trim();
      const peText: string = jsonOptText(o, 'pe').trim();
      // Only absent coordinates may be inferred. Conflicting time maps have no unique answer.
      let startNode: number | null;
      if (psText.length > 0) {
        startNode = cfIntOrNull(psText);
      } else {
        startNode = cfSingleNode(startByTime, qssjN);
      }
      if (startNode === null) {
        continue;
      }
      let endNode: number | null;
      if (peText.length > 0) {
        endNode = cfIntOrNull(peText);
      } else {
        endNode = cfSingleNode(endByTime, jssjN);
      }
      if (endNode === null) {
        continue;
      }
      if (startNode <= 0 || endNode < startNode) {
        continue;
      }
      const hasTime: boolean = isValidTimeRange(qssjN, jssjN);
      const startTime: string = hasTime ? qssjN : '';
      const endTime: string = hasTime ? jssjN : '';
      // 周次归属: 优先行自身 zc — 全量形态 (bucket week=0) 行 zc 即所属周;
      // 逐周兜底形态行 zc == 请求周, 同样正确; zc 缺失才回退所在请求周
      const zc: string = jsonOptText(o, 'zc').trim();
      let addWeeks: number[];
      if (zc.length > 0) {
        addWeeks = cfStrictWeeks(zc);
      } else {
        addWeeks = flat.weekNo >= 1 && flat.weekNo <= 366 ? [flat.weekNo] : [];
      }
      if (addWeeks.length === 0) {
        continue;
      }
      const key: string = [
        jsonOptText(o, 'kcbh'), name, teacher, room,
        day.toString(), startNode.toString(), endNode.toString(),
        jsonOptText(o, 'jxbmc'), startTime, endTime
      ].join('|');
      let bucket: CfAcc | undefined = acc.get(key);
      if (bucket === undefined) {
        bucket = {
          name: name, room: room, teacher: teacher, day: day,
          startNode: startNode, endNode: endNode,
          startTime: startTime, endTime: endTime, weeks: []
        };
        acc.set(key, bucket);
        accOrder.push(key);
      }
      for (const week of addWeeks) {
        bucket.weeks.push(week);
      }
    }

    const result: JwCourseRecord[] = [];
    for (const key of accOrder) {
      const bucket: CfAcc | undefined = acc.get(key);
      if (bucket === undefined) {
        continue;
      }
      const weeks: number[] = cfDistinctSorted(bucket.weeks);
      for (const wb of weekIntList2WeekBeanList(weeks)) {
        result.push(createCourse(bucket.name, bucket.room, bucket.teacher, bucket.day,
          bucket.startNode, bucket.endNode, wb.first, wb.last, wb.parity,
          bucket.startTime, bucket.endTime));
      }
    }
    return result;
  }

  override confidence(): number {
    const htmlParser: JwCfNewHtmlParserLike = new JwCfNewHtmlParserLike(this.source);
    if (htmlParser.confidence() > 0) {
      return 100;
    }
    if (this.source.indexOf('sleepyCfNtss') < 0) {
      return 0;
    }
    const hasFields: boolean = this.source.indexOf('kcmc') >= 0 && this.source.indexOf('"zc"') >= 0;
    return hasFields ? 100 : 70;
  }

  override matchedFeatures(): string[] {
    const htmlParser: JwCfNewHtmlParserLike = new JwCfNewHtmlParserLike(this.source);
    const htmlFeatures: string[] = htmlParser.matchedFeatures();
    if (htmlFeatures.length > 0) {
      return htmlFeatures;
    }
    if (this.source.indexOf('sleepyCfNtss') < 0) {
      return [];
    }
    const features: string[] = [];
    features.push('sleepyCfNtss');
    if (this.source.indexOf('weeks') >= 0) {
      features.push('weeks');
    }
    if (this.source.indexOf('kcmc') >= 0) {
      features.push('字段=kcmc');
    }
    if (this.source.indexOf('teaxms') >= 0) {
      features.push('字段=teaxms');
    }
    if (this.source.indexOf('jxcdmc') >= 0) {
      features.push('字段=jxcdmc');
    }
    if (this.source.indexOf('"ps"') >= 0 && this.source.indexOf('"pe"') >= 0) {
      features.push('字段=ps/pe');
    }
    return features;
  }

  override nameForDiag(): string {
    return 'JwCfNewParser';
  }

  /**
   * 周次串 → 周次列表。逗号分隔的数字为主形态（"1,2,3"），
   * 兼容区间段（"1-16"）与混合（"1-8,10,12-16"）；非法 token 跳过。
   * 对应 Android 的 JwCfNewParser.Companion.parseWeekList。
   */
  static parseWeekList(zcs: string): number[] {
    const rangeRe: RegExp = new RegExp('^(\\d+)\\s*[-~—]\\s*(\\d+)$');
    const result: number[] = [];
    for (const raw of zcs.split(',')) {
      const token: string = raw.trim();
      const range: RegExpExecArray | null = regexEntire(token, rangeRe);
      if (range !== null) {
        const a: number | null = cfIntOrNull(range[1]);
        const b: number | null = cfIntOrNull(range[2]);
        if (a === null || b === null) {
          continue;
        }
        if (a <= b) {
          for (let week = a; week <= b; week++) {
            result.push(week);
          }
        }
        continue;
      }
      const single: number | null = cfIntOrNull(token);
      if (single !== null && single >= 1) {
        result.push(single);
      }
    }
    return result;
  }

  /** 节次时间行 → 有效节次表。 */
  private parsePeriods(arr: Object[] | null): CfPeriod[] {
    if (arr === null) {
      return [];
    }
    const list: CfPeriod[] = [];
    for (const element of arr) {
      const o: Record<string, Object> | null = asJsonObject(element);
      if (o === null) {
        continue;
      }
      const node: number = jsonOptInt(o, 'node', 0);
      if (node < 1) {
        continue;
      }
      const start: string = cfNormTime(jsonOptText(o, 'start'));
      const end: string = cfNormTime(jsonOptText(o, 'end'));
      if (isValidTimeRange(start, end)) {
        list.push({ node: node, start: start, end: end });
      }
    }
    return list;
  }

  /**
   * T8 采集校验: 逐周请求的响应必须与 requestedWeeks 一一对应。
   * 对应 Android 的 JwCfNewParser.validateCapture (require → IllegalArgumentException)。
   */
  private validateCapture(root: Record<string, Object>): void {
    const requested: Object[] | null = jsonOptArray(root, 'requestedWeeks');
    if (requested === null || requested.length === 0) {
      throw new Error('Missing requested weeks');
    }
    const expected: number[] = [];
    for (const element of requested) {
      const week: number | null = cfWeekNumber(element);
      if (week === null) {
        throw new Error('Invalid requested weeks');
      }
      expected.push(week);
    }
    if (cfDistinctSorted(expected).length !== expected.length) {
      throw new Error('Invalid requested weeks');
    }
    const buckets: Object[] | null = jsonOptArray(root, 'weeks');
    if (buckets === null || buckets.length !== expected.length) {
      throw new Error('Incomplete week capture');
    }
    const actual: number[] = [];
    for (const element of buckets) {
      const bucket: Record<string, Object> | null = asJsonObject(element);
      if (bucket === null || jsonOptArray(bucket, 'rows') === null) {
        throw new Error('Invalid week bucket');
      }
      const week: number | null = cfWeekNumber(bucket['week']);
      if (week === null) {
        throw new Error('Mismatched week capture');
      }
      actual.push(week);
    }
    const distinctActual: number[] = cfDistinctSorted(actual);
    if (distinctActual.length !== actual.length) {
      throw new Error('Mismatched week capture');
    }
    const distinctExpected: number[] = cfDistinctSorted(expected);
    if (distinctActual.length !== distinctExpected.length) {
      throw new Error('Mismatched week capture');
    }
    for (const week of distinctExpected) {
      if (distinctActual.indexOf(week) < 0) {
        throw new Error('Mismatched week capture');
      }
    }
  }
}

// ─── 私有辅助 (JwCfNewParser.kt) ─────────────────────────────────────────

/** 记一次 时间→节次 映射 (只记正节次与非空时间)。 */
function cfRemember(map: Map<string, number[]>, time: string, node: number): void {
  if (node <= 0 || time.length === 0) {
    return;
  }
  const existing: number[] | undefined = map.get(time);
  if (existing === undefined) {
    map.set(time, [node]);
    return;
  }
  if (existing.indexOf(node) < 0) {
    existing.push(node);
  }
}

/** 时间→节次 的唯一解 (Android 的 singleOrNull): 多解视为无解。 */
function cfSingleNode(map: Map<string, number[]>, time: string): number | null {
  if (time.length === 0) {
    return null;
  }
  const nodes: number[] | undefined = map.get(time);
  if (nodes === undefined || nodes.length !== 1) {
    return null;
  }
  return nodes[0];
}

/** "10:15:00"/"10:15" → "10:15" (小时位补零, 兼容 periods 与行内时间格式差异)。 */
function cfNormTime(t: string): string {
  const match: RegExpExecArray | null = regexEntire(t.trim(), CF_TIME_PATTERN);
  if (match === null) {
    return '';
  }
  const h: number = parseInt(match[1], 10);
  const m: number = parseInt(match[2], 10);
  // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
  // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
  const secondText: string = match[3] ?? '';
  const s: number = secondText.length > 0 ? parseInt(secondText, 10) : 0;
  if (isNaN(h) || isNaN(m) || isNaN(s) || h < 0 || h > 23 || m < 0 || m > 59 || s < 0 || s > 59) {
    return '';
  }
  return cfPad2(h) + ':' + cfPad2(m);
}

/** 严格周次串 → 周次列表 (任一 token 非法则整串作废)。 */
function cfStrictWeeks(text: string): number[] {
  const weeks: number[] = [];
  for (const raw of text.split(',')) {
    const match: RegExpExecArray | null = regexEntire(raw.trim(), CF_WEEK_TOKEN_PATTERN);
    if (match === null) {
      return [];
    }
    const from: number | null = cfIntOrNull(match[1]);
    if (from === null) {
      return [];
    }
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
    // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
    const secondText: string = match[2] ?? '';
    const to: number | null = secondText.length > 0 ? cfIntOrNull(secondText) : from;
    if (to === null) {
      return [];
    }
    // Resource bound for malformed input, not a claimed official semester length.
    if (from <= 0 || to < from || to > 366) {
      return [];
    }
    for (let week = from; week <= to; week++) {
      if (weeks.indexOf(week) < 0) {
        weeks.push(week);
      }
    }
  }
  weeks.sort((left: number, right: number): number => left - right);
  return weeks;
}

/** 字符串转整数, 失败返回 null (对应 Kotlin toIntOrNull)。 */
function cfIntOrNull(value: string): number | null {
  const trimmed: string = value.trim();
  if (!/^[+-]?[0-9]+$/.test(trimmed)) {
    return null;
  }
  const parsed: number = parseInt(trimmed, 10);
  return isNaN(parsed) ? null : parsed;
}

/** 周次编号 (数字或纯数字字符串), 越界返回 null。 */
function cfWeekNumber(value: Object): number | null {
  if (value === undefined || value === null) {
    return null;
  }
  let text: string;
  if (typeof value === 'number') {
    text = String(value);
  } else if (typeof value === 'string') {
    text = value as string;
  } else {
    return null;
  }
  if (!/^[0-9]+$/.test(text)) {
    return null;
  }
  const parsed: number = parseInt(text, 10);
  if (isNaN(parsed) || parsed < 1 || parsed > 366) {
    return null;
  }
  return parsed;
}

/** 去重并升序。 */
function cfDistinctSorted(values: number[]): number[] {
  const result: number[] = [];
  for (const value of values) {
    if (result.indexOf(value) < 0) {
      result.push(value);
    }
  }
  result.sort((left: number, right: number): number => left - right);
  return result;
}

/** 两位补零。 */
function cfPad2(value: number): string {
  const text: string = value.toString();
  return text.length >= 2 ? text : '0' + text;
}

/** "HH:mm" / "HH:mm:ss" 文法。 */
const CF_TIME_PATTERN: RegExp = new RegExp('^([0-9]{1,2}):([0-9]{1,2})(?::([0-9]{2}))?$');

/** 周次 token 文法: "12" 或 "3-9"。 */
const CF_WEEK_TOKEN_PATTERN: RegExp = new RegExp('^([0-9]+)(?:\\s*[-~—]\\s*([0-9]+))?$');

// ─── HTML 通路 (对应 Android 的 JwCfNewHtmlParser.kt) ─────────────────────

/**
 * WakeUp 6.6.2 cf_new: each lay-tips attribute contains a labelled lesson table.
 *
 * Android 有独立的 JwCfNewHtmlParser.kt; 本工程没有该文件 (移植清单里没有它),
 * 按约定在本文件内私有实现一个等价类, 供 JwCfNewParser 先行探路。
 */
class JwCfNewHtmlParserLike extends JwParser {

  private tips: string[] = [];

  constructor(source: string) {
    super(source);
    this.tips = this.collectTips(source);
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const tip of this.tips) {
      const doc: SimpleHtmlElement = parseHtml(tip);
      const labels: SimpleHtmlElement[] = selectAll(doc, 'th');
      const values: SimpleHtmlElement[] = selectAll(doc, 'td');
      if (labels.length !== values.length) {
        continue;
      }
      const fields: Map<string, string> = new Map<string, string>();
      for (let index = 0; index < labels.length; index++) {
        const label: string = cfLabel(elementText(labels[index]));
        const value: string = elementText(values[index]).trim();
        fields.set(label, value);
      }
      const rawName: string = cfField(fields, '课程');
      const name: string = cfSubstringAfter(rawName, ']').trim().length > 0
        ? cfSubstringAfter(rawName, ']') : rawName;
      const day: number | null = cfIntOrNull(cfField(fields, '星期'));
      if (day === null) {
        continue;
      }
      const nodeMatch: RegExpExecArray | null =
        regexEntire(cfField(fields, '节次'), CF_NODE_PATTERN);
      if (nodeMatch === null) {
        continue;
      }
      const first: number | null = cfIntOrNull(nodeMatch[1]);
      if (first === null) {
        continue;
      }
      // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
      // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
      const secondText: string = nodeMatch[2] ?? '';
      const last: number | null = secondText.length > 0 ? cfIntOrNull(secondText) : first;
      if (last === null) {
        continue;
      }
      if (name.trim().length === 0 || day < 1 || day > 7 || first <= 0 || last < first) {
        continue;
      }
      const weekRuns: CfWeekRun[] | null = cfParseWeeks(cfField(fields, '上课周次'));
      if (weekRuns === null) {
        continue;
      }
      const teacher: string = cfField(fields, '授课教师');
      const room: string = cfField(fields, '教学场地');
      for (const run of weekRuns) {
        output.push(createCourse(name, room, teacher, day, first, last,
          run.first, run.last, run.type));
      }
    }
    return cfDistinctCourses(output);
  }

  override confidence(): number {
    return this.tips.length === 0 ? 0 : 100;
  }

  override matchedFeatures(): string[] {
    return this.tips.length === 0 ? [] : ['lay-tips', '上课任务['];
  }

  /** 页面里所有含"上课任务["的 lay-tips 属性值。 */
  private collectTips(source: string): string[] {
    const tips: string[] = [];
    let doc: SimpleHtmlElement;
    try {
      doc = parseHtml(source);
    } catch (error) {
      return tips;
    }
    for (const element of selectAll(doc, '[lay-tips]')) {
      const raw: string = attr(element, 'lay-tips');
      // 属性值在源里是 HTML 转义过的, Jsoup 的 attr() 已经解码过一次。
      const decoded: string = decodeEntities(raw);
      if (decoded.indexOf('上课任务[') >= 0) {
        tips.push(decoded);
      }
    }
    return tips;
  }
}

/** 表头文本去掉结尾的中英文冒号 (Android 的 removeSuffix("：").removeSuffix(":") )。 */
function cfLabel(text: string): string {
  const trimmed: string = text.trim();
  if (trimmed.endsWith('：')) {
    return trimmed.substring(0, trimmed.length - 1);
  }
  return removeSuffix(trimmed, ':');
}

/** 取字段 (缺键返回空串)。 */
function cfField(fields: Map<string, string>, key: string): string {
  const value: string | undefined = fields.get(key);
  return value !== undefined ? value : '';
}

/** Kotlin 的 substringAfter(delimiter): 没有分隔符时返回整串。 */
function cfSubstringAfter(text: string, delimiter: string): string {
  const index: number = text.indexOf(delimiter);
  return index < 0 ? text : text.substring(index + delimiter.length);
}

/** 上课周次文本 → 周次段列表; 形态不合法返回 null (整块跳过)。 */
function cfParseWeeks(text: string): CfWeekRun[] | null {
  if (text.trim().length === 0) {
    return null;
  }
  const runs: CfWeekRun[] = [];
  for (const part of text.split(new RegExp('[,，]'))) {
    const token: string = part.trim().split('（').join('(').split('）').join(')');
    const match: RegExpExecArray | null = regexEntire(token, CF_WEEK_FORM_PATTERN);
    if (match === null) {
      return null;
    }
    const from: number | null = cfIntOrNull(match[1]);
    if (from === null) {
      return null;
    }
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
    // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
    const secondText: string = match[2] ?? '';
    const to: number | null = secondText.length > 0 ? cfIntOrNull(secondText) : from;
    if (to === null) {
      return null;
    }
    if (from <= 0 || to < from) {
      return null;
    }
    const thirdText: string = match[3] ?? '';
    const fourthText: string = match[4] ?? '';
    const parity: string = thirdText.length > 0 ? thirdText : fourthText;
    const type: number = parity === '单' ? 1 : (parity === '双' ? 2 : 0);
    runs.push({ first: from, last: to, type: type });
  }
  return runs;
}

/** 课程去重 (Android 的 distinct(): 字段全同即视为重复)。 */
function cfDistinctCourses(courses: JwCourseRecord[]): JwCourseRecord[] {
  const seen: string[] = [];
  const result: JwCourseRecord[] = [];
  for (const course of courses) {
    const key: string = [
      course.name, course.room, course.teacher, course.day, course.startNode, course.endNode,
      course.startWeek, course.endWeek, course.type
    ].join('');
    if (seen.indexOf(key) < 0) {
      seen.push(key);
      result.push(course);
    }
  }
  return result;
}

/** 节次文法: "3" / "第3节" / "3-4节"。 */
const CF_NODE_PATTERN: RegExp = new RegExp('^第?\\s*([0-9]+)(?:\\s*-\\s*([0-9]+))?\\s*节$');

/** 周次形态文法: "1-16" / "第1-16周" / "1-16(单周)" / "1-16单周"。 */
const CF_WEEK_FORM_PATTERN: RegExp =
  new RegExp('^第?\\s*([0-9]+)(?:\\s*-\\s*([0-9]+))?\\s*(单|双)?周?(?:\\((单|双)周?\\))?$');

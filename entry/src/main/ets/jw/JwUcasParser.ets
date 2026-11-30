import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, selectAll, selectFirstOf, elementText, elementChildren, attr,
  EXPLICIT_SCHEDULE_RESOURCE_BOUND
} from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { JwScriptJson, ScriptLiteral } from './JwParserSupport';

/**
 * Port of the Android JwUcasParser.kt.
 *
 * 中国科学院大学选课系统个人课表解析器。
 *
 * #18 (UCAS 适配) — 数据来源有三条路径:
 *
 * 1. **HTML 详情路径 (权威, exact-week)**: `/course/personSchedule` 网格页的每个课程格
 *    链到 `/course/coursetime/<courseId>` 详情页 (托管在 xkcts.ucas.ac.cn:8443,
 *    免登录)。详情页按「上课时间 / 上课地点 / 上课周次」三行一组给数据:
 *
 *        星期二： 第3、4节。  |  教一楼009  |  2、3、4、5、7、8、9、10、11、12
 *
 *    周次是顿号枚举 (实测字符集仅 0-9 与 、), 与 JSON 契约的位图编码完全不同源。
 *
 * 2. **JSON 路径 (ldiex 契约, exact-week)**: ldiex/UCAS_Course_Schedule_Convertor 启发的契约 ——
 *    `selectedCourse.json` 列出学期所有课程, 每门课的 `{courseId}.json` 暴露
 *    `courseTimeList[]`, 每个元素的 `courseWeek` 是整数位图 (低位 = 第 1 周),
 *    `courseTime` 是低位周次编码 + 高位 12 bit 节次位图。解码约定:
 *
 *        weekBinary  = bin(int(courseWeek))[2:][::-1]
 *        timeBinary  = bin(int(courseTime))[2:]
 *        dayBits     = timeBinary[:-12]              // 高位段, 直接查表得星期 1..7
 *        nodeBits    = timeBinary[-12:][::-1]        // 12 bit 节次位图, 位 i=1 -> 第 i+1 节
 *
 * 3. **HTML 网格路径 (fallback)**: 服务端渲染的个人课表页面 `/course/personSchedule`。
 *    表头 `节次/星期`, `tbody > tr > th` 是节次号, `td` 中 `a[href*=/course/coursetime/]`
 *    是课程名。网格未提供周次，必须与详情数据匹配后才产生课程。
 *
 * 三条路径的 confidence 特征在 [confidence] / [matchedFeatures] 上是独立的:
 * 命中任一即 confidence >= 90。
 */

/** A week segment: first..last plus the parity marker. */
interface UcasWeekRun {
  startWeek: number;
  endWeek: number;
  type: number;
}

/** One time block: the weekday, the node range, the room and the week set. */
interface DetailBlock {
  day: number;
  startNode: number;
  endNode: number;
  room: string;
  weeks: number[];
}

/** A detail page model: the course name plus its blocks. */
interface DetailPage {
  courseName: string;
  blocks: DetailBlock[];
}

/** One grid entry: the course name, its id, the weekday and the node. */
interface UcasEntry {
  name: string;
  id: string;
  day: number;
  node: number;
}

/** One named detail block, with the id of the page it came from. */
interface NamedBlock {
  name: string;
  id: string;
  block: DetailBlock;
}

/**
 * 组合源里详情页段的分段标记。[UcasDetailFetch] 把网格 HTML 与逐课详情页
 * 拼成一个 source 喂给本 parser; 解析器按标记切段, 标记里的 URL 仅信息性。
 */
export const DETAIL_MARKER_OPEN: string = '<!--sleepy-ucas-detail:';
export const DETAIL_MARKER_CLOSE: string = '<!--/sleepy-ucas-detail-->';

/** UCAS 详情站 host (相对形态 /course/coursetime/<id> 补全用) */
const DETAIL_HOST: string = 'https://xkcts.ucas.ac.cn:8443';

/**
 * ldiex/UCAS_Course_Schedule_Convertor 实测 dayBits -> 星期 1..7 (POSITIVE 证据)。
 * dayBits 是 `courseTime` 二进制去掉末尾 12 bit 后剩下的前缀, 正序字典序。
 * 任何 dayBits 不在表内 → 视为异常数据, 跳过该 schedule。
 */
const DAY_BITS: Map<string, number> = new Map<string, number>([
  ['10', 1],
  ['11', 1],
  ['100', 2],
  ['110', 3],
  ['1000', 4],
  ['1010', 5],
  ['1100', 6],
  ['1110', 7]
]);

/** 课程周次类型: 0=每周, 1=单周, 2=单双周(位图) — 与 [JwCourse.type] 契约一致 */
const TYPE_DEFAULT: number = 0;
const TYPE_ODD: number = 1;
const TYPE_EVEN: number = 2;

/** 详情页 URL: 绝对形态 (网格真实形态) */
const DETAIL_URL_ABS: RegExp = new RegExp('https?://[^\\s"\'<>]+/course/coursetime/\\d+');
/** 详情页 URL: 相对形态容错 */
const DETAIL_URL_REL: RegExp = new RegExp('["\'\\s](\\/course\\/coursetime\\/\\d+)');
/** 组合源切段: 取每个详情页 HTML 段 (标记内 URL 不参与解析) */
const DETAIL_SECTION_RE: RegExp = new RegExp(
  '<!--sleepy-ucas-detail:(.*?)-->(.*?)<!--/sleepy-ucas-detail-->', 's');
/** 详情页行标签 (真实页面形态, 2026-09-08 v1.2 采集包) */
const LABEL_NAME: string = '课程名称';
const LABEL_TIME: string = '上课时间';
const LABEL_PLACE: string = '上课地点';
const LABEL_WEEKS: string = '上课周次';
/** 星期X → 1..7 (日/天 都算第 7 天) */
const DAY_NAMES: Map<string, number> = new Map<string, number>([
  ['一', 1], ['二', 2], ['三', 3], ['四', 4], ['五', 5], ['六', 6], ['日', 7], ['天', 7]
]);
/** "星期二： 第3、4节。" → 星期/节次列表 */
const DETAIL_TIME_RE: RegExp = /^星期\s*([一二三四五六日天])\s*[：:]\s*第?\s*([\d、，,\s\-–—~至]+?)\s*节[。.]?$/;
/** HTML 注释 (名字提取前先剥, 防注释文本带 课程名称： 误命中) */
const HTML_COMMENT_RE: RegExp = /<!--.*?-->/s;
/** 数字列表 token: 纯数字或范围 (1-16 / 1~16 / 1至16) */
const NUM_TOKEN: RegExp = /(\d+)\s*(?:[-–—~至]\s*(\d+))?/;
/** The course name line of a detail page. */
const RE_DETAIL_NAME: RegExp = /^课程名称\s*[：:]\s*(.+)$/;
/** The course id of a grid link. */
const RE_ID: RegExp = /\/course\/coursetime\/(\d+)/;

export class JwUcasParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUcasParser';
  }

  /**
   * 从网格 HTML 提取详情页 URL 列表 (绝对 + 相对, 去重保序)。
   * 抓取器 [UcasDetailFetch] 用它决定要抓哪些详情页。
   */
  static extractDetailUrls(gridHtml: string): string[] {
    const found: string[] = [];
    for (const match of gridHtml.match(new RegExp(DETAIL_URL_ABS.source, 'g')) ?? []) {
      if (found.indexOf(match) < 0) {
        found.push(match);
      }
    }
    for (const match of gridHtml.match(new RegExp(DETAIL_URL_REL.source, 'g')) ?? []) {
      const relative: string = match.substring(1);
      const absolute: string = DETAIL_HOST + relative;
      if (found.indexOf(absolute) < 0) {
        found.push(absolute);
      }
    }
    return found;
  }

  /** 组合源切段: 取每个详情页 HTML 段 (标记内 URL 不参与解析) */
  static detailSections(source: string): string[] {
    const result: string[] = [];
    const pattern: RegExp = new RegExp(DETAIL_SECTION_RE.source, 'g');
    let match: RegExpExecArray | null = pattern.exec(source);
    while (match !== null) {
      result.push(match[2]);
      match = pattern.exec(source);
    }
    return result;
  }

  /**
   * "2、3、4、5、7、8" → [2,3,4,5,7,8]。顿号枚举是实测唯一形态 (字符集仅 0-9 与 、),
   * 范围/逗号/全角逗号是宽容超集。范围 token 展开为逐周。
   */
  static parseNumberList(text: string): number[] {
    const out: number[] = [];
    for (const token of text.split(/[、，,]/)) {
      const trimmed: string = token.trim();
      const m: RegExpExecArray | null = new RegExp('^' + NUM_TOKEN.source + '$').exec(trimmed);
      if (m === null) {
        return [];
      }
      const a: number = parseInt(m[1], 10);
      const bText: string = m[2].length > 0 ? m[2] : m[1];
      const b: number = parseInt(bText, 10);
      if (isNaN(a) || isNaN(b)) {
        return [];
      }
      // Bound expansion independently of the school's semester configuration.
      if (a < 1 || a > 366 || b < a || b > 366) {
        return [];
      }
      for (let week = a; week <= b; week++) {
        out.push(week);
      }
    }
    const result: number[] = [];
    for (const week of out) {
      if (result.indexOf(week) < 0) {
        result.push(week);
      }
    }
    result.sort((left: number, right: number): number => left - right);
    return result;
  }

  /** The node list to the adjacent node segments. */
  static nodeSegments(nodes: number[]): UcasNodeRange[] {
    if (nodes.length === 0) {
      return [];
    }
    for (const node of nodes) {
      if (node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        return [];
      }
    }
    const result: UcasNodeRange[] = [];
    const sorted: number[] = nodes.slice().sort((left: number, right: number): number => left - right);
    for (const node of sorted) {
      if (result.length > 0 && result[result.length - 1].end === node) {
        continue;
      }
      const last: UcasNodeRange | undefined = result.length > 0 ? result[result.length - 1] : undefined;
      if (last !== undefined && node === last.end + 1) {
        result[result.length - 1] = { first: last.first, end: node };
      } else {
        result.push({ first: node, end: node });
      }
    }
    return result;
  }

  /**
   * 任意周次集合 → 可表示周次段。
   *
   * JwCourse 周次模型是 (startWeek, endWeek, type)。顿号枚举的周次集合常带洞
   * (实测 {2,3,4,5,7..12} 缺第 6 周), 强行 first..last + 每周会给空洞周造课;
   * 拆分规则: 步长 1 → 每周段; 步长 2 → 单/双周段; 两种步长混排时在步长切换处断开,
   * 缺口 > 2 也断开。单元素段 → 每周。
   */
  static splitWeekRuns(weeks: number[]): UcasWeekRun[] {
    const sorted: number[] = [];
    for (const week of weeks) {
      if (week > 0 && sorted.indexOf(week) < 0) {
        sorted.push(week);
      }
    }
    sorted.sort((left: number, right: number): number => left - right);
    if (sorted.length === 0) {
      return [];
    }
    const runs: UcasWeekRun[] = [];
    let runStart: number = 0;
    let prev: number = 0;
    let step: number = 0; // 0=未定, 1=每周, 2=单/双周
    for (const w of sorted) {
      if (runStart === 0) {
        runStart = w;
        prev = w;
        step = 0;
      } else if (w === prev + 1 && step !== 2) {
        prev = w;
        step = 1;
      } else if (w === prev + 2 && step !== 1) {
        prev = w;
        step = 2;
      } else {
        runs.push(JwUcasParser.flush(runStart, prev, step));
        runStart = w;
        prev = w;
        step = 0;
      }
    }
    runs.push(JwUcasParser.flush(runStart, prev, step));
    return runs;
  }

  private static flush(runStart: number, prev: number, step: number): UcasWeekRun {
    if (runStart === 0) {
      return { startWeek: 0, endWeek: 0, type: TYPE_DEFAULT };
    }
    const type: number = step === 2
      ? (runStart % 2 === 1 ? TYPE_ODD : TYPE_EVEN)
      : TYPE_DEFAULT;
    return { startWeek: runStart, endWeek: prev, type: type };
  }

  /**
   * 解析一个 `/course/coursetime/<id>` 详情页 HTML → [DetailPage]。
   * 三行一组 (上课时间/上课地点/上课周次) 按顺序组装; 缺时间行或周次行不完整的组丢弃。
   */
  static parseDetailPage(html: string): DetailPage | null {
    const doc = parseHtml(html);
    // 课程名称两种实测/宽容形态: ① 真实页 <p>课程名称：X</p> (标签+名同一文本节点);
    // ② 宽容兼容 th/td 分离行 (课程名称 | X)
    let name: string | null = null;
    for (const paragraph of selectAll(doc, 'p')) {
      const match: RegExpExecArray | null = RE_DETAIL_NAME.exec(elementText(paragraph).trim());
      if (match !== null) {
        name = match[1].trim();
        break;
      }
    }
    if (name === null) {
      for (const tr of selectAll(doc, 'tr')) {
        const th = selectFirstOf(tr, 'th');
        if (th !== null && elementText(th).trim() === LABEL_NAME) {
          const td = selectFirstOf(tr, 'td');
          if (td !== null) {
            name = elementText(td).trim();
            break;
          }
        }
      }
    }
    if (name === null || name.length === 0) {
      return null;
    }

    const blocks: DetailBlock[] = [];
    let pendingDay: number = 0;
    let pendingNodes: number[] = [];
    let pendingRoom: string = '';
    let pendingValid: boolean = false;
    for (const tr of selectAll(doc, 'tr')) {
      const th = selectFirstOf(tr, 'th');
      const td = selectFirstOf(tr, 'td');
      const label: string = th === null ? '' : elementText(th).trim();
      const value: string = td === null ? '' : elementText(td).trim();
      if (label === LABEL_TIME) {
        const match: RegExpExecArray | null = DETAIL_TIME_RE.exec(value);
        const nodes: number[] = match === null ? [] : JwUcasParser.parseNumberList(match[2]);
        pendingDay = match === null ? 0 : (DAY_NAMES.get(match[1]) ?? 0);
        pendingNodes = nodes;
        pendingRoom = '';
        pendingValid = pendingDay > 0 && JwUcasParser.nodeSegments(nodes).length > 0;
      } else if (label === LABEL_PLACE) {
        if (pendingValid) {
          pendingRoom = value;
        }
      } else if (label === LABEL_WEEKS) {
        if (pendingValid) {
          const weeks: number[] = [];
          for (const week of JwUcasParser.parseNumberList(value)) {
            if (week > 0) {
              weeks.push(week);
            }
          }
          if (weeks.length > 0 && pendingNodes.length > 0) {
            for (const segment of JwUcasParser.nodeSegments(pendingNodes)) {
              blocks.push({
                day: pendingDay,
                startNode: segment.first,
                endNode: segment.end,
                room: pendingRoom,
                weeks: weeks
              });
            }
          }
        }
        pendingValid = false;
      }
    }
    if (blocks.length === 0) {
      return null;
    }
    const page: DetailPage = { courseName: name, blocks: blocks };
    return page;
  }

  /** The detail pages of a document. */
  static parseDetailPages(html: string): DetailPage[] {
    const doc = parseHtml(html);
    const panels: SimpleHtmlElement[] = selectAll(doc, '.mc-body');
    if (panels.length === 0) {
      const page: DetailPage | null = JwUcasParser.parseDetailPage(html);
      return page === null ? [] : [page];
    }
    const result: DetailPage[] = [];
    for (const panel of panels) {
      const page: DetailPage | null = JwUcasParser.parseDetailPage(panel.html());
      if (page !== null) {
        result.push(page);
      }
    }
    return result;
  }

  override generateCourseList(): JwCourse[] {
    const json: JwCourseRecord[] | null = this.parseJson();
    if (json !== null) {
      return json;
    }
    return this.parseHtml();
  }

  override confidence(): number {
    if (JwUcasParser.parseDetailPages(this.source).length > 0) {
      return 100;
    }
    // JSON 路径: courseTimeList 列表 + selectedCourse 学期索引同时出现
    if (this.source.indexOf('"courseTimeList"') >= 0 &&
      this.source.indexOf('"selectedCourse"') >= 0) {
      return 95;
    }
    // HTML 路径: 个人课表 + 课程详情链接
    if (this.source.indexOf('个人课表') >= 0 &&
      this.source.indexOf('/course/coursetime/') >= 0) {
      return 90;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (JwUcasParser.parseDetailPages(this.source).length > 0) {
      result.push('ucas:explicit-detail');
    }
    if (this.source.indexOf('"courseTimeList"') >= 0) {
      result.push('json:courseTimeList');
    }
    if (this.source.indexOf('"selectedCourse"') >= 0) {
      result.push('json:selectedCourse');
    }
    if (this.source.indexOf('个人课表') >= 0) {
      result.push('title:个人课表');
    }
    if (this.source.indexOf('/course/coursetime/') >= 0) {
      result.push('href:/course/coursetime/');
    }
    return result;
  }

  /**
   * JSON 路径: 在 source 中挑出 `courseTimeList` 数组, 逐 schedule 解码。
   * 返回 null 表示 source 不含可解析 JSON, 调用方应回退 HTML 路径。
   */
  private parseJson(): JwCourseRecord[] | null {
    const courseTimeList: Object[] | null = this.extractCourseTimeList(this.source);
    if (courseTimeList === null) {
      return null;
    }
    const result: JwCourseRecord[] = [];
    for (const element of courseTimeList) {
      const item: Record<string, Object> | null = asJsonObjectValue(element);
      if (item === null) {
        continue;
      }
      const name: string = JwUcasParser.optString(item, 'courseName');
      if (name.length === 0) {
        continue;
      }
      const place: string = JwUcasParser.optString(item, 'coursePlace');
      const weekInt: number | null = JwUcasParser.optInt(item, 'courseWeek');
      if (weekInt === null) {
        continue;
      }
      const timeInt: number | null = JwUcasParser.optInt(item, 'courseTime');
      if (timeInt === null) {
        continue;
      }
      const weeks: number[] = JwUcasParser.decodeWeeks(weekInt);
      if (weeks.length === 0) {
        continue;
      }
      const decoded: UcasDecodedTime | null = JwUcasParser.decodeTime(timeInt);
      if (decoded === null) {
        continue;
      }
      for (const segment of JwUcasParser.nodeSegments(decoded.nodes)) {
        for (const run of JwUcasParser.splitWeekRuns(weeks)) {
          result.push(createCourse(name, place, '', decoded.day,
            segment.first, segment.end, run.startWeek, run.endWeek, run.type));
        }
      }
    }
    return result;
  }

  /**
   * 兼容两种 JSON 形态:
   *   A. 拼合文档: 顶层含 `courseTimeList` 数组 (ldiex 的 selectedCourse + 各 courseId 拼合场景)
   *   B. 单课文档: 顶层 courseTimeList 或嵌套 data 字段
   */
  private extractCourseTimeList(raw: string): Object[] | null {
    const trimmed: string = raw.replace(new RegExp(HTML_COMMENT_RE.source, 'g'), '').trim();
    if (trimmed.length === 0) {
      return null;
    }
    if (trimmed.startsWith('[')) {
      try {
        const parsed: Object[] = JSON.parse(trimmed) as Object[];
        return parsed;
      } catch (error) {
        console.error('JwUcasParser: JSON parse failed', error);
        return null;
      }
    }
    const literal: ScriptLiteral | null = JwScriptJson.find(trimmed, (item: ScriptLiteral): boolean => {
      const object: Record<string, Object> | null = asJsonObjectValue(item.value);
      if (object === null) {
        return false;
      }
      return Array.isArray(object['courseTimeList']);
    });
    if (literal === null) {
      return null;
    }
    const object: Record<string, Object> | null = asJsonObjectValue(literal.value);
    if (object === null) {
      return null;
    }
    const rows: Object | undefined = object['courseTimeList'];
    if (rows === undefined || !Array.isArray(rows)) {
      return null;
    }
    const result: Object[] = [];
    for (const element of rows as Object[]) {
      result.push(element);
    }
    return result;
  }

  /**
   * 把 courseWeek 整数转成位图, 取所有 bit=1 的位置 (1-indexed 周次)。
   * 例: courseWeek=21 (0b10101) → [1, 3, 5] (1-indexed)
   */
  private static decodeWeeks(weekInt: number): number[] {
    if (weekInt <= 0) {
      return [];
    }
    const weeks: number[] = [];
    let bit: number = 0;
    let n: number = weekInt;
    while (n > 0) {
      if (n % 2 === 1) {
        weeks.push(bit + 1);
      }
      bit++;
      n = Math.floor(n / 2);
    }
    return weeks;
  }

  /**
   * courseTime 整数 → (day, startNode, endNode)。解码规则见 class kdoc。
   * 返回 null 表示 dayBits 不在 [DAY_BITS] 内 (ldiex 字典 hardcode), 数据异常。
   */
  private static decodeTime(timeInt: number): UcasDecodedTime | null {
    if (timeInt <= 0) {
      return null;
    }
    const binary: string = timeInt.toString(2);
    if (binary.length <= 12) {
      return null;
    }
    const dayBits: string = binary.substring(0, binary.length - 12);
    if (!DAY_BITS.has(dayBits)) {
      return null;
    }
    const day: number = DAY_BITS.get(dayBits) as number;

    const nodeBits: string = binary.substring(binary.length - 12).split('').reverse().join('');
    const nodes: number[] = [];
    for (let idx = 0; idx < nodeBits.length; idx++) {
      if (nodeBits.charAt(idx) === '1') {
        nodes.push(idx + 1);
      }
    }
    if (nodes.length === 0) {
      return null;
    }
    const decoded: UcasDecodedTime = { day: day, nodes: nodes };
    return decoded;
  }

  /**
   * HTML 路径: 服务端课表网格 + (可选) 组合源里的详情页段。
   *
   * 网格定位 (课程名 × 星期 × 节次) 是权威; 详情块仅 enrich 周次/教室,
   * 不会凭详情造网格里没有的课。没有详情段时不推测周次。
   * 单独的详情页按自身明确的课程安排导入。
   */
  private parseHtml(): JwCourseRecord[] {
    const doc = parseHtml(this.source);
    let table: SimpleHtmlElement | null = null;
    for (const candidate of selectAll(doc, 'table')) {
      let hasHeader: boolean = false;
      for (const th of selectAll(candidate, 'thead th')) {
        if (elementText(th).indexOf('节次/星期') >= 0) {
          hasHeader = true;
          break;
        }
      }
      if (hasHeader && selectAll(candidate, 'a[href*=/course/coursetime/]').length > 0) {
        table = candidate;
        break;
      }
    }
    if (table === null) {
      const result: JwCourseRecord[] = [];
      for (const page of JwUcasParser.parseDetailPages(this.source)) {
        for (const block of page.blocks) {
          for (const run of JwUcasParser.splitWeekRuns(block.weeks)) {
            result.push(createCourse(page.courseName, block.room, '', block.day,
              block.startNode, block.endNode, run.startWeek, run.endWeek, run.type));
          }
        }
      }
      return JwUcasParser.distinct(result);
    }

    // 平铺网格格子 → (name, day, node); 同格同名去重由 distinct 完成
    const entries: UcasEntry[] = [];
    for (const row of selectAll(table, 'tbody tr')) {
      const th = selectFirstOf(row, 'th');
      if (th === null) {
        continue;
      }
      const node: number = parseInt(elementText(th).trim(), 10);
      if (isNaN(node) || node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      const cells: SimpleHtmlElement[] = elementChildren(row).filter(
        (child: SimpleHtmlElement): boolean => child.tag === 'td');
      for (let index = 0; index < cells.length; index++) {
        const day: number = index + 1;
        if (day < 1 || day > 7) {
          continue;
        }
        for (const link of selectAll(cells[index], 'a[href*=/course/coursetime/]')) {
          const name: string = elementText(link).trim();
          const idMatch: RegExpExecArray | null = RE_ID.exec(attr(link, 'href'));
          if (name.length > 0 && idMatch !== null) {
            entries.push({ name: name, id: idMatch[1], day: day, node: node });
          }
        }
      }
    }

    // 详情段 → 页面模型, 平铺成 (课程名, 块) 列表 (网格链接文本与详情页 课程名称 同源)
    const allBlocks: NamedBlock[] = [];
    const sectionPattern: RegExp = new RegExp(DETAIL_SECTION_RE.source, 'g');
    let sectionMatch: RegExpExecArray | null = sectionPattern.exec(this.source);
    while (sectionMatch !== null) {
      const idMatch: RegExpExecArray | null = RE_ID.exec(sectionMatch[1]);
      const id: string = idMatch === null ? '' : idMatch[1];
      for (const page of JwUcasParser.parseDetailPages(sectionMatch[2])) {
        for (const block of page.blocks) {
          allBlocks.push({ name: page.courseName, id: id, block: block });
        }
      }
      sectionMatch = sectionPattern.exec(this.source);
    }

    // Each matching arrangement keeps its own weeks and room, including repeated slots.
    // The group key is (name, day, block index): one detail block owns its own grid nodes.
    const groupKeys: string[] = [];
    const groupNames: string[] = [];
    const groupDays: number[] = [];
    const groupBlocks: number[] = [];
    const groupNodes: number[][] = [];
    const seen: string[] = [];
    for (const entry of entries) {
      const entryKey: string = entry.name + '' + entry.id + '' + entry.day.toString() +
        '' + entry.node.toString();
      if (seen.indexOf(entryKey) >= 0) {
        continue;
      }
      seen.push(entryKey);
      for (let index = 0; index < allBlocks.length; index++) {
        const named: NamedBlock = allBlocks[index];
        if (named.id !== entry.id || named.name !== entry.name || named.block.day !== entry.day ||
          entry.node < named.block.startNode || entry.node > named.block.endNode) {
          continue;
        }
        const key: string = entry.name + '' + entry.day.toString() + '' + index.toString();
        let position: number = groupKeys.indexOf(key);
        if (position < 0) {
          groupKeys.push(key);
          groupNames.push(entry.name);
          groupDays.push(entry.day);
          groupBlocks.push(index);
          groupNodes.push([entry.node]);
        } else {
          const nodes: number[] = groupNodes[position];
          if (nodes.indexOf(entry.node) < 0) {
            nodes.push(entry.node);
          }
        }
      }
    }
    const result: JwCourseRecord[] = [];
    for (let index = 0; index < groupKeys.length; index++) {
      const named: NamedBlock = allBlocks[groupBlocks[index]];
      const nodes: number[] = groupNodes[index];
      // 同组内相邻节次合并 (10,11 → 10-11)
      for (const segment of JwUcasParser.nodeSegments(nodes)) {
        for (const run of JwUcasParser.splitWeekRuns(named.block.weeks)) {
          result.push(createCourse(groupNames[index], named.block.room, '', groupDays[index],
            segment.first, segment.end, run.startWeek, run.endWeek, run.type));
        }
      }
    }
    return JwUcasParser.distinct(result);
  }

  /** The distinct courses, keeping the first occurrence of each. */
  private static distinct(courses: JwCourseRecord[]): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const keys: string[] = [];
    for (const course of courses) {
      const key: string = course.name + '' + course.room + '' + course.teacher + '' +
        course.day.toString() + '' + course.startNode.toString() + '' + course.endNode.toString() +
        '' + course.startWeek.toString() + '' + course.endWeek.toString() + '' + course.type.toString();
      if (keys.indexOf(key) >= 0) {
        continue;
      }
      keys.push(key);
      result.push(course);
    }
    return result;
  }

  private static optString(item: Record<string, Object>, key: string): string {
    const value: Object = item[key];
    if (value === undefined || value === null) {
      return '';
    }
    if (typeof value === 'string') {
      return (value as string).trim();
    }
    return String(value).trim();
  }

  private static optInt(item: Record<string, Object>, key: string): number | null {
    const value: Object = item[key];
    if (value === undefined || value === null) {
      return null;
    }
    const text: string = JwUcasParser.optString(item, key);
    if (text.length === 0) {
      return null;
    }
    const parsed: number = parseInt(text, 10);
    return isNaN(parsed) ? null : parsed;
  }
}

/** A node interval. */
interface UcasNodeRange {
  first: number;
  end: number;
}

/** The decoded courseTime: the weekday plus the booked nodes. */
interface UcasDecodedTime {
  day: number;
  nodes: number[];
}

/** The JSON object of a value, when it is one. */
function asJsonObjectValue(value: Object): Record<string, Object> | null {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    return null;
  }
  const result: Record<string, Object> = {};
  const source: Record<string, Object> = value as Record<string, Object>;
  for (const key of Object.keys(source)) {
    result[key] = source[key];
  }
  return result;
}

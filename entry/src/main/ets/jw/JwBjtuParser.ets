import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  attr, elementChildren, elementText, regexAll, regexContains, regexFirst
} from './JwExplicitScheduleBounds';
import { JwUndergradLegacyParser } from './JwUndergradLegacyParser';

/**
 * 北京交通大学教学支撑平台 (AA, aa.bjtu.edu.cn) 课表解析器 — issue #19 适配
 * (教务跨仓验证 SOP, 2026-09-09)。
 *
 * # 协议证据
 * BJTU = 自研 Django 系 (CAS SSO + MIS 门户桥 + AA 教学支撑平台)。7 维对比矩阵与
 * 24 候选逐仓 verdict 见 docs/history/bjtu-cross-verify-2026-09-09/ (POSITIVE 12 / INDIRECT 7 /
 * NULL_EVIDENCE 2 / NEGATIVE 2 / FETCH_FAILED 1)。与 Sleepy 既有协议族 (正方/强智/金智/
 * URP/jwglxt/自建门户 REST) 均不同构, 故独立 TYPE_BJTU。
 *
 * # 数据路径 (WebView 会话内同源 fetch, 无学期/周次参数 — 服务端按会话决定)
 *   GET /course_selection/courseselect/stuschedule/    本学期课表
 *   GET /course_selection/courseselecttask/schedule/   选课任务课表 (全学期)
 * 证据仓: HFDLYS/BJTUselfService (MIT) + wan300/bjtu_mis_Android (MIT) 双仓独立证实。
 * 两段 HTML 以 [DOC_MARKER_PREFIX] 标记拼成一个 source 喂给本 parser, 段间独立解析、
 * 取课程数最多者 (并列时 schedule 全学期优先) — 单端点失败不拖垮另一端点。
 *
 * # 页面形状 (三仓交叉一致)
 *   table.table, 表头 th = 星期一..星期日; 数据行首格 = `第N节 <span>[HH:MM-HH:MM]</span>`;
 *   课程格 div 块 = code 前缀 `[A-Z]\d+[A-Z]? [NN]` + span 课名 + 内层 div `第01-16周 <i>教师</i>`
 *   + span.text-muted 教室 "校区, 楼, 室"; 变体 div.ellipsis[title=完整文本]。
 * 节次时间: 页面行首格自带 [HH:MM-HH:MM] (权威, 由 BJTU_FETCH_JS 抽出随 periods 回传);
 * 周次文法: 第A-B周 / 第2,4,6周 / 第X周 + (单/双)奇偶后缀。
 *
 * # 已知上游 bug (禁复制)
 * fish2lab/bjtu-cli 的 parseCourseWeeks 先剥 "第/周" 再 regex, 单/双后缀信息丢失 —
 * 本 parser 保留原文全文匹配 ([WEEK_NUM_RE] + 奇偶过滤), 不剥前后缀。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwBjtuParser.kt
 */

/** JwCourse.type 契约: 0=每周 1=单周 2=双周 */
const BJTU_TYPE_DEFAULT: number = 0;
const BJTU_TYPE_ODD: number = 1;
const BJTU_TYPE_EVEN: number = 2;

/** 组合源分段标记: `<mark>label</mark>-->HTML`, label ∈ {stuschedule, schedule} */
const BJTU_DOC_MARKER_PREFIX: string = '<!--sleepy-bjtu-doc:';

/**
 * 跨语言 invariant 源码常量 (SOP 铁律 3): JwWebViewLoginScreen.kt 的 BJTU_FETCH_JS
 * 里 `new RegExp('...')` 的 JS 字符串字面量必须与这里逐字符相等。
 * Kotlin 侧 `\\s` 在文件源码里就是反斜杠+s 两个字符,
 * JS 字符串字面量 '第\\s*(\\d+)\\s*节' 解析后正是同一 regex 文本。
 */
const BJTU_PERIOD_LABEL_RE_SRC: string = '第\\s*(\\d+)\\s*节';
const BJTU_PERIOD_TIME_RE_SRC: string = '(\\d{1,2}:\\d{2})\\s*[-–—~至]\\s*(\\d{1,2}:\\d{2})';

const BJTU_PERIOD_LABEL_RE: RegExp = new RegExp(BJTU_PERIOD_LABEL_RE_SRC);
const BJTU_PERIOD_TIME_RE: RegExp = new RegExp(BJTU_PERIOD_TIME_RE_SRC);

/**
 * 周次文法 (矩阵 D4 canonical, wan300 仓实锚): 完整形态必以 第 开头、以 周 收口,
 * 枚举分隔符 ,，、 与范围分隔符 -~—–－至到 都在形态内部; 可带 (单/双) 奇偶后缀。
 * 锚定形态是刻意的: 教室 "3-302" 这类裸数字段禁被当成周次, 教师姓氏 "单"
 * 禁被当成奇偶过滤 — 只在形态匹配区内取数。
 */
const BJTU_WEEK_FORM_RE: RegExp =
  new RegExp('第[\\d,，、\\s\\-~—–－至到]+?周(?:\\s*[（(]\\s*(单|双)\\s*[）)])?');

/** 形态内的数字/范围 token (仅在 WEEK_FORM_RE 命中区内使用) */
const BJTU_WEEK_NUM_RE: RegExp = new RegExp('(\\d{1,2})(?:\\s*[-~—–－至到]\\s*(\\d{1,2}))?');

/** 异族协议负锚点: 命中即非 BJTU 页面 (防 fallback 裁决在正方/强智/jwglxt 页误抢) */
const BJTU_FOREIGN_ANCHOR_RE: RegExp =
  new RegExp('jwglxt|xskbcx|zftal|default2\\.aspx|xs_main|jqGrid');

/** 登录/失效页锚点 (矩阵 D7): AA 自登录路径或 Django csrf 表单 */
const BJTU_LOGIN_PAGE_RE: RegExp = new RegExp('/client/login/|csrfmiddlewaretoken');

/** 表头星期锚点: 课表页必有, 登录页必无 — 双向判别用 */
const BJTU_DAY_ANCHOR: string = '星期一';

/** 周次上限 (防病态大数展开; AA 学期最长 25 周) */
const BJTU_MAX_WEEK: number = 30;

/** 一段课表 (对应 Android 的 data class WeekRun)。 */
interface BjtuWeekRun {
  startWeek: number;
  endWeek: number;
  type: number;
}

/** 课程格块解析中间态 (合并前)。 */
interface BjtuBlockInfo {
  name: string;
  day: number;
  node: number;
  weeksText: string;
  teacher: string;
  room: string;
}

/** 一个授课班次 (周次文本 + 教师)。 */
interface BjtuPart {
  weeksText: string;
  teacher: string;
}

export class JwBjtuParser extends JwParser {

  constructor(source: string) {
    super(source);
  }

  override generateCourseList(): JwCourse[] {
    // 异族协议守卫: 正方/强智/jwglxt 形态页面不是 AA 课表, 防误抢 (含 declaredType 强制分发误用)。
    if (this.source.indexOf(BJTU_DOC_MARKER_PREFIX) < 0 &&
      regexContains(this.source, BJTU_FOREIGN_ANCHOR_RE)) {
      return [];
    }
    // 段间独立解析: 每段 (label, courses), 登录页段跳过; 取课程数最多者,
    // 并列时段优先级 schedule(全学期)=2 > stuschedule(本学期)=1 > 其他=0。
    let best: JwCourseRecord[] | null = null;
    let bestLabel: string = '';
    for (const section of JwBjtuParser.sections(this.source)) {
      if (JwBjtuParser.isLoginLike(section.body)) {
        continue;
      }
      const courses: JwCourseRecord[] | null = this.parseTable(section.body);
      if (courses === null || courses.length === 0) {
        continue;
      }
      if (best === null ||
        courses.length > best.length ||
        (courses.length === best.length &&
          JwBjtuParser.sectionPriority(section.label) > JwBjtuParser.sectionPriority(bestLabel))) {
        best = courses;
        bestLabel = section.label;
      }
    }
    if (best !== null) {
      return best;
    }
    const legacy: JwCourse[] = new JwUndergradLegacyParser(this.source, 'bjtu').generateCourseList();
    return legacy;
  }

  override confidence(): number {
    if (this.source.indexOf(BJTU_DOC_MARKER_PREFIX) >= 0) {
      return 95;
    }
    if (JwBjtuParser.hasTableAnchors(this.source)) {
      return 92;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const features: string[] = [];
    if (this.source.indexOf(BJTU_DOC_MARKER_PREFIX) >= 0) {
      features.push('bjtu:combined-doc');
    }
    for (const section of JwBjtuParser.sections(this.source)) {
      if (section.label === 'stuschedule') {
        features.push('path:stuschedule');
      }
      if (section.label === 'schedule') {
        features.push('path:schedule');
      }
    }
    if (this.source.indexOf(BJTU_DAY_ANCHOR) >= 0) {
      features.push('th:星期一');
    }
    if (regexContains(this.source, BJTU_PERIOD_LABEL_RE)) {
      features.push('cell:第N节');
    }
    if (regexContains(this.source, BJTU_PERIOD_TIME_RE)) {
      features.push('cell:[HH:MM-HH:MM]');
    }
    if (regexContains(this.source, BJTU_LOGIN_PAGE_RE)) {
      features.push('guard:login-page');
    }
    if (this.source.indexOf(BJTU_DOC_MARKER_PREFIX) < 0 &&
      regexContains(this.source, BJTU_FOREIGN_ANCHOR_RE)) {
      features.push('guard:foreign-anchor');
    }
    return features;
  }

  override nameForDiag(): string {
    return 'JwBjtuParser';
  }

  /**
   * 组合源切段: 无标记 → 整体一段 ("plain"); 有标记 → 逐段 (label, body)。
   * 标记内 label 截到 "-->", body 到下一个标记或文末。
   */
  static sections(source: string): BjtuSection[] {
    if (source.indexOf(BJTU_DOC_MARKER_PREFIX) < 0) {
      const plain: BjtuSection[] = [{ label: 'plain', body: source }];
      return plain;
    }
    const out: BjtuSection[] = [];
    let idx: number = source.indexOf(BJTU_DOC_MARKER_PREFIX);
    while (idx >= 0) {
      const labelStart: number = idx + BJTU_DOC_MARKER_PREFIX.length;
      const arrow: number = source.indexOf('-->', labelStart);
      if (arrow < 0) {
        break;
      }
      const label: string = source.substring(labelStart, arrow).trim();
      const bodyStart: number = arrow + 3;
      const next: number = source.indexOf(BJTU_DOC_MARKER_PREFIX, bodyStart);
      const bodyEnd: number = next >= 0 ? next : source.length;
      out.push({ label: label, body: source.substring(bodyStart, bodyEnd) });
      idx = next;
    }
    return out;
  }

  /**
   * 周次文本 → 可表示周次段列表 (逐形态展开)。
   *   "第1-16周(单)"   → [1..15 单周]
   *   "第1-16周（双）"  → [2..16 双周]
   *   "第01-16周"      → [1..16 每周]
   *   "第2,4,6周"      → [2..6 双周] (步长 2 连续 → 奇偶段, UCAS splitWeekRuns 同构)
   *   "第1-4,6-10周"   → [1..4 每周] + [6..10 每周] (缺口断段)
   *   "第1-8周 第9-16周" → 两形态 → 两段
   * 奇偶后缀只在形态收口括号内识别 — 教室数字 ("3-302") 与教师姓氏 ("单")
   * 不在形态区内, 不受影响。
   * 返回空 = 文本无可表示周次 (调用方跳过该块, 禁编造 1-16 占位)。
   */
  static parseWeekRuns(text: string): BjtuWeekRun[] {
    const out: BjtuWeekRun[] = [];
    for (const form of regexAll(text, BJTU_WEEK_FORM_RE)) {
      const nums: BjtuNumPair[] = [];
      for (const m of regexAll(form[0], BJTU_WEEK_NUM_RE)) {
        const a: number | null = bjtuIntOrNull(m[1]);
        if (a === null) {
          continue;
        }
        // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
        // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
        const secondText: string = m[2] ?? '';
        const b: number | null = secondText.length > 0 ? bjtuIntOrNull(secondText) : null;
        nums.push({ first: a, second: b });
      }
      if (nums.length === 0) {
        continue;
      }
      const parity: number = form[1] === '单' ? 1 : (form[1] === '双' ? 0 : -1);
      const weeks: number[] = [];
      for (const pair of nums) {
        const to: number = pair.second !== null ? pair.second : pair.first;
        for (let w = pair.first; w <= to; w++) {
          if (w >= 1 && w <= BJTU_MAX_WEEK && weeks.indexOf(w) < 0) {
            weeks.push(w);
          }
        }
      }
      weeks.sort((left: number, right: number): number => left - right);
      const filtered: number[] = [];
      for (const w of weeks) {
        if (parity >= 0 ? w % 2 === parity : true) {
          filtered.push(w);
        }
      }
      if (filtered.length === 0) {
        continue;
      }
      // 步长切段 (UCAS splitWeekRuns 同构): 步长 1 连续 = 每周段,
      // 步长 2 连续 = 单/双周段, 缺口/步长切换处断段
      let runStart: number = 0;
      let prev: number = 0;
      let step: number = 0;
      for (const w of filtered) {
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
          out.push(bjtuMkRun(runStart, prev, step));
          runStart = w;
          prev = w;
          step = 0;
        }
      }
      out.push(bjtuMkRun(runStart, prev, step));
    }
    // 去重 (ellipsis 块 title 与内层 div 会给出同一 第A-B周 形态两遍)
    const distinct: BjtuWeekRun[] = [];
    for (const run of out) {
      let seen: boolean = false;
      for (const other of distinct) {
        if (other.startWeek === run.startWeek && other.endWeek === run.endWeek &&
          other.type === run.type) {
          seen = true;
          break;
        }
      }
      if (!seen) {
        distinct.push(run);
      }
    }
    return distinct;
  }

  /** 表头文本 星期X/礼拜X/周X → 1..7; 其余 0。 */
  static dayOfWeek(text: string): number {
    const t: string = text.trim();
    if (t.length === 0 || t.length > 4) {
      return 0;
    }
    const day: number = bjtuDayOfSuffix(t, '一');
    if (day > 0) {
      return day;
    }
    const two: number = bjtuDayOfSuffix(t, '二');
    if (two > 0) {
      return two;
    }
    const three: number = bjtuDayOfSuffix(t, '三');
    if (three > 0) {
      return three;
    }
    const four: number = bjtuDayOfSuffix(t, '四');
    if (four > 0) {
      return four;
    }
    const five: number = bjtuDayOfSuffix(t, '五');
    if (five > 0) {
      return five;
    }
    const six: number = bjtuDayOfSuffix(t, '六');
    if (six > 0) {
      return six;
    }
    const seven: number = bjtuDayOfSuffix(t, '日');
    if (seven > 0) {
      return seven;
    }
    return bjtuDayOfSuffix(t, '天');
  }

  /**
   * 静态表锚点 (无标记路径的 confidence 来源): 星期表头 + 节次行首 + 周次文法齐备,
   * 且无异族协议锚点。
   */
  static hasTableAnchors(s: string): boolean {
    return s.indexOf(BJTU_DAY_ANCHOR) >= 0 &&
      regexContains(s, BJTU_PERIOD_LABEL_RE) &&
      s.indexOf('周') >= 0 &&
      !regexContains(s, BJTU_FOREIGN_ANCHOR_RE);
  }

  /**
   * 登录/失效页判别 (矩阵 D7): 命中登录锚点 且 无课表表头锚点。
   * 后半条防误杀 — AA 真课表页内嵌 Django 表单时也会带 csrfmiddlewaretoken。
   */
  static isLoginLike(body: string): boolean {
    return regexContains(body, BJTU_LOGIN_PAGE_RE) && body.indexOf(BJTU_DAY_ANCHOR) < 0;
  }

  /** 段优先级: schedule(全学期)=2 > stuschedule(本学期)=1 > 其他=0。 */
  static sectionPriority(label: string): number {
    if (label === 'schedule') {
      return 2;
    }
    if (label === 'stuschedule') {
      return 1;
    }
    return 0;
  }

  /**
   * 解析一段课表 HTML。定位表头行 (≥5 个星期格) → 逐数据行 (行首格 第N节) →
   * 逐课程格块 → 分组 (名|周次文本|教室|教师|星期) 合并相邻节次 → 段×周次段展开。
   * 返回 null = 找不到表头 (非课表页)。
   */
  private parseTable(html: string): JwCourseRecord[] | null {
    const doc: SimpleHtmlElement = parseHtml(html);
    const rows: SimpleHtmlElement[] = bjtuRows(doc);
    let dayStartCol: number = -1;
    for (const tr of rows) {
      const cells: SimpleHtmlElement[] = bjtuTableCells(tr);
      let firstDayCol: number = -1;
      for (let index = 0; index < cells.length; index++) {
        if (JwBjtuParser.dayOfWeek(elementText(cells[index])) > 0) {
          firstDayCol = index;
          break;
        }
      }
      if (firstDayCol >= 0 && cells.length - firstDayCol >= 5) {
        dayStartCol = firstDayCol;
        break;
      }
    }
    if (dayStartCol < 0) {
      return null;
    }

    const infos: BjtuBlockInfo[] = [];
    for (const tr of rows) {
      const cells: SimpleHtmlElement[] = bjtuTableCells(tr);
      if (cells.length === 0) {
        continue;
      }
      const label: RegExpExecArray | null = regexFirst(elementText(cells[0]), BJTU_PERIOD_LABEL_RE);
      if (label === null) {
        continue;
      }
      const node: number | null = bjtuIntOrNull(label[1]);
      if (node === null) {
        continue;
      }
      const lastCol: number = Math.min(dayStartCol + 7, cells.length);
      for (let col = dayStartCol; col < lastCol; col++) {
        const day: number = col - dayStartCol + 1;
        for (const block of bjtuCellBlocks(cells[col])) {
          const name: string = bjtuCourseNameOf(block);
          if (name.trim().length === 0) {
            continue;
          }
          // part = 一个授课班次 (一个周次 div), 教师与周次段一一对应;
          // ellipsis 块的 title 属性即完整文本, 单 part, 不与内层 div 重复展开。
          const room: string = bjtuRoomOf(block);
          for (const part of bjtuPartsOf(block)) {
            const info: BjtuBlockInfo = {
              name: name,
              day: day,
              node: node,
              weeksText: part.weeksText,
              teacher: part.teacher,
              room: room
            };
            infos.push(info);
          }
        }
      }
    }

    const courses: JwCourseRecord[] = [];
    const groups: Map<string, BjtuBlockInfo[]> = new Map<string, BjtuBlockInfo[]>();
    const groupOrder: string[] = [];
    for (const info of infos) {
      const key: string = [info.name, info.weeksText, info.room, info.teacher,
        info.day.toString()].join('|');
      let members: BjtuBlockInfo[] | undefined = groups.get(key);
      if (members === undefined) {
        members = [];
        groups.set(key, members);
        groupOrder.push(key);
      }
      members.push(info);
    }
    for (const key of groupOrder) {
      const members: BjtuBlockInfo[] | undefined = groups.get(key);
      if (members === undefined || members.length === 0) {
        continue;
      }
      const first: BjtuBlockInfo = members[0];
      const runs: BjtuWeekRun[] = JwBjtuParser.parseWeekRuns(first.weeksText);
      if (runs.length === 0) {
        continue;
      }
      // 同组相邻节次合并 (10,11 → 10-11); 缺口 >1 断段
      const segments: BjtuNumPair[] = [];
      const nodeValues: number[] = [];
      for (const member of members) {
        if (nodeValues.indexOf(member.node) < 0) {
          nodeValues.push(member.node);
        }
      }
      nodeValues.sort((left: number, right: number): number => left - right);
      for (const n of nodeValues) {
        const last: BjtuNumPair | undefined = segments.length > 0 ? segments[segments.length - 1] : undefined;
        if (last !== undefined && last.second !== null && n === last.second + 1) {
          segments[segments.length - 1] = { first: last.first, second: n };
        } else {
          segments.push({ first: n, second: n });
        }
      }
      for (const seg of segments) {
        for (const run of runs) {
          courses.push(createCourse(first.name, first.room, first.teacher, first.day,
            seg.first, seg.second !== null ? seg.second : seg.first,
            run.startWeek, run.endWeek, run.type));
        }
      }
    }
    return courses;
  }
}

/** 一段课表源 (对应 Android 的 Pair<String,String>)。 */
interface BjtuSection {
  label: string;
  body: string;
}

/** 一对数字 (对应 Android 的 Pair<Int,Int?> 与 Triple<Int,Int,Int>)。 */
interface BjtuNumPair {
  first: number;
  second: number | null;
}

// ─── 私有辅助 ────────────────────────────────────────────────────────────

/** 表格里全部 tr (Android 的 doc.select("tr"))。 */
function bjtuRows(doc: SimpleHtmlElement): SimpleHtmlElement[] {
  const rows: SimpleHtmlElement[] = [];
  for (const element of bjtuDescendants(doc)) {
    if (element.tag === 'tr') {
      rows.push(element);
    }
  }
  return rows;
}

/** 后代元素 (文档序)。 */
function bjtuDescendants(root: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const child of root.children) {
    if (child.tag === '') {
      continue;
    }
    result.push(child);
    for (const nested of bjtuDescendants(child)) {
      result.push(nested);
    }
  }
  return result;
}

/** 行内单元格序列 (th/td, 保序; 只取直接子元素)。 */
function bjtuTableCells(tr: SimpleHtmlElement): SimpleHtmlElement[] {
  const cells: SimpleHtmlElement[] = [];
  for (const child of elementChildren(tr)) {
    if (child.tag === 'th' || child.tag === 'td') {
      cells.push(child);
    }
  }
  return cells;
}

/**
 * 课程格 → 课程块列表: 直接子 div 且非空 (真实形态一课一块);
 * 无子 div 时整格当一个块 (宽容形态)。
 */
function bjtuCellBlocks(cell: SimpleHtmlElement): SimpleHtmlElement[] {
  const blocks: SimpleHtmlElement[] = [];
  for (const child of elementChildren(cell)) {
    if (child.tag !== 'div') {
      continue;
    }
    if (elementText(child).trim().length === 0) {
      continue;
    }
    blocks.push(child);
  }
  if (blocks.length === 0) {
    const single: SimpleHtmlElement[] = [cell];
    return single;
  }
  return blocks;
}

/** 课名: 第一个非 text-muted 的 span; 兜底 code 前缀 `]` 之后文本。 */
function bjtuCourseNameOf(block: SimpleHtmlElement): string {
  for (const span of bjtuDescendants(block)) {
    if (span.tag !== 'span') {
      continue;
    }
    if (bjtuHasClass(span, 'text-muted')) {
      continue;
    }
    const text: string = elementText(span).trim();
    if (text.length > 0) {
      return text;
    }
  }
  const text: string = elementText(block).trim();
  const bracket: number = text.indexOf(']');
  if (bracket >= 0 && bracket < text.lastIndexOf(']')) {
    return text.substring(bracket + 1).trim();
  }
  return text;
}

/**
 * 课程块 → (周次文本, 教师) part 列表, part = 一个授课班次 (一个周次 div)。
 * - ellipsis 块: title 属性即完整文本 → 单 part (title, 块内全部 i), 不与内层 div 重复。
 * - 普通块: 每个含 周 的内层 div 一个 part, 教师取该 div 内的 i 标签。
 * 返回空 = 无可解析周次 (调用方跳过, 禁编造)。
 */
function bjtuPartsOf(block: SimpleHtmlElement): BjtuPart[] {
  const title: string = attr(block, 'title');
  if (title.indexOf('周') >= 0) {
    const single: BjtuPart[] = [{ weeksText: title, teacher: bjtuTeacherOf(block) }];
    return single;
  }
  const parts: BjtuPart[] = [];
  // 只取直接子 div (jsoup 的 select("div") 会把 block 自身也算进结果, 会让每课翻倍)
  for (const d of elementChildren(block)) {
    if (d.tag !== 'div') {
      continue;
    }
    const t: string = elementText(d);
    if (t.indexOf('周') < 0) {
      continue;
    }
    const part: BjtuPart = { weeksText: t, teacher: bjtuTeacherOf(d) };
    let seen: boolean = false;
    for (const other of parts) {
      if (other.weeksText === part.weeksText && other.teacher === part.teacher) {
        seen = true;
        break;
      }
    }
    if (!seen) {
      parts.push(part);
    }
  }
  return parts;
}

/** 教师: 块内全部 i 标签。 */
function bjtuTeacherOf(block: SimpleHtmlElement): string {
  const names: string[] = [];
  for (const element of bjtuDescendants(block)) {
    if (element.tag !== 'i') {
      continue;
    }
    const text: string = elementText(element).trim();
    if (text.length === 0 || names.indexOf(text) >= 0) {
      continue;
    }
    names.push(text);
  }
  return names.join(',');
}

/** 教室: span.text-muted ("校区, 楼, 室" 形态)。 */
function bjtuRoomOf(block: SimpleHtmlElement): string {
  for (const element of bjtuDescendants(block)) {
    if (element.tag !== 'span' || !bjtuHasClass(element, 'text-muted')) {
      continue;
    }
    const text: string = elementText(element).trim();
    if (text.length > 0) {
      return text;
    }
  }
  return '';
}

/** 元素是否带某个 class。 */
function bjtuHasClass(element: SimpleHtmlElement, className: string): boolean {
  const raw: string = element.className;
  if (raw.length === 0) {
    return false;
  }
  const classes: string[] = raw.split(/\s+/);
  return classes.indexOf(className) >= 0;
}

/** 步长 → JwCourse.type: 步长 2 连续段按段首奇偶定单/双, 其余每周。 */
function bjtuMkRun(startWeek: number, endWeek: number, step: number): BjtuWeekRun {
  let type: number = BJTU_TYPE_DEFAULT;
  if (step === 2) {
    type = startWeek % 2 === 1 ? BJTU_TYPE_ODD : BJTU_TYPE_EVEN;
  }
  const run: BjtuWeekRun = { startWeek: startWeek, endWeek: endWeek, type: type };
  return run;
}

/** 星期后缀 → 星期号 (1..7)。 */
function bjtuDayOfSuffix(text: string, suffix: string): number {
  if (text === '星期' + suffix || text === '礼拜' + suffix || text === '周' + suffix) {
    return bjtuSuffixDay(suffix);
  }
  return 0;
}

/** 星期后缀 → 星期号。 */
function bjtuSuffixDay(suffix: string): number {
  if (suffix === '一') {
    return 1;
  }
  if (suffix === '二') {
    return 2;
  }
  if (suffix === '三') {
    return 3;
  }
  if (suffix === '四') {
    return 4;
  }
  if (suffix === '五') {
    return 5;
  }
  if (suffix === '六') {
    return 6;
  }
  // 日/天 都算第 7
  return 7;
}

/** 字符串转整数, 失败返回 null (对应 Kotlin toIntOrNull)。 */
function bjtuIntOrNull(value: string): number | null {
  const trimmed: string = value.trim();
  if (!/^[+-]?[0-9]+$/.test(trimmed)) {
    return null;
  }
  const parsed: number = parseInt(trimmed, 10);
  return isNaN(parsed) ? null : parsed;
}

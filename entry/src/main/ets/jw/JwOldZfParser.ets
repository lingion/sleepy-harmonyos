import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  parseIntOrNull, regexEntire, regexFirst, regexContains, selectAll, selectFirstOf, attr,
  removePrefix, removeSuffix, substringAfterOrElse, substringBeforeLast, jsoupText
} from './JwExplicitScheduleBounds';
import { JwNewZfParser } from './JwNewZfParser';
import { JwQzSharedBase, qzConvertCore, qzSharedParseCourseName } from './JwQzWithNodeParser';

/**
 * 正方教务（老版）课表解析器 — issue #5。
 *
 * 适配 zf / zf_1 协议学校（default2.aspx 时代，个人课表页 xskbcx.aspx）。
 * 移植上游 dIT8Zv/WakeupSchedule_BUPT (Apache-2.0) ZhengFangParser.kt：
 *   https://github.com/dIT8Zv/WakeupSchedule_BUPT/blob/master/app/src/main/java/com/suda/yzune/wakeupschedule/schedule_import/parser/ZhengFangParser.kt
 *
 * 页面结构：
 *   - 外层表格 id="Table1"（部分学校 class="blacktab" 或无标识，由兜底链处理 — T1 G5）
 *   - 节次行头："第N节"（数字或中文数字一~二十）；合并行头 "第N-M节" / "第N,M节" /
 *     "第一节-第二节" 按首段 N 解析（T1 G6，有意偏离上游 — 上游返回 -1 导致整行错位）
 *   - 课程单元格（<a> 内 <br> 分隔）：
 *       课程名<br>[属性词]<br>{第N-M周}[|单周|双周]<br>[老师<br>]教室
 *   - 同格多门课用 <br><br>（type=0）或 <br><br><br>（type=0 异常变体）分隔
 *
 * type 参数对应上游 zfType：0 = 通用变体，1 = zf_1 变体（单元格无 <a> 链接，
 * 内容以空格分隔且周次带花括号）。
 *
 * T1 有意偏离上游的修复（上游同病）：
 *   G1  parseTime 的 (N-M节) 写回 startNode（上游本就写回，sleepy 移植时丢成死代码）
 *   G2  COURSE_PROPERTY 对齐上游 47 项（sleepy 原缺 23 项）
 *   G3  parseImportBean1 的 hasTypeFlag 每门课后复位（上游永不复位）
 *   G4  parseImportBean1 时间 token 为末尾 token 时不再 split[preIndex+1] 越界
 *   G5  表格选择器兜底 blacktab / 含"星期一"的第一个 table
 *   G6  合并节次行头按首段解析（上游返回 -1）
 *   G7  "周天"→7 别名（sleepy 扩展，上游仅"周日"）
 *   G8  OTHER_HEADER 补"中午"（sleepy 扩展，上游无）
 *   G12 parseTime 补 result[1]=step（上游 L214, sleepy 移植漏行 — 缺此行 endNode 恒 startNode-1）
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwOldZfParser.kt
 *
 * ── 本文件同时承载「JwZfVariantHtml」的私有实现 ────────────────────────────
 * Android 的 JwZfVariantHtml.kt 不在本批 24 个文件里, 但 JwOldZfParser 与
 * JwZfClassParser 都要用它。因此这里按批次要求在文件内写私有等价实现,
 * 并导出 zfVariantParse / zfVariantParseClass 供 JwZfClassParser.ets 复用。
 * Android → ArkTS 对应:
 *   zfVariantParse       ← Android JwZfVariantHtml.parse()
 *   zfVariantParseClass  ← Android JwZfVariantHtml.parseClass()
 *   zfParseNested        ← Android JwZfVariantHtml.parseNested()
 *   zfParseClassTable    ← Android JwZfVariantHtml.parseClassTable()
 *   zfNormalizeClassTime ← Android JwZfVariantHtml.normalizeClassTime()
 */
export class JwOldZfParser extends JwParser {

  /** 变体号：0 = 通用变体，1 = zf_1 变体（Android 的 internal val type）。 */
  readonly type: number;

  constructor(source: string, type: number = 0) {
    super(source);
    this.type = type;
  }

  override generateCourseList(): JwCourse[] {
    if (this.type === 0) {
      const variant: JwCourse[] | null = zfVariantParse(this.source);
      if (variant !== null) {
        return variant;
      }
    }
    // jsoup 1.20.1 起 pretty-printer 重写: Element.html() 把 <br> 从行尾
    // 挪到行首,parseImportBean 按 "<br><br>"/"<br><br><br>" 字符串切分课程
    // 块会整块错位 → 同格双课丢一条。SimpleHtml 保留原始切片, 天然等价于
    // 关掉美化输出（与 1.18.1 逐字节一致）。
    const doc: SimpleHtmlElement = parseHtml(this.source);
    // T1 G5: #Table1 → table.blacktab → 文本含"星期一"的第一个 table
    let table1: SimpleHtmlElement | null = doc.getElementById('Table1');
    if (table1 === null) {
      table1 = doc.getElementById('kbgrid_table');
    }
    if (table1 === null) {
      table1 = doc.getElementById('table1');
    }
    if (table1 === null) {
      const blacktabs: SimpleHtmlElement[] = selectAll(doc, 'table.blacktab');
      table1 = blacktabs.length > 0 ? blacktabs[0] : null;
    }
    if (table1 === null) {
      table1 = zfPickTableByMonday(doc);
    }
    if (table1 === null) {
      return [];
    }
    const trs: SimpleHtmlElement[] = selectAll(table1, 'tr');
    const importBeanList: ZfImportBean[] = [];
    let node: number = -1;
    const occupiedThrough: number[] = [-1, -1, -1, -1, -1, -1, -1, -1];
    for (let rowIndex = 0; rowIndex < trs.length; rowIndex++) {
      const tr: SimpleHtmlElement = trs[rowIndex];
      const tds: SimpleHtmlElement[] = zfDirectCells(tr);
      let countFlag: boolean = false;
      let countDay: number = 0;
      for (const td of tds) {
        const courseSource: string = jsoupText(td).trim();
        if (ZF_OTHER_HEADER.indexOf(courseSource) >= 0) {
          // 表头行（"时间" "星期一" "中午" 等组头）
          continue;
        }
        const festival: number | null = zfFestivalNumber(td);
        let result: number = -1;
        if (festival !== null && courseSource === festival.toString()) {
          result = festival;
        } else {
          result = zfParseHeaderNodeString(courseSource);
        }
        if (result !== -1) {
          // T1 G6: 合并行头"第N-M节"也在此返回首段 N, 不落入下方 countDay++
          node = result;
          countFlag = true;
          continue;
        }
        if (courseSource.length <= 1 && !countFlag && node <= 0) {
          continue;
        }
        const explicitDay: number | null = zfExplicitDay(attr(td, 'id'));
        if (explicitDay !== null) {
          countDay = explicitDay;
        } else {
          countDay++;
          while (countDay <= 7 && occupiedThrough[countDay] >= rowIndex) {
            countDay++;
          }
        }
        if (countDay < 1 || countDay > 7) {
          continue;
        }
        const rawSpan: number | null = parseIntOrNull(attr(td, 'rowspan'));
        const span: number = rawSpan !== null && rawSpan > 0 ? rawSpan : 1;
        occupiedThrough[countDay] = rowIndex + span - 1;
        if (courseSource.length <= 1) {
          continue;
        }
        const beans: ZfImportBean[] = this.type === 0
          ? zfParseImportBean(countDay, td.html(), node)
          : zfParseImportBean1(countDay, courseSource, node);
        for (const bean of beans) {
          bean.span = span;
          importBeanList.push(bean);
        }
      }
    }
    const courses: JwCourse[] = zfImportList2CourseList(importBeanList, this.source);
    if (courses.length > 0) {
      return courses;
    }
    if (this.type === 0) {
      return new JwOldZfParser(this.source, 1).generateCourseList();
    }
    return [];
  }

  /** T8: #Table1 + 花括号周次 = 100; blacktab = 90; 仅 Table1 = 70 */
  override confidence(): number {
    try {
      const doc: SimpleHtmlElement = parseHtml(this.source);
      const table1: SimpleHtmlElement | null = doc.getElementById('Table1');
      const blacktabs: SimpleHtmlElement[] = selectAll(doc, 'table.blacktab');
      const blacktab: boolean = blacktabs.length > 0;
      const hasWeek: boolean = regexContains(this.source, ZF_WEEK_PATTERN);
      if ((table1 !== null || blacktab) && hasWeek) {
        return 100;
      }
      if (blacktab) {
        return 90;
      }
      if (table1 !== null) {
        return 70;
      }
      return 0;
    } catch (error) {
      return 0;
    }
  }

  override matchedFeatures(): string[] {
    try {
      const doc: SimpleHtmlElement = parseHtml(this.source);
      const features: string[] = [];
      if (doc.getElementById('Table1') !== null) {
        features.push('id=Table1');
      }
      if (selectAll(doc, 'table.blacktab').length > 0) {
        features.push('class=blacktab');
      }
      if (this.source.indexOf('<a') >= 0) {
        features.push('<a>课程链接');
      }
      if (regexContains(this.source, ZF_WEEK_PATTERN)) {
        features.push('{第N-M周}');
      }
      return features;
    } catch (error) {
      return [];
    }
  }

  /** 对齐 Android JwParserRegistry 的 nameForDiag 扩展: "JwOldZfParser(type=N)"。 */
  override nameForDiag(): string {
    return 'JwOldZfParser(type=' + this.type.toString() + ')';
  }
}

// ─── 正则与常量（与上游 Common.kt 逐字符一致, 勿改）────────────────────────

const ZF_NODE_PATTERN: RegExp = new RegExp('\\(\\d{1,2}[-]*\\d*节');
const ZF_WEEK_PATTERN: RegExp = new RegExp('\\{第\\d{1,2}[-]*\\d*周');
const ZF_HEADER_NODE_PATTERN: RegExp = new RegExp('第.*节');

/** 表头词（与上游 Common.otherHeader 一致 + T1 G8 追加"中午"）。 */
const ZF_OTHER_HEADER: string[] = [
  '时间', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日',
  '早晨', '上午', '下午', '晚上', '中午'
];

/**
 * 课程属性词（上游 Common.courseProperty 47 项全量; T1 G2 补齐后 24→47）。
 * 前 24 项为 sleepy 原有(恰为上游前 24 项, 顺序一致), 后 23 项按上游顺序追加。
 */
const ZF_COURSE_PROPERTY: string[] = [
  '任选', '限选', '实践选修', '必修课', '选修课', '必修', '选修', '专基', '专选',
  '公必', '公选', '义修', '选', '必', '主干', '专限', '公基', '值班', '通选',
  '思政必', '思政选', '自基必', '自基选', '语技必',
  '语技选', '体育必', '体育选', '专业基础课', '双创必', '双创选',
  '新生必', '新生选', '学科必修', '学科选修',
  '通识必修', '通识选修', '公共基础', '第二课堂',
  '学科实践', '专业实践', '专业必修', '辅修', '专业选修',
  '外语', '方向', '专业必修课', '全选'
];

/** 与上游 Common.chineseWeekList 一致(8 元素)。 */
const ZF_CHINESE_WEEK_LIST: string[] = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/** 中文数字 → 阿拉伯数字（Android CN_NUM）。 */
const ZF_CN_NUM: Map<string, number> = new Map<string, number>();

function zfInitCnNum(): void {
  ZF_CN_NUM.set('一', 1);
  ZF_CN_NUM.set('二', 2);
  ZF_CN_NUM.set('三', 3);
  ZF_CN_NUM.set('四', 4);
  ZF_CN_NUM.set('五', 5);
  ZF_CN_NUM.set('六', 6);
  ZF_CN_NUM.set('日', 7);
  ZF_CN_NUM.set('七', 7);
  ZF_CN_NUM.set('八', 8);
  ZF_CN_NUM.set('九', 9);
  ZF_CN_NUM.set('十', 10);
  ZF_CN_NUM.set('十一', 11);
  ZF_CN_NUM.set('十二', 12);
  ZF_CN_NUM.set('十三', 13);
  ZF_CN_NUM.set('十四', 14);
  ZF_CN_NUM.set('十五', 15);
  ZF_CN_NUM.set('十六', 16);
  ZF_CN_NUM.set('十七', 17);
  ZF_CN_NUM.set('十八', 18);
  ZF_CN_NUM.set('十九', 19);
  ZF_CN_NUM.set('二十', 20);
}

zfInitCnNum();

// ─── 中间结构（对应 Android 的 ImportBean data class）─────────────────────

interface ZfImportBean {
  name: string;
  timeInfo: string;
  teacher: string;
  room: string;
  startNode: number;
  cDay: number;
  span: number;
}

// ─── 私有辅助函数 ───────────────────────────────────────────────────────

/** tr 的直接 td 子元素（Android 的 tr.children().filter { it.tagName() == "td" }）。 */
function zfDirectCells(row: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const child of row.children) {
    if (child.tag === 'td') {
      result.push(child);
    }
  }
  return result;
}

/** 单元格里 festival 元素里的数字（Android getElementsByClass("festival")）。 */
function zfFestivalNumber(cell: SimpleHtmlElement): number | null {
  const festivals: SimpleHtmlElement[] = cell.getElementsByClass('festival');
  if (festivals.length === 0) {
    return null;
  }
  return parseIntOrNull(jsoupText(festivals[0]).trim());
}

/** td 的 id 形如 "1-3" 时给出星期（Android Regex("([1-7])-[0-9]+").matchEntire(td.id())）。 */
function zfExplicitDay(id: string): number | null {
  const match: RegExpExecArray | null = regexEntire(id, new RegExp('([1-7])-[0-9]+'));
  if (match === null) {
    return null;
  }
  return parseIntOrNull(match[1]);
}

/**
 * "第N节" 行头 → N；不是行头返回 -1。
 * T1 G6（有意偏离上游）: 区间/逗号行头按首段解析 —
 *   "第3-4节"→3  "第1,2节"→1  "第一节-第二节"→1
 * 上游 Common.parseHeaderNodeString 对以上均返回 -1。
 */
function zfParseHeaderNodeString(str: string): number {
  if (regexEntire(str, ZF_HEADER_NODE_PATTERN) === null) {
    return -1;
  }
  if (str.length < 2) {
    return -1;
  }
  const raw: string = str.substring(1, str.length - 1);
  const segments: string[] = raw.split(new RegExp('[-—~,]'));
  let firstSeg: string = segments.length > 0 ? segments[0].trim() : '';
  firstSeg = removePrefix(firstSeg, '第');
  firstSeg = removeSuffix(firstSeg, '节');
  if (firstSeg.length === 0) {
    return -1;
  }
  const numeric: number | null = parseIntOrNull(firstSeg);
  if (numeric !== null) {
    return numeric;
  }
  const chinese: number | undefined = ZF_CN_NUM.get(firstSeg);
  if (chinese !== undefined) {
    return chinese;
  }
  return -1;
}

/** T1 G5: 兜底 — 遍历所有 table 取文本含"星期一"的第一个（Speas-y/ClassScheduleApp 同策略）。 */
function zfPickTableByMonday(doc: SimpleHtmlElement): SimpleHtmlElement | null {
  for (const table of selectAll(doc, 'table')) {
    const id: string = attr(table, 'id');
    if (id === 'kbtable' || id === 'timetable') {
      continue;
    }
    if (jsoupText(table).indexOf('星期一') < 0) {
      continue;
    }
    if (selectAll(table, '.kbcontent, .kbcontent1').length > 0) {
      continue;
    }
    return table;
  }
  return null;
}

/** 剥掉残留的 <a> / <a href=...> 前缀（部分页面课程单元无 href 属性）。 */
function zfStripAnchorTag(s: string): string {
  let t: string = s;
  if (t.startsWith('<a')) {
    const gt: number = t.indexOf('>');
    t = gt >= 0 ? t.substring(gt + 1) : t.substring(2);
  }
  return t;
}

/** 课程属性词判定（Android isCourseProperty）。 */
function zfIsCourseProperty(value: string): boolean {
  if (ZF_COURSE_PROPERTY.indexOf(value) >= 0) {
    return true;
  }
  if (value.length < 1 || value.length > 2) {
    return false;
  }
  for (const ch of value) {
    const code: number = ch.charCodeAt(0);
    const upper: boolean = code >= 65 && code <= 90;
    const lower: boolean = code >= 97 && code <= 122;
    if (!upper && !lower) {
      return false;
    }
  }
  return true;
}

/** 上游 Common.getWeekFromChinese 语义 + "周天" 别名兜底; 返回 0 = 非"周X"词。 */
function zfGetWeekFromChinese(chineseWeek: string): number {
  const idx: number = ZF_CHINESE_WEEK_LIST.indexOf(chineseWeek);
  if (idx > 0) {
    return idx;
  }
  if (chineseWeek === '周天') {
    return 7;
  }
  return 0;
}

/** 节次 → 中文数字（Android getNodeStr）。 */
function zfGetNodeStr(node: number): string {
  const table: string[] = ['', '一', '二', '三', '四', '五', '六', '七',
    '八', '九', '十', '十一', '十二', '十三', '十四', '十五', '十六'];
  if (node >= 1 && node <= 16) {
    return table[node];
  }
  return '';
}

/** Android countStr：统计 str2 在 str1 里的出现次数（末尾那次也算）。 */
function zfCountStr(str1: string, str2: string): number {
  let times: number = 0;
  let startIndex: number = 0;
  let findIndex: number = str1.indexOf(str2, startIndex);
  while (findIndex !== -1 && findIndex !== str1.length - 1) {
    times += 1;
    startIndex = findIndex + 1;
    findIndex = str1.indexOf(str2, startIndex);
  }
  if (findIndex === str1.length - 1) {
    times += 1;
  }
  return times;
}

/**
 * type=0：标准老正方单元格，<a>课程名<br>周次<br>[老师<br>教室] </a>，
 * 多门课 <br><br> 分隔。
 */
function zfParseImportBean(cDay: number, html: string, node: number): ZfImportBean[] {
  const courses: ZfImportBean[] = [];
  let isAbnormal: boolean = false;
  const inner: string = substringBeforeLast(html, '</td>');
  let courseSplits: string[];
  if (inner.indexOf('<br><br><br>') >= 0) {
    isAbnormal = true;
    courseSplits = inner.split('<br><br><br>');
  } else {
    courseSplits = inner.split('<br><br>');
  }
  for (const courseStr of courseSplits) {
    const anchorBody: string = substringAfterOrElse(courseStr, '">', courseStr);
    const body: string = substringBeforeLast(anchorBody, '</a>');
    const split: string[] = body.split('<br>');
    const parts: string[] = [];
    for (const piece of split) {
      parts.push(zfStripAnchorTag(piece.trim()));
    }
    if (parts.length < 3) {
      continue;
    }
    let bean: ZfImportBean;
    if (zfIsCourseProperty(parts[1])) {
      if (parts.length === 4) {
        bean = zfNewImportBean(parts[0], parts[2], node, cDay);
        bean.room = parts[3];
      } else {
        bean = zfNewImportBean(parts[0], parts[2], node, cDay);
        bean.teacher = parts[3];
        bean.room = parts[4];
      }
    } else {
      if (parts.length === 3) {
        bean = zfNewImportBean(parts[0], parts[1], node, cDay);
        if (!isAbnormal) {
          bean.room = parts[2];
        } else {
          bean.teacher = parts[2];
        }
      } else {
        bean = zfNewImportBean(parts[0], parts[1], node, cDay);
        bean.teacher = parts[2];
        bean.room = parts[3];
      }
    }
    courses.push(bean);
  }
  return courses;
}

/**
 * type=1（zf_1）：单元格无 <a>，以空格分隔，周次带花括号。
 * T1 修复: G3 hasTypeFlag 每门课后复位 / G4 末尾 token 越界守卫 / DEF-1 preIndex==0 守卫。
 */
function zfParseImportBean1(cDay: number, source: string, node: number): ZfImportBean[] {
  const courses: ZfImportBean[] = [];
  const rawParts: string[] = source.split(' ');
  const split: string[] = [];
  for (let index = 0; index < rawParts.length; index++) {
    if (rawParts[index].length > 0) {
      split.push(rawParts[index]);
    }
  }
  let preIndex: number = -1;
  let hasTypeFlag: boolean = false;
  for (let i = 0; i < split.length; i++) {
    if (split[i].indexOf('{') >= 0 && split[i].indexOf('}') >= 0) {
      if (preIndex !== -1) {
        if (preIndex < 1) {
          // DEF-1: brace token 在 split[0] 时 split[preIndex-1] 越界, 该段无课程名, 跳过
          preIndex = i;
          continue;
        }
        if (zfIsCourseProperty(split[preIndex - 1])) {
          hasTypeFlag = true;
        }
        const bean: ZfImportBean = zfNewImportBean(
          hasTypeFlag && preIndex >= 2 ? split[preIndex - 2] : split[preIndex - 1],
          split[preIndex], node, cDay);
        // T1 G4: 边界守卫 — 时间 token 后无足够 token 时 teacher/room 留空, 不越界
        if ((i - preIndex - 2) === 1) {
          if (preIndex + 1 < split.length) {
            bean.teacher = split[preIndex + 1];
          }
        } else {
          if (preIndex + 1 < split.length) {
            bean.teacher = split[preIndex + 1];
          }
          if (preIndex + 2 < split.length) {
            bean.room = split[preIndex + 2];
          }
        }
        courses.push(bean);
        // T1 G3: 每门课构造完成后立即复位, 否则同格下一门无属性行的课名错取前前 token
        hasTypeFlag = false;
        preIndex = i;
      } else {
        preIndex = i;
      }
    }
    if (i === split.length - 1) {
      if (preIndex < 1) {
        continue;
      }
      if (zfIsCourseProperty(split[preIndex - 1])) {
        hasTypeFlag = true;
      }
      const bean: ZfImportBean = zfNewImportBean(
        hasTypeFlag && preIndex >= 2 ? split[preIndex - 2] : split[preIndex - 1],
        split[preIndex], node, cDay);
      // T1 G4: 末尾分支同款守卫
      if ((i - preIndex) === 1) {
        if (preIndex + 1 < split.length) {
          bean.teacher = split[preIndex + 1];
        }
      } else {
        if (preIndex + 1 < split.length) {
          bean.teacher = split[preIndex + 1];
        }
        if (preIndex + 2 < split.length) {
          bean.room = split[preIndex + 2];
        }
      }
      courses.push(bean);
      hasTypeFlag = false;
    }
  }
  return courses;
}

/** 构造 ImportBean（Android 的 data class copy 语义在这里用字段赋值实现）。 */
function zfNewImportBean(name: string, timeInfo: string, startNode: number, cDay: number): ZfImportBean {
  const bean: ZfImportBean = {
    name: name,
    timeInfo: timeInfo,
    teacher: '',
    room: '',
    startNode: startNode,
    cDay: cDay,
    span: 1
  };
  return bean;
}

/**
 * 解析周次/节次/星期，返回 [day, step, startWeek, endWeek, type]。
 * T1 G1: 签名改为收 ImportBean 实例（上游 ZhengFangParser.parseTime 同样收 importBean），
 * 使 (N-M节) 分支能写回 bean.startNode。
 */
function zfParseTime(bean: ZfImportBean, time: string, source: string): number[] {
  const result: number[] = [0, 0, 0, 0, 0];
  // day: 周次串以"周X"开头时从串里取（G7: "周天"→7 走别名）
  if (time.startsWith('周')) {
    const idx: number = zfGetWeekFromChinese(time.substring(0, 2));
    if (idx > 0) {
      result[0] = idx;
    }
  }
  if (result[0] === 0) {
    // 从源码里数课程名之前出现了多少次行标记（"Center" 是老正方 td 对齐样式）
    let startIndex: number = source.indexOf('>第' + bean.startNode.toString() + '节</td>');
    if (startIndex === -1) {
      startIndex = source.indexOf('>第' + zfGetNodeStr(bean.startNode) + '节</td>');
    }
    let endIndex: number = 0;
    if (startIndex !== -1) {
      endIndex = source.indexOf(bean.name, startIndex);
    }
    if (startIndex !== -1 && endIndex !== -1) {
      result[0] = zfCountStr(source.substring(startIndex, endIndex), 'Center');
    }
  }

  // step（连上节数）
  let step: number = 0;
  if (time.indexOf('节/') >= 0) {
    const numLocate: number = time.indexOf('节/');
    step = numLocate > 0 ? (parseIntOrNull(time.substring(numLocate - 1, numLocate)) ?? 0) : 0;
  } else if (time.indexOf(',') >= 0) {
    let locate: number = 0;
    step = 1;
    while (time.indexOf(',', locate) !== -1 && locate < time.length) {
      step += 1;
      locate = time.indexOf(',', locate) + 1;
    }
  } else if (time.indexOf('第' + bean.startNode.toString() + '节') >= 0) {
    step = 1;
  }
  if (step === 0) {
    const matchResult: RegExpExecArray | null = regexFirst(time, ZF_NODE_PATTERN);
    if (matchResult !== null) {
      const nodeInfo: string = matchResult[0];
      const rawNodes: string[] = nodeInfo.substring(1, nodeInfo.length - 1).split('-');
      const nodes: string[] = [];
      for (const piece of rawNodes) {
        if (piece.length > 0) {
          nodes.push(piece);
        }
      }
      if (nodes.length > 0) {
        // T1 G1: 真正写回（上游 Common/ZhengFangParser 语义）
        const parsedStart: number | null = parseIntOrNull(nodes[0]);
        if (parsedStart !== null) {
          bean.startNode = parsedStart;
        }
      }
      if (nodes.length > 1) {
        const parsedFirst: number | null = parseIntOrNull(nodes[0]);
        const s: number = parsedFirst !== null ? parsedFirst : bean.startNode;
        const parsedEnd: number | null = parseIntOrNull(nodes[1]);
        const e: number = parsedEnd !== null ? parsedEnd : s;
        step = e - s + 1;
      }
    }
  }
  if (step === 0) {
    step = bean.span;
  }
  // T1 G12: 补移植漏行(上游 L214 result[1] = step) — 缺此行 endNode 恒 = startNode-1
  result[1] = step;

  // 周数 {第N-M周
  const weekResult: RegExpExecArray | null = regexFirst(time, ZF_WEEK_PATTERN);
  if (weekResult !== null) {
    const weekInfo: string = weekResult[0];
    const rawWeeks: string[] = weekInfo.substring(2, weekInfo.length - 1).split('-');
    const weeks: string[] = [];
    for (const piece of rawWeeks) {
      if (piece.length > 0) {
        weeks.push(piece);
      }
    }
    if (weeks.length > 0) {
      const parsed: number | null = parseIntOrNull(weeks[0]);
      if (parsed !== null) {
        result[2] = parsed;
        result[3] = parsed;
      }
    }
    if (weeks.length > 1) {
      const parsed: number | null = parseIntOrNull(weeks[1]);
      if (parsed !== null) {
        result[3] = parsed;
      }
    }
  } else {
    // 无花括号周次时按整学期处理（与上游默认一致）
    result[2] = 1;
    result[3] = 20;
  }

  // 单双周
  if (time.indexOf('单周') >= 0) {
    result[4] = 1;
  } else if (time.indexOf('双周') >= 0) {
    result[4] = 2;
  }

  return result;
}

/** ImportBean 列表 → 课程列表（Android importList2CourseList）。 */
function zfImportList2CourseList(importList: ZfImportBean[], source: string): JwCourse[] {
  const result: JwCourse[] = [];
  for (const bean of importList) {
    const time: number[] = zfParseTime(bean, bean.timeInfo, source);
    // 周次串里带"周X"时以串为准，否则用网格列号（"周天"经别名归 7）
    const day: number = bean.timeInfo.length >= 2 &&
      zfGetWeekFromChinese(bean.timeInfo.substring(0, 2)) > 0 ? time[0] : bean.cDay;
    result.push(createJwCourse(bean.name, day, bean.startNode, bean.startNode + time[1] - 1,
      time[2], time[3], time[4], bean.room, bean.teacher));
  }
  return result;
}

// ─── JwZfVariantHtml 的私有实现（对应 Android JwZfVariantHtml.kt）──────────

/** 把元素的内部 HTML 整体替换掉（对应 Jsoup Element.html(newHtml)）。 */
export function zfSetInnerHtml(element: SimpleHtmlElement, html: string): void {
  const fragment: SimpleHtmlElement = parseHtml(html);
  const children: SimpleHtmlElement[] = [];
  for (const child of fragment.children) {
    child.parent = element;
    children.push(child);
  }
  element.children = children;
}

/** 把元素的文本整体替换掉（对应 Jsoup Element.text(newText)）。 */
export function zfSetText(element: SimpleHtmlElement, text: string): void {
  const node: SimpleHtmlElement = new SimpleHtmlElement();
  node.tag = '';
  node.textContent = text;
  node.parent = element;
  element.children = [node];
}

/** 序列化一个元素（对应 Jsoup Element.outerHtml 的等价实现）。 */
function zfSerializeElement(element: SimpleHtmlElement): string {
  let open: string = '<' + element.tag;
  const keys: string[] = Object.keys(element.attributes);
  for (const key of keys) {
    open += ' ' + key + '="' + attr(element, key) + '"';
  }
  open += '>';
  const voidTags: string[] = ['br', 'hr', 'img', 'input', 'meta', 'link', 'area', 'base',
    'col', 'embed', 'source', 'track', 'wbr'];
  if (voidTags.indexOf(element.tag) >= 0) {
    return open;
  }
  const parts: string[] = [];
  for (const child of element.children) {
    if (child.tag === '') {
      parts.push(child.textContent);
    } else {
      parts.push(zfSerializeElement(child));
    }
  }
  return open + parts.join('') + '</' + element.tag + '>';
}

/**
 * 序列化整个文档（对应 Jsoup Document.outerHtml()）。
 * SimpleHtml 的根节点没有 html/body 标签，直接输出根的子节点。
 */
export function zfSerializeDocument(document: SimpleHtmlElement): string {
  const parts: string[] = [];
  for (const child of document.children) {
    if (child.tag === '') {
      parts.push(child.textContent);
    } else {
      parts.push(zfSerializeElement(child));
    }
  }
  return parts.join('');
}

/** 元素是否带 title 属性（Android getElementsByAttribute("title") 非空）。 */
function zfHasTitleAttribute(element: SimpleHtmlElement): boolean {
  const keys: string[] = Object.keys(element.attributes);
  return keys.indexOf('title') >= 0;
}

/**
 * 对应 Android JwZfVariantHtml.parse()。
 * 返回 null 表示"不是变体页面"，调用方走通用老正方解析。
 */
export function zfVariantParse(source: string): JwCourse[] | null {
  const doc: SimpleHtmlElement = parseHtml(source);
  const nested: SimpleHtmlElement | null = doc.getElementById('table_tb');
  if (nested !== null) {
    const courses: JwCourse[] = zfParseNested(nested);
    if (courses.length > 0) {
      return courses;
    }
  }
  const newTable: SimpleHtmlElement | null = doc.getElementById('table1');
  if (newTable !== null && selectFirstOf(newTable, 'td[id] .title') !== null) {
    for (const cell of selectAll(newTable, 'td[id]')) {
      for (const record of cell.getElementsByTag('div')) {
        if (record.getElementsByClass('title').length === 0) {
          continue;
        }
        const paragraphs: SimpleHtmlElement[] = record.getElementsByTag('p');
        if (paragraphs.length === 0) {
          continue;
        }
        let titled: boolean = false;
        for (const paragraph of paragraphs) {
          if (zfHasTitleAttribute(paragraph)) {
            titled = true;
            break;
          }
        }
        if (titled) {
          continue;
        }
        if (paragraphs.length > 0) {
          paragraphs[0].attributes['title'] = '节/周';
        }
        if (paragraphs.length > 1) {
          paragraphs[1].attributes['title'] = '上课地点';
        }
        if (paragraphs.length > 2) {
          paragraphs[2].attributes['title'] = '教师';
        }
      }
    }
    const courses: JwCourse[] = new JwNewZfParser(zfSerializeDocument(doc)).generateCourseList();
    if (courses.length > 0) {
      return courses;
    }
  }
  const classTable: SimpleHtmlElement | null = doc.getElementById('Table6');
  const table6: SimpleHtmlElement | null = classTable !== null ? classTable : doc.getElementById('table6');
  if (table6 === null) {
    return null;
  }
  return zfParseClassTable(doc, table6);
}

/** 对应 Android JwZfVariantHtml.parseClass()。 */
export function zfVariantParseClass(source: string): JwCourse[] {
  const document: SimpleHtmlElement = parseHtml(source);
  let table: SimpleHtmlElement | null = document.getElementById('Table6');
  if (table === null) {
    table = document.getElementById('table6');
  }
  if (table === null) {
    return [];
  }
  return zfParseClassTable(document, table);
}

/** 对应 Android JwZfVariantHtml.parseClassTable()。 */
function zfParseClassTable(doc: SimpleHtmlElement, classTable: SimpleHtmlElement): JwCourse[] {
  classTable.attributes['id'] = 'Table1';
  for (const cell of selectAll(classTable, 'td')) {
    const festival: number | null = zfFestivalNumber(cell);
    if (festival !== null && jsoupText(cell).trim() === festival.toString()) {
      zfSetText(cell, '第' + festival.toString() + '节');
      continue;
    }
    const text: string = cell.html();
    const pieces: string[] = text.split(new RegExp('<br\\s*/?>', 'i'));
    if (pieces.length < 3) {
      continue;
    }
    const rewritten: string[] = [];
    for (const piece of pieces) {
      rewritten.push(zfNormalizeClassTime(piece));
    }
    zfSetInnerHtml(cell, rewritten.join('<br>'));
  }
  return new JwOldZfParser(zfSerializeDocument(doc)).generateCourseList();
}

/** 对应 Android JwZfVariantHtml.normalizeClassTime()。 */
function zfNormalizeClassTime(value: string): string {
  if (value.indexOf('{') >= 0) {
    return value;
  }
  const normalized: string = value.split('（').join('(').split('）').join(')');
  const slash: RegExpExecArray | null =
    regexFirst(normalized, new RegExp('[0-9]+节/([单双]?)周\\(([^)]*)\\)'));
  if (slash !== null) {
    const countMatch: RegExpExecArray | null = regexFirst(slash[0], new RegExp('[0-9]+'));
    if (countMatch === null) {
      return value;
    }
    const count: string = countMatch[0];
    return '{第' + slash[2] + '周}' + zfParityWord(slash[1]) + count + '节/';
  }
  const beforeSections: string = normalized.split('(')[0].trim();
  const weeks: RegExpExecArray | null =
    regexEntire(beforeSections, new RegExp('([0-9]+)(?:-([0-9]+))?([单双]?)'));
  if (weeks === null) {
    return value;
  }
  // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
  // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
  const secondText: string = weeks[2] ?? '';
  const end: string = secondText.length > 0 ? secondText : weeks[1];
  return '{第' + weeks[1] + '-' + end + '周}' + zfParityWord(weeks[3]) +
    substringAfterOrElse(normalized, beforeSections, normalized);
}

/** 单/双周后缀词（Android 的 when 分支）。 */
function zfParityWord(flag: string): string {
  if (flag === '单') {
    return '单周';
  }
  if (flag === '双') {
    return '双周';
  }
  return '';
}

/**
 * 对应 Android JwZfVariantHtml.parseNested()。
 * 嵌套表格版强智课表：td[id^=td_][rowspan] 给出星期与起始节次，
 * 内层 table 的 p 标签给出课程名/教室/教师/周次。
 */
function zfParseNested(table: SimpleHtmlElement): JwCourse[] {
  const courses: JwCourse[] = [];
  for (const cell of selectAll(table, 'td[id^=td_][rowspan]')) {
    const coordinates: RegExpExecArray | null =
      regexEntire(attr(cell, 'id'), new RegExp('td_([1-7])-([0-9]+)'));
    if (coordinates === null) {
      continue;
    }
    const day: number = parseIntOrNull(coordinates[1]) ?? 0;
    const start: number = parseIntOrNull(coordinates[2]) ?? 0;
    const span: number | null = parseIntOrNull(attr(cell, 'rowspan'));
    if (span === null) {
      continue;
    }
    if (start <= 0 || span <= 0) {
      continue;
    }
    for (const record of selectAll(cell, 'table')) {
      const paragraphs: SimpleHtmlElement[] = selectAll(record, 'p');
      if (paragraphs.length < 5) {
        continue;
      }
      const name: string = jsoupText(paragraphs[0]).trim();
      const room: string = jsoupText(paragraphs[2]).trim();
      const teacher: string = jsoupText(paragraphs[3]).trim();
      const weeks: string = jsoupText(paragraphs[4]).trim();
      let field: string = '<div>' + name;
      field += '<br><font title="教师">' + teacher + '</font>';
      field += '<br><font title="教室">' + room + '</font>';
      field += '<br><font title="周次(节次)">' + weeks + '[' + start.toString() + '-' +
        (start + span - 1).toString() + '节]</font>';
      field += '</div>';
      const produced: JwCourse[] = [];
      qzConvertCore(field, day, 1, produced, '', qzSharedParseCourseName(field));
      for (const course of produced) {
        courses.push(course);
      }
    }
  }
  return courses;
}

/** 供外部复用的强智基类实例（Android 里是 JwQzParser("").convert(...)）。 */
export function zfQzConverter(): JwQzSharedBase {
  return new JwQzSharedBase('', false, '');
}

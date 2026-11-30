import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  NodeRange, EXPLICIT_SCHEDULE_RESOURCE_BOUND, parseIntOrNull, isBlank, substringBefore,
  substringAfterLast, substringAfterOrElse, removePrefix, removeSuffix,
  regexAll, regexFirst, regexEntire, htmlToText, jsoupText, selectAll, selectFirstOf, attr,
  elementChildren, closestTable
} from './JwExplicitScheduleBounds';
import { JwProtocol } from './JwProtocol';

/**
 * 强智 qz_with_node 变体解析器。
 *
 * 差异：title="周次(节次)" 的文本携带节次信息（不再让节次=所在大格位置），
 * 支持三种文本形态：
 *   1) 含空格 → "1-16(周) 1-2节" — 按空格拆 [周次段, 节次段]
 *   2) 无空格且无 [ ] → 独立 title="周次" + title="节次"
 *   3) 其它 → "周N-X节[Y-Z节]" / "1-16(周)[1-2节]" 格式按 '周[' ']' 拆
 *
 * 样本学校：北邮 jwgl.bupt.edu.cn/jsxsd、广外 jxgl.gdufs.edu.cn/jsxsd、
 *          北邮 WebVPN、北理工、北理工珠海、海南大学、江苏师大等 14 所。
 *
 * 上游源码：dIT8Zv/WakeupSchedule_BUPT QzWithNodeParser.kt (Apache-2.0)
 *   https://github.com/dIT8Zv/WakeupSchedule_BUPT/blob/master/app/src/main/java/com/suda/yzune/wakeupschedule/schedule_import/parser/qz/QzWithNodeParser.kt
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwQzWithNodeParser.kt
 *
 * ── 本文件同时承载「强智基类」的私有实现 ────────────────────────────────────
 * Android 的 JwQzParser.kt 是本族 6 个变体 (JwQzParser / JwQzBrParser /
 * JwQzFsptParser / JwQzSchoolParser / JwQzUstbParser / JwQzWithNodeParser)
 * 的公共基类, 但本工程里已有的 JwQzParser.ets 是较早的移植版本: 它没有
 * usesSchoolRowMapping / rowNodes / 新的 parseCourseName / 新的 convert /
 * courseBlocks / confidence / matchedFeatures, 也不抛 "缺少 #kbtable" 异常。
 * 按批次要求本文件不能改公共文件, 因此这里把 Android 当前版本
 * JwQzParser.kt 的语义以 JwQzSharedBase 基类的形式落地在本文件内, 供本族
 * 其它 4 个变体 (JwQzBrParser / JwQzFsptParser / JwQzSchoolParser /
 * JwQzUstbParser) 继承, 保证教师兜底、打包节次与本地单双周口径不漂移。
 *
 * Android → ArkTS 对应:
 *   JwQzSharedBase.parseCourseName   ← Android JwQzParser.parseCourseName()
 *   JwQzSharedBase.rowNodes          ← Android JwQzParser.rowNodes() + JwQzSchoolParser.rowNodes()
 *   JwQzSharedBase.convert           ← Android JwQzParser.convert()
 *   JwQzSharedBase.generateCourseList← Android JwQzParser.generateCourseList()
 *   JwQzSharedBase.confidence        ← Android JwQzParser.confidence()
 *   JwQzSharedBase.matchedFeatures   ← Android JwQzParser.matchedFeatures()
 *   qzModernFeatures/qzModernParse   ← Android JwQzModernHtml.kt
 *   qzTimetableParse                 ← Android JwQzTimetableParser.kt
 */

/**
 * 强智基类（本地私有实现，对应 Android JwQzParser.kt 当前版本）。
 *
 * 本工程的 JwQzParser.ets 是旧版移植，不能改，因此本基类在 JwQzWithNodeParser.ets
 * 内重建，供 JwQzBrParser / JwQzFsptParser / JwQzSchoolParser / JwQzUstbParser
 * 继承。
 */
export class JwQzSharedBase extends JwParser {

  /** 学校专用行号映射（Android usesSchoolRowMapping）。 */
  readonly usesSchoolRowMapping: boolean;

  /** 学校类型标识（Android JwQzSchoolParser.schoolType），空串表示基类默认。 */
  readonly schoolType: string;

  constructor(source: string, usesSchoolRowMapping: boolean = false, schoolType: string = '') {
    super(source);
    this.usesSchoolRowMapping = usesSchoolRowMapping;
    this.schoolType = schoolType;
  }

  /** 课表单元格内 class 名（多数强智学校为 "kbcontent"）。 */
  get tableName(): string {
    return 'kbcontent';
  }

  /** Android JwQzParser.parseCourseName()。 */
  parseCourseName(infoStr: string): string {
    return qzSharedParseCourseName(infoStr);
  }

  /**
   * Android JwQzParser.rowNodes() + JwQzSchoolParser.rowNodes()。
   * schoolType 为空时用基类规则（行号 → 两节）。
   */
  rowNodes(row: number): NodeRange {
    return qzRowNodes(this.schoolType, row);
  }

  /** Android JwQzParser.convert()。 */
  convert(day: number, nodeCount: number, infoStr: string, courseList: JwCourse[]): void {
    qzConvertCore(infoStr, day, nodeCount, courseList, this.schoolType,
      this.parseCourseName(infoStr));
  }

  /** Android JwQzParser.generateCourseList()。 */
  override generateCourseList(): JwCourse[] {
    const courseList: JwCourse[] = [];
    const doc: SimpleHtmlElement = parseHtml(this.source);
    if (!this.usesSchoolRowMapping && this.tableName === 'kbcontent') {
      const modern: JwCourse[] | null = qzModernParse(doc);
      if (modern !== null) {
        return modern;
      }
    }
    // 新版强智 (NNNU) 用显式节次 + 详细的 #timetable 视图。
    if (!this.usesSchoolRowMapping && this.tableName === 'kbcontent' &&
      doc.getElementById('kbtable') === null &&
      selectFirstOf(doc, 'table#timetable .kbcontent') !== null) {
      return qzTimetableParse(this.source);
    }
    // T8: 找不到 #kbtable 抛错, 让上层区分"协议选错"和"课表页为空"。
    let kbTable: SimpleHtmlElement | null = doc.getElementById('kbtable');
    if (kbTable === null) {
      kbTable = doc.getElementById('timetable');
    }
    if (kbTable === null) {
      throw new Error('NO_TABLE_CONTAINER_MARKER: 页面缺少 #kbtable，可能未到达课表页/选错教务类型');
    }
    let nodeCount: number = 0;
    let days: number[] = [1, 2, 3, 4, 5, 6, 7];
    const rows: SimpleHtmlElement[] = selectAll(kbTable, 'tr');
    for (const tr of rows) {
      if (closestTable(tr) !== kbTable) {
        continue;
      }
      const cells: SimpleHtmlElement[] = elementChildren(tr)
        .filter((child: SimpleHtmlElement): boolean => child.tag === 'td' || child.tag === 'th');
      const headerDays: number[] = [];
      for (const cell of cells) {
        const day: number | null = qzWeekday(jsoupText(cell));
        if (day !== null) {
          headerDays.push(day);
        }
      }
      const unique: number[] = [];
      for (const day of headerDays) {
        if (unique.indexOf(day) < 0) {
          unique.push(day);
        }
      }
      if (headerDays.length === 7 && unique.length === 7) {
        days = headerDays;
        continue;
      }
      const tds: SimpleHtmlElement[] = cells.filter((cell: SimpleHtmlElement): boolean => cell.tag === 'td');
      if (tds.length === 0) {
        continue;
      }
      let dayCells: SimpleHtmlElement[] = [];
      if (tds.length >= 7) {
        dayCells = tds.slice(tds.length - 7);
      } else {
        let cut: number = tds.length;
        for (let index = 0; index < tds.length; index++) {
          const td: SimpleHtmlElement = tds[index];
          const isLabel: boolean = td.getElementsByClass(this.tableName).length === 0 &&
            regexEntire(jsoupText(td).trim(),
              new RegExp('^(?:第?[一二三四五六七八九十0-9-]+节|上午|下午|晚上)$')) !== null;
          if (!isLabel) {
            cut = index;
            break;
          }
        }
        dayCells = tds.slice(cut);
      }
      if (dayCells.length === 0) {
        continue;
      }
      let hasSpan: boolean = false;
      for (const cell of dayCells) {
        const span: number | null = parseIntOrNull(attr(cell, 'colspan'));
        if ((span === null ? 1 : span) > 1) {
          hasSpan = true;
          break;
        }
      }
      if (hasSpan) {
        continue;
      }
      nodeCount++;
      for (let index = 0; index < dayCells.length; index++) {
        const td: SimpleHtmlElement = dayCells[index];
        const contents: SimpleHtmlElement[] = td.getElementsByClass(this.tableName);
        for (const content of contents) {
          if (qzAncestorHasClass(content, td, this.tableName)) {
            continue;
          }
          if (isBlank(jsoupText(content))) {
            continue;
          }
          for (const block of qzCourseBlocks(content.html())) {
            this.convert(days[index], nodeCount, block, courseList);
          }
        }
      }
    }
    return courseList;
  }

  /** Android JwQzParser.confidence()。 */
  override confidence(): number {
    try {
      const doc: SimpleHtmlElement = parseHtml(this.source);
      if (!this.usesSchoolRowMapping && this.tableName === 'kbcontent' &&
        qzModernFeatures(doc).length > 0) {
        return 100;
      }
      if (doc.getElementById('kbtable') === null &&
        selectFirstOf(doc, "table#timetable .kbcontent [title='周次(节次)']") !== null) {
        return 100;
      }
      let kbtable: SimpleHtmlElement | null = doc.getElementById('kbtable');
      if (kbtable === null) {
        kbtable = doc.getElementById('timetable');
      }
      if (kbtable === null) {
        return 0;
      }
      const contents: SimpleHtmlElement[] = kbtable.getElementsByClass(this.tableName);
      for (const content of contents) {
        if (selectAll(content, "[title='周次(节次)'], [title='周次'], [title='选课人数']").length > 0) {
          return 100;
        }
      }
      const fontCount: number = doc.getElementsByAttributeValue('title', '老师').length +
        doc.getElementsByAttributeValue('title', '教师').length +
        doc.getElementsByAttributeValue('title', '教室').length +
        doc.getElementsByAttributeValue('title', '周次(节次)').length;
      if (fontCount >= 3) {
        return 100;
      }
      if (contents.length > 0) {
        return 70;
      }
      return 30;
    } catch (error) {
      return 0;
    }
  }

  /** Android JwQzParser.matchedFeatures()。 */
  override matchedFeatures(): string[] {
    try {
      const features: string[] = [];
      const doc: SimpleHtmlElement = parseHtml(this.source);
      if (!this.usesSchoolRowMapping && this.tableName === 'kbcontent') {
        for (const feature of qzModernFeatures(doc)) {
          features.push(feature);
        }
      }
      if (doc.getElementById('kbtable') !== null) {
        features.push('id=kbtable');
      }
      if (selectFirstOf(doc, 'table#timetable .' + this.tableName) !== null) {
        features.push('id=timetable');
      }
      if (doc.getElementsByClass(this.tableName).length > 0) {
        features.push('class=' + this.tableName);
      }
      const titles: string[] = ['老师', '教师', '教室', '上课地点', '周次', '节次', '选课人数', '周次(节次)'];
      for (const title of titles) {
        if (doc.getElementsByAttributeValue('title', title).length > 0) {
          features.push('title=' + title);
        }
      }
      return features;
    } catch (error) {
      return [];
    }
  }
}

/**
 * 强智 qz_with_node 变体解析器。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwQzWithNodeParser.kt
 */
export class JwQzWithNodeParser extends JwQzSharedBase {

  constructor(source: string) {
    super(source);
  }

  /** T8 §2.5: 继承 + title=周次(节次) 含空格 / 独立 title=周次+节次 特征 */
  override matchedFeatures(): string[] {
    const base: string[] = super.matchedFeatures();
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const withNode: SimpleHtmlElement[] = doc.getElementsByAttributeValue('title', '周次(节次)');
    let hasSpace: boolean = false;
    for (const element of withNode) {
      if (jsoupText(element).indexOf(' ') >= 0) {
        hasSpace = true;
        break;
      }
    }
    if (hasSpace) {
      base.push('title=周次(节次)空格');
    } else if (doc.getElementsByAttributeValue('title', '周次').length > 0) {
      base.push('title=周次独立');
      base.push('title=节次独立');
    }
    return base;
  }

  override nameForDiag(): string {
    return 'JwQzWithNodeParser';
  }
}

// ─── Android JwQzParser.kt (当前版本) 的私有实现 ─────────────────────────

/**
 * Jsoup Elements.text(): 各命中元素的 text() 用一个空格连接后 trim。
 * 实测 jsoup-1.24.1: 两个 title="老师" 的元素得到 "张三 李四"。
 */
function qzField(root: SimpleHtmlElement, title: string): string {
  const parts: string[] = [];
  for (const element of root.getElementsByAttributeValue('title', title)) {
    parts.push(jsoupText(element));
  }
  return parts.join(' ').trim();
}

/** Jsoup Elements.html(): 各命中元素内部 HTML 顺次拼接（无分隔符）。 */
function qzFieldHtml(root: SimpleHtmlElement, title: string): string {
  let result: string = '';
  for (const element of root.getElementsByAttributeValue('title', title)) {
    result += element.html();
  }
  return result;
}

/** Kotlin 的 String.replace(oldValue, newValue)：替换所有出现。 */
function qzReplaceAll(text: string, from: string, to: string): string {
  if (from.length === 0) {
    return text;
  }
  return text.split(from).join(to);
}

/**
 * Kotlin 的 String.removeSurrounding(delimiter, delimiter)：
 * 必须同时以 prefix 开头、以 suffix 结尾才裁掉，缺一不动。
 * 公共库的 removeSurrounding 用 indexOf/lastIndexOf，语义更宽，这里按 Kotlin 收紧。
 */
export function qzRemoveSurrounding(text: string, prefix: string, suffix: string): string {
  if (prefix.length === 0 || suffix.length === 0) {
    return text;
  }
  if (!text.startsWith(prefix) || !text.endsWith(suffix)) {
    return text;
  }
  if (text.length < prefix.length + suffix.length) {
    return text;
  }
  return text.substring(prefix.length, text.length - suffix.length);
}

/** 尾节次片段的位置。 */
interface QzTail {
  /** 整个匹配的开始位置（对应 Kotlin 的 range.first）。 */
  index: number;
  /** 捕获组 1 的文本。 */
  text: string;
}

/**
 * 对应 Android JwQzParser.convert() 里
 * Regex("(?:\\s+|(?<=\\)))(第?[0-9][0-9,，、\\s-]*节)\\s*$") 的等价查找。
 * ArkTS 不保证支持回顾断言，因此手工判定前缀条件。
 */
function qzFindTail(time: string): QzTail | null {
  const match: RegExpExecArray | null =
    regexFirst(time, new RegExp('(第?[0-9][0-9,，、\\s-]*节)\\s*$'));
  if (match === null) {
    return null;
  }
  const groupStart: number = match.index;
  if (groupStart <= 0) {
    return null;
  }
  const before: string = time.substring(groupStart - 1, groupStart);
  let matchStart: number = groupStart;
  if (before === ')') {
    // 回顾断言零宽：匹配起点就在 ')' 之后。
    matchStart = groupStart;
  } else if (qzIsWhitespace(before)) {
    // \s+ 前缀：匹配起点是空白串的起点。
    let runStart: number = groupStart - 1;
    while (runStart > 0 && qzIsWhitespace(time.substring(runStart - 1, runStart))) {
      runStart--;
    }
    matchStart = runStart;
  } else {
    return null;
  }
  const tail: QzTail = { index: matchStart, text: match[1] };
  return tail;
}

/** 单个字符是否是空白。 */
function qzIsWhitespace(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\f' || ch === '\v';
}

/**
 * 对应 Android JwQzParser.parseNodes()。
 * 用两条正则替代可选捕获组，避免 ArkTS 里未参与匹配的组为 undefined。
 */
function qzParseNodes(text: string): NodeRange[] {
  let cleaned: string = text.trim();
  cleaned = qzRemoveSurrounding(cleaned, '[', ']');
  cleaned = removePrefix(cleaned, '第').trim();
  cleaned = removeSuffix(cleaned, '节').trim();
  const values: number[] = [];
  for (const part of cleaned.split(new RegExp('[,，、]'))) {
    const token: string = part.replace(new RegExp('\\s+', 'g'), '');
    let start: number | null = null;
    let end: number | null = null;
    const ranged: RegExpExecArray | null = regexEntire(token, new RegExp('(\\d+)-(\\d+)'));
    if (ranged !== null) {
      start = parseIntOrNull(ranged[1]);
      end = parseIntOrNull(ranged[2]);
    } else {
      const single: RegExpExecArray | null = regexEntire(token, new RegExp('(\\d+)'));
      if (single === null) {
        return [];
      }
      const packed: boolean = token.length === 4;
      if (packed) {
        start = parseIntOrNull(token.substring(0, 2));
        end = parseIntOrNull(token.substring(token.length - 2));
      } else {
        start = parseIntOrNull(single[1]);
        end = start;
      }
    }
    if (start === null || end === null) {
      return [];
    }
    if (start < 1 || start > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
      end < start || end > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
      return [];
    }
    for (let week = start; week <= end; week++) {
      if (values.indexOf(week) < 0) {
        values.push(week);
      }
    }
  }
  values.sort((left: number, right: number): number => left - right);
  const runs: NodeRange[] = [];
  for (const node of values) {
    if (runs.length > 0) {
      const previous: NodeRange = runs[runs.length - 1];
      if (previous.end + 1 === node) {
        runs[runs.length - 1] = { start: previous.start, end: node };
        continue;
      }
    }
    const single: NodeRange = { start: node, end: node };
    runs.push(single);
  }
  return runs;
}

/**
 * 对应 Android JwQzParser.convert() 的核心流程。
 * schoolType 只影响"页面没给节次字段时用哪套行号映射"。
 */
export function qzConvertCore(infoStr: string, day: number, nodeCount: number,
                              courseList: JwCourse[], schoolType: string,
                              courseName: string): void {
  const courseHtml: SimpleHtmlElement = parseHtml(infoStr);
  if (isBlank(courseName) || day < 1 || day > 7) {
    return;
  }
  const teacherRaw: string = qzField(courseHtml, '老师');
  const teacher: string = teacherRaw.length > 0 ? teacherRaw : qzField(courseHtml, '教师');
  let room: string = qzField(courseHtml, '教室') + qzField(courseHtml, '分组');
  if (room.length === 0) {
    room = qzField(courseHtml, '上课地点');
  }
  const combined: string = qzField(courseHtml, '周次(节次)');
  const enrollmentParts: string[] = qzFieldHtml(courseHtml, '选课人数')
    .split(new RegExp('<br\\s*/?>', 'i'));
  const enrollment: string = enrollmentParts.length > 1 ? htmlToText(enrollmentParts[1]) : '';
  let time: string = combined;
  if (time.length === 0) {
    time = qzField(courseHtml, '周次');
  }
  if (time.length === 0) {
    time = enrollment;
  }
  time = qzReplaceAll(time, '（', '(');
  time = qzReplaceAll(time, '）', ')');
  if (isBlank(time)) {
    return;
  }
  // Java 的 [^]] 表示"不是 ]"这一个字符; JavaScript 的 [^]] 会被解析成
  // "任意字符 + 字面 ]", 永远匹配不到。ArkTS 必须写成 [^\]] 才是等价语义。
  const bracket: RegExpExecArray | null = regexFirst(time, new RegExp('\\[([^\\]]*)]'));
  const tail: QzTail | null = bracket === null ? qzFindTail(time) : null;
  let weekText: string = time;
  if (bracket !== null) {
    weekText = time.substring(0, bracket.index);
  } else if (tail !== null) {
    weekText = time.substring(0, tail.index);
  }
  const independentNodes: string =
    qzReplaceAll(qzReplaceAll(qzField(courseHtml, '节次'), '（', '('), '）', ')');
  let explicitNodes: string | null = null;
  if (bracket !== null) {
    explicitNodes = bracket[1];
  } else if (tail !== null) {
    explicitNodes = tail.text;
  } else if (!isBlank(independentNodes)) {
    explicitNodes = substringAfterLast(independentNodes, ')');
  }
  // 页面给了一个非法字段 ≠ 页面没给字段: 非法时不能退回"所在大格位置"。
  let nodes: NodeRange[] = [];
  if (explicitNodes !== null) {
    nodes = qzParseNodes(explicitNodes);
  } else {
    nodes = [qzRowNodes(schoolType, nodeCount)];
  }
  if (nodes.length === 0) {
    return;
  }
  for (const segment of weekText.split(new RegExp('[,，、\\\\]'))) {
    let type: number = 0;
    if (segment.indexOf('单') >= 0) {
      type = 1;
    } else if (segment.indexOf('双') >= 0) {
      type = 2;
    }
    // Kotlin 的 String.replace(Regex, String) 替换全部匹配;
    // JavaScript 的 String.replace(正则, 字符串) 只替换第一处。必须加 g 标志。
    const normalized: string = segment.split(new RegExp('[第周单双()\\s]')).join('');
    const range: QzRange | null = qzMatchRange(normalized);
    if (range === null) {
      continue;
    }
    const start: number = range.first;
    const end: number = range.last;
    if (start <= 0 || end < start) {
      continue;
    }
    for (const node of nodes) {
      courseList.push(createJwCourse(courseName, day, node.start, node.end, start, end, type,
        room, teacher));
    }
  }
}

/** 一个解析出来的周次区间。 */
export interface QzRange {
  first: number;
  last: number;
}

/**
 * 对应 Android 的 Regex("(\\d+)(?:-(\\d+))?").matchEntire(text)。
 * 用两条正则避免可选捕获组。
 */
function qzMatchRange(text: string): QzRange | null {
  const ranged: RegExpExecArray | null = regexEntire(text, new RegExp('(\\d+)-(\\d+)'));
  if (ranged !== null) {
    const first: number | null = parseIntOrNull(ranged[1]);
    const last: number | null = parseIntOrNull(ranged[2]);
    if (first === null || last === null) {
      return null;
    }
    const range: QzRange = { first: first, last: last };
    return range;
  }
  const single: RegExpExecArray | null = regexEntire(text, new RegExp('(\\d+)'));
  if (single === null) {
    return null;
  }
  const only: number | null = parseIntOrNull(single[1]);
  if (only === null) {
    return null;
  }
  const range: QzRange = { first: only, last: only };
  return range;
}

/** 对应 Android JwQzParser.rowNodes() / JwQzSchoolParser.rowNodes() 的文件级版本。 */
export function qzRowNodes(schoolType: string, row: number): NodeRange {
  if (schoolType === JwProtocol.TYPE_QZ_SINGLE_NODE) {
    const single: NodeRange = { start: row, end: row };
    return single;
  }
  let mapping: number[] = [];
  if (schoolType === JwProtocol.TYPE_QZ_NJUST) {
    mapping = [1, 3, 4, 5, 6, 7, 8, 10, 11, 13];
  } else if (schoolType === JwProtocol.TYPE_QZ_WIT) {
    mapping = [1, 2, 3, 4, 6, 7, 8, 9, 10, 12];
  } else if (schoolType === JwProtocol.TYPE_QZ_ECUST) {
    mapping = [1, 2, 3, 4, 4, 4, 5, 6, 7, 8, 8, 8, 9, 10, 11, 12];
  } else if (schoolType === JwProtocol.TYPE_QZ_AHUT) {
    mapping = [1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 12];
  } else if (schoolType === JwProtocol.TYPE_QZ_BJFU) {
    mapping = [1, 2, 3, 4, 5, 5, 6, 7, 8, 9, 10, 11, 12, 12];
  }
  const index: number = row - 1;
  if (index >= 0 && index * 2 + 1 < mapping.length) {
    const range: NodeRange = { start: mapping[index * 2], end: mapping[index * 2 + 1] };
    return range;
  }
  const base: NodeRange = { start: row * 2 - 1, end: row * 2 };
  return base;
}

/** 对应 Android JwQzParser.parseCourseName()。 */
export function qzSharedParseCourseName(infoStr: string): string {
  const splitMatch: RegExpExecArray | null =
    regexFirst(infoStr, new RegExp('<(?:font|span)\\b[^>]*\\btitle\\s*=', 'i'));
  const prefix: string = splitMatch === null ? infoStr : infoStr.substring(0, splitMatch.index);
  const lines: string[] = [];
  for (const raw of prefix.split(new RegExp('<br\\s*/?>', 'i'))) {
    const text: string = htmlToText(raw).trim();
    if (text.length > 0) {
      lines.push(text);
    }
  }
  if (lines.length === 0) {
    return '';
  }
  if (lines[0].startsWith('节次:')) {
    for (const line of lines) {
      if (line.indexOf('学时]') >= 0) {
        return substringBefore(substringBefore(line, '['), '课序号').trim();
      }
    }
    for (let index = lines.length - 1; index >= 0; index--) {
      const line: string = lines[index];
      if (line.startsWith('节次:')) {
        continue;
      }
      if (regexEntire(line, new RegExp('分组\\d+')) !== null) {
        continue;
      }
      return line;
    }
    return '';
  }
  return substringBefore(lines.join(' '), '课序号').trim();
}

/** 对应 Android JwQzParser.courseBlocks()。 */
function qzCourseBlocks(html: string): string[] {
  const result: string[] = [];
  for (const part of html.split(new RegExp('-{5,}'))) {
    let buffer: string = '';
    let hasFields: boolean = false;
    for (const line of part.split(new RegExp('<br\\s*/?>', 'i'))) {
      const fragment: SimpleHtmlElement = parseHtml(line);
      const text: string = jsoupText(fragment).trim();
      if (buffer.length === 0 && text.length === 0) {
        continue;
      }
      let isField: boolean = selectAll(fragment, '[title]').length > 0;
      if (!isField && line.indexOf('xsks') >= 0) {
        isField = true;
      }
      if (!isField && regexEntire(text, new RegExp('^\\d.*\\[.+].*')) !== null) {
        isField = true;
      }
      if (hasFields && !isField && text.length > 0) {
        result.push(buffer);
        buffer = '';
        hasFields = false;
      }
      buffer += line + '<br>';
      if (isField) {
        hasFields = true;
      }
    }
    if (hasFields) {
      result.push(buffer);
    }
  }
  return result;
}

/** 对应 Android JwQzParser.weekday()。 */
function qzWeekday(text: string): number | null {
  const label: string = removePrefix(removePrefix(text.trim(), '星期'), '周');
  if (label === '一') {
    return 1;
  }
  if (label === '二') {
    return 2;
  }
  if (label === '三') {
    return 3;
  }
  if (label === '四') {
    return 4;
  }
  if (label === '五') {
    return 5;
  }
  if (label === '六') {
    return 6;
  }
  if (label === '日' || label === '天') {
    return 7;
  }
  return null;
}

/** Jsoup Element.elementSiblingIndex()。 */
function qzElementSiblingIndex(element: SimpleHtmlElement): number {
  const parent: SimpleHtmlElement | null = element.parent;
  if (parent === null) {
    return -1;
  }
  return elementChildren(parent).indexOf(element);
}

/** 元素是否带某个 class。 */
function qzHasClass(element: SimpleHtmlElement, className: string): boolean {
  const classes: string[] = element.className.split(/\s+/);
  return classes.indexOf(className) >= 0;
}

/**
 * 对应 Android 的 `content.parents().any { it != td && it.hasClass(tableName) }`：
 * 遍历全部祖先（跳过 td 本身），任一带该 class 即命中。
 */
function qzAncestorHasClass(element: SimpleHtmlElement, stop: SimpleHtmlElement,
                            className: string): boolean {
  let current: SimpleHtmlElement | null = element.parent;
  while (current !== null) {
    if (current !== stop && qzHasClass(current, className)) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

// ─── HTML 序列化辅助（供本族变体改写 DOM 后再交给基类 convert）──────────

/** 文本转义（与 Jsoup 输出设置的 base 转义集一致：& < >）。 */
function qzEscapeText(text: string): string {
  return text.split('&').join('&amp;').split('<').join('&lt;').split('>').join('&gt;');
}

/** 属性值转义：只转义引号。 */
function qzEscapeAttr(text: string): string {
  return text.split('"').join('&quot;');
}

/** 是否是空元素（序列化时不写闭合标签）。 */
function qzIsVoidTag(tag: string): boolean {
  return tag === 'br' || tag === 'hr' || tag === 'img' || tag === 'input' || tag === 'meta' ||
    tag === 'link' || tag === 'area' || tag === 'base' || tag === 'col' || tag === 'embed' ||
    tag === 'source' || tag === 'track' || tag === 'wbr';
}

/** 序列化一个元素（含自身标签）。 */
function qzSerializeElement(element: SimpleHtmlElement): string {
  let open: string = '<' + element.tag;
  const keys: string[] = Object.keys(element.attributes);
  for (const key of keys) {
    open += ' ' + key + '="' + qzEscapeAttr(attr(element, key)) + '"';
  }
  open += '>';
  if (qzIsVoidTag(element.tag)) {
    return open;
  }
  const parts: string[] = [];
  for (const child of element.children) {
    if (child.tag === '') {
      parts.push(child.textContent);
    } else {
      parts.push(qzSerializeElement(child));
    }
  }
  return open + parts.join('') + '</' + element.tag + '>';
}

/**
 * 序列化一个元素的子内容（对应 Jsoup Element.html()）。
 * SimpleHtml 的 html() 返回原始源码切片，改写 DOM 后必须用本函数重新序列化。
 */
export function qzSerializeChildren(element: SimpleHtmlElement): string {
  const parts: string[] = [];
  for (const child of element.children) {
    if (child.tag === '') {
      parts.push(child.textContent);
    } else {
      parts.push(qzSerializeElement(child));
    }
  }
  return parts.join('');
}

/** 把元素的文本整体替换掉（对应 Jsoup Element.text(newText)）。 */
export function qzSetElementText(element: SimpleHtmlElement, text: string): void {
  const node: SimpleHtmlElement = new SimpleHtmlElement();
  node.tag = '';
  node.textContent = qzEscapeText(text);
  node.parent = element;
  element.children = [node];
}

/** 把元素从父节点摘下。 */
export function qzDetach(target: SimpleHtmlElement): void {
  const parent: SimpleHtmlElement | null = target.parent;
  if (parent === null) {
    return;
  }
  const kept: SimpleHtmlElement[] = [];
  for (const child of parent.children) {
    if (child !== target) {
      kept.push(child);
    }
  }
  parent.children = kept;
}

/** 删除所有带指定 title 属性的元素（对应 Jsoup Elements.remove()）。 */
export function qzRemoveByTitle(root: SimpleHtmlElement, title: string): void {
  const targets: SimpleHtmlElement[] = root.getElementsByAttributeValue('title', title);
  for (const target of targets) {
    qzDetach(target);
  }
}

/** 删除所有带指定 class 的元素（对应 Jsoup Elements.remove()）。 */
export function qzRemoveByClass(root: SimpleHtmlElement, className: string): void {
  const targets: SimpleHtmlElement[] = root.getElementsByClass(className);
  for (const target of targets) {
    qzDetach(target);
  }
}

/** 删除所有指定标签的元素（对应 Jsoup Elements.remove()）。 */
export function qzRemoveByTag(root: SimpleHtmlElement, tag: string): void {
  const targets: SimpleHtmlElement[] = root.getElementsByTag(tag);
  for (const target of targets) {
    qzDetach(target);
  }
}

/** 追加一个 font[title=X] 元素（对应 Jsoup Element.appendElement("font")）。 */
export function qzAppendTitleFont(root: SimpleHtmlElement, title: string, text: string): void {
  const element: SimpleHtmlElement = new SimpleHtmlElement();
  element.tag = 'font';
  element.attributes['title'] = title;
  element.parent = root;
  const node: SimpleHtmlElement = new SimpleHtmlElement();
  node.tag = '';
  node.textContent = qzEscapeText(text);
  node.parent = element;
  element.children = [node];
  root.children.push(element);
}

// ─── Android JwQzModernHtml.kt 的私有实现 ─────────────────────────────────

/** 对应 Android JwQzModernHtml.features()。 */
export function qzModernFeatures(document: SimpleHtmlElement): string[] {
  const features: string[] = [];
  if (selectFirstOf(document,
    'td[name=kbDataTd] li.qz-toolitiplists .qz-tooltipContent-title') !== null) {
    features.push('qz-2024-tooltip');
  }
  const headerElement: SimpleHtmlElement | null = selectFirstOf(document, '.el-table__header');
  const header: string = headerElement === null ? '' : jsoupText(headerElement);
  const days: string[] = [];
  for (const match of regexAll(header, new RegExp('星期[一二三四五六日天]'))) {
    const value: string = match[0].split('天').join('日');
    if (days.indexOf(value) < 0) {
      days.push(value);
    }
  }
  if (days.length === 7) {
    const cells: SimpleHtmlElement[] = selectAll(document, '.el-table__body .cell[style]');
    for (const cell of cells) {
      if (qzReplaceAll(attr(cell, 'style'), ' ', '').indexOf('text-align:center') >= 0) {
        features.push('qz-2017-element-table');
        break;
      }
    }
  }
  return features;
}

/** 对应 Android JwQzModernHtml.parse()。无现代形态时返回 null。 */
export function qzModernParse(document: SimpleHtmlElement): JwCourse[] | null {
  const features: string[] = qzModernFeatures(document);
  if (features.indexOf('qz-2024-tooltip') >= 0) {
    return qzModernParse2024(document);
  }
  if (features.indexOf('qz-2017-element-table') >= 0) {
    return qzModernParse2017(document);
  }
  return null;
}

/** 对应 Android JwQzModernHtml.convert()：把字段拼成强智基类能读的 fragment。 */
function qzModernConvert(output: JwCourse[], name: string, teacher: string, room: string,
                         time: string, day: number): void {
  if (isBlank(name) || isBlank(time)) {
    return;
  }
  let fragment: string = '<div>' + qzEscapeText(name);
  fragment += '<br><font title="教师">' + qzEscapeText(teacher) + '</font>';
  fragment += '<br><font title="上课地点">' + qzEscapeText(room) + '</font>';
  fragment += '<br><font title="周次(节次)">' + qzEscapeText(time) + '</font>';
  fragment += '</div>';
  qzConvertCore(fragment, day, 1, output, '', qzSharedParseCourseName(fragment));
}

/** 对应 Android JwQzModernHtml.parse2024()。 */
function qzModernParse2024(document: SimpleHtmlElement): JwCourse[] {
  const output: JwCourse[] = [];
  const cells: SimpleHtmlElement[] = document.getElementsByAttributeValue('name', 'kbDataTd');
  for (const cell of cells) {
    const day: number = qzElementSiblingIndex(cell);
    if (day < 1 || day > 7) {
      continue;
    }
    const records: SimpleHtmlElement[] = selectAll(cell, 'li.qz-toolitiplists');
    for (const record of records) {
      const titleElement: SimpleHtmlElement | null = selectFirstOf(record, '.qz-tooltipContent-title');
      const name: string = titleElement === null ? '' : jsoupText(titleElement).trim();
      const fields: Map<string, string> = new Map<string, string>();
      const items: SimpleHtmlElement[] = selectAll(record, '.qz-tooltipContent-detailitem');
      for (const item of items) {
        const text: string = jsoupText(item).trim();
        fields.set(substringBefore(text, '：').trim(), substringAfterOrElse(text, '：', '').trim());
      }
      const time: string = fields.get('时间') ?? '';
      // 同上: Java 的 [^]] 在 JavaScript 里必须写成 [^\]]。
      if (regexFirst(time, new RegExp('\\[[^\\]]+]')) === null) {
        continue;
      }
      qzModernConvert(output, name, fields.get('老师') ?? '', fields.get('地点') ?? '', time, day);
    }
  }
  return output;
}

/** 对应 Android JwQzModernHtml.parse2017()。 */
function qzModernParse2017(document: SimpleHtmlElement): JwCourse[] {
  const output: JwCourse[] = [];
  const headerElement: SimpleHtmlElement | null = selectFirstOf(document, '.el-table__header');
  const headers: SimpleHtmlElement[] = headerElement === null ? [] : selectAll(headerElement, 'div');
  let sunday: number = -1;
  let monday: number = -1;
  for (let index = 0; index < headers.length; index++) {
    const text: string = jsoupText(headers[index]);
    if (sunday < 0 && text.indexOf('星期日') >= 0) {
      sunday = index;
    }
    if (monday < 0 && text.indexOf('星期一') >= 0) {
      monday = index;
    }
  }
  const sundayFirst: boolean = sunday >= 0 && monday >= 0 && sunday < monday;
  const bodyElement: SimpleHtmlElement | null = selectFirstOf(document, '.el-table__body tbody');
  const rows: SimpleHtmlElement[] = bodyElement === null
    ? []
    : elementChildren(bodyElement).filter((child: SimpleHtmlElement): boolean => child.tag === 'tr');
  const sundayOrder: number[] = [7, 1, 2, 3, 4, 5, 6];
  for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
    const row: SimpleHtmlElement = rows[rowIndex];
    const start: number = rowIndex * 2 + 1;
    const end: number = start + (rowIndex === rows.length - 1 ? 2 : 1);
    const cells: SimpleHtmlElement[] = [];
    for (const cell of selectAll(row, '.cell[style]')) {
      if (qzReplaceAll(attr(cell, 'style'), ' ', '').indexOf('text-align:center') >= 0) {
        cells.push(cell);
      }
    }
    for (let column = 0; column < cells.length; column++) {
      if (column > 6) {
        continue;
      }
      const day: number = sundayFirst ? sundayOrder[column] : column + 1;
      const records: SimpleHtmlElement[] = elementChildren(cells[column]);
      for (const record of records) {
        const fields: SimpleHtmlElement[] = elementChildren(record);
        let index: number = -1;
        for (let fieldIndex = 0; fieldIndex < fields.length; fieldIndex++) {
          if (regexFirst(jsoupText(fields[fieldIndex]), new RegExp('\\d{1,2}周')) !== null) {
            index = fieldIndex;
          }
        }
        if (index < 3) {
          continue;
        }
        const name: string = jsoupText(fields[index - 3]).trim();
        const teacher: string = jsoupText(fields[index - 2]).trim();
        const time: string = jsoupText(fields[index]).trim();
        const slash: string[] = time.split('/');
        let room: string = '';
        let schedule: string = '';
        if (slash.length === 3 && slash[1].indexOf('节') >= 0) {
          room = slash[0].trim();
          schedule = slash[2] + '[' + slash[1] + ']';
        } else {
          room = index + 1 < fields.length ? jsoupText(fields[index + 1]).trim() : '';
          const sections: RegExpExecArray | null =
            regexFirst(time, new RegExp('^([0-9,，、 -]+)节'));
          if (sections !== null) {
            schedule = time.substring(sections.index + sections[0].length) + '[' + sections[1] + '节]';
          } else {
            schedule = time + '[' + start + '-' + end + ' 节]';
          }
        }
        qzModernConvert(output, name, teacher, room, schedule.split('单双').join(''), day);
      }
    }
  }
  return output;
}

// ─── Android JwQzTimetableParser.kt 的私有实现 ───────────────────────────

/** 选中集合的合并文本 (Jsoup Elements.text(): 用一个空格连接各命中元素)。 */
function qzElementsText(root: SimpleHtmlElement, selector: string): string {
  const parts: string[] = [];
  for (const element of selectAll(root, selector)) {
    parts.push(jsoupText(element));
  }
  return parts.join(' ').trim();
}

/** 对应 Android JwQzTimetableParser 的 Element.isHidden()。 */
function qzIsHidden(element: SimpleHtmlElement): boolean {
  if (attr(element, 'hidden').length > 0) {
    return true;
  }
  return regexFirst(attr(element, 'style'), new RegExp('display\\s*:\\s*none', 'i')) !== null;
}

/** 对应 Android JwQzTimetableParser.parseBlock()。 */
function qzTimetableBlock(html: string, day: number, courses: JwCourse[]): void {
  const block: SimpleHtmlElement = parseHtml(html);
  // Android: block.select(".item-box, script, style").remove()
  qzRemoveByClass(block, 'item-box');
  qzRemoveByTag(block, 'script');
  qzRemoveByTag(block, 'style');
  const timeElement: SimpleHtmlElement | null = selectFirstOf(block, "[title='周次(节次)']");
  if (timeElement === null) {
    return;
  }
  const time: string = jsoupText(timeElement);
  const sectionMatch: RegExpExecArray | null =
    regexFirst(time, new RegExp('\\[([0-9\\s,，、-]+)节\\]'));
  if (sectionMatch === null) {
    return;
  }
  const nodes: number[] = [];
  for (const part of sectionMatch[1].split(new RegExp('[-,，、\\s]+'))) {
    if (part.length === 0) {
      continue;
    }
    const node: number | null = parseIntOrNull(part);
    if (node === null) {
      return;
    }
    nodes.push(node);
  }
  if (nodes.length === 0) {
    return;
  }
  for (const node of nodes) {
    if (node <= 0) {
      return;
    }
  }
  for (let index = 0; index + 1 < nodes.length; index++) {
    if (nodes[index] >= nodes[index + 1]) {
      return;
    }
  }
  const nodeRanges: NodeRange[] = [];
  const separator: boolean = sectionMatch[0].indexOf(',') >= 0 || sectionMatch[0].indexOf('，') >= 0 ||
    sectionMatch[0].indexOf('、') >= 0;
  if (nodes.length <= 2 && !separator) {
    const single: NodeRange = { start: nodes[0], end: nodes[nodes.length - 1] };
    nodeRanges.push(single);
  } else {
    let start: number = nodes[0];
    let end: number = start;
    for (let index = 1; index < nodes.length; index++) {
      const node: number = nodes[index];
      if (node !== end + 1) {
        const run: NodeRange = { start: start, end: end };
        nodeRanges.push(run);
        start = node;
      }
      end = node;
    }
    const run: NodeRange = { start: start, end: end };
    nodeRanges.push(run);
  }
  // 课程名是第一个没有 title 的 font。
  const nameParts: string[] = [];
  for (const font of selectAll(block, 'font')) {
    if (attr(font, 'title').length > 0) {
      break;
    }
    if (qzIsHidden(font)) {
      continue;
    }
    nameParts.push(jsoupText(font));
  }
  const name: string = nameParts.join('').trim();
  if (isBlank(name)) {
    return;
  }
  const teacherText: string = qzElementsText(block, "[title='老师']");
  const teacher: string = teacherText.length > 0
    ? teacherText : qzElementsText(block, "[title='教师']");
  const room: string = qzElementsText(block, "[title='教室']") + qzElementsText(block, "[title='分组']");
  const weekText: string = qzReplaceAll(
    qzReplaceAll(qzReplaceAll(time.substring(0, sectionMatch.index), '（', '('), '）', ')'), '，', ',');
  const segments: string[] = weekText.split(',');
  // 末尾共享后缀只作用于裸区间；局部标注不能泄漏到后面的裸区间: 1-4(单),6(周)。
  let hasLocalParity: boolean = false;
  for (let index = 0; index + 1 < segments.length; index++) {
    if (segments[index].indexOf('单') >= 0 || segments[index].indexOf('双') >= 0) {
      hasLocalParity = true;
    }
  }
  let globalParity: number = 0;
  if (!hasLocalParity) {
    if (weekText.indexOf('单') >= 0 && weekText.indexOf('双') < 0) {
      globalParity = 1;
    } else if (weekText.indexOf('双') >= 0 && weekText.indexOf('单') < 0) {
      globalParity = 2;
    }
  }
  for (const segment of segments) {
    let type: number = globalParity;
    if (segment.indexOf('单') >= 0) {
      type = 1;
    } else if (segment.indexOf('双') >= 0) {
      type = 2;
    }
    // Kotlin 的 String.replace(Regex, String) 替换全部匹配;
    // JavaScript 的 String.replace(正则, 字符串) 只替换第一处。必须加 g 标志。
    const normalized: string = segment.split(new RegExp('[()周单双\\s]')).join('');
    const range: QzRange | null = qzMatchRange(normalized);
    if (range === null) {
      continue;
    }
    const startWeek: number = range.first;
    const endWeek: number = range.last;
    if (startWeek <= 0 || endWeek < startWeek) {
      continue;
    }
    let first: number = startWeek;
    if (type !== 0 && startWeek % 2 !== type % 2) {
      first = startWeek + 1;
    }
    if (first > endWeek) {
      continue;
    }
    for (const nodeRange of nodeRanges) {
      courses.push(createJwCourse(name, day, nodeRange.start, nodeRange.end, first, endWeek, type,
        room, teacher));
    }
  }
}

/** 对应 Android JwQzTimetableParser.generateCourseList()。 */
export function qzTimetableParse(source: string): JwCourse[] {
  const doc: SimpleHtmlElement = parseHtml(source);
  const table: SimpleHtmlElement | null = selectFirstOf(doc, 'table#timetable');
  if (table === null) {
    return [];
  }
  const courses: JwCourse[] = [];
  let days: number[] = [1, 2, 3, 4, 5, 6, 7];
  const rows: SimpleHtmlElement[] = selectAll(table, 'tr');
  for (const row of rows) {
    if (closestTable(row) !== table) {
      continue;
    }
    const cells: SimpleHtmlElement[] = elementChildren(row)
      .filter((child: SimpleHtmlElement): boolean => child.tag === 'td' || child.tag === 'th');
    const headerDays: number[] = [];
    for (const cell of cells) {
      const day: number | null = qzWeekday(jsoupText(cell));
      if (day !== null) {
        headerDays.push(day);
      }
    }
    const unique: number[] = [];
    for (const day of headerDays) {
      if (unique.indexOf(day) < 0) {
        unique.push(day);
      }
    }
    if (headerDays.length === 7 && unique.length === 7) {
      days = headerDays;
      continue;
    }
    // 左侧节次标签可能是 th 或 td，但都不是星期。
    if (cells.length < 7 || cells.length > 9) {
      continue;
    }
    const dayCells: SimpleHtmlElement[] = cells.slice(cells.length - 7);
    let hasSpan: boolean = false;
    for (const cell of dayCells) {
      const span: number | null = parseIntOrNull(attr(cell, 'colspan'));
      if (span !== null && span > 1) {
        hasSpan = true;
        break;
      }
    }
    if (hasSpan) {
      continue;
    }
    for (let index = 0; index < dayCells.length; index++) {
      const cell: SimpleHtmlElement = dayCells[index];
      const contents: SimpleHtmlElement[] = cell.getElementsByClass('kbcontent');
      for (const content of contents) {
        if (qzAncestorHasClass(content, cell, 'kbcontent')) {
          continue;
        }
        // 详细的 kbcontent 可能被学校的视图开关隐藏；
        // kbcontent1 是精简视图且没有节次数据。
        for (const fragment of content.html().split(new RegExp('-{5,}'))) {
          qzTimetableBlock(fragment, days[index], courses);
        }
      }
    }
  }
  return qzDistinct(courses);
}

/** 课程去重 (Android 用 linkedSetOf<JwCourse>)。 */
function qzDistinct(courses: JwCourse[]): JwCourse[] {
  const seen: string[] = [];
  const result: JwCourse[] = [];
  for (const course of courses) {
    const key: string = [course.name, course.room, course.teacher, course.day, course.startNode,
      course.endNode, course.startWeek, course.endWeek, course.type].join('|');
    if (seen.indexOf(key) < 0) {
      seen.push(key);
      result.push(course);
    }
  }
  return result;
}

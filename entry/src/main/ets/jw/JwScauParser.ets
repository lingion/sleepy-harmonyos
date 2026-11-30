import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  NodeRange, EXPLICIT_SCHEDULE_RESOURCE_BOUND, explicitSchedulePair,
  regexFirst, regexEntire, regexContains, selectAll, selectFirstOf, attr, elementChildren,
  closestTable, htmlToText, jsoupText, parseIntOrNull, splitAny
} from './JwExplicitScheduleBounds';

/**
 * SCAU timetable HTML parser. Independently gated shapes: pinned greyovo Njw2017
 * Element UI DOM, border grids, and old bordercolor tables with paired or indexed rows.
 * Evidence and limitations: docs/history/scau-cross-verify-2026-10-13/.
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwScauParser.kt
 */

/** 一段周次区间（对应 Android 的 Triple<Int,Int,Int>）。 */
export interface ScauWeekRun {
  first: number;
  last: number;
  type: number;
}

export class JwScauParser extends JwParser {

  constructor(source: string) {
    super(source);
  }

  override generateCourseList(): JwCourse[] {
    const elementUi: JwCourse[] = this.parseElementUiStrategy();
    if (elementUi.length > 0) {
      return elementUi;
    }
    const explicit: JwCourse[] = this.parseExplicitSectionStrategy();
    if (explicit.length > 0) {
      return explicit;
    }
    const primary: JwCourse[] = this.parsePrimaryStrategy();
    if (primary.length > 0) {
      return primary;
    }
    const paired: JwCourse[] = this.parseFallbackStrategy();
    if (paired.length > 0) {
      return paired;
    }
    return this.parseIndexedFallbackStrategy();
  }

  /**
   * 主路径 (WakeUp o00OOO00 形态, 强智新教务 lyuap HTML grid)。
   */
  private parsePrimaryStrategy(): JwCourse[] {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const out: JwCourse[] = [];
    for (const table of selectAll(doc, 'table[border=1]')) {
      if (attr(table, 'bordercolor').length > 0) {
        continue;
      }
      let courseRow: number = 0;
      for (const tr of selectAll(table, 'tr')) {
        const cells: SimpleHtmlElement[] = elementChildren(tr)
          .filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
        if (cells.length === 0) {
          continue;
        }
        let hasHeader: boolean = false;
        for (const child of tr.children) {
          if (child.tag === 'th') {
            hasHeader = true;
            break;
          }
        }
        if (hasHeader) {
          continue;
        }
        for (let tdIndex = 0; tdIndex < cells.length; tdIndex++) {
          const td: SimpleHtmlElement = cells[tdIndex];
          if (attr(td, 'valign').toLowerCase() !== 'top') {
            continue;
          }
          const hasSectionColumn: boolean = cells.length > 7 ||
            (cells.length !== 7 && jsoupText(cells[0]).trim().length === 0 &&
              attr(cells[0], 'valign').length === 0);
          const day: number = tdIndex + (hasSectionColumn ? 0 : 1);
          if (day < 1 || day > 7) {
            continue;
          }
          const lines: string[] = td.html().split('<br>');
          const parsed: string[] = [];
          for (const line of lines) {
            parsed.push(htmlToText(line));
          }
          // INV-1: 节次 regex 扫描 (sectionFound 仅做 valid-course 检测标志)
          let sectionFound: boolean = false;
          for (const line of parsed) {
            if (regexFirst(line, SCAU_RE_SECTION) !== null) {
              sectionFound = true;
              break;
            }
          }
          if (!sectionFound) {
            continue;
          }
          // INV-9/10: 单/双周检测
          const joinedText: string = scauAt(parsed, 2);
          let type: number = 0;
          if (joinedText.indexOf('(单)') >= 0 || joinedText.indexOf('（单）') >= 0) {
            type = 1;
          } else if (joinedText.indexOf('(双)') >= 0 || joinedText.indexOf('（双）') >= 0) {
            type = 2;
          }
          // 主路径字段: line0=name, line1=teacher, line2=weeks, line3=room
          const name: string = scauAt(parsed, 0).trim();
          const teacher: string = scauAt(parsed, 1).trim();
          const runs: ScauWeekRun[] = scauParseWeekRuns(scauAt(parsed, 2), type, false);
          if (name.length === 0 || runs.length === 0) {
            continue;
          }
          const room: string = scauAt(parsed, 3).trim();
          for (const run of runs) {
            out.push(createJwCourse(name, day, courseRow * 2 + 1, courseRow * 2 + 2,
              run.first, run.last, run.type, room, teacher));
          }
        }
        courseRow++;
      }
    }
    return out;
  }

  /**
   * 降级路径 (WakeUp SCAUParser 形态, 老视图残留)。
   * 配对含节次的标题行与紧随的数据行。
   */
  private parseFallbackStrategy(): JwCourse[] {
    const out: JwCourse[] = [];
    const doc: SimpleHtmlElement = parseHtml(this.source);
    for (const table of selectAll(doc, 'table[border=1][bordercolor=#000000]')) {
      const trList: SimpleHtmlElement[] = selectAll(table, 'tr');
      for (let rowIndex = 0; rowIndex + 1 < trList.length; rowIndex++) {
        const trSection: SimpleHtmlElement = trList[rowIndex];
        let hasHeader: boolean = false;
        for (const child of trSection.children) {
          if (child.tag === 'th') {
            hasHeader = true;
            break;
          }
        }
        if (hasHeader) {
          continue;
        }
        let sectionInRow: boolean = false;
        for (const cell of selectAll(trSection, 'td')) {
          if (regexContains(jsoupText(cell), SCAU_RE_SECTION)) {
            sectionInRow = true;
            break;
          }
        }
        if (!sectionInRow) {
          continue;
        }
        const trData: SimpleHtmlElement = trList[rowIndex + 1];
        const tdSectionList: SimpleHtmlElement[] = elementChildren(trSection)
          .filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
        const tdDataList: SimpleHtmlElement[] = elementChildren(trData)
          .filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
        for (let tdIdx = 0; tdIdx < tdDataList.length; tdIdx++) {
          const tdData: SimpleHtmlElement = tdDataList[tdIdx];
          if (attr(tdData, 'valign').toLowerCase() !== 'top') {
            continue;
          }
          const day: number = tdIdx + (tdDataList.length > 7 ? 0 : 1);
          if (day < 1 || day > 7) {
            continue;
          }
          const lines: string[] = tdData.html().split('<br>');
          const parsed: string[] = [];
          for (const line of lines) {
            parsed.push(htmlToText(line));
          }
          // INV-11: 单/双周 substring ("单"/"双") → type 1/2
          const checkText: string = scauAt(parsed, 1);
          let type: number = 0;
          if (checkText.indexOf('单') >= 0) {
            type = 1;
          } else if (checkText.indexOf('双') >= 0) {
            type = 2;
          }
          // 降级路径字段: line0=name:teacher (全角冒号 split), line1=weeks, line2=room
          const firstLine: string = scauAt(parsed, 0);
          let name: string = '';
          let teacher: string = '';
          if (firstLine.indexOf('：') >= 0) {
            const parts: string[] = firstLine.split('：');
            name = parts[0].trim();
            teacher = parts.length > 1 ? parts[1].trim() : '';
          } else {
            name = firstLine.trim();
          }
          const runs: ScauWeekRun[] = scauParseWeekRuns(scauAt(parsed, 1), type, false);
          if (name.length === 0 || runs.length === 0) {
            continue;
          }
          const room: string = scauAt(parsed, 2).trim();
          // 节次: trSection 第 tdIdx 行的 (\d+)节) 提取
          if (tdIdx >= tdSectionList.length) {
            continue;
          }
          const tdSection: SimpleHtmlElement = tdSectionList[tdIdx];
          const sectionMatch: RegExpExecArray | null = regexFirst(jsoupText(tdSection), SCAU_RE_SECTION);
          const sectionNum: number = sectionMatch === null ? 0 : (parseIntOrNull(sectionMatch[1]) ?? 0);
          const nodes: NodeRange | null = explicitSchedulePair(sectionNum);
          if (nodes === null) {
            continue;
          }
          for (const run of runs) {
            out.push(createJwCourse(name, day, nodes.start, nodes.end,
              run.first, run.last, run.type, room, teacher));
          }
        }
      }
    }
    return out;
  }

  /** Old indexed view: two heading rows, then name/teacher, room, and weeks per cell. */
  private parseIndexedFallbackStrategy(): JwCourse[] {
    const out: JwCourse[] = [];
    const doc: SimpleHtmlElement = parseHtml(this.source);
    for (const table of selectAll(doc, 'table[border=1][bordercolor=#000000]')) {
      const rows: SimpleHtmlElement[] = selectAll(table, 'tr')
        .filter((row: SimpleHtmlElement): boolean => closestTable(row) === table);
      // Paired section headings have their own field order and must not enter this strategy.
      let pairedHeading: boolean = false;
      for (const row of rows) {
        for (const cell of selectAll(row, 'td')) {
          if (regexContains(jsoupText(cell), SCAU_RE_SECTION)) {
            pairedHeading = true;
            break;
          }
        }
        if (pairedHeading) {
          break;
        }
      }
      if (pairedHeading) {
        continue;
      }
      const body: SimpleHtmlElement[] = rows.length > 2 ? rows.slice(2) : [];
      for (let index = 0; index < body.length; index++) {
        const row: SimpleHtmlElement = body[index];
        const nodes: NodeRange | null = explicitSchedulePair(index + 1);
        if (nodes === null) {
          continue;
        }
        const cells: SimpleHtmlElement[] = selectAll(row, 'td[valign=top]');
        for (let dayIndex = 0; dayIndex < cells.length; dayIndex++) {
          if (dayIndex >= 7) {
            break;
          }
          const cell: SimpleHtmlElement = cells[dayIndex];
          const rawFields: string[] = cell.html().split(new RegExp('<br\\s*/?>', 'i'));
          const fields: string[] = [];
          for (const raw of rawFields) {
            fields.push(htmlToText(raw).trim());
          }
          if (fields.length < 3) {
            continue;
          }
          let name: string = scauBefore(fields[0], '：').trim();
          const teacher: string = scauAfterOr(fields[0], '：', '').trim();
          const suffix: string = scauAfterLast(fields[0].length > 0 ? name : '', ' ');
          let weekText: string = '';
          if (regexEntire(suffix, SCAU_RE_WEEK_SEGMENT) !== null) {
            name = scauBeforeLast(name, ' ').split(' ').join('');
            weekText = suffix;
          } else {
            weekText = scauBefore(fields[2], '周');
          }
          if (name.length === 0 || (fields[2].indexOf('单') >= 0 && fields[2].indexOf('双') >= 0)) {
            continue;
          }
          let parity: number = 0;
          if (fields[2].indexOf('单') >= 0) {
            parity = 1;
          } else if (fields[2].indexOf('双') >= 0) {
            parity = 2;
          }
          for (const run of scauParseWeekRuns(weekText, parity, true)) {
            out.push(createJwCourse(name, dayIndex + 1, nodes.start, nodes.end,
              run.first, run.last, run.type, fields[1], teacher));
          }
        }
      }
    }
    return out;
  }

  /**
   * 显式节次策略：单元格行文本里带 "(N节)" 的段落自己声明节次。
   */
  private parseExplicitSectionStrategy(): JwCourse[] {
    const output: JwCourse[] = [];
    const doc: SimpleHtmlElement = parseHtml(this.source);
    for (const table of selectAll(doc, 'table[border=1]')) {
      for (const row of selectAll(table, 'tr')) {
        const cells: SimpleHtmlElement[] = selectAll(row, 'td[valign=top]');
        for (let dayIndex = 0; dayIndex < cells.length; dayIndex++) {
          const day: number = dayIndex + 1;
          if (day < 1 || day > 7) {
            continue;
          }
          const rawLines: string[] = cells[dayIndex].html().split('<br>');
          const lines: string[] = [];
          for (const raw of rawLines) {
            lines.push(htmlToText(raw).trim());
          }
          for (let index = 0; index < lines.length; index++) {
            const line: string = lines[index];
            const section: RegExpExecArray | null =
              regexFirst(line, new RegExp('\\(([^()]+)节\\)'));
            if (section === null) {
              continue;
            }
            const packed: string = section[1].trim();
            let sections: NodeRange[];
            if (packed.indexOf('-') >= 0) {
              sections = scauNodeRanges(packed);
            } else {
              let first: string = '';
              let second: string = '';
              if (packed.length === 1) {
                first = packed;
                second = packed;
              } else if (packed.length === 2) {
                first = packed.substring(0, 1);
                second = packed.substring(packed.length - 1);
              } else if (packed.length === 3) {
                first = packed.substring(0, 1);
                second = packed.substring(packed.length - 2);
              } else if (packed.length === 4) {
                first = packed.substring(0, 2);
                second = packed.substring(packed.length - 2);
              } else {
                continue;
              }
              sections = scauNodeRanges(first + '-' + second);
            }
            const firstLineSection: boolean = index === 0;
            const nameIndex: number = firstLineSection ? index : index - 1;
            if (nameIndex < 0 || nameIndex >= lines.length) {
              continue;
            }
            const name: string = lines[nameIndex].trim();
            if (name.length === 0) {
              continue;
            }
            let teacher: string = '';
            if (!firstLineSection) {
              if (index + 1 >= lines.length) {
                continue;
              }
              teacher = lines[index + 1];
            }
            const roomIndex: number = index + (firstLineSection ? 1 : 2);
            if (roomIndex >= lines.length) {
              continue;
            }
            const room: string = lines[roomIndex];
            const weekIndex: number = index + 3;
            if (weekIndex >= lines.length) {
              continue;
            }
            const weeks: string = lines[weekIndex];
            let parity: number = 0;
            if (line.indexOf('(单)') >= 0 || line.indexOf('（单）') >= 0) {
              parity = 1;
            } else if (line.indexOf('(双)') >= 0 || line.indexOf('（双）') >= 0) {
              parity = 2;
            }
            for (const run of scauParseWeekRuns(weeks, parity, true)) {
              for (const range of sections) {
                output.push(createJwCourse(name, day, range.start, range.end,
                  run.first, run.last, run.type, room, teacher));
              }
            }
          }
        }
      }
    }
    return output;
  }

  /** Pinned greyovo/ScheduleXParser_SCAU sample: Element UI's seven weekday cells follow a section cell. */
  parseElementUiStrategy(): JwCourse[] {
    const out: JwCourse[] = [];
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const sectionPattern: RegExp = new RegExp('^([0-9]+)(?: *[-－~至] *([0-9]+))?节$');
    for (const table of selectAll(doc, '.el-table__body-wrapper table.el-table__body')) {
      const rows: SimpleHtmlElement[] = selectAll(table, 'tbody > tr');
      for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        const tr: SimpleHtmlElement = rows[rowIndex];
        const cells: SimpleHtmlElement[] = elementChildren(tr)
          .filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
        if (cells.length < 8) {
          continue;
        }
        const rowLabel: string = jsoupText(cells[0]).trim();
        const defaults: NodeRange[] = [
          { start: 1, end: 2 }, { start: 3, end: 5 }, { start: 6, end: 7 },
          { start: 8, end: 9 }, { start: 10, end: 12 }, { start: 13, end: 15 }
        ];
        let rowNodes: NodeRange | null = null;
        if (rowLabel.length === 0) {
          rowNodes = rowIndex < defaults.length ? defaults[rowIndex] : null;
        } else {
          rowNodes = scauSectionNodes(sectionPattern, rowLabel);
        }
        for (let day = 1; day <= 7; day++) {
          const cell: SimpleHtmlElement = cells[day];
          for (const block of selectAll(cell, 'div[style]')) {
            if (!regexContains(attr(block, 'style'),
              new RegExp('(?:^|;) *position *: *relative *(?:;|$)', 'i'))) {
              continue;
            }
            const fields: SimpleHtmlElement[] = elementChildren(block)
              .filter((child: SimpleHtmlElement): boolean => child.tag === 'div');
            if (fields.length < 8) {
              continue;
            }
            const name: string = scauRemovePrefix(jsoupText(fields[3]).trim(), '*').trim();
            const teacher: string = jsoupText(fields[4]).trim();
            const timing: string = jsoupText(fields[6]).trim();
            const weekMatch: RegExpExecArray | null =
              regexFirst(timing, new RegExp('[（(]([^）)]+)[）)]'));
            const weekText: string = weekMatch === null ? '' : weekMatch[1];
            const room: string = jsoupText(fields[7]).trim();
            if (name.length === 0 || weekText.length === 0) {
              continue;
            }
            let parity: number = 0;
            if (weekText.indexOf('单') >= 0) {
              parity = 1;
            } else if (weekText.indexOf('双') >= 0) {
              parity = 2;
            }
            const headText: string = scauBefore(scauBefore(timing, '('), '（').trim();
            let nodes: NodeRange | null = scauSectionNodes(sectionPattern, headText);
            if (nodes === null) {
              if (timing.indexOf('节') >= 0) {
                continue;
              }
              if (rowNodes === null) {
                continue;
              }
              nodes = rowNodes;
            }
            for (const run of scauParseWeekRuns(weekText, parity, false)) {
              out.push(createJwCourse(name, day, nodes.start, nodes.end,
                run.first, run.last, run.type, room, teacher));
            }
          }
        }
      }
    }
    return out;
  }

  override confidence(): number {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    let hits: number = 0;
    let hasPrimary: boolean = false;
    for (const table of selectAll(doc, 'table[border=1]')) {
      if (attr(table, 'bordercolor').length === 0) {
        hasPrimary = true;
        break;
      }
    }
    const hasFallback: boolean = selectFirstOf(doc, 'table[border=1][bordercolor=#000000]') !== null;
    if (hasFallback) {
      hits += 3;
    }
    if (hasPrimary) {
      hits += 2;
    }
    if (selectAll(doc, 'table[border=1] td[valign=top]').length > 0) {
      hits += 2;
    }
    let hasSectionCell: boolean = false;
    for (const cell of selectAll(doc, 'table[border=1] td')) {
      if (regexContains(jsoupText(cell), SCAU_RE_SECTION)) {
        hasSectionCell = true;
        break;
      }
    }
    if (hasSectionCell) {
      hits += 2;
    }
    if (this.source.indexOf('<head>') >= 0 && this.source.indexOf('</head>') >= 0) {
      hits++;
    }
    let hasFullwidthColon: boolean = false;
    for (const table of selectAll(doc, 'table[border=1][bordercolor=#000000]')) {
      if (jsoupText(table).indexOf('：') >= 0) {
        hasFullwidthColon = true;
        break;
      }
    }
    if (hasFullwidthColon) {
      hits++;
    }
    if (hits >= 8) {
      return 95;
    }
    if (hits >= 6) {
      return 80;
    }
    if (hits >= 4) {
      return 60;
    }
    if (hits >= 2) {
      return 30;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const features: string[] = [];
    if (selectFirstOf(doc, 'table[border=1][bordercolor=#000000]') !== null) {
      features.push('scau:bordercolor-fallback');
    }
    let hasPrimary: boolean = false;
    for (const table of selectAll(doc, 'table[border=1]')) {
      if (attr(table, 'bordercolor').length === 0) {
        hasPrimary = true;
        break;
      }
    }
    if (hasPrimary) {
      features.push('scau:border-primary');
    }
    if (selectAll(doc, 'td[valign=top]').length > 0) {
      features.push('scau:valign-top-td');
    }
    if (regexContains(this.source, SCAU_RE_SECTION)) {
      features.push('scau:section-regex');
    }
    if (this.source.indexOf('<head>') >= 0 && this.source.indexOf('</head>') >= 0) {
      features.push('scau:head-slice');
    }
    if (this.source.indexOf('：') >= 0) {
      features.push('scau:fullwidth-colon');
    }
    if (regexContains(this.source, SCAU_RE_PARITY_HALF)) {
      features.push('scau:parity-marker');
    }
    if (regexContains(this.source, SCAU_RE_WEEK_SEGMENT)) {
      features.push('scau:week-segment');
    }
    return features;
  }

  override nameForDiag(): string {
    return 'JwScauParser';
  }
}

// ─── 常量与私有辅助 ──────────────────────────────────────────────────────

/** INV-1: 节次 regex (匹配如 `5节)`, `12节)`)。 */
const SCAU_RE_SECTION: RegExp = new RegExp('(\\d+)节\\)');

/** INV-2: 周次片段过滤 (纯数字/逗号/横线)。 */
const SCAU_RE_WEEK_SEGMENT: RegExp = new RegExp('[\\d,\\-]+');

/** INV-9/10: 半角/全角单/双周标注。 */
const SCAU_RE_PARITY_HALF: RegExp = new RegExp('[(（](单|双)[)）]');

/** 取列表第 index 项, 越界返回空串（对应 Kotlin 的 getOrNull()?.orEmpty()）。 */
function scauAt(items: string[], index: number): string {
  if (index < 0 || index >= items.length) {
    return '';
  }
  return items[index];
}

/** Kotlin 的 substringBefore(delimiter)。 */
function scauBefore(text: string, separator: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

/** Kotlin 的 substringBeforeLast(delimiter)。 */
function scauBeforeLast(text: string, separator: string): string {
  const index: number = text.lastIndexOf(separator);
  return index < 0 ? text : text.substring(0, index);
}

/** Kotlin 的 substringAfter(delimiter, missingDelimiterValue)。 */
function scauAfterOr(text: string, separator: string, fallback: string): string {
  const index: number = text.indexOf(separator);
  return index < 0 ? fallback : text.substring(index + separator.length);
}

/** Kotlin 的 substringAfterLast(delimiter)。 */
function scauAfterLast(text: string, separator: string): string {
  const index: number = text.lastIndexOf(separator);
  return index < 0 ? text : text.substring(index + separator.length);
}

/** Kotlin 的 removePrefix(prefix)。 */
function scauRemovePrefix(text: string, prefix: string): string {
  return text.startsWith(prefix) ? text.substring(prefix.length) : text;
}

/**
 * 对应 Android JwScauParser 里的局部函数 sectionNodes()：
 * "1-2节" → (1,2), "3节" → (3,3); 越界返回 null。
 */
function scauSectionNodes(pattern: RegExp, text: string): NodeRange | null {
  const match: RegExpExecArray | null = regexEntire(text, pattern);
  if (match === null) {
    return null;
  }
  const first: number | null = parseIntOrNull(match[1]);
  if (first === null) {
    return null;
  }
  // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
  // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
  const secondText: string = match[2] ?? '';
  const lastText: string = secondText.length > 0 ? secondText : match[1];
  const last: number | null = parseIntOrNull(lastText);
  if (last === null) {
    return null;
  }
  if (first < 1 || first > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
    last < first || last > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
    return null;
  }
  const range: NodeRange = { start: first, end: last };
  return range;
}

/**
 * 对应 Android JwScauParser.parseWeekRuns()。
 * 与 JwParserSupport.weekRuns 语义不同, 所以本地私有实现。
 */
export function scauParseWeekRuns(text: string, parity: number = 0,
                                 globalParity: boolean = false): ScauWeekRun[] {
  const runs: ScauWeekRun[] = [];
  const tokens: string[] = text.split(new RegExp('[,，、;；]'));
  for (const token of tokens) {
    let explicit: number = 0;
    if (token.indexOf('单') >= 0) {
      explicit = 1;
    } else if (token.indexOf('双') >= 0) {
      explicit = 2;
    }
    if (globalParity && parity !== 0 && explicit !== 0 && parity !== explicit) {
      return [];
    }
    let tokenParity: number;
    if (explicit !== 0) {
      tokenParity = explicit;
    } else if (globalParity || tokens.length === 1) {
      tokenParity = parity;
    } else {
      tokenParity = 0;
    }
    const clean: string = token.split('（单）').join('').split('（双）').join('')
      .split('(单)').join('').split('(双)').join('')
      .split('单周').join('').split('双周').join('').split('周').join('');
    const match: RegExpExecArray | null =
      regexEntire(clean, new RegExp('^ *([0-9]+)(?: *[-－—~至] *([0-9]+))? *$'));
    if (match === null) {
      return [];
    }
    const start: number | null = parseIntOrNull(match[1]);
    if (start === null) {
      return [];
    }
    let end: number;
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined (不是空串),
    // 直接取 .length 会抛异常。必须先兜成空串再判断长度。
    const secondText: string = match[2] ?? '';
    if (secondText.length > 0) {
      const parsed: number | null = parseIntOrNull(secondText);
      if (parsed === null) {
        return [];
      }
      end = parsed;
    } else {
      end = start;
    }
    if (start < 1 || start > 366 || end < start || end > 366) {
      return [];
    }
    const weeks: number[] = [];
    for (let week = start; week <= end; week++) {
      if (tokenParity === 0 || week % 2 === tokenParity % 2) {
        weeks.push(week);
      }
    }
    if (weeks.length === 0) {
      continue;
    }
    let first: number = weeks[0];
    let last: number = first;
    for (let index = 1; index < weeks.length; index++) {
      const week: number = weeks[index];
      const gap: number = week - last;
      if (gap !== 1 && !(tokenParity !== 0 && gap === 2)) {
        const run: ScauWeekRun = { first: first, last: last, type: tokenParity };
        runs.push(run);
        first = week;
      }
      last = week;
    }
    const run: ScauWeekRun = { first: first, last: last, type: tokenParity };
    runs.push(run);
  }
  runs.sort((left: ScauWeekRun, right: ScauWeekRun): number => {
    if (left.first !== right.first) {
      return left.first - right.first;
    }
    return left.last - right.last;
  });
  const merged: ScauWeekRun[] = [];
  for (const run of runs) {
    if (merged.length === 0) {
      merged.push(run);
      continue;
    }
    const last: ScauWeekRun = merged[merged.length - 1];
    const step: number = run.type === 0 ? 1 : 2;
    if (last.type === run.type && run.first <= last.last + step) {
      merged[merged.length - 1] = {
        first: last.first,
        last: Math.max(last.last, run.last),
        type: run.type
      };
    } else {
      merged.push(run);
    }
  }
  return merged;
}

/**
 * 对应 Android JwSchoolWeekRanges.kt 的 schoolNodeRanges()。
 *
 * 公共库 JwExplicitScheduleBounds.ets 里的同名函数在 ArkTS 上会对未参与匹配的
 * 可选捕获组取 .length, 而未匹配的捕获组在 ArkTS 里是 undefined, 于是任何
 * 不带区间的节次文本 (例如 "3") 都会抛异常。公共文件本批次不允许修改,
 * 所以这里按 Android 的原始语义写一份等价实现。
 */
function scauNodeRanges(raw: string): NodeRange[] {
  const ranges: NodeRange[] = [];
  for (const rawToken of splitAny(raw, [',', '，'])) {
    const token: string = rawToken.trim();
    const match: RegExpExecArray | null = /^([0-9]+)(?:\s*-\s*([0-9]+))?$/.exec(token);
    if (match === null) {
      return [];
    }
    const first: number | null = parseIntOrNull(match[1]);
    if (first === null) {
      return [];
    }
    // 未参与匹配的可选捕获组在 ArkTS 里是 undefined, 必须兜成空串。
    const secondText: string = match[2] ?? '';
    const lastText: string = secondText.length > 0 ? secondText : match[1];
    const last: number | null = parseIntOrNull(lastText);
    if (last === null) {
      return [];
    }
    if (first < 1 || last < first) {
      return [];
    }
    ranges.push({ start: first, end: last });
  }
  const sorted: NodeRange[] = ranges.sort((left: NodeRange, right: NodeRange): number => {
    if (left.start !== right.start) {
      return left.start - right.start;
    }
    return left.end - right.end;
  });
  const result: NodeRange[] = [];
  for (const range of sorted) {
    const previous: NodeRange | null = result.length > 0 ? result[result.length - 1] : null;
    if (previous !== null && range.start <= previous.end + 1) {
      result[result.length - 1] = { start: previous.start, end: Math.max(previous.end, range.end) };
    } else {
      result.push({ start: range.start, end: range.end });
    }
  }
  return result;
}

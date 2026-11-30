import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, selectAll, selectFirstOf, elementText, elementChildren, parseFloatOrNull
} from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * Port of the Android JwNwpuPostParser.kt.
 *
 * 西北工业大学研究生教务系统 (NWPU Post-graduate) 课表解析器。
 *
 * 协议特点：
 * 1. 一维清单式表格，以 id="sample-table-1" 为主特征锚点；
 * 2. thead/th 列头匹配：院系、课程编号、课程名称、班级名称、主讲教师、学分、班级说明、上课时间；
 * 3. 上课时间字段支持换行，逐行提取：教室 + (周次 + 星期 + 节次)；
 * 4. 周次提取：`第(\d+)-(\d+)周` 或 `第(\d+)周`，包含单周/双周标识；
 * 5. 星期拆分：`星期.+?(?=<|星期|$)`，支持星期一至星期日映射；
 * 6. 时段与节次偏移：上(0), 中(4), 下(6), 晚(10) + 节次序号；连续节次自动合并；
 * 7. 课程之外的校区作息和所选学期名由 JwNwpuPostSourceMetadata 提供，不推断学期起始日期。
 */

/** The section prefix to its node offset. */
const SECTION_BASE: Map<string, number> = new Map<string, number>([
  ['上', 0],
  ['中', 4],
  ['下', 6],
  ['晚', 10]
]);
/** The weekday names in order. */
const DAY_NAMES: string[] = [
  '星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'
];
/** The week range of a time cell. */
const RE_WEEK_RANGE: RegExp = /第(\d+)-(\d+)周/;
/** The single week of a time cell. */
const RE_SINGLE_WEEK: RegExp = /第(\d+)周/;
/** The weekday segment of a time cell. */
const RE_DAY_SEGMENT: RegExp = /星期.+?(?=<|星期|$)/;
/** The node range of a weekday segment. */
const RE_NODE_RANGE: RegExp = /([上中下晚])?(\d+)(?:-(\d+))?节?/;

export class JwNwpuPostParser extends JwParser {

  override nameForDiag(): string {
    return 'JwNwpuPostParser';
  }

  override confidence(): number {
    let score: number = 0;
    if (this.source.indexOf('id="sample-table-1"') >= 0 ||
      this.source.indexOf("id='sample-table-1'") >= 0) {
      score += 70;
    }
    if (this.source.indexOf('上课时间') >= 0 && this.source.indexOf('课程编号') >= 0) {
      score += 20;
    }
    if (this.source.indexOf('主讲教师') >= 0 || this.source.indexOf('班级名称') >= 0) {
      score += 10;
    }
    return Math.min(score, 100);
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.source.indexOf('sample-table-1') >= 0) {
      result.push('id:sample-table-1');
    }
    if (this.source.indexOf('上课时间') >= 0) {
      result.push('col:上课时间');
    }
    if (this.source.indexOf('主讲教师') >= 0) {
      result.push('col:主讲教师');
    }
    return result;
  }

  override generateCourseList(): JwCourse[] {
    return this.parse(this.source);
  }

  parse(html: string): JwCourse[] {
    const result: JwCourseRecord[] = [];
    const doc = parseHtml(html);
    const table = selectFirstOf(doc, '#sample-table-1');
    if (table === null) {
      return result;
    }

    const thHeaders: string[] = [];
    for (const cell of selectAll(selectFirstOf(table, 'thead tr') ?? table, 'th')) {
      thHeaders.push(elementText(cell).trim());
    }
    const trRows: SimpleHtmlElement[] = selectAll(table, 'tbody tr');
    if (trRows.length === 0) {
      return result;
    }

    for (const tr of trRows) {
      const tds: SimpleHtmlElement[] = selectAll(tr, 'td');
      if (tds.length === 0) {
        continue;
      }

      let department: string = '';
      let courseCode: string = '';
      let courseName: string = '';
      let className: string = '';
      let teacher: string = '';
      let credit: number = 0;
      let classNote: string = '';
      let timeRoomRaw: string = '';

      for (let colIdx = 0; colIdx < tds.length; colIdx++) {
        const td: SimpleHtmlElement = tds[colIdx];
        // 显式将 <br> 替换为换行文本节点，避免 text() 规范化吃掉换行
        const tdText: string = this.wholeText(td);
        const thText: string = colIdx < thHeaders.length ? thHeaders[colIdx] : '';

        if (thText.indexOf('院系') >= 0) {
          department = tdText;
        } else if (thText.indexOf('课程编号') >= 0) {
          courseCode = tdText;
        } else if (thText.indexOf('课程名称') >= 0) {
          courseName = tdText;
        } else if (thText.indexOf('班级名称') >= 0) {
          className = tdText;
        } else if (thText.indexOf('主讲教师') >= 0) {
          teacher = tdText;
        } else if (thText.indexOf('学分') >= 0) {
          const parsed: number | null = parseFloatOrNull(tdText);
          credit = parsed === null || parsed < 0 ? 0 : parsed;
        } else if (thText.indexOf('班级说明') >= 0) {
          classNote = tdText;
        } else if (thText.indexOf('上课时间') >= 0) {
          timeRoomRaw = tdText;
        }
      }

      if (courseName.trim().length === 0 || timeRoomRaw.trim().length === 0) {
        continue;
      }

      const combinedName: string = className.trim().length > 0
        ? courseName + '(' + className + ')' : courseName;

      const notes: string[] = [];
      for (const part of [department, courseCode, classNote]) {
        if (part.trim().length > 0) {
          notes.push(part);
        }
      }
      const note: string = notes.join(' ');

      // 每行一个时段地点
      const lines: string[] = [];
      for (const part of timeRoomRaw.split('\n')) {
        const trimmed: string = part.trim();
        if (trimmed.length > 0) {
          lines.push(trimmed);
        }
      }
      for (const line of lines) {
        let room: string = '';
        if (!line.startsWith('(') && line.indexOf('(') >= 0) {
          room = this.before(line, '(').replace(/-/g, ' ').trim();
        } else if (line.indexOf('(') < 0) {
          room = line.replace(/-/g, ' ').trim();
        } else {
          room = '无地点';
        }

        let timeContent: string = line;
        if (line.indexOf('(') >= 0 && line.indexOf(')') >= 0) {
          timeContent = this.after(line, '(');
          const close: number = timeContent.indexOf(')');
          if (close >= 0) {
            timeContent = timeContent.substring(0, close);
          }
        }

        // 周次
        let startWeek: number = 0;
        let endWeek: number = 0;
        const weekRangeMatch: RegExpExecArray | null = RE_WEEK_RANGE.exec(timeContent);
        if (weekRangeMatch !== null) {
          startWeek = parseInt(weekRangeMatch[1], 10);
          endWeek = parseInt(weekRangeMatch[2], 10);
        } else {
          const singleMatch: RegExpExecArray | null = RE_SINGLE_WEEK.exec(timeContent);
          if (singleMatch === null) {
            continue;
          }
          startWeek = parseInt(singleMatch[1], 10);
          endWeek = startWeek;
        }
        if (isNaN(startWeek) || isNaN(endWeek)) {
          continue;
        }
        if (startWeek < 1 || startWeek > 60 || endWeek < startWeek || endWeek > 60) {
          continue;
        }

        let weekType: number = 0;
        if (startWeek !== endWeek) {
          if (timeContent.indexOf('单周') >= 0) {
            weekType = 1;
          } else if (timeContent.indexOf('双周') >= 0) {
            weekType = 2;
          }
        }

        // 星期分段
        const daySegments: string[] = [];
        const dayMatcher: RegExp = new RegExp(RE_DAY_SEGMENT.source, 'g');
        let dayMatch: RegExpExecArray | null = dayMatcher.exec(timeContent);
        while (dayMatch !== null) {
          daySegments.push(dayMatch[0]);
          dayMatch = dayMatcher.exec(timeContent);
        }
        if (daySegments.length === 0 && timeContent.indexOf('星期') >= 0) {
          daySegments.push(timeContent);
        }

        for (const daySeg of daySegments) {
          const dayStr: string = daySeg.substring(0, 3);
          const dayIdx: number = DAY_NAMES.indexOf(dayStr);
          if (dayIdx < 0) {
            continue;
          }
          const day: number = dayIdx + 1;

          // 节次（含范围）：[上中下晚](\d+)(?:-(\d+))?节?
          const nodes: number[] = [];
          const nodeMatcher: RegExp = new RegExp(RE_NODE_RANGE.source, 'g');
          const nodeText: string = this.before(daySeg, '第');
          let nodeMatch: RegExpExecArray | null = nodeMatcher.exec(nodeText);
          while (nodeMatch !== null) {
            const sectionChar: string = nodeMatch[1];
            const startNum: number = parseInt(nodeMatch[2], 10);
            const endText: string = nodeMatch[3].length > 0 ? nodeMatch[3] : nodeMatch[2];
            const endNum: number = parseInt(endText, 10);
            if (isNaN(startNum) || isNaN(endNum)) {
              nodeMatch = nodeMatcher.exec(nodeText);
              continue;
            }
            const base: number = sectionChar.length > 0 && SECTION_BASE.has(sectionChar)
              ? (SECTION_BASE.get(sectionChar) as number) : 0;
            if (startNum < 1 || startNum > 13 || endNum < startNum || endNum > 13 || base + endNum > 13) {
              nodeMatch = nodeMatcher.exec(nodeText);
              continue;
            }
            for (let n = startNum; n <= endNum; n++) {
              nodes.push(base + n);
            }
            nodeMatch = nodeMatcher.exec(nodeText);
          }

          if (nodes.length === 0) {
            continue;
          }

          const orderedNodes: number[] = [];
          for (const node of nodes) {
            if (orderedNodes.indexOf(node) < 0) {
              orderedNodes.push(node);
            }
          }
          orderedNodes.sort((left: number, right: number): number => left - right);

          // 连续节次聚类合并
          let curStart: number = orderedNodes[0];
          let curEnd: number = orderedNodes[0];
          for (let i = 1; i < orderedNodes.length; i++) {
            if (orderedNodes[i] === curEnd + 1) {
              curEnd = orderedNodes[i];
            } else {
              result.push(createCourse(combinedName, room, teacher, day,
                curStart, curEnd, startWeek, endWeek, weekType, '', '', credit, note));
              curStart = orderedNodes[i];
              curEnd = orderedNodes[i];
            }
          }
          result.push(createCourse(combinedName, room, teacher, day,
            curStart, curEnd, startWeek, endWeek, weekType, '', '', credit, note));
        }
      }
    }

    return result;
  }

  /** The cell text with every <br> turned into a newline, keeping the raw text. */
  private wholeText(td: SimpleHtmlElement): string {
    const parts: string[] = [];
    this.appendWholeText(td, parts);
    return parts.join('').trim();
  }

  private appendWholeText(element: SimpleHtmlElement, out: string[]): void {
    for (const child of element.children) {
      if (child.tag === '') {
        out.push(child.textContent);
      } else if (child.tag === 'br') {
        out.push('\n');
      } else {
        this.appendWholeText(child, out);
      }
    }
  }

  /** The text before the first occurrence of the separator. */
  private before(text: string, separator: string): string {
    const index: number = text.indexOf(separator);
    return index < 0 ? text : text.substring(0, index);
  }

  /** The text after the first occurrence of the separator. */
  private after(text: string, separator: string): string {
    const index: number = text.indexOf(separator);
    return index < 0 ? text : text.substring(index + separator.length);
  }
}

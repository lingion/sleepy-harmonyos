import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, schoolNodeRanges, distinctCourses,
  elementChildren, elementText, selectAll, selectFirstOf
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwHustParser.kt.
 *
 * Detail cards bind each time, teacher and classroom to its own course target.
 */
export class JwHustParser extends JwParser {

  override nameForDiag(): string {
    return 'JwHustParser';
  }
  private root: SimpleHtmlElement | null = null;
  private resolved: boolean = false;

  private resolveRoot(): SimpleHtmlElement | null {
    if (this.resolved) {
      return this.root;
    }
    this.resolved = true;
    this.root = selectFirstOf(parseHtml(this.source), '.main-page-block');
    return this.root;
  }

  override generateCourseList(): JwCourse[] {
    const root: SimpleHtmlElement | null = this.resolveRoot();
    if (root === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const block of elementChildren(root)) {
      const paragraphs: SimpleHtmlElement[] = selectAll(block, 'p');
      if (paragraphs.length < 3) {
        continue;
      }
      const name: string = elementText(paragraphs[0]).trim();
      if (name.length === 0) {
        continue;
      }
      const note: string = '开课对象：' + elementText(paragraphs[2]).trim();
      for (const body of selectAll(block, '.search-details-body')) {
        for (const detail of elementChildren(body)) {
          const boxes: SimpleHtmlElement[] = selectAll(detail, '.text-box');
          if (boxes.length < 3) {
            continue;
          }
          const time: string | null = JwHustParser.field(boxes[0], '时间');
          if (time === null) {
            continue;
          }
          const teacher: string | null = JwHustParser.field(boxes[1], '教师');
          if (teacher === null) {
            continue;
          }
          const room: string | null = JwHustParser.field(boxes[2], '教室');
          if (room === null) {
            continue;
          }
          const parts: string[] = time.split(/\s+/);
          if (parts.length !== 3 || !parts[2].endsWith('节')) {
            continue;
          }
          const day: number =
            ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'].indexOf(parts[1]) + 1;
          if (day < 1 || day > 7) {
            continue;
          }
          for (const node of schoolNodeRanges(parts[2].replace(/节$/, ''))) {
            for (const week of schoolWeekRanges(parts[0])) {
              output.push(createCourse(name, room, teacher, day, node.start, node.end,
                week.first, week.last, week.parity, '', '', 0, note));
            }
          }
        }
      }
    }
    return distinctCourses(output);
  }

  /** The labelled value of a text box, or null when the label does not match. */
  private static field(box: SimpleHtmlElement, label: string): string | null {
    const text: string = elementText(box).trim().replace(/：/g, ':');
    if (!text.startsWith(label + ':')) {
      return null;
    }
    return text.substring(text.indexOf(':') + 1).trim();
  }

  override confidence(): number {
    return this.resolveRoot() !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveRoot() !== null ? ['main-page-block/search-details-body'] : [];
  }
}

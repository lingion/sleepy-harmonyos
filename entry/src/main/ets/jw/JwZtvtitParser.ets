import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, schoolWeekRanges,
  closestOf, selectAll, selectFirstOf
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwZtvtitParser.kt.
 *
 * ZTVTIT uses English weekday attributes and an explicit single-period lesson
 * attribute.
 */
export class JwZtvtitParser extends JwParser {

  override nameForDiag(): string {
    return 'JwZtvtitParser';
  }
  private tables: SimpleHtmlElement[] = [];
  private resolved: boolean = false;

  private resolveTables(): SimpleHtmlElement[] {
    if (this.resolved) {
      return this.tables;
    }
    this.resolved = true;
    this.tables = selectAll(parseHtml(this.source), 'table.scheduleTable');
    return this.tables;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const table of this.resolveTables()) {
      for (const info of selectAll(table, '.courseInfo')) {
        const owner: SimpleHtmlElement | null = closestOf(info, '[week]');
        if (owner === null) {
          continue;
        }
        const day: number =
          ['', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'].indexOf(owner.attributes['week'] ?? '');
        const lessonElement: SimpleHtmlElement | null = selectFirstOf(owner, '[lesson]');
        const node: number = lessonElement !== null
          ? parseInt(lessonElement.attributes['lesson'] ?? '', 10) : NaN;
        if (isNaN(node)) {
          continue;
        }
        const parts: string[] = [];
        for (const span of selectAll(info, 'span:not([class])')) {
          parts.push(span.text());
        }
        const name: string = parts.join(' ').trim();
        if (name.length === 0 || day < 1 || day > 7 || node < 1 ||
          node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        const roomElement: SimpleHtmlElement | null = selectFirstOf(info, '.place');
        const room: string = roomElement !== null ? roomElement.text().trim() : '';
        const teacherElement: SimpleHtmlElement | null = selectFirstOf(info, '.teacher');
        const teacher: string = teacherElement !== null ? teacherElement.text().trim() : '';
        const weekElement: SimpleHtmlElement | null = selectFirstOf(info, '.WeekDetail');
        if (weekElement === null) {
          continue;
        }
        for (const week of schoolWeekRanges(weekElement.text())) {
          output.push(createCourse(name, room, teacher, day, node, node,
            week.first, week.last, week.parity));
        }
      }
    }
    return output;
  }

  override confidence(): number {
    return this.resolveTables().length > 0 ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.resolveTables().length > 0 ? ['scheduleTable', 'week-lesson'] : [];
  }
}

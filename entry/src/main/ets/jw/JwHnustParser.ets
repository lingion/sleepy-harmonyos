import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, distinctCourses, schoolWeekRanges } from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { selectAll, elementChildren, splitBr } from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwHnustParser.kt.
 *
 * HNUST timetable cells contain independent course/metadata/teacher/weeks/room
 * blocks. The current protocol does not filter by CSS visibility. Explicit
 * legacy modes remain available: zero selects hidden blocks, one selects
 * visible blocks.
 */
export class JwHnustParser extends JwParser {

  /** 对齐 Android JwParserRegistry.nameForDiag 扩展: "JwHnustParser(oldQzType=N)"。 */
  override nameForDiag(): string {
    return 'JwHnustParser(oldQzType=' + this.oldQzType.toString() + ')';
  }

  private readonly oldQzType: number;

  constructor(source: string, oldQzType: number = -1) {
    super(source);
    this.oldQzType = oldQzType;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const doc: SimpleHtmlElement = parseHtml(this.source);
    const table: SimpleHtmlElement | null = doc.getElementById('kbtable');
    if (table === null) {
      return output;
    }
    for (const row of selectAll(table, 'tr')) {
      const cells: SimpleHtmlElement[] = elementChildren(row)
        .filter((child: SimpleHtmlElement): boolean => child.tag === 'td');
      let day: number = 0;
      for (const cell of cells) {
        day++;
        if (day < 1 || day > 7) {
          continue;
        }
        for (const div of selectAll(cell, 'div[id]')) {
          const id: string = div.attributes['id'] ?? '';
          const head: string = id.split('-')[0];
          const parsed: number = parseInt(head, 10);
          if (isNaN(parsed) || parsed < 1 || parsed > 15) {
            continue;
          }
          if (!new RegExp('^[0-9]+-[^\\s]+$').test(id)) {
            continue;
          }
          let nested: boolean = false;
          for (const inner of selectAll(div, 'div[id]')) {
            if (inner !== div) {
              nested = true;
              break;
            }
          }
          if (nested) {
            continue;
          }
          const style: string = div.attributes['style'] ?? '';
          const hidden: boolean = new RegExp('(?:^|;)\\s*display\\s*:\\s*none\\s*(?:;|$)', 'i').test(style);
          if ((this.oldQzType === 0 && !hidden) || (this.oldQzType === 1 && hidden)) {
            continue;
          }
          const fields: string[] = splitBr(div.html(), true);
          let blockStart: number = 0;
          for (let index = 0; index < fields.length; index++) {
            if (index < blockStart + 2 || index + 1 >= fields.length ||
              fields[index].indexOf('周') < 0) {
              continue;
            }
            const start: number = blockStart;
            // Even an invalid week field ends its own block; never steal its
            // name for the next course.
            blockStart = index + 2;
            const headings: string[] = [];
            for (let scan = start; scan <= index - 2; scan++) {
              if (fields[scan].trim().length > 0) {
                headings.push(fields[scan]);
                break;
              }
            }
            if (headings.length === 0) {
              continue;
            }
            const name: string = headings[0];
            if (name.trim().length === 0) {
              continue;
            }
            const weeks = schoolWeekRanges(fields[index]);
            for (const range of weeks) {
              output.push(createCourse(name, fields[index + 1], fields[index - 1],
                day, parsed * 2 - 1, parsed * 2, range.first, range.last, range.parity,
                '', '', 0, headings.slice(1).join('\n')));
            }
          }
        }
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    try {
      const doc: SimpleHtmlElement = parseHtml(this.source);
      const kbtable: SimpleHtmlElement | null = doc.getElementById('kbtable');
      if (kbtable === null) {
        return 0;
      }
      const hiddenDivs: number = selectAll(doc, '[style]').length;
      const hasIdDiv: boolean = selectAll(doc, 'div[id]').length > 0;
      if (hiddenDivs > 0 && hasIdDiv) {
        return 100;
      }
      if (hiddenDivs > 0) {
        return 80;
      }
      return 60;
    } catch (error) {
      return 0;
    }
  }

  override matchedFeatures(): string[] {
    const features: string[] = [];
    if (this.source.indexOf('kbtable') >= 0) {
      features.push('id=kbtable');
    }
    if (this.source.indexOf('display:none') >= 0 || this.source.indexOf('display: none') >= 0) {
      features.push('div[style=display:none]');
    }
    if (new RegExp('div[^>]+id="[0-9]+-[0-9]+"').test(this.source)) {
      features.push('div id=N-M');
    }
    return features;
  }
}

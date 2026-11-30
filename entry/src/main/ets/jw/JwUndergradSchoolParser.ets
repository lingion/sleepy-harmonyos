import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, explicitScheduleEnd,
  parseIntOrNull, parseFloatOrNull, isBlank, substringBefore, substringAfter, substringAfterLast, removePrefix,
  removeSuffix, regexFirst, regexAll, splitBr, elementText, selectAll, selectFirstOf, attr, NodeRange
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwUndergradSchoolParser.kt.
 *
 * Source of truth: app/src/main/java/com/lingion/sleepy/data/jw/JwUndergradSchoolParser.kt
 */
export class JwUndergradSchoolParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUndergradSchoolParser';
  }
  private readonly protocol: string;

  constructor(source: string, protocol: string) {
    super(source);
    this.protocol = protocol;
  }

  override generateCourseList(): JwCourse[] {
    let parsed: JwCourseRecord[] = [];
    switch (this.protocol) {
      case 'hniu':
        parsed = this.parseHniu();
        break;
      case 'sustech':
        parsed = this.parseSustech();
        break;
      case 'uic':
        parsed = this.parseUic();
        break;
      case 'cityu':
        parsed = this.parseCityu();
        break;
      case 'stu':
        parsed = this.parseStu();
        break;
      case 'nfu':
        parsed = this.parseNfu();
        break;
      default:
        parsed = [];
        break;
    }
    return parsed.filter((course: JwCourseRecord): boolean => {
      return !isBlank(course.name) &&
        course.day >= 1 && course.day <= 7 &&
        course.startNode >= 1 && course.startNode <= EXPLICIT_SCHEDULE_RESOURCE_BOUND &&
        course.endNode >= course.startNode && course.endNode <= EXPLICIT_SCHEDULE_RESOURCE_BOUND &&
        course.startWeek >= 1 && course.startWeek <= 366 &&
        course.endWeek >= course.startWeek && course.endWeek <= 366 &&
        course.type >= 0 && course.type <= 2;
    });
  }

  private document(): SimpleHtmlElement {
    return parseHtml(this.source);
  }

  private lines(element: SimpleHtmlElement): string[] {
    return splitBr(element.html());
  }

  private range(value: string): NodeRange | null {
    const trimmed = value.trim();
    if (!/^[0-9]+(?:\s*-\s*[0-9]+)?$/.test(trimmed)) {
      return null;
    }
    const parts = trimmed.split('-');
    const start = parts.length > 0 ? parseIntOrNull(parts[0].trim()) : null;
    if (start === null) {
      return null;
    }
    const end = parts.length > 0 ? parseIntOrNull(parts[parts.length - 1].trim()) : null;
    if (end === null) {
      return null;
    }
    if (start < 1 || start > 366 || end < start || end > 366) {
      return null;
    }
    return { start: start, end: end };
  }

  private parity(value: string): number {
    if (value.indexOf('单') >= 0) {
      return 1;
    }
    if (value.indexOf('双') >= 0) {
      return 2;
    }
    return 0;
  }

  private parseHniu(): JwCourseRecord[] {
    const table = selectFirstOf(this.document(), '[bordercolordark=#FFFFFF]');
    if (table === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const bodies = selectAll(table, 'tbody');
    if (bodies.length === 0) {
      return output;
    }
    const rows = selectAll(bodies[0], 'tr');
    for (const row of rows) {
      let day = 0;
      for (const cell of selectAll(row, 'td')) {
        if (attr(cell, 'align') === 'center' || attr(cell, 'valign') !== 'top') {
          continue;
        }
        day++;
        const parts = this.lines(cell);
        for (let index = 1; index < parts.length; index++) {
          const scheduling = regexFirst(parts[index], /\[([^]]+)周]\[([^]]+)节]/);
          if (scheduling === null) {
            continue;
          }
          const nodes = this.range(scheduling[2]);
          if (nodes === null) {
            continue;
          }
          const name = substringBefore(parts[index - 1], ' ');
          const teacher = substringBefore(parts[index], ' ');
          let room: string = '';
          if (index + 1 < parts.length && !isBlank(parts[index + 1])) {
            room = parts[index + 1];
          } else {
            room = substringAfterLast(parts[index], ' ');
          }
          for (const week of scheduling[1].split(',')) {
            const weeks = this.range(week);
            if (weeks === null) {
              continue;
            }
            output.push(createCourse(name, room, teacher, day, nodes.start, nodes.end,
              weeks.start, weeks.end, 0, '', '', 0, ''));
          }
        }
      }
    }
    return output;
  }

  private parseSustech(): JwCourseRecord[] {
    const root = this.parseJsonArray(this.source);
    if (root === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (let index = 0; index < root.length; index++) {
      const item = root[index];
      if (item === null || typeof item !== 'object' || Array.isArray(item)) {
        continue;
      }
      const record = item as Record<string, Object>;
      const key = this.optString(record, 'KEY');
      if (key === 'bz') {
        continue;
      }
      const dayMatch = regexFirst(key, /xq(\d+)_jc\d+/);
      if (dayMatch === null) {
        continue;
      }
      const day = parseIntOrNull(dayMatch[1]);
      if (day === null) {
        continue;
      }
      const text = this.optString(record, 'SKSJ');
      const fields: string[] = [];
      for (const match of regexAll(text, /\[(.*?)]/)) {
        fields.push(match[1]);
      }
      if (fields.length !== 5) {
        continue;
      }
      const nodes = this.range(fields[4].replace(/[第节]/g, ''));
      if (nodes === null) {
        continue;
      }
      let note = '';
      if (fields[1].indexOf('-') >= 0) {
        note = substringAfter(fields[1], '-');
      }
      for (const week of fields[2].replace(/周/g, '').split(',')) {
        const weeks = this.range(week.replace(/[单双]/g, ''));
        if (weeks === null) {
          continue;
        }
        output.push(createCourse(substringBefore(text, '[').trim(), fields[3], fields[0], day,
          nodes.start, nodes.end, weeks.start, weeks.end, this.parity(week), '', '', 0, note));
      }
    }
    return output;
  }

  private parseUic(): JwCourseRecord[] {
    const doc = this.document();
    const teachers = new Map<string, string>();
    const teacherTable = selectFirstOf(doc, '.tablestyle-2');
    if (teacherTable !== null) {
      for (const row of selectAll(teacherTable, 'tbody tr')) {
        const cells = selectAll(row, 'td');
        if (cells.length < 4) {
          continue;
        }
        // The Android map key is the course column, the value the teacher column.
        teachers.set(elementText(cells[2]).trim(), elementText(cells[3]).trim());
      }
    }
    const timetable = doc.getElementById('mytimetable');
    if (timetable === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const rows = selectAll(timetable, 'tr');
    for (let node = 0; node < rows.length; node++) {
      if (node === 0) {
        continue;
      }
      const cells = selectAll(rows[node], 'td');
      for (let column = 0; column < cells.length; column++) {
        const cell = cells[column];
        const parts = this.lines(cell);
        if (isBlank(elementText(cell)) || parts.length < 2) {
          continue;
        }
        const teacher = teachers.get(parts[0]) ?? '';
        output.push(createCourse(parts[0], parts[1], teacher, column + 1, node, node, 1, 20,
          0, '', '', 0, ''));
      }
    }
    return output;
  }

  private parseCityu(): JwCourseRecord[] {
    const table = selectFirstOf(this.document(), '.ctt-matrix');
    if (table === null) {
      return [];
    }
    const rows = selectAll(table, 'tr');
    const occupied: number[] = [0, 0, 0, 0, 0, 0, 0];
    const output: JwCourseRecord[] = [];
    for (let node = 0; node < rows.length; node++) {
      if (node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      let column = 0;
      for (const cell of selectAll(rows[node], 'td')) {
        if (cell.className.toLowerCase() === 'ctt-matrix-td-time') {
          continue;
        }
        while (column < occupied.length && occupied[column] >= node) {
          column++;
        }
        if (column >= occupied.length) {
          break;
        }
        const spanValue = parseIntOrNull(attr(cell, 'rowspan'));
        const span = spanValue === null ? 1 : Math.max(spanValue, 1);
        const last = explicitScheduleEnd(node, span);
        // An oversized span still occupies its column throughout the supported rows.
        occupied[column] = last === null ? EXPLICIT_SCHEDULE_RESOURCE_BOUND : last;
        if (last === null) {
          column++;
          continue;
        }
        const parts = this.lines(cell);
        if (!isBlank(elementText(cell)) && parts.length >= 3) {
          output.push(createCourse(parts[1], parts[2], '', column + 1, node, last, 1, 20,
            0, '', '', 0, ''));
          column++;
        }
      }
    }
    return output;
  }

  private parseStu(): JwCourseRecord[] {
    for (const fragment of this.source.split(/<head>|<\/head>/)) {
      const output: JwCourseRecord[] = [];
      const doc = parseHtml(fragment);
      const grid = doc.getElementById('DataGrid1');
      if (grid !== null) {
        for (const row of selectAll(grid, 'tr')) {
          const className = row.className;
          if (className === 'DGHeaderStyle' || className === 'DGFooterStyle') {
            continue;
          }
          const cells = selectAll(row, 'td');
          if (cells.length < 7) {
            continue;
          }
          const weeks = this.range(elementText(cells[5]));
          if (weeks === null) {
            continue;
          }
          for (let column = 6; column < cells.length; column++) {
            const raw = elementText(cells[column]).trim();
            const nodes = raw.replace(/单/g, '').replace(/双/g, '');
            if (nodes.length === 0 || (raw.indexOf('单') >= 0 && raw.indexOf('双') >= 0)) {
              continue;
            }
            const advertised = this.parseStuNodes(nodes);
            if (advertised === null) {
              continue;
            }
            const runs = this.mergeRuns(advertised);
            const creditValue = parseFloatOrNull(elementText(cells[2]).trim());
            let credit = 0;
            if (creditValue !== null && isFinite(creditValue) && creditValue >= 0) {
              credit = creditValue;
            }
            for (const section of runs) {
              output.push(createCourse(
                substringAfter(elementText(cells[1]), ']').trim(),
                elementText(cells[4]).trim(),
                elementText(cells[3]).trim(),
                column === 6 ? 7 : column - 6,
                section.start, section.end,
                weeks.start, weeks.end,
                this.parity(raw),
                '', '', credit, ''));
            }
          }
        }
      }
      if (output.length > 0) {
        return output;
      }
    }
    return [];
  }

  /**
   * The single character node encoding used by the STU grid.
   * Kotlin: `if (value.isLetter()) value - '6' else value - '0'`.
   */
  private stuNode(value: string): number {
    const code = value.charCodeAt(0);
    if (value >= 'A' && value <= 'Z') {
      return code - '6'.charCodeAt(0);
    }
    return code - '0'.charCodeAt(0);
  }

  private parseStuNodes(nodes: string): number[] | null {
    if (nodes.indexOf('-') >= 0) {
      if (!/^[0-9A-Z]-[0-9A-Z]$/.test(nodes)) {
        return null;
      }
      const start = this.stuNode(nodes.substring(0, 1));
      const end = this.stuNode(nodes.substring(nodes.length - 1, nodes.length));
      if (start < 1 || start > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
        end < start || end > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        return null;
      }
      const result: number[] = [];
      for (let value = start; value <= end; value++) {
        result.push(value);
      }
      return result;
    }
    if (!/^[0-9A-Z]+$/.test(nodes)) {
      return null;
    }
    const result: number[] = [];
    for (let index = 0; index < nodes.length; index++) {
      result.push(this.stuNode(nodes.substring(index, index + 1)));
    }
    for (const value of result) {
      if (value < 1 || value > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        return null;
      }
    }
    return result;
  }

  private mergeRuns(values: number[]): NodeRange[] {
    const distinct: number[] = [];
    for (const value of values) {
      if (distinct.indexOf(value) < 0) {
        distinct.push(value);
      }
    }
    distinct.sort((left: number, right: number): number => left - right);
    const runs: NodeRange[] = [];
    for (const section of distinct) {
      if (runs.length > 0) {
        const last = runs[runs.length - 1];
        if (section === last.end + 1) {
          runs[runs.length - 1] = { start: last.start, end: section };
          continue;
        }
      }
      runs.push({ start: section, end: section });
    }
    return runs;
  }

  private parseNfu(): JwCourseRecord[] {
    const output: JwCourseRecord[] = [];
    for (const row of selectAll(this.document(), 'tr.ui-widget-content')) {
      const spans = selectAll(row, 'span');
      if (spans.length < 10) {
        continue;
      }
      for (let column = 3; column <= 9; column++) {
        for (const raw of elementText(spans[column]).replace(/\/ /g, '/').split('/')) {
          const parts = raw.replace(/ 单周/g, '').replace(/ 双周/g, '').split(' ');
          if (parts.length < 3 || parts.length > 4 ||
            (raw.indexOf('单') >= 0 && raw.indexOf('双') >= 0)) {
            continue;
          }
          const weeks = this.range(removeSuffix(removePrefix(parts[0], '第'), '周'));
          if (weeks === null) {
            continue;
          }
          const nodes = this.range(removeSuffix(removePrefix(parts[1], '第'), '节'));
          if (nodes === null) {
            continue;
          }
          const room = parts.length > 3 ? parts[3] : '';
          output.push(createCourse(elementText(spans[0]), room, parts[2], column - 2,
            nodes.start, nodes.end, weeks.start, weeks.end, this.parity(raw), '', '', 0, ''));
        }
      }
    }
    return output;
  }

  /** JSONObject.optString semantics: missing becomes empty, other scalars are coerced. */
  private optString(record: Record<string, Object>, key: string): string {
    const value = record[key];
    if (value === undefined || value === null) {
      return '';
    }
    if (typeof value === 'string') {
      return value;
    }
    return String(value);
  }

  /** JSONArray(source) with the "must be an array" contract of org.json. */
  private parseJsonArray(source: string): Object[] | null {
    const trimmed = source.trim();
    if (!trimmed.startsWith('[')) {
      return null;
    }
    try {
      const parsed = JSON.parse(trimmed) as Object[];
      if (!Array.isArray(parsed)) {
        return null;
      }
      return parsed;
    } catch (error) {
      console.error('JwUndergradSchoolParser: JSON array parse failed', error);
      return null;
    }
  }
}

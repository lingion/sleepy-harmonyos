import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, explicitSchedulePair,
  distinctCourses, elementChildren, elementText, selectAll, selectFirstOf, regexEntire, regexFirst,
  regexAll, NodeRange, closestTable
} from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwOldQzSuperParser.kt.
 *
 * Structural old-QZ variants.
 */
const WEEK_NODE_PATTERN: RegExp = /^(.+?)周\[([0-9]+(?:[-~][0-9]+)?)节]$/;
const RANGE_PATTERN: RegExp = /^([0-9]+)(?:[-~]([0-9]+))?$/;
const WEEKDAY_PATTERN: RegExp = /^(?:星期|周)([一二三四五六日天])$/;
const FIXED_ID_PATTERN: RegExp = /^([1-5])-([1-7])-2$/;
const HIDDEN_STYLE_PATTERN: RegExp = /(?:^|;)\s*display\s*:\s*none\s*(?:!important)?\s*(?:;|$)/i;

/** The declared old-QZ layout forms. */
export interface OldQzForm {
  JLICT: number;
  CCUT: number;
  CCSU: number;
  BASE: number;
}

export class JwOldQzSuperParser extends JwParser {

  override nameForDiag(): string {
    return 'JwOldQzSuperParser';
  }
  /** The declared layout forms, mirroring the Android nested enum. */
  static readonly Form: OldQzForm = { JLICT: 0, CCUT: 1, CCSU: 2, BASE: 3 };

  private document: SimpleHtmlElement | null = null;
  private declaredForm: number | null;

  constructor(source: string, declaredForm: number | null = null) {
    super(source);
    this.declaredForm = declaredForm;
  }

  private doc(): SimpleHtmlElement {
    if (this.document === null) {
      this.document = parseHtml(this.source);
    }
    return this.document;
  }

  override generateCourseList(): JwCourse[] {
    if (this.declaredForm !== null) {
      return this.parseForm(this.declaredForm);
    }
    // DEX order: JLICT, CCUT, CCSU, then explicit week-and-section records.
    // Alternate representations are fallback choices, never additive tables.
    const forms: number[] = [JwOldQzSuperParser.Form.JLICT, JwOldQzSuperParser.Form.CCUT, JwOldQzSuperParser.Form.CCSU, JwOldQzSuperParser.Form.BASE];
    for (const form of forms) {
      const courses: JwCourseRecord[] = this.parseForm(form);
      if (courses.length > 0) {
        return courses;
      }
    }
    return [];
  }

  private parseForm(form: number): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const document: SimpleHtmlElement = this.doc();
    // Fixed cell ids explicitly encode section group and weekday (CCSU shape).
    if (form === JwOldQzSuperParser.Form.CCSU) {
      for (const cell of selectAll(document, '[id]')) {
        if (!FIXED_ID_PATTERN.test(cell.id)) {
          continue;
        }
        const id: RegExpExecArray | null = regexEntire(cell.id, FIXED_ID_PATTERN);
        if (id === null) {
          continue;
        }
        if (hidden(cell)) {
          continue;
        }
        const f: string[] = fields(cell);
        const group: number = parseInt(id[1], 10);
        for (let i = 0; i < f.length; i += 5) {
          if (i + 4 >= f.length) {
            continue;
          }
          this.add(result, f[i], f[i + 2], f[i + 4], parseInt(id[2], 10),
            group * 2 - 1, group * 2, f[i + 3]);
        }
      }
    }
    // JLICT: the link title's seven fields; the row index is a documented two-section group.
    if (form === JwOldQzSuperParser.Form.JLICT) {
      const container: SimpleHtmlElement | null = document.getElementById('kb');
      const table: SimpleHtmlElement | null = container !== null
        ? selectFirstOf(container, 'table') : null;
      if (table !== null) {
        const rows: SimpleHtmlElement[] = selectAll(table, 'tr').filter(
          (row: SimpleHtmlElement): boolean => closestTable(row) === table);
        for (let index = 1; index < rows.length; index++) {
          const cells: SimpleHtmlElement[] = elementChildren(rows[index]).filter(
            (cell: SimpleHtmlElement): boolean => cell.tag === 'td' || cell.tag === 'th');
          let spanned: boolean = false;
          for (const cell of cells) {
            for (const attribute of ['rowspan', 'colspan']) {
              const value: string = cell.attributes[attribute] ?? '';
              if (value.length > 0 && value !== '1') {
                spanned = true;
                break;
              }
            }
          }
          if (spanned) {
            continue;
          }
          const nodes: NodeRange | null = explicitSchedulePair(index);
          if (nodes === null) {
            continue;
          }
          for (let day = 1; day <= 7; day++) {
            const cell: SimpleHtmlElement | undefined = cells[day];
            if (cell === undefined) {
              continue;
            }
            for (const link of selectAll(cell, 'a[title]')) {
              if (hidden(link)) {
                continue;
              }
              const f: string[] = [];
              for (const piece of (link.attributes['title'] ?? '').split(/\r?\n/)) {
                f.push(piece.split('：').length > 1 ? piece.substring(piece.indexOf('：') + 1).trim() : '');
              }
              if (f.length >= 7) {
                this.add(result, f[2], f[3], f[6], day, nodes.start, nodes.end, jlictWeeks(f[5]));
              }
            }
          }
        }
      }
    }
    if (form === JwOldQzSuperParser.Form.CCUT || form === JwOldQzSuperParser.Form.BASE) {
      const table: SimpleHtmlElement | null = document.getElementById('kbtable');
      if (table !== null) {
        const rows: SimpleHtmlElement[] = selectAll(table, 'tr').filter(
          (row: SimpleHtmlElement): boolean => closestTable(row) === table);
        let header: SimpleHtmlElement | null = null;
        for (const row of rows) {
          for (const child of row.children) {
            if (WEEKDAY_PATTERN.test(elementText(child).trim())) {
              header = row;
              break;
            }
          }
          if (header !== null) {
            break;
          }
        }
        const days: number[] | null = header !== null
          ? header.children.map((child: SimpleHtmlElement): number => {
            const match: RegExpExecArray | null = regexEntire(elementText(child).trim(), WEEKDAY_PATTERN);
            if (match === null) {
              return 0;
            }
            const index: number = '一二三四五六日天'.indexOf(match[1]);
            return index >= 6 ? 7 : index + 1;
          })
          : null;
        for (const row of rows) {
          if (row === header) {
            continue;
          }
          const cells: SimpleHtmlElement[] = elementChildren(row).filter(
            (cell: SimpleHtmlElement): boolean => cell.tag === 'td' || cell.tag === 'th');
          let spanned: boolean = false;
          for (const cell of cells) {
            for (const attribute of ['rowspan', 'colspan']) {
              const value: string = cell.attributes[attribute] ?? '';
              if (value.length > 0 && value !== '1') {
                spanned = true;
                break;
              }
            }
          }
          if (spanned) {
            continue;
          }
          if (days !== null && cells.length > days.length) {
            continue;
          }
          for (let column = 0; column < cells.length; column++) {
            let day: number;
            if (days !== null) {
              const mapped: number = days[column];
              if (mapped === 0) {
                continue;
              }
              day = mapped;
            } else {
              day = column;
            }
            if (day < 1 || day > 7) {
              continue;
            }
            for (const block of blocks(cells[column])) {
              if (hidden(block)) {
                continue;
              }
              const f: string[] = fields(block);
              let recordStart: number = 0;
              let previousName: string = '';
              for (let i = 0; i < f.length; i++) {
                const m: RegExpExecArray | null = regexEntire(f[i], WEEK_NODE_PATTERN);
                if (form === JwOldQzSuperParser.Form.BASE && m !== null && i >= 2 && i + 1 < f.length) {
                  const raw: string = m[2];
                  const nodes: NodeRange | null = raw.length === 4 && /^[0-9]{4}$/.test(raw)
                    ? bounds(raw.substring(0, 2) + '-' + raw.substring(2))
                    : bounds(raw);
                  const name: string = i - recordStart >= 2 ? f[recordStart] : previousName;
                  if (nodes !== null) {
                    this.add(result, name, f[i - 1], f[i + 1], day, nodes.start, nodes.end, m[1]);
                  }
                  previousName = name;
                  recordStart = i + 2;
                } else if (form === JwOldQzSuperParser.Form.CCUT && m === null && f[i].endsWith('周') &&
                  i >= 3 && i + 1 < f.length) {
                  // CCUT: the group-day id establishes the nodes; never infer them from text order.
                  const id: RegExpExecArray | null =
                    /^([0-9]+)-([1-7])(?:-\d+)?$/.exec(block.id);
                  if (id === null) {
                    continue;
                  }
                  if (parseInt(id[2], 10) !== day) {
                    continue;
                  }
                  const group: number = parseInt(id[1], 10);
                  if (isNaN(group)) {
                    continue;
                  }
                  const nodes: NodeRange | null = explicitSchedulePair(group);
                  if (nodes === null) {
                    continue;
                  }
                  this.add(result, f[i - 3], f[i - 1], f[i + 1], day, nodes.start, nodes.end, f[i]);
                  recordStart = i + 2;
                }
              }
            }
          }
        }
      }
    }
    return distinctCourses(result);
  }

  private add(result: JwCourseRecord[], name: string, teacher: string, room: string, day: number,
    first: number, last: number, weekText: string): void {
    if (name.trim().length === 0 || day < 1 || day > 7 || first < 1 ||
      first > EXPLICIT_SCHEDULE_RESOURCE_BOUND || last < first || last > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
      return;
    }
    for (const week of weeks(weekText)) {
      result.push(createCourse(name, room, teacher.replace(/[()\[\]]/g, '').trim(), day,
        first, last, week.first, week.last, week.parity));
    }
  }

  override confidence(): number {
    if (this.generateCourseList().length > 0) {
      return 100;
    }
    return this.doc().getElementById('kbtable') !== null ? 50 : 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.doc().getElementById('kbtable') !== null) {
      result.push('id=kbtable');
    }
    if (this.doc().getElementById('kb') !== null) {
      result.push('old-qz:title-table');
    }
    for (const element of selectAll(this.doc(), '[id]')) {
      if (FIXED_ID_PATTERN.test(element.id)) {
        result.push('old-qz:fixed-cell-id');
        break;
      }
    }
    return result;
  }
}

/** The inclusive bounds of a numeric range. */
function bounds(text: string): NodeRange | null {
  const match: RegExpExecArray | null = regexEntire(text, RANGE_PATTERN);
  if (match === null) {
    return null;
  }
  const start: number = parseInt(match[1], 10);
  if (isNaN(start)) {
    return null;
  }
  const end: number = match[2].length > 0 ? parseInt(match[2], 10) : start;
  if (isNaN(end)) {
    return null;
  }
  if (start < 1 || start > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
    end < start || end > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
    return null;
  }
  const range: NodeRange = { start: start, end: end };
  return range;
}

/** The week ranges of an old-QZ week text. */
function weeks(text: string): OldQzWeek[] {
  const clean: string = text.trim().replace(/^[()\[\]（）]/g, '').replace(/[()\[\]（）]$/g, '')
    .replace(/周/g, '').replace(/ /g, '');
  const tokens: string[] = clean.split(/[,，]/);
  const result: OldQzWeek[] = [];
  for (const token of tokens) {
    let type: number = 0;
    let body: string = token;
    if (body.endsWith('单')) {
      type = 1;
      body = body.substring(0, body.length - 1);
    } else if (body.endsWith('双')) {
      type = 2;
      body = body.substring(0, body.length - 1);
    }
    const b: NodeRange | null = bounds(body);
    if (b === null) {
      return [];
    }
    result.push({ first: b.start, last: b.end, parity: type });
  }
  return result;
}

/** The text fields of a block, split on the line break. */
function fields(block: SimpleHtmlElement): string[] {
  const result: string[] = [];
  for (const raw of block.html().split(/<br\s*\/?>/i)) {
    result.push(parseHtml(raw).text().trim());
  }
  return result;
}

/** Whether the block or one of its ancestors is hidden. */
function hidden(block: SimpleHtmlElement): boolean {
  if (HIDDEN_STYLE_PATTERN.test(block.attributes['style'] ?? '') || block.attributes['hidden'] !== undefined) {
    return true;
  }
  let current: SimpleHtmlElement | null = block.parent;
  while (current !== null) {
    if (HIDDEN_STYLE_PATTERN.test(current.attributes['style'] ?? '') ||
      current.attributes['hidden'] !== undefined) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

/** The course blocks of a cell. */
function blocks(cell: SimpleHtmlElement): SimpleHtmlElement[] {
  const result: SimpleHtmlElement[] = [];
  for (const div of selectAll(cell, 'div')) {
    let nested: boolean = false;
    for (const child of selectAll(div, 'div')) {
      if (child !== div) {
        nested = true;
        break;
      }
    }
    if (!nested) {
      result.push(div);
    }
  }
  if (result.length === 0) {
    result.push(cell);
  }
  return result;
}

/** The JLICT week text, where a single trailing marker qualifies the whole field. */
function jlictWeeks(text: string): string {
  const clean: string = text.replace(/周/g, '').replace(/ /g, '');
  const global: RegExpExecArray | null = /^([0-9,，~\-]+)(单|双)$/.exec(clean);
  if (global === null) {
    return text;
  }
  const parts: string[] = [];
  for (const token of global[1].split(/[,，]/)) {
    parts.push(token + global[2]);
  }
  return parts.join(',');
}

/** One old-QZ week range. */
interface OldQzWeek {
  first: number;
  last: number;
  parity: number;
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import {
  JwScriptSource, ScriptAssignment, JS_IDENTIFIER_PATH, JS_IDENTIFIER, parseJsonArray, asJsonObject,
  asJsonArray
} from './JwParserSupport';

/**
 * Port of the Android JwClassicEamsParser.kt.
 *
 * Classic Kingosoft / Tree-Grid EAMS pages carry the timetable inside an
 * inline JS block; the HTML table is an empty shell.
 *
 * The week bitmap is a 0/1 string whose index 0 is a placeholder and whose
 * index i is week i.
 */
const TASK_PATTERN: RegExp = /new\s+TaskActivity\s*\(/;
const MARSHAL_PATTERN: RegExp = new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*\\.\\s*marshalTable\\s*\\(');
const NEW_ACTIVITY_PATTERN: RegExp = /newActivity\s*\(/;
const ADD_ACTIVITY_BY_TIME_PATTERN: RegExp = /addActivityByTime\s*\(/;

/** One TaskActivity record, before the index and bitmap are expanded. */
interface EamsTask {
  teacher: string;
  name: string;
  room: string;
  weeks: number[];
  blockStart: number;
  nameExpr: string | null;
}

/** One TaskActivity block with its index pairs. */
interface EamsBlock {
  task: EamsTask;
  indices: number[][];
}

/** One decoded activity of the classic EAMS page. */
export interface EamsActivity {
  name: string;
  teacher: string;
  room: string;
  weeks: number[];
  indices: number[][];
}

export class JwClassicEamsParser extends JwParser {

  override nameForDiag(): string {
    return 'JwClassicEamsParser';
  }
  private script: JwScriptSource | null = null;

  private scriptSource(): JwScriptSource {
    if (this.script === null) {
      this.script = new JwScriptSource(this.source);
    }
    return this.script;
  }

  /** The bitmap transform applied before the week list is read. */
  protected transformWeekBitmap(bitmap: string): string {
    return bitmap;
  }

  override generateCourseList(): JwCourse[] {
    const script: JwScriptSource = this.scriptSource();
    if (script.matches(TASK_PATTERN).length === 0 &&
      script.matches(NEW_ACTIVITY_PATTERN).length > 0 &&
      script.matches(ADD_ACTIVITY_BY_TIME_PATTERN).length > 0) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const activity of this.decodedActivities()) {
      // (day, startNode, endNode) contiguous merge plus a per-week expansion.
      for (const span of this.mergeConsecutiveNodes(activity.indices)) {
        for (const week of activity.weeks) {
          output.push(createCourse(activity.name, activity.room, activity.teacher,
            span[0], span[1], span[2], week, week, 0));
        }
      }
    }
    return output;
  }

  /** The decoded activities of the page, without expanding the bitmap. */
  protected decodedActivities(): EamsActivity[] {
    return this.decodedActivitiesWith(0);
  }

  /**
   * The decoded activities of the page, falling back to the caller's stride
   * when the page itself declares none (Android decodedActivities(default)).
   */
  protected decodedActivitiesWith(defaultUnitCount: number): EamsActivity[] {
    const declared: number | null = this.unitCountFromPage();
    const count: number = declared === null ? defaultUnitCount : declared;
    if (count <= 0) {
      return [];
    }
    const result: EamsActivity[] = [];
    for (const block of this.blocks(count)) {
      const task: EamsTask = block.task;
      const indices: number[][] = block.indices;
      const name: string = this.resolveCourseName(task);
      if (task.teacher === '-1' || task.room === '停课' || name.trim().length === 0) {
        continue;
      }
      const activity: EamsActivity = {
        name: name,
        teacher: task.teacher,
        room: task.room,
        weeks: task.weeks,
        indices: indices
      };
      result.push(activity);
    }
    return result;
  }

  /** Resolve the stride actually referenced by coordinate arithmetic. */
  private unitCountFromPage(): number | null {
    const script: JwScriptSource = this.scriptSource();
    const referenced: string[] = [];
    const pattern: RegExp = new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*=\\s*\\d+\\s*\\*\\s*(' +
      JS_IDENTIFIER_PATH + ')\\s*\\+');
    for (const match of script.matches(pattern)) {
      const value: string = match[2].replace(/\s+/g, '');
      if (referenced.indexOf(value) < 0) {
        referenced.push(value);
      }
    }
    const counts: number[] = [];
    for (const assignment of script.assignments) {
      if (referenced.indexOf(assignment.target.replace(/\s+/g, '')) < 0 || assignment.operator !== '=') {
        continue;
      }
      const parsed: number = parseInt(assignment.expression, 10);
      if (!isNaN(parsed) && parsed > 0 && counts.indexOf(parsed) < 0) {
        counts.push(parsed);
      }
    }
    if (counts.length === 1) {
      return counts[0];
    }
    // The legacy linear-index form has no arithmetic reference to its stride.
    for (let index = script.assignments.length - 1; index >= 0; index--) {
      const assignment: ScriptAssignment = script.assignments[index];
      if (assignment.target === 'unitCount') {
        const parsed: number = parseInt(assignment.expression, 10);
        return isNaN(parsed) ? null : parsed;
      }
    }
    return null;
  }

  private blocks(unitCount: number): EamsBlock[] {
    const script: JwScriptSource = this.scriptSource();
    const result: EamsBlock[] = [];
    const matches: RegExpExecArray[] = script.matches(TASK_PATTERN);
    for (let index = 0; index < matches.length; index++) {
      const match: RegExpExecArray = matches[index];
      const argStart: number = match.index + match[0].length - 1;
      const args: string[] | null = script.arguments(argStart);
      if (args === null || args.length < 7) {
        continue;
      }
      const closingParen: number = argStart + 1;
      const nameArgRaw: string = args[1].trim();
      let teacher: string;
      if (nameArgRaw.startsWith('"') || nameArgRaw.startsWith("'")) {
        teacher = this.unquote(nameArgRaw);
      } else if (/\.join\s*\(/.test(nameArgRaw)) {
        teacher = this.resolveTeachers(nameArgRaw, match.index);
      } else {
        teacher = this.unquote(nameArgRaw);
      }
      const nameArg: string = args[3];
      const room: string = this.unquote(args[5]);
      const bitmap: string = this.transformWeekBitmap(this.unquote(args[6]));
      const weeks: number[] = this.bitmapToWeeks(bitmap);
      if (weeks.length === 0) {
        continue;
      }
      const task: EamsTask = {
        teacher: teacher.trim(),
        name: this.isQuoted(nameArg) ? this.unquote(nameArg) : '',
        room: room.trim(),
        weeks: weeks,
        blockStart: match.index,
        nameExpr: this.isQuoted(nameArg) ? null : nameArg.trim()
      };
      // The index segment runs from the TaskActivity call to the next block or
      // the actual closing call.
      const nextTask: number = index + 1 < matches.length ? matches[index + 1].index : script.text.length;
      const receivers: string[] = [];
      const receiverPattern: RegExp = new RegExp('(' + JS_IDENTIFIER_PATH + ')\\s*\\.\\s*activities\\s*\\[');
      for (const receiverMatch of script.matches(receiverPattern)) {
        if (receiverMatch.index <= closingParen || receiverMatch.index >= nextTask) {
          continue;
        }
        const value: string = receiverMatch[1].replace(/\s+/g, '');
        if (receivers.indexOf(value) < 0) {
          receivers.push(value);
        }
      }
      let marshalEnd: number = -1;
      for (const marshalMatch of script.matches(MARSHAL_PATTERN)) {
        if (marshalMatch.index <= closingParen || marshalMatch.index >= nextTask) {
          continue;
        }
        if (receivers.length > 0 &&
          receivers.indexOf(marshalMatch[1].replace(/\s+/g, '')) < 0) {
          continue;
        }
        marshalEnd = marshalMatch.index;
        break;
      }
      const blockEnd: number = Math.min(nextTask, marshalEnd >= 0 ? marshalEnd : nextTask);
      const tail: string = script.code.substring(closingParen + 1, blockEnd);
      const referencedIndices: string[] = [];
      const indexPattern: RegExp = new RegExp('\\.activities\\s*\\[\\s*(' + JS_IDENTIFIER_PATH + ')\\s*]');
      let indexMatch: RegExpExecArray | null = indexPattern.exec(tail);
      while (indexMatch !== null) {
        const value: string = indexMatch[1];
        if (referencedIndices.indexOf(value) < 0) {
          referencedIndices.push(value);
        }
        indexMatch = indexPattern.exec(tail);
      }
      const indexPairs: number[][] = [];
      const formula: RegExp = /^(\d+)\s*\*\s*([A-Za-z0-9_$.]+|\d+)\s*\+\s*(\d+)$/;
      for (const assignment of script.assignments) {
        if (assignment.start <= closingParen || assignment.start >= blockEnd) {
          continue;
        }
        if (referencedIndices.length > 0 &&
          referencedIndices.indexOf(assignment.target.replace(/\s+/g, '')) < 0) {
          continue;
        }
        const coordinate: RegExpExecArray | null = formula.exec(assignment.expression);
        if (coordinate !== null) {
          const day: number = parseInt(coordinate[1], 10);
          if (isNaN(day)) {
            continue;
          }
          const multiplier: string = coordinate[2];
          const node: number = parseInt(coordinate[3], 10);
          if (isNaN(node)) {
            continue;
          }
          let declaration: ScriptAssignment | undefined = undefined;
          for (const candidate of script.assignments) {
            if (candidate.target === multiplier && candidate.start < assignment.start) {
              declaration = candidate;
            }
          }
          let stride: number;
          const literal: number = parseInt(multiplier, 10);
          if (!isNaN(literal)) {
            stride = literal;
          } else if (declaration === undefined) {
            stride = unitCount;
          } else {
            const parsed: number = parseInt(declaration.expression, 10);
            if (isNaN(parsed)) {
              continue;
            }
            stride = parsed;
          }
          if (stride <= 0) {
            continue;
          }
          if (isNaN(literal) && (day < 0 || day > 6 || node < 0 || node >= stride)) {
            continue;
          }
          const linear: number = day * stride + node;
          if (linear < 0 || linear >= 7 * unitCount) {
            continue;
          }
          indexPairs.push([Math.floor(linear / unitCount), linear % unitCount]);
        } else {
          if (referencedIndices.length === 0 && assignment.target !== 'index') {
            continue;
          }
          const linear: number = parseInt(assignment.expression, 10);
          if (isNaN(linear)) {
            continue;
          }
          if (linear < 0 || linear >= 7 * unitCount) {
            continue;
          }
          indexPairs.push([Math.floor(linear / unitCount), linear % unitCount]);
        }
      }
      if (indexPairs.length > 0) {
        const block: EamsBlock = { task: task, indices: indexPairs };
        result.push(block);
      }
    }
    return result;
  }

  /** Follow the joined binding and its actual name projection. */
  private resolveTeachers(expression: string, before: number): string {
    const script: JwScriptSource = this.scriptSource();
    const names = (raw: string, objects: boolean): string | null => {
      let rows: Object[];
      try {
        rows = parseJsonArray(raw);
      } catch (error) {
        return null;
      }
      if (rows.length === 0) {
        return null;
      }
      const values: string[] = [];
      for (let index = 0; index < rows.length; index++) {
        let value: Object | null = rows[index];
        if (objects) {
          const record: Record<string, Object> | null = asJsonObject(rows[index]);
          if (record === null) {
            return null;
          }
          value = record['name'] ?? null;
        }
        if (typeof value !== 'string') {
          return null;
        }
        values.push((value as string).trim());
      }
      const kept: string[] = [];
      for (const value of values) {
        if (value.length > 0) {
          kept.push(value);
        }
      }
      return kept.join('/');
    };
    const value = (target: string): string | undefined => {
      let found: string | undefined = undefined;
      for (const assignment of script.assignments) {
        if (assignment.target === target && assignment.start < before) {
          found = assignment.expression;
        }
      }
      return found;
    };
    const joinedMatch: RegExpExecArray | null =
      new RegExp('^(' + JS_IDENTIFIER_PATH + ')\\s*\\.\\s*join\\s*\\(').exec(expression);
    if (joinedMatch !== null) {
      const joined: string = joinedMatch[1];
      const raw: string | undefined = value(joined);
      if (raw !== undefined) {
        const resolved: string | null = names(raw, false);
        if (resolved !== null) {
          return resolved;
        }
      }
      const pushPattern: RegExp = new RegExp(joined.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') +
        '\\s*\\.\\s*push\\s*\\(\\s*(' + JS_IDENTIFIER_PATH + ')\\s*\\[\\s*' + JS_IDENTIFIER_PATH +
        '\\s*]\\s*\\.\\s*name\\s*\\)');
      let reset: number = 0;
      for (const assignment of script.assignments) {
        if (assignment.target === joined && assignment.start < before) {
          reset = assignment.start;
        }
      }
      let recordBinding: string | null = null;
      for (const pushMatch of script.matches(pushPattern)) {
        if (pushMatch.index >= reset && pushMatch.index < before) {
          recordBinding = pushMatch[1];
        }
      }
      if (recordBinding !== null) {
        const raw2: string | undefined = value(recordBinding);
        if (raw2 !== undefined) {
          const resolved: string | null = names(raw2, true);
          if (resolved !== null) {
            return resolved;
          }
        }
        return '';
      }
    }
    const mappedMatch: RegExpExecArray | null = new RegExp('^(' + JS_IDENTIFIER_PATH +
      ')\\s*\\.\\s*map\\s*\\(\\s*(' + JS_IDENTIFIER + ')\\s*=>\\s*\\2\\s*\\.\\s*name\\s*\\)\\s*\\.\\s*join\\s*\\(')
      .exec(expression);
    if (mappedMatch !== null) {
      const raw: string | undefined = value(mappedMatch[1]);
      if (raw !== undefined) {
        const resolved: string | null = names(raw, true);
        return resolved !== null ? resolved : '';
      }
      return '';
    }
    // Older simplified captures omit the projection loop.
    let fallback: string | null = null;
    for (const assignment of script.assignments) {
      if (assignment.start >= before) {
        continue;
      }
      const resolved: string | null = names(assignment.expression, true);
      if (resolved !== null) {
        fallback = resolved;
      }
    }
    return fallback !== null ? fallback : '';
  }

  private resolveCourseName(task: EamsTask): string {
    if (task.name.trim().length > 0) {
      return task.name;
    }
    const expression: string | null = task.nameExpr;
    if (expression === null) {
      return '';
    }
    const script: JwScriptSource = this.scriptSource();
    let nextTask: number = script.text.length;
    for (const match of script.matches(TASK_PATTERN)) {
      if (match.index > task.blockStart) {
        nextTask = match.index;
        break;
      }
    }
    const resolved: string | null = script.resolveString(expression, task.blockStart, nextTask);
    return resolved !== null ? resolved : '';
  }

  /** The bitmap to a week list. Index 0 is a placeholder, index i is week i. */
  private bitmapToWeeks(bitmap: string): number[] {
    if (bitmap.length === 0) {
      return [];
    }
    for (let index = 0; index < bitmap.length; index++) {
      const ch: string = bitmap.charAt(index);
      if (ch !== '0' && ch !== '1') {
        return [];
      }
    }
    const result: number[] = [];
    for (let index = 1; index < bitmap.length; index++) {
      if (bitmap.charAt(index) === '1') {
        result.push(index);
      }
    }
    return result;
  }

  /** Each assignment is one occurrence. Merge only adjacent periods on the same weekday. */
  private mergeConsecutiveNodes(pairs: number[][]): number[][] {
    const groups: Map<number, number[]> = new Map<number, number[]>();
    const order: number[] = [];
    for (const pair of pairs) {
      if (!groups.has(pair[0])) {
        groups.set(pair[0], []);
        order.push(pair[0]);
      }
      const list: number[] = groups.get(pair[0]) as number[];
      if (list.indexOf(pair[1]) < 0) {
        list.push(pair[1]);
      }
    }
    order.sort((left: number, right: number): number => left - right);
    const result: number[][] = [];
    for (const day of order) {
      const list: number[] = groups.get(day) as number[];
      const nodes: number[] = [];
      for (const slot of list) {
        if (nodes.indexOf(slot) < 0) {
          nodes.push(slot);
        }
      }
      nodes.sort((left: number, right: number): number => left - right);
      let start: number = nodes[0] + 1;
      let end: number = start;
      for (let index = 1; index < nodes.length; index++) {
        const node: number = nodes[index] + 1;
        if (node === end + 1) {
          end = node;
        } else {
          result.push([day + 1, start, end]);
          start = node;
          end = node;
        }
      }
      result.push([day + 1, start, end]);
    }
    return result;
  }

  private isQuoted(value: string): boolean {
    return value.length >= 2 && (value.charAt(0) === '"' || value.charAt(0) === "'") &&
      value.charAt(value.length - 1) === value.charAt(0);
  }

  private unquote(arg: string): string {
    const script: JwScriptSource = this.scriptSource();
    const resolved: string | null = script.string(arg);
    return resolved !== null ? resolved : arg.trim();
  }

  override confidence(): number {
    const script: JwScriptSource = this.scriptSource();
    const hasTask: boolean = script.matches(TASK_PATTERN).length > 0;
    if (this.source.indexOf('manualArrangeCourseTable') >= 0 && hasTask &&
      this.unitCountFromPage() !== null) {
      return 95;
    }
    if (this.source.indexOf('manualArrangeCourseTable') >= 0 && hasTask) {
      return 90;
    }
    if (hasTask) {
      return this.unitCountFromPage() !== null ? 70 : 55;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.source.indexOf('manualArrangeCourseTable') >= 0) {
      result.push('table#manualArrangeCourseTable');
    }
    if (this.scriptSource().matches(TASK_PATTERN).length > 0) {
      result.push('new TaskActivity(...)');
    }
    if (this.unitCountFromPage() !== null) {
      result.push('var unitCount = N');
    }
    if (this.source.indexOf('marshalTable') >= 0) {
      result.push('table0.marshalTable');
    }
    if (this.source.indexOf('courseTableForStd') >= 0) {
      result.push('courseTableForStd');
    }
    return result;
  }
}

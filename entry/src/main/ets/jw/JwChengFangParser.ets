import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord } from './JwExplicitScheduleBounds';
import {
  JwScriptJson, ScriptLiteral, asJsonArray, asJsonObject, jsonOptString, weekIntList2WeekBeanList
} from './JwParserSupport';

/**
 * Port of the Android JwChengFangParser.kt.
 *
 * The page embeds `var kbxx = [{kcmc,teaxms,jxcdmcs,xq,jcdm2,zcs},...]`.
 */
export class JwChengFangParser extends JwParser {

  override nameForDiag(): string {
    return 'JwChengFangParser';
  }
  private literal: ScriptLiteral | null = null;
  private resolved: boolean = false;

  /** The field structure identifies CF; the JavaScript binding is not a protocol identifier. */
  hasCourseData(): boolean {
    return this.courseData() !== null;
  }

  private courseData(): ScriptLiteral | null {
    if (this.resolved) {
      return this.literal;
    }
    this.resolved = true;
    const keys: string[] = ['kcmc', 'xq', 'jcdm2', 'zcs'];
    let allPresent: boolean = true;
    for (const key of keys) {
      if (this.source.indexOf(key) < 0) {
        allPresent = false;
        break;
      }
    }
    if (allPresent) {
      this.literal = JwScriptJson.find(this.source, (item: ScriptLiteral): boolean => {
        const array: Object[] | null = asJsonArray(item.value);
        if (array === null) {
          return false;
        }
        for (const raw of array) {
          const row: Record<string, Object> | null = asJsonObject(raw);
          if (row === null) {
            continue;
          }
          let complete: boolean = true;
          for (const key of keys) {
            if (row[key] === undefined) {
              complete = false;
              break;
            }
          }
          if (complete) {
            return true;
          }
        }
        return false;
      });
    }
    if (this.literal === null && this.source.indexOf('kbxx') >= 0) {
      // An anonymous [] has no schema. Keep only the established empty-term signal.
      this.literal = JwScriptJson.find(this.source, (item: ScriptLiteral): boolean => {
        const binding: string | null = item.binding;
        if (binding === null || binding.split('.').pop() !== 'kbxx') {
          return false;
        }
        const array: Object[] | null = asJsonArray(item.value);
        return array !== null && array.length === 0;
      });
    }
    return this.literal;
  }

  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    const literal: ScriptLiteral | null = this.courseData();
    if (literal === null) {
      return output;
    }
    const rows: Object[] | null = asJsonArray(literal.value);
    if (rows === null) {
      return output;
    }
    for (let index = 0; index < rows.length; index++) {
      const row: Record<string, Object> | null = asJsonObject(rows[index]);
      if (row === null) {
        continue;
      }
      const name: string = jsonOptString(row, 'kcmc').trim();
      if (name.length === 0) {
        continue;
      }
      const teacher: string = jsonOptString(row, 'teaxms').trim();
      const room: string = jsonOptString(row, 'jxcdmcs').trim();
      const day: number = parseInt(jsonOptString(row, 'xq').trim(), 10);
      if (isNaN(day) || day < 1 || day > 7) {
        continue;
      }
      const jcdm2: string = jsonOptString(row, 'jcdm2').trim();
      if (jcdm2.length === 0) {
        continue;
      }
      const nodeValues: number[] = [];
      let invalidNode: boolean = false;
      for (const token of jcdm2.split(',')) {
        const parsed: number = parseInt(token.trim(), 10);
        if (isNaN(parsed) || parsed <= 0) {
          invalidNode = true;
          break;
        }
        nodeValues.push(parsed);
      }
      if (invalidNode) {
        continue;
      }
      const nodes: number[] = [];
      for (const node of nodeValues) {
        if (nodes.indexOf(node) < 0) {
          nodes.push(node);
        }
      }
      nodes.sort((left: number, right: number): number => left - right);
      const blocks: number[][] = [];
      for (const node of nodes) {
        const previous: number[] | undefined = blocks.length > 0 ? blocks[blocks.length - 1] : undefined;
        if (previous !== undefined && node === previous[1] + 1) {
          blocks[blocks.length - 1] = [previous[0], node];
        } else {
          blocks.push([node, node]);
        }
      }
      const zcs: string = jsonOptString(row, 'zcs').trim();
      if (zcs.length === 0) {
        continue;
      }
      const weekValues: number[] = [];
      let invalidWeek: boolean = false;
      for (const token of zcs.split(',')) {
        const parsed: number = parseInt(token.trim(), 10);
        if (isNaN(parsed) || parsed <= 0) {
          invalidWeek = true;
          break;
        }
        weekValues.push(parsed);
      }
      if (invalidWeek) {
        continue;
      }
      for (const block of blocks) {
        for (const wb of weekIntList2WeekBeanList(weekValues)) {
          output.push(createCourse(name, room, teacher, day, block[0], block[1],
            wb.first, wb.last, wb.parity));
        }
      }
    }
    return output;
  }

  override confidence(): number {
    const literal: ScriptLiteral | null = this.courseData();
    if (literal === null) {
      return 0;
    }
    const rows: Object[] | null = asJsonArray(literal.value);
    if (rows === null) {
      return 0;
    }
    return rows.length > 0 ? 100 : 70;
  }

  override matchedFeatures(): string[] {
    return this.courseData() !== null ? ['cf-course-schema'] : [];
  }
}

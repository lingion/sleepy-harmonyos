import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, distinctCourses, schoolWeekRanges, explicitScheduleEnd } from './JwExplicitScheduleBounds';
import { JwScriptJson, ScriptLiteral, asJsonArray, asJsonObject, jsonContent } from './JwParserSupport';

/**
 * Port of the Android JwShccParser.kt.
 *
 * SHCC embeds course rows as JSON; teacher parentheses contain each
 * meeting's week list.
 */
export class JwShccParser extends JwParser {

  override nameForDiag(): string {
    return 'JwShccParser';
  }

  private found: ScriptLiteral | null = null;
  private searched: boolean = false;

  /** The embedded course row array, or null. */
  private data(): ScriptLiteral | null {
    if (!this.searched) {
      this.searched = true;
      this.found = JwScriptJson.find(this.source, (literal: ScriptLiteral): boolean => {
        const rows: Object[] | null = asJsonArray(literal.value);
        if (rows === null) {
          return false;
        }
        const required: string[] = ['kcS', 'js', 'xqj', 'djj', 'skcd'];
        for (const row of rows) {
          const obj: Record<string, Object> | null = asJsonObject(row);
          if (obj === null) {
            continue;
          }
          let complete: boolean = true;
          for (const key of required) {
            if (obj[key] === undefined) {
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
    return this.found;
  }

  override generateCourseList(): JwCourse[] {
    const literal: ScriptLiteral | null = this.data();
    if (literal === null) {
      return [];
    }
    const rows: Object[] | null = asJsonArray(literal.value);
    if (rows === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const row of rows) {
      const obj: Record<string, Object> | null = asJsonObject(row);
      if (obj === null) {
        continue;
      }
      const name: string = text(obj, 'kcS').trim();
      if (name.length === 0) {
        continue;
      }
      const day: number | null = number(obj, 'xqj');
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      const first: number | null = number(obj, 'djj');
      if (first === null) {
        continue;
      }
      const length: number | null = number(obj, 'skcd');
      if (length === null) {
        continue;
      }
      const last: number | null = explicitScheduleEnd(first, length);
      if (last === null) {
        continue;
      }
      const teacherWeeks: string = text(obj, 'js').trim().replace(/（/g, '(').replace(/）/g, ')');
      const match: RegExpExecArray | null = new RegExp('^([^()]*)\\((.*)\\)$').exec(teacherWeeks);
      if (match === null) {
        continue;
      }
      for (const range of schoolWeekRanges(match[2])) {
        output.push(createCourse(name, text(obj, 'jsmc').trim(), match[1].trim(),
          day, first, last, range.first, range.last, range.parity));
      }
    }
    return distinctCourses(output);
  }

  override confidence(): number {
    return this.data() !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.data() !== null ? ['shcc-course-schema'] : [];
  }
}

/** The primitive string content of a JSON object field. */
function text(obj: Record<string, Object>, key: string): string {
  const content: string | null = jsonContent(obj[key]);
  return content === null ? '' : content;
}

/** An integer field, or null when it is not a number. */
function number(obj: Record<string, Object>, key: string): number | null {
  const content: string | null = jsonContent(obj[key]);
  if (content === null) {
    return null;
  }
  const parsed: number = parseInt(content.trim(), 10);
  return isNaN(parsed) ? null : parsed;
}

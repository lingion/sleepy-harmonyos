import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND } from './JwExplicitScheduleBounds';
import {
  asJsonArray, asJsonObject, jsonContent, isValidTimeRange, adjustedRange
} from './JwParserSupport';
import { JwEams5Parser } from './JwEams5Parser';

/**
 * Port of the Android JwUstcParser.kt.
 *
 * USTC studentTableVm.activities. lessonCode identifies the course, never its periods.
 * Explicit startUnit/endUnit are authoritative; clock-only records keep their actual
 * times through import instead of guessing a campus clock. weeksStr supplies weeks.
 *
 * Protocol references: 1970633640/USTC-timetable-to-ics and USTC-XeF2/pyustc
 * (50174b8, MIT), eams/client.py and eams/_course.py. Field mapping is implemented here.
 */

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

export class JwUstcParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUstcParser';
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonLoose(this.source);
    const root: Record<string, Object> | null = parsed === null ? null : asJsonObject(parsed);
    if (root === null) {
      return [];
    }
    const table: Record<string, Object> | null = asJsonObject(root['studentTableVm']);
    if (table === null) {
      return [];
    }
    const activities: Object[] | null = asJsonArray(table['activities']);
    if (activities === null) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    for (const element of activities) {
      const activity: Record<string, Object> | null = asJsonObject(element);
      if (activity === null) {
        continue;
      }
      const name: string = JwUstcParser.str(activity, 'courseName');
      if (name.length === 0) {
        continue;
      }
      const day: number | null = JwUstcParser.int(activity, 'weekday');
      if (day === null || day < 1 || day > 7) {
        continue;
      }
      const startTime: string = JwUstcParser.str(activity, 'startDate');
      const endTime: string = JwUstcParser.str(activity, 'endDate');
      const hasTime: boolean = isValidTimeRange(startTime, endTime);
      if ((startTime.length > 0 || endTime.length > 0) && !hasTime) {
        continue;
      }
      let first: number = 0;
      let last: number = 0;
      if (activity['startUnit'] !== undefined || activity['endUnit'] !== undefined) {
        const firstRaw: number | null = JwUstcParser.int(activity, 'startUnit');
        if (firstRaw === null) {
          continue;
        }
        const lastRaw: number | null = JwUstcParser.int(activity, 'endUnit');
        if (lastRaw === null) {
          continue;
        }
        if (firstRaw < 1 || firstRaw > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
          lastRaw < firstRaw || lastRaw > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          continue;
        }
        first = firstRaw;
        last = lastRaw;
      } else {
        if (!hasTime) {
          continue;
        }
        // These coordinates are placeholders; ownTime retains the source clock.
        first = 1;
        last = 1;
      }
      const weeks: WeekTriple[] = JwEams5Parser.parseWeekRanges(
        JwUstcParser.str(activity, 'weeksStr').replace(')周', ')'));
      let invalidWeek: boolean = false;
      for (const week of weeks) {
        if (week.first < 1 || week.first > 366 || week.last < week.first || week.last > 366) {
          invalidWeek = true;
          break;
        }
      }
      if (invalidWeek) {
        continue;
      }
      const teachers: string = JwUstcParser.teachersOf(activity);
      const room: string = JwUstcParser.roomOf(activity);
      const credit: number = JwUstcParser.creditOf(activity);
      const note: string = JwUstcParser.str(activity, 'lessonCode') +
        JwUstcParser.str(activity, 'lessonRemark');
      for (const week of weeks) {
        const adjusted = adjustedRange(week.first, week.last, week.type);
        output.push(createCourse(name, room, teachers, day, first, last,
          adjusted.first, adjusted.last, week.type, startTime, endTime, credit, note));
      }
    }
    return JwUstcParser.distinct(output);
  }

  private static teachersOf(activity: Record<string, Object>): string {
    const plain: string[] = [];
    const teachers: Object[] | null = asJsonArray(activity['teachers']);
    if (teachers !== null) {
      for (const element of teachers) {
        const content: string | null = jsonContent(element);
        if (content === null) {
          continue;
        }
        const trimmed: string = content.trim();
        if (trimmed.length > 0) {
          plain.push(trimmed);
        }
      }
    }
    if (plain.length > 0) {
      return plain.join(' ');
    }
    const nested: string[] = [];
    const deep: Object[] | null = asJsonArray(activity['teacherDeepVms']);
    if (deep !== null) {
      for (const element of deep) {
        const deepObject: Record<string, Object> | null = asJsonObject(element);
        if (deepObject === null) {
          continue;
        }
        const person: Record<string, Object> | null = asJsonObject(deepObject['person']);
        if (person === null) {
          continue;
        }
        const name: string | null = jsonContent(person['nameZh']);
        if (name !== null && name.trim().length > 0) {
          nested.push(name.trim());
        }
      }
    }
    if (nested.length > 0) {
      return nested.join(' ');
    }
    return JwUstcParser.str(activity, 'teachers');
  }

  private static roomOf(activity: Record<string, Object>): string {
    const room: string = JwUstcParser.str(activity, 'room');
    if (room.length > 0) {
      return room;
    }
    return JwUstcParser.str(activity, 'customPlace');
  }

  private static creditOf(activity: Record<string, Object>): number {
    const content: string | null = jsonContent(activity['credits']);
    if (content === null) {
      return 0;
    }
    const parsed: number = parseFloat(content.trim());
    if (isNaN(parsed) || !isFinite(parsed) || parsed < 0) {
      return 0;
    }
    return parsed;
  }

  private static str(item: Record<string, Object>, key: string): string {
    const content: string | null = jsonContent(item[key]);
    return content === null ? '' : content.trim();
  }

  private static int(item: Record<string, Object>, key: string): number | null {
    const content: string | null = jsonContent(item[key]);
    if (content === null) {
      return null;
    }
    const parsed: number = parseInt(content.trim(), 10);
    return isNaN(parsed) ? null : parsed;
  }

  private static distinct(values: JwCourseRecord[]): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const keys: string[] = [];
    for (const value of values) {
      const key: string = [value.name, value.room, value.teacher, value.day, value.startNode,
        value.endNode, value.startWeek, value.endWeek, value.type, value.startTime, value.endTime,
        value.credit, value.note].join('|');
      if (keys.indexOf(key) >= 0) {
        continue;
      }
      keys.push(key);
      result.push(value);
    }
    return result;
  }

  override confidence(): number {
    return JwUstcParser.hasTable(this.source) ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    if (JwUstcParser.hasTable(this.source)) {
      return ['studentTableVm'];
    }
    return [];
  }

  private static hasTable(source: string): boolean {
    const parsed: Object | null = parseJsonLoose(source);
    if (parsed === null) {
      return false;
    }
    const root: Record<string, Object> | null = asJsonObject(parsed);
    return root !== null && asJsonObject(root['studentTableVm']) !== null;
  }
}

/** kotlinx.serialization's lenient JSON read; returns null on a malformed payload. */
function parseJsonLoose(source: string): Object | null {
  try {
    return JSON.parse(source) as Object;
  } catch (error) {
    console.error('JwUstcParser: JSON parse failed', error);
    return null;
  }
}

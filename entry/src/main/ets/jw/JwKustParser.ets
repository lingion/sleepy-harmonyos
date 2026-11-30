import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, substringBefore,
  substringAfterOrElse
} from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent, jsonOptInt, jsonOptText } from './JwParserSupport';

/**
 * Port of the Android JwKustParser.kt.
 *
 * KMUST unified portal weekly timetable grid. The grid rows carry the
 * sections; each cell carries "name,room;teacher".
 */
export class JwKustParser extends JwParser {

  override nameForDiag(): string {
    return 'JwKustParser';
  }

  override generateCourseList(): JwCourse[] {
    const root: Record<string, Object> | null = jsonRoot(this.source);
    if (root === null) {
      return [];
    }
    const data: Record<string, Object> | null = asJsonObject(root['data']);
    if (data === null) {
      return [];
    }
    const grid: Object[] | null = asJsonArray(data['resultsJsonArr']);
    if (grid === null) {
      return [];
    }
    const week: number | null = jsonOptInt(data, 'zs', -1);
    if (week < 0) {
      return [];
    }
    const output: JwCourseRecord[] = [];
    const lastByKey: Map<string, number> = new Map<string, number>();
    for (let rowIndex = 0; rowIndex < grid.length; rowIndex++) {
      const row: Object[] | null = asJsonArray(grid[rowIndex]);
      if (row === null) {
        continue;
      }
      if (rowIndex < 2 || rowIndex - 1 > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      const section: number = rowIndex - 1;
      for (let columnIndex = 0; columnIndex < row.length; columnIndex++) {
        if (columnIndex < 1 || columnIndex > 7) {
          continue;
        }
        const content: string | null = jsonContent(row[columnIndex]);
        const cell: string = content === null ? '' : content.trim();
        if (cell.length === 0) {
          continue;
        }
        const day: number = columnIndex;
        const fields: string[] = substringBefore(cell, ';').split(',');
        const name: string = fields.length > 0 ? fields[0].trim() : '';
        if (name.length === 0) {
          continue;
        }
        const room: string = fields.length > 1 ? fields[1].trim() : '';
        const teacher: string = substringAfterOrElse(cell, ';', '').trim();
        const key: string = name + '|' + room + '|' + teacher + '|' + day;
        const previousIndex: number | undefined = lastByKey.get(key);
        if (previousIndex !== undefined && previousIndex < output.length) {
          const previous: JwCourseRecord = output[previousIndex];
          if (section === previous.endNode + 1) {
            output[previousIndex] = createCourse(
              previous.name, previous.room, previous.teacher, previous.day,
              previous.startNode, section, previous.startWeek, previous.endWeek, previous.type
            );
            continue;
          }
        }
        lastByKey.set(key, output.length);
        output.push(createCourse(name, room, teacher, day, section, section, week, week));
      }
    }
    return output;
  }

  override confidence(): number {
    const root: Record<string, Object> | null = jsonRoot(this.source);
    if (root === null) {
      return 0;
    }
    const data: Record<string, Object> | null = asJsonObject(root['data']);
    if (data === null) {
      return 0;
    }
    return asJsonArray(data['resultsJsonArr']) !== null ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    const features: string[] = [];
    if (this.source.indexOf('queryAWeekSchedule') >= 0) {
      features.push('queryAWeekSchedule');
    }
    if (this.source.indexOf('resultsJsonArr') >= 0) {
      features.push('resultsJsonArr');
    }
    if (this.source.indexOf('weekcount') >= 0) {
      features.push('weekcount');
    }
    return features;
  }
}

/** Parses the source as a JSON object, or null when it is not one. */
function jsonRoot(source: string): Record<string, Object> | null {
  try {
    const parsed: Object = JSON.parse(source) as Object;
    return asJsonObject(parsed);
  } catch (error) {
    console.error('JwKustParser: JSON parse failed', error);
    return null;
  }
}

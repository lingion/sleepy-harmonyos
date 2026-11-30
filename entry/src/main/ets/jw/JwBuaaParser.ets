import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, schoolWeekRanges, distinctCourses, regexAll, regexReplace } from './JwExplicitScheduleBounds';
import {
  parseJsonObject, jsonOptObject, jsonOptArray, asJsonObject, jsonOptString, jsonOptText,
  jsonOptCredit, isValidTimeRange
} from './JwParserSupport';

/**
 * Port of the Android JwBuaaParser.kt.
 *
 * The arrangedList layout preserves each teacher's own week and place segment.
 */
const BUAA_SEGMENT_PATTERN: RegExp = /([^\[\]]+)\[([^]]+)]/;
const BUAA_SEGMENT_TAIL_PATTERN: RegExp = /^.+\[[0-9].*周(?:\([单双]\))*]/;
const BUAA_WEEK_HEAD_PATTERN: RegExp = /^[0-9].*周/;
const BUAA_WEEK_TAIL_PATTERN: RegExp = /[0-9]周(?:\([单双]\))?/;

/** One teacher segment of a BUAA arrangement. */
interface BuaaSegment {
  teacher: string;
  room: string;
  weeks: string;
}

export class JwBuaaParser extends JwParser {

  override nameForDiag(): string {
    return 'JwBuaaParser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    let datas: Record<string, Object> | null = null;
    try {
      datas = jsonOptObject(parseJsonObject(this.source), 'datas');
    } catch (error) {
      return [];
    }
    if (datas === null) {
      return [];
    }
    const records: Object[] | null = jsonOptArray(datas, 'arrangedList');
    if (records === null) {
      return [];
    }
    for (let index = 0; index < records.length; index++) {
      const record: Record<string, Object> | null = asJsonObject(records[index]);
      if (record === null) {
        continue;
      }
      const name: string = buaaText(record, 'courseName');
      const day: number = parseInt(buaaText(record, 'dayOfWeek'), 10);
      if (isNaN(day)) {
        continue;
      }
      const first: number = parseInt(buaaText(record, 'beginSection'), 10);
      if (isNaN(first)) {
        continue;
      }
      const last: number = parseInt(buaaText(record, 'endSection'), 10);
      if (isNaN(last)) {
        continue;
      }
      if (name.length === 0 || day < 1 || day > 7 || first < 1 || last < first) {
        continue;
      }
      const startTime: string = buaaText(record, 'beginTime');
      const endTime: string = buaaText(record, 'endTime');
      if ((startTime.length > 0 || endTime.length > 0) && !isValidTimeRange(startTime, endTime)) {
        continue;
      }
      const credit: number = jsonOptCredit(record, 'credit');
      const details: Object[] | null = jsonOptArray(record, 'cellDetail');
      if (details === null) {
        continue;
      }
      const title: Object[] | null = jsonOptArray(record, 'titleDetail');
      let note: string = '';
      if (title !== null && title.length > 8 && title[8] !== undefined && title[8] !== null &&
        typeof title[8] === 'string') {
        note = (title[8] as string).trim();
      }
      for (let detailIndex = 0; detailIndex < details.length; detailIndex++) {
        const detailObject: Record<string, Object> | null = asJsonObject(details[detailIndex]);
        if (detailObject === null) {
          continue;
        }
        const text: string = buaaText(detailObject, 'text');
        const segments: BuaaSegment[] = [];
        if (BUAA_SEGMENT_TAIL_PATTERN.test(text)) {
          const matches: RegExpExecArray[] = regexAll(text, BUAA_SEGMENT_PATTERN);
          const remainder: string = regexReplace(text, BUAA_SEGMENT_PATTERN, '').trim();
          if (remainder.length > 0) {
            segments.length = 0;
          } else {
            for (const match of matches) {
              segments.push({ teacher: match[1].trim(), room: '', weeks: match[2] });
            }
          }
        } else if (BUAA_WEEK_HEAD_PATTERN.test(text)) {
          const tails: RegExpExecArray[] = regexAll(text, BUAA_WEEK_TAIL_PATTERN);
          if (tails.length === 0) {
            continue;
          }
          const lastWeek: RegExpExecArray = tails[tails.length - 1];
          const weeks: string = text.substring(0, lastWeek.index + lastWeek[0].length);
          const rest: string[] = [];
          for (const piece of text.substring(lastWeek.index + lastWeek[0].length).trim().split(/\s+/)) {
            if (piece.length > 0) {
              rest.push(piece);
            }
          }
          if (rest.length === 0) {
            continue;
          }
          segments.push({
            teacher: rest[0].split('[')[0],
            room: rest.length > 1 ? rest[1] : '',
            weeks: weeks
          });
        }
        for (const segment of segments) {
          for (const week of schoolWeekRanges(segment.weeks)) {
            let matched: boolean = false;
            for (let value = week.first; value <= week.last; value++) {
              if (week.parity === 0 || value % 2 === week.parity % 2) {
                matched = true;
                break;
              }
            }
            if (!matched) {
              continue;
            }
            output.push(createCourse(name,
              segment.room.length > 0 ? segment.room : buaaText(record, 'placeName'),
              segment.teacher, day, first, last, week.first, week.last, week.parity,
              startTime, endTime, credit, note));
          }
        }
      }
    }
    return distinctCourses(output);
  }
}

/** The trimmed string value of a record field, or an empty string for a JSON null. */
function buaaText(obj: Record<string, Object>, key: string): string {
  const value: Object = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value !== 'string') {
    return jsonOptText(obj, key).trim();
  }
  return (value as string).trim();
}

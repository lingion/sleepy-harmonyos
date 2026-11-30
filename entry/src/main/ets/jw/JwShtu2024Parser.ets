import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { JwCourseRecord } from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { selectAll, selectFirstOf } from './JwExplicitScheduleBounds';
import { WakeUpCompat } from './JwKingoParser';

/**
 * Port of the Android JwShtu2024Parser.kt.
 *
 * The declared ShanghaiTech graduate 2024 layout has a thirteen-period timetable.
 */
const SHTU_PERIODS: string[][] = [
  ['08:15', '09:00'], ['09:10', '09:55'], ['10:15', '11:00'], ['11:10', '11:55'],
  ['13:00', '13:45'], ['13:55', '14:40'], ['15:00', '15:45'], ['15:55', '16:40'],
  ['16:50', '17:35'], ['18:00', '18:45'], ['18:55', '19:40'], ['19:50', '20:35'], ['20:45', '21:30']
];

export class JwShtu2024Parser extends JwParser {

  override nameForDiag(): string {
    return 'JwShtu2024Parser';
  }
  override generateCourseList(): JwCourse[] {
    const output: JwCourseRecord[] = [];
    for (const course of WakeUpCompat.parseJzPost(this.source)) {
      const first: string[] | undefined = SHTU_PERIODS[course.startNode - 1];
      const last: string[] | undefined = SHTU_PERIODS[course.endNode - 1];
      if (first === undefined || last === undefined) {
        continue;
      }
      output.push({
        name: course.name,
        room: course.room,
        teacher: course.teacher,
        day: course.day,
        startNode: course.startNode,
        endNode: course.endNode,
        startWeek: course.startWeek,
        endWeek: course.endWeek,
        type: course.type,
        startTime: first[0],
        endTime: last[1],
        credit: course.credit,
        note: course.note
      });
    }
    return output;
  }

  override confidence(): number {
    return selectFirstOf(parseHtml(this.source),
      '[id^=jsTbl_] .arrage, table.MsoNormalTable.mtt_table .arrage') !== null ? 100 : 0;
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['declared-shtu-post-2024', 'arrage'] : [];
  }
}

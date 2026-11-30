import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwCumtbParser.kt.
 */
export class JwCumtbParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwCumtbParser';
  }
  constructor(source: string) {
    super(source, ['cumtb', 'lessonList', 'scheduleList', 'courseTimetable']);
  }
}

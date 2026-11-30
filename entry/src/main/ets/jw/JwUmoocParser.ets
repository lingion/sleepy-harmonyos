import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwUmoocParser.kt.
 */
export class JwUmoocParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwUmoocParser';
  }
  constructor(source: string) {
    super(source, ['umooc', 'timetable', 'infolist_hr_common']);
  }
}

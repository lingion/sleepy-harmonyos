import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwUmoocParser.kt.
 */
export class JwUmoocParser extends WakeUpMarkerParser {
  constructor(source: string) {
    super(source, ['umooc', 'timetable', 'infolist_hr_common']);
  }
}

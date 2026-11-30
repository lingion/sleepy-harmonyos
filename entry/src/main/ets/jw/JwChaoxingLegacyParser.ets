import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwChaoxingLegacyParser.kt.
 */
export class JwChaoxingLegacyParser extends WakeUpMarkerParser {
  constructor(source: string) {
    super(source, ['chaoxing', 'kcb', 'schedule', 'classSchedule', 'scheduleTable']);
  }
}

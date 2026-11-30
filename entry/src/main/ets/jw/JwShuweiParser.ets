import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwShuweiParser.kt.
 */
export class JwShuweiParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwShuweiParser';
  }
  constructor(source: string) {
    super(source, ['shuwei', 'courseActivities', 'weekCourseInfo', 'activities']);
  }
}

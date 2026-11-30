import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwYlParser.kt.
 */
export class JwYlParser extends WakeUpMarkerParser {
  constructor(source: string) {
    super(source, ['CourseTimeTable', 'courseBox', 'app-components-CourseTimeTable']);
  }
}

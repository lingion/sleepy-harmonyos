import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwYlParser.kt.
 */
export class JwYlParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwYlParser';
  }
  constructor(source: string) {
    super(source, ['CourseTimeTable', 'courseBox', 'app-components-CourseTimeTable']);
  }
}

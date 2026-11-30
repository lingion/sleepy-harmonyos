import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwXjuParser.kt.
 */
export class JwXjuParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwXjuParser';
  }
  constructor(source: string) {
    super(source, ['xju', 'dgData', 'contentParent_dgData', 'kx']);
  }
}

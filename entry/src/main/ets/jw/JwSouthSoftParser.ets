import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwSouthSoftParser.kt.
 */
export class JwSouthSoftParser extends WakeUpMarkerParser {
  constructor(source: string) {
    super(source, ['sw.sysu.edu.cn', 'sysu', 'southsoft', 'kb_query', 'courseTableForStd']);
  }
}

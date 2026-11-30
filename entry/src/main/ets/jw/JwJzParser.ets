import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwJzParser.kt.
 *
 * The Jinzhi (强智) family shares the WakeUp compatibility chain.
 */
export class JwJzParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwJzParser';
  }
  constructor(source: string) {
    super(source, ['jzsdk', 'kbQuery', 'courseTable', 'jwgl', 'kcxz', 'xkkq']);
  }
}

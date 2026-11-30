import { JwCourse } from './JwCourse';
import { WakeUpMarkerParser } from './JwKingoParser';

/**
 * Port of the Android JwSudaParser.kt.
 */
export class JwSudaParser extends WakeUpMarkerParser {

  override nameForDiag(): string {
    return 'JwSudaParser';
  }
  constructor(source: string) {
    super(source, ['suda', 'DataGrid1', 'MainWork_DataGrid1', 'kb_query', 'courseTable']);
  }
}

import { parseHtml } from './SimpleHtml';
import { JwQzSharedBase } from './JwQzWithNodeParser';
import { JwProtocol } from './JwProtocol';
import { jsoupText, substringBefore } from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwQzSchoolParser.kt.
 *
 * School row conventions observed in the local WakeUp 6.6.2 parser family.
 */
export class JwQzSchoolParser extends JwQzSharedBase {

  override nameForDiag(): string {
    return 'JwQzSchoolParser';
  }

  constructor(source: string, schoolType: string) {
    super(source, true, schoolType);
  }

  override get tableName(): string {
    return this.schoolType === JwProtocol.TYPE_QZ_WIT ||
      this.schoolType === JwProtocol.TYPE_QZ_AHUT ? 'kbcontent1' : 'kbcontent';
  }

  override parseCourseName(infoStr: string): string {
    if (this.schoolType === JwProtocol.TYPE_QZ_BJFU) {
      const prefix: string = substringBefore(infoStr, '<br>');
      return jsoupText(parseHtml(prefix)).trim();
    }
    return super.parseCourseName(infoStr);
  }

  override matchedFeatures(): string[] {
    const base: string[] = super.matchedFeatures();
    base.push('declared-row-map=' + this.schoolType);
    return base;
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { JwEcuplParser } from './JwEcuplParser';
import { JwEcuplScriptParser } from './JwEcuplScriptParser';

/**
 * Port of the Android JwEcuplSuperParser.kt.
 *
 * ECUPL fallback order verified against the 6.6.2 ECUPLSuperParser DEX.
 * Keep the first nonempty annual TaskActivity result. Use the time-script branch
 * only when that branch has no courses; the two representations are not additive.
 */
export class JwEcuplSuperParser extends JwParser {

  override nameForDiag(): string {
    return 'JwEcuplSuperParser';
  }

  private mainParserImpl: JwParser;
  private scriptParserImpl: JwParser;

  constructor(source: string) {
    super(source);
    this.mainParserImpl = new JwEcuplParser(source);
    this.scriptParserImpl = new JwEcuplScriptParser(source);
  }

  override generateCourseList(): JwCourse[] {
    const errors: string[] = [];
    const parsers: JwParser[] = [this.mainParserImpl, this.scriptParserImpl];
    const names: string[] = ['ECUPLParser', 'ECUPLScriptParser'];
    for (let index = 0; index < parsers.length; index++) {
      try {
        const courses: JwCourse[] = parsers[index].generateCourseList();
        if (courses.length > 0) {
          return courses;
        }
      } catch (error) {
        const message: string = error instanceof Error ? error.message : String(error);
        errors.push(names[index] + ': ' + message);
      }
    }
    if (errors.length > 0) {
      throw new Error(errors.join('\n'));
    }
    return [];
  }

  override confidence(): number {
    const mainConf: number = this.mainParserImpl.confidence();
    const scriptConf: number = this.scriptParserImpl.confidence();
    // 取 max (双 parser 联合判别)
    return Math.max(mainConf, scriptConf);
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    const mainFeats: string[] = this.mainParserImpl.matchedFeatures();
    const scriptFeats: string[] = this.scriptParserImpl.matchedFeatures();
    for (const feature of mainFeats) {
      result.push(feature);
    }
    for (const feature of scriptFeats) {
      result.push(feature);
    }
    if (result.length === 0) {
      result.push('guard:no-ecupl-super-markers');
    }
    return result;
  }
}

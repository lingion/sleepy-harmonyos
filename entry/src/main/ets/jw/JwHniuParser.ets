import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { JwUndergradSchoolParser } from './JwUndergradSchoolParser';

/**
 * Port of the Android JwHniuParser.kt (the Android class is named `JwHniuparser`).
 *
 * 湖南信息职业技术学院课表解析器。
 * 按 bordercolordark 表格的显式星期、周次和节次解析。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwHniuParser.kt
 */
export class JwHniuparser extends JwParser {

  private readonly delegate: JwUndergradSchoolParser;

  constructor(source: string) {
    super(source);
    this.delegate = new JwUndergradSchoolParser(source, 'hniu');
  }

  override generateCourseList(): JwCourse[] {
    return this.delegate.generateCourseList();
  }

  override confidence(): number {
    try {
      return this.source.toLowerCase().indexOf('bordercolordark="#ffffff"') >= 0 ? 100 : 0;
    } catch (error) {
      return 0;
    }
  }

  override matchedFeatures(): string[] {
    if (this.source.toLowerCase().indexOf('bordercolordark="#ffffff"') >= 0) {
      return ['bordercolordark=#FFFFFF'];
    }
    return [];
  }

  override nameForDiag(): string {
    return 'JwHniuparser';
  }
}

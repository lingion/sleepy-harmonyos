import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { parseHtml } from './SimpleHtml';
import { selectFirstOf } from './JwExplicitScheduleBounds';
import { zfVariantParseClass } from './JwOldZfParser';

/**
 * 正方教务（老版）班级课表解析器。
 *
 * 适配 zf_cls 协议学校：页面用 #Table6 / #table6 承载班级课表，
 * 表格结构与个人课表（#Table1）一致但列头含义不同。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwZfClassParser.kt
 */
export class JwZfClassParser extends JwParser {

  constructor(source: string) {
    super(source);
  }

  override generateCourseList(): JwCourse[] {
    return zfVariantParseClass(this.source);
  }

  override confidence(): number {
    try {
      const doc = parseHtml(this.source);
      return selectFirstOf(doc, 'table#Table6, table#table6') !== null ? 100 : 0;
    } catch (error) {
      return 0;
    }
  }

  override matchedFeatures(): string[] {
    return this.confidence() > 0 ? ['zf-class-table6'] : [];
  }

  override nameForDiag(): string {
    return 'JwZfClassParser';
  }
}

import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { JwCourseRecord } from './JwExplicitScheduleBounds';
import { JwOldQzSuperParser } from './JwOldQzSuperParser';

/**
 * Port of the Android JwOldQzParser.kt.
 *
 * Stable qz_old entry point; the super parser carries the actual layout.
 */
export class JwOldQzParser extends JwParser {

  override nameForDiag(): string {
    return 'JwOldQzParser';
  }
  private delegate: JwOldQzSuperParser | null = null;

  private delegateParser(): JwOldQzSuperParser {
    if (this.delegate === null) {
      // Android 的 JwOldQzParser 用 JwOldQzSuperParser(source) 构造, 不传 declaredForm,
      // 于是 super parser 会按 DEX 顺序自动探测 JLICT → CCUT → CCSU → BASE。
      // 这里必须传 null; 传 Form.BASE 会把 JLICT / CCUT / CCSU 三种版式全部跳过。
      this.delegate = new JwOldQzSuperParser(this.source, null);
    }
    return this.delegate;
  }

  override generateCourseList(): JwCourse[] {
    return this.delegateParser().generateCourseList();
  }

  override confidence(): number {
    return this.delegateParser().confidence();
  }

  override matchedFeatures(): string[] {
    return this.delegateParser().matchedFeatures();
  }
}

import { parseHtml } from './SimpleHtml';
import { JwQzSharedBase } from './JwQzWithNodeParser';
import { jsoupText, substringBefore } from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwQzBrParser.kt.
 *
 * 强智 qz_br 变体解析器。
 *
 * 与 [JwQzParser] 的唯一差异：单元格内课名行后跟 `<br>` 而非 `<font>`，
 * 因此课名提取必须用 `substringBefore("<br>")` 而非 `substringBefore("<font")`。
 *
 * 样本学校（上游 WakeupSchedule_BUPT SchoolListActivity.kt 实证）：
 *   - 北京林业大学 newjwxt.bjfu.edu.cn
 *   - 长春大学 cdjwc.ccu.edu.cn/jsxsd
 *   - 长沙理工 xk.csust.edu.cn
 *   - 广东金融 jwxt.gduf.edu.cn
 *   - 江西农大南昌商学院 223.83.249.67:8080/jsxsd
 *
 * 上游源码：dIT8Zv/WakeupSchedule_BUPT QzBrParser.kt (Apache-2.0)
 */
export class JwQzBrParser extends JwQzSharedBase {

  override nameForDiag(): string {
    return 'JwQzBrParser';
  }

  constructor(source: string) {
    super(source);
  }

  override parseCourseName(infoStr: string): string {
    const prefix: string = substringBefore(infoStr, '<br>');
    return jsoupText(parseHtml(prefix)).trim();
  }

  /** T8 §2.5: 继承 kbtable 锚点 + br-not-font 特征 */
  override matchedFeatures(): string[] {
    const base: string[] = super.matchedFeatures();
    base.push('br-not-font');
    return base;
  }
}

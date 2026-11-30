import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { JwQzSharedBase, qzRemoveByTitle, qzSerializeChildren, qzSetElementText } from './JwQzWithNodeParser';
import { jsoupText } from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwQzFsptParser.kt.
 *
 * 强智 qz_fspt 变体解析器。
 *
 * 页面把周次(节次)写在 title="周次(节次)" 的元素里，节次单独放在
 * title="节次" 的元素中；本 parser 去掉独立的节次元素后再交给基类。
 */
export class JwQzFsptParser extends JwQzSharedBase {

  override nameForDiag(): string {
    return 'JwQzFsptParser';
  }

  constructor(source: string) {
    super(source, true);
  }

  override convert(day: number, nodeCount: number, infoStr: string, courseList: JwCourse[]): void {
    const body: SimpleHtmlElement = parseHtml(infoStr);
    const time: SimpleHtmlElement | null = firstTitle(body, '周次(节次)');
    if (time === null) {
      return;
    }
    // Kotlin 的 String.replace(oldValue, newValue) 替换全部出现;
    // JavaScript 的 String.replace(字符串, 字符串) 只替换第一处。
    const rewritten: string = jsoupText(time).split('[')[0].split('(周)').join('周');
    qzSetElementText(time, rewritten);
    qzRemoveByTitle(body, '节次');
    super.convert(day, nodeCount, qzSerializeChildren(body), courseList);
  }
}

/** The first element carrying the given title attribute. */
function firstTitle(root: SimpleHtmlElement, title: string): SimpleHtmlElement | null {
  const elements: SimpleHtmlElement[] = root.getElementsByAttributeValue('title', title);
  return elements.length > 0 ? elements[0] : null;
}

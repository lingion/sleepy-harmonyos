import { JwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import {
  JwQzSharedBase, qzAppendTitleFont, qzRemoveByTitle, qzRemoveSurrounding, qzSerializeChildren,
  qzSetElementText
} from './JwQzWithNodeParser';
import { htmlToText, jsoupText } from './JwExplicitScheduleBounds';

/**
 * Port of the Android JwQzUstbParser.kt.
 *
 * 强智 qz_ustb 变体解析器。
 *
 * 页面把教室拆成两段（&nbsp; 分隔），第二段是周次；本 parser 把两段合回
 * title="周次" 元素，再交给基类。
 */
export class JwQzUstbParser extends JwQzSharedBase {

  override nameForDiag(): string {
    return 'JwQzUstbParser';
  }

  constructor(source: string) {
    super(source, true);
  }

  override convert(day: number, nodeCount: number, infoStr: string, courseList: JwCourse[]): void {
    const body: SimpleHtmlElement = parseHtml(infoStr);
    const room: SimpleHtmlElement | null = firstTitle(body, '教室');
    if (room === null) {
      return;
    }
    // Kotlin: room.html().split(Regex("(?:&nbsp;)+"), limit = 2)
    // JavaScript 的 split 没有 limit 参数, 这里按 Kotlin 的 limit=2 语义切:
    // 第一刀之前的部分归第一段, 其余全部 (含后续分隔符) 归第二段。
    // Jsoup 的 Element.html() 会把字面 U+00A0 归一化成 &nbsp; 实体输出,
    // SimpleHtml 的 html() 返回原始源码切片, 所以这里要先做同样的归一化。
    const normalized: string = room.html().split(' ').join('&nbsp;');
    const chunks: string[] = normalized.split(new RegExp('(?:&nbsp;)+'));
    const parts: string[] = [];
    if (chunks.length >= 1) {
      parts.push(htmlToText(chunks[0]).trim());
    }
    if (chunks.length >= 2) {
      parts.push(htmlToText(chunks.slice(1).join('&nbsp;')).trim());
    }
    if (parts.length !== 2) {
      return;
    }
    // Kotlin 的 removeSurrounding("[", "]") 要求两端同时存在才裁掉, 缺一不动。
    const location: string = qzRemoveSurrounding(
      ustbElementsText(body, '上课地点').trim(), '[', ']');
    qzSetElementText(room, location + parts[0]);
    qzRemoveByTitle(body, '节次');
    qzAppendTitleFont(body, '周次', parts[1]);
    super.convert(day, nodeCount, qzSerializeChildren(body), courseList);
  }
}

/** The first element carrying the given title attribute. */
function firstTitle(root: SimpleHtmlElement, title: string): SimpleHtmlElement | null {
  const elements: SimpleHtmlElement[] = root.getElementsByAttributeValue('title', title);
  return elements.length > 0 ? elements[0] : null;
}

/**
 * 所有命中元素的合并文本 (Jsoup Elements.text(): 用一个空格连接各元素文本)。
 * Android 取的是 getElementsByAttributeValue(...).text(), 即全部元素的合并文本。
 */
function ustbElementsText(root: SimpleHtmlElement, title: string): string {
  const parts: string[] = [];
  for (const element of root.getElementsByAttributeValue('title', title)) {
    parts.push(jsoupText(element));
  }
  return parts.join(' ');
}

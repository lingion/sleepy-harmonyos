import { JwProtocol } from './JwProtocol';
import { JwNwpuPostSourceMetadata } from './JwNwpuPostSourceMetadata';
import { JwUndergradBHtmlParser } from './JwUndergradBHtmlParser';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * 对应 Android data/jw/JwSourceTableName.kt (object)。
 * Optional source name, used only when seeding a fresh import confirmation.
 */
export class JwSourceTableName {
  private constructor() {
  }

  static resolve(source: string, type: string | null, schoolName: string): string | null {
    if (type === JwProtocol.TYPE_NWPU_POST) {
      return JwNwpuPostSourceMetadata.tableName(source);
    }
    if (type === JwProtocol.TYPE_SHU2024) {
      return new JwUndergradBHtmlParser(source, type).tableName();
    }
    if (type === JwProtocol.TYPE_WIST) {
      if (!schoolName.includes('武汉船舶职业技术学院')) {
        return null;
      }
      const classes: string[] = JwSourceTableName.wistClasses(source);
      if (classes.length === 0) {
        return null;
      }
      return '武船' + classes.join(',') + '课表';
    }
    return null;
  }

  /**
   * Android 选择器 `td[data-role=item] .mtt_arrange_item .mtt_item_bjmc`。
   * SimpleHtml 的 selectFirst 不支持属性存在选择与后代链, 这里按层级手工走树。
   */
  private static wistClasses(source: string): string[] {
    const doc: SimpleHtmlElement = parseHtml(source);
    const out: string[] = [];
    for (const td of doc.getElementsByTag('td')) {
      if (td.attributes['data-role'] !== 'item') {
        continue;
      }
      // .mtt_item_bjmc 在 td 内任意层级都可命中, 但必须挂在 .mtt_arrange_item 祖先之下。
      for (const bjmc of td.getElementsByClass('mtt_item_bjmc')) {
        if (!JwSourceTableName.hasAncestorClass(bjmc, td, 'mtt_arrange_item')) {
          continue;
        }
        const text: string = bjmc.text().trim();
        if (text.length > 0 && !out.includes(text)) {
          out.push(text);
        }
      }
    }
    // Android: .map { it.text().trim() }.filter { it.isNotEmpty() }.distinct().sorted()
    out.sort();
    return out;
  }

  /** element 到 boundary(含)的祖先链上是否出现目标 class。 */
  private static hasAncestorClass(element: SimpleHtmlElement, boundary: SimpleHtmlElement,
    className: string): boolean {
    let cursor: SimpleHtmlElement | null = element;
    while (cursor !== null) {
      const cls: string = cursor.attributes['class'] === undefined ? '' : cursor.attributes['class'];
      const names: string[] = cls.split(' ');
      for (const name of names) {
        if (name === className) {
          return true;
        }
      }
      if (cursor === boundary) {
        return false;
      }
      cursor = cursor.parent;
    }
    return false;
  }
}

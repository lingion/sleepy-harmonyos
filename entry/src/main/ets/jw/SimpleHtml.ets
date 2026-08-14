/**
 * Minimal HTML parser utility — replaces Jsoup for ArkTS/HarmonyOS.
 * Only implements the subset needed by JW parsers:
 *   - getElementById()
 *   - getElementsByTag()
 *   - getElementsByClass()
 *   - getElementsByAttributeValue()
 *   - text() / html() / eachText()
 *   - selectFirst() CSS selector (subset)
 *
 * Designed to match Jsoup behavior for the HTML patterns produced
 * by Chinese university 教务 systems (QZ/ZF/URP table layouts).
 */

export class SimpleHtmlElement {
  tag: string = '';
  attributes: Record<string, string> = {};
  children: SimpleHtmlElement[] = [];
  textContent: string = '';
  parent: SimpleHtmlElement | null = null;

  /** Full inner HTML (raw substring from original source) */
  private _rawHtml: string = '';

  /** Position in source right after the opening '>' tag — set during parse */
  private _contentStart: number = -1;

  get id(): string {
    return this.attributes['id'] ?? '';
  }

  get className(): string {
    return this.attributes['class'] ?? '';
  }

  /** @internal Set by the parser when opening tag is consumed */
  _setContentStart(pos: number): void {
    this._contentStart = pos;
  }

  /** @internal Set by the parser when closing tag is found */
  _captureRawHtml(fullSource: string, contentEnd: number): void {
    if (this._contentStart >= 0 && contentEnd > this._contentStart) {
      this._rawHtml = fullSource.substring(this._contentStart, contentEnd);
    }
  }

  /** Inner HTML — raw content between start and end tag */
  html(): string {
    return this._rawHtml;
  }

  /** Visible text (depth-first, no HTML tags) */
  text(): string {
    if (this.children.length === 0) {
      // For leaf text nodes, return trimmed textContent
      return this.textContent.trim();
    }
    // For element nodes, collect text from all descendants
    const parts: string[] = [];
    this._collectText(parts);
    return parts.join('').trim();
  }

  /** @internal DFS text collection */
  private _collectText(parts: string[]): void {
    for (const child of this.children) {
      if (child.tag === '') {
        // Text node
        parts.push(child.textContent);
      } else {
        child._collectText(parts);
      }
    }
  }

  /** Run block on each direct child's text() — matches Jsoup Elements.eachText() */
  eachText(): string[] {
    return this.children.map(c => c.text());
  }

  getElementById(id: string): SimpleHtmlElement | null {
    return findById(this, id);
  }

  getElementsByTag(tag: string): SimpleHtmlElement[] {
    const result: SimpleHtmlElement[] = [];
    const lower = tag.toLowerCase();
    if (this.tag.toLowerCase() === lower) {
      result.push(this);
    }
    for (const c of this.children) {
      const sub = c.getElementsByTag(tag);
      for (const s of sub) {
        result.push(s);
      }
    }
    return result;
  }

  getElementsByClass(className: string): SimpleHtmlElement[] {
    const result: SimpleHtmlElement[] = [];
    if (hasClass(this.className, className)) {
      result.push(this);
    }
    for (const c of this.children) {
      const sub = c.getElementsByClass(className);
      for (const s of sub) {
        result.push(s);
      }
    }
    return result;
  }

  getElementsByAttributeValue(attr: string, value: string): SimpleHtmlElement[] {
    const result: SimpleHtmlElement[] = [];
    if (this.attributes[attr] === value) {
      result.push(this);
    }
    for (const c of this.children) {
      const sub = c.getElementsByAttributeValue(attr, value);
      for (const s of sub) {
        result.push(s);
      }
    }
    return result;
  }

  /** Convenience: find the <head> element (Jsoup Document.head() equivalent) */
  head(): SimpleHtmlElement | null {
    const heads = this.getElementsByTag("head");
    return heads.length > 0 ? heads[0] : null;
  }

  /** Convenience: find the <body> element (Jsoup Document.body() equivalent) */
  body(): SimpleHtmlElement | null {
    const bodies = this.getElementsByTag("body");
    return bodies.length > 0 ? bodies[0] : null;
  }

  /** Minimal CSS selector support: "#id", ".classname", "tag.classname", "[attr*=val]" */
  selectFirst(selector: string): SimpleHtmlElement | null {
    const s = selector.trim();
    if (s.startsWith('#')) {
      return getElementByIdAll(this, s.slice(1));
    }
    if (s.startsWith('.')) {
      const cls = s.slice(1);
      const all = this.getElementsByClass(cls);
      return all.length > 0 ? all[0] : null;
    }
    if (s.startsWith('[') && s.endsWith(']')) {
      const inner = s.slice(1, -1);
      if (inner.includes('*=')) {
        const parts = inner.split('*=');
        const attr = parts[0].trim();
        const val = parts[1].replace(/"/g, '').replace(/'/g, '');
        return findByAttrContains(this, attr, val);
      }
    }
    // Tag.class e.g. "table.el-table__body"
    const dotIdx = s.indexOf('.');
    if (dotIdx >= 0) {
      const tag = s.slice(0, dotIdx);
      const cls = s.slice(dotIdx + 1);
      const all = this.getElementsByTag(tag);
      for (const el of all) {
        if (hasClass(el.className, cls)) {
          return el;
        }
      }
    }
    return null;
  }
}

// ─── Internal helpers ──────────────────────────────────────

function hasClass(className: string, target: string): boolean {
  if (!className) {
    return false;
  }
  const classes = className.split(/\s+/);
  for (const c of classes) {
    if (c === target) {
      return true;
    }
  }
  return false;
}

function findById(root: SimpleHtmlElement, id: string): SimpleHtmlElement | null {
  if (root.attributes['id'] === id) {
    return root;
  }
  for (const c of root.children) {
    const found = findById(c, id);
    if (found) {
      return found;
    }
  }
  return null;
}

function getElementByIdAll(root: SimpleHtmlElement, id: string): SimpleHtmlElement | null {
  return findById(root, id);
}

function findByAttrContains(root: SimpleHtmlElement, attr: string, val: string): SimpleHtmlElement | null {
  const attrVal = root.attributes[attr];
  if (attrVal !== undefined && attrVal.includes(val)) {
    return root;
  }
  for (const c of root.children) {
    const found = findByAttrContains(c, attr, val);
    if (found) {
      return found;
    }
  }
  return null;
}

/**
 * Strip all HTML tags from a string, returning plain text.
 *
 * Jsoup equivalent: Jsoup.clean(html, Whitelist.none())
 * Used for extracting visible text from raw HTML snippets.
 */
export function cleanTag(html: string): string {
  if (!html) {
    return '';
  }
  // Remove all HTML tags and their content for script/style
  let result = html
    .replace(/<script[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<style[^>]*>[\s\S]*?<\/style>/gi, '')
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;/gi, "'")
    .replace(/&\w+;/g, '')  // remaining HTML entities
    .replace(/\s+/g, ' ')
    .trim();
  return result;
}

/**
 * Parse a simple HTML string into a SimpleHtmlElement tree.
 * This is a lightweight parser sufficient for table-based course pages
 * produced by Chinese university 教务 systems.
 */
export function parseHtml(html: string): SimpleHtmlElement {
  const root = new SimpleHtmlElement();
  root.tag = '#root';
  const stack: SimpleHtmlElement[] = [root];
  const len = html.length;
  let i = 0;

  while (i < len) {
    if (html[i] === '<') {
      // Comment: <!-- ... -->
      if (i + 3 < len && html[i + 1] === '!' && html[i + 2] === '-' && html[i + 3] === '-') {
        const end = html.indexOf('-->', i + 4);
        i = end >= 0 ? end + 3 : len;
        continue;
      }
      // DOCTYPE
      if (i + 1 < len && (html[i + 1] === '!' || html[i + 1] === '?')) {
        const gt = html.indexOf('>', i + 2);
        i = gt >= 0 ? gt + 1 : len;
        continue;
      }
      // Closing tag: </tag>
      if (i + 1 < len && html[i + 1] === '/') {
        const gt = html.indexOf('>', i + 2);
        const tagName = html.slice(i + 2, gt >= 0 ? gt : len).trim().toLowerCase();
        const closeEnd = gt >= 0 ? gt + 1 : len;

        if (stack.length > 1) {
          const top = stack[stack.length - 1];
          if (top.tag === tagName) {
            // Capture raw inner HTML: from content start to position right before </tag>
            top._captureRawHtml(html, i);
            stack.pop();
          }
        }
        i = closeEnd;
        continue;
      }
      // Opening tag or self-closing
      const gt = html.indexOf('>', i + 1);
      if (gt < 0) {
        i++;
        continue;
      }
      const tagContent = html.slice(i + 1, gt);
      let tagName = '';
      let attrStr = '';
      const spaceIdx = findFirstSpace(tagContent);
      if (spaceIdx >= 0) {
        tagName = tagContent.slice(0, spaceIdx).toLowerCase();
        attrStr = tagContent.slice(spaceIdx + 1);
      } else {
        tagName = tagContent.toLowerCase();
      }
      const selfClosing = tagContent.endsWith('/') || isVoidElement(tagName);
      const attrs = parseAttributes(attrStr);
      const tagEnd = gt + 1;

      if (selfClosing) {
        const el = new SimpleHtmlElement();
        el.tag = tagName;
        el.attributes = attrs;
        el.parent = stack[stack.length - 1];
        stack[stack.length - 1].children.push(el);
        i = tagEnd;
        continue;
      }

      const el = new SimpleHtmlElement();
      el.tag = tagName;
      el.attributes = attrs;
      el.parent = stack[stack.length - 1];
      el._setContentStart(tagEnd); // content starts after '>'
      stack[stack.length - 1].children.push(el);
      stack.push(el);
      i = tagEnd;
    } else {
      // Text content between tags
      const nextTag = html.indexOf('<', i);
      const text = html.slice(i, nextTag >= 0 ? nextTag : len);
      if (text.length > 0) {
        const current = stack[stack.length - 1];
        // Merge consecutive text nodes
        const lastChild = current.children.length > 0
          ? current.children[current.children.length - 1]
          : null;
        if (lastChild !== null && lastChild.tag === '') {
          lastChild.textContent += text;
        } else {
          const textNode = new SimpleHtmlElement();
          textNode.tag = '';
          textNode.textContent = text;
          textNode.parent = current;
          current.children.push(textNode);
        }
      }
      i = nextTag >= 0 ? nextTag : len;
    }
  }

  return root;
}

function findFirstSpace(s: string): number {
  for (let idx = 0; idx < s.length; idx++) {
    const c = s[idx];
    if (c === ' ' || c === '\t' || c === '\n' || c === '\r') {
      return idx;
    }
  }
  return -1;
}

function isVoidElement(tag: string): boolean {
  const lower = tag.toLowerCase();
  switch (lower) {
    case 'br':
    case 'hr':
    case 'img':
    case 'input':
    case 'meta':
    case 'link':
    case 'area':
    case 'base':
    case 'col':
    case 'embed':
    case 'source':
    case 'track':
    case 'wbr':
      return true;
    default:
      return false;
  }
}

function parseAttributes(attrStr: string): Record<string, string> {
  const attrs: Record<string, string> = {};
  const trimmed = attrStr.trim();
  if (trimmed.length === 0) {
    return attrs;
  }

  // Match key="value" or key='value' or key (boolean attribute)
  const regex = /([a-zA-Z_:][a-zA-Z0-9_:.-]*)\s*(=\s*("[^"]*"|'[^']*'|[^\s>]*))?/g;
  let m: RegExpExecArray | null;
  while ((m = regex.exec(attrStr)) !== null) {
    const key = m[1].toLowerCase();
    let value = m[3];
    if (value === undefined) {
      value = key; // boolean attribute
    } else {
      // Strip surrounding quotes
      if ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'"))) {
        value = value.slice(1, -1);
      }
    }
    attrs[key] = value;
  }
  return attrs;
}
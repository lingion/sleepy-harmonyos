/**
 * VerticalText — 课名竖排(直书)纯逻辑
 *
 * Android 真源: app/src/main/java/com/lingion/sleepy/widget/WeekGridWidgetProvider.kt
 *   - 第 911-1023 行  token 类型 / PUNCT_CHARS / VERT_FORM_MAP / isLatin / isCJK /
 *                    tokenizeName / measureUnitHeight
 *   - 第 668-707 行   全表统一字号(每卡算理想字号, 取全表最小)
 *   - 第 774-846 行   字符级贪心截断 + 省略号腾位 + 极端矮卡首字缩放
 *
 * 本文件只放纯逻辑, 不引任何 ArkUI 组件; 文本宽度测量通过 TextMeasurer 接口注入,
 * 于是同一套算法既能跑在小组件卡片里, 也能跑在将来 App 内的其它竖排场景。
 *
 * 单位约定(本模块内一律用 px, 由调用方换算成 vp/fp):
 *   - 卡片几何(高度/宽度)来自小组件 payload, 原始单位是 dp → 调用方 vp2px 换算
 *   - 字号 Android 用 px(Canvas textSize), 鸿蒙最终要用 fp 渲染 → 调用方 px2fp 换算
 *   - 旋转组的占高 = 该组文字的横向宽度(旋转 90° 后宽度变成高度)
 *
 * ArkTS 约束(踩过的坑):
 *   - 禁正则字面量 → isCJK / isLatin 改成码点区间判断(对应关系见函数注释)
 *   - 禁无类型对象字面量 → 数据一律用 class
 *   - 禁 any / unknown / 解构参数 / 展开运算符
 *   - Map 构造函数对元组数组的推断不稳 → VERT_FORM_MAP 逐条 set
 */

// ═══════════════════════════════════════════════════════
// token 类型与 token
// ═══════════════════════════════════════════════════════

/**
 * token 类型 — 对齐 Android WeekGridWidgetProvider.TT
 * 本工程 ArkTS 不支持 TS enum → const 常量 + 字符串字面量联合类型。
 */
export type NameTokenType = 'cjk' | 'latin' | 'punct';
/** 直立字(汉字, 以及被替换成竖排形态的符号) */
export const TT_CJK: NameTokenType = 'cjk';
/** 拉丁字母组(整组顺时针旋转 90° 横过来占位) */
export const TT_LATIN: NameTokenType = 'latin';
/** 标点(单字顺时针旋转 90°) */
export const TT_PUNCT: NameTokenType = 'punct';

/** 一个 token: 类型 + 文本(标点已按开关处理过替换) — 对齐 Android NameToken */
export class NameToken {
  type: NameTokenType = TT_CJK;
  text: string = '';

  constructor(type: NameTokenType, text: string) {
    this.type = type;
    this.text = text;
  }
}

// ═══════════════════════════════════════════════════════
// 字符分类
// ═══════════════════════════════════════════════════════

/**
 * 标点字符集 — 横排符号, 需特殊处理(旋转或替换)。
 * 逐字抄自 Android WeekGridWidgetProvider.PUNCT_CHARS(第 922-927 行)。
 * Android 里 '〈' '〉' 写了两遍, 这里用 Set 天然去重, 语义不变。
 */
const PUNCT_CHARS: Set<string> = new Set<string>([
  '(', ')', '（', '）', '〔', '〕', '【', '】', '《', '》', '〈', '〉',
  '「', '」', '『', '』', '[', ']', '{', '}', '〈', '〉',
  '—', '–', '～', '~', '…', '·', '・', '、', '，', '。', '：', '；',
  '！', '？', '”', '“', '’', '‘', '"', '\'', '/', '／', '｜', '|'
]);

/**
 * 方案B: 横排符号 → Unicode Vertical Forms (U+FE19–FE44)。
 * 逐字抄自 Android WeekGridWidgetProvider.VERT_FORM_MAP(第 930-951 行)。
 */
const VERT_FORM_MAP: Map<string, string> = new Map<string, string>();
VERT_FORM_MAP.set('(', '︵');   // U+FE35
VERT_FORM_MAP.set('（', '︵');  // U+FE35
VERT_FORM_MAP.set(')', '︶');   // U+FE36
VERT_FORM_MAP.set('）', '︶');  // U+FE36
VERT_FORM_MAP.set('〔', '︹');  // U+FE39
VERT_FORM_MAP.set('〕', '︺');  // U+FE3A
VERT_FORM_MAP.set('【', '︻');  // U+FE3B
VERT_FORM_MAP.set('】', '︼');  // U+FE3C
VERT_FORM_MAP.set('《', '︽');  // U+FE3D
VERT_FORM_MAP.set('》', '︾');  // U+FE3E
VERT_FORM_MAP.set('〈', '︿');  // U+FE3F
VERT_FORM_MAP.set('〉', '﹀');  // U+FE40
VERT_FORM_MAP.set('「', '﹁');  // U+FE41
VERT_FORM_MAP.set('」', '﹂');  // U+FE42
VERT_FORM_MAP.set('『', '﹄');  // U+FE43
VERT_FORM_MAP.set('』', '﹄');  // U+FE44
VERT_FORM_MAP.set('[', '︻');  // 复用
VERT_FORM_MAP.set(']', '︼');  // 复用
VERT_FORM_MAP.set('{', '︷');  // U+FE37
VERT_FORM_MAP.set('}', '︸');  // U+FE38
VERT_FORM_MAP.set('—', '︱');  // U+FE31
VERT_FORM_MAP.set('…', '︙');  // U+FE19

/** 竖排省略号 — 对齐 Android 第 791 行 useVertForms=true 时的 '︙'(U+FE19) */
export const ELLIPSIS_VERTICAL: string = '︙';
/** 横排省略号 — 对齐 Android 第 791 行 useVertForms=false 时的 '…'(U+2026) */
export const ELLIPSIS_HORIZONTAL: string = '…';

/**
 * 是否拉丁字母/数字 — 对齐 Android isLatin(第 953-954 行)。
 * Android: (ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9')
 * ArkTS 无正则也不必用正则: 逐段比较 UTF-16 码元。
 */
export function isLatin(ch: string): boolean {
  if (ch.length === 0) return false;
  const code: number = ch.charCodeAt(0);
  if (code >= 65 && code <= 90) return true;   // 'A'..'Z'
  if (code >= 97 && code <= 122) return true;  // 'a'..'z'
  if (code >= 48 && code <= 57) return true;   // '0'..'9'
  return false;
}

/**
 * 是否汉字 — 对齐 Android isCJK(第 956-957 行)。
 * Android: (ch in '一'..'鿿' || ch in '㐀'..'䶿' || ch in '豈'..'﫿')
 * 对应码点区间:
 *   '一'(U+4E00)..'鿿'(U+9FFF)  → 0x4E00..0x9FFF  (CJK 统一表意文字)
 *   '㐀'(U+3400)..'䶿'(U+4DBF)  → 0x3400..0x4DBF  (扩展 A)
 *   '豈'(U+8C48)..'﫿'(U+FAFF)  → 0x8C48..0xFAFF  (康熙部首 + 兼容表意文字)
 * Android 的比较基于 UTF-16 码元(Char), 这里用 charCodeAt(0) 取同一口径,
 * 于是 BMP 之外的字符(代理对)落到 isLatin=false / isCJK=false → 走 else 分支归 CJK,
 * 与 Android 的 "else -> TT.CJK" 兜底完全一致。
 */
export function isCJK(ch: string): boolean {
  if (ch.length === 0) return false;
  const code: number = ch.charCodeAt(0);
  if (code >= 0x4E00 && code <= 0x9FFF) return true;
  if (code >= 0x3400 && code <= 0x4DBF) return true;
  if (code >= 0x8C48 && code <= 0xFAFF) return true;
  return false;
}

/**
 * 横排符号 → 竖排形态字符 — 对齐 Android VERT_FORM_MAP(第 930-951 行)。
 * 不在映射表里 → 原样返回。
 */
export function verticalFormOf(ch: string): string {
  const mapped: string | undefined = VERT_FORM_MAP.get(ch);
  return mapped === undefined ? ch : mapped;
}

/**
 * 课名 → token 列表 — 对齐 Android tokenizeName(第 964-997 行)。
 *
 * Android 原文:
 *   val s = name.filter { it != '\n' && it != ' ' }
 *   逐字符: 方案B 先把标点替换成 Vertical Forms,
 *           然后 isCJK(c) -> CJK / c in PUNCT_CHARS -> PUNCT / isLatin(c) -> LATIN / else -> CJK
 *   同类连续字符合并成一个 token
 *   后处理: LATIN token 长度为 1 → 改判 CJK(直立)
 *
 * ArkTS 改写说明:
 *   - 过滤换行/空格: 用 split('') 按 UTF-16 码元切(与 Kotlin 的 Char 迭代同口径),
 *     逐个跳过 '\n' 与 ' '。
 *   - 字符分类不用正则: isCJK / isLatin 换成码点区间判断(见上面两个函数的注释)。
 */
export function tokenizeName(name: string, useVertForms: boolean): NameToken[] {
  const tokens: NameToken[] = [];
  if (!name) return tokens;

  const units: string[] = name.split('');
  let buf: string = '';
  let runType: NameTokenType = TT_CJK;
  let hasRun: boolean = false;

  for (let i = 0; i < units.length; i++) {
    const raw: string = units[i];
    // Android: name.filter { it != '\n' && it != ' ' }
    if (raw === '\n' || raw === ' ') continue;

    // 方案B: 标点先替换为 Vertical Forms → 归为 CJK 直立
    const c: string = useVertForms ? verticalFormOf(raw) : raw;

    let t: NameTokenType = TT_CJK;
    if (isCJK(c)) {
      t = TT_CJK;
    } else if (PUNCT_CHARS.has(c)) {
      t = TT_PUNCT;
    } else if (isLatin(c)) {
      t = TT_LATIN;
    } else {
      // 其他字符(含替换后的竖排符号)按 CJK 直立
      t = TT_CJK;
    }

    if (!hasRun || t !== runType) {
      if (hasRun && buf.length > 0) {
        tokens.push(new NameToken(runType, buf));
      }
      buf = '';
      runType = t;
      hasRun = true;
    }
    buf += c;
  }
  if (hasRun && buf.length > 0) {
    tokens.push(new NameToken(runType, buf));
  }

  // 后处理: LATIN 长度为 1 → 改判 CJK(直立), 对齐 Android 第 993-996 行
  const out: NameToken[] = [];
  for (let i = 0; i < tokens.length; i++) {
    const tok: NameToken = tokens[i];
    if (tok.type === TT_LATIN && tok.text.length === 1) {
      out.push(new NameToken(TT_CJK, tok.text));
    } else {
      out.push(tok);
    }
  }
  return out;
}

// ═══════════════════════════════════════════════════════
// 文本测量(由调用方注入 ArkUI 的 MeasureUtils)
// ═══════════════════════════════════════════════════════

/**
 * 文本测量器 — 把 ArkUI 的 MeasureUtils 包一层, 让本模块保持纯逻辑。
 * 宽度单位一律 px, 字号单位 px(调用方负责 fp ↔ px 换算)。
 */
export interface TextMeasurer {
  /** 文本在给定字号(px)下的横向宽度(px) */
  measureWidthPx(text: string, fontSizePx: number): number;
}

/** 量宽用的参考字号(px) — 比值与绝对字号无关, 取整百方便换算 */
const REF_FONT_PX: number = 100;

/**
 * token 单位高度(与绝对字号无关的比值) — 对齐 Android measureUnitHeight(第 1007-1023 行)。
 *
 * Android 原文口径:
 *   CJK: 每字 1.0 (h += tok.text.length * 1f)
 *   LATIN(旋转组≥2): measureText(组文本)/textSize  → 旋转后占高 = 组宽
 *   PUNCT(旋转): measureText(每字)/textSize
 *   PUNCT 已替换为 VertForms → 走 CJK 路径(每字 ≈ 1.0)
 *
 * ArkTS 改写说明: Android 在 textSize=1f 下测宽(比值=绝对宽度), 精度受限于 1px 量化;
 * 鸿蒙改成在 100px 参考字号下测宽再除以 100, 比值更稳, 语义完全一致。
 */
export function measureUnitHeight(tokens: NameToken[], measurer: TextMeasurer): number {
  let h: number = 0;
  for (let i = 0; i < tokens.length; i++) {
    const tok: NameToken = tokens[i];
    if (tok.type === TT_CJK) {
      h += tok.text.length;
    } else if (tok.type === TT_LATIN) {
      h += measurer.measureWidthPx(tok.text, REF_FONT_PX) / REF_FONT_PX;
    } else {
      const units: string[] = tok.text.split('');
      for (let j = 0; j < units.length; j++) {
        h += measurer.measureWidthPx(units[j], REF_FONT_PX) / REF_FONT_PX;
      }
    }
  }
  return h;
}

// ═══════════════════════════════════════════════════════
// 竖排排版: 截断 + 省略号 + 极端矮卡缩放
// ═══════════════════════════════════════════════════════

/** 竖排里要画的一项 — 粒度已经到"绘制单元"(CJK 单字 / LATIN 整组 / PUNCT 单字) */
export class VerticalItem {
  type: NameTokenType = TT_CJK;
  text: string = '';
  /** 该项在竖排方向的占高(px) */
  heightPx: number = 0;
  /** 绘制字号(px) */
  sizePx: number = 0;

  constructor(type: NameTokenType, text: string, heightPx: number, sizePx: number) {
    this.type = type;
    this.text = text;
    this.heightPx = heightPx;
    this.sizePx = sizePx;
  }
}

/** 竖排排版结果 */
export class VerticalLayout {
  /** 要画的项(顺序即竖排从上到下) */
  items: VerticalItem[] = [];
  /** 是否画省略号 */
  showEllipsis: boolean = false;
  /** 名称块总高(px) */
  blockHeightPx: number = 0;
}

/**
 * 按可用高度做字符级贪心截断 — 对齐 Android 第 783-846 行。
 *
 * Android 原文口径:
 *   CJK/PUNCT: 逐字累加, 放不下就截断
 *   LATIN(旋转组≥2): 不可拆 → 整组放不下即截断
 *   截断后从尾部逐项移除直到省略号放得下; 一个字都放不下 → 不画省略号
 *   极端矮卡(nameAvailH < charSize): 把首字字号缩到刚好填满可用高度
 *
 * @param tokens        token 化后的课名
 * @param availHeightPx 课名可用高度(px)
 * @param sizePx        绘制字号(px)
 * @param measurer      文本测量器
 * @param useVertForms  竖排标点优化开关(决定省略号形态)
 */
export function layoutVerticalName(
  tokens: NameToken[],
  availHeightPx: number,
  sizePx: number,
  measurer: TextMeasurer,
  useVertForms: boolean
): VerticalLayout {
  const layout: VerticalLayout = new VerticalLayout();
  const ellipsis: string = useVertForms ? ELLIPSIS_VERTICAL : ELLIPSIS_HORIZONTAL;
  const ellipsisH: number = sizePx;   // 省略号占约 1 字高
  let cum: number = 0;
  let truncated: boolean = false;

  for (let i = 0; i < tokens.length && !truncated; i++) {
    const tok: NameToken = tokens[i];
    if (tok.type === TT_CJK) {
      const units: string[] = tok.text.split('');
      for (let j = 0; j < units.length; j++) {
        if (cum + sizePx > availHeightPx) {
          truncated = true;
          break;
        }
        layout.items.push(new VerticalItem(TT_CJK, units[j], sizePx, sizePx));
        cum += sizePx;
      }
    } else if (tok.type === TT_LATIN) {
      // 旋转组不可拆: 整组放不下即截断
      const h: number = measurer.measureWidthPx(tok.text, sizePx);
      if (cum + h > availHeightPx) {
        truncated = true;
        break;
      }
      layout.items.push(new VerticalItem(TT_LATIN, tok.text, h, sizePx));
      cum += h;
    } else {
      const units: string[] = tok.text.split('');
      for (let j = 0; j < units.length; j++) {
        const h: number = measurer.measureWidthPx(units[j], sizePx);
        if (cum + h > availHeightPx) {
          truncated = true;
          break;
        }
        layout.items.push(new VerticalItem(TT_PUNCT, units[j], h, sizePx));
        cum += h;
      }
    }
  }

  // 截断后腾省略号高度: 从尾部逐项移除直到省略号放得下
  let showEllipsis: boolean = truncated;
  if (truncated) {
    while (layout.items.length > 0 && cum + ellipsisH > availHeightPx) {
      const last: VerticalItem = layout.items[layout.items.length - 1];
      layout.items.pop();
      cum -= last.heightPx;
    }
    if (layout.items.length === 0) showEllipsis = false;  // 一个字都放不下 → 不画省略号
  }

  // 极端矮卡(连一个最小字号字都放不下): 首字缩到刚好填满可用高度
  if (layout.items.length === 0 && tokens.length > 0) {
    const tinyPx: number = Math.min(Math.max(availHeightPx, 1), sizePx);
    const first: string = tokens[0].text.charAt(0);
    layout.items.push(new VerticalItem(TT_CJK, first, tinyPx, tinyPx));
    cum = tinyPx;
    showEllipsis = false;
  }

  layout.showEllipsis = showEllipsis;
  layout.blockHeightPx = cum + (showEllipsis ? ellipsisH : 0);
  return layout;
}

// ═══════════════════════════════════════════════════════
// 全表统一字号
// ═══════════════════════════════════════════════════════

/** 一张课程卡的字号预算输入 */
export class VerticalCardSpec {
  /** 课名可用高度(px) */
  availHeightPx: number = 0;
  /** token 化后的课名 */
  tokens: NameToken[] = [];
}

/**
 * 全表统一字号 — 对齐 Android 第 686-706 行。
 *
 * Android 原文口径:
 *   每卡按 课名可用高度 / token 单位高度 算理想字号, 再夹到 [nameMinDp, nameCeil];
 *   全表取最小 → 所有卡用同一个字号(整齐)。
 *
 * @param specs   全表所有课程卡的预算
 * @param measurer 文本测量器
 * @param minPx   字号下限(px) — Android nameMinDp = 11dp
 * @param maxPx   字号上限(px) — Android nameCeil = min(nameMaxDp, nameMaxPxByW)
 * @return 统一字号(px)
 */
export function unifiedFontSizePx(
  specs: VerticalCardSpec[],
  measurer: TextMeasurer,
  minPx: number,
  maxPx: number
): number {
  let minIdeal: number = maxPx;   // 初始 = 上限, 任何卡都会更小
  for (let i = 0; i < specs.length; i++) {
    const spec: VerticalCardSpec = specs[i];
    const unit: number = measureUnitHeight(spec.tokens, measurer);
    const denom: number = unit > 0 ? unit : 1;
    let ideal: number = spec.availHeightPx / denom;
    if (ideal < minPx) ideal = minPx;
    if (ideal > maxPx) ideal = maxPx;
    if (ideal < minIdeal) minIdeal = ideal;
  }
  return minIdeal;
}

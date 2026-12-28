/**
 * GridCardTextLayout — 网格卡片文字(课程名/副信息)的几何, 纯逻辑无 ArkUI 依赖。
 *
 * 1:1 移植安卓 ui/component/GridCardText.kt 的 GridCardTextLayout object
 * (932c0c43c/#576): subMaxHeight/tops/left/align。单位与安卓一致: 高度/宽度用 px
 * (本端按 vp 调用即可, 两端只做整数运算, 语义等价), x/y 取值范围 [0, 1]。
 */

/** 引入行数设置之前副信息的固定行数; 这个高度以内副信息永远优先于课程名。 */
const GUARANTEED_SUB_LINES: number = 2;

export class GridCardTextTops {
  name: number = 0;
  sub: number = 0;
}

/** 副信息可用高度: 行数调大后也给课程名留出一行; 两行以内不受限, 与原行为一致。 */
export function subMaxHeight(height: number, maxLines: number, nameLineHeight: number, subLineHeight: number): number {
  if (maxLines <= GUARANTEED_SUB_LINES) {
    return height;
  }
  const leavingName: number = height - Math.ceil(nameLineHeight);
  const guaranteed: number = Math.ceil(subLineHeight) * GUARANTEED_SUB_LINES;
  const value: number = Math.max(leavingName, guaranteed);
  return Math.min(Math.max(value, 0), height);
}

/** resolveMeasuredHeights 的输出: 两段文字各自实际占用的高度 (已按可用空间收口)。 */
export class GridCardTextMeasuredHeights {
  name: number = 0;
  sub: number = 0;
}

/**
 * 用测量得到的实际高度(而非"最多能放几行"的行数上限乘行高估算)算两段文字各自占用的高度。
 *
 * 对齐安卓 GridCardText.kt 的 Layout 测量顺序(932c0c43c/#576): 副信息先量, 可用高度按
 * [subMaxHeight] 收口(行数调大后仍给课程名留一行); 课程名再用剩余高度量, 两者的测量结果都要
 * 先夹到各自的可用高度里 — 对应安卓 Compose 的 Constraints.maxHeight 收口(Placeable 的高度
 * 不会超过测量时给的 maxHeight, 即使实际文字内容更高)。
 *
 * [measuredNameHeight]/[measuredSubHeight] 必须来自对同一组字号/行高/宽度/行数上限的真实测量
 * (如 MeasureUtils.measureTextSize 的结果), 不能是按行数估算的值 — 这正是本函数要解决的缺陷:
 * 调用方曾经把"最多能放几行"的上限(如 6)当成实际行数喂给 [tops], 高卡片里只有一行的课程名被
 * 当成多行, 剩余高度算成 0, 课程名从居中跳到卡片顶端。
 */
export function resolveMeasuredHeights(
  height: number,
  measuredNameHeight: number,
  measuredSubHeight: number,
  hasSub: boolean,
  subMaxLines: number,
  nameLineHeight: number,
  subLineHeight: number,
): GridCardTextMeasuredHeights {
  const out: GridCardTextMeasuredHeights = new GridCardTextMeasuredHeights();
  const clampedName: number = Math.min(Math.max(measuredNameHeight, 0), height);
  if (!hasSub) {
    out.name = clampedName;
    out.sub = 0;
    return out;
  }
  const subAvail: number = subMaxHeight(height, subMaxLines, nameLineHeight, subLineHeight);
  out.sub = Math.min(Math.max(measuredSubHeight, 0), subAvail);
  const nameAvail: number = Math.max(height - out.sub, 0);
  out.name = Math.min(Math.max(measuredNameHeight, 0), nameAvail);
  return out;
}

/**
 * 两段文字的顶边。位置更靠上的一段排在上面, 相同则课程名在上;
 * 剩余高度按各自的比例分配, 因此任何取值下两段都不重叠, 也不超出卡片。
 */
export function tops(height: number, nameHeight: number, subHeight: number, nameY: number, subY: number): GridCardTextTops {
  const slack: number = Math.max(height - nameHeight - subHeight, 0);
  const nameOffset: number = Math.round(slack * nameY);
  const subOffset: number = Math.round(slack * subY);
  const out: GridCardTextTops = new GridCardTextTops();
  if (subY >= nameY) {
    out.name = nameOffset;
    out.sub = subOffset + nameHeight;
  } else {
    out.name = nameOffset + subHeight;
    out.sub = subOffset;
  }
  return out;
}

/**
 * 文本框的左边。文本换行后文本框总是占满整行, 直接移动文本框看不出位置变化,
 * 所以按实际笔画范围([inkLeft], [inkRight], 相对文本框)定位。
 */
export function left(width: number, boxWidth: number, inkLeft: number, inkRight: number, x: number): number {
  if (x === 0.5) {
    return Math.round((width - boxWidth) * 0.5);
  }
  const inkWidth: number = Math.min(Math.max(inkRight - inkLeft, 0), width);
  return Math.round((width - inkWidth) * x - inkLeft);
}

/** 多行文字的行间对齐跟随位置: 靠左时左对齐, 靠右时右对齐, 其余居中。 */
export function align(x: number): string {
  if (x < 0.25) {
    return 'left';
  }
  if (x > 0.75) {
    return 'right';
  }
  return 'center';
}

/**
 * 行数上限收口: 取「设置值」与「可用高度按行高能放下几行(向下取整)」中较小的一个, 至少 1 行。
 *
 * 对齐安卓 Text(maxLines=...) 带 Constraints.maxHeight 测量的效果——超出可用高度的行会被
 * 省略号截断, 不会画出设置值允许的全部行数。ArkUI 的 measureTextSize/Text.maxLines 都只接受
 * 一个行数, 没有"按高度收口"的等价参数, 必须先用这个函数算出真正喂给两处的行数上限, 不能让
 * Text 本身按设置值(如 6 行)测量和渲染——矮卡片里稍长的课程名会画出远超卡片高度的行数,
 * 压住副信息、超出卡片边界。
 *
 * 只当上限用: 调用方拿到这个值去测量, 实际占用的高度/行数仍由测量结果决定(可能比这个上限更少,
 * 例如文字本来就很短), 这个函数不产出"实际行数"。
 *
 * @param settingMaxLines 用户设置的行数上限(GridCardTextSpec.maxLines)
 * @param availableHeight 这一段文字实际可用的高度(课程名: 卡片高度; 副信息: subMaxHeight 的结果)
 * @param lineHeight 这一段文字的行高(与测量时传入 measureTextSize 的 lineHeight 同值)
 */
export function clampedMaxLines(settingMaxLines: number, availableHeight: number, lineHeight: number): number {
  const fit: number = Math.max(Math.floor(availableHeight / Math.max(lineHeight, 1)), 1);
  return Math.min(Math.max(settingMaxLines, 1), fit);
}

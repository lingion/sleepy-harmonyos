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

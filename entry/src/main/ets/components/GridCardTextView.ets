/**
 * GridCardTextView — 网格课程卡片两段文字(课程名/副信息)的共享渲染, 普通卡片与冲突簇卡片
 * (CourseTableView.CourseOverlayCard / ConflictCards.ConflictClusterCard) 共用同一份实现,
 * 对齐安卓 ui/component/GridCardText.kt 的 GridCardText composable(932c0c43c/#576)只有一处来源。
 *
 * 位置/行数/字号三项设置通过调用方算好的 nameLines/subLines 与 GridCardTextSpec 的
 * scale/x/y 传入; 几何计算(两段文字的顶边)委托 GridCardTextLayout.tops, 纯函数无副作用。
 *
 * 平台差异: 安卓按实际笔画范围(ink bounds)连续定位水平位置(GridCardTextLayout.left),
 * ArkUI 的 measureTextSize 不支持多行文字的逐行笔画范围, 本端退化为 GridCardTextLayout.align
 * 给出的三档文字对齐(<0.25 左 / >0.75 右 / 其余居中), 默认值 0.5(居中)与安卓完全一致;
 * 非默认 x 时水平位置按三档跳变而非连续滑动, 在 docs/android-parity-v1.1.3.md 中说明。
 */

import { tops, GridCardTextTops, align } from '../utils/GridCardTextLayout';

function textAlignFromX(x: number): TextAlign {
  const a: string = align(x);
  if (a === 'left') {
    return TextAlign.Left;
  }
  if (a === 'right') {
    return TextAlign.Right;
  }
  return TextAlign.Center;
}

@Component
export struct GridCardTextView {
  @Prop name: string = '';
  @Prop sub: string = '';
  @Prop color: string = '#000000';
  /** 副信息文字色; 需要 0.8 透明度叠加时由调用方自行把 alpha 融进色值里传入 (不同调用方取舍不同:
   *  CourseTableView 用 opacity 修饰符, ConflictCards 要求 alpha 必须在色值里, 不能用修饰符,
   *  故由调用方决定, 本组件不强加), 未传则与 color 相同 */
  @Prop subColor: string = '#000000';
  /** 组件级 opacity 修饰符 (CourseTableView 原有 .opacity(0.8) 行为); ConflictCards 传 1,
   *  改由 subColor 自带 alpha */
  @Prop subOpacity: number = 1;
  @Prop strike: TextDecorationType = TextDecorationType.None;
  /** 网格缩放 (effScale) */
  @Prop scale: number = 1;
  /** 卡片内容可用高度, 未乘 scale 的逻辑单位 (与调用方 cardInnerH() 同口径) */
  @Prop innerH: number = 0;
  /** 调用方已按 GridCardTextSpec.maxLines 与可用空间算好的实际行数 */
  @Prop nameLines: number = 6;
  @Prop subLines: number = 2;
  @Prop nameScale: number = 1;
  @Prop subScale: number = 1;
  @Prop nameX: number = 0.5;
  @Prop nameY: number = 0.5;
  @Prop subX: number = 0.5;
  @Prop subY: number = 1;

  build() {
    const hasSub: boolean = this.sub !== '';
    const nameH: number = this.nameLines * 13 * this.nameScale;
    const subH: number = hasSub ? this.subLines * 11 * this.subScale : 0;
    const t: GridCardTextTops = tops(this.innerH, nameH, subH, this.nameY, hasSub ? this.subY : 1);
    Stack({ alignContent: Alignment.TopStart }) {
      Text(this.name)
        .fontSize(10 * this.nameScale * this.scale)
        .lineHeight(13 * this.nameScale * this.scale)
        .fontWeight(600)
        .textAlign(textAlignFromX(this.nameX))
        .fontColor(this.color)
        // 字距唯一例外: 网格课程名保留 0.5, 窄列按词断行
        .letterSpacing(0.5)
        .decoration({ type: this.strike })
        .maxLines(this.nameLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .position({ x: 0, y: t.name * this.scale });
      if (hasSub) {
        Text(this.sub)
          .fontSize(9 * this.subScale * this.scale)
          .lineHeight(11 * this.subScale * this.scale)
          .textAlign(textAlignFromX(this.subX))
          .fontColor(this.subColor)
          .decoration({ type: this.strike })
          .opacity(this.subOpacity)
          .maxLines(this.subLines)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .position({ x: 0, y: t.sub * this.scale });
      }
    }
    .width('100%')
    .height('100%');
  }
}

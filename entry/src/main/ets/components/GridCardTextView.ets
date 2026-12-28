/**
 * GridCardTextView — 网格课程卡片两段文字(课程名/副信息)的共享渲染, 普通卡片与冲突簇卡片
 * (CourseTableView.CourseOverlayCard / ConflictCards.ConflictClusterCard) 共用同一份实现,
 * 对齐安卓 ui/component/GridCardText.kt 的 GridCardText composable(932c0c43c/#576)只有一处来源。
 *
 * 高度/宽度都来自对实际渲染同一组字号/行高/宽度/行数上限的真实测量(MeasureUtils.measureTextSize),
 * 不是按"最多能放几行"的上限估算 — 调用方传入的 nameLines/subLines 是 GridCardTextSpec 的
 * maxLines 原始设置(与安卓 Text(maxLines = spec.maxLines) 同口径), 不是预先算好的实际行数。
 * 几何计算(两段文字的顶边/收口高度/水平位置)委托 GridCardTextLayout 的纯函数, 无副作用,
 * 可独立单测(见 tools/harmony/grid-card-text-layout.test.mjs)。
 *
 * 水平位置按安卓 GridCardTextLayout.left 连续定位: 测量得到文字实际占用的宽度(含换行后最宽
 * 一行)当作笔画范围的近似(inkLeft=0, inkRight=测得宽度), 而不是 ArkUI measureTextSize 返回值
 * 当盒宽处理。ArkUI 没有能在同一帧同步拿到"换行后逐行笔画范围"的接口 ——
 * 已查过 @ohos.measure.d.ts 的 MeasureText/MeasureUtils(只给整体宽高, 不分行);
 * @ohos.graphics.text.d.ts 的 Paragraph.getLineMetrics/getLongestLine 和
 * component/text_common.d.ts 的 TextController.getLayoutManager().getLineMetrics 两处确实能
 * 拿到逐行 left/width, 但前者是独立的 Skia 排版引擎, 字重/行高策略(heightScale/halfLeading)
 * 与 ArkUI Text 组件本身的渲染未必 1:1; 后者要等组件真正完成一次布局之后才能读到, 在同一个
 * build() 里拿不到当帧数据, 需要"先用默认位置渲染一帧, 再读、再纠正"的两段式, 会在文字变化时
 * 闪一下。两者都不如"量出来的宽度当块宽、块内再按文字对齐"稳妥, 因此退而求其次: 用测得宽度
 * 近似笔画范围, 块的位置 (left()) 仍然连续, 只是在块内有大片空白的换行文本上, 笔画边界与块
 * 边界会有亚像素级别的差异。默认值 0.5(居中)与安卓的果完全一致。
 *
 * 测量必须用渲染时实际生效的字号/行高/字距/宽度, 不能用未缩放的值再线性乘 gridScale 换算——
 * 字号经 gridScale 缩放后, 字宽不是严格线性的(字体 hinting、像素取整都会让缩放后的字宽比
 * "缩放前字宽 × gridScale"略窄), 用未缩放测量结果乘 gridScale 近似可能比渲染时实际占用的
 * 宽度窄一点, 导致多折一行甚至被省略号截断。measureBoxes() 的输出因此已经是最终渲染坐标
 * (含 gridScale), 调用方不用再乘。文本框宽度向测得宽度上取整到整数再加 1px 安全余量
 * (抵消测量与渲染之间的取整误差), 但不超过可用宽度; left() 的笔画范围仍用测得的原始宽度,
 * 不用取整后的框宽(框宽只用来居中/定位整个框, 笔画范围决定框内文字实际占用多宽)。
 */

import {
  tops, GridCardTextTops, left, resolveMeasuredHeights, GridCardTextMeasuredHeights, align, subMaxHeight, clampedMaxLines,
} from '../utils/GridCardTextLayout';

/** 两段文字的位置和宽度, 已经是最终渲染坐标(含 gridScale), 不是未乘 scale 的逻辑单位。 */
class GridCardTextBoxes {
  nameTop: number = 0;
  nameLeft: number = 0;
  nameBoxW: number = 1;
  nameAlign: TextAlign = TextAlign.Center;
  subTop: number = 0;
  subLeft: number = 0;
  subBoxW: number = 1;
  /** 收口后真正喂给 Text.maxLines 的行数上限(≤ 设置值), 不是设置值本身 */
  nameMaxLines: number = 6;
  subMaxLines: number = 2;
}

function textAlignFromX(x: number): TextAlign {
  const a: string = align(x);
  if (a === 'left') {
    return TextAlign.Start;
  }
  if (a === 'right') {
    return TextAlign.End;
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
  /** 网格缩放 (effScale); 冲突卡片传 1(不随网格缩放) */
  @Prop gridScale: number = 1;
  /** 卡片内容可用高度, 未乘 scale 的逻辑单位 (与调用方 cardInnerH() 同口径) */
  @Prop innerH: number = 0;
  /** 卡片内容可用宽度, 未乘 scale 的逻辑单位, 与 innerH 同口径; 喂给文字测量的 constraintWidth */
  @Prop innerW: number = 0;
  /** GridCardTextSpec 的 maxLines 原始设置(安卓 Text(maxLines=...) 同口径), 不是预算好的实际行数 */
  @Prop nameLines: number = 6;
  @Prop subLines: number = 2;
  @Prop nameScale: number = 1;
  @Prop subScale: number = 1;
  @Prop nameX: number = 0.5;
  @Prop nameY: number = 0.5;
  @Prop subX: number = 0.5;
  @Prop subY: number = 1;
  /** nameX 正好等于 0.5(居中)时课程名的行间对齐; 对齐安卓 GridCardText 的 middleNameAlign
   *  形参, 默认居中。冲突卡片在有副信息时传 Start(课程名换行后一直左对齐), 见 ConflictCards.ets。*/
  @Prop middleNameAlign: TextAlign = TextAlign.Center;

  /** measureBoxes() 结果缓存: build() 对同一次渲染会在多个属性(.textAlign/.width/.position 等)
   *  各自调用一次 measureBoxes(), 必须整体按全部会影响结果的输入拼一个缓存键, 命中时直接复用
   *  上一次算好的 GridCardTextBoxes, 不重复调用 measureTextSize 与后续的 tops/left 计算。 */
  private boxesCacheKey: string = '';
  private boxesCache: GridCardTextBoxes = new GridCardTextBoxes();

  /** 测量两段文字并算出位置。build() 里只能有一个根组件, 测量语句必须放在普通方法里。 */
  private measureBoxes(): GridCardTextBoxes {
    const key: string = `${this.name}|${this.sub}|${this.innerW}|${this.innerH}|${this.nameScale}|` +
      `${this.subScale}|${this.nameLines}|${this.subLines}|${this.nameX}|${this.nameY}|${this.subX}|` +
      `${this.subY}|${this.middleNameAlign}|${this.gridScale}`;
    if (this.boxesCacheKey === key) {
      return this.boxesCache;
    }
    const out: GridCardTextBoxes = new GridCardTextBoxes();
    const hasSub: boolean = this.sub !== '';
    const uic = this.getUIContext();
    const mu = uic.getMeasureUtils();
    // 防御: 尚未取得真实宽度的瞬间(如首帧)不喂 0 宽度给测量, 退化成不收缩的安全值。
    // 测量用渲染时实际生效的可用宽度(已乘 gridScale), 不是未缩放的逻辑宽度。
    const measureW: number = (this.innerW > 0 ? this.innerW : 1) * this.gridScale;
    const innerHScaled: number = this.innerH * this.gridScale;

    // 测量顺序与安卓一致: 先量副信息, 高度稍后在 resolveMeasuredHeights 里按 subMaxHeight 收口;
    // 再用剩余高度量课程名。字号/行高都用渲染时实际生效的值(含 gridScale), 与 build() 里
    // Text 的 .fontSize/.lineHeight 完全一致, 测量结果才会是渲染时真正占用的宽高, 不是
    // 未缩放结果再线性乘 gridScale 的近似值。letterSpacing 与渲染一致, 本来就不随 gridScale
    // 缩放(课程名固定 0.5), 这里不用额外处理。
    const nameLineH: number = 13 * this.nameScale * this.gridScale;
    const subLineH: number = 11 * this.subScale * this.gridScale;
    // 副信息行数上限先按 subMaxHeight 的可用高度收口(不是设置值本身) —— 否则矮卡片把
    // subLines 拖到很大时, Text 本身会真的画出那么多行, 压住课程名甚至超出卡片。
    const subAvail: number = subMaxHeight(innerHScaled, this.subLines, nameLineH, subLineH);
    const clampedSubLines: number = hasSub ? clampedMaxLines(this.subLines, subAvail, subLineH) : this.subLines;
    let subHRaw: number = 0;
    let subW: number = 0;
    if (hasSub) {
      const subSize: SizeOptions = mu.measureTextSize({
        textContent: this.sub,
        constraintWidth: measureW,
        fontSize: 9 * this.subScale * this.gridScale,
        lineHeight: subLineH,
        maxLines: clampedSubLines,
      });
      subHRaw = uic.px2vp(Number(subSize.height));
      subW = uic.px2vp(Number(subSize.width));
    }

    // 课程名行数上限用副信息测量后的剩余高度收口(与 resolveMeasuredHeights 的 out.sub 同口径:
    // 实际测得高度先夹到 subAvail 里, 再从整卡高度里扣掉)。
    const subActualH: number = Math.min(Math.max(subHRaw, 0), subAvail);
    const nameAvail: number = Math.max(innerHScaled - (hasSub ? subActualH : 0), 0);
    const clampedNameLines: number = clampedMaxLines(this.nameLines, nameAvail, nameLineH);
    const nameSize: SizeOptions = mu.measureTextSize({
      textContent: this.name,
      constraintWidth: measureW,
      fontSize: 10 * this.nameScale * this.gridScale,
      fontWeight: 600,
      lineHeight: nameLineH,
      letterSpacing: 0.5,
      maxLines: clampedNameLines,
    });
    const nameHRaw: number = uic.px2vp(Number(nameSize.height));
    const nameW: number = uic.px2vp(Number(nameSize.width));

    const hs: GridCardTextMeasuredHeights = resolveMeasuredHeights(
      innerHScaled, nameHRaw, subHRaw, hasSub, this.subLines, nameLineH, subLineH,
    );
    const t: GridCardTextTops = tops(innerHScaled, hs.name, hs.sub, this.nameY, hasSub ? this.subY : 1);
    // 文本框宽度: 测得宽度向上取整到整像素再加 1px 安全余量, 但不超过可用宽度(见文件头注释
    // 为什么不能直接用测得宽度)。left() 的笔画范围仍用测得的原始宽度 nameW/subW, 不用
    // 取整后的框宽。
    const nameBoxW: number = Math.min(Math.ceil(Math.max(nameW, 1)) + 1, measureW);
    const subBoxW: number = Math.min(Math.ceil(Math.max(subW, 1)) + 1, measureW);
    out.nameLeft = left(measureW, nameBoxW, 0, nameW, this.nameX);
    out.subLeft = hasSub ? left(measureW, subBoxW, 0, subW, this.subX) : 0;
    out.nameAlign = this.nameX === 0.5 ? this.middleNameAlign : textAlignFromX(this.nameX);
    out.nameBoxW = nameBoxW;
    out.subBoxW = subBoxW;
    out.nameTop = t.name;
    out.subTop = t.sub;
    out.nameMaxLines = clampedNameLines;
    out.subMaxLines = clampedSubLines;
    this.boxesCacheKey = key;
    this.boxesCache = out;
    return out;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Text(this.name)
        .fontSize(10 * this.nameScale * this.gridScale)
        .lineHeight(13 * this.nameScale * this.gridScale)
        .fontWeight(600)
        .textAlign(this.measureBoxes().nameAlign)
        .fontColor(this.color)
        // 字距唯一例外: 网格课程名保留 0.5, 窄列按词断行
        .letterSpacing(0.5)
        .decoration({ type: this.strike })
        .maxLines(this.measureBoxes().nameMaxLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(this.measureBoxes().nameBoxW)
        .position({ x: this.measureBoxes().nameLeft, y: this.measureBoxes().nameTop });
      if (this.sub !== '') {
        Text(this.sub)
          .fontSize(9 * this.subScale * this.gridScale)
          .lineHeight(11 * this.subScale * this.gridScale)
          .textAlign(textAlignFromX(this.subX))
          .fontColor(this.subColor)
          .decoration({ type: this.strike })
          .opacity(this.subOpacity)
          .maxLines(this.measureBoxes().subMaxLines)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width(this.measureBoxes().subBoxW)
          .position({ x: this.measureBoxes().subLeft, y: this.measureBoxes().subTop });
      }
    }
    .width('100%')
    .height('100%');
  }
}

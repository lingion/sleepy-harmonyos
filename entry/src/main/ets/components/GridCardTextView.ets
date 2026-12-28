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
 */

import {
  tops, GridCardTextTops, left, resolveMeasuredHeights, GridCardTextMeasuredHeights, align,
} from '../utils/GridCardTextLayout';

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
  /** 网格缩放 (effScale); 冲突卡片传 1(不随网格缩放) */
  @Prop scale: number = 1;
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

  // 真实测量结果缓存(性能项 4 后半): 同一张卡片在未发生会影响测量结果的输入变化时(滚动、
  // 其它课程变化触发的重渲染等), build() 仍会被调用, 但课程名/副信息的文字测量结果不变,
  // 不必每次都重新调 getMeasureUtils().measureTextSize。按各自独立的输入拼缓存键, 两段
  // 文字分开缓存, 因为 nameScale/subScale/nameLines/subLines 各自独立变化。
  private subCacheKey: string = '';
  private subCacheH: number = 0;
  private subCacheW: number = 0;
  private nameCacheKey: string = '';
  private nameCacheH: number = 0;
  private nameCacheW: number = 0;

  build() {
    const hasSub: boolean = this.sub !== '';
    const uic = this.getUIContext();
    const mu = uic.getMeasureUtils();
    // 防御: 尚未取得真实宽度的瞬间(如首帧)不喂 0 宽度给测量, 退化成不收缩的安全值
    const measureW: number = this.innerW > 0 ? this.innerW : 1;

    // 测量顺序与安卓一致: 先量副信息, 高度稍后在 resolveMeasuredHeights 里按 subMaxHeight 收口;
    // 再用剩余高度量课程名。
    let subHRaw: number = 0;
    let subW: number = 0;
    if (hasSub) {
      const subKey: string = `${this.sub}|${measureW}|${this.subScale}|${this.subLines}`;
      if (this.subCacheKey !== subKey) {
        const subSize: SizeOptions = mu.measureTextSize({
          textContent: this.sub,
          constraintWidth: measureW,
          fontSize: 9 * this.subScale,
          lineHeight: 11 * this.subScale,
          maxLines: this.subLines,
        });
        this.subCacheKey = subKey;
        this.subCacheH = uic.px2vp(Number(subSize.height));
        this.subCacheW = uic.px2vp(Number(subSize.width));
      }
      subHRaw = this.subCacheH;
      subW = this.subCacheW;
    }

    const nameKey: string = `${this.name}|${measureW}|${this.nameScale}|${this.nameLines}`;
    if (this.nameCacheKey !== nameKey) {
      const nameSize: SizeOptions = mu.measureTextSize({
        textContent: this.name,
        constraintWidth: measureW,
        fontSize: 10 * this.nameScale,
        fontWeight: 600,
        lineHeight: 13 * this.nameScale,
        letterSpacing: 0.5,
        maxLines: this.nameLines,
      });
      this.nameCacheKey = nameKey;
      this.nameCacheH = uic.px2vp(Number(nameSize.height));
      this.nameCacheW = uic.px2vp(Number(nameSize.width));
    }
    const nameHRaw: number = this.nameCacheH;
    const nameW: number = this.nameCacheW;

    const hs: GridCardTextMeasuredHeights = resolveMeasuredHeights(
      this.innerH, nameHRaw, subHRaw, hasSub, this.subLines, 13 * this.nameScale, 11 * this.subScale,
    );
    const t: GridCardTextTops = tops(this.innerH, hs.name, hs.sub, this.nameY, hasSub ? this.subY : 1);
    // 测得宽度当笔画范围的近似(见文件头注释); 块的外侧位置仍按安卓连续公式算
    const nameLeft: number = left(measureW, nameW, 0, nameW, this.nameX);
    const subLeft: number = hasSub ? left(measureW, subW, 0, subW, this.subX) : 0;
    const nameAlign: TextAlign = this.nameX === 0.5 ? this.middleNameAlign : textAlignFromX(this.nameX);
    // 宽度为 0(空字符串等边界情形)时退避成 1, 避免 0 宽文本框彻底塌陷不可见
    const nameBoxW: number = Math.max(nameW, 1);
    const subBoxW: number = Math.max(subW, 1);

    Stack({ alignContent: Alignment.TopStart }) {
      Text(this.name)
        .fontSize(10 * this.nameScale * this.scale)
        .lineHeight(13 * this.nameScale * this.scale)
        .fontWeight(600)
        .textAlign(nameAlign)
        .fontColor(this.color)
        // 字距唯一例外: 网格课程名保留 0.5, 窄列按词断行
        .letterSpacing(0.5)
        .decoration({ type: this.strike })
        .maxLines(this.nameLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(nameBoxW * this.scale)
        .position({ x: nameLeft * this.scale, y: t.name * this.scale });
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
          .width(subBoxW * this.scale)
          .position({ x: subLeft * this.scale, y: t.sub * this.scale });
      }
    }
    .width('100%')
    .height('100%');
  }
}

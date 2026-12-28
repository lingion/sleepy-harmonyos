/**
 * PeriodHeaderSettingsPage — 节次表头设置
 *
 * 对齐 Android PeriodHeaderSettingsScreen.kt 的六项能力:
 *   表头样式 (arabic/chinese/financial/circled/roman, AppPrefs KEY_PERIOD_HEADER_STYLE)
 *   表头布局 (legacy / three_line, KEY_PERIOD_HEADER_LAYOUT)
 *   显示 "X" (KEY_PERIOD_HEADER_SHOW_X)
 *   隐藏时间行 (KEY_PERIOD_HEADER_HIDE_TIME, 仅 legacy)
 *   悬挂偏移 hanging (-1..1, KEY_PERIOD_HEADER_HANGING, 仅 three_line)
 *   时间对齐 (dash / center, KEY_PERIOD_HEADER_TIME_ALIGNMENT, legacy 且未隐藏时间)
 *
 * 持久层: utils/PeriodHeaderFormatter.ets 后半部的 period_header_* 读写层
 * (AppPrefs.ets 只导出键常量无读写函数且一行不许改; 键名/默认值与 Android AppPrefs.kt:838-893 对齐)。
 * 本页预览与「当前表头」实时消费 utils/PeriodHeaderFormatter.ets 的纯格式化函数
 * (真源 = Android PeriodHeaderFormatter.kt), 样式/显示 X 改动即刻反映到预览。
 *
 * 边界说明 (与旧注释的差异): 旧注释称六键"没有渲染层消费方, 做成开关看不出变化" —
 * 现在偏好层 + 预览消费已就位, 网格渲染层 (components/CourseTableView.ets) 已接线消费
 * 表头样式 (PeriodHeaderFormatter.range), 本页原编译可达闸方法 compileGateSmoke 与
 * 三个 util import 已随之删除 (编译可达性改由 CourseTableView 这一真实消费方保证)。
 */
import { router, promptAction } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, SleepyShapes, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyTypography } from '../theme/Theme';
import {
  PeriodHeaderFormatter, getPeriodHeaderStyle, setPeriodHeaderStyle,
  getPeriodHeaderLayout, setPeriodHeaderLayout,
  getPeriodHeaderHanging, setPeriodHeaderHanging,
  isPeriodHeaderShowX, setPeriodHeaderShowX,
  isPeriodHeaderHideTime, setPeriodHeaderHideTime,
  getPeriodHeaderTimeAlignment, setPeriodHeaderTimeAlignment,
  getPeriodHeaderFontScale, setPeriodHeaderFontScale,
  getPeriodHeaderWidthScale, setPeriodHeaderWidthScale,
  PERIOD_HEADER_SIZE_RANGE_MIN, PERIOD_HEADER_SIZE_RANGE_MAX
} from '../utils/PeriodHeaderFormatter';
import { SettingsFlatCard, SettingToggleRow } from '../components/SettingsCards';
import { SettingsLayout, SettingsGroupedList, SettingsGroupedContent, SettingsFooter } from '../components/SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { HeaderSlotInput, HeaderMeasureFn, PeriodHeaderAdaptiveFont, PeriodHeaderMetrics, PeriodHeaderPlacement,
  LegacyDashRowInk, LegacyDashColumnVertical, legacyRowInkFor, legacyColumnVerticalFit,
  PERIOD_HEADER_CARD_PAD_DP, HEADER_LABEL_WEIGHT, HEADER_TIME_WEIGHT,
  headerTimeFontSp, headerLabelFontSp, headerLabelFor,
  HeaderRowConstraint, headerFontForColumn, periodHeaderColumnSizeVp, PeriodHeaderSizeResult,
  solvePlacement } from '../utils/PeriodHeaderGeometry';
import { GridPreviewEnvironment, currentOrSampleGridPreviewEnvironment, resolveContentWidthDp }
  from '../utils/GridPreviewEnvironment';
import { getGridScale } from '../utils/ScheduleDisplayPrefs';

// 表头样式档位 — 与 Android HeaderStylePreviews (PeriodHeaderSettingsScreen.kt:194-200) 同序
const STYLE_KEYS: string[] = ['arabic', 'chinese', 'financial', 'circled', 'roman'];
const STYLE_CAPTIONS: string[] = ['1  2  3', '一  二  三', '壹  贰  叁', '①  ②  ③', 'Ⅰ  Ⅱ  Ⅲ'];

/** 百分比文案 — 对齐安卓 GridTextSettingsScreen.kt percent(value) = "${(value*100).roundToInt()}%" */
export function percentText(value: number): string {
  return `${Math.round(value * 100)}%`;
}

/**
 * DisplayGroupShell — Android DisplaySettingsGroup(ScheduleDisplayGroups.kt:44-70) 双分支
 * (与 ScheduleDisplayPage 同构副本):
 * Glasmio → SettingsGroupedList { richContent ? SettingsGroupedContent(h20 v16) : 裸行 };
 * Material → Surface(large16, surfaceContainer) { Column padding16 spacedBy12 }。
 */
@Component
struct DisplayGroupShell {
  richContent: boolean = false;
  @BuilderParam content: () => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      SettingsGroupedList() {
        if (this.richContent) {
          SettingsGroupedContent({
            horizontalInset: SettingsLayout.cardInset,
            verticalInset: 16,
            content: (): void => { this.content(); }
          });
        } else {
          this.content()
        }
      }
    } else {
      Column({ space: SettingsLayout.cardGap }) {
        this.content()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .borderRadius(SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer)
    }
  }
}
// 布局/对齐档位 — 文案对齐 Android strings.xml:1025/1028/1035-1036
// 标签改由资源键直取: appearance_layout_legacy / appearance_layout_three_line /
// appearance_header_alignment_dash / appearance_header_alignment_center

@Entry
@Component
struct PeriodHeaderSettingsPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  // ── 表头偏好 (六键, 对齐 Android PeriodHeaderSettingsScreen 的六项能力) ──
  @State headerStyle: string = 'arabic';
  @State headerLayout: string = 'legacy';
  @State hangingUnits: number = 0;
  @State hangingBaseline: number = 0;
  @State sliderWidth: number = 0;
  @State showX: boolean = false;
  @State hideTime: boolean = false;
  @State timeAlignment: string = 'dash';
  @State periodHeaderFontScale: number = 1;
  @State periodHeaderWidthScale: number = 1;
  /** 网格整体缩放系数 — 与 GridTextSettingsPage.gridScale 同样读一次, 喂给预览的尺寸计算
   *  (previewScale/previewTotalWidthDp, 932c0c43c/#576 走查补齐)。 */
  private gridScalePref: number = 1;
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      // 表头六键初值 — 经 utils/PeriodHeaderFormatter.ets 读写层 (AppPrefs.ets 未动)
      const ctx: Context = getContext(this);
      this.headerStyle = getPeriodHeaderStyle(ctx);
      this.headerLayout = getPeriodHeaderLayout(ctx);
      this.hangingUnits = getPeriodHeaderHanging(ctx);
      this.hangingBaseline = this.hangingUnits;
      this.showX = isPeriodHeaderShowX(ctx);
      this.hideTime = isPeriodHeaderHideTime(ctx);
      this.timeAlignment = getPeriodHeaderTimeAlignment(ctx);
      this.periodHeaderFontScale = getPeriodHeaderFontScale(ctx);
      this.periodHeaderWidthScale = getPeriodHeaderWidthScale(ctx);
      this.gridScalePref = getGridScale(ctx);
    } catch (e) {
      console.error('PeriodHeaderSettingsPage: load failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_op_failed')) });
    }
  }

  // ─── 表头偏好处理器 — 写 utils/PeriodHeaderFormatter.ets 读写层, @State 驱动预览 ──

  private selectStyle(styleKey: string): void {
    this.headerStyle = styleKey;
    setPeriodHeaderStyle(getContext(this), styleKey);
  }

  private selectLayout(layoutKey: string): void {
    this.headerLayout = layoutKey;
    setPeriodHeaderLayout(getContext(this), layoutKey);
  }

  private toggleShowX(v: boolean): void {
    this.showX = v;
    setPeriodHeaderShowX(getContext(this), v);
  }

  private toggleHideTime(v: boolean): void {
    this.hideTime = v;
    setPeriodHeaderHideTime(getContext(this), v);
  }

  private selectTimeAlignment(v: string): void {
    this.timeAlignment = v;
    setPeriodHeaderTimeAlignment(getContext(this), v);
  }

  /** 悬挂偏移 — Android GlassSlider steps=19 (0.1 步进); 拖动改状态, 松手落库 (SliderChangeMode.End) */
  private onHangingChange(value: number, mode: SliderChangeMode): void {
    const rounded: number = Math.round(value * 10) / 10;
    this.hangingUnits = rounded;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      setPeriodHeaderHanging(getContext(this), rounded);
    }
  }

  /** 字号/宽度两个滑杆 — 0.05 步进, 拖动改状态, 松手落库 (对齐安卓 SteppedDisplaySlider step=0.05f) */
  private onFontScaleChange(value: number, mode: SliderChangeMode): void {
    const snapped: number = Math.round(value * 20) / 20;
    this.periodHeaderFontScale = snapped;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      setPeriodHeaderFontScale(getContext(this), snapped);
    }
  }

  private onWidthScaleChange(value: number, mode: SliderChangeMode): void {
    const snapped: number = Math.round(value * 20) / 20;
    this.periodHeaderWidthScale = snapped;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      setPeriodHeaderWidthScale(getContext(this), snapped);
    }
  }

  /** 恢复默认 — 字号/宽度两个滑杆归 1 (对齐安卓 appearance_reset_header_size) */
  private resetHeaderSize(): void {
    this.periodHeaderFontScale = 1;
    this.periodHeaderWidthScale = 1;
    setPeriodHeaderFontScale(getContext(this), 1);
    setPeriodHeaderWidthScale(getContext(this), 1);
  }

  // ─── 预览几何 — 与 Android HeaderStylePreviews 逐层相等 (同一 periodHeaderColumnSizeVp 真实求解,
  // 932c0c43c/#576 走查补齐: 原先按 scale=1 估算自然列宽/forPreview 高度驱动字号, 不认
  // periodHeaderFontScale/periodHeaderWidthScale 这两个滑杆, 拖动时 5 个样式预览卡纹丝不动) ───

  /** 预览槽 — Android remember TimeSlot(label 12, 08:00-08:45, node 12) */
  private previewSlot(): HeaderSlotInput {
    const s: HeaderSlotInput = new HeaderSlotInput();
    s.nodeStart = 12;
    s.nodeEnd = 12;
    s.displayStart = '08:00';
    s.displayEnd = '08:45';
    return s;
  }

  private previewMeasure(): HeaderMeasureFn {
    const mu = this.getUIContext().getMeasureUtils();
    return (text: string, fontSize: number, fontWeight: number): number => {
      const size: SizeOptions = mu.measureTextSize({ textContent: text, fontSize: fontSize, fontWeight: fontWeight });
      return px2vp(Number(size.width));
    };
  }

  private previewLabelFor(styleKey: string): string {
    return headerLabelFor(12, 12, styleKey, this.showX);
  }

  /** 网格整体缩放 — 与 GridTextSettingsPage 同一个读法(aboutToAppear 读一次 getGridScale,
   *  已按 0.7~1.3 clamp), 不再从网格快照里取(快照现在只存输入, 不存算好的 scale)。 */
  private previewScale(): number {
    return this.gridScalePref;
  }

  /** 列宽求解用的总宽(vp, 已乘 scale) — 优先取真实网格最近一次显示时的输入快照按当前 scale 现算;
   *  网格从未显示过时按屏幕尺寸退回样例, 不再写死 360 这个与屏幕无关的游离常量
   *  (currentOrSampleGridPreviewEnvironment, 932c0c43c/#576 走查补齐, 与 GridTextSettingsPage
   *  共用同一个入口与同一套计算函数)。 */
  private previewTotalWidthDp(): number {
    const env: GridPreviewEnvironment = currentOrSampleGridPreviewEnvironment();
    return resolveContentWidthDp(env, this.previewScale());
  }

  /** 列宽求解用的内容高度(vp) — 预览卡片本身固定画 52 高, 不随网格缩放(与下方 Builder 的
   *  .height(52) 同值, 与既有 previewLegacyFit 的 52−2×pad 同口径, 不取真实网格行高):
   *  这张 5 样式对照卡的高度是独立于当前课表行高的固定展示尺寸, 字号解算必须以"实际会画出来
   *  的高度"为准, 否则解出的字号会在这张卡自己的 52 高里放不下或过小。 */
  private previewContentHeightDp(): number {
    return Math.max(52 - 2 * PERIOD_HEADER_CARD_PAD_DP, 1);
  }

  /** 三行布局整列默认字号(未按 fontScale/widthScale 收口前) — Android threeLineBaseFont 同算法,
   *  按该样式自己的标签文字实测, cardWidthSp 固定 240 (与 CourseTableView.headerColumnBaseFont
   *  同一常量)。legacy 布局不需要这个, 返回 null。 */
  private previewBaseFont(key: string): PeriodHeaderAdaptiveFont | null {
    if (this.headerLayout !== 'three_line') {
      return null;
    }
    const scale: number = this.previewScale();
    const measure: HeaderMeasureFn = this.previewMeasure();
    const s: HeaderSlotInput = this.previewSlot();
    const startW: number = measure(s.displayStart, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const endW: number = measure(s.displayEnd, headerTimeFontSp(scale), HEADER_TIME_WEIGHT);
    const labelW: number = measure(this.previewLabelFor(key), headerLabelFontSp(scale), HEADER_LABEL_WEIGHT);
    const c: HeaderRowConstraint = new HeaderRowConstraint();
    c.timeMaxWidthSp = Math.max(startW, endW);
    c.labelWidthSp = labelW;
    c.inkWidthSp = c.timeMaxWidthSp + labelW;
    return headerFontForColumn(240, this.previewContentHeightDp(), [c]);
  }

  /** 每样式真实求解结果 — periodHeaderColumnSizeVp 的直接产物, 与网格里实际使用的求解函数
   *  完全一致, 真的会随 periodHeaderFontScale/periodHeaderWidthScale 滑杆变化。 */
  private previewColumnSize(key: string): PeriodHeaderSizeResult {
    const scale: number = this.previewScale();
    const slots: HeaderSlotInput[] = [this.previewSlot()];
    const measure: HeaderMeasureFn = this.previewMeasure();
    const threeLineFont: PeriodHeaderAdaptiveFont | null = this.previewBaseFont(key);
    return periodHeaderColumnSizeVp(
      slots, key, scale, measure, threeLineFont, this.hangingUnits, this.showX,
      this.hideTime, this.timeAlignment === 'center', this.previewContentHeightDp(),
      this.previewTotalWidthDp(), this.periodHeaderFontScale, this.periodHeaderWidthScale,
    );
  }

  /** 每样式卡宽 = 真实求解列宽(periodHeaderColumnSizeVp 内部已经按 PERIOD_HEADER_MIN_WIDTH_DP
   *  封过下限, 不需要再额外 Math.max)。 */
  private previewWidth(key: string): number {
    return this.previewColumnSize(key).widthDp;
  }

  /** 五样式统一字号 — 以"当前选中样式"的真实求解字号为基准(与安卓 HeaderStylePreviews
   *  用网格当前列宽统一外观的意图一致), 再取全部 5 个样式求解出的 textScale 最紧的那个,
   *  保证任何样式在自己的列宽里都放得下。只有 three_line 布局才会用到(legacy 走
   *  PreviewLegacyInk, 不调用这个方法), base 不可能是 null; 仍写一条防御式默认值,
   *  避免把 null 泄漏到调用方当作可空处理。 */
  private previewFont(): PeriodHeaderAdaptiveFont {
    const base: PeriodHeaderAdaptiveFont | null = this.previewBaseFont(this.headerStyle);
    if (base === null) {
      return new PeriodHeaderAdaptiveFont(headerTimeFontSp(1), headerLabelFontSp(1));
    }
    let minScale: number = 1;
    for (const key of STYLE_KEYS) {
      minScale = Math.min(minScale, this.previewColumnSize(key).textScale);
    }
    return base.scaledBy(minScale);
  }

  /** 三行墨迹排布 — 有效字号实测 (Android sharedPlacement 未传 → 逐卡 solvePlacement) */
  private previewPlacement(key: string): PeriodHeaderPlacement {
    const measure: HeaderMeasureFn = this.previewMeasure();
    const font: PeriodHeaderAdaptiveFont = this.previewFont();
    const label: string = this.previewLabelFor(key);
    const startW: number = measure('08:00', font.timeSize, HEADER_TIME_WEIGHT);
    const endW: number = measure('08:45', font.timeSize, HEADER_TIME_WEIGHT);
    const labelW: number = measure(label, font.labelSize, HEADER_LABEL_WEIGHT);
    const m: PeriodHeaderMetrics = new PeriodHeaderMetrics(startW, endW, labelW, this.showX);
    return solvePlacement(m, this.hangingUnits);
  }

  private previewInkLeft(key: string): number {
    const p: PeriodHeaderPlacement = this.previewPlacement(key);
    return Math.min(p.timeBaseLeft, p.labelLeft);
  }

  private previewInkWidth(key: string): number {
    const measure: HeaderMeasureFn = this.previewMeasure();
    const font: PeriodHeaderAdaptiveFont = this.previewFont();
    const p: PeriodHeaderPlacement = this.previewPlacement(key);
    const startW: number = measure('08:00', font.timeSize, HEADER_TIME_WEIGHT);
    const endW: number = measure('08:45', font.timeSize, HEADER_TIME_WEIGHT);
    const labelW: number = measure(this.previewLabelFor(key), font.labelSize, HEADER_LABEL_WEIGHT);
    const inkLeft: number = Math.min(p.timeBaseLeft, p.labelLeft);
    const inkRight: number = Math.max(p.timeBaseLeft + Math.max(startW, endW), p.labelLeft + labelW);
    return Math.max(inkRight - inkLeft, 0);
  }

  private previewTimeLeft(key: string): number {
    return this.previewPlacement(key).timeBaseLeft - this.previewInkLeft(key);
  }

  private previewLabelLeft(key: string): number {
    return this.previewPlacement(key).labelLeft - this.previewInkLeft(key);
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.appearance_period_header'),
        onBack: (): void => { router.back(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.PageBody(); }
      })
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  PageBody() {
    Scroll(this.scroller) {
      Column({ space: SettingsLayout.cardGap }) {
        Column({ space: 8 }) {
          Text($r('app.string.appearance_header_preview'))
            .fontSize(SettingsLayout.cardTitleStyle.fontSize)
            .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
            .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface);
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(STYLE_KEYS, (key: string, index: number) => {
              Column({ space: 5 }) {
                Stack({ alignContent: Alignment.Center }) {
                  if (this.headerLayout === 'three_line') {
                    Column() {
                      Text('08:00')
                        .fontSize(this.previewFont().timeSize)
                        .lineHeight(this.previewFont().timeSize * 1.25)
                        .fontColor(colors(this.isDark).onSurfaceVariant)
                        .maxLines(1)
                        .position({ x: this.previewTimeLeft(key), y: 0 });
                      Text(this.previewLabelFor(key))
                        .fontSize(this.previewFont().labelSize)
                        .lineHeight(this.previewFont().labelSize * 1.25)
                        .fontWeight(HEADER_LABEL_WEIGHT)
                        .fontColor(colors(this.isDark).onSurface)
                        .maxLines(1)
                        .position({ x: this.previewLabelLeft(key), y: this.previewFont().timeSize * 1.25 });
                      Text('08:45')
                        .fontSize(this.previewFont().timeSize)
                        .lineHeight(this.previewFont().timeSize * 1.25)
                        .fontColor(colors(this.isDark).onSurfaceVariant)
                        .maxLines(1)
                        .position({ x: this.previewTimeLeft(key), y: (this.previewFont().timeSize + this.previewFont().labelSize) * 1.25 });
                    }
                    .width(this.previewInkWidth(key))
                    .height((2 * this.previewFont().timeSize + this.previewFont().labelSize) * 1.25);
                  } else {
                    this.PreviewLegacyInk(key);
                  }
                }
                .width(this.previewWidth(key)).height(52).padding(PERIOD_HEADER_CARD_PAD_DP)
                .borderRadius(8)
                .backgroundColor(colors(this.isDark).surfaceContainerLow);
                Text(STYLE_CAPTIONS[index]).fontSize(SleepyTypography.labelSmall.fontSize).lineHeight(SleepyTypography.labelSmall.lineHeight)
                  .fontColor(this.headerStyle === key ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant);
              }
              .constraintSize({ minWidth: 76 }).padding(6).margin({ right: 8, bottom: 8 })
              .borderRadius(12)
              .backgroundColor(this.headerStyle === key ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
              .accessibilitySelected(this.headerStyle === key)
              .onClick((): void => { this.selectStyle(key); });
            }, (key: string): string => key);
          }.width('100%');
        }.width('100%').alignItems(HorizontalAlign.Start);
        SettingsFlatCard({
          title: $r('app.string.appearance_header_layout'),
          options: [
            getContext(this).resourceManager.getStringSync($r('app.string.appearance_layout_legacy')),
            getContext(this).resourceManager.getStringSync($r('app.string.appearance_layout_three_line'))
          ],
          selectedKey: this.headerLayout === 'three_line' ? 1 : 0,
          onSelect: (index: number): void => { this.selectLayout(index === 1 ? 'three_line' : 'legacy'); }
        });
        Column() {
          DisplayGroupShell() {
            Column({ space: SettingsLayout.cardGap }) {
              Text(`${getContext(this).resourceManager.getStringSync($r('app.string.appearance_text_size').id)} ${percentText(this.periodHeaderFontScale)}`)
                .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              Slider({ value: this.periodHeaderFontScale, min: PERIOD_HEADER_SIZE_RANGE_MIN, max: PERIOD_HEADER_SIZE_RANGE_MAX, step: 0.05 })
                .width('100%').height(40).selectedColor(colors(this.isDark).primary)
                .onChange((value: number, mode: SliderChangeMode): void => { this.onFontScaleChange(value, mode); });
              Text(`${getContext(this).resourceManager.getStringSync($r('app.string.appearance_header_width').id)} ${percentText(this.periodHeaderWidthScale)}`)
                .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              Slider({ value: this.periodHeaderWidthScale, min: PERIOD_HEADER_SIZE_RANGE_MIN, max: PERIOD_HEADER_SIZE_RANGE_MAX, step: 0.05 })
                .width('100%').height(40).selectedColor(colors(this.isDark).primary)
                .onChange((value: number, mode: SliderChangeMode): void => { this.onWidthScaleChange(value, mode); });
            }.width('100%').alignItems(HorizontalAlign.Start);
          }
          SettingsFooter({ text: $r('app.string.appearance_header_size_note') });
        }.width('100%');
        DisplayGroupShell() {
          SettingToggleRow({
            label: $r('app.string.appearance_header_show_x'), checked: this.showX,
            showTopSeparator: false,
            onCheckedChange: (value: boolean): void => { this.toggleShowX(value); }
          });
          if (this.headerLayout === 'legacy') {
            SettingToggleRow({
              label: $r('app.string.appearance_header_hide_time'),
              subtitle: $r('app.string.appearance_header_hide_time_sub'), checked: this.hideTime,
              onCheckedChange: (value: boolean): void => { this.toggleHideTime(value); }
            });
          } else {
            // kt:126-152 — hanging 文本+GlassSlider 包 SettingsGroupedContent(
            //   h = isGlasmio ? cardInset16 : 0, v = isGlasmio ? cardGap12 : 4)
            SettingsGroupedContent({
              horizontalInset: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.cardInset : 0,
              verticalInset: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.cardGap : 4,
              verticalSpace: SettingsLayout.cardGap
            }) {
            Text(getContext(this).resourceManager.getStringSync($r('app.string.appearance_header_hanging').id, `${this.hangingUnits >= 0 ? '+' : ''}${this.hangingUnits.toFixed(1)}`))
              .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
            Stack({ alignContent: Alignment.Start }) {
              Slider({ value: this.hangingUnits, min: -1, max: 1, step: 0.1 })
                .width('100%').height(40).selectedColor(colors(this.isDark).primary)
                .onChange((value: number, mode: SliderChangeMode): void => { this.onHangingChange(value, mode); });
              if (Math.abs(this.hangingUnits - this.hangingBaseline) > 0.05) {
                Row().width(2).height(16).backgroundColor(colors(this.isDark).primary)
                  .position({ x: 12 + Math.max(0, this.sliderWidth - 24) * (this.hangingBaseline + 1) / 2, y: 12 })
                  .hitTestBehavior(HitTestMode.None).accessibilityLevel('no');
              }
            }.width('100%').height(40)
            .onAreaChange((_oldArea: Area, newArea: Area): void => { this.sliderWidth = Number(newArea.width); });
            }
          }
        }
        if (this.headerLayout === 'legacy' && !this.hideTime) {
          SettingsFlatCard({
            title: $r('app.string.appearance_header_time_alignment'),
            options: [
              getContext(this).resourceManager.getStringSync($r('app.string.appearance_header_alignment_dash')),
              getContext(this).resourceManager.getStringSync($r('app.string.appearance_header_alignment_center'))
            ],
            selectedKey: this.timeAlignment === 'center' ? 1 : 0,
            onSelect: (index: number): void => { this.selectTimeAlignment(index === 1 ? 'center' : 'dash'); }
          });
        }
        Button($r('app.string.appearance_reset_header_size'))
          .fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).primary)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .constraintSize({ minHeight: 40 })
          .borderRadius(16)
          .width('100%')
          .onClick((): void => { this.resetHeaderSize(); });
      }.width('100%').padding(16);
    }
    .align(Alignment.TopStart).width('100%').height('100%').scrollBar(BarState.Off)
    .onDidScroll((): void => { this.scrollY = this.scroller.currentOffset().yOffset; });
  }

  /** legacy 预览墨迹 — 与网格 LegacyHead 同一 dash 轴/垂直解 (卡高 52, gap 2)。字号随
   *  previewLegacyScale(key) 变化(932c0c43c/#576 走查补齐: 原先字号固定 12/11sp, 不认
   *  periodHeaderFontScale/periodHeaderWidthScale 这两个滑杆)。 */
  @Builder
  PreviewLegacyInk(key: string) {
    if (this.hideTime) {
      Text(this.previewLabelFor(key))
        .fontSize(headerLabelFontSp(this.previewLegacyScale(key)))
        .lineHeight(headerLabelFontSp(this.previewLegacyScale(key)) * 1.25)
        .fontWeight(HEADER_LABEL_WEIGHT)
        .fontColor(colors(this.isDark).onSurface)
        .maxLines(1);
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        Text(this.previewLabelFor(key))
          .fontSize(headerLabelFontSp(this.previewLegacyScale(key)))
          .lineHeight(headerLabelFontSp(this.previewLegacyScale(key)) * 1.25)
          .fontWeight(HEADER_LABEL_WEIGHT)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(1)
          .position({ x: this.previewLegacyLabelLeft(key), y: this.previewLegacyFit(key).labelTopPx });
        Row() {
          Text('08:00').fontSize(headerTimeFontSp(this.previewLegacyScale(key)))
            .lineHeight(headerTimeFontSp(this.previewLegacyScale(key)) * 1.25)
            .fontColor(colors(this.isDark).onSurfaceVariant).maxLines(1);
          Text('-').fontSize(headerTimeFontSp(this.previewLegacyScale(key)))
            .lineHeight(headerTimeFontSp(this.previewLegacyScale(key)) * 1.25)
            .fontColor(colors(this.isDark).onSurfaceVariant).maxLines(1);
          Text('08:45').fontSize(headerTimeFontSp(this.previewLegacyScale(key)))
            .lineHeight(headerTimeFontSp(this.previewLegacyScale(key)) * 1.25)
            .fontColor(colors(this.isDark).onSurfaceVariant).maxLines(1);
        }
        .position({ x: this.previewLegacyTimeLeft(key), y: this.previewLegacyFit(key).timeTopPx });
      }
      .width('100%')
      .height('100%');
    }
  }

  /** legacy 预览的有效字号系数 = 真实求解出的 textScale(响应两个滑杆), previewLegacyInk/
   *  previewLegacyFit/PreviewLegacyInk 的字号统一从这里取, 不再固定按 1。 */
  private previewLegacyScale(key: string): number {
    return this.previewColumnSize(key).textScale;
  }

  private previewLegacyInk(key: string): LegacyDashRowInk {
    return legacyRowInkFor(this.previewSlot(), this.previewLabelFor(key), this.previewMeasure(), this.previewLegacyScale(key));
  }

  private previewLegacyAxis(key: string): number {
    const ink: LegacyDashRowInk = this.previewLegacyInk(key);
    if (this.timeAlignment === 'center') {
      return (this.previewWidth(key) - 2 * PERIOD_HEADER_CARD_PAD_DP) / 2;
    }
    return Math.max(ink.labelPx / 2, ink.timeLeftPx + ink.dashPx / 2);
  }

  private previewLegacyLabelLeft(key: string): number {
    return this.previewLegacyAxis(key) - this.previewLegacyInk(key).labelPx / 2;
  }

  private previewLegacyTimeLeft(key: string): number {
    const ink: LegacyDashRowInk = this.previewLegacyInk(key);
    const offset: number = this.timeAlignment === 'center'
      ? (ink.timeLeftPx + ink.dashPx + ink.timeRightPx) / 2
      : ink.timeLeftPx + ink.dashPx / 2;
    return this.previewLegacyAxis(key) - offset;
  }

  private previewLegacyFit(key: string): LegacyDashColumnVertical {
    // 卡内容高 52−6=46; 单行 union=14+13+gap2=29 → 恒居中, 与网格同一解函数
    const rows: LegacyDashRowInk[] = [this.previewLegacyInk(key)];
    return legacyColumnVerticalFit(rows, 52 - 2 * PERIOD_HEADER_CARD_PAD_DP, 0.6, 2);
  }

}

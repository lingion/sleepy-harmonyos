/**
 * GridTextSettingsPage — 网格卡片文字(课程名/副信息)设置
 *
 * 对齐 Android GridTextSettingsScreen.kt(932c0c43c/#576)的四项能力, 课程名与副信息各一组:
 *   字号 (GRID_CARD_TEXT_SCALE_RANGE 0.7~1.6, appearance_text_size)
 *   最多显示行数 (课程名 1~10/副信息 1~6, grid_text_max_lines)
 *   上下位置 (0=靠上 1=靠下, grid_text_vertical)
 *   左右位置 (0=靠左 1=靠右, grid_text_horizontal)
 *
 * 持久层: utils/GridCardTextSpec.ets 的 grid_name_* 与 grid_sub_* 八键读写层
 * (键名/默认值/范围与 Android AppPrefs.kt「===== 网格卡片文字 =====」段对齐)。
 * 副信息设为"无"(GRID_SUB_INFO_NONE) 时该组滑杆换成说明文案, 与 Android subInfo == "none" 分支同构。
 *
 * 八个滑杆值各自是独立的 @State 基本类型(未分组成一个草稿对象): ArkUI 的 @State 只在引用整体
 * 替换时才触发重渲染, 嵌套对象的字段原地赋值(this.draft.scale = x)它感知不到, 分组会让滑杆看起来
 * 拖不动。
 *
 * 预览: 用真实渲染组件 components/GridCardTextView.ets(与网格/冲突卡片同一份实现)+ 示例课程文字,
 * 卡片宽高优先取 GridPreviewEnvironment(真实网格最近一次显示时发布的日列宽/行高快照), 网格从未
 * 显示过时退回屏幕无关的近似值; 卡片底色/文字色与真实周视图同一套取色规则(pickCourseColorWithGroupRows
 * + textColorOnHex, 两张样例卡各自独立的 groupId 对应不同课色), 容器横向可滚动并居中, 与安卓
 * GridTextPreview 直接复用 CourseOverlayCard 效果等价(932c0c43c/#576 走查补齐)。
 */
import { router, promptAction } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, SleepyShapes, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import {
  GridCardTextSpec, GridTextSpec, getGridCardText, setGridCardText, defaultGridCardTextSpec,
  GRID_CARD_TEXT_SCALE_RANGE_MIN, GRID_CARD_TEXT_SCALE_RANGE_MAX,
  GRID_NAME_LINES_RANGE_MIN, GRID_NAME_LINES_RANGE_MAX,
  GRID_SUB_LINES_RANGE_MIN, GRID_SUB_LINES_RANGE_MAX,
} from '../utils/GridCardTextSpec';
import { getGridSubInfo, getGridScale, getGridCornerRatio, GRID_SUB_INFO_NONE, GRID_SUB_INFO_TEACHER,
  isGridAdaptiveHeight, isGridLongBreakSpacing, getGridRowScale } from '../utils/ScheduleDisplayPrefs';
import { SettingsLayout, SettingsGroupedContent, SettingsFooter } from '../components/SettingsLayout';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { GridCardTextView } from '../components/GridCardTextView';
import { percentText } from './PeriodHeaderSettingsPage';
import {
  GridPreviewEnvironment, currentOrSampleGridPreviewEnvironment, resolveSlotHeightDp, resolveRowGapDp,
  resolveContentWidthDp, resolveDayColumnWidthDp, resolveHeaderSlots, resolveHeaderMinContentHeightDp,
  previewCardOuterWidthDp, previewCardOuterHeightDp, previewCardInnerWidthDp, previewCardInnerHeightDp,
} from '../utils/GridPreviewEnvironment';
import { HeaderMeasureFn, resolveHeaderColumnWidthDp } from '../utils/PeriodHeaderGeometry';
import {
  getPeriodHeaderStyle, getPeriodHeaderLayout, getPeriodHeaderHanging, isPeriodHeaderShowX,
  isPeriodHeaderHideTime, getPeriodHeaderTimeAlignment, getPeriodHeaderFontScale, getPeriodHeaderWidthScale,
} from '../utils/PeriodHeaderFormatter';
import { CourseEntity, pickCourseColorWithGroupRows } from '../model/ScheduleData';
import { CourseHueStore, textColorOnHex } from '../utils/CourseColorUtil';
import { STORAGE_KEY_COURSE_COLORLESS } from '../utils/AppPrefs';

/** Preview() 一次性取出的卡片尺寸, 避免同一张卡的外宽/外高/内宽/内高/缩放/圆角各自重算一遍。 */
class PreviewCardMetrics {
  outerWidthDp: number = 0;
  outerHeightDp: number = 0;
  innerWidthDp: number = 0;
  innerHeightDp: number = 0;
  scale: number = 1;
  cornerRatio: number = 1;
  /** 样例课程底色 — 与真实周视图 CourseTableView.courseBg 同一套取色规则 */
  backgroundColor: string = '';
  /** 样例课程文字色 — 与真实周视图 CourseTableView.courseFg 同一套取色规则 */
  textColor: string = '';
}

function positionLabel(value: number, startKey: Resource, endKey: Resource, context: Context): string {
  const snapped: number = Math.round(value * 20) / 20;
  if (snapped === 0) {
    return context.resourceManager.getStringSync(startKey.id);
  }
  if (snapped === 1) {
    return context.resourceManager.getStringSync(endKey.id);
  }
  if (snapped === 0.5) {
    return context.resourceManager.getStringSync($r('app.string.grid_text_middle').id);
  }
  return percentText(snapped);
}

@Entry
@Component
struct GridTextSettingsPage {
  @Provide({ allowOverride: 'settingsRowsAlreadyInset' }) rowsAlreadyInset: boolean = false;
  @State nameScale: number = 1;
  @State nameLines: number = 6;
  @State nameX: number = 0.5;
  @State nameY: number = 0.5;
  @State subScale: number = 1;
  @State subLines: number = 2;
  @State subX: number = 0.5;
  @State subY: number = 1;
  @State subInfo: string = 'room';
  @State gridScale: number = 1;
  @State gridCornerRatio: number = 1;
  /** 课程卡统一底色开关 — 预览样例卡与真实周视图同一套取色规则 (courseBg 同口径) */
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  /**
   * 预览卡尺寸要用到的其余只读输入 — 本页未提供这些设置项的滑杆, aboutToAppear 读一次即可
   * (与 gridScale/gridCornerRatio 同样的既有约定: 只有本页自己的滑杆才需要 @State 实时联动,
   * 跨设置页实时联动超出本次走查范围)。
   */
  private rowScalePref: number = 1;
  private adaptiveHeightPref: boolean = false;
  private longBreakPref: boolean = false;
  /** 节次栏设置 (PeriodHeaderSettingsPage 的六项 + 两个滑杆) — 预览卡宽度算的是日列宽,
   *  日列宽 = (内容总宽 − 节次栏宽度) / 可见天数, 节次栏宽度随这些设置变化。 */
  private periodHeaderStyle: string = 'arabic';
  private periodHeaderLayout: string = 'legacy';
  private periodHeaderHanging: number = 0;
  private periodHeaderShowX: boolean = false;
  private periodHeaderHideTime: boolean = false;
  private periodHeaderTimeAlignment: string = 'dash';
  private periodHeaderFontScale: number = 1;
  private periodHeaderWidthScale: number = 1;
  /** 可见天数 — 日列宽按可见天数均分内容总宽减节次栏宽度后的剩余宽度 */
  private visibleDayCount: number = 7;
  /** previewMetrics() 结果缓存 — 见该方法注释 */
  private previewMetricsCacheKey: string = '';
  private previewMetricsCache: PreviewCardMetrics = new PreviewCardMetrics();
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const ctx: Context = getContext(this);
      const spec: GridCardTextSpec = getGridCardText(ctx);
      this.nameScale = spec.name.scale;
      this.nameLines = spec.name.maxLines;
      this.nameX = spec.name.x;
      this.nameY = spec.name.y;
      this.subScale = spec.sub.scale;
      this.subLines = spec.sub.maxLines;
      this.subX = spec.sub.x;
      this.subY = spec.sub.y;
      this.subInfo = getGridSubInfo(ctx);
      this.gridScale = getGridScale(ctx);
      this.gridCornerRatio = getGridCornerRatio(ctx);
      this.rowScalePref = getGridRowScale(ctx);
      this.adaptiveHeightPref = isGridAdaptiveHeight(ctx);
      this.longBreakPref = isGridLongBreakSpacing(ctx);
      this.periodHeaderStyle = getPeriodHeaderStyle(ctx);
      this.periodHeaderLayout = getPeriodHeaderLayout(ctx);
      this.periodHeaderHanging = getPeriodHeaderHanging(ctx);
      this.periodHeaderShowX = isPeriodHeaderShowX(ctx);
      this.periodHeaderHideTime = isPeriodHeaderHideTime(ctx);
      this.periodHeaderTimeAlignment = getPeriodHeaderTimeAlignment(ctx);
      this.periodHeaderFontScale = getPeriodHeaderFontScale(ctx);
      this.periodHeaderWidthScale = getPeriodHeaderWidthScale(ctx);
      this.visibleDayCount = Math.max(AppPrefs.getVisibleDays().size, 1);
    } catch (e) {
      console.error('GridTextSettingsPage: load failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_op_failed')) });
    }
  }

  private commit(): void {
    const spec: GridCardTextSpec = new GridCardTextSpec(
      new GridTextSpec(this.nameScale, Math.round(this.nameLines), this.nameX, this.nameY),
      new GridTextSpec(this.subScale, Math.round(this.subLines), this.subX, this.subY),
    );
    setGridCardText(getContext(this), spec);
  }

  private resetAll(): void {
    const defaults: GridCardTextSpec = defaultGridCardTextSpec();
    this.nameScale = defaults.name.scale;
    this.nameLines = defaults.name.maxLines;
    this.nameX = defaults.name.x;
    this.nameY = defaults.name.y;
    this.subScale = defaults.sub.scale;
    this.subLines = defaults.sub.maxLines;
    this.subX = defaults.sub.x;
    this.subY = defaults.sub.y;
    this.commit();
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.grid_text_title'),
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
        this.Preview();
        SettingsFooter({ text: $r('app.string.grid_text_scope') });
        Text($r('app.string.grid_text_course_name'))
          .fontSize(SettingsLayout.cardTitleStyle.fontSize)
          .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
          .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface);
        this.NameSliders();
        if (this.subInfo === GRID_SUB_INFO_NONE) {
          SettingsFooter({ text: $r('app.string.grid_text_sub_hidden') });
        } else {
          Text(this.subInfo === GRID_SUB_INFO_TEACHER
            ? $r('app.string.settings_grid_sub_teacher') : $r('app.string.settings_grid_sub_room'))
            .fontSize(SettingsLayout.cardTitleStyle.fontSize)
            .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
            .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface);
          this.SubSliders();
        }
        Button($r('app.string.appearance_reset_defaults'))
          .fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).primary)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .constraintSize({ minHeight: 40 })
          .borderRadius(16)
          .width('100%')
          .onClick((): void => { this.resetAll(); });
      }.width('100%').padding(16).alignItems(HorizontalAlign.Start);
    }
    .align(Alignment.TopStart).width('100%').height('100%').scrollBar(BarState.Off)
    .onDidScroll((): void => { this.scrollY = this.scroller.currentOffset().yOffset; });
  }

  /** 两张样例卡 (一节课/两节课), 用真实渲染组件 GridCardTextView, 与网格/冲突卡片同一份实现。 */
  @Builder
  Preview() {
    Scroll() {
      Row({ space: 12 }) {
        ForEach([1, 2], (periods: number) => {
          Column() {
            GridCardTextView({
              name: getContext(this).resourceManager.getStringSync($r('app.string.grid_text_sample_course').id),
              sub: this.subInfo === GRID_SUB_INFO_NONE ? '' : getContext(this).resourceManager.getStringSync(
                (this.subInfo === GRID_SUB_INFO_TEACHER ? $r('app.string.grid_text_sample_teacher') : $r('app.string.grid_text_sample_room')).id),
              subColor: this.previewMetrics(periods).textColor,
              subOpacity: 0.8,
              color: this.previewMetrics(periods).textColor,
              gridScale: this.previewMetrics(periods).scale,
              innerH: this.previewMetrics(periods).innerHeightDp,
              innerW: this.previewMetrics(periods).innerWidthDp,
              nameLines: Math.round(this.nameLines),
              subLines: this.subInfo === GRID_SUB_INFO_NONE ? 0 : Math.round(this.subLines),
              nameScale: this.nameScale,
              subScale: this.subScale,
              nameX: this.nameX,
              nameY: this.nameY,
              subX: this.subX,
              subY: this.subY,
            });
          }
          // 真实课程卡同一套内边距 (CourseTableView.CourseOverlayCard: .padding(4*effScale)),
          // innerH/innerW 已按这份内边距折算; 不加这层 padding 文字位置会算错(多算出一圈空白)。
          .width(this.previewMetrics(periods).outerWidthDp)
          .height(this.previewMetrics(periods).outerHeightDp)
          .padding(4 * this.previewMetrics(periods).scale)
          .borderRadius(12 * this.previewMetrics(periods).scale * this.previewMetrics(periods).cornerRatio)
          .backgroundColor(this.previewMetrics(periods).backgroundColor);
        }, (periods: number): string => `grid-text-preview-${periods}`);
      }
      // 横向 Scroll 里的 Row 不能写死 width('100%'): 网格缩放调大、卡片比视口宽时, 固定宽度
      // 会把超出部分直接裁掉, Scroll 也就没有多余内容可以滚动; 改用 minWidth 只兜底"内容比视口
      // 窄时居中铺满", 内容变宽时 Row 能跟着撑开, Scroll 才滚得动。
      .constraintSize({ minWidth: '100%' })
      .justifyContent(FlexAlign.Center);
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .align(Alignment.Center)
    .width('100%')
    .padding(12)
    .borderRadius(SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).surfaceContainerLow);
  }

  /** 文字测量 — 与 PeriodHeaderSettingsPage.previewMeasure 同写法, 喂给 resolveHeaderColumnWidthDp */
  private previewHeaderMeasure(): HeaderMeasureFn {
    const mu = this.getUIContext().getMeasureUtils();
    return (text: string, fontSize: number, fontWeight: number): number => {
      const size: SizeOptions = mu.measureTextSize({ textContent: text, fontSize: fontSize, fontWeight: fontWeight });
      return px2vp(Number(size.width));
    };
  }

  /**
   * 预览卡尺寸, 优先取真实网格最近一次显示时的输入快照(GridPreviewEnvironment, 932c0c43c/#576
   * 「设置页预览与课表网格采用同一套尺寸」走查补齐) — 与安卓 rememberGridPreviewMetrics 同样,
   * 网格已经显示过时预览与课表共用同一套数字, 不再各自按一个写死的近似值另算一遍; 行高/间隙/
   * 列宽/缩放都用 resolveSlotHeightDp/resolveRowGapDp/resolveHeaderColumnWidthDp/
   * resolveDayColumnWidthDp 按当前设置现算, 日列宽随节次栏设置(样式/布局/字号/宽度滑杆等)变化。
   * 网格还没显示过(冷启动直接进设置页)时, currentOrSampleGridPreviewEnvironment() 按屏幕尺寸
   * 退回安全样例, 不再退回与屏幕无关的 110/70 固定近似值。
   * 底色/文字色: 两张样例卡各自构造一个独立 groupId 的样例课程("grid-text-preview-0"/"-1"),
   * 走与真实周视图 CourseTableView.courseBg/courseFg 完全相同的取色函数(pickCourseColorWithGroupRows
   * + textColorOnHex), 而不是中性的 surfaceContainerLow/onSurface — 安卓 GridTextPreview 直接
   * 复用 CourseOverlayCard 达到的效果, 本端用同一套取色规则换算到同样的结果(932c0c43c/#576 走查补齐)。
   */
  private previewMetrics(periods: number): PreviewCardMetrics {
    // Preview() 对同一张样例卡会在多个属性(.width/.height/.padding/.borderRadius/
    // GridCardTextView 的 color/subColor/gridScale/innerH/innerW)各自调用一次
    // previewMetrics(periods), 按 periods 与全部会影响结果的输入拼一个缓存键, 命中时
    // 直接复用, 不重复构造样例课程、取色或重算一遍网格尺寸。
    const key: string = `${periods}|${this.isDark}|${this.courseColorless}|${this.gridScale}|${this.gridCornerRatio}`;
    if (this.previewMetricsCacheKey === key) {
      return this.previewMetricsCache;
    }
    const m: PreviewCardMetrics = new PreviewCardMetrics();
    const sample: CourseEntity = new CourseEntity({
      groupId: `grid-text-preview-${periods - 1}`, courseName: '', color: '',
      day: 1, startNode: 1, step: periods, startWeek: 1, endWeek: 1,
    });
    const neutral: string = colors(this.isDark).secondaryContainer;
    m.backgroundColor = pickCourseColorWithGroupRows(
      sample, [sample], this.isDark, this.courseColorless, neutral, CourseHueStore.hueFor(sample.groupId));
    m.textColor = textColorOnHex(m.backgroundColor, this.isDark, colors(this.isDark).onSurface);

    // 卡片宽高: 优先取真实网格最近一次显示时的输入快照, 从未显示过时按屏幕尺寸退回样例
    // (currentOrSampleGridPreviewEnvironment, 932c0c43c/#576 走查补齐) — 行高/间隙/列宽/缩放/
    // 圆角都按当前设置现算, 与真实网格共用同一套计算函数, 不另写一份近似值。
    const env: GridPreviewEnvironment = currentOrSampleGridPreviewEnvironment();
    const scale: number = this.gridScale;
    const slotHeightDp: number = resolveSlotHeightDp(
      env, scale, this.rowScalePref, this.adaptiveHeightPref, this.longBreakPref);
    const rowGapDp: number = resolveRowGapDp(scale);
    // 日列宽 = 内容总宽减节次栏宽度后按可见天数均分; 节次栏宽度用与真实网格相同的
    // resolveHeaderColumnWidthDp 求解, 随节次栏设置(样式/布局/字号/宽度滑杆等)变化。
    const contentHeightDp: number = resolveHeaderMinContentHeightDp(env, slotHeightDp, scale);
    const totalWidthDp: number = resolveContentWidthDp(env, scale);
    const headerWidthDp: number = resolveHeaderColumnWidthDp(
      resolveHeaderSlots(env), this.periodHeaderLayout, this.periodHeaderStyle, scale,
      this.previewHeaderMeasure(), this.periodHeaderHanging, this.periodHeaderShowX, this.periodHeaderHideTime,
      this.periodHeaderTimeAlignment === 'center', contentHeightDp, totalWidthDp,
      this.periodHeaderFontScale, this.periodHeaderWidthScale,
    );
    const dayColumnWidthDp: number = resolveDayColumnWidthDp(env, scale, headerWidthDp, this.visibleDayCount);

    m.outerWidthDp = previewCardOuterWidthDp(dayColumnWidthDp);
    m.outerHeightDp = previewCardOuterHeightDp(slotHeightDp, rowGapDp, periods);
    m.innerWidthDp = previewCardInnerWidthDp(m.outerWidthDp, scale);
    m.innerHeightDp = previewCardInnerHeightDp(m.outerHeightDp, scale);
    m.scale = scale;
    m.cornerRatio = this.gridCornerRatio;
    this.previewMetricsCacheKey = key;
    this.previewMetricsCache = m;
    return m;
  }

  @Builder
  NameSliders() {
    SettingsGroupedContent({ horizontalInset: SettingsLayout.cardInset, verticalInset: SettingsLayout.cardGap, verticalSpace: SettingsLayout.cardGap }) {
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.appearance_text_size').id)} ${percentText(this.nameScale)}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.nameScale, min: GRID_CARD_TEXT_SCALE_RANGE_MIN, max: GRID_CARD_TEXT_SCALE_RANGE_MAX, step: 0.05 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onNameScaleChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.grid_text_max_lines').id)} ${Math.round(this.nameLines)}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.nameLines, min: GRID_NAME_LINES_RANGE_MIN, max: GRID_NAME_LINES_RANGE_MAX, step: 1 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onNameLinesChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.grid_text_vertical').id)} ${positionLabel(this.nameY, $r('app.string.grid_text_top'), $r('app.string.grid_text_bottom'), getContext(this))}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.nameY, min: 0, max: 1, step: 0.05 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onNameYChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.grid_text_horizontal').id)} ${positionLabel(this.nameX, $r('app.string.grid_text_left'), $r('app.string.grid_text_right'), getContext(this))}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.nameX, min: 0, max: 1, step: 0.05 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onNameXChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
    }
  }

  @Builder
  SubSliders() {
    SettingsGroupedContent({ horizontalInset: SettingsLayout.cardInset, verticalInset: SettingsLayout.cardGap, verticalSpace: SettingsLayout.cardGap }) {
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.appearance_text_size').id)} ${percentText(this.subScale)}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.subScale, min: GRID_CARD_TEXT_SCALE_RANGE_MIN, max: GRID_CARD_TEXT_SCALE_RANGE_MAX, step: 0.05 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onSubScaleChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.grid_text_max_lines').id)} ${Math.round(this.subLines)}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.subLines, min: GRID_SUB_LINES_RANGE_MIN, max: GRID_SUB_LINES_RANGE_MAX, step: 1 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onSubLinesChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.grid_text_vertical').id)} ${positionLabel(this.subY, $r('app.string.grid_text_top'), $r('app.string.grid_text_bottom'), getContext(this))}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.subY, min: 0, max: 1, step: 0.05 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onSubYChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
      Column({ space: 8 }) {
        Text(`${getContext(this).resourceManager.getStringSync($r('app.string.grid_text_horizontal').id)} ${positionLabel(this.subX, $r('app.string.grid_text_left'), $r('app.string.grid_text_right'), getContext(this))}`)
          .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
        Slider({ value: this.subX, min: 0, max: 1, step: 0.05 })
          .width('100%').height(40).selectedColor(colors(this.isDark).primary)
          .onChange((value: number, mode: SliderChangeMode): void => { this.onSubXChange(value, mode); });
      }.width('100%').alignItems(HorizontalAlign.Start);
    }
  }

  private onNameScaleChange(value: number, mode: SliderChangeMode): void {
    this.nameScale = Math.round(value * 20) / 20;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.commit();
    }
  }

  private onNameLinesChange(value: number, mode: SliderChangeMode): void {
    this.nameLines = value;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.nameLines = Math.round(this.nameLines);
      this.commit();
    }
  }

  private onNameYChange(value: number, mode: SliderChangeMode): void {
    this.nameY = Math.round(value * 20) / 20;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.commit();
    }
  }

  private onNameXChange(value: number, mode: SliderChangeMode): void {
    this.nameX = Math.round(value * 20) / 20;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.commit();
    }
  }

  private onSubScaleChange(value: number, mode: SliderChangeMode): void {
    this.subScale = Math.round(value * 20) / 20;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.commit();
    }
  }

  private onSubLinesChange(value: number, mode: SliderChangeMode): void {
    this.subLines = value;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.subLines = Math.round(this.subLines);
      this.commit();
    }
  }

  private onSubYChange(value: number, mode: SliderChangeMode): void {
    this.subY = Math.round(value * 20) / 20;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.commit();
    }
  }

  private onSubXChange(value: number, mode: SliderChangeMode): void {
    this.subX = Math.round(value * 20) / 20;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.commit();
    }
  }
}

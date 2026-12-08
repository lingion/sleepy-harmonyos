/**
 * SettingsCards — 设置页卡片领域封装
 *
 * 1:1 翻译 Android ui/component/SettingsCards.kt (commit e1b61c5c0 / PR #519)。
 *
 * 职责(与 Android 一致):
 *   - SectionHeader: 分组标题 + 可选副标题
 *   - SettingsCard: 可折叠卡(手风琴), 标题行点击展开/收起
 *   - SettingsFlatCard: 不折叠的平铺卡, 标题与选项同行(窄屏/大字体换行)
 *   - DisplayModeOption: 单选项行, 选中态主色 + 勾选徽标
 *   - SettingToggleRow: 开关行
 *
 * 平台差异(必须说清):
 *   1. Android 每个 composable 的 `SettingsLayout.isGlasmioSettings` 分支
 *      (GlasmioSectionTitle / GlasmioGroupedList / SfIcon / GlassSwitch /
 *      LocalGlassColors / glassSurfaceBackground / rememberGlassMaterialScope)
 *      在 HarmonyOS 侧无对应物, 整体省略, 只翻译 Material 分支。
 *   2. Android SettingsCard 依赖 AccordionHeader / AccordionContent 两个内部件,
 *      HarmonyOS 侧无这两个件, 本文件按同构内联实现(标题行 + 展开区显隐)。
 *   3. Android SettingsFlatCard 用 BoxWithConstraints + rememberTextMeasurer
 *      实测文字宽度决定「标题与选项同行」还是「换行」。ArkUI 没有等价的运行时
 *      文字测量 API, 因此改用 onAreaChange 实测容器宽度 + 字符数估算选项宽度,
 *      判定口径与 Android 一致(titleWidth + controlGap + tabWidth <= maxWidth)。
 *   4. Android 的 Modifier.dbgTag / testTag 在 HarmonyOS 侧没有对应机制, 不提供 dbg 参数。
 *   5. Android DisplayModeOption 的 animateColorAsState / AnimatedVisibility
 *      在 HarmonyOS 侧用 .animation() + 条件渲染近似。
 *   6. Android 的 `semantics { selected = selected }` / `stateDescription`
 *      在 HarmonyOS 侧用 accessibilitySelected / accessibilityDescription 对应。
 */
import {
  colors,
  SleepySpacing,
  SleepyShapes,
  SleepyTypography,
  STORAGE_KEY_IS_DARK,
  STORAGE_KEY_THEME
} from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { SegmentedSwitcher } from './SegmentedSwitcher';
import {
  SettingsLayout,
  SettingsAlpha,
  SettingsGroupedList,
  SettingsPreferenceEntry
} from './SettingsLayout';

/** 手风琴标题行最小高度 — Android AccordionHeader heightIn(min = 48.dp) 硬编码默认值(非 SettingsLayout.minRowHeight=52) */
const ACCORDION_HEADER_MIN_HEIGHT: number = 48;
/** 手风琴标题行左右内边距 — Android AccordionHeader contentPadding 的 horizontal = 16.dp 硬编码默认值(数值与 cardInset 相同, 但源码语义独立) */
const ACCORDION_HEADER_HORIZONTAL_PADDING: number = 16;
/** 手风琴标题行上下内边距 — Android AccordionHeader contentPadding 的 vertical = 8.dp 硬编码默认值 */
const ACCORDION_HEADER_VERTICAL_PADDING: number = 8;
/** 手风琴标题行标题与箭头间距 — Android AccordionHeader horizontalArrangement = spacedBy(8.dp) 硬编码默认值(非 controlGap=12) */
const ACCORDION_HEADER_GAP: number = 8;
/** 手风琴箭头边长 — Android AccordionChevron Icon.size(24.dp)(非 disclosureSize=20, 那是 KeyboardArrowRight 专用 token) */
const ACCORDION_CHEVRON_SIZE: number = 24;
/** 勾选徽标边长 — Android Icons.Outlined.Check size(20.dp) */
const CHECK_BADGE_SIZE: number = 20;
/** SettingsFlatCard 控件最小高度 — Android 非 LiquidGlass 分支 coerceAtLeast(44.dp) */
const FLAT_CONTROL_MIN_HEIGHT: number = 44;
/** SegmentedSwitcher 组件固定高度 — 现有 SegmentedSwitcher.ets 的 .height(42) */
const SEGMENTED_SWITCHER_HEIGHT: number = 42;
/** Android labelWidths 估算余量 — (labelWidth + 28.dp) * options.size */
const FLAT_LABEL_PAD: number = 28;
/** Android titleWidth 估算用的平均字宽系数(14fp 中文/拉丁混排的保守上界) */
const FLAT_CHAR_WIDTH_RATIO: number = 1.0;

@Builder
function settingsCardsEmptyBuilder(): void {
}

// ═══════════════════════════════════════════════════════════════
// SectionHeader — 分组标题
// Android Material 分支:
//   Column(fillMaxWidth, spacedBy(descriptionGap)) {
//     Text(title, headingStyle, onBackground)
//     if (!subtitle.isNullOrBlank()) Text(subtitle, descriptionStyle, onSurfaceVariant)
//   }
// ═══════════════════════════════════════════════════════════════
@Component
export struct SectionHeader {
  title: ResourceStr = '';
  /** 副标题 — 空串视为无 (Android subtitle.isNullOrBlank()) */
  subtitle: ResourceStr = '';

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  build() {
    Column({ space: SettingsLayout.descriptionGap }) {
      Text(this.title)
        .fontSize(SettingsLayout.headingStyle.fontSize)
        .lineHeight(SettingsLayout.headingStyle.lineHeight)
        .fontWeight(SettingsLayout.headingStyle.fontWeight)
        .fontColor(colors(this.isDark).onBackground)
      if (this.hasSubtitle()) {
        Text(this.subtitle)
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
          .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsCard — 可折叠卡
// Android Material 分支:
//   Column(fillMaxWidth).clip(cardShape).background(surfaceContainer) {
//     AccordionHeader(expanded, onToggle) { Text(title, headingStyle, onSurface) }
//     AccordionContent(expanded) {
//       Column(padding(start/end = cardInset, top = headerGap, bottom = cardInset)) { content() }
//     }
//   }
// cardShape 非 LiquidGlass 分支 = SleepyTheme.shapes.large
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsCard {
  title: ResourceStr = '';
  /** 展开态 — 对应 Android expanded: Boolean */
  expanded: boolean = false;
  /** 标题行点击 — 对应 Android onToggle: () -> Unit */
  onToggle?: () => void;
  @BuilderParam content: () => void = settingsCardsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Column() {
      // ── 手风琴标题行 (Android AccordionHeader) ──
      Row({ space: ACCORDION_HEADER_GAP }) {
        Text(this.title)
          .fontSize(SettingsLayout.headingStyle.fontSize)
          .lineHeight(SettingsLayout.headingStyle.lineHeight)
          .fontWeight(SettingsLayout.headingStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface)
          .layoutWeight(1)
        // Android AccordionChevron: Icons.Outlined.ExpandMore, size(24.dp), rotate 0↔180, tint = onSurfaceVariant
        Image($r('app.media.ic_expand_more')).rotate({ angle: this.expanded ? 180 : 0 })
          .width(ACCORDION_CHEVRON_SIZE)
          .height(ACCORDION_CHEVRON_SIZE)
          .fillColor(colors(this.isDark).onSurfaceVariant)
      }
      .width('100%')
      .constraintSize({ minHeight: ACCORDION_HEADER_MIN_HEIGHT })
      .padding({
        left: ACCORDION_HEADER_HORIZONTAL_PADDING,
        right: ACCORDION_HEADER_HORIZONTAL_PADDING,
        top: ACCORDION_HEADER_VERTICAL_PADDING,
        bottom: ACCORDION_HEADER_VERTICAL_PADDING
      })
      .alignItems(VerticalAlign.Center)
      // Android stateDescription(accordion_expanded / accordion_collapsed) 的对应
      .accessibilityDescription(this.expanded ? 'expanded' : 'collapsed')
      .onClick(() => {
        if (this.onToggle !== undefined) {
          this.onToggle();
        }
      })

      // ── 手风琴内容区 (Android AccordionContent) ──
      if (this.expanded) {
        Column() {
          this.content()
        }
        .width('100%')
        .padding({
          left: SettingsLayout.cardInset,
          right: SettingsLayout.cardInset,
          top: SettingsLayout.headerGap,
          bottom: SettingsLayout.cardInset
        })
      }
    }
    .width('100%')
    .borderRadius(SleepyShapes.large)
    .backgroundColor(SettingsLayout.groupColor(this.isDark))
    .clip(true)
  }
}

// ═══════════════════════════════════════════════════════════════
// DisplayModeOption — 单选项行
// Android Material 分支:
//   Row(fillMaxWidth).noRippleGlassClickable(onClick)
//     .semantics { selected = selected }
//     .heightIn(min = minRowHeight).padding(vertical = 8.dp)
//     .horizontalArrangement = spacedBy(controlGap)
//   {
//     Column(weight(1f), spacedBy(descriptionGap)) { label(itemStyle, 选中 primary 否则 onSurface); subtitle? }
//     AnimatedVisibility(selected) { Icon(Check, 20.dp, primary) }
//   }
// ═══════════════════════════════════════════════════════════════
@Component
export struct DisplayModeOption {
  label: ResourceStr = '';
  subtitle: ResourceStr = '';
  selected: boolean = false;
  onSelect?: () => void;
  showTopSeparator: boolean = true;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  build() {
    Column() {
      if (this.showTopSeparator) {
        Row()
          .width('100%')
          .height(SettingsLayout.dividerThickness)
          .margin({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset })
          .backgroundColor(SettingsLayout.separatorColor(this.isDark))
      }

      Row({ space: SettingsLayout.controlGap }) {
        Column({ space: SettingsLayout.descriptionGap }) {
          Text(this.label)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontWeight(SettingsLayout.itemStyle.fontWeight)
            .fontColor(this.selected ? colors(this.isDark).primary : colors(this.isDark).onSurface)
          if (this.hasSubtitle()) {
            Text(this.subtitle)
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        // 勾选徽标 — Android AnimatedVisibility(visible = selected) { Icon(Check, primary, 20.dp) }
        if (this.selected) {
          Image($r('app.media.ic_check'))
            .width(CHECK_BADGE_SIZE)
            .height(CHECK_BADGE_SIZE)
            .fillColor(colors(this.isDark).primary)
            .transition(TransitionEffect.OPACITY)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: SettingsLayout.minRowHeight })
      .padding({ top: SettingsLayout.toggleRowVerticalPadding, bottom: SettingsLayout.toggleRowVerticalPadding })
      .alignItems(VerticalAlign.Center)
      // Android semantics { this.selected = selected } 的 HarmonyOS 对应
      .accessibilitySelected(this.selected)
      .accessibilityRole(AccessibilityRoleType.RADIO)
      .onClick(() => {
        if (this.onSelect !== undefined) {
          this.onSelect();
        }
      })
    }
    .width('100%')
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingToggleRow — 开关行
// Android Material 分支:
//   Row(fillMaxWidth).heightIn(min = minRowHeight).padding(vertical = 8.dp)
//     .horizontalArrangement = spacedBy(controlGap)
//   {
//     Column(weight(1f), spacedBy(descriptionGap)) { label(itemStyle, onSurface); subtitle? }
//     Switch(checked, onCheckedChange)
//   }
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingToggleRow {
  label: ResourceStr = '';
  checked: boolean = false;
  onCheckedChange?: (value: boolean) => void;
  subtitle: ResourceStr = '';
  showTopSeparator: boolean = true;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  build() {
    Column() {
      if (this.showTopSeparator) {
        Row()
          .width('100%')
          .height(SettingsLayout.dividerThickness)
          .margin({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset })
          .backgroundColor(SettingsLayout.separatorColor(this.isDark))
      }

      Row({ space: SettingsLayout.controlGap }) {
        Column({ space: SettingsLayout.descriptionGap }) {
          Text(this.label)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontWeight(SettingsLayout.itemStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface)
          if (this.hasSubtitle()) {
            Text(this.subtitle)
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.checked })
          .selectedColor(colors(this.isDark).primary)
          .onChange((on: boolean) => {
            if (this.onCheckedChange !== undefined) {
              this.onCheckedChange(on);
            }
          })
      }
      .width('100%')
      .constraintSize({ minHeight: SettingsLayout.minRowHeight })
      .padding({ top: SettingsLayout.toggleRowVerticalPadding, bottom: SettingsLayout.toggleRowVerticalPadding })
      .alignItems(VerticalAlign.Center)
      .accessibilityRole(AccessibilityRoleType.SWITCH)
      .accessibilityChecked(this.checked)
    }
    .width('100%')
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsFlatCard — 不折叠的平铺卡
// Android Material 分支:
//   Column(fillMaxWidth).clip(cardShape).background(surfaceContainer)
//     .padding(horizontal = cardInset, vertical = 12.dp)
//     .verticalArrangement = spacedBy(headerGap)
//   {
//     BoxWithConstraints {
//       inline = options.isNotEmpty() && titleWidth + controlGap + tabWidth <= maxWidth
//       if (inline) Row(minHeight = minRowHeight, spacedBy(controlGap)) { title(weight 1f); choices(tabWidth) }
//       else Column(spacedBy(headerGap)) { title; if (options.isNotEmpty()) choices(fillMaxWidth) }
//     }
//     if (!subtitle.isNullOrBlank()) Text(subtitle, descriptionStyle, onSurfaceVariant)
//     content()
//   }
// tabWidth = (maxLabelWidth + 32.dp) * options.size + 8.dp
// controlHeight = (maxLabelHeight + 16.dp).coerceAtLeast(44.dp)
// choices: tabWidth <= maxWidth 时 SegmentedSwitcher, 否则逐条 DisplayModeOption
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsFlatCard {
  title: ResourceStr = '';
  subtitle: ResourceStr = '';
  /** 选项文案 — 空数组 = 单开关卡, 由 content 自行露出开关 */
  options: string[] = [];
  selectedKey: number = 0;
  onSelect?: (index: number) => void;
  @BuilderParam content: () => void = settingsCardsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  /** 容器可用宽度 — onAreaChange 实测, 对应 Android BoxWithConstraints.maxWidth */
  @State private containerWidth: number = 0;

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  private hasOptions(): boolean {
    return this.options.length > 0;
  }

  /** 估算最宽选项文案宽度 — Android 用 rememberTextMeasurer 实测, 此处按字号保守估算 */
  private maxLabelWidth(): number {
    let widest: number = 0;
    for (const option of this.options) {
      const width: number = option.length * SleepyTypography.labelLarge.fontSize * FLAT_CHAR_WIDTH_RATIO;
      if (width > widest) {
        widest = width;
      }
    }
    return widest;
  }

  /** Android tabWidth = (maxLabelWidth + 32.dp) * options.size + 8.dp */
  private tabWidth(): number {
    return (this.maxLabelWidth() + FLAT_LABEL_PAD + SleepySpacing.xxs) * this.options.length + SleepySpacing.xs;
  }

  /** Android controlHeight = (maxLabelHeight + 16.dp).coerceAtLeast(44.dp) */
  private controlHeight(): number {
    return Math.max(SleepyTypography.labelLarge.lineHeight + SleepySpacing.md, FLAT_CONTROL_MIN_HEIGHT);
  }

  /** Android inline = options.isNotEmpty() && titleWidth + controlGap + tabWidth <= maxWidth */
  private isInline(): boolean {
    if (!this.hasOptions() || this.containerWidth <= 0) {
      return false;
    }
    const titleWidth: number = this.flatTitleLength() * SettingsLayout.headingStyle.fontSize * FLAT_CHAR_WIDTH_RATIO;
    return titleWidth + SettingsLayout.controlGap + this.tabWidth() <= this.containerWidth;
  }

  private flatTitleLength(): number {
    if (typeof this.title === 'string') {
      return this.title.length;
    }
    return 24;
  }

  /** Android choices: tabWidth <= maxWidth 时用 SegmentedSwitcher, 否则逐条单选行 */
  private useSegmented(): boolean {
    if (this.containerWidth <= 0) {
      return true;
    }
    return this.tabWidth() <= this.containerWidth;
  }

  @Builder
  Choices() {
    if (this.useSegmented()) {
      SegmentedSwitcher({
        labels: this.options,
        selectedIndex: this.selectedKey,
        isDark: this.isDark,
        onSelect: (index: number) => {
          if (this.onSelect !== undefined) {
            this.onSelect(index);
          }
        }
      })
        .width('100%')
        .height(this.controlHeight())
    } else {
      // 长翻译 / 大字体必须保持可读可点 — Android 逐条 DisplayModeOption
      Column() {
        ForEach(this.options, (label: string, index: number) => {
          DisplayModeOption({
            label: label,
            subtitle: '',
            selected: index === this.selectedKey,
            showTopSeparator: index > 0,
            onSelect: (): void => {
              if (this.onSelect !== undefined) {
                this.onSelect(index);
              }
            }
          })
        }, (label: string, index: number) => `${index}:${label}`)
      }
      .width('100%')
    }
  }

  build() {
    Column({ space: SettingsLayout.headerGap }) {
      if (this.isInline()) {
        // 标题与选项同行 — Android Row(minHeight = minRowHeight, spacedBy(controlGap))
        Row({ space: SettingsLayout.controlGap }) {
          Text(this.title)
            .fontSize(SettingsLayout.headingStyle.fontSize)
            .lineHeight(SettingsLayout.headingStyle.lineHeight)
            .fontWeight(SettingsLayout.headingStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface)
            .layoutWeight(1)
          Column() {
            this.Choices()
          }
          .width(this.tabWidth())
        }
        .width('100%')
        .constraintSize({ minHeight: SettingsLayout.minRowHeight })
        .alignItems(VerticalAlign.Center)
      } else {
        Column({ space: SettingsLayout.headerGap }) {
          Text(this.title)
            .fontSize(SettingsLayout.headingStyle.fontSize)
            .lineHeight(SettingsLayout.headingStyle.lineHeight)
            .fontWeight(SettingsLayout.headingStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface)
          if (this.hasOptions()) {
            this.Choices()
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      if (this.hasSubtitle()) {
        Text(this.subtitle)
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurfaceVariant)
      }

      this.content()
    }
    .width('100%')
    .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset, top: SettingsLayout.rowVerticalPadding, bottom: SettingsLayout.rowVerticalPadding })
    .borderRadius(SleepyShapes.large)
    .backgroundColor(SettingsLayout.groupColor(this.isDark))
    .clip(true)
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const width: number = Number(newValue.width);
      if (width > 0 && Math.abs(width - this.containerWidth) > 1) {
        this.containerWidth = width;
      }
    })
  }
}

// ── 保留导出: 让调用方可直接复用 SettingsGroupedList / SettingsPreferenceEntry ──
export { SettingsGroupedList, SettingsPreferenceEntry };

/**
 * SettingsCards — 设置页卡片领域封装
 *
 * 1:1 翻译 Android ui/component/SettingsCards.kt (commit e1b61c5c0 / PR #519)。
 *
 * 职责(与 Android 一致):
 *   - SettingsChoiceControl: 设置与编辑页的多选一控件 (分段条, 放不下时改单选行)
 *   - SettingsCard: 可折叠卡(手风琴), 标题行点击展开/收起
 *   - SettingsFlatCard: 不折叠的平铺卡, 标题、说明、控件自上而下
 *   - DisplayModeOption: 单选项行, 选中态主色 + 勾选徽标
 *   - SettingToggleRow: 开关行
 *
 * 平台差异(必须说清):
 *   1. Android 每个 composable 的 `SettingsLayout.isGlasmioSettings` 分支
 *      (GlasmioSectionTitle / GlasmioGroupedList / SfIcon / GlassSwitch /
 *      LocalGlassColors / glassSurfaceBackground / rememberGlassMaterialScope)
 *      的玻璃材质在 HarmonyOS 侧无对应物; 分支的结构/几何差异(26 圆角、
 *      内容区裸 Column、行内缩口径)按 dockTheme == liquid_glass 翻译,
 *      与 MinePage/BackupPage/AppearancePage 既有分支同口径。
 *   2. Android SettingsCard 依赖 AccordionHeader / AccordionContent 两个内部件,
 *      HarmonyOS 侧无这两个件, 本文件按同构内联实现(标题行 + 展开区显隐)。
 *   3. Android SettingsChoiceControl 用 BoxWithConstraints + rememberTextMeasurer 实测选项宽度;
 *      ArkUI 侧用 onAreaChange 实测容器宽度 + MeasureUtils 实测文字宽度, 判定口径一致。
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
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';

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
/** 手风琴箭头按钮触控盒 — Android AccordionIconButton GlassIconButton 分支 min 48 (AccordionControls.kt:117/:129) */
const ACCORDION_ICON_BUTTON_BOX: number = 48;
/** GlasmioPlainDisclosureButton 触控盒 — GlasmioChromeBridge.kt:326 Box.size(48.dp) */
const GLASMIO_PLAIN_DISCLOSURE_BOX: number = 48;
/** GlasmioPlainDisclosureButton chevron 边长 — GlasmioChromeBridge.kt:333 SfIcon size 20 */
const GLASMIO_PLAIN_DISCLOSURE_ICON: number = 20;
/** GlasmioPlainInfoButton 触控盒 — GlasmioChromeBridge.kt:352 Box.size(44.dp) */
const GLASMIO_PLAIN_INFO_BOX: number = 44;
/** GlasmioPlainInfoButton info.circle 边长 — GlasmioChromeBridge.kt:359 SfIcon size 22 */
const GLASMIO_PLAIN_INFO_ICON: number = 22;
/** GlasmioIsolatedIconButton 默认盒 — LocalGlassDimensions.iconButtonSize=44 (字节码实证), iconSize=20 (GlasmioChromeBridge.kt:373) */
const GLASMIO_ISOLATED_ICON_BOX: number = 44;
const GLASMIO_ISOLATED_ICON_SIZE: number = 20;
/** 勾选徽标边长 — Android Icons.Outlined.Check size(20.dp) */
const CHECK_BADGE_SIZE: number = 20;
/** SettingsChoiceControl 控件最小高度 — Android 非 LiquidGlass 分支 coerceAtLeast(44.dp) */
const CHOICE_CONTROL_MIN_HEIGHT: number = 44;
/** 分段文字两侧合计留白 — Android segmentWidth + 12.dp */
const CHOICE_SEGMENT_PAD: number = 12;
/** 分段条给徽标至少让出的宽度 */
const CHOICE_BADGE_MIN_WIDTH: number = 36;

@Builder
function settingsCardsEmptyBuilder(): void {
}

// ═══════════════════════════════════════════════════════════════
// GlasmioPlainDisclosureButton — GlasmioChromeBridge.kt:315-337
//   Box(48) clickable { SfIcon chevron.up/down size 20, tint = enabled ? tint : tint@0.38 }
// 平台差异: SfIcon 用 ic_chevron_up/down 承载; tint 默认 onSurfaceVariant。
// ═══════════════════════════════════════════════════════════════
@Component
export struct GlasmioPlainDisclosureButton {
  @Prop expanded: boolean = false;
  @Prop contentDesc: Resource = $r('app.string.expand');
  @Prop isInteractive: boolean = true;
  onToggle?: () => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Row() {
      Image(this.expanded ? $r('app.media.ic_chevron_up') : $r('app.media.ic_chevron_down'))
        .width(GLASMIO_PLAIN_DISCLOSURE_ICON).height(GLASMIO_PLAIN_DISCLOSURE_ICON)
        .fillColor(withAlpha(colors(this.isDark).onSurfaceVariant,
          this.isInteractive ? 1 : SettingsAlpha.dragDim))
    }
    .width(GLASMIO_PLAIN_DISCLOSURE_BOX).height(GLASMIO_PLAIN_DISCLOSURE_BOX)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .accessibilityText(this.contentDesc)
    .onClick(() => {
      if (!this.isInteractive) { return; }
      if (this.onToggle !== undefined) { this.onToggle(); }
    })
  }
}

// ═══════════════════════════════════════════════════════════════
// GlasmioPlainInfoButton — GlasmioChromeBridge.kt:344-363
//   Box(44) clickable { SfIcon info.circle size 22, tint = enabled ? primary : primary@0.38 }
// info.circle 描边圆圈 i 字形与 Android Material Icons.Outlined.Info (ic_info.svg) 同构。
// ═══════════════════════════════════════════════════════════════
@Component
export struct GlasmioPlainInfoButton {
  @Prop contentDesc: Resource = $r('app.string.expand');
  @Prop isInteractive: boolean = true;
  onActivated?: () => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Row() {
      Image($r('app.media.ic_info'))
        .width(GLASMIO_PLAIN_INFO_ICON).height(GLASMIO_PLAIN_INFO_ICON)
        .fillColor(withAlpha(colors(this.isDark).primary,
          this.isInteractive ? 1 : SettingsAlpha.dragDim))
    }
    .width(GLASMIO_PLAIN_INFO_BOX).height(GLASMIO_PLAIN_INFO_BOX)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .accessibilityText(this.contentDesc)
    .onClick(() => {
      if (!this.isInteractive) { return; }
      if (this.onActivated !== undefined) { this.onActivated(); }
    })
  }
}

// ═══════════════════════════════════════════════════════════════
// GlasmioIsolatedIconButton — GlasmioChromeBridge.kt:367-399
//   GlasmioIconButton(size = iconButtonSize(44), groupSurfaceSeparation 0)
//   { Icon(iconSize 20, tint = onSurfaceVariant) }
// 平台差异: HarmonyOS 无玻璃背板宿主, 用 44 盒 + 20 图标承载几何 (既有平台差异口径)。
// ═══════════════════════════════════════════════════════════════
@Component
export struct GlasmioIsolatedIconButton {
  @Prop icon: Resource | null = null;
  @Prop contentDesc: Resource = $r('app.string.expand');
  @Prop boxSize: number = GLASMIO_ISOLATED_ICON_BOX;
  @Prop iconSize: number = GLASMIO_ISOLATED_ICON_SIZE;
  /** 空串 = onSurfaceVariant (Android 默认 tint) */
  @Prop tint: string = '';
  @Prop isInteractive: boolean = true;
  onActivated?: () => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Row() {
      Image(this.icon)
        .width(this.iconSize).height(this.iconSize)
        .fillColor(this.tint !== '' ? this.tint : colors(this.isDark).onSurfaceVariant)
    }
    .width(this.boxSize).height(this.boxSize)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .accessibilityText(this.contentDesc)
    .opacity(this.isInteractive ? 1 : SettingsAlpha.dragDim)
    .onClick(() => {
      if (!this.isInteractive) { return; }
      if (this.onActivated !== undefined) { this.onActivated(); }
    })
  }
}

// ═══════════════════════════════════════════════════════════════
// AccordionHeaderRow — AccordionControls.kt:175-207
//   Row(fillMaxWidth).accordionToggle(expanded, onToggle, enabled)
//     .padding(contentPadding).heightIn(min 48), spacedBy(8), CenterVertically
//   { Box(weight 1){content}; actions(); AccordionIconButton }
// AccordionIconButton Material 分支 = GlassIconButton(min 48) { AccordionChevron(ExpandMore 24 rotate) };
// Glasmio 分支 = GlasmioPlainDisclosureButton(48 盒, chevron 20)。
// contentPadding 可由调用方覆写 (ImportSheet 粘贴行 h4 v8)。
// ═══════════════════════════════════════════════════════════════
@Component
export struct AccordionHeaderRow {
  @Prop expanded: boolean = false;
  onToggle?: () => void;
  @Prop isInteractive: boolean = true;
  @Prop horizontalPadding: number = ACCORDION_HEADER_HORIZONTAL_PADDING;
  @Prop verticalPadding: number = ACCORDION_HEADER_VERTICAL_PADDING;
  @BuilderParam content: () => void = settingsCardsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  private toggle(): void {
    if (!this.isInteractive) { return; }
    if (this.onToggle !== undefined) { this.onToggle(); }
  }

  build() {
    Row({ space: ACCORDION_HEADER_GAP }) {
      Column() {
        this.content()
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
        GlasmioPlainDisclosureButton({
          expanded: this.expanded,
          contentDesc: this.expanded ? $r('app.string.collapse') : $r('app.string.expand'),
          isInteractive: this.isInteractive,
          onToggle: (): void => { this.toggle(); }
        })
      } else {
        // GlassIconButton Material 分支 min 48 + AccordionChevron ExpandMore 24 rotate
        Row() {
          Image($r('app.media.ic_expand_more'))
            .width(ACCORDION_CHEVRON_SIZE).height(ACCORDION_CHEVRON_SIZE)
            .fillColor(colors(this.isDark).onSurfaceVariant)
            .rotate({ angle: this.expanded ? 180 : 0 })
        }
        .width(ACCORDION_ICON_BUTTON_BOX).height(ACCORDION_ICON_BUTTON_BOX)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .accessibilityText(this.expanded ? $r('app.string.collapse') : $r('app.string.expand'))
        .onClick(() => { this.toggle(); })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: ACCORDION_HEADER_MIN_HEIGHT })
    .padding({
      left: this.horizontalPadding, right: this.horizontalPadding,
      top: this.verticalPadding, bottom: this.verticalPadding
    })
    .alignItems(VerticalAlign.Center)
    .accessibilityDescription(this.expanded
      ? $r('app.string.accordion_expanded') : $r('app.string.accordion_collapsed'))
    .onClick(() => { this.toggle(); })
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsCard — 可折叠卡
// Android Glasmio 分支 (SettingsCards.kt:91-119):
//   SettingsGroupedList {
//     SettingsPreferenceEntry(title, onClick=onToggle, trailing=SfIcon chevron.up/down 22,
//       showTopSeparator=false, stateDescription=accordion_*)
//     AccordionContent(expanded) { Column(fillMaxWidth) { content() } }
//   }
// Android Material 分支:
//   Column(fillMaxWidth).clip(cardShape).background(surfaceContainer) {
//     AccordionHeader(expanded, onToggle) { Text(title, itemStyle, onSurface) }
//     AccordionContent(expanded) {
//       Column(padding(start/end = cardInset, top = headerGap, bottom = cardInset)) { content() }
//     }
//   }
// cardShape 非 LiquidGlass 分支 = SleepyTheme.shapes.large
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsCard {
  @Prop title: ResourceStr = '';
  /** 展开态 — 对应 Android expanded: Boolean */
  @Prop expanded: boolean = false;
  /** 标题行点击 — 对应 Android onToggle: () -> Unit */
  onToggle?: () => void;
  @BuilderParam content: () => void = settingsCardsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** Android SettingsCard.kt:123 isLiquidGlass → FlClashGlassShape(26f), 否则 large(16) */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      SettingsGroupedList() {
        SettingsPreferenceEntry({
          title: this.title,
          hasTrailing: true,
          trailing: (): void => { this.AccordionGlassChevron(); },
          hasOnClick: true,
          onActivated: (): void => {
            if (this.onToggle !== undefined) {
              this.onToggle();
            }
          },
          showTopSeparator: false
        })
        if (this.expanded) {
          // Android AccordionContent { Column(fillMaxWidth) { content() } } — 裸列, 行自带内缩
          Column() {
            this.content()
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
    } else {
      Column() {
        // ── 手风琴标题行 (Android AccordionHeader) ──
        Row({ space: ACCORDION_HEADER_GAP }) {
          Text(this.title)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontWeight(SettingsLayout.itemStyle.fontWeight)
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
        // Android stateDescription(accordion_expanded / accordion_collapsed) 的对应 — 资源文案
        .accessibilityDescription(this.expanded
          ? $r('app.string.accordion_expanded') : $r('app.string.accordion_collapsed'))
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
          .alignItems(HorizontalAlign.Start)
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

  /** Glasmio trailing — SfIcon chevron.up/down requiredSize22, tint tertiaryContent (kt:101-108) */
  @Builder AccordionGlassChevron() {
    Image(this.expanded ? $r('app.media.ic_chevron_up') : $r('app.media.ic_chevron_down'))
      .width(22).height(22)
      .fillColor(SettingsLayout.tertiaryContentColor(this.isDark))
  }
}

// ═══════════════════════════════════════════════════════════════
// DisplayModeOption — 单选项行
// Android Glasmio 分支 (SettingsCards.kt:328-341):
//   SettingsPreferenceEntry(title, description, onClick, showTopSeparator,
//     titleColor = selected ? accent : Unspecified,
//     trailing = selected ? SfIcon checkmark 17 accent)
// Android Material 分支:
//   Row(fillMaxWidth).noRippleGlassClickable(onClick)
//     .semantics { selected = selected }
//     .heightIn(min = minRowHeight), 文字列 padding(vertical = rowInset)
//     .horizontalArrangement = spacedBy(controlGap)
//   {
//     Column(weight(1f), spacedBy(descriptionGap)) { label(itemStyle, 选中 primary 否则 onSurface); subtitle? }
//     AnimatedVisibility(selected) { Icon(Check, 20.dp, primary) }
//   }
// ═══════════════════════════════════════════════════════════════
@Component
export struct DisplayModeOption {
  @Prop label: ResourceStr = '';
  @Prop subtitle: ResourceStr = '';
  /** @Prop — 普通字段不随父重渲染更新, 单选高亮会冻结 (2026-12-14 同类根因) */
  @Prop selected: boolean = false;
  onSelect?: () => void;
  @Prop showTopSeparator: boolean = true;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Consume('settingsMaterialOptionRowInset') materialOptionRowInset: number = 0;
  /**
   * 左右内边距。写在页面尾随闭包里的行挂在页面名下, 取不到外层 SettingsGroupedList 提供的值,
   * 所以直接放进分组列表时由调用方显式传 SettingsLayout.cardInset; 负数表示沿用上层提供的值。
   */
  @Prop rowInset: number = -1;
  /** 液态玻璃分支: 外层富内容分组已经内缩时传 true, 行不再叠加 */
  @Prop hasLeadingInset: boolean = false;

  private horizontalInset(): number {
    return this.rowInset >= 0 ? this.rowInset : this.materialOptionRowInset;
  }

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      SettingsPreferenceEntry({
        title: this.label,
        description: this.subtitle,
        hasTrailing: true,
        trailing: (): void => { this.GlassCheckBadge(); },
        hasOnClick: true,
        onActivated: (): void => {
          if (this.onSelect !== undefined) {
            this.onSelect();
          }
        },
        showTopSeparator: this.showTopSeparator,
        titleColor: this.selected ? colors(this.isDark).primary : '',
        interactionRole: AccessibilityRoleType.RADIO,
        hasLeadingInset: this.hasLeadingInset
      })
    } else {
      Column() {
        if (this.showTopSeparator) {
          Row() {
            Row()
              .width('100%')
              .height(SettingsLayout.dividerThickness)
              .backgroundColor(SettingsLayout.separatorColor(this.isDark))
          }
            .width('100%')
            .height(SettingsLayout.dividerThickness)
            .padding({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset })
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
          .padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset })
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
        .padding({ left: this.horizontalInset(), right: this.horizontalInset() })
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

  /** Glasmio trailing — selected ? SfIcon checkmark 17 accent : 空 (kt:337-339) */
  @Builder GlassCheckBadge() {
    if (this.selected) {
      Image($r('app.media.ic_check'))
        .width(17).height(17)
        .fillColor(colors(this.isDark).primary)
    }
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingToggleRow — 开关行
// Android Glasmio 分支 (SettingsCards.kt:388-406):
//   SettingsPreferenceEntry(title, description, trailing=Switch, onClick 翻转,
//     showTopSeparator, titleColor=content, Role.Switch, toggleableState)
// Android Material 分支:
//   Row(fillMaxWidth).heightIn(min = minRowHeight), 文字列 padding(vertical = rowInset)
//     .horizontalArrangement = spacedBy(controlGap)
//   {
//     Column(weight(1f), spacedBy(descriptionGap)) { label(itemStyle, onSurface); subtitle? }
//     Switch(checked, onCheckedChange)
//   }
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingToggleRow {
  @Prop label: ResourceStr = '';
  /** @Prop+$$ — ArkUI 按值传参的 @Builder/普通字段在父状态变化后不刷新 Toggle 视觉;
   * Android Switch(checked=...) 是重组语义, 此处用双向绑定对齐 (2026-12-14 运行时实测修复) */
  @Prop checked: boolean = false;
  onCheckedChange?: (value: boolean) => void;
  @Prop subtitle: ResourceStr = '';
  @Prop showTopSeparator: boolean = true;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Consume('settingsMaterialOptionRowInset') materialOptionRowInset: number = 0;
  /**
   * 左右内边距。写在页面尾随闭包里的行挂在页面名下, 取不到外层 SettingsGroupedList 提供的值,
   * 所以直接放进分组列表时由调用方显式传 SettingsLayout.cardInset; 负数表示沿用上层提供的值。
   */
  @Prop rowInset: number = -1;
  /** 液态玻璃分支: 外层富内容分组已经内缩时传 true, 行不再叠加 */
  @Prop hasLeadingInset: boolean = false;

  private horizontalInset(): number {
    return this.rowInset >= 0 ? this.rowInset : this.materialOptionRowInset;
  }

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      SettingsPreferenceEntry({
        title: this.label,
        description: this.subtitle,
        hasTrailing: true,
        trailing: (): void => { this.RowSwitch(); },
        hasOnClick: true,
        onActivated: (): void => {
          if (this.onCheckedChange !== undefined) {
            this.onCheckedChange(!this.checked);
          }
        },
        showTopSeparator: this.showTopSeparator,
        interactionRole: AccessibilityRoleType.SWITCH,
        toggleableState: this.checked ? 2 : 1,
        hasLeadingInset: this.hasLeadingInset
      })
    } else {
      Column() {
        if (this.showTopSeparator) {
          Row() {
            Row()
              .width('100%')
              .height(SettingsLayout.dividerThickness)
              .backgroundColor(SettingsLayout.separatorColor(this.isDark))
          }
            .width('100%')
            .height(SettingsLayout.dividerThickness)
            .padding({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset })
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
          .padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset })
          .alignItems(HorizontalAlign.Start)

          Toggle({ type: ToggleType.Switch, isOn: $$this.checked })
            .selectedColor(colors(this.isDark).primary)
            .onChange((on: boolean) => {
              if (this.onCheckedChange !== undefined) {
                this.onCheckedChange(on);
              }
            })
        }
        .width('100%')
        .constraintSize({ minHeight: SettingsLayout.minRowHeight })
        .padding({ left: this.horizontalInset(), right: this.horizontalInset() })
        .alignItems(VerticalAlign.Center)
        .accessibilityRole(AccessibilityRoleType.SWITCH)
        .accessibilityChecked(this.checked)
      }
      .width('100%')
    }
  }

  /** 行尾 Switch — Glasmio SettingsPreferenceEntry trailing (kt:393-399) */
  @Builder RowSwitch() {
    Toggle({ type: ToggleType.Switch, isOn: $$this.checked })
      .selectedColor(colors(this.isDark).primary)
      .onChange((on: boolean) => {
        if (this.onCheckedChange !== undefined) {
          this.onCheckedChange(on);
        }
      })
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsChoiceControl — 设置与编辑页唯一的多选一控件
// Android SettingsChoiceControl (SettingsCards.kt):
//   永远独占一行撑满; segmentWidth = 最宽标签(SemiBold) + 徽标;
//   (segmentWidth + 12) * n + 8 <= maxWidth → SegmentedSwitcher 等宽分段,
//   否则整组按原顺序改为单选行, 不缩小字号、不截断。
//   onPage = 直接铺在页面上 (默认轨道色, 单选行外包分组底板), 否则视为位于卡片内。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsChoiceControl {
  @Prop labels: string[] = [];
  @Prop selectedIndex: number = 0;
  /** 与 labels 同序, 空串不渲染 */
  @Prop badges: string[] = [];
  @Prop onPage: boolean = false;
  onSelect?: (index: number) => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** 单选行的左右内缩由外层容器给出, 行本身不再叠加 */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;

  /** 容器可用宽度 — onAreaChange 实测, 对应 Android BoxWithConstraints.maxWidth */
  @State private containerWidth: number = 0;

  private badgeAt(index: number): string {
    return index < this.badges.length ? this.badges[index] : '';
  }

  private textWidth(text: string, fontSize: number, weight: number): number {
    const measured: SizeOptions = this.getUIContext().getMeasureUtils().measureTextSize({
      textContent: text,
      fontSize: fontSize,
      fontWeight: weight
    });
    return px2vp(Number(measured.width));
  }

  /** 最宽一段的内容宽: 标签 + 徽标 (分段条给徽标至少让出 36) */
  private segmentWidth(): number {
    let widest: number = 0;
    for (let i = 0; i < this.labels.length; i++) {
      let width: number = this.textWidth(this.labels[i], SleepyTypography.labelLarge.fontSize, 600);
      if (this.badgeAt(i) !== '') {
        width += Math.max(CHOICE_BADGE_MIN_WIDTH,
          this.textWidth(this.badgeAt(i), SleepyTypography.labelSmall.fontSize, 700) + SleepySpacing.sm);
      }
      widest = Math.max(widest, width);
    }
    return widest;
  }

  private fits(): boolean {
    if (this.containerWidth <= 0) {
      return true;
    }
    return (this.segmentWidth() + CHOICE_SEGMENT_PAD) * this.labels.length + SleepySpacing.xs <= this.containerWidth;
  }

  /** Android: 液态玻璃至少 48; 经典 = (标签行高 + 16) 至少 44 */
  private controlHeight(): number {
    const minimum: number = this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 48 : CHOICE_CONTROL_MIN_HEIGHT;
    return Math.max(SleepyTypography.labelLarge.lineHeight + SleepySpacing.md, minimum);
  }

  private select(index: number): void {
    if (this.onSelect !== undefined) {
      this.onSelect(index);
    }
  }

  build() {
    Column() {
      if (this.fits()) {
        SegmentedSwitcher({
          labels: this.labels,
          badges: this.badges,
          selectedIndex: this.selectedIndex,
          isDark: this.isDark,
          containerHighest: !this.onPage,
          onSelect: (index: number): void => { this.select(index); }
        })
          .width('100%')
          .constraintSize({ minHeight: this.controlHeight() })
      } else if (this.onPage) {
        SettingsGroupedList() {
          Column() {
            this.ChoiceRows()
          }
          .width('100%')
          .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset })
        }
      } else {
        Column() {
          this.ChoiceRows()
        }
        .width('100%')
      }
    }
    .width('100%')
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const width: number = Number(newValue.width);
      if (width > 0 && Math.abs(width - this.containerWidth) > 1) {
        this.containerWidth = width;
      }
    })
  }

  @Builder ChoiceRows() {
    ForEach(this.labels, (label: string, index: number) => {
      if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
        if (index > 0) {
          Row().width('100%').height(SettingsLayout.dividerThickness)
            .backgroundColor(withAlpha(SettingsLayout.separatorColor(this.isDark), 0.65))
        }
        Row() {
          Column() {
            Text(label)
              .fontSize(SettingsLayout.itemStyle.fontSize)
              .lineHeight(SettingsLayout.itemStyle.lineHeight)
              .fontColor(index === this.selectedIndex ? colors(this.isDark).primary : colors(this.isDark).onSurface)
            if (this.badgeAt(index) !== '') {
              Text(this.badgeAt(index))
                .fontSize(SettingsLayout.descriptionStyle.fontSize)
                .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                .fontColor(colors(this.isDark).onSurfaceVariant)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          if (index === this.selectedIndex) {
            Image($r('app.media.ic_check'))
              .width(CHECK_BADGE_SIZE).height(CHECK_BADGE_SIZE)
              .fillColor(colors(this.isDark).primary)
              .margin({ left: SettingsLayout.controlGap })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: SettingsLayout.minRowHeight })
        .padding({ left: 4, right: 4, top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)
        .accessibilitySelected(index === this.selectedIndex)
        .accessibilityRole(AccessibilityRoleType.RADIO)
        .onClick(() => { this.select(index); })
      } else {
        DisplayModeOption({
          label: label,
          subtitle: this.badgeAt(index),
          selected: index === this.selectedIndex,
          showTopSeparator: index > 0,
          onSelect: (): void => { this.select(index); }
        })
      }
    }, (label: string, index: number) => `${index}:${label}`)
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsFlatCard — 不折叠的平铺卡
// 两种风格顺序一致: 标题、说明、控件、附加内容。选项永远独占一行撑满卡片内宽。
//   液态玻璃: SettingsGroupedList { SettingsPreferenceEntry(title, description, content) }
//   经典: Column(surfaceContainer, h cardInset, v rowInset, spacedBy(controlGap)) {
//     Column(spacedBy(descriptionGap)) { 标题 itemStyle; 说明 descriptionStyle }
//     SettingsChoiceControl; content() }
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsFlatCard {
  @Prop title: ResourceStr = '';
  @Prop subtitle: ResourceStr = '';
  /** 选项文案 — 空数组 = 单开关卡, 由 content 自行露出开关 */
  @Prop options: string[] = [];
  @Prop selectedKey: number = 0;
  onSelect?: (index: number) => void;
  @BuilderParam content: () => void = settingsCardsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** Android SettingsFlatCard isLiquidGlass → FlClashGlassShape(26f), 否则 large(16) */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** Android SettingsFlatCard 无 CompositionLocal 覆写 — Material 单选行内缩继承根 0 */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  private hasOptions(): boolean {
    return this.options.length > 0;
  }

  @Builder
  Choices() {
    SettingsChoiceControl({
      labels: this.options,
      selectedIndex: this.selectedKey,
      onSelect: (index: number): void => {
        if (this.onSelect !== undefined) {
          this.onSelect(index);
        }
      }
    })
  }

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      SettingsGroupedList({ allowOverflow: this.hasOptions() }) {
        SettingsPreferenceEntry({
          title: this.title,
          description: this.subtitle,
          hasContent: this.hasOptions(),
          content: (): void => { this.GlassFlatChoices(); },
          showTopSeparator: false
        })
        if (!this.hasOptions()) {
          this.content()
        }
      }
    } else {
      Column({ space: SettingsLayout.controlGap }) {
        Column({ space: SettingsLayout.descriptionGap }) {
          Text(this.title)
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
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        if (this.hasOptions()) {
          this.Choices()
        }

        this.content()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset, top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset })
      .borderRadius(SleepyShapes.large)
      .backgroundColor(SettingsLayout.groupColor(this.isDark))
      .clip(true)
    }
  }

  @Builder GlassFlatChoices() {
    Column() {
      this.Choices()
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: SettingsLayout.controlGap })
  }
}

// ── 保留导出: 让调用方可直接复用 SettingsGroupedList / SettingsPreferenceEntry ──
export { SettingsGroupedList, SettingsPreferenceEntry };

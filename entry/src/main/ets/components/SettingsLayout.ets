/**
 * SettingsLayout — 设置页布局 token 与分组列表基础件
 *
 * 1:1 翻译 Android ui/component/SettingsLayout.kt (commit e1b61c5c0 / PR #519)。
 *
 * 职责(与 Android 一致):
 *   - 收拢设置页全部间距 token, 全部引用 SleepySpacing 网格, 页面内不再出现裸数字
 *   - 统一分组标题 / 列表行正文 / 辅助文案三级字号
 *   - 提供 SettingsGroupedList 分组容器、SettingsListRow 标准列表行、
 *     SettingsGroupedContent 富内容内缩容器、SettingsSection 分区容器
 *
 * 平台差异(必须说清):
 *   1. Android 版每个 composable 都有 `SettingsLayout.isGlasmioSettings` 分支:
 *      LocalUiStyle == LiquidGlass 且 GlassHost 在场(Theme.kt:626 全应用包 GlassHost,
 *      故等价 uiStyle == LiquidGlass)。HarmonyOS 侧以 dockTheme == liquid_glass 为同口径
 *      开关(@StorageProp STORAGE_KEY_DOCK_THEME, 初值 = readPref(ui_style, readPref(dock_theme)),
 *      与 AppPrefs.getUiStyle 的 KEY_UI_STYLE → KEY_DOCK_THEME 回退链一致)。
 *      分支内的 Glasmio 官方组件(GlasmioGroupedList / SfIcon / LocalGlassColors)无
 *      HarmonyOS 对应物, 用既有 Material 容器承载分支的结构与几何差异
 *      (行集/脚注位置/分隔线口径/26 圆角), 不发明玻璃底板。
 *   2. Android 的 groupShape() 在 Material 分支取 SleepyTheme.shapes.large = 16dp;
 *      groupRadius = 26.dp 这个 token 在 Android 全仓没有任何引用(26 只出现在
 *      LiquidGlass 分支的 FlClashGlassShape(26f))。因此 HarmonyOS 侧分组容器圆角
 *      取 16, groupRadius 仍按源码导出 26 供跨端对照。
 *   3. Android headingStyle 在 Material 分支是 titleSmall(14sp) + SemiBold,
 *      Glasmio 分支才是 labelLarge + secondaryContent + Medium。HarmonyOS 只有
 *      单一 Material 主题, 因此 headingStyle 取 Material 分支口径:
 *      titleSmall(14fp) + SemiBold(600, 用数值字重, SDK FontWeight 枚举无 SemiBold)。
 *   4. Android 用 Modifier.semantics { toggleableState / selected } 表达无障碍状态,
 *      HarmonyOS 侧用 accessibilityChecked / accessibilitySelected / accessibilityRole
 *      逐项对应, 见各组件注释。
 *   5. Android 的 Arrangement.spacedBy(x) 对应 ArkUI Column({ space: x }) / Row({ space: x })。
 *   6. Android 的 Modifier.dbgTag (ui-ops 自动化定位标签) 在 HarmonyOS 侧没有对应机制,
 *      故各组件不提供 dbg 参数。
 */
import {
  colors,
  SleepySpacing,
  SleepyTypography,
  SleepyShapes,
  STORAGE_KEY_IS_DARK,
  STORAGE_KEY_THEME
} from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';

// ═══════════════════════════════════════════════════════════════
// SettingsAlpha — Android SleepyTheme.Alpha 的 HarmonyOS 落点
// Theme.ets 由 theme worker 持有, 本文件不改它, 故在此转出一份设置页专用的语义 alpha。
// 数值与 Android Theme.kt:384-401 逐一对应。
// ═══════════════════════════════════════════════════════════════
export class SettingsAlpha {
  /** 微弱边界(divider/卡片描边) */
  static readonly hairline: number = 0.3;
  /** 未选中态强调减弱(按钮/文字提示) */
  static readonly inactive: number = 0.6;
  /** 高内容强调(时间轴文字/主容器上副文字) */
  static readonly highContent: number = 0.8;
  /** 着色背景(选中态底色/色块背景) */
  static readonly tinted: number = 0.12;
  /** 禁用态 — M3 disabled-content 档 (CheckboxTokens SelectedDisabledContainerOpacity) */
  static readonly dragDim: number = 0.38;
}

/** 三级文字样式 — 与 Android TextStyle 的字号 / 行高 / 字重一一对应 */
export interface SettingsTextStyle {
  fontSize: number;
  lineHeight: number;
  fontWeight: number;
}

// ═══════════════════════════════════════════════════════════════
// SettingsLayout — 设置页 token 唯一真源
// 全部间距引用 SleepySpacing 网格 (w1 提供的 theme/Theme.ets), 页面内不再出现裸数字。
// ═══════════════════════════════════════════════════════════════
export class SettingsLayout {
  /** 页面左右内缩 — Android pageInset = Spacing.md */
  static readonly pageInset: number = SleepySpacing.md;
  /** 分组内容内缩 — Android cardInset = Spacing.md */
  static readonly cardInset: number = SleepySpacing.md;
  /** 分组内条目间距 — Android cardGap = Spacing.sm */
  static readonly cardGap: number = SleepySpacing.sm;
  /** 分区之间的间距 — Android sectionGap = Spacing.lg */
  static readonly sectionGap: number = SleepySpacing.lg;
  /** 分组标题与内容间距 — Android headerGap = Spacing.xs */
  static readonly headerGap: number = SleepySpacing.xs;
  /** 标题与辅助文案间距 — Android descriptionGap = Spacing.xxs */
  static readonly descriptionGap: number = SleepySpacing.xxs;
  /** 行内控件间距 — Android controlGap = Spacing.sm */
  static readonly controlGap: number = SleepySpacing.sm;
  /** 列表行最小高度 — Android minRowHeight = 52.dp */
  static readonly minRowHeight: number = 52;
  /** 分组圆角 token — Android groupRadius = 26.dp (仅 LiquidGlass 分支消费) */
  static readonly groupRadius: number = 26;
  /** 分隔线左右内缩 — Android dividerInset = Spacing.md */
  static readonly dividerInset: number = SleepySpacing.md;

  /** 行内垂直内边距 — Android SettingsListRow 的 padding(vertical = 12.dp) */
  static readonly rowVerticalPadding: number = 12;
  /** 开关行与单选行文字的上下内边距 — Android rowInset = Spacing.sm; 开关本身不撑高行 */
  static readonly rowInset: number = SleepySpacing.sm;
  /** 分隔线厚度 — Android HorizontalDivider 默认 1.dp */
  static readonly dividerThickness: number = 1;
  /** 右侧箭头边长 — Android Icons.AutoMirrored.Rounded.KeyboardArrowRight size(20.dp) */
  static readonly disclosureSize: number = 20;

  /**
   * 分组标题样式 — Android headingStyle (Material 分支) = titleSmall + SemiBold。
   * 字号取 SleepyTypography.titleSmall = 14fp; SemiBold 用数值字重 600 表达
   * (SDK FontWeight 枚举只有 Lighter/Normal/Regular/Medium/Bold/Bolder, 无 SemiBold)。
   */
  static readonly headingStyle: SettingsTextStyle = {
    fontSize: SleepyTypography.titleSmall.fontSize,
    lineHeight: SleepyTypography.titleSmall.lineHeight,
    fontWeight: 600
  };

  /** 卡片标题样式 (卡内有多个控件或段落) — Android cardTitleStyle = bodyMedium + SemiBold */
  static readonly cardTitleStyle: SettingsTextStyle = {
    fontSize: SleepyTypography.bodyMedium.fontSize,
    lineHeight: SleepyTypography.bodyMedium.lineHeight,
    fontWeight: 600
  };

  /** 列表行正文样式 — Android itemStyle = bodyMedium (14sp) */
  static readonly itemStyle: SettingsTextStyle = {
    fontSize: SleepyTypography.bodyMedium.fontSize,
    lineHeight: SleepyTypography.bodyMedium.lineHeight,
    fontWeight: 400
  };

  /** 辅助文案样式 — Android descriptionStyle = bodySmall (12sp) */
  static readonly descriptionStyle: SettingsTextStyle = {
    fontSize: SleepyTypography.bodySmall.fontSize,
    lineHeight: SleepyTypography.bodySmall.lineHeight,
    fontWeight: 400
  };

  /**
   * 分组容器圆角 — Android groupShape() Material 分支 = SleepyTheme.shapes.large = 16。
   * LiquidGlass 分支的 FlClashGlassShape(26f) 数值经 liquidGlassGroupShapeRadius() 导出,
   * 消费点按 dockTheme 二选一(与 MinePage/BackupPage 既有分支同口径)。
   */
  static groupShapeRadius(): number {
    return SleepyShapes.large;
  }

  /** LiquidGlass 分组圆角 — Android FlClashGlassShape(26f) 数值口径 */
  static liquidGlassGroupShapeRadius(): number {
    return 26;
  }

  /** 分区间距 — Android sectionSpacing() 非 Glasmio 分支 = sectionGap */
  static sectionSpacing(): number {
    return SettingsLayout.sectionGap;
  }

  /** 分组底色 — Android groupColor() = surfaceContainer */
  static groupColor(isDark: boolean): string {
    return colors(isDark).surfaceContainer;
  }

  /** 分隔线色 — Android separatorColor() = outlineVariant at Alpha.hairline */
  static separatorColor(isDark: boolean): string {
    return withAlpha(colors(isDark).outlineVariant, SettingsAlpha.hairline);
  }

  /** 辅助内容色 — Android secondaryContentColor() = onSurfaceVariant */
  static secondaryContentColor(isDark: boolean): string {
    return colors(isDark).onSurfaceVariant;
  }

  /** 列表行正文色 — Android MaterialTheme.colorScheme.onSurface */
  static itemColor(isDark: boolean): string {
    return colors(isDark).onSurface;
  }

  /** 右侧箭头色 — Android secondaryContentColor().copy(alpha = Alpha.inactive) */
  static disclosureColor(isDark: boolean): string {
    return withAlpha(colors(isDark).onSurfaceVariant, SettingsAlpha.inactive);
  }

  /** 禁用态不透明度 — Android alpha(if (enabled) 1f else 0.38f) */
  static enabledAlpha(enabled: boolean): number {
    return enabled ? 1 : SettingsAlpha.dragDim;
  }

  /** Glasmio 三级内容色 — SettingsGlassColors.tertiaryContent = onSurfaceVariant.copy(alpha=.72f) */
  static tertiaryContentColor(isDark: boolean): string {
    return withAlpha(colors(isDark).onSurfaceVariant, 0.72);
  }
}

// ═══════════════════════════════════════════════════════════════
// 空 Builder 默认值 — @BuilderParam 未传时的兜底
// ═══════════════════════════════════════════════════════════════
@Builder
function settingsEmptyBuilder(): void {
}

@Builder
function settingsEmptyRowScopeBuilder(): void {
}

// ═══════════════════════════════════════════════════════════════
// SettingsRowGlassTrailing — SettingsListRow Glasmio 委托的组合行尾
// Android SettingsLayout.kt:359-381 (Glasmio 分支 trailing):
//   Row(spacedBy 16, CenterVertically) {
//     detail? → Text(itemStyle, secondaryContentColor);
//     trailing?.invoke();
//     showDisclosure → Box(w8, heightIn min22, Center){
//       SfIcon chevron.forward requiredSize22 tint tertiaryContent } }
// ArkTS @Builder 方法参数无法收含 this 的 lambda, 用 @Component + @BuilderParam 承载。
// ═══════════════════════════════════════════════════════════════
@Component
struct SettingsRowGlassTrailing {
  @Prop detail: ResourceStr = '';
  @BuilderParam trailing: () => void = settingsEmptyRowScopeBuilder;
  @Prop hasTrailing: boolean = false;
  @Prop showDisclosure: boolean = false;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private hasDetail(): boolean {
    return this.detail !== '' && this.detail !== undefined && this.detail !== null;
  }

  build() {
    Row({ space: 16 }) {
      if (this.hasDetail()) {
        // Glasmio detail = itemStyle (Material 分支才是 descriptionStyle)
        Text(this.detail)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
      }
      if (this.hasTrailing) {
        this.trailing()
      }
      if (this.showDisclosure) {
        Row() {
          Image($r('app.media.ic_chevron_right'))
            .width(22).height(22)
            .fillColor(SettingsLayout.tertiaryContentColor(this.isDark))
        }
        .width(8)
        .constraintSize({ minHeight: 22 })
        .justifyContent(FlexAlign.Center)
      }
    }
    .alignItems(VerticalAlign.Center)
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsGroupedList — 分组列表容器
// Android: Column(fillMaxWidth).clip(groupShape()).background(groupColor())
// allowOverflow 在 Material 分支无行为差异, 保留参数只为跨端签名一致。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsGroupedList {
  /** 对应 Android allowOverflow — Material 分支下无视觉差异 */
  @Prop allowOverflow: boolean = false;
  @BuilderParam content: () => void = settingsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** Android groupShape(): Glasmio → LocalGlasmioShapes.medium=26 (GlasmioGroupedList 内固定 26), Material → large 16 */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = SettingsLayout.cardInset;

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS
      ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
    .backgroundColor(SettingsLayout.groupColor(this.isDark))
    .clip(true)
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsGroupedRowSurface — 虚拟化列表里单行的分组底板
// Android: Box(clip(groupShape()).background(groupColor()))
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsGroupedRowSurface {
  /** 圆角 — Android shape: Shape 参数; 传 0 表示直角 */
  @Prop radius: number = SettingsLayout.groupShapeRadius();
  @BuilderParam content: () => void = settingsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .borderRadius(this.radius)
    .backgroundColor(SettingsLayout.groupColor(this.isDark))
    .clip(true)
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsGlassBackplate — 富内容的整块底板
// Android Material 分支与 SettingsGroupedList 同构; 液态玻璃分支省略。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsGlassBackplate {
  @BuilderParam content: () => void = settingsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .borderRadius(SettingsLayout.groupShapeRadius())
    .backgroundColor(SettingsLayout.groupColor(this.isDark))
    .clip(true)
  }
}

// ═══════════════════════════════════════════════════════════════
// MainTabTitle — 主标签页大标题 28 粗体, 由页面给出左右内缩
// ═══════════════════════════════════════════════════════════════
@Component
export struct MainTabTitle {
  @Prop title: ResourceStr = '';

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Text(this.title)
      .fontSize(SleepyTypography.headlineMedium.fontSize)
      .lineHeight(SleepyTypography.headlineMedium.lineHeight)
      .fontWeight(FontWeight.Bold)
      .fontColor(colors(this.isDark).onBackground)
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsSectionTitle — 全应用唯一的分组标题
// 两种风格共用 16 左右内缩、14 字号与次要色; 经典半粗, 液态玻璃中等。
// 到下方卡片 8。液态玻璃保留 39 的最小占位高, 标题贴底。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsSectionTitle {
  @Prop title: ResourceStr = '';

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  build() {
    Column() {
      Text(this.title)
        .fontSize(SettingsLayout.headingStyle.fontSize)
        .lineHeight(SettingsLayout.headingStyle.lineHeight)
        .fontWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS
          ? FontWeight.Medium : SettingsLayout.headingStyle.fontWeight)
        .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
    }
    .width('100%')
    .constraintSize({ minHeight: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 39 : 0 })
    .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset, bottom: SettingsLayout.headerGap })
    .justifyContent(FlexAlign.End)
    .alignItems(HorizontalAlign.Start)
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsFooter — 分组下方的说明脚注
// Android (SettingsLayout.kt:287-311):
//   Glasmio + alreadyInset → Text(padding top8 bottom6, footnote 12/16, secondaryContent);
//   Glasmio 非 inset → padding(start16, top8, end16, bottom6), 字号同说明 12/16;
//   Material → Text(padding h16 v8), descriptionStyle, secondaryContentColor。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsFooter {
  @Prop text: ResourceStr = '';

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Consume('settingsRowsAlreadyInset') rowsAlreadyInset: boolean;

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      if (this.rowsAlreadyInset) {
        Text(this.text)
          .width('100%')
          .padding({ top: 8, bottom: 6 })
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .lineHeight(SleepyTypography.bodySmall.lineHeight)
          .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
      } else {
        Text(this.text)
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 6 })
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
      }
    } else {
      Text(this.text)
        .width('100%')
        .padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: SettingsLayout.headerGap, bottom: SettingsLayout.headerGap })
        .fontSize(SettingsLayout.descriptionStyle.fontSize)
        .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
        .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
        .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
    }
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsGroupedContent — 富内容内缩容器
// Android: Column(fillMaxWidth).padding(horizontal, vertical),
//          verticalArrangement = spacedBy(cardGap)
// 并通过 LocalSettingsRowsAlreadyInset 把内部行标记为「已内缩」。
// HarmonyOS 侧没有 CompositionLocal, 因此内缩状态由调用方显式传 hasLeadingInset
// 给内部的 SettingsListRow / SettingsPreferenceEntry (见这两个组件的同名字段)。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsGroupedContent {
  @Prop horizontalInset: number = SettingsLayout.cardInset;
  @Prop verticalInset: number = SettingsLayout.cardInset;
  /** 子项垂直间距 — Android verticalArrangement: Arrangement.Vertical */
  @Prop verticalSpace: number = SettingsLayout.cardGap;
  @BuilderParam content: () => void = settingsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;
  /** Android LocalSettingsRowsAlreadyInset provides true — 行/脚注不再自带水平内缩 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = true;

  build() {
    Column({ space: this.verticalSpace }) {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: this.horizontalInset, right: this.horizontalInset, top: this.verticalInset, bottom: this.verticalInset })
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsListRow — 标准设置行
//
// Android Material 分支结构:
//   Column(fillMaxWidth) {
//     if (showTopSeparator) HorizontalDivider(padding(horizontal = dividerInset))
//     Row(fillMaxWidth)
//       .semantics { toggleableState }        → accessibilityChecked
//       .clickable(enabled, role = onClickRole) → accessibilityRole + enabled
//       .heightIn(min = minRowHeight)
//       .alpha(enabled ? 1f : 0.38f)
//       .padding(horizontal = cardInset, vertical = 12.dp)
//       .horizontalArrangement = spacedBy(controlGap)
//     {
//       leading?.invoke()
//       Column(weight(1f), spacedBy(descriptionGap)) { title; subtitle? }
//       detail?
//       trailing?.invoke()
//       if (showDisclosure) Icon(KeyboardArrowRight, 20.dp, secondaryContent at inactive alpha)
//     }
//   }
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsListRow {
  @Prop title: ResourceStr = '';
  /** 副标题 — 空串视为无 (Android subtitle.isNullOrBlank()) */
  @Prop subtitle: ResourceStr = '';
  /** 右侧详情文案 — 空串视为无 */
  @Prop detail: ResourceStr = '';
  /** 左侧图标 — 对应 Android leading: (@Composable () -> Unit)? */
  @BuilderParam leading: () => void = settingsEmptyBuilder;
  /** 右侧控件 — 对应 Android trailing: (@Composable () -> Unit)? */
  @BuilderParam trailing: () => void = settingsEmptyRowScopeBuilder;
  /** 是否传了 leading — ArkTS 无法用 null 表达「未传」, 必须显式声明 */
  @Prop hasLeading: boolean = false;
  /** 是否传了 trailing — 同上, 且参与 showDisclosure 默认值判定 */
  @Prop hasTrailing: boolean = false;
  /** 点击回调 — 对应 Android onClick: (() -> Unit)?; 未传 = 不可点 */
  onActivated?: () => void;
  /** 是否有 onClick — 显式声明, 供 showDisclosure 默认值与点击区域判定使用 */
  @Prop hasOnClick: boolean = false;
  @Prop isInteractive: boolean = true;
  @Prop showTopSeparator: boolean = true;
  /**
   * 右侧箭头 — Android showDisclosure 默认 onClick != null && trailing == null。
   * 这里无法在运行时求默认, 故用 -1 表示「按 Android 默认规则推导」。
   */
  @Prop showDisclosure: number = -1;
  /** 标题色 — 空串表示用 onSurface (Android Color.Unspecified) */
  @Prop titleColor: string = '';
  /** 标题字重 — 0 表示沿用 itemStyle 默认字重 */
  @Prop titleFontWeight: number = 0;
  /** 行垂直内边距 — -1 表示沿用 rowVerticalPadding */
  @Prop verticalPadding: number = -1;
  /** 无障碍角色 — 对应 Android onClickRole: Role */
  @Prop interactionRole: AccessibilityRoleType = AccessibilityRoleType.BUTTON;
  /**
   * 开关态 — 对应 Android toggleableState: ToggleableState?。
   * 0 = 未声明 / 1 = Off / 2 = On / 3 = Indeterminate
   */
  @Prop toggleableState: number = 0;
  /** 是否已被外层 SettingsGroupedContent 内缩 — 对应 Android LocalSettingsRowsAlreadyInset */
  @Prop hasLeadingInset: boolean = false;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  /** 箭头是否渲染 — showDisclosure 显式值优先, 否则按 Android 默认规则 */
  private disclosureVisible(): boolean {
    if (this.showDisclosure === 0) {
      return false;
    }
    if (this.showDisclosure === 1) {
      return true;
    }
    return this.hasOnClick && !this.hasTrailing;
  }

  private hasSubtitle(): boolean {
    return this.subtitle !== '' && this.subtitle !== undefined && this.subtitle !== null;
  }

  private hasDetail(): boolean {
    return this.detail !== '' && this.detail !== undefined && this.detail !== null;
  }

  /** Glasmio trailing 条件 — kt:359 detail 非空 || trailing != null || showDisclosure */
  private glassTrailingVisible(): boolean {
    return this.hasDetail() || this.hasTrailing || this.disclosureVisible();
  }

  @Builder
  GlassTrailing() {
    SettingsRowGlassTrailing({
      detail: this.detail,
      hasTrailing: this.hasTrailing,
      trailing: this.hasTrailing ? this.trailing : settingsEmptyRowScopeBuilder,
      showDisclosure: this.disclosureVisible()
    });
  }

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      // Android kt:350-390 — Glasmio 整体委托 SettingsPreferenceEntry。
      // 不传 titleFontWeight / verticalPadding (Glasmio 行高由 Entry 的 minH+v12/8 决定)。
      SettingsPreferenceEntry({
        title: this.title,
        description: this.subtitle,
        hasLeading: this.hasLeading,
        leading: this.hasLeading ? this.leading : settingsEmptyBuilder,
        hasTrailing: this.glassTrailingVisible(),
        trailing: (): void => { this.GlassTrailing(); },
        hasOnClick: this.hasOnClick,
        onActivated: this.onActivated,
        isInteractive: this.isInteractive,
        showTopSeparator: this.showTopSeparator,
        titleColor: this.titleColor,
        interactionRole: this.interactionRole,
        toggleableState: this.toggleableState,
        hasLeadingInset: this.hasLeadingInset
      })
    } else {
      Column() {
      // 顶部分隔线 — Android HorizontalDivider(padding(horizontal = dividerInset))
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
        if (this.hasLeading) {
          this.leading()
        }

        // 标题 + 副标题 — Android Column(weight(1f), spacedBy(descriptionGap))
        Column({ space: SettingsLayout.descriptionGap }) {
          Text(this.title)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontWeight(this.titleFontWeight > 0
              ? this.titleFontWeight
              : SettingsLayout.itemStyle.fontWeight)
            .fontColor(this.titleColor !== '' ? this.titleColor : SettingsLayout.itemColor(this.isDark))
          if (this.hasSubtitle()) {
            Text(this.subtitle)
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
              .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.hasDetail()) {
          Text(this.detail)
            .fontSize(SettingsLayout.descriptionStyle.fontSize)
            .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
            .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
            .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
        }

        if (this.hasTrailing) {
          this.trailing()
        }

        // 右侧箭头 — Android Icon(KeyboardArrowRight, size 20.dp, tint secondaryContent at inactive)
        if (this.disclosureVisible()) {
          Image($r('app.media.ic_chevron_right'))
            .width(SettingsLayout.disclosureSize)
            .height(SettingsLayout.disclosureSize)
            .fillColor(SettingsLayout.disclosureColor(this.isDark))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: SettingsLayout.minRowHeight })
      .padding({
        left: this.hasLeadingInset ? 0 : SettingsLayout.cardInset,
        right: this.hasLeadingInset ? 0 : SettingsLayout.cardInset,
        top: this.verticalPadding >= 0 ? this.verticalPadding : SettingsLayout.rowVerticalPadding,
        bottom: this.verticalPadding >= 0 ? this.verticalPadding : SettingsLayout.rowVerticalPadding
      })
      .opacity(SettingsLayout.enabledAlpha(this.isInteractive))
      .alignItems(VerticalAlign.Center)
      // Android Modifier.semantics { toggleableState = ... } 的 HarmonyOS 对应
      .accessibilityChecked(this.toggleableState === 2)
      .accessibilityRole(this.interactionRole)
      .onClick(() => {
        if (!this.isInteractive || !this.hasOnClick || this.onActivated === undefined) {
          return;
        }
        this.onActivated();
      })
      }
      .width('100%')
    }
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsPreferenceEntry — 内容感知的设置行
//
// Android Material 分支 = SettingsListRow(...) + content?.invoke();
// Glasmio 分支 (SettingsLayout.kt:452-530) = 外壳 Row(padding h alreadyInset?0:16) {
//   leading Box(alpha, padding h4)+Spacer12;
//   内层 Row(weight1, heightIn min = hasDescription||content ? 68 : 52,
//     glasmioGroupedListSeparator(visible=showTopSeparator), alpha, padding v 12/8) {
//     Column(weight1, spacedBy descriptionGap){ title(itemStyle); description; content };
//     trailing → Spacer12 + trailing } }。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsPreferenceEntry {
  @Prop title: ResourceStr = '';
  /** 说明文案 — 对应 Android description: String? */
  @Prop description: ResourceStr = '';
  @BuilderParam leading: () => void = settingsEmptyBuilder;
  @BuilderParam trailing: () => void = settingsEmptyRowScopeBuilder;
  /** 行内附加内容 — 对应 Android content: (@Composable () -> Unit)? */
  @BuilderParam content: () => void = settingsEmptyBuilder;
  @Prop hasLeading: boolean = false;
  @Prop hasTrailing: boolean = false;
  @Prop hasContent: boolean = false;
  onActivated?: () => void;
  @Prop hasOnClick: boolean = false;
  @Prop isInteractive: boolean = true;
  @Prop showTopSeparator: boolean = true;
  @Prop titleColor: string = '';
  @Prop interactionRole: AccessibilityRoleType = AccessibilityRoleType.BUTTON;
  @Prop toggleableState: number = 0;
  @Prop hasLeadingInset: boolean = false;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** Android LocalSettingsRowsAlreadyInset — SettingsGroupedContent provides true */
  @Consume('settingsRowsAlreadyInset') rowsAlreadyInset: boolean;

  private hasDescription(): boolean {
    return this.description !== '' && this.description !== undefined && this.description !== null;
  }

  /** Glasmio minimumHeight = (hasDescription || content != null) ? 68 : 52 (kt:471) */
  private glassMinHeight(): number {
    return (this.hasDescription() || this.hasContent) ? 68 : SettingsLayout.minRowHeight;
  }

  /** Glasmio 内层行垂直内边距 = (content != null || hasDescription) ? 12 : 8 (kt:494) */
  private glassVerticalPadding(): number {
    return (this.hasDescription() || this.hasContent) ? 12 : 8;
  }

  /** 水平内缩 — Glasmio alreadyInset ? 0 : 16 (kt:482) */
  private glassHorizontalInset(): number {
    return (this.hasLeadingInset || this.rowsAlreadyInset) ? 0 : SettingsLayout.cardInset;
  }

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      Row() {
        if (this.hasLeading) {
          // Android Box(alpha, padding h4){leading} + Spacer(12) (kt:485-488)
          Row() {
            this.leading()
          }
          .padding({ left: 4, right: 4 })
          .opacity(this.isInteractive ? 1 : 0.5)
          Column().width(12)
        }
        Row() {
          Column({ space: SettingsLayout.descriptionGap }) {
            Text(this.title)
              .fontSize(SettingsLayout.itemStyle.fontSize)
              .lineHeight(SettingsLayout.itemStyle.lineHeight)
              .fontWeight(SettingsLayout.itemStyle.fontWeight)
              .fontColor(this.titleColor !== '' ? this.titleColor : SettingsLayout.itemColor(this.isDark))
            if (this.hasDescription()) {
              Text(this.description)
                .fontSize(SettingsLayout.descriptionStyle.fontSize)
                .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
                .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
            }
            if (this.hasContent) {
              this.content()
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.hasTrailing) {
            Column().width(12)
            this.trailing()
          }
        }
        .layoutWeight(1)
        .constraintSize({ minHeight: this.glassMinHeight() })
        .padding({ top: this.glassVerticalPadding(), bottom: this.glassVerticalPadding() })
        .opacity(this.isInteractive ? 1 : 0.5)
        .alignItems(VerticalAlign.Center)
        // glasmioGroupedListSeparator — 行内顶边 hairline (Glasmio 原生 separator 语义位)
        .border(this.showTopSeparator
          ? { width: { top: SettingsLayout.dividerThickness }, color: { top: SettingsLayout.separatorColor(this.isDark) } }
          : { width: 0 })
      }
      .width('100%')
      .padding({ left: this.glassHorizontalInset(), right: this.glassHorizontalInset() })
      .alignItems(VerticalAlign.Center)
      .accessibilityChecked(this.toggleableState === 2)
      .accessibilityRole(this.interactionRole)
      .onClick(() => {
        if (!this.isInteractive || !this.hasOnClick || this.onActivated === undefined) {
          return;
        }
        this.onActivated();
      })
    } else {
      Column() {
        SettingsListRow({
          title: this.title,
          subtitle: this.description,
          hasLeading: this.hasLeading,
          leading: this.hasLeading ? this.leading : settingsEmptyBuilder,
          hasTrailing: this.hasTrailing,
          trailing: this.hasTrailing ? this.trailing : settingsEmptyRowScopeBuilder,
          onActivated: this.onActivated,
          hasOnClick: this.hasOnClick,
          isInteractive: this.isInteractive,
          showTopSeparator: this.showTopSeparator,
          titleColor: this.titleColor,
          interactionRole: this.interactionRole,
          toggleableState: this.toggleableState,
          hasLeadingInset: this.hasLeadingInset
        })
        if (this.hasContent) {
          this.content()
        }
      }
      .width('100%')
    }
  }
}

// ═══════════════════════════════════════════════════════════════
// SettingsSection — 分区容器
// Android: Column(fillMaxWidth).padding(top = if (first) 0 else sectionGap - cardGap)
// 父容器已提供 cardGap, 本组件只补差额, 避免与父间距叠加。
// ═══════════════════════════════════════════════════════════════
@Component
export struct SettingsSection {
  @Prop title: ResourceStr = '';
  /** 页面首个分区 — 首区不补顶部间距 */
  @Prop first: boolean = false;
  @BuilderParam content: () => void = settingsEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Column() {
      SettingsSectionTitle({ title: this.title })
      this.content()
    }
    .width('100%')
    .padding({ top: this.first ? 0 : SettingsLayout.sectionSpacing() - SettingsLayout.cardGap })
  }
}

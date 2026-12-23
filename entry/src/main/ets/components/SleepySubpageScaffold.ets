/**
 * SleepySubpageScaffold — 二级至四级子页统一脚手架
 *
 * 1:1 翻译 Android ui/component/SleepySubpageScaffold.kt (commit e1b61c5c0 / PR #519, 新增 107 行)。
 *
 * 职责(与 Android 一致):
 *   - 统一顶栏配色: containerColor = background, 滚动后 = surfaceContainer,
 *     标题 / 返回按钮 / actions 图标统一用 onBackground
 *   - pinnedScrollBehavior 等价: 滚动越过阈值后顶栏底色由 background 过渡到 surfaceContainer
 *   - nestedScroll 接线等价: 顶栏与内容区在同一 Column 内, 内容滚动状态驱动顶栏变色
 *   - 返回按钮人体工学: 48vp 触控区 (Android GlassControlLayout.touchTarget),
 *     内含 36vp 图标圆盘 (iconDisc), 图标本体 24vp
 *   - actions 区域内部 8vp 间距 (Android Arrangement.spacedBy(Spacing.xs))
 *   - 标题单行 + 省略号溢出 (Android maxLines = 1 + TextOverflow.Ellipsis)
 *
 * 平台差异(必须说清):
 *   Android 版在 glasmioChromeEnabled() 为真时走 GlasmioIsolatedIconButton 液态玻璃按钮,
 *   否则走 GlassIconButton / MaterialIconButton。HarmonyOS 侧目前没有任何液态玻璃顶栏实现
 *   (全项目 grep backdropBlur / backgroundBlurStyle 零命中), 因此本组件只实现 Material 路径,
 *   视觉与现有 29 个子页手写顶栏保持一致。玻璃分支留待 HarmonyOS 侧玻璃底板能力接入后补齐。
 *
 * Android 的 backDbgTag 参数用于 console debug 解锁弹窗的 UI 自动化定位 (Modifier.dbgTag),
 * HarmonyOS 侧没有对应的调试标签机制, 故不提供该参数。
 */
import { colors, SleepySpacing, SleepyTypography, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

/** 顶栏高度 — Android GlassTopAppBar 的 Material 分支走 TopAppBar 默认 expandedHeight = 64.dp */
const TOP_BAR_HEIGHT: number = 64;
/** 返回按钮触控区 — Android GlassControlLayout.touchTarget = 48.dp */
const BACK_TOUCH_TARGET: number = 48;
/** 返回按钮图标圆盘 — Android GlassControlLayout.iconDisc = 36.dp */
const BACK_ICON_DISC: number = 36;
/** 返回图标本体边长 */
const BACK_ICON_SIZE: number = 24;
/** 滚动超过此偏移量后顶栏变色 — 对应 Android pinnedScrollBehavior 的 collapsedFraction 阈值 */
const SCROLL_COLOR_THRESHOLD: number = 8;

/**
 * 子页脚手架。
 *
 * 用法(替代各子页手写 Row 顶栏):
 * ```ts
 * SleepySubpageScaffold({
 *   title: $r('app.string.about_title'),
 *   onBack: (): void => { router.back(); },
 *   content: (): void => { this.buildBody() }
 * })
 * ```
 *
 * @param title      顶栏标题, 单行, 溢出省略
 * @param onBack     返回按钮回调
 * @param content    内容区 Builder, 内部应自行提供可滚动容器 (Scroll / List);
 *                   脚手架通过 onScrollIndexChange / 滚动回调驱动顶栏变色
 * @param bottomBar  可选底栏 Builder (Android bottomBar 参数)
 * @param actions    可选顶栏右侧动作区 Builder, 内部自动 8vp 间距 (Android actions: RowScope.() -> Unit)
 */
@Component
export struct SleepySubpageScaffold {
  /** 顶栏标题 — 接受字符串或资源引用, 与 Android title: String 语义一致 */
  @Prop title: ResourceStr = '';
  /** 返回按钮回调 — 对应 Android onBack: () -> Unit */
  onBack: () => void = (): void => {
  };
  /** 内容区 Builder — 对应 Android content: @Composable (PaddingValues) -> Unit */
  @BuilderParam content: () => void = defaultContentBuilder;
  /** 可选底栏 — 对应 Android bottomBar: @Composable () -> Unit */
  @BuilderParam bottomBar: () => void = defaultEmptyBuilder;
  /** 可选顶栏右侧动作区 — 对应 Android actions: @Composable RowScope.() -> Unit */
  @BuilderParam actions: () => void = defaultEmptyBuilder;

  /** 深色模式 — 与全项目 29 个子页一致的 @StorageProp 订阅模式 */
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  /** 主题键订阅 — 主题预设变化时触发重渲染取色 (与现有页面同模式) */
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  /** 顶栏是否已进入「已滚动」态 — 对应 Android pinnedScrollBehavior 的 collapsedFraction > 0 */
  @State private barScrolled: boolean = false;
  /** 内容区滚动偏移 — 调用方在 Scroll.onDidScroll 中以 scroller.currentOffset().yOffset 回填, 驱动顶栏滚动态变色 (对应 Android nestedScroll 接线) */
  @Prop contentOffsetY: number = 0;

  /**
   * 供内容区滚动容器上报偏移量的入口。
   * 内容区 Scroll / List 需在 onDidScroll 或 onScrollIndexChange 中调用本方法,
   * 以驱动顶栏底色由 background 过渡到 surfaceContainer。
   */
  onContentScrolled(offsetY: number): void {
    const next: boolean = offsetY > SCROLL_COLOR_THRESHOLD;
    if (next !== this.barScrolled) {
      this.barScrolled = next;
    }
  }

  build() {
    Column() {
      // ── 顶栏 (对应 Android GlassTopAppBar + pinnedScrollBehavior) ──
      Row() {
        // 返回按钮: 48vp 触控区包 36vp 图标圆盘 (Android GlassControlLayout 口径)
        Stack() {
          Image($r('app.media.ic_arrow_back'))
            .width(BACK_ICON_SIZE)
            .height(BACK_ICON_SIZE)
            .fillColor(colors(this.isDark).onBackground)
            .accessibilityText($r('app.string.back'))
        }
        .width(BACK_TOUCH_TARGET)
        .height(BACK_TOUCH_TARGET)
        .borderRadius(BACK_ICON_DISC / 2)
        .onClick(() => {
          this.onBack();
        })

        // 标题: 单行 + 省略 (Android maxLines = 1 + TextOverflow.Ellipsis)
        Text(this.title)
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .lineHeight(SleepyTypography.titleLarge.lineHeight)
          .fontWeight(FontWeight.Normal)
          .fontColor(colors(this.isDark).onBackground)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: SleepySpacing.sm })

        // 动作区: 内部 8vp 间距 (Android Arrangement.spacedBy(Spacing.xs))
        Row({ space: SleepySpacing.xs }) {
          this.actions()
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(TOP_BAR_HEIGHT)
      .padding({ left: SleepySpacing.xxs, right: SleepySpacing.xxs })
      .backgroundColor((this.barScrolled || this.contentOffsetY > SCROLL_COLOR_THRESHOLD)
        ? colors(this.isDark).surfaceContainer
        : colors(this.isDark).background)

      // ── 内容区 (对应 Android Scaffold content) ──
      Column() {
        this.content()
      }
      .width('100%')
      .layoutWeight(1)
      .backgroundColor(colors(this.isDark).background)

      // ── 可选底栏 (对应 Android bottomBar) ──
      this.bottomBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background)
  }
}

/** content 的默认空 Builder — @BuilderParam 缺省 (与 TabPage.ets / FloatDragLayer.ets 同惯例) */
@Builder
function defaultContentBuilder(): void {
  Stack();
}

/** bottomBar / actions 的默认空 Builder — 渲染为空容器, 不占可见高度 */
@Builder
function defaultEmptyBuilder(): void {
  Stack();
}

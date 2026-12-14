/**
 * PillNavigationBar — 底部导航栏 (贴底通栏 + 悬浮药丸 Dock 双形态)
 * 翻译自 ui/component/PillNavigationBar.kt:
 *   - 贴底 = kt:127-339 经典通栏分支 (鸿蒙端既有形态);
 *   - dock=true 走 kt:355-547 DockNavigationBar 经典悬浮分支 (nav_dock=true 时启用),
 *     几何常量 NavDockSpec.kt:107-113: 左右距屏 16 / 底边悬浮 12 / 胶囊高 70 /
 * 动效与配色接线:
 *   - 图标渲染直接使用 Android 同源 SVG (Previewer Canvas/Path2D 兼容问题回退静态图标);
 *   - 选中色走 SelectionColors (SelectionColors.kt:15-20; Android dock kt:364 同源);
 *   - 徽标点进出场走 popup 家族 (SleepyMotion.kt:50-62 的 ArkUI 映射; Android kt:305-318);
 *   - 原 250ms EaseInOut 薄层替换为 SleepyThumbSpring 弹簧曲线 (SleepyMotion.kt:24-27;
 *     Android thumb 滑移 kt:217/411 同源);
 *   - 按压回缩 SleepyPressScale (SleepyMotion.kt:43; Android NoRippleClickable.kt:31);
 *   - 文字字重选中 SemiBold (kt:327-329)。
 */
import { colors } from '../theme/Theme';
import { selectionColors, SelectionColors } from '../theme/SelectionColors';
import {
  SLEEPY_PRESS_SCALE, SLEEPY_SPRING_STIFFNESS_HIGH, sleepyThumbSpring,
  sleepyPopupTransition, intervalCoverage, sleepyColorLerp
} from './SleepyMotion';
import { NavIconMotionKey } from './NavIconMotion';
import { readPref, KEY_UI_STYLE, KEY_DOCK_THEME } from '../utils/AppPrefs';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';

export class NavItem {
  icon: ResourceStr = '';
  label: ResourceStr = '';
  route: string = '';
  /** 图标专属动效键 (PillNavItemSpec.motionKey, PillNavigationBar.kt:77) */
  motionKey: NavIconMotionKey = NavIconMotionKey.NONE;
  /** 徽标点 (PillNavItemSpec.badge, PillNavigationBar.kt:76; SleepyNavHost.kt:606 更新可见时点亮「我的」) */
  badge: boolean = false;
}

/** 贴底栏固定几何 — Android pill 64x32 与 20dp 图标半宽 (PillNavigationBar.kt:180-181) */
export class FixedNavSpec {
  static readonly pillWidth: number = 64;
  static readonly pillHeight: number = 32;
  static readonly iconHalf: number = 10;
}

/**
 * 贴底栏几何 — 对齐 Android 默认非 Glasmio 分支实际使用的官方 Material3 NavigationBar
 * (SleepyNavHost.kt:969-984): 内容高 80dp, 图标 24dp, 标签 12sp,
 * 选中指示器 64x32。Android 该分支已不用自研 PillNavigationBar.kt 的 76dp/20dp 规格。
 */
export class MaterialNavSpec {
  static readonly barHeight: number = 80;
  // Material3 1.5.0-rc01 NavigationBarVerticalItemTokens.ActiveIndicatorWidth = 56dp
  // (截图实测 55.2dp; IndicatorHorizontalPadding=(56-24)/2=16 同源)
  static readonly indicatorWidth: number = 56;
  static readonly indicatorHeight: number = 32;
  static readonly indicatorRadius: number = 16;
  static readonly iconSize: number = 24;
  static readonly labelFontSize: number = 12;
  // labelMedium 行高 16dp — 内容块高度确定化, 指示器才能与图标盒同轴
  static readonly labelBoxHeight: number = 16;
  // 指示器带顶边 (距栏顶) — Android 实测 11.05dp (emulator-5554 420dpi 截图量测)。
  // NavigationBarKt.placeLabelAndIcon 字节码: itemHeight = icon24 + pad4 + toLabel4 + label16 = 48;
  // topSpace = max((minHeight80 - 48)/2, pad4) = 16; indicatorY = topSpace - pad = 12dp。
  // 公式 12 与实测 11.05 在量测误差 (~1dp) 内一致; 保留实测锚点 11。
  static readonly indicatorBandTop: number = 11;
  // Material3 1.5.0-rc01 NavigationBarKt static{}: IndicatorVerticalPadding =
  // (NavigationBarVerticalItemTokens.ActiveIndicatorHeight 32 - IconSize 24) / 2 = 4 → 图标盒内上下留白。
  static readonly indicatorVerticalPadding: number = 4;
  // NavigationBarKt.getIndicatorVerticalOffset(): bipush 12 → 12dp。
  // 唯一调用点 NavigationBarItem$lambda$7$0$0 (offset(y=12)), 该 offset lambda 仅供
  // indicatorRipple 层 (NavigationBarKt$lambda$7$2: layoutId("indicatorRipple")+clip(CornerFull)+ripple),
  // 不参与指示器/图标定位。旧值 4 与字节码矛盾, 修正为 12 (仅 ripple 语义, 布局不消费)。
  static readonly indicatorVerticalOffset: number = 12;
  static readonly indicatorToLabelPadding: number = 4;
  static readonly barTopPadding: number = 0;
  static readonly barBottomPadding: number = 0;
  static readonly rowHorizontalPadding: number = 8;
}

/** Android 贴底栏通过 WindowInsets.navigationBars 自动避开系统手势区 */
export class FixedNavInsets {
  static bottomInset: number = 0;
}

/** 悬浮 Dock 几何常量 — NavDockSpec.kt:107-113 同值翻译 */
export class NavDockSpec {
  static readonly horizontalMargin: number = 16;  // 左右距屏幕边缘
  static readonly bottomFloat: number = 12;       // 胶囊底边悬于手势条上方的高度
  static readonly capsuleHeight: number = 70;     // 胶囊本体高 (fe93a0060 加厚: 64→70, icon+label 双行)
  static readonly itemSeat: number = 56;          // 每 tab 座位宽 (>=48dp 触摸目标)
  static readonly itemGap: number = 4;            // 座位间距
  static readonly innerPad: number = 8;           // 胶囊内边距
}

@Component
export struct PillNavigationBar {
  @StorageLink(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Prop bottomInset: number = FixedNavInsets.bottomInset;
  @Prop selectedIndex: number = 0;
  @Prop items: NavItem[] = [];
  @Prop isDark: boolean = false;
  /** 悬浮药丸形态 — 对齐 Android PillNavigationBar dock 参数 (false=贴底通栏) */
  @Prop dock: boolean = false;
  onSelect?: (index: number) => void;
  /** 按压跟踪 — 本项手势 down..up 区间 (kt:378-384 cellPressed 口径) */
  @State private pressedIndex: number = -1;
  /** Android thumbCenter 的 ArkUI 响应式映射 (PillNavigationBar.kt:259-276) */
  @State private sweepProgress: number = -1;
  /** 底栏实测宽度 — Material NavigationBar 每项等分屏宽，指示器不能按固定 56vp 推算 */
  @State private barWidth: number = 0;
  private sweepStartProgress: number = -1;
  private sweepStartTime: number = 0;
  private sweepTimerId: number = -1;
  private readonly sweepDurationMs: number = 300;
  private readonly sweepStiffness: number = SLEEPY_SPRING_STIFFNESS_HIGH;
  private readonly sweepDamping: number = 200;

  aboutToDisappear(): void {
    this.clearSweepTimer();
  }

  aboutToAppear(): void {
    this.dockTheme = readPref<string>(getContext(this), KEY_UI_STYLE, readPref<string>(getContext(this), KEY_DOCK_THEME, DOCK_THEME_CLASSIC));
  }

  private selection(): SelectionColors {
    return selectionColors(colors(this.isDark));
  }

  /** 页签槽宽 — Android 官方 NavigationBar 将整行均分给每个 NavigationBarItem */
  private slotWidth(): number {
    const n: number = this.items.length > 0 ? this.items.length : 1;
    return this.barWidth > 0 ? this.barWidth / n : MaterialNavSpec.indicatorWidth;
  }

  /** 页签槽中心 — Android NavigationBarItem 在自己的等分槽内水平居中 */
  private slotCenter(index: number): number {
    return this.slotWidth() * (index + 0.5);
  }

  /** 当前连续指示器中心；首次渲染无动画时直接落在选中槽中心 */
  private currentSweepCenter(): number {
    return this.sweepProgress < 0 ? this.slotCenter(this.selectedIndex) : this.sweepProgress;
  }

  /** 座位左缘 x — Dock 定宽几何: innerPad + (seat+gap)*i (DockNavigationBar.kt:395-401) */
  private seatX(index: number): number {
    return NavDockSpec.innerPad + (NavDockSpec.itemSeat + NavDockSpec.itemGap) * index;
  }

  /** 清理手摆 spring 帧时钟 — NavIconMotion 的 ArkUI Animatable 映射同口径 */
  private clearSweepTimer(): void {
    if (this.sweepTimerId >= 0) {
      clearInterval(this.sweepTimerId);
      this.sweepTimerId = -1;
    }
  }

  /**
   * springCurve 不提供逐帧回调; Android thumbCenter 需要驱动扫色插值,
   * 因此用同参数手摆 NoBouncy spring 并同步 sweepProgress。
   */
  private startSweep(fromProgress: number, toProgress: number): void {
    this.clearSweepTimer();
    const displacement: number = toProgress - fromProgress;
    const initialVelocity: number = displacement * this.sweepStiffness / this.sweepDamping;
    this.sweepStartProgress = fromProgress;
    this.sweepStartTime = Date.now();
    this.sweepProgress = fromProgress;
    this.sweepTimerId = setInterval((): void => {
      const elapsedSeconds: number = (Date.now() - this.sweepStartTime) / 1000;
      const u: number = elapsedSeconds * 1000 / this.sweepDurationMs;
      const capped: number = u >= 1 ? 1 : u;
      this.sweepProgress = fromProgress + displacement * capped +
        initialVelocity * (1 - capped) * capped * this.sweepDurationMs / 1000;
      if (u >= 1) {
        this.sweepProgress = toProgress;
        this.clearSweepTimer();
      }
    }, 16);
  }

  /** 图标 20dp 区间与连续 thumbCenter 的覆盖率 (Android kt:263-269) */
  private iconCoverageFor(index: number): number {
    const iconCenter: number = FixedNavSpec.pillWidth * index + FixedNavSpec.iconHalf;
    return intervalCoverage(
      this.sweepProgress - FixedNavSpec.iconHalf,
      this.sweepProgress + FixedNavSpec.iconHalf,
      iconCenter - FixedNavSpec.iconHalf,
      iconCenter + FixedNavSpec.iconHalf
    );
  }

  /**
   * 指示器顶边 y — 直接取 Android 官方 NavigationBar 的实测几何。
   * 依据: emulator-5554 (420dpi, 1dp=2.625px) 截图量测选中指示器
   *   栏面 924..1134px (=80dp), 指示器 953..1036px
   *   → 指示器顶距栏顶 (953-924)/2.625 = 11.05dp, 高 (1036-953+1)/2.625 = 32.0dp。
   * 字节码公式 indicatorY = max((80-48)/2,4) - 4 = 12dp, 与实测在量测误差内一致。
   * 按实测常量锚定。图标盒与指示器同轴。
   */
  private materialIndicatorTop(): number {
    return MaterialNavSpec.indicatorBandTop;
  }

  /** Material3 56dp 指示器区间与连续座位中心的覆盖率 */
  private materialIconCoverageFor(index: number): number {
    const indicatorCenter: number = this.slotCenter(index);
    const sweepCenter: number = this.currentSweepCenter();
    return intervalCoverage(
      sweepCenter - MaterialNavSpec.indicatorWidth / 2,
      sweepCenter + MaterialNavSpec.indicatorWidth / 2,
      indicatorCenter - MaterialNavSpec.iconSize / 2,
      indicatorCenter + MaterialNavSpec.iconSize / 2
    );
  }

  /** label 中心与连续 thumbCenter 的覆盖率 (Android 字形矩形映射, kt:270-276) */
  private labelCoverageFor(index: number, count: number): number {
    const labelCenter: number = FixedNavSpec.pillWidth * index + FixedNavSpec.pillWidth / 2;
    return intervalCoverage(
      this.sweepProgress - FixedNavSpec.pillWidth / 2,
      this.sweepProgress + FixedNavSpec.pillWidth / 2,
      labelCenter - FixedNavSpec.pillWidth / 4,
      labelCenter + FixedNavSpec.pillWidth / 4
    );
  }

  /** Dock 24dp 图标区间与连续座位中心的覆盖率 (Android kt:457-461) */
  private dockIconCoverageFor(index: number): number {
    const iconCenter: number = this.seatX(index) + NavDockSpec.itemSeat / 2;
    return intervalCoverage(
      this.sweepProgress - NavDockSpec.itemSeat / 2,
      this.sweepProgress + NavDockSpec.itemSeat / 2,
      iconCenter - 12,
      iconCenter + 12
    );
  }

  build() {
    if (this.dock) {
      this.DockBody();
    } else {
      this.FixedBody();
    }
  }

  /**
   * 贴底通栏本体 — Android kt:224-339: 单个 64x32 thumb 连续滑移,
   * 图标与文字按 thumbCenter 覆盖率扫色; 行层承载手势与 SpaceEvenly 布局。
   */
  @Builder
  FixedBody() {
    Column() {
    Stack({ alignContent: Alignment.TopStart }) {
      Row()
        .width(MaterialNavSpec.indicatorWidth)
        .height(MaterialNavSpec.indicatorHeight)
        .borderRadius(MaterialNavSpec.indicatorRadius)
        .backgroundColor(this.selection().selectedContainer)
        .offset({
          x: this.currentSweepCenter() - MaterialNavSpec.indicatorWidth / 2,
          y: this.materialIndicatorTop()
        })
        .animation({ curve: sleepyThumbSpring() })
      Row({ space: 0 }) {
        ForEach(this.items, (item: NavItem, index: number) => {
          Column() {
            Stack({ alignContent: Alignment.Center }) {
              Image(item.icon)
                .width(MaterialNavSpec.iconSize)
                .height(MaterialNavSpec.iconSize)
                .fillColor(sleepyColorLerp(
                  this.selection().unselectedContent,
                  this.selection().selectedContent,
                  this.materialIconCoverageFor(index)
                ))
              if (item.badge) {
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(4)
                  .backgroundColor(this.selection().accent)
                  .offset({ x: 11, y: -11 })
                  .transition(sleepyPopupTransition())
              }
            }
            .width(this.slotWidth())
            .height(MaterialNavSpec.indicatorHeight)
            .padding({
              left: (MaterialNavSpec.indicatorWidth - MaterialNavSpec.iconSize) / 2,
              right: (MaterialNavSpec.indicatorWidth - MaterialNavSpec.iconSize) / 2
            })
            Text(item.label)
              .fontSize(MaterialNavSpec.labelFontSize)
              .height(MaterialNavSpec.labelBoxHeight)
              .fontWeight(this.selectedIndex === index ? 600 : FontWeight.Medium)
              // Android NavigationBarItem label 走 selectionColors 同一套扫色
              // (NavigationBarItemDefaults.colors: unselected=onSurfaceVariant, selected=onSecondaryContainer),
              // 与图标同覆盖率插值, 不能用 onSurface。
              .fontColor(sleepyColorLerp(
                this.selection().unselectedContent,
                this.selection().selectedContent,
                this.materialIconCoverageFor(index)
              ))
              .margin({ top: MaterialNavSpec.indicatorToLabelPadding })
          }
          .width(this.slotWidth())
          .height(MaterialNavSpec.barHeight)
          .justifyContent(FlexAlign.Start)
          .padding({ top: MaterialNavSpec.indicatorBandTop })
          .scale({
            x: this.pressedIndex === index ? SLEEPY_PRESS_SCALE : 1,
            y: this.pressedIndex === index ? SLEEPY_PRESS_SCALE : 1
          })
          .animation({ curve: sleepyThumbSpring() })
          .onTouch((e: TouchEvent): void => {
            if (e.type === TouchType.Down) {
              this.pressedIndex = index;
            } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
              if (this.pressedIndex === index) {
                this.pressedIndex = -1;
              }
            }
          })
          .onClick(() => {
            if (this.onSelect) {
              const fromProgress: number = this.sweepProgress < 0 ?
                this.slotCenter(this.selectedIndex) :
                this.sweepProgress;
              this.startSweep(fromProgress, this.slotCenter(index));
              this.onSelect(index);
            }
          });
        }, (item: NavItem, index: number) => `nav-${index}`);
      }
      .width('100%')
      .height(MaterialNavSpec.barHeight)
      .justifyContent(FlexAlign.Start)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(MaterialNavSpec.barHeight)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = newArea.width as number;
      if (width > 0 && width !== this.barWidth) {
        this.barWidth = width;
      }
    })
    .backgroundColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? Color.Transparent : colors(this.isDark).surfaceContainer)
    .backgroundBlurStyle(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
    }
    .width('100%')
    .padding({ bottom: this.bottomInset })
    .backgroundColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? Color.Transparent : colors(this.isDark).surfaceContainer)
  }

  /**
   * 兼容保留: 自研固定栏本体现在由 Material3 分流覆盖, 旧调用仍走 FixedBody。
   */
  @Builder
  LegacyFixedBody() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        Column()
          .width(FixedNavSpec.pillWidth)
          .height(FixedNavSpec.pillHeight)
          .borderRadius(16)
          .backgroundColor(this.selection().selectedContainer)
          .offset({
            x: this.sweepProgress < 0 ?
              FixedNavSpec.pillWidth * this.selectedIndex :
              this.sweepProgress - FixedNavSpec.pillWidth / 2,
            y: 24
          })
          .animation({ curve: sleepyThumbSpring() })
        Row() {
          ForEach(this.items, (item: NavItem, index: number) => {
            Column({ space: 4 }) {
              Stack({ alignContent: Alignment.Center }) {
                Image(item.icon)
                  .width(20)
                  .height(20)
                  .fillColor(sleepyColorLerp(
                    this.selection().unselectedContent,
                    this.selection().selectedContent,
                    this.iconCoverageFor(index)
                  ))
                if (item.badge) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(4)
                    .backgroundColor(this.selection().accent)
                    .offset({ x: 11, y: -11 })
                    .transition(sleepyPopupTransition())
                }
              }
              .width(FixedNavSpec.pillWidth)
              .height(FixedNavSpec.pillHeight)
              Text(item.label)
                .fontSize(11)
                .fontWeight(this.selectedIndex === index ? 600 : FontWeight.Medium)
                .fontColor(sleepyColorLerp(
                  colors(this.isDark).onSurfaceVariant,
                  colors(this.isDark).onSurface,
                  this.labelCoverageFor(index, this.items.length)
                ))
            }
            .padding({ top: 4, bottom: 4 })
            .scale({
              x: this.pressedIndex === index ? SLEEPY_PRESS_SCALE : 1,
              y: this.pressedIndex === index ? SLEEPY_PRESS_SCALE : 1
            })
            .animation({ curve: sleepyThumbSpring() })
            .onTouch((e: TouchEvent): void => {
              if (e.type === TouchType.Down) {
                this.pressedIndex = index;
              } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
                if (this.pressedIndex === index) {
                  this.pressedIndex = -1;
                }
              }
            })
            .onClick(() => {
              if (this.onSelect) {
                const fromProgress: number = this.sweepProgress < 0 ?
                  FixedNavSpec.pillWidth * this.selectedIndex + FixedNavSpec.pillWidth / 2 :
                  this.sweepProgress;
                this.startSweep(fromProgress, FixedNavSpec.pillWidth * index + FixedNavSpec.pillWidth / 2);
                this.onSelect(index);
              }
            });
          }, (item: NavItem, index: number) => `nav-${index}`);
        }
        .width('100%')
        .height(76)
        .justifyContent(FlexAlign.SpaceEvenly)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 6, right: 6 })
      }
      .width('100%')
      .height(76)
    }
    .width('100%')
    .backgroundColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? Color.Transparent : colors(this.isDark).surfaceContainer)
    .backgroundBlurStyle(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
    .padding({ top: 6, bottom: 8 });
  }

  /**
   * 悬浮药丸 Dock 本体 — DockNavigationBar.kt:355-547 经典分支翻译:
   * 胶囊 surfaceContainer 86% 透明度 (kt:373 glassBg) + 12dp 投影, thumb 色块
   * 56x56 随选中座位弹簧滑移 (kt:437-450, fe93a0060 加厚), 座位行 spacedBy(itemGap) 居中 (kt:451-455)。
   */
  @Builder
  DockBody() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 胶囊底 — glassBg 86% (kt:373), 投影 12dp (kt:431)
      Row()
        .width('100%')
        .height('100%')
        .borderRadius(NavDockSpec.capsuleHeight / 2)
        .backgroundColor(colors(this.isDark).surfaceContainer)
        .opacity(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 0.65 : 0.86)
        .backgroundBlurStyle(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
        .shadow({ radius: 12, color: '#40000000', offsetY: 2 })
      // thumb 色块包住整个座位 (kt:437-450): 56x56, y=7 起, 弹簧滑移到选中座位
      Row()
        .width(NavDockSpec.itemSeat)
        .height(56)
        .borderRadius(28)
        .backgroundColor(this.selection().selectedContainer)
        .offset({
          x: this.sweepProgress < 0 ? this.seatX(this.selectedIndex) :
            this.sweepProgress - NavDockSpec.itemSeat / 2,
          y: 7
        })
        .animation({ curve: sleepyThumbSpring() })
      // 座位行 — spacedBy(itemGap) 水平居中 (kt:451-455)
      Row({ space: NavDockSpec.itemGap }) {
        ForEach(this.items, (item: NavItem, index: number) => {
          Column({ space: 2 }) {
              Stack({ alignContent: Alignment.Center }) {
                Image(item.icon)
                  .width(24)
                  .height(24)
                  .fillColor(sleepyColorLerp(
                    this.selection().unselectedContent,
                    this.selection().selectedContent,
                    this.dockIconCoverageFor(index)
                  ))
              if (item.badge) {
                // 徽标点 — dock 形态同款 popup 家族 (MD3E Task 6, kt:479-498)
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(4)
                  .backgroundColor(this.selection().accent)
                  .offset({ x: 11, y: -11 })
                  .transition(sleepyPopupTransition())
              }
            }
            Text(item.label)
              .fontSize(11)
              .fontWeight(this.selectedIndex === index ? 600 : FontWeight.Medium)
              // PillNavigationBar.kt:502 — selectionColors.unselectedContent → selectedContent
              .fontColor(sleepyColorLerp(
                this.selection().unselectedContent,
                this.selection().selectedContent,
                this.dockIconCoverageFor(index)
              ))
              .maxLines(1)
          }
          .width(NavDockSpec.itemSeat)
          .height(NavDockSpec.capsuleHeight)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          .scale({
            x: this.pressedIndex === index ? SLEEPY_PRESS_SCALE : 1,
            y: this.pressedIndex === index ? SLEEPY_PRESS_SCALE : 1
          })
          .animation({ curve: sleepyThumbSpring() })
          .onTouch((e: TouchEvent): void => {
            // 按压跟踪 (NavIconMotion.kt:328-341 observePressTracker 口径): down 置位, 抬起/取消复位
            if (e.type === TouchType.Down) {
              this.pressedIndex = index;
            } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
              if (this.pressedIndex === index) {
                this.pressedIndex = -1;
              }
            }
          })
          .onClick(() => {
            if (this.onSelect) {
              const fromProgress: number = this.sweepProgress < 0 ?
                this.seatX(this.selectedIndex) + NavDockSpec.itemSeat / 2 :
                this.sweepProgress;
              this.startSweep(fromProgress, this.seatX(index) + NavDockSpec.itemSeat / 2);
              this.onSelect(index);
            }
          });
        }, (item: NavItem, index: number) => `nav-${index}`);
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ left: NavDockSpec.innerPad, right: NavDockSpec.innerPad })
    }
    .width(NavDockSpec.itemSeat * this.items.length + NavDockSpec.itemGap * (this.items.length - 1) + NavDockSpec.innerPad * 2)
    .height(NavDockSpec.capsuleHeight)
  }
}

/**
 * PillNavigationBar — 底部导航栏 (贴底通栏 + 悬浮药丸 Dock 双形态)
 * 翻译自 ui/component/PillNavigationBar.kt:
 *   - 贴底 = kt:127-339 经典通栏分支 (鸿蒙端既有形态);
 *   - dock=true 走 kt:355-547 DockNavigationBar 经典悬浮分支 (nav_dock=true 时启用),
 *     几何常量 NavDockSpec.kt:107-113: 左右距屏 16 / 底边悬浮 12 / 胶囊高 64 /
 * 动效与配色接线:
 *   - 图标渲染走 NavPartIcon (部件级动效, Android dock 同源, kt:474);
 *   - 选中色走 SelectionColors (SelectionColors.kt:15-20; Android dock kt:364 同源);
 *   - 徽标点进出场走 popup 家族 (SleepyMotion.kt:50-62 的 ArkUI 映射; Android kt:305-318);
 *   - 原 250ms EaseInOut 薄层替换为 SleepyThumbSpring 弹簧曲线 (SleepyMotion.kt:24-27;
 *     Android thumb 滑移 kt:217/411 同源);
 *   - 按压回缩 SleepyPressScale (SleepyMotion.kt:43; Android NoRippleClickable.kt:31);
 *   - 文字字重选中 SemiBold (kt:327-329)。
 */
import { colors } from '../theme/Theme';
import { selectionColors, SelectionColors } from '../theme/SelectionColors';
import { SLEEPY_PRESS_SCALE, sleepyThumbSpring, sleepyPopupTransition } from './SleepyMotion';
import { NavIconMotionKey } from './NavIconMotion';
import { NavPartIcon } from './NavIconParts';

export class NavItem {
  icon: ResourceStr = '';
  label: string = '';
  route: string = '';
  /** 图标专属动效键 (PillNavItemSpec.motionKey, PillNavigationBar.kt:77) */
  motionKey: NavIconMotionKey = NavIconMotionKey.NONE;
  /** 徽标点 (PillNavItemSpec.badge, PillNavigationBar.kt:76; SleepyNavHost.kt:606 更新可见时点亮「我的」) */
  badge: boolean = false;
}

/** 悬浮 Dock 几何常量 — NavDockSpec.kt:107-113 同值翻译 */
export class NavDockSpec {
  static readonly horizontalMargin: number = 16;  // 左右距屏幕边缘
  static readonly bottomFloat: number = 12;       // 胶囊底边悬于手势条上方的高度
  static readonly capsuleHeight: number = 64;     // 胶囊本体高 (icon+label 双行, 贴底 76 收一档)
  static readonly itemSeat: number = 56;          // 每 tab 座位宽 (>=48dp 触摸目标)
  static readonly itemGap: number = 4;            // 座位间距
  static readonly innerPad: number = 8;           // 胶囊内边距
}

@Component
export struct PillNavigationBar {
  @Prop selectedIndex: number = 0;
  @Prop items: NavItem[] = [];
  @Prop isDark: boolean = false;
  /** 悬浮药丸形态 — 对齐 Android PillNavigationBar dock 参数 (false=贴底通栏) */
  @Prop dock: boolean = false;
  onSelect?: (index: number) => void;
  /** 按压跟踪 — 本项手势 down..up 区间 (kt:378-384 cellPressed 口径) */
  @State private pressedIndex: number = -1;

  private selection(): SelectionColors {
    return selectionColors(colors(this.isDark));
  }

  /** 座位左缘 x — Dock 定宽几何: innerPad + (seat+gap)*i (DockNavigationBar.kt:395-401) */
  private seatX(index: number): number {
    return NavDockSpec.innerPad + (NavDockSpec.itemSeat + NavDockSpec.itemGap) * index;
  }

  build() {
    if (this.dock) {
      this.DockBody();
    } else {
      Column() {
      Row() {
        ForEach(this.items, (item: NavItem, index: number) => {
          Column({ space: 4 }) {
            Stack({ alignContent: Alignment.Center }) {
              // 选中高亮色块 — 64x32, thumb 色块同尺寸语义 (kt:236-248)
              Column()
                .width(64)
                .height(32)
                .borderRadius(16)
                .backgroundColor(this.selectedIndex === index
                  ? this.selection().selectedContainer
                  : colors(this.isDark).surfaceContainer)
                .animation({ curve: sleepyThumbSpring() })
              NavPartIcon({
                motionKey: item.motionKey,
                selected: this.selectedIndex === index,
                pressed: this.pressedIndex === index,
                fallback: item.icon,
                iconSize: 20,
                tint: this.selectedIndex === index
                  ? this.selection().selectedContent
                  : this.selection().unselectedContent
              })
              if (item.badge) {
                // 徽标点 — popup 家族进出场 (kt:305-318; 7dp, accent 色)
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(4)
                  .backgroundColor(this.selection().accent)
                  .offset({ x: 10, y: -10 })
                  .transition(sleepyPopupTransition())
              }
            }
            .width(64)
            .height(32)
            Text(item.label)
              .fontSize(11)
              // SDK FontWeight 无 SemiBold 档, 取最接近的 Bold (Android kt:327-329 SemiBold, 平台差异)
              .fontWeight(this.selectedIndex === index ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedIndex === index
                ? colors(this.isDark).onSurface
                : colors(this.isDark).onSurfaceVariant)
              .animation({ curve: sleepyThumbSpring() })
          }
          .padding({ top: 4, bottom: 4 })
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
              this.onSelect(index);
            }
          });
        }, (item: NavItem) => item.label);
      }
      .width('100%')
      .height(76)
      .justifyContent(FlexAlign.SpaceEvenly)
      .alignItems(VerticalAlign.Center)
      .padding({ left: 6, right: 6 });
    }
    .width('100%')
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .padding({ top: 6, bottom: 8 });
    }
  }

  /**
   * 悬浮药丸 Dock 本体 — DockNavigationBar.kt:355-547 经典分支翻译:
   * 胶囊 surfaceContainer 86% 透明度 (kt:373 glassBg) + 12dp 投影, thumb 色块
   * 56x52 随选中座位弹簧滑移 (kt:437-450), 座位行 spacedBy(itemGap) 居中 (kt:451-455)。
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
        .opacity(0.86)
        .shadow({ radius: 12, color: '#40000000', offsetY: 2 })
      // thumb 色块包住整个座位 (kt:437-450): 56x52, y=6 起, 弹簧滑移到选中座位
      Row()
        .width(NavDockSpec.itemSeat)
        .height(52)
        .borderRadius(26)
        .backgroundColor(this.selection().selectedContainer)
        .offset({ x: this.seatX(this.selectedIndex), y: 6 })
        .animation({ curve: sleepyThumbSpring() })
      // 座位行 — spacedBy(itemGap) 水平居中 (kt:451-455)
      Row({ space: NavDockSpec.itemGap }) {
        ForEach(this.items, (item: NavItem, index: number) => {
          Column({ space: 2 }) {
            Stack({ alignContent: Alignment.Center }) {
              NavPartIcon({
                motionKey: item.motionKey,
                selected: this.selectedIndex === index,
                pressed: this.pressedIndex === index,
                fallback: item.icon,
                iconSize: 24,
                tint: this.selectedIndex === index
                  ? this.selection().selectedContent
                  : this.selection().unselectedContent
              })
              if (item.badge) {
                // 徽标点 — dock 形态同款 popup 家族 (MD3E Task 6, kt:479-498)
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(4)
                  .backgroundColor(this.selection().accent)
                  .offset({ x: 10, y: -10 })
                  .transition(sleepyPopupTransition())
              }
            }
            Text(item.label)
              .fontSize(11)
              .fontWeight(this.selectedIndex === index ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedIndex === index
                ? colors(this.isDark).onSurface
                : colors(this.isDark).onSurfaceVariant)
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
              this.onSelect(index);
            }
          });
        }, (item: NavItem) => item.label);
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

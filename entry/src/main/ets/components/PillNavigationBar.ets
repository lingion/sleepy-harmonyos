/**
 * PillNavigationBar — 底部导航栏 (鸿蒙端单形态 = Android 经典贴底分支)
 * 翻译自 ui/component/PillNavigationBar.kt (547L) 经典贴底分支 (kt:127-339),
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

@Component
export struct PillNavigationBar {
  @Prop selectedIndex: number = 0;
  @Prop items: NavItem[] = [];
  @Prop isDark: boolean = false;
  onSelect?: (index: number) => void;
  /** 按压跟踪 — 本项手势 down..up 区间 (kt:378-384 cellPressed 口径) */
  @State private pressedIndex: number = -1;

  private selection(): SelectionColors {
    return selectionColors(colors(this.isDark));
  }

  build() {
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

/**
 * NativeGlassTabBar — 悬浮底栏的系统原生玻璃形态。
 *
 * 直接使用 UI Design Kit 的 HdsTabs 悬浮页签栏: 玻璃材质、选中效果和按压反馈都由系统绘制,
 * 不再自绘胶囊和色块。页面内容仍由 MainPage 承载, 这里的 TabContent 全部为空, 只借用页签栏。
 *
 * 版本约束: barFloatingStyle 与 hdsMaterial 从 6.1.0(23) 起才有, 工程最低支持 6.0.1(21)。
 * 低版本上连读取这些成员都会抛错, 因此 hdsMaterial 延迟加载, 且一律先判断版本再访问。
 * 不满足条件时由 PillNavigationBar 的自绘胶囊兜底。
 */
import { deviceInfo } from '@kit.BasicServicesKit';
import { HdsTabs, HdsTabsAttribute } from '@kit.UIDesignKit';
import lazy { hdsMaterial } from '@kit.UIDesignKit';
import { colors } from '../theme/Theme';
import { selectionColors, SelectionColors } from '../theme/SelectionColors';
import { NavItem } from './PillNavigationBar';

const NATIVE_GLASS_MIN_API: number = 23;

export class NativeDockSpec {
  static readonly barHeight: number = 56;
  /** 系统悬浮页签的默认格宽; 四个及以上页签时整条不超过 328 */
  static readonly itemWidth: number = 76;
  static readonly maxWidth: number = 328;
}

export function nativeDockWidth(count: number): number {
  return Math.min(NativeDockSpec.itemWidth * Math.max(count, 1), NativeDockSpec.maxWidth);
}

/** 当前设备能否画出系统沉浸玻璃; 查询失败按不支持处理 */
export function nativeGlassDockAvailable(): boolean {
  if (deviceInfo.sdkApiVersion < NATIVE_GLASS_MIN_API) {
    return false;
  }
  try {
    return hdsMaterial.getSystemMaterialTypes().includes(hdsMaterial.MaterialType.IMMERSIVE);
  } catch (_error) {
    return false;
  }
}

class NativeDockModifier implements AttributeModifier<HdsTabsAttribute> {
  private readonly dockWidth: number;

  constructor(dockWidth: number) {
    this.dockWidth = dockWidth;
  }

  applyNormalAttribute(instance: HdsTabsAttribute): void {
    if (deviceInfo.sdkApiVersion < NATIVE_GLASS_MIN_API) {
      return;
    }
    instance.barFloatingStyle({
      barWidth: { smallWidth: this.dockWidth, mediumWidth: this.dockWidth, largeWidth: this.dockWidth },
      barSideMargin: 0,
      barBottomMargin: 0,
      // 默认遮罩会在玻璃上再盖一层浅色渐变
      gradientMask: { maskColor: Color.Transparent },
      systemMaterialEffect: {
        materialType: hdsMaterial.MaterialType.ADAPTIVE,
        materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
      }
    });
  }
}

@Component
export struct NativeGlassTabBar {
  @Prop selectedIndex: number = 0;
  @Prop items: NavItem[] = [];
  @Prop isDark: boolean = false;
  onSelect?: (index: number) => void;

  private selection(): SelectionColors {
    return selectionColors(colors(this.isDark));
  }

  private badgeX(index: number): number {
    return nativeDockWidth(this.items.length) / Math.max(this.items.length, 1) * (index + 0.5) + 8;
  }

  build() {
    // HdsTabs 会撑满父容器, 用固定尺寸的外层限制它, 胶囊以外的触摸才能落到页面上
    Stack({ alignContent: Alignment.TopStart }) {
      // 应用内的深浅色可以与系统不同, 必须显式传给系统控件, 否则深色模式下玻璃仍是浅色
      WithTheme({ colorMode: this.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
        HdsTabs({ barPosition: BarPosition.End, index: this.selectedIndex }) {
          ForEach(this.items, (item: NavItem) => {
            TabContent() {
            }
            .tabBar(BottomTabBarStyle.of(item.icon, item.label)
              .iconStyle({
                selectedColor: this.selection().accent,
                unselectedColor: this.selection().unselectedContent
              })
              .labelStyle({
                maxLines: 1,
                selectedColor: this.selection().accent,
                unselectedColor: this.selection().unselectedContent
              }))
          }, (item: NavItem) => `native-nav-${item.route}`)
        }
        .width('100%')
        .height('100%')
        .barHeight(NativeDockSpec.barHeight)
        .vertical(false)
        .barOverlap(true)
        .scrollable(false)
        .animationDuration(0)
        // 默认裁切会切掉玻璃边缘的高光和投影
        .clip(false)
        .attributeModifier(new NativeDockModifier(nativeDockWidth(this.items.length)))
        .onTabBarClick((index: number): void => {
          if (this.onSelect) {
            this.onSelect(index);
          }
        })
        .onChange((index: number): void => {
          // 键盘切换不经过点击回调; 外部改选中项引起的回调下标相同, 不再上报
          if (index !== this.selectedIndex && this.onSelect) {
            this.onSelect(index);
          }
        })
      }

      ForEach(this.items, (item: NavItem, index: number) => {
        if (item.badge) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(this.selection().accent)
            .position({ x: this.badgeX(index), y: 6 })
            .hitTestBehavior(HitTestMode.None)
        }
      }, (item: NavItem, index: number) => `native-badge-${index}-${item.route}-${item.badge}`)
    }
    .width(nativeDockWidth(this.items.length))
    .height(NativeDockSpec.barHeight)
    .clip(false)
  }
}

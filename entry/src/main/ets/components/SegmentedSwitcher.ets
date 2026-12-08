/**
 * SegmentedSwitcher — 分段选择器
 * 1:1 翻译 SegmentedSwitcher.kt (86 lines)
 *
 * ┌──────────────────────────────────────────┐
 * │ ┌────────────────────┐  ┌──────────────┐ │
 * │ │ 7days full (active)│  │ cards        │ │
 * │ └────────────────────┘  └──────────────┘ │
 * └──────────────────────────────────────────┘
 *
 * 容器: surface-container, 圆角 14dp
 * 选中: secondary-container pill
 */

import { SleepyTypography, colors } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';

@Component
export struct SegmentedSwitcher {
  @Prop labels: string[] = [];
  @Prop selectedIndex: number = 0;
  @Prop isDark: boolean = false;
  onSelect?: (index: number) => void;

  /**
   * 可选徽标 — 与 labels 同序, 空串不渲染。对齐 Android SegmentOption.badge
   * (「实验」胶囊): 9sp 粗体, 4dp 水平 / 1dp 垂直内边距, 4dp 圆角,
   * 选中态 accent 14% 底 + accent 字, 未选中态 中性色 8% 底。
   */
  @Prop badges: string[] = [];

  private badgeAt(index: number): string {
    return index < this.badges.length ? this.badges[index] : '';
  }

  build() {
    Row() {
      ForEach(this.labels, (label: string, index: number) => {
        Row({ space: 4 }) {
          Text(label)
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .fontWeight(this.selectedIndex === index ? 600 : FontWeight.Medium)
            .fontColor(this.selectedIndex === index ? colors(this.isDark).onSecondaryContainer : colors(this.isDark).onSurfaceVariant)
            .textAlign(TextAlign.Center);
          if (this.badgeAt(index) !== '') {
            Text(this.badgeAt(index))
              .fontSize(9)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.selectedIndex === index ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor(this.selectedIndex === index
                ? withAlpha(colors(this.isDark).primary, 0.14)
                : withAlpha(colors(this.isDark).onSurfaceVariant, 0.08));
          }
        }
          .justifyContent(FlexAlign.Center)
          .layoutWeight(1)
          .height('100%')
          .borderRadius(12)
          .backgroundColor(this.selectedIndex === index ? colors(this.isDark).secondaryContainer : '#00000000')
          .padding({ left: 16, right: 16 })
          .onClick(() => {
            if (this.onSelect) this.onSelect(index);
          });
      }, (label: string) => label);
    }
    .width('100%')
    .height(44)
    .borderRadius(14)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .padding(4);
  }
}

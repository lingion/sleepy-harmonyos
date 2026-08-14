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

@Component
export struct SegmentedSwitcher {
  @Prop labels: string[] = [];
  @Prop selectedIndex: number = 0;
  @Prop isDark: boolean = false;
  onSelect?: (index: number) => void;

  build() {
    Row() {
      ForEach(this.labels, (label: string, index: number) => {
        Text(label)
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(this.selectedIndex === index ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.selectedIndex === index ? colors(this.isDark).onSecondaryContainer : colors(this.isDark).onSurfaceVariant)
          .textAlign(TextAlign.Center)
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
    .height(42)
    .borderRadius(14)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .padding(4);
  }
}
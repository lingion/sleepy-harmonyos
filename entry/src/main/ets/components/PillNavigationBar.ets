import { colors } from '../theme/Theme';

export class NavItem {
  icon: ResourceStr = '';
  label: string = '';
  route: string = '';
}

@Component
export struct PillNavigationBar {
  @Prop selectedIndex: number = 0;
  @Prop items: NavItem[] = [];
  @Prop isDark: boolean = false;
  onSelect?: (index: number) => void;

  build() {
    Column() {
      Row() {
        ForEach(this.items, (item: NavItem, index: number) => {
          Column({ space: 4 }) {
            Column() {
              Image(item.icon)
                .width(20)
                .height(20)
                .fillColor(this.selectedIndex === index ? colors(this.isDark).onSecondaryContainer : colors(this.isDark).onSurfaceVariant)
                .animation({ duration: 250, curve: Curve.EaseInOut });
            }
            .width(64)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.selectedIndex === index ? colors(this.isDark).secondaryContainer : colors(this.isDark).surfaceContainer)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .animation({ duration: 250, curve: Curve.EaseInOut });
            Text(item.label)
              .fontSize(11)
              .fontWeight(this.selectedIndex === index ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedIndex === index ? colors(this.isDark).onSurface : colors(this.isDark).onSurfaceVariant)
              .animation({ duration: 250, curve: Curve.EaseInOut });
          }
          .padding({ top: 4, bottom: 4 })
          .onClick(() => {
            if (this.onSelect) this.onSelect(index);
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
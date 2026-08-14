import { SleepyTypography, colors } from '../theme/Theme';

@Component
export struct DatePickerField {
  @Link value: string;
  @Prop label: string = '日期';
  @Prop isError: boolean = false;
  @Prop isDark: boolean = false;

  build() {
    Row() {
      Text(this.label)
        .fontSize(13)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width(56);
      TextInput({ text: this.value, placeholder: 'yyyy-MM-dd' })
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurface)
        .placeholderColor(colors(this.isDark).onSurfaceVariant)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .borderRadius(14)
        .border({ width: 1, color: this.isError ? colors(this.isDark).error : colors(this.isDark).outlineVariant })
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .layoutWeight(1)
        .onChange((v: string) => { this.value = v; });
      Image($r('sys.symbol.calendar'))
        .width(24)
        .height(24)
        .fillColor(colors(this.isDark).primary)
        .margin({ left: 4 });
    }
    .width('100%')
    .alignItems(VerticalAlign.Center);
  }
}

@Component
export struct TimePickerField {
  @Link value: string;
  @Prop label: string = '时间';
  @Prop isDark: boolean = false;

  build() {
    Column() {
      Text(this.label)
        .fontSize(11)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ bottom: 2 });
      TextInput({ text: this.value, placeholder: 'HH:mm' })
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurface)
        .placeholderColor(colors(this.isDark).onSurfaceVariant)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .borderRadius(12)
        .border({ width: 1, color: colors(this.isDark).outlineVariant })
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .onChange((v: string) => { this.value = v; });
    }
    .width('100%');
  }
}
/**
 * DateTimePickers — 日期/时间输入字段 + 原生选择器对话框
 *
 * 对齐 Android DateTimePickers.kt (188行):
 *   - DatePickerField: 手动输入 + 点击日历图标弹原生 DatePickerDialog
 *   - TimePickerField: 手动输入 + 点击时钟图标弹原生 TimePickerDialog
 *
 * ArkTS 使用 DatePickerDialog.show() / TimePickerDialog.show() 全局 API。
 * DatePickerResult.month 为 0-based,与 JS Date 一致。
 */
import { colors } from '../theme/Theme';

/** 把 yyyy-MM-dd 解析为 Date;无效则返回当前日期。 */
function parseDateValue(value: string): Date {
  const parts = value.split('-');
  if (parts.length === 3) {
    const y = parseInt(parts[0], 10);
    const m = parseInt(parts[1], 10);
    const d = parseInt(parts[2], 10);
    if (!Number.isNaN(y) && !Number.isNaN(m) && !Number.isNaN(d)) {
      return new Date(y, m - 1, d);
    }
  }
  return new Date();
}

/** 把 HH:mm 解析为当天 Date;无效则 08:00。 */
function parseTimeValue(value: string): Date {
  const parts = value.split(':');
  const h = parts.length > 0 ? parseInt(parts[0], 10) : 8;
  const m = parts.length > 1 ? parseInt(parts[1], 10) : 0;
  const now = new Date();
  const hour = Number.isNaN(h) ? 8 : h;
  const min = Number.isNaN(m) ? 0 : m;
  return new Date(now.getFullYear(), now.getMonth(), now.getDate(), hour, min);
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

@Component
export struct DatePickerField {
  @Link value: string;
  @Prop label: string = '';
  @Prop isError: boolean = false;
  @Prop isDark: boolean = false;
  /** 输入框是否聚焦 — 驱动 Material 浮动标签 */
  @State focused: boolean = false;
  onValueChange?: (value: string) => void;

  /** 标签解析: 调用方传空时回退到默认资源文案。 */
  private resolvedLabel(): string | Resource {
    if (this.label === '') {
      return $r('app.string.cmp_date_label');
    }
    return this.label;
  }

  /** 标签是否浮起(聚焦或已有内容), 对齐 Material TextField 浮动标签 */
  private floated(): boolean {
    return this.focused || this.value !== '';
  }

  /** 标签颜色: 冲突 error / 聚焦 primary / 其余 onSurfaceVariant */
  private labelColor(): string {
    if (this.isError) {
      return colors(this.isDark).error;
    }
    return this.focused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant;
  }

  build() {
    Row() {
      Column() {
        if (this.floated()) {
          Text(this.resolvedLabel())
            .fontSize(12)
            .fontColor(this.labelColor())
            .width('100%')
            .margin({ left: 16, bottom: 4 });
        }
        // 填充式输入框: 容器 surfaceContainerHighest、无描边(对齐 Android fieldColors 透明 indicator)
        TextInput({ text: this.value, placeholder: this.floated() ? 'yyyy-MM-dd' : this.resolvedLabel() })
          .fontSize(16)
          .fontColor(colors(this.isDark).onSurface)
          .placeholderColor(colors(this.isDark).onSurfaceVariant)
          .backgroundColor(colors(this.isDark).surfaceContainerHighest)
          .borderRadius(12)
          .padding({ left: 16, right: 16, top: 16, bottom: 16 })
          .width('100%')
          .onEditChanged((isEditing: boolean) => { this.focused = isEditing; })
          .onChange((v: string) => {
            this.value = v;
            if (this.onValueChange) this.onValueChange(v);
          });
      }
      .layoutWeight(1);
      Image($r('app.media.ic_calendar_month'))
        .width(24)
        .height(24)
        .fillColor(colors(this.isDark).primary)
        .margin({ left: 4 })
        .onClick(() => { this.openPicker(); });
    }
    .width('100%')
    .alignItems(VerticalAlign.Center);
  }

  private openPicker(): void {
    DatePickerDialog.show({
      start: new Date(2000, 0, 1),
      end: new Date(2100, 11, 31),
      selected: parseDateValue(this.value),
      onAccept: (result: DatePickerResult) => {
        const now = new Date();
        const y = result.year || now.getFullYear();
        const m = (result.month || now.getMonth()) + 1; // month 0-based
        const d = result.day || now.getDate();
        this.value = `${y}-${pad2(m)}-${pad2(d)}`;
        if (this.onValueChange) this.onValueChange(this.value);
      }
    });
  }
}

@Component
export struct TimePickerField {
  @Link value: string;
  @Prop label: string = '';
  @Prop isDark: boolean = false;

  /** 标签解析: 调用方传空时回退到默认资源文案。 */
  private resolvedLabel(): string | Resource {
    if (this.label === '') {
      return $r('app.string.course_field_week');
    }
    return this.label;
  }

  build() {
    // 弹窗式字段: 对齐 Android TimePickerField — 禁手输(enabled=false), 整块点击弹出选择器, 无尾随图标
    Column({ space: 2 }) {
      Text(this.resolvedLabel())
        .fontSize(11)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .maxLines(1);
      Text(this.value)
        .fontSize(16)
        .fontColor(colors(this.isDark).onSurface)
        .maxLines(1);
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .backgroundColor(colors(this.isDark).surfaceContainerHighest)
    .borderRadius(12)
    .onClick(() => { this.openPicker(); });
  }

  private openPicker(): void {
    TimePickerDialog.show({
      selected: parseTimeValue(this.value),
      useMilitaryTime: true,
      onAccept: (result: TimePickerResult) => {
        const h = result.hour || 0;
        const m = result.minute || 0;
        this.value = `${pad2(h)}:${pad2(m)}`;
      }
    });
  }
}

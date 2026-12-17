/**
 * DateTimePickers — 日期/时间输入字段 + 选择器对话框
 *
 * 对齐 Android DateTimePickers.kt:434-614 (公共字段组件):
 *   - DatePickerField: TextField(fieldColors) weight1 + IconButton(48 触达盒,
 *     start4, CalendarMonth 24 primary, contentDescription=select_date)
 *   - TimePickerField: 整块可点禁手输字段 (kt:522-583); compact 形态
 *     labelSmall11 + bodyMedium14 (宽度不足降 bodySmall12), min56 + h(2|4)v8
 *
 * 平台差异 (如实记录):
 *   - 日期弹窗 = 自绘 Material 日历 MaterialCalendarDialog (kt:483 DatePickerDialog
 *     + SleepyDatePicker/GlassDate* kt:158-433 完整移植, 几何真值见该文件头注释),
 *     CustomDialogController 承载 (JwImportPage:805 同款 customStyle/Center/autoCancel);
 *     确认写回 yyyy-MM-dd (kt:493 ISO_LOCAL_DATE), ok/cancel 走 DialogActionButtons。
 *   - 时间弹窗 = 自绘 Material 表盘 MaterialTimePickerDialog (kt:585-611 AlertDialog
 *     + TimePicker 完整移植, 几何/角度/弹簧真值见该文件与 TimePickerGeometry 头注释),
 *     CustomDialogController 承载 (与 DatePickerField 同款 customStyle/Center/autoCancel);
 *     确认 pad2(h)+":"+pad2(m) → onValueChange (kt:587-590), ok/cancel 走 DialogActionButtons。
 * DatePickerResult.month 为 0-based, 与 JS Date 一致。
 */
import { colors, SleepyShapes } from '../theme/Theme';
import { MaterialCalendarDialog } from './MaterialCalendarDialog';
import { MaterialTimePickerDialog } from './MaterialTimePickerDialog';
import { tpFieldInitialHour, tpFieldInitialMinute, tpPad2 } from './TimePickerGeometry';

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

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

@Component
export struct DatePickerField {
  @Prop value: string = '';
  @Prop label: string = '';
  @Prop isError: boolean = false;
  @Prop isDark: boolean = false;
  /** 输入框是否聚焦 — 驱动 Material 浮动标签 */
  @State private focused: boolean = false;
  onValueChange?: (value: string) => void;
  /** 日历弹窗控制器 (JwImportPage:210 同款; 不需要改宿主页面) */
  private calendarController: CustomDialogController | null = null;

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

  /** 标签颜色: 冲突 error / 聚焦 primary / 其余 onSurfaceVariant (kt fieldColors + isError) */
  private labelColor(): string {
    if (this.isError) {
      return colors(this.isDark).error;
    }
    return this.focused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant;
  }

  build() {
    Row() {
      // kt:456-465 TextField(label, singleLine, weight1, fieldShape, isError,
      // fieldColors) — 浮动标签在容器内 (min56, medium12, Highest, h16v8)。
      // isError 标签 error 色 (M3 TextField isError 语义, JwImportPage 学期
      // 日期校验消费); 聚焦 primary / 其余 onSurfaceVariant (fieldColors)。
      Column() {
        if (this.floated()) {
          Text(this.resolvedLabel())
            .fontSize(12)
            .fontColor(this.labelColor())
            .width('100%');
        }
        TextInput({ text: this.value, placeholder: this.floated() ? '' : this.resolvedLabel() })
          .fontSize(16)
          .fontColor(colors(this.isDark).onSurface)
          .placeholderColor(colors(this.isDark).onSurfaceVariant)
          .caretColor(colors(this.isDark).primary)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0, top: this.floated() ? 0 : 8, bottom: this.floated() ? 0 : 8 })
          .width('100%')
          .maxLines(1)
          .onEditChanged((isEditing: boolean) => { this.focused = isEditing; })
          .onChange((v: string) => {
            this.value = v;
            if (this.onValueChange) this.onValueChange(v);
          });
      }
      .layoutWeight(1)
      .constraintSize({ minHeight: 56 })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .borderRadius(SleepyShapes.medium)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest);
      // kt:466-479 IconButton(48dp 触达盒, padding start4) 内 Icon 24 primary
      Stack() {
        Image($r('app.media.ic_calendar_month'))
          .width(24)
          .height(24)
          .fillColor(colors(this.isDark).primary);
      }
      .width(48)
      .height(48)
      .margin({ left: 4 })
      .accessibilityText($r('app.string.select_date'))
      .onClick(() => { this.openPicker(); });
    }
    .width('100%')
    .alignItems(VerticalAlign.Center);
  }

  /** kt:483 DatePickerDialog — 自绘 Material 日历 (MaterialCalendarDialog) 承载 */
  private openPicker(): void {
    if (this.calendarController) {
      this.calendarController.close();
    }
    // builder 必须直接是 @CustomDialog 组件调用: ets-loader 只在这种写法下把它改写成函数, 每次 open() 才求值入参。
    // 写成 this.CalendarBuilder() 会在构造控制器时当场执行 Builder 并得到 undefined,
    // JsOpenDialog 见 builder 为空直接返回 — 点日期字段毫无反应 (AGC 1.1.0)
    this.calendarController = new CustomDialogController({
      builder: MaterialCalendarDialog({
        value: this.value,
        isDark: this.isDark,
        // kt:487-494 确认写回 yyyy-MM-dd — 沿用系统弹窗 onAccept 语义 (DatePickerResult.month 0-based)
        onConfirm: (result: DatePickerResult) => {
          const now = new Date();
          // ?? 而非 ||: month=0(一月)/day 边界值不得被 falsy 吞掉
          const y = result.year ?? now.getFullYear();
          const m = (result.month ?? now.getMonth()) + 1; // month 0-based
          const d = result.day ?? now.getDate();
          this.value = `${y}-${pad2(m)}-${pad2(d)}`;
          if (this.onValueChange) this.onValueChange(this.value);
          this.closeCalendar();
        },
        onDismiss: () => { this.closeCalendar(); }
      }),
      customStyle: true,
      alignment: DialogAlignment.Center,
      autoCancel: true
    });
    this.calendarController.open();
  }

  private closeCalendar(): void {
    if (this.calendarController) {
      this.calendarController.close();
      this.calendarController = null;
    }
  }
}

@Component
export struct TimePickerField {
  @Prop value: string = '';
  @Prop label: string = '';
  @Prop isDark: boolean = false;
  /** Android DateTimePickers.kt:536 compact — TimeSlotEditor 行内上标签+下时间形态 */
  @Prop compact: boolean = false;
  onValueChange?: (value: string) => void;
  /** compact 字段实测宽度(vp) — 对齐 Android BoxWithConstraints maxWidth */
  @State private fieldWidth: number = 200;
  /** 非 compact 点击态 — 浮动标签浮起条件之一 (kt TextField 聚焦语义) */
  @State private focused: boolean = false;
  /** 时间弹窗控制器 (DatePickerField.calendarController 同款) */
  private timeController: CustomDialogController | null = null;

  /** kt TextField 浮动标签: 聚焦或有值时浮起 */
  private floated(): boolean {
    return this.focused || this.value !== '';
  }

  /** kt:565/574 Text(label) 直接渲染传入串 — label="" 是真空标签 (ScheduleDisplayGroups
   * 晚间时间字段), 与 DatePickerField 的 cmp_date_label 回退不同, 此处原样透传。 */
  private resolvedLabel(): string {
    return this.label;
  }

  /** Android: maxWidth < 68dp → 水平内边距 2, 否则 4 */
  private compactHorizontalPadding(): number {
    return this.fieldWidth < 68 ? 2 : 4;
  }

  /** Android: bodyMedium 实测宽 + 2×padding 超出可用宽 → 降 bodySmall */
  private compactValueFontSize(): number {
    if (this.value.length === 0) {
      return 14;
    }
    const measured: SizeOptions = this.getUIContext().getMeasureUtils().measureTextSize({
      textContent: this.value,
      fontSize: 14
    });
    const width: number = px2vp(Number(measured.width));
    const pad: number = this.compactHorizontalPadding();
    return width + pad * 2 > this.fieldWidth ? 12 : 14;
  }

  build() {
    if (this.compact) {
      // Android compact: Column heightIn(min56) + Highest + fieldShape + padding(h4,v8)
      // + spacedBy2 居中, label labelSmall11, value bodyMedium14(宽度不足降 bodySmall12)
      Column({ space: 2 }) {
        Text(this.resolvedLabel())
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .maxLines(1);
        Text(this.value)
          .fontSize(this.compactValueFontSize())
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(1);
      }
      .width('100%')
      .constraintSize({ minHeight: 56 })
      .alignItems(HorizontalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .padding({
        left: this.compactHorizontalPadding(),
        right: this.compactHorizontalPadding(),
        top: 8,
        bottom: 8
      })
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .borderRadius(SleepyShapes.medium)
      .onAreaChange((_o: Area, n: Area) => {
        this.fieldWidth = Number(n.width);
      })
      .onClick(() => { this.openPicker(); });
    } else {
      // kt:571-580 非 compact: TextField(enabled=false, label, fieldColors)
      // — 浮动标签在容器内 (聚焦或有值浮起), 整块点击弹选择器 (kt Box clickable)。
      // disabled 与正常同色 (fieldColors disabledLabel=onSurfaceVariant,
      // disabledText=onSurface, disabledContainer=Highest)。
      Column() {
        if (this.floated()) {
          Text(this.resolvedLabel())
            .fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');
        }
        Text(this.value !== '' ? this.value : this.resolvedLabel())
          .fontSize(16)
          .fontColor(this.value !== '' ? colors(this.isDark).onSurface : colors(this.isDark).onSurfaceVariant)
          .width('100%')
          .maxLines(1)
          .padding({ top: this.floated() ? 0 : 8, bottom: this.floated() ? 0 : 8 });
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
      .constraintSize({ minHeight: 56 })
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .borderRadius(SleepyShapes.medium)
      .onClick(() => {
        this.focused = true;
        this.openPicker();
      });
    }
  }

  /** kt:585 AlertDialog + TimePicker — 自绘 Material 表盘 (MaterialTimePickerDialog) 承载 */
  private openPicker(): void {
    if (this.timeController) {
      this.timeController.close();
    }
    // 同 DatePickerField.openPicker: builder 必须直接是 @CustomDialog 组件调用, 入参在每次 open() 时现取
    this.timeController = new CustomDialogController({
      builder: MaterialTimePickerDialog({
        // kt:536-538 substringBefore/After(":").toIntOrNull() ?: 8/0, is24Hour=true
        initialHour: tpFieldInitialHour(this.value),
        initialMinute: tpFieldInitialMinute(this.value),
        isDark: this.isDark,
        // kt:587-590 确认 pad2 后 onValueChange
        onConfirm: (hour: number, minute: number) => {
          this.value = `${tpPad2(hour)}:${tpPad2(minute)}`;
          if (this.onValueChange) this.onValueChange(this.value);
          this.closeTimePicker();
        },
        onDismiss: () => { this.closeTimePicker(); }
      }),
      customStyle: true,
      alignment: DialogAlignment.Center,
      autoCancel: true
    });
    this.timeController.open();
  }

  private closeTimePicker(): void {
    if (this.timeController) {
      this.timeController.close();
      this.timeController = null;
    }
  }
}

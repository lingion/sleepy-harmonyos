/**
 * SleepyFilledTextField — Material TextField(filled) 等价共享字段。
 *
 * 对齐 Android AddCourseScreen.kt:757-766 / SingleOccurrenceCourseForm.kt:140-148
 * 的 TextField(label=..., singleLine, shape=fieldShape, colors=fieldColors):
 *   - 容器 min56 + surfaceContainerHighest + fieldShape(medium12), 无描线
 *     (Theme.kt:426-431 fieldColors 透明 indicator, disabled 与正常同色)
 *   - 浮动标签: 聚焦或有值时浮起 (M3 WithLabelVerticalPadding=8,
 *     标签 12sp, 值 16sp, 水平内边距 16)
 *   - multiline: minLines=2 (SingleOccurrenceField note)
 *
 * 与 CopyNameDialog/DatePickerField 的字段内浮动标签同口径; 供 AddCoursePage
 * 基础信息卡与单次课紧凑表单共用, 替代旧「裸 TextInput + placeholder」形态。
 */
import { colors, SleepyShapes } from '../theme/Theme';

@Component
export struct SleepyFilledTextField {
  @Prop value: string = '';
  @Prop label: ResourceStr = '';
  @Prop isDark: boolean = false;
  /** 多行 (note): Android minLines=2, 单行字段 singleLine=true */
  @Prop multiline: boolean = false;
  /** 数字键盘 (NumberField keyboardType=Number) */
  @Prop numeric: boolean = false;
  /** 保存中禁用 — Android enabled=!saving, 视觉与正常态同色 (fieldColors disabled 同色) */
  @Prop fieldEnabled: boolean = true;
  /** 错误态 — Android TextField(isError=true): 浮动标签 error 色, 容器不变 (M3 filled error 容器仍 surfaceContainerHighest, 指示线透明) */
  @Prop isError: boolean = false;
  /** 辅助文案槽 — Android supportingText: 字段下方 12sp, h16 top4; isError 时 error 色 */
  @Prop supportingText: ResourceStr = '';
  /** 焦点控制器 id — Android focusRequester(nameFocus) 等价 (改名按钮回焦) */
  @Prop fieldId: string = '';
  /** 聚焦驱动浮动标签 */
  @State private focused: boolean = false;
  onValueChange?: (value: string) => void;

  private floated(): boolean {
    return this.focused || this.value !== '';
  }

  build() {
    Column() {
      this.FieldBox()
      // supportingText — Android TextField supportingText 槽: h16 top4, 12sp,
      // isError → error 色, 否则 onSurfaceVariant (M3 TextFieldImpl SupportingText)
      if (this.supportingText !== '') {
        Text(this.supportingText)
          .fontSize(12)
          .fontColor(this.isError ? colors(this.isDark).error : colors(this.isDark).onSurfaceVariant)
          .width('100%')
          .padding({ left: 16, right: 16, top: 4 });
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  FieldBox() {
    Column() {
      if (this.floated()) {
        Text(this.label)
          .fontSize(12)
          .fontColor(this.isError
            ? colors(this.isDark).error
            : (this.focused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant))
          .width('100%');
      }
      // TextInput 只有一行, 备注要能换行和看到全文 (Android minLines=2 maxLines=4)
      if (this.multiline) {
        TextArea({ text: this.value, placeholder: this.floated() ? '' : this.label })
          .id(this.fieldId)
          .fontSize(16)
          .fontColor(colors(this.isDark).onSurface)
          .placeholderColor(colors(this.isDark).onSurfaceVariant)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0, top: this.floated() ? 0 : 8, bottom: this.floated() ? 0 : 8 })
          .width('100%')
          .constraintSize({ minHeight: 40 })
          .maxLines(4)
          .enabled(this.fieldEnabled)
          .onEditChange((isEditing: boolean) => { this.focused = isEditing; })
          .onChange((v: string) => {
            // 代码回填文本时组件也可能回调, 内容没变不算用户输入
            if (v === this.value) return;
            this.value = v;
            if (this.onValueChange) this.onValueChange(v);
          });
      } else {
        TextInput({ text: this.value, placeholder: this.floated() ? '' : this.label })
          .id(this.fieldId)
          .fontSize(16)
          .type(this.numeric ? InputType.Number : InputType.Normal)
          .fontColor(colors(this.isDark).onSurface)
          .placeholderColor(colors(this.isDark).onSurfaceVariant)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0, top: this.floated() ? 0 : 8, bottom: this.floated() ? 0 : 8 })
          .width('100%')
          .enabled(this.fieldEnabled)
          .onEditChange((isEditing: boolean) => { this.focused = isEditing; })
          .onChange((v: string) => {
            // 代码回填文本时组件也可能回调, 内容没变不算用户输入
            if (v === this.value) return;
            this.value = v;
            if (this.onValueChange) this.onValueChange(v);
          });
      }
    }
    .width('100%')
    .constraintSize({ minHeight: this.multiline ? 72 : 56 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .borderRadius(SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest);
  }
}

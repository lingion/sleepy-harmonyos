/**
 * CopyNameDialog — 复制的命名对话框
 * 对齐 Android ui/component/CopyNameDialog.kt
 *
 * Android 版带 tagPrefix 参数(给自动化测试打标记), HarmonyOS 版不需要 tag;
 * 字段与校验行为照抄:
 *   - title       对话框标题
 *   - name        当前名称(名称变化经 onNameChange 回传)
 *   - nameLabel   输入框标签
 *   - nameTaken   名称是否已被课表/作息表占用
 *   - 名称为空 → 「确定」禁用
 *   - 名称已被占用 → 输入框标红 + 提示「该名称已被其他课表或作息表使用」,「确定」禁用
 *   - 点遮罩 / 「取消」→ onDismiss
 */
import { colors } from '../theme/Theme';

@Component
export struct CopyNameDialog {
  /** 对话框标题 */
  @Prop title: string = '';
  /** 当前名称 */
  @Prop name: string = '';
  /** 输入框标签(传空回退到默认文案) */
  @Prop nameLabel: string = '';
  /** 名称是否已被占用(课表 ∪ 作息表 全域互斥) */
  @Prop nameTaken: boolean = false;
  /** 深色模式 */
  @Prop isDark: boolean = false;
  /** 名称变化回调 */
  onNameChange?: (name: string) => void;
  /** 确认回调 */
  onConfirm?: () => void;
  /** 关闭回调 */
  onDismiss?: () => void;

  /** 输入框标签解析: 调用方传空时回退到默认资源文案。 */
  private resolvedNameLabel(): string | Resource {
    if (this.nameLabel === '') {
      return $r('app.string.period_table_name_label');
    }
    return this.nameLabel;
  }

  private changeName(value: string): void {
    if (this.onNameChange) {
      this.onNameChange(value);
    }
  }

  private confirm(): void {
    if (this.onConfirm) {
      this.onConfirm();
    }
  }

  private dismiss(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  /** 确认按钮可用条件 — 照抄 Android confirmEnabled */
  private canConfirm(): boolean {
    return this.name.trim() !== '' && !this.nameTaken;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩 — 点击空白等同「取消」
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick(() => { this.dismiss(); });

      // 对话框主体
      Column() {
        Text(this.title)
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 24, left: 24, right: 24 });

        Column() {
          Text(this.resolvedNameLabel())
            .fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%')
            .margin({ bottom: 6 });

          TextInput({ text: this.name, placeholder: this.resolvedNameLabel() })
            .fontSize(15)
            .fontColor(colors(this.isDark).onSurface)
            .placeholderColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor(colors(this.isDark).surfaceContainerLowest)
            .borderRadius(14)
            .border({
              width: 1,
              color: this.nameTaken ? colors(this.isDark).error : colors(this.isDark).outlineVariant
            })
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .width('100%')
            .onChange((value: string) => { this.changeName(value); });

          if (this.nameTaken) {
            Text($r('app.string.period_table_name_taken'))
              .fontSize(12)
              .fontColor(colors(this.isDark).error)
              .width('100%')
              .margin({ top: 6 });
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 14, left: 24, right: 24 });

        Row({ space: 12 }) {
          Button($r('app.string.cancel'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.dismiss(); });

          Button($r('app.string.ok'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(this.canConfirm()
              ? colors(this.isDark).primary
              : colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .enabled(this.canConfirm())
            .onClick(() => { this.confirm(); });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }
}

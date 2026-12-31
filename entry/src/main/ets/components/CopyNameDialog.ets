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
 *
 * 壳双分支 (kt:36-74): glass = GlassAlertDialog 原生几何 (宽max320/r34/h30v22-4/
 * 标题17/21SemiBold/正文14/20/scrim0.2|0.48), actions 放壳底部 confirm 槽;
 * classic = Material 28/84%/24 padding/headlineSmall24, actions 放 text 尾 spacedBy20。
 * growWithContent = true (kt:46)。
 */
import { colors, SleepyShapes } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogContentPadding, dialogShellBackground, dialogShellBlur,
  dialogBlurOptions
} from './GlassDialogShell';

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
  /** 外部处理中时禁用确认 */
  @Prop confirmEnabled: boolean = true;
  /** 深色模式 */
  @Prop isDark: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** 输入框是否聚焦 — 驱动 Material 浮动标签 */
  @State focused: boolean = false;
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
    return this.confirmEnabled && this.name.trim() !== '' && !this.nameTaken;
  }

  /** 标签是否浮起(聚焦或已有内容), 对齐 Material TextField 浮动标签 */
  private floated(): boolean {
    return this.focused || this.name !== '';
  }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  @Builder
  Actions() {
    // kt:38-47 DialogActionButtons(ok/cancel, confirmEnabled=canConfirm, growWithContent=true)
    DialogActionButtons({
      confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
      onConfirm: (): void => { this.confirm(); },
      dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
      onDismiss: (): void => { this.dismiss(); },
      confirmEnabled: this.canConfirm(),
      dismissEnabled: this.confirmEnabled,
      growWithContent: true,
      isDark: this.isDark
    })
      .width('100%');
  }

  @Builder
  NameField() {
    // 填充式输入框 = Android TextField + fieldColors (CopyNameDialog.kt:60-75):
    // 浮动标签在字段内 (聚焦/有值浮起, labelSmall12; isError=nameTaken → 标签 error),
    // 容器 surfaceContainerHighest 无描边, 形状 fieldShape = shapes.medium 12,
    // minHeight 56 / 水平 padding 16 (TextFieldDefaults.MinHeight/TextFieldPadding)。
    Column() {
      if (this.floated()) {
        Text(this.resolvedNameLabel())
          .fontSize(12)
          .fontColor(this.nameTaken
            ? colors(this.isDark).error
            : (this.focused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant))
          .width('100%');
      }
      TextInput({ text: this.name, placeholder: this.floated() ? '' : this.resolvedNameLabel() })
        .fontSize(16)
        .fontColor(colors(this.isDark).onSurface)
        .placeholderColor(colors(this.isDark).onSurfaceVariant)
        .backgroundColor(Color.Transparent)
        .padding({ left: 0, right: 0, top: this.floated() ? 0 : 8, bottom: this.floated() ? 0 : 8 })
        .width('100%')
        .onEditChanged((isEditing: boolean) => { this.focused = isEditing; })
        .onChange((value: string) => { this.changeName(value); });
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .borderRadius(SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest);

    // supportingText — 字段下方 12sp error 文案 (kt:68-70, TextField supportingText 槽)
    if (this.nameTaken) {
      Text($r('app.string.period_table_name_taken'))
        .fontSize(12)
        .fontColor(colors(this.isDark).error)
        .width('100%')
        .padding({ left: 16, right: 16, top: 4 });
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩 — 点击空白等同「取消」
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => { this.dismiss(); });

      if (this.glass()) {
        // glass 壳: NativeGlassAlertContent 几何, actions 在 confirm 槽 (kt:52)
        Column() {
          Column() {
            Text(this.title)
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
            Column() {
              this.NameField();
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: dialogTitleGap(true) });
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          this.Actions();
        }
        .width('100%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .borderRadius(dialogShellRadius(true))
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        // Material 壳 (既有几何): 标题 headlineSmall24 padding24, actions 在 text 尾 spacedBy20
        Column() {
          Text(this.title)
            .fontSize(dialogTitleFontSize(false))
            .lineHeight(dialogTitleLineHeight(false))
            .fontWeight(dialogTitleWeight(false))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ top: 24, left: 24, right: 24 });

          Column() {
            this.NameField();
            Column() {
              this.Actions();
            }
            .width('100%')
            .margin({ top: 20 });
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ top: 14, left: 24, right: 24, bottom: 24 });
        }
        .width(dialogShellWidth(false))
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .borderRadius(SleepyShapes.extraLarge)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#20000000' })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%');
  }
}

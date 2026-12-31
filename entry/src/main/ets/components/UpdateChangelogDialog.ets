/**
 * UpdateChangelogDialog — 检查更新失败弹窗
 * 对齐 Android ui/screen/mine/UpdateChangelogDialog.kt 的 Failed 状态
 *
 * 鸿蒙经应用市场分发: 有新版本时直接打开市场的更新弹窗, 没有应用内下载、安装
 * 和更新日志展示。本组件只在查询失败时出现, 提供「取消」与「重试」。
 */
import { colors, SleepyTypography, SleepyShapes } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import {
  dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleGap, dialogBodyFontSize, dialogBodyLineHeight,
  dialogShellBackground, dialogShellBlur,
  dialogBlurOptions
} from './GlassDialogShell';

// ─── 更新状态 ─────────────────────────────────────────────────

export enum UpdateDialogPhase {
  /** 无事发生 — 不渲染 */
  IDLE = 0,
  /** 正在检查更新 — 不渲染 */
  CHECKING = 1,
  /** 查询失败 — 渲染 + 错误文案 + 「重试」 */
  FAILED = 2
}

// ─── 组件 ─────────────────────────────────────────────────────

@Component
export struct UpdateChangelogDialog {
  /** 当前状态 — 只有失败状态画出弹窗 */
  @Prop phase: UpdateDialogPhase = UpdateDialogPhase.IDLE;
  /** 失败原因 */
  @Prop failMessage: string = '';
  /** 深色模式 */
  @Prop isDark: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  /** 关闭(Android onDismiss) */
  onDismiss?: () => void;
  /** 「重试」— 对齐 Android onRetry */
  onRetry?: () => void;

  private dismiss(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  private retry(): void {
    if (this.onRetry) {
      this.onRetry();
    }
  }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  /** 按钮组 — kt confirmButton 槽: glass 用 DialogActionButtons, classic 用等宽双钮 */
  @Builder
  ActionsBlock() {
    if (this.glass()) {
      DialogActionButtons({
        confirmText: getContext(this).resourceManager.getStringSync($r('app.string.update_retry')),
        onConfirm: (): void => { this.retry(); },
        dismissText: getContext(this).resourceManager.getStringSync($r('app.string.update_cancel')),
        onDismiss: (): void => { this.dismiss(); },
        isDark: this.isDark
      })
        .width('100%');
    } else {
      Row({ space: 8 }) {
        Button($r('app.string.update_cancel'))
          .constraintSize({ minHeight: 40 })
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(SleepyShapes.large)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .layoutWeight(1)
          .onClick(() => { this.dismiss(); });
        Button($r('app.string.update_retry'))
          .constraintSize({ minHeight: 40 })
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onPrimary)
          .backgroundColor(colors(this.isDark).primary)
          .borderRadius(SleepyShapes.large)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .layoutWeight(1)
          .onClick(() => { this.retry(); });
      }
      .width('100%');
    }
  }

  @Builder
  BodyContent() {
    Text(this.failMessage)
      .fontSize(14)
      .fontColor(colors(this.isDark).error)
      .width('100%')
      .margin({ bottom: 8 });
  }

  build() {
    if (this.phase === UpdateDialogPhase.FAILED) {
      Stack({ alignContent: Alignment.Center }) {
        // 遮罩 — 点击等同关闭; glass Black@0.2|0.48 / classic M3 scrim 0.6
        Column()
          .width('100%').height('100%')
          .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
          .onClick(() => { this.dismiss(); });

        if (this.glass()) {
          // glass 壳 — NativeGlassAlertContent: h30 top22 bottom4, 标题显式 titleLarge22/28 Bold
          // (kt:95 caller ProvideTextStyle 覆盖), 标题→正文 Spacer7, actions 在 confirm 槽 (kt:135)
          Column() {
            Column() {
              Column() {
                // ── 标题 ──
                Text($r('app.string.about_update'))
                  .fontSize(SleepyTypography.titleLarge.fontSize)
                  .lineHeight(SleepyTypography.titleLarge.lineHeight)
                  .fontWeight(FontWeight.Normal)
                  .fontColor(colors(this.isDark).onSurface)
                  .width('100%');
                // ── 正文 ──
                Scroll() {
                  Column() {
                    this.BodyContent();
                  }
                  .width('100%');
                }
                .align(Alignment.TopStart)
                .width('100%')
                .constraintSize({ maxHeight: 320 })
                .scrollBar(BarState.Off)
                .margin({ top: dialogTitleGap(true) });
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 30, right: 30, top: 22, bottom: 4 });
              this.ActionsBlock();
            }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
            // 面板自己接住点击, 否则点正文会落到遮罩上直接关掉弹窗
            .onClick((): void => {});
          }
          .width('100%')
          .padding({ left: 24, right: 24 })
          .onClick(() => { this.dismiss(); });
        } else {
          Column() {
            // ── 标题 ──
            Text($r('app.string.about_update'))
              // kt:95 titleLarge 22/28 常规
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .lineHeight(SleepyTypography.titleLarge.lineHeight)
              .fontWeight(FontWeight.Normal)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .padding({ top: 24, left: 24, right: 24 });

            // ── 正文 ──
            Scroll() {
              Column() {
                this.BodyContent();
              }
              .width('100%')
              .padding({ top: 14, left: 24, right: 24 });
            }
            .align(Alignment.TopStart)
            .width('100%')
            .constraintSize({ maxHeight: 320 })
            .scrollBar(BarState.Off);

            // ── 按钮 ── (kt:135 confirmButton 槽: classic = 等宽 Row 双钮 / tonal 单钮)
            Column() {
              this.ActionsBlock();
            }
            .width('100%')
            .padding({ left: 24, right: 24, top: 20, bottom: 24 });
          }
          .width('84%')
          .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
          .borderRadius(28)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .onClick((): void => {});
        }
      }
      .width('100%').height('100%');
    }
  }
}

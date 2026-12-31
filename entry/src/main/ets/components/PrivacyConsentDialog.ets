/**
 * PrivacyConsentDialog — 首次启动隐私政策同意弹窗 (AGC 审核 1.1.0 / 《审核指南》7.5)
 *
 * - 模态: 遮罩点击不关闭, 只能「同意」或「不同意并退出」。
 * - 「隐私政策」链接用系统浏览器打开 PRIVACY_POLICY_URL, 同意前即可查看。
 * - 外壳与 UpdateChangelogDialog 同款 (glass / classic 两态)。
 */
import { colors, SleepyTypography } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import {
  dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleGap, dialogBodyFontSize, dialogBodyLineHeight,
  dialogShellBackground, dialogShellBlur,
  dialogBlurOptions
} from './GlassDialogShell';

@Component
export struct PrivacyConsentDialog {
  @Prop isDark: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  onAgree?: () => void;
  onDecline?: () => void;
  onOpenPolicy?: () => void;

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  private str(res: Resource): string {
    return getContext(this).resourceManager.getStringSync(res);
  }

  @Builder
  BodyContent() {
    Column({ space: 12 }) {
      Text($r('app.string.privacy_consent_body'))
        .fontSize(dialogBodyFontSize(this.glass()))
        .lineHeight(dialogBodyLineHeight(this.glass()))
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%');
      Text($r('app.string.privacy_consent_link'))
        .fontSize(dialogBodyFontSize(this.glass()))
        .lineHeight(dialogBodyLineHeight(this.glass()))
        .fontColor(colors(this.isDark).primary)
        .decoration({ type: TextDecorationType.Underline })
        .onClick(() => { if (this.onOpenPolicy) { this.onOpenPolicy(); } });
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  ActionsBlock() {
    Column() {
      DialogActionButtons({
        confirmText: this.str($r('app.string.privacy_consent_agree')),
        onConfirm: (): void => { if (this.onAgree) { this.onAgree(); } },
        dismissText: this.str($r('app.string.privacy_consent_decline')),
        onDismiss: (): void => { if (this.onDecline) { this.onDecline(); } },
        isDark: this.isDark,
        growWithContent: true
      })
        .width('100%');
    }
    .width('100%')
    .padding(this.glass() ? { left: 16, right: 16, top: 12, bottom: 16 } : { top: 20 });
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩 — 吞掉点击, 不关闭 (必须明确同意或拒绝)
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => {});
      if (this.glass()) {
        Column() {
          Column() {
            Text($r('app.string.privacy_consent_title'))
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .lineHeight(SleepyTypography.titleLarge.lineHeight)
              .fontWeight(FontWeight.Normal)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
            Scroll() {
              this.BodyContent();
            }
            .align(Alignment.TopStart)
            .width('100%')
            .constraintSize({ maxHeight: 360 })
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
        .margin({ left: 24, right: 24 });
      } else {
        Column() {
          Text($r('app.string.privacy_consent_title'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontWeight(FontWeight.Normal)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%');
          Scroll() {
            this.BodyContent();
          }
          .align(Alignment.TopStart)
          .width('100%')
          .constraintSize({ maxHeight: 360 })
          .scrollBar(BarState.Off)
          .margin({ top: 16 });
          this.ActionsBlock();
        }
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .padding({ left: 24, right: 24, top: 20, bottom: 24 })
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh);
      }
    }
    .width('100%').height('100%');
  }
}

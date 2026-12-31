/**
 * AboutPage — 关于
 * 完整翻译 AboutScreen.kt (367L)
 * 保留: App 名 + 版本 + 版本信息卡 + 作者卡 + 源码卡 + 许可卡
 *
 * 「获取更新」区: 鸿蒙版由应用市场分发, 查询与安装都走应用市场的更新接口。
 *   - 有新版本 → 打开应用市场的更新弹窗
 *   - 已是最新 → toast「当前已是最新版本 vX」
 *   - 查询失败 → 弹 UpdateChangelogDialog(FAILED), 失败文案 + 「重试」再查
 */
import { PRIVACY_POLICY_URL } from '../utils/PrivacyConsent';
import { router, promptAction, display } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { pasteboard, deviceInfo, BusinessError } from '@kit.BasicServicesKit';
import { i18n } from '@kit.LocalizationKit';
import { AppPrefs, isUpdateCheckEnabled, setUpdateCheckEnabled } from '../utils/AppPrefs';
import { clearUpdateCache, dismissUpdateNotice, checkStoreUpdate, showStoreUpdate } from '../utils/UpdateNotifier';
import { getVersionName, getVersionCode } from '../utils/VersionUtils';
import { SleepyThemeContext, SleepyTypography, SleepyShapes, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { UpdateChangelogDialog, UpdateDialogPhase } from '../components/UpdateChangelogDialog';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { DebugGate, DebugUnlockResult, UnlockTapCounter } from '../console/DebugGate';
import { SettingsLayout, SettingsGroupedList, SettingsGroupedContent } from '../components/SettingsLayout';
import { GlasmioIsolatedIconButton } from '../components/SettingsCards';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import {
  dialogShellScrim, dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellBackground, dialogShellBlur,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap, dialogContentPadding,
  dialogActionsPadding,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import { DialogActionButtons } from '../components/DialogActionButtons';

/**
 * AboutInfoCard — Android AboutScreen.kt:629-656 InfoCard 双分支:
 *   Glasmio → Column(fillMaxWidth){ SettingsGroupedList{ SettingsGroupedContent(h20 v16){content} } }
 *   Material → Column large16 + surfaceContainer + padding20
 * ArkTS @Builder 参数收含 this 的 lambda 受限, 用 @Component + @BuilderParam 尾随闭包。
 */
@Component
struct AboutInfoCard {
  @BuilderParam content: () => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      Column() {
        SettingsGroupedList() {
          SettingsGroupedContent({ horizontalInset: SettingsLayout.cardInset, verticalInset: 16 }) {
            this.content()
          }
        }
      }
      .width('100%')
    } else {
      Column() {
        this.content()
      }
      .width('100%')
      .padding(SettingsLayout.cardInset)
      .borderRadius(SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer)
    }
  }
}

/** QQ 群号 — 与 Android strings.xml 的 about_qq_group_number 同源 */
const QQ_GROUP_NUMBER: string = '1063407652';

/** QQ 加群兜底页 — 对齐 Android util/QqJoin.kt 的 webFallbackUri (浏览器打开 qm.qq.com 加群页) */
const QQ_WEB_FALLBACK_PREFIX: string = 'https://qm.qq.com/cgi-bin/qm/qr?from=app&jump_from=webapi&href=';

@Entry
@Component
struct AboutPage {
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** SettingsGroupedContent @Provide true — SettingsPreferenceEntry 消费链 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;

  /** 更新状态机 — 对齐 Android sealed class UpdateUiState */
  @State updatePhase: UpdateDialogPhase = UpdateDialogPhase.IDLE;
  /** 检查失败原因 */
  @State updateFailMessage: string = '';
  /** 正在检查更新 */
  @State updateChecking: boolean = false;
  /** 自动检查更新开关 — 对齐 Android AboutScreen.updateCheckEnabled (AppPrefs update_check_enabled) */
  @State updateCheckEnabled: boolean = true;
  /** 冷启动检查到新版的提醒可见性 — UpdateNotifier 发布 (Android AboutScreen.updateNoticeVisible 同源) */
  @StorageProp('sleepy_update_notice_visible') updateNoticeVisible: boolean = false;
  /** 提醒的新版本号 — 形如 1.2.3 (不带 v 前缀) */
  @StorageProp('sleepy_update_available_version') updateAvailableVersion: string = '';
  /** 内容区滚动偏移 — 驱动 SleepySubpageScaffold 顶栏滚动变色 (对应 Android nestedScroll 接线) */
  @State scrollY: number = 0;
  /** 内容区 Scroller — 在 onDidScroll 中回填 scrollY, 对齐已迁移子页 (如 ReminderPage) 的惯例 */
  private scroller: Scroller = new Scroller();
  /** Android DebugGate.status 的 UI 投影; 进程态, 不持久化 */
  @State debugActive: boolean = false;
  /** Android showDebugUnlock */
  @State showDebugUnlock: boolean = false;
  /** DebugUnlockDialog 输入 */
  @State debugPassphrase: string = '';
  /** DebugUnlockDialog 错误文案; null 表示无错误 (Android error: Int? 的投影) */
  @State debugError: Resource | null = null;
  /** 解锁确认中 */
  @State debugBusy: boolean = false;

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.updateCheckEnabled = isUpdateCheckEnabled(getContext(this));
    // Android AboutScreen 经 DebugGate.status collectAsState 投影进程态; 重进本页需回填
    this.debugActive = DebugGate.isReleaseUnlocked;
  }

  private openLink(url: string): void {
    this.tryOpenUri(url).then((opened: boolean): void => {
      if (!opened) {
        promptAction.showToast({
          message: getContext(this).resourceManager.getStringSync($r('app.string.open_link_failed'))
        });
      }
    });
  }

  /** 尝试用系统浏览器/对应应用打开 URI, 失败返回 false — 供反馈与 QQ 链路做真实降级 */
  private async tryOpenUri(uri: string): Promise<boolean> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.default'],
      uri: uri
    };
    try {
      await ctx.startAbility(want);
      return true;
    } catch (e) {
      const err = e as BusinessError;
      console.info(`[AboutPage] tryOpenUri failed: code=${err.code} uri=${uri}`);
      return false;
    }
  }

  // ── 反馈 (Android util/FeedbackComposer.kt) ─────────────────

  /** Markdown 特殊字符转义 — 对齐 FeedbackComposer.escapeMd (仅转义 * _ ` [ ] ( )) */
  private escapeMd(s: string): string {
    let out: string = '';
    for (let i = 0; i < s.length; i++) {
      const c: string = s.charAt(i);
      if (c === '*' || c === '_' || c === '`' || c === '[' || c === ']' || c === '(' || c === ')') {
        out += '\\';
      }
      out += c;
    }
    return out;
  }

  /**
   * 诊断信息块 — 对齐 FeedbackComposer.formatDiagnostic。
   * 平台差异: Android 采集 Android 版本/分辨率(dp)/locale/Debug 标记;
   * 鸿蒙端采集 osFullName / brand+productModel / 分辨率(px) / 系统语言,
   * 无 Debug/Release 标记可读, 省略 Android 的 Build 行。
   */
  private async formatDiagnostic(): Promise<string> {
    const disp = display.getDefaultDisplaySync();
    let locale: string = '';
    try {
      locale = i18n.System.getSystemLanguage();
    } catch (e) {
      locale = '';
    }
    const osName: string = deviceInfo.osFullName !== ''
      ? deviceInfo.osFullName
      : `HarmonyOS API ${deviceInfo.sdkApiVersion}`;
    return '---\n' +
      `**Version:** ${this.escapeMd(getVersionName())}\n` +
      `**VersionCode:** ${getVersionCode()}\n` +
      `**System:** ${this.escapeMd(osName)}\n` +
      `**Device:** ${this.escapeMd(deviceInfo.brand)} ${this.escapeMd(deviceInfo.productModel)}\n` +
      `**Resolution:** ${this.escapeMd(`${disp.width}x${disp.height}`)}\n` +
      `**Locale:** ${this.escapeMd(locale)}`;
  }

  /** GitHub 新 Issue URL — 对齐 FeedbackComposer.githubIssueUrl (参数顺序 template → title → body) */
  private githubIssueUrl(title: string, body: string, diag: string, template: string): string {
    const params: string[] = [];
    if (template !== '') {
      params.push(`template=${encodeURIComponent(template)}`);
    }
    params.push(`title=${encodeURIComponent(title)}`);
    params.push(`body=${encodeURIComponent(`${body}\n\n${diag}`)}`);
    return `https://github.com/lingion/sleepy/issues/new?${params.join('&')}`;
  }

  /** mailto 链接 — 对齐 FeedbackComposer.mailtoUri (收件 lingion@hrbeu.edu.cn) */
  private mailtoUri(subject: string, body: string, diag: string): string {
    return `mailto:lingion@hrbeu.edu.cn?subject=${encodeURIComponent(subject)}&body=${encodeURIComponent(`${body}\n\n${diag}`)}`;
  }

  /** GitHub Issue 反馈入口 — 对齐 AboutScreen.openGitHubFeedback */
  private async openGitHubFeedback(): Promise<void> {
    const diag = await this.formatDiagnostic();
    const url = this.githubIssueUrl('[Sleepy] ', getContext(this).resourceManager.getStringSync($r('app.string.pg_feedback_issue_body')), diag, 'bug_report.yml');
    this.openLink(url);
  }

  /** 邮件反馈入口 — 对齐 AboutScreen.openEmailFeedback (无邮件应用时 toast 提示) */
  private async openEmailFeedback(): Promise<void> {
    const diag = await this.formatDiagnostic();
    const uri = this.mailtoUri(getContext(this).resourceManager.getStringSync($r('app.string.about_feedback_email_subject')), getContext(this).resourceManager.getStringSync($r('app.string.about_feedback_email_body')), diag);
    const ok = await this.tryOpenUri(uri);
    if (!ok) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.about_feedback_no_mail_app')) });
    }
  }

  /**
   * QQ 群入口 — 对齐 AboutScreen.joinQqGroup: 复制群号 + 拉起降级链。
   * 平台差异: Android 链为 mqqapi 群资料卡 → 官方加群组件(缺 key 跳过) → TIM → QQ → 浏览器加群页;
   * 鸿蒙端无公开的「检测第三方应用是否安装」API, TIM/QQ 直拉分支不可用;
   * mqqapi scheme 能否解析取决于设备端 QQ 是否注册该 scheme, 失败即回退浏览器加群页。
   */
  private async joinQqGroup(): Promise<void> {
    // 1. 复制群号 — 对齐 Android: 无论拉起成败都先复制
    let copied: boolean = false;
    try {
      const data: pasteboard.PasteData = pasteboard.createPlainTextData(QQ_GROUP_NUMBER);
      await pasteboard.getSystemPasteboard().setData(data);
      copied = true;
    } catch (e) {
      console.error(`[AboutPage] copy qq group failed: ${e instanceof Error ? e.message : String(e)}`);
    }
    // 2. 拉起降级链: mqqapi 群资料卡主形态 → 备选形态 → 浏览器加群页
    let launched: boolean = false;
    launched = await this.tryOpenUri(`mqqapi://card/show_pslcard?src_type=internal&version=1&card_type=group&uin=${QQ_GROUP_NUMBER}`);
    if (!launched) {
      launched = await this.tryOpenUri(`mqqapi://card/show_pslg?src_type=internal&version=1&groupuin=${QQ_GROUP_NUMBER}`);
    }
    if (!launched) {
      launched = await this.tryOpenUri(`${QQ_WEB_FALLBACK_PREFIX}${QQ_GROUP_NUMBER}`);
    }
    // 3. 结果反馈 — 对齐 Android about_qq_copied / about_qq_no_qq
    // 两条提示都写着群号已复制, 复制没成功时不能用
    if (!copied) {
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.about_qq_copy_failed').id, QQ_GROUP_NUMBER)
      });
      return;
    }
    promptAction.showToast({
      message: launched
        ? getContext(this).resourceManager.getStringSync($r('app.string.about_qq_copied'))
        : getContext(this).resourceManager.getStringSync($r('app.string.about_qq_no_qq'))
    });
  }

  // ── 更新检查 ─────────────────────────────────────────────────

  /** 「获取更新」按钮: 有新版打开应用市场更新弹窗, 已是最新给提示, 查询失败弹窗可重试 */
  private async checkUpdate(): Promise<void> {
    if (this.updateChecking) {
      return;
    }
    this.updateChecking = true;
    this.updatePhase = UpdateDialogPhase.CHECKING;
    try {
      const version = await checkStoreUpdate(getContext(this));
      this.updatePhase = UpdateDialogPhase.IDLE;
      if (version.length > 0) {
        await showStoreUpdate(getContext(this));
      } else {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.about_update_latest').id, getVersionName()) });
      }
    } catch (e) {
      console.error(`[AboutPage] checkUpdate failed: ${JSON.stringify(e)}`);
      this.updateFailMessage = getContext(this).resourceManager.getStringSync($r('app.string.about_update_store_failed'));
      this.updatePhase = UpdateDialogPhase.FAILED;
    } finally {
      this.updateChecking = false;
    }
  }

  /** Android AboutScreen.tapVersion: 60 秒内点满 7 次后弹解锁框 */
  private tapVersion(): void {
    if (UnlockTapCounter.registerTap(Date.now())) {
      this.showDebugUnlock = true;
    }
  }

  /** 关闭解锁框并清除 60 秒 arm 窗口 */
  private dismissDebugUnlock(): void {
    this.showDebugUnlock = false;
    DebugGate.clearArm();
    UnlockTapCounter.reset();
    this.debugPassphrase = '';
    this.debugBusy = false;
    this.debugError = null;
  }

  /** Android ConsoleBootstrap.unlock: 只校验口令和 arm 窗口, 不启动网络服务 */
  private unlockDebug(): void {
    if (this.debugBusy || this.debugPassphrase.length === 0) {
      return;
    }
    this.debugBusy = true;
    const result = DebugGate.unlock(this.debugPassphrase);
    this.debugBusy = false;
    if (result === DebugUnlockResult.OK) {
      this.debugActive = DebugGate.isReleaseUnlocked;
      this.dismissDebugUnlock();
      return;
    }
    if (result === DebugUnlockResult.WRONG_PASSPHRASE) {
      this.debugError = $r('app.string.debug_unlock_wrong_key');
    } else if (result === DebugUnlockResult.BACKOFF) {
      this.debugError = $r('app.string.debug_unlock_backoff');
    } else if (result === DebugUnlockResult.NOT_ARMED) {
      this.debugError = $r('app.string.debug_unlock_expired');
    } else {
      this.debugError = $r('app.string.debug_unlock_service_failed');
    }
    this.debugPassphrase = '';
  }

  /** Android ConsoleBootstrap.stop: 进程态立即失活 */
  private stopDebug(): void {
    DebugGate.stop();
    this.debugActive = DebugGate.isReleaseUnlocked;
  }

  /** 系统返回键: 先关最上层的解锁弹窗, 再关更新失败弹窗 */
  onBackPress(): boolean {
    if (this.showDebugUnlock) {
      this.dismissDebugUnlock();
      return true;
    }
    // 只有失败状态画出弹窗; 检查中没有弹窗, 照常退页
    if (this.updatePhase === UpdateDialogPhase.FAILED) {
      this.updatePhase = UpdateDialogPhase.IDLE;
      return true;
    }
    return false;
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.about_title'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.Body(); }
        })
      }
      .width('100%')
      .height('100%')

      UpdateChangelogDialog({
        phase: this.updatePhase,
        failMessage: this.updateFailMessage,
        isDark: this.isDark,
        onDismiss: () => { this.updatePhase = UpdateDialogPhase.IDLE; },
        onRetry: () => {
          this.updatePhase = UpdateDialogPhase.IDLE;
          this.checkUpdate();
        }
      });

      // 7 击版本号后的解锁弹窗 (Android AboutScreen.kt:132-136 if (showDebugUnlock) DebugUnlockDialog(...))
      this.DebugUnlockDialog();
    }
  }

  /**
   * 行尾外链按钮 — Android AboutScreen AboutExternalLinkCard/Feedback/QQ:
   * glasmioChromeEnabled → GlasmioIsolatedIconButton(tint primary, 默认盒44 icon20;
   * AboutExternalLinkCard 覆写 size48); 否则 IconButton 默认48盒 + Icon20 primary。
   */
  @Builder
  AboutTrailingButton(icon: Resource, desc: Resource, boxSize: number, onClick: () => void) {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      GlasmioIsolatedIconButton({
        icon: icon,
        contentDesc: desc,
        boxSize: boxSize,
        iconSize: 20,
        tint: colors(this.isDark).primary,
        onActivated: onClick
      })
    } else {
      Image(icon).width(48).height(48).padding(14)
        .fillColor(colors(this.isDark).primary)
        .accessibilityText(desc)
        .onClick(onClick);
    }
  }

  @Builder
  Body() {
    Scroll(this.scroller) {
      Column({ space: 12 }) {
          // ── 页内更新横幅 (Android AboutScreen.kt:256-268 UpdateBanner): 仅提醒可见时渲染,
          //    点击打开应用市场更新弹窗, 叉号按版本关闭提醒 ──
          if (this.updateNoticeVisible && this.updateAvailableVersion.length > 0) {
            Row() {
              Row() {
                Image($r('app.media.ic_new_releases'))
                  .width(20).height(20).fillColor(colors(this.isDark).primary);
                Text(getContext(this).resourceManager.getStringSync($r('app.string.about_update_available').id, 'v' + this.updateAvailableVersion))
                  .fontSize(14).fontWeight(FontWeight.Bold)
                  .fontColor(colors(this.isDark).primary)
                  .layoutWeight(1)
                  .margin({ left: 10 });
                Image($r('app.media.ic_open_in_new'))
                  .width(18).height(18).fillColor(colors(this.isDark).primary);
              }
              .layoutWeight(1)
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                showStoreUpdate(getContext(this));
              });
              Image($r('app.media.ic_close'))
                .width(20).height(20).fillColor(colors(this.isDark).primary)
                .padding(12)
                .margin({ left: 4 })
                .onClick(() => {
                  dismissUpdateNotice(getContext(this), this.updateAvailableVersion);
                });
            }
            .width('100%')
            .margin({ top: 12 })
            .borderRadius(16)
            .backgroundColor(withAlpha(colors(this.isDark).primary, 0.12))
            .padding({ left: 16, right: 4, top: 8, bottom: 8 })
            .alignItems(VerticalAlign.Center)
          }

          // ── App 名 + 版本 ──
          Column() {
            Text($r('app.string.app_name'))
              .fontSize(SleepyTypography.headlineMedium.fontSize).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Text(`v${getVersionName()}`)
              .fontSize(SettingsLayout.descriptionStyle.fontSize).lineHeight(SettingsLayout.descriptionStyle.lineHeight).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4 })
              .onClick(() => { this.tapVersion(); });
          }
    // Android AboutScreen.kt:304-340 Spacer 链 (外层 Column spacedBy 不参与, 逐段手加):
    //   无横幅: Spacer(24) + Spacer(8) = 32
    //   有横幅: Spacer(12) + Banner + Spacer(8) + Spacer(24) + Spacer(8) = 40
    //   外层 Column(space:12) 已给横幅与版本块之间垫 12, 故版本块自身只补 28。
    .width('100%').alignItems(HorizontalAlign.Center)
    .padding({ top: this.updateNoticeVisible && this.updateAvailableVersion.length > 0 ? 28 : 32, bottom: 12 });
          // ── 版本信息卡 ──
          AboutInfoCard() {
            Row() {
              Image($r('app.media.ic_new_releases')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text(getContext(this).resourceManager.getStringSync($r('app.string.about_version_detail').id, getVersionName(), getVersionCode()))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              }.margin({ left: 12 }).alignItems(HorizontalAlign.Start);
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.tapVersion(); });
          }

          if (this.debugActive) {
            Row() {
              Text($r('app.string.debug_unlock_active'))
                .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurface);
              Blank();
              Button($r('app.string.debug_unlock_stop'))
                .onClick(() => { this.stopDebug(); })
                .height(40)
                .backgroundColor(Color.Transparent)
                .fontColor(colors(this.isDark).primary);
            }
            .width('100%')
            .alignItems(VerticalAlign.Center);
          }

          // ── 获取更新卡 (Android AboutScreen §362-399) ──
          AboutInfoCard() {
            Column({ space: 12 }) {
            Row() {
              Image($r('app.media.ic_download')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text($r('app.string.about_update'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.about_update_detail'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
            }

            // Android AboutScreen.kt:386-399 SleepyGlassActionButton 非 glass 分支
            // = M3 Button(fillMaxWidth): 图标默认 24dp + Spacer(8) + labelLarge 14sp,
            //   高度 = ButtonDefaults.MinHeight 40dp (内容驱动, 不硬撑),
            //   形状 = SleepyTheme.Buttons.shape = shapes.large = 16。
            Row() {
              Image($r('app.media.ic_download')).width(24).height(24)
                .fillColor(colors(this.isDark).onPrimary).margin({ right: 8 });
              // 对齐 Android AboutScreen §394-396 的按钮文案切换
              Text(this.updateChecking ? $r('app.string.about_update_checking') : $r('app.string.about_update'))
                .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onPrimary)
                .fontWeight(FontWeight.Medium);
            }
            .width('100%').constraintSize({ minHeight: 40 })
            .justifyContent(FlexAlign.Center)
            .borderRadius(SleepyShapes.large)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .backgroundColor(colors(this.isDark).primary)
            .opacity(this.updateChecking ? 0.6 : 1.0)
            .onClick(() => {
              if (!this.updateChecking) {
                this.checkUpdate();
              }
            });
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // ── 自动检查更新开关行 (Android AboutScreen §403-433) ──
          // 关闭 = 写偏好 + clearUpdateCache(): 冷启动不再拉远端, 高亮/横幅立即消失。
          // 开启 = 只写偏好, 检查动作仍由下次冷启动 maybeCheckOnStart 执行。
          // 手动「获取更新」按钮不受本开关影响(与 Android 一致, 检查卡在上, 开关卡在下)。
          AboutInfoCard() {
            Row() {
              Column() {
                Text($r('app.string.about_update_check'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.about_update_check_detail'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
              Toggle({ type: ToggleType.Switch, isOn: this.updateCheckEnabled })
                .selectedColor(colors(this.isDark).primary)
                .onChange((isOn: boolean) => {
                  this.updateCheckEnabled = isOn;
                  setUpdateCheckEnabled(getContext(this), isOn);
                  if (!isOn) {
                    clearUpdateCache();
                  }
                });
            }.width('100%');

          };

          // ── 反馈卡 (Android AboutScreen §440-476) ──
          AboutInfoCard() {
            Row() {
              Image($r('app.media.ic_bug_report')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text($r('app.string.about_feedback'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.about_feedback_detail'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
              this.AboutTrailingButton($r('app.media.ic_open_in_new'), $r('app.string.about_feedback_github'), 44,
                (): void => { this.openGitHubFeedback(); });
              this.AboutTrailingButton($r('app.media.ic_email'), $r('app.string.about_feedback_email'), 44,
                (): void => { this.openEmailFeedback(); });
            }

          };

          // ── QQ 群入口 (Android AboutScreen §478-524): 点卡复制群号并尝试拉起 QQ ──
          AboutInfoCard() {
            Row() {
              Image($r('app.media.ic_groups')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text($r('app.string.about_qq_title'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                Text(getContext(this).resourceManager.getStringSync($r('app.string.about_qq_detail').id, QQ_GROUP_NUMBER))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
              this.AboutTrailingButton($r('app.media.ic_content_copy'), $r('app.string.about_qq_copy_action'), 44,
                (): void => { this.joinQqGroup(); });
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.joinQqGroup(); })

          }

          // ── 作者卡 ──
          AboutInfoCard() {
            Row() {
              Image($r('app.media.ic_person')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text($r('app.string.about_author'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.about_author_name'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
              this.AboutTrailingButton($r('app.media.ic_open_in_new'), $r('app.string.about_author'), 44,
                (): void => { this.openLink('https://github.com/lingion'); });
            }

          };

          // ── 源码卡 ──
          AboutInfoCard() {
            Row() {
              Image($r('app.media.ic_code')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text($r('app.string.about_source'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.about_source_url'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).primary).decoration({ type: TextDecorationType.Underline })
                  .onClick(() => { this.openLink('https://github.com/lingion/sleepy'); });
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
              this.AboutTrailingButton($r('app.media.ic_open_in_new'), $r('app.string.about_source'), 48,
                (): void => { this.openLink('https://github.com/lingion/sleepy'); });
            }

          };

          // ── 隐私政策卡 (对齐 Android AboutScreen.kt AboutPrivacyCard, 顺序: 源码 → 隐私 → 许可) ──
          AboutInfoCard() {
            Row() {
              Image($r('app.media.ic_shield')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text($r('app.string.about_privacy'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.about_privacy_url'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).primary).decoration({ type: TextDecorationType.Underline })
                  .onClick(() => { this.openLink(PRIVACY_POLICY_URL); });
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
              this.AboutTrailingButton($r('app.media.ic_open_in_new'), $r('app.string.about_privacy'), 48,
                (): void => { this.openLink(PRIVACY_POLICY_URL); });
            }

          };

          // ── 许可入口行 (Android AboutScreen.kt:685-712 AboutExternalLinks):
          //    glass → AboutExternalLinkCard(Description 图标 + primary 下划线 detail + isolated48);
          //    非 glass → InfoCard + itemStyle/bodySmall + OpenInNew 20 onSurfaceVariant ──
          if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
            AboutInfoCard() {
              Row() {
                Image($r('app.media.ic_description')).width(24).height(24).fillColor(colors(this.isDark).primary);
                Column({ space: 4 }) {
                  Text($r('app.string.about_license_title'))
                    .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                  Text($r('app.string.about_license_detail'))
                    .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).primary)
                    .decoration({ type: TextDecorationType.Underline })
                    .onClick(() => { this.openLink('https://sleepy.is-my.app/licenses/'); });
                }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
                this.AboutTrailingButton($r('app.media.ic_open_in_new'), $r('app.string.about_license_title'), 48,
                  (): void => { this.openLink('https://sleepy.is-my.app/licenses/'); });
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          } else {
            AboutInfoCard() {
              Row() {
                Column() {
                  Text($r('app.string.about_license_title'))
                    .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                  Text($r('app.string.about_license_detail'))
                    // Android AboutScreen.kt:700 非 glass 分支 spacedBy(SettingsLayout.descriptionGap)=4
                    .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4 });
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start);
                Image($r('app.media.ic_open_in_new'))
                  .width(20).height(20)
                  .fillColor(colors(this.isDark).onSurfaceVariant);
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .onClick(() => { this.openLink('https://sleepy.is-my.app/licenses/'); })
            }
          }
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 48 });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      // 远端有新版且未按版本关闭时: 内容区底色轻刷主题色 alpha 5% (Android AboutScreen.kt:245-250)。
      // 对齐说明: Android 原实现刷的是整页(含顶栏)背景; SleepySubpageScaffold 顶栏配色固定为
      // background/surfaceContainer 两态且不接受外部覆盖, 故把提醒态轻刷下沉到内容区 (平台差异已记录)。
      .backgroundColor(this.updateNoticeVisible
        ? withAlpha(colors(this.isDark).primary, 0.05)
        : colors(this.isDark).background)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
  }

  @Builder
  DebugUnlockDialog() {
    if (this.showDebugUnlock) {
      // 遮罩与面板为 Stack 兄弟层 (同 CopyNameDialog.ets:153-158 惯例):
      // 面板若嵌在带 onClick 的遮罩内, 点击标题/输入框会冒泡到遮罩而误关弹窗。
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%').height('100%')
          .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
          .onClick(() => { this.dismissDebugUnlock(); });

        Column() {
          Column({ space: 12 }) {
            Text($r('app.string.debug_unlock_title'))
              .fontSize(dialogTitleFontSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
              .lineHeight(dialogTitleLineHeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
              .fontWeight(dialogTitleWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
            Text($r('app.string.debug_unlock_description'))
              .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
            TextInput({ text: this.debugPassphrase, placeholder: $r('app.string.debug_unlock_key') })
              .type(InputType.Password)
              .borderRadius(SleepyShapes.medium)
              .width('100%')
              .backgroundColor(colors(this.isDark).surfaceContainerHighest)
              .fontColor(colors(this.isDark).onSurface)
              .placeholderColor(colors(this.isDark).onSurfaceVariant)
              .onChange((value: string) => {
                this.debugPassphrase = value;
                this.debugError = null;
              });
            if (this.debugError !== null) {
              Text(this.debugError)
                .fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).error);
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS));
          Column() {
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.debug_unlock_action').id),
              onConfirm: (): void => { this.unlockDebug(); },
              confirmEnabled: this.debugPassphrase.length > 0 && !this.debugBusy,
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
              onDismiss: (): void => { this.dismissDebugUnlock(); },
              isDark: this.isDark
            });
          }
          .width('100%')
          .padding(dialogActionsPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS));
        }
        .width(dialogShellWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
        .constraintSize({ maxWidth: dialogShellMaxWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS), maxHeight: '90%' })
        .margin({ left: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0, right: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0 })
        .borderRadius(dialogShellRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
        .backgroundColor(dialogShellBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(this.dockTheme === DOCK_THEME_LIQUID_GLASS), dialogBlurOptions(this.isDark))
        .onClick((): void => {});
      }
      .width('100%').height('100%');
    }
  }
}

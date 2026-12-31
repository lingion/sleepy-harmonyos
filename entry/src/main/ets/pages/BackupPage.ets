/**
 * BackupPage — 备份与恢复
 *
 * 对齐 Android BackupScreen.kt (516L) + WebDavBackupControls.kt (423L) @ b356e2349:
 *   - 导出完整备份到用户指定位置(picker.DocumentViewPicker + fileIo)
 *   - 从用户指定位置导入备份, 恢复前弹确认框(覆盖 / 合并两种模式)
 *   - WebDAV 配置 + 测试连接 + 上传 + 列出远端备份 + 下载恢复
 *
 * 平台差异:
 *   - 备份包为 zip (manifest.json + modules/*.json), 与 Android 互通, 见 BackupArchive.ets 与 utils/MigrationPackage.ets
 *   - Android 用 MediaStore 写公共 Downloads; 鸿蒙端用 picker 让用户自己选保存位置
 *   - WebDAV 口令用 HUKS AES-256-GCM 加密后落盘, 对应 Android 的 AndroidKeyStore AES/GCM
 *   - 本地/远端导入读入后先 BackupArchive.parse 预解析 + 100MB 上限(Android 检查在
 *     MigrationExecutor.import 内), 版本过新报 settings_migration_import_newer 本地化文案
 */
import { router, promptAction, LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import {
  AppPrefs, getSystemDarkSnapshot, getThemeKey, isDarkMode, isHighRefresh, isReminderEnabled, publishAliasPrefs,
  publishCourseColorPrefs, publishHolidayGreyPrefs, publishNavDockPref, publishViewPrefs,
  STORAGE_KEY_REMINDER_ENABLED
} from '../utils/AppPrefs';
import { publishScheduleDisplayPrefs } from '../utils/ScheduleDisplayPrefs';
import { publishPeriodHeaderPrefs } from '../utils/PeriodHeaderFormatter';
import { publishGridCardTextPrefs } from '../utils/GridCardTextSpec';
import { publishViewportPolicyPrefs } from '../utils/TimetableViewportPolicy';
import { applyHighRefreshRate } from '../utils/HighRefreshRate';
import { UndoManager } from '../model/UndoManager';
import { FILE_TOO_LARGE_MESSAGE, readBytesFromUri, writeBytesToUri } from '../parser/TransferFile';
import { SleepyThemeContext, SleepyShapes, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SettingsLayout, SettingsGroupedList, SettingsListRow } from '../components/SettingsLayout';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { BackupArchive, BackupImportMode, BackupImportReport } from './BackupArchive';
import { BackupCredentialStore, SavedWebDavSettings } from './BackupCredentialStore';
import { BackupWebDavClient, WebDavConfig, WebDavFailure, WebDavFailureKind, WebDavRemoteBackup } from './BackupWebDavClient';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import {
  DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME, publishDockThemePref
} from '../components/DockThemeSelector';
import {
  dialogShellScrim, dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellBackground, dialogShellBlur,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap, dialogBodyFontSize,
  dialogBodyLineHeight, dialogContentPadding, dialogActionsPadding,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import { DialogActionButtons } from '../components/DialogActionButtons';

const BACKUP_SUFFIX: string = '.sleepybackup';

/** 备份文件大小上限, 与 WebDAV 下载上限一致 */
const MAX_BACKUP_BYTES: number = 100 * 1024 * 1024;

/**
 * 恢复备份后把落盘的偏好重新发布到 AppStorage。
 * 安卓由偏好监听自动刷新界面, 鸿蒙的订阅者只认 AppStorage, 不重发就要重启应用才生效。
 */
function republishRestoredPrefs(context: Context): void {
  SleepyThemeContext.fromPrefs(isDarkMode(context, getSystemDarkSnapshot(context)), getThemeKey(context));
  publishDockThemePref(context);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_REMINDER_ENABLED, isReminderEnabled(context));
  publishViewPrefs(context);
  publishNavDockPref(context);
  publishCourseColorPrefs(context);
  publishAliasPrefs(context);
  publishHolidayGreyPrefs(context);
  publishScheduleDisplayPrefs(context);
  publishPeriodHeaderPrefs(context);
  publishGridCardTextPrefs(context);
  publishViewportPolicyPrefs(context);
  UndoManager.applyDepthFromPrefs(context);
  applyHighRefreshRate(isHighRefresh(context));
}

/** 两位补零 */
function pad2(n: number): string {
  if (n < 10) {
    return `0${n}`;
  }
  return `${n}`;
}

/** Android stamp(): yyyyMMdd-HHmmss */
function backupStamp(): string {
  const d: Date = new Date();
  const y: string = String(d.getFullYear());
  const mo: string = pad2(d.getMonth() + 1);
  const da: string = pad2(d.getDate());
  const h: string = pad2(d.getHours());
  const mi: string = pad2(d.getMinutes());
  const s: string = pad2(d.getSeconds());
  return `${y}${mo}${da}-${h}${mi}${s}`;
}

/** kt BackupScreen.kt:250 — WebDAV 上传文件名带毫秒 yyyyMMdd-HHmmss-SSS */
function backupStampMillis(): string {
  const d: Date = new Date();
  const ms: number = d.getMilliseconds();
  const msStr: string = ms < 10 ? `00${ms}` : (ms < 100 ? `0${ms}` : `${ms}`);
  return `${backupStamp()}-${msStr}`;
}

/** 远端备份大小 — 对齐 Android formatBackupSize: B / KB / MB */
function formatBackupSize(sizeBytes: number): string {
  if (sizeBytes < 1024) {
    return `${sizeBytes} B`;
  }
  if (sizeBytes < 1024 * 1024) {
    return `${(sizeBytes / 1024).toFixed(1)} KB`;
  }
  return `${(sizeBytes / (1024 * 1024)).toFixed(1)} MB`;
}

@Entry
@Component
struct BackupPage {
  @State scrollY: number = 0;
  private scroller: Scroller = new Scroller();
  @State webdavServerUrl: string = '';
  /** 已保存的地址; webdavServerUrl 是编辑中的输入, 取消后不能当作已保存的展示 */
  @State savedServerUrl: string = '';
  @State savedDirectory: string = 'Sleepy';
  @State savedUsername: string = '';
  @State webdavDirectory: string = 'Sleepy';
  @State webdavUsername: string = '';
  @State webdavPassword: string = '';
  @State hasStoredPassword: boolean = false;
  @State passwordNeedsReentry: boolean = false;
  @State webdavConfigured: boolean = false;
  @State remoteBackups: WebDavRemoteBackup[] = [];
  @State showRemoteBackups: boolean = false;
  @State showWebDavSettings: boolean = false;
  @State showWebDavUploadConfirm: boolean = false;
  @State showWebDavForgetConfirm: boolean = false;
  @State webdavPasswordVisible: boolean = false;
  @State busy: boolean = false;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** SettingsListRow(Glasmio)/SettingsPreferenceEntry @Consume 宿主链 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;

  // 导入流程状态
  @State pendingImportBytes: Uint8Array = new Uint8Array(0);
  @State showImportDialog: boolean = false;

  private client: BackupWebDavClient = new BackupWebDavClient();

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      await this.loadWebDavSettings();
    } catch (e) {
      console.error('BackupPage: load settings failed', e);
    }
  }

  /** 返回键先关最上层弹窗; 正在联网或写入时不关, 与点空白处一致 */
  onBackPress(): boolean {
    if (this.showWebDavForgetConfirm) {
      this.showWebDavForgetConfirm = false;
      return true;
    }
    if (this.showWebDavUploadConfirm) {
      this.showWebDavUploadConfirm = false;
      return true;
    }
    if (this.showWebDavSettings) {
      if (!this.busy) this.showWebDavSettings = false;
      return true;
    }
    if (this.showRemoteBackups) {
      if (!this.busy) this.showRemoteBackups = false;
      return true;
    }
    if (this.showImportDialog) {
      this.dismissImport();
      return true;
    }
    return false;
  }

  /** 输入框回到已保存的配置, 口令框清空 */
  private resetWebDavInputs(): void {
    this.webdavServerUrl = this.savedServerUrl;
    this.webdavDirectory = this.savedDirectory;
    this.webdavUsername = this.savedUsername;
    this.webdavPassword = '';
  }

  /** 每次打开都从已保存的配置开始, 对齐安卓弹窗重新创建时的初值 */
  private openWebDavSettings(): void {
    this.errorMessage = '';
    this.webdavPasswordVisible = false;
    this.resetWebDavInputs();
    this.showWebDavSettings = true;
  }

  private dismissImport(): void {
    this.showImportDialog = false;
    this.pendingImportBytes = new Uint8Array(0);
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message });
  }

  /** 校验备份内容并弹出恢复确认; 不是合法备份时直接说明原因 */
  private offerImport(bytes: Uint8Array): void {
    try {
      BackupArchive.parse(bytes, getContext(this));
    } catch (e) {
      console.error('BackupPage: parse backup failed', e);
      const reason: string = e instanceof Error ? e.message : '';
      this.toast(reason.length > 0 ? reason
        : getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_import_fail')));
      return;
    }
    this.pendingImportBytes = bytes;
    this.showImportDialog = true;
  }

  private async loadWebDavSettings(): Promise<void> {
    const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
    if (saved === null) {
      this.webdavConfigured = false;
      this.hasStoredPassword = false;
      this.passwordNeedsReentry = false;
      return;
    }
    this.savedServerUrl = saved.config.serverUrl;
    this.savedDirectory = saved.config.directory;
    this.savedUsername = saved.config.username;
    this.resetWebDavInputs();
    this.hasStoredPassword = saved.hasStoredPassword;
    this.passwordNeedsReentry = saved.passwordNeedsReentry;
    this.webdavConfigured = true;
  }

  // ── 本地导出 ────────────────────────────────────────────────────────

  private async exportLocal(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const content: Uint8Array = await BackupArchive.exportAll(getContext(this));
      const fileName: string = `sleepy-backup-${backupStamp()}${BACKUP_SUFFIX}`;
      const options: picker.DocumentSaveOptions = { newFileNames: [fileName] };
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
      const uris: string[] = await documentPicker.save(options);
      if (uris.length === 0) return;
      writeBytesToUri(uris[0], content);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_export_ok')) });
    } catch (e) {
      console.error('BackupPage: exportLocal failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_export_fail')) });
    } finally {
      this.busy = false;
    }
  }

  // ── 本地导入 ────────────────────────────────────────────────────────

  private async pickLocalBackup(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
      const uris: string[] = await documentPicker.select({ maxSelectNumber: 1 });
      if (uris.length === 0) return;
      this.offerImport(readBytesFromUri(uris[0], MAX_BACKUP_BYTES));
    } catch (e) {
      console.error('BackupPage: pickLocalBackup failed', e);
      const tooLarge: boolean = e instanceof Error && e.message === FILE_TOO_LARGE_MESSAGE;
      this.toast(getContext(this).resourceManager.getStringSync(tooLarge
        ? $r('app.string.webdav_error_too_large') : $r('app.string.settings_migration_import_fail')));
    } finally {
      this.busy = false;
    }
  }

  private async runImport(mode: BackupImportMode): Promise<void> {
    const bytes: Uint8Array = this.pendingImportBytes;
    if (bytes.length === 0) return;
    // kt:123-124 busy 时 return
    if (this.busy) return;
    this.showImportDialog = false;
    this.busy = true;
    try {
      const report: BackupImportReport = await BackupArchive.importFrom(getContext(this), bytes, mode);
      try {
        republishRestoredPrefs(getContext(this));
      } catch (e) {
        console.error('BackupPage: republish prefs failed', e);
      }
      WidgetUpdater.refreshAll().catch((e: Error): void => {
        console.error('BackupPage: refresh widgets failed', e.message);
      });
      let done: string = getContext(this).resourceManager.getStringSync(
        $r('app.string.settings_migration_import_done').id, report.timeTables, report.courses);
      if (report.settingsFailed) {
        done = getContext(this).resourceManager.getStringSync($r('app.string.pg_backup_settings_failed').id);
      } else if (report.tablesKept) {
        done = getContext(this).resourceManager.getStringSync($r('app.string.pg_backup_no_tables_kept').id);
      }
      if (report.ignoredModules.length > 0) {
        done = done + '\n' + getContext(this).resourceManager.getStringSync(
          $r('app.string.settings_migration_import_skipped').id, report.ignoredModules.join(', '));
      }
      promptAction.showToast({ message: done });
    } catch (e) {
      console.error('BackupPage: import failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_import_fail')) });
    } finally {
      // kt:145-148 finally — 成功失败都清 pendingImportBytes
      this.pendingImportBytes = new Uint8Array(0);
      this.busy = false;
    }
  }

  // ── WebDAV ──────────────────────────────────────────────────────────

  private async testAndSaveWebDav(): Promise<void> {
    if (this.busy) return;
    const config: WebDavConfig = new WebDavConfig(
      this.webdavServerUrl, this.webdavDirectory, this.webdavUsername);
    this.busy = true;
    this.errorMessage = '';
    try {
      // kt WebDavBackupControls.kt:320-330 — passwordForTest / passwordToSave 三态:
      //   输入非空 → 输入; hasStoredPassword → 测试用已存口令 / 保存传 null(保留);
      //   否则 → 测试用 "" / 保存传 ""(删除已存口令)
      const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
      const hasStored: boolean = saved !== null && saved.hasStoredPassword;
      const passwordForTest: string = this.webdavPassword.length > 0
        ? this.webdavPassword
        : (hasStored ? (saved as SavedWebDavSettings).password : '');
      const passwordToSave: string | null = this.webdavPassword.length > 0
        ? this.webdavPassword
        : (hasStored ? null : '');
      await this.client.testConnection(config, passwordForTest);
      await BackupCredentialStore.save(getContext(this), config, passwordToSave);
      this.webdavPassword = '';
      await this.loadWebDavSettings();
      this.showWebDavSettings = false;
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.webdav_config_saved')) });
    } catch (e) {
      console.error('BackupPage: testAndSaveWebDav failed', e);
      // kt BackupScreen.kt:225-238 — 失败只写弹窗内红字(webDavDialogError), 不弹 toast
      this.errorMessage = BackupPage.webdavErrorText(e, getContext(this));
    } finally {
      this.busy = false;
    }
  }

  private async uploadToWebDav(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
      if (saved === null) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_not_configured')) });
        return;
      }
      const bytes: Uint8Array = await BackupArchive.exportAll(getContext(this));
      // kt:250 — 上传文件名 yyyyMMdd-HHmmss-SSS (本地导出 :201 无毫秒)
      const fileName: string = `sleepy-backup-${backupStampMillis()}${BACKUP_SUFFIX}`;
      await this.client.upload(saved.config, saved.password, fileName, bytes);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.webdav_upload_done').id, fileName) });
    } catch (e) {
      console.error('BackupPage: uploadToWebDav failed', e);
      this.toast(BackupPage.webdavErrorText(e, getContext(this)));
    } finally {
      this.busy = false;
    }
  }

  private async loadRemoteBackups(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
      if (saved === null) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_not_configured')) });
        return;
      }
      this.remoteBackups = await this.client.listBackups(saved.config, saved.password);
      this.showRemoteBackups = true;
    } catch (e) {
      console.error('BackupPage: loadRemoteBackups failed', e);
      this.toast(BackupPage.webdavErrorText(e, getContext(this)));
    } finally {
      this.busy = false;
    }
  }

  private async downloadRemoteBackup(backup: WebDavRemoteBackup): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.showRemoteBackups = false;
    try {
      const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
      if (saved === null) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_not_configured')) });
        return;
      }
      const bytes: Uint8Array = await this.client.download(saved.config, saved.password, backup.fileName);
      this.offerImport(bytes);
    } catch (e) {
      console.error('BackupPage: downloadRemoteBackup failed', e);
      this.toast(BackupPage.webdavErrorText(e, getContext(this)));
    } finally {
      this.busy = false;
    }
  }

  private async forgetWebDav(): Promise<void> {
    // kt BackupScreen.kt:436-453 onForget — busy 守卫 + try/catch(失败 showWebDavError)
    if (this.busy) return;
    this.busy = true;
    try {
      await BackupCredentialStore.clear(getContext(this));
      this.savedServerUrl = '';
      this.savedDirectory = 'Sleepy';
      this.savedUsername = '';
      this.resetWebDavInputs();
      this.hasStoredPassword = false;
      this.passwordNeedsReentry = false;
      this.webdavConfigured = false;
      this.remoteBackups = [];
      this.showWebDavSettings = false;
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.webdav_config_forgotten')) });
    } catch (e) {
      console.error('BackupPage: forgetWebDav failed', e);
      promptAction.showToast({ message: BackupPage.webdavErrorText(e, getContext(this)) });
    } finally {
      this.busy = false;
    }
  }

  private static webdavErrorText(e: Object, context: Context): string {
    if (e instanceof WebDavFailure) {
      switch (e.kind) {
        case WebDavFailureKind.INVALID_CONFIGURATION:
          return context.resourceManager.getStringByNameSync('webdav_error_configuration');
        case WebDavFailureKind.HTTPS_REQUIRED:
          return context.resourceManager.getStringByNameSync('webdav_error_https');
        case WebDavFailureKind.AUTHENTICATION:
          return context.resourceManager.getStringByNameSync('webdav_error_authentication');
        case WebDavFailureKind.FORBIDDEN:
          return context.resourceManager.getStringByNameSync('webdav_error_forbidden');
        case WebDavFailureKind.HTTP_STATUS:
          return context.resourceManager.getStringByNameSync('webdav_error_http_status', e.statusCode);
        case WebDavFailureKind.FILE_TOO_LARGE:
          return context.resourceManager.getStringByNameSync('webdav_error_too_large');
        case WebDavFailureKind.INVALID_RESPONSE:
          return context.resourceManager.getStringByNameSync('webdav_error_response');
        default:
          return context.resourceManager.getStringByNameSync('webdav_error_network');
      }
    }
    return context.resourceManager.getStringByNameSync('webdav_error_generic');
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.settings_backup'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%').height('100%');

      if (this.showImportDialog) {
        this.ImportConfirmDialog();
      }
      if (this.showRemoteBackups) {
        this.RemoteBackupDialog();
      }
      if (this.showWebDavSettings) {
        this.WebDavSettingsDialog();
      }
      if (this.showWebDavUploadConfirm) {
        // kt BackupScreen.kt:412-427 — settings 为 null 时不渲染并自动关闭
        if (this.webdavConfigured) {
          this.WebDavUploadConfirmDialog();
        }
      }
      if (this.showWebDavForgetConfirm) {
        this.WebDavForgetConfirmDialog();
      }
    }
    .width('100%').height('100%');
  }

  /** 液态玻璃行的重建键: 覆盖所有影响标题、副标题与可点状态的字段 */
  private glassRowsKey(): string {
    return `${this.busy}|${this.webdavConfigured}|${this.passwordNeedsReentry}|${this.isDark}|${this.webdavConfigured ? this.savedServerUrl : ''}`;
  }

  @Builder
  PageBody() {
    Column() {
      Scroll(this.scroller) {
        Column({ space: SettingsLayout.cardGap }) {
          Text($r('app.string.settings_migration_sub'))
            .fontSize(SettingsLayout.descriptionStyle.fontSize)
            .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
            .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');

          if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
            // ── Glasmio 双行卡 (kt BackupScreen.kt:322-340): SettingsGroupedList{ create(sep=false)+restore } ──
            SettingsGroupedList() {
              // 行组件的标题、可点状态是普通成员, 不随本页状态更新, 状态变化时按键重建
              ForEach([this.glassRowsKey()], (_key: string) => {
              SettingsListRow({
                title: $r('app.string.settings_backup_create'),
                subtitle: $r('app.string.settings_migration_export_sub'),
                showTopSeparator: false,
                hasOnClick: true,
                isInteractive: !this.busy,
                onActivated: (): void => {
                  if (this.busy) { return; }
                  this.exportLocal();
                }
              })
              SettingsListRow({
                title: $r('app.string.settings_backup_restore'),
                subtitle: $r('app.string.settings_migration_import_sub'),
                hasOnClick: true,
                isInteractive: !this.busy,
                onActivated: (): void => {
                  if (this.busy) { return; }
                  this.pickLocalBackup();
                }
              })
              }, (key: string) => key)
            }

            // ── Glasmio WebDav 卡 (kt WebDavBackupControls.kt:72-105) ──
            SettingsGroupedList() {
              // 行组件的标题、可点状态是普通成员, 不随本页状态更新, 状态变化时按键重建
              ForEach([this.glassRowsKey()], (_key: string) => {
              SettingsListRow({
                title: $r('app.string.webdav_section_title'),
                subtitle: this.webdavConfigured
                  ? getContext(this).resourceManager.getStringSync($r('app.string.webdav_configured_sub').id, this.savedServerUrl)
                  : $r('app.string.webdav_section_sub'),
                showTopSeparator: false,
                hasOnClick: true,
                onActivated: (): void => {
                  this.openWebDavSettings();
                }
              })
              if (this.webdavConfigured) {
                if (this.passwordNeedsReentry) {
                  SettingsListRow({
                    title: $r('app.string.webdav_password_reentry_notice'),
                    titleColor: colors(this.isDark).error,
                    showDisclosure: 0
                  })
                }
                SettingsListRow({
                  title: this.busy ? $r('app.string.webdav_working') : $r('app.string.webdav_upload'),
                  trailing: (): void => { this.WebDavGlassBusySpinner(); },
                  hasTrailing: this.busy,
                  hasOnClick: true,
                  isInteractive: !this.busy && !this.passwordNeedsReentry,
                  showDisclosure: 0,
                  onActivated: (): void => { this.showWebDavUploadConfirm = true; }
                })
                SettingsListRow({
                  title: $r('app.string.webdav_restore'),
                  hasOnClick: true,
                  isInteractive: !this.busy && !this.passwordNeedsReentry,
                  showDisclosure: 0,
                  onActivated: (): void => { this.loadRemoteBackups(); }
                })
              }
              }, (key: string) => key)
            }
          } else {
            Column() {
              this.ActionRow($r('app.string.settings_backup_create'), $r('app.string.settings_migration_export_sub'), (): void => {
                this.exportLocal();
              });
              Row().width('100%').height(SettingsLayout.dividerThickness).backgroundColor(SettingsLayout.separatorColor(this.isDark));
              this.ActionRow($r('app.string.settings_backup_restore'), $r('app.string.settings_migration_import_sub'), (): void => {
                this.pickLocalBackup();
              });
            }
            .width('100%')
            .borderRadius(SettingsLayout.groupShapeRadius())
            .backgroundColor(SettingsLayout.groupColor(this.isDark));

            Column() {
              Row({ space: SettingsLayout.controlGap }) {
                Column({ space: SettingsLayout.descriptionGap }) {
                  Text($r('app.string.webdav_section_title'))
                    .fontSize(SettingsLayout.itemStyle.fontSize)
                    .lineHeight(SettingsLayout.itemStyle.lineHeight)
                    .fontWeight(SettingsLayout.itemStyle.fontWeight)
                    .fontColor(colors(this.isDark).onSurface);
                  Text(this.webdavConfigured
                    ? getContext(this).resourceManager.getStringSync($r('app.string.webdav_configured_sub').id, this.savedServerUrl)
                    : $r('app.string.webdav_section_sub'))
                    .fontSize(SettingsLayout.descriptionStyle.fontSize)
                    .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                    .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
                    .fontColor(colors(this.isDark).onSurfaceVariant);
                }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                Image($r('app.media.ic_chevron_right'))
                  .width(24).height(24)
                  .fillColor(colors(this.isDark).onSurfaceVariant);
              }
              .width('100%')
              .padding(SettingsLayout.cardInset)
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.openWebDavSettings();
              });

              if (this.webdavConfigured) {
                Row().width('100%').height(SettingsLayout.dividerThickness).backgroundColor(SettingsLayout.separatorColor(this.isDark));
                Column({ space: 8 }) {
                  if (this.passwordNeedsReentry) {
                    Text($r('app.string.webdav_password_reentry_notice'))
                      .fontSize(SettingsLayout.descriptionStyle.fontSize)
                      .fontColor(colors(this.isDark).error)
                      .width('100%');
                  }
                // kt:150-156 SleepyGlassActionButton — busy 时 Progress18 + gap8 + working
                // (非 busy 才显示 upload 文本; Progress strokeWidth2 对应 18dp/2dp)
                Button() {
                  Row({ space: 8 }) {
                    if (this.busy) {
                      LoadingProgress().width(18).height(18).color(colors(this.isDark).onPrimary);
                      Text($r('app.string.webdav_working'))
                        .fontSize(14).fontWeight(FontWeight.Medium)
                        .fontColor(colors(this.isDark).onPrimary);
                    } else {
                      Text($r('app.string.webdav_upload'))
                        .fontSize(14).fontWeight(FontWeight.Medium)
                        .fontColor(colors(this.isDark).onPrimary);
                    }
                  }
                }
                .type(ButtonType.Normal)
                .constraintSize({ minHeight: 40 })
                .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                .backgroundColor(colors(this.isDark).primary)
                .borderRadius(16).width('100%')
                .enabled(!this.busy && !this.passwordNeedsReentry)
                .onClick((): void => { this.showWebDavUploadConfirm = true; });
                // kt:157-159 TextButton restore
                Button($r('app.string.webdav_restore'))
                  .fontSize(14).fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).primary)
                  .backgroundColor(Color.Transparent)
                  .constraintSize({ minHeight: 40 })
                  .width('100%')
                  .enabled(!this.busy && !this.passwordNeedsReentry)
                  .onClick((): void => { this.loadRemoteBackups(); });
                }.width('100%').padding(SettingsLayout.cardInset);
              }
            }
            .width('100%')
            .borderRadius(SettingsLayout.groupShapeRadius())
            .backgroundColor(SettingsLayout.groupColor(this.isDark));
          }
        }
        .width('100%')
        .padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: SettingsLayout.pageInset, bottom: SettingsLayout.pageInset });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1).scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
    }
    .width('100%').height('100%');
  }

  // ── 恢复确认对话框 ──────────────────────────────────────────────────

  private isGlass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  // kt BackupScreen.kt:465-515 — M3 AlertDialog: DialogPadding24 / TitlePadding bottom16 /
  // TextPadding bottom24 / 按钮 FlowRow spacedBy8 右对齐; [取消] .... [覆盖导入] [合并导入]。
  // GlassTextButton 默认 contentPaddingFor(40) = h16v10 + CornerFull (M3 rc01 字节码)。
  @Builder ImportConfirmDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick((): void => {
          this.dismissImport();
        });

      Column() {
        Column() {
          Text($r('app.string.settings_migration_import_dialog_title'))
            .fontSize(dialogTitleFontSize(this.isGlass()))
            .lineHeight(dialogTitleLineHeight(this.isGlass()))
            .fontWeight(dialogTitleWeight(this.isGlass()))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%').padding({ bottom: dialogTitleGap(this.isGlass()) });
          Text($r('app.string.settings_migration_import_dialog_text'))
            .fontSize(dialogBodyFontSize(this.isGlass())).lineHeight(dialogBodyLineHeight(this.isGlass()))
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');
        }
        .width('100%')
        .padding(dialogContentPadding(this.isGlass()));
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_import_merge').id),
            onConfirm: (): void => { this.runImport(BackupImportMode.MERGE); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
            onDismiss: (): void => { this.dismissImport(); },
            thirdText: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_import_overwrite').id),
            onThird: (): void => { this.runImport(BackupImportMode.OVERWRITE); },
            thirdDestructive: true,
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.isGlass()));
      }
      .width(dialogShellWidth(this.isGlass()))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.isGlass()), maxHeight: '90%' })
      .margin({ left: this.isGlass() ? 24 : 0, right: this.isGlass() ? 24 : 0 })
      // 空点击处理让卡片自己接住点击, 不落到后面的遮罩上
      .onClick((): void => {})
      .borderRadius(dialogShellRadius(this.isGlass()))
      .backgroundColor(dialogShellBackground(this.isGlass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.isGlass()), dialogBlurOptions(this.isDark));
    }
    .width('100%').height('100%');
  }

  // WebDAV 设置弹窗 — 对齐 Android WebDavSettingsDialog: 地址/目录/用户名/口令 + 说明 + 移除配置 + 取消/测试并保存
  @Builder WebDavSettingsDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick((): void => {
          if (!this.busy) {
            this.showWebDavSettings = false;
          }
        });

      // kt WebDavBackupControls.kt:192-347 — TitlePadding bottom16, 内容 Column spacedBy12
      // heightIn(max520), TextPadding bottom24, 按钮行右对齐 spacedBy8。
      Column() {
        Column() {
          Text($r('app.string.webdav_config_title'))
            .fontSize(dialogTitleFontSize(this.isGlass()))
            .lineHeight(dialogTitleLineHeight(this.isGlass()))
            .fontWeight(dialogTitleWeight(this.isGlass()))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%').padding({ bottom: dialogTitleGap(this.isGlass()) });

          Scroll() {
            Column({ space: 12 }) {
              Text($r('app.string.webdav_server_url')).fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              TextInput({ text: this.webdavServerUrl })
                .width('100%').height(56).fontSize(14).fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                .borderRadius(SleepyShapes.medium)
                // kt:225 KeyboardType.Uri — 鸿蒙对应 URL 输入类型
                .type(InputType.URL)
                .onChange((v: string): void => { this.webdavServerUrl = v; });

              Text($r('app.string.webdav_directory')).fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              TextInput({ text: this.webdavDirectory })
                .width('100%').height(56).fontSize(14).fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                .borderRadius(SleepyShapes.medium)
                .onChange((v: string): void => { this.webdavDirectory = v; });
              Text($r('app.string.webdav_directory_hint')).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant);

              Text($r('app.string.webdav_username')).fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              TextInput({ text: this.webdavUsername })
                .width('100%').height(56).fontSize(14).fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                .borderRadius(SleepyShapes.medium)
                .onChange((v: string): void => { this.webdavUsername = v; });

              Text($r('app.string.webdav_password')).fontSize(SettingsLayout.descriptionStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
              Row({ space: 8 }) {
                TextInput({ text: this.webdavPassword })
                  .type(this.webdavPasswordVisible ? InputType.Normal : InputType.Password)
                  // Password 模式自带眼睛会与本行自绘 Visibility 切换重复, 关掉原生图标
                  .showPasswordIcon(false)
                  .layoutWeight(1).height(56).fontSize(14).fontColor(colors(this.isDark).onSurface)
                  .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                  .borderRadius(SleepyShapes.medium)
                  .onChange((v: string): void => { this.webdavPassword = v; });
                Image(this.webdavPasswordVisible ? $r('app.media.ic_visibility_off') : $r('app.media.ic_visibility'))
                  .width(40).height(40).padding(8)
                  .fillColor(colors(this.isDark).onSurfaceVariant)
                  .accessibilityText(this.webdavPasswordVisible ? $r('app.string.webdav_password_hide') : $r('app.string.webdav_password_show'))
                  .onClick((): void => { this.webdavPasswordVisible = !this.webdavPasswordVisible; });
              }.width('100%');
              Text(this.hasStoredPassword ? $r('app.string.webdav_password_keep_hint') : $r('app.string.webdav_password_optional_hint'))
                .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant);

              Text($r('app.string.webdav_privacy_notice')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
              Text($r('app.string.webdav_directory_create_notice')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
              if (this.passwordNeedsReentry) {
                Text($r('app.string.webdav_password_reentry_notice')).fontSize(12).fontColor(colors(this.isDark).error).width('100%');
              }
              if (this.errorMessage.length > 0) {
                Text(this.errorMessage).fontSize(12).fontColor(colors(this.isDark).error).width('100%');
              }
              if (this.webdavConfigured) {
                // kt:311-313 TextButton webdav_forget_configuration(error 色, enabled=!busy)
                Button($r('app.string.webdav_forget_configuration'))
                  .fontSize(14).fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).error)
                  .backgroundColor(Color.Transparent)
                  .constraintSize({ minHeight: 40 })
                  .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                  .borderRadius(20)
                  .enabled(!this.busy)
                  .onClick((): void => { this.showWebDavForgetConfirm = true; });
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: 520 })
          // 矮屏放不下 520 时收缩滚动区, 保证底部按钮可见
          .flexShrink(1);
        }
        .width('100%')
        .padding(dialogContentPadding(this.isGlass()))
        .flexShrink(1);
        if (this.busy) {
          Row({ space: 8 }) {
            LoadingProgress().width(18).height(18).color(colors(this.isDark).primary);
            Text($r('app.string.webdav_testing'))
              .fontSize(14).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurfaceVariant);
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: 8 });
        }
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.webdav_test_and_save').id),
            onConfirm: (): void => { this.testAndSaveWebDav(); },
            confirmEnabled: !this.busy,
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
            onDismiss: (): void => { this.showWebDavSettings = false; },
            dismissEnabled: !this.busy,
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.isGlass()));
      }
      .width(dialogShellWidth(this.isGlass()))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.isGlass()), maxHeight: '90%' })
      .margin({ left: this.isGlass() ? 24 : 0, right: this.isGlass() ? 24 : 0 })
      // 空点击处理让卡片自己接住点击, 不落到后面的遮罩上
      .onClick((): void => {})
      .borderRadius(dialogShellRadius(this.isGlass()))
      .backgroundColor(dialogShellBackground(this.isGlass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.isGlass()), dialogBlurOptions(this.isDark));
    }
    .width('100%').height('100%');
  }

  // WebDAV 上传确认弹窗 — 对齐 Android WebDavUploadConfirmationDialog
  @Builder WebDavUploadConfirmDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick((): void => { this.showWebDavUploadConfirm = false; });

      // kt WebDavBackupControls.kt:167-189 — TitlePadding bottom16, text Column spacedBy12
      // [target, privacy(bodySmall)], TextPadding bottom24, 按钮行右对齐 spacedBy8。
      Column() {
        Column() {
          Text($r('app.string.webdav_upload_confirm_title'))
            .fontSize(dialogTitleFontSize(this.isGlass()))
            .lineHeight(dialogTitleLineHeight(this.isGlass()))
            .fontWeight(dialogTitleWeight(this.isGlass()))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%').padding({ bottom: dialogTitleGap(this.isGlass()) });
          Column({ space: 12 }) {
            Text(getContext(this).resourceManager.getStringSync($r('app.string.webdav_upload_confirm_target').id, this.savedServerUrl, this.savedDirectory))
              .fontSize(14).fontColor(colors(this.isDark).onSurface)
              .width('100%');
            Text($r('app.string.webdav_privacy_notice'))
              .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');
          }.width('100%');
        }
        .width('100%')
        .padding(dialogContentPadding(this.isGlass()));
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.webdav_confirm_upload').id),
            onConfirm: (): void => {
              this.showWebDavUploadConfirm = false;
              this.uploadToWebDav();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
            onDismiss: (): void => { this.showWebDavUploadConfirm = false; },
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.isGlass()));
      }
      .width(dialogShellWidth(this.isGlass()))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.isGlass()), maxHeight: '90%' })
      .margin({ left: this.isGlass() ? 24 : 0, right: this.isGlass() ? 24 : 0 })
      // 空点击处理让卡片自己接住点击, 不落到后面的遮罩上
      .onClick((): void => {})
      .borderRadius(dialogShellRadius(this.isGlass()))
      .backgroundColor(dialogShellBackground(this.isGlass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.isGlass()), dialogBlurOptions(this.isDark));
    }
    .width('100%').height('100%');
  }

  // WebDAV 移除配置确认 — 对齐 Android AlertDialog(webdav_forget_title / webdav_forget_warning)
  @Builder WebDavForgetConfirmDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick((): void => { this.showWebDavForgetConfirm = false; });

      // kt WebDavBackupControls.kt:349-364 — TitlePadding bottom16 / TextPadding bottom24,
      // confirm = TextButton(error 色), 按钮行右对齐 spacedBy8。
      Column() {
        Column() {
          Text($r('app.string.webdav_forget_title'))
            .fontSize(dialogTitleFontSize(this.isGlass()))
            .lineHeight(dialogTitleLineHeight(this.isGlass()))
            .fontWeight(dialogTitleWeight(this.isGlass()))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%').padding({ bottom: dialogTitleGap(this.isGlass()) });
          Text($r('app.string.webdav_forget_warning'))
            .fontSize(dialogBodyFontSize(this.isGlass())).lineHeight(dialogBodyLineHeight(this.isGlass()))
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');
        }
        .width('100%')
        .padding(dialogContentPadding(this.isGlass()));
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.webdav_forget_configuration').id),
            onConfirm: (): void => {
              this.showWebDavForgetConfirm = false;
              this.forgetWebDav();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
            onDismiss: (): void => { this.showWebDavForgetConfirm = false; },
            destructive: true,
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.isGlass()));
      }
      .width(dialogShellWidth(this.isGlass()))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.isGlass()), maxHeight: '90%' })
      .margin({ left: this.isGlass() ? 24 : 0, right: this.isGlass() ? 24 : 0 })
      // 空点击处理让卡片自己接住点击, 不落到后面的遮罩上
      .onClick((): void => {})
      .borderRadius(dialogShellRadius(this.isGlass()))
      .backgroundColor(dialogShellBackground(this.isGlass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.isGlass()), dialogBlurOptions(this.isDark));
    }
    .width('100%').height('100%');
  }

  // 远端备份选择 — 对齐 Android WebDavRemoteBackupDialog: 列表项整行可点, 仅一个「取消」按钮
  @Builder RemoteBackupDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick((): void => {
          if (!this.busy) {
            this.showRemoteBackups = false;
          }
        });

      // kt WebDavBackupControls.kt:368-417 — TitlePadding bottom16 / TextPadding bottom24,
      // 列表 heightIn(max400), 行 TextButton(shape=small) 内 Column spacedBy4, 仅一个取消。
      Column() {
        Column() {
          Text($r('app.string.webdav_remote_title'))
            .fontSize(dialogTitleFontSize(this.isGlass()))
            .lineHeight(dialogTitleLineHeight(this.isGlass()))
            .fontWeight(dialogTitleWeight(this.isGlass()))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%').padding({ bottom: dialogTitleGap(this.isGlass()) });

          Column() {
            if (this.remoteBackups.length === 0) {
              Text($r('app.string.webdav_remote_empty'))
                .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            } else {
              Scroll() {
                Column() {
                  ForEach(this.remoteBackups, (backup: WebDavRemoteBackup) => {
                    Column({ space: 4 }) {
                      Text(backup.fileName)
                        .fontSize(14).fontColor(colors(this.isDark).onSurface)
                        .width('100%');
                      Text(getContext(this).resourceManager.getStringSync($r('app.string.webdav_remote_file_detail').id, backup.lastModified.length > 0 ? backup.lastModified : getContext(this).resourceManager.getStringSync($r('app.string.webdav_date_unknown')),
                        formatBackupSize(backup.sizeBytes)))
                        .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                        .width('100%');
                    }
                    .width('100%')
                    // kt WebDavBackupControls.kt:384-390 TextButton(shape = SleepyTheme.shapes.small)
                    .padding({ top: 8, bottom: 8, left: 12, right: 12 })
                    .borderRadius(SleepyShapes.small)
                    .onClick((): void => {
                      if (!this.busy) {
                        this.downloadRemoteBackup(backup);
                      }
                    });
                  }, (backup: WebDavRemoteBackup) => backup.fileName);
                }
                .width('100%');
              }
              .align(Alignment.TopStart)
              .width('100%')
              .constraintSize({ maxHeight: 400 })
              .flexShrink(1);
            }
          }.width('100%').flexShrink(1);
        }
        .width('100%')
        .padding(dialogContentPadding(this.isGlass()))
        .flexShrink(1);
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
            onConfirm: (): void => { this.showRemoteBackups = false; },
            confirmEnabled: !this.busy,
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.isGlass()));
      }
      .width(dialogShellWidth(this.isGlass()))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.isGlass()), maxHeight: '90%' })
      .margin({ left: this.isGlass() ? 24 : 0, right: this.isGlass() ? 24 : 0 })
      // 空点击处理让卡片自己接住点击, 不落到后面的遮罩上
      .onClick((): void => {})
      .borderRadius(dialogShellRadius(this.isGlass()))
      .backgroundColor(dialogShellBackground(this.isGlass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.isGlass()), dialogBlurOptions(this.isDark));
    }
    .width('100%').height('100%');
  }

  /** Glasmio 上传行行尾 — kt:94 CircularProgressIndicator(18, strokeWidth 2) */
  @Builder WebDavGlassBusySpinner() {
    LoadingProgress().width(18).height(18).color(colors(this.isDark).primary)
  }

  @Builder ActionRow(title: Resource, subtitle: Resource, onClick: () => void) {
    Row({ space: SettingsLayout.controlGap }) {
      Column({ space: SettingsLayout.descriptionGap }) {
        Text(title)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle)
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Image($r('app.media.ic_chevron_right'))
        .width(24).height(24)
        .fillColor(colors(this.isDark).onSurfaceVariant);
    }
    .width('100%')
    .padding(SettingsLayout.cardInset)
    .alignItems(VerticalAlign.Center)
    // kt BackupScreen.kt:345/:378 — busy 时 alpha 0.5 + 点击守卫
    .opacity(this.busy ? 0.5 : 1)
    .onClick((): void => {
      if (this.busy) return;
      onClick();
    });
  }
}

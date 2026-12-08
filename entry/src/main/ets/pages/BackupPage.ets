/**
 * BackupPage — 备份与恢复
 *
 * 对齐 Android BackupScreen.kt (511L) 的真实能力:
 *   - 导出完整备份到用户指定位置(picker.DocumentViewPicker + fileIo)
 *   - 从用户指定位置导入备份, 恢复前弹确认框(覆盖 / 合并两种模式)
 *   - WebDAV 配置 + 测试连接 + 上传 + 列出远端备份 + 下载恢复
 *
 * 平台差异:
 *   - 备份包为 zip (manifest.json + modules/*.json), 与 Android 互通, 见 BackupArchive.ets 与 utils/MigrationPackage.ets
 *   - Android 用 MediaStore 写公共 Downloads; 鸿蒙端用 picker 让用户自己选保存位置
 *   - WebDAV 口令用 HUKS AES-256-GCM 加密后落盘, 对应 Android 的 AndroidKeyStore AES/GCM
 */
import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SettingsLayout } from '../components/SettingsLayout';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { BackupArchive, BackupImportMode, BackupImportReport } from './BackupArchive';
import { BackupCredentialStore, SavedWebDavSettings } from './BackupCredentialStore';
import { BackupWebDavClient, WebDavConfig, WebDavFailure, WebDavFailureKind, WebDavRemoteBackup } from './BackupWebDavClient';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';

const BACKUP_SUFFIX: string = '.sleepybackup';

/** 字节数组转 ArrayBuffer (fileIo 写入需要独立缓冲区) */
function toArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  const out: ArrayBuffer = new ArrayBuffer(bytes.length);
  new Uint8Array(out).set(bytes);
  return out;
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

  // 导入流程状态
  @State pendingImportBytes: Uint8Array = new Uint8Array(0);
  @State pendingImportLabel: string = '';
  @State showImportDialog: boolean = false;

  private client: BackupWebDavClient = new BackupWebDavClient();

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    await this.loadWebDavSettings();
  }

  private async loadWebDavSettings(): Promise<void> {
    const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
    if (saved === null) {
      this.webdavConfigured = false;
      this.hasStoredPassword = false;
      this.passwordNeedsReentry = false;
      return;
    }
    this.webdavServerUrl = saved.config.serverUrl;
    this.webdavDirectory = saved.config.directory;
    this.webdavUsername = saved.config.username;
    this.hasStoredPassword = saved.hasStoredPassword;
    this.passwordNeedsReentry = saved.passwordNeedsReentry;
    this.webdavConfigured = true;
  }

  // ── 本地导出 ────────────────────────────────────────────────────────

  private async exportLocal(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.errorMessage = '';
    try {
      const content: Uint8Array = await BackupArchive.exportAll(getContext(this));
      const fileName: string = `sleepy-backup-${backupStamp()}${BACKUP_SUFFIX}`;
      const options: picker.DocumentSaveOptions = { newFileNames: [fileName] };
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
      const uris: string[] = await documentPicker.save(options);
      if (uris.length === 0) {
        this.busy = false;
        return;
      }
      const uri: string = uris[0];
      const file: fileIo.File = fileIo.openSync(uri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, toArrayBuffer(content));
      fileIo.closeSync(file.fd);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_export_ok')) });
    } catch (e) {
      console.error('BackupPage: exportLocal failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_export_fail')) });
    } finally {
      this.busy = false;
    }
  }

  // ── 本地导入 ────────────────────────────────────────────────────────

  private async pickLocalBackup(): Promise<void> {
    if (this.busy) return;
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
      const uris: string[] = await documentPicker.select({ maxSelectNumber: 1 });
      if (uris.length === 0) return;
      const uri: string = uris[0];
      const file: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size > 100 * 1024 * 1024) {
        fileIo.closeSync(file.fd);
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.webdav_error_too_large')) });
        return;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buffer);
      fileIo.closeSync(file.fd);
      const bytes: Uint8Array = new Uint8Array(buffer);
      // 先解析一遍确认是合法备份, 再弹确认框
      BackupArchive.parse(bytes, getContext(this));
      this.pendingImportBytes = bytes;
      this.pendingImportLabel = uri.substring(uri.lastIndexOf('/') + 1);
      this.showImportDialog = true;
    } catch (e) {
      console.error('BackupPage: pickLocalBackup failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_import_fail')) });
    }
  }

  private async runImport(mode: BackupImportMode): Promise<void> {
    const bytes: Uint8Array = this.pendingImportBytes;
    if (bytes.length === 0) return;
    this.showImportDialog = false;
    this.busy = true;
    try {
      const report: BackupImportReport = await BackupArchive.importFrom(getContext(this), bytes, mode);
      WidgetUpdater.refreshAll().catch((e: Error): void => {
        console.error('BackupPage: refresh widgets failed', e.message);
      });
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_import_done', report.timeTables, report.courses))
      });
      this.pendingImportBytes = new Uint8Array(0);
    } catch (e) {
      console.error('BackupPage: import failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.settings_migration_import_fail')) });
    } finally {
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
      await this.client.testConnection(config, this.webdavPassword);
      // 口令留空表示保留已存口令; 有输入则覆盖
      const passwordToSave: string | null = this.webdavPassword.length > 0 ? this.webdavPassword : null;
      await BackupCredentialStore.save(getContext(this), config, passwordToSave);
      this.webdavPassword = '';
      await this.loadWebDavSettings();
      this.showWebDavSettings = false;
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.webdav_config_saved')) });
    } catch (e) {
      console.error('BackupPage: testAndSaveWebDav failed', e);
      this.errorMessage = BackupPage.webdavErrorText(e, getContext(this));
      promptAction.showToast({ message: this.errorMessage });
    } finally {
      this.busy = false;
    }
  }

  private async uploadToWebDav(): Promise<void> {
    if (this.busy) return;
    const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
    if (saved === null) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_not_configured')) });
      return;
    }
    this.busy = true;
    this.errorMessage = '';
    try {
      const bytes: Uint8Array = await BackupArchive.exportAll(getContext(this));
      const fileName: string = `sleepy-backup-${backupStamp()}${BACKUP_SUFFIX}`;
      await this.client.upload(saved.config, saved.password, fileName, bytes);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.webdav_upload_done', fileName)) });
    } catch (e) {
      console.error('BackupPage: uploadToWebDav failed', e);
      this.errorMessage = BackupPage.webdavErrorText(e, getContext(this));
      promptAction.showToast({ message: this.errorMessage });
    } finally {
      this.busy = false;
    }
  }

  private async loadRemoteBackups(): Promise<void> {
    if (this.busy) return;
    const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
    if (saved === null) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_not_configured')) });
      return;
    }
    this.busy = true;
    this.errorMessage = '';
    try {
      this.remoteBackups = await this.client.listBackups(saved.config, saved.password);
      this.showRemoteBackups = true;
    } catch (e) {
      console.error('BackupPage: loadRemoteBackups failed', e);
      this.errorMessage = BackupPage.webdavErrorText(e, getContext(this));
      promptAction.showToast({ message: this.errorMessage });
    } finally {
      this.busy = false;
    }
  }

  private async downloadRemoteBackup(backup: WebDavRemoteBackup): Promise<void> {
    if (this.busy) return;
    const saved: SavedWebDavSettings | null = await BackupCredentialStore.load(getContext(this));
    if (saved === null) return;
    this.busy = true;
    this.showRemoteBackups = false;
    this.errorMessage = '';
    try {
      const bytes: Uint8Array = await this.client.download(saved.config, saved.password, backup.fileName);
      BackupArchive.parse(bytes, getContext(this));
      this.pendingImportBytes = bytes;
      this.pendingImportLabel = backup.fileName;
      this.showImportDialog = true;
    } catch (e) {
      console.error('BackupPage: downloadRemoteBackup failed', e);
      this.errorMessage = BackupPage.webdavErrorText(e, getContext(this));
      promptAction.showToast({ message: this.errorMessage });
    } finally {
      this.busy = false;
    }
  }

  private async forgetWebDav(): Promise<void> {
    await BackupCredentialStore.clear(getContext(this));
    this.webdavServerUrl = '';
    this.webdavDirectory = 'Sleepy';
    this.webdavUsername = '';
    this.webdavPassword = '';
    this.hasStoredPassword = false;
    this.passwordNeedsReentry = false;
    this.webdavConfigured = false;
    this.remoteBackups = [];
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.webdav_config_forgotten')) });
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

  private static encodeUtf8(s: string): Uint8Array {
    const out: number[] = [];
    for (let i = 0; i < s.length; i++) {
      let code: number = s.charCodeAt(i);
      if (code >= 0xD800 && code <= 0xDBFF && i + 1 < s.length) {
        const next: number = s.charCodeAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          code = ((code - 0xD800) << 10) + (next - 0xDC00) + 0x10000;
          i++;
        }
      }
      if (code < 0x80) {
        out.push(code);
      } else if (code < 0x800) {
        out.push(0xC0 | (code >> 6));
        out.push(0x80 | (code & 0x3F));
      } else if (code < 0x10000) {
        out.push(0xE0 | (code >> 12));
        out.push(0x80 | ((code >> 6) & 0x3F));
        out.push(0x80 | (code & 0x3F));
      } else {
        out.push(0xF0 | (code >> 18));
        out.push(0x80 | ((code >> 12) & 0x3F));
        out.push(0x80 | ((code >> 6) & 0x3F));
        out.push(0x80 | (code & 0x3F));
      }
    }
    return new Uint8Array(out);
  }

  private static decodeUtf8(bytes: Uint8Array): string {
    let out: string = '';
    let i: number = 0;
    while (i < bytes.length) {
      const b0: number = bytes[i];
      let codePoint: number = 0;
      let size: number = 1;
      if (b0 < 0x80) {
        codePoint = b0;
      } else if ((b0 & 0xE0) === 0xC0) {
        codePoint = b0 & 0x1F;
        size = 2;
      } else if ((b0 & 0xF0) === 0xE0) {
        codePoint = b0 & 0x0F;
        size = 3;
      } else if ((b0 & 0xF8) === 0xF0) {
        codePoint = b0 & 0x07;
        size = 4;
      }
      for (let k = 1; k < size; k++) {
        if (i + k >= bytes.length) break;
        codePoint = (codePoint << 6) | (bytes[i + k] & 0x3F);
      }
      i += size;
      if (codePoint > 0xFFFF) {
        const v: number = codePoint - 0x10000;
        out += String.fromCharCode(0xD800 + (v >> 10), 0xDC00 + (v & 0x3FF));
      } else {
        out += String.fromCharCode(codePoint);
      }
    }
    return out;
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
        this.WebDavUploadConfirmDialog();
      }
      if (this.showWebDavForgetConfirm) {
        this.WebDavForgetConfirmDialog();
      }
    }
    .width('100%').height('100%');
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
                  .fontSize(SettingsLayout.headingStyle.fontSize)
                  .lineHeight(SettingsLayout.headingStyle.lineHeight)
                  .fontWeight(SettingsLayout.headingStyle.fontWeight)
                  .fontColor(colors(this.isDark).onSurface);
                Text(this.webdavConfigured
                  ? $r('app.string.webdav_configured_sub', this.webdavServerUrl)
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
              this.errorMessage = '';
              this.showWebDavSettings = true;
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
                Button(this.busy ? $r('app.string.webdav_working') : $r('app.string.webdav_upload'))
                  .fontSize(14).fontColor(colors(this.isDark).onPrimary)
                  .backgroundColor(colors(this.isDark).primary)
                  .borderRadius(14).width('100%')
                  .enabled(!this.busy && !this.passwordNeedsReentry)
                  .onClick((): void => { this.showWebDavUploadConfirm = true; });
                Button($r('app.string.webdav_restore'))
                  .fontSize(14).fontColor(colors(this.isDark).primary)
                  .backgroundColor(Color.Transparent)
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
        .width('100%')
        .padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: SettingsLayout.pageInset, bottom: SettingsLayout.pageInset });
      }
      .layoutWeight(1).scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
    }
    .width('100%').height('100%');
  }

  // ── 恢复确认对话框 ──────────────────────────────────────────────────

  // 对齐 Android AlertDialog: 标题 + 说明 + [取消] ........ [覆盖导入] [合并导入]
  @Builder ImportConfirmDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => {
          this.showImportDialog = false;
          this.pendingImportBytes = new Uint8Array(0);
        });

      Column({ space: 16 }) {
        Text($r('app.string.settings_migration_import_dialog_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%');
        Text($r('app.string.settings_migration_import_dialog_text'))
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .width('100%');
        Row({ space: 8 }) {
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).primary)
            .backgroundColor(Color.Transparent)
            .onClick((): void => {
              this.showImportDialog = false;
              this.pendingImportBytes = new Uint8Array(0);
            });
          Blank();
          Button($r('app.string.settings_migration_import_overwrite'))
            .fontSize(14).fontColor(colors(this.isDark).primary)
            .backgroundColor(Color.Transparent)
            .onClick((): void => { this.runImport(BackupImportMode.OVERWRITE); });
          Button($r('app.string.settings_migration_import_merge'))
            .fontSize(14).fontColor(colors(this.isDark).primary)
            .backgroundColor(Color.Transparent)
            .onClick((): void => { this.runImport(BackupImportMode.MERGE); });
        }.width('100%');
      }
      .width('84%')
      .padding(24)
      .borderRadius(28)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }



  // WebDAV 设置弹窗 — 对齐 Android WebDavSettingsDialog: 地址/目录/用户名/口令 + 说明 + 移除配置 + 取消/测试并保存
  @Builder WebDavSettingsDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => {
          if (!this.busy) {
            this.showWebDavSettings = false;
          }
        });

      Column({ space: 12 }) {
        Text($r('app.string.webdav_config_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%');

        Scroll() {
          Column({ space: 12 }) {
            Text($r('app.string.webdav_server_url')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
            TextInput({ text: this.webdavServerUrl })
              .width('100%').height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .borderRadius(18)
              .onChange((v: string): void => { this.webdavServerUrl = v; });

            Text($r('app.string.webdav_directory')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
            TextInput({ text: this.webdavDirectory })
              .width('100%').height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .borderRadius(18)
              .onChange((v: string): void => { this.webdavDirectory = v; });
            Text($r('app.string.webdav_directory_hint')).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant);

            Text($r('app.string.webdav_username')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
            TextInput({ text: this.webdavUsername })
              .width('100%').height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .borderRadius(18)
              .onChange((v: string): void => { this.webdavUsername = v; });

            Text($r('app.string.webdav_password')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
            Row({ space: 8 }) {
              TextInput({ text: this.webdavPassword })
                .type(this.webdavPasswordVisible ? InputType.Normal : InputType.Password)
                .layoutWeight(1).height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
                .onChange((v: string): void => { this.webdavPassword = v; });
              Image(this.webdavPasswordVisible ? $r('app.media.ic_visibility_off') : $r('app.media.ic_visibility'))
                .width(24).height(24).padding(8)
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
              Button($r('app.string.webdav_forget_configuration'))
                .fontSize(14).fontColor(colors(this.isDark).error)
                .backgroundColor(Color.Transparent)
                .enabled(!this.busy)
                .onClick((): void => { this.showWebDavForgetConfirm = true; });
            }
          }
          .width('100%');
        }
        .constraintSize({ maxHeight: 520 });

        Row({ space: 8 }) {
          Blank();
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).primary)
            .backgroundColor(Color.Transparent)
            .enabled(!this.busy)
            .onClick((): void => { this.showWebDavSettings = false; });
          Button(this.busy ? $r('app.string.webdav_testing') : $r('app.string.webdav_test_and_save'))
            .fontSize(14).fontColor(colors(this.isDark).primary)
            .backgroundColor(Color.Transparent)
            .enabled(!this.busy)
            .onClick((): void => { this.testAndSaveWebDav(); });
        }.width('100%').margin({ top: 8 });
      }
      .width('84%')
      .padding(24)
      .borderRadius(28)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  // WebDAV 上传确认弹窗 — 对齐 Android WebDavUploadConfirmationDialog
  @Builder WebDavUploadConfirmDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => { this.showWebDavUploadConfirm = false; });

      Column({ space: 12 }) {
        Text($r('app.string.webdav_upload_confirm_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%');
        Text($r('app.string.webdav_upload_confirm_target', this.webdavServerUrl, this.webdavDirectory))
          .fontSize(14).fontColor(colors(this.isDark).onSurface)
          .width('100%');
        Text($r('app.string.webdav_privacy_notice'))
          .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
          .width('100%');
        Row({ space: 12 }) {
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12).layoutWeight(1)
            .onClick((): void => { this.showWebDavUploadConfirm = false; });
          Button($r('app.string.webdav_confirm_upload'))
            .fontSize(14).fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(12).layoutWeight(1)
            .onClick((): void => {
              this.showWebDavUploadConfirm = false;
              this.uploadToWebDav();
            });
        }.width('100%').margin({ top: 14 });
      }
      .width('84%')
      .padding(20)
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  // WebDAV 移除配置确认 — 对齐 Android AlertDialog(webdav_forget_title / webdav_forget_warning)
  @Builder WebDavForgetConfirmDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => { this.showWebDavForgetConfirm = false; });

      Column({ space: 16 }) {
        Text($r('app.string.webdav_forget_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%');
        Text($r('app.string.webdav_forget_warning'))
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .width('100%');
        Row({ space: 8 }) {
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).primary)
            .backgroundColor(Color.Transparent)
            .onClick((): void => { this.showWebDavForgetConfirm = false; });
          Blank();
          Button($r('app.string.webdav_forget_configuration'))
            .fontSize(14).fontColor(colors(this.isDark).error)
            .backgroundColor(Color.Transparent)
            .onClick((): void => {
              this.showWebDavForgetConfirm = false;
              this.showWebDavSettings = false;
              this.forgetWebDav();
            });
        }.width('100%');
      }
      .width('84%')
      .padding(24)
      .borderRadius(28)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  // 远端备份选择 — 对齐 Android WebDavRemoteBackupDialog: 列表项整行可点, 仅一个「取消」按钮
  @Builder RemoteBackupDialog() {
    Stack() {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => {
          if (!this.busy) {
            this.showRemoteBackups = false;
          }
        });

      Column({ space: 16 }) {
        Text($r('app.string.webdav_remote_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%');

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
                  Text($r('app.string.webdav_remote_file_detail',
                    backup.lastModified.length > 0 ? backup.lastModified : getContext(this).resourceManager.getStringSync($r('app.string.webdav_date_unknown')),
                    formatBackupSize(backup.sizeBytes)))
                    .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                    .width('100%');
                }
                .width('100%')
                .padding({ top: 8, bottom: 8, left: 12, right: 12 })
                .onClick((): void => {
                  if (!this.busy) {
                    this.downloadRemoteBackup(backup);
                  }
                });
              }, (backup: WebDavRemoteBackup) => backup.fileName);
            }
            .width('100%');
          }
          .width('100%')
          .constraintSize({ maxHeight: 400 });
        }

        Row() {
          Blank();
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).primary)
            .backgroundColor(Color.Transparent)
            .enabled(!this.busy)
            .onClick((): void => { this.showRemoteBackups = false; });
        }.width('100%');
      }
      .width('84%')
      .padding(24)
      .borderRadius(28)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  @Builder ActionRow(title: Resource, subtitle: Resource, onClick: () => void) {
    Row({ space: SettingsLayout.controlGap }) {
      Column({ space: SettingsLayout.descriptionGap }) {
        Text(title)
          .fontSize(SettingsLayout.headingStyle.fontSize)
          .lineHeight(SettingsLayout.headingStyle.lineHeight)
          .fontWeight(SettingsLayout.headingStyle.fontWeight)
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
    .onClick(onClick);
  }
}

/**
 * BackupPage — 备份与恢复
 *
 * 对齐 Android BackupScreen.kt (511L) 的真实能力:
 *   - 导出完整备份到用户指定位置(picker.DocumentViewPicker + fileIo)
 *   - 从用户指定位置导入备份, 恢复前弹确认框(覆盖 / 合并两种模式)
 *   - WebDAV 配置 + 测试连接 + 上传 + 列出远端备份 + 下载恢复
 *
 * 平台差异:
 *   - Android 备份包是 zip; 鸿蒙端改成单文件 JSON(后缀仍为 .sleepybackup), 见 BackupArchive.ets
 *   - Android 用 MediaStore 写公共 Downloads; 鸿蒙端用 picker 让用户自己选保存位置
 *   - WebDAV 口令用 HUKS AES-256-GCM 加密后落盘, 对应 Android 的 AndroidKeyStore AES/GCM
 */
import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { BackupArchive, BackupImportMode, BackupImportReport } from './BackupArchive';
import { BackupCredentialStore, SavedWebDavSettings } from './BackupCredentialStore';
import { BackupWebDavClient, WebDavConfig, WebDavFailure, WebDavFailureKind, WebDavRemoteBackup } from './BackupWebDavClient';

const BACKUP_SUFFIX: string = '.sleepybackup';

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

@Entry
@Component
struct BackupPage {
  @State webdavServerUrl: string = '';
  @State webdavDirectory: string = 'Sleepy';
  @State webdavUsername: string = '';
  @State webdavPassword: string = '';
  @State hasStoredPassword: boolean = false;
  @State passwordNeedsReentry: boolean = false;
  @State webdavConfigured: boolean = false;
  @State remoteBackups: WebDavRemoteBackup[] = [];
  @State showRemoteBackups: boolean = false;
  @State busy: boolean = false;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  // 导入流程状态
  @State pendingImportText: string = '';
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
      const content: string = await BackupArchive.exportAll(getContext(this));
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
      fileIo.writeSync(file.fd, content);
      fileIo.closeSync(file.fd);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_backup_exported')) });
    } catch (e) {
      console.error('BackupPage: exportLocal failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_backup_export_failed')) });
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
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_backup_too_large')) });
        return;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buffer);
      fileIo.closeSync(file.fd);
      const text: string = BackupPage.decodeUtf8(new Uint8Array(buffer));
      // 先解析一遍确认是合法备份, 再弹确认框
      BackupArchive.parse(text, getContext(this));
      this.pendingImportText = text;
      this.pendingImportLabel = uri.substring(uri.lastIndexOf('/') + 1);
      this.showImportDialog = true;
    } catch (e) {
      console.error('BackupPage: pickLocalBackup failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_cannot_read_file')) });
    }
  }

  private async runImport(mode: BackupImportMode): Promise<void> {
    const text: string = this.pendingImportText;
    if (text.length === 0) return;
    this.showImportDialog = false;
    this.busy = true;
    try {
      const report: BackupImportReport = await BackupArchive.importFrom(getContext(this), text, mode);
      WidgetUpdater.refreshAll().catch((e: Error): void => {
        console.error('BackupPage: refresh widgets failed', e.message);
      });
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.pg_restore_done', report.timeTables, report.courses))
      });
      this.pendingImportText = '';
    } catch (e) {
      console.error('BackupPage: import failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_restore_failed')) });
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
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_saved')) });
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
      const content: string = await BackupArchive.exportAll(getContext(this));
      const bytes: Uint8Array = BackupPage.encodeUtf8(content);
      const fileName: string = `sleepy-backup-${backupStamp()}${BACKUP_SUFFIX}`;
      await this.client.upload(saved.config, saved.password, fileName, bytes);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_uploaded', fileName)) });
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
      const text: string = BackupPage.decodeUtf8(bytes);
      BackupArchive.parse(text, getContext(this));
      this.pendingImportText = text;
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
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_webdav_cleared')) });
  }

  private static webdavErrorText(e: Object, context: Context): string {
    if (e instanceof WebDavFailure) {
      switch (e.kind) {
        case WebDavFailureKind.INVALID_CONFIGURATION:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_config');
        case WebDavFailureKind.HTTPS_REQUIRED:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_https');
        case WebDavFailureKind.AUTHENTICATION:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_auth');
        case WebDavFailureKind.FORBIDDEN:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_forbidden');
        case WebDavFailureKind.HTTP_STATUS:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_status', e.statusCode);
        case WebDavFailureKind.FILE_TOO_LARGE:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_too_large');
        case WebDavFailureKind.INVALID_RESPONSE:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_response');
        default:
          return context.resourceManager.getStringByNameSync('pg_webdav_err_network');
      }
    }
    return context.resourceManager.getStringByNameSync('pg_op_failed');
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
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.pg_backup_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          if (this.errorMessage.length > 0) {
            Text(this.errorMessage)
              .fontSize(13).fontColor(colors(this.isDark).onErrorContainer)
              .padding(12).width('100%')
              .borderRadius(16).backgroundColor(colors(this.isDark).errorContainer);
          }

          this.SectionHeader($r('app.string.pg_local_backup'), $r('app.string.pg_local_backup_sub'));

          Column() {
            this.ActionRow($r('app.string.pg_backup_export_action'), $r('app.string.pg_backup_export_action_sub'), () => {
              this.exportLocal();
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.ActionRow($r('app.string.pg_restore_from_file_action'), $r('app.string.pg_restore_from_file_action_sub'), () => {
              this.pickLocalBackup();
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          this.SectionHeader($r('app.string.webdav_section_title'), $r('app.string.pg_webdav_section_sub_hm'));

          Column() {
            Text($r('app.string.pg_server_url_label')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
            TextInput({ text: this.webdavServerUrl, placeholder: 'https://example.com/remote.php/dav' })
              .width('100%').height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .borderRadius(18).margin({ top: 6 })
              .onChange((v: string) => { this.webdavServerUrl = v; });

            Text($r('app.string.webdav_directory')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ top: 14 });
            TextInput({ text: this.webdavDirectory, placeholder: 'Sleepy' })
              .width('100%').height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .borderRadius(18).margin({ top: 6 })
              .onChange((v: string) => { this.webdavDirectory = v; });

            Text($r('app.string.pg_username_label')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ top: 14 });
            TextInput({ text: this.webdavUsername, placeholder: $r('app.string.pg_username_label') })
              .width('100%').height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .borderRadius(18).margin({ top: 6 })
              .onChange((v: string) => { this.webdavUsername = v; });

            Text(this.passwordNeedsReentry ? $r('app.string.pg_password_reentry') : $r('app.string.pg_password_label'))
              .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ top: 14 });
            TextInput({ text: this.webdavPassword, placeholder: $r('app.string.pg_password_keep_hint') })
              .type(InputType.Password)
              .width('100%').height(48).fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .borderRadius(18).margin({ top: 6 })
              .onChange((v: string) => { this.webdavPassword = v; });

            Row({ space: 12 }) {
              Button($r('app.string.pg_test_and_save'))
                .fontSize(14).fontColor(colors(this.isDark).onPrimary)
                .backgroundColor(colors(this.isDark).primary)
                .borderRadius(14).layoutWeight(1)
                .onClick(() => { this.testAndSaveWebDav(); });
              if (this.webdavConfigured) {
                Button($r('app.string.pg_clear_config'))
                  .fontSize(14).fontColor(colors(this.isDark).onErrorContainer)
                  .backgroundColor(colors(this.isDark).errorContainer)
                  .borderRadius(14).layoutWeight(1)
                  .onClick(() => { this.forgetWebDav(); });
              }
            }.width('100%').margin({ top: 16 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Column() {
            this.ActionRow($r('app.string.pg_upload_webdav_action'), $r('app.string.pg_upload_webdav_action_sub'), () => {
              this.uploadToWebDav();
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.ActionRow($r('app.string.pg_restore_from_webdav_action'), $r('app.string.pg_restore_from_webdav_action_sub'), () => {
              this.loadRemoteBackups();
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
      }
      .width('100%').height('100%').backgroundColor(colors(this.isDark).background);

      if (this.showImportDialog) {
        this.ImportConfirmDialog();
      }
      if (this.showRemoteBackups) {
        this.RemoteBackupDialog();
      }
    }
    .width('100%').height('100%');
  }

  // ── 恢复确认对话框 ──────────────────────────────────────────────────

  @Builder ImportConfirmDialog() {
    Column() {
      Column() {
        Text($r('app.string.pg_confirm_restore'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ top: 24, left: 24, right: 24 });

        Text($r('app.string.pg_restore_confirm_body', this.pendingImportLabel))
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ top: 12, left: 24, right: 24 })
          .maxLines(5);

        Column({ space: 12 }) {
          Button($r('app.string.pg_restore_overwrite'))
            .fontSize(15).fontColor(colors(this.isDark).onErrorContainer)
            .backgroundColor(colors(this.isDark).errorContainer)
            .borderRadius(14).width('100%')
            .onClick(() => { this.runImport(BackupImportMode.OVERWRITE); });
          Button($r('app.string.pg_restore_merge'))
            .fontSize(15).fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(14).width('100%')
            .onClick(() => { this.runImport(BackupImportMode.MERGE); });
          Button($r('app.string.cancel'))
            .fontSize(15).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(14).width('100%')
            .onClick(() => {
              this.showImportDialog = false;
              this.pendingImportText = '';
            });
        }.width('100%').padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040');
  }

  // ── 远端备份列表 ────────────────────────────────────────────────────

  @Builder RemoteBackupDialog() {
    Column() {
      Column() {
        Text($r('app.string.pg_remote_backups'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ top: 24, left: 24, right: 24 });

        if (this.remoteBackups.length === 0) {
          Text($r('app.string.pg_remote_empty'))
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ top: 16, left: 24, right: 24 });
        } else {
          Column() {
            ForEach(this.remoteBackups, (backup: WebDavRemoteBackup) => {
              Row() {
                Column() {
                  Text(backup.fileName).fontSize(14).fontColor(colors(this.isDark).onSurface);
                  Text($r('app.string.pg_remote_file_detail', backup.sizeBytes, backup.lastModified))
                    .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant);
                }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                Button($r('app.string.holiday_restore'))
                  .fontSize(13).fontColor(colors(this.isDark).onPrimary)
                  .backgroundColor(colors(this.isDark).primary)
                  .borderRadius(12)
                  .onClick(() => { this.downloadRemoteBackup(backup); });
              }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 });
            }, (backup: WebDavRemoteBackup) => backup.fileName);
          }.width('100%').padding({ left: 24, right: 24, top: 12 });
        }

        Button($r('app.string.action_close'))
          .fontSize(15).fontColor(colors(this.isDark).onSurface)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .borderRadius(14).width('100%')
          .margin({ left: 24, right: 24, top: 20, bottom: 24 })
          .onClick(() => { this.showRemoteBackups = false; });
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040');
  }

  @Builder SectionHeader(title: Resource, subtitle: Resource) {
    Column() {
      Text(title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onBackground);
      Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
    }.width('100%').padding({ top: 8, left: 4 }).alignItems(HorizontalAlign.Start);
  }

  @Builder ActionRow(title: Resource, subtitle: Resource, onClick: () => void) {
    Row() {
      Column() {
        Text(title).fontSize(15).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Image($r('sys.symbol.chevron_right'))
        .width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
    }.width('100%').padding({ top: 12, bottom: 12, left: 4, right: 4 }).onClick(onClick);
  }
}

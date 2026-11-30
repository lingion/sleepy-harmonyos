/**
 * ShareScheduleSheet — 顶栏分享按钮的格式选择底部弹窗
 * 对齐 Android ui/component/ShareScheduleSheet.kt (157L)
 *
 * 四个条目（Android 同款顺序）：
 *   1. Sleepy 原生格式 —— 分享文本，marker 包裹，接收方粘贴导入
 *   2. 分享文本 —— 同上（同源文本，最小体积）
 *   3. WakeUp JSON —— 文件导出
 *   4. ICS 日历 —— 文件导出
 */
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import { exportWakeUpJson, exportIcs } from '../parser/ScheduleExporter';
import { exportNativeShareTextFromTable, exportNativeFileFromTable } from '../parser/SleepyNativeExporter';

@Component
export struct ShareScheduleSheet {
  /** 目标课表 */
  @Prop table: TimeTableEntity | null = null;
  /** 该课表的全部课程 */
  @Prop courses: CourseEntity[] = [];
  /** 是否显示 */
  @Prop visible: boolean = false;
  /** 深色模式 */
  @Prop isDark: boolean = false;
  /** 关闭回调 */
  onDismiss?: () => void;

  /** 关闭弹窗 */
  hide(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  private busy: boolean = false;

  /** Android exportAndShare() 的 stamp() — yyyyMMdd_HHmmss */
  private stamp(): string {
    const d = new Date();
    const p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
  }

  /** 复制文本到剪贴板 */
  private async copyText(content: string, successMsg: string): Promise<void> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, content);
      await pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: successMsg });
    } catch (e) {
      console.error('[ShareScheduleSheet] copy failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_copy_failed')) });
    }
  }

  /** 让用户选一个保存位置，写入文件 */
  private async saveFile(fileName: string, content: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const docPicker = new picker.DocumentViewPicker(ctx);
      const uris: string[] = await docPicker.save({ newFileNames: [fileName] });
      if (uris.length === 0) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_save_cancelled')) });
        return;
      }
      const file = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      fileIo.closeSync(file.fd);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_saved_file', fileName)) });
    } catch (e) {
      console.error('[ShareScheduleSheet] saveFile failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.table_reminder_save_failed')) });
    } finally {
      this.busy = false;
    }
  }

  private tableName(): string {
    return this.table?.name ?? '';
  }

  /** 1. Sleepy 原生格式（分享文本） */
  private async shareNative(): Promise<void> {
    if (!this.table) {
      return;
    }
    const text: string = exportNativeShareTextFromTable(
      this.table, this.courses, this.table.importSourceJson, this.table.jwSchoolSourceJson);
    await this.copyText(text, getContext(this).resourceManager.getStringSync($r('app.string.cmp_native_copied')));
  }

  /** 2. 分享文本 */
  private async shareText(): Promise<void> {
    if (!this.table) {
      return;
    }
    const text: string = exportNativeShareTextFromTable(
      this.table, this.courses, this.table.importSourceJson, this.table.jwSchoolSourceJson);
    await this.copyText(text, getContext(this).resourceManager.getStringSync($r('app.string.cmp_sharetext_copied')));
  }

  /** 3. WakeUp JSON 文件 */
  private async exportJson(): Promise<void> {
    if (!this.table) {
      return;
    }
    const content: string = exportWakeUpJson(this.table, this.courses);
    await this.saveFile(`sleepy_${this.tableName()}_${this.stamp()}.json`, content);
  }

  /** 4. ICS 日历文件 */
  private async exportIcsFile(): Promise<void> {
    if (!this.table) {
      return;
    }
    const content: string = exportIcs(this.table, this.courses);
    await this.saveFile(`sleepy_${this.tableName()}_${this.stamp()}.ics`, content);
  }

  /** 原生格式文件导出（与分享文本同内容，文件形态带 crc32 校验行） */
  private async exportNativeFile(): Promise<void> {
    if (!this.table) {
      return;
    }
    const content: string = exportNativeFileFromTable(
      this.table, this.courses, this.table.importSourceJson, this.table.jwSchoolSourceJson);
    await this.saveFile(`sleepy_${this.tableName()}_${this.stamp()}.txt`, content);
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          Row() {
            Text($r('app.string.share_sheet_title'))
              .fontSize(20).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
            Image($r('sys.symbol.xmark')).width(24).height(24)
              .fillColor(colors(this.isDark).onSurfaceVariant)
              .onClick(() => { this.hide(); });
          }.padding(20);

          this.ExportItem($r('sys.symbol.star'), getContext(this).resourceManager.getStringSync($r('app.string.export_native_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.cmp_share_native_sub')), () => { this.shareNative(); });
          this.Divider();
          this.ExportItem($r('sys.symbol.doc_text'), getContext(this).resourceManager.getStringSync($r('app.string.cmp_native_file_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.cmp_native_file_sub')), () => { this.exportNativeFile(); });
          this.Divider();
          this.ExportItem($r('sys.symbol.code'), 'WakeUp JSON',
            getContext(this).resourceManager.getStringSync($r('app.string.cmp_wakeup_json_sub')), () => { this.exportJson(); });
          this.Divider();
          this.ExportItem($r('sys.symbol.calendar'), getContext(this).resourceManager.getStringSync($r('app.string.export_ics_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.cmp_ics_sub')), () => { this.exportIcsFile(); });
        }
        .width('100%')
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 });

        // 点击空白关闭
        Column()
          .width('100%').height('100%')
          .onClick(() => { this.hide(); });
      }
    }
    .width('100%').height('100%')
    .backgroundColor('#40000000')
    .alignContent(Alignment.Bottom);
  }

  @Builder
  Divider() {
    Row().width('100%').height(0.5)
      .backgroundColor(colors(this.isDark).outlineVariant).opacity(0.4)
      .padding({ left: 20, right: 20 });
  }

  @Builder
  ExportItem(icon: Resource, title: string, subtitle: string, onClick: () => void) {
    Row() {
      Row() {
        SymbolGlyph(icon).fontSize(20).fontColor([colors(this.isDark).primary]);
      }
      .width(44).height(44).borderRadius(12)
      .backgroundColor(colors(this.isDark).primary)
      .opacity(0.12)
      .justifyContent(FlexAlign.Center);

      Column() {
        Text(title).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }
      .layoutWeight(1).margin({ left: 16 }).alignItems(HorizontalAlign.Start);
    }
    .width('100%').padding({ left: 20, right: 20, top: 14, bottom: 14 })
    .onClick(onClick);
  }
}

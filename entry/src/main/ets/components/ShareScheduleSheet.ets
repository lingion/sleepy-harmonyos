/**
 * ShareScheduleSheet — 顶栏分享按钮的格式选择底部弹窗
 * 对齐 Android ui/component/ShareScheduleSheet.kt (157L)
 *
 * 五个条目（对齐 Android ui/component/ShareScheduleSheet.kt, #520 之后顺序）：
 *   1. 分享网页预览链接 —— SleepyShareLinkCodec 加密链接(复制到剪贴板, #520)
 *   2. Sleepy 原生格式 —— sleepy-v1 分享文本(复制到剪贴板)
 *   3. 分享文本 —— sleepy-v1 分享文本(复制到剪贴板)
 *   4. WakeUp JSON —— 文件导出
 *   5. ICS 日历 —— 文件导出
 */
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import { exportWakeUpJson, exportIcs } from '../parser/ScheduleExporter';
import { getHolidayTransfers } from '../utils/AppPrefs';
import { exportNativeShareTextFromTable } from '../parser/SleepyNativeExporter';
import { encodeScheduleLink } from '../parser/SleepyShareLinkCodec';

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
    const content: string = exportIcs(this.table, this.courses,
      getHolidayTransfers(getContext(this), this.table.id));
    await this.saveFile(`sleepy_${this.tableName()}_${this.stamp()}.ics`, content);
  }

  /** 分享网页预览链接 (#520) */
  private async shareWebLink(): Promise<void> {
    if (!this.table) {
      return;
    }
    try {
      const link: string = await encodeScheduleLink(
        this.table.name, this.table.startDate, this.table.maxWeek,
        this.table.nodesPerDay, this.table.timeJson, this.courses
      );
      await this.copyText(link,
        getContext(this).resourceManager.getStringSync($r('app.string.cmp_web_link_copied')));
    } catch (e) {
      console.error('[ShareScheduleSheet] shareWebLink failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_copy_failed')) });
    }
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          Row() {
            Text($r('app.string.share_sheet_title'))
              .fontSize(16).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
          }.padding({ left: 16, right: 16, top: 12, bottom: 12 });

          this.ExportItem($r('app.media.ic_link'), getContext(this).resourceManager.getStringSync($r('app.string.export_web_link_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.export_web_link_subtitle')), () => { this.shareWebLink(); });
          this.Divider();
          this.ExportItem($r('app.media.ic_star'), getContext(this).resourceManager.getStringSync($r('app.string.export_native_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.export_native_subtitle')), () => { this.shareNative(); });
          this.Divider();
          this.ExportItem($r('app.media.ic_share'), getContext(this).resourceManager.getStringSync($r('app.string.export_share_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.export_share_subtitle')), () => { this.shareText(); });
          this.Divider();
          this.ExportItem($r('app.media.ic_code'), getContext(this).resourceManager.getStringSync($r('app.string.export_json_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.export_json_subtitle')), () => { this.exportJson(); });
          this.Divider();
          this.ExportItem($r('app.media.ic_calendar_month'), getContext(this).resourceManager.getStringSync($r('app.string.export_ics_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.export_ics_subtitle')), () => { this.exportIcsFile(); });
        }
        .width('100%')
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 })
        .padding({ bottom: 24 });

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
    Row() {
      Row().width('100%').height(0.5)
        .backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
    }
    .width('100%').padding({ left: 16, right: 16 });
  }

  @Builder
  ExportItem(icon: Resource, title: string, subtitle: string, onClick: () => void) {
    Row() {
      Row() {
        Image(icon).width(23).height(23).fillColor(colors(this.isDark).onPrimaryContainer);
      }
      .width(44).height(44).borderRadius(12)
      .backgroundColor(colors(this.isDark).primaryContainer)
      .justifyContent(FlexAlign.Center);

      Column() {
          Text(title).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }
      .layoutWeight(1).margin({ left: 12 }).alignItems(HorizontalAlign.Start);
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .onClick(onClick);
  }
}

/**
 * ShareScheduleSheet — 顶栏分享按钮的格式选择底部弹窗
 * 对齐 Android ui/component/ShareScheduleSheet.kt (187L)
 * 壳 = M3 ModalBottomSheet 三件套: scrim 0.32 (#52000000) + surfaceContainerLow
 * + 顶部 28 圆角 + DragHandle 32×4@0.4 v22 (M3 rc01 字节码, 同 CourseDetailSheet)。
 * 条目视觉复用 ExportScreen.ExportItem (kt:583-629):
 *   Box 44×44 medium12 primaryContainer + Icon 24 onPrimaryContainer
 *   + controlGap 12 + Column spacedBy(descriptionGap 4)
 *   + 标题 SettingsLayout.headingStyle(14/600) + 副标题 bodySmall(12)。
 *
 * 五个条目（对齐 Android ui/component/ShareScheduleSheet.kt, #520 之后顺序）：
 *   1. 分享网页预览链接 —— SleepyShareLinkCodec 加密链接(复制到剪贴板, #520)
 *   2. Sleepy 原生格式 —— .sleepy 文件导出
 *   3. 分享文本 —— sleepy-v1 分享文本(复制到剪贴板)
 *   4. WakeUp JSON —— 文件导出
 *   5. ICS 日历 —— 文件导出
 */
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { colors, SleepyTypography, SleepyShapes } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { SettingsLayout, SettingsPreferenceEntry } from './SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';
import { exportWakeUpJson, exportIcs } from '../parser/ScheduleExporter';
import { getHolidayTransfers } from '../utils/AppPrefs';
import { exportNativeFile, exportNativeShareText } from '../parser/SleepyNativeExporter';
import { ExportSource } from '../parser/ExportSource';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { encodeScheduleLink, SHARE_LINK_TOO_LARGE } from '../parser/SleepyShareLinkCodec';
import { safeExportFileName, writeTextToUri } from '../parser/TransferFile';
import {
  sheetScrim, sheetBackground, sheetBottomRadius, sheetGlassOuterInset, sheetTopRadius,
  dialogBlurOptions
} from './GlassDialogShell';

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
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** Android LocalSettingsRowsAlreadyInset — ExportItem(Glasmio) 委托 SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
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
      writeTextToUri(uris[0], content);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_saved_file').id, fileName) });
    } catch (e) {
      console.error('[ShareScheduleSheet] saveFile failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.export_failed')) });
    } finally {
      this.busy = false;
    }
  }

  private tableName(): string {
    return this.table?.name ?? '';
  }

  /** 绑定独立作息表时, 各格式都按当天生效的作息导出, 与导出页一致 */
  private async exportSource(table: TimeTableEntity): Promise<ExportSource> {
    const boundId: number | null = table.periodTableId;
    if (boundId === null || boundId === 0) {
      return new ExportSource(table, null);
    }
    const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
    const repo: ScheduleRepository = new ScheduleRepository(db);
    return new ExportSource(table, await repo.getPeriodTable(boundId));
  }

  /** 弹层里的异常没有别处兜底, 在这里告知用户 */
  private exportFailed(error: Error): void {
    console.error('[ShareScheduleSheet] share failed', error);
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.export_failed')) });
  }

  /** 1. Sleepy 原生格式文件 */
  private async shareNative(): Promise<void> {
    const table: TimeTableEntity | null = this.table;
    if (!table) {
      return;
    }
    try {
      const source: ExportSource = await this.exportSource(table);
      const content: string = exportNativeFile(table.name, table.startDate, table.maxWeek,
        source.table.nodesPerDay, source.table.timeJson, this.courses, source.periodTable,
        table.importSourceJson, table.jwSchoolSourceJson);
      await this.saveFile(`sleepy_${safeExportFileName(this.tableName())}_${this.stamp()}.sleepy`, content);
    } catch (e) {
      this.exportFailed(e as Error);
    }
  }

  /** 2. 分享文本 */
  private async shareText(): Promise<void> {
    const table: TimeTableEntity | null = this.table;
    if (!table) {
      return;
    }
    try {
      const source: ExportSource = await this.exportSource(table);
      const text: string = exportNativeShareText(table.name, table.startDate, table.maxWeek,
        source.table.nodesPerDay, source.table.timeJson, this.courses, source.periodTable,
        table.importSourceJson, table.jwSchoolSourceJson);
      await this.copyText(text, getContext(this).resourceManager.getStringSync($r('app.string.cmp_sharetext_copied')));
    } catch (e) {
      this.exportFailed(e as Error);
    }
  }

  /** 3. WakeUp JSON 文件 */
  private async exportJson(): Promise<void> {
    const table: TimeTableEntity | null = this.table;
    if (!table) {
      return;
    }
    try {
      const source: ExportSource = await this.exportSource(table);
      const content: string = exportWakeUpJson(source.table, this.courses);
      await this.saveFile(`sleepy_${safeExportFileName(this.tableName())}_${this.stamp()}.json`, content);
    } catch (e) {
      this.exportFailed(e as Error);
    }
  }

  /** 4. ICS 日历文件 */
  private async exportIcsFile(): Promise<void> {
    const table: TimeTableEntity | null = this.table;
    if (!table) {
      return;
    }
    try {
      const source: ExportSource = await this.exportSource(table);
      const content: string = exportIcs(source.table, this.courses,
        getHolidayTransfers(getContext(this), table.id));
      await this.saveFile(`sleepy_${safeExportFileName(this.tableName())}_${this.stamp()}.ics`, content);
    } catch (e) {
      this.exportFailed(e as Error);
    }
  }

  /** 分享网页预览链接 (#520) */
  private async shareWebLink(): Promise<void> {
    const table: TimeTableEntity | null = this.table;
    if (!table) {
      return;
    }
    let link: string;
    try {
      const source: ExportSource = await this.exportSource(table);
      link = await encodeScheduleLink(
        table.name, table.startDate, table.maxWeek,
        source.table.nodesPerDay, source.table.timeJson, this.courses, source.periodTable
      );
    } catch (e) {
      if ((e as Error).message === SHARE_LINK_TOO_LARGE) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.export_link_too_large')) });
      } else {
        this.exportFailed(e as Error);
      }
      return;
    }
    // 写剪贴板的成败由 copyText 自己提示
    await this.copyText(link,
      getContext(this).resourceManager.getStringSync($r('app.string.cmp_web_link_copied')));
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.visible) {
        // 遮罩在底层 (点击关闭); 内容层接住点击, 不再被全屏透明层盖住条目
        Column()
          .width('100%').height('100%')
          .backgroundColor(sheetScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
          .onClick(() => { this.hide(); });
        Column() {
          // M3 BottomSheetDefaults.DragHandle: 32×4, extraLarge28, onSurfaceVariant@0.4, 上下 22
          Column() {
            Row()
              .width(32).height(4)
              .borderRadius(28)
              .backgroundColor(withAlpha(colors(this.isDark).onSurfaceVariant, 0.4));
          }
          .width('100%')
          .padding({ top: 22, bottom: 22 })
          .alignItems(HorizontalAlign.Center);
          Row() {
            Text($r('app.string.share_sheet_title'))
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .lineHeight(SleepyTypography.titleLarge.lineHeight)
              .fontWeight(FontWeight.Normal)
              .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
          }.padding({ left: 16, right: 16, top: 12, bottom: 12 });

          this.ExportItem($r('app.media.ic_link'), getContext(this).resourceManager.getStringSync($r('app.string.export_web_link_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.export_web_link_subtitle')), () => { this.shareWebLink(); });
          this.Divider();
          this.ExportItem($r('app.media.ic_star'), getContext(this).resourceManager.getStringSync($r('app.string.settings_export_native_file_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.settings_export_native_file_sub')), () => { this.shareNative(); });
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
        // 液态玻璃主题: 透明模糊载体、四周留边、顶 36 底 20; 经典主题保持 surfaceContainerLow 顶角 28
        .width(`calc(100% - ${sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) * 2}vp)`)
        .margin({ bottom: sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) })
        .clip(true)
        .backgroundColor(sheetBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .backgroundBlurStyle(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE, dialogBlurOptions(this.isDark))
        .borderRadius({
          topLeft: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), topRight: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS),
          bottomLeft: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), bottomRight: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS)
        })
        .padding({ bottom: 24 })
        // 卡片空白处的点击停在卡片上, 不落到遮罩去关闭弹窗
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .hitTestBehavior(this.visible ? HitTestMode.Default : HitTestMode.None);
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
  ExportGlassLeading(icon: Resource) {
    Image(icon).width(23).height(23).fillColor(colors(this.isDark).primary);
  }

  @Builder
  ExportItem(icon: Resource, title: string, subtitle: string, onClick: () => void) {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      // ExportScreen.kt:590-601 Glasmio — SettingsPreferenceEntry(裸 Icon 23 accent=primary, 无 44 底板)
      SettingsPreferenceEntry({
        title: title,
        description: subtitle,
        leading: (): void => { this.ExportGlassLeading(icon); },
        hasLeading: true,
        onActivated: onClick,
        hasOnClick: true,
        showTopSeparator: false
      });
    } else {
      Row() {
        Row() {
          Image(icon).width(18).height(18).fillColor(colors(this.isDark).onPrimaryContainer);
        }
        .width(28).height(28).borderRadius(SleepyShapes.small)
        .backgroundColor(colors(this.isDark).primaryContainer)
        .justifyContent(FlexAlign.Center);

        // kt ExportItem — spacedBy(descriptionGap=4) + itemStyle + bodySmall(12)
        Column({ space: 4 }) {
          Text(title)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontWeight(SettingsLayout.itemStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface);
          Text(subtitle)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .lineHeight(SleepyTypography.bodySmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant);
        }
        .layoutWeight(1).margin({ left: SettingsLayout.controlGap }).alignItems(HorizontalAlign.Start);
      }
      .width('100%').padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset, top: 12, bottom: 12 })
      .onClick(onClick);
    }
  }
}

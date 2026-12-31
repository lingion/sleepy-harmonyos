/**
 * ImportDraftSheet — 导入草稿列表弹层，对照 Android ui/screen/imports/ImportDraftSheet.kt
 * (lingion/sleepy#568)。
 *
 * 导入页选了「保留草稿」后，只能从这里继续或删除。
 */
import { i18n, intl } from '@kit.LocalizationKit';
import { colors, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { SettingsLayout } from './SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';
import { DialogActionButtons } from './DialogActionButtons';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim, dialogShellBackground,
  dialogShellBlur, dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  sheetScrim, sheetBackground, sheetBottomRadius, sheetGlassOuterInset, sheetTopRadius,
  dialogBlurOptions
} from './GlassDialogShell';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ImportDraftEntity } from '../model/ImportDraftData';
import { JwImportDraftCodec, JwImportDraftSnapshot } from '../jw/JwImportDraft';

/** 一份未完成的教务导入 */
export interface ImportDraftItem {
  id: string;
  schoolName: string;
  savedAt: number;
}

@Component
export struct ImportDraftSheet {
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Prop isDark: boolean = false;
  onRestore?: (id: string) => void;
  onDismiss?: () => void;
  /** 返回键由所在页面接收，这里登记处理函数 */
  registerBackHandler?: (handler: () => boolean) => void;

  @State private drafts: ImportDraftItem[] = [];
  /** 读到之前不画空态，避免先闪一下空提示 */
  @State private loaded: boolean = false;
  @State private pendingDelete: ImportDraftItem | null = null;
  private database: SleepyDatabase | null = null;
  private unsubscribe: (() => void) | null = null;
  private closed: boolean = false;

  aboutToAppear(): void {
    if (this.registerBackHandler) {
      this.registerBackHandler((): boolean => this.handleBack());
    }
    this.load().catch((e: Error): void => {
      console.error('[ImportDraftSheet] load drafts failed: ' + e.message);
    });
  }

  aboutToDisappear(): void {
    this.closed = true;
    if (this.unsubscribe !== null) {
      this.unsubscribe();
      this.unsubscribe = null;
    }
  }

  private async load(): Promise<void> {
    const database: SleepyDatabase = await SleepyDatabase.init(getContext(this));
    if (this.closed) {
      return;
    }
    this.database = database;
    this.unsubscribe = database.importDraftDao.observeAll((rows: ImportDraftEntity[]): void => {
      this.showRows(rows);
    });
  }

  /** 读不出内容的草稿无法继续导入，不列出来 */
  private showRows(rows: ImportDraftEntity[]): void {
    const items: ImportDraftItem[] = [];
    for (let i = 0; i < rows.length; i++) {
      const snapshot: JwImportDraftSnapshot | null = JwImportDraftCodec.fromJson(rows[i].payloadJson);
      if (snapshot !== null) {
        items.push({ id: rows[i].id, schoolName: snapshot.school.name, savedAt: rows[i].updatedAt });
      }
    }
    this.drafts = items;
    this.loaded = true;
  }

  private handleBack(): boolean {
    if (this.pendingDelete !== null) {
      this.pendingDelete = null;
    } else if (this.onDismiss) {
      this.onDismiss();
    }
    return true;
  }

  private askDelete(draft: ImportDraftItem): void {
    this.pendingDelete = draft;
  }

  private confirmDelete(): void {
    const draft: ImportDraftItem | null = this.pendingDelete;
    if (draft === null || this.database === null) {
      return;
    }
    this.pendingDelete = null;
    this.database.importDraftDao.deleteById(draft.id).catch((e: Error): void => {
      console.error('[ImportDraftSheet] delete draft failed: ' + e.message);
    });
  }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  /** 应用首选语言加系统地区；首选语言已带地区时不再拼接 */
  private localeTag(): string {
    let lang: string = 'zh-Hans';
    let region: string = 'CN';
    try {
      lang = i18n.System.getAppPreferredLanguage();
      region = i18n.System.getSystemRegion();
    } catch (e) {
      console.warn('[ImportDraftSheet] read locale failed');
    }
    const parts: string[] = lang.split('-');
    if (parts.length > 1 && parts[parts.length - 1].length === 2 || region.length !== 2) {
      return lang;
    }
    return `${lang}-${region}`;
  }

  private savedAtText(savedAt: number): string {
    const date: Date = new Date(savedAt);
    let time: string = date.toLocaleString();
    try {
      time = new intl.DateTimeFormat(this.localeTag(), {
        year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit', second: '2-digit'
      }).format(date);
    } catch (e) {
      console.warn('[ImportDraftSheet] format saved time failed');
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.import_draft_saved_at').id, time);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 遮罩在底层 (点击关闭); 内容层吞掉点击, 全屏透明层不会盖住条目
      Column()
        .width('100%').height('100%')
        .backgroundColor(sheetScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick(() => { if (this.onDismiss) this.onDismiss(); });
      this.SheetContent();
      if (this.pendingDelete !== null) {
        this.DeleteDialog();
      }
    }
    .width('100%').height('100%');
  }

  @Builder
  SheetContent() {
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
      Text($r('app.string.import_drafts'))
        .width('100%')
        .fontSize(SleepyTypography.titleLarge.fontSize)
        .lineHeight(SleepyTypography.titleLarge.lineHeight)
        .fontWeight(FontWeight.Normal)
        .fontColor(colors(this.isDark).onSurface)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 16, right: 16, bottom: 12 });
      if (this.loaded && this.drafts.length === 0) {
        Column() {
          Text($r('app.string.import_drafts_empty'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .lineHeight(SleepyTypography.bodyMedium.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ left: 16, right: 16 });
        }
        .width('100%').constraintSize({ minHeight: 96 }).justifyContent(FlexAlign.Center);
      } else if (this.loaded) {
        List() {
          ForEach(this.drafts, (draft: ImportDraftItem) => {
            ListItem() {
              this.DraftRow(draft);
            }
          }, (draft: ImportDraftItem) => `${draft.id}|${draft.schoolName}|${draft.savedAt}`)
        }
        .width('100%')
        .constraintSize({ maxHeight: 520 })
        .flexShrink(1)
        .scrollBar(BarState.Off);
      }
    }
    // 液态玻璃主题: 透明模糊载体、四周留边、顶 36 底 20; 经典主题保持 surfaceContainerLow 顶角 28
    .width(`calc(100% - ${sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) * 2}vp)`)
    .constraintSize({ minHeight: 160, maxHeight: '92%' })
    .margin({ bottom: sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) })
    .clip(true)
    .backgroundColor(sheetBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .backgroundBlurStyle(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE, dialogBlurOptions(this.isDark))
    .borderRadius({
      topLeft: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), topRight: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS),
      bottomLeft: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), bottomRight: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS)
    })
    .padding({ bottom: 24 })
    .onClick((): void => {});
  }

  @Builder
  DraftRow(draft: ImportDraftItem) {
    Row() {
      Column({ space: SettingsLayout.descriptionGap }) {
        Text(draft.schoolName)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
        Text(this.savedAtText(draft.savedAt))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .lineHeight(SleepyTypography.bodySmall.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: 16, right: 8, top: 4, bottom: 4 })
      .onClick(() => { if (this.onRestore) this.onRestore(draft.id); });
      Stack() {
        Image(this.glass() ? $r('app.media.ic_restore_rounded') : $r('app.media.ic_restore'))
          .width(20).height(20)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(48).height(48)
      .accessibilityText($r('app.string.import_draft_restore'))
      .onClick(() => { if (this.onRestore) this.onRestore(draft.id); });
      Stack() {
        Image(this.glass() ? $r('app.media.ic_delete_rounded') : $r('app.media.ic_delete'))
          .width(20).height(20)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(48).height(48)
      .accessibilityText($r('app.string.import_draft_delete'))
      .onClick(() => { this.askDelete(draft); });
    }
    .width('100%')
    .padding({ right: 8, top: 4, bottom: 4 });
  }

  @Builder
  DeleteText() {
    Text($r('app.string.import_draft_delete'))
      .fontSize(dialogTitleFontSize(this.glass()))
      .lineHeight(dialogTitleLineHeight(this.glass()))
      .fontWeight(dialogTitleWeight(this.glass()))
      .fontColor(colors(this.isDark).onSurface)
      .width('100%')
      .margin({ bottom: dialogTitleGap(this.glass()) });
    Text(this.pendingDelete?.schoolName ?? '')
      .fontSize(dialogBodyFontSize(this.glass()))
      .lineHeight(dialogBodyLineHeight(this.glass()))
      .fontColor(colors(this.isDark).onSurfaceVariant)
      .width('100%');
    Text(this.savedAtText(this.pendingDelete?.savedAt ?? 0))
      .fontSize(dialogBodyFontSize(this.glass()))
      .lineHeight(dialogBodyLineHeight(this.glass()))
      .fontColor(colors(this.isDark).onSurfaceVariant)
      .width('100%')
      .margin({ top: SettingsLayout.descriptionGap });
  }

  @Builder
  DeleteActions() {
    DialogActionButtons({
      confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete').id),
      onConfirm: (): void => { this.confirmDelete(); },
      dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
      onDismiss: (): void => { this.pendingDelete = null; },
      destructive: true,
      isDark: this.isDark
    })
      .width('100%');
  }

  @Builder
  DeleteDialog() {
    Column() {
      if (this.glass()) {
        Column() {
          Column() {
            this.DeleteText();
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          this.DeleteActions();
        }
        .width('100%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .borderRadius(dialogShellRadius(true))
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          this.DeleteText();
          Column() {
            this.DeleteActions();
          }
          .width('100%')
          .margin({ top: 20 });
        }
        .alignItems(HorizontalAlign.Start)
        .padding(24)
        .borderRadius(SleepyShapes.extraLarge)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .width(dialogShellWidth(false))
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .onClick(() => { this.pendingDelete = null; });
  }
}

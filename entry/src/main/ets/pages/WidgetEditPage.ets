import { router } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { DisplayModeOption, SettingToggleRow } from '../components/SettingsCards';
import {
  SettingsGroupedList, SettingsLayout, SettingsSectionTitle
} from '../components/SettingsLayout';
import { DialogActionButtons } from '../components/DialogActionButtons';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import {
  getWidgetTableBinding, setWidgetTableBinding,
  isWidgetScrollEnabledFor, setWidgetScrollEnabledFor,
  isCompactTodayFirstFor, setCompactTodayFirstFor,
  isWideGridLabelRightFor, setWideGridLabelRightFor
} from '../widgets/WidgetBindingPrefs';
import { TimeTableEntity } from '../model/ScheduleData';
import {
  WeekGridWideWidgetCard, WIDE_MODE_VERTICAL, WIDE_MODE_HORIZONTAL
} from '../widgets/WidgetCards';
import {
  WidgetWidePreview, WidePreviewSnapshot,
  WIDE_PREVIEW_NO_TABLE, WIDE_PREVIEW_EMPTY, WIDE_PREVIEW_READY, WIDE_PREVIEW_ERROR,
  WIDE_PREVIEW_UNAVAILABLE,
  WIDE_PREVIEW_W_DP, WIDE_PREVIEW_H_DP
} from '../widgets/WidgetWidePreview';
import { initStr } from '../widgets/WidgetData';

/** 页面级 LocalStorage 必须经 @Entry(storage) 传入，子组件构造器才会绑定到它 */
const widePreviewStorage: LocalStorage = new LocalStorage();

@Entry(widePreviewStorage)
@Component
struct WidgetEditPage {
  @State private formId: string = '';
  @State private formName: string = '';
  @State private boundTableId: number | null = null;
  @State private tables: TimeTableEntity[] = [];
  @State private useAlias: boolean = false;
  @State private scrollEnabled: boolean = false;
  @State private compactTodayFirst: boolean = true;
  @State private labelSideRight: boolean = false;
  @State private showConfirmDialog: boolean = false;
  @State private scrollY: number = 0;
  private scroller: Scroller = new Scroller();
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** 宽档实时预览 — Android WidgetEditWideGridSection: LOADING 态由 -1 表达 */
  @State private widePreviewStatus: number = -1;
  private widePreviewSeq: number = 0;
  private widePreviewTicker: number = 0;

  private get isCompactFamily(): boolean {
    return this.formName === 'WeekListSmallWidgetCard' || this.formName === 'WeekViewSmallWidgetCard';
  }

  private get isWideGridFamily(): boolean {
    return this.formName === 'WeekGridWideWidgetCard' || this.formName === 'WeekGridWideHWidgetCard';
  }

  private get isGridFamily(): boolean {
    return this.formName === 'WeekGridWidgetCard' || this.formName === 'WeekGridSmallWidgetCard' || this.isWideGridFamily;
  }

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    const params = router.getParams() as Record<string, Object> | undefined;
    this.formId = params && params.formId ? String(params.formId) : '';
    this.formName = params && params.formName ? String(params.formName) : '';
    this.useAlias = AppPrefs.isWidgetUseAlias();
    this.scrollEnabled = isWidgetScrollEnabledFor(getContext(this), this.formId);
    this.compactTodayFirst = isCompactTodayFirstFor(getContext(this), this.formId);
    this.labelSideRight = isWideGridLabelRightFor(getContext(this), this.formId);
    this.boundTableId = getWidgetTableBinding(getContext(this), this.formId);
    await this.loadTables();
    if (this.isWideGridFamily) {
      initStr(getContext(this));
      this.refreshWidePreview();
      // Android WeekGridWidePreviewLoader.observe 的 60s ticker; 数据/偏好失效由
      // 各 setter 与 onPageShow 即时重载覆盖 (ArkUI 无 InvalidationTracker 对应物)。
      this.widePreviewTicker = setInterval((): void => { this.refreshWidePreview(); }, 60000);
    }
  }

  onPageShow(): void {
    if (this.isWideGridFamily) { this.refreshWidePreview(); }
  }

  aboutToDisappear(): void {
    this.widePreviewSeq++;
    if (this.widePreviewTicker !== 0) {
      clearInterval(this.widePreviewTicker);
      this.widePreviewTicker = 0;
    }
  }

  onBackPress(): boolean {
    if (!this.showConfirmDialog) { return false; }
    this.showConfirmDialog = false;
    return true;
  }

  private wideMode(): number {
    return this.formName === 'WeekGridWideHWidgetCard' ? WIDE_MODE_HORIZONTAL : WIDE_MODE_VERTICAL;
  }

  /** 装载一帧预览并注入 LocalStorage — 序号守卫防旧帧覆盖新帧 (Android transformLatest 同义) */
  private refreshWidePreview(): void {
    if (!this.isWideGridFamily) { return; }
    if (this.formId.length === 0) {
      this.widePreviewStatus = WIDE_PREVIEW_UNAVAILABLE;
      return;
    }
    const seq: number = ++this.widePreviewSeq;
    this.widePreviewStatus = -1;
    WidgetWidePreview.load(getContext(this), this.formId, this.wideMode(), this.labelSideRight)
      .then((snapshot: WidePreviewSnapshot): void => {
        if (seq !== this.widePreviewSeq) { return; }
        widePreviewStorage.setOrCreate('loading', 0);
        widePreviewStorage.setOrCreate('hasTable', snapshot.hasTable);
        widePreviewStorage.setOrCreate('isDark', snapshot.isDark);
        widePreviewStorage.setOrCreate('schemeJson', snapshot.schemeJson);
        widePreviewStorage.setOrCreate('daysJson', snapshot.daysJson);
        widePreviewStorage.setOrCreate('periodsJson', snapshot.periodsJson);
        widePreviewStorage.setOrCreate('wideMode', snapshot.wideMode);
        widePreviewStorage.setOrCreate('labelSide', snapshot.labelSide);
        widePreviewStorage.setOrCreate('showSeparators', snapshot.showSeparators);
        widePreviewStorage.setOrCreate('wDp', WIDE_PREVIEW_W_DP);
        widePreviewStorage.setOrCreate('hDp', WIDE_PREVIEW_H_DP);
        widePreviewStorage.setOrCreate('useAlias', snapshot.useAlias);
        widePreviewStorage.setOrCreate('colorless', snapshot.colorless);
        widePreviewStorage.setOrCreate('strike', snapshot.strike);
        widePreviewStorage.setOrCreate('showDate', snapshot.showDate);
        this.widePreviewStatus = snapshot.status;
      }).catch((error: Error): void => {
        if (seq !== this.widePreviewSeq) { return; }
        console.error('WidgetEditPage: refreshWidePreview failed', error.message);
        this.widePreviewStatus = WIDE_PREVIEW_ERROR;
      });
  }

  private widePreviewMessage(): Resource {
    if (this.widePreviewStatus === WIDE_PREVIEW_NO_TABLE) { return $r('app.string.widget_create_schedule'); }
    if (this.widePreviewStatus === WIDE_PREVIEW_EMPTY) { return $r('app.string.widget_wide_grid_empty'); }
    if (this.widePreviewStatus === WIDE_PREVIEW_UNAVAILABLE) { return $r('app.string.widget_wide_grid_unavailable'); }
    if (this.widePreviewStatus === WIDE_PREVIEW_ERROR) { return $r('app.string.widget_wide_grid_preview_error'); }
    return $r('app.string.loading');
  }

  private async loadTables(): Promise<void> {
    const db = await SleepyDatabase.init(getContext(this));
    const repository = new ScheduleRepository(db);
    const all: TimeTableEntity[] = await repository.getAllTables();
    const rows: TimeTableEntity[] = [];
    for (const table of all) {
      const count: number = await repository.countCourses(table.id);
      if (count > 0) rows.push(table);
    }
    this.tables = rows;
    if (this.boundTableId !== null && !rows.some((table: TimeTableEntity): boolean => table.id === this.boundTableId)) {
      this.boundTableId = null;
    }
  }

  private async chooseBinding(tableId: number | null): Promise<void> {
    setWidgetTableBinding(getContext(this), this.formId, tableId);
    this.boundTableId = tableId;
    await WidgetUpdater.refreshAll();
    this.refreshWidePreview();
  }

  private async setAlias(value: boolean): Promise<void> {
    this.useAlias = value;
    AppPrefs.setWidgetUseAlias(value);
    await WidgetUpdater.refreshAll();
    this.refreshWidePreview();
  }

  private async setScroll(value: boolean): Promise<void> {
    this.scrollEnabled = value;
    setWidgetScrollEnabledFor(getContext(this), this.formId, value);
    await WidgetUpdater.refreshAll();
  }

  private async setCompact(value: boolean): Promise<void> {
    this.compactTodayFirst = value;
    setCompactTodayFirstFor(getContext(this), this.formId, value);
    await WidgetUpdater.refreshAll();
  }

  private async setLabelSide(right: boolean): Promise<void> {
    this.labelSideRight = right;
    setWideGridLabelRightFor(getContext(this), this.formId, right);
    await WidgetUpdater.refreshAll();
    this.refreshWidePreview();
  }

  private confirmScroll(): void {
    this.showConfirmDialog = false;
    this.setScroll(true);
  }

  build() {
    Column() {
      Stack() {
        SleepySubpageScaffold({
          title: $r('app.string.widget_edit_title'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: this.Body
        })
        this.ConfirmDialog()
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background)
  }

  @Builder
  BindingRow(label: ResourceStr, tableId: number | null, showTopSeparator: boolean = false) {
    DisplayModeOption({
      label: label,
      subtitle: '',
      selected: this.boundTableId === tableId,
      showTopSeparator: showTopSeparator,
      onSelect: (): void => { this.chooseBinding(tableId); }
    })
  }

  @Builder
  Body() {
    Scroll(this.scroller) {
      Column({ space: SettingsLayout.sectionGap }) {
        Column() {
          SettingsSectionTitle({ title: $r('app.string.widget_edit_section_schedule') });
          SettingsGroupedList() {
            this.BindingRow($r('app.string.widget_edit_default_label'), null);
            ForEach(this.tables, (table: TimeTableEntity) => {
              this.BindingRow(table.name, table.id, true);
            }, (table: TimeTableEntity): string => `${table.id}_${table.name}`)
          }
        }
        .width('100%')

        Column() {
          SettingsSectionTitle({ title: $r('app.string.widget_edit_section_alias') });
          SettingsGroupedList() {
            DisplayModeOption({
              label: $r('app.string.settings_name_original'),
              subtitle: '',
              selected: !this.useAlias,
              showTopSeparator: false,
              onSelect: (): void => { this.setAlias(false); }
            });
            DisplayModeOption({
              label: $r('app.string.settings_name_alias'),
              subtitle: '',
              selected: this.useAlias,
              showTopSeparator: true,
              onSelect: (): void => { this.setAlias(true); }
            });
          }
        }
        .width('100%')

        if (this.isCompactFamily) {
          Column() {
            SettingsSectionTitle({ title: $r('app.string.widget_edit_compact_title') });
            SettingsGroupedList() {
              DisplayModeOption({
                label: $r('app.string.widget_edit_compact_today_first'),
                subtitle: '',
                selected: this.compactTodayFirst,
                showTopSeparator: false,
                onSelect: (): void => { this.setCompact(true); }
              });
              DisplayModeOption({
                label: $r('app.string.widget_edit_compact_today_second'),
                subtitle: '',
                selected: !this.compactTodayFirst,
                showTopSeparator: true,
                onSelect: (): void => { this.setCompact(false); }
              });
            }
          }
          .width('100%')
        }

        if (this.isWideGridFamily) {
          Column({ space: SettingsLayout.headerGap }) {
            Text($r('app.string.widget_wide_grid_preview'))
              .fontSize(SettingsLayout.headingStyle.fontSize)
              .lineHeight(SettingsLayout.headingStyle.lineHeight)
              .fontWeight(SettingsLayout.headingStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface)
            Column({ space: 12 }) {
              if (this.widePreviewStatus !== WIDE_PREVIEW_READY) {
                Text(this.widePreviewMessage())
                  .fontSize(SettingsLayout.itemStyle.fontSize)
                  .lineHeight(SettingsLayout.itemStyle.lineHeight)
                  .fontColor(colors(this.isDark).onSurface)
              }
              Column() {
                Text($r(this.formName === 'WeekGridWideWidgetCard' ? 'app.string.widget_wide_grid_vertical' : 'app.string.widget_wide_grid_horizontal'))
                  .fontSize(14)
                  .lineHeight(20)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).onSurface)
                Stack() {
                  if (this.widePreviewStatus === -1) {
                    LoadingProgress()
                      .width(40).height(40)
                      .color(colors(this.isDark).primary)
                  } else if (this.widePreviewStatus === WIDE_PREVIEW_READY) {
                    WeekGridWideWidgetCard()
                  } else {
                    Text(this.widePreviewMessage())
                      .fontSize(SettingsLayout.itemStyle.fontSize)
                      .lineHeight(SettingsLayout.itemStyle.lineHeight)
                      .fontColor(colors(this.isDark).onSurface)
                  }
                }
                .width('100%')
                .aspectRatio(WIDE_PREVIEW_W_DP / WIDE_PREVIEW_H_DP)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(SettingsLayout.cardInset)
              .borderRadius(SettingsLayout.groupShapeRadius())
              .backgroundColor(SettingsLayout.groupColor(this.isDark))
              if (this.formName === 'WeekGridWideHWidgetCard') {
                SettingsGroupedList() {
                  DisplayModeOption({
                    label: $r('app.string.widget_wide_grid_left'),
                    subtitle: '',
                    selected: !this.labelSideRight,
                    showTopSeparator: false,
                    onSelect: (): void => { this.setLabelSide(false); }
                  });
                  DisplayModeOption({
                    label: $r('app.string.widget_wide_grid_right'),
                    subtitle: '',
                    selected: this.labelSideRight,
                    showTopSeparator: true,
                    onSelect: (): void => { this.setLabelSide(true); }
                  });
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }

        if (!this.isGridFamily) {
          Column() {
            SettingsSectionTitle({ title: $r('app.string.settings_widget_advanced') });
            SettingsGroupedList() {
              SettingToggleRow({
                label: $r('app.string.widget_scroll_dialog_title'),
                subtitle: $r('app.string.widget_edit_scroll_subtitle'),
                checked: this.scrollEnabled,
                showTopSeparator: false,
                onCheckedChange: (value: boolean): void => {
                  if (value) {
                    this.showConfirmDialog = true;
                  } else {
                    this.setScroll(false);
                  }
                }
              });
            }
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding(SettingsLayout.pageInset)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .onDidScroll((): void => { this.scrollY = this.scroller.currentOffset().yOffset; });
  }

  @Builder
  ConfirmDialog() {
    if (this.showConfirmDialog) {
      Column() {
        Column({ space: 16 }) {
          Text($r('app.string.widget_scroll_dialog_title'))
            .fontSize(24)
            .lineHeight(32)
            .fontColor(colors(this.isDark).onSurface);
          Text($r('app.string.widget_scroll_dialog_body'))
            .fontSize(14)
            .lineHeight(20)
            .fontColor(colors(this.isDark).onSurfaceVariant);
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.widget_scroll_dialog_confirm')),
            onConfirm: (): void => { this.confirmScroll(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.widget_scroll_dialog_cancel')),
            onDismiss: (): void => { this.showConfirmDialog = false; },
            isDark: this.isDark
          }).margin({ top: 4 })
        }
        .padding(24)
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .width('100%')
        .constraintSize({ minWidth: 280, maxWidth: 560 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 24, right: 24 })
      .backgroundColor('#66000000')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
  }

}

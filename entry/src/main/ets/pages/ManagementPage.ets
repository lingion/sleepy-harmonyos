import { router, promptAction, window } from '@kit.ArkUI';
import { TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { AppPrefs, STORAGE_KEY_NAV_DOCK } from '../utils/AppPrefs';
import { colors, SleepySpacing, SleepyShapes, SleepyTypography, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { NavDockSpec } from '../components/PillNavigationBar';
import { DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { withAlpha } from '../utils/HolidayGrey';
/**
 * 课表管理 — 对齐 Android ui/screen/manage/ManagementPage.kt (origin/main 7eacabfde)。
 * 结构: 页首大标题(随列表滚动) → 当前课表卡(含「查看全部」) → 4 张入口卡:
 * 添加课表 / 添加课程 / 作息表管理 / 备份与导出。Android 无错误文本行, 错误仅走 toast。
 * LiquidGlass dock 主题下 (对齐 Android isLiquidGlass 分支): 入口卡图标去掉 44x44
 * primaryContainer 底板直出 24dp 主色图标, 卡片右侧追加 20dp 浅色箭头 (kt:198-229)。
 */
@Reusable
@Component
export struct ManagementPage {
  private tables: TimeTableEntity[] = [];
  @State currentTable: TimeTableEntity | null = null;
  @State courseCount: number = 0;
  @State currentWeek: number = 1;
  @State errorMessage: string = '';
  @State bottomInset: number = 0;
  @StorageProp(STORAGE_KEY_NAV_DOCK) navDock: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp('sleepy_dock_theme') dockTheme: string = 'classic';
  private currentThemeKey: string = 'default';

  private repo: ScheduleRepository | null = null;
  onImportRequested?: () => void;
  onManualAddRequested?: (tableId: number) => void;
  onOpenAllTables?: () => void;

  async aboutToAppear(): Promise<void> {
    try {
      const currentWindow = await window.getLastWindow(getContext(this));
      this.bottomInset = px2vp(currentWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height);
      await AppPrefs.init(getContext(this));
      this.currentThemeKey = AppPrefs.getThemeKey();
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.reload();
    } catch (e) {
      console.error('ManagementPage: init failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_init_failed', this.errorMessage)) });
    }
  }

  async reload(): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      this.tables = await this.repo.getAllTables();
      this.currentTable = this.tables.find((table: TimeTableEntity) => table.isDefault) ?? this.tables[0] ?? null;
      if (this.currentTable) {
        const courses = await this.repo.getCourses(this.currentTable.id);
        this.courseCount = courses.length;
        this.currentWeek = DateUtils.currentWeek(this.currentTable.startDate);
      } else {
        this.courseCount = 0;
      }
    } catch (e) {
      console.error('ManagementPage: reload failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_load_failed', this.errorMessage)) });
    }
  }

  private openManualAdd(): void {
    if (!this.currentTable) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_no_table_yet')) });
      return;
    }
    if (this.onManualAddRequested) this.onManualAddRequested(this.currentTable.id);
  }

  private openAllTables(): void {
    if (this.onOpenAllTables) {
      this.onOpenAllTables();
      return;
    }
    router.pushUrl({ url: 'pages/AllTablesPage' });
  }

  build() {
    Stack() {
      Column() {
        Scroll() {
          Column({ space: SleepySpacing.md }) {
            Text($r('app.string.manage_title'))
              .fontSize(SleepyTypography.headlineMedium.fontSize)
              .lineHeight(SleepyTypography.headlineMedium.lineHeight)
              .fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onBackground)
              .width('100%');

            Row() {
              Column({ space: SleepySpacing.xs }) {
                Text($r('app.string.manage_current_table'))
                  .fontSize(14)
                  .lineHeight(20)
                  .fontWeight(600)
                  .fontColor(colors(this.isDark).primary);
                Text(this.currentTable ? this.currentTable.name : $r('app.string.manage_no_table'))
                  .fontSize(SleepyTypography.titleLarge.fontSize).fontWeight(600)
                  .lineHeight(SleepyTypography.titleLarge.lineHeight)
                  .fontColor(colors(this.isDark).onSurface);
                Text(this.currentTable
                  ? $r('app.string.table_info', this.currentTable.startDate, this.currentWeek, this.courseCount)
                  : $r('app.string.manage_no_table_hint'))
                  .fontSize(12)
                  .lineHeight(16)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }
              .layoutWeight(1)
              .padding(SleepySpacing.md)
              .alignItems(HorizontalAlign.Start)
              .onClick((): void => {
                if (this.currentTable) {
                  router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: this.currentTable.id } });
                }
              });

              Row() {
                Text($r('app.string.manage_view_all_tables'))
                  .fontSize(12).fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }
              .constraintSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? { minHeight: 44 } : { minHeight: 48 })
              .padding({ left: SleepySpacing.sm, right: SleepySpacing.sm })
              .margin(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? { top: 8, right: 8 } : { top: 4, right: 8 })
              .borderRadius(SleepyShapes.small)
              .alignItems(VerticalAlign.Center)
              .onClick((): void => { this.openAllTables(); });
            }
            .width('100%')
            .borderRadius(SleepyShapes.large)
            .backgroundColor(colors(this.isDark).surfaceContainer)
            .clip(true)
            .alignItems(VerticalAlign.Top);

            Column({ space: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 10 : SleepySpacing.sm }) {
              this.ManageCard('file_upload', $r('app.string.manage_add_table'), $r('app.string.manage_add_table_sub'), (): void => {
                router.pushUrl({ url: 'pages/imports/AddTablePage' });
              });
              this.ManageCard('add', $r('app.string.manage_manual_add'), $r('app.string.manage_manual_add_sub'), (): void => {
                this.openManualAdd();
              });
              this.ManageCard('schedule', $r('app.string.manage_period_tables'), $r('app.string.manage_period_tables_sub'), (): void => {
                router.pushUrl({ url: 'pages/PeriodTablesPage' });
              });
              this.ManageCard('share', $r('app.string.manage_export'), $r('app.string.manage_export_sub'), (): void => {
                router.pushUrl({ url: 'pages/ExportPage' });
              });
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: SleepySpacing.md, right: SleepySpacing.md, top: SleepySpacing.md, bottom: SleepySpacing.md + (this.navDock ? NavDockSpec.capsuleHeight + NavDockSpec.bottomFloat + this.bottomInset : this.bottomInset) });
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%')
      .backgroundColor(colors(this.isDark).background);

    }
    .width('100%')
    .height('100%');
  }

  @Builder
  ManageCard(icon: string, title: ResourceStr, subtitle: ResourceStr, onClick: () => void) {
    Row() {
      if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
        this.CardIcon(icon);
      } else {
        Row() {
          this.CardIcon(icon);
        }
        .width(44)
        .height(44)
        .borderRadius(SleepyShapes.medium)
        .backgroundColor(colors(this.isDark).primaryContainer)
        .justifyContent(FlexAlign.Center);
      }

      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .lineHeight(20)
          .fontWeight(600)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle)
          .fontSize(12)
          .lineHeight(16)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 14 });

      if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
        Image($r('app.media.ic_chevron_right'))
          .width(20).height(20)
          .fillColor(withAlpha(colors(this.isDark).onSurfaceVariant, 0.55))
          .margin({ left: 8 });
      }
    }
    .width('100%')
    .constraintSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? { minHeight: 68 } : {})
    .padding({
      left: SleepySpacing.md, right: SleepySpacing.md,
      top: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 14 : SleepySpacing.md,
      bottom: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 14 : SleepySpacing.md
    })
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.large)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .alignItems(VerticalAlign.Center)
    .onClick(onClick);
  }

  @Builder
  CardIcon(icon: string) {
    if (icon === 'file_upload') {
      Image($r('app.media.ic_file_upload')).width(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).height(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).fillColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? colors(this.isDark).primary : colors(this.isDark).onPrimaryContainer);
    } else if (icon === 'add') {
      Image($r('app.media.ic_add')).width(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).height(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).fillColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? colors(this.isDark).primary : colors(this.isDark).onPrimaryContainer);
    } else if (icon === 'schedule') {
      Image($r('app.media.ic_schedule')).width(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).height(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).fillColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? colors(this.isDark).primary : colors(this.isDark).onPrimaryContainer);
    } else {
      Image($r('app.media.ic_share')).width(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).height(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 22).fillColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? colors(this.isDark).primary : colors(this.isDark).onPrimaryContainer);
    }
  }
}

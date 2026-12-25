import { router, promptAction } from '@kit.ArkUI';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { AppPrefs } from '../utils/AppPrefs';
import { colors, SleepySpacing, SleepyShapes, SleepyTypography, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { SettingsLayout, MainTabTitle } from '../components/SettingsLayout';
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
  @Prop navExtra: number = 0;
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
      await AppPrefs.init(getContext(this));
      this.currentThemeKey = AppPrefs.getThemeKey();
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.reload();
    } catch (e) {
      console.error('ManagementPage: init failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_init_failed').id, this.errorMessage) });
    }
  }

  async reload(): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      // Android ManagementPage 用 viewModel.state(tables/currentTable) 的响应式流;
      // 鸿蒙 tab 组件不随路由返回重建, 必须订阅 observeAllTables 才能在
      // 新建/导入/删除课表返回后刷新当前表卡 (一次性 getAllTables 只反映挂载时快照)。
      this.observeTablesOnce();
      await this.reloadCurrent();
    } catch (e) {
      console.error('ManagementPage: reload failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_load_failed').id, this.errorMessage) });
    }
  }

  private unsubscribeTables: (() => void) | null = null;
  private unsubscribeCourses: (() => void) | null = null;
  private observedCoursesTableId: number = 0;

  /** 切回本页签时组件从复用池取出, aboutToAppear 不再触发, 周次与课程数在此重算 */
  aboutToReuse(_params: Record<string, Object>): void {
    this.reloadCurrent();
  }

  /** 课程增删不会触发课表表通知, 课程数单独订阅当前课表 */
  private observeCourseCount(tableId: number): void {
    if (!this.repo || this.observedCoursesTableId === tableId) return;
    if (this.unsubscribeCourses) {
      this.unsubscribeCourses();
      this.unsubscribeCourses = null;
    }
    this.observedCoursesTableId = tableId;
    if (tableId <= 0) return;
    this.unsubscribeCourses = this.repo.observeCourses(tableId, (courses: CourseEntity[]): void => {
      if (this.observedCoursesTableId === tableId) {
        this.courseCount = courses.length;
      }
    });
  }

  private observeTablesOnce(): void {
    if (!this.repo || this.unsubscribeTables) return;
    this.unsubscribeTables = this.repo.observeAllTables((tables: TimeTableEntity[]) => {
      this.tables = tables;
      this.currentTable = tables.find((table: TimeTableEntity) => table.isDefault) ?? tables[0] ?? null;
      this.reloadCurrent().catch((e: Error): void => {
        console.error('ManagementPage: observer reload failed', e);
      });
    });
  }

  aboutToDisappear(): void {
    if (this.unsubscribeTables) {
      this.unsubscribeTables();
      this.unsubscribeTables = null;
    }
    if (this.unsubscribeCourses) {
      this.unsubscribeCourses();
      this.unsubscribeCourses = null;
    }
    this.observedCoursesTableId = 0;
  }

  private async reloadCurrent(): Promise<void> {
    try {
      if (!this.repo) return;
      this.currentTable = this.tables.find((table: TimeTableEntity) => table.isDefault) ?? this.tables[0] ?? null;
      this.observeCourseCount(this.currentTable ? this.currentTable.id : 0);
      if (this.currentTable) {
        const courses = await this.repo.getCourses(this.currentTable.id);
        this.courseCount = courses.length;
        this.currentWeek = DateUtils.currentWeek(this.currentTable.startDate);
      } else {
        this.courseCount = 0;
      }
    } catch (e) {
      console.error('ManagementPage: reloadCurrent failed', e);
    }
  }

  private openManualAdd(): void {
    // Android SleepyNavHost.kt:1168 — onManualAdd = openAddCourseEntry(selectedTableId ?: 0L),
    // 无课表时也进入 AddCourseEntry(targetTableId=0) → AddTableScreen(addingCourses=true)。
    // 页内 canImport=false 并显示无课表提示行, 不做入口拦截。
    if (this.onManualAddRequested) this.onManualAddRequested(this.currentTable ? this.currentTable.id : 0);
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
          Column({ space: SettingsLayout.sectionGap }) {
            MainTabTitle({ title: $r('app.string.manage_title') })
              .width('100%');

            // "查看全部"叠在右上角, 不占整列宽, 下面的日期说明才能用满一行
            Stack({ alignContent: Alignment.TopEnd }) {
              Column({ space: SettingsLayout.descriptionGap }) {
                Text($r('app.string.manage_current_table'))
                  .fontSize(SleepyTypography.labelMedium.fontSize)
                  .lineHeight(SleepyTypography.labelMedium.lineHeight)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).primary);
                Text(this.currentTable ? this.currentTable.name : $r('app.string.manage_no_table'))
                  .fontSize(SleepyTypography.titleMedium.fontSize).fontWeight(600)
                  .lineHeight(SleepyTypography.titleMedium.lineHeight)
                  .padding({ right: 88 })
                  .fontColor(colors(this.isDark).onSurface);
                Text(this.currentTable
                  ? getContext(this).resourceManager.getStringSync($r('app.string.table_info').id, this.currentTable.startDate, this.currentWeek, this.courseCount)
                  : $r('app.string.manage_no_table_hint'))
                  .fontSize(12)
                  .lineHeight(16)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }
              .width('100%')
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
            .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.large)
            .backgroundColor(colors(this.isDark).surfaceContainer)
            .clip(true);

            Column({ space: SleepySpacing.sm }) {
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
          .padding({ left: SleepySpacing.md, right: SleepySpacing.md, top: SleepySpacing.md, bottom: SleepySpacing.md + this.navExtra });
        }
        .align(Alignment.TopStart)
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

      Column({ space: SettingsLayout.descriptionGap }) {
        Text(title)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle)
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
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
      top: SettingsLayout.rowInset,
      bottom: SettingsLayout.rowInset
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

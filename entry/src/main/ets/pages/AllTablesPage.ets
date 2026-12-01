/**
 * AllTablesPage — 课表列表管理
 * 完整翻译 AllTablesScreen.kt (160L)
 * 保留：isCurrent 选中态、CheckCircle icon、复制按钮(一键建副本)、Settings 按钮、
 * FilledTonalButton 新建
 */
import { router } from '@kit.ArkUI';
import { TimeTableEntity, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { AppPrefs, setCurrentTableId } from "../utils/AppPrefs";
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { currentWeek, fullDate, lastMondayDate } from '../utils/DateUtils';

@Entry
@Component
struct AllTablesPage {
  @State tables: TimeTableEntity[] = [];
  @State selectedTableId: number = 0;
  @State activeWeek: number = 1;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';

  private repo: ScheduleRepository | null = null;

  private editParams(id: number): Record<string, Object> {
    const params: Record<string, Object> = {};
    params['tableId'] = id;
    return params;
  }

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.loadTables();
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  async loadTables(): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      this.tables = await this.repo.getAllTables();
      // 确定当前选中的课表
      const current = this.tables.find(t => t.isDefault) ?? this.tables[0];
      if (current) {
        this.selectedTableId = current.id;
        this.activeWeek = currentWeek(current.startDate);
      }
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  async selectTable(id: number): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      await this.repo.setDefault(id);
      this.selectedTableId = id;
      // 持久化选中 — 对齐 Android AllTablesScreen → ScheduleViewModel.selectTable 写盘口径
      setCurrentTableId(getContext(this), id);
      const t = this.tables.find(tbl => tbl.id === id);
      if (t) this.activeWeek = currentWeek(t.startDate);
      router.back();
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  async createAndEdit(): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      // 避免名称冲突 — 等同 Android createEmptyTable 中的 while 循环
      const existingNames = this.tables.map(t => t.name);
      let idx = this.tables.length + 1;
      let name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num', idx));
      while (existingNames.includes(name)) { idx++; name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num', idx)); }
      const lastMonday = lastMondayDate();
      const newTable = new TimeTableEntity({
        name: name,
        startDate: fullDate(lastMonday),
        isDefault: this.tables.length === 0,
        timeJson: DEFAULT_TIME_JSON
      });
      const id = await this.repo.insertTable(newTable);
      await this.loadTables();
      // 跳转编辑新表
      router.pushUrl({ url: 'pages/EditTablePage', params: this.editParams(id) });
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  /**
   * 一键复制课表 — 对齐 Android AllTablesScreen.kt:149-157 → duplicateTable:
   * 建副本(命名自动顺延)后刷新列表; 不接管默认表也不切当前选中。
   */
  async duplicateTableAndRefresh(id: number): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      await this.repo.duplicateTable(id);
      await this.loadTables();
    } catch (e) {
      console.error('AllTablesPage: duplicateTable failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  build() {
    Column() {
      if (this.errorMessage) {
        Text(this.errorMessage).fontSize(13).fontColor(colors(this.isDark).error).padding(16);
      }
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.all_tables'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      // ── 课表列表 ──
      List({ space: 12 }) {
        ListItem() { Row().height(4); }

        ForEach(this.tables, (table: TimeTableEntity) => {
          ListItem() {
            this.TableRow(table);
          };
        }, (table: TimeTableEntity) => `at-${table.id}`);

        // 新建按钮
        ListItem() {
          Row() {
            Text('+').fontSize(20).fontColor(colors(this.isDark).onPrimary).fontWeight(FontWeight.Bold);
            Text($r('app.string.all_tables_new')).fontSize(15).fontColor(colors(this.isDark).onPrimary).fontWeight(FontWeight.Medium);
          }
          .width('100%').height(52)
          .justifyContent(FlexAlign.Center)
          .borderRadius(18)
          .backgroundColor(colors(this.isDark).primary)
          .onClick(() => this.createAndEdit());
        };

        ListItem() { Row().height(16); }
      }
      .layoutWeight(1)
      .padding({ left: 16, right: 16 });
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  // ── TableRow (Kotlin: itemsIndexed 中的 Row) ──
  @Builder TableRow(table: TimeTableEntity) {
    Row() {
      if (table.id === this.selectedTableId) {
        Text('✓')
          .fontSize(16).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).primary)
          .width(24).height(24)
          .textAlign(TextAlign.Center);
      } else {
        Row()
          .width(24).height(24)
          .borderRadius(12)
          .backgroundColor(colors(this.isDark).outlineVariant);
      }

      // 课表名称 + 副标题
      Column() {
        Text(table.name)
          .fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface);
        Text(
          table.id === this.selectedTableId
            ? getContext(this).resourceManager.getStringSync($r('app.string.pg_current_week_short', this.activeWeek))
            : getContext(this).resourceManager.getStringSync($r('app.string.pg_table_start_date_long', table.startDate))
        )
          .fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 });

      // 复制按钮 — 对齐 Android AllTablesScreen.kt:149-157 每行 ContentCopy IconButton
      // → ScheduleViewModel.duplicateTable 一键建副本(命名自动顺延, 不切选中)
      Image($r('sys.symbol.square_on_square_fill'))
        .width(20).height(20)
        .fillColor(colors(this.isDark).onSurfaceVariant)
        .padding(8)
        .onClick(() => {
          this.duplicateTableAndRefresh(table.id);
        });

      // 设置按钮
      Image($r('sys.symbol.gearshape'))
        .width(20).height(20)
        .fillColor(colors(this.isDark).onSurfaceVariant)
        .padding(8)
        .onClick(() => {
          router.pushUrl({
            url: 'pages/EditTablePage',
            params: this.editParams(table.id)
          });
        });
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor(table.id === this.selectedTableId ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
    .onClick(() => {
      if (!(table.id === this.selectedTableId)) this.selectTable(table.id);
    });
  }
}
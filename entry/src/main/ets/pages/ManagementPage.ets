import { TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { AppPrefs } from '../utils/AppPrefs';
import { colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { ImportSheet } from '../components/ImportSheet';
import { promptAction } from '@kit.ArkUI';

/**
 * ManagementPage — "课表管理" 页 (Tab 3)
 * 复刻 Android ManagementPage.kt: ManageCard 风格 (44dp 圆角图标方块 + 标题/副标题, 整行可点击)。
 * 4 个入口: 导入 / 新建 / 手动添加 / 编辑当前。
 */
@Component
export struct ManagementPage {
  private tables: TimeTableEntity[] = [];
  @State currentTable: TimeTableEntity | null = null;
  @State courseCount: number = 0;
  @State currentWeek: number = 1;
  @State errorMessage: string = '';
  @State showImportSheet: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';

  private repo: ScheduleRepository | null = null;
  onImportRequested?: () => void;
  onCreateRequested?: (tableId: number) => void;
  onManualAddRequested?: (tableId: number) => void;
  onEditRequested?: (tableId: number) => void;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.currentThemeKey = AppPrefs.getThemeKey();
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.reload();
    } catch (e) {
      console.error('ManagementPage: init failed', e);
      const msg = e instanceof Error ? e.message : String(e);
      this.errorMessage = msg;
      promptAction.showToast({ message: `初始化失败: ${msg}` });
    }
  }

  async reload(): Promise<void> {
    try {
      if (!this.repo) throw new Error('课表数据尚未加载');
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
      const msg = e instanceof Error ? e.message : String(e);
      this.errorMessage = msg;
      promptAction.showToast({ message: `加载失败: ${msg}` });
    }
  }

  // 复刻 Android onCreateNewTableRequested → ScheduleViewModel.createEmptyTable(commitSelection=false)
  // 名称用 default_table_with_num="默认%1$d"，重名则自增；startDate=上周一；仅当无表时 isDefault=true
  private async createTable(): Promise<void> {
    try {
      if (!this.repo) throw new Error('课表数据尚未加载');
      const existingNames = this.tables.map((t: TimeTableEntity): string => t.name);
      let index = this.tables.length + 1;
      let name = `默认${index}`;
      while (existingNames.includes(name)) {
        index++;
        name = `默认${index}`;
      }
      const table = new TimeTableEntity();
      table.name = name;
      table.startDate = DateUtils.fullDate(DateUtils.lastMonday());
      table.isDefault = this.tables.length === 0;
      const id = await this.repo.insertTable(table);
      await this.reload();
      if (this.onCreateRequested) this.onCreateRequested(id);
    } catch (e) {
      console.error('ManagementPage: createTable failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: `创建失败: ${this.errorMessage}` });
    }
  }

  private openManualAdd(): void {
    if (!this.currentTable) {
      promptAction.showToast({ message: '请先新建或导入一张课表' });
      return;
    }
    if (this.onManualAddRequested) this.onManualAddRequested(this.currentTable.id);
  }

  private openEdit(): void {
    if (!this.currentTable) {
      promptAction.showToast({ message: '请先新建或导入一张课表' });
      return;
    }
    if (this.onEditRequested) this.onEditRequested(this.currentTable.id);
  }

  build() {
    Stack() {
      Column() {
        // 标题 (对齐 Android headlineMedium)
        Text('课表管理')
          .fontSize(26)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onBackground)
          .width('100%')
          .padding({ left: 16, right: 16, top: 20, bottom: 4 });

        Scroll() {
          Column({ space: 16 }) {
            // ── 当前课表摘要卡 ──
            if (this.currentTable) {
              Column() {
                Text('当前课表')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(colors(this.isDark).primary);
                Text(this.currentTable.name)
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(colors(this.isDark).onSurface)
                  .margin({ top: 6 });
                Text(`开始日期: ${this.currentTable.startDate}  |  第${this.currentWeek}周  |  ${this.courseCount}门课`)
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .margin({ top: 6 });
              }
              .width('100%')
              .padding(16)
              .backgroundColor(colors(this.isDark).surfaceContainer)
              .borderRadius(20);
            }

            // ── 4 个 ManageCard (整行可点击, 图标方块 + 标题/副标题) ──
            Column({ space: 12 }) {
              this.ManageCard('square_and_arrow_up', '导入课表', '从文件 / 文本 / CSV 导入课表', () => { this.showImportSheet = true; });
              this.ManageCard('sparkles', '新建课表', '创建一张空白课表，手动添加课程', () => { this.createTable(); });
              this.ManageCard('plus', '手动添加课程', '直接添加一门课程到当前课表', () => { this.openManualAdd(); });
              this.ManageCard('square_and_pencil', '编辑当前课表', '编辑当前课表名称、日期、节次时间', () => { this.openEdit(); });
            }

            if (this.errorMessage) {
              Text(this.errorMessage).fontSize(13).fontColor(colors(this.isDark).error).padding(12);
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: 24 });
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%');

      // ── 导入弹窗 ──
      if (this.showImportSheet) {
        ImportSheet({
          visible: true,
          isDark: this.isDark,
          onDismiss: () => { this.showImportSheet = false; },
          onJwImport: () => {
            this.showImportSheet = false;
            if (this.onImportRequested) this.onImportRequested();
          },
          onImported: () => {
            this.showImportSheet = false;
            this.reload();
          }
        });
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  // ManageCard: 44dp 圆角图标方块(primaryContainer底) + 标题/副标题, 整行 onClick
  @Builder
  ManageCard(symbol: string, title: string, subtitle: string, onClick: () => void) {
    Row() {
      Row() {
        SymbolGlyph($r(`sys.symbol.${symbol}`))
          .fontSize(22)
          .fontColor([colors(this.isDark).onPrimaryContainer]);
      }
      .width(44)
      .height(44)
      .borderRadius(14)
      .backgroundColor(colors(this.isDark).primaryContainer)
      .justifyContent(FlexAlign.Center);

      Column() {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle)
          .fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ top: 2 });
      }
      .layoutWeight(1)
      .margin({ left: 14 });
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .onClick(() => { onClick(); });
  }
}

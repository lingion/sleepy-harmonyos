/**
 * AllTablesPage — 课表列表管理
 * 完整翻译 AllTablesScreen.kt (160L)
 * 保留：isCurrent 选中态、CheckCircle icon、复制按钮(一键建副本)、Settings 按钮、
 * FilledTonalButton 新建
 */
import { router, promptAction } from '@kit.ArkUI';
import { TimeTableEntity, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { AppPrefs, setCurrentTableId } from "../utils/AppPrefs";
import { WakeUpColorScheme, SleepyThemeContext, SleepyShapes, SleepyTypography, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';
import { currentWeek, fullDate, fullTimestamp, lastMondayDate } from '../utils/DateUtils';
import { isTableNameTaken, suggestUniqueName } from '../utils/TimeTableUtils';
import { JwImportDraftCodec } from '../jw/JwImportDraft';
import { JwSchoolInfo } from '../jw/JwSchoolInfo';
import { JwImportViewModel } from '../jw/JwImportViewModel';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { PageStateView } from '../components/PageStateView';
import { CopyNameDialog } from '../components/CopyNameDialog';
import { util } from '@kit.ArkTS';

@Entry
@Component
struct AllTablesPage {
  @State scrollY: number = 0;
  /** 首次读库完成前不显示空态 */
  @State loaded: boolean = false;
  private scroller: Scroller = new Scroller();
  @State tables: TimeTableEntity[] = [];
  @State selectedTableId: number = 0;
  @State activeWeek: number = 1;
  @State cardWidth: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) private dockTheme: string = 'classic';
  private currentThemeKey: string = 'default';

  private repo: ScheduleRepository | null = null;
  private periodTableNames: string[] = [];
  private catalog: JwSchoolInfo[] = [];
  @State copyTarget: TimeTableEntity | null = null;
  @State copyName: string = '';
  @State copying: boolean = false;
  /** 新建进行中, 防止连点建出多张课表 */
  private creating: boolean = false;

  private editParams(id: number, previousDefaultId: number = 0, pendingNew: boolean = false): Record<string, Object> {
    const params: Record<string, Object> = {};
    params['tableId'] = id;
    params['previousDefaultId'] = previousDefaultId;
    params['pendingNewTable'] = pendingNew;
    return params;
  }

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.loadCatalog();
      await this.loadTables();
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.showError(e);
    }
  }

  private async loadCatalog(): Promise<void> {
    try {
      const rawfileData = getContext(this).resourceManager.getRawFileContentSync('schools.json');
      const jsonText = new util.TextDecoder('utf-8').decode(rawfileData);
      this.catalog = JwImportViewModel.parseSchoolsJson(jsonText);
    } catch (e) {
      // 清单只决定「从教务更新」入口是否显示, 读取失败不得连累课表列表
      console.error('AllTablesPage: loadCatalog failed', e);
    }
  }

  /** 异常原文只进日志, 界面给本地化文案 */
  private showError(e: Object): void {
    console.error('AllTablesPage: operation failed', e);
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_op_failed')) });
  }

  /** 返回键先关复制命名框, 复制进行中不离开 */
  onBackPress(): boolean {
    if (this.copyTarget === null) return false;
    if (!this.copying) { this.copyTarget = null; }
    return true;
  }

  onPageShow(): void {
    if (this.repo !== null) { this.loadTables(); }
  }

  async loadTables(): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      this.tables = await this.repo.getAllTables();
      this.loaded = true;
      this.periodTableNames = (await this.repo.getAllPeriodTables()).map((p: PeriodTableEntity): string => p.name);
      // 确定当前选中的课表
      const persistedId: number | null = AppPrefs.getCurrentTableId();
      const current = this.tables.find((table: TimeTableEntity): boolean => table.id === persistedId)
        ?? this.tables.find(t => t.isDefault) ?? this.tables[0];
      if (current) {
        this.selectedTableId = current.id;
        this.activeWeek = currentWeek(current.startDate);
      }
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.showError(e);
    }
  }

  private sourceVerified(table: TimeTableEntity): boolean {
    return JwImportDraftCodec.schoolFromSourceJson(
      table.jwSchoolSourceJson, this.catalog, table.jwSchoolSourceVerified
    ) !== null;
  }

  private updateParams(id: number): Record<string, Object> {
    const params: Record<string, Object> = {};
    params['targetTableId'] = id;
    params['updateTable'] = true;
    return params;
  }

  async selectTable(id: number): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      // 持久化选中 — 对齐 Android AllTablesScreen → ScheduleViewModel.selectTable 写盘口径。
      // 必须早于 setDefault: 后者同步通知课表页观察者, 观察者此时就会读持久选择。
      const previousId = this.selectedTableId;
      setCurrentTableId(getContext(this), id);
      try {
        await this.repo.setDefault(id);
      } catch (e) {
        if (previousId > 0) { setCurrentTableId(getContext(this), previousId); }
        throw new Error(e instanceof Error ? e.message : String(e));
      }
      this.selectedTableId = id;
      const t = this.tables.find(tbl => tbl.id === id);
      if (t) this.activeWeek = currentWeek(t.startDate);
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.showError(e);
    }
  }

  async createAndEdit(): Promise<void> {
    if (this.creating) return;
    this.creating = true;
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      // 避免名称冲突 — 等同 Android createEmptyTable 中的 while 循环
      const existingNames = this.tables.map(t => t.name);
      let idx = this.tables.length + 1;
      let name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, idx);
      while (existingNames.includes(name)) { idx++; name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, idx); }
      const lastMonday = lastMondayDate();
      const previousDefaultId = this.tables.find(t => t.isDefault)?.id ?? 0;
      const newTable = new TimeTableEntity({
        name: name,
        startDate: fullDate(lastMonday),
        isDefault: this.tables.length === 0,
        timeJson: DEFAULT_TIME_JSON
      });
      const id = await this.repo.insertTable(newTable);
      await this.loadTables();
      // 跳转编辑新表
      router.pushUrl({ url: 'pages/EditTablePage', params: this.editParams(id, previousDefaultId, true) });
    } catch (e) {
      console.error('AllTablesPage: error', e);
      this.showError(e);
    } finally {
      this.creating = false;
    }
  }

  /**
   * 一键复制课表 — 对齐 Android AllTablesScreen.kt:149-157 → duplicateTable:
   * 建副本(命名自动顺延)后刷新列表; 不接管默认表也不切当前选中。
   */
  private suggestCopyName(table: TimeTableEntity): void {
    this.copyName = suggestUniqueName(
      table.name,
      this.tables.map((item: TimeTableEntity): string => item.name),
      this.periodTableNames
    );
    this.copyTarget = table;
  }

  private copyNameTaken(): boolean {
    const candidate = this.copyName.trim();
    return candidate.length > 0 && isTableNameTaken(
      candidate,
      this.tables.map((item: TimeTableEntity): string => item.name),
      this.periodTableNames
    );
  }

  async duplicateNamedTableAndRefresh(): Promise<void> {
    if (this.copying || this.copyTarget === null) return;
    const target = this.copyTarget;
    this.copying = true;
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      const newId = await this.repo.duplicateTable(target.id, this.copyName.trim());
      if (newId > 0) {
        this.copyTarget = null;
      } else {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_copy_failed')) });
      }
      await this.loadTables();
    } catch (e) {
      console.error('AllTablesPage: duplicateTable failed', e);
      this.showError(e);
    } finally {
      this.copying = false;
    }
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.all_tables'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%').height('100%')

      if (this.copyTarget !== null) {
        CopyNameDialog({
          title: getContext(this).resourceManager.getStringSync($r('app.string.all_tables_duplicate')),
          name: this.copyName,
          nameLabel: getContext(this).resourceManager.getStringSync($r('app.string.edit_table_name')),
          nameTaken: this.copyNameTaken(),
          isDark: this.isDark,
          confirmEnabled: !this.copying,
          onNameChange: (value: string): void => { this.copyName = value; },
          onConfirm: (): void => { this.duplicateNamedTableAndRefresh(); },
          onDismiss: (): void => { if (!this.copying) { this.copyTarget = null; } }
        })
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder
  PageBody() {
    Column() {
      // ── 课表列表 ──
      List({ space: 12, scroller: this.scroller }) {
        ListItem() { Row().height(4); }

        if (this.loaded && this.tables.length === 0) {
          ListItem() {
            PageStateView({ message: $r('app.string.all_tables_empty') });
          }
        }

        ForEach(this.tables, (table: TimeTableEntity) => {
          ListItem() {
            this.TableRow(table);
          };
        }, (table: TimeTableEntity) => `at-${table.id}-${table.name}-${table.startDate}-${table.createdAt}-${table.jwSchoolSourceVerified}-${table.jwSchoolSourceJson}`);

        ListItem() { Row().height(16); }
      }
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });

      // 新建按钮固定在底部用主色, 与节次表列表一致
      Column() {
        Row() {
          // Android: Icon(Icons.Outlined.Add) 无 size 覆盖 → IconDefaults.Size = 24dp
          Image($r('app.media.ic_add'))
            .width(24).height(24)
            .fillColor(colors(this.isDark).onPrimary)
            .margin({ right: 8 });
          Text($r('app.string.all_tables_new')).fontSize(14).lineHeight(20).fontColor(colors(this.isDark).onPrimary).fontWeight(FontWeight.Medium);
        }
        // ButtonDefaults.MinHeight = ButtonSmallTokens 40dp, contentPadding h24 v8
        .width('100%').constraintSize({ minHeight: 40 })
        .padding({ left: 24, right: 24, top: 8, bottom: 8 })
        .justifyContent(FlexAlign.Center)
        .borderRadius(SleepyShapes.large)
        .backgroundColor(colors(this.isDark).primary)
        .onClick(() => this.createAndEdit());
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 });
    }
    .width('100%').height('100%');
  }

  private minimumTitleWidth(table: TimeTableEntity): number {
    const measured: SizeOptions = this.getUIContext().getMeasureUtils().measureTextSize({
      textContent: table.name, fontSize: SleepyTypography.titleMedium.fontSize, fontWeight: 600
    });
    return Math.min(56, px2vp(Number(measured.width)));
  }

  private markerSize(table: TimeTableEntity): number {
    return this.cardWidth - 28 >= 24 + 12 + this.minimumTitleWidth(table) + 144 ? 24 : 20;
  }

  private actionsBelow(table: TimeTableEntity): boolean {
    return this.cardWidth > 0 && this.cardWidth - 28 < this.markerSize(table)
      + (this.markerSize(table) === 24 ? 12 : 8) + this.minimumTitleWidth(table) + 144;
  }

  @Builder TableRow(table: TimeTableEntity) {
    Column() {
      if (this.actionsBelow(table)) {
        this.TableIdentity(table);
        Row() {
          this.TableActions(table);
        }.width('100%').justifyContent(FlexAlign.End);
      } else {
        Row() {
          Column() { this.TableIdentity(table); }.layoutWeight(1);
          this.TableActions(table);
        }.width('100%').alignItems(VerticalAlign.Center);
      }
      if (table.createdAt > 0) {
        Text(getContext(this).resourceManager.getStringSync(
          $r('app.string.table_created_at').id, fullTimestamp(new Date(table.createdAt))))
          .fontSize(12)
          .lineHeight(16)
          .opacity(table.id === this.selectedTableId ? 0.8 : 1)
          .fontColor(table.id === this.selectedTableId ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
          .margin({ left: this.markerSize(table) + (this.markerSize(table) === 24 ? 12 : 8), top: 4 });
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.large)
    .backgroundColor(table.id === this.selectedTableId ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
    .onAreaChange((_oldArea: Area, newArea: Area): void => { this.cardWidth = Number(newArea.width); })
    .onClick(() => {
      if (!(table.id === this.selectedTableId)) this.selectTable(table.id);
    });
  }

  @Builder TableIdentity(table: TimeTableEntity) {
    Row() {
        if (table.id === this.selectedTableId) {
          Image($r('app.media.ic_check_circle'))
            .width(this.markerSize(table)).height(this.markerSize(table))
            .fillColor(colors(this.isDark).primary);
        } else {
          Row()
            .width(this.markerSize(table)).height(this.markerSize(table))
            // AllTablesScreen.kt:172-177 — clip(shapes.medium)=12dp, LiquidGlass 分支 FlClashGlassShape(12f)
            // 两种主题恒 12, 不是 markerSize/2
            .borderRadius(12)
            .backgroundColor(colors(this.isDark).outlineVariant);
        }

        Column() {
          Text(table.name)
            .fontSize(SleepyTypography.titleMedium.fontSize).lineHeight(SleepyTypography.titleMedium.lineHeight).fontWeight(600)
            .fontColor(table.id === this.selectedTableId ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurface)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
          Text(
            table.id === this.selectedTableId
              ? getContext(this).resourceManager.getStringSync($r('app.string.current_table_week').id, this.activeWeek)
              : getContext(this).resourceManager.getStringSync($r('app.string.table_start_date').id, table.startDate)
          )
            .fontSize(12)
            .lineHeight(16)
            .opacity(table.id === this.selectedTableId ? 0.8 : 1)
            .fontColor(table.id === this.selectedTableId ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: this.markerSize(table) === 24 ? 12 : 8 });
    }.width('100%').alignItems(VerticalAlign.Center);
  }

  @Builder TableActions(table: TimeTableEntity) {
        Row({ space: 8 }) {
          Image($r('app.media.ic_content_copy'))
            .width(48).height(48)
            .fillColor(table.id === this.selectedTableId ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
            .padding(14)
            .accessibilityText($r('app.string.all_tables_duplicate'))
            .onClick(() => { this.suggestCopyName(table); });

          if (this.sourceVerified(table)) {
            Image($r('app.media.ic_refresh'))
              .width(48).height(48)
              .fillColor(table.id === this.selectedTableId ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
              .padding(14)
              .accessibilityText($r('app.string.update_from_jw'))
              .onClick(() => {
                router.pushUrl({ url: 'pages/imports/JwImportPage', params: this.updateParams(table.id) });
              });
          }

          Image($r('app.media.ic_settings'))
            .width(48).height(48)
            .accessibilityText($r('app.string.action_settings'))
            .fillColor(table.id === this.selectedTableId ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
            .padding(14)
            .onClick(() => {
              router.pushUrl({ url: 'pages/EditTablePage', params: this.editParams(table.id) });
            });
        }
        .alignItems(VerticalAlign.Center);
  }
}

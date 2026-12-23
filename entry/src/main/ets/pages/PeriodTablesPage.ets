/**
 * PeriodTablesPage — 独立时间节次表管理页
 * 对齐 Android ui/screen/mine/PeriodTablesScreen.kt (187 行)
 *
 * 列表显示各作息表 + "已绑定 N 张课表"; 每行两个图标按钮: 编辑 / 复制。
 * 底部一个「新建作息表」按钮。
 *
 * v1.0.56 T7: 删除入口迁至编辑页底部 — 本页不持有删除弹窗。
 * v1.0.56 T8: 复制先命名, 确认后才落库; 复制成功留在管理页。
 */
import { router, promptAction, window } from '@kit.ArkUI';
import { TimeTableEntity } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, SleepyShapes, SleepyTypography, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { CopyNameDialog } from '../components/CopyNameDialog';
import { isTableNameTaken, suggestUniqueName } from '../utils/TimeTableUtils';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { SettingsGroupedList, SettingsListRow } from '../components/SettingsLayout';
import { GlasmioIsolatedIconButton } from '../components/SettingsCards';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';

// 名称工具已上移 utils/TimeTableUtils.ets (仓储层 duplicateTable 也要用, 避免 model→pages
// 层次倒挂与循环依赖); 这里保留再导出, EditTablePage 的既有 import 路径不变。
export { isTableNameTaken, suggestUniqueName };

@Entry
@Component
struct PeriodTablesPage {
  @State periodTables: PeriodTableEntity[] = [];
  @State tables: TimeTableEntity[] = [];
  /** 复制目标 id, 0 = 当前没有复制目标 */
  @State copyTargetId: number = 0;
  @State copyName: string = '';
  @State copying: boolean = false;
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** SettingsListRow(Glasmio)/SettingsPreferenceEntry @Consume 宿主链 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** 手势导航条高度 — Android navigationBarsPadding 同语义 */
  @State bottomInset: number = 0;

  private repo: ScheduleRepository | null = null;
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    try {
      // Previewer 二次 push 页面时 getWindowAvoidArea 可能抛 UI execution context not found,
      // 真机正常; 失败回落 0 (Android 无手势条时 navigationBars inset=0 同语义)。
      try {
        const currentWindow = await window.getLastWindow(getContext(this));
        this.bottomInset = px2vp(currentWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height);
      } catch (e) {
        this.bottomInset = 0;
      }
      await AppPrefs.init(getContext(this));
      const themeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, themeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.loadAll();
    } catch (e) {
      console.error('PeriodTablesPage: error', e);
      this.showError(e);
    }
  }

  /** 返回键先关复制命名框 */
  onBackPress(): boolean {
    if (this.copyTargetId <= 0) return false;
    if (!this.copying) {
      this.copyTargetId = 0;
      this.copyName = '';
    }
    return true;
  }

  /** 从编辑页返回时刷新列表 (ArkUI 页面再次显示触发) */
  onPageShow(): void {
    if (this.repo !== null) {
      this.loadAll();
    }
  }

  async loadAll(): Promise<void> {
    try {
      if (!this.repo) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
      }
      this.periodTables = await this.repo.getAllPeriodTables();
      this.tables = await this.repo.getAllTables();
    } catch (e) {
      console.error('PeriodTablesPage: error', e);
      this.showError(e);
    }
  }

  private showError(e: Object): void {
    promptAction.showToast({ message: e instanceof Error ? e.message : String(e) });
  }

  /** 绑定数 = time_tables 里 periodTableId 指向本表的行数 (同 Android boundCount 口径) */
  private boundCount(periodTableId: number): number {
    let count = 0;
    for (const t of this.tables) {
      if (t.periodTableId === periodTableId) {
        count++;
      }
    }
    return count;
  }

  private tableNames(): string[] {
    return this.tables.map((t: TimeTableEntity): string => t.name);
  }

  private periodTableNames(): string[] {
    return this.periodTables.map((p: PeriodTableEntity): string => p.name);
  }

  /** 复制目标名是否已被占用 */
  private copyNameTaken(): boolean {
    const candidate = this.copyName.trim();
    return candidate !== '' &&
      isTableNameTaken(candidate, this.tableNames(), this.periodTableNames());
  }

  /** 打开某张作息表的编辑页 */
  private openEdit(periodTableId: number): void {
    const params: Record<string, Object> = {};
    params['periodTableId'] = periodTableId;
    router.pushUrl({ url: 'pages/PeriodTableEditPage', params: params });
  }

  /**
   * v1.0.56 T8: 复制先命名 — 先算出顺延建议名, 再弹命名框;
   * 确认后才落库, 复制成功留在管理页。
   */
  private startCopy(periodTable: PeriodTableEntity): void {
    const suggested = suggestUniqueName(
      periodTable.name, this.tableNames(), this.periodTableNames());
    this.copyTargetId = periodTable.id;
    this.copyName = suggested;
  }

  private async confirmCopy(): Promise<void> {
    if (this.copying) return;
    try {
      if (!this.repo) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
      }
      const candidate = this.copyName.trim();
      // 撞名拦截 — 不落库 (等同 Android copyPeriodTableAs 撞名返回 -2, 静默留在弹窗;
      // PeriodTablesScreen.kt:236-243 确认回调只在 newId>0 时关弹窗, 无 toast)
      if (this.copyNameTaken()) {
        return;
      }
      this.copying = true;
      const newId = await this.repo.copyPeriodTableAs(this.copyTargetId, candidate);
      if (newId > 0) {
        this.copyTargetId = 0;
        this.copyName = '';
        await this.loadAll();
      } else {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_period_copy_failed')) });
      }
    } catch (e) {
      console.error('PeriodTablesPage: error', e);
      this.showError(e);
    } finally {
      this.copying = false;
    }
  }

  /** 新建作息表 — 进入编辑页(不带 id = 新建模式) */
  private createNew(): void {
    router.pushUrl({ url: 'pages/PeriodTableEditPage' });
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.all_period_tables'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%').height('100%');

      // ── 复制命名对话框 ──
      if (this.copyTargetId > 0) {
        CopyNameDialog({
          title: getContext(this).resourceManager.getStringSync($r('app.string.period_table_copy_dialog_title')),
          name: this.copyName,
          nameLabel: getContext(this).resourceManager.getStringSync($r('app.string.period_table_name_label')),
          nameTaken: this.copyNameTaken(),
          isDark: this.isDark,
          confirmEnabled: !this.copying,
          onNameChange: (value: string) => { this.copyName = value; },
          onConfirm: () => { this.confirmCopy(); },
          onDismiss: () => {
            this.copyTargetId = 0;
            this.copyName = '';
          }
        });
      }
    }
    .width('100%').height('100%');
  }

  @Builder
  PageBody() {
    Column() {
      // ── 作息表列表 ──
      List({ space: 12, scroller: this.scroller }) {
          ForEach(this.periodTables, (periodTable: PeriodTableEntity) => {
            ListItem() {
              this.PeriodTableRow(periodTable);
            };
          }, (periodTable: PeriodTableEntity) => `pt-${periodTable.id}-${periodTable.name}-${this.boundCount(periodTable.id)}`);

        }
        .layoutWeight(1)
        .padding({ top: 16, bottom: 16 })
        .onDidScroll((): void => {
          this.scrollY = this.scroller.currentOffset().yOffset;
        });

        // ── 新建作息表 ──
        // Android SleepyGlassActionButton (PeriodTablesScreen.kt:206-219 → GlasmioChromeBridge.kt:458-499)
        // Material 分支 = Button 默认: MinHeight 40 (ButtonSmallTokens, javap 实测) + ContentPadding h24 v8;
        // Icon 无 size 覆盖 = 24; 文本 labelLarge 14 Medium; 形状 Buttons.shape = large 16; primary/onPrimary。
        // 外层 modifier = fillMaxWidth + navigationBarsPadding + vertical padding Spacing.sm 12。
        Row({ space: 8 }) {
          Image($r('app.media.ic_add'))
            .width(24).height(24).fillColor(colors(this.isDark).onPrimary);
          Text($r('app.string.period_table_new'))
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .lineHeight(SleepyTypography.labelLarge.lineHeight)
            .fontColor(colors(this.isDark).onPrimary).fontWeight(FontWeight.Medium);
        }
        .width('100%').constraintSize({ minHeight: 40 })
        .padding({ left: 24, right: 24, top: 8, bottom: 8 })
        .margin({ top: 12, bottom: 12 + this.bottomInset })
        .justifyContent(FlexAlign.Center)
        .borderRadius(SleepyShapes.large)
        .backgroundColor(colors(this.isDark).primary)
        .onClick(() => { this.createNew(); });
    }
    .width('100%').height('100%').padding({ left: 16, right: 16 })
    .backgroundColor(colors(this.isDark).background);
  }

  // ── 作息表行 (名称 + 绑定数 + 编辑 + 复制) ──
  @Builder
  PeriodTableRow(periodTable: PeriodTableEntity) {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      // Glasmio (kt:134-160): 每行独立 SettingsGroupedList{ SettingsListRow(
      //   title=pt.name, subtitle=bound_count, onClick=openEdit,
      //   trailing=Row(spacedBy xs8){ IsolatedIcon(Edit)+IsolatedIcon(ContentCopy) },
      //   showTopSeparator=false, showDisclosure=false) }
      SettingsGroupedList() {
        SettingsListRow({
          title: periodTable.name,
          subtitle: getContext(this).resourceManager.getStringSync($r('app.string.period_table_bound_count').id, this.boundCount(periodTable.id)),
          showTopSeparator: false,
          showDisclosure: 0,
          hasOnClick: true,
          onActivated: (): void => { this.openEdit(periodTable.id); },
          trailing: (): void => { this.GlassRowActions(periodTable); },
          hasTrailing: true
        })
      }
    } else {
    Row() {
      Column() {
        Text(periodTable.name)
          .fontSize(14).lineHeight(20).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface);
        Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_bound_count').id, this.boundCount(periodTable.id)))
          .fontSize(12)
          .lineHeight(16)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1);

      // 编辑
      Image($r('app.media.ic_edit'))
        .width(48).height(48)
        .fillColor(colors(this.isDark).onSurfaceVariant)
        .padding(12)
        .accessibilityText($r('app.string.edit_table_title'))
        .onClick(() => { this.openEdit(periodTable.id); });

      // 复制
      Image($r('app.media.ic_content_copy'))
        .width(48).height(48)
        .fillColor(colors(this.isDark).onSurfaceVariant)
        .padding(12).margin({ left: 8 })
        .accessibilityText($r('app.string.period_table_copy'))
        .onClick(() => { this.startCopy(periodTable); });
    }
    .width('100%')
    .padding(16)
    .borderRadius(SleepyShapes.large)
    .backgroundColor(colors(this.isDark).surfaceContainer);
    }
  }

  /** Glasmio 行尾 — kt:141-158 Row(spacedBy Spacing.xs=8){ IsolatedIcon(Edit)+IsolatedIcon(ContentCopy) } */
  @Builder
  GlassRowActions(periodTable: PeriodTableEntity) {
    Row({ space: 8 }) {
      GlasmioIsolatedIconButton({
        icon: $r('app.media.ic_edit'),
        contentDesc: $r('app.string.edit_table_title'),
        onActivated: (): void => { this.openEdit(periodTable.id); }
      })
      GlasmioIsolatedIconButton({
        icon: $r('app.media.ic_content_copy'),
        contentDesc: $r('app.string.period_table_copy'),
        onActivated: (): void => { this.startCopy(periodTable); }
      })
    }
    .alignItems(VerticalAlign.Center)
  }
}

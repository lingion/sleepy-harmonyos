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
import { router, promptAction } from '@kit.ArkUI';
import { TimeTableEntity } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { CopyNameDialog } from '../components/CopyNameDialog';

/**
 * 名称是否已被占用 — 课表与作息表全域互斥(用户 2026-09-16: 整个系统不能有相同名称)。
 *
 * 等同 Android TimeTableUtils.isTableNameTaken 的简化形态:
 * 名字在课表名列表或作息表名列表里已存在(忽略大小写)就返回 true。
 * 纯函数 — 名单由调用方查好传入, 本函数零库访问。
 */
export function isTableNameTaken(
  name: string,
  existingTableNames: string[],
  existingPeriodTableNames: string[]
): boolean {
  const candidate = name.trim();
  if (candidate === '') {
    return false;
  }
  const lower = candidate.toLowerCase();
  for (const n of existingTableNames) {
    if (n.toLowerCase() === lower) {
      return true;
    }
  }
  for (const n of existingPeriodTableNames) {
    if (n.toLowerCase() === lower) {
      return true;
    }
  }
  return false;
}

/**
 * 撞名自动顺延: 原名 → 原名2 → 原名3…(复制预填名用)。
 * 兼容历史 "名字(2)" 形态, 顺延跳过 plain 与 paren 两种占用。
 * 等同 Android TimeTableUtils.suggestUniqueName。
 */
export function suggestUniqueName(
  base: string,
  existingTableNames: string[],
  existingPeriodTableNames: string[],
  defaultName: string = ''
): string {
  const effective = base.trim() === '' ? defaultName : base;
  if (!isTableNameTaken(effective, existingTableNames, existingPeriodTableNames)) {
    return effective;
  }
  let index = 2;
  while (isTableNameTaken(`${effective}${index}`, existingTableNames, existingPeriodTableNames) ||
    isTableNameTaken(`${effective}(${index})`, existingTableNames, existingPeriodTableNames)) {
    index++;
  }
  return `${effective}${index}`;
}

@Entry
@Component
struct PeriodTablesPage {
  @State periodTables: PeriodTableEntity[] = [];
  @State tables: TimeTableEntity[] = [];
  @State errorMessage: string = '';
  /** 复制目标 id, 0 = 当前没有复制目标 */
  @State copyTargetId: number = 0;
  @State copyName: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      const themeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, themeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.loadAll();
    } catch (e) {
      console.error('PeriodTablesPage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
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
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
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
    try {
      if (!this.repo) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
      }
      const candidate = this.copyName.trim();
      // 撞名拦截 — 不落库 (等同 Android copyPeriodTableAs 撞名返回 -2)
      if (this.copyNameTaken()) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.period_table_name_taken')) });
        return;
      }
      const newId = await this.repo.copyPeriodTableAs(this.copyTargetId, candidate);
      if (newId > 0) {
        this.copyTargetId = 0;
        this.copyName = '';
        await this.loadAll();
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_period_table_copied')) });
      } else {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_period_copy_failed')) });
      }
    } catch (e) {
      console.error('PeriodTablesPage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  /** 新建作息表 — 进入编辑页(不带 id = 新建模式) */
  private createNew(): void {
    router.pushUrl({ url: 'pages/PeriodTableEditPage' });
  }

  build() {
    Stack() {
      Column() {
        if (this.errorMessage) {
          Text(this.errorMessage).fontSize(13).fontColor(colors(this.isDark).error).padding(16);
        }

        // ── TopAppBar ──
        Row() {
          Image($r('sys.symbol.chevron_left'))
            .width(24).height(24).fillColor(colors(this.isDark).onBackground)
            .onClick(() => router.back());
          Text($r('app.string.all_period_tables'))
            .fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onBackground)
            .margin({ left: 8 });
        }.width('100%').padding(16);

        // ── 作息表列表 ──
        List({ space: 10 }) {
          ListItem() { Row().height(2); }

          ForEach(this.periodTables, (periodTable: PeriodTableEntity) => {
            ListItem() {
              this.PeriodTableRow(periodTable);
            };
          }, (periodTable: PeriodTableEntity) => `pt-${periodTable.id}`);

          ListItem() { Row().height(80); }
        }
        .layoutWeight(1)
        .padding({ left: 16, right: 16 });

        // ── 新建作息表 ──
        Row() {
          Image($r('sys.symbol.plus'))
            .width(18).height(18).fillColor(colors(this.isDark).onPrimary);
          Text($r('app.string.period_table_new'))
            .fontSize(15).fontColor(colors(this.isDark).onPrimary).fontWeight(FontWeight.Medium);
        }
        .width('100%').height(52)
        .margin({ bottom: 12 })
        .justifyContent(FlexAlign.Center)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).primary)
        .onClick(() => { this.createNew(); });
      }
      .width('100%').height('100%').backgroundColor(colors(this.isDark).background);

      // ── 复制命名对话框 ──
      if (this.copyTargetId > 0) {
        CopyNameDialog({
          title: getContext(this).resourceManager.getStringSync($r('app.string.period_table_copy_dialog_title')),
          name: this.copyName,
          nameLabel: getContext(this).resourceManager.getStringSync($r('app.string.period_table_name_label')),
          nameTaken: this.copyNameTaken(),
          isDark: this.isDark,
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

  // ── 作息表行 (名称 + 绑定数 + 编辑 + 复制) ──
  @Builder
  PeriodTableRow(periodTable: PeriodTableEntity) {
    Row() {
      Column() {
        Text(periodTable.name)
          .fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface);
        Text($r('app.string.period_table_bound_count', this.boundCount(periodTable.id)))
          .fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1);

      // 编辑
      Image($r('sys.symbol.square_and_pencil'))
        .width(20).height(20)
        .fillColor(colors(this.isDark).onSurfaceVariant)
        .padding(8)
        .onClick(() => { this.openEdit(periodTable.id); });

      // 复制
      Image($r('sys.symbol.square_on_square_fill'))
        .width(20).height(20)
        .fillColor(colors(this.isDark).onSurfaceVariant)
        .padding(8)
        .onClick(() => { this.startCopy(periodTable); });
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }
}

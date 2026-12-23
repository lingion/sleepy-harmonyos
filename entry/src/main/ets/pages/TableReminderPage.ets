/**
 * TableReminderPage — 课表级提醒开关
 *
 * 对齐 Android TableReminderScreen.kt (204L) + data/repository/ReminderTableScope.kt。
 *
 * 存储位置(重要, 与旧骨架不同):
 *   Android 把每张课表的提醒状态存在数据库列上, 不是 SharedPreferences:
 *     time_tables.reminderEnabled  INTEGER NOT NULL DEFAULT 1   该表是否参与提醒
 *     time_tables.reminderOverride INTEGER DEFAULT NULL           用户手动覆盖(NULL = 没做过选择)
 *   Android 的 ReminderTableScope.resolveReminderTableScope 语义:
 *     - 只要有任意一张表做过覆盖(reminderOverride != null),
 *       就完全按每张表的 reminderOverride 决定
 *     - 否则按"选中的表 reminderEnabled 为 true"决定
 *
 *   鸿蒙端 SleepyDatabase 已有这两列(SleepyDatabase.ets 第 43-44 行),
 *   TimeTableDao.setReminderEnabled(id, enabled) 会同时写两列。
 *   本页直接调这个 DAO, 不再写旧的 table_reminder_<id> 偏好键(那个键没有任何消费方)。
 *
 * 调度侧契约(供 reminder 子代理接线, 本页不碰 widgets/ 目录):
 *   读取路径 = SleepyDatabase.timeTableDao.getAll() → TimeTableEntity.reminderEnabled
 *              / .reminderOverride, 按 ReminderTableScope 语义筛选参与提醒的课表。
 */
import { router } from '@kit.ArkUI';
import { AppPrefs, getCurrentTableId } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, SleepySpacing, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseNotificationScheduler, ReminderScheduleOutcome } from '../widgets/CourseNotificationScheduler';
import { resolveReminderTableScope } from '../widgets/ReminderTableScope';
import { TimeTableEntity } from '../model/ScheduleData';
import {
  SettingsFooter, SettingsGroupedContent, SettingsGroupedList, SettingsLayout, SettingsListRow
} from '../components/SettingsLayout';
import {
  STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS
} from '../components/DockThemeSelector';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';

/** 开关行参数 — ArkTS 显式 interface */
interface TableSwitchParams {
  table: TimeTableEntity;
}

@Entry
@Component
struct TableReminderPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsFooter/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** Android LocalMaterialOptionRowInset 根默认 0.dp (SettingsLayout.kt:61) */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;
  @State tables: TimeTableEntity[] = [];
  @State loaded: boolean = false;
  @State errorMessage: string = '';
  @State masterEnabled: boolean = false;
  @State pendingTableIds: number[] = [];
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** Android SettingsLayout.isGlasmioSettings — uiStyle==LiquidGlass(全应用 GlassHost 恒在场) */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  private db: SleepyDatabase | null = null;
  private repo: ScheduleRepository | null = null;
  private scroller: Scroller = new Scroller();
  private unsubscribeTables: (() => void) | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      this.masterEnabled = AppPrefs.isReminderEnabled();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.db = db;
      this.repo = new ScheduleRepository(db);
      // Android TableReminderViewModel(tables = repository.observeReminderTables()):
      // 行值 = 折入 scope 的 reminderEnabled(ScheduleRepository.kt:114), 不再本地二次判定。
      this.unsubscribeTables = this.repo.observeReminderTables((tables: TimeTableEntity[]): void => {
        this.tables = tables;
        this.loaded = true;
      });
    } catch (e) {
      console.error('TableReminderPage: load failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  aboutToDisappear(): void {
    if (this.unsubscribeTables) {
      this.unsubscribeTables();
      this.unsubscribeTables = null;
    }
  }

  /** Android SettingsLayout.isGlasmioSettings = LocalUiStyle==LiquidGlass && GlassHost!=null */
  private glasmioSettings(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  private async onToggle(table: TimeTableEntity, enabled: boolean): Promise<void> {
    if (!this.repo || this.pendingTableIds.includes(table.id)) return;
    this.pendingTableIds = this.pendingTableIds.concat([table.id]);
    this.errorMessage = '';
    try {
      // #143: 走仓库层写入 — 首次手动改动冻结全部生效值为 override 后再改目标表
      // (对齐 Android setTableReminderEnabled), 写完回读真实库态刷新整卡列表。
      const changed: boolean = await this.repo.setTableReminderEnabled(table.id, enabled);
      if (changed) {
        // 与提醒页开关同口径: 开关变化立即重排, 不等下次回前台
        const scheduler = new CourseNotificationScheduler(getContext(this));
        const outcome: ReminderScheduleOutcome = await scheduler.scheduleAll();
        // 选择本身已保存, 但系统没收下提醒时要说清楚, 不能让人以为会响
        if (outcome.notificationDisabled) {
          this.errorMessage = getContext(this).resourceManager
            .getStringSync($r('app.string.reminder_permission_denied'));
        } else if (outcome.failed > 0) {
          this.errorMessage = getContext(this).resourceManager
            .getStringSync($r('app.string.reminder_schedule_failed'));
        }
      }
    } catch (e) {
      console.error('TableReminderPage: setReminderEnabled failed', e);
      try {
        this.errorMessage = getContext(this).resourceManager
          .getStringSync($r('app.string.table_reminder_save_failed'));
      } catch (resourceError) {
        console.error('TableReminderPage: load error text failed', resourceError);
      }
      // Android onFailure 只 Toast, 列表保持 Flow 现值; 失败后重读也走同一 scope 折入口径
      const raw: TimeTableEntity[] = await this.repo.getAllTables();
      const selectedId: number | null = getCurrentTableId(getContext(this));
      const scope: Map<number, boolean> =
        resolveReminderTableScope(raw, selectedId === null ? -1 : selectedId);
      this.tables = raw.map((t: TimeTableEntity): TimeTableEntity => {
        t.reminderEnabled = scope.get(t.id) === true;
        return t;
      });
    } finally {
      this.pendingTableIds = this.pendingTableIds.filter((id: number): boolean => id !== table.id);
    }
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.settings_table_reminder_scope'),
        onBack: (): void => { router.back(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.Body(); }
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  Body() {
    Scroll(this.scroller) {
      Column({ space: SettingsLayout.cardGap }) {
        if (this.errorMessage.length > 0) {
          Text(this.errorMessage)
            .width('100%')
            .padding(SettingsLayout.cardInset)
            .fontSize(SettingsLayout.descriptionStyle.fontSize)
            .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
            .fontColor(colors(this.isDark).onErrorContainer)
            .borderRadius(SettingsLayout.groupShapeRadius())
            .backgroundColor(colors(this.isDark).errorContainer);
        }

        // Android TableReminderScreen(embeddedInGroup=false) 双分支:
        // isGlasmioSettings → SettingsGroupedList(行集) + SettingsFooter;
        // 否则 → 副标题 bodyMedium 在顶 + 空态纯文本 + 独立圆角行(spacedBy cardGap)。
        if (this.glasmioSettings()) {
          SettingsGroupedList() {
            this.TableRows(true)
          }
          SettingsFooter({
            text: this.masterEnabled
              ? $r('app.string.table_reminder_subtitle')
              : $r('app.string.table_reminder_master_off')
          });
        } else {
          Text(this.masterEnabled
            ? $r('app.string.table_reminder_subtitle')
            : $r('app.string.table_reminder_master_off'))
            .width('100%').fontSize(14).lineHeight(20)
            .fontColor(colors(this.isDark).onSurfaceVariant);
          if (this.loaded && this.tables.length === 0) {
            Text($r('app.string.table_reminder_empty'))
              .width('100%').fontSize(14).lineHeight(20)
              .fontColor(colors(this.isDark).onSurfaceVariant);
          }
          this.TableRows(false)
        }
      }
      .width('100%')
      .padding({
        left: SettingsLayout.pageInset,
        right: SettingsLayout.pageInset,
        top: SettingsLayout.pageInset,
        bottom: SleepySpacing.lg
      });
    }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .onDidScroll((): void => {
      this.scrollY = this.scroller.currentOffset().yOffset;
    });
  }

  @Builder
  TableRows(embeddedInGroup: boolean) {
    if (embeddedInGroup && this.loaded && this.tables.length === 0) {
      // Android: SettingsGroupedContent(horizontalInset 16, verticalInset 12) { Text(empty) }
      SettingsGroupedContent({
        horizontalInset: 16,
        verticalInset: 12,
        content: (): void => { this.EmptyText(); }
      });
    }
    ForEach(this.tables, (table: TimeTableEntity, index: number) => {
      if (embeddedInGroup) {
        // Android kt:222-243 — showTopSeparator = embeddedInGroup || index > 0(独立页=false)
        SettingsListRow({
          title: table.name,
          hasOnClick: true,
          isInteractive: !this.pendingTableIds.includes(table.id),
          onActivated: (): void => { this.onToggle(table, !table.reminderEnabled); },
          hasTrailing: true,
          trailing: (): void => { this.TableSwitch({ table: table }); },
          showDisclosure: 0,
          showTopSeparator: index > 0,
          toggleableState: table.reminderEnabled ? 2 : 1,
          interactionRole: AccessibilityRoleType.SWITCH
        });
      } else {
        // Android classic kt:194-216 — clip(liquidGlass?26:large)+surfaceContainer+toggleable+cardInset
        Row({ space: 12 }) {
          Text(table.name)
            .fontSize(14).lineHeight(20).fontWeight(600)
            .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
          this.TableSwitch({ table: table })
        }
        .width('100%').padding(SettingsLayout.cardInset)
        .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS
          ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
        .backgroundColor(colors(this.isDark).surfaceContainer)
        .accessibilityRole(AccessibilityRoleType.SWITCH)
        .accessibilityChecked(table.reminderEnabled)
        .onClick((): void => {
          if (this.pendingTableIds.includes(table.id)) return;
          this.onToggle(table, !table.reminderEnabled);
        });
      }
    }, (table: TimeTableEntity, index: number): string =>
      // 开关值、名称和首行标记都要计入, 只用编号时切换后整行不重绘
      `table-${table.id}-${index}-${table.reminderEnabled}-${table.name}`);
  }

  @Builder
  EmptyText() {
    Text($r('app.string.table_reminder_empty'))
      .fontSize(SettingsLayout.itemStyle.fontSize)
      .lineHeight(SettingsLayout.itemStyle.lineHeight)
      .fontColor(SettingsLayout.secondaryContentColor(this.isDark));
  }

  @Builder
  TableSwitch($$: TableSwitchParams) {
    Toggle({ type: ToggleType.Switch, isOn: $$.table.reminderEnabled })
      .enabled(!this.pendingTableIds.includes($$.table.id))
      .hitTestBehavior(HitTestMode.None)
      .selectedColor(colors(this.isDark).primary);
  }
}

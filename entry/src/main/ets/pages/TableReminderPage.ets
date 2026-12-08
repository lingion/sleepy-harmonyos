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
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, SleepySpacing, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { TimeTableEntity } from '../model/ScheduleData';
import { SettingsFooter, SettingsGroupedList, SettingsLayout, SettingsListRow } from '../components/SettingsLayout';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';

@Entry
@Component
struct TableReminderPage {
  @State tables: TimeTableEntity[] = [];
  @State loaded: boolean = false;
  @State errorMessage: string = '';
  @State masterEnabled: boolean = false;
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private db: SleepyDatabase | null = null;
  private repo: ScheduleRepository | null = null;
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      this.masterEnabled = AppPrefs.isReminderEnabled();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.db = db;
      this.repo = new ScheduleRepository(db);
      this.tables = await this.repo.getAllTables();
      this.loaded = true;
    } catch (e) {
      console.error('TableReminderPage: load failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  /**
   * 某张表的实际提醒状态。
   * 语义完全对齐 Android ReminderTableScope.resolveReminderTableScope:
   *   有任何一张表做过手动覆盖 → 只看每张表的 reminderOverride
   *   否则 → 只有选中的那张表(默认表)参与提醒
   */
  private effectiveEnabled(table: TimeTableEntity): boolean {
    let customized: boolean = false;
    for (const t of this.tables) {
      if (t.reminderOverride !== null && t.reminderOverride !== undefined) {
        customized = true;
        break;
      }
    }
    if (customized) {
      return table.reminderOverride === true;
    }
    const selected: TimeTableEntity | undefined =
      this.tables.find((t: TimeTableEntity) => t.isDefault) ?? this.tables[0];
    return table.id === (selected?.id ?? -1) && table.reminderEnabled;
  }

  private async onToggle(table: TimeTableEntity, enabled: boolean): Promise<void> {
    if (!this.repo) return;
    try {
      // #143: 走仓库层写入 — 首次手动改动冻结全部生效值为 override 后再改目标表
      // (对齐 Android setTableReminderEnabled), 写完回读真实库态刷新整卡列表。
      const changed: boolean = await this.repo.setTableReminderEnabled(table.id, enabled);
      this.tables = await this.repo.getAllTables();
      if (changed) {
        // 与提醒页开关同口径: 开关变化立即重排, 不等下次回前台
        const scheduler = new CourseNotificationScheduler(getContext(this));
        await scheduler.scheduleAll();
      }
    } catch (e) {
      console.error('TableReminderPage: setReminderEnabled failed', e);
      try {
        this.errorMessage = getContext(this).resourceManager
          .getStringSync($r('app.string.table_reminder_save_failed'));
      } catch (resourceError) {
        console.error('TableReminderPage: load error text failed', resourceError);
      }
      this.tables = await this.repo.getAllTables();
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

        SettingsGroupedList() {
          if (this.loaded && this.tables.length === 0) {
            Text($r('app.string.table_reminder_empty'))
              .width('100%')
              .padding(SettingsLayout.cardInset)
              .fontSize(SettingsLayout.itemStyle.fontSize)
              .lineHeight(SettingsLayout.itemStyle.lineHeight)
              .fontColor(SettingsLayout.secondaryContentColor(this.isDark));
          }
          ForEach(this.tables, (table: TimeTableEntity, index: number) => {
            SettingsListRow({
              title: table.name,
              hasOnClick: true,
              onActivated: (): void => { this.onToggle(table, !this.effectiveEnabled(table)); },
              hasTrailing: true,
              trailing: (): void => { this.TableSwitch(table); },
              showDisclosure: 0,
              showTopSeparator: index > 0,
              toggleableState: this.effectiveEnabled(table) ? 2 : 1,
              interactionRole: AccessibilityRoleType.SWITCH
            });
          }, (table: TimeTableEntity): string => `table-${table.id}`);
        }

        SettingsFooter({
          text: this.masterEnabled
            ? $r('app.string.table_reminder_subtitle')
            : $r('app.string.table_reminder_master_off')
        });
      }
      .width('100%')
      .padding({
        left: SettingsLayout.pageInset,
        right: SettingsLayout.pageInset,
        top: SettingsLayout.pageInset,
        bottom: SleepySpacing.lg
      });
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .onDidScroll((): void => {
      this.scrollY = this.scroller.currentOffset().yOffset;
    });
  }

  @Builder
  TableSwitch(table: TimeTableEntity) {
    Toggle({ type: ToggleType.Switch, isOn: this.effectiveEnabled(table) })
      .hitTestBehavior(HitTestMode.None)
      .selectedColor(colors(this.isDark).primary);
  }
}

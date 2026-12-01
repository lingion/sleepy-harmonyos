/**
 * MinePage — "我的" 页
 * 完整翻译 MineScreen.kt (194L)
 * 结构: Header(我的 + 副标题) + StatsCard + 导航项扁平列表 + 刷新所有小组件按钮
 * 每个导航项跳转独立子页(与 Android 一致), 不再内联所有设置。
 */
import { router, promptAction } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { WidgetUpdater } from '../widgets/WidgetUpdater';

@Component
export struct MinePage {
  @State tableCount: number = 0;
  @State courseCount: number = 0;
  @State currentWeek: number = 1;
  @StorageProp(STORAGE_KEY_IS_DARK) darkMode: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** 更新提醒可见性 — UpdateNotifier 发布, 关于行高亮与底栏红点同状态 (MineScreen.kt:63 口径) */
  @StorageProp('sleepy_update_notice_visible') updateNoticeVisible: boolean = false;
  @State errorMessage: string = '';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.darkMode = AppPrefs.isDarkMode();
      const themeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.darkMode, themeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      const tables = await this.repo.getAllTables();
      this.tableCount = tables.length;
      if (tables.length > 0) {
        const table = tables.find(t => t.isDefault) ?? tables[0];
        const courses = await this.repo.getCourses(table.id);
        this.courseCount = new Set(courses.map(c => c.courseName)).size;
        this.currentWeek = DateUtils.currentWeek(table.startDate);
      }
    } catch (e) {
      console.error('MinePage: loadStats failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  private async refreshWidgets(): Promise<void> {
    await WidgetUpdater.refreshAll();
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.mine_refresh_widgets_done')) });
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 16 }) {
          // ── Header: 我的 + 副标题 ──
          Column() {
            Text($r('app.string.mine_title'))
              .fontSize(28).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.darkMode).onBackground);
            Text($r('app.string.mine_subtitle'))
              .fontSize(14)
              .fontColor(colors(this.darkMode).onSurfaceVariant)
              .margin({ top: 4 });
          }
          .width('100%').alignItems(HorizontalAlign.Start);

          // ── 数据统计卡 ──
          this.StatsCard();

          if (this.errorMessage) {
            Text(this.errorMessage).fontSize(13).fontColor(colors(this.darkMode).error).padding(12);
          }

          // ── 设置项: 导航项扁平列表 ──
          Column() {
            this.NavItem('book', $r('app.string.all_tables'), () => {
              router.pushUrl({ url: 'pages/AllTablesPage' });
            }, false);
            this.Divider();
            this.NavItem('clock', $r('app.string.mine_period_tables'), () => {
              router.pushUrl({ url: 'pages/PeriodTablesPage' });
            }, false);
            this.Divider();
            this.NavItem('share', $r('app.string.pg_export_title_short'), () => {
              router.pushUrl({ url: 'pages/ExportPage' });
            }, false);
            this.Divider();
            this.NavItem('bell', $r('app.string.reminder_title'), () => {
              router.pushUrl({ url: 'pages/ReminderPage' });
            }, false);
            this.Divider();
            this.NavItem('palette', $r('app.string.pg_appearance_title'), () => {
              router.pushUrl({ url: 'pages/AppearancePage' });
            }, false);
            this.Divider();
            this.NavItem('settings', $r('app.string.mine_general'), () => {
              router.pushUrl({ url: 'pages/GeneralSettingsPage' });
            }, false);
            this.Divider();
            this.NavItem('info', $r('app.string.about_title'), () => {
              router.pushUrl({ url: 'pages/AboutPage' });
            }, this.updateNoticeVisible);
            this.Divider();
            this.NavItem('book', $r('app.string.pg_course_list_nav'), () => {
              router.pushUrl({ url: 'pages/CourseListPage' });
            }, false);
            this.Divider();
            this.NavItem('palette', $r('app.string.pg_display_settings'), () => {
              router.pushUrl({ url: 'pages/ScheduleDisplayPage' });
            }, false);
            this.Divider();
            this.NavItem('settings', $r('app.string.pg_period_header_title'), () => {
              router.pushUrl({ url: 'pages/PeriodHeaderSettingsPage' });
            }, false);
            this.Divider();
            this.NavItem('bell', $r('app.string.pg_holiday_title'), () => {
              router.pushUrl({ url: 'pages/HolidaySettingsPage' });
            }, false);
            this.Divider();
            this.NavItem('share', $r('app.string.pg_backup_title'), () => {
              router.pushUrl({ url: 'pages/BackupPage' });
            }, false);
            this.Divider();
            this.NavItem('settings', $r('app.string.pg_widget_settings'), () => {
              router.pushUrl({ url: 'pages/WidgetSettingsPage' });
            }, false);
            this.Divider();
            this.NavItem('bell', $r('app.string.table_reminder_title'), () => {
              router.pushUrl({ url: 'pages/TableReminderPage' });
            }, false);
          }
          .width('100%').borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer)
          // 行级高亮底色需随容器圆角裁切 (Android MineScreen 容器 clip(shapes.large) 同构)
          .clip(true);

          // ── 动作区: 刷新所有小组件 (与上方导航物理隔离) ──
          Row() {
            Image($r('sys.symbol.arrow_clockwise'))
              .width(20).height(20).fillColor(colors(this.darkMode).onSecondaryContainer);
            Text($r('app.string.mine_refresh_widgets'))
              .fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.darkMode).onSecondaryContainer)
              .margin({ left: 8 });
          }
          .width('100%').height(52)
          .justifyContent(FlexAlign.Center)
          .borderRadius(18)
          .backgroundColor(colors(this.darkMode).secondaryContainer)
          .onClick(() => { this.refreshWidgets(); });
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.darkMode).background);
  }

  @Builder StatsCard() {
    Row() {
      this.StatItem(`${this.tableCount}`, $r('app.string.mine_stat_tables'));
      this.VerticalDivider();
      this.StatItem(`${this.courseCount}`, $r('app.string.mine_stat_courses'));
      this.VerticalDivider();
      this.StatItem(`${this.currentWeek}`, $r('app.string.pg_stat_week'));
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
    .padding({ top: 18, bottom: 18, left: 8, right: 8 })
    .borderRadius(20)
    .backgroundColor(colors(this.darkMode).surfaceContainer);
  }

  @Builder StatItem(value: string, label: ResourceStr) {
    Column() {
      Text(value).fontSize(24).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).primary);
      Text(label).fontSize(11).fontColor(colors(this.darkMode).onSurfaceVariant);
    }.alignItems(HorizontalAlign.Center).layoutWeight(1);
  }

  @Builder VerticalDivider() {
    Row().width(1).height(36).backgroundColor(colors(this.darkMode).outline).opacity(0.18);
  }

  /**
   * 导航项行 — Android MineScreen.kt:211-222 SettingsItem:
   * highlighted=true 时行底色轻刷主题色 alpha 10% (关于行在更新提醒可见时点亮)。
   */
  @Builder NavItem(icon: string, label: ResourceStr, onClick: () => void, highlighted: boolean) {
    Row() {
      Row() {
        this.IconFor(icon);
      }.width(40).height(40).borderRadius(12)
       .backgroundColor(colors(this.darkMode).primaryContainer)
       .justifyContent(FlexAlign.Center);
      Text(label).fontSize(15).fontColor(colors(this.darkMode).onSurface)
        .layoutWeight(1).margin({ left: 16 });
      Image($r('sys.symbol.chevron_right'))
        .width(16).height(16).fillColor(colors(this.darkMode).outlineVariant);
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor(highlighted
      ? withAlpha(colors(this.darkMode).primary, 0.10)
      : Color.Transparent)
    .onClick(onClick);
  }

  @Builder IconFor(name: string) {
    if (name === 'book') {
      Image($r('sys.symbol.book')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
    } else if (name === 'clock') {
      Image($r('sys.symbol.clock')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
    } else if (name === 'share') {
      Image($r('sys.symbol.share')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
    } else if (name === 'bell') {
      Image($r('sys.symbol.bell')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
    } else if (name === 'palette') {
      Image($r('sys.symbol.paintpalette')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
    } else if (name === 'settings') {
      Image($r('sys.symbol.gearshape')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
    } else {
      Image($r('sys.symbol.info_circle')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
    }
  }

  @Builder Divider() {
    Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outline).opacity(0.18).margin({ left: 72 });
  }
}

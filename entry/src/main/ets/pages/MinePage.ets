/**
 * MinePage — "我的" 页
 * 完整翻译 MineScreen.kt (194L)
 * 结构: Header(我的 + 副标题) + StatsCard + 6 个导航项扁平列表 + 刷新所有小组件按钮
 * 每个导航项跳转独立子页(与 Android 一致), 不再内联所有设置。
 */
import { router, promptAction } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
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
    promptAction.showToast({ message: '已刷新全部小组件' });
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 16 }) {
          // ── Header: 我的 + 副标题 ──
          Column() {
            Text('我的')
              .fontSize(28).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.darkMode).onBackground);
            Text('管理你的课表与设置')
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

          // ── 设置项: 6 个导航项扁平列表 ──
          Column() {
            this.NavItem('book', '所有课表', () => {
              router.pushUrl({ url: 'pages/AllTablesPage' });
            });
            this.Divider();
            this.NavItem('share', '导出课表', () => {
              router.pushUrl({ url: 'pages/ExportPage' });
            });
            this.Divider();
            this.NavItem('bell', '提醒', () => {
              router.pushUrl({ url: 'pages/ReminderPage' });
            });
            this.Divider();
            this.NavItem('palette', '外观与显示', () => {
              router.pushUrl({ url: 'pages/AppearancePage' });
            });
            this.Divider();
            this.NavItem('settings', '通用', () => {
              router.pushUrl({ url: 'pages/GeneralSettingsPage' });
            });
            this.Divider();
            this.NavItem('info', '关于', () => {
              router.pushUrl({ url: 'pages/AboutPage' });
            });
          }
          .width('100%').borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);

          // ── 动作区: 刷新所有小组件 (与上方导航物理隔离) ──
          Row() {
            Image($r('sys.symbol.arrow_clockwise'))
              .width(20).height(20).fillColor(colors(this.darkMode).onSecondaryContainer);
            Text('刷新所有小组件')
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
      this.StatItem(`${this.tableCount}`, '课表数');
      this.VerticalDivider();
      this.StatItem(`${this.courseCount}`, '课程数');
      this.VerticalDivider();
      this.StatItem(`${this.currentWeek}`, '当前周');
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
    .padding({ top: 18, bottom: 18, left: 8, right: 8 })
    .borderRadius(20)
    .backgroundColor(colors(this.darkMode).surfaceContainer);
  }

  @Builder StatItem(value: string, label: string) {
    Column() {
      Text(value).fontSize(24).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).primary);
      Text(label).fontSize(11).fontColor(colors(this.darkMode).onSurfaceVariant);
    }.alignItems(HorizontalAlign.Center).layoutWeight(1);
  }

  @Builder VerticalDivider() {
    Row().width(1).height(36).backgroundColor(colors(this.darkMode).outline).opacity(0.18);
  }

  @Builder NavItem(icon: string, label: string, onClick: () => void) {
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
    .onClick(onClick);
  }

  @Builder IconFor(name: string) {
    if (name === 'book') {
      Image($r('sys.symbol.book')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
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

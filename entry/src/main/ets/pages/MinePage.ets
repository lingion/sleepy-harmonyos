import { router, window } from '@kit.ArkUI';
import { NavDockSpec } from '../components/PillNavigationBar';
import { AppPrefs, STORAGE_KEY_NAV_DOCK, STORAGE_KEY_START_VIEW } from '../utils/AppPrefs';
import {
  SleepyThemeContext, colors, SleepySpacing, SleepyShapes, SleepyTypography,
  STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME
} from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { SettingsLayout } from '../components/SettingsLayout';
import { SectionHeader } from '../components/SettingsCards';
import { getVersionName } from '../utils/VersionUtils';
import { DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { withAlpha } from '../utils/HolidayGrey';

/**
 * 我的 — 对齐 Android ui/screen/mine/MineScreen.kt (github/main 7eacabfde)。
 * 结构: 页头 → 数据速览卡 → 外观与显示 → 提醒与日程 → 通用与数据 → 独立关于。
 */
@Component
export struct MinePage {
  @State tableCount: number = 0;
  @State courseCount: number = 0;
  @State periodTableCount: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) darkMode: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  // 底部补偿对齐 ManagementPage: 手势条高度 + (Dock 模式时) 胶囊高度与悬浮间距
  @StorageProp(STORAGE_KEY_NAV_DOCK) navDock: boolean = false;
  @State bottomInset: number = 0;
  @StorageProp('sleepy_update_notice_visible') updateNoticeVisible: boolean = false;
  @StorageProp('sleepy_dock_theme') dockTheme: string = 'classic';
  @StorageProp(STORAGE_KEY_START_VIEW) startView: string = 'cards';
  @StorageProp('sleepy_reminder_enabled') reminderEnabled: boolean = false;
  @StorageProp('sleepy_language') language: string = 'zh-CN';
  @State versionName: string = '';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      const currentWindow = await window.getLastWindow(getContext(this));
      this.bottomInset = px2vp(currentWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height);
      await AppPrefs.init(getContext(this));
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      this.versionName = getVersionName();
      const tables = await this.repo.getAllTables();
      this.tableCount = tables.length;
      const periodTables = await this.repo.getAllPeriodTables();
      this.periodTableCount = periodTables.length;
      if (tables.length > 0) {
        const table = tables.find(t => t.isDefault) ?? tables[0];
        const courses = await this.repo.getCourses(table.id);
        this.courseCount = new Set(courses.map(c => c.courseName === '' ? `#${c.groupId}` : c.courseName)).size;
      }
    } catch (e) {
      console.error('MinePage: loadStats failed', e);
    }
  }

  private styleSummary(): ResourceStr {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      return $r('app.string.dock_theme_liquid_glass');
    }
    return $r('app.string.dock_theme_classic');
  }

  private startViewSummary(): ResourceStr {
    if (this.startView === 'full') {
      return $r('app.string.settings_start_view_full');
    }
    if (this.startView === 'today') {
      return $r('app.string.tab_today');
    }
    return $r('app.string.settings_start_view_cards');
  }

  private reminderSummary(): ResourceStr {
    return this.reminderEnabled
      ? $r('app.string.settings_state_on')
      : $r('app.string.settings_state_off');
  }

  private languageSummary(): string {
    if (this.language === 'zh-TW') return '繁體中文';
    if (this.language === 'en') return 'English';
    if (this.language === 'ja') return '日本語';
    if (this.language === 'es') return 'Español';
    return '简体中文';
  }

  private aboutSummary(): ResourceStr {
    if (this.updateNoticeVisible) {
      return $r('app.string.settings_update_available_short');
    }
    return 'v' + this.versionName;
  }

  build() {
    Scroll() {
      Column({ space: SettingsLayout.sectionGap }) {
        Column({ space: SleepySpacing.xxs }) {
          Text($r('app.string.tab_mine'))
            .fontSize(SleepyTypography.headlineMedium.fontSize)
            .lineHeight(SleepyTypography.headlineMedium.lineHeight)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.darkMode).onBackground);
          Text($r('app.string.mine_subtitle'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .lineHeight(SleepyTypography.bodyMedium.lineHeight)
            .fontColor(colors(this.darkMode).onSurfaceVariant);
        }
        .height(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 56 : undefined)
        .width('100%').alignItems(HorizontalAlign.Start);

        this.StatsCard();

        Column({ space: SettingsLayout.headerGap }) {
          SectionHeader({ title: $r('app.string.settings_group_appearance_display') });
          Column() {
            this.MineRow('palette', $r('app.string.mine_appearance'), this.styleSummary(), 'pages/AppearancePage', false, false);
            this.MineRow('view_week', $r('app.string.mine_schedule_settings'), this.startViewSummary(), 'pages/ScheduleDisplayPage', true, false);
          }
          .width('100%')
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
          .backgroundColor(SettingsLayout.groupColor(this.darkMode))
          .clip(true);
        }
        .width('100%');

        Column({ space: SettingsLayout.headerGap }) {
          SectionHeader({ title: $r('app.string.settings_group_schedule_reminders') });
          Column() {
            this.MineRow('notifications', $r('app.string.reminder_title'), this.reminderSummary(), 'pages/ReminderPage', false, false);
            this.MineRow('date_range', $r('app.string.settings_holidays'), '', 'pages/HolidaySettingsPage', true, false);
            this.MineRow('widgets', $r('app.string.mine_widget'), '', 'pages/WidgetSettingsPage', true, false);
          }
          .width('100%')
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
          .backgroundColor(SettingsLayout.groupColor(this.darkMode))
          .clip(true);
        }
        .width('100%');

        Column({ space: SettingsLayout.headerGap }) {
          SectionHeader({ title: $r('app.string.settings_group_general_data') });
          Column() {
            this.MineRow('tune', $r('app.string.mine_general'), this.languageSummary(), 'pages/GeneralSettingsPage', false, false);
            this.MineRow('save_alt', $r('app.string.settings_backup'), '', 'pages/BackupPage', true, false);
          }
          .width('100%')
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
          .backgroundColor(SettingsLayout.groupColor(this.darkMode))
          .clip(true);
        }
        .width('100%');

        Column() {
          this.MineRow('info', $r('app.string.about_title'), this.aboutSummary(), 'pages/AboutPage', false, this.updateNoticeVisible);
        }
        .width('100%')
        .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
        .backgroundColor(SettingsLayout.groupColor(this.darkMode))
        .clip(true);
      }
      .width('100%')
      .padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: SettingsLayout.pageInset, bottom: SettingsLayout.pageInset + (this.navDock ? NavDockSpec.capsuleHeight + NavDockSpec.bottomFloat + this.bottomInset : this.bottomInset) });
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .backgroundColor(colors(this.darkMode).background);
  }

  @Builder
  StatsCard() {
    Row() {
      this.StatItem(`${this.tableCount}`, $r('app.string.mine_stat_tables'), 'pages/AllTablesPage');
      Row()
        .width(1).height(36)
        .backgroundColor(SettingsLayout.separatorColor(this.darkMode));
      this.StatItem(`${this.courseCount}`, $r('app.string.mine_stat_courses'), 'pages/CourseListPage');
      Row()
        .width(1).height(36)
        .backgroundColor(SettingsLayout.separatorColor(this.darkMode));
      this.StatItem(`${this.periodTableCount}`, $r('app.string.mine_stat_period_tables'), 'pages/PeriodTablesPage');
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 18, bottom: 18, left: SleepySpacing.xs, right: SleepySpacing.xs })
    .borderRadius(SettingsLayout.groupShapeRadius())
    .backgroundColor(SettingsLayout.groupColor(this.darkMode))
    .clip(true);
  }

  @Builder
  StatItem(value: string, label: ResourceStr, url: string) {
    Column({ space: SleepySpacing.xxs }) {
      Text(value)
        .fontSize(SleepyTypography.headlineSmall.fontSize)
        .lineHeight(SleepyTypography.headlineSmall.lineHeight)
        .fontWeight(FontWeight.Bold)
        .fontColor(colors(this.darkMode).primary);
      Text(label)
        .fontSize(SleepyTypography.labelMedium.fontSize)
        .lineHeight(SleepyTypography.labelMedium.lineHeight)
        .fontColor(colors(this.darkMode).onSurfaceVariant);
    }
    .alignItems(HorizontalAlign.Center)
    .padding({ left: SleepySpacing.sm, right: SleepySpacing.sm, top: SleepySpacing.xs, bottom: SleepySpacing.xs })
    .borderRadius(SleepyShapes.medium)
    .onClick((): void => {
      router.pushUrl({ url: url });
    });
  }

  @Builder
  MineRow(icon: string, title: ResourceStr, detail: ResourceStr, url: string, showTopSeparator: boolean, highlighted: boolean) {
    Column() {
      if (showTopSeparator && this.dockTheme !== DOCK_THEME_LIQUID_GLASS) {
        Row()
          .width('100%')
          .height(1)
          .margin({ left: 72, right: 0 })
          .backgroundColor(SettingsLayout.separatorColor(this.darkMode));
      }
      Row({ space: 0 }) {
        if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
          Image(this.leadingIconResource(icon))
            .width(23).height(23)
            .fillColor(colors(this.darkMode).primary);
        } else {
          Row() {
            Image(this.leadingIconResource(icon))
              .width(20).height(20)
              .fillColor(colors(this.darkMode).onPrimaryContainer);
          }
          .width(40)
          .height(40)
          .borderRadius(SleepyShapes.medium)
          .backgroundColor(colors(this.darkMode).primaryContainer)
          .justifyContent(FlexAlign.Center);
        }
        Text(title)
          .fontSize(SleepyTypography.bodyLarge.fontSize)
          .lineHeight(SleepyTypography.bodyLarge.lineHeight)
          .fontColor(colors(this.darkMode).onSurface)
          .layoutWeight(1)
          .margin({ left: 16 });
        if (detail !== '' && detail !== undefined && detail !== null) {
          Text(detail)
            .fontSize(SleepyTypography.labelMedium.fontSize)
            .lineHeight(SleepyTypography.labelMedium.lineHeight)
            .fontColor(colors(this.darkMode).onSurfaceVariant)
            .margin({ right: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 8 : 0 });
        }
        // Android MineScreen.SettingsItem 恒传 showDisclosure = true（两种主题都显示右箭头）
        Image($r('app.media.ic_chevron_right'))
          .width(20).height(20)
          .fillColor(SettingsLayout.disclosureColor(this.darkMode))
          .margin({ left: 8 });
      }
      .width('100%')
      .constraintSize({ minHeight: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 68 : 52 })
      .padding({
        left: 16,
        right: 16,
        top: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 10 : 14,
        bottom: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 10 : 14
      })
      .backgroundColor(highlighted ? withAlpha(colors(this.darkMode).primary, 0.10) : Color.Transparent)
      .alignItems(VerticalAlign.Center)
      .onClick((): void => {
        router.pushUrl({ url: url });
      });
    }
    .width('100%')
  }

  private leadingIconResource(icon: string): Resource {
    if (icon === 'palette') return $r('app.media.ic_palette');
    if (icon === 'view_week') return $r('app.media.ic_view_week');
    if (icon === 'notifications') return $r('app.media.ic_notifications');
    if (icon === 'date_range') return $r('app.media.ic_date_range');
    if (icon === 'widgets') return $r('app.media.ic_widgets');
    if (icon === 'schedule') return $r('app.media.ic_schedule');
    if (icon === 'edit') return $r('app.media.ic_edit');
    if (icon === 'tune') return $r('app.media.ic_tune');
    if (icon === 'save_alt') return $r('app.media.ic_save_alt');
    return $r('app.media.ic_info');
  }

  @Builder
  LeadingIcon(icon: string) {
    Row() {
      if (icon === 'palette') {
        Image($r('app.media.ic_palette')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'view_week') {
        Image($r('app.media.ic_view_week')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'notifications') {
        Image($r('app.media.ic_notifications')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'date_range') {
        Image($r('app.media.ic_date_range')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'widgets') {
        Image($r('app.media.ic_widgets')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'schedule') {
        Image($r('app.media.ic_schedule')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'edit') {
        Image($r('app.media.ic_edit')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'tune') {
        Image($r('app.media.ic_tune')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else if (icon === 'save_alt') {
        Image($r('app.media.ic_save_alt')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      } else {
        Image($r('app.media.ic_info')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
      }
    }
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      Row()
        .width(22).height(22)
        .justifyContent(FlexAlign.Center);
    } else {
      Row()
        .width(36).height(36)
        .borderRadius(SleepyShapes.medium)
        .backgroundColor(colors(this.darkMode).primaryContainer)
        .justifyContent(FlexAlign.Center);
    }
  }
}

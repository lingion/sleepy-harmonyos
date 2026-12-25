import { router } from '@kit.ArkUI';
import { AppPrefs, STORAGE_KEY_START_VIEW, STORAGE_KEY_REMINDER_ENABLED } from '../utils/AppPrefs';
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

/** 行参数走对象字面量 (按引用), 摘要与更新高亮变化才会重绘 */
interface MineRowParams {
  icon: string;
  title: ResourceStr;
  detail: ResourceStr;
  url: string;
  showTopSeparator: boolean;
  highlighted: boolean;
}

/**
 * 数据速览单格参数 — 对象字面量按引用传给 @Builder StatItem。
 * @Builder 位置参数是按值传递: 调用点的 `${this.tableCount}` 只在首帧求值一次,
 * 之后 aboutToAppear 异步读库回填的 @State 计数不会再刷进 Text (AGC 1.1.0「数据一直显示 0」)。
 */
interface MineStatItemParams {
  value: string;
  label: ResourceStr;
  url: string;
}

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
  @Prop navExtra: number = 0;
  @StorageProp('sleepy_update_notice_visible') updateNoticeVisible: boolean = false;
  @StorageProp('sleepy_dock_theme') dockTheme: string = 'classic';
  @StorageProp(STORAGE_KEY_START_VIEW) startView: string = 'cards';
  @StorageProp('sleepy_reminder_enabled') reminderEnabled: boolean = false;
  @StorageProp('sleepy_language') language: string = 'zh-CN';
  @State versionName: string = '';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    // 版本号同步先写: 「关于」行按值渲染, 首帧就要带上版本号, 放在首个 await 之后会恒显示 "v"
    this.versionName = getVersionName();
    try {
      await AppPrefs.init(getContext(this));
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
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

  /**
   * 提醒摘要回读 — Android MineScreen.kt:97-99 在 recomposition 时直接
   * AppPrefs.isReminderEnabled(context); 本页常驻 MainPage Tab, 子页开关改写后
   * 返回不会重跑 aboutToAppear, 用 onPageShow 重发布到 AppStorage 对齐该语义。
   */
  onPageShow(): void {
    try {
      AppStorage.setOrCreate<boolean>(STORAGE_KEY_REMINDER_ENABLED, AppPrefs.isReminderEnabled());
    } catch (e) {
      console.error('MinePage: onPageShow reminder refresh failed', e);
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
        .width('100%').alignItems(HorizontalAlign.Start);

        this.StatsCard();

        Column({ space: SettingsLayout.headerGap }) {
          SectionHeader({ title: $r('app.string.settings_group_appearance_display') });
          Column() {
            this.MineRow({ icon: 'palette', title: $r('app.string.mine_appearance'), detail: this.styleSummary(), url: 'pages/AppearancePage', showTopSeparator: false, highlighted: false });
            this.MineRow({ icon: 'view_week', title: $r('app.string.mine_schedule_settings'), detail: this.startViewSummary(), url: 'pages/ScheduleDisplayPage', showTopSeparator: true, highlighted: false });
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
            this.MineRow({ icon: 'notifications', title: $r('app.string.reminder_title'), detail: this.reminderSummary(), url: 'pages/ReminderPage', showTopSeparator: false, highlighted: false });
            this.MineRow({ icon: 'date_range', title: $r('app.string.settings_holidays'), detail: '', url: 'pages/HolidaySettingsPage', showTopSeparator: true, highlighted: false });
            this.MineRow({ icon: 'widgets', title: $r('app.string.mine_widget'), detail: '', url: 'pages/WidgetSettingsPage', showTopSeparator: true, highlighted: false });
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
            this.MineRow({ icon: 'tune', title: $r('app.string.mine_general'), detail: this.languageSummary(), url: 'pages/GeneralSettingsPage', showTopSeparator: false, highlighted: false });
            this.MineRow({ icon: 'save_alt', title: $r('app.string.settings_backup'), detail: '', url: 'pages/BackupPage', showTopSeparator: true, highlighted: false });
          }
          .width('100%')
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
          .backgroundColor(SettingsLayout.groupColor(this.darkMode))
          .clip(true);
        }
        .width('100%');

        Column() {
          this.MineRow({ icon: 'info', title: $r('app.string.about_title'), detail: this.aboutSummary(), url: 'pages/AboutPage', showTopSeparator: false, highlighted: this.updateNoticeVisible });
        }
        .width('100%')
        .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
        .backgroundColor(SettingsLayout.groupColor(this.darkMode))
        .clip(true);
      }
      .width('100%')
      .padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: SettingsLayout.pageInset, bottom: SettingsLayout.pageInset + this.navExtra });
    }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .backgroundColor(colors(this.darkMode).background);
  }

  @Builder
  StatsCard() {
    Row() {
      this.StatItem({ value: `${this.tableCount}`, label: $r('app.string.mine_stat_tables'), url: 'pages/AllTablesPage' });
      Row()
        .width(1).height(36)
        .backgroundColor(SettingsLayout.separatorColor(this.darkMode));
      this.StatItem({ value: `${this.courseCount}`, label: $r('app.string.mine_stat_courses'), url: 'pages/CourseListPage' });
      Row()
        .width(1).height(36)
        .backgroundColor(SettingsLayout.separatorColor(this.darkMode));
      this.StatItem({ value: `${this.periodTableCount}`, label: $r('app.string.mine_stat_period_tables'), url: 'pages/PeriodTablesPage' });
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
    .alignItems(VerticalAlign.Center)
    .padding({ top: SleepySpacing.md, bottom: SleepySpacing.md, left: SleepySpacing.xs, right: SleepySpacing.xs })
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? SettingsLayout.liquidGlassGroupShapeRadius() : SettingsLayout.groupShapeRadius())
    .backgroundColor(SettingsLayout.groupColor(this.darkMode))
    .clip(true);
  }

  /** 单个统计格: 参数走对象字面量 (按引用), @State 计数变化才会重新渲染 Text */
  @Builder
  StatItem($$: MineStatItemParams) {
    Column({ space: SleepySpacing.xxs }) {
      Text($$.value)
        .fontSize(SleepyTypography.headlineSmall.fontSize)
        .lineHeight(SleepyTypography.headlineSmall.lineHeight)
        .fontWeight(FontWeight.Bold)
        .fontColor(colors(this.darkMode).primary);
      Text($$.label)
        .fontSize(SleepyTypography.labelMedium.fontSize)
        .lineHeight(SleepyTypography.labelMedium.lineHeight)
        .fontColor(colors(this.darkMode).onSurfaceVariant);
    }
    .alignItems(HorizontalAlign.Center)
    .padding({ left: SleepySpacing.sm, right: SleepySpacing.sm, top: SleepySpacing.xxs, bottom: SleepySpacing.xxs })
    .borderRadius(SleepyShapes.medium)
    .onClick((): void => {
      router.pushUrl({ url: $$.url });
    });
  }

  /**
   * 行最小高 — Android SettingsLayout 两分支:
   *  Material(SettingsListRow:405) 恒 heightIn(min = minRowHeight=52);
   *  Glasmio(SettingsPreferenceEntry:471) (hasDescription || content != null) ? 68 : 52。
   *  鸿蒙无 Glasmio 载体, 但 LiquidGlass 走 Glasmio 分支几何。
   */
  private mineRowMinHeight(detail: ResourceStr): number {
    if (this.dockTheme !== DOCK_THEME_LIQUID_GLASS) {
      return SettingsLayout.minRowHeight;
    }
    return this.hasDetail(detail) ? 68 : SettingsLayout.minRowHeight;
  }

  /** 行垂直内边距 — Glasmio 分支 12/8 二值, Material 分支恒 12 */
  private mineRowVerticalPadding(detail: ResourceStr): number {
    if (this.dockTheme !== DOCK_THEME_LIQUID_GLASS) {
      return SettingsLayout.rowVerticalPadding;
    }
    return this.hasDetail(detail) ? 12 : 8;
  }

  private hasDetail(detail: ResourceStr): boolean {
    return detail !== '' && detail !== undefined && detail !== null;
  }

  @Builder
  MineRow($$: MineRowParams) {
    Column() {
      if ($$.showTopSeparator) {
        Row() {
          Row()
            .width('100%')
            .height(1)
            .backgroundColor(SettingsLayout.separatorColor(this.darkMode));
        }
        .width('100%')
        .height(1)
        .padding({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset });
      }
      Row({ space: 0 }) {
        if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
          Image(this.leadingIconResource($$.icon))
            .width(22).height(22)
            .fillColor(colors(this.darkMode).primary);
        } else {
          Row() {
            Image(this.leadingIconResource($$.icon))
              .width(20).height(20)
              .fillColor(colors(this.darkMode).onPrimaryContainer);
          }
          .width(36)
          .height(36)
          .borderRadius(SleepyShapes.medium)
          .backgroundColor(colors(this.darkMode).primaryContainer)
          .justifyContent(FlexAlign.Center);
        }
        Text($$.title)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontColor(colors(this.darkMode).onSurface)
          .layoutWeight(1)
          .margin({ left: SettingsLayout.controlGap });
        if (this.hasDetail($$.detail)) {
          Text($$.detail)
            .fontSize(SettingsLayout.descriptionStyle.fontSize)
            .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
            .fontColor(colors(this.darkMode).onSurfaceVariant)
            .margin({ right: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 16 : 0 });
        }
        // Android MineScreen.SettingsItem 恒传 showDisclosure = true（两种主题都显示右箭头）
        Image($r('app.media.ic_chevron_right'))
          .width(20).height(20)
          .fillColor(SettingsLayout.disclosureColor(this.darkMode))
          .margin({ left: SettingsLayout.controlGap });
      }
      .width('100%')
      .constraintSize({ minHeight: this.mineRowMinHeight($$.detail) })
      .padding({
        left: SettingsLayout.cardInset,
        right: SettingsLayout.cardInset,
        top: this.mineRowVerticalPadding($$.detail),
        bottom: this.mineRowVerticalPadding($$.detail)
      })
      .backgroundColor($$.highlighted ? withAlpha(colors(this.darkMode).primary, 0.10) : Color.Transparent)
      .alignItems(VerticalAlign.Center)
      .onClick((): void => {
        router.pushUrl({ url: $$.url });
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

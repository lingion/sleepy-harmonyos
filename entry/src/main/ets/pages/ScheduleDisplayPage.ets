/**
 * ScheduleDisplayPage — 课表显示设置
 *
 * 本页只显示渲染层真正会读、并且改了立刻能看到效果的项。
 *
 * 保留(有渲染层消费方, 已逐个核对源码):
 *   start_view    (AppPrefs.KEY_START_VIEW)
 *     → 读取点: pages/MainPage.ets(底栏页签顺序 + 启动页签)
 *              pages/SchedulePage.ets(初始视图模式)
 *       效果: 冷启动落在周视图 / 网格 / 今日, 底栏「课表」与「今日」的先后顺序
 *   show_view_switcher (AppPrefs.KEY_SHOW_VIEW_SWITCHER)
 *     → 读取点: pages/SchedulePage.ets 的 SegmentedSwitcher
 *       效果: 课表顶部那根「周视图 / 网格」切换栏是否出现
 *   display_mode  (AppPrefs.KEY_DISPLAY_MODE)
 *     → 读取点: pages/SchedulePage.ets:84 → components/CourseTableView.ets 的
 *       CardsGridView.cardTimeLabel / FullWeekView.sideTimeParts
 *       效果: 课表卡片与周视图列表侧栏, 节次 vs 时间 两套显示
 *   show_date     (AppPrefs.KEY_SHOW_DATE)
 *     → 读取点: pages/SchedulePage.ets:85 → CardsGridView 的表头日期
 *       效果: 网格视图每列表头显示具体日期
 *   visible_days  (AppPrefs.KEY_VISIBLE_DAYS)
 *     → 读取点: pages/SchedulePage.ets:86 → SchedulePage.getVisibleDays()
 *       → components/CourseTableView.ets 的 ForEach(this.visibleDays)
 *       效果: 隐藏/显示某几天的列与详情卡
 *   week_use_alias (AppPrefs.KEY_WEEK_USE_ALIAS)
 *     → 读取点: components/CourseTableView.ets 的 FullWeekView
 *       (@StorageProp(STORAGE_KEY_WEEK_USE_ALIAS))
 *       → FullWeekView 的周摘要迷你列表与详情面板课程行都走
 *         courseDisplayName(course, useAlias)
 *       效果: 周视图显示课程别名(别名为空回退原名)
 *   grid_use_alias (AppPrefs.KEY_GRID_USE_ALIAS)
 *     → 读取点: components/CourseTableView.ets 的 CardsGridView
 *       (@StorageProp(STORAGE_KEY_GRID_USE_ALIAS))
 *       → 网格卡片标题走 courseDisplayName(course, useAlias)
 *       效果: 网格视图显示课程别名(别名为空回退原名)
 *   holiday_grey_holiday / holiday_grey_weekend / holiday_ignore_workday / holiday_style
 *     → 读取点: utils/HolidayGrey.ets (holidayGreyOptions / holidayStyle /
 *       isStrikethroughStyle) → utils/HolidayRules.ets (shouldGreyDate /
 *       greyDaysForWeek) 判定 → 课表/冲突卡/小组件各渲染层按判定
 *       降课程卡 alpha, strikethrough 样式加删除线
 *       效果: 节假日与周末的课程卡灰显 (对齐 Android HolidayDisplaySettings)
 *
 * 分组结构对齐 Android ScheduleDisplayScreen:
 *   共同设置(CommonDisplaySettings) / 周视图(WeekDisplaySettings) / 网格(GridDisplaySettings)
 *
 * 冲突课程样式 — 对齐 Android ScheduleDisplayScreen.kt:64-127:
 *   conflict_style (stack/fold/rail 三选) + 随样式切换的参数滑杆
 *   (stack_inset / rail_inset 4~20dp, fold_size 8~28dp)。
 *   写 utils/ScheduleDisplayPrefs, 渲染层 ConflictCards.ets @StorageProp
 *   订阅同名 AppStorage 键, 一改即刻重渲染。
 *
 * 其余 Android 课表显示设置已全部接入 — 读写层 utils/ScheduleDisplayPrefs.ets,
 * 渲染消费点 components/CourseTableView.ets, 控件在本页 (12 项 + 冲突样式 4 项):
 *   grid_scale / week_scale / grid_corner_ratio   缩放与圆角滑杆
 *   grid_sub_info                                  网格卡片副信息三档(教室/教师/无)
 *   grid_row_scale / grid_pinch_zoom / grid_adaptive_height  行高系三项
 *   grid_show_separators / grid_long_break_spacing  网格实验室两开关
 *   week_two_column / week_two_column_mode / week_hide_empty_days  周视图三项
 */
import { router } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import {
  AppPrefs, START_VIEW_CARDS, START_VIEW_FULL, START_VIEW_TODAY,
  HOLIDAY_STYLE_GREY, HOLIDAY_STYLE_STRIKETHROUGH
} from '../utils/AppPrefs';
import {
  getGridScale, getWeekScale, getGridCornerRatio, getGridSubInfo,
  isGridAdaptiveHeight, isGridPinchZoom, getGridRowScale,
  isGridShowSeparators, isGridLongBreakSpacing,
  isWeekTwoColumn, getWeekTwoColumnMode, isWeekHideEmptyDays,
  setGridScale, setWeekScale, setGridCornerRatio, setGridSubInfo,
  setGridAdaptiveHeight, setGridPinchZoom, setGridRowScale,
  setGridShowSeparators, setGridLongBreakSpacing,
  setWeekTwoColumn, setWeekTwoColumnMode, setWeekHideEmptyDays,
  getConflictStyle, setConflictStyle,
  getConflictStackInset, setConflictStackInset,
  getConflictRailInset, setConflictRailInset,
  getConflictFoldSize, setConflictFoldSize,
  SCALE_MIN, SCALE_MAX, CORNER_RATIO_MIN, CORNER_RATIO_MAX,
  GRID_SUB_INFO_ROOM, GRID_SUB_INFO_TEACHER, GRID_SUB_INFO_NONE,
  TWO_COLUMN_MODE_DAYS, TWO_COLUMN_MODE_BALANCE,
  CONFLICT_STYLE_STACK, CONFLICT_STYLE_FOLD, CONFLICT_STYLE_RAIL,
  CONFLICT_INSET_MIN, CONFLICT_INSET_MAX,
  CONFLICT_FOLD_SIZE_MIN, CONFLICT_FOLD_SIZE_MAX
} from '../utils/ScheduleDisplayPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { DateUtils } from '../utils/DateUtils';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { SegmentedSwitcher } from '../components/NavigationComponents';

@Entry
@Component
struct ScheduleDisplayPage {
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  // 最近忙碌日 — Android ScheduleDisplayGroups.kt:63 nearestBusyDay 同款
  @State nearestBusyDay: boolean = false;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  /** 启动默认视图 — 对齐 Android ScheduleDisplayGroups.startView */
  @State startView: string = START_VIEW_CARDS;
  /** 视图切换栏是否显示 — 对齐 Android ScheduleDisplayGroups.showViewSwitcher */
  @State showViewSwitcher: boolean = true;
  /** 周视图显示别名 — 对齐 Android ScheduleDisplayGroups.WeekDisplaySettings.useAlias */
  @State weekUseAlias: boolean = false;
   /** 网格视图显示别名 — 对齐 Android ScheduleDisplayGroups.GridDisplaySettings.useAlias */
  @State gridUseAlias: boolean = false;
  // ── 课表显示设置 12 项 (读写层 ScheduleDisplayPrefs, 渲染消费 CourseTableView) ──
  /** issue#8 网格视图缩放 0.7~1.3 */
  @State gridScale: number = 1.0;
  /** issue#8 周视图缩放 0.7~1.3 */
  @State weekScale: number = 1.0;
  /** 卡片圆角比例 0~2 */
  @State gridCornerRatio: number = 1.0;
  /** 网格卡片副信息 room/teacher/none */
  @State gridSubInfo: string = GRID_SUB_INFO_ROOM;
  /** 实验室: 网格自适应行高 */
  @State gridAdaptive: boolean = false;
  /** 实验室: 双指捏放行高 */
  @State gridPinch: boolean = false;
  /** 行高比例 (双指捏放同步生效) 0.6~2.0 */
  @State gridRowScale: number = 1.0;
  /** 实验室: 网格分隔线 */
  @State gridSeparators: boolean = false;
  /** 实验室: 长课间留白 */
  @State gridLongBreak: boolean = false;
  /** 周视图两栏 */
  @State weekTwoColumn: boolean = false;
  /** 两栏模式 days/balance */
  @State weekTwoColumnMode: string = TWO_COLUMN_MODE_DAYS;
  /** 周视图隐藏无课日 */
  @State weekHideEmpty: boolean = false;
  // ── 冲突课程样式 4 项 (读写层 ScheduleDisplayPrefs, 渲染消费 ConflictCards) ──
  /** 冲突课程样式 stack/fold/rail — 对齐 Android ScheduleDisplayScreen.kt:40 (默认 rail) */
  @State conflictStyle: string = CONFLICT_STYLE_RAIL;
  /** 冲突叠层让宽 dp — 量程 4~20 (Android CONFLICT_TOP_INSET_RANGE) */
  @State conflictStackInset: number = 7;
  /** 冲突竖轨让宽 dp — 量程 4~20 (Android CONFLICT_TOP_INSET_RANGE) */
  @State conflictRailInset: number = 7;
  /** 冲突折角幅度 dp — 量程 8~28 (Android CONFLICT_FOLD_SIZE_RANGE) */
  @State conflictFoldSize: number = 16;
  /** 法定节假日课程灰显 — 对齐 Android HolidayDisplaySettings.holidayGrey (默认 true) */
  @State greyHoliday: boolean = true;
  /** 周末课程灰显 — 对齐 Android HolidayDisplaySettings.weekendGrey (默认 true) */
  @State greyWeekend: boolean = true;
  /** 补班日不灰显 — 对齐 Android HolidayDisplaySettings.ignoreWorkday (默认 true) */
  @State ignoreWorkday: boolean = true;
  /** 灰显样式 grey / strikethrough — 对齐 Android HolidayDisplaySettings.style (默认 grey) */
  @State holidayStyle: string = HOLIDAY_STYLE_GREY;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.displayMode = AppPrefs.getDisplayMode();
    this.showDate = AppPrefs.isShowDate();
    this.nearestBusyDay = AppPrefs.isNearestBusyDay();
    this.visibleDays = AppPrefs.getVisibleDays();
    this.startView = AppPrefs.getStartView();
    this.showViewSwitcher = AppPrefs.isShowViewSwitcher();
    this.weekUseAlias = AppPrefs.isWeekUseAlias();
    this.gridUseAlias = AppPrefs.isGridUseAlias();
    // 灰显四项 — 默认值与 Android AppPrefs 一致 (true / true / true / "grey")
    this.greyHoliday = AppPrefs.isHolidayGreyHoliday();
    this.greyWeekend = AppPrefs.isHolidayGreyWeekend();
    this.ignoreWorkday = AppPrefs.isHolidayIgnoreWorkday();
    this.holidayStyle = AppPrefs.getHolidayStyle();
    // 课表显示设置 12 项 — 读写层 ScheduleDisplayPrefs (context 版自由函数)
    const ctx: Context = getContext(this);
    this.gridScale = getGridScale(ctx);
    this.weekScale = getWeekScale(ctx);
    this.gridCornerRatio = getGridCornerRatio(ctx);
    this.gridSubInfo = getGridSubInfo(ctx);
    this.gridAdaptive = isGridAdaptiveHeight(ctx);
    this.gridPinch = isGridPinchZoom(ctx);
    this.gridRowScale = getGridRowScale(ctx);
    this.gridSeparators = isGridShowSeparators(ctx);
    this.gridLongBreak = isGridLongBreakSpacing(ctx);
    this.weekTwoColumn = isWeekTwoColumn(ctx);
    this.weekTwoColumnMode = getWeekTwoColumnMode(ctx);
    this.weekHideEmpty = isWeekHideEmptyDays(ctx);
    // 冲突课程样式 4 项 — 默认值与 Android AppPrefs 一致 (rail / 7 / 7 / 16)
    this.conflictStyle = getConflictStyle(ctx);
    this.conflictStackInset = getConflictStackInset(ctx);
    this.conflictRailInset = getConflictRailInset(ctx);
    this.conflictFoldSize = getConflictFoldSize(ctx);
  }

  private refreshWidgets(): void {
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error('ScheduleDisplayPage: refreshWidgets failed', e.message);
    });
  }

  private setDisplayMode(mode: string): void {
    this.displayMode = mode;
    AppPrefs.setDisplayMode(mode);
    this.refreshWidgets();
  }

  // 最近忙碌日写入 — 对齐 Android ScheduleDisplayGroups.kt:140
  // (onCheckedChange = 写偏好 + refreshWidgets(); 鸿蒙 WidgetUpdater.refreshAll 同款)
  private setNearestBusyDayToggle(v: boolean): void {
    this.nearestBusyDay = v;
    AppPrefs.setNearestBusyDay(v);
    this.refreshWidgets();
  }

  private setShowDate(value: boolean): void {
    this.showDate = value;
    AppPrefs.setShowDate(value);
    this.refreshWidgets();
  }

  /** 启动默认视图 — 对齐 Android onSelect: 0=full, 2=today, 其余=cards */
  private setStartView(index: number): void {
    let value: string = START_VIEW_CARDS;
    if (index === 0) {
      value = START_VIEW_FULL;
    } else if (index === 2) {
      value = START_VIEW_TODAY;
    }
    this.startView = value;
    AppPrefs.setStartView(value);
  }

  private setShowViewSwitcher(value: boolean): void {
    this.showViewSwitcher = value;
    AppPrefs.setShowViewSwitcher(value);
  }

  /** 周视图显示别名 — 对齐 Android WeekDisplaySettings 的 useAlias 开关 */
  private setWeekUseAlias(value: boolean): void {
    this.weekUseAlias = value;
    AppPrefs.setWeekUseAlias(value);
    // 别名是纯展示名, 小组件侧有独立开关, 这里不刷小组件
  }

  /** 网格视图显示别名 — 对齐 Android GridDisplaySettings 的 useAlias 开关 */
  private setGridUseAlias(value: boolean): void {
    this.gridUseAlias = value;
    AppPrefs.setGridUseAlias(value);
  }

  // ── 课表显示设置 12 项 setter — 写偏好即广播, 课表渲染层 @StorageProp 即刻重渲染 ──
  // 频率语义对齐 Android: 滑杆拖动只动本地回显, 松手才落库 (幽灵基线语义)。
  private commitGridScale(v: number): void {
    const c: number = Math.max(SCALE_MIN, Math.min(SCALE_MAX, v));
    this.gridScale = c;
    setGridScale(getContext(this), c);
  }

  private moveGridScale(v: number): void {
    this.gridScale = v;
  }

  private commitWeekScale(v: number): void {
    const c: number = Math.max(SCALE_MIN, Math.min(SCALE_MAX, v));
    this.weekScale = c;
    setWeekScale(getContext(this), c);
  }

  private moveWeekScale(v: number): void {
    this.weekScale = v;
  }

  private commitCornerRatio(v: number): void {
    const c: number = Math.max(CORNER_RATIO_MIN, Math.min(CORNER_RATIO_MAX, v));
    this.gridCornerRatio = c;
    setGridCornerRatio(getContext(this), c);
  }

  private moveCornerRatio(v: number): void {
    this.gridCornerRatio = v;
  }

  private setGridSubInfo(value: string): void {
    this.gridSubInfo = value;
    setGridSubInfo(getContext(this), value);
    this.refreshWidgets();
  }

  private setGridAdaptive(value: boolean): void {
    this.gridAdaptive = value;
    setGridAdaptiveHeight(getContext(this), value);
  }

  private setGridPinch(value: boolean): void {
    this.gridPinch = value;
    setGridPinchZoom(getContext(this), value);
  }

  private commitRowScale(v: number): void {
    this.gridRowScale = v;
    setGridRowScale(getContext(this), v);
  }

  private moveRowScale(v: number): void {
    this.gridRowScale = v;
  }

  private setGridSeparators(value: boolean): void {
    this.gridSeparators = value;
    setGridShowSeparators(getContext(this), value);
    this.refreshWidgets();
  }

  private setGridLongBreak(value: boolean): void {
    this.gridLongBreak = value;
    setGridLongBreakSpacing(getContext(this), value);
    this.refreshWidgets();
  }

  private setWeekTwoColumn(value: boolean): void {
    this.weekTwoColumn = value;
    setWeekTwoColumn(getContext(this), value);
  }

  private setWeekTwoColumnMode(value: string): void {
    this.weekTwoColumnMode = value;
    setWeekTwoColumnMode(getContext(this), value);
  }

  private setWeekHideEmpty(value: boolean): void {
    this.weekHideEmpty = value;
    setWeekHideEmptyDays(getContext(this), value);
  }

  // ── 冲突课程样式 — 对齐 Android ScheduleDisplayScreen.kt:72-127 ──
  // 频率语义与页内其他滑杆一致: 拖动只动本地回显, 松手才落库。

  /** 样式分段下标 — stack=0, fold=1, rail=2 (对齐 Android options 顺序) */
  private conflictStyleIndex(): number {
    if (this.conflictStyle === CONFLICT_STYLE_STACK) {
      return 0;
    }
    if (this.conflictStyle === CONFLICT_STYLE_FOLD) {
      return 1;
    }
    return 2;
  }

  /** 样式切换 — 对齐 Android onSelect: 写 setConflictStyle, 滑杆随样式切换 */
  private setConflictStyleByIndex(index: number): void {
    this.conflictStyle = index === 0 ? CONFLICT_STYLE_STACK
      : (index === 1 ? CONFLICT_STYLE_FOLD : CONFLICT_STYLE_RAIL);
    setConflictStyle(getContext(this), this.conflictStyle);
  }

  private moveConflictStackInset(v: number): void {
    this.conflictStackInset = Math.round(v);
  }

  private commitConflictStackInset(v: number): void {
    this.conflictStackInset = Math.round(v);
    setConflictStackInset(getContext(this), this.conflictStackInset);
  }

  private moveConflictRailInset(v: number): void {
    this.conflictRailInset = Math.round(v);
  }

  private commitConflictRailInset(v: number): void {
    this.conflictRailInset = Math.round(v);
    setConflictRailInset(getContext(this), this.conflictRailInset);
  }

  private moveConflictFoldSize(v: number): void {
    this.conflictFoldSize = Math.round(v);
  }

  private commitConflictFoldSize(v: number): void {
    this.conflictFoldSize = Math.round(v);
    setConflictFoldSize(getContext(this), this.conflictFoldSize);
  }

  // ── 节假日显示(灰显) — 对齐 Android ScheduleDisplayGroups.HolidayDisplaySettings ──

  /** 灰显样式分段下标 — grey=0, strikethrough=1 */
  private holidayStyleIndex(): number {
    return this.holidayStyle === HOLIDAY_STYLE_STRIKETHROUGH ? 1 : 0;
  }

  private setHolidayStyleByIndex(index: number): void {
    this.holidayStyle = index === 1 ? HOLIDAY_STYLE_STRIKETHROUGH : HOLIDAY_STYLE_GREY;
    AppPrefs.setHolidayStyle(this.holidayStyle);
  }

  /** 法定节假日灰显 — Android 的开关回调只写偏好不刷小组件, 这里保持一致 */
  private setHolidayGreyHoliday(value: boolean): void {
    this.greyHoliday = value;
    AppPrefs.setHolidayGreyHoliday(value);
  }

  /** 周末灰显 — 关掉时 UI 同步隐藏「补班日不灰显」行 (Android ScheduleDisplayGroups.kt:277) */
  private setHolidayGreyWeekend(value: boolean): void {
    this.greyWeekend = value;
    AppPrefs.setHolidayGreyWeekend(value);
  }

  private setHolidayIgnoreWorkday(value: boolean): void {
    this.ignoreWorkday = value;
    AppPrefs.setHolidayIgnoreWorkday(value);
  }

  /** 启动视图当前选中项下标 — 对齐 Android when(startView) { full→0, today→2, else→1 } */
  private startViewIndex(): number {
    if (this.startView === START_VIEW_FULL) {
      return 0;
    }
    if (this.startView === START_VIEW_TODAY) {
      return 2;
    }
    return 1;
  }

  /** 本地化星期名 — day_names 数组资源, 对齐 Android DateUtils.localizedDay */
  private localDayName(day: number): string {
    if (day < 1 || day > 7) {
      return '';
    }
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

  private toggleDay(day: number, on: boolean): void {
    const next: Set<number> = new Set(this.visibleDays);
    if (on) {
      next.add(day);
    } else {
      next.delete(day);
    }
    if (next.size === 0) {
      // 至少保留一天, 否则课表会空掉
      return;
    }
    this.visibleDays = next;
    AppPrefs.setVisibleDays(next);
    this.refreshWidgets();
  }

  build() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.pg_display_settings'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          this.SectionHeader($r('app.string.pg_common_section'), $r('app.string.pg_common_section_sub'));

          // 默认课表视图 — 对齐 Android ScheduleDisplayGroups.CommonDisplaySettings
          // 的第一个 SettingsFlatCard(标题 + 副标题 + 三选一分段)。
          Column() {
            Text($r('app.string.pg_default_view')).fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Text($r('app.string.pg_default_view_sub')).fontSize(12)
              .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4, bottom: 8 });
            SegmentedSwitcher({
              labels: [
                getContext(this).resourceManager.getStringSync($r('app.string.settings_start_view_full')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_start_view_cards')),
                getContext(this).resourceManager.getStringSync($r('app.string.tab_today'))
              ],
              selectedIndex: this.startViewIndex(),
              isDark: this.isDark,
              onSelect: (index: number) => { this.setStartView(index); }
            })
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 显示视图切换栏 — 对齐 Android 的 DisplaySettingsGroup { SettingToggleRow }
          Column() {
            this.ToggleRow($r('app.string.settings_show_view_switcher'),
              $r('app.string.pg_view_switcher_sub'), this.showViewSwitcher, (v: boolean) => {
                this.setShowViewSwitcher(v);
              });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          this.SectionHeader($r('app.string.pg_course_display_section'), $r('app.string.pg_affects_widgets_sub'));

          Column() {
            Text($r('app.string.settings_display_mode')).fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            this.OptionRow($r('app.string.pg_display_node_full'), $r('app.string.settings_display_node_sub'), this.displayMode === 'node',
              () => { this.setDisplayMode('node'); });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.OptionRow($r('app.string.pg_display_time_full'), $r('app.string.settings_display_time_sub'), this.displayMode === 'time',
              () => { this.setDisplayMode('time'); });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 最近忙碌日 — 对齐 Android ScheduleDisplayGroups.kt:137-140 (strings.xml:544-545)
          Column() {
            this.ToggleRow($r('app.string.settings_nearest_busy_day'),
              $r('app.string.settings_nearest_busy_day_sub'), this.nearestBusyDay, (v: boolean) => {
                this.setNearestBusyDayToggle(v);
              });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Column() {
            Text($r('app.string.settings_visible_days')).fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Text($r('app.string.pg_visible_days_sub_hm')).fontSize(12)
              .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4, bottom: 8 });
            ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
              Row() {
                Text(this.localDayName(day)).fontSize(15)
                  .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
                Toggle({ type: ToggleType.Switch, isOn: this.visibleDays.has(day) })
                  .onChange((on: boolean) => { this.toggleDay(day, on); })
                  .selectedColor(colors(this.isDark).primary);
              }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
            }, (day: number) => `day-${day}`);
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Column() {
            this.ToggleRow($r('app.string.pg_show_date'), $r('app.string.pg_show_date_sub_grid'), this.showDate, (v: boolean) => {
              this.setShowDate(v);
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 周视图分组 (对齐 Android ScheduleDisplayScreen 的 WeekDisplaySettings) ──
          this.SectionHeader($r('app.string.settings_start_view_full'), $r('app.string.pg_week_view_section_sub'));

          // 周视图缩放 — issue#8 滑杆, 松手落库即广播
          Column() {
            this.SliderRow($r('app.string.settings_pill_week_scale'), this.weekScale, SCALE_MIN, SCALE_MAX,
              (v: number) => { this.moveWeekScale(v); },
              (v: number) => { this.commitWeekScale(v); });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 两栏显示 + 模式 — 对齐 Android WeekDisplaySettings 的 toggle + DisplayModeOption
          Column() {
            this.ToggleRow($r('app.string.settings_week_two_column'),
              $r('app.string.pg_two_column_sub'), this.weekTwoColumn, (v: boolean) => {
                this.setWeekTwoColumn(v);
              });
            if (this.weekTwoColumn) {
              Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
              this.OptionRow($r('app.string.settings_week_two_column_days'), $r('app.string.pg_split_days_sub'),
                this.weekTwoColumnMode === TWO_COLUMN_MODE_DAYS,
                () => { this.setWeekTwoColumnMode(TWO_COLUMN_MODE_DAYS); });
              Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
              this.OptionRow($r('app.string.settings_week_two_column_balance'), $r('app.string.pg_balance_sub'),
                this.weekTwoColumnMode === TWO_COLUMN_MODE_BALANCE,
                () => { this.setWeekTwoColumnMode(TWO_COLUMN_MODE_BALANCE); });
            }
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 隐藏无课日
          Column() {
            this.ToggleRow($r('app.string.settings_week_hide_empty'),
              $r('app.string.pg_hide_empty_sub'), this.weekHideEmpty, (v: boolean) => {
                this.setWeekHideEmpty(v);
              });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Column() {
            this.ToggleRow($r('app.string.settings_week_alias'), $r('app.string.pg_alias_desc'), this.weekUseAlias, (v: boolean) => {
              this.setWeekUseAlias(v);
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 网格分组 (对齐 Android ScheduleDisplayScreen 的 GridDisplaySettings) ──
          this.SectionHeader($r('app.string.settings_start_view_cards'), $r('app.string.pg_grid_section_sub'));

          // 网格缩放 — issue#8 滑杆
          Column() {
            this.SliderRow($r('app.string.settings_pill_scale'), this.gridScale, SCALE_MIN, SCALE_MAX,
              (v: number) => { this.moveGridScale(v); },
              (v: number) => { this.commitGridScale(v); });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.SliderRow($r('app.string.settings_pill_corner'), this.gridCornerRatio, CORNER_RATIO_MIN, CORNER_RATIO_MAX,
              (v: number) => { this.moveCornerRatio(v); },
              (v: number) => { this.commitCornerRatio(v); });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 冲突课程样式 — 对齐 Android ScheduleDisplayScreen.kt:64-127: 子标题 +
          //    三档分段 (stack/fold/rail) + 随样式切换的参数滑杆。写 ScheduleDisplayPrefs,
          //    渲染层 ConflictCards.ets @StorageProp 订阅即刻重渲染 ──
          Column() {
            Text($r('app.string.settings_conflict_style')).fontSize(14).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .padding({ left: 4, bottom: 4 });
            SegmentedSwitcher({
              labels: [
                getContext(this).resourceManager.getStringSync($r('app.string.settings_conflict_stack')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_conflict_fold')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_conflict_rail'))
              ],
              selectedIndex: this.conflictStyleIndex(),
              isDark: this.isDark,
              onSelect: (index: number) => { this.setConflictStyleByIndex(index); }
            });
            if (this.conflictStyle === CONFLICT_STYLE_STACK) {
              this.DpSliderRow($r('app.string.settings_conflict_stack_inset'), this.conflictStackInset,
                CONFLICT_INSET_MIN, CONFLICT_INSET_MAX,
                (v: number) => { this.moveConflictStackInset(v); },
                (v: number) => { this.commitConflictStackInset(v); });
            } else if (this.conflictStyle === CONFLICT_STYLE_FOLD) {
              this.DpSliderRow($r('app.string.settings_conflict_fold_size'), this.conflictFoldSize,
                CONFLICT_FOLD_SIZE_MIN, CONFLICT_FOLD_SIZE_MAX,
                (v: number) => { this.moveConflictFoldSize(v); },
                (v: number) => { this.commitConflictFoldSize(v); });
            } else {
              this.DpSliderRow($r('app.string.settings_conflict_rail_inset'), this.conflictRailInset,
                CONFLICT_INSET_MIN, CONFLICT_INSET_MAX,
                (v: number) => { this.moveConflictRailInset(v); },
                (v: number) => { this.commitConflictRailInset(v); });
            }
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 网格卡片副信息 — 三档分段 (对齐 Android SegmentedSwitcher room/teacher/none)
          Column() {
            Text($r('app.string.settings_grid_sub_info')).fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            SegmentedSwitcher({
              labels: [
                getContext(this).resourceManager.getStringSync($r('app.string.settings_grid_sub_room')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_grid_sub_teacher')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_grid_sub_none'))
              ],
              selectedIndex: this.gridSubInfo === GRID_SUB_INFO_TEACHER ? 1
                : (this.gridSubInfo === GRID_SUB_INFO_NONE ? 2 : 0),
              isDark: this.isDark,
              onSelect: (index: number) => {
                if (index === 1) {
                  this.setGridSubInfo(GRID_SUB_INFO_TEACHER);
                } else if (index === 2) {
                  this.setGridSubInfo(GRID_SUB_INFO_NONE);
                } else {
                  this.setGridSubInfo(GRID_SUB_INFO_ROOM);
                }
              }
            }).margin({ top: 8 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Column() {
            this.ToggleRow($r('app.string.settings_grid_alias'), $r('app.string.pg_alias_desc'), this.gridUseAlias, (v: boolean) => {
              this.setGridUseAlias(v);
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 实验室开关 — 对齐 Android GridDisplaySettings 的 advanced_experimental 分段
          Column() {
            Text($r('app.string.pg_experimental')).fontSize(14).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .padding({ left: 4, bottom: 4 });
            this.ToggleRow($r('app.string.settings_grid_adaptive_height'),
              $r('app.string.pg_adaptive_sub'), this.gridAdaptive, (v: boolean) => {
                this.setGridAdaptive(v);
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.ToggleRow($r('app.string.settings_grid_pinch_zoom'),
              $r('app.string.pg_pinch_sub'), this.gridPinch, (v: boolean) => {
                this.setGridPinch(v);
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.SliderRow($r('app.string.pg_row_scale'), this.gridRowScale, 0.6, 2.0,
              (v: number) => { this.moveRowScale(v); },
              (v: number) => { this.commitRowScale(v); });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.ToggleRow($r('app.string.settings_grid_show_separators'),
              $r('app.string.settings_grid_show_separators_sub'), this.gridSeparators, (v: boolean) => {
                this.setGridSeparators(v);
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.ToggleRow($r('app.string.settings_grid_long_break_spacing'),
              $r('app.string.pg_long_break_sub'), this.gridLongBreak, (v: boolean) => {
                this.setGridLongBreak(v);
              });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 节假日显示分组 (对齐 Android ScheduleDisplayScreen.kt:220-222, 组合在
          //    GridDisplaySettings 之后) — HolidayDisplaySettings 的四项, 文案逐字对齐
          //    Android values-zh-rCN/settings_appearance.xml + strings.xml ──
          this.SectionHeader($r('app.string.pg_holiday_display_section'), $r('app.string.pg_holiday_display_sub'));

          Column() {
            this.ToggleRow($r('app.string.settings_holiday_holiday'),
              $r('app.string.settings_holiday_holiday_sub'), this.greyHoliday, (v: boolean) => {
                this.setHolidayGreyHoliday(v);
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

            this.ToggleRow($r('app.string.settings_holiday_weekend'),
              $r('app.string.settings_holiday_weekend_sub'), this.greyWeekend, (v: boolean) => {
                this.setHolidayGreyWeekend(v);
              });

            // 补班日不灰显 — Android 只在周末灰显开启时显示这一行 (ScheduleDisplayGroups.kt:277)
            if (this.greyWeekend) {
              Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

              this.ToggleRow($r('app.string.settings_appearance_workday_visible'),
                $r('app.string.settings_holiday_workday_sub'), this.ignoreWorkday, (v: boolean) => {
                  this.setHolidayIgnoreWorkday(v);
                });
            }

            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

            // 灰显样式 — Android SegmentedSwitcher 两档 (ScheduleDisplayGroups.kt:285-294)
            Text($r('app.string.settings_holiday_style')).fontSize(15).fontColor(colors(this.isDark).onSurface)
              .padding({ top: 8, bottom: 8, left: 4, right: 4 });
            SegmentedSwitcher({
              labels: [
                getContext(this).resourceManager.getStringSync($r('app.string.settings_holiday_style_grey')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_holiday_style_strikethrough'))
              ],
              selectedIndex: this.holidayStyleIndex(),
              isDark: this.isDark,
              onSelect: (index: number) => {
                this.setHolidayStyleByIndex(index);
              }
            })
              .margin({ left: 4, right: 4, bottom: 8 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder SectionHeader(title: ResourceStr, subtitle: ResourceStr) {
    Column() {
      Text(title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onBackground);
      Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
    }.width('100%').padding({ top: 8, left: 4 }).alignItems(HorizontalAlign.Start);
  }

  @Builder OptionRow(label: ResourceStr, subtitle: ResourceStr, selected: boolean, onClick: () => void) {
    Row() {
      Column() {
        Text(label).fontSize(15)
          .fontColor(selected ? colors(this.isDark).primary : colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      if (selected) {
        Text('✓').fontSize(16).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
      }
    }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 }).onClick(onClick);
  }

  @Builder ToggleRow(label: ResourceStr, subtitle: ResourceStr, checked: boolean, onCheckedChange: (v: boolean) => void) {
    Row() {
      Column() {
        Text(label).fontSize(15).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Toggle({ type: ToggleType.Switch, isOn: checked })
        .onChange(onCheckedChange)
        .selectedColor(colors(this.isDark).primary);
    }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
  }

  /**
   * 显示滑杆 (缩放/圆角/行高系共用) — 对齐 Android DisplaySlider:
   * 拖动只动本地回显 (onMove), 松手/点轨才落库 (onCommit)。
   */
  @Builder SliderRow(label: ResourceStr, value: number, min: number, max: number,
    onMove: (v: number) => void, onCommit: (v: number) => void) {
    Column() {
      Row() {
        Text(label).fontSize(15).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        Text(`${Math.round(value * 100)}%`)
          .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
      }.width('100%').padding({ top: 4, bottom: 2, left: 4, right: 4 });
      Slider({ value: value, min: min, max: max, step: 0.05, style: SliderStyle.OutSet })
        .width('100%')
        .selectedColor(colors(this.isDark).primary)
        .blockColor(colors(this.isDark).primary)
        .trackColor(colors(this.isDark).surfaceContainerHighest)
        .onChange((v: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            onCommit(v);
          } else {
            onMove(v);
          }
        });
    }.width('100%');
  }

  /**
   * dp 值滑杆 (冲突课程参数) — 对齐 Android DisplaySlider 的 dp 口径:
   * 值文本 "${v}dp", 取整步进 1 (Android onValueChange 里 roundToInt)。
   */
  @Builder DpSliderRow(label: ResourceStr, value: number, min: number, max: number,
    onMove: (v: number) => void, onCommit: (v: number) => void) {
    Column() {
      Row() {
        Text(label).fontSize(15).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        Text(`${Math.round(value)}dp`)
          .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
      }.width('100%').padding({ top: 4, bottom: 2, left: 4, right: 4 });
      Slider({ value: value, min: min, max: max, step: 1, style: SliderStyle.OutSet })
        .width('100%')
        .selectedColor(colors(this.isDark).primary)
        .blockColor(colors(this.isDark).primary)
        .trackColor(colors(this.isDark).surfaceContainerHighest)
        .onChange((v: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            onCommit(Math.round(v));
          } else {
            onMove(Math.round(v));
          }
        });
    }.width('100%');
  }
}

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
  HOLIDAY_STYLE_GREY, HOLIDAY_STYLE_STRIKETHROUGH,
  NEAREST_BUSY_DAY_TRIGGER_AFTER_CLASSES, NEAREST_BUSY_DAY_TRIGGER_EMPTY_DAY,
  getNearestBusyDayTrigger, setNearestBusyDayTrigger,
  isNearestBusyDaySchedule, setNearestBusyDaySchedule,
  isNearestBusyDayToday, setNearestBusyDayToday,
  isNearestBusyDayWidgetToday, setNearestBusyDayWidgetToday,
  isNearestBusyDayWidgetTwoDay, setNearestBusyDayWidgetTwoDay,
  isNearestBusyDayWidgetWeekGrid, setNearestBusyDayWidgetWeekGrid,
  isNearestBusyDayWidgetWeekList, setNearestBusyDayWidgetWeekList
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
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { DateUtils } from '../utils/DateUtils';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { TimePickerField } from '../components/DateTimePickers';
import { DisplayModeOption, SettingsChoiceControl, SettingToggleRow, SettingsCard, SettingsFlatCard } from '../components/SettingsCards';
import { SettingsLayout, SettingsFooter, SettingsListRow, SettingsGroupedList, SettingsGroupedContent, SettingsSection, SettingsPreferenceEntry, SettingsSectionTitle } from '../components/SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { isGridAutoHideEmptyEvening, setGridAutoHideEmptyEvening, getGridEveningStart, setGridEveningStart } from '../utils/TimetableViewportPolicy';
import { withAlpha } from '../utils/HolidayGrey';

/**
 * DisplayGroupShell — Android DisplaySettingsGroup(ScheduleDisplayGroups.kt:44-70) 双分支:
 * Glasmio → SettingsGroupedList { richContent ? SettingsGroupedContent(h20 v16, spacedBy cardGap) : 裸行 };
 * Material → Surface(shapes.large, surfaceContainer) { Column padding16 spacedBy12 }。
 * Android 组内 ScheduleDisplayContent 自身是 Column(spacedBy 8) 单子项,
 * 该内层列由各 content builder 自带; shell 行距恒 cardGap=12 (两分支一致)。
 * ArkTS arkts-no-standalone-this 禁止 @Builder 方法参数收含 this 的 lambda,
 * 用 @Component + @BuilderParam 尾随闭包承载(与 ReminderCardShell 同法)。
 */
/** 开关行参数 — ArkTS 显式 interface */
interface ScheduleToggleRowParams {
  label: ResourceStr;
  subtitle: ResourceStr;
  checked: boolean;
  onCheckedChange: (v: boolean) => void;
  showTopSeparator?: boolean;
  /** 外层分组是否已经内缩, 缺省为是 */
  hasLeadingInset?: boolean;
}

/** 单选行参数 — ArkTS 显式 interface */
interface OptionRowParams {
  label: ResourceStr;
  subtitle: ResourceStr;
  selected: boolean;
  onClick: () => void;
  showTopSeparator?: boolean;
  hasLeadingInset?: boolean;
}

/** 开关行参数 — ArkTS 要求对象字面量对应显式 interface (arkts-no-untyped-obj-literals) */
interface DisplaySliderParams {
  label: ResourceStr;
  value: number;
  min: number;
  max: number;
  onMove: (v: number) => void;
  onCommit: (v: number) => void;
  initial: number;
}

interface RowSwitchParams {
  checked: boolean;
  onCheckedChange: (v: boolean) => void;
}

@Component
struct DisplayGroupShell {
  /** Android richContent=true → Glasmio 分支加 SettingsGroupedContent(h20 v16) */
  richContent: boolean = false;
  @BuilderParam content: () => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      SettingsGroupedList() {
        if (this.richContent) {
          SettingsGroupedContent({
            horizontalInset: SettingsLayout.cardInset,
            verticalInset: 16,
            content: (): void => { this.content(); }
          });
        } else {
          this.content()
        }
      }
    } else {
      Column({ space: SettingsLayout.cardGap }) {
        this.content()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .borderRadius(SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer)
    }
  }
}

@Entry
@Component
struct ScheduleDisplayPage {
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  // 最近忙碌日 — Android ScheduleDisplayGroups.kt:63 nearestBusyDay 同款
  @State nearestBusyDay: boolean = false;
  /** 跳转时机 after_classes(上完课后) / empty_day(仅全天无课) — 对齐 Android nearestTrigger */
  @State nearestTrigger: string = NEAREST_BUSY_DAY_TRIGGER_AFTER_CLASSES;
  /** 生效范围 — 对齐 Android ScheduleDisplayGroups.kt nearestSchedule / nearestToday / nearestWidget* */
  @State nearestSchedule: boolean = true;
  @State nearestToday: boolean = true;
  @State nearestWidgetToday: boolean = true;
  @State nearestWidgetTwoDay: boolean = true;
  @State nearestWidgetWeekGrid: boolean = true;
  @State nearestWidgetWeekList: boolean = true;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  /** 启动默认视图 — 对齐 Android ScheduleDisplayGroups.startView */
  @State startView: string = START_VIEW_CARDS;
  /** 视图切换栏是否显示 — 对齐 Android ScheduleDisplayGroups.showViewSwitcher */
  @State showViewSwitcher: boolean = true;
  /** 周视图显示别名 — 对齐 Android ScheduleDisplayGroups.WeekDisplaySettings.useAlias */
  @State weekUseAlias: boolean = false;
   /** 网格视图显示别名 — 对齐 Android ScheduleDisplayGroups.GridDisplaySettings.useAlias */
  @State gridUseAlias: boolean = false;
  /** 内容区滚动偏移 — 驱动 SleepySubpageScaffold 顶栏滚动变色 (对应 Android nestedScroll 接线) */
  @State scrollY: number = 0;
  /** 四组可折叠设置默认收起 — 对齐 Android ScheduleDisplayScreen 的 xxxExpanded = false */
  @State weekExpanded: boolean = false;
  @State gridExpanded: boolean = false;
  @State conflictExpanded: boolean = false;
  @State holidayExpanded: boolean = false;
  @State daysExpanded: boolean = false;
  /** 内容区 Scroller — 在 onDidScroll 中回填 scrollY, 对齐已迁移子页惯例 */
  private scroller: Scroller = new Scroller();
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
  @State gridAutoHideEvening: boolean = false;
  @State gridEveningStart: string = '18:00';
  @State sliderWidth: number = 0;
  /** Android LocalMaterialOptionRowInset 根默认 0.dp (SettingsLayout.kt:61) — 页面级 Provide,
   * SettingsGroupedList/SettingsCard 各自 @Provide 覆写, DisplayGroupShell 不覆写 → 行内缩 0 */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  @State gridScaleBaseline: number = 1;
  @State weekScaleBaseline: number = 1;
  @State cornerBaseline: number = 1;
  @State conflictStackBaseline: number = 7;
  @State conflictRailBaseline: number = 7;
  @State conflictFoldBaseline: number = 16;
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
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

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
    this.gridAutoHideEvening = isGridAutoHideEmptyEvening(ctx);
    this.gridEveningStart = getGridEveningStart(ctx);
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
    this.gridScaleBaseline = this.gridScale;
    this.weekScaleBaseline = this.weekScale;
    this.cornerBaseline = this.gridCornerRatio;
    this.conflictStackBaseline = this.conflictStackInset;
    this.conflictRailBaseline = this.conflictRailInset;
    this.conflictFoldBaseline = this.conflictFoldSize;
    // 最近忙碌日子项 — 默认值与 Android AppPrefs 一致 (after_classes / 全部生效)
    this.nearestTrigger = getNearestBusyDayTrigger(ctx);
    this.nearestSchedule = isNearestBusyDaySchedule(ctx);
    this.nearestToday = isNearestBusyDayToday(ctx);
    this.nearestWidgetToday = isNearestBusyDayWidgetToday(ctx);
    this.nearestWidgetTwoDay = isNearestBusyDayWidgetTwoDay(ctx);
    this.nearestWidgetWeekGrid = isNearestBusyDayWidgetWeekGrid(ctx);
    this.nearestWidgetWeekList = isNearestBusyDayWidgetWeekList(ctx);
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

  /** 跳转时机写入 — 对齐 Android onSelect: 写偏好 + refreshWidgets() */
  private setNearestBusyDayTriggerByIndex(index: number): void {
    this.nearestTrigger = index === 1 ? NEAREST_BUSY_DAY_TRIGGER_EMPTY_DAY : NEAREST_BUSY_DAY_TRIGGER_AFTER_CLASSES;
    setNearestBusyDayTrigger(getContext(this), this.nearestTrigger);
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
    // 滑杆步进就是 0.05, 这里只消掉浮点误差。安卓在单精度下截断, 1.15 乘 20 恰好得 23;
    // 这里是双精度, 截断会得 22 而把 115% 存成 110%, 所以取最近档位。
    const c: number = Math.max(SCALE_MIN, Math.min(SCALE_MAX, Math.round(v * 20) / 20));
    this.gridScale = c;
    setGridScale(getContext(this), c);
  }

  private moveGridScale(v: number): void {
    this.gridScale = Math.round(v * 20) / 20;
  }

  private commitWeekScale(v: number): void {
    const c: number = Math.max(SCALE_MIN, Math.min(SCALE_MAX, Math.round(v * 20) / 20));
    this.weekScale = c;
    setWeekScale(getContext(this), c);
  }

  private moveWeekScale(v: number): void {
    this.weekScale = Math.round(v * 20) / 20;
  }

  private commitCornerRatio(v: number): void {
    const c: number = Math.max(CORNER_RATIO_MIN, Math.min(CORNER_RATIO_MAX, Math.round(v * 20) / 20));
    this.gridCornerRatio = c;
    setGridCornerRatio(getContext(this), c);
  }

  private moveCornerRatio(v: number): void {
    this.gridCornerRatio = Math.round(v * 20) / 20;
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
      // 至少保留一天, 否则课表会空掉。系统开关点下去后自身已经变成关, 绑定值不变就不会弹回,
      // 所以先让状态跟到空集, 下一拍再放回原值。
      const previous: Set<number> = this.visibleDays;
      this.visibleDays = next;
      setTimeout((): void => { this.visibleDays = previous; }, 0);
      return;
    }
    this.visibleDays = next;
    AppPrefs.setVisibleDays(next);
    this.refreshWidgets();
  }

  /** Android SettingsLayout.isGlasmioSettings = uiStyle==LiquidGlass(GlassHost 恒在场), 鸿蒙 dockTheme 同口径 */
  private glasmioSettings(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.mine_schedule_settings'),
        onBack: (): void => { router.back(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.PageBody(); }
      })
    }
    .width('100%').height('100%');
  }

  @Builder
  PageBody() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          // 分组标题到卡片只留标题自带的 8, 不叠加外层 space
          Column() {
            SettingsSectionTitle({ title: $r('app.string.settings_appearance_common') });

            // 默认课表视图 — 对齐 Android ScheduleDisplayGroups.CommonDisplaySettings
            // 的第一个 SettingsFlatCard(标题 + 副标题 + 三选一分段)。
            SettingsFlatCard({
                title: $r('app.string.settings_appearance_default_view'),
                subtitle: $r('app.string.settings_appearance_default_view_sub'),
                options: [
                  getContext(this).resourceManager.getStringSync($r('app.string.settings_start_view_full')),
                  getContext(this).resourceManager.getStringSync($r('app.string.settings_start_view_cards')),
                  getContext(this).resourceManager.getStringSync($r('app.string.tab_today'))
                ],
                selectedKey: this.startViewIndex(),
                onSelect: (index: number) => { this.setStartView(index); }
            });
          }
          .width('100%');

          // 显示视图切换栏 — Android DisplaySettingsGroup(richContent=true){SettingToggleRow}
          DisplayGroupShell({ richContent: true }) {
            this.ToggleRow({ label: $r('app.string.settings_show_view_switcher'), subtitle: '', checked: this.showViewSwitcher, onCheckedChange: (v: boolean) => {
                this.setShowViewSwitcher(v);
              }, showTopSeparator: false });
          }

          SettingsCard({
            title: $r('app.string.settings_visible_days'),
            expanded: this.daysExpanded,
            onToggle: (): void => { this.daysExpanded = !this.daysExpanded; },
            content: (): void => { this.VisibleDaysContent(); }
          });
          DisplayGroupShell({ richContent: true }) {
            this.ToggleRow({ label: $r('app.string.settings_appearance_header_date'), subtitle: $r('app.string.settings_appearance_header_date_sub'), checked: this.showDate, onCheckedChange: (v: boolean) => {
              this.setShowDate(v);
            }, showTopSeparator: false });
          }
          SettingsFlatCard({
              title: $r('app.string.settings_display_mode'),
              subtitle: $r('app.string.settings_appearance_time_scope'),
              options: [
                getContext(this).resourceManager.getStringSync($r('app.string.settings_display_node')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_display_time'))
              ],
              selectedKey: this.displayMode === 'node' ? 0 : 1,
              onSelect: (index: number): void => { this.setDisplayMode(index === 0 ? 'node' : 'time'); }
          });

          // 最近忙碌日 — Android DisplaySettingsGroup(richContent=true) (ScheduleDisplayGroups.kt:166-243)
          DisplayGroupShell({ richContent: true }) {
            this.ToggleRow({ label: $r('app.string.settings_nearest_busy_day'), subtitle: $r('app.string.settings_nearest_busy_day_sub'), checked: this.nearestBusyDay, onCheckedChange: (v: boolean) => {
                this.setNearestBusyDayToggle(v);
              }, showTopSeparator: false });
            if (this.nearestBusyDay) {
              // Android kt:180 HorizontalDivider(outlineVariant.copy(alpha=0.5f)) — Glasmio 分支也画(非 SubDivider)
              Row().width('100%').height(1).backgroundColor(withAlpha(colors(this.isDark).outlineVariant, 0.5));
              Column({ space: SettingsLayout.controlGap }) {
                Column({ space: SettingsLayout.descriptionGap }) {
                  Text($r('app.string.settings_nearest_busy_day_trigger'))
                    .fontSize(SettingsLayout.itemStyle.fontSize)
                    .lineHeight(SettingsLayout.itemStyle.lineHeight)
                    .fontColor(colors(this.isDark).onSurface);
                  Text($r('app.string.settings_nearest_busy_day_trigger_sub'))
                    .fontSize(SettingsLayout.descriptionStyle.fontSize)
                    .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                    .fontColor(colors(this.isDark).onSurfaceVariant);
                }.width('100%').alignItems(HorizontalAlign.Start);
                SettingsChoiceControl({
                  labels: [
                    getContext(this).resourceManager.getStringSync($r('app.string.settings_nearest_busy_day_trigger_after_classes')),
                    getContext(this).resourceManager.getStringSync($r('app.string.settings_nearest_busy_day_trigger_empty_day'))
                  ],
                  selectedIndex: this.nearestTrigger === NEAREST_BUSY_DAY_TRIGGER_EMPTY_DAY ? 1 : 0,
                  onSelect: (index: number): void => { this.setNearestBusyDayTriggerByIndex(index); }
                });
              }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: SettingsLayout.descriptionGap, bottom: SettingsLayout.descriptionGap });
              Row().width('100%').height(1).backgroundColor(withAlpha(colors(this.isDark).outlineVariant, 0.5));
              // Android kt:205-241: schedule 行 showTopSeparator=false(上面已画粗线), 其余行 true 自带分隔线
              this.ToggleRow({ label: $r('app.string.settings_nearest_busy_day_scope_schedule'), subtitle: '', checked: this.nearestSchedule, onCheckedChange: (v: boolean): void => {
                this.nearestSchedule = v;
                setNearestBusyDaySchedule(getContext(this), v);
              }, showTopSeparator: false });
              this.ToggleRow({ label: $r('app.string.settings_nearest_busy_day_scope_today'), subtitle: '', checked: this.nearestToday, onCheckedChange: (v: boolean): void => {
                this.nearestToday = v;
                setNearestBusyDayToday(getContext(this), v);
              } });
              this.ToggleRow({ label: $r('app.string.settings_nearest_busy_day_scope_widget_today'), subtitle: '', checked: this.nearestWidgetToday, onCheckedChange: (v: boolean): void => {
                this.nearestWidgetToday = v;
                setNearestBusyDayWidgetToday(getContext(this), v);
                this.refreshWidgets();
              } });
              this.ToggleRow({ label: $r('app.string.settings_nearest_busy_day_scope_widget_twoday'), subtitle: '', checked: this.nearestWidgetTwoDay, onCheckedChange: (v: boolean): void => {
                this.nearestWidgetTwoDay = v;
                setNearestBusyDayWidgetTwoDay(getContext(this), v);
                this.refreshWidgets();
              } });
              this.ToggleRow({ label: $r('app.string.settings_nearest_busy_day_scope_widget_weekgrid'), subtitle: $r('app.string.settings_nearest_busy_day_scope_widget_weekgrid_sub'), checked: this.nearestWidgetWeekGrid, onCheckedChange: (v: boolean): void => {
                  this.nearestWidgetWeekGrid = v;
                  setNearestBusyDayWidgetWeekGrid(getContext(this), v);
                  this.refreshWidgets();
                } });
              this.ToggleRow({ label: $r('app.string.settings_nearest_busy_day_scope_widget_weeklist'), subtitle: '', checked: this.nearestWidgetWeekList, onCheckedChange: (v: boolean): void => {
                this.nearestWidgetWeekList = v;
                setNearestBusyDayWidgetWeekList(getContext(this), v);
                this.refreshWidgets();
              } });
            }
          }

          SettingsFooter({ text: $r('app.string.settings_display_shared_footer') });
          Column() {
            SettingsSectionTitle({ title: $r('app.string.settings_display_views_section') });

            // ── 周视图分组 (对齐 Android ScheduleDisplayScreen 的 WeekDisplaySettings) ──
            SettingsCard({
              title: $r('app.string.settings_start_view_full'), expanded: this.weekExpanded,
              onToggle: (): void => { this.weekExpanded = !this.weekExpanded; },
              content: (): void => { this.WeekContent(); }
            });
          }
          .width('100%')
          .padding({ top: SettingsLayout.sectionGap - SettingsLayout.cardGap });
          SettingsCard({
            title: $r('app.string.settings_start_view_cards'), expanded: this.gridExpanded,
            onToggle: (): void => { this.gridExpanded = !this.gridExpanded; },
            content: (): void => { this.GridContent(); }
          });
          // Android AppearanceNavigationRow.kt:25-64 双分支:
          // Glasmio → SettingsGroupedList{SettingsListRow(showTopSeparator=false)};
          // classic → Row(surfaceContainer, shapes.medium 12) padding h16v16 + itemStyle + ChevronRight(onSurfaceVariant 24)
          if (this.glasmioSettings()) {
            SettingsGroupedList() {
              SettingsListRow({
                title: $r('app.string.appearance_period_header'),
                hasOnClick: true, showTopSeparator: false,
                onActivated: (): void => { router.pushUrl({ url: 'pages/PeriodHeaderSettingsPage' }); }
              });
            }
          } else {
            Row({ space: 12 }) {
              Text($r('app.string.appearance_period_header'))
                .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .layoutWeight(1);
              Image($r('app.media.ic_chevron_right')).width(24).height(24)
                .fillColor(colors(this.isDark).onSurfaceVariant);
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 16, bottom: 16 })
            .borderRadius(SleepyShapes.medium)
            .backgroundColor(colors(this.isDark).surfaceContainer)
            .alignItems(VerticalAlign.Center)
            .onClick((): void => { router.pushUrl({ url: 'pages/PeriodHeaderSettingsPage' }); });
          }
          SettingsCard({
            title: $r('app.string.settings_conflict_style'), expanded: this.conflictExpanded,
            onToggle: (): void => { this.conflictExpanded = !this.conflictExpanded; },
            content: (): void => { this.ConflictContent(); }
          });
          SettingsCard({
            title: $r('app.string.settings_appearance_holidays'), expanded: this.holidayExpanded,
            onToggle: (): void => { this.holidayExpanded = !this.holidayExpanded; },
            content: (): void => { this.HolidayContent(); }
          });
        }
        .width('100%').padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: SettingsLayout.pageInset, bottom: SettingsLayout.sectionGap });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1).scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
  }

  @Builder VisibleDaysContent() {
    Column() {
      // Android kt:128-129: Glasmio → SettingsFooter(sub); classic → Text(bodySmall)
      if (this.glasmioSettings()) {
        SettingsFooter({ text: $r('app.string.settings_visible_days_sub') });
      } else {
        Text($r('app.string.settings_visible_days_sub'))
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
        this.ToggleRow({ label: this.localDayName(day), subtitle: '', checked: this.visibleDays.has(day), onCheckedChange: (on: boolean): void => { this.toggleDay(day, on); }, hasLeadingInset: false, showTopSeparator: day > 1 });
      }, (day: number) => `day-${day}`);
    }.width('100%').alignItems(HorizontalAlign.Start);
  }

  @Builder WeekContent() {
    // Android WeekDisplaySettings = DisplaySettingsGroup(richContent=true) {
    //   ScheduleDisplayContent(section=WEEK)  ← 自身 Column(spacedBy 8)
    //   SettingToggleRow(two_column, showTopSeparator=false) / DisplayModeOption×2 / hide_empty / alias }
    DisplayGroupShell({ richContent: true }) {
      Column({ space: 8 }) {
            this.SliderRow({ label: $r('app.string.settings_pill_week_scale'), value: this.weekScale, min: SCALE_MIN, max: SCALE_MAX,
              onMove: (v: number) => { this.moveWeekScale(v); },
              onCommit: (v: number) => { this.commitWeekScale(v); }, initial: this.weekScaleBaseline });
      }.width('100%');
      this.ToggleRow({ label: $r('app.string.settings_week_two_column'), subtitle: '', checked: this.weekTwoColumn, onCheckedChange: (v: boolean) => {
                this.setWeekTwoColumn(v);
              }, showTopSeparator: false });
            if (this.weekTwoColumn) {
              this.OptionRow({ label: $r('app.string.settings_week_two_column_days'), subtitle: '',
                selected: this.weekTwoColumnMode === TWO_COLUMN_MODE_DAYS,
                onClick: () => { this.setWeekTwoColumnMode(TWO_COLUMN_MODE_DAYS); }, showTopSeparator: false });
              this.OptionRow({ label: $r('app.string.settings_week_two_column_balance'), subtitle: '',
                selected: this.weekTwoColumnMode === TWO_COLUMN_MODE_BALANCE,
                onClick: () => { this.setWeekTwoColumnMode(TWO_COLUMN_MODE_BALANCE); } });
            }
            this.ToggleRow({ label: $r('app.string.settings_week_hide_empty'), subtitle: '', checked: this.weekHideEmpty, onCheckedChange: (v: boolean) => {
                this.setWeekHideEmpty(v);
              } });
            this.ToggleRow({ label: $r('app.string.settings_week_alias'), subtitle: '', checked: this.weekUseAlias, onCheckedChange: (v: boolean) => {
              this.setWeekUseAlias(v);
            } });
    }
  }

  @Builder GridContent() {
    // Android GridDisplaySettings = DisplaySettingsGroup(richContent=true) {
    //   ScheduleDisplayContent(section=GRID) ← Column(spacedBy 8){scale + corner}
    //   sub_info 标题(itemStyle v12) + SegmentedSwitcher(Highest) + alias + 实验室 + … }
    DisplayGroupShell({ richContent: true }) {
      Column({ space: 8 }) {
          // 网格缩放 — issue#8 滑杆
            this.SliderRow({ label: $r('app.string.settings_pill_scale'), value: this.gridScale, min: SCALE_MIN, max: SCALE_MAX,
              onMove: (v: number) => { this.moveGridScale(v); },
              onCommit: (v: number) => { this.commitGridScale(v); }, initial: this.gridScaleBaseline });
            this.SliderRow({ label: $r('app.string.settings_pill_corner'), value: this.gridCornerRatio, min: CORNER_RATIO_MIN, max: CORNER_RATIO_MAX,
              onMove: (v: number) => { this.moveCornerRatio(v); },
              onCommit: (v: number) => { this.commitCornerRatio(v); }, initial: this.cornerBaseline });
      }.width('100%');

          // 网格卡片副信息 — 三档分段 (对齐 Android SegmentedSwitcher room/teacher/none)
            Column({ space: SettingsLayout.controlGap }) {
              Text($r('app.string.settings_grid_sub_info'))
                .fontSize(SettingsLayout.itemStyle.fontSize)
                .lineHeight(SettingsLayout.itemStyle.lineHeight)
                .fontColor(colors(this.isDark).onSurface);
              SettingsChoiceControl({
                labels: [
                  getContext(this).resourceManager.getStringSync($r('app.string.settings_grid_sub_room')),
                  getContext(this).resourceManager.getStringSync($r('app.string.settings_grid_sub_teacher')),
                  getContext(this).resourceManager.getStringSync($r('app.string.settings_grid_sub_none'))
                ],
                selectedIndex: this.gridSubInfo === GRID_SUB_INFO_TEACHER ? 1
                  : (this.gridSubInfo === GRID_SUB_INFO_NONE ? 2 : 0),
                onSelect: (index: number) => {
                  if (index === 1) {
                    this.setGridSubInfo(GRID_SUB_INFO_TEACHER);
                  } else if (index === 2) {
                    this.setGridSubInfo(GRID_SUB_INFO_NONE);
                  } else {
                    this.setGridSubInfo(GRID_SUB_INFO_ROOM);
                  }
                }
              });
            }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: SettingsLayout.descriptionGap, bottom: SettingsLayout.descriptionGap });

            this.ToggleRow({ label: $r('app.string.settings_grid_alias'), subtitle: '', checked: this.gridUseAlias, onCheckedChange: (v: boolean) => {
              this.setGridUseAlias(v);
            }, showTopSeparator: false });

          // 实验室开关 — Android kt:325-330: Glasmio → SettingsFooter; classic → Divider+说明字号
            if (this.glasmioSettings()) {
              SettingsFooter({ text: $r('app.string.settings_appearance_advanced_experimental') });
            } else {
              Divider().color(SettingsLayout.separatorColor(this.isDark));
              Text($r('app.string.settings_appearance_advanced_experimental'))
                .fontSize(SettingsLayout.descriptionStyle.fontSize)
                .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%')
                .padding({ top: SettingsLayout.headerGap });
            }
            this.ToggleRow({ label: $r('app.string.settings_grid_adaptive_height'), subtitle: $r('app.string.settings_grid_adaptive_height_sub'), checked: this.gridAdaptive, onCheckedChange: (v: boolean) => {
                this.setGridAdaptive(v);
              } });
            this.ToggleRow({ label: $r('app.string.settings_grid_pinch_zoom'), subtitle: $r('app.string.settings_grid_pinch_zoom_sub'), checked: this.gridPinch, onCheckedChange: (v: boolean) => {
                this.setGridPinch(v);
              } });
            this.ToggleRow({ label: $r('app.string.settings_grid_auto_hide_evening'), subtitle: $r('app.string.settings_grid_auto_hide_evening_sub'), checked: this.gridAutoHideEvening, onCheckedChange: (value: boolean): void => {
                this.gridAutoHideEvening = value;
                setGridAutoHideEmptyEvening(getContext(this), value);
              } });
            if (this.gridAutoHideEvening) {
              Row({ space: 12 }) {
                Text($r('app.string.settings_grid_evening_start')).fontSize(SettingsLayout.itemStyle.fontSize)
                  .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
                // Android TimePickerField(value, label="", width 150) — 共享非 compact 字段,
                // label 空串 = 真空标签 (kt Text(label) 渲染空), 整块点击弹 TimePickerDialog
                TimePickerField({
                  value: this.gridEveningStart,
                  label: '',
                  isDark: this.isDark,
                  onValueChange: (v: string): void => {
                    this.gridEveningStart = v;
                    setGridEveningStart(getContext(this), v);
                  }
                }).width(150);
              }.width('100%').padding({ top: 8, bottom: 8 });
            }
            this.ToggleRow({ label: $r('app.string.settings_grid_show_separators'), subtitle: $r('app.string.settings_appearance_separator_scope'), checked: this.gridSeparators, onCheckedChange: (v: boolean) => {
                this.setGridSeparators(v);
              } });
            this.ToggleRow({ label: $r('app.string.settings_grid_long_break_spacing'), subtitle: $r('app.string.settings_appearance_break_scope'), checked: this.gridLongBreak, onCheckedChange: (v: boolean) => {
                this.setGridLongBreak(v);
              } });
    }
  }

  @Builder ConflictContent() {
    // Android Screen kt:236-240: DisplaySettingsGroup(richContent=true) {
    //   ScheduleDisplayContent(section=CONFLICT) } — section!=ALL 无子标题,
    //   内层 Column(spacedBy 8){ SegmentedSwitcher(Highest) + 参数滑杆 }
    DisplayGroupShell({ richContent: true }) {
          Column({ space: 8 }) {
            SettingsChoiceControl({
              labels: [
                getContext(this).resourceManager.getStringSync($r('app.string.settings_conflict_stack')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_conflict_fold')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_conflict_rail'))
              ],
              selectedIndex: this.conflictStyleIndex(),
              onSelect: (index: number) => { this.setConflictStyleByIndex(index); }
            });
            if (this.conflictStyle === CONFLICT_STYLE_STACK) {
              this.DpSliderRow({ label: $r('app.string.settings_conflict_stack_inset'), value: this.conflictStackInset, min: CONFLICT_INSET_MIN, max: CONFLICT_INSET_MAX,
              onMove: (v: number) => { this.moveConflictStackInset(v); },
              onCommit: (v: number) => { this.commitConflictStackInset(v); }, initial: this.conflictStackBaseline });
            } else if (this.conflictStyle === CONFLICT_STYLE_FOLD) {
              this.DpSliderRow({ label: $r('app.string.settings_conflict_fold_size'), value: this.conflictFoldSize, min: CONFLICT_FOLD_SIZE_MIN, max: CONFLICT_FOLD_SIZE_MAX,
              onMove: (v: number) => { this.moveConflictFoldSize(v); },
              onCommit: (v: number) => { this.commitConflictFoldSize(v); }, initial: this.conflictFoldBaseline });
            } else {
              this.DpSliderRow({ label: $r('app.string.settings_conflict_rail_inset'), value: this.conflictRailInset, min: CONFLICT_INSET_MIN, max: CONFLICT_INSET_MAX,
              onMove: (v: number) => { this.moveConflictRailInset(v); },
              onCommit: (v: number) => { this.commitConflictRailInset(v); }, initial: this.conflictRailBaseline });
            }
          }.width('100%');
    }
  }

  @Builder HolidayContent() {
    // Android HolidayDisplaySettings (Groups kt:378-414) = DisplaySettingsGroup(richContent=true) {
    //   holiday/weekend/workday 开关 + 灰显样式标题(Glasmio SettingsFooter / classic itemStyle)
    //   + SegmentedSwitcher(Highest, padding v12) } — 无内层间距列
    DisplayGroupShell({ richContent: true }) {
            this.ToggleRow({ label: $r('app.string.settings_holiday_holiday'), subtitle: $r('app.string.settings_holiday_holiday_sub'), checked: this.greyHoliday, onCheckedChange: (v: boolean) => {
                this.setHolidayGreyHoliday(v);
              }, showTopSeparator: false });
            this.ToggleRow({ label: $r('app.string.settings_holiday_weekend'), subtitle: $r('app.string.settings_holiday_weekend_sub'), checked: this.greyWeekend, onCheckedChange: (v: boolean) => {
                this.setHolidayGreyWeekend(v);
              } });

            // 补班日不灰显 — Android 只在周末灰显开启时显示这一行 (ScheduleDisplayGroups.kt:277)
            if (this.greyWeekend) {
              this.ToggleRow({ label: $r('app.string.settings_appearance_workday_visible'), subtitle: $r('app.string.settings_holiday_workday_sub'), checked: this.ignoreWorkday, onCheckedChange: (v: boolean) => {
                  this.setHolidayIgnoreWorkday(v);
                } });
            }

            // 灰显样式 — 标题在上、切换栏独占一行, 两种风格一致
            Column({ space: SettingsLayout.controlGap }) {
              Text($r('app.string.settings_holiday_style'))
                .fontSize(SettingsLayout.itemStyle.fontSize)
                .lineHeight(SettingsLayout.itemStyle.lineHeight)
                .fontColor(colors(this.isDark).onSurface);
              SettingsChoiceControl({
                labels: [
                  getContext(this).resourceManager.getStringSync($r('app.string.settings_holiday_style_grey')),
                  getContext(this).resourceManager.getStringSync($r('app.string.settings_holiday_style_strikethrough'))
                ],
                selectedIndex: this.holidayStyleIndex(),
                onSelect: (index: number) => {
                  this.setHolidayStyleByIndex(index);
                }
              });
            }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: SettingsLayout.descriptionGap, bottom: SettingsLayout.descriptionGap });
    }
  }

  @Builder OptionRow($$: OptionRowParams) {
    DisplayModeOption({
      label: $$.label,
      subtitle: $$.subtitle,
      selected: $$.selected,
      onSelect: $$.onClick,
      hasLeadingInset: $$.hasLeadingInset ?? true,
      showTopSeparator: $$.showTopSeparator ?? true
    });
  }

  @Builder ToggleRow($$: ScheduleToggleRowParams) {
    // 对象字面量传参 — 按值 @Builder 参数在父状态变化后不刷新, 引用语义才随源刷新
    // (2026-12-14 运行时实测: 课表设置全部开关点了不变)
    if (this.glasmioSettings()) {
      // Android SettingToggleRow Glasmio 分支(SettingsCards.kt:388-406):
      // SettingsPreferenceEntry(trailing Switch, onClick 翻转, Role.Switch, toggleableState)
      SettingsPreferenceEntry({
        title: $$.label,
        description: $$.subtitle,
        hasTrailing: true,
        trailing: (): void => { this.RowSwitch({ checked: $$.checked, onCheckedChange: $$.onCheckedChange }); },
        hasOnClick: true,
        onActivated: (): void => { $$.onCheckedChange(!$$.checked); },
        showTopSeparator: $$.showTopSeparator ?? true,
        interactionRole: AccessibilityRoleType.SWITCH,
        toggleableState: $$.checked ? 2 : 1,
        hasLeadingInset: $$.hasLeadingInset ?? true
      });
    } else {
      SettingToggleRow({
        label: $$.label,
        subtitle: $$.subtitle,
        checked: $$.checked,
        onCheckedChange: $$.onCheckedChange,
        showTopSeparator: $$.showTopSeparator ?? true
      });
    }
  }

  /** 行尾 Switch — Glasmio SettingsPreferenceEntry trailing (kt:393-399) */
  @Builder RowSwitch($$: RowSwitchParams) {
    Toggle({ type: ToggleType.Switch, isOn: $$.checked })
      .selectedColor(colors(this.isDark).primary)
      .onChange($$.onCheckedChange);
  }

  /**
   * 显示滑杆 (缩放/圆角/行高系共用) — 对齐 Android DisplaySlider:
   * 拖动只动本地回显 (onMove), 松手/点轨才落库 (onCommit)。
   */
  @Builder SliderRow($$: DisplaySliderParams) {
    Column() {
      Row() {
        Text($$.label).fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        Text(`${Math.round($$.value * 100)}%`)
          .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontColor(colors(this.isDark).onSurfaceVariant);
      }.width('100%');
      Stack({ alignContent: Alignment.Start }) {
      Slider({ value: $$.value, min: $$.min, max: $$.max, step: 0.05, style: SliderStyle.OutSet })
        .width('100%').height(40)
        .selectedColor(colors(this.isDark).primary)
        .blockColor(colors(this.isDark).primary)
        .trackColor(colors(this.isDark).surfaceContainerHighest)
        .onChange((v: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            $$.onCommit(v);
          } else {
            $$.onMove(v);
          }
        });
        if (Math.abs($$.value - $$.initial) > 0.025) {
          Row().width(2).height(16).backgroundColor(colors(this.isDark).primary)
            .position({ x: 12 + Math.max(0, this.sliderWidth - 24) * ($$.initial - $$.min) / ($$.max - $$.min), y: 12 })
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no');
        }
      }.width('100%').height(40)
      .onAreaChange((_oldArea: Area, newArea: Area): void => { this.sliderWidth = Number(newArea.width); });
    }.width('100%');
  }

  /**
   * dp 值滑杆 (冲突课程参数) — 对齐 Android DisplaySlider 的 dp 口径:
   * 值文本 "${v}dp", 取整步进 1 (Android onValueChange 里 roundToInt)。
   */
  @Builder DpSliderRow($$: DisplaySliderParams) {
    Column() {
      Row() {
        Text($$.label).fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        Text(`${Math.round($$.value)}dp`)
          .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontColor(colors(this.isDark).onSurfaceVariant);
      }.width('100%');
      Stack({ alignContent: Alignment.Start }) {
      Slider({ value: $$.value, min: $$.min, max: $$.max, step: 1, style: SliderStyle.OutSet })
        .width('100%').height(40)
        .selectedColor(colors(this.isDark).primary)
        .blockColor(colors(this.isDark).primary)
        .trackColor(colors(this.isDark).surfaceContainerHighest)
        .onChange((v: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            $$.onCommit(Math.round(v));
          } else {
            $$.onMove(Math.round(v));
          }
        });
        if (Math.abs($$.value - $$.initial) > 0.5) {
          Row().width(2).height(16).backgroundColor(colors(this.isDark).primary)
            .position({ x: 12 + Math.max(0, this.sliderWidth - 24) * ($$.initial - $$.min) / ($$.max - $$.min), y: 12 })
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no');
        }
      }.width('100%').height(40)
      .onAreaChange((_oldArea: Area, newArea: Area): void => { this.sliderWidth = Number(newArea.width); });
    }.width('100%');
  }
}

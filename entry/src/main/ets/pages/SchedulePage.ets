/**
 * SchedulePage — 课表主页，完整翻译 ScheduleScreen.kt + ScheduleViewModel.kt
 * 保留所有函数：EmptyState / NoCourseState / TopBar / WeekNavButton /
 * SegmentedSwitcher / Swiper 周切换 / FullWeekView / CardsGridView / CourseDetailSheet
 */
import { FloatGridMetrics } from '../components/FloatDragGeometry';
import { withAlpha } from '../utils/HolidayGrey';
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { todayYmd } from '../model/EffectivePeriodResolver';
import { CourseOccurrences, CourseOccurrence, copyCourse } from '../model/CourseOccurrence';
import { DateUtils, SemesterStatus } from '../utils/DateUtils';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { TimeTableUtils, sanitizeTimeJsonForDisplay } from '../utils/TimeTableUtils';
import { AppPrefs, START_VIEW_CARDS, START_VIEW_FULL, STORAGE_KEY_SHOW_VIEW_SWITCHER, STORAGE_KEY_HOLIDAY_TRANSFERS, readPrefWithoutContext, KEY_NEAREST_BUSY_DAY, getHolidayTransfers, getCurrentTableId, setCurrentTableId, clearCurrentTableId } from '../utils/AppPrefs';
import { WeekDisplayResolver, WeekDisplayContext, HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { WakeUpColorScheme, SleepyThemeContext, colors, SleepySpacing, SleepyShapes, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { FullWeekView, CardsGridView } from '../components/CourseTableView';
import { CourseDetailSheet } from '../components/CourseDetailSheet';
import { OccurrenceEditorSheet } from '../components/OccurrenceEditorSheet';
import { ShareScheduleSheet } from '../components/ShareScheduleSheet';
import { ScheduleGridGestureLayer } from '../components/FloatDragLayer';
import { floatPageEasing } from '../components/EdgePeek';
import { SegmentedSwitcher } from '../components/NavigationComponents';
import { STORAGE_KEY_UNDO_CAN_UNDO, STORAGE_KEY_UNDO_CAN_REDO } from '../model/UndoManager';
import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { getGridRowScale, setGridRowScale, STORAGE_KEY_GRID_ROW_SCALE } from '../utils/ScheduleDisplayPrefs';
import { sleepyPopupTransition, sleepyThumbSpring } from '../components/SleepyMotion';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';
import { NavDockSpec, STORAGE_KEY_HOME_SHOWN } from '../components/PillNavigationBar';
import { FloatMovePlan, planFloatMove } from '../utils/FloatOccurrenceMove';
import { OccurrenceSaveDialogs } from '../utils/OccurrenceSaveDialogs';
import { ScheduleToolbarPlan, resolveScheduleToolbarPlan, TOOLBAR_GROUPED_ARROW } from '../utils/ScheduleToolbarPlan';
import { releaseBackLayers, syncBackLayer } from '../utils/BackLayers';
import {
  dialogShellScrim, dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellBackground, dialogShellBlur,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap, dialogContentPadding,
  dialogActionsPadding,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import { DialogActionButtons } from '../components/DialogActionButtons';
import { PageStateView } from '../components/PageStateView';

// ─── ViewMode enum (对应 Kotlin ViewMode) ────────────────
enum ViewMode { Full = 0, Cards = 1 }

// ─── 课表页头部间距 (对应 Android ScheduleHeaderSpacing) ───
// 按肉眼可见的边缘计算, 两种界面风格共用; 触摸位超出可见控件的部分不计入间距。
/** 状态栏到顶栏可见控件 */
const SCHEDULE_HEADER_BELOW_STATUS_BAR: number = 4;
/** 顶栏、视图切换栏、课表内容相邻两行之间 */
const SCHEDULE_HEADER_BETWEEN_ROWS: number = 12;

@Component
export struct SchedulePage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  // ── State (对应 Kotlin ScheduleState) ──
  @State tables: TimeTableEntity[] = [];
  @State @Watch('onQuickAddTableChanged') selectedTableId: number = 0;
  @State courses: CourseEntity[] = [];
  /** issue#40 水合后的当前表 — Android ScheduleState.effectiveCurrentTable 同位;
   *  绑定作息表存在时 nodesPerDay/timeJson/smartConfigJson 以绑定表为准, 未绑定 = 原表 */
  @State effectiveTable: TimeTableEntity | null = null;
  /** 当前表绑定的作息, 组合作息要按周内每天的日期分别取 */
  @State effectivePeriod: PeriodTableEntity | null = null;
  private currentWeek: number = 1;
  // 手动翻周旗标 — 对齐 Android weekSelectionManual (仅手动翻周置位, 切表清零,
  // recalcWeekDisplay 用它决定是否让位给 targetWeek; 与 manualSelectDone 切表记忆不同源)
  private weekSelectionManual: boolean = false;
  @State @Watch('onSelectedWeekChanged') selectedWeek: number = 1;
  private nodesPerDay: number = 12;
  @State @Watch('syncBackLayers') showCourseDetail: boolean = false;
  @State detailCourse: CourseEntity | null = null;
  @State error: string = '';
  @State isLoading: boolean = true;
  @State isReady: boolean = false;
  // ── UI State ──
  @State @Watch('onViewModeChanged') viewMode: ViewMode = ViewMode.Full;
  /** 课表顶部视图切换器是否显示 — 对齐 Android ScheduleScreen.showViewSwitcher */
  @StorageProp(STORAGE_KEY_SHOW_VIEW_SWITCHER) showViewSwitcher: boolean = true;
  // ── 撤回/取消撤回 — 对齐 Android ScheduleScreen 读 UndoManager.hasSnapshot/hasRedoSnapshot
  //    (Compose mutableStateOf 自动订阅); 鸿蒙端订阅 UndoManager 广播的 AppStorage 键。
  @StorageProp(STORAGE_KEY_UNDO_CAN_UNDO) @Watch('onUndoRedoChanged') canUndo: boolean = false;
  @StorageProp(STORAGE_KEY_UNDO_CAN_REDO) @Watch('onUndoRedoChanged') canRedo: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  // 双指行高: rowScalePref 为会话值(捏合实时改), savedRowScale 为上次顶栏确认落盘的值
  @StorageProp(STORAGE_KEY_GRID_ROW_SCALE) rowScalePref: number = 1.0;
  @State savedRowScale: number = 1.0;
  private currentThemeKey: string = 'default';
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  @State @Watch('syncBackLayers') menuOpen: boolean = false;
  @State @Watch('syncBackLayers') showTablePicker: boolean = false;
  /** 顶栏周标签量测宽度 (完整形态 "第 N 周" 含 14×2 内边距) — 对齐 Android centerWidths Full 的 fullTextWidth */
  @State toolbarLabelWidth: number = 0;
  /** 顶栏周序号量测宽度 (纯数字文字宽) — 对齐 Android numberTextWidth */
  @State toolbarNumberWidth: number = 0;
  /** 撤回胶囊显示态 — 驱动 if 挂载与 popup 进出场过渡 (对齐 Android AnimatedVisibility 的 targetState) */
  @State toolbarHistoryShown: boolean = false;
  /** 撤回胶囊占位态 — 隐藏动画播完前仍占位, 避免顶栏提前重排 (对齐 Android historyPresent) */
  @State toolbarHistoryPresent: boolean = false;
  private toolbarHistoryReleaseTimer: number = 0;
  /** 顶栏整行宽度 — 对齐 Android ScheduleToolbarLayout constraints.maxWidth */
  @State toolbarWidth: number = 0;
  /** 完整周标签的文字高 — 对齐 Android TopBar labelHeight 的量测部分 (不含上下各 4 内边距) */
  @State toolbarLabelHeight: number = 0;
  @State swiperIndex: number = 0;
  private tabsController: TabsController = new TabsController();
  /** 程序翻页的目标下标; 动画途中经过的页不算用户选周, -1 表示没有进行中的程序翻页 */
  private pendingPagerIndex: number = -1;
  private pagerMounted: boolean = false;
  private setPagerIndex(index: number): void {
    if (this.pagerMounted && index !== this.swiperIndex) {
      this.pendingPagerIndex = index;
    }
    this.swiperIndex = index;
    this.tabsController.changeIndex(index);
  }
  private onPagerChanged(index: number): void {
    if (this.pendingPagerIndex >= 0) {
      if (index === this.pendingPagerIndex) {
        this.pendingPagerIndex = -1;
      }
      return;
    }
    this.swiperIndex = index;
    if (this.selectedWeek !== index + 1) {
      // 手势翻页等同手动选周 (Android onWeekSettled = changeWeek)
      this.weekSelectionManual = true;
      this.selectedWeek = index + 1;
    }
  }

  /** 分享弹窗是否展开 */
  @State @Watch('syncBackLayers') showShareSheet: boolean = false;
  // ── 空白格长按快捷加课 (Android QuickAddCourseState) ──
  @State @Watch('syncBackLayers') quickAddActive: boolean = false;
  @State quickAddDay: number = 1;
  @State quickAddStartNode: number = 1;
  @State quickAddEndNode: number = 1;
  private quickAddWeek: number = 1;
  @State quickAddTableId: number = 0;
  closeQuickAdd(): void {
    this.quickAddActive = false;
  }

  onSelectedWeekChanged(): void {
    this.closeQuickAdd();
  }

  onViewModeChanged(): void {
    if (this.viewMode !== ViewMode.Cards) {
      this.closeQuickAdd();
    }
  }

  onQuickAddTableChanged(): void {
    this.closeQuickAdd();
  }

  private manualSelectDone: boolean = false;
  // ── 导航回调 (对应 Kotlin onGoImport → currentTab = Tab.Manage) ──
  onGoManage?: () => void;
  // NoCourseState「手动添加课程」— Android MainActivity.kt:341 onManualAdd = navigator.openAddCourse()
  // 直接进 AddCoursePage(当前表), 不经 ImportSheet; 缺省回落旧 AddTablePage 路径
  onManualAddCourse?: (tableId: number) => void;


  private repo: ScheduleRepository | null = null;
  private unsubscribeTables: (() => void) | null = null;
  private unsubscribeCourses: (() => void) | null = null;
  private observedTableId: number = 0;
  private tableMutationInProgress: boolean = false;
  // ── issue#44 调课映射 — 对齐 Android ScheduleViewModel.state.transfers
  //    (ScheduleViewModel.kt:382 装载 / :403+:698 喂 resolve / :744 刷新)。
  //    取数走 utils/AppPrefs.getHolidayTransfers 按表缓存, 不另设副本真源。
  @State private transfers: HolidayTransferEntry[] = [];
  // 设置页保存映射后的刷新广播 — Android HolidaySettingsScreen.saveTransfer →
  // viewModel.refreshTransfer() 的鸿蒙同构 (AppStorage 写入即广播, @Watch 触发重拉)。
  @StorageProp(STORAGE_KEY_HOLIDAY_TRANSFERS) @Watch('onTransfersChanged') transfersVersion: number = 0;
  /** 主页面每次显示自增; 常驻子页据此重读设置与日期 (Android ON_RESUME) */
  @StorageProp(STORAGE_KEY_HOME_SHOWN) @Watch('onHomeShown') homeShown: number = 0;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @StorageProp('sleepy_nav_dock') navDock: boolean = false;

  /** 浮层开合时更新返回键登记 */
  private syncBackLayers(): void {
    syncBackLayer(this, 'quickAdd', this.quickAddActive, (): void => { this.closeQuickAdd(); });
    syncBackLayer(this, 'detail', this.showCourseDetail, (): void => { this.dismissCourseDialog(); });
    syncBackLayer(this, 'share', this.showShareSheet, (): void => { this.showShareSheet = false; });
    syncBackLayer(this, 'occurrence', this.showOccurrenceEditor, (): void => { this.dismissOccurrenceEditor(); });
    syncBackLayer(this, 'week', this.menuOpen, (): void => { this.menuOpen = false; });
    syncBackLayer(this, 'table', this.showTablePicker, (): void => { this.showTablePicker = false; });
  }

  aboutToDisappear(): void {
    releaseBackLayers(this);
    if (this.unsubscribeTables) { this.unsubscribeTables(); this.unsubscribeTables = null; }
    if (this.unsubscribeCourses) { this.unsubscribeCourses(); this.unsubscribeCourses = null; }
    if (this.toolbarHistoryReleaseTimer !== 0) {
      clearTimeout(this.toolbarHistoryReleaseTimer);
      this.toolbarHistoryReleaseTimer = 0;
    }
  }

  async aboutToAppear(): Promise<void> {
    this.savedRowScale = getGridRowScale(this.hostContext());
    this.toolbarHistoryShown = this.canUndo || this.canRedo;
    this.toolbarHistoryPresent = this.toolbarHistoryShown;
    this.isLoading = true;
    this.isReady = false;
    this.error = '';
    try {
      console.info('[SchedulePage] aboutToAppear: initializing database');
      const db = await SleepyDatabase.init(this.hostContext());
      this.repo = new ScheduleRepository(db);
      await AppPrefs.init(this.hostContext());
      // 冷启动刷新持久色相快照 (对齐 Android CourseHueStore.start 的首载)
      await this.repo.refreshCourseHueSnapshot();

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      this.displayMode = AppPrefs.getDisplayMode();
      this.showDate = AppPrefs.isShowDate();
      this.visibleDays = AppPrefs.getVisibleDays();
      // 初始视图 — 对齐 Android MainActivity.AppRoot:
      //   AppPrefs.getStartView(context) == "full" → ViewMode.Full, 否则 ViewMode.Cards
      // 出厂默认 cards, 所以默认进网格视图。
      this.viewMode = AppPrefs.getStartView() === START_VIEW_FULL ? ViewMode.Full : ViewMode.Cards;
      // 视图切换器可见性 — 对齐 Android ScheduleScreen.showViewSwitcher
      this.showViewSwitcher = AppPrefs.isShowViewSwitcher();
      await this.loadTables();
      this.isReady = true;
      this.isLoading = false;
      console.info(`[SchedulePage] ready: ${this.tables.length} tables`);
      // 注册观察者，数据变更时自动刷新
      this.unsubscribeTables = this.repo.observeAllTables((tables: TimeTableEntity[]) => {
        this.tables = tables;
        if (tables.length === 0) {
          // 表全删光 → 清持久化选中 (Android ScheduleViewModel.kt:340 clearCurrentTableId 同口径)
          clearCurrentTableId(this.hostContext());
          if (this.unsubscribeCourses) { this.unsubscribeCourses(); this.unsubscribeCourses = null; }
          this.observedTableId = 0;
          this.selectedTableId = 0;
          this.courses = [];
          this.effectiveTable = null;
          this.effectivePeriod = null;
          return;
        }
        const targetId: number = this.pickTableId(tables);
        if (targetId !== this.selectedTableId) {
          // 换了课表就回到它自己的当前周, 与 selectTable 一致
          this.weekSelectionManual = false;
          this.selectedTableId = targetId;
        }
        this.observeCourses(targetId);
      });
    } catch (e) {
      this.isReady = false;
      this.isLoading = false;
      this.error = e instanceof Error ? e.message : String(e);
      console.error('[SchedulePage] init failed:', this.error);
    }
  }

  // ── ViewModel 方法 (100% 保留 Kotlin ScheduleViewModel 所有函数) ──

  /**
   * 该显示哪张课表: 已保存的当前课表优先 (首页和"所有课表"页切换时都会写它),
   * 它不在了才沿用手动选过的, 最后回退默认表或第一张。tables 不能为空。
   */
  private pickTableId(tables: TimeTableEntity[]): number {
    const prefId: number | null = getCurrentTableId(this.hostContext());
    if (prefId !== null && tables.some(t => t.id === prefId)) {
      return prefId;
    }
    if (this.manualSelectDone && tables.some(t => t.id === this.selectedTableId)) {
      return this.selectedTableId;
    }
    return tables.find(t => t.isDefault)?.id ?? tables[0].id;
  }

  /** loadTables — 对应 Kotlin loadTables() */
  async loadTables(): Promise<void> {
    this.tables = await this.repo!.getAllTables();
    if (this.tables.length === 0) {
      // 表全删光 → 清持久化选中 (Android ScheduleViewModel.kt:340 同口径)
      clearCurrentTableId(this.hostContext());
      this.selectedTableId = 0;
      this.courses = [];
      return;
    }
    this.selectedTableId = this.pickTableId(this.tables);
    await this.loadCourses();
  }

  /** loadCourses — 对应 Kotlin loadCourses(tableId) */
  async loadCourses(): Promise<void> {
    if (!this.selectedTableId) {
      this.courses = [];
      return;
    }
    // issue#44: 拉一次该表调休映射; 设置页改完走 refreshTransfer 主动刷
    // — 对齐 Android ScheduleViewModel.loadCourses (ScheduleViewModel.kt:382)。
    this.transfers = getHolidayTransfers(this.hostContext(), this.selectedTableId);
    this.courses = await this.repo!.getCourses(this.selectedTableId);
    await this.refreshEffectiveTable();
    const table = this.tables.find(t => t.id === this.selectedTableId);
    if (table) {
      this.recalcWeekDisplay(table);
      this.nodesPerDay = this.displayTable()?.nodesPerDay ?? table.nodesPerDay;
      // 同步 Swiper 到当前周
      const maxWk = this.displayMaxWeek();
      this.setPagerIndex(Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1)));
    }
  }

  /**
   * issue#40 展示层水合 — Android TimeTableEntity.hydratedWith(periodTable) 同构
   * (TimeTableEntity.kt:89-94): 绑定存在 → nodesPerDay/timeJson(当日生效)/smartConfigJson
   * 三字段替换 (WidgetTableResolver.hydrate 同款); 未绑定/悬空 → 原表。
   * 课程行按 startNode/step 节次绑定, 不因水合而变; startDate/maxWeek 等数据字段不动。
   */
  private async refreshEffectiveTable(): Promise<void> {
    const raw: TimeTableEntity | undefined = this.currentTable();
    const repo: ScheduleRepository | null = this.repo;
    if (raw === undefined || repo === null) {
      this.effectiveTable = null;
      this.effectivePeriod = null;
      return;
    }
    const period: PeriodTableEntity | null = await repo.effectivePeriodTable(raw.id);
    // 竞态守卫: await 期间用户切表 → 本次结果作废 (下一次装载链会再刷)
    if (this.selectedTableId !== raw.id) {
      return;
    }
    this.effectivePeriod = period;
    if (period === null) {
      this.effectiveTable = raw;
      return;
    }
    this.effectiveTable = new TimeTableEntity({
      id: raw.id, name: raw.name, startDate: raw.startDate, maxWeek: raw.maxWeek,
      nodesPerDay: period.nodesPerDay, timeJson: period.effectiveTimeJson(todayYmd()),
      color: raw.color, isDefault: raw.isDefault, smartConfigJson: period.smartConfigJson,
      createdAt: raw.createdAt, periodTableId: raw.periodTableId,
      preBindSnapshotJson: raw.preBindSnapshotJson,
      reminderEnabled: raw.reminderEnabled, reminderOverride: raw.reminderOverride,
      importSourceJson: raw.importSourceJson, jwSchoolSourceJson: raw.jwSchoolSourceJson,
      jwSchoolSourceVerified: raw.jwSchoolSourceVerified
    });
  }

  // 最近忙碌日周显示解析 — 对齐 Android ScheduleViewModel.recalculateWeekDisplay (:688-705):
  // currentWeek 锚 = context.actualWeek; 未手动翻周时 selectedWeek = context.targetWeek
  // (今天没课则跳到最近有课的一天所在周), 手动翻过周保持用户所选。
  // transfers 传入调休映射 (Android :698/:403 同源 this.repo.getHolidayTransfers)。
  private recalcWeekDisplay(table: TimeTableEntity): void {
    const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
    // Android ScheduleViewModel.kt:412-434 — displayContext 用水合表的 timeJson
    const renderTj: string = this.displayTable()?.timeJson ?? table.timeJson;
    const context: WeekDisplayContext = WeekDisplayResolver.resolve(
      table.startDate, table.maxWeek, new Date(), this.courses, renderTj, enabled,
      this.transfers);
    this.currentWeek = context.actualWeek;
    if (!this.weekSelectionManual) {
      this.selectedWeek = Math.max(1, Math.min(context.targetWeek, table.maxWeek || 20));
    }
  }

  /** 调课映射刷新 — 对齐 Android ScheduleViewModel.refreshTransfer (:742-746) */
  refreshTransfer(): void {
    if (!this.selectedTableId) { return; }
    this.transfers = getHolidayTransfers(this.hostContext(), this.selectedTableId);
    const table: TimeTableEntity | undefined = this.tables.find((t: TimeTableEntity): boolean => t.id === this.selectedTableId);
    if (table !== undefined) {
      this.recalcWeekDisplay(table);
    }
  }

  private onTransfersChanged(): void {
    this.refreshTransfer();
  }

  /** 返回首页: 重读显示设置与调休, 按今天重算周次 */
  private onHomeShown(): void {
    if (!this.isReady) { return; }
    this.displayMode = AppPrefs.getDisplayMode();
    this.showDate = AppPrefs.isShowDate();
    this.visibleDays = AppPrefs.getVisibleDays();
    this.showViewSwitcher = AppPrefs.isShowViewSwitcher();
    if (this.selectedTableId !== 0) {
      this.transfers = getHolidayTransfers(this.hostContext(), this.selectedTableId);
      this.rehydrate(this.selectedTableId);
    }
  }

  /** 取绑定作息, 完成后才重算周次、节数与页码 (先算会用到旧作息) */
  private async rehydrate(tableId: number): Promise<void> {
    try {
      await this.refreshEffectiveTable();
    } catch (e) {
      console.error('[SchedulePage] refreshEffectiveTable failed', e);
    }
    const table: TimeTableEntity | undefined = this.currentTable();
    if (table === undefined || table.id !== tableId) { return; }
    this.recalcWeekDisplay(table);
    this.nodesPerDay = this.displayTable()?.nodesPerDay ?? table.nodesPerDay;
    // 学期改短后, 手动选过的周可能已经超出范围
    if (this.selectedWeek > this.displayMaxWeek()) {
      this.selectedWeek = this.displayMaxWeek();
    }
    this.setPagerIndex(Math.max(0, this.selectedWeek - 1));
  }

  /** observeCourses — 注册课程观察 */
  private observeCourses(tableId: number): void {
    if (this.observedTableId === tableId && this.unsubscribeCourses) {
      // 同一张表的名称、开学日或作息变了
      this.rehydrate(tableId);
      return;
    }
    if (this.unsubscribeCourses) { this.unsubscribeCourses(); this.unsubscribeCourses = null; }
    this.observedTableId = tableId;
    this.unsubscribeCourses = this.repo!.observeCourses(tableId, (courses: CourseEntity[]) => {
      this.courses = courses;
      // 换表与每次课程变化都重取绑定作息, 对齐 Android combine(observeEffectivePeriodTable)
      this.rehydrate(tableId);
    });
  }

  /** selectTable — 对应 Kotlin selectTable(id) */
  async selectTable(id: number): Promise<void> {
    try {
      if (!this.repo) throw new Error(this.hostContext().resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      await this.repo.setDefault(id);
      this.manualSelectDone = true;
      // 切表清零手动翻周旗标 — 对齐 Android ScheduleViewModel.kt:369 (changed → false)
      this.weekSelectionManual = false;
      this.selectedTableId = id;
      // 持久化选中 — 对齐 Android ScheduleViewModel.selectTable (AppPrefs.setCurrentTableId)
      setCurrentTableId(this.hostContext(), id);
      this.error = '';
      // 切表换映射 — 对齐 Android ScheduleViewModel.kt:403 (activeTableId 变更 → transfers 重拉)
      this.refreshTransfer();
      this.observeCourses(id);
      this.showTablePicker = false;
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e);
      console.error('[SchedulePage] selectTable failed:', message);
      this.toast(this.str($r('app.string.pg_table_load_failed')));
    }
  }

  /** createEmptyTable — 对应 Kotlin createEmptyTable(commitSelection) */
  async createEmptyTable(commitSelection: boolean = true): Promise<number> {
    try {
      const existingNames = this.tables.map(t => t.name);
    let index = this.tables.length + 1;
    let name = this.hostContext().resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
    while (existingNames.includes(name)) {
      index++;
      name = this.hostContext().resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
    }
    const now = new Date();
    // 上周一
    const lastWeekMonday = new Date(now);
    const dow = now.getDay();
    const daysSinceMonday = dow === 0 ? 6 : dow - 1;
    lastWeekMonday.setDate(now.getDate() - daysSinceMonday - 7);

    const isFirstTable = this.tables.length === 0;
    const table = new TimeTableEntity({
      name: name,
      startDate: DateUtils.fullDate(lastWeekMonday),
      isDefault: isFirstTable
    });
    const id = await this.repo!.insertTable(table);
    // 直接刷新当前页面，不依赖跨组件观察者的异步回调。
    this.tables = await this.repo!.getAllTables();
    this.manualSelectDone = true;
    this.selectedTableId = id;
    // 建表即持久化选中 — 对齐 Android ScheduleViewModel insertTable commitSelection 分支 (:522)
    setCurrentTableId(this.hostContext(), id);
    this.isReady = true;
    this.isLoading = false;
    this.error = '';
    if (isFirstTable) {
      await this.repo!.setDefault(id);
      this.tables = await this.repo!.getAllTables();
    }
    if (commitSelection) {
      await this.loadCourses();
    }
    console.info(`[SchedulePage] empty table created: id=${id}, tables=${this.tables.length}`);
    return id;
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e);
      console.error('[SchedulePage] createEmptyTable failed:', message);
      throw new Error(message);
    }
  }

  /** changeWeek — 对应 Kotlin changeWeek(week) (:681-686, 上限 displayMaxWeek) */
  changeWeek(week: number): void {
    const clamped = Math.max(1, Math.min(week, this.displayMaxWeek()));
    this.selectedWeek = clamped;
    this.weekSelectionManual = true;
    this.setPagerIndex(clamped - 1);
  }

  /** jumpToActualWeek — 对应 Kotlin onJumpToActual (跳回当前实际周) */
  jumpToActualWeek(): void {
    const table = this.tables.find(t => t.id === this.selectedTableId);
    if (!table || !table.startDate) {
      this.toast(this.str($r('app.string.pg_no_start_date')));
      return;
    }
    this.changeWeek(DateUtils.currentWeek(table.startDate));
  }

  /** 手动加课 — 对应 Kotlin onManualAdd */
  async manualAddCourse(): Promise<void> {
    if (!this.repo || !this.isReady) {
      this.toast(this.str($r('app.string.pg_table_loading_state')));
      return;
    }
    try {
      // Android MainActivity Tab.Schedule: onManualAdd = navigator.openAddCourse() → AddCourseScreen(当前表),
      // 不经 ImportSheet/AddTableScreen 中转 (加课导入流只属于课表管理 openAddCourseEntry)。
      this.getUIContext().getRouter().pushUrl({ url: 'pages/AddCoursePage', params: { tableId: this.selectedTableId } }).catch(this.onPushFailed);
    } catch (e) {
      console.error('[SchedulePage] manualAddCourse failed', e);
      this.toast(this.str($r('app.string.pg_retry_or_log')));
    }
  }

  /** dismissCourseDialog — 对应 Kotlin dismissCourseDialog() */
  openCourseDialog(course: CourseEntity, week: number): void {
    this.detailCourse = course;
    this.detailWeek = week;
    this.showCourseDetail = true;
  }

  dismissCourseDialog(): void {
    this.showCourseDetail = false;
    this.detailCourse = null;
  }

  // ── 单次课编辑 — 对齐 Android ScheduleScreen onCourseLongClick:
  //    用库里原行 (state.courses 按 id 查, 不用网格投影行) resolve 出 occurrence,
  //    日期 = 当前页 (selectedWeek) 该课星期对应的学期日期。
  /** 点课弹层所在周 (Swiper 当前页), resolve occurrence 用 */
  @State detailWeek: number = 1;
  /** 待编辑单次课 */
  @State occurrenceCourse: CourseOccurrence | null = null;
  @State @Watch('syncBackLayers') showOccurrenceEditor: boolean = false;
  @State occurrenceEditorStartInEdit: boolean = false;
  @State occurrenceEditorStartDeleteConfirm: boolean = false;
  /** 各周网格的真实几何读取口, 拖拽层按当前周取用 */
  private gridMetricReaders: Map<number, () => FloatGridMetrics> = new Map<number, () => FloatGridMetrics>();
  /** 冲突簇真卡长按浮起通道 — 手势层注册 (kt:1212 floatAware liftCourse); null = 周视图无浮起 */
  private clusterLift: ((course: CourseEntity) => void) | null = null;

  /** 「改这一次」入口 — 从点课弹层进入, resolve 库中原行 */
  openOccurrenceEditor(): void {
    const projected: CourseEntity | null = this.detailCourse;
    const table: TimeTableEntity | undefined = this.currentTable();
    if (projected === null || table === undefined) {
      this.occurrenceEditorStartInEdit = false;
      this.occurrenceEditorStartDeleteConfirm = false;
      return;
    }
    // 库中原行优先 (投影行经过 normalizeNode, 不是存储语义)。
    let original: CourseEntity | null = null;
    for (const c of this.courses) {
      if (c.id === projected.id) {
        original = c;
        break;
      }
    }
    const row: CourseEntity = original !== null ? original : projected;
    // 日期取点击的那一列 (投影行的 day); 调休挪来的课用原行星期会算成放假的来源日
    const date: string = DateUtils.fullDate(
      DateUtils.dateOfWeek(table.startDate, this.detailWeek, projected.day));
    // 调课映射取原单次 — 对齐 Android ScheduleViewModel.kt:744 (resolve 带 transfers;
    // 放假日该课已被移走 → resolve 返回 null, 不弹编辑层)
    this.showCourseDetail = false;
    this.occurrenceCourse = CourseOccurrences.resolve(row, date, this.transfers);
    if (this.occurrenceCourse === null) {
      this.toast(this.str($r('app.string.occurrence_stale')));
      this.occurrenceEditorStartInEdit = false;
      this.occurrenceEditorStartDeleteConfirm = false;
      return;
    }
    this.showOccurrenceEditor = true;
  }

  private openFloatOccurrence(course: CourseEntity, week: number, edit: boolean, deleteConfirm: boolean): void {
    this.detailCourse = course;
    this.detailWeek = week;
    this.occurrenceEditorStartInEdit = edit;
    this.occurrenceEditorStartDeleteConfirm = deleteConfirm;
    this.openOccurrenceEditor();
  }

  dismissOccurrenceEditor(): void {
    this.showOccurrenceEditor = false;
    this.occurrenceCourse = null;
    this.occurrenceEditorStartInEdit = false;
    this.occurrenceEditorStartDeleteConfirm = false;
  }

  /** 撤回/取消撤回状态变化 — 对齐 Android historyVisibility.targetState = hasUndo || hasRedo */
  onUndoRedoChanged(): void {
    this.syncToolbarHistory();
  }

  /** 撤回胶囊显隐 — 对齐 Android AnimatedVisibility(sleepyPopupEnter/Exit): 显示即时占位并 popup 进场; 隐藏动画播完后才释放占位 */
  private syncToolbarHistory(): void {
    const wanted: boolean = this.canUndo || this.canRedo;
    if (wanted) {
      if (this.toolbarHistoryReleaseTimer !== 0) {
        clearTimeout(this.toolbarHistoryReleaseTimer);
        this.toolbarHistoryReleaseTimer = 0;
      }
      this.toolbarHistoryPresent = true;
      this.getUIContext().animateTo({ duration: 300, curve: sleepyThumbSpring() }, (): void => {
        this.toolbarHistoryShown = true;
      });
      return;
    }
    if (!this.toolbarHistoryShown) {
      return;
    }
    this.getUIContext().animateTo({ duration: 300, curve: sleepyThumbSpring() }, (): void => {
      this.toolbarHistoryShown = false;
    });
    this.toolbarHistoryReleaseTimer = setTimeout((): void => {
      this.toolbarHistoryPresent = false;
      this.toolbarHistoryReleaseTimer = 0;
    }, 300);
  }

  /** 翻周 — 对齐 Android onPrevWeek / onNextWeek; 周导航箭头与紧凑胶囊共用 */
  private stepWeek(delta: number): void {
    const newWeek: number = this.selectedWeek + delta;
    const inRange: boolean = delta < 0 ? newWeek >= 1 : newWeek <= this.displayMaxWeek();
    if (inRange) {
      this.changeWeek(newWeek);
    }
  }

  /** 周标签点击 — 对齐 Android TopBar center onClick: 本周开菜单, 非本周回本周 */
  private onWeekLabelTap(): void {
    this.showTablePicker = false;
    // 学期外按边界周比较, 否则停在边界周时点标签永远打不开周次列表
    if (this.selectedWeek === Math.max(1, Math.min(this.actualWeek(), this.displayMaxWeek()))) {
      this.menuOpen = !this.menuOpen;
    } else {
      this.jumpToActualWeek();
    }
  }

  // ── 撤回 / 取消撤回 ──────────────────────────────────
  // 对齐 Kotlin ScheduleViewModel.undoLastChange() / redoLastUndo():
  // 成功后 manualSelectDone = false, 选中态交回 default 表;
  // 失败(无可撤回/无可取消)由胶囊点击侧 toast 提示, 与 Android ScheduleScreen 一致。

  /** undoLastChange — 对齐 Kotlin ScheduleViewModel.undoLastChange() */
  async undoLastChange(): Promise<boolean> {
    if (!this.repo || !this.isReady) { return false; }
    const ok = await this.repo.restoreLastSnapshot();
    if (ok) { this.manualSelectDone = false; }
    return ok;
  }

  /** redoLastUndo — 对齐 Kotlin ScheduleViewModel.redoLastUndo() */
  async redoLastUndo(): Promise<boolean> {
    if (!this.repo || !this.isReady) { return false; }
    const ok = await this.repo.redoLastUndo();
    if (ok) { this.manualSelectDone = false; }
    return ok;
  }

  /** 撤回胶囊左半点击 — 对齐 Android ScheduleScreen onUndo */
  private async handleUndoTap(): Promise<void> {
    try {
      const ok = await this.undoLastChange();
      if (!ok) {
        this.toast(this.hostContext().resourceManager.getStringSync($r('app.string.schedule_undo_none')));
      }
    } catch (e) {
      console.error('SchedulePage: undoLastChange failed', e);
      this.toast(this.hostContext().resourceManager.getStringSync($r('app.string.pg_op_failed')));
    }
  }

  /** 撤回胶囊右半点击 — 对齐 Android ScheduleScreen onRedo */
  private async handleRedoTap(): Promise<void> {
    try {
      const ok = await this.redoLastUndo();
      if (!ok) {
        this.toast(this.hostContext().resourceManager.getStringSync($r('app.string.schedule_redo_none')));
      }
    } catch (e) {
      console.error('SchedulePage: redoLastUndo failed', e);
      this.toast(this.hostContext().resourceManager.getStringSync($r('app.string.pg_op_failed')));
    }
  }

  // ── Computed helpers ─────────────────────────────
  currentTable(): TimeTableEntity | undefined {
    return this.tables.find(t => t.id === this.selectedTableId);
  }

  /** issue#40: 水合后的当前表 — 节次时间域一律从这里读 (Android effectiveCurrentTable,
   *  ScheduleViewModel.kt:90-92); 水合未完成时回退原表兼容列 */
  displayTable(): TimeTableEntity | undefined {
    const hydrated: TimeTableEntity | null = this.effectiveTable;
    if (hydrated !== null && hydrated.id === this.selectedTableId) {
      return hydrated;
    }
    return this.currentTable();
  }

  /** 指定周内各天实际生效的作息 (下标为星期几); 与安卓 timeJsonByDay 同义 */
  weekTimeJsons(week: number): string[] {
    const out: string[] = ['', '', '', '', '', '', '', ''];
    const table: TimeTableEntity | undefined = this.currentTable();
    const period: PeriodTableEntity | null = this.effectivePeriod;
    if (table === undefined || table.startDate === '' || period === null) {
      return out;
    }
    for (let day = 1; day <= 7; day++) {
      const d: Date = DateUtils.dateOfWeek(table.startDate, week, day);
      out[day] = period.effectiveTimeJson(d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate());
    }
    return out;
  }

  /** 展示净化后的节次时间 — Android effectiveRenderTimeJson (ScheduleViewModel.kt:99-100) */
  renderTimeJson(): string {
    const tj: string | undefined = this.displayTable()?.timeJson;
    return tj !== undefined ? sanitizeTimeJsonForDisplay(tj) : '';
  }

  hasTable(): boolean {
    return this.tables.length > 0;
  }

  hasCourses(): boolean {
    return this.courses.length > 0;
  }

  maxWeek(): number {
    return this.currentTable()?.maxWeek ?? 20;
  }

  /**
   * issue#44 displayMaxWeek — 对齐 Android ScheduleViewModel.kt:70-75:
   * table.maxWeek 与「sourceDate 在学期内的映射 targetDate 所在周」取最大,
   * 供顶栏周数/周翻页容量/changeWeek 钳制使用; 无映射时 = table.maxWeek。
   */
  displayMaxWeek(): number {
    const table = this.currentTable();
    if (!table) {
      return 20;
    }
    let mappedMax: number = table.maxWeek;
    for (const t of this.transfers) {
      const sp: string[] = t.sourceDate.split('-');
      const sd: Date = new Date(Number(sp[0]), Number(sp[1]) - 1, Number(sp[2]));
      if (DateUtils.semesterStatus(table.startDate, table.maxWeek, sd) !== SemesterStatus.IN_RANGE) {
        continue;
      }
      const tp: string[] = t.targetDate.split('-');
      const td: Date = new Date(Number(tp[0]), Number(tp[1]) - 1, Number(tp[2]));
      const week: number = DateUtils.currentWeek(table.startDate, td);
      if (week > mappedMax) {
        mappedMax = week;
      }
    }
    return Math.max(1, table.maxWeek, mappedMax);
  }

  pagerMaxWeek(): number {
    return Math.max(1, this.displayMaxWeek());
  }

  /** 当前周课程（含 normalizeNode） */
  getWeekCourses(week: number): CourseEntity[] {
    const table: TimeTableEntity | undefined = this.currentTable();
    // issue#44 调休: 每列按该列日期取课, 跨周补班取来源周; 渲染期替身, 不写库
    const rows: CourseEntity[] = table !== undefined && table.startDate !== ''
      ? HolidayTransferOps.coursesForWeek(week, table.startDate, table.maxWeek, this.courses, this.transfers)
      : this.courses.filter(c => c.inWeek(week));
    return rows.map(c => {
      // Android currentWeekCourses 用 effectiveRenderTimeJson (净化后) 归一化
      const tj = this.renderTimeJson();
      return tj ? c.normalizeNode(tj) : c;
    });
  }

  /** 实际周（当前日期所在周） */
  actualWeek(): number {
    const start = this.currentTable()?.startDate ?? '';
    return start ? DateUtils.currentWeek(start) : 1;
  }

  /** 学期状态 — 对应 Kotlin DateUtils.semesterStatus(startDate, maxWeek) */
  semesterStatusValue(): SemesterStatus {
    const start = this.currentTable()?.startDate ?? '';
    return start ? DateUtils.semesterStatus(start, this.maxWeek()) : SemesterStatus.IN_RANGE;
  }

  getPagerPages(): number[] {
    const pages: number[] = [];
    for (let index = 0; index < this.pagerMaxWeek(); index++) {
      pages.push(index);
    }
    return pages;
  }

  getWeekNumbers(): number[] {
    const weeks: number[] = [];
    for (let week = 1; week <= this.displayMaxWeek(); week++) {
      weeks.push(week);
    }
    return weeks;
  }

  getVisibleDays(): number[] {
    return Array.from(this.visibleDays);
  }

  /** 拖拽落点落库 — 对齐 Android FloatOccurrenceHandler.move: 只拆出被拖的这一次, 其余周不动 */
  private async commitDragMove(course: CourseEntity, day: number, node: number, step: number,
    week: number, sourceWeek: number, onDone: (saved: boolean) => void): Promise<void> {
    // 节次与时间按水合表判断, 事务校验用库中原表
    const table: TimeTableEntity | undefined = this.displayTable();
    const raw: TimeTableEntity | undefined = this.currentTable();
    const repo: ScheduleRepository | null = this.repo;
    if (table === undefined || raw === undefined || repo === null) {
      onDone(false);
      return;
    }
    let saved: boolean = false;
    try {
      const context: common.Context = this.hostContext();
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, raw.id);
      const snapshot: CourseEntity[] = await repo.getCourses(raw.id);
      const period: PeriodTableEntity | null = await repo.effectivePeriodTable(raw.id);
      const plan: FloatMovePlan | null =
        planFloatMove(snapshot, course, table, transfers, week, sourceWeek, day, node, step);
      if (plan === null || !plan.changed) {
        // 原位松手直接收层, 不弹窗也不写库
        onDone(plan !== null);
        return;
      }
      if (!await this.confirmFloatMove(context, plan, course.day, sourceWeek, day, node, step, week)) {
        onDone(false);
        return;
      }
      let replacement: CourseEntity;
      if (plan.targetDate === plan.occurrence.displayDate) {
        replacement = CourseOccurrences.atDate(plan.edited, plan.occurrence.sourceDate, table,
          plan.original.fixedDate !== null);
      } else {
        const chosen: CourseEntity[] | null = await OccurrenceSaveDialogs.destinations(context,
          [CourseOccurrences.atDate(plan.edited, plan.targetDate, table, false)], table, transfers);
        if (chosen === null || chosen.length !== 1) {
          onDone(false);
          return;
        }
        replacement = chosen[0];
      }
      const others: CourseEntity[] = snapshot
        .filter((c: CourseEntity): boolean => c.id !== plan.original.id)
        .concat(CourseOccurrences.without(plan.original, plan.occurrence.sourceDate, table.startDate));
      const conflicts: string[] = CourseOccurrences.conflictDetails([replacement], others, table, transfers);
      if (conflicts.length > 0) {
        const pick: number | null = await OccurrenceSaveDialogs.ask(context,
          this.str($r('app.string.conflict_detail_title')), conflicts.join('\n'),
          [this.str($r('app.string.conflict_detail_go_back')), this.str($r('app.string.conflict_detail_save_anyway'))]);
        if (pick !== 1) {
          onDone(false);
          return;
        }
      }
      saved = await repo.saveOccurrence(plan.occurrence, replacement, snapshot, raw, transfers, period);
      if (!saved) {
        this.toast(this.str($r('app.string.occurrence_stale')));
      }
    } catch (e) {
      console.error('[SchedulePage] commitDragMove failed', e);
      this.toast(this.str($r('app.string.occurrence_save_failed')));
    }
    onDone(saved);
  }

  /** 挪动前确认: 课名, 原位置, 新位置; 同格只改节次用另一条标题 */
  private async confirmFloatMove(context: common.Context, plan: FloatMovePlan, fromDay: number, fromWeek: number,
    toDay: number, toNode: number, toStep: number, toWeek: number): Promise<boolean> {
    let from: string = this.floatSpanLabel(fromDay, plan.displayed.startNode, plan.displayed.step);
    let to: string = this.floatSpanLabel(toDay, toNode, toStep);
    if (plan.crossWeek) {
      from = `${this.weekLabelText(fromWeek)} · ${from}`;
      to = `${this.weekLabelText(toWeek)} · ${to}`;
    }
    const title: string = plan.spanOnly ? this.str($r('app.string.occurrence_span_confirm_title'))
      : this.str($r('app.string.occurrence_move_confirm_title'));
    const pick: number | null = await OccurrenceSaveDialogs.ask(context, title,
      context.resourceManager.getStringSync($r('app.string.occurrence_change_confirm_message').id,
        plan.original.courseName, from, to),
      [this.str($r('app.string.cancel')), this.str($r('app.string.ok'))]);
    return pick === 1;
  }

  /** 位置文案, 例如「周二 第3-4节」 */
  private floatSpanLabel(day: number, node: number, step: number): string {
    const names: string[] = this.hostContext().resourceManager.getStringArrayByNameSync('day_names');
    const span: string = this.hostContext().resourceManager.getStringSync(
      $r('app.string.course_node_format').id, `${node}-${node + step - 1}`);
    return `${names[day - 1]} ${span}`;
  }

  private weekLabelText(week: number): string {
    return this.hostContext().resourceManager.getStringSync($r('app.string.schedule_current_week').id, week);
  }

  private hostContext(): common.Context {
    return this.getUIContext().getHostContext()!;
  }

  private str(res: Resource): string {
    return this.hostContext().resourceManager.getStringSync(res);
  }

  /** 页面跳转失败只记日志, 不留未处理的异常 */
  private onPushFailed = (error: Error): void => {
    console.error(`[SchedulePage] pushUrl failed: ${error.message}`);
  };

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  // ── Build ─────────────────────────────────────────
  /** 详情弹窗专用同周全量课程 — 对齐 Android detailCourses 的调课展开 + day 回写 */
  private detailCourses(): CourseEntity[] {
    const table: TimeTableEntity | undefined = this.currentTable();
    if (this.showCourseDetail === false || table === undefined) {
      return [];
    }
    const output: CourseEntity[] = [];
    for (let day = 1; day <= 7; day++) {
      const courses: CourseEntity[] = HolidayTransferOps.coursesForDate(
        DateUtils.fullDate(DateUtils.dateOfWeek(table.startDate, this.detailWeek, day)),
        table.startDate, table.maxWeek, this.courses, this.transfers);
      for (const course of courses) {
        // copyCourse 保留类方法 — JSON 深拷贝丢原型, normalizeNode 在详情聚簇侧会崩
        // (kt .map { it.copy(day = day) } 是 data class copy, 方法齐全)。
        const adjusted: CourseEntity = copyCourse(course);
        adjusted.day = day;
        output.push(adjusted);
      }
    }
    return output;
  }

  build() {
    Stack() {
      Column() {
        this.ScheduleContent();
      }
      .width('100%')
      .height('100%')
      .backgroundColor(colors(this.isDark).background);

      // ── CourseDetailSheet (overlay) ──
      if (this.showCourseDetail && this.detailCourse) {
        CourseDetailSheet({
          course: this.detailCourse,
          timeString: '',
          // kt ScheduleScreen.kt:559 — 详情页聚簇与网格同一时间域 (水合表)
          timeJson: this.displayTable()?.timeJson ?? '',
          allCourses: this.detailCourses(),
          onDismiss: () => { this.dismissCourseDialog(); },
          isDark: this.isDark,
          onEdit: (course: CourseEntity) => {
            this.dismissCourseDialog();
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AddCoursePage', params: { editingCourseId: course.id, tableId: course.tableId } }).catch(this.onPushFailed);
          },
        });
      }

      // ── ShareScheduleSheet (overlay) ──
        if (this.showShareSheet) {
          ShareScheduleSheet({
            table: this.displayTable() ?? null,
            courses: this.courses,
            visible: this.showShareSheet,
            isDark: this.isDark,
            onDismiss: () => { this.showShareSheet = false; }
          });
        }

      // ── 单次课编辑弹层 (点课 → 改这一次) — 挂载即初始化, 关闭即卸载 ──
      if (this.showOccurrenceEditor && this.occurrenceCourse !== null) {
        OccurrenceEditorSheet({
          occurrence: this.occurrenceCourse,
          // kt ScheduleScreen.kt:519 — 编辑器展示用 effectiveCurrentTable (数据字段同源)
          table: this.displayTable() ?? null,
          visible: this.showOccurrenceEditor,
          isDark: this.isDark,
          repo: this.repo,
          startInEdit: this.occurrenceEditorStartInEdit,
          startDeleteConfirm: this.occurrenceEditorStartDeleteConfirm,
          onDismiss: () => { this.dismissOccurrenceEditor(); }
        });
      }
      // ── 周次选择 / 切换课表弹层 (对齐 Android AlertDialog: 整屏居中, 与触发按钮位置无关) ──
      if (this.menuOpen) {
        this.WeekPickerOverlay();
      }
      if (this.showTablePicker) {
        this.TableSwitcherOverlay();
      }
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  ScheduleContent() {
    Column() {
      if (this.isLoading) {
        this.LoadingState();
      } else if (!this.isReady) {
        this.DatabaseErrorState();
      } else if (!this.hasTable()) {
        // Android ScheduleScreen.kt:241-258: Box(fillMaxSize, padding h16 v12)
        // + EmptyState 卡自身 Modifier.padding(horizontal = Spacing.md=16) 在背景之外
        // → 空态卡距屏幕边合计 32dp (宽 296)。NoCourseState 无这层, 仍是 16。
        Stack({ alignContent: Alignment.Center }) {
          this.EmptyState();
        }
        .width('100%')
        .height('100%')
        .padding({ left: 32, right: 32, top: 12, bottom: 12 });
      } else if (!this.hasCourses()) {
        Stack({ alignContent: Alignment.Center }) {
          this.NoCourseState();
        }
        .width('100%')
        .height('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 });
      } else {
        this.TopBar();
        // 视图切换栏可隐藏 — 对齐 Android ScheduleScreen: 隐藏时只释放这根 Bar 的空间,
        // Pager 与当前 viewMode 不变。
        if (this.showViewSwitcher) {
          SegmentedSwitcher({
            labels: [
              this.hostContext().resourceManager.getStringSync($r('app.string.settings_start_view_full')),
              this.hostContext().resourceManager.getStringSync($r('app.string.view_cards'))
            ],
            selectedIndex: this.viewMode as number,
            isDark: this.isDark,
            // 对齐 Android ScheduleViewSwitcher: 液态玻璃控件占位高 32, 其余用组件自身高度
            occupiedHeight: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 32 : 0,
            onSelect: (index: number) => { this.viewMode = index as ViewMode; }
          })
          .width('100%')
          // 对齐 Android ScheduleViewSwitcher: 上方间距由顶栏提供, 这里只负责到课表内容的间距, 两种风格相同
          .padding({ left: 16, right: 16, bottom: SCHEDULE_HEADER_BETWEEN_ROWS });
        }
        // ── 手势包裹层 (任务2/3): 长按课程浮起拖拽换位 + 长按空格快捷加课; 周视图禁用 ──
        ScheduleGridGestureLayer({
          courses: this.getWeekCourses(this.selectedWeek),
          slots: TimeTableUtils.parseTimeSlotRows(this.displayTable()?.timeJson ?? ''),
          visibleDays: this.getVisibleDays(),
          showDate: this.showDate,
          isDark: this.isDark,
          gestureEnabled: this.viewMode === ViewMode.Cards,
          week: this.selectedWeek,
          maxWeek: this.displayMaxWeek(),
          gridMetrics: (): FloatGridMetrics | null => {
            const read: (() => FloatGridMetrics) | undefined = this.gridMetricReaders.get(this.selectedWeek);
            return read !== undefined ? read() : null;
          },
          onEdgePageBump: (dir: number): void => {
            // 驻留满 → 平滑翻页 (Android ScheduleScreen.kt:502-510 animateScrollToPage
            // + tween 300ms): 不走 changeWeek — 边缘翻页不算手动选周
            // (Android weekSelectionManual 仅 selectWeek 置位)。
            const next: number = Math.max(1, Math.min(this.selectedWeek + dir, this.displayMaxWeek()));
            this.selectedWeek = next;
            this.setPagerIndex(next - 1);
          },
          onQuickAddAt: (day: number, node: number): void => {
            this.closeQuickAdd();
            this.quickAddDay = day;
            this.quickAddWeek = this.selectedWeek;
            this.quickAddTableId = this.selectedTableId;
            this.quickAddStartNode = node;
            this.quickAddEndNode = node;
            this.quickAddActive = true;
          },
          onCommitMove: (course: CourseEntity, day: number, node: number, step: number,
            week: number, sourceWeek: number, onDone: (saved: boolean) => void): void => {
            this.commitDragMove(course, day, node, step, week, sourceWeek, onDone);
          },
          onOccurrenceEdit: (course: CourseEntity, week: number): void => {
            this.openFloatOccurrence(course, week, true, false);
          },
          onOccurrenceDelete: (course: CourseEntity, week: number): void => {
            this.openFloatOccurrence(course, week, false, true);
          },
          onLiftChannelReady: (lift: ((course: CourseEntity) => void) | null): void => {
            this.clusterLift = lift;
          }
        }) {
          Tabs({ index: this.swiperIndex, controller: this.tabsController }) {
          ForEach(this.getPagerPages(), (pageIndex: number) => {
            TabContent() {
            if (this.viewMode === ViewMode.Full) {
              FullWeekView({
                courses: this.getWeekCourses(pageIndex + 1),
                visibleDays: this.getVisibleDays(),
                displayMode: this.displayMode,
                // 周内各天按实际日期取作息, timeJson 作回退
                timeJsonByDay: this.weekTimeJsons(pageIndex + 1),
                showDate: this.showDate,
                timeJson: this.displayTable()?.timeJson ?? '',
                isDark: this.isDark,
                startDate: this.currentTable()?.startDate ?? '',
                currentWeek: pageIndex + 1,
                tableId: this.selectedTableId,
                onCourseClick: (course: CourseEntity) => { this.openCourseDialog(course, pageIndex + 1); },
                // kt ScheduleScreen:413-421 — 周视图长按课程行/摘要课名 → 单次课编辑
                onCourseLongClick: (course: CourseEntity): void => {
                  this.openFloatOccurrence(course, pageIndex + 1, false, false);
                }
              })
            } else {
              CardsGridView({
                courses: this.getWeekCourses(pageIndex + 1),
                allCourses: this.courses,
                onMetricsReady: (read: () => FloatGridMetrics, active: boolean): void => {
                  if (active) {
                    this.gridMetricReaders.set(pageIndex + 1, read);
                  } else if (this.gridMetricReaders.get(pageIndex + 1) === read) {
                    this.gridMetricReaders.delete(pageIndex + 1);
                  }
                },
                slots: TimeTableUtils.parseTimeSlotRows(this.displayTable()?.timeJson ?? ''),
                visibleDays: this.getVisibleDays(),
                showDate: this.showDate,
                startDate: this.currentTable()?.startDate ?? '',
                currentWeek: pageIndex + 1,
                pageActive: pageIndex + 1 === this.selectedWeek,
                tableId: this.selectedTableId,
                displayMode: this.displayMode,
                // kt ScheduleScreen.kt:458 — CardsGridView timeJson = effectiveCurrentTable
                timeJson: this.displayTable()?.timeJson ?? '',
                isDark: this.isDark,
                 onCourseClick: (course: CourseEntity) => { this.openCourseDialog(course, pageIndex + 1); },
                 // kt ScheduleScreen:438-446 — 冲突簇卡长按/选课弹层点选 → 单次课编辑
                 // (occurrenceEditDirect=false, 库中原行 resolve, 日期=当前页周)
                 onCourseLongClick: (course: CourseEntity): void => {
                   this.openFloatOccurrence(course, pageIndex + 1, false, false);
                 },
                 // kt:1212 floatAware — 簇真卡长按优先浮起拖拽 (仅当前页手势层存活时)
                 onCourseLift: (course: CourseEntity): void => {
                   if (this.clusterLift !== null && pageIndex + 1 === this.selectedWeek) {
                     this.clusterLift(course);
                   } else {
                     this.openFloatOccurrence(course, pageIndex + 1, false, false);
                   }
                 },
                 quickAddActive: this.quickAddActive && pageIndex + 1 === this.quickAddWeek
                   && this.selectedTableId === this.quickAddTableId,
                 quickAddDay: this.quickAddDay,
                 quickAddStartNode: this.quickAddStartNode,
                 quickAddEndNode: this.quickAddEndNode,
                 onQuickAddConfirm: (day: number, startNode: number, step: number): void => {
                   this.closeQuickAdd();
                   this.getUIContext().getRouter().pushUrl({
                     url: 'pages/AddCoursePage',
                     params: {
                       tableId: this.quickAddTableId,
                       initialSlotTableId: this.quickAddTableId,
                       quickAddDay: day,
                       quickAddNode: startNode,
                       quickAddStep: step,
                       quickAddWeek: this.quickAddWeek
                     }
                   }).catch(this.onPushFailed);
                 },
                 onQuickAddDismiss: (): void => { this.closeQuickAdd(); },
                 onQuickAddResize: (isTop: boolean, node: number): void => {
                   if (isTop) {
                     this.quickAddStartNode = Math.min(node, this.quickAddEndNode);
                   } else {
                     this.quickAddEndNode = Math.max(node, this.quickAddStartNode);
                   }
                 }
              })
            }
            }
            .tabBar('')
          }, (pageIndex: number) => `week-page-${pageIndex}`)
        }
        .barPosition(BarPosition.End)
        .barHeight(0, true)
        .animationDuration(300)
        .animationCurve(floatPageEasing())
        .edgeEffect(EdgeEffect.None)
        .onAppear(() => { this.pagerMounted = true; this.pendingPagerIndex = -1; })
        .onDisAppear(() => { this.pagerMounted = false; this.pendingPagerIndex = -1; })
        .onGestureSwipe(() => { this.pendingPagerIndex = -1; })
        .onChange((index: number) => { this.onPagerChanged(index); })
        .layoutWeight(1)
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ bottom: this.scheduleBottomInset() });
  }

  // ── 顶栏 — 对齐 Android ScheduleScreen.TopBar + ScheduleToolbarLayout ──
  //    行高只按可见控件计算: 上留白 4, 下留白 12; 触摸位比可见控件高时在可见行内居中, 上下溢出到相邻留白。
  //    start 槽: 切换课表 → [撤回/取消撤回胶囊] → [保留缩放]; center 槽: 上一周 · 周标签 · 下一周;
  //    end 槽: 添加课程 → 分享课表。三槽同一行; 形态/边距/侧缩放由 toolbarPlan() 逐级降级, 整行按 fit 统一缩放 (不挤压文字)。
  @Builder
  TopBar() {
    Stack() {
      // 隐藏量测节点 — 对齐 Android 量测 fullTextWidth / numberTextWidth; Visibility.Hidden 仍参与布局且不绘制
      Row() {
        Text(this.hostContext().resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
          .fontSize(14)
          .fontWeight(600)
          .maxLines(1)
          .padding({ left: 14, right: 14 })
          .onAreaChange((oldArea: Area, newArea: Area) => {
            this.toolbarLabelWidth = newArea.width as number;
            this.toolbarLabelHeight = newArea.height as number;
          });
        Text(this.selectedWeek.toString())
          .fontSize(14)
          .fontWeight(600)
          .maxLines(1)
          .onAreaChange((oldArea: Area, newArea: Area) => {
            this.toolbarNumberWidth = newArea.width as number;
          });
      }
      .position({ x: 0, y: 0 })
      .visibility(Visibility.Hidden);

      // 各槽直接在属性里读 toolbarPlan(): 量测宽度到位后方案才定, 按值传给子构建函数会冻结在首帧
      // 横向位置取自方案; 纵向位置按各槽真实高度在可见行内居中, 不取方案里按触摸位行高算的纵坐标
      Row() {
        this.TopBarStartSlot();
      }
      .position({ x: this.toolbarPlan().startX, y: this.toolbarSideSlotY() })
      .scale({ x: this.toolbarPlan().fit, y: this.toolbarPlan().fit, centerX: 0, centerY: 0 })
      .visibility(this.toolbarSlotVisibility());

      Row() {
        this.TopBarCenterSlot();
      }
      .position({ x: this.toolbarPlan().centerX, y: this.toolbarCenterSlotY() })
      .scale({ x: this.toolbarPlan().fit, y: this.toolbarPlan().fit, centerX: 0, centerY: 0 })
      .visibility(this.toolbarSlotVisibility());

      Row() {
        this.TopBarEndSlot();
      }
      .position({ x: this.toolbarPlan().endX, y: this.toolbarSideSlotY() })
      .scale({ x: this.toolbarPlan().fit, y: this.toolbarPlan().fit, centerX: 0, centerY: 0 })
      .visibility(this.toolbarSlotVisibility());

      // 点击空白关闭菜单 (inside Stack so zIndex siblings compare properly)
      if (this.menuOpen || this.showTablePicker) {
        Column()
          .width('100%')
          .height('100%')
          .position({ x: 0, y: 0 })
          .zIndex(99)
          .onClick(() => {
            this.menuOpen = false;
            this.showTablePicker = false;
          });
      }
    }
    .width('100%')
    .height(this.toolbarHeaderHeight())
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.toolbarWidth = newArea.width as number;
    });
  }

  /** 顶栏 start 槽 — 对齐 Android TopBar start: 切换课表 → 撤回胶囊(toolbarHistoryShown 驱动, popup 过渡) → 保留缩放; 间距与缩放取自 plan */
  @Builder
  TopBarStartSlot() {
    Row() {
      this.TopBarSwitchTableButton();
      if (this.toolbarHistoryShown) {
        this.UndoRedoCapsule();
      }
      if (this.scaleUncommitted()) {
        this.ScaleKeepButton();
      }
    }
  }

  /** 顶栏 center 槽 — 对齐 Android TopBar center: Full = 上一周 · 周标签 · 下一周; Grouped = 单胶囊紧凑组 (序号居中, 箭头与序号间竖线分隔) */
  @Builder
  TopBarCenterSlot() {
    Row() {
      if (this.toolbarPlan().grouped) {
        this.GroupedWeekCapsule();
      } else {
        this.WeekNavLeft();
        this.WeekLabelBox(false);
        this.WeekNavRight();
      }
    }
  }

  /** 周标签 — 完整形态 "第 N 周" 为胶囊底; 紧凑形态仅序号 (底由 GroupedWeekCapsule 提供); 点击: 本周开菜单 / 非本周回本周 */
  @Builder
  WeekLabelBox(grouped: boolean) {
    Stack() {
      if (grouped) {
        Row() {
          Text(this.selectedWeek.toString())
            .fontSize(14)
            .fontWeight(600)
            .maxLines(1)
            .fontColor(colors(this.isDark).primary);
        }
        .width(this.toolbarGroupedLabelWidth())
        .height(32)
        .justifyContent(FlexAlign.Center)
        .accessibilityText(this.hostContext().resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
        .onClick(() => {
          this.onWeekLabelTap();
        });
      } else {
        Row() {
          Text(this.hostContext().resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
            .fontSize(14)
            .fontWeight(600)
            .maxLines(1)
            .fontColor(this.selectedWeek === this.actualWeek() ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).primary);
        }
        .padding({ left: 14, right: 14, top: 4, bottom: 4 })
        // ScheduleScreen.kt:791-792 — clip(SleepyTheme.shapes.medium)=12dp (Theme.kt:343), 非 14
        .borderRadius(SleepyShapes.medium)
        .backgroundColor(this.selectedWeek === this.actualWeek() ? colors(this.isDark).primaryContainer : withAlpha(colors(this.isDark).primaryContainer, 0.6))
        .accessibilityText(this.hostContext().resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
        .onClick(() => {
          this.onWeekLabelTap();
        });
      }

    }
    .alignContent(Alignment.Center);
  }

  /**
   * 周次选择弹层 — 对齐 Android ScheduleWeekPicker: window-centered AlertDialog,
   * 与周标签在工具栏上的位置无关(注释原文 "independent of the week label's toolbar
   * position")。此前鸿蒙版把菜单挂在 WeekLabelBox 内部用 position() 相对标签偏移,
   * 属于弹层定位偏差,这里改为整屏居中蒙层,对齐 AlertDialog 语义。
   */
  @Builder
  WeekPickerOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩 — 点击空白等同 Android onDismissRequest
      // Android classic 分支 GlassAlertDialog → MaterialAlertDialog, 无自绘 scrim;
      // 遮罩来自平台 Dialog 窗口 dim: ThemeOverlay.Material.Dialog 未覆盖 backgroundDimAmount,
      // framework Theme 默认 0.6 (platforms/android-36 themes.xml:54)。
      // M3 ScrimTokens.ContainerOpacity=0.32 只被 BottomSheetDefaults.ScrimColor 消费, 与 AlertDialog 无关。
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick(() => { this.menuOpen = false; });

      Column() {
        Column() {
          Text($r('app.string.schedule_jump_week'))
            .fontSize(dialogTitleFontSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .lineHeight(dialogTitleLineHeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontWeight(dialogTitleWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: dialogTitleGap(this.dockTheme === DOCK_THEME_LIQUID_GLASS) });

          Scroll() {
            Flex({
              wrap: FlexWrap.Wrap,
              justifyContent: FlexAlign.Center,
              space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
            }) {
              ForEach(this.getWeekNumbers(), (w: number) => {
                Text(w.toString())
                  .fontSize(14)
                  .fontWeight(w === this.selectedWeek ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(w === this.selectedWeek ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface)
                  .width(44)
                  .height(44)
                  .textAlign(TextAlign.Center)
                  .borderRadius(22)
                  .backgroundColor(w === this.selectedWeek ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHighest)
                  .onClick(() => {
                    this.changeWeek(w);
                    this.menuOpen = false;
                  });
              }, (w: number) => `${w}-${w === this.selectedWeek}`);
            }
            .width('100%');
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: 400 })
          .scrollBar(BarState.Off)
          .flexShrink(1);
        }
        .width('100%')
        .padding(dialogContentPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
        .flexShrink(1);
        Column() {
          DialogActionButtons({
            confirmText: this.hostContext().resourceManager.getStringSync($r('app.string.cancel').id),
            onConfirm: (): void => { this.menuOpen = false; },
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS));
      }
      .width(dialogShellWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS), maxHeight: '90%' })
      .margin({ left: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0, right: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0 })
      .borderRadius(dialogShellRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .backgroundColor(dialogShellBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.dockTheme === DOCK_THEME_LIQUID_GLASS), dialogBlurOptions(this.isDark))
      .onClick((): void => {});
    }
    .width('100%')
    .height('100%')
    .zIndex(200);
  }

  /** 紧凑周导航胶囊 — 对齐 Android center Grouped: 左箭头 · 竖线 · 序号 · 竖线 · 右箭头 (高 32 圆角胶囊, surfaceContainerHigh) */
  @Builder
  GroupedWeekCapsule() {
    Row() {
      this.GroupedWeekArrow($r('app.media.ic_chevron_left'), -1, (): void => {
        this.stepWeek(-1);
      });
      this.WeekGroupDivider();
      this.WeekLabelBox(true);
      this.WeekGroupDivider();
      this.GroupedWeekArrow($r('app.media.ic_chevron_right'), 1, (): void => {
        this.stepWeek(1);
      });
    }
    .height(32)
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh);
  }

  /** 紧凑胶囊箭头 — 对齐 Android GroupedWeekArrow: 32 热区, 20 图标, onSurfaceVariant */
  @Builder
  GroupedWeekArrow(icon: Resource, delta: number, onTap: () => void) {
    Row() {
      Image(icon)
        .width(20)
        .height(20)
        .fillColor(colors(this.isDark).onSurfaceVariant);
    }
    .width(32)
    .height(32)
    .justifyContent(FlexAlign.Center)
    .accessibilityText(this.weekLabelText(this.selectedWeek + delta))
    .onClick(onTap);
  }

  /** 紧凑胶囊竖线 — 对齐 Android WeekGroupDivider: 1×14, onSurfaceVariant 0.6 */
  @Builder
  WeekGroupDivider() {
    Row()
      .width(1)
      .height(14)
      .backgroundColor(colors(this.isDark).onSurfaceVariant)
      .opacity(0.6);
  }

  /** 切换课表 — 对齐 Android TopBar start 首个按钮 (CalendarMonth, schedule_switch_table, 始终显示); 点击展开课表列表 (对齐 TableSwitcherDialog) */
  @Builder
  TopBarSwitchTableButton() {
    Row() {
      Row() {
        Image($r('app.media.ic_calendar_month'))
          .width(20 * this.toolbarPlan().sideScale)
          .height(20 * this.toolbarPlan().sideScale)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(this.toolbarActionWidth(this.toolbarPlan().sideScale))
      .height(this.toolbarActionWidth(this.toolbarPlan().sideScale))
      .borderRadius(this.toolbarActionWidth(this.toolbarPlan().sideScale) / 2)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center)
    }
    .width(this.toolbarTouchSize(this.toolbarPlan().sideScale))
    .height(this.toolbarTouchSize(this.toolbarPlan().sideScale))
    .justifyContent(FlexAlign.Center)
    .accessibilityText($r('app.string.schedule_switch_table'))
    .onClick(() => {
      this.menuOpen = false;
      this.showTablePicker = !this.showTablePicker;
    });
  }

  /**
   * 切换课表弹层 — 对齐 Android TableSwitcherDialog: 同为 window-centered AlertDialog,
   * 无确认/取消按钮(Android confirmButton={} dismissButton={}),仅遮罩/选中即关闭。
   * 此前鸿蒙版挂在按钮下方用 position() 偏移,改为整屏居中蒙层对齐。
   */
  @Builder
  TableSwitcherOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩同 WeekPickerOverlay: 平台 Dialog 窗口 dim 0.6 (非 M3 sheet scrim 0.32)
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick(() => { this.showTablePicker = false; });

      Column() {
        Column() {
          Text($r('app.string.schedule_switch_table'))
            .fontSize(dialogTitleFontSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .lineHeight(dialogTitleLineHeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontWeight(dialogTitleWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: dialogTitleGap(this.dockTheme === DOCK_THEME_LIQUID_GLASS) });

          Scroll() {
            Column({ space: 4 }) {
              ForEach(this.tables, (table: TimeTableEntity) => {
                Row() {
                  Text(table.name)
                    .layoutWeight(1)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(table.id === this.selectedTableId ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurface);
                  if (table.id === this.selectedTableId) {
                    Image($r('app.media.ic_check'))
                      .width(18)
                      .height(18)
                      .fillColor(colors(this.isDark).primary)
                      .margin({ left: 8 });
                  }
                }
                .width('100%')
                .padding({ left: 8, right: 8, top: 10, bottom: 10 })
                .borderRadius(SleepyShapes.small)
                .backgroundColor(table.id === this.selectedTableId ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
                .onClick(() => {
                  this.selectTable(table.id);
                  this.showTablePicker = false;
                });
              }, (table: TimeTableEntity) => `${table.id}-${table.name}-${table.id === this.selectedTableId}`);
            }
            .width('100%');
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: 360 })
          .scrollBar(BarState.Off)
          .flexShrink(1);
        }
        .width('100%')
        .padding(dialogContentPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
        .flexShrink(1);
        Column() {
          DialogActionButtons({
            confirmText: this.hostContext().resourceManager.getStringSync($r('app.string.cancel').id),
            onConfirm: (): void => { this.showTablePicker = false; },
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS));
      }
      .width(dialogShellWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS), maxHeight: '90%' })
      .margin({ left: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0, right: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0 })
      .borderRadius(dialogShellRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .backgroundColor(dialogShellBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.dockTheme === DOCK_THEME_LIQUID_GLASS), dialogBlurOptions(this.isDark))
      .onClick((): void => {});
    }
    .width('100%')
    .height('100%')
    .zIndex(200);
  }

  /** 顶栏 end 槽 — 对齐 Android TopBar end: 添加课程(Add) → 分享课表(IosShare), 间距 = plan 侧内距 × 侧缩放 */
  @Builder
  TopBarEndSlot() {
    Row() {
      this.ToolbarIconButton($r('app.media.ic_add'), $r('app.string.schedule_add_course'), (): void => {
        this.manualAddCourse();
      });
      Row() {
        this.ToolbarIconButton($r('app.media.ic_ios_share'), $r('app.string.schedule_share_table'), (): void => {
          this.showShareSheet = true;
        });
      }
      .margin({ left: this.toolbarPlan().sideGap * this.toolbarPlan().sideScale });
    }
  }

  /** 顶栏圆形动作钮 — 对齐 Android WeekNavButton(scale): 32×s 圆底 surfaceContainerHigh + 20×s 图标 onSurfaceVariant */
  @Builder
  ToolbarIconButton(icon: Resource, label: Resource, onTap: () => void) {
    Row() {
      Row() {
        Image(icon)
          .width(20 * this.toolbarPlan().sideScale)
          .height(20 * this.toolbarPlan().sideScale)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(this.toolbarActionWidth(this.toolbarPlan().sideScale))
      .height(this.toolbarActionWidth(this.toolbarPlan().sideScale))
      .borderRadius(this.toolbarActionWidth(this.toolbarPlan().sideScale) / 2)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center)
    }
    .width(this.toolbarTouchSize(this.toolbarPlan().sideScale))
    .height(this.toolbarTouchSize(this.toolbarPlan().sideScale))
    .justifyContent(FlexAlign.Center)
    .accessibilityText(label)
    .onClick(onTap);
  }

  /** 会话行高与上次确认值不同时为 true — 对齐 Android scaleUncommitted */
  private scaleUncommitted(): boolean {
    return Math.abs(this.rowScalePref - this.savedRowScale) > 0.001;
  }

  /** Android WeekNavButton 的 48dp 标准热区；液态玻璃控件切换为 36dp */
  private toolbarActionWidth(scale: number): number {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) return 36 * scale;
    return 32 * scale;
  }

  private toolbarTouchSize(scale: number): number {
    return (this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 36 : 48) * scale;
  }

  /**
   * 顶栏可见行高 — 对齐 Android TopBar 的 visualHeight:
   * 收拢形态固定 32; 否则取可见按钮高 (液态玻璃 36, 其余 32) 与周次胶囊高 (文字高加上下各 4) 的较大者。
   * 结果已乘整行缩放 fit。
   */
  private toolbarVisualHeight(grouped: boolean, fit: number): number {
    const fullVisualHeight: number = Math.max(
      this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 36 : 32, this.toolbarLabelHeight + 8);
    return (grouped ? TOOLBAR_GROUPED_ARROW : fullVisualHeight) * fit;
  }

  /** 顶栏整体高 = 状态栏下留白 + 可见行高 + 到下一行的留白 */
  private toolbarHeaderHeight(): number {
    const current: ScheduleToolbarPlan = this.toolbarPlan();
    return SCHEDULE_HEADER_BELOW_STATUS_BAR + this.toolbarVisualHeight(current.grouped, current.fit) +
      SCHEDULE_HEADER_BETWEEN_ROWS;
  }

  /**
   * 槽在可见行内垂直居中 — 对齐 Android translationY = (行高 - 子项实高 × 整行缩放) / 2。
   * slotHeight 是槽缩放前的真实高; 槽比可见行高时结果小于上留白, 即向上下各溢出一半。
   */
  private toolbarSlotY(slotHeight: number, grouped: boolean, fit: number): number {
    return SCHEDULE_HEADER_BELOW_STATUS_BAR + (this.toolbarVisualHeight(grouped, fit) - slotHeight * fit) / 2;
  }

  /** 左右槽的纵向位置: 槽内最高的是动作钮触摸位 (撤回胶囊只有 32), 实高 = 触摸位 × 侧缩放 */
  private toolbarSideSlotY(): number {
    const current: ScheduleToolbarPlan = this.toolbarPlan();
    return this.toolbarSlotY(this.toolbarTouchSize(current.sideScale), current.grouped, current.fit);
  }

  /**
   * 中槽的纵向位置: 收拢形态实高固定 32; 完整形态的行没有固定高, 由翻周钮触摸位与周次胶囊中较高的撑开,
   * 大字号下胶囊会高过触摸位, 所以实高要取两者较大值。
   */
  private toolbarCenterSlotY(): number {
    const current: ScheduleToolbarPlan = this.toolbarPlan();
    const slotHeight: number = current.grouped
      ? TOOLBAR_GROUPED_ARROW
      : Math.max(this.toolbarTouchSize(1), this.toolbarLabelHeight + 8);
    return this.toolbarSlotY(slotHeight, current.grouped, current.fit);
  }

  private scheduleBottomInset(): number {
    if (!this.navDock) return 0;
    return NavDockSpec.capsuleHeight + NavDockSpec.bottomFloat;
  }

  /** 保留缩放 — 对齐 Android onScaleCommit: 落盘会话行高并清除未确认状态 */
  private commitRowScale(): void {
    setGridRowScale(this.hostContext(), this.rowScalePref);
    this.savedRowScale = this.rowScalePref;
  }

  /** 紧凑序号胶囊标签宽 — 对齐 Android groupedLabelWidth = max(32, numberTextWidth + 8) */
  private toolbarGroupedLabelWidth(): number {
    return Math.max(32, this.toolbarNumberWidth + 8);
  }

  /** 顶栏方案 — 降级与定位规则见 utils/ScheduleToolbarPlan; 每次读取都按最新量测现算 */
  private toolbarPlan(): ScheduleToolbarPlan {
    return resolveScheduleToolbarPlan({
      width: this.toolbarWidth,
      actionSize: this.toolbarTouchSize(1),
      hasHistory: this.toolbarHistoryPresent,
      scaleUncommitted: this.scaleUncommitted(),
      labelWidth: this.toolbarLabelWidth,
      groupedLabelWidth: this.toolbarGroupedLabelWidth()
    });
  }

  /** 整行宽与周标签宽量到之前不显示三槽, 避免首帧叠在左上角 */
  private toolbarSlotVisibility(): Visibility {
    return this.toolbarWidth > 0 && this.toolbarLabelWidth > 0 ? Visibility.Visible : Visibility.Hidden;
  }

  // ── UndoRedoCapsule — 对齐 Android ScheduleScreen.UndoRedoCapsule:
  //    体育场形状一体胶囊(高 32×s), 撤回左半 · 取消撤回右半, 中缝淡竖线(高 14×s, 不透明度 0.6); 两半同现同隐
  //    (由 toolbarHistoryShown 驱动挂载, 进出场 popup 过渡), 无可撤回/可取消的一侧图标透明度 0.38 且不响应点击。
  //    图标: 撤回 ic_undo (Icons.AutoMirrored.Outlined.Undo) / 取消撤回 ic_redo (Icons.AutoMirrored.Outlined.Redo)。
  @Builder
  UndoRedoCapsule() {
    Row() {
      Row() {
        Image($r('app.media.ic_undo'))
          .width(20 * this.toolbarPlan().sideScale)
          .height(20 * this.toolbarPlan().sideScale)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .opacity(this.canUndo ? 1 : 0.38);
      }
      .width(32 * this.toolbarPlan().sideScale)
      .height(32 * this.toolbarPlan().sideScale)
      .justifyContent(FlexAlign.Center)
      .accessibilityText($r('app.string.schedule_undo'))
      .onClick(() => {
        if (this.canUndo) {
          this.handleUndoTap();
        }
      });

      Row()
        .width(1)
        .height(14 * this.toolbarPlan().sideScale)
        .backgroundColor(colors(this.isDark).onSurfaceVariant)
        .opacity(0.6);

      Row() {
        Image($r('app.media.ic_redo'))
          .width(20 * this.toolbarPlan().sideScale)
          .height(20 * this.toolbarPlan().sideScale)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .opacity(this.canRedo ? 1 : 0.38);
      }
      .width(32 * this.toolbarPlan().sideScale)
      .height(32 * this.toolbarPlan().sideScale)
      .justifyContent(FlexAlign.Center)
      .accessibilityText($r('app.string.schedule_redo'))
      .onClick(() => {
        if (this.canRedo) {
          this.handleRedoTap();
        }
      });
    }
    .height(32 * this.toolbarPlan().sideScale)
    .borderRadius(16 * this.toolbarPlan().sideScale)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .margin({ left: this.toolbarPlan().sideGap * this.toolbarPlan().sideScale })
    .transition(sleepyPopupTransition());
  }

  /** 保留缩放按钮 — 对齐 Android WeekNavButton(Icons.Outlined.Check, schedule_scale_keep), 间距 = plan 侧内距 × 侧缩放 */
  @Builder
  ScaleKeepButton() {
    if (this.scaleUncommitted()) {
      Row() {
        this.ToolbarIconButton($r('app.media.ic_check'), $r('app.string.schedule_scale_keep'), (): void => {
          this.commitRowScale();
        });
      }
      .margin({ left: this.toolbarPlan().sideGap * this.toolbarPlan().sideScale });
    }
  }

  // ── WeekNavButton (对应 Kotlin WeekNavButton) ────
  @Builder
  WeekNavLeft() {
    Row() {
      Row() {
        Image($r('app.media.ic_chevron_left'))
          .width(20)
          .height(20)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(this.toolbarActionWidth(1))
      .height(this.toolbarActionWidth(1))
      .borderRadius(this.toolbarActionWidth(1) / 2)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center);
    }
    .width(this.toolbarTouchSize(1))
    .height(this.toolbarTouchSize(1))
    .justifyContent(FlexAlign.Center)
    .margin({ right: 8 })
    .accessibilityText(this.weekLabelText(this.selectedWeek - 1))
    .onClick(() => {
      this.stepWeek(-1);
    });
  }

  @Builder
  WeekNavRight() {
    Row() {
      Row() {
        Image($r('app.media.ic_chevron_right'))
          .width(20)
          .height(20)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(this.toolbarActionWidth(1))
      .height(this.toolbarActionWidth(1))
      .borderRadius(this.toolbarActionWidth(1) / 2)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center);
    }
    .width(this.toolbarTouchSize(1))
    .height(this.toolbarTouchSize(1))
    .justifyContent(FlexAlign.Center)
    .margin({ left: 8 })
    .accessibilityText(this.weekLabelText(this.selectedWeek + 1))
    .onClick(() => {
      this.stepWeek(1);
    });
  }

  @Builder
  LoadingState() {
    Column() {
      LoadingProgress().width(36).height(36);
      Text($r('app.string.pg_loading_table'))
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ top: 12 });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(colors(this.isDark).background);
  }

  @Builder
  DatabaseErrorState() {
    Column() {
      PageStateView({
        message: $r('app.string.pg_table_load_failed'),
        detail: $r('app.string.pg_retry_or_log'),
        retryable: true,
        onRetry: (): void => { this.aboutToAppear(); }
      });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(colors(this.isDark).background);
  }

  // ── NoCourseState (对应 Kotlin NoCourseState) ────
  @Builder
  NoCourseState() {
    Column({ space: SleepySpacing.sm }) {
          Text(this.hostContext().resourceManager.getStringSync($r('app.string.schedule_empty_name').id, this.currentTable()?.name ?? ''))
            .fontSize(22)
            .fontWeight(600)
            .fontColor(colors(this.isDark).onSurface);
          Text($r('app.string.schedule_empty_name_hint'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 0 });

          Button($r('app.string.schedule_manual_first'))
            .width('100%')
            .height(56)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(16)
            .margin({ top: 0 })
            .onClick(() => {
              // Android onManualAdd = openAddCourse() → AddCourseScreen(当前表), 无 ImportSheet 中转
              if (this.onManualAddCourse) {
                this.onManualAddCourse(this.selectedTableId);
              } else {
                this.getUIContext().getRouter().pushUrl({ url: 'pages/AddCoursePage', params: { tableId: this.selectedTableId } }).catch(this.onPushFailed);
              }
            });

          Button($r('app.string.schedule_go_manage'))
            .width('100%')
            .height(56)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(16)
            .margin({ top: 0 })
            .onClick(() => {
              // Android onImport = onGoImport: 切课表管理 + openAddTable(新建流, 非加课流)
              if (this.onGoManage) { this.onGoManage(); }
              this.getUIContext().getRouter().pushUrl({ url: 'pages/imports/AddTablePage' }).catch(this.onPushFailed);
            });
        }
      .width('100%')
      .padding({ left: SleepySpacing.lg, right: SleepySpacing.lg, top: SleepySpacing.lg, bottom: SleepySpacing.lg })
      .borderRadius(SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer)
      .alignItems(HorizontalAlign.Center);
  }

  // ── EmptyState (对应 Kotlin EmptyState) ──────────
  @Builder
  EmptyState() {
    // 对齐 Android EmptyState: 卡距屏幕边 32dp = 外层 Box 16 + 卡自身 horizontal md 16;
    // 该 32dp 已合入调用点 Stack 的 padding, 卡本身不再叠加 margin
    // (ArkUI width('100%') + margin 会使 margin 失效)。(NoCourseState 只有外层 16dp)
    Column({ space: SleepySpacing.sm }) {
          Text($r('app.string.schedule_empty'))
            .fontSize(22)
            .fontWeight(600)
            .fontColor(colors(this.isDark).onSurface);
          Text($r('app.string.schedule_empty_hint'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 0 });

          // 主操作 = 导入第一张课表 (对齐 Android onGoImport: 切到课表管理 + openAddTable)
          Button($r('app.string.schedule_empty_import'))
            .width('100%')
            .height(56)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(16)
            .margin({ top: 0 })
            .onClick(() => {
              if (this.onGoManage) { this.onGoManage(); }
              this.getUIContext().getRouter().pushUrl({ url: 'pages/imports/AddTablePage' }).catch(this.onPushFailed);
            });

          // 次操作 = 手动创建第一张课表 (对齐 Android onCreateNewTable → 新建表并编辑)
          Button($r('app.string.schedule_empty_create_table'))
            .width('100%')
            .height(56)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(16)
            .margin({ top: 0 })
            .onClick(async () => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/EditTablePage', params: { tableId: 0 } }).catch(this.onPushFailed);
            });
        }
      .width('100%')
      .padding({ left: SleepySpacing.lg, right: SleepySpacing.lg, top: SleepySpacing.lg, bottom: SleepySpacing.lg })
      .borderRadius(SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer)
      .alignItems(HorizontalAlign.Center);
  }
}

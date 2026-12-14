/**
 * SchedulePage — 课表主页，完整翻译 ScheduleScreen.kt + ScheduleViewModel.kt
 * 保留所有函数：EmptyState / NoCourseState / TopBar / WeekNavButton /
 * SegmentedSwitcher / Swiper 周切换 / FullWeekView / CardsGridView / CourseDetailSheet
 */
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
import { router, promptAction, window, LengthMetrics } from '@kit.ArkUI';
import { getGridRowScale, setGridRowScale, STORAGE_KEY_GRID_ROW_SCALE } from '../utils/ScheduleDisplayPrefs';
import { sleepyPopupTransition, sleepyThumbSpring } from '../components/SleepyMotion';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';
import { NavDockSpec } from '../components/PillNavigationBar';

// ─── ViewMode enum (对应 Kotlin ViewMode) ────────────────
enum ViewMode { Full = 0, Cards = 1 }

/** 顶栏布局档位 — 对齐 Android ScheduleToolbarLayout 的逐级降级参数 (inset / gap / 侧内距 / 侧缩放) */
interface ToolbarStep { inset: number; gap: number; sideGap: number; sideScale: number }
/** 顶栏布局方案 — 对齐 Android ScheduleToolbarLayout 的 mode + fitScale */
interface ToolbarPlan { grouped: boolean; inset: number; gap: number; sideGap: number; sideScale: number; fit: number }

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
  private currentWeek: number = 1;
  // 手动翻周旗标 — 对齐 Android weekSelectionManual (仅手动翻周置位, 切表清零,
  // recalcWeekDisplay 用它决定是否让位给 targetWeek; 与 manualSelectDone 切表记忆不同源)
  private weekSelectionManual: boolean = false;
  @State @Watch('onSelectedWeekChanged') selectedWeek: number = 1;
  private nodesPerDay: number = 12;
  @State showCourseDetail: boolean = false;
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
  @State menuOpen: boolean = false;
  @State showTablePicker: boolean = false;
  /** 顶栏周标签量测宽度 (完整形态 "第 N 周" 含 14×2 内边距) — 对齐 Android centerWidths Full 的 fullTextWidth */
  @State toolbarLabelWidth: number = 0;
  /** 顶栏周序号量测宽度 (数字含 4×2 内边距) — 对齐 Android numberTextWidth + 8 */
  @State toolbarNumberWidth: number = 0;
  /** 撤回胶囊显示态 — 驱动 if 挂载与 popup 进出场过渡 (对齐 Android AnimatedVisibility 的 targetState) */
  @State toolbarHistoryShown: boolean = false;
  /** 撤回胶囊占位态 — 隐藏动画播完前仍占位, 避免顶栏提前重排 (对齐 Android historyPresent) */
  @State toolbarHistoryPresent: boolean = false;
  private toolbarHistoryReleaseTimer: number = 0;
  /** 顶栏整行宽度 — 对齐 Android ScheduleToolbarLayout constraints.maxWidth */
  @State toolbarWidth: number = 0;
  @State swiperIndex: number = 0;
  private tabsController: TabsController = new TabsController();
  private setPagerIndex(index: number): void {
    this.swiperIndex = index;
    this.tabsController.changeIndex(index);
  }
  /** 分享弹窗是否展开 */
  @State showShareSheet: boolean = false;
  // ── 空白格长按快捷加课 (Android QuickAddCourseState) ──
  @State quickAddActive: boolean = false;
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

  // 标记：是否正在由程序驱动 Swiper（防止双向同步打架）
  private syncingFromState: boolean = false;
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
  private timeoutIds: number[] = [];
  private tableMutationInProgress: boolean = false;
  // ── issue#44 调课映射 — 对齐 Android ScheduleViewModel.state.transfers
  //    (ScheduleViewModel.kt:382 装载 / :403+:698 喂 resolve / :744 刷新)。
  //    取数走 utils/AppPrefs.getHolidayTransfers 按表缓存, 不另设副本真源。
  private transfers: HolidayTransferEntry[] = [];
  // 设置页保存映射后的刷新广播 — Android HolidaySettingsScreen.saveTransfer →
  // viewModel.refreshTransfer() 的鸿蒙同构 (AppStorage 写入即广播, @Watch 触发重拉)。
  @StorageProp(STORAGE_KEY_HOLIDAY_TRANSFERS) @Watch('onTransfersChanged') transfersVersion: number = 0;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @StorageProp('sleepy_nav_dock') navDock: boolean = false;
  @State bottomInset: number = 0;

  aboutToDisappear(): void {
    if (this.unsubscribeTables) { this.unsubscribeTables(); this.unsubscribeTables = null; }
    if (this.unsubscribeCourses) { this.unsubscribeCourses(); this.unsubscribeCourses = null; }
    for (const id of this.timeoutIds) {
      clearTimeout(id);
    }
    this.timeoutIds = [];
    if (this.toolbarHistoryReleaseTimer !== 0) {
      clearTimeout(this.toolbarHistoryReleaseTimer);
      this.toolbarHistoryReleaseTimer = 0;
    }
  }

  async aboutToAppear(): Promise<void> {
    // Previewer 二次 push 页面时 getWindowAvoidArea 可能抛 UI execution context not found,
    // 真机正常; 失败回落 0 (Android 无手势条时 navigationBars inset=0 同语义)。
    try {
      const currentWindow = await window.getLastWindow(getContext(this));
      this.bottomInset = px2vp(currentWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height);
    } catch (e) {
      this.bottomInset = 0;
    }
    this.savedRowScale = getGridRowScale(getContext(this));
    this.toolbarHistoryShown = this.canUndo || this.canRedo;
    this.toolbarHistoryPresent = this.toolbarHistoryShown;
    this.isLoading = true;
    this.isReady = false;
    this.error = '';
    try {
      console.info('[SchedulePage] aboutToAppear: initializing database');
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await AppPrefs.init(getContext(this));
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
          clearCurrentTableId(getContext(this));
          this.selectedTableId = 0;
          this.courses = [];
          return;
        }
        let targetId: number = this.selectedTableId;
        if (!(this.manualSelectDone && targetId !== 0 && tables.find(t => t.id === targetId))) {
          // 持久化选中读回 — 对齐 Android ScheduleViewModel.kt:352-354
          // (!manualSelectDone && prefId 命中现存表 → 用 prefId), 否则回退默认表/首表。
          const prefId = getCurrentTableId(getContext(this));
          const prefHit = prefId !== null ? tables.find(t => t.id === prefId) : undefined;
          targetId = (prefId !== null && prefHit !== undefined) ? prefId
            : (tables.find(t => t.isDefault)?.id ?? tables[0].id);
        }
        if (targetId !== this.selectedTableId) {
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

  /** loadTables — 对应 Kotlin loadTables() */
  async loadTables(): Promise<void> {
    this.tables = await this.repo!.getAllTables();
    if (this.tables.length === 0) {
      // 表全删光 → 清持久化选中 (Android ScheduleViewModel.kt:340 同口径)
      clearCurrentTableId(getContext(this));
      this.selectedTableId = 0;
      this.courses = [];
      return;
    }
    // 没有手动选择时: 持久化选中读回 (Android :352-354), 未命中再回退默认表或第一张表
    if (!(this.manualSelectDone && this.selectedTableId && this.tables.find(t => t.id === this.selectedTableId))) {
      const prefId = getCurrentTableId(getContext(this));
      const prefHit = prefId !== null ? this.tables.find(t => t.id === prefId) : undefined;
      this.selectedTableId = (prefId !== null && prefHit !== undefined) ? prefId
        : (this.tables.find(t => t.isDefault)?.id ?? this.tables[0].id);
    }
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
    this.transfers = getHolidayTransfers(getContext(this), this.selectedTableId);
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
      return;
    }
    const period: PeriodTableEntity | null = await repo.effectivePeriodTable(raw.id);
    // 竞态守卫: await 期间用户切表 → 本次结果作废 (下一次装载链会再刷)
    if (this.selectedTableId !== raw.id) {
      return;
    }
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
    this.transfers = getHolidayTransfers(getContext(this), this.selectedTableId);
    const table: TimeTableEntity | undefined = this.tables.find((t: TimeTableEntity): boolean => t.id === this.selectedTableId);
    if (table !== undefined) {
      this.recalcWeekDisplay(table);
    }
  }

  private onTransfersChanged(): void {
    this.refreshTransfer();
  }

  /** observeCourses — 注册课程观察 */
  private observeCourses(tableId: number): void {
    if (this.observedTableId === tableId && this.unsubscribeCourses) return;
    if (this.unsubscribeCourses) { this.unsubscribeCourses(); this.unsubscribeCourses = null; }
    this.observedTableId = tableId;
    // 换表即重水合 — Android observeCourses combine(observeEffectivePeriodTable) 同口径
    this.refreshEffectiveTable();
    this.unsubscribeCourses = this.repo!.observeCourses(tableId, (courses: CourseEntity[]) => {
      this.courses = courses;
      // 课程流每次发射都重取绑定作息表 (对齐 combine 流: 作息表改动 → 立即按新作息解释)
      this.refreshEffectiveTable();
      const table = this.tables.find(t => t.id === tableId);
      if (table) {
        this.recalcWeekDisplay(table);
        this.nodesPerDay = this.displayTable()?.nodesPerDay ?? table.nodesPerDay;
        const maxWk = this.displayMaxWeek();
        this.setPagerIndex(Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1)));
      }
    });
  }

  /** selectTable — 对应 Kotlin selectTable(id) */
  async selectTable(id: number): Promise<void> {
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      await this.repo.setDefault(id);
      this.manualSelectDone = true;
      // 切表清零手动翻周旗标 — 对齐 Android ScheduleViewModel.kt:369 (changed → false)
      this.weekSelectionManual = false;
      this.selectedTableId = id;
      // 持久化选中 — 对齐 Android ScheduleViewModel.selectTable (AppPrefs.setCurrentTableId)
      setCurrentTableId(getContext(this), id);
      this.error = '';
      // 切表换映射 — 对齐 Android ScheduleViewModel.kt:403 (activeTableId 变更 → transfers 重拉)
      this.refreshTransfer();
      this.observeCourses(id);
      this.showTablePicker = false;
    } catch (e) {
      this.error = e instanceof Error ? e.message : String(e);
      console.error('[SchedulePage] error:', this.error);
    }
  }

  /** createEmptyTable — 对应 Kotlin createEmptyTable(commitSelection) */
  async createEmptyTable(commitSelection: boolean = true): Promise<number> {
    try {
      const existingNames = this.tables.map(t => t.name);
    let index = this.tables.length + 1;
    let name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
    while (existingNames.includes(name)) {
      index++;
      name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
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
    setCurrentTableId(getContext(this), id);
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
      this.error = e instanceof Error ? e.message : String(e);
      console.error('[SchedulePage] error:', this.error);
      throw new Error(this.error);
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
      this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_no_start_date'));
      return;
    }
    this.changeWeek(DateUtils.currentWeek(table.startDate));
    // 同步 Swiper
    const maxWk = this.displayMaxWeek();
    this.syncingFromState = true;
    this.setPagerIndex(Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1)));
    const tid1 = setTimeout(() => { this.syncingFromState = false; }, 100);
    this.timeoutIds.push(tid1);
  }

  /** 手动加课 — 对应 Kotlin onManualAdd */
  async manualAddCourse(): Promise<void> {
    if (!this.repo || !this.isReady) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_table_loading_state')) });
      return;
    }
    try {
      // Android MainActivity Tab.Schedule: onManualAdd = navigator.openAddCourse() → AddCourseScreen(当前表),
      // 不经 ImportSheet/AddTableScreen 中转 (加课导入流只属于课表管理 openAddCourseEntry)。
      router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: this.selectedTableId } });
    } catch (e) {
      console.error('[SchedulePage] manualAddCourse failed', e);
      promptAction.showToast({ message: e instanceof Error ? e.message : String(e) });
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
  @State showOccurrenceEditor: boolean = false;
  @State occurrenceEditorStartInEdit: boolean = false;
  @State occurrenceEditorStartDeleteConfirm: boolean = false;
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
    const date: string = DateUtils.fullDate(
      DateUtils.dateOfWeek(table.startDate, this.detailWeek, row.day));
    // 调课映射取原单次 — 对齐 Android ScheduleViewModel.kt:744 (resolve 带 transfers;
    // 放假日该课已被移走 → resolve 返回 null, 不弹编辑层)
    this.showCourseDetail = false;
    this.occurrenceCourse = CourseOccurrences.resolve(row, date, this.transfers);
    if (this.occurrenceCourse === null) {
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
      this.syncingFromState = true;
      this.setPagerIndex(newWeek - 1);
      const tid: number = setTimeout((): void => { this.syncingFromState = false; }, 100);
      this.timeoutIds.push(tid);
    }
  }

  /** 周标签点击 — 对齐 Android TopBar center onClick: 本周开菜单, 非本周回本周 */
  private onWeekLabelTap(): void {
    this.showTablePicker = false;
    if (this.selectedWeek === this.actualWeek()) {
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
    const ok = await this.undoLastChange();
    if (!ok) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.schedule_undo_none')) });
    }
  }

  /** 撤回胶囊右半点击 — 对齐 Android ScheduleScreen onRedo */
  private async handleRedoTap(): Promise<void> {
    const ok = await this.redoLastUndo();
    if (!ok) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.schedule_redo_none')) });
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
    const base: CourseEntity[] = this.courses.filter(c => c.inWeek(week))
      .map(c => {
        // Android currentWeekCourses 用 effectiveRenderTimeJson (净化后) 归一化
        const tj = this.renderTimeJson();
        return tj ? c.normalizeNode(tj) : c;
      });
    // issue#44 调休改写 + issue#145 补班日屏蔽 (Android ScheduleScreen renderCourses 口径):
    // 本周各天日期命中调休映射则该列改按映射目标星期渲染; 补班日列原本属于它的课屏蔽,
    // 渲染期替身, 不写库; 未映射日期原样。
    const start: string = this.currentTable()?.startDate ?? '';
    if (start === '' || this.transfers.length === 0) {
      return base;
    }
    const daySwap: Map<number, number> = new Map<number, number>();
    for (let d = 1; d <= 7; d++) {
      const date: Date = DateUtils.dateOfWeek(start, week, d);
      const natural: number = date.getDay() === 0 ? 7 : date.getDay();
      const display: number = HolidayTransferOps.effectiveDayOfWeek(DateUtils.fullDate(date), this.transfers);
      if (display !== natural) {
        daySwap.set(natural, display);
      }
    }
    return HolidayTransferOps.applyDaySwap(base, daySwap);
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

  /** 拖拽落点落库 — 镜像 Android FloatOccurrenceHandler.move 口径 */
  private async commitDragMove(course: CourseEntity, day: number, node: number, step: number,
    onDone: (saved: boolean) => void): Promise<void> {
    // kt ScheduleScreen.kt:200 — runFloatOccurrence 用 effectiveCurrentTable (水合表)
    const table: TimeTableEntity | undefined = this.displayTable();
    const repo: ScheduleRepository | null = this.repo;
    if (table === undefined || repo === null) {
      onDone(false);
      return;
    }
    // 调课映射读取 + resolve 守卫 — 对齐 Android FloatOccurrenceHandler.move (:56, :59-61):
    // 拖拽格当天被调休移走 → 无本次可移动, 不写库直接失败收层。
    const transfers: HolidayTransferEntry[] = getHolidayTransfers(getContext(this), table.id);
    let original: CourseEntity | null = null;
    for (const c of this.courses) {
      if (c.id === course.id) {
        original = c;
        break;
      }
    }
    const displayDate: string = DateUtils.fullDate(
      DateUtils.dateOfWeek(table.startDate, this.selectedWeek, course.day));
    const occurrence: CourseOccurrence | null =
      CourseOccurrences.resolve(original ?? course, displayDate, transfers);
    if (occurrence === null) {
      onDone(false);
      return;
    }
    // 原位松手: 不写库直接收层 (层内已判, 双保险)
    if (course.day === day && course.startNode === node && course.step === step) {
      onDone(true);
      return;
    }
    // 目标节次与连上范围必须在作息里 (越末节投影层已拦, 这里兜底)
    let startT: string = '';
    let endT: string = '';
    let targetFound: boolean = false;
    const rows: TimeSlotRow[] = TimeTableUtils.parseTimeSlotRows(table.timeJson);
    for (let i = 0; i < rows.length; i++) {
      const r: TimeSlotRow = rows[i];
      if (r.node === node) {
        targetFound = true;
        startT = r.start;
        endT = r.end;
      }
    }
    if (!targetFound) {
      onDone(false);
      return;
    }
    for (let n = node; n < node + step; n++) {
      let ok = false;
      for (let i = 0; i < rows.length; i++) {
        if (rows[i].node === n) {
          ok = true;
          break;
        }
      }
      if (!ok) {
        onDone(false);
        return;
      }
    }
    // Android move 口径: custom = ownTime || isIrregularTime; custom 课落到目标槽起止时间
    const custom: boolean = course.ownTime || course.isIrregularTime;
    const edited: CourseEntity = new CourseEntity();
    edited.id = course.id;
    edited.groupId = course.groupId;
    edited.tableId = course.tableId;
    edited.courseName = course.courseName;
    edited.teacher = course.teacher;
    edited.room = course.room;
    edited.note = course.note;
    edited.alias = course.alias;
    edited.day = day;
    edited.startNode = node;
    edited.step = step;
    edited.startWeek = course.startWeek;
    edited.endWeek = course.endWeek;
    edited.type = course.type;
    edited.color = course.color;
    edited.colorMode = course.colorMode;
    edited.ownTime = custom;
    edited.isIrregularNode = course.isIrregularNode;
    edited.isIrregularTime = custom;
    edited.startTime = custom ? startT : '';
    edited.endTime = custom ? endT : '';
    edited.credit = course.credit;
    edited.level = course.level;
    edited.fixedDate = course.fixedDate;
    try {
      await repo.updateCourse(edited);
      onDone(true);
    } catch (e) {
      console.error('[SchedulePage] commitDragMove failed', e);
      onDone(false);
    }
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
        DateUtils.fullDate(DateUtils.dateOfWeek(table.startDate, this.selectedWeek, day)),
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
            router.pushUrl({ url: 'pages/AddCoursePage', params: { editingCourseId: course.id, tableId: course.tableId } });
          },
        });
      }

      // ── ShareScheduleSheet (overlay) ──
        if (this.showShareSheet) {
          ShareScheduleSheet({
            table: this.currentTable() ?? null,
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
      if (this.error) {
        Text(this.error).fontSize(13).fontColor(colors(this.isDark).error).padding(16);
      }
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
              getContext(this).resourceManager.getStringSync($r('app.string.settings_start_view_full')),
              getContext(this).resourceManager.getStringSync($r('app.string.view_cards'))
            ],
            selectedIndex: this.viewMode as number,
            isDark: this.isDark,
            // kt ScheduleScreen.kt:343 compactGlass = liquidGlassControlsEnabled() → occupiedHeight 32
            occupiedHeight: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 32 : 0,
            onSelect: (index: number) => { this.viewMode = index as ViewMode; }
          })
          .width('100%')
          // kt:346 padding h16 + v(compactGlass?4:8)
          .padding({
            left: 16, right: 16,
            top: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 4 : 8,
            bottom: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 4 : 8
          });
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
            onDone: (saved: boolean) => void): void => {
            this.commitDragMove(course, day, node, step, onDone);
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
                // kt ScheduleScreen.kt:408 — FullWeekView timeJson = effectiveCurrentTable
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
                slots: TimeTableUtils.parseTimeSlotRows(this.displayTable()?.timeJson ?? ''),
                visibleDays: this.getVisibleDays(),
                showDate: this.showDate,
                startDate: this.currentTable()?.startDate ?? '',
                currentWeek: pageIndex + 1,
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
                   router.pushUrl({
                     url: 'pages/AddCoursePage',
                     params: {
                       tableId: this.quickAddTableId,
                       initialSlotTableId: this.quickAddTableId,
                       quickAddDay: day,
                       quickAddNode: startNode,
                       quickAddStep: step,
                       quickAddWeek: this.quickAddWeek
                     }
                   });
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
        .onChange((index: number) => {
          if (!this.syncingFromState) {
            this.swiperIndex = index;
            this.selectedWeek = index + 1;
          }
        })
        .layoutWeight(1)
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ bottom: this.scheduleBottomInset() });
  }

  // ── 顶栏 — 对齐 Android ScheduleScreen.TopBar + ScheduleToolbarLayout ──
  //    start 槽: 切换课表 → [撤回/取消撤回胶囊] → [保留缩放]; center 槽: 上一周 · 周标签 · 下一周;
  //    end 槽: 添加课程 → 分享课表。三槽同一行; 形态/边距/侧缩放由 toolbarPlan() 逐级降级, 整行按 plan.fit 统一缩放 (不挤压文字)。
  @Builder
  TopBar() {
    this.TopBarLayout(this.toolbarPlan());
  }

  /** 顶栏布局 — 三槽定位与缩放全部取自 plan (由 toolbarPlan() 逐级降级给出) */
  @Builder
  TopBarLayout(plan: ToolbarPlan) {
    Stack() {
      // 隐藏量测节点 — 对齐 Android 量测 fullTextWidth / numberTextWidth; Visibility.Hidden 仍参与布局且不绘制
      Row() {
        Text(getContext(this).resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
          .fontSize(14)
          .fontWeight(600)
          .maxLines(1)
          .padding({ left: 14, right: 14 })
          .onAreaChange((oldArea: Area, newArea: Area) => {
            this.toolbarLabelWidth = newArea.width as number;
          });
        Text(this.selectedWeek.toString())
          .fontSize(14)
          .fontWeight(600)
          .maxLines(1)
          .padding({ left: 4, right: 4 })
          .onAreaChange((oldArea: Area, newArea: Area) => {
            this.toolbarNumberWidth = newArea.width as number;
          });
      }
      .position({ x: 0, y: 0 })
      .visibility(Visibility.Hidden);

      Row() {
        this.TopBarStartSlot(plan);
      }
      .position({ x: plan.inset, y: 6 })
      .scale({ x: plan.fit, y: plan.fit, centerX: 0, centerY: 0 });

      Row() {
        this.TopBarCenterSlot(plan.grouped);
      }
      .position({ x: (this.toolbarWidth - this.toolbarCenterWidth(plan.grouped) * plan.fit) / 2, y: 6 })
      .scale({ x: plan.fit, y: plan.fit, centerX: 0, centerY: 0 });

      Row() {
        this.TopBarEndSlot(plan);
      }
      .position({ x: this.toolbarWidth - plan.inset - this.toolbarEndWidth(plan.sideGap, plan.sideScale) * plan.fit, y: 6 })
      .scale({ x: plan.fit, y: plan.fit, centerX: 0, centerY: 0 });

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
    .height(this.toolbarTouchSize(plan.fit) + 12)
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.toolbarWidth = newArea.width as number;
    });
  }

  /** 顶栏 start 槽 — 对齐 Android TopBar start: 切换课表 → 撤回胶囊(toolbarHistoryShown 驱动, popup 过渡) → 保留缩放; 间距与缩放取自 plan */
  @Builder
  TopBarStartSlot(plan: ToolbarPlan) {
    Row() {
      this.TopBarSwitchTableButton(plan.sideScale);
      if (this.toolbarHistoryShown) {
        this.UndoRedoCapsule(plan);
      }
      if (this.scaleUncommitted()) {
        this.ScaleKeepButton(plan);
      }
    }
  }

  /** 顶栏 center 槽 — 对齐 Android TopBar center: Full = 上一周 · 周标签 · 下一周; Grouped = 单胶囊紧凑组 (序号居中, 箭头与序号间竖线分隔) */
  @Builder
  TopBarCenterSlot(grouped: boolean) {
    Row() {
      if (grouped) {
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
        .accessibilityText(getContext(this).resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
        .onClick(() => {
          this.onWeekLabelTap();
        });
      } else {
        Row() {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
            .fontSize(14)
            .fontWeight(600)
            .maxLines(1)
            .fontColor(this.selectedWeek === this.actualWeek() ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).primary);
        }
        .padding({ left: 14, right: 14, top: 4, bottom: 4 })
        // ScheduleScreen.kt:791-792 — clip(SleepyTheme.shapes.medium)=12dp (Theme.kt:343), 非 14
        .borderRadius(SleepyShapes.medium)
        .backgroundColor(this.selectedWeek === this.actualWeek() ? colors(this.isDark).primaryContainer : colors(this.isDark).primaryContainer + '99')
        .accessibilityText(getContext(this).resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.selectedWeek))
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
        .backgroundColor('#00000099')
        .onClick(() => { this.menuOpen = false; });

      Column() {
        Text($r('app.string.schedule_jump_week'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 20, left: 20, right: 20, bottom: 12 });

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
                .backgroundColor(w === this.selectedWeek ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHigh)
                .onClick(() => {
                  this.changeWeek(w);
                  this.syncingFromState = true;
                  this.setPagerIndex(w - 1);
                  const tid2 = setTimeout(() => { this.syncingFromState = false; }, 100);
                  this.timeoutIds.push(tid2);
                  this.menuOpen = false;
                });
            }, (w: number) => w.toString());
          }
          .width('100%')
          .padding({ left: 12, right: 12 });
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: 400 })
        .scrollBar(BarState.Off);

        Row() {
          Text($r('app.string.cancel'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).primary)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .onClick(() => { this.menuOpen = false; });
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 8, right: 8, top: 4, bottom: 8 });
      }
      .width(320)
      .constraintSize({ maxWidth: '84%' })
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surface)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%')
    .height('100%')
    .zIndex(200);
  }

  /** 紧凑周导航胶囊 — 对齐 Android center Grouped: 左箭头 · 竖线 · 序号 · 竖线 · 右箭头 (高 32 圆角胶囊, surfaceContainerHigh) */
  @Builder
  GroupedWeekCapsule() {
    Row() {
      this.GroupedWeekArrow($r('app.media.ic_chevron_left'), (): void => {
        this.stepWeek(-1);
      });
      this.WeekGroupDivider();
      this.WeekLabelBox(true);
      this.WeekGroupDivider();
      this.GroupedWeekArrow($r('app.media.ic_chevron_right'), (): void => {
        this.stepWeek(1);
      });
    }
    .height(32)
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh);
  }

  /** 紧凑胶囊箭头 — 对齐 Android GroupedWeekArrow: 32 热区, 20 图标, onSurfaceVariant */
  @Builder
  GroupedWeekArrow(icon: Resource, onTap: () => void) {
    Row() {
      Image(icon)
        .width(20)
        .height(20)
        .fillColor(colors(this.isDark).onSurfaceVariant);
    }
    .width(32)
    .height(32)
    .justifyContent(FlexAlign.Center)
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
  TopBarSwitchTableButton(scale: number) {
    Row() {
      Row() {
        Image($r('app.media.ic_calendar_month'))
          .width(20 * scale)
          .height(20 * scale)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(this.toolbarActionWidth(scale))
      .height(this.toolbarActionWidth(scale))
      .borderRadius(this.toolbarActionWidth(scale) / 2)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center)
    }
    .width(this.toolbarTouchSize(scale))
    .height(this.toolbarTouchSize(scale))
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
        .backgroundColor('#00000099')
        .onClick(() => { this.showTablePicker = false; });

      Column() {
        Text($r('app.string.schedule_switch_table'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 20, left: 20, right: 20, bottom: 12 });

        Scroll() {
          Column({ space: 4 }) {
            ForEach(this.tables, (table: TimeTableEntity) => {
              Row() {
                Text(table.name)
                  .layoutWeight(1)
                  .maxLines(2)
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
              .borderRadius(8)
              .backgroundColor(table.id === this.selectedTableId ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
              .onClick(() => {
                this.selectTable(table.id);
                this.showTablePicker = false;
              });
            }, (table: TimeTableEntity) => `${table.id}`);
          }
          .width('100%');
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: 360 })
        .scrollBar(BarState.Off)
        .padding({ left: 20, right: 20, bottom: 20 });
      }
      .width(320)
      .constraintSize({ maxWidth: '84%' })
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surface)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%')
    .height('100%')
    .zIndex(200);
  }

  /** 顶栏 end 槽 — 对齐 Android TopBar end: 添加课程(Add) → 分享课表(IosShare), 间距 = plan 侧内距 × 侧缩放 */
  @Builder
  TopBarEndSlot(plan: ToolbarPlan) {
    Row() {
      this.ToolbarIconButton($r('app.media.ic_add'), $r('app.string.schedule_add_course'), plan.sideScale, (): void => {
        this.manualAddCourse();
      });
      Row() {
        this.ToolbarIconButton($r('app.media.ic_ios_share'), $r('app.string.schedule_share_table'), plan.sideScale, (): void => {
          this.showShareSheet = true;
        });
      }
      .margin({ left: plan.sideGap * plan.sideScale });
    }
  }

  /** 顶栏圆形动作钮 — 对齐 Android WeekNavButton(scale): 32×s 圆底 surfaceContainerHigh + 20×s 图标 onSurfaceVariant */
  @Builder
  ToolbarIconButton(icon: Resource, label: Resource, scale: number, onTap: () => void) {
    Row() {
      Row() {
        Image(icon)
          .width(20 * scale)
          .height(20 * scale)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(32 * scale)
      .height(32 * scale)
      .borderRadius(16 * scale)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center)
    }
    .width(this.toolbarTouchSize(scale))
    .height(this.toolbarTouchSize(scale))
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

  private scheduleBottomInset(): number {
    if (!this.navDock) return this.bottomInset;
    return NavDockSpec.capsuleHeight + NavDockSpec.bottomFloat + this.bottomInset;
  }

  /** 保留缩放 — 对齐 Android onScaleCommit: 落盘会话行高并清除未确认状态 */
  private commitRowScale(): void {
    setGridRowScale(getContext(this), this.rowScalePref);
    this.savedRowScale = this.rowScalePref;
  }

  /** 顶栏 start 槽宽 — 对齐 Android startWidths 的实际展开: 切换钮 32s + [间距 + 撤回胶囊 64s+1] + [间距 + 保留缩放 32s] (占位取 toolbarHistoryPresent) */
  private toolbarStartWidth(sideGap: number, sideScale: number): number {
    const actionSize: number = this.toolbarTouchSize(1);
    const historyWidth: number = this.toolbarHistoryPresent ? sideGap * sideScale + actionSize * 2 * sideScale + 1 : 0;
    const scaleWidth: number = this.scaleUncommitted() ? sideGap * sideScale + actionSize * sideScale : 0;
    return actionSize * sideScale + historyWidth + scaleWidth;
  }

  /** 顶栏 end 槽宽 — 对齐 Android endWidths: 添加钮 32s + 间距 + 分享钮 32s */
  private toolbarEndWidth(sideGap: number, sideScale: number): number {
    return this.toolbarTouchSize(sideScale) * 2 + sideGap * sideScale;
  }

  /** 顶栏中央宽 — Full: 2×箭头 + 2×8 间距 + 周标签(量测); Grouped: 2×箭头 + 2×竖线 + 序号胶囊(量测) */
  private toolbarCenterWidth(grouped: boolean): number {
    if (grouped) {
      return 2 * this.toolbarTouchSize(1) + 2 * 1 + this.toolbarGroupedLabelWidth();
    }
    return 2 * this.toolbarTouchSize(1) + 2 * 8 + this.toolbarLabelWidth;
  }

  /** 紧凑序号胶囊标签宽 — 对齐 Android groupedLabelWidth = max(32, numberTextWidth + 8) */
  private toolbarGroupedLabelWidth(): number {
    return Math.max(32, this.toolbarNumberWidth + 8);
  }

  /** 档位是否能以完整形态放下 — 对齐 Android fits(Full): centerWidth + 2 <= width - 2*(inset + gap + 较大侧宽) */
  private toolbarFullFits(width: number, step: ToolbarStep): boolean {
    const sideWidth: number = Math.max(this.toolbarStartWidth(step.sideGap, step.sideScale), this.toolbarEndWidth(step.sideGap, step.sideScale));
    const available: number = width - 2 * (step.inset + step.gap + sideWidth);
    return this.toolbarCenterWidth(false) + 2 <= available;
  }

  /**
   * 顶栏方案 — 对齐 Android ScheduleToolbarLayout 的逐级降级:
   * 1) Full 原边距 (inset 12, gap 8, 侧内距 8, 侧缩放 1);
   * 2) 边距 8→4→0 (侧内距 4→0), 仍放不下再 sideScale 0.95→2/3 (侧内距 0);
   * 3) 全部失败则 Grouped 紧凑胶囊 (沿用最末档位)。
   * 最后 fit = min(1, (width - 2*inset) / (center + 2*较大侧宽 + 2*gap + 2)) 统一缩放, 不挤压文字。
   */
  private toolbarPlan(): ToolbarPlan {
    const width: number = this.toolbarWidth;
    if (width <= 0) {
      return { grouped: false, inset: 12, gap: 8, sideGap: 8, sideScale: 1, fit: 1 };
    }
    const steps: ToolbarStep[] = [
      { inset: 12, gap: 8, sideGap: 8, sideScale: 1 },
      { inset: 8, gap: 4, sideGap: 4, sideScale: 1 },
      { inset: 4, gap: 0, sideGap: 0, sideScale: 1 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 1 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 0.95 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 0.9 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 0.85 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 0.8 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 0.75 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 0.7 },
      { inset: 0, gap: 0, sideGap: 0, sideScale: 2 / 3 },
    ];
    let grouped: boolean = true;
    let chosen: ToolbarStep = steps[steps.length - 1];
    for (let i: number = 0; i < steps.length; i++) {
      if (this.toolbarFullFits(width, steps[i])) {
        chosen = steps[i];
        grouped = false;
        break;
      }
    }
    const sideWidth: number = Math.max(
      this.toolbarStartWidth(chosen.sideGap, chosen.sideScale),
      this.toolbarEndWidth(chosen.sideGap, chosen.sideScale),
    );
    const required: number = this.toolbarCenterWidth(grouped) + 2 * sideWidth + 2 * chosen.gap + 2;
    const fit: number = Math.min(1, Math.max(0, width - 2 * chosen.inset) / required);
    return { grouped: grouped, inset: chosen.inset, gap: chosen.gap, sideGap: chosen.sideGap, sideScale: chosen.sideScale, fit: fit };
  }

  // ── UndoRedoCapsule — 对齐 Android ScheduleScreen.UndoRedoCapsule:
  //    体育场形状一体胶囊(高 32×s), 撤回左半 · 取消撤回右半, 中缝淡竖线(高 14×s, 不透明度 0.6); 两半同现同隐
  //    (由 toolbarHistoryShown 驱动挂载, 进出场 popup 过渡), 无可撤回/可取消的一侧图标透明度 0.38 且不响应点击。
  //    图标: 撤回 ic_undo (Icons.AutoMirrored.Outlined.Undo) / 取消撤回 ic_redo (Icons.AutoMirrored.Outlined.Redo)。
  @Builder
  UndoRedoCapsule(plan: ToolbarPlan) {
    Row() {
      Row() {
        Image($r('app.media.ic_undo'))
          .width(20 * plan.sideScale)
          .height(20 * plan.sideScale)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .opacity(this.canUndo ? 1 : 0.38);
      }
      .width(32 * plan.sideScale)
      .height(32 * plan.sideScale)
      .justifyContent(FlexAlign.Center)
      .accessibilityText($r('app.string.schedule_undo'))
      .onClick(() => {
        if (this.canUndo) {
          this.handleUndoTap();
        }
      });

      Row()
        .width(1)
        .height(14 * plan.sideScale)
        .backgroundColor(colors(this.isDark).onSurfaceVariant)
        .opacity(0.6);

      Row() {
        Image($r('app.media.ic_redo'))
          .width(20 * plan.sideScale)
          .height(20 * plan.sideScale)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .opacity(this.canRedo ? 1 : 0.38);
      }
      .width(32 * plan.sideScale)
      .height(32 * plan.sideScale)
      .justifyContent(FlexAlign.Center)
      .accessibilityText($r('app.string.schedule_redo'))
      .onClick(() => {
        if (this.canRedo) {
          this.handleRedoTap();
        }
      });
    }
    .height(32 * plan.sideScale)
    .borderRadius(16 * plan.sideScale)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .margin({ left: plan.sideGap * plan.sideScale })
    .transition(sleepyPopupTransition());
  }

  /** 保留缩放按钮 — 对齐 Android WeekNavButton(Icons.Outlined.Check, schedule_scale_keep), 间距 = plan 侧内距 × 侧缩放 */
  @Builder
  ScaleKeepButton(plan: ToolbarPlan) {
    if (this.scaleUncommitted()) {
      Row() {
        this.ToolbarIconButton($r('app.media.ic_check'), $r('app.string.schedule_scale_keep'), plan.sideScale, (): void => {
          this.commitRowScale();
        });
      }
      .margin({ left: plan.sideGap * plan.sideScale });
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
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center);
    }
    .width(this.toolbarTouchSize(1))
    .height(this.toolbarTouchSize(1))
    .justifyContent(FlexAlign.Center)
    .margin({ right: 8 })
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
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center);
    }
    .width(this.toolbarTouchSize(1))
    .height(this.toolbarTouchSize(1))
    .justifyContent(FlexAlign.Center)
    .margin({ left: 8 })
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
    Column({ space: 12 }) {
      Text($r('app.string.pg_table_load_failed')).fontSize(18).fontWeight(FontWeight.Bold);
      Text(this.error !== '' ? this.error : $r('app.string.pg_retry_or_log'))
        .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
        .textAlign(TextAlign.Center);
      Button($r('app.string.pg_retry'))
        .onClick(() => { this.aboutToAppear(); });
    }
    .width('100%').height('100%').padding(24)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(colors(this.isDark).background);
  }

  // ── NoCourseState (对应 Kotlin NoCourseState) ────
  @Builder
  NoCourseState() {
    Column({ space: SleepySpacing.sm }) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.schedule_empty_name').id, this.currentTable()?.name ?? ''))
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
                router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: this.selectedTableId } });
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
              router.pushUrl({ url: 'pages/imports/AddTablePage' });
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
              router.pushUrl({ url: 'pages/imports/AddTablePage' });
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
              router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: 0 } });
            });
        }
      .width('100%')
      .padding({ left: SleepySpacing.lg, right: SleepySpacing.lg, top: SleepySpacing.lg, bottom: SleepySpacing.lg })
      .borderRadius(SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer)
      .alignItems(HorizontalAlign.Center);
  }
}

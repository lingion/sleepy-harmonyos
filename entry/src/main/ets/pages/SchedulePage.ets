/**
 * SchedulePage — 课表主页，完整翻译 ScheduleScreen.kt + ScheduleViewModel.kt
 * 保留所有函数：EmptyState / NoCourseState / TopBar / WeekNavButton /
 * SegmentedSwitcher / Swiper 周切换 / FullWeekView / CardsGridView / CourseDetailSheet
 */
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseOccurrences, CourseOccurrence } from '../model/CourseOccurrence';
import { DateUtils, SemesterStatus } from '../utils/DateUtils';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { AppPrefs, START_VIEW_CARDS, START_VIEW_FULL, STORAGE_KEY_SHOW_VIEW_SWITCHER, STORAGE_KEY_HOLIDAY_TRANSFERS, readPrefWithoutContext, KEY_NEAREST_BUSY_DAY, getHolidayTransfers, getCurrentTableId, setCurrentTableId, clearCurrentTableId } from '../utils/AppPrefs';
import { WeekDisplayResolver, WeekDisplayContext, HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { FullWeekView, CardsGridView } from '../components/CourseTableView';
import { CourseDetailSheet } from '../components/CourseDetailSheet';
import { OccurrenceEditorSheet } from '../components/OccurrenceEditorSheet';
import { ShareScheduleSheet } from '../components/ShareScheduleSheet';
import { ScheduleGridGestureLayer } from '../components/FloatDragLayer';
import { floatPageEasing } from '../components/EdgePeek';
import { QuickAddSheet } from '../components/QuickAddSheet';
import { SegmentedSwitcher } from '../components/NavigationComponents';
import { STORAGE_KEY_UNDO_CAN_UNDO, STORAGE_KEY_UNDO_CAN_REDO } from '../model/UndoManager';
import { router, promptAction } from '@kit.ArkUI';

// ─── ViewMode enum (对应 Kotlin ViewMode) ────────────────
enum ViewMode { Full = 0, Cards = 1 }

@Component
export struct SchedulePage {
  // ── State (对应 Kotlin ScheduleState) ──
  @State tables: TimeTableEntity[] = [];
  @State selectedTableId: number = 0;
  @State courses: CourseEntity[] = [];
  private currentWeek: number = 1;
  // 手动翻周旗标 — 对齐 Android weekSelectionManual (仅手动翻周置位, 切表清零,
  // recalcWeekDisplay 用它决定是否让位给 targetWeek; 与 manualSelectDone 切表记忆不同源)
  private weekSelectionManual: boolean = false;
  @State selectedWeek: number = 1;
  private nodesPerDay: number = 12;
  @State showCourseDetail: boolean = false;
  @State detailCourse: CourseEntity | null = null;
  @State error: string = '';
  @State isLoading: boolean = true;
  @State isReady: boolean = false;
  // ── UI State ──
  @State viewMode: ViewMode = ViewMode.Full;
  /** 课表顶部视图切换器是否显示 — 对齐 Android ScheduleScreen.showViewSwitcher */
  @StorageProp(STORAGE_KEY_SHOW_VIEW_SWITCHER) showViewSwitcher: boolean = true;
  // ── 撤回/取消撤回 — 对齐 Android ScheduleScreen 读 UndoManager.hasSnapshot/hasRedoSnapshot
  //    (Compose mutableStateOf 自动订阅); 鸿蒙端订阅 UndoManager 广播的 AppStorage 键。
  @StorageProp(STORAGE_KEY_UNDO_CAN_UNDO) canUndo: boolean = false;
  @StorageProp(STORAGE_KEY_UNDO_CAN_REDO) canRedo: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  @State menuOpen: boolean = false;
  @State showTablePicker: boolean = false;
  @State swiperIndex: number = 0;
  /** 分享弹窗是否展开 */
  @State showShareSheet: boolean = false;
  // ── 空白格长按快捷加课 (任务1) ──
  @State showQuickAdd: boolean = false;
  @State quickAddDay: number = 1;
  @State quickAddNode: number = 1;
  // 标记：是否正在由程序驱动 Swiper（防止双向同步打架）
  private syncingFromState: boolean = false;
  private manualSelectDone: boolean = false;
  // ── 导航回调 (对应 Kotlin onGoImport → currentTab = Tab.Manage) ──
  onGoManage?: () => void;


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

  aboutToDisappear(): void {
    if (this.unsubscribeTables) { this.unsubscribeTables(); this.unsubscribeTables = null; }
    if (this.unsubscribeCourses) { this.unsubscribeCourses(); this.unsubscribeCourses = null; }
    for (const id of this.timeoutIds) {
      clearTimeout(id);
    }
    this.timeoutIds = [];
  }

  async aboutToAppear(): Promise<void> {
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
    const table = this.tables.find(t => t.id === this.selectedTableId);
    if (table) {
      this.recalcWeekDisplay(table);
      this.nodesPerDay = table.nodesPerDay;
      // 同步 Swiper 到当前周
      const maxWk = this.displayMaxWeek;
      this.swiperIndex = Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1));
    }
  }

  // 最近忙碌日周显示解析 — 对齐 Android ScheduleViewModel.recalculateWeekDisplay (:688-705):
  // currentWeek 锚 = context.actualWeek; 未手动翻周时 selectedWeek = context.targetWeek
  // (今天没课则跳到最近有课的一天所在周), 手动翻过周保持用户所选。
  // transfers 传入调休映射 (Android :698/:403 同源 this.repo.getHolidayTransfers)。
  private recalcWeekDisplay(table: TimeTableEntity): void {
    const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
    const context: WeekDisplayContext = WeekDisplayResolver.resolve(
      table.startDate, table.maxWeek, new Date(), this.courses, table.timeJson, enabled,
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
    this.unsubscribeCourses = this.repo!.observeCourses(tableId, (courses: CourseEntity[]) => {
      this.courses = courses;
      const table = this.tables.find(t => t.id === tableId);
      if (table) {
        this.recalcWeekDisplay(table);
        this.nodesPerDay = table.nodesPerDay;
        const maxWk = this.displayMaxWeek;
        this.swiperIndex = Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1));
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
    let name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num', index));
    while (existingNames.includes(name)) {
      index++;
      name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num', index));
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
    const clamped = Math.max(1, Math.min(week, this.displayMaxWeek));
    this.selectedWeek = clamped;
    this.weekSelectionManual = true;
    this.swiperIndex = clamped - 1;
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
    const maxWk = this.displayMaxWeek;
    this.syncingFromState = true;
    this.swiperIndex = Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1));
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
      if (!this.selectedTableId) {
        const newId = await this.createEmptyTable();
        router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: newId } });
        return;
      }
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

  /** 「改这一次」入口 — 从点课弹层进入, resolve 库中原行 */
  openOccurrenceEditor(): void {
    const projected: CourseEntity | null = this.detailCourse;
    const table: TimeTableEntity | undefined = this.currentTable;
    if (projected === null || table === undefined) {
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
      return;
    }
    this.showOccurrenceEditor = true;
  }

  dismissOccurrenceEditor(): void {
    this.showOccurrenceEditor = false;
    this.occurrenceCourse = null;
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
  get currentTable(): TimeTableEntity | undefined {
    return this.tables.find(t => t.id === this.selectedTableId);
  }

  get hasTable(): boolean {
    return this.tables.length > 0;
  }

  get hasCourses(): boolean {
    return this.courses.length > 0;
  }

  get maxWeek(): number {
    return this.currentTable?.maxWeek ?? 20;
  }

  /**
   * issue#44 displayMaxWeek — 对齐 Android ScheduleViewModel.kt:70-75:
   * table.maxWeek 与「sourceDate 在学期内的映射 targetDate 所在周」取最大,
   * 供顶栏周数/周翻页容量/changeWeek 钳制使用; 无映射时 = table.maxWeek。
   */
  get displayMaxWeek(): number {
    const table = this.currentTable;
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

  get pagerMaxWeek(): number {
    return Math.max(1, this.displayMaxWeek);
  }

  /** 当前周课程（含 normalizeNode） */
  getWeekCourses(week: number): CourseEntity[] {
    const base: CourseEntity[] = this.courses.filter(c => c.inWeek(week))
      .map(c => {
        const tj = this.currentTable?.timeJson;
        return tj ? c.normalizeNode(tj) : c;
      });
    // issue#44 调休改写 + issue#145 补班日屏蔽 (Android ScheduleScreen renderCourses 口径):
    // 本周各天日期命中调休映射则该列改按映射目标星期渲染; 补班日列原本属于它的课屏蔽,
    // 渲染期替身, 不写库; 未映射日期原样。
    const start: string = this.currentTable?.startDate ?? '';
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
  get actualWeek(): number {
    const start = this.currentTable?.startDate ?? '';
    return start ? DateUtils.currentWeek(start) : 1;
  }

  /** 学期状态 — 对应 Kotlin DateUtils.semesterStatus(startDate, maxWeek) */
  get semesterStatusValue(): SemesterStatus {
    const start = this.currentTable?.startDate ?? '';
    return start ? DateUtils.semesterStatus(start, this.maxWeek) : SemesterStatus.IN_RANGE;
  }

  getPagerPages(): number[] {
    const pages: number[] = [];
    for (let index = 0; index < this.pagerMaxWeek; index++) {
      pages.push(index);
    }
    return pages;
  }

  getWeekNumbers(): number[] {
    const weeks: number[] = [];
    for (let week = 1; week <= this.displayMaxWeek; week++) {
      weeks.push(week);
    }
    return weeks;
  }

  getVisibleDays(): number[] {
    return Array.from(this.visibleDays);
  }

  /** 末节次 — 快捷加课连上上限与拖拽几何用 */
  private quickAddMaxNode(): number {
    const rows: TimeSlotRow[] = TimeTableUtils.parseTimeSlotRows(this.currentTable?.timeJson ?? '');
    if (rows.length > 0) {
      return rows[rows.length - 1].node;
    }
    return this.nodesPerDay;
  }

  /** 本地随机 groupId — AddCoursePage.randomUUID 同用途 (不用 regex 字面量) */
  private newGroupId(): string {
    const chars: string = '0123456789abcdef';
    const tpl: string = 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx';
    let s: string = '';
    for (let i: number = 0; i < tpl.length; i++) {
      const ch: string = tpl.substring(i, i + 1);
      if (ch === '-' || (ch !== 'x' && ch !== 'y')) {
        s = s + ch;
      } else if (ch === 'y') {
        s = s + '89ab'.charAt(Math.floor(Math.random() * 4));
      } else {
        s = s + chars.charAt(Math.floor(Math.random() * 16));
      }
    }
    return s;
  }

  /** 拖拽落点落库 — 镜像 Android FloatOccurrenceHandler.move 口径 */
  private async commitDragMove(course: CourseEntity, day: number, node: number, step: number,
    onDone: (saved: boolean) => void): Promise<void> {
    const table: TimeTableEntity | undefined = this.currentTable;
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

  /** 空白格快捷加课保存 — 预填 day/startNode, 走 insertCourses (含 groupId 认亲) */
  private async quickAddSave(name: string, step: number): Promise<boolean> {
    const table: TimeTableEntity | undefined = this.currentTable;
    const repo: ScheduleRepository | null = this.repo;
    if (table === undefined || repo === null) {
      return false;
    }
    const e: CourseEntity = new CourseEntity({
      groupId: this.newGroupId(),
      tableId: table.id,
      courseName: name,
      day: this.quickAddDay,
      startNode: this.quickAddNode,
      step: step,
      startWeek: 1,
      endWeek: 16,
      type: 0,
      color: '#FF6750A4',
      colorMode: 0
    });
    try {
      await repo.insertCourses([e]);
      return true;
    } catch (err) {
      console.error('[SchedulePage] quickAddSave failed', err);
      return false;
    }
  }

  // ── Build ─────────────────────────────────────────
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
          timeJson: this.currentTable?.timeJson ?? '',
          onDismiss: () => { this.dismissCourseDialog(); },
          isDark: this.isDark,
          onEdit: (course: CourseEntity) => {
            this.dismissCourseDialog();
            router.pushUrl({ url: 'pages/AddCoursePage', params: { editingCourseId: course.id, tableId: course.tableId } });
          },
          onEditOccurrence: () => {
            this.openOccurrenceEditor();
          }
        });
      }

      // ── ShareScheduleSheet (overlay) ──
      ShareScheduleSheet({
        table: this.currentTable ?? null,
        courses: this.courses,
        visible: this.showShareSheet,
        isDark: this.isDark,
        onDismiss: () => { this.showShareSheet = false; }
      });

      // ── QuickAddSheet (空白格长按快捷加课, 任务1) ──
      QuickAddSheet({
        visible: this.showQuickAdd,
        day: this.quickAddDay,
        node: this.quickAddNode,
        maxNode: this.quickAddMaxNode(),
        slots: TimeTableUtils.parseTimeSlotRows(this.currentTable?.timeJson ?? ''),
        isDark: this.isDark,
        onDismiss: () => { this.showQuickAdd = false; },
        onSave: (name: string, step: number): Promise<boolean> => {
          return this.quickAddSave(name, step);
        }
      });

      // ── 单次课编辑弹层 (点课 → 改这一次) — 挂载即初始化, 关闭即卸载 ──
      if (this.showOccurrenceEditor && this.occurrenceCourse !== null) {
        OccurrenceEditorSheet({
          occurrence: this.occurrenceCourse,
          table: this.currentTable ?? null,
          visible: this.showOccurrenceEditor,
          isDark: this.isDark,
          repo: this.repo,
          onDismiss: () => { this.dismissOccurrenceEditor(); }
        });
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
      } else if (!this.hasTable) {
        this.EmptyState();
      } else if (!this.hasCourses) {
        this.NoCourseState();
      } else {
        this.TopBar();
        // 视图切换栏可隐藏 — 对齐 Android ScheduleScreen: 隐藏时只释放这根 Bar 的空间,
        // Pager 与当前 viewMode 不变。
        if (this.showViewSwitcher) {
          SegmentedSwitcher({
            labels: [
              getContext(this).resourceManager.getStringSync($r('app.string.settings_start_view_full')),
              getContext(this).resourceManager.getStringSync($r('app.string.settings_start_view_cards'))
            ],
            selectedIndex: this.viewMode as number,
            isDark: this.isDark,
            onSelect: (index: number) => { this.viewMode = index as ViewMode; }
          })
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 8 });
        }
        // ── 手势包裹层 (任务2/3): 长按课程浮起拖拽换位 + 长按空格快捷加课; 周视图禁用 ──
        ScheduleGridGestureLayer({
          courses: this.getWeekCourses(this.selectedWeek),
          slots: TimeTableUtils.parseTimeSlotRows(this.currentTable?.timeJson ?? ''),
          visibleDays: this.getVisibleDays(),
          showDate: this.showDate,
          isDark: this.isDark,
          gestureEnabled: this.viewMode === ViewMode.Cards,
          week: this.selectedWeek,
          maxWeek: this.displayMaxWeek,
          onEdgePageBump: (dir: number): void => {
            // 驻留满 → 平滑翻页 (Android ScheduleScreen.kt:502-510 animateScrollToPage
            // + tween 300ms): 不走 changeWeek — 边缘翻页不算手动选周
            // (Android weekSelectionManual 仅 selectWeek 置位)。
            const next: number = Math.max(1, Math.min(this.selectedWeek + dir, this.displayMaxWeek));
            this.selectedWeek = next;
            this.swiperIndex = next - 1;
          },
          onQuickAddAt: (day: number, node: number): void => {
            this.showQuickAdd = true;
            this.quickAddDay = day;
            this.quickAddNode = node;
          },
          onCommitMove: (course: CourseEntity, day: number, node: number, step: number,
            onDone: (saved: boolean) => void): void => {
            this.commitDragMove(course, day, node, step, onDone);
          }
        }) {
          Swiper() {
          ForEach(this.getPagerPages(), (pageIndex: number) => {
            if (this.viewMode === ViewMode.Full) {
              FullWeekView({
                courses: this.getWeekCourses(pageIndex + 1),
                visibleDays: this.getVisibleDays(),
                displayMode: this.displayMode,
                timeJson: this.currentTable?.timeJson ?? '',
                isDark: this.isDark,
                startDate: this.currentTable?.startDate ?? '',
                currentWeek: pageIndex + 1,
                tableId: this.selectedTableId,
                onCourseClick: (course: CourseEntity) => { this.openCourseDialog(course, pageIndex + 1); }
              })
            } else {
              CardsGridView({
                courses: this.getWeekCourses(pageIndex + 1),
                slots: TimeTableUtils.parseTimeSlotRows(this.currentTable?.timeJson ?? ''),
                visibleDays: this.getVisibleDays(),
                showDate: this.showDate,
                startDate: this.currentTable?.startDate ?? '',
                currentWeek: pageIndex + 1,
                tableId: this.selectedTableId,
                displayMode: this.displayMode,
                timeJson: this.currentTable?.timeJson ?? '',
                isDark: this.isDark,
                onCourseClick: (course: CourseEntity) => { this.openCourseDialog(course, pageIndex + 1); }
              })
            }
          }, (pageIndex: number) => `week-page-${pageIndex}`)
        }
        .index(this.swiperIndex)
        .loop(false)
        .indicator(false)
        .duration(300)
        // 翻页动画对齐 Android ScheduleScreen.kt:508-510 (tween 300ms + FLOAT_PAGE_EASING)
        .curve(floatPageEasing())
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
    .layoutWeight(1);
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        Text(this.currentTable ? this.currentTable.name : $r('app.string.pg_pick_table'))
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            this.menuOpen = false;
            this.showTablePicker = !this.showTablePicker;
          });
        if (this.showTablePicker) {
          Column() {
            ForEach(this.tables, (table: TimeTableEntity) => {
              Text(table.name)
                .fontSize(13)
                .fontColor(table.id === this.selectedTableId ? colors(this.isDark).primary : colors(this.isDark).onSurface)
                .width(180)
                .padding(10)
                .onClick(() => {
                  this.selectTable(table.id);
                  this.showTablePicker = false;
                });
            }, (table: TimeTableEntity) => `${table.id}`);
          }
          .padding(8).borderRadius(12).backgroundColor(colors(this.isDark).surface)
          .position({ top: 34, left: -8 }).zIndex(101);
        }
      }
      .alignContent(Alignment.Center);

      // ── 撤回/取消撤回一体胶囊 — 对齐 Android TopBar start 槽位(切表按钮之后):
      //    hasUndo||hasRedo 才挂载, 两半同现同隐; 无可撤回/可取消的一侧半透明禁用。
      if (this.canUndo || this.canRedo) {
        this.UndoRedoCapsule();
      }

      this.WeekNavLeft();

      // 第 N 周 标签 + 下拉菜单
      Stack() {
        Text(this.semesterStatusValue === SemesterStatus.IN_RANGE ? $r('app.string.schedule_week_prefix', this.selectedWeek) : $r('app.string.semester_out_of_range'))
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.selectedWeek === this.actualWeek ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).primary)
          .padding({ left: 14, right: 14, top: 4, bottom: 4 })
          .borderRadius(14)
          .backgroundColor(this.selectedWeek === this.actualWeek ? colors(this.isDark).primaryContainer : colors(this.isDark).primaryContainer + '99')
          .onClick(() => {
            this.showTablePicker = false;
            if (this.selectedWeek === this.actualWeek) {
              this.menuOpen = !this.menuOpen;
            } else {
              this.jumpToActualWeek();
            }
          });

        // 周次下拉菜单 FlowRow 标签式选周
        if (this.menuOpen) {
          Column() {
            Text($r('app.string.schedule_jump_week'))
              .fontSize(11)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .padding({ left: 4, bottom: 8 });

            // FlowRow 模拟 — 使用 Flex wrap
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.getWeekNumbers(), (w: number) => {
                Text(w.toString())
                  .fontSize(13)
                  .fontWeight(w === this.selectedWeek ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(w === this.selectedWeek ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface)
                  .width(36)
                  .height(36)
                  .textAlign(TextAlign.Center)
                  .borderRadius(18)
                  .backgroundColor(w === this.selectedWeek ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHigh)
                  .margin(4)
                  .onClick(() => {
                    this.changeWeek(w);
                    this.syncingFromState = true;
                    this.swiperIndex = w - 1;
                    const tid2 = setTimeout(() => { this.syncingFromState = false; }, 100);
                    this.timeoutIds.push(tid2);
                    this.menuOpen = false;
                  });
              }, (w: number) => w.toString());
            }
            .width(260)
            .padding(8)
            .borderRadius(16)
            .backgroundColor(colors(this.isDark).surface);
          }
          .padding(12)
          .borderRadius(16)
          .backgroundColor(colors(this.isDark).surface)
          .shadow({ radius: 12, color: '#20000000', offsetX: 0, offsetY: 4 })
          .position({ top: 36, right: -80 })
          .zIndex(100);
        }
      }
      .alignContent(Alignment.Center);

      this.WeekNavRight();

      // 右侧动作区 — 加课 + 分享（对齐 Android TopBar end 槽位）
      Row() {
        Image($r('sys.symbol.plus'))
          .width(14).height(14)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(28).height(28)
      .borderRadius(14)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center)
      .onClick(() => { this.manualAddCourse(); });

      Row() {
        Image($r('sys.symbol.share'))
          .width(14).height(14)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(28).height(28)
      .borderRadius(14)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .justifyContent(FlexAlign.Center)
      .margin({ left: 8 })
      .onClick(() => { this.showShareSheet = true; });

      // 点击空白关闭菜单 (inside Row so zIndex siblings compare properly)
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
  }

  // ── UndoRedoCapsule — 对齐 Android ScheduleScreen.UndoRedoCapsule:
  //    体育场形状一体胶囊, 撤回左半 · 取消撤回右半, 中缝淡竖线; 两半同现同隐
  //    (由调用方保证 hasUndo||hasRedo 才挂载), 无可撤回/可取消的一侧半透明禁用。
  //    图标: 撤回 arrow_uptopleft / 取消撤回 arrow_clockwise(对应 Android
  //    Icons.AutoMirrored.Outlined.Undo / Redo); 尺寸沿用本页 28×28 按钮制式。
  @Builder
  UndoRedoCapsule() {
    Row() {
      Row() {
        Image($r('sys.symbol.undo'))
          .width(14).height(14)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .opacity(this.canUndo ? 1 : 0.38);
      }
      .width(28).height(28)
      .borderRadius(14)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        if (this.canUndo) { this.handleUndoTap(); }
      });

      Row().width(1).height(12)
        .backgroundColor(colors(this.isDark).onSurfaceVariant)
        .opacity(0.38);

      Row() {
        Image($r('sys.symbol.redo'))
          .width(14).height(14)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .opacity(this.canRedo ? 1 : 0.38);
      }
      .width(28).height(28)
      .borderRadius(14)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        if (this.canRedo) { this.handleRedoTap(); }
      });
    }
    .height(28)
    .borderRadius(14)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .margin({ left: 8 });
  }

  // ── WeekNavButton (对应 Kotlin WeekNavButton) ────
  @Builder
  WeekNavLeft() {
    Row() {
      Image($r('sys.symbol.chevron_left'))
        .width(14)
        .height(14)
        .fillColor(colors(this.isDark).onSurfaceVariant);
    }
    .width(28)
    .height(28)
    .borderRadius(14)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      const newWeek = this.selectedWeek - 1;
      if (newWeek >= 1) {
        this.changeWeek(newWeek);
        this.syncingFromState = true;
        this.swiperIndex = newWeek - 1;
        const tid3 = setTimeout(() => { this.syncingFromState = false; }, 100);
        this.timeoutIds.push(tid3);
      }
    });
  }

  @Builder
  WeekNavRight() {
    Row() {
      Image($r('sys.symbol.chevron_right'))
        .width(14)
        .height(14)
        .fillColor(colors(this.isDark).onSurfaceVariant);
    }
    .width(28)
    .height(28)
    .borderRadius(14)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      const newWeek = this.selectedWeek + 1;
      if (newWeek <= this.displayMaxWeek) {
        this.changeWeek(newWeek);
        this.syncingFromState = true;
        this.swiperIndex = newWeek - 1;
        const tid4 = setTimeout(() => { this.syncingFromState = false; }, 100);
        this.timeoutIds.push(tid4);
      }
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
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        Column() {
          Text($r('app.string.schedule_empty_name', this.currentTable?.name ?? ''))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface);
          Text($r('app.string.pg_empty_hint_hm'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 8 });

          Button($r('app.string.pg_create_first_course'))
            .width('100%')
            .height(48)
            .fontSize(15)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(18)
            .margin({ top: 16 })
            .onClick(() => {
              router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: this.selectedTableId } });
            });

          Button($r('app.string.schedule_go_manage'))
            .width('100%')
            .height(48)
            .fontSize(15)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(18)
            .margin({ top: 8 })
            .onClick(() => {
              if (this.onGoManage) { this.onGoManage(); }
            });
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 20, bottom: 20 })
        .borderRadius(24)
        .backgroundColor(colors(this.isDark).surfaceContainer)
        .alignItems(HorizontalAlign.Center);
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  // ── EmptyState (对应 Kotlin EmptyState) ──────────
  @Builder
  EmptyState() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        Column() {
          Text($r('app.string.schedule_empty'))
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface);
          Text($r('app.string.pg_empty_hint_course'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 8 });

          Button($r('app.string.schedule_go_manage'))
            .width('100%')
            .height(48)
            .fontSize(15)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(18)
            .margin({ top: 16 })
            .onClick(() => {
              if (this.onGoManage) { this.onGoManage(); }
            });

          Button($r('app.string.pg_create_first_course'))
            .width('100%')
            .height(48)
            .fontSize(15)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(18)
            .margin({ top: 8 })
            .onClick(async () => {
              // 对应 Kotlin addEmptyCourse: 无表则先建表再加课
              if (!this.repo || !this.isReady) {
                promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_table_loading_state')) });
                return;
              }
              try {
                const newId = await this.createEmptyTable();
                router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: newId } });
              } catch (e) {
                console.error('[SchedulePage] createEmptyTable failed', e);
                promptAction.showToast({ message: e instanceof Error ? e.message : String(e) });
              }
            });
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 20, bottom: 20 })
        .borderRadius(24)
        .backgroundColor(colors(this.isDark).surfaceContainer)
        .alignItems(HorizontalAlign.Center);
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }
}
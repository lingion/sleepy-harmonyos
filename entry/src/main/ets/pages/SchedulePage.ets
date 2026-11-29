/**
 * SchedulePage — 课表主页，完整翻译 ScheduleScreen.kt + ScheduleViewModel.kt
 * 保留所有函数：EmptyState / NoCourseState / TopBar / WeekNavButton /
 * SegmentedSwitcher / Swiper 周切换 / FullWeekView / CardsGridView / CourseDetailSheet
 */
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils, SemesterStatus } from '../utils/DateUtils';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { AppPrefs } from '../utils/AppPrefs';
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { FullWeekView, CardsGridView } from '../components/CourseTableView';
import { CourseDetailSheet } from '../components/CourseDetailSheet';
import { SegmentedSwitcher } from '../components/NavigationComponents';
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
  @State selectedWeek: number = 1;
  private nodesPerDay: number = 12;
  @State showCourseDetail: boolean = false;
  @State detailCourse: CourseEntity | null = null;
  @State error: string = '';
  @State isLoading: boolean = true;
  @State isReady: boolean = false;
  // ── UI State ──
  @State viewMode: ViewMode = ViewMode.Full;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  @State menuOpen: boolean = false;
  @State showTablePicker: boolean = false;
  @State swiperIndex: number = 0;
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

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      this.displayMode = AppPrefs.getDisplayMode();
      this.showDate = AppPrefs.isShowDate();
      this.visibleDays = AppPrefs.getVisibleDays();
      await this.loadTables();
      this.isReady = true;
      this.isLoading = false;
      console.info(`[SchedulePage] ready: ${this.tables.length} tables`);
      // 注册观察者，数据变更时自动刷新
      this.unsubscribeTables = this.repo.observeAllTables((tables: TimeTableEntity[]) => {
        this.tables = tables;
        if (tables.length === 0) {
          this.selectedTableId = 0;
          this.courses = [];
          return;
        }
        let targetId: number = this.selectedTableId;
        if (!(this.manualSelectDone && targetId !== 0 && tables.find(t => t.id === targetId))) {
          targetId = tables.find(t => t.isDefault)?.id ?? tables[0].id;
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
      this.selectedTableId = 0;
      this.courses = [];
      return;
    }
    // 如果没有手动选择，则取默认表或第一张表
    if (!(this.manualSelectDone && this.selectedTableId && this.tables.find(t => t.id === this.selectedTableId))) {
      this.selectedTableId = this.tables.find(t => t.isDefault)?.id ?? this.tables[0].id;
    }
    await this.loadCourses();
  }

  /** loadCourses — 对应 Kotlin loadCourses(tableId) */
  async loadCourses(): Promise<void> {
    if (!this.selectedTableId) {
      this.courses = [];
      return;
    }
    this.courses = await this.repo!.getCourses(this.selectedTableId);
    const table = this.tables.find(t => t.id === this.selectedTableId);
    if (table) {
      this.currentWeek = DateUtils.currentWeek(table.startDate);
      this.selectedWeek = this.currentWeek;
      this.nodesPerDay = table.nodesPerDay;
      // 同步 Swiper 到当前周
      const maxWk = table.maxWeek || 20;
      this.swiperIndex = Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1));
    }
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
        this.currentWeek = DateUtils.currentWeek(table.startDate);
        if (!this.manualSelectDone) {
          this.selectedWeek = Math.max(1, Math.min(this.currentWeek, table.maxWeek || 20));
        }
        this.nodesPerDay = table.nodesPerDay;
        const maxWk = table.maxWeek || 20;
        this.swiperIndex = Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1));
      }
    });
  }

  /** selectTable — 对应 Kotlin selectTable(id) */
  async selectTable(id: number): Promise<void> {
    try {
      if (!this.repo) throw new Error('课表数据尚未加载');
      await this.repo.setDefault(id);
      this.manualSelectDone = true;
      this.selectedTableId = id;
      this.error = '';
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
    let name = `默认${index}`;
    while (existingNames.includes(name)) {
      index++;
      name = `默认${index}`;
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

  /** changeWeek — 对应 Kotlin changeWeek(week) */
  changeWeek(week: number): void {
    const table = this.tables.find(t => t.id === this.selectedTableId);
    const maxWeek = table?.maxWeek ?? 20;
    const clamped = Math.max(1, Math.min(week, maxWeek));
    this.selectedWeek = clamped;
    this.swiperIndex = clamped - 1;
  }

  /** jumpToActualWeek — 对应 Kotlin onJumpToActual (跳回当前实际周) */
  jumpToActualWeek(): void {
    const table = this.tables.find(t => t.id === this.selectedTableId);
    if (!table || !table.startDate) {
      this.error = '当前课表没有有效的起始日期';
      return;
    }
    this.changeWeek(DateUtils.currentWeek(table.startDate));
    // 同步 Swiper
    const maxWk = table.maxWeek || 20;
    this.syncingFromState = true;
    this.swiperIndex = Math.max(0, Math.min(this.selectedWeek - 1, maxWk - 1));
    const tid1 = setTimeout(() => { this.syncingFromState = false; }, 100);
    this.timeoutIds.push(tid1);
  }

  /** dismissCourseDialog — 对应 Kotlin dismissCourseDialog() */
  openCourseDialog(course: CourseEntity): void {
    this.detailCourse = course;
    this.showCourseDetail = true;
  }

  dismissCourseDialog(): void {
    this.showCourseDetail = false;
    this.detailCourse = null;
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

  get pagerMaxWeek(): number {
    return Math.max(1, this.maxWeek);
  }

  /** 当前周课程（含 normalizeNode） */
  getWeekCourses(week: number): CourseEntity[] {
    return this.courses.filter(c => c.inWeek(week))
      .map(c => {
        const tj = this.currentTable?.timeJson;
        return tj ? c.normalizeNode(tj) : c;
      });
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
    for (let week = 1; week <= this.maxWeek; week++) {
      weeks.push(week);
    }
    return weeks;
  }

  getVisibleDays(): number[] {
    return Array.from(this.visibleDays);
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
          }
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
        SegmentedSwitcher({
          labels: ['周视图', '网格'],
          selectedIndex: this.viewMode as number,
          isDark: this.isDark,
          onSelect: (index: number) => { this.viewMode = index as ViewMode; }
        })
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 8 });
        Swiper() {
          ForEach(this.getPagerPages(), (pageIndex: number) => {
            if (this.viewMode === ViewMode.Full) {
              FullWeekView({
                courses: this.getWeekCourses(pageIndex + 1),
                visibleDays: this.getVisibleDays(),
                displayMode: this.displayMode,
                timeJson: this.currentTable?.timeJson ?? '',
                isDark: this.isDark,
                onCourseClick: (course: CourseEntity) => { this.openCourseDialog(course); }
              })
            } else {
              CardsGridView({
                courses: this.getWeekCourses(pageIndex + 1),
                slots: TimeTableUtils.parseTimeSlotRows(this.currentTable?.timeJson ?? ''),
                visibleDays: this.getVisibleDays(),
                showDate: this.showDate,
                startDate: this.currentTable?.startDate ?? '',
                currentWeek: pageIndex + 1,
                displayMode: this.displayMode,
                timeJson: this.currentTable?.timeJson ?? '',
                isDark: this.isDark,
                onCourseClick: (course: CourseEntity) => { this.openCourseDialog(course); }
              })
            }
          }, (pageIndex: number) => `week-page-${pageIndex}`)
        }
        .index(this.swiperIndex)
        .loop(false)
        .indicator(false)
        .duration(300)
        .curve(Curve.EaseInOut)
        .onChange((index: number) => {
          if (!this.syncingFromState) {
            this.swiperIndex = index;
            this.selectedWeek = index + 1;
          }
        })
        .layoutWeight(1)
      }
    }
    .width('100%')
    .layoutWeight(1);
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        Text(this.currentTable?.name ?? '选择课表')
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

      this.WeekNavLeft();

      // 第 N 周 标签 + 下拉菜单
      Stack() {
        Text(this.semesterStatusValue === SemesterStatus.IN_RANGE ? `第 ${this.selectedWeek} 周` : '当前不在学期范围内')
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
            Text('跳转到周次')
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
      if (newWeek <= this.maxWeek) {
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
      Text('正在加载课表…')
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
      Text('课表数据加载失败').fontSize(18).fontWeight(FontWeight.Bold);
      Text(this.error || '请重试或查看运行日志')
        .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
        .textAlign(TextAlign.Center);
      Button('重试')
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
          Text(`「${this.currentTable?.name ?? ''}」还是空的`)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface);
          Text('往这张课表里加课，或导入新的课表')
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 8 });

          Button('手动创建第一门课')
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

          Button('前往课表管理')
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
          Text('还没有课表')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface);
          Text('前往「课表管理」导入，或手动创建第一门课。')
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 8 });

          Button('前往课表管理')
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

          Button('手动创建第一门课')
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
                promptAction.showToast({ message: '课表数据尚未加载完成' });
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
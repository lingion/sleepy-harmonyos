/**
 * TodayPage — 今日课表
 * 完整翻译 TodayScreen.kt (277L)
 * 保留：TodayHeader + EmptyToday + TodayCourseCard + Stat + pickCourseColor
 */
import { CourseEntity, TimeTableEntity, pickCourseColorWithGroupRows, courseTimeString } from '../model/ScheduleData';
import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils, SemesterStatus } from '../utils/DateUtils';
import { WakeUpColorScheme, SleepyThemeContext, colors, SleepyShapes, SleepyTypography, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { PageStateView } from '../components/PageStateView';
import { MainTabTitle, SettingsLayout } from '../components/SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { AppPrefs } from '../utils/AppPrefs';
import { KEY_NEAREST_BUSY_DAY, readPrefWithoutContext } from '../utils/AppPrefs';
import { getHolidayTransfers, STORAGE_KEY_HOLIDAY_TRANSFERS } from '../utils/AppPrefs';
import { WeekDisplayContext, WeekDisplayResolver, HolidayTransferEntry, WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY } from '../utils/WeekDisplayResolver';
import { validateTimeJson, PeriodValidationResult, sanitizeTimeJsonForDisplay } from '../utils/TimeTableUtils';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { dateToYmd } from '../model/EffectivePeriodResolver';
import { fmtTransferDate, HolidayTransferOps } from '../utils/HolidayTransferOps';
import { CourseHueStore, STORAGE_KEY_COURSE_HUE_VERSION, COURSE_COLOR_MODE_CLASSIC, textColorOnHex } from '../utils/CourseColorUtil';
import { weekLaneRows, WeekLaneRow } from '../components/ConflictLayout';
import { CourseDetailSheet } from '../components/CourseDetailSheet';
import { WeekLaneFrame, courseKey, laneRowKey } from '../components/CourseTableView';
import { STORAGE_KEY_HOME_SHOWN } from '../components/PillNavigationBar';
import { withAlpha } from '../utils/HolidayGrey';
import { releaseBackLayers, syncBackLayer } from '../utils/BackLayers';
import {
  STORAGE_KEY_COURSE_COLORLESS, STORAGE_KEY_COURSE_COLOR_MODE, STORAGE_KEY_COURSE_COLOR_SEED
} from '../utils/AppPrefs';

/** 状态标签参数 — 单个对象才能随状态刷新 */
interface StatSpec {
  label: ResourceStr;
  bg: string;
  fg: string;
}

@Reusable
@Component
export struct TodayPage {
  @State courses: CourseEntity[] = [];
  @State todayWeek: number = 1;
  @State todayDay: number = 1;
  // ── WeekDisplayResolver 上下文 — 周次/学期状态 chip 的单一来源 (Android weekDisplayContext 同位) ──
  @State displayWeek: number = 1;
  @State weekStatus: SemesterStatus = SemesterStatus.IN_RANGE;
  @State todayDate: Date = new Date();
  @State timeJson: string = '';
  /** 水合但未净化的节次时间 — 冲突诊断读它 (Android periodValidation 读 effectiveCurrentTable.timeJson 原值) */
  private hydratedTimeJson: string = '';
  /** 当前水合口径的展示日期毫秒 — 防 observeTables 首推与 applyTodayCourses 的日期重解析互相触发的循环 */
  private renderDateMs: number = -1;
  @State table: TimeTableEntity | null = null;
  // ── 最近有课日 / 作息冲突 — 对齐 Android TodayHeader 与 PeriodConflictBanner ──
  @State displayDate: Date = new Date();
  @State showTodayOverride: boolean = false;
  @State nearestShown: boolean = false;
  @State nearestAvailable: boolean = false;
  @State hasPeriodConflict: boolean = false;
  @State periodConflictMessage: string = '';
  @State laneRows: WeekLaneRow[] = [];
  @State @Watch('syncBackLayers') detailCourse: CourseEntity | null = null;
  private allCourses: CourseEntity[] = [];
  private overrideKey: string = '';
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) private dockTheme: string = 'classic';
  // ── 课程配色三档 (spec §5) — 与 Android TodayScreen 同源 ──
  @StorageProp(STORAGE_KEY_COURSE_COLOR_MODE) courseColorMode: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_SEED) courseColorSeed: number = -1;
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  @StorageProp(STORAGE_KEY_COURSE_HUE_VERSION) hueVersion: number = 0;
  @Prop navExtra: number = 0;
  @Prop compactPane: boolean = false;
  private currentThemeKey: string = 'default';


  private repo: ScheduleRepository | null = null;
  private unsubscribeTables: (() => void) | null = null;
  private unsubscribeCourses: (() => void) | null = null;
  private observedTableId: number = -1;  // 跟踪当前观察的表格 ID，避免重复解绑/重绑

  // ── issue#44 调课映射 — 对齐 Android TodayScreen courseDateFor 口径 (:69-76) ──
  private transfers: HolidayTransferEntry[] = [];
  @StorageProp(STORAGE_KEY_HOLIDAY_TRANSFERS) @Watch('onTransfersChanged') transfersVersion: number = 0;

  /** 主页面每次显示自增 — 跨天、改开关或调休后返回时刷新 (Android ON_RESUME) */
  @StorageProp(STORAGE_KEY_HOME_SHOWN) @Watch('onHomeShown') homeShown: number = 0;

  private hostContext(): common.Context {
    return this.getUIContext().getHostContext()!;
  }

  private onPushFailed = (error: Error): void => {
    console.error(`[TodayPage] pushUrl failed: ${error.message}`);
  };

  private onLoadFailed = (error: Error): void => {
    console.error(`[TodayPage] refresh failed: ${error.message}`);
  };

  private onHomeShown(): void {
    if (this.repo === null) { return; }
    this.todayDate = new Date();
    this.todayDay = DateUtils.todayDayOfWeek(this.todayDate);
    if (this.table !== null) {
      this.transfers = getHolidayTransfers(this.hostContext(), this.table.id);
      this.applyTodayCourses(this.allCourses);
      this.refreshRenderTimeJson(this.table, this.observedTableId, this.displayDate).catch(this.onLoadFailed);
    }
  }

  private retryLoad(): void {
    this.errorMessage = '';
    this.aboutToAppear();
  }

  /** 课程详情开合时更新返回键登记 */
  private syncBackLayers(): void {
    syncBackLayer(this, 'detail', this.detailCourse !== null, (): void => { this.detailCourse = null; });
  }

  /** 进复用池时不走 aboutToDisappear, 弹层要在这里收掉 */
  aboutToRecycle(): void {
    this.detailCourse = null;
    releaseBackLayers(this);
  }

  aboutToDisappear(): void {
    releaseBackLayers(this);
    if (this.unsubscribeTables) { this.unsubscribeTables(); this.unsubscribeTables = null; }
    if (this.unsubscribeCourses) { this.unsubscribeCourses(); this.unsubscribeCourses = null; }
  }

  /**
   * aboutToReuse — 组件从复用池取出时刷新状态
   * 由于 aboutToDisappear 已解绑观察者，此处重新订阅以恢复实时更新。
   * observeAllTables 内部立即推送当前数据，无需额外 await 操作。
   */
  aboutToReuse(params: Record<string, Object>): void {
    // 刷新主题偏好（用户可能在设置页切换了暗色模式/主题）

    this.currentThemeKey = AppPrefs.getThemeKey();
    SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);

    // 刷新日期状态
    this.todayDate = new Date();
    this.todayDay = DateUtils.todayDayOfWeek(this.todayDate);

    this.observeTables();
  }

  async aboutToAppear(): Promise<void> {
    try {
      const db = await SleepyDatabase.init(this.hostContext());
      await AppPrefs.init(this.hostContext());

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      this.repo = new ScheduleRepository(db);
      // 冷启动刷新持久色相快照 (对齐 Android CourseHueStore.start 的首载)
      await this.repo.refreshCourseHueSnapshot();
      this.todayDate = new Date();
      this.todayDay = DateUtils.todayDayOfWeek(this.todayDate);
      this.observeTables();
    } catch (e) {
      console.error('TodayPage: loadData failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  private observeTables(): void {
    if (!this.repo || this.unsubscribeTables) return;
    this.unsubscribeTables = this.repo.observeAllTables((tables: TimeTableEntity[]) => {
      this.table = tables.find(t => t.isDefault) ?? tables[0] ?? null;
      const newTableId: number = this.table ? this.table.id : -1;
      if (newTableId !== this.observedTableId && this.unsubscribeCourses) {
        this.unsubscribeCourses();
        this.unsubscribeCourses = null;
      }
      this.observedTableId = newTableId;
      if (!this.table) {
        this.allCourses = [];
        this.courses = [];
        this.laneRows = [];
        this.hasPeriodConflict = false;
        this.nearestShown = false;
        this.nearestAvailable = false;
        this.weekStatus = SemesterStatus.IN_RANGE;
        this.hydratedTimeJson = '';
        return;
      }
      // issue#40 展示层水合 + 净化 — kt TodayScreen.kt:99-101 renderTj =
      // effectiveTableFor(displayDate)?.timeJson?.let(::sanitize)。
      // 先同步落兼容列 (首帧不空), 异步水合完成后按守卫覆写。
      this.hydratedTimeJson = this.table.timeJson;
      this.timeJson = sanitizeTimeJsonForDisplay(this.table.timeJson);
      this.renderDateMs = -1;
      this.refreshRenderTimeJson(this.table, newTableId, this.displayDate).catch(this.onLoadFailed);
      this.transfers = getHolidayTransfers(this.hostContext(), this.table.id);
      this.todayWeek = DateUtils.currentWeek(this.table.startDate, this.todayDate);
      if (!this.unsubscribeCourses) {
        this.unsubscribeCourses = this.repo!.observeCourses(newTableId, (allCourses: CourseEntity[]) => {
          if (this.observedTableId === newTableId) this.applyTodayCourses(allCourses);
        });
      } else {
        this.applyTodayCourses(this.allCourses);
      }
    });
  }

  /**
   * 按展示日期水合节次时间 — Android TimeTableEntity.hydratedWith(periodTable, date)
   * 同构 (三字段替换; 本页只消费 timeJson)。绑定不存在/悬空 → 兼容列。
   * date = 正在展示的日期 (最近有课日跳转后 ≠ 今天), 对齐 effectiveTableFor(displayDate)。
   * 竞态守卫: await 期间换表 (observedTableId 变化) → 结果作废。
   */
  private async refreshRenderTimeJson(table: TimeTableEntity, tableId: number, date: Date): Promise<void> {
    const repo: ScheduleRepository | null = this.repo;
    if (repo === null) {
      return;
    }
    const period: PeriodTableEntity | null = await repo.effectivePeriodTable(table.id);
    if (this.observedTableId !== tableId) {
      return;
    }
    if (date.getTime() !== this.displayDate.getTime()) {
      return; // 等待期间换了展示日期, 那次切换会自己重取
    }
    this.renderDateMs = date.getTime();
    const raw: string = period !== null ? period.effectiveTimeJson(dateToYmd(date)) : table.timeJson;
    this.hydratedTimeJson = raw;
    this.timeJson = sanitizeTimeJsonForDisplay(raw);
    // 水合落地后重算取课/分栏/诊断 (口径与 observeCourses 首推一致)
    this.applyTodayCourses(this.allCourses);
  }

  /** 本地化星期名 — day_names 数组资源, 对齐 Android DateUtils.localizedDay */
  private localDayName(day: number): string {
    if (day < 1 || day > 7) {
      return '';
    }
    const names: string[] = this.hostContext().resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

  /**
   * 重算 WeekDisplayResolver 上下文 — 对齐 Android ScheduleViewModel.loadCourses /
   * recalculateWeekDisplay 的 resolve 调用。
   * enabled 走 AppPrefs 已导出的 readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false)
   * (AppPrefs.ets 尚无 getNearestBusyDay 具名函数, 本任务一行不改 AppPrefs)。
   */
  private refreshWeekDisplay(table: TimeTableEntity, allCourses: CourseEntity[], now: Date): void {
    const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
    const context: WeekDisplayContext = WeekDisplayResolver.resolve(
      table.startDate, table.maxWeek, now, allCourses, this.timeJson, enabled);
    this.displayWeek = context.actualWeek;
    this.weekStatus = context.semesterStatus;
  }

  /**
   * issue#44: 映射口径的今日取课 — 对齐 Android TodayScreen.kt:69-76 courseDateFor:
   * 补班日显示源日的课, 放假日为空; 周次与学期状态用源日 (courseDate ?? today) 口径。
   */
  private applyTodayCourses(allCourses: CourseEntity[]): void {
    if (!this.table) {
      this.courses = [];
      this.laneRows = [];
      return;
    }
    this.allCourses = allCourses;
    this.refreshPeriodValidation();
    // 最近有课日 — 对齐 Android todayDisplayContext (now=今天; 开关由 AppPrefs 决定)
    const enabled: boolean = readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false);
    const nearest: WeekDisplayContext = WeekDisplayResolver.resolve(
      this.table.startDate, this.table.maxWeek, this.todayDate, allCourses, this.timeJson, enabled, this.transfers);
    const nearestActive: boolean = nearest.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY;
    const todayStr: string = fmtTransferDate(this.todayDate);
    const targetStr: string = nearestActive ? fmtTransferDate(nearest.targetDate) : '';
    const key: string = `${todayStr}|${targetStr}`;
    if (key !== this.overrideKey) {
      // 对齐 Android remember(today, nearestTarget): 今天或目标日变化时回到默认展示
      this.overrideKey = key;
      this.showTodayOverride = false;
    }
    const showNearest: boolean = nearestActive && !this.showTodayOverride;
    this.nearestAvailable = nearestActive;
    this.nearestShown = showNearest;
    const displayDate: Date = showNearest ? nearest.targetDate : this.todayDate;
    const displayChanged: boolean = this.displayDate.getTime() !== displayDate.getTime();
    this.displayDate = displayDate;
    // 展示日期变化 (今天 ↔ 最近有课日) → 组合作息按新日期重解析 (kt effectiveTableFor(displayDate))
    if (displayChanged && this.table !== null && this.renderDateMs !== displayDate.getTime()) {
      this.refreshRenderTimeJson(this.table, this.observedTableId, displayDate).catch(this.onLoadFailed);
    }
    // 取课与周次按正在展示的日期 (issue#44 反向查补班日, 放假日无课)
    const displayStr: string = fmtTransferDate(displayDate);
    const courseDateStr: string | null =
      HolidayTransferOps.courseDateForDate(displayStr, this.transfers);
    let courseDate: Date = displayDate;
    if (courseDateStr !== null) {
      const p: string[] = courseDateStr.split('-');
      courseDate = new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]));
    }
    this.todayWeek = DateUtils.currentWeek(this.table.startDate, courseDate);
    this.refreshWeekDisplay(this.table, allCourses, courseDate);
    this.courses = HolidayTransferOps.coursesForDate(
      displayStr, this.table.startDate, this.table.maxWeek, allCourses, this.transfers)
      .sort((a, b) => a.startNode - b.startNode);
    this.laneRows = weekLaneRows(this.courses, this.timeJson);
  }

  /** 作息冲突诊断 — 对齐 Android ScheduleViewModel.periodValidation/hasPeriodConflict: 只读存储的 timeJson, 不补编辑器默认值 */
  private refreshPeriodValidation(): void {
    // kt ScheduleViewModel.kt:103-104 — periodValidation 读水合表原值 (未净化), 非法值保持可诊断
    const result: PeriodValidationResult = validateTimeJson(
      this.hydratedTimeJson !== '' ? this.hydratedTimeJson : this.timeJson);
    this.hasPeriodConflict = result.kind !== 'valid';
    this.periodConflictMessage = this.hasPeriodConflict ? result.errorMessage(this.hostContext()) : '';
  }

  /** 最近有课日 ↔ 回到今天 切换 — 对齐 Android TodayHeader onBackToToday / onShowNearestBusyDay */
  private toggleNearestDay(showToday: boolean): void {
    this.showTodayOverride = showToday;
    this.applyTodayCourses(this.allCourses);
  }

  /** 映射广播 — 对齐 Android ScheduleViewModel.refreshTransfer (:742-746) */
  private onTransfersChanged(): void {
    if (this.table) this.transfers = getHolidayTransfers(this.hostContext(), this.table.id);
    this.refreshTodayCourses().catch(this.onLoadFailed);
  }

  private async refreshTodayCourses(): Promise<void> {
    if (!this.repo || !this.table) {
      this.courses = [];
      return;
    }
    const allCourses = await this.repo.getCourses(this.table.id);
    this.applyTodayCourses(allCourses);
  }

  build() {
    Stack() {
    Column() {
      Scroll() {
        Column({ space: 12 }) {
          this.TodayHeader();

          if (this.hasPeriodConflict) {
            this.PeriodConflictBanner();
          }

          if (this.errorMessage !== '') {
            this.LoadError();
          } else if (this.courses.length === 0) {
            this.EmptyToday();
          } else {
            this.TodaySectionHead();
            ForEach(this.laneRows, (row: WeekLaneRow) => {
              if (row.laneCount === 1) {
                ForEach(row.courses, (course: CourseEntity) => {
                  this.TodayCourseCard(course);
                }, (course: CourseEntity) => courseKey(course));
              } else {
                this.TodayConflictRow(row);
              }
            }, (row: WeekLaneRow) => `${row.laneCount}-${laneRowKey(row)}`);
          }
        }
        .width('100%')
        .padding({
          left: 16,
          right: 16,
          top: this.compactPane ? 12 : 16,
          bottom: this.compactPane ? 12 : 16 + this.navExtra
        });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);

    if (this.detailCourse !== null) {
      CourseDetailSheet({
        course: this.detailCourse,
        timeString: '',
        timeJson: this.timeJson,
        allCourses: this.courses,
        isDark: this.isDark,
        onDismiss: (): void => { this.detailCourse = null; },
        onEdit: (course: CourseEntity): void => {
          this.detailCourse = null;
          this.getUIContext().getRouter().pushUrl({ url: 'pages/AddCoursePage', params: { editingCourseId: course.id, tableId: course.tableId } }).catch(this.onPushFailed);
        }
      });
    }
    }
  }

  @Builder LoadError() {
    PageStateView({
      message: $r('app.string.pg_table_load_failed'),
      detail: $r('app.string.pg_retry_or_log'),
      retryable: true,
      onRetry: (): void => { this.retryLoad(); }
    });
  }

  /** 今日头部卡 — 对齐 Android TodayHeader: 「今天」标签 + 日期 + 星期 + 周次/学期状态 chip + 课程数 chip */
  @Builder TodayHeader() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.nearestShown
          ? this.hostContext().resourceManager.getStringSync($r('app.string.today_nearest_busy_day_banner').id, this.displayDate.getMonth() + 1, this.displayDate.getDate())
          : $r('app.string.today_today'))
          .fontSize(SleepyTypography.labelMedium.fontSize).lineHeight(SleepyTypography.labelMedium.lineHeight)
          .fontWeight(this.nearestShown ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.nearestShown ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
          .layoutWeight(1);
        if (this.nearestShown) {
          Text($r('app.string.today_back_to_today'))
            .fontSize(SleepyTypography.labelMedium.fontSize).lineHeight(SleepyTypography.labelMedium.lineHeight)
            .fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onPrimaryContainer)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .constraintSize({ minHeight: 36 })
            .borderRadius(18)
            .backgroundColor(colors(this.isDark).primaryContainer)
            .onClick(() => this.toggleNearestDay(true));
        } else if (this.nearestAvailable) {
          Text($r('app.string.schedule_nearest_busy_day'))
            .fontSize(SleepyTypography.labelMedium.fontSize).lineHeight(SleepyTypography.labelMedium.lineHeight)
            .fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSecondaryContainer)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .constraintSize({ minHeight: 36 })
            .borderRadius(18)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .onClick(() => this.toggleNearestDay(false));
        }
      }
      .width('100%');
      // 日期与星期按基线对齐 (Android alignByBaseline)
      Flex({ alignItems: ItemAlign.Baseline, space: { main: LengthMetrics.vp(8) } }) {
        MainTabTitle({ title: this.hostContext().resourceManager.getStringSync($r('app.string.date_long_format').id, this.displayDate.getMonth() + 1, this.displayDate.getDate()) });
        Text(this.localDayName(DateUtils.todayDayOfWeek(this.displayDate)))
          .fontSize(SleepyTypography.titleMedium.fontSize).lineHeight(SleepyTypography.titleMedium.lineHeight)
          .fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurfaceVariant);
      };
      Row({ space: 12 }) {
        // 学期外: 周次 chip 换学期状态, 不显示误导性的周次 (对齐 Android semesterStatus 分支)
        if (this.weekStatus === SemesterStatus.BEFORE_START) {
          this.Stat({ label: $r('app.string.semester_not_started'), bg: colors(this.isDark).secondaryContainer, fg: colors(this.isDark).onSecondaryContainer });
        } else if (this.weekStatus === SemesterStatus.AFTER_END) {
          this.Stat({ label: $r('app.string.semester_ended'), bg: colors(this.isDark).secondaryContainer, fg: colors(this.isDark).onSecondaryContainer });
        } else {
          this.Stat({ label: this.hostContext().resourceManager.getStringSync($r('app.string.schedule_current_week').id, this.displayWeek), bg: colors(this.isDark).primaryContainer, fg: colors(this.isDark).onPrimaryContainer });
        }
        this.Stat({
          label: this.courses.length === 0 ? $r('app.string.no_course') : this.hostContext().resourceManager.getStringSync($r('app.string.n_course_periods').id, this.courses.length),
          bg: colors(this.isDark).tertiaryContainer, fg: colors(this.isDark).onTertiaryContainer
        });
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .borderRadius(SleepyShapes.large)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }

  @Builder TodaySectionHead() {
    Row() {
      Text(this.nearestShown ? $r('app.string.schedule_nearest_busy_day') : $r('app.string.today_section_title'))
        .fontSize(SettingsLayout.headingStyle.fontSize).lineHeight(SettingsLayout.headingStyle.lineHeight)
        .fontWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? FontWeight.Medium : SettingsLayout.headingStyle.fontWeight)
        .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
        .layoutWeight(1);
      Text(this.hostContext().resourceManager.getStringSync($r('app.string.n_periods').id, this.courses.length))
        .fontSize(SleepyTypography.labelMedium.fontSize).lineHeight(SleepyTypography.labelMedium.lineHeight).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).primary);
    }
    .width('100%')
    .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset, top: 12 });
  }

  private laneIndexes(row: WeekLaneRow): number[] {
    const indexes: number[] = [];
    for (let lane: number = 0; lane < row.laneCount; lane++) {
      indexes.push(lane);
    }
    return indexes;
  }

  private laneCoursesOf(row: WeekLaneRow, lane: number): CourseEntity[] {
    return row.courses.filter((course: CourseEntity): boolean => row.laneOf.get(course.id) === lane);
  }

  /** 栏间竖线 — Android onSurface 乘 SleepyTheme.Alpha.hairline (0.3) */
  private hairlineColor(): string {
    return withAlpha(colors(this.isDark).onSurface, 0.3);
  }

  /** 冲突行 — 栏间竖线随整行高度, 与周视图同一外框 */
  @Builder TodayConflictRow(row: WeekLaneRow) {
    WeekLaneFrame({ laneCount: row.laneCount, gap: 8, lineColor: this.hairlineColor() }) {
      Row({ space: 8 }) {
        ForEach(this.laneIndexes(row), (lane: number) => {
          if (lane > 0) {
            Column().width(0.5).height(0);
          }
          Column({ space: 8 }) {
            ForEach(this.laneCoursesOf(row, lane), (course: CourseEntity) => {
              this.TodayStackedCourseCard(course);
            }, (course: CourseEntity) => courseKey(course));
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start);
        }, (lane: number) => `${lane}`);
      }
      .width('100%')
      .alignItems(VerticalAlign.Top);
    }
  }

  @Builder Stat(spec: StatSpec) {
    Text(spec.label)
      .fontSize(SleepyTypography.labelMedium.fontSize).lineHeight(SleepyTypography.labelMedium.lineHeight)
      .fontWeight(FontWeight.Medium).fontColor(spec.fg)
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
      .padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .borderRadius(SleepyShapes.medium)
      .backgroundColor(spec.bg);
  }

  /** 作息冲突横幅 — 对齐 Android PeriodConflictBanner (errorContainer 底; 只提示, 不自动改原始时间) */
  @Builder PeriodConflictBanner() {
    Row({ space: 10 }) {
      Image($r('app.media.ic_notifications'))
        .width(20).height(20)
        .fillColor(colors(this.isDark).onErrorContainer);
      Text(this.hostContext().resourceManager.getStringSync($r('app.string.period_conflict_detected_banner').id, this.periodConflictMessage))
        .fontSize(SleepyTypography.bodySmall.fontSize).lineHeight(SleepyTypography.bodySmall.lineHeight)
        .fontColor(colors(this.isDark).onErrorContainer)
        .layoutWeight(1);
    }
    .width('100%')
    .padding(14)
    .borderRadius(SleepyShapes.large)
    .backgroundColor(colors(this.isDark).errorContainer);
  }

  /** 无课空态 — 对齐 Android EmptyToday (学期外仅显示学期状态; 学期内显示今日无课) */
  @Builder EmptyToday() {
    Column({ space: 12 }) {
      Image($r('app.media.ic_schedule')).width(48).height(48).fillColor(colors(this.isDark).onSurfaceVariant);
      if (this.weekStatus === SemesterStatus.BEFORE_START) {
        Text($r('app.string.semester_not_started'))
          .fontSize(SleepyTypography.titleMedium.fontSize).lineHeight(SleepyTypography.titleMedium.lineHeight)
          .fontWeight(600).textAlign(TextAlign.Center).fontColor(colors(this.isDark).onSurface);
        Text($r('app.string.today_semester_out_hint'))
          .fontSize(SleepyTypography.bodyMedium.fontSize).lineHeight(SleepyTypography.bodyMedium.lineHeight)
          .textAlign(TextAlign.Center).fontColor(colors(this.isDark).onSurfaceVariant);
      } else if (this.weekStatus === SemesterStatus.AFTER_END) {
        Text($r('app.string.semester_ended'))
          .fontSize(SleepyTypography.titleMedium.fontSize).lineHeight(SleepyTypography.titleMedium.lineHeight)
          .fontWeight(600).textAlign(TextAlign.Center).fontColor(colors(this.isDark).onSurface);
        Text($r('app.string.today_semester_out_hint'))
          .fontSize(SleepyTypography.bodyMedium.fontSize).lineHeight(SleepyTypography.bodyMedium.lineHeight)
          .textAlign(TextAlign.Center).fontColor(colors(this.isDark).onSurfaceVariant);
      } else {
        Text($r('app.string.schedule_no_course_today'))
          .fontSize(SleepyTypography.titleMedium.fontSize).lineHeight(SleepyTypography.titleMedium.lineHeight)
          .fontWeight(600).textAlign(TextAlign.Center).fontColor(colors(this.isDark).onSurface);
        Text($r('app.string.today_no_course'))
          .fontSize(SleepyTypography.bodyMedium.fontSize).lineHeight(SleepyTypography.bodyMedium.lineHeight)
          .textAlign(TextAlign.Center).fontColor(colors(this.isDark).onSurfaceVariant);
      }
    }
    .width('100%')
    .padding(24)
    .alignItems(HorizontalAlign.Center)
    .borderRadius(SleepyShapes.large)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }

  private courseDisplayTime(course: CourseEntity): string {
    return courseTimeString(
      course.startNode, course.step, this.timeJson,
      course.ownTime, course.startTime, course.endTime
    ) ?? '';
  }

  // ── 课程配色 (spec §5) — 统一取色入口 (决策 D3) ──

  /** 持久色相 — CLASSIC 档或查无 → null (走 stableHue 老路径, 渲染零变化) */
  private persistedHueOf(course: CourseEntity): number | null {
    const version: number = this.hueVersion;
    if (version < 0) return null;
    if (this.courseColorMode === COURSE_COLOR_MODE_CLASSIC) return null;
    return CourseHueStore.hueFor(course.groupId);
  }

  /** 同 groupId 的全部课程行 — AUTO 模式按行号散色用 */
  private groupRowsOf(course: CourseEntity): CourseEntity[] {
    return this.courses.filter((c: CourseEntity) => c.groupId === course.groupId);
  }

  /** 课程卡底色 */
  private courseBg(course: CourseEntity): string {
    const neutral: string = colors(this.isDark).secondaryContainer;
    return pickCourseColorWithGroupRows(
      course, this.groupRowsOf(course), this.isDark,
      this.courseColorless, neutral, this.persistedHueOf(course));
  }

  /** 课程卡文字色 — 按底色亮度自适应 (决策 D5-13, 对齐 Android textColorOn) */
  private courseFg(course: CourseEntity): string {
    return textColorOnHex(this.courseBg(course), this.isDark, colors(this.isDark).onSurface);
  }

  /** 自定义时间的课上行开始、下行结束; 按节次的课上行节次、下行时间段 */
  private hasOwnRange(course: CourseEntity): boolean {
    return course.ownTime && course.startTime.trim().length > 0 && course.endTime.trim().length > 0;
  }

  private courseTimeBottom(course: CourseEntity): string {
    return this.hasOwnRange(course) ? course.endTime : this.courseDisplayTime(course);
  }

  /** 节次与时间 */
  @Builder TodayCourseTime(course: CourseEntity) {
    Text(this.hasOwnRange(course) ? course.startTime : course.shortNodeString())
      .fontSize(SleepyTypography.titleSmall.fontSize).lineHeight(SleepyTypography.titleSmall.lineHeight)
      .fontWeight(600).fontColor(this.courseFg(course))
      .maxLines(1);
    if (this.courseTimeBottom(course).length > 0) {
      Text(this.courseTimeBottom(course))
        .fontSize(SleepyTypography.labelSmall.fontSize).lineHeight(SleepyTypography.labelSmall.lineHeight)
        .fontWeight(FontWeight.Medium).fontColor(this.courseFg(course)).opacity(0.8)
        .maxLines(1);
    }
  }

  /** 课名 (最多两行) 与教师·教室 */
  @Builder TodayCourseInfo(course: CourseEntity) {
    Text(course.courseName)
      .fontSize(SleepyTypography.titleMedium.fontSize).lineHeight(SleepyTypography.titleMedium.lineHeight)
      .fontWeight(600).fontColor(this.courseFg(course))
      .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis });
    if (course.teacher.length > 0 || course.room.length > 0) {
      Text(course.teacher.length > 0 && course.room.length > 0
        ? `${course.teacher} · ${course.room}`
        : course.teacher.length > 0 ? course.teacher : course.room)
        .fontSize(SleepyTypography.bodySmall.fontSize).lineHeight(SleepyTypography.bodySmall.lineHeight)
        .fontColor(this.courseFg(course)).opacity(0.8)
        .margin({ top: 4 });
    }
  }

  /** 单独一门课 — 对齐 Android TodayCourseCard: 76vp 时间槽在左, 课名在右 */
  @Builder TodayCourseCard(course: CourseEntity) {
    Row({ space: 12 }) {
      Column() {
        this.TodayCourseTime(course);
      }.width(76).alignItems(HorizontalAlign.Start);

      Column() {
        this.TodayCourseInfo(course);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Top)
    .borderRadius(SleepyShapes.large)
    .backgroundColor(this.courseBg(course))
    .onClick(() => {
      this.detailCourse = course;
    });
  }

  /** 同时段并排的课 — 栏宽放不下左侧时间槽, 时间在上、课名在下, 课名占满整栏 */
  @Builder TodayStackedCourseCard(course: CourseEntity) {
    Column() {
      this.TodayCourseTime(course);
      Column() {
        this.TodayCourseInfo(course);
      }.width('100%').alignItems(HorizontalAlign.Start).margin({ top: 6 });
    }
    .width('100%')
    .padding(10)
    .alignItems(HorizontalAlign.Start)
    .borderRadius(SleepyShapes.large)
    .backgroundColor(this.courseBg(course))
    .onClick(() => {
      this.detailCourse = course;
    });
  }
}

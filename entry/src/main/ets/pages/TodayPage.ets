/**
 * TodayPage — 今日课表
 * 完整翻译 TodayScreen.kt (277L)
 * 保留：TodayHeader + EmptyToday + TodayCourseCard + Stat + pickCourseColor
 */
import { CourseEntity, TimeTableEntity, pickCourseColorWithGroupRows, courseTimeString } from '../model/ScheduleData';
import { router } from '@kit.ArkUI';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils, SemesterStatus } from '../utils/DateUtils';
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { AppPrefs } from '../utils/AppPrefs';
import { KEY_NEAREST_BUSY_DAY, readPrefWithoutContext } from '../utils/AppPrefs';
import { getHolidayTransfers, STORAGE_KEY_HOLIDAY_TRANSFERS } from '../utils/AppPrefs';
import { WeekDisplayContext, WeekDisplayResolver, HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { fmtTransferDate, HolidayTransferOps } from '../utils/HolidayTransferOps';
import { CourseHueStore, STORAGE_KEY_COURSE_HUE_VERSION, COURSE_COLOR_MODE_CLASSIC, textColorOnHex } from '../utils/CourseColorUtil';
import {
  STORAGE_KEY_COURSE_COLORLESS, STORAGE_KEY_COURSE_COLOR_MODE, STORAGE_KEY_COURSE_COLOR_SEED
} from '../utils/AppPrefs';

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
  @State table: TimeTableEntity | null = null;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  // ── 课程配色三档 (spec §5) — 与 Android TodayScreen 同源 ──
  @StorageProp(STORAGE_KEY_COURSE_COLOR_MODE) courseColorMode: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_SEED) courseColorSeed: number = -1;
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  @StorageProp(STORAGE_KEY_COURSE_HUE_VERSION) hueVersion: number = 0;
  private currentThemeKey: string = 'default';


  private repo: ScheduleRepository | null = null;
  private unsubscribeTables: (() => void) | null = null;
  private unsubscribeCourses: (() => void) | null = null;
  private observedTableId: number = -1;  // 跟踪当前观察的表格 ID，避免重复解绑/重绑

  // ── issue#44 调课映射 — 对齐 Android TodayScreen courseDateFor 口径 (:69-76) ──
  private transfers: HolidayTransferEntry[] = [];
  @StorageProp(STORAGE_KEY_HOLIDAY_TRANSFERS) @Watch('onTransfersChanged') transfersVersion: number = 0;

  aboutToDisappear(): void {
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

    // 重新订阅观察者（observeAllTables 立即推送，异步更新 courses）
    if (this.repo) {
      this.unsubscribeTables = this.repo.observeAllTables((tables: TimeTableEntity[]) => {
        this.table = tables.find(t => t.isDefault) ?? tables[0] ?? null;
        const newTableId = this.table ? this.table.id : -1;
        // 解绑旧 courses 观察者（若有且 tableId 变化）
        if (newTableId !== this.observedTableId && this.unsubscribeCourses) {
          this.unsubscribeCourses();
          this.unsubscribeCourses = null;
        }
        // 重新订阅 courses 观察者 — 即使 tableId 未变也必须重建，
        // 因为 aboutToDisappear 已经解绑了旧观察者
        if (this.table) {
          this.observedTableId = newTableId;
          this.timeJson = this.table.timeJson;
          this.transfers = getHolidayTransfers(getContext(this), this.table.id);
          this.todayWeek = DateUtils.currentWeek(this.table.startDate, this.todayDate);
          // 仅当 tableId 变化或 unsubscribeCourses 为 null（已被解绑）时才重新订阅
          if (newTableId !== this.observedTableId || !this.unsubscribeCourses) {
            this.unsubscribeCourses = this.repo!.observeCourses(this.table.id, (allCourses: CourseEntity[]) => {
              this.applyTodayCourses(allCourses);
            });
          }
        } else {
          this.courses = [];
        }
      });
    }
  }

  async aboutToAppear(): Promise<void> {
    try {
      const db = await SleepyDatabase.init(getContext(this));
      await AppPrefs.init(getContext(this));

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      this.repo = new ScheduleRepository(db);
      // 冷启动刷新持久色相快照 (对齐 Android CourseHueStore.start 的首载)
      await this.repo.refreshCourseHueSnapshot();
      const tables = await this.repo.getAllTables();
      this.table = tables.find(t => t.isDefault) ?? tables[0] ?? null;
      if (!this.table) return;
      this.timeJson = this.table.timeJson;
      this.transfers = getHolidayTransfers(getContext(this), this.table.id);

      this.todayDate = new Date();
      this.todayDay = DateUtils.todayDayOfWeek(this.todayDate);
      this.todayWeek = DateUtils.currentWeek(this.table.startDate, this.todayDate);

      await this.refreshTodayCourses();
      // 记录当前观察的 tableId，避免重复解绑/重绑
      this.observedTableId = this.table.id;
      this.unsubscribeTables = this.repo.observeAllTables((tables: TimeTableEntity[]) => {
        this.table = tables.find(t => t.isDefault) ?? tables[0] ?? null;
        const newTableId = this.table ? this.table.id : -1;
        // 仅当表格真正变化时才重建 courses 观察者
        if (newTableId !== this.observedTableId) {
          this.observedTableId = newTableId;
          if (this.unsubscribeCourses) {
            this.unsubscribeCourses();
            this.unsubscribeCourses = null;
          }
          if (this.table) {
            this.timeJson = this.table.timeJson;
            this.transfers = getHolidayTransfers(getContext(this), this.table.id);
            this.todayWeek = DateUtils.currentWeek(this.table.startDate, this.todayDate);
            // observeCourses 内部立即推送一次当前数据 — 无需额外调用 refreshTodayCourses
            this.unsubscribeCourses = this.repo!.observeCourses(this.table.id, (allCourses: CourseEntity[]) => {
              this.applyTodayCourses(allCourses);
            });
          } else {
            this.courses = [];
          }
        }
      });
    } catch (e) {
      console.error('TodayPage: loadData failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  /**
   * 重算 WeekDisplayResolver 上下文 — 对齐 Android ScheduleViewModel.loadCourses /
   * recalculateWeekDisplay 的 resolve 调用。
   * enabled 走 AppPrefs 已导出的 readPrefWithoutContext(KEY_NEAREST_BUSY_DAY, false)
   * (AppPrefs.ets 尚无 getNearestBusyDay 具名函数, 本任务一行不改 AppPrefs)。
   */
  /** 本地化星期名 — day_names 数组资源, 对齐 Android DateUtils.localizedDay */
  private localDayName(day: number): string {
    if (day < 1 || day > 7) {
      return '';
    }
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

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
      return;
    }
    const todayStr: string = fmtTransferDate(this.todayDate);
    const courseDateStr: string | null =
      HolidayTransferOps.courseDateForDate(todayStr, this.transfers);
    let courseDate: Date = this.todayDate;
    if (courseDateStr !== null) {
      const p: string[] = courseDateStr.split('-');
      courseDate = new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]));
    }
    this.todayWeek = DateUtils.currentWeek(this.table.startDate, courseDate);
    this.refreshWeekDisplay(this.table, allCourses, courseDate);
    this.courses = HolidayTransferOps.coursesForDate(
      todayStr, this.table.startDate, this.table.maxWeek, allCourses, this.transfers)
      .sort((a, b) => a.startNode - b.startNode);
  }

  /** 映射广播 — 对齐 Android ScheduleViewModel.refreshTransfer (:742-746) */
  private onTransfersChanged(): void {
    this.refreshTodayCourses();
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
    Column() {
      if (this.errorMessage) {
        Text(this.errorMessage).fontSize(13).fontColor(colors(this.isDark).error).padding(16);
      }
      if (!this.table) {
        Column() {
          Text('📭').fontSize(48);
          Text($r('app.string.pg_no_course_yet')).fontSize(15)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 12 });
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center);
      } else {
        Scroll() {
          Column({ space: 16 }) {
            this.TodayHeader();
            if (this.courses.length === 0) {
              this.EmptyToday();
            } else {
              Row() {
                Text($r('app.string.pg_today_courses'))
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(colors(this.isDark).onSurface);
                Blank();
                Text($r('app.string.n_periods', this.courses.length))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }
              .width('100%')
              .padding({ left: 16, right: 16 });

              ForEach(this.courses, (course: CourseEntity) => {
                this.TodayCourseCard(course);
              }, (course: CourseEntity) => `${course.id}`);
            }
          }
          .width('100%')
          .padding({ bottom: 32 });
        }
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  // ── TodayHeader (Kotlin: TodayHeader composable) ──
  @Builder TodayHeader() {
    Column() {
      Text($r('app.string.today_today'))
        .fontSize(12).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurfaceVariant);
      Row() {
        Text($r('app.string.month_day_format', this.todayDate.getMonth() + 1, this.todayDate.getDate()))
          .fontSize(24).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
        Text(this.localDayName(this.todayDay))
          .fontSize(16).fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ left: 8, bottom: 4 });
      }.margin({ top: 6 });

      Row({ space: 12 }) {
        // 学期外: 周次 chip 换学期状态, 不再显示误导性的"第 1 周" (Android TodayHeader 同款)
        if (this.weekStatus === SemesterStatus.BEFORE_START) {
          this.Stat($r('app.string.semester_not_started'), colors(this.isDark).secondaryContainer, colors(this.isDark).onSecondaryContainer);
        } else if (this.weekStatus === SemesterStatus.AFTER_END) {
          this.Stat($r('app.string.semester_ended'), colors(this.isDark).secondaryContainer, colors(this.isDark).onSecondaryContainer);
        } else {
          this.Stat($r('app.string.schedule_week_prefix', this.displayWeek), colors(this.isDark).primaryContainer, colors(this.isDark).onPrimaryContainer);
        }
        this.Stat(
          this.courses.length === 0 ? $r('app.string.no_course') : $r('app.string.n_course_periods', this.courses.length),
          colors(this.isDark).tertiaryContainer,
          colors(this.isDark).onTertiaryContainer
        );
      }.margin({ top: 8 });
    }
    .width('100%').padding(16).borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .margin({ left: 16, right: 16, top: 16 });
  }

  // ── Stat chip (Kotlin: Stat composable) ──
  @Builder Stat(label: ResourceStr, bg: string, fg: string) {
    Text(label)
      .fontSize(12).fontWeight(FontWeight.Medium).fontColor(fg)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12).backgroundColor(bg);
  }

  // ── EmptyToday (Kotlin: EmptyToday composable) ──
  @Builder EmptyToday() {
    Column({ space: 12 }) {
      SymbolGlyph($r('sys.symbol.clock'))
        .fontSize(48)
        .fontColor([colors(this.isDark).onSurfaceVariant]);
      Text($r('app.string.schedule_no_course_today'))
        .fontSize(16).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface);
      Text($r('app.string.today_no_course'))
        .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
    }
    .width('90%').padding(32).borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .justifyContent(FlexAlign.Center);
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

  // ── TodayCourseCard (Kotlin: TodayCourseCard composable) ──
  @Builder TodayCourseCard(course: CourseEntity) {
    Row({ space: 12 }) {
      // 时间槽 — 固定宽度 76vp
      Column() {
        Text(course.shortNodeString())
          .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.courseFg(course));
        if (this.courseDisplayTime(course).length > 0) {
          Text(this.courseDisplayTime(course))
            .fontSize(11).fontColor(this.courseFg(course)).opacity(0.72)
            .maxLines(1);
        }
      }.width(76).alignItems(HorizontalAlign.Start);

      // 课程信息
      Column() {
        Text(course.courseName)
          .fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.courseFg(course))
          .maxLines(2);
        if (course.teacher.length > 0 || course.room.length > 0) {
          Text(course.teacher.length > 0 && course.room.length > 0
            ? `${course.teacher} · ${course.room}`
            : course.teacher.length > 0 ? course.teacher : course.room)
            .fontSize(12).fontColor(this.courseFg(course)).opacity(0.72)
            .margin({ top: 4 });
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
    }
    .width('90%').padding(12).borderRadius(16)
    .backgroundColor(this.courseBg(course))
    .onClick(() => {
      router.pushUrl({ url: 'pages/AddCoursePage', params: { editingCourseId: course.id, tableId: course.tableId } });
    });
  }
}
/**
 * TodayPage — 今日课表
 * 完整翻译 TodayScreen.kt (277L)
 * 保留：TodayHeader + EmptyToday + TodayCourseCard + Stat + pickCourseColor
 */
import { CourseEntity, TimeTableEntity, pickCourseColor, courseTimeString } from '../model/ScheduleData';
import { router } from '@kit.ArkUI';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { AppPrefs } from '../utils/AppPrefs';

@Reusable
@Component
export struct TodayPage {
  @State courses: CourseEntity[] = [];
  @State todayWeek: number = 1;
  @State todayDay: number = 1;
  @State todayDate: Date = new Date();
  @State timeJson: string = '';
  @State table: TimeTableEntity | null = null;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';


  private repo: ScheduleRepository | null = null;
  private unsubscribeTables: (() => void) | null = null;
  private unsubscribeCourses: (() => void) | null = null;
  private observedTableId: number = -1;  // 跟踪当前观察的表格 ID，避免重复解绑/重绑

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
          this.todayWeek = DateUtils.currentWeek(this.table.startDate, this.todayDate);
          // 仅当 tableId 变化或 unsubscribeCourses 为 null（已被解绑）时才重新订阅
          if (newTableId !== this.observedTableId || !this.unsubscribeCourses) {
            this.unsubscribeCourses = this.repo!.observeCourses(this.table.id, (allCourses: CourseEntity[]) => {
              this.courses = allCourses
                .filter(c => c.day === this.todayDay && c.inWeek(this.todayWeek))
                .sort((a, b) => a.startNode - b.startNode);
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
      const tables = await this.repo.getAllTables();
      this.table = tables.find(t => t.isDefault) ?? tables[0] ?? null;
      if (!this.table) return;
      this.timeJson = this.table.timeJson;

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
            this.todayWeek = DateUtils.currentWeek(this.table.startDate, this.todayDate);
            // observeCourses 内部立即推送一次当前数据 — 无需额外调用 refreshTodayCourses
            this.unsubscribeCourses = this.repo!.observeCourses(this.table.id, (allCourses: CourseEntity[]) => {
              this.courses = allCourses
                .filter(c => c.day === this.todayDay && c.inWeek(this.todayWeek))
                .sort((a, b) => a.startNode - b.startNode);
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

  private async refreshTodayCourses(): Promise<void> {
    if (!this.repo || !this.table) {
      this.courses = [];
      return;
    }
    const allCourses = await this.repo.getCourses(this.table.id);
    this.courses = allCourses
      .filter(c => c.day === this.todayDay && c.inWeek(this.todayWeek))
      .sort((a, b) => a.startNode - b.startNode);
  }

  build() {
    Column() {
      if (this.errorMessage) {
        Text(this.errorMessage).fontSize(13).fontColor(colors(this.isDark).error).padding(16);
      }
      if (!this.table) {
        Column() {
          Text('📭').fontSize(48);
          Text('还没有课').fontSize(15)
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
                Text('今日课程')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(colors(this.isDark).onSurface);
                Blank();
                Text(`${this.courses.length} 门课`)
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
        Button('添加课程')
          .width('90%').height(44).margin({ bottom: 12 })
          .fontColor(colors(this.isDark).onPrimary).backgroundColor(colors(this.isDark).primary)
          .borderRadius(16)
          .onClick(() => {
            router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: this.table?.id ?? 0 } });
          });
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  // ── TodayHeader (Kotlin: TodayHeader composable) ──
  @Builder TodayHeader() {
    Column() {
      Text('今天')
        .fontSize(12).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurfaceVariant);
      Row() {
        Text(`${this.todayDate.getMonth() + 1}月${this.todayDate.getDate()}日`)
          .fontSize(24).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
        Text(DateUtils.chineseDay(this.todayDay))
          .fontSize(16).fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ left: 8, bottom: 4 });
      }.margin({ top: 6 });

      Row({ space: 12 }) {
        this.Stat(`第 ${this.todayWeek} 周`, colors(this.isDark).primaryContainer, colors(this.isDark).onPrimaryContainer);
        this.Stat(
          this.courses.length === 0 ? '今天没课' : `${this.courses.length} 门课`,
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
  @Builder Stat(label: string, bg: string, fg: string) {
    Text(label)
      .fontSize(12).fontWeight(FontWeight.Medium).fontColor(fg)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12).backgroundColor(bg);
  }

  // ── EmptyToday (Kotlin: EmptyToday composable) ──
  @Builder EmptyToday() {
    Column({ space: 12 }) {
      Text('🕐').fontSize(48);
      Text('今天没有课')
        .fontSize(16).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface);
      Text('好好休息吧')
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

  // ── TodayCourseCard (Kotlin: TodayCourseCard composable) ──
  @Builder TodayCourseCard(course: CourseEntity) {
    Row({ space: 12 }) {
      // 时间槽 — 固定宽度 76vp
      Column() {
        Text(course.shortNodeString())
          .fontSize(16).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
        if (this.courseDisplayTime(course).length > 0) {
          Text(this.courseDisplayTime(course))
            .fontSize(11).fontColor(colors(this.isDark).onSurface).opacity(0.72)
            .maxLines(1);
        }
      }.width(76).alignItems(HorizontalAlign.Start);

      // 课程信息
      Column() {
        Text(course.courseName)
          .fontSize(16).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface)
          .maxLines(2);
        if (course.teacher.length > 0 || course.room.length > 0) {
          Text(course.teacher.length > 0 && course.room.length > 0
            ? `${course.teacher} · ${course.room}`
            : course.teacher.length > 0 ? course.teacher : course.room)
            .fontSize(12).fontColor(colors(this.isDark).onSurface).opacity(0.72)
            .margin({ top: 4 });
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
    }
    .width('90%').padding(12).borderRadius(16)
    .backgroundColor(pickCourseColor(course, this.isDark))
    .onClick(() => {
      router.pushUrl({ url: 'pages/AddCoursePage', params: { editingCourseId: course.id, tableId: course.tableId } });
    });
  }
}
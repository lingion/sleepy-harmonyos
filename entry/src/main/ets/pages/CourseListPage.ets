/**
 * CourseListPage — 课程清单
 *
 * 对齐 Android CourseListScreen.kt (140L):
 *   - 课程卡先按 (课程名, 老师) 归组; 同名不同老师是两张独立的卡
 *   - 同一张卡内部再按上课地点(room)分组, 避免不同地点混在同一行
 *   - 每个地点单独列出该地点的全部上课安排: 「星期 · 节次 (起-止周)」
 *   - 点击某门课 → 进入编辑页(AddCoursePage), 可删除
 *
 * 与 Android 的差异:
 *   - Android 只列当前选中课表的课程, 鸿蒙端同样只列当前选中课表(默认表优先),
 *     不跨表罗列(跨表罗列在 HarmonyOS 上没有对应的"当前课表"概念, 会误导用户)
 *   - Android 的课程卡不可点; 鸿蒙端按 brief 要求做成"点击进入编辑 + 可删除",
 *     删除走 repo.deleteCourseGroup(与 AddCoursePage 的删除语义一致)
 *
 * 文案口径沿用 Android strings.xml:
 *   course_list_title = 课程清单
 *   course_list_subtitle = 当前课表的全部课程
 *   course_list_empty = 当前课表还没有课程
 *   course_list_arrangements = %1$d个上课安排
 *   course_week_range = %1$s (%2$d-%3$d周)
 *   day_short_1..7 = 一..日
 *   course_period_range = %1$d-%2$d节
 */
import { router, promptAction } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';

/** 一个上课地点下的安排 */
class CourseLocationGroup {
  room: string = '';
  rows: CourseEntity[] = [];

  constructor(room: string = '', rows: CourseEntity[] = []) {
    this.room = room;
    this.rows = rows;
  }
}

/** 一门课(按 课程名 + 老师 归组) */
class CourseGroup {
  name: string = '';
  teacher: string = '';
  locations: CourseLocationGroup[] = [];

  constructor(name: string = '', teacher: string = '', locations: CourseLocationGroup[] = []) {
    this.name = name;
    this.teacher = teacher;
    this.locations = locations;
  }
}

// 星期短名不再硬编码 — 走 day_short_1..7 字符串资源 (对齐 Android R.string.day_short_N)

@Entry
@Component
struct CourseListPage {
  @State groups: CourseGroup[] = [];
  @State tableName: string = '';
  @State loaded: boolean = false;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.reload();
      this.loaded = true;
    } catch (e) {
      console.error('CourseListPage: load failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  private async reload(): Promise<void> {
    if (!this.repo) return;
    const tables: TimeTableEntity[] = await this.repo.getAllTables();
    if (tables.length === 0) {
      this.groups = [];
      this.tableName = '';
      return;
    }
    const def: TimeTableEntity | undefined = tables.find((t: TimeTableEntity) => t.isDefault);
    const table: TimeTableEntity = def ?? tables[0];
    this.tableName = table.name;
    const courses: CourseEntity[] = await this.repo.getCourses(table.id);
    this.groups = CourseListPage.groupCourses(courses);
  }

  /**
   * Android 的 groupBy { courseName.ifBlank { groupId } to teacher.trim() } →
   * 再 groupBy { room.trim() }, 最后按课程名排序。
   * ArkTS 没有 groupBy, 这里手写等价逻辑。
   */
  private static groupCourses(courses: CourseEntity[]): CourseGroup[] {
    // 第一层: (课程名, 老师) → 课程列表
    const byNameTeacher: Map<string, CourseEntity[]> = new Map<string, CourseEntity[]>();
    const nameOrder: string[] = [];
    for (const c of courses) {
      const rawName: string = c.courseName.length > 0 ? c.courseName : c.groupId;
      const teacher: string = c.teacher.trim();
      const key: string = `${rawName}\u0000${teacher}`;
      let bucket: CourseEntity[] | undefined = byNameTeacher.get(key);
      if (bucket === undefined) {
        bucket = [];
        byNameTeacher.set(key, bucket);
        nameOrder.push(key);
      }
      bucket.push(c);
    }

    const groups: CourseGroup[] = [];
    for (const key of nameOrder) {
      const rows: CourseEntity[] | undefined = byNameTeacher.get(key);
      if (rows === undefined || rows.length === 0) continue;
      const first: CourseEntity = rows[0];
      const displayName: string = first.courseName.length > 0 ? first.courseName : key.split('\u0000')[0];

      // 第二层: 地点
      const byRoom: Map<string, CourseEntity[]> = new Map<string, CourseEntity[]>();
      for (const c of rows) {
        const room: string = c.room.trim();
        let bucket: CourseEntity[] | undefined = byRoom.get(room);
        if (bucket === undefined) {
          bucket = [];
          byRoom.set(room, bucket);
        }
        bucket.push(c);
      }
      const locations: CourseLocationGroup[] = [];
      const roomKeys: string[] = Array.from(byRoom.keys());
      roomKeys.sort((a: string, b: string): number => (a < b ? -1 : (a > b ? 1 : 0)));
      for (const room of roomKeys) {
        const bucket: CourseEntity[] | undefined = byRoom.get(room);
        if (bucket === undefined) continue;
        locations.push(new CourseLocationGroup(room, bucket));
      }
      groups.push(new CourseGroup(displayName, first.teacher, locations));
    }

    // 按课程名排序(Android: compareBy(String.CASE_INSENSITIVE_ORDER))
    groups.sort((a: CourseGroup, b: CourseGroup): number => {
      const x: string = a.name.toLowerCase();
      const y: string = b.name.toLowerCase();
      if (x < y) return -1;
      if (x > y) return 1;
      return 0;
    });
    return groups;
  }

  // ── 交互 ────────────────────────────────────────────────────────────

  private editCourse(course: CourseEntity): void {
    router.pushUrl({
      url: 'pages/AddCoursePage',
      params: { editingCourseId: course.id, tableId: course.tableId }
    });
  }

  private showDeleteDialog(course: CourseEntity): void {
    AlertDialog.show({
      title: getContext(this).resourceManager.getStringSync($r('app.string.delete_course')),
      message: getContext(this).resourceManager.getStringSync($r('app.string.pg_delete_course_msg', course.courseName)),
      primaryButton: {
        value: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
        action: () => { }
      },
      secondaryButton: {
        value: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
        action: () => { this.deleteCourse(course); }
      }
    });
  }

  private async deleteCourse(course: CourseEntity): Promise<void> {
    if (!this.repo) return;
    try {
      if (course.groupId.length > 0) {
        await this.repo.deleteCourseGroup(course.tableId, course.groupId);
      } else {
        await this.repo.deleteCourse(course.id);
      }
      await this.reload();
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_deleted')) });
    } catch (e) {
      console.error('CourseListPage: delete failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_delete_failed')) });
    }
  }

  // ── 展示辅助 ────────────────────────────────────────────────────────

  /** Android: row.shortNodeString(context) — ownTime 显示起止时间, 否则「起-止节」 */
  private nodeLabel(course: CourseEntity): string {
    if (course.ownTime && course.startTime.length > 0 && course.endTime.length > 0) {
      return `${course.startTime}-${course.endTime}`;
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.course_period_range', course.startNode, course.startNode + course.step - 1));
  }

  private dayLabel(day: number): string {
    // 星期短名走 day_short_1..7 字符串资源, 对齐 Android R.string.day_short_N
    if (day < 1 || day > 7) {
      day = 1;
    }
    return getContext(this).resourceManager.getStringByNameSync('day_short_' + String(day));
  }

  private weekLabel(course: CourseEntity): string {
    return getContext(this).resourceManager.getStringSync($r('app.string.course_week_range', this.nodeLabel(course), course.startWeek, course.endWeek));
  }

  build() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.course_list_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      if (!this.loaded) {
        Column() {
          Text($r('app.string.pg_loading')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else if (this.groups.length === 0) {
        Column() {
          Text($r('app.string.course_list_empty')).fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant);
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else {
        Scroll() {
          Column({ space: 12 }) {
            if (this.errorMessage.length > 0) {
              Text(this.errorMessage).fontSize(13)
                .fontColor(colors(this.isDark).onErrorContainer).padding(12).width('100%')
                .borderRadius(16).backgroundColor(colors(this.isDark).errorContainer);
            }

            Text(this.tableName.length > 0 ? $r('app.string.pg_all_courses_of', this.tableName) : $r('app.string.course_list_subtitle'))
              .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%').padding({ left: 4 });

            ForEach(this.groups, (group: CourseGroup) => {
              this.GroupCard(group);
            }, (group: CourseGroup) => group.name + '\u0000' + group.teacher);
          }
          .width('100%').padding({ left: 16, right: 16, bottom: 32 });
        }
        .layoutWeight(1).width('100%').scrollBar(BarState.Off);
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder GroupCard(group: CourseGroup) {
    Column({ space: 8 }) {
      Text(group.name.length > 0 ? group.name : $r('app.string.course_detail_title'))
        .fontSize(16).fontWeight(FontWeight.Bold)
        .fontColor(colors(this.isDark).onSurface)
        .width('100%');

      if (group.teacher.length > 0) {
        Row() {
          Image($r('sys.symbol.person'))
            .width(14).height(14).fillColor(colors(this.isDark).onSurfaceVariant);
          Text(group.teacher).fontSize(13)
            .fontColor(colors(this.isDark).onSurface).margin({ left: 6 });
        }.width('100%');
      }

      ForEach(group.locations, (location: CourseLocationGroup) => {
        Column({ space: 2 }) {
          if (location.room.length > 0) {
            Row() {
              Image($r('sys.symbol.folder'))
                .width(14).height(14).fillColor(colors(this.isDark).onSurfaceVariant);
              Text(location.room).fontSize(13)
                .fontColor(colors(this.isDark).onSurface).margin({ left: 6 });
            }.width('100%');
          }
          Text($r('app.string.course_list_arrangements', location.rows.length))
            .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%').margin({ top: 2 });

          ForEach(location.rows, (row: CourseEntity) => {
            Row() {
              Image($r('sys.symbol.clock'))
                .width(12).height(12).fillColor(colors(this.isDark).onSurfaceVariant);
              Text(`${this.dayLabel(row.day)} · ${this.weekLabel(row)}`)
                .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                .margin({ left: 4 }).layoutWeight(1);
              Image($r('sys.symbol.trash'))
                .width(14).height(14).fillColor(colors(this.isDark).error)
                .onClick(() => { this.showDeleteDialog(row); });
            }.width('100%').padding({ top: 4, bottom: 4 });
          }, (row: CourseEntity) => `row-${row.id}`);
        }.width('100%');
      });
    }
    .width('100%').padding(16).borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .alignItems(HorizontalAlign.Start);
  }
}

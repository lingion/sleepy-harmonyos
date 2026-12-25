/**
 * CourseListPage — 课程清单
 *
 * 对齐 Android CourseListScreen.kt:
 *   - 课程卡只按课程名聚合; 同名课的不同老师和教室合并在同一张卡
 *   - 共享同一老师和教室时只在卡头显示一次, 否则每条安排内联显示
 *   - 每条安排显示: 「星期 · 节次 (起-止周)」
 *   - Android 课程卡只读, 不提供点击编辑和删除入口
 *
 * 选表口径: Android state.selectedTableId 由 ScheduleViewModel.kt:373-383 决定
 * (偏好表优先 → 默认表 → 首表), 本页 reload 同口径。
 * 排序: Android compareBy(String.CASE_INSENSITIVE_ORDER) 是 Java 逐字符
 * 先 toUpperCase 再 toLowerCase 的双向比较(locale 无关); 本页逐字符同算法实现。
 *
 * 文案口径沿用 Android strings.xml (kt:87-90 用户定令: course_list_subtitle 键保留
 * 六 locale 契约锁, 仅 UI 不再渲染副标题行):
 *   course_list_title = 课程清单
 *   course_list_subtitle = 当前课表的全部课程
 *   course_list_empty = 当前课表还没有课程
 *   course_list_arrangements = %1$d个上课安排
 *   course_week_range = %1$s (%2$d-%3$d周)
 *   day_short_1..7 = 一..日
 *   course_period_range = %1$d-%2$d节
 */
import { router } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { PageStateView } from '../components/PageStateView';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';

/** 一门课(按课程名聚合) */
class CourseGroup {
  name: string = '';
  rows: CourseEntity[] = [];

  constructor(name: string = '', rows: CourseEntity[] = []) {
    this.name = name;
    this.rows = rows;
  }

  get sharedTeacherAndRoom(): boolean {
    const first: CourseEntity = this.rows[0];
    return this.rows.every((row: CourseEntity): boolean =>
      row.teacher.trim() === first.teacher.trim() && row.room.trim() === first.room.trim());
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
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private repo: ScheduleRepository | null = null;
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    await this.load();
  }

  private async load(): Promise<void> {
    this.errorMessage = '';
    try {
      await AppPrefs.init(getContext(this));
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.reload();
      this.loaded = true;
    } catch (e) {
      console.error('CourseListPage: load failed', e);
      this.errorMessage = getContext(this).resourceManager.getStringSync($r('app.string.pg_op_failed'));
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
    const selectedId: number | null = AppPrefs.getCurrentTableId();
    const def: TimeTableEntity | undefined = tables.find((t: TimeTableEntity) => t.id === selectedId)
      ?? tables.find((t: TimeTableEntity) => t.isDefault);
    const table: TimeTableEntity = def ?? tables[0];
    this.tableName = table.name;
    const courses: CourseEntity[] = await this.repo.getCourses(table.id);
    this.groups = CourseListPage.groupCourses(courses);
  }

  /** Android groupBy { courseName.ifBlank { groupId } }, 再按课程名排序。 */
  private static groupCourses(courses: CourseEntity[]): CourseGroup[] {
    const byName: Map<string, CourseEntity[]> = new Map<string, CourseEntity[]>();
    const nameOrder: string[] = [];
    for (const c of courses) {
      const rawName: string = c.courseName.trim().length > 0 ? c.courseName : c.groupId;
      let bucket: CourseEntity[] | undefined = byName.get(rawName);
      if (bucket === undefined) {
        bucket = [];
        byName.set(rawName, bucket);
        nameOrder.push(rawName);
      }
      bucket.push(c);
    }

    const groups: CourseGroup[] = [];
    for (const name of nameOrder) {
      const rows: CourseEntity[] | undefined = byName.get(name);
      if (rows === undefined || rows.length === 0) continue;
      groups.push(new CourseGroup(name, rows));
    }

    // 按课程名排序 — Java String.CASE_INSENSITIVE_ORDER 等价(逐字符双向折叠)
    groups.sort((a: CourseGroup, b: CourseGroup): number =>
      CourseListPage.caseInsensitiveCompare(a.name, b.name));
    return groups;
  }

  /**
   * Java String.CASE_INSENSITIVE_ORDER 逐字符算法:
   * 先 toUpperCase 比较, 相等再 toLowerCase 比较; 长度差兜底。
   */
  private static caseInsensitiveCompare(a: string, b: string): number {
    const len: number = Math.min(a.length, b.length);
    for (let i = 0; i < len; i++) {
      const ua: string = a.charAt(i).toUpperCase();
      const ub: string = b.charAt(i).toUpperCase();
      if (ua !== ub) {
        const la: string = ua.toLowerCase();
        const lb: string = ub.toLowerCase();
        if (la !== lb) {
          return la < lb ? -1 : 1;
        }
      }
    }
    if (a.length === b.length) {
      return 0;
    }
    return a.length < b.length ? -1 : 1;
  }

  // ── 展示辅助 ────────────────────────────────────────────────────────

  /** Android: row.shortNodeString(context) — ownTime 显示起止时间, 否则「起-止节」 */
  private nodeLabel(course: CourseEntity): string {
    if (course.ownTime && course.startTime.length > 0 && course.endTime.length > 0) {
      return `${course.startTime}-${course.endTime}`;
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.course_period_range').id, course.startNode, course.startNode + course.step - 1);
  }

  private dayLabel(day: number): string {
    // 星期短名走 day_short_1..7 字符串资源, 对齐 Android R.string.day_short_N
    if (day < 1 || day > 7) {
      day = 1;
    }
    return getContext(this).resourceManager.getStringByNameSync('day_short_' + String(day));
  }

  private weekLabel(course: CourseEntity): string {
    return getContext(this).resourceManager.getStringSync($r('app.string.course_week_range').id, this.nodeLabel(course), course.startWeek, course.endWeek);
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.course_list_title'),
        onBack: (): void => {
          router.back();
        },
        content: (): void => {
          this.PageBody();
        },
        contentOffsetY: this.scrollY
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder PageBody() {
    Column() {

      if (!this.loaded) {
        Column() {
          if (this.errorMessage.length > 0) {
            PageStateView({ message: this.errorMessage, retryable: true, onRetry: (): void => { this.load(); } });
          } else {
            PageStateView({ loading: true, message: $r('app.string.pg_loading') });
          }
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else if (this.groups.length === 0) {
        Column() {
          PageStateView({ message: $r('app.string.course_list_empty') });
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else {
        Scroll(this.scroller) {
          Column({ space: 12 }) {
            if (this.errorMessage.length > 0) {
              Text(this.errorMessage).fontSize(12)
                .fontColor(colors(this.isDark).onErrorContainer).padding(12).width('100%')
                .borderRadius(16).backgroundColor(colors(this.isDark).errorContainer);
            }

            ForEach(this.groups, (group: CourseGroup) => {
              this.GroupCard(group);
            }, (group: CourseGroup) => group.name);
          }
          .width('100%').padding({ left: 16, right: 16, top: 8, bottom: 24 });
        }
        .align(Alignment.TopStart)
        .layoutWeight(1).width('100%').scrollBar(BarState.Off)
          .onDidScroll((): void => {
            this.scrollY = this.scroller.currentOffset().yOffset;
          });
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder GroupCard(group: CourseGroup) {
    Column({ space: 8 }) {
      Text(group.name.length > 0 ? group.name : $r('app.string.course_detail_title'))
            .fontSize(16).lineHeight(24).fontWeight(600)
        .fontColor(colors(this.isDark).onSurface)
        .width('100%');

      if (group.sharedTeacherAndRoom) {
        this.TeacherAndRoom(group.rows[0]);
      }

      Text(getContext(this).resourceManager.getStringSync($r('app.string.course_list_arrangements').id, group.rows.length))
        .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%');

      Column({ space: group.sharedTeacherAndRoom ? 2 : 8 }) {
            ForEach(group.rows, (row: CourseEntity, index: number) => {
          Column({ space: 2 }) {
            this.ArrangementRow(row);
            if (!group.sharedTeacherAndRoom) {
              Column() {
                this.TeacherAndRoom(row);
              }.padding({ left: 16 });
            }
          }
        }, (row: CourseEntity, index: number) => `row-${row.id}-${index}`);
      }
    }
    .width('100%').padding(16)
    // kt CourseListScreen.kt:101 — glass FlClashGlassShape(26) / classic shapes.large 16
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 16)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .alignItems(HorizontalAlign.Start);
  }

  @Builder TeacherAndRoom(row: CourseEntity) {
    if (row.teacher.trim().length > 0) {
      this.MetaRow($r('app.media.ic_person'), row.teacher.trim());
    }
    if (row.room.trim().length > 0) {
      this.MetaRow($r('app.media.ic_location_on'), row.room.trim());
    }
  }

  @Builder MetaRow(icon: Resource, text: string) {
    Row() {
      Image(icon)
        .width(14).height(14).fillColor(colors(this.isDark).onSurfaceVariant);
      Text(text).fontSize(12).lineHeight(16)
        .fontColor(colors(this.isDark).onSurface).margin({ left: 6 }).layoutWeight(1);
    }
    .width('100%').alignItems(VerticalAlign.Top)
  }

  @Builder ArrangementRow(row: CourseEntity) {
    Row() {
      Image($r('app.media.ic_class'))
        .width(12).height(12).fillColor(colors(this.isDark).onSurfaceVariant);
      Text(`${this.dayLabel(row.day)} · ${this.weekLabel(row)}`)
        .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ left: 4 }).layoutWeight(1);
    }
    .width('100%')
  }
}

import { CourseEntity, TimeSlotRow, pickCourseColor } from '../model/ScheduleData';
import { SleepyTypography, colors } from '../theme/Theme';
import { courseTimeString, courseTimeParts } from '../utils/TimeTableUtils';
import { DateUtils } from '../utils/DateUtils';

// ─── Layout constants (mirror Android, all in vp) ────────
const HEAD_H: number = 52;
const TIME_W: number = 68;
const SLOT_H: number = 52;
const GAP_H: number = 4;
const GAP_W: number = 5;
const ROW_H: number = SLOT_H + GAP_H; // 56

function dayName(day: number): string {
  const names: string[] = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return day >= 1 && day <= 7 ? names[day] : '';
}

// ── 文案对齐 Android strings.xml (values/ 默认=zh) ──
// period_format_node: 第%1$s节 | no_course: 无课 | course_count_format: %1$d 门
// today_suffix: ' · 今天' | no_course_today: ' · 无课程' | course_period_range: %1$d-%2$d节
function periodLabel(label: string): string { return `第${label}节`; }
function courseCountLabel(n: number): string { return `${n} 门`; }
function periodRangeLabel(a: number, b: number): string { return `${a}-${b}节`; }

/** dateOfWeek short label for a given visible-day; '' if unavailable */
function dateLabelForDay(startDate: string, week: number, day: number): string {
  if (!startDate) return '';
  try {
    const d: Date = DateUtils.dateOfWeek(startDate, week, day);
    return d ? DateUtils.shortDate(d) : '';
  } catch (_e) {
    return '';
  }
}

// =====================================================================================
//  CardsGridView — 网格视图 (Android CardsGridView)
//  架构: Stack 绝对定位卡片，Scroll 纵向滚动，节次栏与卡片同 Box 滚动同步
// =====================================================================================
@Component
export struct CardsGridView {
  @Prop courses: CourseEntity[] = [];
  @Prop slots: TimeSlotRow[] = [];
  @Prop visibleDays: number[] = [1, 2, 3, 4, 5, 6, 7];
  @Prop showDate: boolean = false;
  @Prop startDate: string = '';
  @Prop currentWeek: number = 1;
  @Prop displayMode: string = 'node';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  onCourseClick?: (course: CourseEntity) => void;

  private maxNode(): number {
    return this.slots.length > 0 ? this.slots[this.slots.length - 1].node : 12;
  }

  /** Android: steps = course.step.coerceAtLeast(1).coerceAtMost(maxNode - startNode + 1) */
  private stepsOf(course: CourseEntity): number {
    return Math.max(1, Math.min(course.step, this.maxNode() - course.startNode + 1));
  }

  private dayCourses(day: number): CourseEntity[] {
    return this.courses.filter((course: CourseEntity) => course.day === day);
  }

  private today(): number {
    return DateUtils.todayDayOfWeek();
  }

  private colWidthPx: number = 0;

  build() {
    Column() {
      // ── 表头 ──
      Row() {
        Text('节次')
          .width(TIME_W)
          .height(HEAD_H)
          .textAlign(TextAlign.Center)
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        ForEach(this.visibleDays, (day: number) => {
          this.DayHeadCell(day, day === this.today(),
            this.dayCourses(day).length,
            this.showDate ? dateLabelForDay(this.startDate, this.currentWeek, day) : '');
        }, (day: number) => `head-${day}`);
      }
      .width('100%')
      .backgroundColor(colors(this.isDark).surface)
      .padding({ left: 8, right: 8, top: 4 });

      // ── 网格主体 (可滚动) ──
      // 结构: Row { 时间栏 Column + 每天一列 Stack }，每列内卡片用 position.y 绝对定位
      Scroll() {
        Row() {
          // 时间栏 (每节)
          Column() {
            ForEach(this.slots, (slot: TimeSlotRow) => {
              this.SingleTimeHead(slot.node, slot.start, slot.end);
            }, (slot: TimeSlotRow) => `time-${slot.node}`);
          }
          .width(TIME_W)
          .height(this.maxNode() * ROW_H)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh);

          // 每天一列
          ForEach(this.visibleDays, (day: number) => {
            Stack({ alignContent: Alignment.TopStart }) {
              // 背景横线
              Column() {
                ForEach(this.slots, (slot: TimeSlotRow) => {
                  Row()
                    .width('100%')
                    .height(SLOT_H)
                    .border({ width: { bottom: 0.5 }, color: colors(this.isDark).outline + '20' });
                }, (slot: TimeSlotRow) => `line-${day}-${slot.node}`);
              }
              .width('100%');

              // 课程卡片 — 忠实翻译 Android CourseOverlayCard 调用点
              // steps clamp 逻辑移入 builder 侧的 stepsOf() (UI 语法内不能声明 const)
              ForEach(this.dayCourses(day), (course: CourseEntity) => {
                if (course.startNode >= 1 && course.startNode <= this.maxNode()) {
                  this.CourseOverlayCard(course, this.stepsOf(course));
                }
              }, (course: CourseEntity) => `course-${day}-${course.id}`);
            }
            .layoutWeight(1)
            .height(this.maxNode() * ROW_H);
          }, (day: number) => `grid-${day}`);
        }
        .width('100%')
        .padding({ left: 8, right: 8 });
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%')
    .padding(8)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .borderRadius(18);
  }

  // ── 表头单元格 (Android DayHeadCell) ──
  @Builder
  DayHeadCell(day: number, isToday: boolean, courseCount: number, dateStr: string) {
    Column() {
      Text(dayName(day))
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(isToday ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurface);
      if (dateStr) {
        Text(dateStr)
          .fontSize(10)
          .fontColor(isToday ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
          .margin({ top: 2 });
      } else {
        Text(courseCount === 0 ? '无课' : courseCountLabel(courseCount))
          .fontSize(10)
          .fontColor(isToday ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
          .margin({ top: 2 });
      }
    }
    .layoutWeight(1)
    .height(dateStr ? 56 : HEAD_H)  // Android: height(if (dateStr != null) 56.dp else 52.dp)
    .justifyContent(FlexAlign.Center)
    .borderRadius(16)
    .backgroundColor(isToday ? colors(this.isDark).primaryContainer : colors(this.isDark).surface)
    .margin({ left: day > 1 ? GAP_W : 0 });
  }

  // ── 时间栏单元格 (Android SingleTimeHeadCell) ──
  @Builder
  SingleTimeHead(node: number, start: string, end: string) {
    Column() {
      Text(periodLabel(`${node}`))
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface)
        .maxLines(1);
      Text(`${start}-${end}`)
        .fontSize(9)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .width(TIME_W)
    .height(SLOT_H)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center);
  }

  // ── 课程卡片 (Android CourseOverlayCard) ──
  // steps 由调用点 clamp 后传入(忠实 Android:cardH = rowH*steps - gapH)
  // position.y 绝对定位到正确的节次行；x 由所在列的 Stack 决定
  @Builder
  CourseOverlayCard(course: CourseEntity, steps: number) {
    Column() {
      Text(course.courseName)
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface)
        .maxLines(6)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
      if (steps > 1) {
        Text(this.cardTimeLabel(course, steps))
          .fontSize(9)
          .fontColor(colors(this.isDark).onSurface + 'A6') // 65% alpha
          .maxLines(1);
      }
    }
    .width('92%')
    .height(steps * ROW_H - GAP_H)
    .padding(4)
    .borderRadius(12)
    .backgroundColor(pickCourseColor(course, this.isDark))
    .border({ width: 0.5, color: colors(this.isDark).outline + '20' })
    .position({ x: '4%', y: (course.startNode - 1) * ROW_H })
    .onClick(() => { if (this.onCourseClick) { this.onCourseClick(course); } });
  }

  private cardTimeLabel(course: CourseEntity, steps: number): string {
    const nodeFallback: string = periodRangeLabel(course.startNode, course.startNode + steps - 1);
    if (this.displayMode === 'time' && this.timeJson) {
      const t: string | null = courseTimeString(
        course.startNode, course.step, this.timeJson, course.ownTime, course.startTime, course.endTime);
      return t ?? nodeFallback;
    }
    return nodeFallback;
  }
}

// =====================================================================================
//  FullWeekView — 全周列表视图 (Android FullWeekView)
//  上方 WeekStrip (7天摘要) + 下方 DetailPanel (逐天详情)
// =====================================================================================
@Component
export struct FullWeekView {
  @Prop courses: CourseEntity[] = [];
  @Prop visibleDays: number[] = [1, 2, 3, 4, 5, 6, 7];
  @Prop displayMode: string = 'node';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  onCourseClick?: (course: CourseEntity) => void;

  private today(): number {
    return DateUtils.todayDayOfWeek();
  }

  private dayCourses(day: number): CourseEntity[] {
    return this.courses.filter((c: CourseEntity) => c.day === day)
      .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);
  }

  build() {
    Scroll() {
      Column({ space: 10 }) {
        // ── WeekStrip: 7天摘要 ──
        Row({ space: 6 }) {
          ForEach(this.visibleDays, (day: number) => {
            this.DaySummaryCell(day);
          }, (day: number) => `strip-${day}`);
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 6, bottom: 6 });

        // ── DetailPanel: 逐天详情 ──
        Column({ space: 10 }) {
          ForEach(this.visibleDays, (day: number) => {
            this.DetailDayCard(day);
          }, (day: number) => `detail-${day}`);
        }
        .width('100%')
        .padding(12)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh);
      }
      .width('100%');
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off);
  }

  // ── 摘要卡 (Android DaySummaryCell, 132dp) ──
  @Builder
  DaySummaryCell(day: number) {
    Column() {
      Text(dayName(day))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(day === this.today() ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurface)
        .margin({ top: 4 });

      if (this.dayCourses(day).length > 0) {
        Text(courseCountLabel(this.dayCourses(day).length))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .borderRadius(50)
          .backgroundColor(colors(this.isDark).surfaceVariant)
          .padding({ left: 7, top: 2, right: 7, bottom: 2 })
          .margin({ top: 6 });
      } else {
        Blank().height(20);
      }

      // mini-list 前5门课名
      Column({ space: 2 }) {
        ForEach(this.dayCourses(day).slice(0, 5), (c: CourseEntity) => {
          Text(c.courseName)
            .fontSize(10)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(day === this.today()
              ? colors(this.isDark).onPrimaryContainer
              : colors(this.isDark).onSurfaceVariant);
        }, (c: CourseEntity) => `mini-${day}-${c.id}`);
      }
      .width('100%')
      .margin({ top: 4 });
    }
    .layoutWeight(1)
    .height(132)
    .padding({ left: 6, right: 6, top: 8, bottom: 8 })
    .borderRadius(14)
    .backgroundColor(day === this.today() ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer);
  }

  // ── 详情日卡 (Android DetailDayCard) ──
  @Builder
  DetailDayCard(day: number) {
    Column({ space: 8 }) {
      Row() {
        Text(dayName(day) + (day === this.today() ? ' · 今天' : ''))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface);
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween);

      if (this.dayCourses(day).length === 0) {
        Text(dayName(day) + ' · 无课程')
          .fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      } else {
        ForEach(this.dayCourses(day), (c: CourseEntity) => {
          this.LessonRow(c);
        }, (c: CourseEntity) => `lesson-${day}-${c.id}`);
      }
    }
    .width('100%')
    .padding(10)
    .borderRadius(14)
    .backgroundColor(this.dayCourses(day).length === 0 ? 'transparent' : colors(this.isDark).surface)
    .border({
      width: this.dayCourses(day).length === 0 ? 1 : 0,
      color: colors(this.isDark).outlineVariant
    });
  }

  // ── 课程行 (Android LessonRow) ──
  // time 模式侧栏显示「08:00-\n09:35」两行 — 忠实 Android timeParts 折行
  @Builder
  LessonRow(course: CourseEntity) {
    Row({ space: 8 }) {
      if (this.hasTimeParts(course)) {
        Text(this.sideTimeLabel(course))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface)
          .width(42);
      } else {
        Text(this.sideNodeLabel(course))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface)
          .width(42)
          .maxLines(1);
      }
      Column() {
        Text(course.courseName)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
        if ((course.teacher ?? '') !== '' || (course.room ?? '') !== '') {
          Text(this.teacherRoom(course))
            .fontSize(11)
            .fontColor(colors(this.isDark).onSurface + 'B8') // 72% alpha
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .padding(9)
    .borderRadius(12)
    .backgroundColor(pickCourseColor(course, this.isDark))
    .onClick(() => { if (this.onCourseClick) { this.onCourseClick(course); } });
  }

  /** Android: timeParts = TimeTableUtils.courseTimeParts(...); null → 节次标签 */
  private sideTimeParts(course: CourseEntity): [string, string] | null {
    if (this.displayMode === 'time' && this.timeJson) {
      return courseTimeParts(
        course.startNode, course.step, this.timeJson, course.ownTime, course.startTime, course.endTime);
    }
    return null;
  }

  private hasTimeParts(course: CourseEntity): boolean {
    return this.sideTimeParts(course) !== null;
  }

  /** 「08:00-\n09:35」 — 连字符后折行,行距收紧读成一个整体 (Android 原版) */
  private sideTimeLabel(course: CourseEntity): string {
    const parts = this.sideTimeParts(course);
    if (parts !== null) {
      return `${parts[0]}-\n${parts[1]}`;
    }
    return '';
  }

  /** Android: course.shortNodeString(context) — ownTime 显示起止时间,否则「起-止」节 */
  private sideNodeLabel(course: CourseEntity): string {
    if (course.ownTime && (course.startTime ?? '') !== '' && (course.endTime ?? '') !== '') {
      return `${course.startTime}-${course.endTime}`;
    }
    return periodRangeLabel(course.startNode, course.startNode + course.step - 1);
  }

  private teacherRoom(course: CourseEntity): string {
    const parts: string[] = [];
    if ((course.teacher ?? '') !== '') parts.push(course.teacher!);
    if ((course.room ?? '') !== '') parts.push(course.room!);
    return parts.join(' · ');
  }
}

// =====================================================================================
//  SectionHead (Android SectionHead)
// =====================================================================================
@Component
export struct SectionHead {
  @Prop title: string = '';
  @Prop action: string = '';
  @Prop isDark: boolean = false;
  build() {
    Row() {
      Text(this.title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface)
        .layoutWeight(1);
      if (this.action) {
        Text(this.action)
          .fontSize(12)
          .fontColor(colors(this.isDark).primary);
      }
    }
    .width('100%');
  }
}

import { CourseEntity, TimeSlotRow, pickCourseColor } from '../model/ScheduleData';
import { SleepyTypography, colors } from '../theme/Theme';

function dayName(day: number): string {
  const names: string[] = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return day >= 1 && day <= 7 ? names[day] : '';
}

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

  private dayCourses(day: number): CourseEntity[] {
    return this.courses.filter((course: CourseEntity) => course.day === day);
  }

  build() {
    Column() {
      Row() {
        Text('节次')
          .width(58)
          .height(42)
          .textAlign(TextAlign.Center)
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        ForEach(this.visibleDays, (day: number) => {
          Column() {
            Text(dayName(day)).fontSize(13).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            if (this.showDate && this.startDate) {
              Text(`${this.currentWeek}周`).fontSize(10)
                .fontColor(colors(this.isDark).onSurfaceVariant);
            }
          }
          .layoutWeight(1)
          .height(42)
          .justifyContent(FlexAlign.Center);
        }, (day: number) => `head-${day}`);
      }
      .width('100%')
      .backgroundColor(colors(this.isDark).surface);

      Scroll() {
        Row() {
          Column() {
            ForEach(this.slots, (slot: TimeSlotRow) => {
              Text(`${slot.node}`)
                .width(58)
                .height(52)
                .textAlign(TextAlign.Center)
                .fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant);
            }, (slot: TimeSlotRow) => `time-${slot.node}`);
          }
          .backgroundColor(colors(this.isDark).surfaceContainerHigh);
          ForEach(this.visibleDays, (day: number) => {
            Stack() {
              Column() {
                ForEach(this.slots, (slot: TimeSlotRow) => {
                  Row().width('100%').height(52)
                    .border({ width: { bottom: 0.5 }, color: colors(this.isDark).outline + '25' });
                }, (slot: TimeSlotRow) => `line-${day}-${slot.node}`);
              }
              .width('100%')
              .height(this.maxNode() * 52);
              ForEach(this.dayCourses(day), (course: CourseEntity) => {
                Column() {
                  Text(course.courseName)
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(colors(this.isDark).onSurface)
                    .maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis });
                  if (course.room) {
                    Text(course.room).fontSize(10)
                      .fontColor(colors(this.isDark).onSurfaceVariant)
                      .maxLines(1);
                  }
                }
                .width('96%')
                .height(Math.max(44, course.step * 52 - 4))
                .padding(6)
                .borderRadius(10)
                .backgroundColor(pickCourseColor(course, this.isDark))
                .position({ top: (course.startNode - 1) * 52, left: '2%' })
                .onClick(() => { if (this.onCourseClick) { this.onCourseClick(course); } });
              }, (course: CourseEntity) => `course-${course.id}`);
            }
            .layoutWeight(1)
            .height(this.maxNode() * 52);
          }, (day: number) => `grid-${day}`);
        }
        .width('100%');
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
}

@Component
export struct FullWeekView {
  @Prop courses: CourseEntity[] = [];
  @Prop visibleDays: number[] = [1, 2, 3, 4, 5, 6, 7];
  @Prop displayMode: string = 'node';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  onCourseClick?: (course: CourseEntity) => void;
  build() {
    Column() {
      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.visibleDays, (day: number) => {
            Column({ space: 6 }) {
              Text(dayName(day)).fontSize(SleepyTypography.titleSmall.fontSize).fontColor(colors(this.isDark).onSurface);
              ForEach(this.courses.filter((course: CourseEntity) => course.day === day).sort((a, b) => a.startNode - b.startNode), (course: CourseEntity) => {
                Row() {
                  Text(`${course.startNode}-${course.startNode + course.step - 1}节`).width(52).fontColor(colors(this.isDark).onSurfaceVariant);
                  Text(course.courseName).layoutWeight(1).fontColor(colors(this.isDark).onSurface);
                }
                .width('100%').padding(8).backgroundColor(pickCourseColor(course, this.isDark))
                .onClick(() => { if (this.onCourseClick) { this.onCourseClick(course); } });
              }, (course: CourseEntity) => course.id.toString());
            }
            .width('100%');
          }, (day: number) => day.toString());
        }
        .width('100%').padding(10);
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%');
  }
}

@Component
export struct SectionHead {
  @Prop title: string = '';
  @Prop action: string = '';
  @Prop isDark: boolean = false;
  build() {
    Stack() {
      Row() {
        Text(this.title).fontSize(SleepyTypography.sectionHead.fontSize).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        if (this.action) { Text(this.action).fontSize(SleepyTypography.smallMeta.fontSize).fontColor(colors(this.isDark).primary); }
      }
      .width('100%');
    }
    .width('100%');
  }
}
import { CourseEntity, courseTimeString } from '../model/ScheduleData';
import { colors } from '../theme/Theme';

@Component
export struct CourseDetailSheet {
  @Prop course: CourseEntity | null = null;
  @Prop timeString: string = '';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  onDismiss?: () => void;
  onEdit?: (course: CourseEntity) => void;

  hide(): void { if (this.onDismiss) { this.onDismiss(); } }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => { this.hide(); });
      Column() {
        Text(this.course ? this.course.courseName : '')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
        Text(this.course ? (this.timeString || courseTimeString(this.course.startNode, this.course.step, this.timeJson, this.course.ownTime, this.course.startTime, this.course.endTime) || '') : '')
          .fontSize(13)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        if (this.course && this.course.teacher) {
          Text('老师：' + this.course.teacher)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface);
        }
        if (this.course && this.course.room) {
          Text('教室：' + this.course.room)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface);
        }
        Text(this.course ? `周次：第${this.course.startWeek}-${this.course.endWeek}周` : '')
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        if (this.course && this.course.note) {
          Text('备注：' + this.course.note)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant);
        }
        Row({ space: 12 }) {
          Button('编辑')
            .layoutWeight(1)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .onClick(() => { if (this.course && this.onEdit) { this.onEdit(this.course); } });
          Button('关闭')
            .layoutWeight(1)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .onClick(() => { this.hide(); });
        }
        .width('100%');
      }
      .visibility(Visibility.Visible)
      .width('100%')
      .padding(20)
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(24)
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%')
    .height('100%');
  }
}
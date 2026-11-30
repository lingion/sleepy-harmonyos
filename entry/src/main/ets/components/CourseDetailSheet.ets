import { CourseEntity, courseTimeString } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';

@Component
export struct CourseDetailSheet {
  @Prop course: CourseEntity | null = null;
  @Prop timeString: string = '';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  onDismiss?: () => void;
  onEdit?: (course: CourseEntity) => void;
  /** 「改这一次」— 单次课编辑入口 (resolve occurrence 由宿主页完成) */
  onEditOccurrence?: () => void;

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
          Text(getContext(this).resourceManager.getStringSync($r('app.string.cmp_teacher_colon')) + this.course.teacher)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface);
        }
        if (this.course && this.course.room) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.cmp_room_colon')) + this.course.room)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface);
        }
        Text(this.course ? $r('app.string.cmp_weeks_colon', this.course.startWeek, this.course.endWeek) : '')
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        if (this.course && this.course.note) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.cmp_note_colon')) + this.course.note)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant);
        }
        // 按钮区 — 对齐 Android CourseDetailSheet.kt:142 编辑课程色块按钮 (同按钮语言),
        // 换用共享 DialogActionButtons (Android DialogActionButtons.kt:68-88 API, 全 app 唯一入口)
        DialogActionButtons({
          confirmText: getContext(this).resourceManager.getStringSync($r('app.string.course_detail_edit')),
          onConfirm: (): void => { if (this.course && this.onEdit) { this.onEdit(this.course); } },
          dismissText: getContext(this).resourceManager.getStringSync($r('app.string.action_close')),
          onDismiss: (): void => { this.hide(); },
          isDark: this.isDark
        })
        .width('100%')

        // 「改这一次」— 单次课编辑入口 (对齐 Android OccurrenceEditor 入口链路:
        // 点课弹层 → resolve 当次 → 编辑表单; 整组编辑仍走上方「编辑」)
        Button($r('app.string.cmp_edit_this_once'))
          .width('100%')
          .height(40)
          .fontSize(14)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(16)
          .margin({ top: 8 })
          .onClick(() => { if (this.onEditOccurrence) { this.onEditOccurrence(); } });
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
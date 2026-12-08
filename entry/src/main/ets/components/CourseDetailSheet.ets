/**
 * CourseDetailSheet — 课程详情底部弹层
 * 对齐 Android ui/component/CourseDetailSheet.kt (310 行):
 *   标题(课程名/课程详情) → 时间胶囊 → 课程/老师/地点/时间/备注 行 → 编辑课程按钮
 * 「改这一次」为鸿蒙既有单次课入口(Android 侧由网格浮窗「调整本次」承接), 保留。
 */
import { CourseEntity, courseTimeString } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import { chainGroups, conflictClusterKeyOfCluster, ConflictCluster, findClusters } from './ConflictLayout';
import { AppPrefs } from '../utils/AppPrefs';

@Component
export struct CourseDetailSheet {
  @Prop course: CourseEntity | null = null;
  @Prop timeString: string = '';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  @Prop allCourses: CourseEntity[] = [];
  @State savedTopVersion: number = 0;
  onDismiss?: () => void;
  onEdit?: (course: CourseEntity) => void;
  hide(): void { if (this.onDismiss) { this.onDismiss(); } }

  private str(r: Resource): string {
    return getContext(this).resourceManager.getStringSync(r);
  }

  /** 时间胶囊文本: 宿主传入优先, 否则由课程自算 (对齐 Android timeString) */
  private chipText(c: CourseEntity): string {
    if (this.timeString !== '') { return this.timeString; }
    return courseTimeString(c.startNode, c.step, this.timeJson, c.ownTime, c.startTime, c.endTime) || '';
  }

  /** course_week_range "%1$s (%2$d-%3$d周)" — 对齐 Android 时间行 */
  private weekRangeText(c: CourseEntity): string {
    return this.str($r('app.string.course_week_range'))
      .replace('%1$s', c.shortNodeString())
      .replace('%2$d', String(c.startWeek))
      .replace('%3$d', String(c.endWeek));
  }

  /** 课程详情冲突簇 — 与 Android CourseDetailSheet 相同的当天 + 时间域聚簇口径 */
  private conflictCluster(course: CourseEntity): ConflictCluster | null {
    const sameDay: CourseEntity[] = this.allCourses.filter((item: CourseEntity): boolean => item.day === course.day);
    const clusters: ConflictCluster[] = findClusters(sameDay, this.timeJson);
    for (const cluster of clusters) {
      let contains = false;
      for (const item of cluster.courses) {
        if (item.id === course.id) {
          contains = true;
          break;
        }
      }
      if (contains && cluster.courses.length >= 2) {
        return cluster;
      }
    }
    return null;
  }

  private savedTopFor(course: CourseEntity): number | null {
    this.savedTopVersion;
    const cluster: ConflictCluster | null = this.conflictCluster(course);
    if (cluster === null) {
      return null;
    }
    const stored: Map<string, number> = AppPrefs.getConflictDefaultTop();
    const value: number | undefined = stored.get(conflictClusterKeyOfCluster(cluster));
    return value === undefined ? null : value;
  }

  private changeDefaultTop(course: CourseEntity, layer: CourseEntity[], selected: boolean): void {
    const cluster: ConflictCluster | null = this.conflictCluster(course);
    if (cluster === null) {
      return;
    }
    const rep: number | null = selected ? null : layer[0].id;
    AppPrefs.putConflictDefaultTop(conflictClusterKeyOfCluster(cluster), rep);
    this.savedTopVersion++;
  }

  private layerLabel(layer: CourseEntity[]): string {
    const names: string[] = [];
    for (const course of layer) {
      names.push(course.courseName.trim() !== '' ? course.courseName : '—');
    }
    return names.join('、');
  }

  @Builder
  DefaultTopPicker(course: CourseEntity) {
    Column({ space: 2 }) {
      Text(this.str($r('app.string.conflict_default_top_title')))
        .fontSize(14)
        .fontWeight(600)
        .fontColor(colors(this.isDark).onSurface)
        .width('100%')
        .padding({ top: 4, bottom: 4 });
      ForEach(this.clusterLayers(course), (layer: CourseEntity[]) => {
        Row({ space: 8 }) {
          Radio({ value: String(layer[0].id), group: `detail_default_top_${course.id}` })
            .checked(this.savedTopFor(course) === layer[0].id)
            .onChange((checked: boolean): void => { this.changeDefaultTop(course, layer, checked); })
            .width(20)
            .height(20);
          Text(this.layerLabel(layer))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .onClick((): void => { this.changeDefaultTop(course, layer, this.savedTopFor(course) === layer[0].id); });
        }
        .width('100%')
        .height(48)
        .alignItems(VerticalAlign.Center);
      }, (layer: CourseEntity[]): string => String(layer[0].id));
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  DetailRow(key: string, value: string) {
    Row({ space: 12 }) {
      Text(key)
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width(54);
      Text(value)
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurface)
        .layoutWeight(1);
    }
    .width('100%')
    .alignItems(VerticalAlign.Top);
  }

  private clusterLayers(course: CourseEntity): CourseEntity[][] {
    const cluster: ConflictCluster | null = this.conflictCluster(course);
    return cluster === null ? [] : chainGroups(cluster.courses);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => { this.hide(); });
      if (this.course) {
        Column() {
          Text(this.course.courseName.length > 0 ? this.course.courseName : this.str($r('app.string.course_detail_title')))
            .fontSize(22)
            .fontWeight(FontWeight.Normal)
            .fontColor(colors(this.isDark).onSurface)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ left: 16, right: 16, top: 16, bottom: 8 });

          Column({ space: 12 }) {
            if (this.chipText(this.course) !== '') {
              Text(this.chipText(this.course))
                .fontSize(12)
                .fontColor(colors(this.isDark).onSecondaryContainer)
                .backgroundColor(colors(this.isDark).secondaryContainer)
                .borderRadius(12)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 });
            }

            this.DetailRow(this.str($r('app.string.course_field_name')),
              this.course.courseName.trim() !== '' ? this.course.courseName : '—');
            if (this.course.teacher.trim() !== '') {
              this.DetailRow(this.str($r('app.string.course_field_teacher')), this.course.teacher);
            }
            if (this.course.room.trim() !== '') {
              this.DetailRow(this.str($r('app.string.course_field_room')), this.course.room);
            }
            this.DetailRow(this.str($r('app.string.course_field_week')), this.weekRangeText(this.course));
            if (this.course.note.trim() !== '') {
              this.DetailRow(this.str($r('app.string.course_field_note')), this.course.note);
            }

            if (this.clusterLayers(this.course).length >= 2) {
              this.DefaultTopPicker(this.course);
            }

            // 编辑课程 — 对齐 Android 全宽 regularHeight(48) 主色按钮
            Button(this.str($r('app.string.course_detail_edit_course')))
              .width('100%')
              .height(48)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(16)
              .margin({ top: 4 })
              .onClick(() => { if (this.course && this.onEdit) { this.onEdit(this.course); } });

          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 12, bottom: 24 });
        }
        .width('100%')
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 28, topRight: 28 })
        .hitTestBehavior(HitTestMode.Block);
      }
    }
    .width('100%')
    .height('100%');
  }
}

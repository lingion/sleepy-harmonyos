/**
 * CourseDetailSheet — 课程详情底部弹层
 * 对齐 Android ui/component/CourseDetailSheet.kt (310 行):
 *   标题(课程名/课程详情) → 时间胶囊 → 课程/老师/地点/时间/备注 行 → 编辑课程按钮
 * 「改这一次」为鸿蒙既有单次课入口(Android 侧由网格浮窗「调整本次」承接), 保留。
 */
import { withAlpha } from '../utils/HolidayGrey';
import { CourseEntity, courseTimeString } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import { chainGroups, conflictClusterKeyOfCluster, ConflictCluster, findClusters } from './ConflictLayout';
import { AppPrefs } from '../utils/AppPrefs';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import { sheetGlassOuterInset, sheetTopRadius, sheetBottomRadius, sheetScrim, sheetBackground } from './GlassDialogShell';
import { SettingsLayout } from './SettingsLayout';

/** 明细行参数 — 单个对象才能随课程刷新 */
interface DetailRowSpec {
  label: string;
  text: string;
}

@Component
export struct CourseDetailSheet {
  @Prop course: CourseEntity | null = null;
  @Prop timeString: string = '';
  @Prop timeJson: string = '';
  @Prop isDark: boolean = false;
  @Prop allCourses: CourseEntity[] = [];
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @State savedTopVersion: number = 0;
  onDismiss?: () => void;
  onEdit?: (course: CourseEntity) => void;
  hide(): void { if (this.onDismiss) { this.onDismiss(); } }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  private str(r: Resource): string {
    return this.getUIContext().getHostContext()!.resourceManager.getStringSync(r);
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
    // kt:96-99 — sameDay 先逐课 normalizeNode(timeJson) 再 findClusters:
    // ownTime 课落库的 startNode/step 是表单占位值, 不先归一化会把时间零交集的
    // 两门 ownTime 课(节点区间恰好相同)误判成冲突簇 (用户报障 2026-09-10)。
    const sameDay: CourseEntity[] = this.allCourses
      .filter((item: CourseEntity): boolean => item.day === course.day)
      .map((item: CourseEntity): CourseEntity => this.timeJson !== '' ? item.normalizeNode(this.timeJson) : item);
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
    // kt ScheduleScreen:565-572 onDefaultTopChanged: 同帧换层 + 轮换让位 + 持久化。
    // 鸿蒙同帧通道 = putConflictDefaultTop 写入即广播 STORAGE_KEY_CONFLICT_TOP_VERSION/LAST,
    // CourseTableView.onConflictTopBroadcast 清同簇 rotationSteps + 置顶缓存失效重读。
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
        .fontSize(SettingsLayout.cardTitleStyle.fontSize)
        .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
        .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
        .fontColor(colors(this.isDark).onSurface)
        .width('100%')
        .padding({ top: 4, bottom: 4 });
      ForEach(this.clusterLayers(course), (layer: CourseEntity[]) => {
        Row({ space: 8 }) {
          Radio({ value: String(layer[0].id), group: `detail_default_top_${course.id}` })
            .checked(this.savedTopFor(course) === layer[0].id)
            // kt:236-241 RadioButtonDefaults.colors(selected=primary, unselected=onSurfaceVariant)
            .radioStyle({
              checkedBackgroundColor: colors(this.isDark).primary,
              uncheckedBorderColor: colors(this.isDark).onSurfaceVariant,
              indicatorColor: colors(this.isDark).primary
            })
            // kt:225 onClick=null — 整行 selectable 处理, Radio 自身不吃点击
            .hitTestBehavior(HitTestMode.None)
            .width(20)
            .height(20);
          Text(this.layerLabel(layer))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1);
        }
        .width('100%')
        // kt:214-227 heightIn(min=48) + padding(vertical=8) + 整行 selectable
        .constraintSize({ minHeight: 48 })
        .padding({ top: 8, bottom: 8 })
        .alignItems(VerticalAlign.Center)
        .onClick((): void => { this.changeDefaultTop(course, layer, this.savedTopFor(course) === layer[0].id); });
      }, (layer: CourseEntity[]): string => `${layer[0].id}-${this.layerLabel(layer)}`);
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  DetailRow(spec: DetailRowSpec) {
    Row({ space: 12 }) {
      Text(spec.label)
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        // 长标签缩字, 不在词中间折行
        .maxLines(1).minFontSize(9).maxFontSize(14)
        .width(54);
      Text(spec.text)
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
        .backgroundColor(sheetScrim(this.glass(), this.isDark))
        .onClick(() => { this.hide(); });
      if (this.course) {
        Scroll() {
          Column() {
            // M3 BottomSheetDefaults.DragHandle: 32×4, extraLarge28, onSurfaceVariant@0.4, 上下 22
            Column() {
              Row()
                .width(32).height(4)
                .borderRadius(28)
                .backgroundColor(withAlpha(colors(this.isDark).onSurfaceVariant, 0.4));
            }
            .width('100%')
            .padding({ top: 22, bottom: 22 })
            .alignItems(HorizontalAlign.Center);
            Text(this.course.courseName.length > 0 ? this.course.courseName : this.str($r('app.string.course_detail_title')))
              .fontSize(22)
              .fontWeight(FontWeight.Normal)
              .fontColor(colors(this.isDark).onSurface)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              // 标题随内容滚动不吸顶, 不设底色, 与拖动条区域同为弹层本体色
              .padding({ left: 16, right: 16, top: 16, bottom: 12 });

            Column({ space: 12 }) {
              if (this.chipText(this.course) !== '') {
                Text(this.chipText(this.course))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSecondaryContainer)
                  .backgroundColor(colors(this.isDark).secondaryContainer)
                  .borderRadius(12)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 });
              }

              this.DetailRow({ label: this.str($r('app.string.course_field_name')), text: this.course.courseName.trim() !== '' ? this.course.courseName : '—' });
              if (this.course.teacher.trim() !== '') {
                this.DetailRow({ label: this.str($r('app.string.course_field_teacher')), text: this.course.teacher });
              }
              if (this.course.room.trim() !== '') {
                this.DetailRow({ label: this.str($r('app.string.course_field_room')), text: this.course.room });
              }
              this.DetailRow({ label: this.str($r('app.string.course_field_week')), text: this.weekRangeText(this.course) });
              if (this.course.note.trim() !== '') {
                this.DetailRow({ label: this.str($r('app.string.course_field_note')), text: this.course.note });
              }

              if (this.clusterLayers(this.course).length >= 2) {
                this.DefaultTopPicker(this.course);
              }

              // 编辑课程 — 对齐 Android 全宽 regularHeight(48) 主色按钮
              // kt:143-152 glass shape=null → GlassButton standalone 胶囊
              // (minBody 33.5 / 文字16 Normal / h12v6, GlassButtons.kt:73-84);
              // classic = heightIn(min48) + Buttons.shape large16 + labelLarge14 Medium
              if (this.glass()) {
                Button(this.str($r('app.string.course_detail_edit_course')))
                  .width('100%')
                  .constraintSize({ minHeight: 48 })
                  .fontSize(16)
                  .fontWeight(FontWeight.Normal)
                  .fontColor(colors(this.isDark).onPrimary)
                  .backgroundColor(colors(this.isDark).primary)
                  .borderRadius(24)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .onClick(() => { if (this.course && this.onEdit) { this.onEdit(this.course); } });
              } else {
                Button(this.str($r('app.string.course_detail_edit_course')))
                  .width('100%')
                  // kt:150 heightIn(min=regularHeight) — 最小高而非固定高
                  .constraintSize({ minHeight: 48 })
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).onPrimary)
                  .backgroundColor(colors(this.isDark).primary)
                  .borderRadius(16)
                  .onClick(() => { if (this.course && this.onEdit) { this.onEdit(this.course); } });
              }

            }
            .width('100%')
            .padding({ left: 20, right: 20, top: 12, bottom: 12 });
          }
          .width('100%')
          .padding({ bottom: 24 });
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        // 玻璃态四周留 8 (kt:390); 宽度先扣掉两侧, 满宽再加外边距会溢出
        .width(`calc(100% - ${sheetGlassOuterInset(this.glass()) * 2}vp)`)
        .margin({ bottom: sheetGlassOuterInset(this.glass()) })
        .constraintSize({ maxHeight: '90%' })
        .clip(true)
        // GlassModalBottomSheet glass: 透明载体 (kt:398) / classic surfaceContainerLow
        .backgroundColor(sheetBackground(this.glass(), this.isDark))
        .backgroundBlurStyle(this.glass() ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
        // glass NativeGlassSheetShape 顶36底20 (kt:412-415) / classic 顶28底0
        .borderRadius({
          topLeft: sheetTopRadius(this.glass()), topRight: sheetTopRadius(this.glass()),
          bottomLeft: sheetBottomRadius(this.glass()), bottomRight: sheetBottomRadius(this.glass())
        })
        // 空白处的点击留在弹层内, 不落到遮罩上把弹层关掉
        .onClick((): void => {});
      }
    }
    .width('100%')
    .height('100%');
  }
}

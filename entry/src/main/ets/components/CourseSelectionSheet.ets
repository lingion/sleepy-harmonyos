/**
 * CourseSelectionSheet — 导入后逐组勾选课程 (对齐 Android ui/screen/imports/CourseSelectionSheet.kt 221L)
 *
 * 2026-10-26 用户定令: 添加课程/创建课表的每条导入路径(从现有课表、教务导入、
 * 文本粘贴、文件导入)解析后先进入逐组勾选界面, 用户挑出要添加的课程再确认。
 *
 * 卡片复用课程清单(CourseListPage)的聚合样式: 按课程组一张卡, 前置复选框;
 * 默认全选; 顶部「全选/取消全选」为开关(全部选中时点击 → 全不选, 否则 → 全选)。
 *
 * 与 Android 的契约对齐:
 *   - Android onConfirm 收到的是「分组键集合」(Set<String>), 不是课程实体;
 *     分组键 = groupId 非空时用 groupId, 否则 "name:" + trim(课名) + "|" + trim(教师)。
 *   - Android 调用点自己按这批键过滤课程:
 *     parseResult.courses.filter { importCourseGroupKey(it) in selectedKeys }
 *   - 本组件把这两样一起交回调用方(见 CourseSelectionResult):
 *     selectedKeys = Android Set<String> 的内容; courses = Android 过滤后的课程列表。
 *
 * 展示口径对齐 Android strings.xml:
 *   select_courses_title      = 选择课程
 *   select_courses_count     = 已选 %1$d / 共 %2$d 门
 *   select_courses_all       = 全选
 *   select_courses_none      = 取消全选
 *   import_confirm           = 确认
 *   course_detail_title      = 课程详情
 *   course_list_arrangements = %1$d个上课安排
 */
import { CourseEntity } from '../model/ScheduleData';
import { colors } from '../theme/Theme';
import {
  ImportCourseGroup,
  groupCoursesForImportSelection,
  filterCoursesBySelectedKeys
} from '../utils/ImportSelectionGroup';

/**
 * 勾选确认的返回载荷 — 对齐 Android onConfirm: (Set<String>) -> Unit。
 * ArkTS 不允许结构化类型, 故用命名接口。
 */
export interface CourseSelectionResult {
  /** 勾选到的分组键集合 — Android onConfirm 收到的 Set<String> 内容 */
  selectedKeys: string[];
  /** 按勾选过滤后的课程 — 等同 Android 调用点的 filter 结果 */
  courses: CourseEntity[];
}

@Component
export struct CourseSelectionSheet {
  /** 是否显示 */
  @Prop @Watch('onVisibleChanged') visible: boolean = false;
  /** 待勾选的解析产物课程(解析后的全部课程, 未过滤) */
  @Prop @Watch('onCoursesChanged') courses: CourseEntity[] = [];
  /** 深色模式 */
  @Prop isDark: boolean = false;
  /** 确认回调 — 交回勾选到的分组键 + 过滤后的课程 */
  onConfirm?: (result: CourseSelectionResult) => void;
  /** 关闭回调 */
  onDismiss?: () => void;

  /** 课程分组(按 groupId / 课名+教师 归组, 课程名忽略大小写升序) */
  @State groups: ImportCourseGroup[] = [];
  /** 勾选中的分组键 — Android selected 的等价物(默认全选) */
  @State selectedKeys: string[] = [];

  aboutToAppear(): void {
    this.rebuildGroups();
  }

  /** 解析结果变化 → 重新分组并回到「默认全选」 */
  onCoursesChanged(): void {
    this.rebuildGroups();
  }

  /** 弹窗重新打开 → 重新分组并回到「默认全选」(Android: 新的 rememberSaveable(allIds) 初值) */
  onVisibleChanged(): void {
    this.rebuildGroups();
  }

  /** 重新分组 + 默认全选 */
  private rebuildGroups(): void {
    const next: ImportCourseGroup[] = groupCoursesForImportSelection(this.courses);
    this.groups = next;
    const all: string[] = [];
    for (const g of next) {
      all.push(g.id);
    }
    this.selectedKeys = all;
  }

  /** 该组是否已勾选 */
  private isChecked(groupId: string): boolean {
    return this.selectedKeys.indexOf(groupId) >= 0;
  }

  /** 是否已全选 */
  private isAllSelected(): boolean {
    return this.selectedKeys.length === this.groups.length;
  }

  /** 勾选/取消勾选某一组 */
  private toggleGroup(groupId: string, checked: boolean): void {
    const next: string[] = [];
    for (const key of this.selectedKeys) {
      if (key !== groupId) {
        next.push(key);
      }
    }
    if (checked) {
      next.push(groupId);
    }
    this.selectedKeys = next;
  }

  /** 顶部开关: 当前已全选 → 一键取消全选; 否则 → 一键全选 */
  private toggleAll(): void {
    if (this.isAllSelected()) {
      this.selectedKeys = [];
    } else {
      const all: string[] = [];
      for (const g of this.groups) {
        all.push(g.id);
      }
      this.selectedKeys = all;
    }
  }

  /** 确认: 交回分组键 + 过滤后的课程 */
  private confirm(): void {
    if (this.selectedKeys.length === 0) {
      return;
    }
    const result: CourseSelectionResult = {
      selectedKeys: this.selectedKeys.slice(),
      courses: filterCoursesBySelectedKeys(this.courses, this.selectedKeys)
    };
    if (this.onConfirm) {
      this.onConfirm(result);
    }
  }

  /** 关闭 */
  private dismiss(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          this.TopBar();
          this.CourseList();
        }
        .width('100%')
        .height('100%')
        .backgroundColor(colors(this.isDark).background);
      }
    }
    .width('100%')
    .height('100%');
  }

  // ════════════════ 顶部栏 (Android Scaffold + TopAppBar) ════════════════
  @Builder
  TopBar() {
    Row() {
      // Android Dialog 没有导航按钮, 这里用关闭按钮提供唯一的「退出勾选」入口
      Image($r('sys.symbol.xmark'))
        .width(24).height(24)
        .fillColor(colors(this.isDark).onBackground)
        .onClick(() => { this.dismiss(); });

      Column() {
        Text($r('app.string.select_courses_title'))
          .fontSize(20).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground);
        Text($r('app.string.select_courses_count', this.selectedKeys.length, this.groups.length))
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ top: 2 });
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 });

      // 全选/取消全选开关 — Android TextButton
      Text(this.isAllSelected() ? $r('app.string.select_courses_none') : $r('app.string.select_courses_all'))
        .fontSize(15).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).primary)
        .margin({ right: 12 })
        .onClick(() => { this.toggleAll(); });

      // 确认 — 未勾选任何课程时禁用 (Android enabled = selectedSet.isNotEmpty())
      Button($r('app.string.import_confirm'))
        .height(34)
        .borderRadius(17)
        .padding({ left: 18, right: 18 })
        .fontSize(14)
        .backgroundColor(this.selectedKeys.length > 0
          ? colors(this.isDark).primary
          : colors(this.isDark).surfaceContainerHigh)
        .fontColor(this.selectedKeys.length > 0
          ? colors(this.isDark).onPrimary
          : colors(this.isDark).onSurfaceVariant)
        .enabled(this.selectedKeys.length > 0)
        .onClick(() => { this.confirm(); });
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor(colors(this.isDark).background);
  }

  // ════════════════ 课程分组列表 (Android LazyColumn) ════════════════
  @Builder
  CourseList() {
    List({ space: 12 }) {
      ForEach(this.groups, (group: ImportCourseGroup) => {
        ListItem() {
          this.GroupCard(group);
        }
      }, (group: ImportCourseGroup) => group.id);
    }
    .layoutWeight(1)
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 24 })
    .scrollBar(BarState.Off);
  }

  /** 一组课程卡片 — Android itemsIndexed 里的 Row */
  @Builder
  GroupCard(group: ImportCourseGroup) {
    Row() {
      Checkbox({ name: group.id })
        .select(this.isChecked(group.id))
        .selectedColor(colors(this.isDark).primary)
        .unselectedColor(colors(this.isDark).outline)
        .onChange((checked: boolean) => { this.toggleGroup(group.id, checked); });

      Column({ space: 4 }) {
        Text(group.courseName.length > 0 ? group.courseName : $r('app.string.course_detail_title'))
          .fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });

        if (group.teacher.trim().length > 0) {
          this.MetaLine($r('sys.symbol.person'), group.teacher);
        }

        ForEach(group.rooms, (room: string) => {
          this.MetaLine($r('sys.symbol.pin'), room);
        }, (room: string) => room);

        Text($r('app.string.course_list_arrangements', group.rows.length))
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 4 });
    }
    .width('100%')
    .padding({ left: 4, right: 16, top: 12, bottom: 12 })
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }

  /** Android MetaLine — 图标 + 文本 */
  @Builder
  MetaLine(icon: Resource, text: string) {
    Row() {
      Image(icon)
        .width(14).height(14)
        .fillColor(colors(this.isDark).onSurfaceVariant);
      Text(text)
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ left: 6 });
    }
    .width('100%');
  }
}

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
import { colors, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';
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
  /** Dock 主题 — kt:190 玻璃分支 FlClashGlassShape(26) / Material 分支 shapes.large(16) */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = 'classic';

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

  /** 卡片圆角 — kt:190 LiquidGlass=26, 否则 SleepyTheme.shapes.large=16 */
  private cardRadius(): number {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.large;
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
      Stack() {
        Image($r('app.media.ic_arrow_back')).width(24).height(24)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width(48).height(48)
      .accessibilityText($r('app.string.back'))
      .onClick((): void => { this.dismiss(); });
      Column() {
        Text($r('app.string.select_courses_title'))
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .lineHeight(SleepyTypography.titleLarge.lineHeight)
          .fontWeight(FontWeight.Normal)
          .fontColor(colors(this.isDark).onBackground)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
        Text(this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.select_courses_count').id, this.selectedKeys.length, this.groups.length))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .lineHeight(SleepyTypography.labelSmall.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      // M3 SingleRowTopAppBar: title 列 padding horizontal 4 (AppBarKt 字节码
      // getTopAppBarHorizontalPadding=4), 非 8
      .margin({ left: 4 });

      // 全选/取消全选开关 — kt:148-155 GlassTextButton → Material TextButton:
      // min 58×40 (ButtonDefaults.MinWidth=58/MinHeight=40 字节码), 内容 padding h12v8,
      // 触达区 minimumInteractiveComponentSize 扩到 48 (外包 48 高触达盒)
      Stack() {
        Text(this.isAllSelected() ? $r('app.string.select_courses_none') : $r('app.string.select_courses_all'))
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .lineHeight(SleepyTypography.labelLarge.lineHeight)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).primary)
          .constraintSize({ minHeight: 40, minWidth: 58 })
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .textAlign(TextAlign.Center);
      }
      .constraintSize({ minHeight: 48 })
      .onClick(() => { this.toggleAll(); });

      // 确认 — kt:156-165 GlassAlertActionScope 内 TextButton, enabled=selectedSet.isNotEmpty()
      // M3 disabled content alpha = 0.38
      Stack() {
        Text($r('app.string.import_confirm'))
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .lineHeight(SleepyTypography.labelLarge.lineHeight)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).primary)
          .opacity(this.selectedKeys.length > 0 ? 1 : 0.38)
          .constraintSize({ minHeight: 40, minWidth: 58 })
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .textAlign(TextAlign.Center);
      }
      .constraintSize({ minHeight: 48 })
      .onClick(() => {
        if (this.selectedKeys.length > 0) {
          this.confirm();
        }
      });
    }
    .width('100%')
    .height(64)
    .padding({ left: 4, right: 4 })
    .alignItems(VerticalAlign.Center)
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
      }, (group: ImportCourseGroup) => `${group.id}-${group.courseName}-${group.teacher}-${group.rooms.join(',')}-${group.rows.length}`);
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
      // kt:195-201 Checkbox 无额外 margin; M3 字节码 CheckboxKt:
      // CheckboxSize=20 + CheckboxDefaultPadding=2 → 24 视觉盒,
      // minimumInteractiveComponentSize 触达 48; uncheckedBorderColor=onSurfaceVariant
      Stack() {
        Checkbox({ name: group.id })
          .width(24).height(24)
          .padding(2)
          .mark({ size: 20 })
          .select(this.isChecked(group.id))
          .selectedColor(colors(this.isDark).primary)
          .unselectedColor(colors(this.isDark).onSurfaceVariant)
          .hitTestBehavior(HitTestMode.None);
      }
      .width(48).height(48)
      .accessibilityText(group.courseName.trim().length > 0 ? group.courseName
        : this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.course_detail_title')))
      .onClick(() => { this.toggleGroup(group.id, !this.isChecked(group.id)); });

      Column({ space: 4 }) {
        // kt:206-210 titleMedium + SemiBold(600), ifBlank 兜底
        Text(group.courseName.trim().length > 0 ? group.courseName : $r('app.string.course_detail_title'))
          .fontSize(SleepyTypography.titleMedium.fontSize)
          .lineHeight(SleepyTypography.titleMedium.lineHeight)
          .fontWeight(600)
          .fontColor(colors(this.isDark).onSurface);

        if (group.teacher.trim().length > 0) {
          this.MetaLine($r('app.media.ic_person'), group.teacher);
        }

        ForEach(group.rooms, (room: string) => {
          this.MetaLine($r('app.media.ic_location_on'), room);
        }, (room: string) => room);

        // kt:215-219 labelSmall(11/16)
        Text(this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.course_list_arrangements').id, group.rows.length))
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .lineHeight(SleepyTypography.labelSmall.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1);
    }
    .width('100%')
    .padding({ left: 4, right: 16, top: 12, bottom: 12 })
    .borderRadius(this.cardRadius())
    .alignItems(VerticalAlign.Center)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }

  /** Android MetaLine — 图标 + 文本 */
  @Builder
  MetaLine(icon: Resource, text: string) {
    Row() {
      Image(icon)
        .width(14).height(14)
        .fillColor(colors(this.isDark).onSurfaceVariant);
      // kt:238-243 bodySmall(12/16) + start6
      Text(text)
        .fontSize(SleepyTypography.bodySmall.fontSize)
        .lineHeight(SleepyTypography.bodySmall.lineHeight)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ left: 6 })
        .layoutWeight(1);
    }
    .width('100%')
    .alignItems(VerticalAlign.Center);
  }
}

/**
 * 教务直连导入主屏 — 重写自 JwImportActivity.kt (315L)
 *
 * 流程：学校选择 → WebView 登录抓 HTML → 解析 → 配置确认 → 落库
 *
 * JwImportActivity → 一个 @Entry 页面（无 Android Activity 生命周期）
 * 所有函数/逻辑完整保留：
 *   - Stage 密封类（enum）
 *   - 学校选择 → WebView 登录 → 配置确认 → 导入落库 全流程
 *   - 错误/状态提示
 *   - 配置验证（日期格式、节次时间）
 *
 * 数据来源：schools.json 从 rawfile 加载，由 JwImportViewModel 解析
 */

import { JwSchoolInfo, isSchoolUnverified, schoolCanImport } from '../../jw/JwSchoolInfo';
import { JwCourse } from '../../jw/JwCourse';
import { JwImportViewModel } from '../../jw/JwImportViewModel';
import { PeriodInfo } from './JwWebViewLoginScreen';
import { SchoolSelectScreen } from './SchoolSelectScreen';
import { JwWebViewLoginScreen } from './JwWebViewLoginScreen';
import { TimeTableEntity, DEFAULT_TIME_JSON, CourseEntity } from '../../model/ScheduleData';
import { SleepyDatabase } from '../../database/SleepyDatabase';
import { ScheduleRepository } from '../../model/ScheduleRepository';
import { CourseSelectionSheet, CourseSelectionResult } from '../../components/CourseSelectionSheet';
import { STORAGE_KEY_IS_DARK } from '../../theme/Theme';
import { touchRecentJwSchool } from '../../jw/RecentJwSchoolsPrefs';
import { ImportDraftEntity } from '../../model/ImportDraftData';
import { DRAFT_PHASE_WEBVIEW_LOGIN, DRAFT_PHASE_CONFIGURE_CONFIRM,
  JwImportDraftCodec, JwImportDraftSnapshot, JwImportDraftPeriod } from '../../jw/JwImportDraft';
import { promptAction } from '@kit.ArkUI';
import { router } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { SleepyThemeContext, WakeUpColorScheme, SleepyTypography, LightScheme } from '../../theme/Theme';
import { SCHOOL_CATALOG_JSON } from '../../jw/SchoolCatalog';

// Previewer 首次渲染时不使用组件实例 getter，直接使用模块级不可变配色。
// Builder 的 this 绑定在 Previewer 中不稳定，避免 this.colors 变成 undefined。
const IMPORT_PAGE_COLORS: WakeUpColorScheme = LightScheme;

// ─── Stage 枚举（对应 Kotlin sealed class Stage）───────
enum Stage {
  SelectSchool = 0,
  WebViewLogin = 1,
  ConfigureConfirm = 2
}

// ─── 导入用时间槽行结构 ───────────────────────────────
export class ImportTimeSlotRow { node: number = 0; start: string = ''; end: string = ''; }
interface ImportPeriodEntry {
  start: string;
  end: string;
}

// ─── 时间表工具函数 ──────────────────────────────────
function buildTimeJsonFromRows(rows: ImportTimeSlotRow[]): string {
  const output: ImportTimeSlotRow[] = [];
  for (const row of rows) { const item = new ImportTimeSlotRow(); item.node=row.node; item.start=row.start; item.end=row.end; output.push(item); }
  return JSON.stringify(output);
}

/**
 * 教务直连导入主屏
 * @Entry 页面，替代 Android JwImportActivity
 */
@Entry
@Component
struct JwImportPage {
  @State jwViewModel: JwImportViewModel = new JwImportViewModel();
  @State selectedSchool: JwSchoolInfo | null = null;
  @State stage: Stage = Stage.SelectSchool;
  @State errorMsg: string = "";
  @State statusMsg: string = "";
  @State importFinished: boolean = false;
  @State catalogNoticeSchool: JwSchoolInfo | null = null;
  // ── 导入草稿 (issue#39) — 对齐 Android JwImportActivity draftId / exitDraftState.activeImport ──
  @State draftId: string = "";
  /** Android exitDraftState.activeImport: 选校/解析出课/恢复草稿后置位, 返回键走三选退出 */
  @State activeImport: boolean = false;
  /** 三选退出确认框 — 对齐 Android ExitDraftConfirmationDialog */
  @State showExitConfirm: boolean = false;
  // 深色模式 — 勾选弹窗要跟随全局主题
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;

  // 数据库实例（由 initDatabaseAndSchools 初始化）
  private db: SleepyDatabase | null = null;
  private repo: ScheduleRepository | null = null;

  // 解析后的课程暂存 + 配置确认状态（完整保留 Kotlin 字段）
  @State parsedCourses: JwCourse[] = [];
  @State parsedSchool: JwSchoolInfo | null = null;
  @State configStartDate: string = "";
  private configTimeJson: string = "";
  @State configRows: ImportTimeSlotRow[] = [];
  @State confirmError: string = "";

  // 逐组勾选 — 对齐 Android JwImportActivity.kt 的 courseSelectionDone / CourseSelectionSheet 分支
  // 解析成功后先弹勾选界面, 用户确认挑出的课程后才进落库流程。
  @State showCourseSelection: boolean = false;
  /** 待勾选的课程(解析后的全部课程, 未过滤) */
  @State selectionCourses: CourseEntity[] = [];
  /** 勾选确认后的课程集合(过滤结果), 落库只用这一份 */
  @State selectedCourses: CourseEntity[] = [];

  // 配置对话框控制器
  private dialogController: CustomDialogController | null = null;

  private get colors(): WakeUpColorScheme {
    // Keep this page deterministic in Previewer: the previewer may expose an
    // incomplete theme singleton during the first render.
    return LightScheme;
  }

  aboutToAppear(): void {
    this.initDatabaseAndSchools();
    // 恢复草稿入口 — 对齐 Android JwImportActivity LaunchedEffect(incomingDraftId)
    const params = router.getParams() as Record<string, Object> | undefined;
    const incomingDraftId: string = params !== undefined && params !== null
      ? ((params['draftId'] as string) ?? '') : '';
    if (incomingDraftId.length > 0) {
      this.restoreDraft(incomingDraftId);
    }
  }

  aboutToDisappear(): void {
    // 页面销毁时清理对话框控制器，防止内存泄漏
    if (this.dialogController) {
      this.dialogController.close();
      this.dialogController = null;
    }
  }

  // 初始化数据库 + 加载学校列表 JSON（从 rawfile 资源）
  private async initDatabaseAndSchools(): Promise<void> {
    try {
      this.db = await SleepyDatabase.init(getContext(this));
      let jsonText = SCHOOL_CATALOG_JSON;
      try {
        const rawfileData = getContext(this).resourceManager.getRawFileContentSync('schools.json');
        const decoded = new util.TextDecoder('utf-8').decode(rawfileData);
        if (decoded.trim().length > 0) {
          jsonText = decoded;
        } else {
          console.warn('[JwImport] schools.json rawfile returned empty; using embedded catalog');
        }
      } catch (resourceError) {
        console.warn(`[JwImport] rawfile unavailable; using embedded catalog: ${resourceError}`);
      }
      this.jwViewModel.loadSchoolsFromJson(jsonText);
      console.info(`[JwImport] schools loaded: ${this.jwViewModel.schools.length}`);
    } catch (e) {
      console.error(`[JwImport] initDatabaseAndSchools failed: ${e}`);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_schools_init_failed'));
    }
  }

  // ─── 导入草稿 (issue#39) — 对齐 Android JwImportActivity checkpoint/exit/restore ───

  /** 当前导入进度快照 — 对齐 Android currentDraftSnapshot; 无校时返回 null */
  private buildSnapshot(): JwImportDraftSnapshot | null {
    const periods: JwImportDraftPeriod[] = [];
    for (const r of this.configRows) {
      const p: JwImportDraftPeriod = { node: r.node, start: r.start, end: r.end };
      periods.push(p);
    }
    if (this.parsedSchool === null) {
      return null;
    }
    const snapshot: JwImportDraftSnapshot = {
      school: this.parsedSchool,
      courses: this.parsedCourses,
      periods: periods,
      termStartDate: this.configStartDate,
      tableName: '',
      smartConfigJson: '',
      phase: this.stage === Stage.ConfigureConfirm ? DRAFT_PHASE_CONFIGURE_CONFIRM : DRAFT_PHASE_WEBVIEW_LOGIN,
      termWeekCount: 0,
      termWeekText: null,
      datedCourseOrigin: '',
      importSourceJson: '',
      selectedSgAdapterId: '',
      comboScheduleJson: ''
    };
    return snapshot;
  }

  /** Android checkpointDraft: 草稿已存在时, 配置字段变更即落盘 */
  private checkpointDraft(): void {
    if (this.draftId.length === 0 || !this.db) {
      return;
    }
    this.persistSnapshot(this.draftId, false);
  }

  /** Android handleExitChoice(KeepDraft): 无草稿先建, 有草稿即更新, 然后返回 */
  private keepDraftAndExit(): void {
    const id: string = this.draftId.length > 0 ? this.draftId : util.generateRandomUUID(true);
    this.draftId = id;
    this.persistSnapshot(id, true);
  }

  /** 落盘快照 — keep=true 时完成后返回上一页(Android KeepDraft → finish) */
  private async persistSnapshot(id: string, keep: boolean): Promise<void> {
    let ok: boolean = false;
    try {
      if (!this.db) {
        this.db = await SleepyDatabase.init(getContext(this));
      }
      const snapshot = this.buildSnapshot();
      if (snapshot === null) {
        return;
      }
      const repo = new ScheduleRepository(this.db);
      const payload: string = JwImportDraftCodec.toJson(snapshot);
      const existing = await repo.getImportDraft(id);
      const entity = new ImportDraftEntity({
        id: id,
        sourceType: 'jw',
        sourceUrl: snapshot.school.url,
        payloadJson: payload,
        createdAt: existing !== null ? existing.createdAt : Date.now(),
        updatedAt: Date.now()
      });
      if (existing !== null) {
        await repo.updateImportDraft(entity);
      } else {
        await repo.saveImportDraft(entity);
      }
      ok = true;
    } catch (e) {
      console.error(`[JwImport] persistSnapshot failed: ${e}`);
    } finally {
      if (keep) {
        router.back();
      }
      this.showExitConfirm = false;
    }
    void ok;
  }

  /** Android handleExitChoice(DeleteDraft): 有草稿先删, 然后返回 */
  private async deleteDraftAndExit(): Promise<void> {
    try {
      if (this.draftId.length > 0 && this.db) {
        const repo = new ScheduleRepository(this.db);
        await repo.deleteImportDraft(this.draftId);
        this.draftId = '';
      }
    } catch (e) {
      console.error(`[JwImport] deleteDraftAndExit failed: ${e}`);
    }
    this.showExitConfirm = false;
    router.back();
  }

  /** Android requestExit: 活跃导入 → 三选确认; 否则直接返回 */
  private requestExit(): void {
    if (this.activeImport) {
      this.showExitConfirm = true;
    } else {
      router.back();
    }
  }

  /** Android LaunchedEffect(incomingDraftId): 载入草稿并按 phase 续做 */
  private async restoreDraft(draftId: string): Promise<void> {
    try {
      const db = await SleepyDatabase.init(getContext(this));
      this.db = db;
      const repo = new ScheduleRepository(db);
      const entity = await repo.getImportDraft(draftId);
      if (entity === null) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_drafts_empty'));
        return;
      }
      const snapshot: JwImportDraftSnapshot | null = JwImportDraftCodec.fromJson(entity.payloadJson);
      if (snapshot === null) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_drafts_empty'));
        return;
      }
      this.draftId = draftId;
      this.parsedSchool = snapshot.school;
      this.selectedSchool = snapshot.school;
      this.parsedCourses = snapshot.courses;
      this.configStartDate = snapshot.termStartDate;
      const rows: ImportTimeSlotRow[] = [];
      for (const p of snapshot.periods) {
        const row: ImportTimeSlotRow = new ImportTimeSlotRow();
        row.node = p.node;
        row.start = p.start;
        row.end = p.end;
        rows.push(row);
      }
      this.configRows = rows;
      this.activeImport = true;
      if (snapshot.courses.length > 0) {
        this.selectedCourses = this.jwViewModel.toCourseEntities(snapshot.courses, 1, '#FF6750A4');
        this.stage = Stage.ConfigureConfirm;
        this.showConfigDialog();
      } else {
        this.stage = Stage.WebViewLogin;
      }
    } catch (e) {
      console.error(`[JwImport] restoreDraft failed: ${e}`);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_drafts_empty'));
    }
  }

  /** Android completeImport: 导入成功即删草稿 */
  private async completeImport(): Promise<void> {
    try {
      if (this.draftId.length > 0 && this.db) {
        const repo = new ScheduleRepository(this.db);
        await repo.deleteImportDraft(this.draftId);
        this.draftId = '';
      }
    } catch (e) {
      console.error(`[JwImport] completeImport failed: ${e}`);
    }
  }

  // ─── 学校选择回调（完整保留 Kotlin onSchoolSelected）───
  private onSchoolSelected = (school: JwSchoolInfo): void => {
    const protocolSupported = this.jwViewModel.supportsProtocol(school.type);
    if (!schoolCanImport(school, protocolSupported) || isSchoolUnverified(school)) {
      this.catalogNoticeSchool = school;
      return;
    }
    this.selectedSchool = school;
    this.activeImport = true;
    this.stage = Stage.WebViewLogin;
    this.errorMsg = "";
  };

  private confirmCatalogNotice(): void {
    const school = this.catalogNoticeSchool;
    if (!school) {
      return;
    }
    this.catalogNoticeSchool = null;
    if (isSchoolUnverified(school) && schoolCanImport(school, this.jwViewModel.supportsProtocol(school.type))) {
      this.selectedSchool = school;
      this.stage = Stage.WebViewLogin;
      this.errorMsg = "";
    }
  }

  // ─── WebView HTML 抓取回调（完整保留 Kotlin onHtmlCaptured）───
  private onHtmlCaptured = (html: string, school: JwSchoolInfo, periods: PeriodInfo[]): void => {
    console.log(`[JwImport] onHtmlCaptured htmlLen=${html.length} type=${school.type} periods=${periods.length}`);
    this.statusMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_parsing'));
    this.errorMsg = "";

    try {
      const courses = this.jwViewModel.parseHtml(html, school.type || "");
      console.log(`[JwImport] parseHtml returned ${courses.length} courses`);

      if (courses.length === 0) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.jw_parse_empty'));
        this.statusMsg = "";
        return;
      }

      // 不直接落库，进配置确认页（完整保留 Kotlin 逻辑）
      this.parsedCourses = courses;
      this.parsedSchool = school;
      // Android L705 — 解析出课即视为活跃导入, 返回键走三选退出
      this.activeImport = true;

      // 根据课程实际节次数生成行；
      // 如果 WebView 抓到 periods 则预填，否则空行让用户填
      let maxNode = 1;
      for (const c of courses) {
        const maxVal = Math.max(c.startNode, c.endNode);
        if (maxVal > maxNode) maxNode = maxVal;
      }

      const periodMap = new Map<number, ImportPeriodEntry>();
      for (const p of periods) {
        const periodEntry: ImportPeriodEntry = { start: p.start, end: p.end };
        periodMap.set(p.node, periodEntry);
      }

      this.configRows = [];
      for (let node = 1; node <= maxNode; node++) {
        const filled = periodMap.get(node);
        this.configRows.push({
          node: node,
          start: filled ? filled.start : "",
          end: filled ? filled.end : ""
        });
      }
      this.configStartDate = "";
      this.configTimeJson = "";
      this.confirmError = "";
      this.stage = Stage.ConfigureConfirm;
      this.statusMsg = "";
      // 2026-10-26 用户定令: 解析成功后先逐组勾选, 用户确认挑出的课程后才进导入确认。
      // 对齐 Android JwImportActivity.kt 的 courseSelectionDone 分支。
      this.openCourseSelection();
    } catch (e) {
      console.error(`[JwImport] parseHtml failed: ${e}`);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_parse_failed_hm', (e as Error).message));
      this.statusMsg = "";
    }
  };

  // 显示配置确认弹窗
  private showConfigDialog(): void {
    this.dialogController = new CustomDialogController({
      builder: this.ConfigDialogBuilder(),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: true
    });
    this.dialogController.open();
  }

  // ─── 配置确认对话框（完整保留 Kotlin ConfigureConfirm 阶段）───
  @Builder
  ConfigDialogBuilder() {
    Column() {
      // 标题区域
      Column() {
        Text($r('app.string.pg_confirm_periods'))
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .fontWeight(FontWeight.Bold)
          .fontColor(IMPORT_PAGE_COLORS.onSurface)
        Text($r('app.string.export_course_count', this.selectedCourses.length))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
          .margin({ top: 4 })
      }
      .width('100%')
      .padding({ top: 20, bottom: 12, left: 20, right: 20 })
      .alignItems(HorizontalAlign.Start)

      // 滚动内容区
      Scroll() {
        Column() {
          // 学期起始日输入
          Column() {
            Text($r('app.string.import_week_start'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
              .padding({ bottom: 4 })
            TextInput({ placeholder: $r('app.string.pg_date_placeholder'), text: this.configStartDate })
              .width('100%')
              .height(40)
              .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
              .borderRadius(8)
              .padding({ left: 12 })
              .fontColor(IMPORT_PAGE_COLORS.onSurface)
              .onChange((value: string) => {
                this.configStartDate = value;
                this.confirmError = "";
                // Android checkpointDraft: 草稿进行中时, 配置字段变更即落盘
                this.checkpointDraft();
              })
          }
          .width('100%')
          .margin({ bottom: 12 })

          // 节次时间编辑标题
          Text($r('app.string.pg_periods_table_title'))
            .fontSize(SleepyTypography.titleSmall.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(IMPORT_PAGE_COLORS.onSurface)
            .width('100%')
            .margin({ bottom: 8 })

          // 节次时间行列表
          ForEach(this.configRows, (row: ImportTimeSlotRow, index: number) => {
            Row() {
              Text(`${row.node}`)
                .fontSize(SleepyTypography.bodySmall.fontSize)
                .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
                .width(24)

              TextInput({ placeholder: "HH:mm", text: row.start })
                .width(70)
                .height(36)
                .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
                .borderRadius(6)
                .fontSize(SleepyTypography.labelLarge.fontSize)
                .textAlign(TextAlign.Center)
                .fontColor(IMPORT_PAGE_COLORS.onSurface)
                .onChange((value: string) => {
                  const newRows: ImportTimeSlotRow[] = this.configRows.slice();
                  const oldRow: ImportTimeSlotRow = newRows[index];
                  newRows[index] = { node: oldRow.node, start: value, end: oldRow.end };
                  this.configRows = newRows;
                  this.confirmError = "";
                  // Android checkpointDraft: 草稿进行中时, 配置字段变更即落盘
                  this.checkpointDraft();
                })

              Text("~")
                .fontSize(SleepyTypography.bodySmall.fontSize)
                .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
                .margin({ left: 6, right: 6 })

              TextInput({ placeholder: "HH:mm", text: row.end })
                .width(70)
                .height(36)
                .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
                .borderRadius(6)
                .fontSize(SleepyTypography.labelLarge.fontSize)
                .textAlign(TextAlign.Center)
                .fontColor(IMPORT_PAGE_COLORS.onSurface)
                .onChange((value: string) => {
                  const newRows: ImportTimeSlotRow[] = this.configRows.slice();
                  const oldRow: ImportTimeSlotRow = newRows[index];
                  newRows[index] = { node: oldRow.node, start: oldRow.start, end: value };
                  this.configRows = newRows;
                  this.confirmError = "";
                  // Android checkpointDraft persistence fires on each config field change
                  this.checkpointDraft();
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Start)
            .alignItems(VerticalAlign.Center)
            .margin({ bottom: 4 })
          }, (row: ImportTimeSlotRow) => `${row.node}`)

          // 错误提示
          if (this.confirmError) {
            Text(this.confirmError)
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.error)
              .margin({ top: 8 })
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 360 })

      // 按钮区（完整保留 Kotlin confirmButton + dismissButton）
      Row() {
        Button($r('app.string.back'))
          .type(ButtonType.Normal)
          .backgroundColor(Color.Transparent)
          .fontColor(IMPORT_PAGE_COLORS.primary)
          .onClick(() => {
            // 勾选在导入确认之前, "返回"退回勾选界面重新挑课程(不是丢弃整次导入)
            if (this.dialogController) this.dialogController.close();
            this.openCourseSelection();
          })

        Button($r('app.string.jw_config_confirm'))
          .type(ButtonType.Normal)
          .backgroundColor(IMPORT_PAGE_COLORS.primary)
          .fontColor(IMPORT_PAGE_COLORS.onPrimary)
          .borderRadius(20)
          .onClick(() => {
            this.confirmImport();
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .padding({ right: 20, bottom: 20, top: 12 })
    }
    .width('90%')
    .backgroundColor(IMPORT_PAGE_COLORS.surface)
    .borderRadius(16)
  }

  // ─── 确认导入（完整保留 Kotlin confirmButton onClick 验证逻辑）───
  private confirmImport(): void {
    // 验证起始日期格式
    if (!this.configStartDate || !/^\d{4}-\d{2}-\d{2}$/.test(this.configStartDate)) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.start_date_format'));
      return;
    }

    // 验证节次时间完整性
    const emptyRows = this.configRows.filter(r => !r.start || !r.end);
    if (emptyRows.length > 0) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required', emptyRows[0].node));
      return;
    }

    // 验证时间格式 + 开始<结束
    const invalidRows = this.configRows.filter(r => {
      const startValid = /^\d{2}:\d{2}$/.test(r.start);
      const endValid = /^\d{2}:\d{2}$/.test(r.end);
      return !startValid || !endValid || r.start >= r.end;
    });
    if (invalidRows.length > 0) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_invalid', invalidRows[0].node));
      return;
    }

    this.confirmError = "";
    this.configTimeJson = buildTimeJsonFromRows(this.configRows);
    this.statusMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_parsing'));

    if (this.dialogController) this.dialogController.close();

    // 勾选已在解析成功后完成(见 onHtmlCaptured), 这里直接落库
    this.performImport();
  }

  // ─── 打开逐组勾选界面 ───
  private openCourseSelection(): void {
    // 课程实体在勾选前先建好(tableId 落库时才补), 保证 groupId 与落库一致
    const entities: CourseEntity[] = this.jwViewModel.toCourseEntities(this.parsedCourses, 0, '#FF6750A4');
    this.selectionCourses = entities;
    this.showCourseSelection = true;
    this.statusMsg = "";
  }

  // ─── 勾选确认 → 用过滤后的课程进导入确认 ───
  // 对齐 Android JwImportActivity.kt 682-710 的 onConfirm 分支:
  //   filtered = preview.parseResult.courses.filter { importCourseGroupKey(it) in selectedKeys }
  //   filtered 为空 → 提示 import_selection_empty, 不进导入确认
  private onCourseSelectionConfirmed(result: CourseSelectionResult): void {
    this.showCourseSelection = false;
    if (result.courses.length === 0) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_selection_empty'));
      this.statusMsg = "";
      return;
    }
    this.selectedCourses = result.courses;
    this.showConfigDialog();
  }

  // ─── 勾选关闭 → 放弃本次导入 ───
  private onCourseSelectionDismissed(): void {
    this.showCourseSelection = false;
    this.statusMsg = "";
    this.stage = Stage.SelectSchool;
    this.parsedCourses = [];
    this.selectedCourses = [];
  }

  // ─── 执行实际导入操作（完整保留 Kotlin scope.launch 导入逻辑）───
  private async performImport(): Promise<void> {
    try {
      let maxNode = 1;
      for (const r of this.configRows) {
        if (r.node > maxNode) maxNode = r.node;
      }

      const school = this.parsedSchool;
      if (!school) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_school_lost'));
        this.statusMsg = "";
        return;
      }

      if (!this.db) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_db_not_init'));
        this.statusMsg = "";
        return;
      }

      // 使用已初始化的数据库实例创建 Repository
      this.repo = new ScheduleRepository(this.db);

      // 创建课表 → 插入课程（对应 Kotlin jwViewModel.importAsNewTable）
      const tableName = getContext(this).resourceManager.getStringSync($r('app.string.jw_import_title', this.selectedSchool?.name || ''));
      const tableId = await this.repo.insertTable(new TimeTableEntity({
        name: tableName,
        startDate: this.configStartDate,
        maxWeek: 20,
        nodesPerDay: maxNode,
        timeJson: this.configTimeJson || DEFAULT_TIME_JSON,
        isDefault: false
      }));

      // 只落库用户勾选确认过的课程(过滤后的集合), 未勾选的课程不进库
      // ArkTS 不支持结构化类型, 逐字段复制(与 ScheduleRepository.insertCoursesKeepingGroups 同写法)
      const entities: CourseEntity[] = this.selectedCourses.map(
        (c: CourseEntity): CourseEntity => {
          const tagged: CourseEntity = new CourseEntity({
            id: c.id, groupId: c.groupId, tableId: tableId, courseName: c.courseName,
            teacher: c.teacher, room: c.room, note: c.note, alias: c.alias, day: c.day,
            startNode: c.startNode, step: c.step, startWeek: c.startWeek, endWeek: c.endWeek,
            type: c.type, color: c.color, colorMode: c.colorMode, ownTime: c.ownTime,
            isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
            startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level,
            fixedDate: c.fixedDate
          });
          return tagged;
        });
      await this.repo.insertCourses(entities);

      console.log(`[JwImport] importAsNewTable tableId=${tableId} courses=${entities.length}`);
      // Android JwImportActivity.kt:302 — 成功导入后把 stableKey 提进最近学校。
      if (school) {
        touchRecentJwSchool(school);
      }
      this.statusMsg = getContext(this).resourceManager.getStringSync($r('app.string.jw_import_success', entities.length));
      // Android completeImport — 导入成功即删除进行中的草稿
      await this.completeImport();
      this.importFinished = true;

      // 延迟后自动返回（对应 Kotlin LaunchedEffect → finish()）
      setTimeout(() => {
        // SDK 验证: router.back() 返回上一页
        router.back();
      }, 1500);
    } catch (e) {
      console.error(`[JwImport] import failed: ${e}`);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_import_failed_hm', (e as Error).message));
      this.statusMsg = "";
    }
  }

  build() {
    Stack() {
      // ── 主内容区域 ──────────────────────────────
      if (this.importFinished) {
        // 导入完成状态（完整保留 Kotlin importFinished → finish() 流程）
        Column() {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(48)
            .fontColor(['#4CAF50'])
            .margin({ bottom: 12 })
          Text($r('app.string.pg_import_done'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .fontWeight(FontWeight.Bold)
            .fontColor('#4CAF50')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(IMPORT_PAGE_COLORS.background)
      } else if (this.stage === Stage.SelectSchool) {
        // 学校选择阶段
        SchoolSelectScreen({
          viewModel: this.jwViewModel,
          onSchoolSelected: this.onSchoolSelected,
          onBack: () => {
            // Android onBackPressed → requestExit: 活跃导入走三选退出, 否则直接返回
            this.requestExit();
          }
        })
      } else if (this.stage === Stage.WebViewLogin) {
        // WebView 登录阶段
        if (this.selectedSchool) {
          JwWebViewLoginScreen({
            school: this.selectedSchool,
            onHtmlCaptured: this.onHtmlCaptured,
            onBack: () => {
              // Android WebView 阶段返回键 → requestExit (三选退出 / 直接返回)
              this.requestExit();
            }
          })
        } else {
          // 回退：无选中学校时返回选择页
          Column() {
            Text($r('app.string.pg_loading_ascii'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(IMPORT_PAGE_COLORS.background)
          .onAppear(() => {
            this.stage = Stage.SelectSchool;
          })
        }
      }

      // ── 错误提示条（完整保留 Kotlin errorMsg Card）────
      if (this.errorMsg) {
        Column() {
          Row() {
            SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
              .fontSize(16)
              .fontColor([IMPORT_PAGE_COLORS.onErrorContainer])
              .margin({ right: 8 })
            Text(this.errorMsg)
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onErrorContainer)
              .layoutWeight(1)
          }
          .width('100%')
          .padding(12)
          .backgroundColor(IMPORT_PAGE_COLORS.errorContainer)
          .borderRadius(8)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .position({ bottom: 80, left: 0 })
        .onClick(() => { this.errorMsg = ""; })
      }

      // ── 状态提示条（完整保留 Kotlin statusMsg Snackbar）───
      if (this.statusMsg) {
        Column() {
          Text(this.statusMsg)
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(IMPORT_PAGE_COLORS.onSurface)
            .padding(12)
            .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
            .borderRadius(8)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .position({ bottom: 16, left: 0 })
      }

      // ── 目录门控提示（对齐 Android catalogNotice AlertDialog）────
      if (this.catalogNoticeSchool) {
        Column() {
          Column() {
            Text(this.catalogNoticeSchool.name)
              .fontSize(SleepyTypography.titleMedium.fontSize)
              .fontWeight(FontWeight.Bold)
              .fontColor(IMPORT_PAGE_COLORS.onSurface)
            Text(this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
              && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))
              ? $r('app.string.jw_catalog_unverified_message')
              : $r('app.string.jw_catalog_pending_message'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
              .margin({ top: 8 })
            Row() {
              Text($r('app.string.action_close'))
                .fontSize(SleepyTypography.bodyMedium.fontSize)
                .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
                .onClick(() => { this.catalogNoticeSchool = null; })
              if (this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
                && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))) {
                Text($r('app.string.jw_catalog_try'))
                  .fontSize(SleepyTypography.bodyMedium.fontSize)
                  .fontColor(IMPORT_PAGE_COLORS.primary)
                  .fontWeight(FontWeight.Bold)
                  .margin({ left: 24 })
                  .onClick(() => this.confirmCatalogNotice())
              }
            }
            .margin({ top: 16 })
            .justifyContent(FlexAlign.End)
            .width('100%')
          }
          .padding(20)
          .borderRadius(16)
          .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
          .width('86%')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor('#99000000')
        .onClick(() => { this.catalogNoticeSchool = null; })
      }

      // ── 三选退出确认 (对齐 Android ExitDraftConfirmationDialog) ──
      if (this.showExitConfirm) {
        Column() {
          Column() {
            Text($r('app.string.jw_import_exit_title'))
              .fontSize(SleepyTypography.titleMedium.fontSize)
              .fontWeight(FontWeight.Bold)
              .fontColor(IMPORT_PAGE_COLORS.onSurface)
            Text($r('app.string.jw_import_exit_message'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
              .margin({ top: 8 })
            Button($r('app.string.jw_import_exit_delete_draft'))
              .width('100%').height(40).borderRadius(14).margin({ top: 16 })
              .backgroundColor(IMPORT_PAGE_COLORS.errorContainer)
              .fontColor(IMPORT_PAGE_COLORS.onErrorContainer)
              .onClick(() => { this.deleteDraftAndExit(); })
            Button($r('app.string.jw_import_exit_continue'))
              .width('100%').height(40).borderRadius(14).margin({ top: 8 })
              .backgroundColor(IMPORT_PAGE_COLORS.primary)
              .fontColor(IMPORT_PAGE_COLORS.onPrimary)
              .onClick(() => { this.showExitConfirm = false; })
            Button($r('app.string.jw_import_exit_keep_draft'))
              .width('100%').height(40).borderRadius(14).margin({ top: 8 })
              .backgroundColor(IMPORT_PAGE_COLORS.secondaryContainer)
              .fontColor(IMPORT_PAGE_COLORS.onSecondaryContainer)
              .onClick(() => { this.keepDraftAndExit(); })
          }
          .alignItems(HorizontalAlign.Start)
          .padding(20)
          .borderRadius(16)
          .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
          .width('86%')
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor('#99000000')
        .onClick(() => { this.showExitConfirm = false; })
      }

      // ── 逐组勾选弹窗 (对齐 Android JwImportActivity.kt CourseSelectionSheet 分支) ──
      if (this.showCourseSelection) {
        CourseSelectionSheet({
          visible: true,
          courses: this.selectionCourses,
          isDark: this.isDark,
          onConfirm: (result: CourseSelectionResult) => { this.onCourseSelectionConfirmed(result); },
          onDismiss: () => { this.onCourseSelectionDismissed(); }
        });
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(IMPORT_PAGE_COLORS.background)
  }
}
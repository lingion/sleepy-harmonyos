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
import { PeriodInfo, JwDiagnosticCollector, JwCaptureDiagnosticSummary } from './JwWebViewLoginScreen';
import { SchoolSelectScreen } from './SchoolSelectScreen';
import { JwWebViewLoginScreen } from './JwWebViewLoginScreen';
import { TimeTableEntity, DEFAULT_TIME_JSON, CourseEntity, SmartPeriodConfig, TimeSlotRow } from '../../model/ScheduleData';
import { PeriodTableEntity } from '../../model/PeriodTableData';
import { SleepyDatabase } from '../../database/SleepyDatabase';
import { ScheduleRepository } from '../../model/ScheduleRepository';
import { applyNewTableImport } from '../../utils/ImportApplier';
import { importCourseGroupKey } from '../../utils/ImportSelectionGroup';
import { inferSmartPeriodConfig, firstMissingCourseNode } from '../../utils/TimeTableUtils';
import { timeJsonForAppend } from '../../utils/CourseImportPolicy';
import { validateSchedule } from '../../model/EffectivePeriodResolver';
import { TimeSlotEditor, PeriodTableOption, resolveAutoPeriodConfig } from '../../components/TimeSlotEditor';
import { DatePickerField } from '../../components/DateTimePickers';
import { DialogActionButtons } from '../../components/DialogActionButtons';
import { BuilderDialogHost } from '../../components/BuilderDialogHost';
import { CourseSelectionSheet, CourseSelectionResult } from '../../components/CourseSelectionSheet';
import { ImportSheet } from '../../components/ImportSheet';
import { ParseResult } from '../../parser/ScheduleParser';
import { ParsedPeriodTable } from '../../parser/SleepyNativeParser';
import { CourseUpdateDiff, diffImportedCourses } from '../../model/CourseUpdate';
import { STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes } from '../../theme/Theme';
import { touchRecentJwSchool } from '../../jw/RecentJwSchoolsPrefs';
import { ImportDraftEntity } from '../../model/ImportDraftData';
import { DRAFT_PHASE_WEBVIEW_LOGIN, STORAGE_KEY_JW_IMPORT_WRITTEN, DRAFT_PHASE_CONFIGURE_CONFIRM,
  JwImportDraftCodec, JwImportDraftSnapshot, JwImportDraftPeriod, requiresSchoolConfirmation } from '../../jw/JwImportDraft';
import { JwProtocol } from '../../jw/JwProtocol';
import { UcasDetailFetch } from '../../jw/UcasDetailFetch';
import { JwShsmuCaptureCalendar, SHSMU_BASIS_EXISTING_TABLE, SHSMU_BASIS_USER_CONFIRMED } from '../../jw/JwShsmuCaptureCalendar';
import { ParserAttempt } from '../../jw/JwParserRegistry';
import { JwDiagMapper } from '../../jw/JwDiagMapper';
import { JwParseDiagnostics } from '../../jw/JwParseDiagnostics';
import { JwSourcePeriods } from '../../jw/JwSourcePeriods';
import { SourcePeriodRow } from '../../jw/JwExplicitScheduleBounds';
import { JwSourceCalendar } from '../../jw/JwSourceCalendar';
import { JwSourceTableName } from '../../jw/JwSourceTableName';
import { JwSgSourceMetadata } from '../../jw/JwSgSourceMetadata';
import { JwImportReport } from '../../jw/JwImportReport';
import { JwDiagnosticCapture, JwDiagnosticCourseRow, diagnosticCourseRows } from '../../jw/JwDiagnosticCapture';
import { JwCaptureDump, DumpStage, DiagDumpProgress, JwDiagnosticSnapshot, JwDumpSessionTexts, dumpStageLabelKey } from '../../jw/JwCaptureDump';
import { DOM_INVENTORY_JS, STORAGE_JS, LINKS_JS, DIAGNOSTIC_NETWORK_SNAPSHOT_JS,
  DIAGNOSTIC_NETWORK_EXPORT_JS, RESOURCE_REPLAY_JS } from '../../jw/JwDiagnosticJs';
import { FrameCaptureResult, FrameCaptureStatus } from '../../jw/JwWebViewFrameCapture';
import { getVersionName, getVersionCode } from '../../utils/VersionUtils';
import { fullDate } from '../../utils/DateUtils';
import { usableComboScheduleJson } from '../../utils/ImportApplier';
import { promptAction } from '@kit.ArkUI';
import { router } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { common, Want } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { picker, fileIo } from '@kit.CoreFileKit';
import { WakeUpColorScheme, SleepyTypography, LightScheme, DarkScheme, colors } from '../../theme/Theme';
import { resolveThemeScheme } from '../../theme/ThemeResolver';
import { SCHOOL_CATALOG_JSON } from '../../jw/SchoolCatalog';
import { withAlpha } from '../../utils/HolidayGrey';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../../components/DockThemeSelector';
import {
  dialogShellWidth, dialogShellWideWidth,
  dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight,
  dialogContentPadding, dialogShellBackground, dialogShellBlur,
  dialogBlurOptions
} from '../../components/GlassDialogShell';

// ─── Stage 枚举（对应 Kotlin sealed class Stage）───────
enum Stage {
  SelectSchool = 0,
  WebViewLogin = 1,
  ConfigureConfirm = 2
}

// ─── 导入用时间槽行结构 ───────────────────────────────
export class ImportTimeSlotRow { node: number = 0; start: string = ''; end: string = ''; }

/**
 * glass 动作槽单键 — NativeGlassAlertActionButton (GlassOverlayContent.kt:331-377):
 * min48 胶囊 r24 + actionColor@0.12 底 + actionColor 字 17/21 Medium + h12v8。
 * kt TextButton 在 confirm/dismiss 槽 (LocalGlassAlertAction=true) 收敛到此形态
 * (GlassButtons.kt:339-346); 双键槽 equalCells inset16 gap8 (kt:264-325)。
 */
@Component
struct JwGlassAction {
  @Prop label: string = '';
  @Prop actionColor: string = '';
  @Prop btnEnabled: boolean = true;
  onTap?: () => void;

  build() {
    Button() {
      Text(this.label)
        .fontSize(17)
        .lineHeight(21)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.actionColor)
    }
    .constraintSize({ minHeight: 48 })
      .backgroundColor(withAlpha(this.actionColor, 0.12))
      .borderRadius(24)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .enabled(this.btnEnabled)
      .onClick((): void => {
        if (this.onTap) {
          this.onTap();
        }
      })
  }
}

interface JwBuiltPreview {
  parseResult: ParseResult;
  existingCourses: CourseEntity[];
  timeJson: string;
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
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** 带上下文的实例在 aboutToAppear 里创建, 没有上下文时定位永远返回不可用 */
  private jwViewModel: JwImportViewModel = new JwImportViewModel();
  @State selectedSchool: JwSchoolInfo | null = null;
  @State stage: Stage = Stage.SelectSchool;
  @State errorMsg: string = "";
  @State @Watch('onStatusMsgChanged') statusMsg: string = "";
  @State importFinished: boolean = false;
  @State catalogNoticeSchool: JwSchoolInfo | null = null;
  // ── 报告/排查全量包 (kt:302-311 finishOrReport + kt:1356-1470 报告弹窗 + kt:1476-1556 错误弹窗) ──
  @State reportDialogSchool: JwSchoolInfo | null = null;
  @State reportDiagnosticsExpanded: boolean = false;
  @State dumpProgress: DiagDumpProgress | null = null;
  /** 最近一次导出的结果, 显示在发起导出的弹窗内 */
  @State dumpOutcome: string = '';
  /** 导入确认页的排查包区域, 默认收起 */
  @State confirmDiagnosticsExpanded: boolean = false;
  /** 仅排错的学校, 与 selectedSchool 分开保存, 不影响正常导入 */
  @State diagnosticSchool: JwSchoolInfo | null = null;
  @State diagnosticCapture: JwDiagnosticCapture | null = null;
  /** 当前的目录提示是由排错按钮打开的 */
  private catalogNoticeForDiagnostics: boolean = false;
  /** 抓取和导出的代次: 离开后加一, 迟到的结果据此作废 */
  private captureGeneration: number = 0;
  private dumpGeneration: number = 0;
  /** 正在进行的导出仍要读取网页; 用快照打包或网页内容已读完时为 false */
  private dumpNeedsWebView: boolean = false;
  private lastCaptureResult: FrameCaptureResult | null = null;
  private lastDiagnosticSnapshot: JwDiagnosticSnapshot | null = null;
  private diagnosticCollector: JwDiagnosticCollector | null = null;
  private webViewAlive: boolean = false;
  private statusTimer: number = -1;
  private leaveTimer: number = -1;
  /** 已经开始返回上一页, 之后的返回请求不再重复出栈 */
  private leaving: boolean = false;
  /** 抓课页登记的返回处理: 先关页内弹窗、再退网页历史, 都没有时返回 false */
  private webBackHandler: (() => boolean) | null = null;
  private dumpStepsDone: number = 0;
  /** WebView 销毁后 collector 置空 — 会话 id 保留供 zip 命名 (Android JwDiagnosticSession 是全局 object) */
  private lastSessionId: string = '';
  // ── 导入草稿 (issue#39) — 对齐 Android JwImportActivity draftId / exitDraftState.activeImport ──
  @State draftId: string = "";
  /** Android exitDraftState.activeImport: 选校/解析出课/恢复草稿后置位, 返回键走三选退出 */
  @State activeImport: boolean = false;
  /** 三选退出确认框 — 对齐 Android ExitDraftConfirmationDialog */
  @State showExitConfirm: boolean = false;
  @State targetTableId: number = 0;
  @State updateTable: boolean = false;
  @State updateSourceChecked: boolean = false;
  @State updateSourceError: string = '';
  @State jwImportPreview: ParseResult | null = null;
  @State shsmuStartDialog: boolean = false;
  @State shsmuStartInput: string = '';
  // 深色模式 — 勾选弹窗要跟随全局主题
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) themeKey: string = 'default';
  /** 弹窗壳双分支 — Android LocalUiStyle LiquidGlass && GlassHost 恒在场 */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** 更新确认弹窗 — 对齐 kt:765-784 AlertDialog(update_from_jw_*), 状态驱动双分支壳 */
  @State showUpdateConfirm: boolean = false;

  // 数据库实例（由 initDatabaseAndSchools 初始化）
  private db: SleepyDatabase | null = null;
  private repo: ScheduleRepository | null = null;
  private updateDiff: CourseUpdateDiff | null = null;

  // 解析后的课程暂存 + 配置确认状态（完整保留 Kotlin 字段）
  @State parsedCourses: JwCourse[] = [];
  @State parsedSchool: JwSchoolInfo | null = null;
  /**
   * Android JwImportActivity.kt:223 thuSkippedCount — 清华协议解析时被跳过的不支持安排条数。
   * 真源同口径: lastAttempts 中 type==thu 的首个尝试, matchedFeatures 里
   * 'thu:skipped-unsupported=' 前缀值。0 课错误文案与配置页警示横幅都用它。
   */
  @State thuSkippedCount: number = 0;
  /** 页面实测高度, 弹窗滚动区按它收窄 */
  @State private hostHeight: number = 0;
  @State configStartDate: string = "";
  @State configTableName: string = '';
  @State configTermWeekCount: number = 0;
  @State configTermWeekText: string = '';
  @State configSmartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  @State parsedDatedCourseOrigin: string = '';
  @State importSourceJson: string = '';
  private configComboScheduleJson: string = '';
  private selectedSgAdapterId: string = '';
  /** Android isApplying — 驱动确认/取消键 enabled, 必须可观察 */
  @State isApplying: boolean = false;
  /** Android shsmuStartReply 弹窗局部 calendarError — 仅日期错误标红日期框 */
  @State shsmuError: boolean = false;
  /** Android JwSourceSuggestions(importSourceJson) remember — 配置页来源建议数据源 */
  @State configSourceMeta: Record<string, Object> | null = null;
  private incomingDraftId: string = '';
  /** 首次保存尚未成功的草稿编号: 重试和连点复用它, 不多建行 */
  private pendingDraftId: string = '';
  private shsmuStartReply: ((value: string) => void) | null = null;
  private configTimeJson: string = "";
  @State configRows: ImportTimeSlotRow[] = [];
  @State editorRows: TimeSlotRow[] = [];
  @State periodTableOptions: PeriodTableOption[] = [];
  @State configBindPeriodTableId: number | null = -1;
  private periodTableTimeJsonById: Map<number, string> = new Map<number, string>();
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

  private colors(): WakeUpColorScheme {
    try {
      const currentThemeKey: string = this.themeKey;
      const candidate: WakeUpColorScheme = resolveThemeScheme(currentThemeKey, this.isDark, null);
      if (candidate && typeof candidate.background === 'string' && typeof candidate.onSurface === 'string') {
        return candidate;
      }
    } catch (e) {
      console.warn(`[JwImport] theme lookup failed: ${e}`);
    }
    return this.isDark ? DarkScheme : LightScheme;
  }

  /** 弹窗滚动区高度: 屏幕矮时给标题和按钮留出 reserve, 避免按钮被挤出屏幕 */
  private scrollMax(limit: number, reserve: number): number {
    return this.hostHeight > 0 ? Math.max(96, Math.min(limit, this.hostHeight - reserve)) : limit;
  }

  /** 弹窗壳双分支 — kt nativeActions = uiStyle==LiquidGlass && GlassHost 恒在场 */
  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  aboutToAppear(): void {
    const params = router.getParams() as Record<string, Object> | undefined;
    this.targetTableId = params !== undefined && params !== null && typeof params['targetTableId'] === 'number'
      ? params['targetTableId'] as number : 0;
    this.updateTable = params !== undefined && params !== null && params['updateTable'] === true;
    this.jwViewModel = new JwImportViewModel(getContext(this));
    this.initDatabaseAndSchools();
    // 恢复草稿入口 — 对齐 Android JwImportActivity LaunchedEffect(incomingDraftId)
    const incomingDraftId: string = params !== undefined && params !== null
      ? ((params['draftId'] as string) ?? '') : '';
    this.incomingDraftId = incomingDraftId;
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
    // 还在等学期起始日的抓取流程按取消收尾, 不留挂起的异步任务
    this.replyShsmuStart(false);
    this.captureGeneration++;
    this.cancelDump();
    this.leaving = true;
    if (this.leaveTimer !== -1) {
      clearTimeout(this.leaveTimer);
      this.leaveTimer = -1;
    }
    if (this.statusTimer !== -1) {
      clearTimeout(this.statusTimer);
      this.statusTimer = -1;
    }
  }

  /** 返回上一页, 重复调用只出栈一次 */
  private leavePage(): void {
    if (this.leaving) { return; }
    this.leaving = true;
    if (this.leaveTimer !== -1) {
      clearTimeout(this.leaveTimer);
      this.leaveTimer = -1;
    }
    router.back();
  }

  /** 完成页停留片刻后自动返回 */
  private scheduleLeave(): void {
    if (this.leaving || this.leaveTimer !== -1) { return; }
    this.leaveTimer = setTimeout((): void => {
      this.leaveTimer = -1;
      this.leavePage();
    }, 1500);
  }

  /** 系统返回键: 从最上层弹窗开始逐层处理, 与各自的取消按钮同一收口 */
  /** 导入预览面板登记的返回键处理 */
  private sheetBackHandler: (() => boolean) | null = null;

  onBackPress(): boolean {
    if (this.leaving || this.isApplying) { return true; }
    if (this.errorMsg.length > 0) { this.dismissError(); return true; }
    if (this.showExitConfirm) { this.continueImport(); return true; }
    if (this.reportDialogSchool !== null) { this.closeReportDialog(); return true; }
    if (this.importFinished) { this.leavePage(); return true; }
    if (this.catalogNoticeSchool !== null) { this.catalogNoticeSchool = null; return true; }
    if (this.shsmuStartDialog) { this.replyShsmuStart(false); return true; }
    if (this.diagnosticCapture !== null) { this.diagnosticCapture = null; return true; }
    if (this.showUpdateConfirm) { this.dismissUpdateConfirm(); return true; }
    if (this.jwImportPreview !== null) {
      if (this.sheetBackHandler === null || !this.sheetBackHandler()) { this.requestExit(); }
      return true;
    }
    if (this.showCourseSelection) { this.onCourseSelectionDismissed(); return true; }
    if (this.stage === Stage.WebViewLogin) {
      if (this.webBackHandler === null || !this.webBackHandler()) {
        this.leaveWebView();
      }
      return true;
    }
    this.requestExit();
    return true;
  }

  /** 从教务页面返回学校列表: 取消未完成的抓取和导出, 迟到的结果不再弹出 */
  private leaveWebView(): void {
    this.captureGeneration++;
    this.cancelDump();
    this.replyShsmuStart(false);
    this.statusMsg = '';
    if (this.diagnosticSchool !== null) {
      this.diagnosticSchool = null;
      this.diagnosticCapture = null;
      this.lastCaptureResult = null;
      this.lastDiagnosticSnapshot = null;
    }
    this.stage = Stage.SelectSchool;
  }

  /**
   * 导入确认阶段的界面全在弹窗里, 底下没有页面。错误框或退出确认关掉后,
   * 把用户原先所在的那个弹窗重新打开, 否则只剩一片空白。
   */
  private resumePendingStage(): void {
    if (this.leaving || this.importFinished || this.isApplying || this.reportDialogSchool !== null ||
      this.errorMsg.length > 0 || this.showExitConfirm || this.showCourseSelection || this.jwImportPreview !== null) {
      return;
    }
    if (this.updateTable) {
      if (this.updateDiff !== null) { this.showUpdateConfirmation(); }
      return;
    }
    if (this.stage !== Stage.ConfigureConfirm) { return; }
    if (this.targetTableId > 0 || this.selectedCourses.length === 0) {
      this.openCourseSelection();
      return;
    }
    this.showConfigDialog();
  }

  private dismissError(): void {
    this.errorMsg = '';
    this.resumePendingStage();
  }

  /** 退出确认选「继续导入」或点遮罩 */
  private continueImport(): void {
    this.showExitConfirm = false;
    this.resumePendingStage();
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
      let cityText: string = '';
      try {
        const cityData: Uint8Array =
          await getContext(this).resourceManager.getRawFileContent('school_cities.json');
        cityText = new util.TextDecoder('utf-8').decode(cityData);
      } catch (cityError) {
        // 城市数据只影响同城推荐, 读不到也要能选学校
        console.warn(`[JwImport] school_cities.json unavailable: ${cityError}`);
      }
      this.jwViewModel.loadSchoolsFromJson(jsonText, cityText);
      if (this.jwViewModel.schools.length === 0) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_schools_init_failed'));
      }
      console.info(`[JwImport] schools loaded: ${this.jwViewModel.schools.length}`);
      if (this.updateTable) {
        await this.prepareUpdateTarget();
      }
    } catch (e) {
      console.error(`[JwImport] initDatabaseAndSchools failed: ${e}`);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_schools_init_failed'));
    }
  }

  private async prepareUpdateTarget(): Promise<void> {
    this.updateSourceChecked = false;
    try {
      if (this.targetTableId <= 0 || !this.db) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.cmp_target_table_missing')));
      }
      this.repo = new ScheduleRepository(this.db);
      const table: TimeTableEntity | null = await this.repo.getTable(this.targetTableId);
      if (table === null || !table.jwSchoolSourceVerified) {
        throw new Error('unverified timetable source');
      }
      const school: JwSchoolInfo | null = JwImportDraftCodec.schoolFromSourceJson(
        table.jwSchoolSourceJson, this.jwViewModel.schools, true);
      if (school === null || !schoolCanImport(school, this.jwViewModel.supportsProtocol(school.type))) {
        throw new Error('unavailable timetable source');
      }
      this.selectedSchool = school;
      this.stage = Stage.WebViewLogin;
    } catch (e) {
      this.updateSourceError = getContext(this).resourceManager.getStringSync($r('app.string.pg_school_lost'));
      console.error(`[JwImport] update target validation failed: ${e}`);
    } finally {
      this.updateSourceChecked = true;
    }
  }

  private async confirmTableUpdate(): Promise<void> {
    const diff: CourseUpdateDiff | null = this.updateDiff;
    if (!diff || !this.db || !this.parsedSchool) return;
    // kt:778-780 — isApplying 防重入, finally 复位
    if (this.isApplying) return;
    this.isApplying = true;
    try {
      const repo: ScheduleRepository = this.repo ?? new ScheduleRepository(this.db);
      await repo.updateImportedCourses(this.targetTableId, diff.merged, this.configTimeJson);
      // kt:362-365 applyTableUpdate → finishOrReport(selectedSchool ?: parsedSchool)
      await this.finishOrReport(this.selectedSchool ?? this.parsedSchool);
    } catch (e) {
      // kt:780 — 更新异常只落 jw_parse_failed(message), 无 HEU 提示
      this.errorMsg = getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_parse_failed').id, (e as Error).message);
    } finally {
      this.isApplying = false;
    }
  }

  private showUpdateConfirmation(): void {
    const diff: CourseUpdateDiff | null = this.updateDiff;
    if (!diff) return;
    // kt:765-784 — GlassAlertDialog(update_from_jw_title/summary[/no_changes] +
    // TextButton confirm/dismiss); 状态驱动内联双分支壳 (UpdateConfirmDialog)
    this.showUpdateConfirm = true;
  }

  /** kt:777 — confirm enabled = !isApplying && 有变更 */
  private updateHasChanges(): boolean {
    const diff: CourseUpdateDiff | null = this.updateDiff;
    if (diff === null) { return false; }
    return diff.added.length > 0 || diff.changed.length > 0 || diff.removed.length > 0;
  }

  /** kt:777-782 confirm onClick — applyTableUpdate; 无变更时确认键禁用 (仅取消返回) */
  private confirmUpdateFromJw(): void {
    if (this.isApplying || !this.updateHasChanges()) { return; }
    this.showUpdateConfirm = false;
    this.confirmTableUpdate().catch((e: Error): void => {
      console.error(`[JwImport] table update failed: ${e.message}`);
    });
  }

  /** kt:766/783 onDismissRequest & dismiss = requestExit */
  private dismissUpdateConfirm(): void {
    this.showUpdateConfirm = false;
    this.requestExit();
  }

  // ─── 导入草稿 (issue#39) — 对齐 Android JwImportActivity checkpoint/exit/restore ───

  /** 当前导入进度快照 — 对齐 Android currentDraftSnapshot; 无校时返回 null */
  private buildSnapshot(): JwImportDraftSnapshot | null {
    const periods: JwImportDraftPeriod[] = [];
    for (const r of this.configRows) {
      const p: JwImportDraftPeriod = { node: r.node, start: r.start, end: r.end };
      periods.push(p);
    }
    const school: JwSchoolInfo | null = this.selectedSchool ?? this.parsedSchool;
    if (school === null) {
      return null;
    }
    const snapshot: JwImportDraftSnapshot = {
      school: school,
      courses: this.parsedCourses,
      periods: periods,
      termStartDate: this.configStartDate,
      tableName: this.configTableName,
      smartConfigJson: JSON.stringify(this.configSmartConfig),
      phase: this.parsedCourses.length > 0 ? DRAFT_PHASE_CONFIGURE_CONFIRM : DRAFT_PHASE_WEBVIEW_LOGIN,
      // 越界周数写进草稿会让整份草稿读不回来, 原文另存在 termWeekText
      termWeekCount: this.configTermWeekCount >= 0 && this.configTermWeekCount <= 366 ? this.configTermWeekCount : 0,
      termWeekText: this.configTermWeekText,
      datedCourseOrigin: this.parsedDatedCourseOrigin,
      importSourceJson: this.importSourceJson,
      selectedSgAdapterId: this.selectedSgAdapterId,
      comboScheduleJson: this.configComboScheduleJson,
      targetTableId: this.targetTableId > 0 ? this.targetTableId : 0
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
    let id: string = this.draftId;
    if (id.length === 0) {
      if (this.pendingDraftId.length === 0) {
        this.pendingDraftId = util.generateRandomUUID(true);
      }
      id = this.pendingDraftId;
    }
    this.persistSnapshot(id, true);
  }

  /** 落盘快照 — keep=true 时完成后返回上一页(Android KeepDraft → finish) */
  private async persistSnapshot(id: string, keep: boolean): Promise<void> {
    let ok: boolean = false;
    // 在任何等待之前判定: 已认领的草稿若被删掉, 迟到的保存不能把它写回来
    const create: boolean = id !== this.draftId;
    try {
      if (!this.db) {
        this.db = await SleepyDatabase.init(getContext(this));
      }
      const snapshot = this.buildSnapshot();
      if (snapshot === null) {
        ok = true;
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
      } else if (create) {
        await repo.saveImportDraft(entity);
        this.draftId = id;
        this.pendingDraftId = '';
      }
      ok = true;
    } catch (e) {
      console.error(`[JwImport] persistSnapshot failed: ${e}`);
    } finally {
      if (keep) {
        this.showExitConfirm = false;
        if (ok) {
          this.leavePage();
        } else {
          // 草稿没存上就返回等于丢进度, 留在页面让用户重试
          this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.cmp_save_failed_retry').id);
        }
      }
    }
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
    this.leavePage();
  }

  /** Android requestExit: 活跃导入 → 三选确认; 否则直接返回 */
  private requestExit(): void {
    if (this.isApplying) return;
    // 更新已有课表从不写草稿
    if (this.updateTable) {
      this.leavePage();
      return;
    }
    if (this.activeImport) {
      this.showExitConfirm = true;
    } else {
      this.leavePage();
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
      // 目标课表可能已被删除, 删了就按新建课表续做
      this.targetTableId = snapshot.targetTableId > 0 && (await repo.getTable(snapshot.targetTableId)) !== null
        ? snapshot.targetTableId : 0;
      this.parsedSchool = snapshot.school;
      this.selectedSchool = snapshot.school;
      this.parsedCourses = snapshot.courses;
      this.configStartDate = snapshot.termStartDate;
      this.configTableName = snapshot.tableName || getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_import_title').id, snapshot.school.name);
      this.configTermWeekCount = snapshot.termWeekCount;
      this.configTermWeekText = snapshot.termWeekText ??
        (snapshot.termWeekCount > 0 ? String(snapshot.termWeekCount) : JwImportPage.maxEndWeekText(snapshot.courses));
      this.configTermWeekCount = /^\d+$/.test(this.configTermWeekText) ? parseInt(this.configTermWeekText, 10) : 0;
      this.parsedDatedCourseOrigin = snapshot.datedCourseOrigin;
      this.importSourceJson = snapshot.importSourceJson;
      this.configComboScheduleJson = snapshot.comboScheduleJson;
      this.selectedSgAdapterId = snapshot.selectedSgAdapterId;
      const rows: ImportTimeSlotRow[] = [];
      for (const p of snapshot.periods) {
        const row: ImportTimeSlotRow = new ImportTimeSlotRow();
        row.node = p.node;
        row.start = p.start;
        row.end = p.end;
        rows.push(row);
      }
      this.configSmartConfig = resolveAutoPeriodConfig(rows.map((r: ImportTimeSlotRow): TimeSlotRow =>
        new TimeSlotRow(r.node, r.start, r.end, '')), SmartPeriodConfig.fromJson(snapshot.smartConfigJson)) ??
        new SmartPeriodConfig({ totalPeriods: Math.max(1, rows.length), startTime: rows[0]?.start || '08:00' });
      this.configRows = rows;
      this.configBindPeriodTableId = -1;
      this.configTimeJson = buildTimeJsonFromRows(this.configRows);
      this.activeImport = true;
      if (snapshot.phase === DRAFT_PHASE_CONFIGURE_CONFIRM) {
        this.selectedCourses = this.jwViewModel.toCourseEntities(snapshot.courses, 0, '#FF6750A4');
        this.stage = Stage.ConfigureConfirm;
        if (this.targetTableId > 0) {
          this.openCourseSelection();
        } else {
          this.showConfigDialog();
        }
      } else if (requiresSchoolConfirmation(snapshot)) {
        this.catalogNoticeSchool = snapshot.school;
        this.stage = Stage.SelectSchool;
      } else {
        this.stage = Stage.WebViewLogin;
      }
    } catch (e) {
      console.error(`[JwImport] restoreDraft failed: ${e}`);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_drafts_empty'));
    }
  }

  private static maxEndWeekText(courses: JwCourse[]): string {
    let last: number = 0;
    for (const c of courses) { last = Math.max(last, c.endWeek); }
    return last > 0 ? String(last) : '';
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

  // ─── 成功收口 finishOrReport (kt:302-311) ───────────────────────────
  // 离线回路: unverified 学校成功后先弹报告弹窗(复制文本 + 拉起 QQ 群粘贴);
  // supported 学校维持静默完成。两条成功路径(新建/更新/追加)都从这里收口。
  private async finishOrReport(school: JwSchoolInfo | null): Promise<void> {
    // 导入真正落库后才记「最近导入的学校」— 选校/登录页往返不算 (kt:304)
    if (school !== null) {
      touchRecentJwSchool(school);
    }
    // 添加页凭此关闭; 停在报告弹窗时离开也算写入成功
    AppStorage.setOrCreate<boolean>(STORAGE_KEY_JW_IMPORT_WRITTEN, true);
    // 课程已经写入, 先删草稿, 不留下能重复导入的那一份
    await this.completeImport();
    this.activeImport = false;
    if (school !== null && isSchoolUnverified(school)) {
      this.reportDiagnosticsExpanded = false;
      this.reportDialogSchool = school;
      return;
    }
    this.importFinished = true;
    this.scheduleLeave();
  }

  /** 报告正文 — JwImportReport.build, 日期由调用方供 (Android LocalDate.now(AppClock)) */
  private reportText(school: JwSchoolInfo): string {
    return JwImportReport.build(school, this.parsedCourses.length,
      getVersionName(), getVersionCode(), fullDate(new Date()));
  }

  /** 完成/点外 = 同一收口 (kt:1365-1369): 清弹窗 → completeImport → importFinished → 返回 */
  private closeReportDialog(): void {
    this.reportDialogSchool = null;
    this.completeImport().then((): void => {
      this.activeImport = false;
      this.importFinished = true;
      this.scheduleLeave();
    }).catch((e: Error): void => {
      console.error(`[JwImport] closeReportDialog failed: ${e.message}`);
    });
  }

  /** 只写剪贴板, 不拉起任何应用 — 与 launchQqGroupJoin 的剪贴板边界互斥 (kt:313-317) */
  private copyReportText(): void {
    const school: JwSchoolInfo | null = this.reportDialogSchool;
    if (school === null) { return; }
    try {
      const data: pasteboard.PasteData = pasteboard.createPlainTextData(this.reportText(school));
      pasteboard.getSystemPasteboard().setData(data).then((): void => {
        promptAction.showToast({ message: $r('app.string.copied') });
      }).catch((e: Error): void => {
        console.error(`[JwImport] copy report failed: ${e.message}`);
        promptAction.showToast({ message: $r('app.string.pg_copy_failed') });
      });
    } catch (e) {
      console.error(`[JwImport] copy report failed: ${e}`);
      promptAction.showToast({ message: $r('app.string.pg_copy_failed') });
    }
  }

  /** 尝试打开 URI, 失败返回 false — AboutPage.tryOpenUri 同模式 */
  private async tryOpenUri(uri: string): Promise<boolean> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.default'],
      uri: uri
    };
    try {
      await ctx.startAbility(want);
      return true;
    } catch (e) {
      const err = e as BusinessError;
      console.info(`[JwImport] tryOpenUri failed: code=${err.code} uri=${uri}`);
      return false;
    }
  }

  /**
   * QQ 拉起降级链 (kt:322-345): 群资料卡 → 备选形态 → 浏览器加群页。
   * **不**先复制群号 — 此刻剪贴板装着待粘贴的报告, 覆盖 = 回路断裂。
   * 平台差异: 鸿蒙无公开「检测第三方应用是否安装」API, TIM/QQ 直拉分支不可用。
   */
  private async launchQqGroupJoin(group: string): Promise<void> {
    let launched: boolean = await this.tryOpenUri(
      `mqqapi://card/show_pslcard?src_type=internal&version=1&card_type=group&uin=${group}`);
    if (!launched) {
      launched = await this.tryOpenUri(
        `mqqapi://card/show_pslg?src_type=internal&version=1&groupuin=${group}`);
    }
    if (!launched) {
      launched = await this.tryOpenUri(
        `https://qm.qq.com/cgi-bin/qm/qr?from=app&jump_from=webapi&href=${group}`);
    }
    if (!launched) {
      this.statusMsg = getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_import_report_qq_manual').id, group);
    }
  }

  // ─── 排查全量包导出 (kt:369-548 exportDiagnosticDump) ───────────────

  /** statusMsg Snackbar 语义 (kt:1559-1565): 短时显示后自动清, 不永久占据底部 */
  private onStatusMsgChanged(): void {
    if (this.statusTimer !== -1) {
      clearTimeout(this.statusTimer);
      this.statusTimer = -1;
    }
    if (this.statusMsg.length === 0) { return; }
    this.statusTimer = setTimeout((): void => {
      this.statusTimer = -1;
      this.statusMsg = '';
    }, 4000);
  }

  /** 宣布-再执行 (kt:381-386): 卡片永远显示"正在跑"的段 */
  private enterDumpStage(stage: DumpStage): void {
    this.dumpProgress = new DiagDumpProgress(stage, this.dumpStepsDone);
  }

  private leaveDumpStage(): void {
    this.dumpStepsDone++;
  }

  /** 作废正在进行的导出 */
  private cancelDump(): void {
    this.dumpGeneration++;
    this.dumpNeedsWebView = false;
    this.dumpProgress = null;
  }

  /** 网页销毁后不会再有脚本回调, 仍要读取网页的导出一并取消, 否则进度会一直占着 */
  private webViewDisposed(): void {
    this.webViewAlive = false;
    if (this.dumpNeedsWebView) { this.cancelDump(); }
  }

  /**
   * 收尾并登记导出结果。排错结果和导入确认弹窗自己显示这段文字,
   * 其他场合仍用页面底部的提示。
   */
  private reportDumpOutcome(message: string): void {
    this.dumpProgress = null;
    this.dumpOutcome = message;
    const shownInDialog: boolean = this.diagnosticCapture !== null || (this.stage === Stage.ConfigureConfirm &&
      this.reportDialogSchool === null && this.errorMsg.length === 0);
    if (!shownInDialog) { this.statusMsg = message; }
  }

  /** 导入确认区域的导出: 开始导入后不再受理 */
  private exportFromConfirmPage(school: JwSchoolInfo | null): void {
    if (this.isApplying) { return; }
    this.exportDiagnosticDump(school);
  }

  /** 会话证据文本 — collector 供数; WebView 已销毁时用最后登记的会话 id 兜底 */
  private dumpSessionTexts(): JwDumpSessionTexts {
    const collector: JwDiagnosticCollector | null = this.diagnosticCollector;
    const texts: JwDumpSessionTexts = {
      sessionId: collector !== null ? collector.diagnosticSessionId() : this.lastSessionId,
      netlog: collector !== null ? collector.exportNetlogText() : '',
      consoleText: collector !== null ? collector.exportConsoleText() : '',
      jsNetworkJson: collector !== null ? collector.exportJsNetworkText() : '[]',
      downloadsText: collector !== null ? collector.exportDownloadsText() : '# Download metadata\n'
    };
    return texts;
  }

  /** 现场只读 JS — 页面还在, 弹窗不关页; WebView 已销毁一律 null (kt evalJs) */
  private dumpEvalJs(js: string): Promise<string | null> {
    const collector: JwDiagnosticCollector | null = this.webViewAlive ? this.diagnosticCollector : null;
    if (collector === null) { return Promise.resolve(null); }
    return collector.evaluateJsForDiagnostics(js);
  }

  private dumpReplayJs(js: string, timeoutMs: number): Promise<string | null> {
    const collector: JwDiagnosticCollector | null = this.webViewAlive ? this.diagnosticCollector : null;
    if (collector === null) { return Promise.resolve(null); }
    return collector.evaluateReplayJs(js, timeoutMs);
  }

  /**
   * 成功抓取后的诊断快照 (kt:551-608): DOM/Storage/Links/网络快照四段 JS + Cookie,
   * 全部经 collector; WebView 已销毁 → 只含 result 的空快照。
   */
  private async captureSuccessfulDiagnosticSnapshot(result: FrameCaptureResult): Promise<JwDiagnosticSnapshot> {
    if (!this.webViewAlive || this.diagnosticCollector === null) {
      return new JwDiagnosticSnapshot(result);
    }
    const inventoryJson: string | null = await this.dumpEvalJs(DOM_INVENTORY_JS);
    const storageJson: string | null = await this.dumpEvalJs(STORAGE_JS);
    const linksJson: string | null = await this.dumpEvalJs(LINKS_JS);
    const networkLiveJson: string | null = await this.dumpEvalJs(DIAGNOSTIC_NETWORK_SNAPSHOT_JS);
    let cookiesFull: string | null = null;
    if (this.webViewAlive && this.diagnosticCollector !== null) {
      try {
        const raw: string = await this.diagnosticCollector.currentCookies();
        cookiesFull = raw.length > 0 ? raw : null;
      } catch (e) {
        cookiesFull = null;
      }
    }
    return new JwDiagnosticSnapshot(result, inventoryJson, cookiesFull, storageJson, linksJson,
      null, networkLiveJson);
  }

  /** 导出入口 (kt:369-377): 防重入; 无抓取记录 → jw_diag_export_failed('无抓取记录') */
  private exportDiagnosticDump(school: JwSchoolInfo | null): void {
    if (this.dumpProgress !== null) { return; }
    this.dumpOutcome = '';
    const snapshot: JwDiagnosticSnapshot | null = this.lastDiagnosticSnapshot;
    const result: FrameCaptureResult | null = snapshot !== null ? snapshot.result : this.lastCaptureResult;
    if (result === null) {
      this.reportDumpOutcome(getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_diag_export_failed').id,
        getContext(this).resourceManager.getStringSync($r('app.string.jw_dump_no_record'))));
      return;
    }
    this.dumpStepsDone = 0;
    this.dumpGeneration++;
    this.dumpNeedsWebView = snapshot === null;
    const generation: number = this.dumpGeneration;
    this.runDiagnosticDump(school, snapshot, result, generation).catch((e: Error): void => {
      if (generation !== this.dumpGeneration) { return; }
      this.reportDumpOutcome(getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_diag_export_failed').id, e.message));
    });
  }

  /** dump 管线主体 — 快照单段 / live 九段, 顺序与 kt:387-548 逐段一致 */
  private async runDiagnosticDump(school: JwSchoolInfo | null,
    snapshot: JwDiagnosticSnapshot | null, result: FrameCaptureResult, generation: number): Promise<void> {
    const rm = getContext(this).resourceManager;
    if (snapshot !== null) {
      this.enterDumpStage(DumpStage.ZipAssembly);
      if (school === null) {
        this.reportDumpOutcome(rm.getStringSync($r('app.string.jw_diag_export_failed').id,
          rm.getStringSync($r('app.string.jw_dump_no_school'))));
        return;
      }
      const zip: Uint8Array = JwCaptureDump.buildZip(school, snapshot.result, this.dumpSessionTexts(),
        snapshot.domInventoryJson, snapshot.cookiesFull, snapshot.storageJson, snapshot.linksJson,
        snapshot.resourceReplayJson, snapshot.networkLiveJson);
      this.leaveDumpStage();
      await this.saveAndShareDump(zip, generation);
      return;
    }
    // live 管线: DOM 清单 + Storage + Links 三段 JS 顺序跑 (kt:419-447)
    this.enterDumpStage(DumpStage.DomInventory);
    const inventoryJson: string | null = await this.dumpEvalJs(DOM_INVENTORY_JS);
    if (generation !== this.dumpGeneration) { return; }
    this.leaveDumpStage();
    this.enterDumpStage(DumpStage.Storage);
    const storageJson: string | null = await this.dumpEvalJs(STORAGE_JS);
    if (generation !== this.dumpGeneration) { return; }
    this.leaveDumpStage();
    this.enterDumpStage(DumpStage.Links);
    const linksJson: string | null = await this.dumpEvalJs(LINKS_JS);
    if (generation !== this.dumpGeneration) { return; }
    this.leaveDumpStage();
    this.enterDumpStage(DumpStage.NetworkSnapshot);
    // 页面运行时真实 fetch/XHR 记录, 和资源重取分开保存 (kt:449-460)
    const networkLiveSnapshot: string | null = await this.dumpEvalJs(DIAGNOSTIC_NETWORK_SNAPSHOT_JS);
    if (generation !== this.dumpGeneration) { return; }
    this.leaveDumpStage();
    this.enterDumpStage(DumpStage.NetworkReplay);
    const networkReplayJson: string | null = await this.dumpReplayJs(DIAGNOSTIC_NETWORK_EXPORT_JS, 30000);
    if (generation !== this.dumpGeneration) { return; }
    this.leaveDumpStage();
    this.enterDumpStage(DumpStage.ResourceReplay);
    // runJavaScript 不等 Promise; 资源重取通过一次性 JS bridge 回传 (kt:478-503)
    const resourceReplayJson: string | null = await this.dumpReplayJs(RESOURCE_REPLAY_JS, 16000);
    if (generation !== this.dumpGeneration) { return; }
    this.leaveDumpStage();
    this.enterDumpStage(DumpStage.Cookies);
    let cookiesFull: string | null = null;
    const collector: JwDiagnosticCollector | null = this.webViewAlive ? this.diagnosticCollector : null;
    if (collector !== null) {
      try {
        const raw: string = await collector.currentCookies();
        cookiesFull = raw.length > 0 ? raw : null;
      } catch (e) {
        cookiesFull = null;
      }
    }
    if (generation !== this.dumpGeneration) { return; }
    // 网页内容已经读完, 之后离开网页不影响打包
    this.dumpNeedsWebView = false;
    this.leaveDumpStage();
    this.enterDumpStage(DumpStage.ZipAssembly);
    if (school === null) {
      this.reportDumpOutcome(rm.getStringSync($r('app.string.jw_diag_export_failed').id,
        rm.getStringSync($r('app.string.jw_dump_no_school'))));
      return;
    }
    const zip: Uint8Array = JwCaptureDump.buildZip(school, result, this.dumpSessionTexts(),
      inventoryJson, cookiesFull, storageJson, linksJson, resourceReplayJson,
      networkReplayJson !== null ? networkReplayJson : networkLiveSnapshot);
    this.leaveDumpStage();
    await this.saveAndShareDump(zip, generation);
  }

  /**
   * 落盘 + 分享 (kt DumpResult.Ok → SaveShare + share)。
   * 平台差异: Android MediaStore 静默写 Download/Sleepy/教务日志/; 鸿蒙走
   * picker.DocumentViewPicker.save 用户选位置 (BackupPage.exportLocal 既有模式)。
   */
  private async saveAndShareDump(zip: Uint8Array, generation: number): Promise<void> {
    const rm = getContext(this).resourceManager;
    const collector: JwDiagnosticCollector | null = this.diagnosticCollector;
    const sessionId: string = collector !== null ? collector.diagnosticSessionId() : this.lastSessionId;
    const zipName: string = JwCaptureDump.zipName(sessionId);
    this.enterDumpStage(DumpStage.SaveShare);
    try {
      const documentPicker: picker.DocumentViewPicker =
        new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
      const options: picker.DocumentSaveOptions = { newFileNames: [zipName] };
      const uris: string[] = await documentPicker.save(options);
      if (uris.length === 0) {
        // 用户在系统选择器里点了取消, 不算失败
        if (generation === this.dumpGeneration) { this.dumpProgress = null; }
        return;
      }
      // 等待选位置时已经离开: 用户选好的文件照常写完, 但不再提示或拉起分享
      const buffer: ArrayBuffer = new ArrayBuffer(zip.length);
      new Uint8Array(buffer).set(zip);
      const file: fileIo.File = fileIo.openSync(uris[0],
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, buffer);
      } finally {
        fileIo.closeSync(file.fd);
      }
      if (generation !== this.dumpGeneration) { return; }
      this.reportDumpOutcome(rm.getStringSync($r('app.string.jw_diag_export_saved').id, zipName));
      // 成功即拉系统分享面板 (kt JwCaptureDump.share, ACTION_SEND + chooser)
      try {
        const record: systemShare.SharedRecord = {
          utd: uniformTypeDescriptor.UniformDataType.ZIP_ARCHIVE,
          uri: uris[0],
          title: zipName
        };
        const data: systemShare.SharedData = new systemShare.SharedData(record);
        const controller: systemShare.ShareController = new systemShare.ShareController(data);
        await controller.show(getContext(this) as common.UIAbilityContext, {
          selectionMode: systemShare.SelectionMode.SINGLE,
          previewMode: systemShare.SharePreviewMode.DEFAULT
        });
      } catch (e) {
        // 文件已保存的事实不变, 分享面板失败只记日志 (ExportPage.shareSavedFile 同口径)
        console.error(`[JwImport] share dump failed: ${e}`);
      }
    } catch (e) {
      if (generation !== this.dumpGeneration) { return; }
      this.reportDumpOutcome(rm.getStringSync($r('app.string.jw_diag_export_failed').id, (e as Error).message));
    }
  }

  // ─── 学校选择回调（完整保留 Kotlin onSchoolSelected）───
  private onSchoolSelected = (school: JwSchoolInfo): void => {
    const protocolSupported = this.jwViewModel.supportsProtocol(school.type);
    if (!schoolCanImport(school, protocolSupported) || isSchoolUnverified(school)) {
      this.catalogNoticeForDiagnostics = false;
      this.catalogNoticeSchool = school;
      return;
    }
    this.diagnosticSchool = null;
    this.selectedSchool = school;
    this.activeImport = this.incomingDraftId.length > 0;
    this.selectedSgAdapterId = '';
    this.importSourceJson = '';
    this.stage = Stage.WebViewLogin;
    this.errorMsg = "";
  };

  /** 排错入口: 只登记排错学校, 不碰所选学校和导入来源 */
  private onDiagnoseSchool = (school: JwSchoolInfo): void => {
    if (!schoolCanImport(school, this.jwViewModel.supportsProtocol(school.type)) || isSchoolUnverified(school)) {
      this.catalogNoticeForDiagnostics = true;
      this.catalogNoticeSchool = school;
      return;
    }
    this.openDiagnosticLogin(school);
  };

  private openDiagnosticLogin(school: JwSchoolInfo): void {
    this.diagnosticSchool = school;
    this.diagnosticCapture = null;
    this.stage = Stage.WebViewLogin;
    this.errorMsg = "";
  }

  private confirmCatalogNotice(): void {
    const school = this.catalogNoticeSchool;
    if (!school) {
      return;
    }
    this.catalogNoticeSchool = null;
    if (isSchoolUnverified(school) && schoolCanImport(school, this.jwViewModel.supportsProtocol(school.type))) {
      if (this.catalogNoticeForDiagnostics) {
        this.openDiagnosticLogin(school);
        return;
      }
      this.diagnosticSchool = null;
      // 换了学校就丢掉上一所的适配器和导入来源
      if (this.selectedSchool?.name !== school.name) {
        this.selectedSgAdapterId = '';
        this.importSourceJson = '';
      }
      this.selectedSchool = school;
      this.activeImport = this.incomingDraftId.length > 0;
      this.stage = Stage.WebViewLogin;
      this.errorMsg = "";
    }
  }

  /** 网页里选定的适配器随草稿保存, 排错模式不记 */
  private onSgAdapterSelected = (adapterId: string): void => {
    if (this.diagnosticSchool !== null) {
      return;
    }
    this.selectedSgAdapterId = adapterId;
    this.checkpointDraft();
  };

  // ─── WebView HTML 抓取回调（完整保留 Kotlin onHtmlCaptured）───
  private onHtmlCaptured = (html: string, school: JwSchoolInfo, periods: PeriodInfo[],
    termStartDate: string = ''): Promise<void> => {
    // 已经离开教务页面, 迟到的网页内容不再处理
    if (this.leaving || this.stage !== Stage.WebViewLogin) { return Promise.resolve(); }
    return this.captureAndParse(html, school, periods, termStartDate);
  };

  private captureIsStale(generation: number): boolean {
    return generation !== this.captureGeneration;
  }

  private async captureAndParse(html: string, school: JwSchoolInfo, periods: PeriodInfo[],
    termStartDate: string): Promise<void> {
    this.captureGeneration++;
    const generation: number = this.captureGeneration;
    const diagnosing: boolean = this.diagnosticSchool !== null;
    this.dumpOutcome = '';
    this.confirmDiagnosticsExpanded = false;
    const rawType: string = school.type ?? '';
    const effectiveType: string = rawType.trim().length > 0 ? rawType :
      (this.jwViewModel.detectProtocol(html, school.url.length > 0 ? school.url : null) ?? '');
    this.statusMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_parsing'));
    this.errorMsg = "";

    try {
      // kt:1130-1138 — 抓取即登记 lastCaptureResult + 成功诊断快照 (导出排查包的数据源)
      const captureResult: FrameCaptureResult =
        new FrameCaptureResult(['(top)'], html, [], FrameCaptureStatus.OK);
      this.lastCaptureResult = captureResult;
      const snapshot: JwDiagnosticSnapshot = await this.captureSuccessfulDiagnosticSnapshot(captureResult);
      if (this.captureIsStale(generation)) { return; }
      this.lastDiagnosticSnapshot = snapshot;
      let htmlForParse: string = effectiveType === JwProtocol.TYPE_UCAS ?
        await UcasDetailFetch.enrich(html) : html;
      if (this.captureIsStale(generation)) { return; }
      const isDatedCapture: boolean = effectiveType === JwProtocol.TYPE_SHSMU &&
        JwShsmuCaptureCalendar.isDatedCapture(htmlForParse);
      if (isDatedCapture) {
        let existingStart: string = '';
        if (this.targetTableId > 0 && this.db !== null) {
          this.repo = this.repo ?? new ScheduleRepository(this.db);
          const target: TimeTableEntity | null = await this.repo.getTable(this.targetTableId);
          if (this.captureIsStale(generation)) { return; }
          if (target === null) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.cmp_target_table_missing')));
          existingStart = target.startDate;
        }
        const selectedStart: string = existingStart.length > 0 ? existingStart :
          await this.requestShsmuStartDate();
        if (this.captureIsStale(generation)) { return; }
        if (selectedStart.length === 0) { this.statusMsg = ''; return; }
        htmlForParse = JwShsmuCaptureCalendar.bind(htmlForParse, selectedStart,
          existingStart.length > 0 ? SHSMU_BASIS_EXISTING_TABLE : SHSMU_BASIS_USER_CONFIRMED);
      }
      const courses: JwCourse[] = this.jwViewModel.parseHtml(htmlForParse, effectiveType);
      // Android JwImportActivity.kt:1161-1164 — 只有清华协议解析后才统计跳过条数
      this.thuSkippedCount = effectiveType === JwProtocol.TYPE_THU ?
        JwImportPage.readThuSkipped(this.jwViewModel.lastAttempts) : 0;
      console.log(`[JwImport] parseHtml returned ${courses.length} courses`);

      if (courses.length === 0) {
        // kt:1170-1174 — 0 课把快照改判 EMPTY_SEMESTER, 导出按钮才有正确状态
        const emptyResult: FrameCaptureResult =
          new FrameCaptureResult(captureResult.selectedFramePath, captureResult.html,
            captureResult.matchedAnchors, FrameCaptureStatus.EMPTY_SEMESTER);
        this.lastCaptureResult = emptyResult;
        if (this.lastDiagnosticSnapshot !== null) {
          const prev: JwDiagnosticSnapshot = this.lastDiagnosticSnapshot;
          this.lastDiagnosticSnapshot = new JwDiagnosticSnapshot(emptyResult, prev.domInventoryJson,
            prev.cookiesFull, prev.storageJson, prev.linksJson, prev.resourceReplayJson, prev.networkLiveJson);
        }
        // Android JwImportActivity.kt:1179-1185 三分支: THU 跳过数 > 0 → 专用文案;
        // 否则 classify + DiagMapper 出精确诊断; classify 抛错 → jw_err_empty_semester。
        this.errorMsg = this.diagnoseEmptyCapture(html, school, effectiveType);
        this.statusMsg = "";
        return;
      }

      // kt:1198-1202 — 成功快照回填课程数
      const completedResult: FrameCaptureResult =
        new FrameCaptureResult(captureResult.selectedFramePath, captureResult.html,
          captureResult.matchedAnchors, FrameCaptureStatus.OK, courses.length);
      this.lastCaptureResult = completedResult;
      if (this.lastDiagnosticSnapshot !== null) {
        const prev: JwDiagnosticSnapshot = this.lastDiagnosticSnapshot;
        this.lastDiagnosticSnapshot = new JwDiagnosticSnapshot(completedResult, prev.domInventoryJson,
          prev.cookiesFull, prev.storageJson, prev.linksJson, prev.resourceReplayJson, prev.networkLiveJson);
      }
      // 不直接落库，进配置确认页（完整保留 Kotlin 逻辑）
      const capturedImportSourceJson: string = JwSgSourceMetadata.capture(htmlForParse, effectiveType);
      const capturedRows: SourcePeriodRow[] = periods.map((p: PeriodInfo): SourcePeriodRow =>
        ({ node: p.node, start: p.start, end: p.end }));
      if (diagnosing) {
        // 仅排错到此为止: 展示结果, 不写任何待导入状态, 页面仍停在教务系统
        this.diagnosticCapture = new JwDiagnosticCapture(school, courses,
          JwSourcePeriods.resolve(htmlForParse, effectiveType, school.name, capturedRows).length);
        this.statusMsg = '';
        return;
      }
      this.parsedCourses = courses;
      this.parsedSchool = school;
      this.parsedDatedCourseOrigin = isDatedCapture ? this.configStartDate : '';
      if (isDatedCapture) {
        const parsed: Record<string, Object> = JSON.parse(htmlForParse) as Record<string, Object>;
        const resolved = JwShsmuCaptureCalendar.resolve(parsed);
        if (resolved === null) throw new Error('Dated lessons require a confirmed semester start');
        this.parsedDatedCourseOrigin = JwSgSourceMetadata.formatDate(resolved);
      }
      this.configTableName = JwSourceTableName.resolve(htmlForParse, effectiveType, school.name) ??
        getContext(this).resourceManager.getStringSync($r('app.string.jw_import_title').id, school.name);
      this.activeImport = true;

      // 根据课程实际节次数生成行；
      // 如果 WebView 抓到 periods 则预填，否则空行让用户填
      let maxNode = 1;
      for (const c of courses) {
        const maxVal = Math.max(c.startNode, c.endNode);
        if (maxVal > maxNode) maxNode = maxVal;
      }

      const sourceRows: SourcePeriodRow[] = JwSourcePeriods.confirmationRows(maxNode,
        JwSourcePeriods.resolve(htmlForParse, effectiveType, school.name, capturedRows));
      this.configRows = sourceRows.map((r: SourcePeriodRow): ImportTimeSlotRow =>
        ({ node: r.node, start: r.start, end: r.end }));
      this.configStartDate = JwSourceCalendar.resolveStartDate(htmlForParse, effectiveType, termStartDate);
      this.configTermWeekCount = Math.max(JwSourceCalendar.resolveWeekCount(htmlForParse, effectiveType, school.name),
        ...courses.map((c: JwCourse): number => c.endWeek));
      this.configTermWeekText = String(this.configTermWeekCount);
      this.importSourceJson = capturedImportSourceJson;
      this.configComboScheduleJson = '';
      if (effectiveType === JwProtocol.TYPE_SG_ASSET) {
        try {
          const root: Record<string, Object> = JSON.parse(htmlForParse) as Record<string, Object>;
          this.configComboScheduleJson = root['comboSchedule'] === undefined ? '' : JSON.stringify(root['comboSchedule']);
          const metadata: Record<string, Object> | null = JwSgSourceMetadata.read(capturedImportSourceJson);
          const adapter: Object | undefined = metadata?.['adapter'];
          if (adapter !== undefined && adapter !== null && typeof adapter === 'object') {
            const id: Object | undefined = (adapter as Record<string, Object>)['adapterId'];
            this.selectedSgAdapterId = typeof id === 'string' ? id : '';
          }
        } catch (e) { this.configComboScheduleJson = ''; }
      }
      this.configSmartConfig = inferSmartPeriodConfig(sourceRows.map((r: SourcePeriodRow): TimeSlotRow =>
        new TimeSlotRow(r.node, r.start, r.end, '')), null) ?? new SmartPeriodConfig({
          totalPeriods: Math.max(1, sourceRows.length), startTime: sourceRows[0]?.start || '08:00' });
      this.configTimeJson = "";
      this.confirmError = "";
      if (this.targetTableId > 0) {
        if (this.updateTable) await this.prepareUpdatePreview(courses);
        else { this.stage = Stage.ConfigureConfirm; this.openCourseSelection(); }
        if (this.captureIsStale(generation)) { return; }
        this.statusMsg = '';
        return;
      }
      this.stage = Stage.ConfigureConfirm;
      this.statusMsg = "";
      // 2026-10-26 用户定令: 解析成功后先逐组勾选, 用户确认挑出的课程后才进导入确认。
      // 对齐 Android JwImportActivity.kt 的 courseSelectionDone 分支。
      this.openCourseSelection();
    } catch (e) {
      if (this.captureIsStale(generation)) { return; }
      // Android JwImportActivity.kt:1249-1252 — 解析异常 = jw_parse_failed(message) 直拼
      // jw_parse_failed_hint (HEU 动线提示), 两段都要, 缺一段就和 Android 显示不一致。
      console.error(`[JwImport] parseHtml failed: ${e}`);
      const rm = getContext(this).resourceManager;
      const detail: string = (e as Error).message ?? '';
      this.errorMsg = rm.getStringSync($r('app.string.jw_parse_failed').id, detail) +
        rm.getStringSync($r('app.string.jw_parse_failed_hint').id);
      this.statusMsg = "";
    }
  }

  /**
   * Android JwImportActivity.kt:1161-1164 的跳过数提取 — lastAttempts 首个 thu 尝试
   * 的 'thu:skipped-unsupported=' 特征值; 取不到一律 0。
   */
  private static readThuSkipped(attempts: ParserAttempt[]): number {
    for (const attempt of attempts) {
      if (attempt.type !== JwProtocol.TYPE_THU) continue;
      for (const feature of attempt.matchedFeatures) {
        if (feature.indexOf('thu:skipped-unsupported=') !== 0) continue;
        const raw: string = feature.substring('thu:skipped-unsupported='.length);
        const parsed: number = parseInt(raw, 10);
        return isNaN(parsed) ? 0 : parsed;
      }
      return 0;
    }
    return 0;
  }

  /**
   * 0 课结果的诊断文案 — 对齐 Android JwImportActivity.kt:1172-1185:
   * classify 传原始 html (不是 SHSMU 绑定后的 htmlForParse)、url='' 、school、
   * lastDiagAttempts; classify 抛错时 diag=null → jw_err_empty_semester 兜底;
   * 成功则 DiagMapper.map 出分类文案。
   */
  private diagnoseEmptyCapture(html: string, school: JwSchoolInfo, effectiveType: string): string {
    const rm = getContext(this).resourceManager;
    if (effectiveType === JwProtocol.TYPE_THU && this.thuSkippedCount > 0) {
      return rm.getStringSync($r('app.string.jw_thu_skipped_courses').id, this.thuSkippedCount);
    }
    let category: string = '';
    let features: string[] = [];
    try {
      const diag = JwParseDiagnostics.classify(html, '', school, this.jwViewModel.lastDiagAttempts);
      category = diag.category;
      features = diag.matchedFeatures;
    } catch (e) {
      console.warn(`[JwImport] classify failed: ${(e as Error).message}`);
      return rm.getStringSync($r('app.string.jw_err_empty_semester'));
    }
    try {
      return JwDiagMapper.map(rm, category, features, school);
    } catch (e) {
      console.warn(`[JwImport] diag map failed: ${(e as Error).message}`);
      return rm.getStringSync($r('app.string.jw_err_empty_semester'));
    }
  }

  private requestShsmuStartDate(): Promise<string> {
    return new Promise<string>((resolve: (value: string) => void): void => {
      this.shsmuStartInput = this.configStartDate;
      this.shsmuStartReply = resolve;
      this.shsmuError = false;
      this.shsmuStartDialog = true;
    });
  }

  private replyShsmuStart(confirmed: boolean): void {
    const reply: ((value: string) => void) | null = this.shsmuStartReply;
    if (reply === null) return;
    // kt:1305-1308 校验失败只标红日期框 (calendarError=true), 不产错误文本
    if (confirmed && JwShsmuCaptureCalendar.date(this.shsmuStartInput) === null) {
      this.shsmuError = true;
      return;
    }
    this.shsmuStartDialog = false;
    this.shsmuStartReply = null;
    this.shsmuError = false;
    reply(confirmed ? this.shsmuStartInput : '');
  }

  private async prepareUpdatePreview(courses: JwCourse[]): Promise<void> {
    const generation: number = this.captureGeneration;
    const preview: JwBuiltPreview = await this.buildJwPreview(courses);
    if (this.captureIsStale(generation)) { return; }
    this.configTimeJson = preview.timeJson;
    this.updateDiff = diffImportedCourses(preview.existingCourses, preview.parseResult.courses);
    this.showUpdateConfirmation();
    this.statusMsg = "";
  }

  private async buildJwPreview(courses: JwCourse[]): Promise<JwBuiltPreview> {
    if (!this.db || this.targetTableId <= 0) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.cmp_target_table_missing')));
    this.repo = this.repo ?? new ScheduleRepository(this.db);
    const target: TimeTableEntity | null = await this.repo.getTable(this.targetTableId);
    if (target === null) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.cmp_target_table_missing')));
    const bound: PeriodTableEntity | null = await this.repo.effectivePeriodTable(this.targetTableId);
    const targetTimeJson: string = bound !== null ? bound.timeJson : target.timeJson;
    const completeRows: ImportTimeSlotRow[] = this.configRows.filter((r: ImportTimeSlotRow): boolean =>
      r.start.length > 0 && r.end.length > 0);
    const sourceTimeJson: string = buildTimeJsonFromRows(completeRows);
    let maxNode: number = 0;
    let courseMaxWeek: number = 0;
    for (const course of courses) {
      maxNode = Math.max(maxNode, course.startNode, course.endNode);
      courseMaxWeek = Math.max(courseMaxWeek, course.endWeek);
    }
    const timeJson: string = timeJsonForAppend(targetTimeJson, sourceTimeJson, maxNode, bound !== null);
    const school: JwSchoolInfo | null = this.parsedSchool;
    const entities: CourseEntity[] = this.jwViewModel.toCourseEntities(courses, this.targetTableId, '#FF6750A4');
    return { parseResult: { tableName: this.configTableName, startDate: target.startDate, courses: entities,
      timeJson: timeJson, nodesPerDay: maxNode, maxWeek: Math.max(this.configTermWeekCount, courseMaxWeek),
      periodTable: null, importSourceJson: this.importSourceJson,
      comboScheduleJson: this.configComboScheduleJson,
      jwSchoolSourceJson: school === null ? '' : JwImportDraftCodec.toSchoolSourceJson(school) },
      existingCourses: await this.repo.getCourses(this.targetTableId), timeJson: timeJson };
  }

  // 显示配置确认弹窗
  private showConfigDialog(): void {
    this.editorRows = this.configRows.map((r: ImportTimeSlotRow): TimeSlotRow =>
      new TimeSlotRow(r.node, r.start, r.end, ''));
    this.configSourceMeta = this.importSourceJson.length === 0 ? null
      : JwSgSourceMetadata.read(this.importSourceJson);
    this.loadPeriodTableOptions().catch((e: Error): void => {
      console.error(`[JwImport] period table options failed: ${e.message}`);
    });
    if (this.dialogController !== null) { this.dialogController.close(); }
    this.dialogController = new CustomDialogController({
      // builder 必须直接是 @CustomDialog 组件调用: 页面内 @Builder 经 BuilderDialogHost 承载。
      // 写成 this.ConfigDialogBuilder() 会在构造时当场执行并得到 undefined, 配置确认弹窗永远打不开
      builder: BuilderDialogHost({ content: (): void => { this.ConfigDialogBuilder(); } }),
      // 点外或返回键关闭等同取消按钮 (Android onDismissRequest = requestExit)
      cancel: (): void => { this.requestExit(); },
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: true
    });
    this.dialogController.open();
  }

  private async loadPeriodTableOptions(): Promise<void> {
    if (this.db === null) return;
    this.repo = this.repo ?? new ScheduleRepository(this.db);
    const tables: PeriodTableEntity[] = await this.repo.getAllPeriodTables();
    const options: PeriodTableOption[] = [{ id: -1, name: this.configTableName,
      nodesPerDay: this.configRows.length }];
    this.periodTableTimeJsonById.clear();
    for (const table of tables) {
      options.push({ id: table.id, name: table.name, nodesPerDay: table.nodesPerDay });
      this.periodTableTimeJsonById.set(table.id, table.timeJson);
    }
    this.periodTableOptions = options;
  }

  private updateEditorRows(rows: TimeSlotRow[]): void {
    this.editorRows = rows;
    this.configRows = rows.map((r: TimeSlotRow): ImportTimeSlotRow =>
      ({ node: r.node, start: r.start, end: r.end }));
    this.configTimeJson = buildTimeJsonFromRows(this.configRows);
    this.checkpointDraft();
  }

  private effectiveConfirmRows(): ImportTimeSlotRow[] {
    if (this.configBindPeriodTableId !== null && this.configBindPeriodTableId > 0) {
      const json: string | undefined = this.periodTableTimeJsonById.get(this.configBindPeriodTableId);
      if (json !== undefined) {
        const rows: TimeSlotRow[] = JSON.parse(json) as TimeSlotRow[];
        return rows.map((r: TimeSlotRow): ImportTimeSlotRow => ({ node: r.node, start: r.start, end: r.end }));
      }
    }
    return this.configRows;
  }

  /** Android DatePickerField isError: 仅日期错误时标红 (kt:895-897) */
  private dateIsError(): boolean {
    if (this.confirmError === '') { return false; }
    const v: string = this.configStartDate.trim();
    return v.length === 0 || !/^\d{4}-\d{2}-\d{2}$/.test(v);
  }

  /** kt JwSourceSuggestions.kt:17 adapter.name blank 回退 adapterId */
  private sourceAdapterName(): string {
    const meta = this.configSourceMeta;
    if (meta === null) { return ''; }
    const av: Object | undefined = meta['adapter'];
    if (av === undefined || av === null || typeof av !== 'object' || Array.isArray(av)) { return ''; }
    const adapter = av as Record<string, Object>;
    const name: Object | undefined = adapter['name'];
    if (typeof name === 'string' && name.trim().length > 0) { return name; }
    const id: Object | undefined = adapter['adapterId'];
    return typeof id === 'string' ? id : '';
  }

  private sourceConfig(): Record<string, Object> | null {
    const meta = this.configSourceMeta;
    if (meta === null) { return null; }
    const v: Object | undefined = meta['config'];
    if (v === undefined || v === null || typeof v !== 'object' || Array.isArray(v)) { return null; }
    return v as Record<string, Object>;
  }

  private sourceConfigHas(key: string): boolean {
    const config = this.sourceConfig();
    return config !== null && config[key] !== undefined;
  }

  private sourceConfigNumber(key: string): number {
    const config = this.sourceConfig();
    const v = config === null ? undefined : config[key];
    return typeof v === 'number' ? v : 0;
  }

  /** kt:29 stringArrayResource(day_names)[firstDayOfWeek - 1] */
  private sourceFirstWeekday(): string {
    const day: number = this.sourceConfigNumber('firstDayOfWeek');
    if (day < 1 || day > 7) { return ''; }
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

  // ─── 配置确认对话框（完整保留 Kotlin ConfigureConfirm 阶段）───
  @Builder
  ConfigDialogBuilder() {
      if (this.glass()) {
        // glass 壳 — kt:856-1090 ConfigureConfirm AlertDialog(GlassAlertDialog):
        // 标题 caller Column(jw_config_title + Spacer4 + count bodySmall) 覆盖保留,
        // 主标题字号走 glass 17/21 (SemiBold 600); text = max360 滚动列 spacedBy12;
        // confirm/dismiss 槽 TextButton → NativeGlassAlertActionButton 等宽双键
        // (equalCells inset16 gap8, GlassOverlayContent.kt:264-325)。
        Column() {
          Column() {
            Column() {
              Text($r('app.string.jw_config_title'))
                .fontSize(dialogTitleFontSize(true))
                .lineHeight(dialogTitleLineHeight(true))
                .fontWeight(dialogTitleWeight(true))
                .fontColor(this.colors().onSurface)
              Text(`${this.parsedCourses.length} ${getContext(this).resourceManager.getStringSync($r('app.string.import_courses'))}`)
                .fontSize(SleepyTypography.bodySmall.fontSize)
                .fontColor(this.colors().onSurfaceVariant)
                .margin({ top: 4 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              this.ConfigTextContent();
            }
            .align(Alignment.TopStart)
            .width('100%')
            .constraintSize({ maxHeight: this.scrollMax(360, 220) })
            .scrollBar(BarState.Off);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          Row({ space: 8 }) {
            JwGlassAction({
              label: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              actionColor: this.colors().primary,
              btnEnabled: !this.isApplying,
              onTap: (): void => {
                if (this.isApplying) { return; }
                if (this.dialogController) { this.dialogController.close(); }
                this.requestExit();
              }
            })
              .layoutWeight(1)
            JwGlassAction({
              label: getContext(this).resourceManager.getStringSync($r('app.string.import_confirm')),
              actionColor: this.colors().primary,
              btnEnabled: !this.isApplying && this.dumpProgress === null,
              onTap: (): void => {
                this.confirmImport();
              }
            })
              .layoutWeight(1)
          }
          .width('100%')
          .padding(16);
        }
        .width('100%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .borderRadius(dialogShellRadius(true))
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
      Column() {
      // 标题区域
      Column() {
        // Android JwImportActivity.kt:860-865 ConfigureConfirm 标题: jw_config_title +
        // "<parsedCourses.size> import_courses" 副标题, 不是节次标题/门数文案
        Text($r('app.string.jw_config_title'))
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .fontColor(this.colors().onSurface)
        Text(`${this.parsedCourses.length} ${getContext(this).resourceManager.getStringSync($r('app.string.import_courses'))}`)
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.colors().onSurfaceVariant)
          .margin({ top: 4 })
      }
      .width('100%')
      .padding({ top: 20, bottom: 12, left: 20, right: 20 })
      .alignItems(HorizontalAlign.Start)

      // 滚动内容区
      Scroll() {
        this.ConfigTextContent();
      }
      .align(Alignment.TopStart)
      .width('100%')
      .constraintSize({ maxHeight: this.scrollMax(360, 220) })

      // kt:1081-1090 动作区: dismiss=cancel(requestExit), confirm=import_confirm
      DialogActionButtons({
        confirmText: getContext(this).resourceManager.getStringSync($r('app.string.import_confirm')),
        confirmEnabled: !this.isApplying && this.dumpProgress === null,
        onConfirm: (): void => {
          if (this.isApplying) { return; }
          this.confirmImport();
        },
        dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
        dismissEnabled: !this.isApplying,
        onDismiss: (): void => {
          if (this.isApplying) { return; }
          if (this.dialogController) { this.dialogController.close(); }
          this.requestExit();
        },
        isDark: this.isDark
      })
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 20, top: 12 })
      }
      .width(dialogShellWideWidth())
      .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
      .backgroundColor(this.colors().surface)
      .borderRadius(SleepyShapes.extraLarge)
      }
  }

  /** 配置确认弹窗 text 滚动列 — kt:869-1073 (两分支共用) */
  @Builder
  ConfigTextContent() {
      Column() {
        // Android JwImportActivity.kt:877-883 — 清华协议有跳过的安排时, 配置页顶部红底警示条
        if (this.thuSkippedCount > 0) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_thu_skipped_courses').id, this.thuSkippedCount))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(this.colors().onErrorContainer)
            .backgroundColor(this.colors().errorContainer)
            .borderRadius(12)
            .width('100%')
            .padding(12)
            .margin({ bottom: 12 })
        }

        // kt:889-897 学期起始日 — DatePickerField + isError 仅日期错误标红
        DatePickerField({
          value: this.configStartDate,
          label: getContext(this).resourceManager.getStringSync($r('app.string.import_week_start')),
          isError: this.dateIsError(),
          isDark: this.isDark,
          onValueChange: (value: string): void => {
            this.configStartDate = value;
            this.confirmError = '';
            this.checkpointDraft();
          }
        })
          .width('100%')
          .margin({ bottom: 12 })

        // kt:898-900 日期课表重算提示
        if (this.parsedDatedCourseOrigin.length > 0) {
          Text($r('app.string.jw_dated_calendar_rebase_hint'))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.colors().onSurface)
            .width('100%')
            .margin({ bottom: 12 })
        }

        // kt:901-910 总周数 — TextField label=edit_table_max_week
        JwConfigTextField({
          value: this.configTermWeekText,
          label: getContext(this).resourceManager.getStringSync($r('app.string.edit_table_max_week')),
          isDark: this.isDark,
          onValueChange: (value: string): void => {
            this.configTermWeekText = value;
            this.configTermWeekCount = /^\d+$/.test(value) ? parseInt(value, 10) : 0;
            this.confirmError = '';
            this.checkpointDraft();
          }
        })
          .width('100%')
          .margin({ bottom: 12 })

        // kt:911-921 课表名 — TextField label=jw_table_name_label
        JwConfigTextField({
          value: this.configTableName,
          label: getContext(this).resourceManager.getStringSync($r('app.string.jw_table_name_label')),
          isDark: this.isDark,
          onValueChange: (value: string): void => {
            this.configTableName = value;
            this.confirmError = '';
            this.checkpointDraft();
          }
        })
          .width('100%')
          .margin({ bottom: 12 })

        // kt:922-924 错误行在 TimeSlotEditor 之前 (bodySmall)
        if (this.confirmError) {
          Text(this.confirmError)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.colors().error)
            .width('100%')
            .margin({ bottom: 12 })
        }

        // kt:925 JwSourceSuggestions(importSourceJson)
        this.SourceSuggestionsBuilder()

        TimeSlotEditor({
          rows: this.editorRows,
          smartConfig: this.configSmartConfig,
          isDark: this.isDark,
          periodTableOptions: this.periodTableOptions,
          selectedPeriodTableId: this.configBindPeriodTableId,
          onRowsChange: (rows: TimeSlotRow[]): void => { this.updateEditorRows(rows); },
          onSmartConfigChange: (config: SmartPeriodConfig): void => {
            this.configSmartConfig = config;
            this.checkpointDraft();
          },
          onSelectPeriodTable: (id: number | null): void => {
            this.configBindPeriodTableId = id;
            this.confirmError = '';
          }
        })

        this.ConfirmDiagnosticsBuilder()
      }
      .width('100%')
      .padding({ left: 20, right: 20 })
  }

  /** 导入前的排查包区域: 默认收起, 只导出不导入, 结果就地显示 */
  @Builder
  ConfirmDiagnosticsBuilder() {
    Column() {
      Button() {
        Text(this.confirmDiagnosticsExpanded ? $r('app.string.collapse') : $r('app.string.jw_diag_success_expand'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().primary)
      }
      .constraintSize({ minHeight: 40 })
      .borderRadius(20)
      .padding({ left: 24, right: 24, top: 8, bottom: 8 })
      .backgroundColor(Color.Transparent)
      .width('100%')
      .onClick((): void => { this.confirmDiagnosticsExpanded = !this.confirmDiagnosticsExpanded; })
      if (this.confirmDiagnosticsExpanded) {
        Button() {
          Text($r('app.string.jw_diag_export_btn'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(!this.isApplying && this.dumpProgress === null ? this.colors().primary : this.colors().onSurfaceVariant)
        }
        .constraintSize({ minHeight: 40 })
        .borderRadius(20)
        .padding({ left: 24, right: 24, top: 8, bottom: 8 })
        .backgroundColor(Color.Transparent)
        .width('100%')
        .enabled(!this.isApplying && this.dumpProgress === null)
        .onClick((): void => { this.exportFromConfirmPage(this.parsedSchool ?? this.selectedSchool); })
      }
      this.DumpStatusBuilder()
    }
    .width('100%')
    .margin({ top: 12 })
  }

  /** 导出进度和结果 — 排错结果与导入确认共用; 进行中不受收起影响, 用户能看到确认键为何不可点 */
  @Builder
  DumpStatusBuilder() {
    if (this.dumpProgress !== null) {
      Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_progress_step').id,
        this.dumpProgress!.stepsDone + 1, this.dumpProgress!.totalCount))
        .fontSize(SleepyTypography.labelSmall.fontSize)
        .lineHeight(SleepyTypography.labelSmall.lineHeight)
        .fontColor(this.colors().onSurfaceVariant)
        .width('100%')
        .margin({ top: 8 })
      Progress({ value: this.dumpProgress!.percent, total: 100, type: ProgressType.Linear })
        .width('100%')
        .color(this.colors().primary)
    }
    if (this.dumpOutcome.length > 0) {
      Text(this.dumpOutcome)
        .fontSize(SleepyTypography.bodySmall.fontSize)
        .lineHeight(SleepyTypography.bodySmall.lineHeight)
        .fontColor(this.colors().onSurfaceVariant)
        .width('100%')
        .margin({ top: 8 })
    }
  }

  /** kt JwSourceSuggestions.kt:14-32 — 配置页来源建议 (bodySmall, onSurface) */
  @Builder
  SourceSuggestionsBuilder() {
    if (this.configSourceMeta !== null) {
      if (this.sourceAdapterName().length > 0) {
        Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_entry').id, this.sourceAdapterName()))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.colors().onSurface)
          .width('100%')
          .margin({ bottom: 12 })
      }
      if (this.sourceConfigHas('defaultClassDuration') || this.sourceConfigHas('defaultBreakDuration') ||
        this.sourceConfigHas('firstDayOfWeek')) {
        Text($r('app.string.jw_source_suggestions'))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.colors().onSurface)
          .width('100%')
          .margin({ bottom: 12 })
        if (this.sourceConfigHas('defaultClassDuration')) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_class_minutes').id,
            String(this.sourceConfigNumber('defaultClassDuration'))))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.colors().onSurface)
            .width('100%')
            .margin({ bottom: 12 })
        }
        if (this.sourceConfigHas('defaultBreakDuration')) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_break_minutes').id,
            String(this.sourceConfigNumber('defaultBreakDuration'))))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.colors().onSurface)
            .width('100%')
            .margin({ bottom: 12 })
        }
        if (this.sourceConfigHas('firstDayOfWeek')) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_first_weekday').id,
            this.sourceFirstWeekday()))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.colors().onSurface)
            .width('100%')
            .margin({ bottom: 12 })
        }
      }
    }
  }

  // ─── 确认导入（完整保留 Kotlin confirmButton onClick 验证逻辑）───
  private confirmImport(): void {
    if (this.isApplying || this.dumpProgress !== null) { return; }
    let courseMaxEndWeek: number = 0;
    for (const course of this.parsedCourses) courseMaxEndWeek = Math.max(courseMaxEndWeek, course.endWeek);
    if (!/^\d+$/.test(this.configTermWeekText)) {
      this.confirmError = getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_invalid_semester_weeks').id, courseMaxEndWeek);
      return;
    }
    const confirmedWeeks: number = parseInt(this.configTermWeekText, 10);
    if (confirmedWeeks < courseMaxEndWeek || confirmedWeeks > 366) {
      this.confirmError = getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_invalid_semester_weeks').id, courseMaxEndWeek);
      return;
    }
    this.configTermWeekCount = confirmedWeeks;
    // kt:975-977 日期校验 — LocalDate.parse STRICT 等价 (2 月 30 日拒绝)
    if (JwShsmuCaptureCalendar.date(this.configStartDate) === null) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.start_date_format'));
      return;
    }
    // kt:978-987 rebase 失败 → confirmError, 弹窗保持打开
    let confirmedCourses: JwCourse[] = this.parsedCourses;
    if (this.parsedDatedCourseOrigin.length > 0) {
      try {
        confirmedCourses = JwShsmuCaptureCalendar.rebase(this.parsedCourses,
          this.parsedDatedCourseOrigin, this.configStartDate);
      } catch (e) {
        this.confirmError = (e as Error).message;
        return;
      }
    }

    // 验证节次时间完整性
    const effectiveRows: ImportTimeSlotRow[] = this.effectiveConfirmRows();
    const entitiesForValidation: CourseEntity[] = this.jwViewModel.toCourseEntities(confirmedCourses, 0, '#FF6750A4');
    const standardRows: TimeSlotRow[] = effectiveRows.map((r: ImportTimeSlotRow): TimeSlotRow =>
      new TimeSlotRow(r.node, r.start, r.end, ''));
    const missingNode: number | null = firstMissingCourseNode(entitiesForValidation, standardRows);
    if (missingNode !== null) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required').id, missingNode);
      return;
    }
    const emptyRows = effectiveRows.filter(r => !r.start || !r.end);
    if (emptyRows.length > 0) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required').id, emptyRows[0].node);
      return;
    }

    // 验证时间格式 + 开始<结束 (kt:1003 用 effectiveRows)
    const invalidRows = effectiveRows.filter(r => {
      const startValid = /^\d{2}:\d{2}$/.test(r.start);
      const endValid = /^\d{2}:\d{2}$/.test(r.end);
      return !startValid || !endValid || r.start >= r.end;
    });
    if (invalidRows.length > 0) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_invalid').id, invalidRows[0].node);
      return;
    }

    this.confirmError = "";
    this.configTimeJson = buildTimeJsonFromRows(effectiveRows);
    if (this.configBindPeriodTableId !== null && this.configBindPeriodTableId > 0 &&
      this.configComboScheduleJson.trim().length > 0) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.jw_combo_schedule_bind_conflict'));
      return;
    }
    if (this.configComboScheduleJson.trim().length > 0) {
      try { validateSchedule(this.configTimeJson, this.configComboScheduleJson); }
      catch (e) {
        const rm = getContext(this).resourceManager;
        const reason: string = (e as Error).message || rm.getStringSync($r('app.string.jw_combo_reimport'));
        this.confirmError = rm.getStringSync($r('app.string.jw_combo_invalid').id, reason);
        return;
      }
    }
    this.statusMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_parsing'));

    if (this.dialogController) this.dialogController.close();

    this.parsedCourses = confirmedCourses;
    this.selectedCourses = this.jwViewModel.toCourseEntities(confirmedCourses, 0, '#FF6750A4');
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
    if (this.targetTableId > 0 && !this.updateTable) {
      this.prepareTargetPreview(result.courses).catch((e: Error): void => {
        // Android JwImportActivity.kt:757 — 预览构建异常只落 jw_parse_failed, 不带 HEU 提示
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.jw_parse_failed').id, e.message);
      });
      return;
    }
    // selectionCourses 由 parsedCourses 逐条转换而来, 下标一一对应。确认导入时按 parsedCourses
    // 重建落库课程, 这里必须同步收窄, 否则没勾选的课也会进课表。
    const kept: JwCourse[] = [];
    this.selectionCourses.forEach((course: CourseEntity, index: number): void => {
      if (result.selectedKeys.indexOf(importCourseGroupKey(course)) >= 0) { kept.push(this.parsedCourses[index]); }
    });
    this.parsedCourses = kept;
    this.showConfigDialog();
  }

  private async prepareTargetPreview(selected: CourseEntity[]): Promise<void> {
    const preview: JwBuiltPreview = await this.buildJwPreview(this.parsedCourses);
    preview.parseResult.courses = selected;
    this.configTimeJson = preview.timeJson;
    this.jwImportPreview = preview.parseResult;
  }

  private finishTargetTableImport(): void {
    this.jwImportPreview = null;
    // kt:352-357 applySharedImport — imported 才收口; finishOrReport(selectedSchool ?: parsedSchool)
    this.finishOrReport(this.selectedSchool ?? this.parsedSchool).catch((e: Error): void => {
      this.errorMsg = getContext(this).resourceManager.getStringSync(
        $r('app.string.jw_parse_failed').id, e.message);
    });
  }

  // ─── 勾选关闭 → 按离开处理, 已解析的课程留给草稿 ───
  private onCourseSelectionDismissed(): void {
    this.showCourseSelection = false;
    this.statusMsg = "";
    // 清空勾选结果, 选"继续编辑"时重新弹勾选
    this.selectedCourses = [];
    this.requestExit();
  }

  // ─── 执行实际导入操作（完整保留 Kotlin scope.launch 导入逻辑）───
  private async performImport(): Promise<void> {
    if (this.isApplying) return;
    this.isApplying = true;
    try {
      const confirmedRows: ImportTimeSlotRow[] = this.effectiveConfirmRows();
      let maxNode = 1;
      for (const r of confirmedRows) {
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

      // 对齐 Android JwImportActivity: 走共享 applyNewTableImport
      // (建私有作息表 + 分组归一 + maxWeek 契约 max(20, 课程最大结束周) + jwSchoolSourceVerified)
      const tableName: string = this.configTableName;
      let courseMaxEndWeek: number = 0;
      for (const c of this.selectedCourses) {
        if (c.endWeek > courseMaxEndWeek) { courseMaxEndWeek = c.endWeek; }
      }
      const tableId: number = await applyNewTableImport(
        getContext(this),
        {
          courses: this.selectedCourses,
          maxWeek: Math.max(20, this.configTermWeekCount, courseMaxEndWeek),
          nodesPerDay: maxNode,
          importSourceJson: this.importSourceJson,
          jwSchoolSourceJson: JwImportDraftCodec.toSchoolSourceJson(school),
          comboScheduleJson: this.configComboScheduleJson,
          periodTable: this.configBindPeriodTableId === -1 ?
            new ParsedPeriodTable(0, tableName, maxNode, this.configTimeJson) : null,
          groupIdsAuthoritative: false
        },
        this.configStartDate,
        tableName,
        this.configTimeJson || DEFAULT_TIME_JSON,
        JSON.stringify(this.configSmartConfig),
        this.configBindPeriodTableId !== null && this.configBindPeriodTableId > 0 ?
          this.configBindPeriodTableId : null,
        true
      );

      console.log(`[JwImport] importAsNewTable tableId=${tableId} courses=${this.selectedCourses.length}`);
      // kt:1067-1071 — 组合作息与确认作息不兼容 → toast jw_combo_schedule_skipped
      if (this.configComboScheduleJson.trim().length > 0 &&
        usableComboScheduleJson(this.configTimeJson, this.configComboScheduleJson).trim().length === 0) {
        promptAction.showToast({
          message: getContext(this).resourceManager.getStringSync($r('app.string.jw_combo_schedule_skipped'))
        });
      }
      // kt:1066 — imported → finishOrReport(school): 最近学校登记/报告弹窗/静默完成统一收口
      await this.finishOrReport(school);
    } catch (e) {
      console.error(`[JwImport] import failed: ${e}`);
      // kt:1069 — 导入异常只落 jw_parse_failed(message), 无 HEU 提示
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.jw_parse_failed').id, (e as Error).message);
      this.statusMsg = "";
    } finally {
      this.isApplying = false;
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
            .fontColor([this.colors().primary])
            .margin({ bottom: 12 })
          Text($r('app.string.pg_import_done'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .fontWeight(FontWeight.Normal)
            .fontColor(this.colors().primary)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(this.colors().background)
      } else if (this.updateTable && !this.updateSourceChecked) {
        Column() {
          LoadingProgress().width(36).height(36)
        }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center).backgroundColor(this.colors().background)
      } else if (this.updateTable && this.updateSourceError.length > 0) {
        Column({ space: 16 }) {
          Text(this.updateSourceError)
            .width('100%')
            .padding({ left: 24, right: 24 })
            .textAlign(TextAlign.Center)
            .fontSize(SleepyTypography.bodyLarge.fontSize)
            .fontColor(this.colors().error)
          Button($r('app.string.back')).onClick((): void => { this.leavePage(); })
        }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center).backgroundColor(this.colors().background)
      } else if (this.stage === Stage.SelectSchool) {
        // 学校选择阶段
        SchoolSelectScreen({
          viewModel: this.jwViewModel,
          onSchoolSelected: this.onSchoolSelected,
          onDiagnoseSchool: this.onDiagnoseSchool,
          onBack: () => {
            // Android onBackPressed → requestExit: 活跃导入走三选退出, 否则直接返回
            this.requestExit();
          }
        })
      } else if (this.stage === Stage.WebViewLogin) {
        // WebView 登录阶段
        if ((this.diagnosticSchool ?? this.selectedSchool) !== null) {
          JwWebViewLoginScreen({
            school: (this.diagnosticSchool ?? this.selectedSchool) as JwSchoolInfo,
            diagnosticOnly: this.diagnosticSchool !== null,
            initialSgAdapterId: this.diagnosticSchool !== null ? '' : this.selectedSgAdapterId,
            onSgAdapterSelected: this.onSgAdapterSelected,
            onHtmlCaptured: this.onHtmlCaptured,
            onBack: () => {
              this.leaveWebView();
            },
            // kt:1255-1273 onCaptureError — 消息已在子组件按分支选好;
            // 保留 FrameCaptureResult 给错误弹窗导出按钮, 清成功快照
            onCaptureFailed: (message: string, summary: JwCaptureDiagnosticSummary | null): void => {
              if (this.leaving || this.stage !== Stage.WebViewLogin) { return; }
              this.errorMsg = message;
              this.lastDiagnosticSnapshot = null;
              this.statusMsg = '';
            },
            registerBackHandler: (handler: () => boolean): void => { this.webBackHandler = handler; },
            registerDiagnosticCollector: (collector: JwDiagnosticCollector): void => {
              this.diagnosticCollector = collector;
              this.lastSessionId = collector.diagnosticSessionId();
            },
            onDiagnosticResult: (result: FrameCaptureResult): void => {
              this.lastCaptureResult = result;
            },
            // kt:1275-1282 onWebViewReady/onWebViewDisposed — dump 会话生命周期
            onWebViewReady: (): void => {
              this.webViewAlive = true;
              this.lastDiagnosticSnapshot = null;
              if (this.diagnosticCollector !== null) {
                this.lastSessionId = this.diagnosticCollector.diagnosticSessionId();
              }
            },
            onWebViewDisposed: (): void => {
              this.webViewDisposed();
            }
          })
        } else {
          // 回退：无选中学校时返回选择页
          Column() {
            Text($r('app.string.pg_loading_ascii'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(this.colors().onSurfaceVariant)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(this.colors().background)
          .onAppear(() => {
            this.stage = Stage.SelectSchool;
          })
        }
      }

      // ── 错误弹窗 (kt:1476-1556) — 全 app 报错统一 AlertDialog: 确定 + 导出排查全量包;
      // #27 确定只关弹窗不退页, 用户改完环境可当场重试; 点导出后同一弹窗内展开进度卡 ──
      if (this.errorMsg) {
        Column() {
          if (this.glass()) {
            // glass 壳 — GlassAlertDialog: 标题默认 17/21 SemiBold, 正文 14/20;
            // confirm 槽 = DialogActionButtons(confirm=jw_err_dismiss, third=jw_diag_export_btn),
            // 自带 glass 分支与 inset16; text 区不渲染 actions 与 Spacer20 (kt:1502)
            Column() {
              Column() {
                Text($r('app.string.jw_error_dialog_title'))
                  .fontSize(dialogTitleFontSize(true))
                  .lineHeight(dialogTitleLineHeight(true))
                  .fontWeight(dialogTitleWeight(true))
                  .fontColor(this.colors().onSurface)
                  .width('100%')
                  .margin({ bottom: dialogTitleGap(true) });
                this.ErrorDialogContent();
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(dialogContentPadding(true));
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_err_dismiss')),
                onConfirm: (): void => { this.dismissError(); },
                thirdText: getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_export_btn')),
                onThird: (): void => { this.exportDiagnosticDump(this.diagnosticSchool ?? this.parsedSchool ?? this.selectedSchool); },
                isDark: this.isDark
              })
                .width('100%');
            }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
            .margin({ left: 24, right: 24 })
            .onClick((): void => {});
          } else {
            Column() {
              Text($r('app.string.jw_error_dialog_title'))
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .fontColor(this.colors().onSurface)
                .width('100%')
                .margin({ bottom: 16 });
              this.ErrorDialogContent();
              // kt:1502-1505 — classic 时 actions 在 text 尾, Spacer20
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_err_dismiss')),
                onConfirm: (): void => { this.dismissError(); },
                thirdText: getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_export_btn')),
                onThird: (): void => { this.exportDiagnosticDump(this.diagnosticSchool ?? this.parsedSchool ?? this.selectedSchool); },
                isDark: this.isDark
              })
                .width('100%')
                .margin({ top: 20 });
            }
            .alignItems(HorizontalAlign.Start)
            .padding(24)
            .borderRadius(SleepyShapes.extraLarge)
            .backgroundColor(this.colors().surfaceContainerHigh)
            .width(dialogShellWidth(false))
            .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
            .onClick((): void => {});
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => { this.dismissError(); })
        .zIndex(3)
      }

      // ── 仅排错的抓取结果: 逐条核对, 可导出排查包; 关闭后仍停在教务页面 ──
      if (this.diagnosticCapture !== null) {
        Column() {
          Column() {
            Column() {
              Text($r('app.string.jw_diag_result_title'))
                .fontSize(this.glass() ? dialogTitleFontSize(true) : SleepyTypography.titleLarge.fontSize)
                .fontWeight(this.glass() ? dialogTitleWeight(true) : FontWeight.Normal)
                .fontColor(this.colors().onSurface)
                .width('100%')
                .margin({ bottom: this.glass() ? dialogTitleGap(true) : 16 })
              this.DiagnosticResultContent()
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(this.glass() ? dialogContentPadding(true) : 0)
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_export_btn')),
              onConfirm: (): void => { this.exportDiagnosticDump(this.diagnosticSchool); },
              confirmEnabled: this.dumpProgress === null,
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.jw_pending_close')),
              onDismiss: (): void => { this.diagnosticCapture = null; },
              isDark: this.isDark
            })
              .width('100%')
              .margin({ top: this.glass() ? 0 : 20 })
          }
          .width(this.glass() ? '100%' : '86%')
          .constraintSize({ maxWidth: this.glass() ? dialogShellMaxWidth(true) : '100%' })
          .alignItems(HorizontalAlign.Start)
          .padding(this.glass() ? 0 : 24)
          .borderRadius(this.glass() ? dialogShellRadius(true) : SleepyShapes.extraLarge)
          .backgroundColor(this.glass() ? dialogShellBackground(true, this.isDark) : this.colors().surfaceContainerHigh)
          .backgroundBlurStyle(this.glass() ? dialogShellBlur(true) : BlurStyle.NONE, dialogBlurOptions(this.isDark))
          .margin(this.glass() ? { left: 24, right: 24 } : 0)
          .onClick((): void => {})
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick((): void => { this.diagnosticCapture = null; })
        .zIndex(2)
      }

      // ── 状态提示条（完整保留 Kotlin statusMsg Snackbar）───
      if (this.statusMsg) {
        Column() {
          Text(this.statusMsg)
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(this.colors().onSurface)
            .padding(12)
            .backgroundColor(this.colors().surfaceContainerHigh)
            .borderRadius(8)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .position({ bottom: 16, left: 0 })
        .hitTestBehavior(HitTestMode.None)
        .zIndex(4)
      }

      // ── 导入成功报告弹窗 (kt:1356-1470) — 离线回路: unverified 学校成功 = 一次真人验证;
      // 复制报告 → QQ 群粘贴 → 维护者翻 verified。完成/点外 = 同一收口 completeImport ──
      if (this.reportDialogSchool !== null) {
        Column() {
          if (this.glass()) {
            // glass 壳 — GlassAlertDialog 默认标题 17/21 SemiBold;
            // confirm 槽 = DialogActionButtons 三键 (kt:1373-1382), 自带 glass 分支 inset16;
            // text 区不渲染 actions 与 Spacer20 (kt:1463)
            Column() {
              Column() {
                Text($r('app.string.jw_import_report_title'))
                  .fontSize(dialogTitleFontSize(true))
                  .lineHeight(dialogTitleLineHeight(true))
                  .fontWeight(dialogTitleWeight(true))
                  .fontColor(this.colors().onSurface)
                  .width('100%')
                  .margin({ bottom: dialogTitleGap(true) });
                this.ReportDialogContent();
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(dialogContentPadding(true));
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_report_done')),
                onConfirm: (): void => { this.closeReportDialog(); },
                thirdText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_report_join_qq')),
                onThird: (): void => {
                  this.launchQqGroupJoin(getContext(this).resourceManager.getStringSync(
                    $r('app.string.about_qq_group_number')));
                },
                dismissText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_report_copy')),
                onDismiss: (): void => { this.copyReportText(); },
                isDark: this.isDark
              })
                .width('100%');
            }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
            .margin({ left: 24, right: 24 })
            .onClick((): void => {});
          } else {
            Column() {
              Text($r('app.string.jw_import_report_title'))
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .fontColor(this.colors().onSurface)
                .width('100%')
                .margin({ bottom: 16 });
              this.ReportDialogContent();
              // kt:1463-1466 — classic 时 actions 在 text 尾, Spacer20
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_report_done')),
                onConfirm: (): void => { this.closeReportDialog(); },
                thirdText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_report_join_qq')),
                onThird: (): void => {
                  this.launchQqGroupJoin(getContext(this).resourceManager.getStringSync(
                    $r('app.string.about_qq_group_number')));
                },
                dismissText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_report_copy')),
                onDismiss: (): void => { this.copyReportText(); },
                isDark: this.isDark
              })
                .width('100%')
                .margin({ top: 20 });
            }
            .alignItems(HorizontalAlign.Start)
            .padding(24)
            .borderRadius(SleepyShapes.extraLarge)
            .backgroundColor(this.colors().surfaceContainerHigh)
            .width(dialogShellWidth(false))
            .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
            .onClick((): void => {});
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => { this.closeReportDialog(); })
        .zIndex(1)
      }

      // ── 目录门控提示（对齐 Android catalogNotice AlertDialog kt:1325-1350）────
      if (this.catalogNoticeSchool) {
        Column() {
          if (this.glass()) {
            // glass 壳 — kt:1327 GlassAlertDialog: 标题默认 → 17/21 SemiBold, 正文 14/20;
            // confirm=mayTry?jw_catalog_try:jw_pending_close, dismiss 仅 mayTry(jw_pending_close);
            // TextButton 槽 → NativeGlassAlertActionButton (mayTry 双键 equalCells / pending 单键 inset16)
            Column() {
              Column() {
                Text(this.catalogNoticeSchool.name)
                  .fontSize(dialogTitleFontSize(true))
                  .lineHeight(dialogTitleLineHeight(true))
                  .fontWeight(dialogTitleWeight(true))
                  .fontColor(this.colors().onSurface)
                  .width('100%')
                  .margin({ bottom: dialogTitleGap(true) });
                Text(this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
                  && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))
                  ? $r('app.string.jw_catalog_unverified_message')
                  : $r('app.string.jw_catalog_pending_message'))
                  .fontSize(dialogBodyFontSize(true))
                  .lineHeight(dialogBodyLineHeight(true))
                  .fontColor(this.colors().onSurfaceVariant)
                  .width('100%');
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(dialogContentPadding(true));
              if (this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
                && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))) {
                Row({ space: 8 }) {
                  JwGlassAction({
                    label: getContext(this).resourceManager.getStringSync($r('app.string.jw_pending_close')),
                    actionColor: this.colors().primary,
                    onTap: (): void => { this.catalogNoticeSchool = null; }
                  })
                    .layoutWeight(1)
                  JwGlassAction({
                    label: getContext(this).resourceManager.getStringSync($r('app.string.jw_catalog_try')),
                    actionColor: this.colors().primary,
                    onTap: (): void => { this.confirmCatalogNotice(); }
                  })
                    .layoutWeight(1)
                }
                .width('100%')
                .padding(16);
              } else {
                JwGlassAction({
                  label: getContext(this).resourceManager.getStringSync($r('app.string.jw_pending_close')),
                  actionColor: this.colors().primary,
                  onTap: (): void => { this.catalogNoticeSchool = null; }
                })
                  .width('100%')
                  .padding(16);
              }
            }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
            .margin({ left: 24, right: 24 })
            .onClick((): void => {});
          } else {
          Column() {
            Text(this.catalogNoticeSchool.name)
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .fontColor(this.colors().onSurface)
            Text(this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
              && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))
              ? $r('app.string.jw_catalog_unverified_message')
              : $r('app.string.jw_catalog_pending_message'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(this.colors().onSurfaceVariant)
              .margin({ top: 8 })
            // kt:1332-1349 — confirm=mayTry?jw_catalog_try:jw_pending_close;
            // dismiss 仅 mayTry 时存在(jw_pending_close), pending 学校只有单个确认键
            if (this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
              && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))) {
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_catalog_try')),
                onConfirm: (): void => { this.confirmCatalogNotice(); },
                dismissText: getContext(this).resourceManager.getStringSync($r('app.string.jw_pending_close')),
                onDismiss: (): void => { this.catalogNoticeSchool = null; },
                isDark: this.isDark
              })
                .width('100%')
                .margin({ top: 16 })
            } else {
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_pending_close')),
                onConfirm: (): void => { this.catalogNoticeSchool = null; },
                isDark: this.isDark
              })
                .width('100%')
                .margin({ top: 16 })
            }
          }
          .padding(24)
          .borderRadius(SleepyShapes.extraLarge)
          .backgroundColor(this.colors().surfaceContainerHigh)
          .width(dialogShellWidth(false))
          .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
          .onClick((): void => {})
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => { this.catalogNoticeSchool = null; })
      }

      // ── SHSMU 学期起始日弹窗 (kt:1288-1315) ──
      if (this.shsmuStartDialog) {
        Column() {
          if (this.glass()) {
            // glass 壳 — kt:1291 GlassAlertDialog: 标题默认 → 17/21 SemiBold;
            // text = spacedBy12 (提示 + DatePickerField);
            // confirm/dismiss TextButton → NativeGlassAlertActionButton equalCells inset16 gap8
            Column() {
              Column({ space: 12 }) {
                Text($r('app.string.import_week_start'))
                  .fontSize(dialogTitleFontSize(true))
                  .lineHeight(dialogTitleLineHeight(true))
                  .fontWeight(dialogTitleWeight(true))
                  .fontColor(this.colors().onSurface)
                  .width('100%')
                  .margin({ bottom: dialogTitleGap(true) });
                Text($r('app.string.jw_dated_calendar_required'))
                  .fontSize(dialogBodyFontSize(true))
                  .lineHeight(dialogBodyLineHeight(true))
                  .fontColor(this.colors().onSurfaceVariant)
                  .width('100%');
                DatePickerField({
                  value: this.shsmuStartInput,
                  label: getContext(this).resourceManager.getStringSync($r('app.string.import_week_start')),
                  isError: this.shsmuError,
                  isDark: this.isDark,
                  onValueChange: (value: string): void => {
                    this.shsmuStartInput = value;
                    this.shsmuError = false;
                  }
                })
                  .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(dialogContentPadding(true));
              Row({ space: 8 }) {
                JwGlassAction({
                  label: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
                  actionColor: this.colors().primary,
                  onTap: (): void => { this.replyShsmuStart(false); }
                })
                  .layoutWeight(1)
                JwGlassAction({
                  label: getContext(this).resourceManager.getStringSync($r('app.string.import_confirm')),
                  actionColor: this.colors().primary,
                  onTap: (): void => { this.replyShsmuStart(true); }
                })
                  .layoutWeight(1)
              }
              .width('100%')
              .padding(16);
            }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
            .margin({ left: 24, right: 24 })
            .onClick((): void => {});
          } else {
          Column({ space: 12 }) {
            Text($r('app.string.import_week_start'))
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .fontColor(this.colors().onSurface)
            Text($r('app.string.jw_dated_calendar_required'))
              .fontSize(SleepyTypography.bodyMedium.fontSize).fontColor(this.colors().onSurfaceVariant)
            DatePickerField({
              value: this.shsmuStartInput,
              label: getContext(this).resourceManager.getStringSync($r('app.string.import_week_start')),
              isError: this.shsmuError,
              isDark: this.isDark,
              onValueChange: (value: string): void => {
                this.shsmuStartInput = value;
                this.shsmuError = false;
              }
            })
              .width('100%')
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.import_confirm')),
              onConfirm: (): void => { this.replyShsmuStart(true); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.replyShsmuStart(false); },
              isDark: this.isDark
            })
              .width('100%')
              .margin({ top: 16 })
          }
          .alignItems(HorizontalAlign.Start)
          .padding(24)
          .borderRadius(SleepyShapes.extraLarge)
          .backgroundColor(this.colors().surfaceContainerHigh)
          .width(dialogShellWidth(false))
          .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
          .onClick((): void => {})
          }
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
      }

      if (this.showExitConfirm) {
        Column() {
          if (this.glass()) {
            // glass 壳 — ExitDraftState.kt:83-113: NativeGlassAlertContent,
            // 标题默认 → 17/21 SemiBold, 正文 14/20; confirm 槽 = DialogActionButtons
            // 三键 (delete destructive / continue / keep, kt:86-97), 自带 glass 分支与 inset16;
            // text 区不渲染 actions 与 Spacer20。
            Column() {
              Column() {
                Text($r('app.string.jw_import_exit_title'))
                  .fontSize(dialogTitleFontSize(true))
                  .lineHeight(dialogTitleLineHeight(true))
                  .fontWeight(dialogTitleWeight(true))
                  .fontColor(this.colors().onSurface)
                  .width('100%')
                  .margin({ bottom: dialogTitleGap(true) });
                Text($r('app.string.jw_import_exit_message'))
                  .fontSize(dialogBodyFontSize(true))
                  .lineHeight(dialogBodyLineHeight(true))
                  .fontColor(this.colors().onSurfaceVariant)
                  .width('100%');
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(dialogContentPadding(true));
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_exit_delete_draft')),
                onConfirm: (): void => { this.deleteDraftAndExit(); },
                dismissText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_exit_continue')),
                onDismiss: (): void => { this.continueImport(); },
                thirdText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_exit_keep_draft')),
                onThird: (): void => { this.keepDraftAndExit(); },
                thirdDestructive: false,
                destructive: true,
                isDark: this.isDark
              })
                .width('100%');
          }
          .width('100%')
          .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
          .borderRadius(dialogShellRadius(true))
          .backgroundColor(dialogShellBackground(true, this.isDark))
          .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
          .margin({ left: 24, right: 24 })
          .onClick((): void => {});
          } else {
          Column() {
            Text($r('app.string.jw_import_exit_title'))
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .fontColor(this.colors().onSurface)
            Text($r('app.string.jw_import_exit_message'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(this.colors().onSurfaceVariant)
              .margin({ top: 8 })
            // kt ExitDraftState.kt:90-102 — DialogActionButtons 三键等宽色块一行排
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_exit_delete_draft')),
              onConfirm: (): void => { this.deleteDraftAndExit(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_exit_continue')),
              onDismiss: (): void => { this.continueImport(); },
              thirdText: getContext(this).resourceManager.getStringSync($r('app.string.jw_import_exit_keep_draft')),
              onThird: (): void => { this.keepDraftAndExit(); },
              thirdDestructive: false,
              destructive: true,
              isDark: this.isDark
            })
              .width('100%')
              .margin({ top: 20 })
          }
          .alignItems(HorizontalAlign.Start)
          .padding(24)
          .borderRadius(SleepyShapes.extraLarge)
          .backgroundColor(this.colors().surfaceContainerHigh)
          .width(dialogShellWidth(false))
          .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
          .onClick((): void => {})
          }
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => { this.continueImport(); })
        .zIndex(2)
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

      // ── 更新确认弹窗 (kt:765-784 GlassAlertDialog, 状态驱动双分支壳) ──
      if (this.showUpdateConfirm && this.updateDiff !== null) {
        Column() {
          if (this.glass()) {
            // glass 壳 — kt:765: 标题默认 → 17/21 SemiBold; text = spacedBy8
            // (summary + 无变更提示); confirm/dismiss TextButton →
            // NativeGlassAlertActionButton equalCells inset16 gap8;
            // confirm enabled = !isApplying && 有变更 (kt:777)
            Column() {
              Column() {
                Text($r('app.string.update_from_jw_title'))
                  .fontSize(dialogTitleFontSize(true))
                  .lineHeight(dialogTitleLineHeight(true))
                  .fontWeight(dialogTitleWeight(true))
                  .fontColor(this.colors().onSurface)
                  .width('100%')
                  .margin({ bottom: dialogTitleGap(true) });
                Column({ space: 8 }) {
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.update_from_jw_summary').id,
                    this.updateDiff!.added.length, this.updateDiff!.changed.length, this.updateDiff!.removed.length))
                    .fontSize(dialogBodyFontSize(true))
                    .lineHeight(dialogBodyLineHeight(true))
                    .fontColor(this.colors().onSurfaceVariant)
                    .width('100%');
                  if (!this.updateHasChanges()) {
                    Text($r('app.string.update_from_jw_no_changes'))
                      .fontSize(dialogBodyFontSize(true))
                      .lineHeight(dialogBodyLineHeight(true))
                      .fontColor(this.colors().onSurfaceVariant)
                      .width('100%');
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start);
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(dialogContentPadding(true));
              Row({ space: 8 }) {
                JwGlassAction({
                  label: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
                  actionColor: this.colors().primary,
                  onTap: (): void => { this.dismissUpdateConfirm(); }
                })
                  .layoutWeight(1)
                JwGlassAction({
                  label: getContext(this).resourceManager.getStringSync($r('app.string.update_from_jw_confirm')),
                  actionColor: this.colors().primary,
                  btnEnabled: !this.isApplying && this.updateHasChanges(),
                  onTap: (): void => { this.confirmUpdateFromJw(); }
                })
                  .layoutWeight(1)
              }
              .width('100%')
              .padding(16);
            }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
            .margin({ left: 24, right: 24 })
            .onClick((): void => {});
          } else {
            // classic — M3 AlertDialog 既有口径: 86% / extraLarge28 / surfaceContainerHigh /
            // headlineSmall24 标题 + bodyMedium 正文, TextButton 双键尾对齐
            Column() {
              Text($r('app.string.update_from_jw_title'))
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .fontColor(this.colors().onSurface)
                .width('100%')
              Column({ space: 8 }) {
                Text(getContext(this).resourceManager.getStringSync($r('app.string.update_from_jw_summary').id,
                  this.updateDiff!.added.length, this.updateDiff!.changed.length, this.updateDiff!.removed.length))
                  .fontSize(SleepyTypography.bodyMedium.fontSize)
                  .fontColor(this.colors().onSurfaceVariant)
                  .width('100%');
                if (!this.updateHasChanges()) {
                  Text($r('app.string.update_from_jw_no_changes'))
                    .fontSize(SleepyTypography.bodyMedium.fontSize)
                    .fontColor(this.colors().onSurfaceVariant)
                    .width('100%');
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .margin({ top: 8 })
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.update_from_jw_confirm')),
                confirmEnabled: !this.isApplying && this.updateHasChanges(),
                onConfirm: (): void => { this.confirmUpdateFromJw(); },
                dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
                onDismiss: (): void => { this.dismissUpdateConfirm(); },
                isDark: this.isDark
              })
                .width('100%')
                .margin({ top: 16 })
            }
            .alignItems(HorizontalAlign.Start)
            .padding(24)
            .borderRadius(SleepyShapes.extraLarge)
            .backgroundColor(this.colors().surfaceContainerHigh)
            .width(dialogShellWidth(false))
            .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
            .onClick((): void => {})
          }
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => { this.dismissUpdateConfirm(); })
      }

      if (this.jwImportPreview !== null) {
        ImportSheet({
          visible: true,
          showMethods: false,
          externalResult: this.jwImportPreview,
          addingCourses: true,
          targetTableId: this.targetTableId,
          isDark: this.isDark,
          isApplying: this.isApplying,
          // Android JwImportActivity.kt:821-822 传 ImportPreviewDialog 的 parserWarning
          parserWarning: this.parsedSchool !== null && this.parsedSchool.type === JwProtocol.TYPE_THU &&
            this.thuSkippedCount > 0
            ? getContext(this).resourceManager.getStringSync($r('app.string.jw_thu_skipped_courses').id, this.thuSkippedCount)
            : '',
          // kt:825-827 — 预览弹窗内导出排查全量包 (页面还在, 弹窗不关页)
          onExportDiagnostics: (): void => {
            this.exportFromConfirmPage(this.parsedSchool ?? this.selectedSchool);
          },
          diagnosticsExporting: this.dumpProgress !== null,
          diagnosticsStatus: this.dumpOutcome,
          registerBackHandler: (handler: () => boolean): void => { this.sheetBackHandler = handler; },
          onImported: (): void => { this.finishTargetTableImport(); },
          // kt:823 — 关闭预览等同请求退出; 选「继续导入」时预览仍在原处
          onDismiss: (): void => { this.requestExit(); }
        });
      }
    }
    .onAreaChange((_oldArea: Area, newArea: Area): void => { this.hostHeight = Number(newArea.height); })
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().background)
  }

  /**
   * 报告弹窗 text 区 (kt:1386-1462): hint(qqGroup) bodyMedium + Spacer8 +
   * TextButton 切换 diagnosticsExpanded + 展开时导出钮(enabled=dumpProgress==null) +
   * 进度(labelSmall + LinearProgress) + Spacer10 + 报告正文 Box(max220 滚动,
   * surfaceVariant Card, padding12, bodySmall)。
   */
  @Builder
  ReportDialogContent() {
    // 矮屏和横屏时整段可滚动, 标题和按钮留在屏内
    Scroll() {
    Column() {
      Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_import_report_hint').id,
        getContext(this).resourceManager.getStringSync($r('app.string.about_qq_group_number'))))
        .fontSize(SleepyTypography.bodyMedium.fontSize)
        .lineHeight(SleepyTypography.bodyMedium.lineHeight)
        .fontColor(this.colors().onSurfaceVariant)
        .width('100%');
      // TextButton 切换 (kt:1397-1414) — M3 TextButton: min40 胶囊 h24v8, 14 Medium primary
      Button() {
        Text(this.reportDiagnosticsExpanded
          ? getContext(this).resourceManager.getStringSync($r('app.string.collapse'))
          : getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_success_expand')))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().primary)
      }
      .constraintSize({ minHeight: 40 })
      .borderRadius(20)
      .padding({ left: 24, right: 24, top: 8, bottom: 8 })
      .backgroundColor(Color.Transparent)
      .width('100%')
      .margin({ top: 8 })
      .onClick((): void => { this.reportDiagnosticsExpanded = !this.reportDiagnosticsExpanded; });
      if (this.reportDiagnosticsExpanded) {
        Button() {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_export_btn')))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.dumpProgress === null ? this.colors().primary : this.colors().onSurfaceVariant)
        }
        .constraintSize({ minHeight: 40 })
        .borderRadius(20)
        .padding({ left: 24, right: 24, top: 8, bottom: 8 })
        .backgroundColor(Color.Transparent)
        .width('100%')
        .enabled(this.dumpProgress === null)
        .onClick((): void => { this.exportDiagnosticDump(this.reportDialogSchool); });
        if (this.dumpProgress !== null) {
          // kt:1425-1439 — 步骤 labelSmall onSurfaceVariant + LinearProgress
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_progress_step').id,
            this.dumpProgress!.stepsDone + 1, this.dumpProgress!.totalCount))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .lineHeight(SleepyTypography.labelSmall.lineHeight)
            .fontColor(this.colors().onSurfaceVariant)
            .width('100%')
            .margin({ top: 8 });
          Progress({ value: this.dumpProgress!.percent, total: 100, type: ProgressType.Linear })
            .width('100%')
            .color(this.colors().primary)
        }
      }
      // kt:1441-1461 — 报告正文: surfaceVariant 纯色块 (全 app 纯色块禁描线), max220 滚动
      Scroll() {
        Column() {
          Text(this.reportDialogSchool !== null ? this.reportText(this.reportDialogSchool) : '')
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .lineHeight(SleepyTypography.bodySmall.lineHeight)
            .fontColor(this.colors().onSurfaceVariant)
            .width('100%')
            .padding(12);
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(this.colors().surfaceVariant)
        .borderRadius(SleepyShapes.medium)
      }
      .width('100%')
      .constraintSize({ maxHeight: 220 })
      .scrollBar(BarState.Auto)
      .align(Alignment.TopStart)
      .margin({ top: 10 });
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({ maxHeight: this.scrollMax(420, 220) })
    .align(Alignment.TopStart)
  }

  /** 排错结果逐条文字: 课程名、星期、节次、周次、教师、教室 */
  private diagnosticCourseTexts(): string[] {
    if (this.diagnosticCapture === null) { return []; }
    const rm = getContext(this).resourceManager;
    return diagnosticCourseRows(this.diagnosticCapture.courses,
      rm.getStringArrayValueSync($r('app.strarray.day_names').id),
      rm.getStringSync($r('app.string.week_odd')), rm.getStringSync($r('app.string.week_even')),
      rm.getStringSync($r('app.string.jw_diag_result_missing')))
      .map((row: JwDiagnosticCourseRow): string => rm.getStringSync($r('app.string.jw_diag_result_course').id,
        row.name, row.day, row.startNode, row.endNode, row.weeks, row.teacher, row.room));
  }

  @Builder
  DiagnosticResultContent() {
    Column({ space: 12 }) {
      Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_result_summary').id,
        this.diagnosticCapture!.courses.length, this.diagnosticCapture!.periodCount))
        .fontSize(dialogBodyFontSize(this.glass()))
        .lineHeight(dialogBodyLineHeight(this.glass()))
        .fontColor(this.colors().onSurfaceVariant)
        .width('100%')
      Scroll() {
        Text(this.diagnosticCourseTexts().join('\n\n'))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .lineHeight(SleepyTypography.bodySmall.lineHeight)
          .fontColor(this.colors().onSurfaceVariant)
          .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 280 })
      .scrollBar(BarState.Auto)
      .align(Alignment.TopStart)
      this.DumpStatusBuilder()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * 错误弹窗 text 区 (kt:1490-1553): msg(max320 滚动, onSurfaceVariant) +
   * 点导出后同一弹窗内展开进度卡 (surfaceContainerHigh Card elevation6 padding16:
   * 步骤 labelLarge + 阶段 titleSmall + Spacer8 + Progress primary/surfaceContainer +
   * 百分比 labelMedium)。
   */
  @Builder
  ErrorDialogContent() {
    Column() {
      Scroll() {
        Text(this.errorMsg)
          .fontSize(dialogBodyFontSize(this.glass()))
          .lineHeight(dialogBodyLineHeight(this.glass()))
          .fontColor(this.colors().onSurfaceVariant)
          .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: this.scrollMax(320, 240) })
      .scrollBar(BarState.Auto)
      .align(Alignment.TopStart);
      if (this.dumpProgress !== null) {
        Column() {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_progress_step').id,
            this.dumpProgress!.stepsDone + 1, this.dumpProgress!.totalCount))
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .lineHeight(SleepyTypography.labelLarge.lineHeight)
            .fontColor(this.colors().onSurfaceVariant)
            .width('100%');
          Text(getContext(this).resourceManager.getStringByNameSync(dumpStageLabelKey(this.dumpProgress!.stage)))
            .fontSize(SleepyTypography.titleSmall.fontSize)
            .lineHeight(SleepyTypography.titleSmall.lineHeight)
            .fontColor(this.colors().onSurface)
            .width('100%')
            .margin({ top: 4 });
          Progress({ value: this.dumpProgress!.percent, total: 100, type: ProgressType.Linear })
            .width('100%')
            .color(this.colors().primary)
            .backgroundColor(this.colors().surfaceContainer)
            .margin({ top: 8 });
          Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_progress_percent').id,
            this.dumpProgress!.percent))
            .fontSize(SleepyTypography.labelMedium.fontSize)
            .lineHeight(SleepyTypography.labelMedium.lineHeight)
            .fontColor(this.colors().onSurfaceVariant)
            .width('100%')
            .margin({ top: 4 });
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(16)
        .backgroundColor(this.colors().surfaceContainerHigh)
        .borderRadius(SleepyShapes.medium)
        .shadow({ radius: 6, color: '#33000000', offsetY: 3 })
        .margin({ top: 12 });
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/**
 * kt:901-921 TextField(label) — M3 filled 字段: 浮动标签12(聚焦 primary/其余 onSurfaceVariant)
 * + 值 bodyLarge16 + min56 + padding(h16,v8) + fieldShape(medium12) + Highest 底, 无描线。
 */
@Component
struct JwConfigTextField {
  @Prop @Watch('syncText') value: string = '';
  @Prop label: string = '';
  @Prop isDark: boolean = false;
  onValueChange?: (value: string) => void;
  @State text: string = '';
  @State focused: boolean = false;

  aboutToAppear(): void {
    this.text = this.value;
  }

  private syncText(): void {
    this.text = this.value;
  }

  private floated(): boolean {
    return this.focused || this.text !== '';
  }

  build() {
    Column() {
      if (this.floated()) {
        Text(this.label)
          .fontSize(12)
          .fontColor(this.focused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
          .width('100%')
          .margin({ bottom: 4 });
      }
      TextInput({ text: this.text, placeholder: this.floated() ? '' : this.label })
        .fontSize(SleepyTypography.bodyLarge.fontSize)
        .fontColor(colors(this.isDark).onSurface)
        .placeholderColor(colors(this.isDark).onSurfaceVariant)
        .caretColor(colors(this.isDark).primary)
        .backgroundColor(Color.Transparent)
        .borderRadius(0)
        .padding(0)
        .height(24)
        .maxLines(1)
        .width('100%')
        .id(this.fieldId())
        .onFocus(() => { this.focused = true; })
        .onBlur(() => { this.focused = false; })
        .onChange((v: string): void => {
          if (v === this.text) { return; }
          this.text = v;
          if (this.onValueChange) { this.onValueChange(v); }
        });
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .borderRadius(SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest)
    .onClick((): void => { focusControl.requestFocus(this.fieldId()); });
  }

  private fieldId(): string {
    return 'jw_config_' + this.label;
  }
}

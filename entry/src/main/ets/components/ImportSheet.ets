/**
 * ImportSheet — 导入课表弹窗 (对齐 Android ImportSheet.kt 911L)
 * 功能：教务直连 / 文本导入 / 文件导入 / 预览(含冲突检测) / 三模式导入确认 / 节次时间编辑
 */
import { CourseEntity, TimeTableEntity, TimeSlotRow, SmartPeriodConfig } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { UndoManager } from '../model/UndoManager';
import { DateUtils } from '../utils/DateUtils';
import { TimeTableUtils, parseTimeSlotRows, parseNodes, firstMissingCourseNode, mergeMostComplete, suggestUniqueName, isTableNameTaken, buildTimeJsonFromRows, DEFAULT_TIME_JSON } from '../utils/TimeTableUtils';
import { conflicts as policyConflicts, selectIncoming, timeJsonForAppend } from '../utils/CourseImportPolicy';
import { validateSchedule } from '../model/EffectivePeriodResolver';
import { WakeUpColorScheme, SleepyThemeContext, colors, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { parseSchedule, ParseResult } from '../parser/ScheduleParser';
import { ParsedPeriodTable } from '../parser/SleepyNativeParser';
import { CourseSelectionSheet, CourseSelectionResult } from './CourseSelectionSheet';
import { picker } from '@kit.CoreFileKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { promptAction, router } from '@kit.ArkUI';
import { TimeSlotEditor, PeriodTableOption } from './TimeSlotEditor';
import { DatePickerField } from './DateTimePickers';
import { DialogActionButtons } from './DialogActionButtons';
import { SettingsGroupedList, SettingsGroupedContent, SettingsListRow, SettingsLayout, SettingsSectionTitle } from './SettingsLayout';
import { GlasmioPlainDisclosureButton, AccordionHeaderRow } from './SettingsCards';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';
import {
  dialogShellWidth, dialogShellWideWidth,
  dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogContentPadding, dialogShellBackground, dialogShellBlur,
  dialogBodyFontSize, dialogBodyLineHeight,
  dialogBlurOptions
} from './GlassDialogShell';
import {
  applyNewTableImport, applyTableReplace, usableComboScheduleJson, OverlapPreview, newlyOverlappedDays,
  externalAppendTarget
} from '../utils/ImportApplier';
import { ReplacePrefill, ReplaceSource, replacePrefill } from '../utils/ImportReplace';
import { getCurrentTableId } from '../utils/AppPrefs';
import { daysWithHiddenLayers } from './ConflictLayout';
import { validatePeriodRows } from '../utils/TimeTableUtils';
import { decodeImportText, FILE_ENCODING_MESSAGE } from '../utils/ImportTextDecoder';
import { FILE_TOO_LARGE_MESSAGE, readBytesFromUri } from '../parser/TransferFile';
import { JwSgSourceMetadata } from '../jw/JwSgSourceMetadata';
import { WakeUpShareClient } from '../jw/WakeUpShareClient';
import { jwErrorText } from '../jw/JwErrorText';

/** 导入决策 — 对齐 Android ImportDecision(backupOriginal=true, appendConflicts=false) */
interface ImportDecision {
  backupOriginal: boolean;
  appendConflicts: boolean;
}
/**
 * 导入格式标识 — 对齐 Android ImportSheet.kt ImportFormat,
 * 对应"支持格式"列表的 6 行, 详情弹窗按它取文案。
 */
enum ImportFormat { WAKEUP_SHARE, WAKEUP_JSON, ICS, CSV, HTML, PLAIN }

@Builder
function emptyImportBuilder() {
  Stack();
}

/**
 * glass 动作槽单键 — NativeGlassAlertActionButton (GlassOverlayContent.kt:331-377):
 * min48 胶囊 r24 + actionColor@0.12 底 + actionColor 字 17/21 Medium + h12v8。
 * kt GlassButton/GlassTextButton 在 confirm/dismiss 槽 (LocalGlassAlertAction=true)
 * 收敛到此形态 (GlassButtons.kt:249-256/:345-352); 单键槽由
 * NativeGlassAlertActionGroup 补 inset16 (kt:264-325)。
 */
@Component
struct ImportGlassAction {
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


/** 导入文件大小上限, 与外部导入一致 */
const MAX_IMPORT_FILE_BYTES: number = 5 * 1024 * 1024;

/** 课程冲突 */
interface CourseConflict { incoming: CourseEntity; existing: CourseEntity; }

interface ImportPreview extends OverlapPreview {
  /** parseResult.tableName 原样 (可能为空) */
  sourceName: string;
  /** parse timeJson 原样 (兜底 DEFAULT_TIME_JSON) */
  timeJson: string;
  /** parse startDate 原样 (可能为空) */
  startDate: string;
  /** 目标课表 id; 0 = 新建课表流 */
  targetTableId: number;
  targetTableName: string;
  conflicts: CourseConflict[];
  /** 防呆: 输入里非空但没解析成功的行 */
  droppedLines: string[];
  /** 解析端提示 (不含多地点提示) */
  warnings: string[];
  /** 多地点提示 — 独立区块 (对齐 main) */
  multiLocationWarnings: string[];
  /** 覆盖课表用的原始解析值, 不带预览的兜底 */
  replaceSource: ReplaceSource;
}


@Component
export struct ImportSheet {
  /** Android SettingsLayout.isGlasmioSettings — 全应用 GlassHost 恒在场, 等价 uiStyle==LiquidGlass */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Prop visible: boolean = false;
  @State textExpanded: boolean = false;
  @State inputText: string = '';
  /** 格式详情弹窗当前展示的格式 — 对齐 Android detailFormat (null = 关闭) */
  @State detailFormat: ImportFormat | null = null;
  @State loading: boolean = false;
  /** 本组件实测高度, 用于弹窗限高 */
  @State private hostHeight: number = 0;
  @State @Watch('onErrorChanged') errorMsg: string = '';
  @State hasTargetTable: boolean = false;
  @Prop showMethods: boolean = true;
  @Prop @Watch('onExternalResultChanged') externalResult: ParseResult | null = null;
  @State preview: ImportPreview | null = null;
  /** 确认态 — 对齐 Android confirmed* 状态族 (确认对话框直接编辑, apply 时读取) */
  @State confirmedStartDate: string = '';
  @State confirmedTableName: string = '';
  /** 确认后的作息 JSON — 时间槽编辑器写回 (Android confirmedTimeJson) */
  @State confirmedTimeJson: string = '';
  /** 确认后的智慧节次配置 JSON (Android confirmedSmartConfigJson) */
  @State confirmedSmartConfigJson: string = '';
  /** 第三 Tab「作息表」绑定选择 — 每次 commitPreview 重置 null */
  @State confirmedBindPeriodTableId: number | null = null;
  /** 纯作息导入命名框输入 */
  @State purePeriodName: string = '';
  /** 导入成功标记 — 对齐 Android importJustApplied (成功后 toast 导入成功) */
  @State importJustApplied: boolean = false;
  /** 从现有课表加课对话框 — 对齐 Android showExistingTables */
  @State showExistingTables: boolean = false;
  /** 源表列表 — 行点按时从仓层加载, filter(id != targetTableId) */
  @State existingSources: TimeTableEntity[] = [];
  /** 库里有课表, 但只有正在加课的这一张: 提示文案要说明原因, 不能说成没有课表 */
  @State onlyCurrentTable: boolean = false;
  /** 确认对话框本地行缓存 (Android: rows remember(timeJson)) */
  @State confirmRows: TimeSlotRow[] = [];
  /** 确认对话框智慧节次配置 (TimeSlotEditor onSmartConfigChange 写回) */
  @State confirmSmartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  /** 确认对话框本地校验错误行 (弹窗内展示) */
  @State confirmError: string = '';
  /** 确认对话框作息表选项 (commitPreview 时从仓层加载) */
  @State periodTableOptions: PeriodTableOption[] = [];
  /** 确认对话框作息表 id->timeJson 映射 (绑定校验真源) */
  periodTableTimeJsonById: Map<number, string> = new Map();
  /** ImportDecision 开关态 — 对齐 Android rememberSaveable(preview.targetTableId) 默认 true/false */
  @State backupOriginalToggle: boolean = true;
  @State appendConflictsToggle: boolean = false;
  @State replaceCurrentToggle: boolean = false;
  /** 非空 = 正在核对覆盖内容; 取消只清掉它, 退回预览 */
  @State replaceDecision: ImportDecision | null = null;
  @State diagnosticsExpanded: boolean = false;
  /** 纯作息命名查重名单 — commitPreview 时种子 (Android 用 reactive tables; 预览期固定) */
  private dialogTableNames: string[] = [];
  /** 作息表名单 — 同上 */
  private dialogPeriodNames: string[] = [];
  /**
   * 加课模式 — 对齐 Android AddTableScreen.addingCourses。
   * true = 向已有课表加课, 解析后先逐组勾选; false = 新建课表, 直接进预览。
   * 当前鸿蒙端没有加课入口, ManagementPage 保持 false(新建课表语义)。
   */
  @Prop addingCourses: boolean = false;
  /** 目标课表 id — 对齐 Android AddTableScreen.targetTableId (0 = 新建课表流) */
  @Prop targetTableId: number = 0;
  /** 新建/手动入口回调 — 对齐 Android onCreateNewTable (行始终渲染, 空回调 = 点击无操作) */
  onCreateNewTable?: () => void;
  /**
   * 外部导入文本通道 — pages/imports/ExternalImportPage 把读出的课表文本经此传入。
   * 赋值即自动解析进导入预览(对齐 Android ImportSheet 的 LaunchedEffect(pendingImportText))。
   * ManagementPage 等其他使用方不传此属性, 默认空串, 行为不变。
   */
  @Prop @Watch('onExternalTextChange') externalText: string = '';
  /** 待勾选的解析结果 — 对齐 Android pendingSelection */
  @State pendingSelection: ParseResult | null = null;
  /** 交给勾选弹窗的课程(引用在勾选期间保持稳定, 避免重渲染重置勾选) */
  @State pendingSelectionCourses: CourseEntity[] = [];
  /** 是否显示逐组勾选弹窗 — 对齐 Android pendingSelection != null */
  @State showCourseSelection: boolean = false;
  /** 非空 = 正在问外部内容要新建还是追加到这张课表 */
  @State externalTarget: TimeTableEntity | null = null;
  private externalStaged: ParseResult | null = null;
  /** 询问框里选了追加时的目标课表; 0 = 沿用宿主页传入的目标 */
  private appendTableId: number = 0;
  @Prop isDark: boolean = false;
  /**
   * 解析器警示条 — 对齐 Android ImportSheet.kt:1390 ImportPreviewDialog(parserWarning)
   * 与 JwImportActivity.kt:821-822 的传值 (清华协议有跳过的安排时显示 jw_thu_skipped_courses)。
   * 渲染位置同 Android: 滚动列首个子项, errorContainer 底 + onErrorContainer 字 + 12dp padding。
   */
  @Prop parserWarning: string = '';
  /** Android ImportPreviewDialog(isApplying) — 导出钮 enabled=!isApplying (kt:1641); 父页防重入态 */
  @Prop isApplying: boolean = false;
  onImported?: () => void;
  onJwImport?: () => void;
  onDismiss?: () => void;
  onExportDiagnostics?: () => void;
  /** 排查包打包期间不能确认导入, 结果显示在排查包区域内 */
  @Prop diagnosticsExporting: boolean = false;
  @Prop diagnosticsStatus: string = '';
  /** 宿主页把系统返回键转进来: 返回 true 表示这里已经关掉了一层弹窗 */
  registerBackHandler?: (handler: () => boolean) => void;

  /** 弹窗壳双分支 — kt:145 nativeActions = uiStyle==LiquidGlass && GlassHost 恒在场 */
  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  private resetState(): void {
    this.inputText = '';
    this.errorMsg = '';
    this.preview = null;
    this.replaceCurrentToggle = false;
    this.replaceDecision = null;
    this.confirmedStartDate = '';
    this.confirmedTableName = '';
    this.confirmedTimeJson = '';
    this.confirmedSmartConfigJson = '';
    this.confirmedBindPeriodTableId = null;
    this.purePeriodName = '';
    this.importJustApplied = false;
    this.showExistingTables = false;
    this.confirmRows = [];
    this.confirmError = '';
    this.textExpanded = false;
    this.loading = false;
    this.detailFormat = null;
    this.pendingSelection = null;
    this.pendingSelectionCourses = [];
    this.showCourseSelection = false;
    this.externalTarget = null;
    this.externalStaged = null;
    this.appendTableId = 0;
  }

  /** 按叠放顺序从上往下关一层; 导入进行中吞掉返回键 */
  private handleBack(): boolean {
    if (!this.visible) return false;
    if (this.errorMsg !== '') {
      this.errorMsg = '';
      return true;
    }
    if (this.externalTarget !== null) {
      this.dismissExternalTarget();
      return true;
    }
    if (this.showCourseSelection) {
      if (!this.loading) this.onCourseSelectionDismissed();
      return true;
    }
    if (this.detailFormat !== null) {
      this.detailFormat = null;
      return true;
    }
    if (this.showExistingTables) {
      this.showExistingTables = false;
      return true;
    }
    if (this.replaceDecision !== null) {
      this.dismissConfirm();
      return true;
    }
    if (this.preview !== null) {
      this.dismissPreview();
      return true;
    }
    return false;
  }

  aboutToAppear(): void {
    if (this.registerBackHandler) this.registerBackHandler((): boolean => this.handleBack());
    try { this.resetState(); } catch (e) { console.error(`[ImportSheet] aboutToAppear failed: ${e}`); }
    this.checkTargetTable();
    if (this.externalResult !== null) {
      this.onExternalResultChanged();
      return;
    }
    if (this.externalText.trim().length > 0) {
      // 页面创建时就带着外部文本(@Watch 不触发初始值, 这里补一次) → 直接解析进导入预览
      this.buildPreview(this.externalText, true);
    }
  }

  private async checkTargetTable(): Promise<void> {
    if (!this.addingCourses) {
      this.hasTargetTable = true;
      return;
    }
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      this.hasTargetTable = await repo.getTable(this.targetTableId) !== null;
    } catch (error) {
      console.error('[ImportSheet] target lookup failed: ' + String(error));
      this.hasTargetTable = false;
    }
  }

  /** 弹窗滚动区高度: 屏幕矮时给标题和按钮留出 reserve, 避免按钮被挤出屏幕 */
  private scrollMax(limit: number, reserve: number): number {
    return this.hostHeight > 0 ? Math.max(96, Math.min(limit, this.hostHeight - reserve)) : limit;
  }

  /** 预览框里标题、开关和按钮占用的高度; 有覆盖开关时多留一行, 否则矮屏上按钮会被挤出屏幕 */
  private previewReserve(): number {
    return this.externalResult === null ? 430 : 340;
  }

  private canImport(): boolean {
    return !this.loading && (!this.addingCourses || this.hasTargetTable);
  }

  private async onErrorChanged(): Promise<void> {
    // kt:286-307 — 报错统一 AlertDialog (状态驱动双分支壳, 见 ErrorDialog builder):
    // 文件导入场景无 WebView/dump 可导, 单确定按钮; 这里不再弹 promptAction 系统框。
  }

  private async onExternalResultChanged(): Promise<void> {
    if (this.externalResult !== null) {
      // 外部结果来自教务导入页, 课程已在那边逐组勾选过, 直接进预览
      await this.commitPreview(this.externalResult);
    }
  }

  /**
   * 外部文本变化 → 自动解析进导入预览。
   * 对齐 Android ImportSheet.kt 的 LaunchedEffect(MainActivity.pendingImportText):
   * ImportReceiverActivity 塞进来的文本一到位就解析, 不要求用户手动输入。
   */
  onExternalTextChange(): void {
    if (this.externalText.trim().length > 0) {
      this.buildPreview(this.externalText, true);
    }
  }

  /**
   * 文本 → 解析 → 预览入口 — 对齐 Android buildImportPreview(text, ...) + acceptPreview(p)。
   */
  async buildPreview(text: string, external: boolean = false): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    this.externalTarget = null;
    this.appendTableId = 0;
    try {
      if (!text.trim()) { this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_content_empty')); return; }
      const payload: string = WakeUpShareClient.looksLikeShareCode(text)
        ? await this.fetchShareCode(text) : text;
      const result = parseSchedule(payload, this.targetTableId, '#FF6750A4');
      // 没解析出任何课程就不进预览, 否则确认后会建出空课表; 原生格式的空表和纯节次表照常放行
      if (result.courses.length === 0 && !result.periodTable && !result.groupIdsAuthoritative) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_no_courses'));
        this.preview = null;
        return;
      }
      if (external) {
        await this.acceptExternalPreview(result);
      } else {
        await this.acceptPreview(result);
      }
    } catch (e) {
      console.error('ImportSheet: buildPreview failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed').id, e instanceof Error ? e.message : String(e));
      this.preview = null;
    } finally { this.loading = false; }
  }

  /** 取 WakeUP 分享内容; 失败原因换成当前语言再交给外层提示 */
  private async fetchShareCode(text: string): Promise<string> {
    try {
      return await WakeUpShareClient.fetchScheduleJson(text);
    } catch (e) {
      throw new Error(jwErrorText(e instanceof Error ? e.message : String(e)));
    }
  }

  /** 加课页传入目标, 或询问框里选了追加 */
  private addingToTable(): boolean {
    return this.addingCourses || this.appendTableId > 0;
  }

  /** 外部文件或分享文字: 已有课表时先问新建还是追加 */
  private async acceptExternalPreview(result: ParseResult): Promise<void> {
    let target: TimeTableEntity | null = null;
    // 纯作息表和空课表没有可追加的课程
    if (!this.addingCourses && result.courses.length > 0) {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      target = await externalAppendTarget(repo, getCurrentTableId(getContext(this)));
    }
    if (target === null) {
      await this.acceptPreview(result);
      return;
    }
    this.externalStaged = result;
    this.externalTarget = target;
  }

  private async chooseExternal(append: boolean): Promise<void> {
    const staged: ParseResult | null = this.externalStaged;
    const target: TimeTableEntity | null = this.externalTarget;
    if (staged === null || target === null) { return; }
    this.dismissExternalTarget();
    this.appendTableId = append ? target.id : 0;
    this.loading = true;
    try {
      await this.acceptPreview(staged);
    } finally {
      this.loading = false;
    }
  }

  private dismissExternalTarget(): void {
    this.externalStaged = null;
    this.externalTarget = null;
  }

  /**
   * 解析结果 → 预览 — 对齐 Android acceptPreview(value)。
   *
   * Android:
   *   - addingCourses 且解析出的课程为空 → 报错 import_content_empty, 不进预览
   *   - addingCourses → 暂存 pendingSelection, 先弹逐组勾选; 用户确认后才进预览
   *   - 非加课模式 → 直接 commitPreview 进预览
   */
  private async acceptPreview(result: ParseResult): Promise<void> {
    if (this.addingToTable() && result.courses.length === 0) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_content_empty'));
      return;
    }
    if (this.addingToTable()) {
      this.pendingSelection = result;
      this.pendingSelectionCourses = result.courses;
      this.showCourseSelection = true;
      return;
    }
    await this.commitPreview(result);
  }

  /**
   * 勾选确认 → 用过滤后的课程重建预览 — 对齐 Android ImportSheet.kt 663-681。
   *
   * Android: filtered = parseResult.courses.filter { importCourseGroupKey(it) in selectedKeys }
   * 勾选为空(全不选) → 提示 import_selection_empty, 不静默打开空预览。
   * 重建后的预览里 courses / 冲突检测 / 统计指标都基于过滤后的课程列表。
   */
  private async onCourseSelectionConfirmed(result: CourseSelectionResult): Promise<void> {
    if (this.loading) return;
    const staged: ParseResult | null = this.pendingSelection;
    if (staged === null) {
      return;
    }
    if (result.courses.length === 0) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_selection_empty'));
      return;
    }
    this.loading = true;
    try {
      await this.commitPreview(this.withCourses(staged, result.courses));
      if (this.preview !== null) {
        this.showCourseSelection = false;
        this.pendingSelection = null;
      }
    } finally {
      this.loading = false;
    }
  }

  /** 勾选界面关闭 → 丢弃暂存, 不进预览(对齐 Android pendingSelection = null) */
  private onCourseSelectionDismissed(): void {
    if (this.externalResult !== null) {
      if (this.onDismiss) this.onDismiss();
      return;
    }
    this.showCourseSelection = false;
    this.pendingSelection = null;
    this.pendingSelectionCourses = [];
  }

  /** 用新课程列表复制解析结果 — 对齐 Android parseResult.copy(courses = filtered) */
  private withCourses(base: ParseResult, courses: CourseEntity[]): ParseResult {
    const copy: ParseResult = {
      tableName: base.tableName,
      startDate: base.startDate,
      courses: courses,
      timeJson: base.timeJson,
      nodesPerDay: base.nodesPerDay,
      droppedLines: base.droppedLines,
      warnings: base.warnings,
      maxWeek: base.maxWeek,
      groupIdsAuthoritative: base.groupIdsAuthoritative,
      periodTable: base.periodTable,
      importSourceJson: base.importSourceJson,
      comboScheduleJson: base.comboScheduleJson,
      jwSchoolSourceJson: base.jwSchoolSourceJson,
      undeclared: base.undeclared
    };
    return copy;
  }

  /**
   * 构建预览 — 对齐 Android buildImportPreview(parseResult, tableId, context) + commitPreview。
   *
   * 口径 (github/main c55bed567):
   *   - targetTableId 来自调用方 @Prop (0 = 新建课表流, 无目标)
   *   - effectiveTimeJson = timeJsonForAppend(目标有效作息, parse.timeJson, requiredNodes)
   *   - conflicts: 每门导入课对已有课 firstOrNull 命中 (Preview.conflicts 语义)
   *   - 多地点提示独立字段, 不并入 warnings
   *   - 确认态播种: startDate 兜底今天, tableName 兜底默认表名,
   *     confirmedTimeJson = mergeMostComplete("", parse.timeJson, requiredNodes),
   *     confirmedBindPeriodTableId 重置 null
   */
  private async commitPreview(result: ParseResult): Promise<void> {
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      const targetTableId: number = this.appendTableId > 0 ? this.appendTableId : this.targetTableId;
      const target = targetTableId > 0 ? await repo.getTable(targetTableId) : null;
      if (targetTableId > 0 && target === null) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.manage_no_table'));
        return;
      }
      const targetTableName: string = target !== null ? target.name : '';
      const bound = targetTableId > 0 ? await repo.effectivePeriodTable(targetTableId) : null;
      const targetTimeJson: string = bound !== null ? bound.timeJson : (target !== null ? target.timeJson : '');
      const targetNodes: number = bound !== null ? bound.nodesPerDay : (target !== null ? target.nodesPerDay : 12);
      const importedNodes: number = result.nodesPerDay ?? 0;
      let courseMaxNode: number = 0;
      for (const c of result.courses) {
        const end: number = c.startNode + c.step - 1;
        if (end > courseMaxNode) { courseMaxNode = end; }
      }
      const requiredNodes: number = Math.max(importedNodes, courseMaxNode);
      const effectiveTimeJson: string = timeJsonForAppend(targetTimeJson, result.timeJson ?? '', requiredNodes, bound !== null);
      let conflicts: CourseConflict[] = [];
      let existingCourses: CourseEntity[] = [];
      if (target !== null) {
        const existing: CourseEntity[] = await repo.getCourses(targetTableId);
        existingCourses = existing;
        conflicts = result.courses.map((incoming: CourseEntity): CourseConflict | null => {
          for (const ex of existing) {
            if (policyConflicts(incoming, ex, effectiveTimeJson)) { return { incoming, existing: ex }; }
          }
          return null;
        }).filter((c: CourseConflict | null): boolean => c !== null) as CourseConflict[];
      }
      const multiLocationWarnings: string[] = this.collectMultiLocationWarnings(result.courses);
      this.diagnosticsExpanded = false;
      this.replaceDecision = null;
      const replaceSource: ReplaceSource = {
        tableName: result.tableName,
        startDate: result.startDate,
        timeJson: result.timeJson,
        nodesPerDay: result.nodesPerDay,
        maxWeek: result.maxWeek,
        courses: result.courses,
        undeclared: result.undeclared
      };
      this.preview = {
        courses: result.courses,
        sourceName: result.tableName,
        timeJson: (result.timeJson ?? '').length > 0 ? (result.timeJson ?? '') : DEFAULT_TIME_JSON,
        startDate: result.startDate,
        targetTableId,
        targetTableName,
        conflicts,
        maxWeek: result.maxWeek ?? 0,
        groupIdsAuthoritative: result.groupIdsAuthoritative === true,
        periodTable: result.periodTable ?? null,
        importSourceJson: result.importSourceJson ?? '',
        comboScheduleJson: result.comboScheduleJson ?? '',
        jwSchoolSourceJson: result.jwSchoolSourceJson ?? '',
        droppedLines: result.droppedLines ?? [],
        warnings: result.warnings ?? [],
        nodesPerDay: result.nodesPerDay ?? 0,
        multiLocationWarnings,
        effectiveTimeJson,
        existingCourses,
        replaceSource
      };
      this.confirmedStartDate = result.startDate || DateUtils.fullDate(new Date());
      this.confirmedTableName = result.tableName || getContext(this).resourceManager.getStringSync($r('app.string.default_table_name'));
      this.confirmedTimeJson = mergeMostComplete('', result.timeJson ?? '', requiredNodes);
      this.confirmedBindPeriodTableId = null;
      this.confirmedSmartConfigJson = '';
      this.confirmRows = parseTimeSlotRows(this.confirmedTimeJson);
      this.confirmSmartConfig = new SmartPeriodConfig();
      this.backupOriginalToggle = true;
      this.appendConflictsToggle = false;
      this.replaceCurrentToggle = false;
      this.periodTableOptions = (await repo.getAllPeriodTables()).map(
        (t: PeriodTableEntity): PeriodTableOption => ({ id: t.id, name: t.name, nodesPerDay: t.nodesPerDay }));
      this.periodTableTimeJsonById = new Map();
      for (const t of await repo.getAllPeriodTables()) {
        this.periodTableTimeJsonById.set(t.id, t.timeJson);
      }
      // 纯作息分支 — 预填全局唯一名 + 查重名单 (对齐 Android LaunchedEffect(currentPreview))
      if (result.courses.length === 0 && result.periodTable !== null) {
        const pt: ParsedPeriodTable = result.periodTable as ParsedPeriodTable;
        const tableNames: string[] = (await repo.getAllTables()).map((l: TimeTableEntity): string => l.name);
        const periodNames: string[] = (await repo.getAllPeriodTables()).map((t: PeriodTableEntity): string => t.name);
        this.dialogTableNames = tableNames;
        this.dialogPeriodNames = periodNames;
        this.purePeriodName = suggestUniqueName(pt.name, tableNames, periodNames);
      } else {
        this.dialogTableNames = [];
        this.dialogPeriodNames = [];
      }
    } catch (e) {
      console.error('ImportSheet: commitPreview failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed').id, e instanceof Error ? e.message : String(e));
      this.preview = null;
    }
  }

  /**
   * 同 groupId 多地点提示 — 对齐 Android buildImportPreview 的 multiLocWarnings。
   * 导入后同一门课的不同地点会作为独立节次展示。
   */
  private collectMultiLocationWarnings(courses: CourseEntity[]): string[] {
    const warnings: string[] = [];
    const byGroup: Map<string, CourseEntity[]> = new Map<string, CourseEntity[]>();
    for (const c of courses) {
      if (c.groupId.trim().length === 0) continue;
      const list: CourseEntity[] | undefined = byGroup.get(c.groupId);
      if (list === undefined) {
        byGroup.set(c.groupId, [c]);
      } else {
        list.push(c);
      }
    }
    for (const entry of Array.from(byGroup.entries())) {
      const list: CourseEntity[] = entry[1];
      const rooms: string[] = [];
      for (const c of list) {
        const room: string = c.room.trim();
        if (room.length > 0 && rooms.indexOf(room) < 0) rooms.push(room);
      }
      if (rooms.length >= 2) {
        warnings.push(getContext(this).resourceManager.getStringSync($r('app.string.import_multi_location_warning_detail').id, list[0].courseName, rooms.length));
      }
    }
    return warnings;
  }

  async importFile(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      const options = new picker.DocumentSelectOptions();
      options.fileSuffixFilters = ['.json', '.ics', '.csv', '.txt', '.html', '.htm', '.xml'];
      options.maxSelectNumber = 1;
      const uris: string[] = await new picker.DocumentViewPicker(getContext(this)).select(options);
      if (uris.length === 0) return;
      const text: string = decodeImportText(readBytesFromUri(uris[0], MAX_IMPORT_FILE_BYTES));
      if (text.length === 0) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.read_failed').id,
          getContext(this).resourceManager.getStringSync($r('app.string.cannot_read_file')));
        return;
      }
      this.inputText = text;
      this.textExpanded = true;
      await this.buildPreview(text);
    } catch (e) {
      console.error('ImportSheet: importFile failed', e);
      const tooLarge: boolean = e instanceof Error && e.message === FILE_TOO_LARGE_MESSAGE;
      const badEncoding: boolean = e instanceof Error && e.message === FILE_ENCODING_MESSAGE;
      this.errorMsg = tooLarge ? this.str('wc_ext_import_too_large')
        : badEncoding ? this.str('wc_ext_import_encoding')
        : getContext(this).resourceManager.getStringSync($r('app.string.read_failed').id, this.str('cannot_read_file'));
    } finally { this.loading = false; }
  }

  /**
   * 纯作息导入 — 对齐 Android applyPurePeriodImport (main: 无 combo, 命名二查 suggestUniqueName)。
   */
  /** 纯作息命名查重 — candidate 非空且与课程表∪作息表重名 (Android isTableNameTaken(candidate, tableNames, periodNames)) */
  private pureNameTaken(): boolean {
    const candidate = this.purePeriodName.trim();
    if (candidate.length === 0) { return false; }
    return isTableNameTaken(candidate, this.dialogTableNames, this.dialogPeriodNames);
  }

  /** 确认框日期错误态 — confirmError 非空且(空值或格式不合 regex), 对齐 Android DatePickerField isError */
  /** Android JwSourceSuggestions.adapterName — adapter.name, blank 回退 adapterId。 */
  private sourceAdapterName(metadata: Record<string, Object>): string {
    const adapterValue: Object | undefined = metadata['adapter'];
    if (adapterValue === undefined || adapterValue === null || typeof adapterValue !== 'object' ||
      Array.isArray(adapterValue)) {
      return '';
    }
    const adapter = adapterValue as Record<string, Object>;
    const name: Object | undefined = adapter['name'];
    if (typeof name === 'string' && name.trim().length > 0) {
      return name;
    }
    const adapterId: Object | undefined = adapter['adapterId'];
    return typeof adapterId === 'string' ? adapterId : '';
  }

  /** Android config.has(key) 等价的整数存在性判定。 */
  private sourceConfigHas(metadata: Record<string, Object>, key: string): boolean {
    const config = this.sourceConfig(metadata);
    return config !== null && config[key] !== undefined;
  }

  private sourceConfigNumber(metadata: Record<string, Object>, key: string): number {
    const config = this.sourceConfig(metadata);
    const value = config === null ? undefined : config[key];
    return typeof value === 'number' ? value : 0;
  }

  private sourceConfig(metadata: Record<string, Object>): Record<string, Object> | null {
    const value: Object | undefined = metadata['config'];
    if (value === undefined || value === null || typeof value !== 'object' || Array.isArray(value)) {
      return null;
    }
    return value as Record<string, Object>;
  }

  private sourceMetadata(): Record<string, Object> | null {
    const source = this.preview === null ? '' : this.preview.importSourceJson;
    return source.length === 0 ? null : JwSgSourceMetadata.read(source);
  }

  private dateIsError(): boolean {
    if (this.confirmError === '') { return false; }
    const v = this.confirmedStartDate.trim();
    if (v.length === 0) { return true; }
    const pattern: RegExp = new RegExp('^\\d{4}-\\d{2}-\\d{2}$');
    return !pattern.test(v);
  }

  private async applyPurePeriodImport(): Promise<void> {
    const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
    UndoManager.beginBatch();
    try {
      const pt: ParsedPeriodTable = this.preview!.periodTable as ParsedPeriodTable;
      const courseNames: string[] = (await repo.getAllTables()).map((l: TimeTableEntity): string => l.name);
      const periodNames: string[] = (await repo.getAllPeriodTables()).map((t: PeriodTableEntity): string => t.name);
      const name: string = suggestUniqueName(this.purePeriodName.trim(), courseNames, periodNames);
      await repo.insertPeriodTable(new PeriodTableEntity({
        name: name,
        nodesPerDay: Math.max(pt.nodesPerDay, 1),
        timeJson: pt.timeJson
      }));
      this.preview = null;
      this.importJustApplied = true;
      if (this.onImported) this.onImported();
      this.showToast($r('app.string.import_success'));
    } finally {
      UndoManager.endBatch();
    }
  }


  /**
   * 追加进目标课表 — 对齐 Android applyCourseImport (main 现行: ImportDecision 两开关单流)。
   * UI 层先算 selectIncoming + 缺行闸 (提前拦, 不动库), 仓层 appendImportedCourses 权威重算。
   */
  private async applyCourseImport(p: ImportPreview, decision: ImportDecision): Promise<void> {
    const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
    const target = await repo.getTable(p.targetTableId);
    if (target === null) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.manage_no_table'));
      return;
    }
    const bound = await repo.effectivePeriodTable(p.targetTableId);
    const effectiveTimeJson = bound !== null ? bound.timeJson : target.timeJson;
    let courseMaxEnd: number = 0;
    for (const c of p.courses) {
      const end: number = c.startNode + c.step - 1;
      if (end > courseMaxEnd) { courseMaxEnd = end; }
    }
    const timeJson = timeJsonForAppend(effectiveTimeJson, p.timeJson, Math.max(p.nodesPerDay, courseMaxEnd), bound !== null);
    const freshExisting: CourseEntity[] = await repo.getCourses(p.targetTableId);
    const accepted = selectIncoming(p.courses, freshExisting, decision.appendConflicts, timeJson);
    const missingNode = firstMissingCourseNode(accepted, parseTimeSlotRows(timeJson));
    if (missingNode !== null) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required').id, missingNode);
      return;
    }
    const added: number = await repo.appendImportedCourses(
      p.targetTableId, p.courses, p.timeJson, p.nodesPerDay,
      decision.backupOriginal, decision.appendConflicts, p.groupIdsAuthoritative,
      getContext(this).resourceManager.getStringByNameSync('import_backup_name', target.name));
    if (added === 0) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_all_conflict'));
      return;
    }
    this.preview = null;
    this.importJustApplied = true;
    if (this.onImported) this.onImported();
    this.showToast($r('app.string.import_success'));
  }

  /**
   * 从现有课表加课 — 对齐 Android showExistingTables 对话框的源表解析链。
   * 源表 hydrated + 全部课程 → ParseResult(groupIdsAuthoritative=true) → acceptPreview。
   */
  private async importFromExisting(sourceId: number): Promise<void> {
    this.loading = true;
    try {
      const rm = getContext(this).resourceManager;
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      const table = await repo.getTable(sourceId);
      if (table === null) {
        this.errorMsg = rm.getStringSync($r('app.string.manage_no_table'));
        return;
      }
      const effective = await repo.effectivePeriodTable(sourceId);
      const courses: CourseEntity[] = await repo.getCourses(sourceId);
      if (courses.length === 0) {
        this.errorMsg = rm.getStringSync($r('app.string.import_content_empty'));
        return;
      }
      const result: ParseResult = {
        tableName: table.name,
        startDate: table.startDate,
        courses: courses,
        timeJson: effective !== null ? effective.timeJson : table.timeJson,
        nodesPerDay: effective !== null ? effective.nodesPerDay : table.nodesPerDay,
        droppedLines: [],
        warnings: [],
        maxWeek: table.maxWeek,
        groupIdsAuthoritative: true,
        periodTable: null,
        importSourceJson: '',
        comboScheduleJson: '',
        jwSchoolSourceJson: ''
      };
      this.showExistingTables = false;
      await this.acceptPreview(result);
    } catch (e) {
      console.error('ImportSheet: importFromExisting failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed').id, e instanceof Error ? e.message : String(e));
    } finally {
      this.loading = false;
    }
  }

  /** 从现有课表加课 — 打开源表选择框; 源 = tables.filter(id != targetTableId) */
  private async openExistingTables(): Promise<void> {
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      const tables: TimeTableEntity[] = await repo.getAllTables();
      this.existingSources = tables.filter((t: TimeTableEntity): boolean => t.id !== this.targetTableId);
      this.onlyCurrentTable = tables.length > 0 && this.existingSources.length === 0;
      this.showExistingTables = true;
    } catch (e) {
      console.error('ImportSheet: openExistingTables failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.read_failed').id, e instanceof Error ? e.message : String(e));
    }
  }

  /** toast 帮手 — promptAction.showToast (仓内既有先例) */
  private str(key: string): string {
    return getContext(this).resourceManager.getStringByNameSync(key);
  }

  private showToast(res: Resource): void {
    try {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync(res) });
    } catch (e) {
      console.error('ImportSheet: toast failed', e);
    }
  }

  /** 重叠提示的星期; 确认框跟随绑定表或手动节次, 预览框跟随追加冲突开关 */
  private overlapDays(confirming: boolean): number[] {
    const p = this.preview;
    if (p === null) { return []; }
    if (!confirming) { return newlyOverlappedDays(p, this.appendConflictsToggle,
      p.targetTableId !== 0 && !this.replaceCurrentToggle); }
    const bound: string | undefined = this.confirmedBindPeriodTableId === null
      ? undefined : this.periodTableTimeJsonById.get(this.confirmedBindPeriodTableId);
    return daysWithHiddenLayers(p.courses, bound ?? this.confirmedTimeJson);
  }

  private overlapBody(confirming: boolean): string {
    const days: string = this.overlapDays(confirming)
      .map((day: number): string => this.localDay(day)).join(this.str('course_detail_name_separator'));
    return getContext(this).resourceManager.getStringSync($r('app.string.import_overlap_body').id, days);
  }

  /** 按目标课表预填核对框, 这一步不写入任何内容 — 对齐 Android startReplace */
  private async startReplace(p: ImportPreview, decision: ImportDecision): Promise<void> {
    const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
    const table: TimeTableEntity | null = await repo.getTable(p.targetTableId);
    if (table === null) {
      this.errorMsg = this.str('manage_no_table');
      return;
    }
    const prefill: ReplacePrefill =
      replacePrefill(p.replaceSource, table, await repo.effectivePeriodTable(table.id));
    this.confirmedTableName = prefill.tableName;
    this.confirmedStartDate = prefill.startDate;
    this.confirmedTimeJson = prefill.timeJson;
    this.confirmedBindPeriodTableId = prefill.bindPeriodTableId;
    this.confirmedSmartConfigJson = '';
    this.confirmRows = parseTimeSlotRows(prefill.timeJson);
    this.confirmSmartConfig = new SmartPeriodConfig();
    this.confirmError = '';
    this.replaceDecision = decision;
  }

  /** 预览确认 — 对齐 Android ImportPreviewDialog.onApply: applyCourseImport(decision) */
  private async onPreviewConfirm(): Promise<void> {
    if (this.loading) { return; }
    if (this.diagnosticsExporting) { return; }
    const p = this.preview;
    if (p === null) { return; }
    this.loading = true;
    try {
      const decision: ImportDecision = {
        backupOriginal: this.backupOriginalToggle, appendConflicts: this.appendConflictsToggle
      };
      if (this.replaceCurrentToggle && this.externalResult === null) {
        await this.startReplace(p, decision);
      } else {
        await this.applyCourseImport(p, decision);
      }
    } catch (e) {
      console.error('ImportSheet: applyCourseImport failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed').id, e instanceof Error ? e.message : String(e));
    } finally { this.loading = false; }
  }



  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        if (this.showMethods) {
          Scroll() {
            this.SheetBody();
          }
          .align(Alignment.TopStart)
          .width('100%').height('100%')
          .scrollBar(BarState.Off)
          .backgroundColor(colors(this.isDark).background);
        }

        // 弹窗选择器 — 对齐 Android preview?.let 选择器: 纯作息命名框 / 新建流确认框 / 加课流预览框
        if (this.preview) {
          if (this.preview!.courses.length === 0 && this.preview!.periodTable !== null) {
            this.PurePeriodDialog();
          } else if (this.replaceDecision !== null || (!this.addingCourses && this.preview!.targetTableId === 0)) {
            this.ConfirmDialog();
          } else {
            this.PreviewDialog();
          }
        }
        if (this.externalTarget !== null) { this.ExternalImportTargetDialog(); }
        // 从现有课表加课对话框 — 对齐 Android showExistingTables
        if (this.showExistingTables) { this.ExistingTablesDialog(); }
        // 格式详情弹窗 — 对齐 Android detailFormat 非空时挂载 FormatDetailDialog
        if (this.detailFormat !== null) { this.FormatDetailDialog(); }
        // 逐组勾选弹窗 — 对齐 Android ImportSheet.kt 663-681 的 pendingSelection 分支
        if (this.showCourseSelection) {
          CourseSelectionSheet({
            visible: true,
            courses: this.pendingSelectionCourses,
            isDark: this.isDark,
            onConfirm: (result: CourseSelectionResult) => { this.onCourseSelectionConfirmed(result); },
            onDismiss: () => { this.onCourseSelectionDismissed(); }
          });
        }
        // 顶层错误弹窗 — kt:286-307 errorMsg != null → AlertDialog(jw_error_dialog_title + 单确定键)
        // 后声明者在上层: 勾选界面里的错误也要看得见, 所以放在最后
        if (this.errorMsg !== '') { this.ErrorDialog(); }
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background)
    .onAreaChange((_oldArea: Area, newArea: Area): void => { this.hostHeight = Number(newArea.height); });
  }

  // ════════════════ 顶层错误弹窗 (kt:286-307) ════════════════
  @Builder
  ErrorDialog() {
    Column() {
      if (this.glass()) {
        // glass 壳 — kt:287 GlassAlertDialog: 标题默认 17/21 SemiBold, 正文 14/20 max320 滚动;
        // confirm 槽 = TextButton(jw_err_dismiss) → NativeGlassAlertActionButton 单键 inset16
        Column() {
          Column() {
            Text($r('app.string.jw_error_dialog_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              Text(this.errorMsg)
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%')
            }
            .width('100%')
            .constraintSize({ maxHeight: this.scrollMax(320, 200) })
            .scrollBar(BarState.Auto)
            .align(Alignment.TopStart);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          ImportGlassAction({
            label: this.str('jw_err_dismiss'),
            actionColor: colors(this.isDark).primary,
            onTap: (): void => { this.errorMsg = ''; }
          })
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
          Text($r('app.string.jw_error_dialog_title'))
            .fontSize(dialogTitleFontSize(false)).lineHeight(dialogTitleLineHeight(false)).fontWeight(dialogTitleWeight(false))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ left: 24, right: 24, top: 24, bottom: 16 });
          Scroll() {
            Text(this.errorMsg)
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .lineHeight(SleepyTypography.bodyMedium.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: this.scrollMax(320, 200) })
          .scrollBar(BarState.Auto)
          .align(Alignment.TopStart)
          .padding({ left: 24, right: 24 });
          // M3 TextButton 单确定键 (kt:299-306): min40 胶囊 h24v8, 14 Medium primary, 尾对齐
          Row() {
            Button() {
              Text(this.str('jw_err_dismiss'))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).primary)
            }
            .constraintSize({ minHeight: 40 })
            .borderRadius(20)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .backgroundColor(Color.Transparent)
            .onClick((): void => { this.errorMsg = ''; });
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
          .padding({ left: 24, right: 24, top: 16, bottom: 24 });
        }
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(28)
        .width(dialogShellWidth(false))
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .onClick(() => { this.errorMsg = ''; });
  }

  // ════════════════ Sheet 主体 ════════════════
  @Builder
  SheetBody() {
    Column() {
      if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
        // ── Glasmio 方法组 ImportMethodsGrouped (kt:830-960) ──
        Column({ space: SettingsLayout.cardGap }) {
          // 设置行的入参只在创建时读一次, 可用状态变化后要重建才会生效
          ForEach([this.canImport()], (_ready: boolean) => {
          SettingsGroupedList() {
            if (this.addingCourses) {
              this.GlassMethodRow($r('app.media.ic_content_copy'), $r('app.string.add_course_from_existing'),
                '', false, (): void => { this.openExistingTables(); });
            }
            this.GlassMethodRow($r('app.media.ic_qr_code_2'), $r('app.string.import_jw'),
              '', this.addingCourses, (): void => { if (this.onJwImport) this.onJwImport(); });
            // 粘贴行: trailing = GlasmioPlainDisclosureButton(48盒 chevron20), showDisclosure=false (kt:876-894)
            SettingsListRow({
              title: $r('app.string.import_paste'),
              showTopSeparator: true,
              onActivated: (): void => { this.textExpanded = !this.textExpanded; },
              hasOnClick: true,
              isInteractive: this.canImport(),
              showDisclosure: 0,
              trailing: (): void => { this.PasteGlassDisclosure(); },
              hasTrailing: true,
              leading: (): void => { this.ImportMethodLeading($r('app.media.ic_description')); },
              hasLeading: true
            });
            if (this.textExpanded) {
              // kt:896-925 SettingsGroupedContent(h20 v16) { TextField160 + Spacer12 + 解析按钮 }
              SettingsGroupedContent({ horizontalInset: SettingsLayout.cardInset, verticalInset: 16 }) {
                TextArea({ text: this.inputText, placeholder: $r('app.string.import_paste_hint') })
                  .fontColor(colors(this.isDark).onSurface)
                  .placeholderColor(colors(this.isDark).onSurfaceVariant)
                  .height(160).fontSize(16)
                  .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                  .borderRadius(SleepyShapes.medium)
                  .enabled(!this.loading)
                  .onChange((v: string) => { this.inputText = v; });
                // 解析按钮 — kt:907-921 SleepyGlassActionButton: glass 分支无固定 48 高
                // (glasmioChromeEnabled → GlasmioProminentActionButton Large=min50,
                //  GlasmioChromeBridge.kt:404-455 + GlasmioButtonDefaults.LargeHeight=50 字节码),
                // 文字 LocalTextStyle 16 Normal; classic = height48 + labelLarge14 Medium。
                if (this.glass()) {
                  Button(this.loading ? $r('app.string.import_parsing') : $r('app.string.import_preview'))
                    .width('100%')
                    .constraintSize({ minHeight: 50 })
                    .borderRadius(25)
                    .fontSize(16).fontWeight(FontWeight.Normal)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .enabled(this.canImport() && this.inputText.trim().length > 0)
                    .backgroundColor(colors(this.isDark).primary)
                    .fontColor(colors(this.isDark).onPrimary)
                    .onClick((): void => { this.buildPreview(this.inputText); });
                } else {
                  Button(this.loading ? $r('app.string.import_parsing') : $r('app.string.import_preview'))
                    .width('100%').height(48).borderRadius(16)
                    .fontSize(14).fontWeight(FontWeight.Medium)
                    .enabled(this.canImport() && this.inputText.trim().length > 0)
                    .backgroundColor(colors(this.isDark).primary)
                    .fontColor(colors(this.isDark).onPrimary)
                    .onClick((): void => { this.buildPreview(this.inputText); });
                }
              }
            }
            this.GlassMethodRow($r('app.media.ic_auto_awesome'), $r('app.string.import_ai_title'),
              $r('app.string.import_ai_subtitle'), true, (): void => { this.onAiRowTap(); });
            this.GlassMethodRow($r('app.media.ic_add'), this.addingCourses ? $r('app.string.add_course_manual') : $r('app.string.manage_create_blank_table'),
              '', true, (): void => { if (this.onCreateNewTable) this.onCreateNewTable(); });
            this.GlassMethodRow($r('app.media.ic_file_upload'), $r('app.string.import_file'),
              '', true, (): void => { this.importFile(); });
          }
          }, (ready: boolean): string => `methods-${ready}`)
          if (this.addingCourses && !this.hasTargetTable) {
            // kt:948-955 — h16 + descriptionStyle + onSurfaceVariant (父列 space cardGap 已供上间距)
            Text($r('app.string.manage_no_table_hint'))
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
              .width('100%').padding({ left: 16, right: 16 });
          }
        }
        .width('100%')
      } else {
        // ── Material 方法列 (kt:389-521): classic 无卡壳裸列 ──
        Column() {
          if (this.addingCourses) {
            this.ImportMethodRow($r('app.media.ic_content_copy'), $r('app.string.add_course_from_existing'),
              '', (): void => { this.openExistingTables(); });
            if (!this.hasTargetTable) {
              Text($r('app.string.manage_no_table_hint'))
                .fontColor(colors(this.isDark).onSurfaceVariant);
            }
          }
          this.ImportMethodRow($r('app.media.ic_qr_code_2'), $r('app.string.import_jw'),
            '', (): void => { if (this.onJwImport) this.onJwImport(); });
          // 粘贴行 = AccordionHeader(contentPadding h4 v8) { ImportMethodIcon + label } (kt:1011-1030)
          ForEach([`${this.textExpanded}-${this.canImport()}`], (_state: string) => {
          AccordionHeaderRow({
            expanded: this.textExpanded,
            onToggle: (): void => { this.textExpanded = !this.textExpanded; },
            isInteractive: this.canImport(),
            horizontalPadding: 4,
            verticalPadding: 8,
            content: (): void => { this.PasteHeaderLabel(); }
          })
          }, (state: string): string => `paste-${state}`)
          // AccordionContent — kt:436-473 padding(start56, top4, bottom8, end4) spacedBy8
          if (this.textExpanded) {
            Column({ space: 8 }) {
              TextArea({ text: this.inputText, placeholder: $r('app.string.import_paste_hint') })
                .fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .height(160).fontSize(16)
                .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                .borderRadius(SleepyShapes.medium)
                .enabled(!this.loading)
                .onChange((v: string) => { this.inputText = v; });
              Button(this.loading ? $r('app.string.import_parsing') : $r('app.string.import_preview'))
                .width('100%').height(48).borderRadius(16)
                .fontSize(14).fontWeight(FontWeight.Medium)
                .enabled(this.canImport() && this.inputText.trim().length > 0)
                .backgroundColor(colors(this.isDark).primary)
                .fontColor(colors(this.isDark).onPrimary)
                .onClick((): void => { this.buildPreview(this.inputText); });
            }
            .width('100%')
            .padding({ left: 56, top: 4, bottom: 8, right: 4 })
          }
          this.ImportMethodRow($r('app.media.ic_auto_awesome'), $r('app.string.import_ai_title'),
            $r('app.string.import_ai_subtitle'), (): void => { this.onAiRowTap(); });
          this.ImportMethodRow($r('app.media.ic_add'), this.addingCourses ? $r('app.string.add_course_manual') : $r('app.string.manage_create_blank_table'),
            '', (): void => { if (this.onCreateNewTable) this.onCreateNewTable(); });
          this.ImportMethodRow($r('app.media.ic_file_upload'), $r('app.string.import_file'),
            '', (): void => { this.importFile(); });
        }
        .width('100%')
      }

        // kt:525 Spacer(20) — 两分支共用
        Column().height(20)

        // ── 支持格式组 SupportedFormatsGrouped, 两种风格共用: 标题在组外 ──
        Column() {
          SettingsSectionTitle({ title: $r('app.string.import_supported_formats') });
          SettingsGroupedList() {
            this.FormatRow($r('app.string.format_plain'), $r('app.string.format_plain_desc'), ImportFormat.PLAIN, false);
            this.FormatRow($r('app.string.format_wakeup_share'), $r('app.string.format_wakeup_desc'), ImportFormat.WAKEUP_SHARE, true);
            this.FormatRow($r('app.string.format_wakeup_json'), $r('app.string.format_json_desc'), ImportFormat.WAKEUP_JSON, true);
            this.FormatRow($r('app.string.format_ics'), $r('app.string.format_ics_desc'), ImportFormat.ICS, true);
            this.FormatRow($r('app.string.format_csv'), $r('app.string.format_csv_desc'), ImportFormat.CSV, true);
            this.FormatRow($r('app.string.format_html'), $r('app.string.format_html_desc'), ImportFormat.HTML, true);
          }
        }
        .width('100%')
    }.width('100%').padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: 8, bottom: 24 });
  }

  /** Glasmio 方法行 — kt ImportMethodsGrouped: SettingsListRow(leading Icon24 primary, sep 按序, enabled) */
  @Builder
  GlassMethodRow(icon: Resource, label: ResourceStr, subtitle: ResourceStr,
    showTopSeparator: boolean, onClick: () => void) {
    SettingsListRow({
      title: label,
      subtitle: subtitle,
      showTopSeparator: showTopSeparator,
      onActivated: onClick,
      hasOnClick: true,
      isInteractive: this.canImport(),
      leading: (): void => { this.ImportMethodLeading(icon); },
      hasLeading: true
    });
  }

  /** 粘贴行行尾 — GlasmioPlainDisclosureButton, contentDescription collapse/expand, tint onSurfaceVariant */
  @Builder
  PasteGlassDisclosure() {
    ForEach([this.textExpanded], (_expanded: boolean) => {
    GlasmioPlainDisclosureButton({
      expanded: this.textExpanded,
      contentDesc: this.textExpanded ? $r('app.string.collapse') : $r('app.string.expand'),
      isInteractive: this.canImport(),
      onToggle: (): void => { this.textExpanded = !this.textExpanded; }
    })
    }, (expanded: boolean): string => `disclosure-${expanded}`)
  }

  /**
   * Material 方法行 — kt:1032-1063: Row clip medium12 clickable padding v14 h4,
   * ImportMethodIcon(40盒 primaryContainer medium12 + Icon20 onPrimaryContainer) +
   * label bodyLarge Medium(16) start14 + subtitle bodySmall。classic 分支无行尾箭头。
   */
  @Builder
  ImportMethodRow(icon: Resource, label: ResourceStr, subtitle: ResourceStr, onClick: () => void) {
    Row() {
      Row() {
        Image(icon).width(20).height(20).fillColor(colors(this.isDark).onPrimaryContainer);
      }
      .width(40).height(40)
      .justifyContent(FlexAlign.Center)
      .borderRadius(SleepyShapes.medium)
      .backgroundColor(colors(this.isDark).primaryContainer)
      Column() {
        Text(label)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface)
        if (subtitle !== '') {
          Text(subtitle)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .lineHeight(SleepyTypography.bodySmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
        }
      }
      .layoutWeight(1)
      .padding({ left: SettingsLayout.controlGap })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 14, bottom: 14 })
    .borderRadius(SleepyShapes.medium)
    .alignItems(VerticalAlign.Center)
    .opacity(this.canImport() ? 1 : 0.38)
    .onClick(() => {
      if (!this.canImport()) { return; }
      onClick();
    })
  }

  /** 粘贴行 AccordionHeader 内容 — ImportMethodIcon + label bodyLarge Medium start14 (kt:1021-1029) */
  @Builder
  PasteHeaderLabel() {
    Row() {
      Row() {
        Image($r('app.media.ic_description')).width(20).height(20)
          .fillColor(colors(this.isDark).onPrimaryContainer);
      }
      .width(40).height(40)
      .justifyContent(FlexAlign.Center)
      .borderRadius(SleepyShapes.medium)
      .backgroundColor(colors(this.isDark).primaryContainer)
      Text($r('app.string.import_paste'))
        .fontSize(SettingsLayout.itemStyle.fontSize)
        .lineHeight(SettingsLayout.itemStyle.lineHeight)
        .fontWeight(SettingsLayout.itemStyle.fontWeight)
        .fontColor(colors(this.isDark).onSurface)
        .padding({ left: SettingsLayout.controlGap })
    }
    .alignItems(VerticalAlign.Center)
  }

  /** 格式行 — kt SupportedFormatsGrouped: 整行打开详情, 行尾 info 图标只作提示 */
  @Builder
  FormatRow(name: ResourceStr, desc: ResourceStr, format: ImportFormat, showTopSeparator: boolean) {
    SettingsListRow({
      title: name,
      subtitle: desc,
      showTopSeparator: showTopSeparator,
      showDisclosure: 0,
      onActivated: (): void => { this.detailFormat = format; },
      hasOnClick: true,
      trailing: (): void => { this.FormatInfoIcon(); },
      hasTrailing: true
    });
  }

  @Builder
  FormatInfoIcon() {
    Image($r('app.media.ic_info'))
      .width(20).height(20)
      .fillColor(colors(this.isDark).onSurfaceVariant)
      .accessibilityText($r('app.string.format_detail_content_desc'));
  }

  @Builder
  ImportMethodLeading(icon: Resource) {
    Image(icon).width(24).height(24).fillColor(colors(this.isDark).primary);
  }

  // ──────────── 格式详情弹窗 — 对齐 Android FormatDetailDialog (L721-890) ────────────

  /** 格式名资源 — 6 格式逐一映射(Android titleRes when 分支) */
  private formatNameRes(f: ImportFormat | null): Resource {
    if (f === ImportFormat.WAKEUP_SHARE) { return $r('app.string.format_wakeup_share'); }
    if (f === ImportFormat.WAKEUP_JSON) { return $r('app.string.format_wakeup_json'); }
    if (f === ImportFormat.ICS) { return $r('app.string.format_ics'); }
    if (f === ImportFormat.CSV) { return $r('app.string.format_csv'); }
    if (f === ImportFormat.HTML) { return $r('app.string.format_html'); }
    return $r('app.string.format_plain');
  }

  /** "什么时候用"资源 — Android whenRes when 分支 */
  private formatWhenRes(f: ImportFormat | null): Resource {
    if (f === ImportFormat.WAKEUP_SHARE) { return $r('app.string.format_wakeup_share_when'); }
    if (f === ImportFormat.WAKEUP_JSON) { return $r('app.string.format_wakeup_json_when'); }
    if (f === ImportFormat.ICS) { return $r('app.string.format_ics_when'); }
    if (f === ImportFormat.CSV) { return $r('app.string.format_csv_when'); }
    if (f === ImportFormat.HTML) { return $r('app.string.format_html_when'); }
    return $r('app.string.format_plain_when');
  }

  /** "识别要求"数组资源 id — Android specRes when 分支 */
  private formatSpecId(f: ImportFormat | null): number {
    if (f === ImportFormat.WAKEUP_SHARE) { return $r('app.strarray.format_wakeup_share_spec').id; }
    if (f === ImportFormat.WAKEUP_JSON) { return $r('app.strarray.format_wakeup_json_spec').id; }
    if (f === ImportFormat.ICS) { return $r('app.strarray.format_ics_spec').id; }
    if (f === ImportFormat.CSV) { return $r('app.strarray.format_csv_spec').id; }
    if (f === ImportFormat.HTML) { return $r('app.strarray.format_html_spec').id; }
    return $r('app.strarray.format_plain_spec').id;
  }

  /** "识别要求"条目 — strarray 资源读出为字符串数组 */
  private formatSpecItems(f: ImportFormat | null): string[] {
    return getContext(this).resourceManager.getStringArrayValueSync(this.formatSpecId(f));
  }

  /** 示例文本资源 — Android exampleRes when 分支 */
  private formatExampleRes(f: ImportFormat | null): Resource {
    if (f === ImportFormat.WAKEUP_SHARE) { return $r('app.string.format_wakeup_share_example'); }
    if (f === ImportFormat.WAKEUP_JSON) { return $r('app.string.format_wakeup_json_example'); }
    if (f === ImportFormat.ICS) { return $r('app.string.format_ics_example'); }
    if (f === ImportFormat.CSV) { return $r('app.string.format_csv_example'); }
    if (f === ImportFormat.HTML) { return $r('app.string.format_html_example'); }
    return $r('app.string.format_plain_example');
  }

  /** 复制 AI Prompt — 资源文字原样写入剪贴板 */
  private async copyAiPrompt(): Promise<void> {
    const text: string = getContext(this).resourceManager.getStringSync($r('app.string.ai_prompt_text'));
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    await pasteboard.getSystemPasteboard().setData(data);
  }

  /** AI 行点击 — 复制提示词 + toast import_ai_copied (对齐 Android AI 转换课表行) */
  private async onAiRowTap(): Promise<void> {
    try {
      await this.copyAiPrompt();
      this.showToast($r('app.string.import_ai_copied'));
    } catch (e) {
      console.error('ImportSheet: copyAiPrompt failed', e);
      this.showToast($r('app.string.cmp_copy_failed'));
    }
  }

  @Builder
  FormatDetailDialog() {
    Column() {
      if (this.glass()) {
        // glass 壳 — kt:1234-1356 FormatDetailDialog AlertDialog(GlassAlertDialog):
        // 标题 caller titleLarge22 覆盖保留, 壳几何换 NativeGlassAlertContent (320/34/h30v22-4);
        // confirm 槽 = GlassTextButton(format_help_close) → NativeGlassAlertActionButton,
        // 单键槽 inset16 (NativeGlassAlertActionGroup kt:264-325)。
        Column() {
          Column() {
            if (this.detailFormat !== null) {
              Text(this.formatNameRes(this.detailFormat))
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .lineHeight(SleepyTypography.titleLarge.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .margin({ bottom: dialogTitleGap(true) });
            }
            Scroll() {
              Column({ space: 12 }) {
                this.FormatDetailContent();
              }
              .width('100%').alignItems(HorizontalAlign.Start)
            }
            .width('100%').constraintSize({ maxHeight: this.scrollMax(440, 200) }).scrollBar(BarState.Auto)
            .align(Alignment.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          ImportGlassAction({
            label: getContext(this).resourceManager.getStringSync($r('app.string.format_help_close')),
            actionColor: colors(this.isDark).primary,
            onTap: (): void => { this.detailFormat = null; }
          })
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
        // 标题 — 格式名
        if (this.detailFormat !== null) {
          Text(this.formatNameRes(this.detailFormat)).fontSize(22).width('100%')
            .fontColor(colors(this.isDark).onSurface)
            .padding({ left: 24, right: 24, top: 24, bottom: 16 });
        }
        Scroll() {
          Column({ space: 12 }) {
            this.FormatDetailContent();
          }
          .width('100%').alignItems(HorizontalAlign.Start).padding({ left: 24, right: 24 })
        }
        .width('100%').constraintSize({ maxHeight: this.scrollMax(440, 200) }).scrollBar(BarState.Auto)
        .align(Alignment.Start);
        // 关闭按钮 — Android confirmButton = TextButton(format_help_close), primary 文字无底
        Button($r('app.string.format_help_close'))
          .fontSize(14).fontWeight(FontWeight.Medium)
          .constraintSize({ minHeight: 40 })
          .padding({ left: 12, right: 12 })
          .margin(16)
          .alignSelf(ItemAlign.End)
          .backgroundColor(Color.Transparent)
          .fontColor(colors(this.isDark).primary)
          .onClick(() => { this.detailFormat = null; });
      }.alignItems(HorizontalAlign.Start).backgroundColor(colors(this.isDark).surfaceContainerHigh).borderRadius(28).width(dialogShellWideWidth()).constraintSize({ maxWidth: dialogShellMaxWidth(false) })
       .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.detailFormat = null; });
  }

  /** 格式详情 text 内容 — kt:1239-1345 滚动列 (两分支共用) */
  @Builder
  FormatDetailContent() {
            // 什么时候用 — bodyMedium14
            if (this.detailFormat !== null) {
              Text(this.formatWhenRes(this.detailFormat)).fontSize(14)
                .fontColor(colors(this.isDark).onSurfaceVariant);
            }
            // 识别要求 — titleSmall14 SemiBold
            Text($r('app.string.format_help_spec')).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface);
            if (this.detailFormat !== null) {
              ForEach(this.formatSpecItems(this.detailFormat), (item: string, idx: number) => {
                Row() {
                  Text('•').fontSize(12).fontColor(colors(this.isDark).primary).margin({ right: 8 });
                  Text(item).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).layoutWeight(1);
                }.alignItems(VerticalAlign.Top).width('100%').padding({ top: 2 });
              }, (item: string, idx: number) => `spec-${idx}-${item}`)
            }
            // 示例 — titleSmall14 SemiBold + monospace 块 medium12 surfaceContainer padding12
            Text($r('app.string.format_help_example')).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface);
            if (this.detailFormat !== null) {
              Text(this.formatExampleRes(this.detailFormat)).fontSize(12)
                .fontFamily('monospace')
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .padding(12).borderRadius(12)
                .backgroundColor(colors(this.isDark).surfaceContainer);
            }
            // 纯文本独有: AI 转换课表 Prompt (可复制) — 对齐 Android PLAIN 分支
            if (this.detailFormat !== null && this.detailFormat === ImportFormat.PLAIN) {
              Column({ space: 10 }) {
                Text($r('app.string.ai_prompt_title')).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
                  .fontColor(colors(this.isDark).onPrimaryContainer);
                Text($r('app.string.ai_prompt_hint')).fontSize(12)
                  .fontColor(colors(this.isDark).onPrimaryContainer);
                Text($r('app.string.ai_prompt_text')).fontSize(11).lineHeight(16)
                  .fontFamily('monospace')
                  .fontColor(colors(this.isDark).onPrimaryContainer)
                  .width('100%')
                  .padding(10).borderRadius(12)
                  .backgroundColor(colors(this.isDark).surfaceContainer);
                // copy_prompt — kt:1321-1343 GlassAlertActionScope { Button }:
                // glass = heightIn(min48) + shape null 胶囊 + actionColor@0.12 底/字 17/21 Medium
                // (NativeGlassAlertActionButton); classic = height48 + Buttons.large16 +
                // primary/onPrimary + labelLarge14。Icon16 + Spacer6 两分支同构。
                if (this.glass()) {
                  Row({ space: 6 }) {
                    Image($r('app.media.ic_content_copy'))
                      .width(16).height(16)
                      .fillColor(colors(this.isDark).primary);
                    Text($r('app.string.copy_prompt'))
                      .fontSize(17).lineHeight(21).fontWeight(FontWeight.Medium)
                      .fontColor(colors(this.isDark).primary);
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 48 })
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(24)
                  .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                  .backgroundColor(withAlpha(colors(this.isDark).primary, 0.12))
                  .onClick((): void => { this.onAiRowTap(); });
                } else {
                  Row({ space: 6 }) {
                    Image($r('app.media.ic_content_copy'))
                      .width(16).height(16)
                      .fillColor(colors(this.isDark).onPrimary);
                    Text($r('app.string.copy_prompt'))
                      .fontSize(14).fontWeight(FontWeight.Medium)
                      .fontColor(colors(this.isDark).onPrimary);
                  }
                  .width('100%').height(48)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(16)
                  .backgroundColor(colors(this.isDark).primary)
                  .onClick((): void => { this.onAiRowTap(); });
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%').padding(14).borderRadius(16)
              .backgroundColor(colors(this.isDark).primaryContainer);
            }
  }
  // ════════════════ 预览对话框(含指标卡+冲突列表) ════════════════
  @Builder
  PreviewDialog() {
    Column() {
      if (this.glass()) {
        // glass 壳 — kt:1388-1745 ImportPreviewDialog: 标题 caller titleLarge22 + 副标题 bodySmall
        // (Column spacedBy6) 覆盖保留, 壳几何换 NativeGlassAlertContent;
        // confirm 槽 (kt:1657-1706) = nativeGlassAlertActionGroupLayout 整组:
        // 两开关区 padding inset16 (start/end/top) + spacedBy12, 下接 DialogActionButtons
        // (自带 inset16); text 区不渲染开关与动作。
        Column() {
          Column() {
            Column({ space: 6 }) {
              Text($r('app.string.import_preview_title'))
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .lineHeight(SleepyTypography.titleLarge.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .width('100%');
              if (this.preview!.targetTableId === 0) {
                Text($r('app.string.import_new_table_hint')).fontSize(12)
                  .fontColor(colors(this.isDark).primary).width('100%');
              } else {
                Text(getContext(this).resourceManager.getStringSync($r('app.string.import_target_table').id, this.preview!.targetTableName)).fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant).width('100%');
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              // kt:1430 text 滚动列 spacedBy14 (glass 分支; classic 沿用既有 8)
              Column({ space: 14 }) {
                this.PreviewTextContent();
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start);
            }
            .align(Alignment.TopStart)
            .constraintSize({ maxHeight: this.scrollMax(420, this.previewReserve()) })
            .width('100%')
            .scrollBar(BarState.Off);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          // confirm 槽整组 — 开关区 inset16 + space12 (kt:1661-1687)
          Column() {
            if (this.preview!.targetTableId > 0) {
              Column({ space: 12 }) {
                this.PreviewOptionSwitches();
              }
              .width('100%')
              // 行自带 h16 (classic 不变量), 容器只补 top16 → glass 总 inset16 (kt:1663-1668)
              .padding({ top: 16 });
            }
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.import_confirm')),
              onConfirm: (): void => { this.onPreviewConfirm(); },
              confirmEnabled: !this.loading && !this.diagnosticsExporting,
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.dismissPreview(); },
              dismissEnabled: !this.loading,
              isDark: this.isDark
            })
              .width('100%');
          }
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
        Text($r('app.string.import_preview_title')).fontSize(dialogTitleFontSize(false)).lineHeight(dialogTitleLineHeight(false)).fontWeight(dialogTitleWeight(false)).fontColor(colors(this.isDark).onSurface).padding({ left: 24, right: 24, top: 24, bottom: 16 });
        if (this.preview!.targetTableId === 0) {
          Text($r('app.string.import_new_table_hint')).fontSize(12).fontColor(colors(this.isDark).primary).width('100%').padding({ left: 24, right: 24, bottom: 8 });
        } else {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.import_target_table').id, this.preview!.targetTableName)).fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant).width('100%').padding({ left: 24, right: 24, bottom: 8 });
        }

        Scroll() {
          Column({ space: 14 }) {
            this.PreviewTextContent();
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 24, right: 24 });
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.scrollMax(420, this.previewReserve()) })
        .width('100%')
        .scrollBar(BarState.Auto);

        // 操作区 — 对齐 main: 目标表存在时两开关 + 取消/确认各半宽
        Column({ space: 12 }) {
          if (this.preview!.targetTableId > 0) {
            this.PreviewOptionSwitches();
          }
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.import_confirm')),
            confirmEnabled: !this.loading && !this.diagnosticsExporting,
            onConfirm: (): void => { this.onPreviewConfirm(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            dismissEnabled: !this.loading,
            onDismiss: (): void => { this.dismissPreview(); },
            isDark: this.isDark
          })
            .width('100%');
        }.padding(16);
      }.alignItems(HorizontalAlign.Start).backgroundColor(colors(this.isDark).surfaceContainerHigh).borderRadius(28).width(dialogShellWideWidth()).constraintSize({ maxWidth: dialogShellMaxWidth(false) })
       .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.dismissPreview(); });
  }

  /** 超过两层的提示卡; 参数只区分宿主弹窗, 天数在构建时读状态才能跟着刷新 */
  @Builder
  OverlapNoticeCard(confirming: boolean) {
    if (this.overlapDays(confirming).length > 0) {
      Column({ space: 4 }) {
        Text($r('app.string.import_overlap_title')).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
          .fontColor(colors(this.isDark).onSecondaryContainer);
        Text(`• ${this.overlapBody(confirming)}`).fontSize(SleepyTypography.bodySmall.fontSize)
          .lineHeight(SleepyTypography.bodySmall.lineHeight).fontColor(colors(this.isDark).onSecondaryContainer);
      }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 }).alignItems(HorizontalAlign.Start)
       .borderRadius(this.glass() ? 26 : 16).backgroundColor(colors(this.isDark).secondaryContainer);
    }
  }

  /** 预览 text 滚动列 — kt:1428-1655 (两分支共用: 警示条/指标卡/信息卡/多地点/冲突/丢弃/提示/诊断) */
  @Builder
  PreviewTextContent() {
        // Android ImportPreviewDialog 滚动列首项: parserWarning 非空即出红底警示条
        if (this.parserWarning.length > 0) {
          Text(this.parserWarning)
            .fontSize(12)
            .fontColor(colors(this.isDark).onErrorContainer)
            .backgroundColor(colors(this.isDark).errorContainer)
            .borderRadius(12)
            .width('100%')
            .padding(12);
        }

        // 指标卡行 — import_courses / import_conflicts / import_appendable
        Row({ space: 8 }) {
          this.MetricCard($r('app.string.import_courses'), `${this.preview!.courses.length}`,
            colors(this.isDark).primaryContainer, colors(this.isDark).onPrimaryContainer);
          if (this.comparesExisting()) {
            this.MetricCard($r('app.string.import_conflicts'), `${this.preview!.conflicts.length}`,
              this.preview!.conflicts.length > 0 ? colors(this.isDark).errorContainer : colors(this.isDark).secondaryContainer,
              this.preview!.conflicts.length > 0 ? colors(this.isDark).onErrorContainer : colors(this.isDark).onSecondaryContainer);
            this.MetricCard($r('app.string.import_appendable'), `${this.preview!.courses.length - this.preview!.conflicts.length}`,
              colors(this.isDark).tertiaryContainer, colors(this.isDark).onTertiaryContainer);
          }
        }.width('100%');

        // 信息卡 — 表名/日期/建议 (import_table_name / import_start_date / import_suggestion)
        Column() {
          this.InfoRow($r('app.string.import_table_name'), this.preview!.sourceName);
          this.InfoRow($r('app.string.import_start_date'), this.preview!.startDate);
          if (this.comparesExisting()) {
            this.InfoRow($r('app.string.import_suggestion'), this.preview!.conflicts.length === 0
              ? getContext(this).resourceManager.getStringSync($r('app.string.import_no_conflict'))
              : getContext(this).resourceManager.getStringSync($r('app.string.import_conflict_count').id, this.preview!.conflicts.length));
          }
        }.width('100%').padding(14).alignItems(HorizontalAlign.Start).borderRadius(16)
         .backgroundColor(colors(this.isDark).surfaceContainer);

        // 多地点提示 — 对齐 main: secondaryContainer 底, 最多 5 条 + 溢出行
        if (this.preview!.multiLocationWarnings.length > 0) {
          Column() {
            Text($r('app.string.import_multi_location_warning')).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.multiLocationWarnings.slice(0, 5), (w: string, idx: number) => {
              Text(`• ${w}`).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (w: string, idx: number) => `mlw-${idx}-${w}`);
            if (this.preview!.multiLocationWarnings.length > 5) {
              Text(getContext(this).resourceManager.getStringByNameSync('more_unexpanded', this.preview!.multiLocationWarnings.length - 5)).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).alignItems(HorizontalAlign.Start).borderRadius(16)
           .backgroundColor(colors(this.isDark).secondaryContainer);
        }

        // 冲突详情 — take(3) + import_conflict_more
        if (this.preview!.conflicts.length > 0 && this.comparesExisting()) {
          Column() {
            Text($r('app.string.import_conflicts')).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.conflicts.slice(0, 3), (cf: CourseConflict, idx: number) => {
              Text(`• ${cf.incoming.courseName} ↔ ${cf.existing.courseName}（${this.localDay(cf.incoming.day)} ${this.conflictNodeLabel(cf.incoming)}）`)
                .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (cf: CourseConflict, idx: number) => `cf-${idx}-${cf.incoming.id}`);
            if (this.preview!.conflicts.length > 3) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.import_conflict_more').id, this.preview!.conflicts.length - 3)).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).alignItems(HorizontalAlign.Start).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }

        // 丢弃的行 — 对齐 main: errorContainer 底 + 提示行 + 溢出 import_conflict_more
        if (this.preview!.droppedLines.length > 0) {
          Column() {
            Text(getContext(this).resourceManager.getStringByNameSync('import_dropped_title', this.preview!.droppedLines.length)).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onErrorContainer).margin({ bottom: 4 });
            Text($r('app.string.import_dropped_hint')).fontSize(11).fontColor(colors(this.isDark).onErrorContainer).margin({ top: 2 });
            ForEach(this.preview!.droppedLines.slice(0, 3), (line: string, idx: number) => {
              Text(line).fontSize(11).fontColor(colors(this.isDark).onErrorContainer).margin({ top: 2 });
            }, (line: string, idx: number) => `dropped-${idx}-${line}`);
            if (this.preview!.droppedLines.length > 3) {
              Text(getContext(this).resourceManager.getStringByNameSync('import_conflict_more', this.preview!.droppedLines.length - 3)).fontSize(11)
                .fontColor(colors(this.isDark).onErrorContainer).margin({ top: 2 });
            }
          }.width('100%').padding(14).alignItems(HorizontalAlign.Start).borderRadius(16)
           .backgroundColor(colors(this.isDark).errorContainer);
        }

        // 提示 — 对齐 main: secondaryContainer 底 + 溢出 import_conflict_more
        if (this.preview!.warnings.length > 0) {
          Column() {
            Text($r('app.string.import_warnings_title')).fontSize(SettingsLayout.cardTitleStyle.fontSize).fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.warnings.slice(0, 4), (line: string, idx: number) => {
              Text(`• ${line}`).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (line: string, idx: number) => `warn-${idx}-${line}`);
            if (this.preview!.warnings.length > 4) {
              Text(getContext(this).resourceManager.getStringByNameSync('import_conflict_more', this.preview!.warnings.length - 4)).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).alignItems(HorizontalAlign.Start).borderRadius(16)
           .backgroundColor(colors(this.isDark).secondaryContainer);
        }

        this.OverlapNoticeCard(false);

        if (this.onExportDiagnostics !== undefined) {
          Column({ space: 4 }) {
            Text(this.diagnosticsExpanded ? this.str('collapse') : this.str('jw_diag_success_expand'))
              .fontSize(14)
              .fontColor(colors(this.isDark).primary)
              .width('100%')
              .padding({ top: 8, bottom: 4 })
              .onClick((): void => { this.diagnosticsExpanded = !this.diagnosticsExpanded; });
            if (this.diagnosticsExpanded) {
              Text(this.str('jw_diag_export_btn'))
                .fontSize(14)
                .fontColor(this.loading || this.isApplying || this.diagnosticsExporting
                  ? colors(this.isDark).onSurfaceVariant : colors(this.isDark).primary)
                .width('100%')
                .padding({ top: 4, bottom: 4 })
                .enabled(!this.loading && !this.isApplying && !this.diagnosticsExporting)
                .onClick((): void => { if (this.onExportDiagnostics) { this.onExportDiagnostics(); } });
            }
            if (this.diagnosticsExporting) {
              LoadingProgress()
                .width(20)
                .height(20)
                .color(colors(this.isDark).primary);
            }
            if (this.diagnosticsStatus.length > 0) {
              Text(this.diagnosticsStatus)
                .fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            }
          }.width('100%');
        }
  }

  /** 导入决策两开关 — kt:1665-1686 ImportOptionSwitch (title bodyLarge16 / sub bodySmall12 / Switch) */
  @Builder
  PreviewOptionSwitches() {
            Row({ space: 10 }) {
              Column() {
                Text($r('app.string.import_backup_original'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight)
                  .fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.import_backup_original_sub'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).lineHeight(SettingsLayout.descriptionStyle.lineHeight).fontColor(colors(this.isDark).onSurfaceVariant);
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.backupOriginalToggle })
                .selectedColor(colors(this.isDark).primary)
                .enabled(!this.loading)
                .onChange((on: boolean) => { this.backupOriginalToggle = on; });
            }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center);
            Row({ space: 10 }) {
              Column() {
                Text($r('app.string.import_append_conflicts_option'))
                  .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight)
                  .fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.import_append_conflicts_option_sub'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize).lineHeight(SettingsLayout.descriptionStyle.lineHeight).fontColor(colors(this.isDark).onSurfaceVariant);
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.appendConflictsToggle })
                .selectedColor(colors(this.isDark).primary)
                .enabled(!this.loading && !this.replaceCurrentToggle)
                .onChange((on: boolean) => { this.appendConflictsToggle = on; });
            }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center);
            // 教务导入走自己的更新流程, 不提供覆盖
            if (this.externalResult === null) {
              Row({ space: 10 }) {
                Column() {
                  Text($r('app.string.import_replace_current'))
                    .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight)
                    .fontColor(colors(this.isDark).onSurface);
                  Text($r('app.string.import_replace_current_sub'))
                    .fontSize(SettingsLayout.descriptionStyle.fontSize).lineHeight(SettingsLayout.descriptionStyle.lineHeight).fontColor(colors(this.isDark).onSurfaceVariant);
                }.alignItems(HorizontalAlign.Start).layoutWeight(1);
                Toggle({ type: ToggleType.Switch, isOn: this.replaceCurrentToggle })
                  .selectedColor(colors(this.isDark).primary)
                  .enabled(!this.loading)
                  .onChange((on: boolean) => { this.replaceCurrentToggle = on; });
              }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center);
            }
  }

  /** 覆盖之后原有课程都会删除, 不再和它们比较冲突 */
  private comparesExisting(): boolean {
    return this.preview !== null && this.preview.targetTableId > 0 && !this.replaceCurrentToggle;
  }

  private dismissConfirm(): void {
    if (this.loading) return;
    this.confirmError = '';
    if (this.replaceDecision !== null) {
      this.replaceDecision = null;
    } else {
      this.preview = null;
    }
  }

  private dismissPreview(): void {
    if (this.loading) return;
    if (this.externalResult !== null && this.onDismiss) {
      this.onDismiss();
    } else {
      this.preview = null;
    }
  }

  /** Android PreviewMetricCard: large16 + padding(h10,v12) + spacedBy4,
   *  label labelSmall11 @highContent0.8, value titleLarge22 Bold */
  @Builder
  MetricCard(label: ResourceStr, value: string, bg: string, fg: string) {
    Column({ space: 4 }) {
      Text(label).fontSize(11).fontColor(withAlpha(fg, 0.8));
      Text(value).fontSize(22).fontWeight(FontWeight.Bold).fontColor(fg);
    }.layoutWeight(1).padding({ top: 12, bottom: 12, left: 10, right: 10 })
     .borderRadius(16).backgroundColor(bg).alignItems(HorizontalAlign.Start);
  }

  /** Android PreviewInfoRow — 标签+值 */
  @Builder
  InfoRow(label: ResourceStr, value: string) {
    Column() {
      Text(label).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant);
      Text(value).fontSize(14).fontColor(colors(this.isDark).onSurface).margin({ top: 2 });
    }.alignItems(HorizontalAlign.Start).margin({ top: 4, bottom: 4 });
  }

  /** Android conflict 条目里的 shortNodeString — ownTime 显示时间,否则「N-M节」 */
  private conflictNodeLabel(c: CourseEntity): string {
    if (c.ownTime && (c.startTime ?? '') !== '' && (c.endTime ?? '') !== '') {
      return `${c.startTime}-${c.endTime}`;
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.course_period_range').id, c.startNode, c.startNode + c.step - 1);
  }

  /** 本地化星期名 — day_names 数组资源, 对齐 Android DateUtils.localizedDay */
  private localDay(day: number): string {
    if (day < 1 || day > 7) {
      return '';
    }
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

  // ════════════════ 二次确认对话框(对齐 Android ImportConfirmDialog) ════════════════
  @Builder
  ConfirmDialog() {
    Column() {
      if (this.glass()) {
        // glass 壳 — kt:1884-1958 ImportConfirmDialog: 标题默认样式 → glass 17/21 SemiBold;
        // text = 滚动列 (maxHeight 沿用既有视口), confirm 槽 = DialogActionButtons
        // (自带 glass 分支与 inset16, kt:1957), text 区不渲染 actions。
        Column() {
          Column() {
            Text($r('app.string.import_confirm_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              this.ConfirmTextContent();
            }
            .align(Alignment.TopStart).width('100%').constraintSize({ maxHeight: this.scrollMax(420, 200) })
            .scrollBar(BarState.Off);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          this.ConfirmActions();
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
        Text($r('app.string.import_confirm_title')).fontSize(dialogTitleFontSize(false)).lineHeight(dialogTitleLineHeight(false)).fontWeight(dialogTitleWeight(false)).fontColor(colors(this.isDark).onSurface).padding({ left: 24, right: 24, top: 24, bottom: 16 });
        Scroll() {
          this.ConfirmTextContent();
        }
        .align(Alignment.TopStart).width('100%').constraintSize({ maxHeight: this.scrollMax(420, 200) });
        this.ConfirmActions();
      }.alignItems(HorizontalAlign.Start).backgroundColor(colors(this.isDark).surfaceContainerHigh).borderRadius(28).width(dialogShellWideWidth()).constraintSize({ maxWidth: dialogShellMaxWidth(false) })
       .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.dismissConfirm(); });
  }

  /** 确认弹窗 text 滚动列 — kt:1887-1955 (两分支共用) */
  @Builder
  ConfirmTextContent() {
        Column({ space: 12 }) {
          // 课程数 — export_course_count
          Text(getContext(this).resourceManager.getStringSync($r('app.string.export_course_count').id, this.preview!.courses.length)).fontSize(14)
            .fontColor(colors(this.isDark).onSurface);
          // 丢弃行 — error 色 + 前 3 条原文
          if (this.preview!.droppedLines.length > 0) {
            Column() {
              Text(getContext(this).resourceManager.getStringByNameSync('import_dropped_title', this.preview!.droppedLines.length)).fontSize(12)
                .fontColor(colors(this.isDark).error);
              ForEach(this.preview!.droppedLines.slice(0, 3), (line: string, idx: number) => {
                Text(line).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              }, (line: string, idx: number) => `cfd-${idx}-${line}`);
            }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 4 });
          }
          this.OverlapNoticeCard(true);
          // 解析警告 — 全量 bodySmall
          ForEach(this.preview!.warnings, (line: string, idx: number) => {
            Text(line).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).padding({ top: 2 });
          }, (line: string, idx: number) => `cfw-${idx}-${line}`);
          // sg_asset 来源建议 — Android JwSourceSuggestions: 提示保留原始配置, 不直接覆盖确认值。
          if (this.sourceMetadata() !== null) {
            Column() {
              if (this.sourceAdapterName(this.sourceMetadata() as Record<string, Object>).length > 0) {
                Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_entry').id,
                  this.sourceAdapterName(this.sourceMetadata() as Record<string, Object>)))
                  .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ top: 4 });
              }
              if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultClassDuration') ||
                this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultBreakDuration') ||
                this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'firstDayOfWeek')) {
                Text($r('app.string.jw_source_suggestions')).fontSize(11)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ top: 4 });
                if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultClassDuration')) {
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_class_minutes').id,
                    String(this.sourceConfigNumber(this.sourceMetadata() as Record<string, Object>, 'defaultClassDuration'))))
                    .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                    .padding({ top: 2 });
                }
                if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultBreakDuration')) {
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_break_minutes').id,
                    String(this.sourceConfigNumber(this.sourceMetadata() as Record<string, Object>, 'defaultBreakDuration'))))
                    .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                    .padding({ top: 2 });
                }
                if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'firstDayOfWeek')) {
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_first_weekday').id, this.localDay(
                    this.sourceConfigNumber(this.sourceMetadata() as Record<string, Object>, 'firstDayOfWeek'))))
                    .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                    .padding({ top: 2 });
                }
              }
            }.alignItems(HorizontalAlign.Start).width('100%');
          }
          // body hint — import_confirm_body
          Text(this.replaceDecision !== null ? this.replaceBody() : this.str('import_confirm_body')).fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant).padding({ top: 8 });
          // 表名 — import_table_name (showTableName=true 常开)
          Text($r('app.string.import_table_name')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ top: 8 });
          TextInput({ text: this.confirmedTableName, placeholder: $r('app.string.edit_table_name') })
            .fontColor(colors(this.isDark).onSurface)
            .placeholderColor(colors(this.isDark).onSurfaceVariant)
            .width('100%').fontSize(14).margin({ top: 4 })
            .backgroundColor(colors(this.isDark).surfaceContainerHighest).borderRadius(SleepyShapes.medium)
            .onChange((v: string) => { this.confirmedTableName = v; });
          // 日期 — DatePickerField (isError: confirmError 非空且空值/格式不合)
          Column() {
            DatePickerField({
              value: this.confirmedStartDate,
              label: getContext(this).resourceManager.getStringSync($r('app.string.import_week_start')),
              isError: this.dateIsError(),
              isDark: this.isDark,
              onValueChange: (value: string): void => {
                this.confirmedStartDate = value;
              }
            })
          }.width('100%').padding({ top: 8 });
          // 错误行只放表单校验 confirmError; 落库失败 errorMsg 由顶层 ErrorDialog 展示一次
          if (this.confirmError !== '') {
            Text(this.confirmError).fontSize(12).fontColor(colors(this.isDark).error).padding({ top: 8 });
          }
          // 节次时间 — TimeSlotEditor (手动/自动/绑定, 写回 confirmedTimeJson)
          Column() {
              TimeSlotEditor({
                rows: $confirmRows,
                smartConfig: this.confirmSmartConfig,
                isDark: this.isDark,
                onRowsChange: (rows: TimeSlotRow[]) => {
                  this.confirmRows = rows;
                  this.confirmedTimeJson = buildTimeJsonFromRows(rows);
                },
                onSmartConfigChange: (cfg: SmartPeriodConfig) => {
                  this.confirmSmartConfig = cfg;
                  this.confirmedSmartConfigJson = cfg.toJson();
                },
                periodTableOptions: this.periodTableOptions,
                selectedPeriodTableId: this.confirmedBindPeriodTableId,
                onSelectPeriodTable: (id: number | null) => { this.confirmedBindPeriodTableId = id; }
              });
          }.width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: this.glass() ? 0 : 24, right: this.glass() ? 0 : 24 });
  }

  private replaceBody(): string {
    return getContext(this).resourceManager.getStringByNameSync('import_replace_body',
      this.preview !== null ? this.preview.targetTableName : '');
  }

  /** 确认弹窗动作组 — kt:1848-1882 actions(); glass=confirm 槽 / classic=text 尾 padding16 */
  @Builder
  ConfirmActions() {
    if (this.glass()) {
      // confirm 槽 — DialogActionButtons 自带 glass 分支与 inset16, 外面不再包 padding
      DialogActionButtons({
        confirmText: this.str(this.replaceDecision !== null ? 'import_replace_current' : 'import_confirm'),
        destructive: this.replaceDecision !== null,
        confirmEnabled: !this.loading,
        onConfirm: (): void => { this.confirmOnConfirm(); },
        dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
        onDismiss: (): void => { this.dismissConfirm(); },
        isDark: this.isDark
      })
        .width('100%');
    } else {
      Column() {
        DialogActionButtons({
          confirmText: this.str(this.replaceDecision !== null ? 'import_replace_current' : 'import_confirm'),
          destructive: this.replaceDecision !== null,
          confirmEnabled: !this.loading,
          onConfirm: (): void => { this.confirmOnConfirm(); },
          dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
          onDismiss: (): void => { this.dismissConfirm(); },
          isDark: this.isDark
        })
      }.width('100%').padding(16);
    }
  }
  /** 确认校验链 — 对齐 Android ImportConfirmDialog onConfirm (isApplying→必填→格式→绑表真源→缺行→空行→validate→写回→apply) */
  private async confirmOnConfirm(): Promise<void> {
    if (this.loading) { return; }
    const p = this.preview;
    if (p === null) { return; }
    if (this.confirmedStartDate.trim().length === 0) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.import_start_date_required'));
      return;
    }
    const pattern: RegExp = new RegExp('^\\d{4}-\\d{2}-\\d{2}$');
    let dateOk = pattern.test(this.confirmedStartDate);
    if (dateOk) {
      try {
      const parts = this.confirmedStartDate.split('-').map((x: string): number => parseInt(x, 10));
        const dt = new Date(parts[0], parts[1] - 1, parts[2]);
        dateOk = dt.getFullYear() === parts[0] && dt.getMonth() === parts[1] - 1 && dt.getDate() === parts[2];
      } catch (err) { dateOk = false; }
    }
    if (!dateOk) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.start_date_format'));
      return;
    }
    // 绑表真源 — id>0 且名单命中时用表 timeJson 解析行, 覆盖手动行 (Android effectiveRowsForConfirm)
    let effective: TimeSlotRow[] = this.confirmRows;
    if (this.confirmedBindPeriodTableId !== null && this.confirmedBindPeriodTableId > 0) {
      const j = this.periodTableTimeJsonById.get(this.confirmedBindPeriodTableId);
      if (j !== undefined) { effective = parseTimeSlotRows(j); }
    }
    const missing = firstMissingCourseNode(p.courses, effective);
    if (missing !== null) {
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required').id, missing);
      return;
    }
    for (const r of effective) {
      if (r.start.trim().length === 0 || r.end.trim().length === 0) {
        this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required').id, r.node);
        return;
      }
    }
    const validation = validatePeriodRows(effective);
    if (validation.kind !== 'valid') {
      this.confirmError = validation.errorMessage(getContext(this));
      return;
    }
    this.confirmError = '';
    this.confirmedTimeJson = buildTimeJsonFromRows(effective);
    this.loading = true;
    try {
      const decision: ImportDecision | null = this.replaceDecision;
      if (decision !== null) {
        await applyTableReplace(getContext(this), p, p.replaceSource, p.targetTableId, this.confirmedStartDate,
          this.confirmedTableName, this.confirmedTimeJson, this.confirmedBindPeriodTableId, decision.backupOriginal);
        this.replaceDecision = null;
      } else {
        await applyNewTableImport(getContext(this), p, this.confirmedStartDate, this.confirmedTableName, this.confirmedTimeJson, this.confirmedSmartConfigJson, this.confirmedBindPeriodTableId);
      }
      this.preview = null;
      this.importJustApplied = true;
      if (this.onImported) { this.onImported(); }
      this.showToast($r('app.string.import_success'));
    } catch (e) {
      console.error('ImportSheet: confirmed import failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed').id, e instanceof Error ? e.message : String(e));
    } finally { this.loading = false; }
  }

  // ════ 纯作息导入命名框(对齐 Android pure-period 分支) ════
  @Builder
  PurePeriodDialog() {
    Column() {
      if (this.glass()) {
        // glass 壳 — kt:642-673 pure-period AlertDialog: 标题默认 → glass 17/21 SemiBold;
        // text = spacedBy12 列 (body 提示 + 命名框 + 占用提示),
        // confirm 槽 = purePeriodActions (DialogActionButtons, kt:672), text 区不渲染 actions。
        Column() {
          Column() {
            Text($r('app.string.period_table_import_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            this.PurePeriodTextContent();
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          this.PurePeriodActions();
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
        Text($r('app.string.period_table_import_title')).fontSize(dialogTitleFontSize(false)).lineHeight(dialogTitleLineHeight(false)).fontWeight(dialogTitleWeight(false)).fontColor(colors(this.isDark).onSurface).padding({ left: 24, right: 24, top: 24, bottom: 16 });
        this.PurePeriodTextContent();
        Column() {
          this.PurePeriodActions();
        }.width('100%').padding(16);
      }.alignItems(HorizontalAlign.Start).backgroundColor(colors(this.isDark).surfaceContainerHigh).borderRadius(28).width(dialogShellWideWidth()).constraintSize({ maxWidth: dialogShellMaxWidth(false) })
       .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { if (!this.loading) { this.preview = null; } });
  }

  /** 纯作息命名框 text — kt:646-670 (两分支共用: 提示 + TextField + 占用提示) */
  @Builder
  PurePeriodTextContent() {
      Column() {
        Text($r('app.string.period_table_import_body')).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        TextInput({ text: this.purePeriodName, placeholder: $r('app.string.period_table_name_label') })
          .fontColor(colors(this.isDark).onSurface)
          .placeholderColor(colors(this.isDark).onSurfaceVariant)
          .width('100%').fontSize(14).margin({ top: 12 })
          .backgroundColor(colors(this.isDark).surfaceContainerHighest).borderRadius(SleepyShapes.medium)
          .onChange((v: string) => { this.purePeriodName = v; });
        if (this.pureNameTaken()) {
          Text($r('app.string.period_table_name_taken')).fontSize(11).fontColor(colors(this.isDark).error)
            .padding({ top: 4 });
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: this.glass() ? 0 : 24, right: this.glass() ? 0 : 24 });
  }

  /** 纯作息动作组 — kt:618-641 purePeriodActions; glass=confirm 槽(自带 inset16) / classic=text 尾 */
  @Builder
  PurePeriodActions() {
    DialogActionButtons({
      confirmText: getContext(this).resourceManager.getStringSync($r('app.string.period_table_import_confirm')),
      confirmEnabled: !this.loading && this.purePeriodName.trim().length > 0 && !this.pureNameTaken(),
      onConfirm: (): void => {
        if (this.loading) { return; }
        this.loading = true;
        this.applyPurePeriodImport()
          .catch((e: Object) => {
            console.error('ImportSheet: applyPurePeriodImport failed', e);
            this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed').id, e instanceof Error ? e.message : String(e));
          })
          .then(() => { this.loading = false; });
      },
      dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
      onDismiss: (): void => { if (!this.loading) { this.preview = null; } },
      isDark: this.isDark
    })
      .width('100%');
  }

  // ════ 外部内容导入目标询问框 (对齐 Android ExternalImportTargetDialog) ════
  @Builder
  ExternalImportTargetDialog() {
    Column() {
      Column() {
        Column() {
          Text($r('app.string.import_external_title'))
            .fontSize(dialogTitleFontSize(this.glass()))
            .lineHeight(dialogTitleLineHeight(this.glass()))
            .fontWeight(dialogTitleWeight(this.glass()))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .margin({ bottom: dialogTitleGap(this.glass()) });
          Text(getContext(this).resourceManager.getStringSync($r('app.string.import_external_body').id, this.externalTarget!.name))
            .fontSize(dialogBodyFontSize(this.glass()))
            .lineHeight(dialogBodyLineHeight(this.glass()))
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(dialogContentPadding(this.glass()));
        if (this.glass()) {
          this.ExternalTargetActions();
        } else {
          Column() {
            this.ExternalTargetActions();
          }.width('100%').padding({ left: 16, right: 16, bottom: 16 });
        }
      }
      .width(this.glass() ? '100%' : dialogShellWideWidth())
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.glass()) })
      .borderRadius(dialogShellRadius(this.glass()))
      .backgroundColor(dialogShellBackground(this.glass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.glass()), dialogBlurOptions(this.isDark))
      .margin({ left: this.glass() ? 24 : 0, right: this.glass() ? 24 : 0 })
      .onClick((): void => {});
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick((): void => { this.dismissExternalTarget(); });
  }

  @Builder
  ExternalTargetActions() {
    DialogActionButtons({
      confirmText: getContext(this).resourceManager.getStringSync($r('app.string.create_table_title')),
      onConfirm: (): void => { this.chooseExternal(false); },
      thirdText: getContext(this).resourceManager.getStringSync($r('app.string.import_external_append')),
      onThird: (): void => { this.chooseExternal(true); },
      dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
      onDismiss: (): void => { this.dismissExternalTarget(); },
      isDark: this.isDark
    })
      .width('100%');
  }

  // ════ 从现有课表加课源表选择框(对齐 Android showExistingTables) ════
  @Builder
  ExistingTablesDialog() {
    Column() {
      if (this.glass()) {
        // glass 壳 — kt:770-822 showExistingTables AlertDialog:
        // 标题默认 → glass 17/21 SemiBold; text 源表行 = GlassTextButton(text 区,
        // LocalGlassAlertAction=false) → StandaloneGlassButton Regular
        // (minBody33.5 / 16 Normal primary / 透明底胶囊 / h12v6, GlassButtons.kt:71-84);
        // dismiss 槽 = GlassTextButton(cancel) → NativeGlassAlertActionButton,
        // 单键槽 inset16 (NativeGlassAlertActionGroup kt:264-325); confirmButton = {} 空。
        Column() {
          Column() {
            Text($r('app.string.add_course_from_existing'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              Column() {
                if (this.existingSources.length === 0) {
                  Text(this.onlyCurrentTable ? $r('app.string.add_course_only_current') : $r('app.string.add_course_no_source'))
                    .fontSize(dialogBodyFontSize(true))
                    .lineHeight(dialogBodyLineHeight(true))
                    .fontColor(colors(this.isDark).onSurfaceVariant).padding(16);
                }
                ForEach(this.existingSources, (t: TimeTableEntity, idx: number) => {
                  // 外层命中盒 48 (GlassControlLayout.touchTarget, GlassButtons.kt:62/161-192),
                  // 内层光学体 minBody33.5 胶囊 (StandaloneGlassButtonDefaults kt:71-84)
                  Row() {
                    Text(t.name).fontSize(16).fontWeight(FontWeight.Normal)
                      .fontColor(colors(this.isDark).primary)
                      .width('100%').textAlign(TextAlign.Center)
                      .constraintSize({ minHeight: 33.5 })
                      .borderRadius(24)
                      .backgroundColor(Color.Transparent)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 });
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 48 })
                  .justifyContent(FlexAlign.Center)
                  .enabled(!this.loading)
                  .onClick((): void => { this.importFromExisting(t.id); });
                }, (t: TimeTableEntity) => `src-${t.id}`);
              }.width('100%')
            }
            .align(Alignment.TopStart).constraintSize({ maxHeight: this.scrollMax(380, 200) }).width('100%').scrollBar(BarState.Off);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          ImportGlassAction({
            label: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            actionColor: colors(this.isDark).primary,
            onTap: (): void => { this.showExistingTables = false; }
          })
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
        Text($r('app.string.add_course_from_existing')).fontSize(dialogTitleFontSize(false)).lineHeight(dialogTitleLineHeight(false)).fontWeight(dialogTitleWeight(false)).fontColor(colors(this.isDark).onSurface).padding({ left: 24, right: 24, top: 24, bottom: 16 });
        Scroll() {
          Column() {
            if (this.existingSources.length === 0) {
              Text(this.onlyCurrentTable ? $r('app.string.add_course_only_current') : $r('app.string.add_course_no_source')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).padding(16);
            }
            ForEach(this.existingSources, (t: TimeTableEntity, idx: number) => {
              // Android TextButton fillMaxWidth: min40 + h12 padding, primary 文字无底
              Text(t.name).fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).primary)
                .width('100%').textAlign(TextAlign.Center)
                .constraintSize({ minHeight: 40 })
                .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                .enabled(!this.loading)
                .onClick((): void => { this.importFromExisting(t.id); });
            }, (t: TimeTableEntity) => `src-${t.id}`);
          }.width('100%')
        }
            .align(Alignment.TopStart).constraintSize({ maxHeight: this.scrollMax(380, 200) }).width('100%').scrollBar(BarState.Off);
        Column() {
          // Android dismissButton = TextButton(cancel)
          Button(getContext(this).resourceManager.getStringSync($r('app.string.cancel')))
            .fontSize(14).fontWeight(FontWeight.Medium)
            .constraintSize({ minHeight: 40 })
            .padding({ left: 12, right: 12 })
            .borderRadius(16)
            .backgroundColor(Color.Transparent)
            .fontColor(colors(this.isDark).primary)
            .onClick((): void => { this.showExistingTables = false; });
        }.width('100%').padding(16).alignItems(HorizontalAlign.End);
      }.alignItems(HorizontalAlign.Start).backgroundColor(colors(this.isDark).surfaceContainerHigh).borderRadius(28).width(dialogShellWideWidth()).constraintSize({ maxWidth: dialogShellMaxWidth(false) })
       .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick((): void => { if (!this.loading) { this.showExistingTables = false; } });
  }
}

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
import { WakeUpColorScheme, SleepyThemeContext, colors } from '../theme/Theme';
import { parseSchedule, ParseResult } from '../parser/ScheduleParser';
import { ParsedPeriodTable } from '../parser/SleepyNativeParser';
import { CourseSelectionSheet, CourseSelectionResult } from './CourseSelectionSheet';
import { picker, fileIo } from '@kit.CoreFileKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { promptAction, router } from '@kit.ArkUI';
import { TimeSlotEditor, PeriodTableOption } from './TimeSlotEditor';
import { DatePickerField } from './DateTimePickers';
import { DialogActionButtons } from './DialogActionButtons';
import { SettingsGroupedList, SettingsGroupedContent, SettingsListRow } from './SettingsLayout';
import { applyNewTableImport, usableComboScheduleJson, NewTableImportSource } from '../utils/ImportApplier';
import { validatePeriodRows } from '../utils/TimeTableUtils';
import { JwSgSourceMetadata } from '../jw/JwSgSourceMetadata';
import { WakeUpShareClient } from '../jw/WakeUpShareClient';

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


/** 课程冲突 */
interface CourseConflict { incoming: CourseEntity; existing: CourseEntity; }

interface ImportPreview extends NewTableImportSource {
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
  /** 冲突判定/追加统计用的有效作息 (timeJsonForAppend 结果) */
  effectiveTimeJson: string;
}


@Component
export struct ImportSheet {
  @Prop visible: boolean = false;
  @State textExpanded: boolean = false;
  @State inputText: string = '';
  /** 格式详情弹窗当前展示的格式 — 对齐 Android detailFormat (null = 关闭) */
  @State detailFormat: ImportFormat | null = null;
  @State loading: boolean = false;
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
  /** 确认对话框本地行缓存 (Android: rows remember(timeJson)) */
  @State confirmRows: TimeSlotRow[] = [];
  /** 确认对话框智慧节次配置 (TimeSlotEditor onSmartConfigChange 写回) */
  @State confirmSmartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  /** 确认对话框本地错误行 (Android ImportConfirmDialog errorMsg, 弹窗内展示) */
  @State confirmError: string = '';
  /** 确认对话框作息表选项 (commitPreview 时从仓层加载) */
  @State periodTableOptions: PeriodTableOption[] = [];
  /** 确认对话框作息表 id->timeJson 映射 (绑定校验真源) */
  periodTableTimeJsonById: Map<number, string> = new Map();
  /** ImportDecision 开关态 — 对齐 Android rememberSaveable(preview.targetTableId) 默认 true/false */
  @State backupOriginalToggle: boolean = true;
  @State appendConflictsToggle: boolean = false;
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
  @Prop isDark: boolean = false;
  onImported?: () => void;
  onJwImport?: () => void;
  onDismiss?: () => void;
  onExportDiagnostics?: () => void;

  private resetState(): void {
    this.inputText = '';
    this.errorMsg = '';
    this.preview = null;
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
  }

  aboutToAppear(): void {
    try { this.resetState(); } catch (e) { console.error(`[ImportSheet] aboutToAppear failed: ${e}`); }
    this.checkTargetTable();
    if (this.externalResult !== null) {
      this.onExternalResultChanged();
      return;
    }
    if (this.externalText.trim().length > 0) {
      // 页面创建时就带着外部文本(@Watch 不触发初始值, 这里补一次) → 直接解析进导入预览
      this.buildPreview(this.externalText);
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

  private canImport(): boolean {
    return !this.loading && (!this.addingCourses || this.hasTargetTable);
  }

  private async onErrorChanged(): Promise<void> {
    const message: string = this.errorMsg;
    if (message.length === 0) {
      return;
    }
    try {
      await promptAction.showDialog({
        title: getContext(this).resourceManager.getStringSync($r('app.string.jw_error_dialog_title')),
        message: message,
        buttons: [{ text: getContext(this).resourceManager.getStringSync($r('app.string.jw_err_dismiss')),
          color: colors(this.isDark).primary }]
      });
    } catch (error) {
      console.error('[ImportSheet] error dialog dismissed: ' + String(error));
    }
    if (this.errorMsg === message) {
      this.errorMsg = '';
    }
  }

  private async onExternalResultChanged(): Promise<void> {
    if (this.externalResult !== null) {
      await this.acceptPreview(this.externalResult);
    }
  }

  /**
   * 外部文本变化 → 自动解析进导入预览。
   * 对齐 Android ImportSheet.kt 的 LaunchedEffect(MainActivity.pendingImportText):
   * ImportReceiverActivity 塞进来的文本一到位就解析, 不要求用户手动输入。
   */
  onExternalTextChange(): void {
    if (this.externalText.trim().length > 0) {
      this.buildPreview(this.externalText);
    }
  }

  /**
   * 文本 → 解析 → 预览入口 — 对齐 Android buildImportPreview(text, ...) + acceptPreview(p)。
   */
  async buildPreview(text: string): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      if (!text.trim()) { this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_content_empty')); return; }
      const payload: string = WakeUpShareClient.looksLikeShareCode(text)
        ? await WakeUpShareClient.fetchScheduleJson(text) : text;
      const result = parseSchedule(payload, this.targetTableId, '#FF6750A4');
      await this.acceptPreview(result);
    } catch (e) {
      console.error('ImportSheet: buildPreview failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed', e instanceof Error ? e.message : String(e)));
      this.preview = null;
    } finally { this.loading = false; }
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
    if (this.addingCourses && result.courses.length === 0) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_content_empty'));
      return;
    }
    if (this.addingCourses) {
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
      jwSchoolSourceJson: base.jwSchoolSourceJson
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
      const targetTableId: number = this.targetTableId;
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
      if (target !== null) {
        const existing: CourseEntity[] = await repo.getCourses(targetTableId);
        conflicts = result.courses.map((incoming: CourseEntity): CourseConflict | null => {
          for (const ex of existing) {
            if (policyConflicts(incoming, ex, effectiveTimeJson)) { return { incoming, existing: ex }; }
          }
          return null;
        }).filter((c: CourseConflict | null): boolean => c !== null) as CourseConflict[];
      }
      const multiLocationWarnings: string[] = this.collectMultiLocationWarnings(result.courses);
      this.diagnosticsExpanded = false;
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
        effectiveTimeJson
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
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed', e instanceof Error ? e.message : String(e)));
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
        warnings.push(getContext(this).resourceManager.getStringSync($r('app.string.import_multi_location_warning_detail', list[0].courseName, rooms.length)));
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
      const text: string = fileIo.readTextSync(uris[0]);
      if (text.length === 0) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.read_failed',
          getContext(this).resourceManager.getStringSync($r('app.string.cannot_read_file'))));
        return;
      }
      this.inputText = text;
      this.textExpanded = true;
      await this.buildPreview(text);
    } catch (e) {
      console.error('ImportSheet: importFile failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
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
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required', missingNode));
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
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed', e instanceof Error ? e.message : String(e)));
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
      this.showExistingTables = true;
    } catch (e) {
      console.error('ImportSheet: openExistingTables failed', e);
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

  /** 预览确认 — 对齐 Android ImportPreviewDialog.onApply: applyCourseImport(decision) */
  private async onPreviewConfirm(): Promise<void> {
    if (this.loading) { return; }
    const p = this.preview;
    if (p === null) { return; }
    this.loading = true;
    try {
      await this.applyCourseImport(p, { backupOriginal: this.backupOriginalToggle, appendConflicts: this.appendConflictsToggle });
    } catch (e) {
      console.error('ImportSheet: applyCourseImport failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed', e instanceof Error ? e.message : String(e)));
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
          .width('100%').height('100%')
          .scrollBar(BarState.Off)
          .backgroundColor(colors(this.isDark).background);
        }

        // 弹窗选择器 — 对齐 Android preview?.let 选择器: 纯作息命名框 / 新建流确认框 / 加课流预览框
        if (this.preview) {
          if (this.preview!.courses.length === 0 && this.preview!.periodTable !== null) {
            this.PurePeriodDialog();
          } else if (!this.addingCourses) {
            this.ConfirmDialog();
          } else {
            this.PreviewDialog();
          }
        }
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
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  // ════════════════ Sheet 主体 ════════════════
  @Builder
  SheetBody() {
    Column() {
      SettingsGroupedList() {
        if (this.addingCourses) {
          this.ImportMethodRow($r('app.media.ic_content_copy'), $r('app.string.add_course_from_existing'),
            '', false, (): void => { this.openExistingTables(); });
        }
        this.ImportMethodRow($r('app.media.ic_qr_code_2'), $r('app.string.import_jw'),
          '', this.addingCourses, (): void => { if (this.onJwImport) this.onJwImport(); });
        this.ImportMethodRow($r('app.media.ic_description'), $r('app.string.import_paste'),
          '', true, (): void => { this.textExpanded = !this.textExpanded; }, true);
        if (this.textExpanded) {
          SettingsGroupedContent() {
            TextArea({ text: this.inputText, placeholder: $r('app.string.import_paste_hint') })
              .height(160).fontSize(14)
              .enabled(!this.loading)
              .onChange((v: string) => { this.inputText = v; });
            Button(this.loading ? $r('app.string.import_parsing') : $r('app.string.import_preview'))
              .width('100%').height(48).borderRadius(16).margin({ top: 12 })
              .enabled(this.canImport() && this.inputText.trim().length > 0)
              .backgroundColor(colors(this.isDark).primary)
              .fontColor(colors(this.isDark).onPrimary)
              .onClick((): void => { this.buildPreview(this.inputText); });
          }
        }
        this.ImportMethodRow($r('app.media.ic_auto_awesome'), $r('app.string.import_ai_title'),
          $r('app.string.import_ai_subtitle'), true, (): void => { this.onAiRowTap(); });
        this.ImportMethodRow($r('app.media.ic_add'), this.addingCourses ? $r('app.string.add_course_manual') : $r('app.string.manage_create_blank_table'),
          '', true, (): void => { if (this.onCreateNewTable) this.onCreateNewTable(); });
        this.ImportMethodRow($r('app.media.ic_file_upload'), $r('app.string.import_file'),
          '', true, (): void => { this.importFile(); });
      }
      if (this.addingCourses && !this.hasTargetTable) {
        Text($r('app.string.manage_no_table_hint')).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, right: 16, top: 12 });
      }

      Text($r('app.string.import_supported_formats'))
        .fontSize(14).fontWeight(600)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%').textAlign(TextAlign.Start)
        .padding({ left: 16, right: 16 })
        .margin({ top: 20, bottom: 8 });
      SettingsGroupedList() {
        this.FormatRow($r('app.string.format_plain'), $r('app.string.format_plain_desc'), ImportFormat.PLAIN, false);
        this.FormatRow($r('app.string.format_wakeup_share'), $r('app.string.format_wakeup_desc'), ImportFormat.WAKEUP_SHARE, true);
        this.FormatRow($r('app.string.format_wakeup_json'), $r('app.string.format_json_desc'), ImportFormat.WAKEUP_JSON, true);
        this.FormatRow($r('app.string.format_ics'), $r('app.string.format_ics_desc'), ImportFormat.ICS, true);
        this.FormatRow($r('app.string.format_csv'), $r('app.string.format_csv_desc'), ImportFormat.CSV, true);
        this.FormatRow($r('app.string.format_html'), $r('app.string.format_html_desc'), ImportFormat.HTML, true);
      }
    }.width('100%').padding({ left: 20, right: 20, top: 8, bottom: 24 });
  }

  @Builder
  ImportMethodRow(icon: Resource, label: ResourceStr, subtitle: ResourceStr,
    showTopSeparator: boolean, onClick: () => void, expandable: boolean = false) {
    SettingsListRow({
      title: label,
      subtitle: subtitle,
      showTopSeparator: showTopSeparator,
      onActivated: onClick,
      hasOnClick: true,
      isInteractive: this.canImport(),
      showDisclosure: expandable ? 0 : -1,
      trailing: (): void => { this.ImportMethodDisclosure(); },
      hasTrailing: expandable,
      leading: (): void => { this.ImportMethodLeading(icon); },
      hasLeading: true
    });
  }

  @Builder
  ImportMethodDisclosure() {
    Image(this.textExpanded ? $r('app.media.ic_chevron_up') : $r('app.media.ic_chevron_down'))
      .width(20).height(20).fillColor(colors(this.isDark).onSurfaceVariant);
  }

  /**
   * 格式行 — 对齐 Android FormatRow: 名称+描述+行尾信息图标,
   * 点击图标打开 FormatDetailDialog (Android L667-704)。
   */
  @Builder
  FormatRow(name: ResourceStr, desc: ResourceStr, format: ImportFormat, showTopSeparator: boolean) {
    SettingsListRow({
      title: name,
      subtitle: desc,
      showTopSeparator: showTopSeparator,
      showDisclosure: 0,
      onActivated: (): void => { this.detailFormat = format; },
      hasOnClick: true,
      trailing: (): void => { this.FormatTrailing(); },
      hasTrailing: true
    });
  }

  @Builder
  ImportMethodLeading(icon: Resource) {
    Image(icon).width(24).height(24).fillColor(colors(this.isDark).primary);
  }

  @Builder
  FormatTrailing() {
    Image($r('app.media.ic_info')).width(20).height(20)
      .fillColor(colors(this.isDark).onSurfaceVariant)
      .accessibilityText($r('app.string.format_detail_content_desc'));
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

  /** 复制 AI Prompt — 对齐 Android 复制按钮: 写剪贴板前做 HTML 实体反转义 */
  private async copyAiPrompt(): Promise<void> {
    const text: string = getContext(this).resourceManager.getStringSync($r('app.string.ai_prompt_text'));
    const unescaped: string = text.split('&lt;').join('<')
      .split('&gt;').join('>')
      .split('&amp;').join('&');
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, unescaped);
    await pasteboard.getSystemPasteboard().setData(data);
  }

  /** AI 行点击 — 复制提示词 + toast import_ai_copied (对齐 Android AI 截图转换行) */
  private async onAiRowTap(): Promise<void> {
    try {
      await this.copyAiPrompt();
      this.showToast($r('app.string.import_ai_copied'));
    } catch (e) {
      console.error('ImportSheet: copyAiPrompt failed', e);
    }
  }

  @Builder
  FormatDetailDialog() {
    Column() {
      Column() {
        // 标题 — 格式名
        if (this.detailFormat !== null) {
          Text(this.formatNameRes(this.detailFormat)).fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        }
        Scroll() {
          Column() {
            // 什么时候用
            if (this.detailFormat !== null) {
              Text(this.formatWhenRes(this.detailFormat)).fontSize(13)
                .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, right: 16 });
            }
            // 识别要求 — 标题 + 逐条
            Text($r('app.string.format_help_spec')).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).margin({ top: 12, bottom: 4, left: 16 });
            if (this.detailFormat !== null) {
              ForEach(this.formatSpecItems(this.detailFormat), (item: string, idx: number) => {
                Row() {
                  Text('•').fontSize(12).fontColor(colors(this.isDark).primary).margin({ right: 8 });
                  Text(item).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).layoutWeight(1);
                }.alignItems(VerticalAlign.Top).width('100%').padding({ left: 16, right: 16, top: 2 });
              }, (item: string, idx: number) => `spec-${idx}`)
            }
            // 示例 — 标题 + monospace 块
            Text($r('app.string.format_help_example')).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).margin({ top: 12, bottom: 4, left: 16 });
            if (this.detailFormat !== null) {
              Text(this.formatExampleRes(this.detailFormat)).fontSize(11)
                .fontColor(colors(this.isDark).onSurface)
                .padding(12).margin({ left: 16, right: 16 }).borderRadius(10)
                .backgroundColor(colors(this.isDark).surfaceContainer);
            }
            // 纯文本独有: AI 截图转换 Prompt (可复制) — 对齐 Android PLAIN 分支
            if (this.detailFormat !== null && this.detailFormat === ImportFormat.PLAIN) {
              Column() {
                Text($r('app.string.ai_prompt_title')).fontSize(13).fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).onPrimaryContainer);
                Text($r('app.string.ai_prompt_hint')).fontSize(11)
                  .fontColor(colors(this.isDark).onPrimaryContainer).margin({ top: 6 });
                Text($r('app.string.ai_prompt_text')).fontSize(10).lineHeight(14)
                  .fontColor(colors(this.isDark).onPrimaryContainer)
                  .padding(10).margin({ top: 8 }).borderRadius(10)
                  .backgroundColor(colors(this.isDark).surfaceContainer);
                Button($r('app.string.copy_prompt'))
                  .width('100%').height(40).borderRadius(14).margin({ top: 10 })
                  .backgroundColor(colors(this.isDark).primaryContainer)
                  .fontColor(colors(this.isDark).onPrimaryContainer)
                  .onClick(() => { this.copyAiPrompt(); })
              }
              .alignItems(HorizontalAlign.Start)
              .width('90%').padding(14).margin({ top: 12 }).borderRadius(16)
              .backgroundColor(colors(this.isDark).primaryContainer);
            }
          }
          .width('100%').alignItems(HorizontalAlign.Start)
        }
        .width('100%').constraintSize({ maxHeight: 420 }).scrollBar(BarState.Auto)
        .align(Alignment.Start);
        // 关闭按钮 — format_help_close
        Button($r('app.string.format_help_close'))
          .width('90%').height(40).borderRadius(14).margin(16)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .onClick(() => { this.detailFormat = null; });
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center)
    .onClick(() => { this.detailFormat = null; });
  }
  // ════════════════ 预览对话框(含指标卡+冲突列表) ════════════════
  @Builder
  PreviewDialog() {
    Column() {
      Column() {
        Text($r('app.string.import_preview_title')).fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        if (this.preview!.targetTableId === 0) {
          Text($r('app.string.import_new_table_hint')).fontSize(12).fontColor(colors(this.isDark).primary).padding({ left: 16, bottom: 8 });
        } else {
          Text($r('app.string.import_target_table', this.preview!.targetTableName)).fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, bottom: 8 });
        }

        // 指标卡行 — import_courses / import_conflicts / import_appendable
        Row({ space: 8 }) {
          this.MetricCard($r('app.string.import_courses'), `${this.preview!.courses.length}`,
            colors(this.isDark).primaryContainer, colors(this.isDark).onPrimaryContainer);
          if (this.preview!.targetTableId > 0) {
            this.MetricCard($r('app.string.import_conflicts'), `${this.preview!.conflicts.length}`,
              this.preview!.conflicts.length > 0 ? '#FFE1DE' : colors(this.isDark).secondaryContainer,
              this.preview!.conflicts.length > 0 ? '#8C1D18' : colors(this.isDark).onSecondaryContainer);
            this.MetricCard($r('app.string.import_appendable'), `${this.preview!.courses.length - this.preview!.conflicts.length}`,
              colors(this.isDark).tertiaryContainer, colors(this.isDark).onTertiaryContainer);
          }
        }.width('100%').padding({ left: 16, right: 16 });

        // 信息卡 — 表名/日期/建议 (import_table_name / import_start_date / import_suggestion)
        Column() {
          this.InfoRow($r('app.string.import_table_name'), this.preview!.sourceName);
          this.InfoRow($r('app.string.import_start_date'), this.preview!.startDate);
          if (this.preview!.targetTableId > 0) {
            this.InfoRow($r('app.string.import_suggestion'), this.preview!.conflicts.length === 0
              ? getContext(this).resourceManager.getStringSync($r('app.string.import_no_conflict'))
              : getContext(this).resourceManager.getStringSync($r('app.string.import_conflict_count', this.preview!.conflicts.length)));
          }
        }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
         .backgroundColor(colors(this.isDark).surfaceContainer);

        // 多地点提示 — 对齐 main: secondaryContainer 底, 最多 5 条 + 溢出行
        if (this.preview!.multiLocationWarnings.length > 0) {
          Column() {
            Text($r('app.string.import_multi_location_warning')).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.multiLocationWarnings.slice(0, 5), (w: string, idx: number) => {
              Text(`• ${w}`).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (w: string, idx: number) => `mlw-${idx}`);
            if (this.preview!.multiLocationWarnings.length > 5) {
              Text(getContext(this).resourceManager.getStringByNameSync('more_unexpanded', this.preview!.multiLocationWarnings.length - 5)).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
           .backgroundColor(colors(this.isDark).secondaryContainer);
        }

        // 冲突详情 — take(3) + import_conflict_more
        if (this.preview!.conflicts.length > 0) {
          Column() {
            Text($r('app.string.import_conflicts')).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.conflicts.slice(0, 3), (cf: CourseConflict, idx: number) => {
              Text(`• ${cf.incoming.courseName} ↔ ${cf.existing.courseName}（${this.localDay(cf.incoming.day)} ${this.conflictNodeLabel(cf.incoming)}）`)
                .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (cf: CourseConflict, idx: number) => `cf-${idx}-${cf.incoming.id}`);
            if (this.preview!.conflicts.length > 3) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.import_conflict_more', this.preview!.conflicts.length - 3))).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }

        // 丢弃的行 — 对齐 main: errorContainer 底 + 提示行 + 溢出 import_conflict_more
        if (this.preview!.droppedLines.length > 0) {
          Column() {
            Text(getContext(this).resourceManager.getStringByNameSync('import_dropped_title', this.preview!.droppedLines.length)).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onErrorContainer).margin({ bottom: 4 });
            Text($r('app.string.import_dropped_hint')).fontSize(11).fontColor(colors(this.isDark).onErrorContainer).margin({ top: 2 });
            ForEach(this.preview!.droppedLines.slice(0, 3), (line: string, idx: number) => {
              Text(line).fontSize(11).fontColor(colors(this.isDark).onErrorContainer).margin({ top: 2 });
            }, (line: string, idx: number) => `dropped-${idx}`);
            if (this.preview!.droppedLines.length > 3) {
              Text(getContext(this).resourceManager.getStringByNameSync('import_conflict_more', this.preview!.droppedLines.length - 3)).fontSize(11)
                .fontColor(colors(this.isDark).onErrorContainer).margin({ top: 2 });
            }
          }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
           .backgroundColor(colors(this.isDark).errorContainer);
        }

        // 提示 — 对齐 main: secondaryContainer 底 + 溢出 import_conflict_more
        if (this.preview!.warnings.length > 0) {
          Column() {
            Text($r('app.string.import_warnings_title')).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.warnings.slice(0, 4), (line: string, idx: number) => {
              Text(`• ${line}`).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (line: string, idx: number) => `warn-${idx}`);
            if (this.preview!.warnings.length > 4) {
              Text(getContext(this).resourceManager.getStringByNameSync('import_conflict_more', this.preview!.warnings.length - 4)).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
           .backgroundColor(colors(this.isDark).secondaryContainer);
        }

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
                .fontColor(colors(this.isDark).primary)
                .width('100%')
                .padding({ top: 4, bottom: 4 })
                .enabled(!this.loading)
                .onClick((): void => { if (this.onExportDiagnostics) { this.onExportDiagnostics(); } });
            }
          }.width('100%');
        }

        // 操作区 — 对齐 main: 目标表存在时两开关 + 取消/确认各半宽
        Column({ space: 8 }) {
          if (this.preview!.targetTableId > 0) {
            Row() {
              Column() {
                Text($r('app.string.import_backup_original')).fontSize(13).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.import_backup_original_sub')).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.backupOriginalToggle })
                .selectedColor(colors(this.isDark).primary)
                .enabled(!this.loading)
                .onChange((on: boolean) => { this.backupOriginalToggle = on; });
            }.width('100%').padding({ left: 16, right: 16 });
            Row() {
              Column() {
                Text($r('app.string.import_append_conflicts_option')).fontSize(13).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.import_append_conflicts_option_sub')).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.appendConflictsToggle })
                .selectedColor(colors(this.isDark).primary)
                .enabled(!this.loading)
                .onChange((on: boolean) => { this.appendConflictsToggle = on; });
            }.width('100%').padding({ left: 16, right: 16 });
          }
          Row({ space: 8 }) {
            Button($r('app.string.cancel'))
              .layoutWeight(1).height(42).borderRadius(14)
              .backgroundColor(colors(this.isDark).secondaryContainer)
              .fontColor(colors(this.isDark).onSecondaryContainer)
              .enabled(!this.loading)
              .onClick((): void => { this.dismissPreview(); });
            Button($r('app.string.import_confirm'))
              .layoutWeight(1).height(42).borderRadius(14)
              .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
              .enabled(!this.loading)
              .onClick((): void => { this.onPreviewConfirm(); });
          }.width('100%');
        }.padding(16);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center)
    .onClick(() => { this.dismissPreview(); });
  }

  private dismissPreview(): void {
    if (this.loading) return;
    if (this.externalResult !== null && this.onDismiss) {
      this.onDismiss();
    } else {
      this.preview = null;
    }
  }

  @Builder
  MetricCard(label: ResourceStr, value: string, bg: string, fg: string) {
    Column() {
      Text(label).fontSize(10).fontColor(fg);
      Text(value).fontSize(22).fontWeight(FontWeight.Bold).fontColor(fg).margin({ top: 2 });
    }.layoutWeight(1).padding({ top: 12, bottom: 12, left: 10, right: 10 })
     .borderRadius(16).backgroundColor(bg).alignItems(HorizontalAlign.Start);
  }

  /** Android PreviewInfoRow — 标签+值 */
  @Builder
  InfoRow(label: ResourceStr, value: string) {
    Column() {
      Text(label).fontSize(10).fontColor(colors(this.isDark).onSurfaceVariant);
      Text(value).fontSize(13).fontColor(colors(this.isDark).onSurface).margin({ top: 2 });
    }.alignItems(HorizontalAlign.Start).margin({ top: 4, bottom: 4 });
  }

  /** Android conflict 条目里的 shortNodeString — ownTime 显示时间,否则「N-M节」 */
  private conflictNodeLabel(c: CourseEntity): string {
    if (c.ownTime && (c.startTime ?? '') !== '' && (c.endTime ?? '') !== '') {
      return `${c.startTime}-${c.endTime}`;
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.course_period_range', c.startNode, c.startNode + c.step - 1));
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
      Column() {
        Text($r('app.string.import_confirm_title')).fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        Scroll() {
          Column() {
            // 课程数 — export_course_count
            Text(getContext(this).resourceManager.getStringSync($r('app.string.export_course_count', this.preview!.courses.length))).fontSize(13)
              .fontColor(colors(this.isDark).onSurface).padding({ left: 16, right: 16 });
            // 丢弃行 — error 色 + 前 3 条原文
            if (this.preview!.droppedLines.length > 0) {
              Column() {
                Text(getContext(this).resourceManager.getStringByNameSync('import_dropped_title', this.preview!.droppedLines.length)).fontSize(13)
                  .fontColor(colors(this.isDark).error);
                ForEach(this.preview!.droppedLines.slice(0, 3), (line: string, idx: number) => {
                  Text(line).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
                }, (line: string, idx: number) => `cfd-${idx}`);
              }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 16, right: 16, top: 4 });
            }
            // 解析警告 — 全量 bodySmall
            ForEach(this.preview!.warnings, (line: string, idx: number) => {
              Text(line).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, right: 16, top: 2 });
            }, (line: string, idx: number) => `cfw-${idx}`);
            // sg_asset 来源建议 — Android JwSourceSuggestions: 提示保留原始配置, 不直接覆盖确认值。
            if (this.sourceMetadata() !== null) {
              Column() {
                if (this.sourceAdapterName(this.sourceMetadata() as Record<string, Object>).length > 0) {
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_entry',
                    this.sourceAdapterName(this.sourceMetadata() as Record<string, Object>))))
                    .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                    .padding({ left: 16, right: 16, top: 4 });
                }
                if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultClassDuration') ||
                  this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultBreakDuration') ||
                  this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'firstDayOfWeek')) {
                  Text($r('app.string.jw_source_suggestions')).fontSize(11)
                    .fontColor(colors(this.isDark).onSurfaceVariant)
                    .padding({ left: 16, right: 16, top: 4 });
                  if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultClassDuration')) {
                    Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_class_minutes',
                      String(this.sourceConfigNumber(this.sourceMetadata() as Record<string, Object>, 'defaultClassDuration')))))
                      .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                      .padding({ left: 16, right: 16, top: 2 });
                  }
                  if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'defaultBreakDuration')) {
                    Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_break_minutes',
                      String(this.sourceConfigNumber(this.sourceMetadata() as Record<string, Object>, 'defaultBreakDuration')))))
                      .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                      .padding({ left: 16, right: 16, top: 2 });
                  }
                  if (this.sourceConfigHas(this.sourceMetadata() as Record<string, Object>, 'firstDayOfWeek')) {
                    Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_source_first_weekday', this.localDay(
                      this.sourceConfigNumber(this.sourceMetadata() as Record<string, Object>, 'firstDayOfWeek')))))
                      .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant)
                      .padding({ left: 16, right: 16, top: 2 });
                  }
                }
              }.alignItems(HorizontalAlign.Start).width('100%');
            }
            // body hint — import_confirm_body
            Text($r('app.string.import_confirm_body')).fontSize(12)
              .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, right: 16, top: 8 });
            // 表名 — import_table_name (showTableName=true 常开)
            Text($r('app.string.import_table_name')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
              .padding({ left: 16, top: 8 });
            TextInput({ text: this.confirmedTableName, placeholder: $r('app.string.edit_table_name') })
              .width('88%').fontSize(13).margin({ top: 4 })
              .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(10)
              .onChange((v: string) => { this.confirmedTableName = v; });
            // 日期 — DatePickerField (isError: confirmError 非空且空值/格式不合)
            Column() {
              DatePickerField({
                value: $confirmedStartDate,
                label: getContext(this).resourceManager.getStringSync($r('app.string.import_week_start')),
                isError: this.dateIsError(),
                isDark: this.isDark
              })
            }.width('100%').padding({ left: 16, right: 16, top: 8 });
            // 错误行 — confirmError(校验链) 与 errorMsg(落库失败) 都要可见
            if (this.confirmError !== '') {
              Text(this.confirmError).fontSize(12).fontColor(colors(this.isDark).error).padding({ left: 16, right: 16, top: 8 });
            }
            if (this.errorMsg !== '') {
              Text(this.errorMsg).fontSize(12).fontColor(colors(this.isDark).error).padding({ left: 16, right: 16, top: 4 });
            }
            // 节次时间 — TimeSlotEditor (手动/自动/绑定, 写回 confirmedTimeJson)
            Scroll() {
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
            }.constraintSize({ maxHeight: 320 }).width('100%').scrollBar(BarState.Off)
              .padding({ left: 16, right: 16 });
          }.width('100%');
        }.width('100%').constraintSize({ maxHeight: 420 });
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.import_confirm')),
            confirmEnabled: !this.loading,
            onConfirm: (): void => { this.confirmOnConfirm(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { if (!this.loading) { this.preview = null; } },
            isDark: this.isDark
          })
        }.width('100%').padding(16);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center)
    .onClick(() => { if (!this.loading) { this.preview = null; } });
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
      this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required', missing));
      return;
    }
    for (const r of effective) {
      if (r.start.trim().length === 0 || r.end.trim().length === 0) {
        this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required', r.node));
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
      await applyNewTableImport(getContext(this), p, this.confirmedStartDate, this.confirmedTableName, this.confirmedTimeJson, this.confirmedSmartConfigJson, this.confirmedBindPeriodTableId);
    } catch (e) {
      console.error('ImportSheet: applyNewTableImport failed', e);
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed', e instanceof Error ? e.message : String(e)));
    } finally { this.loading = false; }
  }

  // ════ 纯作息导入命名框(对齐 Android pure-period 分支) ════
  @Builder
  PurePeriodDialog() {
    Column() {
      Column() {
        Text($r('app.string.period_table_import_title')).fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        Text($r('app.string.period_table_import_body')).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, right: 16 });
        TextInput({ text: this.purePeriodName, placeholder: $r('app.string.period_table_name_label') })
          .width('88%').fontSize(13).margin({ top: 12 })
          .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(10)
          .onChange((v: string) => { this.purePeriodName = v; });
        if (this.pureNameTaken()) {
          Text($r('app.string.period_table_name_taken')).fontSize(11).fontColor(colors(this.isDark).error)
            .padding({ left: 16, top: 4 });
        }
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.period_table_import_confirm')),
            confirmEnabled: !this.loading && this.purePeriodName.trim().length > 0 && !this.pureNameTaken(),
            onConfirm: (): void => {
              if (this.loading) { return; }
              this.loading = true;
              this.applyPurePeriodImport()
                .catch((e: Object) => {
                  console.error('ImportSheet: applyPurePeriodImport failed', e);
                  this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_failed', e instanceof Error ? e.message : String(e)));
                })
                .then(() => { this.loading = false; });
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { if (!this.loading) { this.preview = null; } },
            isDark: this.isDark
          })
        }.width('100%').padding(16);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center)
    .onClick(() => { if (!this.loading) { this.preview = null; } });
  }

  // ════ 从现有课表加课源表选择框(对齐 Android showExistingTables) ════
  @Builder
  ExistingTablesDialog() {
    Column() {
      Column() {
        Text($r('app.string.add_course_from_existing')).fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        Scroll() {
          Column() {
            if (this.existingSources.length === 0) {
              Text($r('app.string.add_course_no_source')).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant).padding(16);
            }
            ForEach(this.existingSources, (t: TimeTableEntity, idx: number) => {
              Text(t.name).fontSize(14).fontColor(colors(this.isDark).primary)
                .width('100%').textAlign(TextAlign.Start)
                .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                .enabled(!this.loading)
                .onClick((): void => { this.importFromExisting(t.id); });
            }, (t: TimeTableEntity) => `src-${t.id}`);
          }.width('100%')
        }.constraintSize({ maxHeight: 380 }).width('100%').scrollBar(BarState.Off);
        Column() {
          Button(getContext(this).resourceManager.getStringSync($r('app.string.cancel')))
            .width('100%').height(42).borderRadius(14)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .onClick((): void => { this.showExistingTables = false; });
        }.width('100%').padding(16);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center);
  }
}

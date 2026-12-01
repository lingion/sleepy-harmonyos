/**
 * ImportSheet — 导入课表弹窗 (对齐 Android ImportSheet.kt 911L)
 * 功能：教务直连 / 文本导入 / 文件导入 / 预览(含冲突检测) / 三模式导入确认 / 节次时间编辑
 */
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { UndoManager } from '../model/UndoManager';
import { DateUtils } from '../utils/DateUtils';
import { TimeTableUtils, parseTimeSlotRows, parseNodes, firstMissingCourseNode, mergeMostComplete } from '../utils/TimeTableUtils';
import { conflicts as policyConflicts, selectIncoming, timeJsonForAppend } from '../utils/CourseImportPolicy';
import { daysExceedingTwoLanes } from './ConflictLayout';
import { remapImportedGroups } from '../utils/ImportGroupPolicy';
import { validateSchedule } from '../model/EffectivePeriodResolver';
import { WakeUpColorScheme, SleepyThemeContext, colors } from '../theme/Theme';
import { parseSchedule, ParseResult } from '../parser/ScheduleParser';
import { ParsedPeriodTable } from '../parser/SleepyNativeParser';
import { CourseSelectionSheet, CourseSelectionResult } from './CourseSelectionSheet';
import { ImportDraftSheet, ImportDraftItem } from './ImportDraftSheet';
import { picker, fileIo } from '@kit.CoreFileKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { router } from '@kit.ArkUI';
import { JwImportDraftCodec, JwImportDraftSnapshot } from '../jw/JwImportDraft';
import { ImportDraftEntity } from '../model/ImportDraftData';

/** 导入模式 — 对齐 Android ImportApplyMode (五模式) */
enum ImportApplyMode { NEW_TABLE, REPLACE_CURRENT, APPEND_NON_CONFLICT, APPEND_AS_NEW, APPEND_ALL }

/**
 * 导入格式标识 — 对齐 Android ImportSheet.kt ImportFormat,
 * 对应"支持格式"列表的 6 行, 详情弹窗按它取文案。
 */
enum ImportFormat { WAKEUP_SHARE, WAKEUP_JSON, ICS, CSV, HTML, PLAIN }

/**
 * 星期集合工具 — Kotlin Set<Int> 的 ArkTS 对应物 (元素唯一, 排序后逐位比即集合等值/差集)。
 * 导入五模式的超层提示需要: 等值 (AppendNonConflict 逐候选试探) / 差集 (kept 提示取新恶化天)。
 */
function sameDaySet(a: number[], b: number[]): boolean {
  if (a.length !== b.length) { return false; }
  const sa: number[] = a.slice().sort((x: number, y: number): number => x - y);
  const sb: number[] = b.slice().sort((x: number, y: number): number => x - y);
  for (let i = 0; i < sa.length; i++) {
    if (sa[i] !== sb[i]) { return false; }
  }
  return true;
}

function daySetMinus(a: number[], b: number[]): number[] {
  return a.filter((d: number): boolean => !b.includes(d));
}

/** 天号 → 本地化星期名, " / " 拼接 — Android ImportSheet.kt dayNames(L1766-1767) 对应物 */
function dayNamesOf(days: number[], names: string[]): string {
  return days.slice().sort((x: number, y: number): number => x - y)
    .map((d: number): string => (d >= 1 && d <= names.length) ? names[d - 1] : '')
    .join(' / ');
}

/** 课程冲突 */
interface CourseConflict { incoming: CourseEntity; existing: CourseEntity; }

interface ImportPreview {
  courses: CourseEntity[];
  sourceName: string;
  timeJson: string;
  startDate: string;
  /** 目标课表 id；0 = 无课表(仅允许新建) */
  targetTableId: number;
  targetTableName: string;
  conflicts: CourseConflict[];
  /** sleepy-v1: 解析端声明的总周数；0 = 未声明 */
  maxWeek: number;
  /** sleepy-v1: groupId 已由解析端权威生成，落库必须绕过再分配 */
  groupIdsAuthoritative: boolean;
  /** sleepy-v1: P 区块解析出的独立时间节次表 */
  periodTable: ParsedPeriodTable | null;
  /** sleepy-v1: 导入来源描述 JSON */
  importSourceJson: string;
  /** sleepy-v1: 按日期生效的组合作息 JSON */
  comboScheduleJson: string;
  /** sleepy-v1: 教务学校来源 JSON */
  jwSchoolSourceJson: string;
  /** 防呆：输入里非空但没解析成功的行 */
  droppedLines: string[];
  /** 表级提示 */
  warnings: string[];
  /** 合并后的节次数 */
  nodesPerDay: number;
  /** 目标课表绑定的共享作息表 id；null = 未绑定 */
  boundPeriodTableId: number | null;
}

/** 导入时新生成的 groupId — 等同 java.util.UUID.randomUUID() */
function randomUUIDForImport(): string {
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c: string): string => {
    const r: number = Math.random() * 16 | 0;
    return (c === 'x' ? r : (r & 0x3 | 0x8)).toString(16);
  });
}

@Component
export struct ImportSheet {
  @Prop visible: boolean = false;
  @State textExpanded: boolean = false;
  @State inputText: string = '';
  /** 格式详情弹窗当前展示的格式 — 对齐 Android detailFormat (null = 关闭) */
  @State detailFormat: ImportFormat | null = null;
  /** 草稿箱开关 — 对齐 Android showDrafts */
  @State showDrafts: boolean = false;
  /** 草稿列表 — 对齐 Android drafts (MainActivity observeAll 订阅) */
  @State drafts: ImportDraftItem[] = [];
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State preview: ImportPreview | null = null;
  /** 二次确认对话框(选完模式后弹出,可编辑表名/日期/节次) */
  @State pendingMode: ImportApplyMode = ImportApplyMode.NEW_TABLE;
  @State showConfirm: boolean = false;
  @State confirmedStartDate: string = '';
  @State confirmedTableName: string = '';
  @State confirmedTimeRows: TimeSlotRow[] = [];
  @State confirmError: string = '';
  /**
   * 加课模式 — 对齐 Android AddTableScreen.addingCourses。
   * true = 向已有课表加课, 解析后先逐组勾选; false = 新建课表, 直接进预览。
   * 当前鸿蒙端没有加课入口, ManagementPage 保持 false(新建课表语义)。
   */
  @Prop addingCourses: boolean = false;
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

  private resetState(): void {
    this.inputText = '';
    this.errorMsg = '';
    this.preview = null;
    this.confirmedStartDate = '';
    this.confirmedTableName = '';
    this.confirmedTimeRows = [];
    this.confirmError = '';
    this.textExpanded = false;
    this.loading = false;
    this.showConfirm = false;
    this.detailFormat = null;
    this.pendingSelection = null;
    this.pendingSelectionCourses = [];
    this.showCourseSelection = false;
  }

  aboutToAppear(): void {
    try { this.resetState(); } catch (e) { console.error(`[ImportSheet] aboutToAppear failed: ${e}`); }
    if (this.externalText.trim().length > 0) {
      // 页面创建时就带着外部文本(@Watch 不触发初始值, 这里补一次) → 直接解析进导入预览
      this.buildPreview(this.externalText);
    }
    this.reloadDrafts();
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
      const result = parseSchedule(text, 0, '#FF6750A4');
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
    this.showCourseSelection = false;
    const staged: ParseResult | null = this.pendingSelection;
    this.pendingSelection = null;
    if (staged === null) {
      return;
    }
    if (result.courses.length === 0) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_selection_empty'));
      return;
    }
    await this.commitPreview(this.withCourses(staged, result.courses));
  }

  /** 勾选界面关闭 → 丢弃暂存, 不进预览(对齐 Android pendingSelection = null) */
  private onCourseSelectionDismissed(): void {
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
   * 构建预览(含冲突检测) — 对齐 Android buildImportPreview(parseResult, tableId, context)。
   *
   * Android 的 preview 携带整个 parseResult, 落库时再取 maxWeek / groupIdsAuthoritative /
   * periodTable / importSourceJson 等字段。这里把同样的字段摊平进 ImportPreview。
   *
   * 作息合并口径(Android CourseImportPolicy.timeJsonForAppend):
   *   - 目标表绑定了共享作息表 → 共享表原样不动
   *   - 否则 → 合并目标表作息与导入源作息, 取更完整的一份
   */
  private async commitPreview(result: ParseResult): Promise<void> {
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));

      const def = await repo.getDefaultTable();
      const targetTableId: number = def?.id ?? 0;
      const targetTableName: string = def?.name ?? getContext(this).resourceManager.getStringSync($r('app.string.manage_current_table'));

      // 有效作息: 目标表绑了共享作息表就用共享表的, 否则用兼容列
      const bound = targetTableId > 0 ? await repo.effectivePeriodTable(targetTableId) : null;
      const effectiveTimeJson: string = bound !== null
        ? bound.timeJson
        : (def?.timeJson ?? '');
      const effectiveNodesPerDay: number = bound !== null ? bound.nodesPerDay : (def?.nodesPerDay ?? 12);

      // 导入源声明的节次数与课程实际占用的最大节次, 取大
      const importedNodes: number = result.nodesPerDay ?? 0;
      let courseMaxNode: number = 0;
      for (const c of result.courses) {
        const end: number = c.startNode + c.step - 1;
        if (end > courseMaxNode) courseMaxNode = end;
      }
      const requiredNodes: number = Math.max(importedNodes, courseMaxNode);
      const mergedTimeJson: string = timeJsonForAppend(
        effectiveTimeJson, result.timeJson ?? '', requiredNodes, bound !== null);

      // 冲突检测(仅当有目标课表时) — 用合并后的作息判定, 与落库口径一致
      let conflicts: CourseConflict[] = [];
      if (targetTableId > 0) {
        const existing: CourseEntity[] = await repo.getCourses(targetTableId);
        conflicts = result.courses.map((incoming: CourseEntity): CourseConflict | null => {
          for (const ex of existing) {
            if (policyConflicts(incoming, ex, mergedTimeJson)) return { incoming, existing: ex };
          }
          return null;
        }).filter((c: CourseConflict | null): boolean => c !== null) as CourseConflict[];
      }

      // 多地点提示(issue#22): 同 groupId 的课有 ≥2 个不同地点时给一句提示
      const multiLocationWarnings: string[] = this.collectMultiLocationWarnings(result.courses);

      // Android: startDate.ifBlank { existingTable?.startDate ?: LocalDate.now() }
      const importedDate: string = result.startDate
        || (def && def.startDate ? def.startDate : DateUtils.fullDate(new Date()));
      this.preview = {
        courses: result.courses,
        sourceName: result.tableName || getContext(this).resourceManager.getStringSync($r('app.string.cmp_source_name_fallback')),
        timeJson: mergedTimeJson.length > 0 ? mergedTimeJson : TimeTableUtils.DEFAULT_TIME_JSON,
        startDate: importedDate,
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
        warnings: (result.warnings ?? []).concat(multiLocationWarnings),
        nodesPerDay: Math.max(effectiveNodesPerDay, requiredNodes),
        boundPeriodTableId: bound !== null ? bound.id : null
      };
      this.confirmedStartDate = importedDate;
      // Android: tableName.ifBlank { existingTable?.name ?: 默认 }
      this.confirmedTableName = result.tableName || (def?.name ?? getContext(this).resourceManager.getStringSync($r('app.string.default_table_name')));
      this.confirmedTimeRows = parseTimeSlotRows(this.preview.timeJson);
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
      options.fileSuffixFilters = ['.json', '.ics', '.csv', '.txt'];
      options.maxSelectNumber = 1;
      const uris: string[] = await new picker.DocumentViewPicker(getContext(this)).select(options);
      if (uris.length === 0) return;
      const text: string = fileIo.readTextSync(uris[0]);
      this.inputText = text;
      this.textExpanded = true;
      await this.buildPreview(text);
    } catch (e) {
      console.error('ImportSheet: importFile failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
    } finally { this.loading = false; }
  }

  // ════════════════ 导入草稿箱 — 对齐 Android ImportSheet 草稿入口 + MainActivity 装配 ════════════════

  /** 载入草稿列表 — 对齐 Android MainActivity: observeAll → JwImportDraftCodec.fromJson 映射 */
  async reloadDrafts(): Promise<void> {
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      const entities: ImportDraftEntity[] = await repo.getAllImportDrafts();
      const items: ImportDraftItem[] = [];
      const coursesLabel: string =
        getContext(this).resourceManager.getStringSync($r('app.string.import_courses'));
      for (const entity of entities) {
        const snapshot: JwImportDraftSnapshot | null = JwImportDraftCodec.fromJson(entity.payloadJson);
        if (snapshot === null) {
          continue;
        }
        const item: ImportDraftItem = {
          id: entity.id,
          name: snapshot.tableName.trim().length > 0 ? snapshot.tableName : snapshot.school.name,
          details: `${snapshot.courses.length} ${coursesLabel}`
        };
        items.push(item);
      }
      this.drafts = items;
    } catch (e) {
      console.error('ImportSheet: reloadDrafts failed', e);
    }
  }

  /** 恢复草稿 — 对齐 Android onRestoreDraft: 带 EXTRA_DRAFT_ID 进教务导入流程 */
  private restoreDraft(id: string): void {
    this.showDrafts = false;
    if (this.onDismiss) this.onDismiss();
    router.pushUrl({ url: 'pages/imports/JwImportPage', params: { draftId: id } });
  }

  /** 删除草稿 — 对齐 Android onDeleteDraft */
  private async deleteDraft(id: string): Promise<void> {
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      await repo.deleteImportDraft(id);
      await this.reloadDrafts();
    } catch (e) {
      console.error('ImportSheet: deleteDraft failed', e);
    }
  }

  /** 用户在预览框选了模式 → 弹二次确认 */
  private chooseMode(mode: ImportApplyMode): void {
    this.pendingMode = mode;
    this.showConfirm = true;
  }

  /**
   * 确认对话框校验 + 执行导入 — 对齐 Android ImportConfirmDialog.onConfirm + applyImportPreview。
   *
   * 五种模式(对齐 Android applyImportPreview):
   *   - NEW_TABLE          → applyNewTableImport: 新建课表, 可带作息表, 保留来源元数据
   *   - REPLACE_CURRENT    → 覆盖目标表的课程, 保留课表自身设置
   *   - APPEND_NON_CONFLICT → applyAppendImport(false): 只加不冲突的, 并扩展目标表作息
   *   - APPEND_AS_NEW      → applyAppendAsNewImport: 当前表老课+无冲突导入课合并进新课表
   *   - APPEND_ALL         → applyAppendImport(true): 冲突/闸门全部放行, 冲突课也入库
   */
  async applyImport(): Promise<void> {
    // 校验 — 文案对齐 strings.xml
    if (!this.confirmedStartDate.trim()) { this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.import_start_date_required')); return; }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(this.confirmedStartDate)) { this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.start_date_format')); return; }
    const emptyRow: TimeSlotRow | undefined = this.confirmedTimeRows.find(
      (r: TimeSlotRow): boolean => r.start.trim() === '' || r.end.trim() === '');
    if (emptyRow) { this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_required', emptyRow.node)); return; }
    const invalidRow: TimeSlotRow | undefined = this.confirmedTimeRows.find(
      (r: TimeSlotRow): boolean => !/^\d{2}:\d{2}$/.test(r.start) || !/^\d{2}:\d{2}$/.test(r.end) || r.start >= r.end);
    if (invalidRow) { this.confirmError = getContext(this).resourceManager.getStringSync($r('app.string.slot_time_invalid', invalidRow.node)); return; }
    this.confirmError = '';

    if (!this.preview) return;
    this.loading = true;
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      const timeJson: string = TimeTableUtils.buildTimeJsonFromRows(this.confirmedTimeRows);
      const p = this.preview;

      // 纯作息导入(只有作息没有课程): 只建一张作息表, 不建空课表
      if (p.courses.length === 0 && p.periodTable !== null) {
        await this.applyPurePeriodImport(repo, p);
        if (this.onImported) this.onImported();
        this.preview = null;
        this.showConfirm = false;
        return;
      }

      if (this.pendingMode === ImportApplyMode.REPLACE_CURRENT) {
        // Android ReplaceCurrent: name = confirmedTableName.ifBlank { parseResult.tableName }
        const existing = await repo.getTable(p.targetTableId);
        if (existing) {
          existing.name = this.confirmedTableName.trim() || p.sourceName;
          existing.startDate = this.confirmedStartDate;
          existing.timeJson = timeJson;
          existing.nodesPerDay = Math.max(existing.nodesPerDay, p.nodesPerDay);
          await repo.updateTable(existing);
        }
        const tagged = p.courses.map((c: CourseEntity): CourseEntity => { c.tableId = p.targetTableId; return c; });
        await repo.replaceCourses(p.targetTableId, tagged, p.groupIdsAuthoritative);
      } else if (this.pendingMode === ImportApplyMode.NEW_TABLE) {
        await this.applyNewTableImport(repo, p, timeJson);
      } else if (this.pendingMode === ImportApplyMode.APPEND_AS_NEW) {
        // Android AppendAsNew: 当前课表 + 导入数据合并 → 新课表(用户命名), 完成后切为默认表
        await this.applyAppendAsNewImport(repo, p, timeJson);
      } else { // APPEND_NON_CONFLICT / APPEND_ALL
        // Android AppendAll: 冲突/闸门全部放行 — 冲突课也一并追加进当前课表
        await this.applyAppendImport(repo, p, timeJson, this.pendingMode === ImportApplyMode.APPEND_ALL);
      }
      if (this.onImported) this.onImported();
      this.preview = null;
      this.showConfirm = false;
    } catch (e) {
      console.error('ImportSheet: applyImport failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
    } finally { this.loading = false; }
  }

  /**
   * 纯作息导入 — 对齐 Android applyPurePeriodImport。
   * 只有作息没有课程时, 只建一张作息表, 不建一张空课表。
   */
  private async applyPurePeriodImport(repo: ScheduleRepository, p: ImportPreview): Promise<void> {
    // 全程 UndoManager 批内 = 单撤回单元 — 对齐 Android applyPurePeriodImport
    // 的 beginBatch/endBatch(finally 保证异常路径也退出批)。
    UndoManager.beginBatch();
    try {
      const pt: ParsedPeriodTable = p.periodTable as ParsedPeriodTable;
      const courseNames: string[] = (await repo.getAllTables()).map((t: TimeTableEntity): string => t.name);
      const periodNames: string[] = (await repo.getAllPeriodTables()).map((t: PeriodTableEntity): string => t.name);
      const unique: string = this.uniqueName(pt.name || getContext(this).resourceManager.getStringSync($r('app.string.cmp_pure_period_name_fallback')), courseNames.concat(periodNames));
      await repo.insertPeriodTable(new PeriodTableEntity({
        name: unique,
        nodesPerDay: Math.max(pt.nodesPerDay, 1),
        timeJson: pt.timeJson,
        comboScheduleJson: this.usableComboScheduleJson(pt.timeJson, p.comboScheduleJson)
      }));
    } finally {
      UndoManager.endBatch();
    }
  }

  /**
   * 导入为新课表 — 对齐 Android applyNewTableImport。
   *
   * 关键口径:
   *   - maxWeek = max(解析端声明, 课程最大结束周), 缺省 20
   *   - nodesPerDay = 确认后的作息行数
   *   - importSourceJson / jwSchoolSourceJson 落到新表
   *   - P 区块的作息表单独建一张并绑到新表
   *   - groupIdsAuthoritative 时保留解析端分区, 不按课名归并
   */
  private async applyNewTableImport(repo: ScheduleRepository, p: ImportPreview, timeJson: string): Promise<void> {
    const base = p.targetTableId > 0 ? await repo.getTable(p.targetTableId) : null;
    const tables = await repo.getAllTables();
    const periodTables = await repo.getAllPeriodTables();

    // 节次数 = 确认后的作息行数(Android: parseTimeSlotRows(confirmedTimeJson).maxOfOrNull { it.node })
    const rows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
    let nodes: number = 0;
    for (const r of rows) {
      if (r.node > nodes) nodes = r.node;
    }
    if (nodes <= 0) nodes = Math.max(p.nodesPerDay, 1);

    // 总周数 = max(解析端声明, 课程最大结束周), 缺省 20
    let courseMaxEndWeek: number = 0;
    for (const c of p.courses) {
      if (c.endWeek > courseMaxEndWeek) courseMaxEndWeek = c.endWeek;
    }
    const maxWeek: number = Math.max(p.maxWeek, courseMaxEndWeek, base ? base.maxWeek : 20);

    const tableName: string = this.confirmedTableName.trim() || getContext(this).resourceManager.getStringSync($r('app.string.default_table_name'));
    const t = new TimeTableEntity({
      name: this.uniqueName(tableName, tables.map((x: TimeTableEntity): string => x.name)
        .concat(periodTables.map((x: PeriodTableEntity): string => x.name))),
      startDate: this.confirmedStartDate,
      maxWeek: maxWeek,
      nodesPerDay: nodes,
      timeJson,
      color: base ? base.color : '#FF6750A4',
      isDefault: false,
      importSourceJson: p.importSourceJson,
      jwSchoolSourceJson: p.jwSchoolSourceJson
    });

    // P 区块的作息表: 单独建一张并绑定到新课表
    let periodTableId: number | null = null;
    if (p.periodTable !== null) {
      const pt: ParsedPeriodTable = p.periodTable;
      const periodName: string = pt.name.trim().length > 0 ? pt.name : tableName;
      const created: number = await repo.insertPeriodTable(new PeriodTableEntity({
        name: this.uniqueName(periodName, tables.map((x: TimeTableEntity): string => x.name)
          .concat(periodTables.map((x: PeriodTableEntity): string => x.name))),
        nodesPerDay: nodes,
        timeJson,
        comboScheduleJson: this.usableComboScheduleJson(timeJson, p.comboScheduleJson)
      }));
      periodTableId = created;
      t.periodTableId = created;
    }

    const newId = await repo.insertTable(t);
    const tagged = p.courses.map((c: CourseEntity): CourseEntity => { c.tableId = newId; return c; });
    // 权威分区走 insertCoursesKeepingGroups, 不再按课名归并
    if (p.groupIdsAuthoritative) {
      await repo.insertCoursesKeepingGroups(tagged);
    } else {
      await repo.insertCourses(tagged);
    }
    await repo.setDefault(newId);
  }

  /**
   * 追加到目标课表 — 对齐 Android applyImportPreview 的 AppendNonConflict / AppendAll 两分支。
   *
   * appendConflicts=false → 只加不冲突的课程; 目标表没绑共享作息表时, 作息扩展到能容纳所有导入课程。
   * appendConflicts=true (AppendAll) → 冲突/闸门全部放行, 冲突课也入库(用户明确要的就是全部)。
   */
  private async applyAppendImport(repo: ScheduleRepository, p: ImportPreview,
    confirmedTimeJson: string, appendConflicts: boolean): Promise<void> {
    const existing = await repo.getCourses(p.targetTableId);
    const clean: CourseEntity[] = selectIncoming(p.courses, existing, appendConflicts, confirmedTimeJson);
    if (clean.length === 0) {
      // Android AppendAll 空输入报 import_content_empty; AppendNonConflict 报 import_all_conflict
      if (appendConflicts) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_content_empty'));
      } else {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_all_conflict'));
      }
      return;
    }
    if (!appendConflicts) {
      // Android v7.10.16x 三层闸门相对判定 (feature HEAD ImportSheet.kt L1621-1637):
      // 绝对判定会把目标表已有超层天上的无辜候选全剔 → 误报全冲突; 相对判定只剔
      // 「让某天新超 2 层」的候选 (因它而恶化才拦), 原表已有超层不再连坐。
      // ArkTS 无 CourseEntity 结构化 equals — Kotlin 的 daysExceedingTwoLanes(existing + cand)
      // 集合等值比较用逐候选试探等价实现 (survivors 与 clean 共享引用, 丢弃差集按引用判)。
      const beforeDays: number[] = daysExceedingTwoLanes(existing);
      const survivors: CourseEntity[] = [];
      for (const cand of clean) {
        const afterDays: number[] = daysExceedingTwoLanes(existing.concat([cand]));
        if (sameDaySet(beforeDays, afterDays) === false) { continue; }
        survivors.push(cand);
      }
      if (survivors.length === 0) {
        // Android: survivors 空 → import_all_conflict 返回 (与首查空集同报)
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.import_all_conflict'));
        return;
      }
      if (survivors.length < clean.length) {
        // Android conflictDaysBetween = (clean 与 survivors 引用差集) 的 day 集合 → dropped 提示
        const dropped: CourseEntity[] = clean.filter((c: CourseEntity): boolean => !survivors.includes(c));
        const droppedDays: number[] = dropped.map((c: CourseEntity): number => c.day);
        this.errorMsg = getContext(this).resourceManager.getStringSync(
          $r('app.string.import_three_layers_dropped'), dayNamesOf(droppedDays,
            getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id)));
      }
    }
    const target = await repo.getTable(p.targetTableId);
    if (target === null) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.cmp_target_table_missing'));
      return;
    }
    const bound = await repo.effectivePeriodTable(p.targetTableId);
    const effectiveTimeJson: string = bound !== null ? bound.timeJson : target.timeJson;

    // 扩展后的作息: 目标表没绑共享作息表才写回兼容列
    let maxNode: number = 0;
    for (const r of parseNodes(confirmedTimeJson)) {
      if (r.node > maxNode) maxNode = r.node;
    }
    let courseMaxNode: number = 0;
    for (const c of clean) {
      const end: number = c.startNode + c.step - 1;
      if (end > courseMaxNode) courseMaxNode = end;
    }
    const requiredNodes: number = Math.max(p.nodesPerDay, courseMaxNode);
    const extended: string = timeJsonForAppend(effectiveTimeJson, p.timeJson, requiredNodes, bound !== null);

    // 所有导入课程都要有对应的作息行, 否则拒绝导入
    const missingNode: number | null = firstMissingCourseNode(clean, parseTimeSlotRows(extended));
    if (missingNode !== null) {
      this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.cmp_missing_node_time', missingNode));
      return;
    }

    // 导入进来的组不能和目标表里已有的组合并
    const remapped: CourseEntity[] = remapImportedGroups(clean, randomUUIDForImport);
    const tagged = remapped.map((c: CourseEntity): CourseEntity => { c.tableId = p.targetTableId; return c; });
    if (p.groupIdsAuthoritative) {
      await repo.insertCoursesKeepingGroups(tagged);
    } else {
      await repo.insertCourses(tagged);
    }

    // 更新目标课表的周数与作息(绑定共享作息表时不动共享表)
    if (bound === null) {
      let maxWeek: number = target.maxWeek;
      for (const c of clean) {
        if (c.endWeek > maxWeek) maxWeek = c.endWeek;
      }
      target.maxWeek = maxWeek;
      target.timeJson = extended;
      target.nodesPerDay = Math.max(maxNode, requiredNodes);
      await repo.updateTable(target);
    }
  }

  /**
   * 追加为新课表 — 对齐 Android applyImportPreview 的 AppendAsNew 分支。
   *
   * 当前课表老课 + 无冲突导入课 合并存入一张新课表(用户命名), 完成后切为默认表:
   *   - maxWeek = 解析端声明 > 0 ? 声明值 : 老表 maxWeek(缺省 20) — Android 同公式
   *   - 节次数 = 确认后的作息行数(缺省老表/12)
   *   - 新表不带来源元数据、不建作息表(Android AppendAsNew 不做这两件事)
   *   - 冲突导入课被过滤, 老课全量保留 — 合并是新建课表, 用户明确要的就是并集
   *   - groupId: 权威分区 → insertCoursesKeepingGroups 保组; 否则 insertCourses 按课名归并
   */
  private async applyAppendAsNewImport(repo: ScheduleRepository, p: ImportPreview,
    confirmedTimeJson: string): Promise<void> {
    const base = p.targetTableId > 0 ? await repo.getTable(p.targetTableId) : null;
    const existing: CourseEntity[] = base !== null ? await repo.getCourses(base.id) : [];

    // Android v7.10.16k: 确认作息优先, 为空白时 mergeMostComplete 兜底 (恒产 1 行以上)。
    const mergedTimeJson: string = confirmedTimeJson.trim().length > 0 ? confirmedTimeJson : mergeMostComplete(base !== null ? base.timeJson : '', p.timeJson, p.nodesPerDay);

    // Android cleanIncoming: 只滤冲突, 不做三层闸门剔除(Android v7.10.16j 同规, 闸门只提示)
    const clean: CourseEntity[] = selectIncoming(p.courses, existing, false, confirmedTimeJson);

    // Android AppendAsNew (L1702-1713): 三层闸门 before/after 集合对比只提示不剔除。
    const beforeDays: number[] = daysExceedingTwoLanes(existing);
    const afterDays: number[] = daysExceedingTwoLanes(existing.concat(clean));
    if (!sameDaySet(beforeDays, afterDays)) {
      const newBadDays: number[] = daySetMinus(afterDays, beforeDays);
      this.errorMsg = getContext(this).resourceManager.getStringSync(
        $r('app.string.import_three_layers_kept'), dayNamesOf(newBadDays,
          getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id)));
    }

    const tables = await repo.getAllTables();
    const periodTables = await repo.getAllPeriodTables();
    const rows: TimeSlotRow[] = parseTimeSlotRows(mergedTimeJson);
    // Android: nodesPerDay = 作息行数, 空则 base 缺省 12 (feature HEAD L1686)
    let nodes: number = rows.length;
    if (nodes <= 0) {
      nodes = base !== null ? base.nodesPerDay : 12;
    }
    // Android: maxWeek = if (incoming.maxWeek > 0) incoming.maxWeek else base?.maxWeek ?: 20
    const maxWeek: number = p.maxWeek > 0 ? p.maxWeek : (base !== null ? base.maxWeek : 20);

    const tableName: string = this.confirmedTableName.trim()
      || getContext(this).resourceManager.getStringSync($r('app.string.default_table_name'));
    const t = new TimeTableEntity({
      name: this.uniqueName(tableName, tables.map((x: TimeTableEntity): string => x.name)
        .concat(periodTables.map((x: PeriodTableEntity): string => x.name))),
      startDate: this.confirmedStartDate,
      maxWeek: maxWeek,
      nodesPerDay: nodes,
      timeJson: mergedTimeJson,
      color: base ? base.color : '#FF6750A4',
      isDefault: false
    });

    const newId = await repo.insertTable(t);
    // 当前课表原课 + 导入课程合并导入新课表(Android 全量合并入库, 老课全量保留)
    // 注意: 老课重插必须置 id=0 重新分配行号(对齐 Android copy(id = 0, tableId = newTableId))
    const oldTagged: CourseEntity[] = existing.map((c: CourseEntity): CourseEntity => {
      const tagged: CourseEntity = new CourseEntity({
        id: 0, groupId: c.groupId, tableId: newId, courseName: c.courseName,
        teacher: c.teacher, room: c.room, note: c.note, alias: c.alias, day: c.day,
        startNode: c.startNode, step: c.step, startWeek: c.startWeek, endWeek: c.endWeek,
        type: c.type, color: c.color, colorMode: c.colorMode, ownTime: c.ownTime,
        isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
        startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level,
        fixedDate: c.fixedDate
      });
      return tagged;
    });
    const cleanTagged: CourseEntity[] = clean.map((c: CourseEntity): CourseEntity => {
      const tagged: CourseEntity = new CourseEntity({
        id: 0, groupId: c.groupId, tableId: newId, courseName: c.courseName,
        teacher: c.teacher, room: c.room, note: c.note, alias: c.alias, day: c.day,
        startNode: c.startNode, step: c.step, startWeek: c.startWeek, endWeek: c.endWeek,
        type: c.type, color: c.color, colorMode: c.colorMode, ownTime: c.ownTime,
        isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
        startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level,
        fixedDate: c.fixedDate
      });
      return tagged;
    });
    // Android AppendAsNew: groupId 权威时仅对导入课保组、老课照原样保组 —
    // 合并列表一次落库, 保组走 insertCoursesKeepingGroups, 非权威走 insertCourses 按课名归并
    if (p.groupIdsAuthoritative) {
      await repo.insertCoursesKeepingGroups(oldTagged.concat(cleanTagged));
    } else {
      await repo.insertCourses(oldTagged.concat(cleanTagged));
    }
    await repo.setDefault(newId);
  }

  /**
   * 组合作息 JSON 是否可用 — 对齐 Android usableComboScheduleJson。
   * 组合规则与确认后的作息不兼容时丢弃组合(课程仍按基准作息导入), 不阻断整个导入。
   */
  private usableComboScheduleJson(confirmedTimeJson: string, comboScheduleJson: string): string {
    if (comboScheduleJson.trim().length === 0) return '';
    try {
      validateSchedule(confirmedTimeJson, comboScheduleJson);
      return comboScheduleJson;
    } catch (e) {
      console.warn('[ImportSheet] combo schedule unusable, dropped: ' + String(e));
      return '';
    }
  }

  /** 唯一表名 — 对齐 uniqueImportedTableName (base.ifBlank { 默认 }) */
  private uniqueName(base: string, existing: string[]): string {
    const rm = getContext(this).resourceManager;
    const fallbackName: string = rm.getStringSync($r('app.string.default_table_name'));
    const effective = base.trim() || fallbackName;
    if (existing.indexOf(effective) < 0) return effective || fallbackName;
    let idx = 2;
    while (existing.indexOf(`${effective}${idx}`) >= 0 || existing.indexOf(`${effective}(${idx})`) >= 0) idx++;
    return `${effective}${idx}`;
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          this.SheetBody();
        }
        .width('100%')
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 });

        // 预览对话框
        if (this.preview) { this.PreviewDialog(); }
        // 二次确认对话框
        if (this.showConfirm) { this.ConfirmDialog(); }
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
        // 导入草稿箱 — 对齐 Android ImportDraftSheet (showDrafts 时挂载)
        if (this.showDrafts) {
          ImportDraftSheet({
            visible: true,
            drafts: this.drafts,
            isDark: this.isDark,
            onRestore: (id: string) => { this.restoreDraft(id); },
            onDelete: (id: string) => { this.deleteDraft(id); },
            onDismiss: () => { this.showDrafts = false; }
          });
        }
      }
    }
    .width('100%').height('100%').backgroundColor('#40000000').alignContent(Alignment.Bottom);
  }

  // ════════════════ Sheet 主体 ════════════════
  @Builder
  SheetBody() {
    Column() {
      // Header — cmp_import_sheet_title + 草稿箱图标(Inventory2 同位) + 关闭
      Row() {
        Text($r('app.string.cmp_import_sheet_title')).fontSize(20).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        // 草稿箱 — 对齐 Android 标题栏 Inventory2 IconButton (2026-09-16 用户: 带盖收纳箱)
        Row() {
          SymbolGlyph($r('sys.symbol.doc_text')).fontSize(18)
            .fontColor([colors(this.isDark).onPrimaryContainer]);
        }
        .width(40).height(40).borderRadius(20)
        .backgroundColor(colors(this.isDark).primaryContainer)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.reloadDrafts().then(() => { this.showDrafts = true; });
        });
        Image($r('sys.symbol.xmark')).width(24).height(24).fillColor(colors(this.isDark).onSurfaceVariant)
          .onClick(() => { if (this.onDismiss) this.onDismiss(); })
          .margin({ left: 12 });
      }.padding(20);
      Text($r('app.string.cmp_import_flow_hint')).fontSize(13)
        .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 20, bottom: 12 });

      // 全局错误位 — 对齐 Android errorMsg 弹窗(导入内容为空 / 未选择任何课程 / 解析失败)
      if (this.errorMsg) {
        Text(this.errorMsg).fontSize(12).fontColor('#FF5252').padding({ left: 20, right: 20, bottom: 8 });
      }

      // 教务直连 — import_jw
      this.MethodRow($r('sys.symbol.book'), $r('app.string.import_jw'), () => { if (this.onJwImport) this.onJwImport(); });

      // 文本导入(可展开) — import_paste
      Row() {
        SymbolGlyph($r('sys.symbol.list_bullet')).fontSize(20).fontColor([colors(this.isDark).primary]);
        Text($r('app.string.import_paste')).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface).layoutWeight(1).margin({ left: 10 });
        Image(this.textExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
      }.padding(16).onClick(() => { this.textExpanded = !this.textExpanded; });

      if (this.textExpanded) {
        Column() {
          TextArea({ text: this.inputText, placeholder: $r('app.string.import_paste_hint') })
            .height(120).fontSize(13).padding(12)
            .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(12)
            .onChange((v: string) => { this.inputText = v; }).margin({ left: 16, right: 16 });
          Button(this.loading ? $r('app.string.import_parsing') : $r('app.string.import_preview'))
            .width('90%').height(40).borderRadius(12).margin({ top: 8, bottom: 8 })
            .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
            .enabled(!this.loading && this.inputText.trim().length > 0)
            .onClick(() => this.buildPreview(this.inputText));
        }
      }

      // 文件导入 — import_file
      this.MethodRow($r('sys.symbol.folder'), $r('app.string.import_file'), () => { this.importFile(); });

      // 支持格式说明 — import_supported_formats + 6 FormatRow (每行带 ⓘ 详情入口)
      Column() {
        Text($r('app.string.import_supported_formats')).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface).margin({ bottom: 6 });
        this.FormatRow($r('app.string.format_wakeup_share'), $r('app.string.cmp_wakeup_hint'), ImportFormat.WAKEUP_SHARE);
        this.FormatRow($r('app.string.format_wakeup_json'), $r('app.string.format_json_desc'), ImportFormat.WAKEUP_JSON);
        this.FormatRow($r('app.string.format_ics'), $r('app.string.format_ics_desc'), ImportFormat.ICS);
        this.FormatRow($r('app.string.format_csv'), $r('app.string.format_csv_desc'), ImportFormat.CSV);
        this.FormatRow($r('app.string.format_html'), $r('app.string.format_html_desc'), ImportFormat.HTML);
        this.FormatRow($r('app.string.format_plain'), $r('app.string.cmp_plain_format_hint'), ImportFormat.PLAIN);
      }
      .width('100%').padding(14).margin(16).borderRadius(16)
      .backgroundColor(colors(this.isDark).surfaceContainer);
    }
  }

  @Builder
  MethodRow(icon: Resource, label: ResourceStr, onClick: () => void) {
    Row() {
      SymbolGlyph(icon).fontSize(20).fontColor([colors(this.isDark).primary]);
      Text(label).fontSize(15).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface).layoutWeight(1).margin({ left: 10 });
      Image($r('sys.symbol.chevron_right')).width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
    }.padding(16).onClick(onClick);
  }

  /**
   * 格式行 — 对齐 Android FormatRow: 名称+描述+行尾信息图标,
   * 点击图标打开 FormatDetailDialog (Android L667-704)。
   */
  @Builder
  FormatRow(name: ResourceStr, desc: ResourceStr, format: ImportFormat) {
    Row() {
      Text('•').fontSize(12).fontColor(colors(this.isDark).primary).margin({ right: 8 });
      Text(name).fontSize(12).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface).width(100);
      Text(desc).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).layoutWeight(1);
      SymbolGlyph($r('sys.symbol.info_circle')).fontSize(16)
        .fontColor([colors(this.isDark).onSurfaceVariant])
        .margin({ left: 6 })
        .onClick(() => { this.detailFormat = format; });
    }.width('100%').margin({ top: 3, bottom: 3 });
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

        // 丢弃的行 — import_dropped_title + 前 3 条
        if (this.preview!.droppedLines.length > 0) {
          Column() {
            Text(getContext(this).resourceManager.getStringSync($r('app.string.cmp_dropped_rows_title', this.preview!.droppedLines.length))).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).error).margin({ bottom: 4 });
            ForEach(this.preview!.droppedLines.slice(0, 3), (line: string, idx: number) => {
              Text(line).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (line: string, idx: number) => `dropped-${idx}`);
            if (this.preview!.droppedLines.length > 3) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.cmp_rows_unexpanded_more', this.preview!.droppedLines.length - 3))).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }

        // 提示 — import_warnings_title + 前 4 条
        if (this.preview!.warnings.length > 0) {
          Column() {
            Text($r('app.string.import_warnings_title')).fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.warnings.slice(0, 4), (line: string, idx: number) => {
              Text(`• ${line}`).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (line: string, idx: number) => `warn-${idx}`);
            if (this.preview!.warnings.length > 4) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.cmp_warnings_unexpanded_more', this.preview!.warnings.length - 4))).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }

        // 操作按钮 — import_as_new / import_append_only / import_overwrite
        Column({ space: 8 }) {
          if (this.preview!.targetTableId === 0) {
            Button($r('app.string.import_as_new'))
              .width('100%').height(42).borderRadius(14)
              .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
              .onClick(() => this.chooseMode(ImportApplyMode.NEW_TABLE));
          } else {
            Row({ space: 8 }) {
              Button($r('app.string.import_append_only'))
                .layoutWeight(1).height(42).borderRadius(14)
                .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
                .onClick(() => this.chooseMode(ImportApplyMode.APPEND_NON_CONFLICT));
              Button($r('app.string.import_as_new'))
                .layoutWeight(1).height(42).borderRadius(14)
                .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
                .onClick(() => this.chooseMode(ImportApplyMode.NEW_TABLE));
            }.width('100%');
            // 追加冲突课表 + 追加为新课表 — 对齐 Android ImportPreviewDialog 第二排按钮
            Row({ space: 8 }) {
              // 追加冲突课表 — 危险动作(同格多层), errorContainer 色块底 + onErrorContainer 文字 (对齐 Android)
              Button($r('app.string.import_append_conflict'))
                .layoutWeight(1).height(42).borderRadius(14)
                .fontColor(colors(this.isDark).onErrorContainer)
                .backgroundColor(colors(this.isDark).errorContainer)
                .onClick(() => this.chooseMode(ImportApplyMode.APPEND_ALL));
              Button($r('app.string.import_append_as_new'))
                .layoutWeight(1).height(42).borderRadius(14)
                .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
                .onClick(() => this.chooseMode(ImportApplyMode.APPEND_AS_NEW));
            }.width('100%');
            Button($r('app.string.import_overwrite'))
              .width('100%').height(42).borderRadius(14)
              .fontColor(colors(this.isDark).onErrorContainer)
              .backgroundColor(colors(this.isDark).errorContainer)
              .onClick(() => this.chooseMode(ImportApplyMode.REPLACE_CURRENT));
          }
          Button($r('app.string.cancel')).width('100%').backgroundColor('transparent')
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .onClick(() => { this.preview = null; });
        }.padding(16);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center)
    .onClick(() => { this.preview = null; });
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

  // ════════════════ 二次确认对话框(表名+日期+节次编辑) ════════════════
  @Builder
  ConfirmDialog() {
    Column() {
      Column() {
        Text($r('app.string.import_confirm_title')).fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        Text($r('app.string.import_confirm_body')).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, bottom: 12 });

        // 表名 — import_table_name
        Text($r('app.string.import_table_name')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16 });
        TextInput({ text: this.confirmedTableName, placeholder: $r('app.string.edit_table_name') })
          .width('88%').fontSize(13).margin({ top: 4 })
          .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(10)
          .onChange((v: string) => { this.confirmedTableName = v; });

        // 起始日期 — import_week_start
        Text($r('app.string.import_week_start')).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, top: 12 });
        TextInput({ text: this.confirmedStartDate, placeholder: 'yyyy-MM-dd' })
          .width('88%').fontSize(13).margin({ top: 4 })
          .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(10)
          .onChange((v: string) => { this.confirmedStartDate = v; });

        // 节次时间编辑
        Text($r('app.string.cmp_period_times_title')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 16, top: 12, bottom: 4 });
        Scroll() {
          Column() {
            ForEach(this.confirmedTimeRows, (row: TimeSlotRow, idx: number) => {
              Row({ space: 8 }) {
                Text($r('app.string.course_node_format', row.node)).fontSize(12).fontColor(colors(this.isDark).onSurface).width(48);
                TextInput({ text: row.start, placeholder: '08:00' })
                  .width(80).fontSize(12)
                  .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(8)
                  .onChange((v: string) => {
                    const next: TimeSlotRow[] = this.confirmedTimeRows.slice();
                    next[idx] = new TimeSlotRow(row.node, v, row.end);
                    this.confirmedTimeRows = next;
                  });
                Text('-').fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
                TextInput({ text: row.end, placeholder: '08:45' })
                  .width(80).fontSize(12)
                  .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(8)
                  .onChange((v: string) => {
                    const next: TimeSlotRow[] = this.confirmedTimeRows.slice();
                    next[idx] = new TimeSlotRow(row.node, row.start, v);
                    this.confirmedTimeRows = next;
                  });
              }.width('100%').padding({ left: 16, right: 16, top: 3, bottom: 3 });
            }, (row: TimeSlotRow) => `slot-${row.node}`);
          }.width('100%');
        }.height(220).scrollBar(BarState.Off);

        if (this.confirmError) {
          Text(this.confirmError).fontSize(12).fontColor('#FF5252').padding({ left: 16, top: 8 });
        }
        if (this.errorMsg) {
          Text(this.errorMsg).fontSize(12).fontColor('#FF5252').padding({ left: 16, top: 4 });
        }

        Row() {
          Button($r('app.string.back')).backgroundColor('transparent').fontColor(colors(this.isDark).onSurfaceVariant)
            .onClick(() => { this.showConfirm = false; });
          Button(this.loading
            ? getContext(this).resourceManager.getStringSync($r('app.string.cmp_importing'))
            : getContext(this).resourceManager.getStringSync($r('app.string.cmp_confirm_import')))
            .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
            .margin({ left: 12 })
            .enabled(!this.loading)
            .onClick(() => this.applyImport());
        }.width('100%').padding(16).justifyContent(FlexAlign.End);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center);
  }
}

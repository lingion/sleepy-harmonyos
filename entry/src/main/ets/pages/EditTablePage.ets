/**
 * EditTablePage — 编辑课表
 * 完整翻译 EditTableScreen.kt (369L)
 * 保留：CardSection、OutlinedTextField、TimeSlotEditor、SmartPeriodConfig
 * 保留：折叠节次时间表、保存验证、删除确认对话框
 *
 * 甲案 (设计文档 §2.1/§2.2/§4.1) — 作息冲突三选项已接入本页:
 *   - 绑定了共享作息表时改作息 → 保存先弹三选项(ScheduleConflictBottomSheet)
 *   - 点选只登记待执行策略, 不写库; 下次保存才执行
 *   - 「取消」/点外部 = 撤销本次作息改动(恢复草稿), 其他字段草稿保留
 */
import { router } from '@kit.ArkUI';
import { TimeTableEntity, SmartPeriodConfig, TimeSlotRow, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { UndoManager } from '../model/UndoManager';
import { TimeTableUtils, validatePeriodRows } from '../utils/TimeTableUtils';
import { DateUtils } from '../utils/DateUtils';
import { AppPrefs, clearCurrentTableId, setCurrentTableId } from "../utils/AppPrefs";
import { WakeUpColorScheme, SleepyThemeContext, SleepyShapes, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { ScheduleConflictBottomSheet, SchedulePolicy } from '../components/ScheduleConflictBottomSheet';
import { DatePickerField } from '../components/DateTimePickers';
import { TimeSlotEditor, PeriodTableOption, resolveAutoPeriodConfig } from '../components/TimeSlotEditor';
import { DialogActionButtons } from '../components/DialogActionButtons';
import { DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  dialogShellBackground, dialogShellBlur, dialogActionsInConfirmSlot
} from '../components/GlassDialogShell';
import { withAlpha } from '../utils/HolidayGrey';
import { suggestUniqueName } from './PeriodTablesPage';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';

// ── Glasmio Large 动作键图标/配色 (glass 分支专用, classic 分支仍用 Outlined svg 资源) ──
// EditTableScreen.kt:513/:533 glasmioChromeEnabled → Icons.Rounded.Check / Rounded.Delete;
// resources 属主代理属地, glass 用矢量 Path 承载 Rounded 几何 (先例 AppearancePage.ets:517)。
const GLASMIO_ROUNDED_CHECK_PATH: string =
  'M9 16.17 L5.53 12.7 c-0.39,-0.39 -1.02,-0.39 -1.41,0 c-0.39,0.39 -0.39,1.02 0,1.41 l4.18,4.18 c0.39,0.39 1.02,0.39 1.41,0 L20.29 7.71 c0.39,-0.39 0.39,-1.02 0,-1.41 c-0.39,-0.39 -1.02,-0.39 -1.41,0 L9 16.17 Z';
const GLASMIO_ROUNDED_DELETE_PATH: string =
  'M6 19c0 1.1.9 2 2 2h8c1.1 0 2-.9 2-2V9c0-1.1-.9-2-2-2H8c-1.1 0-2 .9-2 2v10zM18 4h-2.5l-.71-.71c-.18-.18-.44-.29-.7-.29H9.91c-.26 0-.52.11-.7.29l-.71.71H6c-.55 0-1 .45-1 1s.45 1 1 1h12c.55 0 1-.45 1-1s-.45-1-1-1z';

/**
 * prominent 容器 tint 档 — GlasmioChromeBridge.kt:433-441 tintColor≠Unspecified →
 * defaultGlassColors(isDark, tint) 覆盖 LocalGlassColors; GlassTokensKt.defaultGlassColors
 * 字节码 prominentContainer = accent.copy(alpha = isDark ? 0.76 : 0.84)。
 */
function glasmioProminentContainer(tintHex: string, isDark: boolean): string {
  return withAlpha(tintHex, isDark ? 0.76 : 0.84);
}

/**
 * prominent 内容色 — NavigationMaterialRendererKt.navigationGlassProminentContentColor
 * 字节码: sRGB 线性亮度 0.2126R + 0.7152G + 0.0722B, ×255 ≤ 195 → White else Black。
 * (对 prominentContainer 的 accent 取亮度, 玻璃实时折射为已知平台差异。)
 */
function glasmioProminentContent(tintHex: string): string {
  const raw: string = tintHex.replace('#', '');
  const body: string = raw.length === 8 ? raw.substring(2) : raw;
  const r: number = parseInt(body.substring(0, 2), 16) / 255;
  const g: number = parseInt(body.substring(2, 4), 16) / 255;
  const b: number = parseInt(body.substring(4, 6), 16) / 255;
  const lum: number = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return lum * 255 <= 195 ? '#FFFFFF' : '#000000';
}

@Entry
@Component
struct EditTablePage {
  @State name: string = '';
  @State startDate: string = DateUtils.fullDate(new Date());
  @State maxWeekText: string = '20';
  @State timeRows: TimeSlotRow[] = [];
  @State timeSlotsExpanded: boolean = false;
  @State error: string = '';
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = 'classic';
  private currentThemeKey: string = 'default';
  private scroller: Scroller = new Scroller();

  @State showDeleteConfirm: boolean = false;
  @State courseCount: number = 0;
  @State hasChanges: boolean = false;
  @State smartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  @State pendingBind: number | null = null;
  @State periodTableOptions: PeriodTableOption[] = [];
  @State showRebindConfirm: boolean = false;

  // ── 甲案 §2.1 作息编辑会话状态 ──
  /** 三选项 BottomSheet 是否显示 */
  @State showConflictSheet: boolean = false;
  /** 已登记未执行的策略 (NONE = 未登记) */
  @State pendingPolicy: SchedulePolicy = SchedulePolicy.NONE;
  /** 绑定到共享作息表的全部课表数 (含当前表) */
  @State boundCount: number = 0;
  /** 本次进入编辑页时的实际生效作息 — 行 round-trip 后的 JSON (原值基线) */
  private originalRowsJson: string = '';
  /** 本次进入编辑页时的实际生效作息 — 智慧节次配置 */
  private originalSmartConfigJson: string = '';
  /** 本表绑定的共享作息表 (null = 未绑定共享表) */
  @State boundPeriodTable: PeriodTableEntity | null = null;
  /** 作息草稿的 timeJson — 对齐 Android ScheduleEditPolicyState.draftEffectiveSchedule */
  private draftTimeJson: string = '';
  /** 作息草稿的智慧节次配置 */
  private draftSmartConfigJson: string = '';
  /** 是否正在保存 (防止重复提交) */
  private saving: boolean = false;
  @State rebindTargetId: number | null = null;

  @State tableId: number = 0;
  @State isNew: boolean = true;
  private pendingNewTable: boolean = false;
  private previousDefaultId: number = 0;
  private handlingBack: boolean = false;
  private repo: ScheduleRepository | null = null;
  private table: TimeTableEntity | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      const params = router.getParams() as Record<string, Object>;
      this.tableId = (params?.['tableId'] as number) ?? 0;
      this.pendingNewTable = (params?.['pendingNewTable'] as boolean) ?? false;
      this.previousDefaultId = (params?.['previousDefaultId'] as number) ?? 0;

      await AppPrefs.init(getContext(this));

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);

      if (this.tableId > 0) {
        this.isNew = false;
        this.table = await this.repo.getTable(this.tableId);
        if (this.table) {
          this.name = this.table.name;
          this.startDate = this.table.startDate;
          this.maxWeekText = `${this.table.maxWeek}`;
          this.timeRows = TimeTableUtils.parseTimeSlotRows(this.table.timeJson);
          // 甲案 §2.1: 本次进入编辑页的实际生效作息快照 (绑定 → 水合源作息表;
          // 未绑定 → 本表兼容列)。「取消」时恢复它。
          this.boundPeriodTable = await this.repo.effectivePeriodTable(this.tableId);
          if (this.boundPeriodTable !== null) {
            this.originalSmartConfigJson = this.boundPeriodTable.smartConfigJson;
            // 编辑区展示共享作息表的内容 (对齐 Android effectivePeriodTable 优先)
            this.timeRows = TimeTableUtils.parseTimeSlotRows(this.boundPeriodTable.timeJson);
          } else {
            this.originalSmartConfigJson = this.table.smartConfigJson;
          }
          // 原值基线 = 编辑区当前行反推的 JSON (round-trip),
          // 对齐 Android editorBaselineTimeJson / editorBaselineConfigJson。
          this.originalRowsJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
          // 草稿初值 = 原值 (对齐 Android ScheduleEditPolicyState 构造)
          this.draftTimeJson = this.originalRowsJson;
          this.draftSmartConfigJson = this.originalSmartConfigJson;
          this.pendingBind = this.table.periodTableId;
          this.periodTableOptions = (await this.repo.getAllPeriodTables()).map(
            (period: PeriodTableEntity): PeriodTableOption => ({
              id: period.id,
              name: period.name,
              nodesPerDay: period.nodesPerDay
            })
          );
          const storedConfig = this.boundPeriodTable !== null
            ? SmartPeriodConfig.fromJson(this.boundPeriodTable.smartConfigJson)
            : SmartPeriodConfig.fromJson(this.table.smartConfigJson);
          const resolvedConfig = resolveAutoPeriodConfig(this.timeRows, storedConfig);
          if (resolvedConfig !== null) {
            this.smartConfig = resolvedConfig;
          } else {
            const fallback = new SmartPeriodConfig();
            fallback.totalPeriods = Math.max(this.timeRows.length, 1);
            const firstRow = this.timeRows.length > 0 ? this.timeRows[0] : null;
            fallback.startTime = firstRow !== null && firstRow.start.trim() !== '' ? firstRow.start : '08:00';
            this.smartConfig = fallback;
          }
        } else {
          this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_not_found'));
        }
      } else {
        // 新建模式
        this.isNew = true;
        this.timeRows = TimeTableUtils.parseTimeSlotRows(DEFAULT_TIME_JSON);
        this.periodTableOptions = (await this.repo.getAllPeriodTables()).map(
          (period: PeriodTableEntity): PeriodTableOption => ({
            id: period.id,
            name: period.name,
            nodesPerDay: period.nodesPerDay
          })
        );
        this.smartConfig = resolveAutoPeriodConfig(this.timeRows, null) ?? new SmartPeriodConfig();
      }
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  // ── 保存 ──
  private handleBack(): void {
    if (this.saving || this.handlingBack) return;
    if (this.pendingNewTable) {
      this.discardPendingNewTable();
      return;
    }
    router.back();
  }

  private async discardPendingNewTable(): Promise<void> {
    if (!this.repo || this.handlingBack || this.saving) return;
    this.handlingBack = true;
    try {
      const fallbackId: number | null = await this.repo.discardNewTable(this.tableId, this.previousDefaultId);
      if (fallbackId !== null) {
        setCurrentTableId(getContext(this), fallbackId);
      } else {
        clearCurrentTableId(getContext(this));
      }
      this.pendingNewTable = false;
      router.back();
    } catch (e) {
      this.handlingBack = false;
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  onBackPress(): boolean {
    if (this.saving || this.handlingBack) return true;
    if (!this.pendingNewTable) return false;
    this.handleBack();
    return true;
  }

  async save(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    let saved: boolean = false;
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));

      const maxWeek = parseInt(this.maxWeekText);
      if (isNaN(maxWeek) || maxWeek <= 0) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_max_week_error'));
        return;
      }

      // 验证日期格式
      const dateRegex = /^\d{4}-\d{2}-\d{2}$/;
      if (!dateRegex.test(this.startDate)) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_validation_error'));
        return;
      }

      const validation = validatePeriodRows(this.timeRows);
      if (validation.kind !== 'valid') {
        this.error = validation.errorMessage(getContext(this));
        return;
      }

      this.error = '';

      if (this.isNew) {
        const newTable = new TimeTableEntity({
          name: this.name.trim() || getContext(this).resourceManager.getStringSync($r('app.string.pg_new_table_name')),
          startDate: this.startDate,
          maxWeek: maxWeek,
          timeJson: TimeTableUtils.buildTimeJsonFromRows(this.timeRows),
          isDefault: await this.repo.tableCount() === 0
        });
        await this.repo.insertTable(newTable);
        this.pendingNewTable = false;
        saved = true;
        router.back();
        return;
      }

      if (!this.table) return;

      const bindChanged = this.pendingBind !== this.table.periodTableId;
      const effectivePeriodTable = this.pendingBind !== null
        ? await this.repo.getPeriodTable(this.pendingBind)
        : null;
      if (!bindChanged && this.table.periodTableId !== null && effectivePeriodTable === null) {
        this.error = getContext(this).resourceManager
          .getStringSync($r('app.string.edit_table_period_loading'));
        return;
      }
      const newTimeJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
      const newSmartConfigJson = this.encodeMatchingSmartPeriodConfig(this.timeRows, this.smartConfig);
      const newNodesPerDay = Math.max(this.timeRows.length, 1);
      const updated = this.buildEdited(bindChanged ? this.pendingBind : this.table.periodTableId,
        newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek);

      if (!bindChanged && this.pendingBind !== null) {
        // inputChanged: 输入相对编辑区基线有变化
        // (对齐 Android §464: newTimeJson != editorBaselineTimeJson || smartConfigJson != editorBaselineConfigJson)
        const inputChanged = newTimeJson !== this.originalRowsJson ||
          newSmartConfigJson !== this.originalSmartConfigJson;
        // 与当前草稿不同才写草稿 —— 否则会误把已登记的策略作废掉
        // (对齐 Android §466 的 inputDraft != draftEffectiveSchedule 守卫)
        if (inputChanged &&
          (newTimeJson !== this.draftTimeJson || newSmartConfigJson !== this.draftSmartConfigJson)) {
          this.updateDraft(newTimeJson, newSmartConfigJson);
        }
        if (this.hasScheduleChanged() && this.pendingPolicy === SchedulePolicy.NONE) {
          // invariant ②: 弹窗拦住本次保存, 不写库
          await this.refreshBoundCount();
          this.showConflictSheet = true;
          return;
        }
        if (this.pendingPolicy !== SchedulePolicy.NONE) {
          // invariant ④: 已登记策略 → 执行策略并保存
          await this.executePolicyAndSave(newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek);
          this.pendingNewTable = false;
          saved = true;
          router.back();
          return;
        }
      }

      if (bindChanged) {
        this.rebindTargetId = this.pendingBind;
        this.showRebindConfirm = true;
        this.saving = false;
        return;
      }
      if (effectivePeriodTable !== null) {
        const shared = new PeriodTableEntity({
          id: effectivePeriodTable.id,
          name: effectivePeriodTable.name,
          nodesPerDay: newNodesPerDay,
          timeJson: newTimeJson,
          smartConfigJson: newSmartConfigJson,
          comboScheduleJson: effectivePeriodTable.comboScheduleJson,
          createdAt: effectivePeriodTable.createdAt
        });
        await this.repo.updateTableMetadataWithPeriodTable(updated, shared);
      } else {
        await this.repo.updateTableRemappingCourses(updated);
      }
      this.pendingNewTable = false;
      saved = true;
      router.back();
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    } finally {
      this.saving = saved;
    }
  }

  // ── 甲案 §2.2: 作息草稿容器 ──
  //
  // 对齐 Android ScheduleEditPolicyState:
  //   updateDraft(draft): 草稿 ≠ 原值 → 已登记策略自动作废 (invariant ⑤)
  //   hasScheduleChanged(): 草稿 ≠ 原值
  //   selectPolicy(p):     只登记, 不动草稿 (invariant ③)
  //   cancelPolicy():      草稿恢复原值 + 策略清零 (invariant ⑥)

  /** 草稿写入 — 草稿变了就让旧策略失效 (invariant ⑤) */
  private updateDraft(newTimeJson: string, newSmartConfigJson: string): void {
    this.draftTimeJson = newTimeJson;
    this.draftSmartConfigJson = newSmartConfigJson;
    if (this.hasScheduleChanged() && this.pendingPolicy !== SchedulePolicy.NONE) {
      this.pendingPolicy = SchedulePolicy.NONE;
    }
  }

  /** 草稿 ≠ 原值 → 视为改了作息 (invariant ①) */
  private hasScheduleChanged(): boolean {
    return this.draftTimeJson !== this.originalRowsJson ||
      this.draftSmartConfigJson !== this.originalSmartConfigJson;
  }

  /**
   * 用户在编辑区改动作息 → 草稿同步 + 旧策略自动作废 (invariant ⑤)。
   * 对齐 Android ScheduleEditPolicyState.updateDraft:
   *   草稿 ≠ 原值 → pendingSchedulePolicy 归零, 下次保存重新弹三选项。
   */
  private applyTimeRows(rows: TimeSlotRow[]): void {
    this.timeRows = rows;
    const draftJson = TimeTableUtils.buildTimeJsonFromRows(rows);
    this.updateDraft(draftJson, this.encodeMatchingSmartPeriodConfig(rows, this.smartConfig));
  }

  private onSmartConfigChange(config: SmartPeriodConfig): void {
    this.smartConfig = config;
    const draftJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
    this.updateDraft(draftJson, this.encodeMatchingSmartPeriodConfig(this.timeRows, config));
  }

  private onPeriodTableSelect(id: number | null): void {
    this.pendingBind = id;
    this.hasChanges = true;
  }

  private encodeMatchingSmartPeriodConfig(rows: TimeSlotRow[],
    stored: SmartPeriodConfig): string {
    const resolved = resolveAutoPeriodConfig(rows, stored);
    if (resolved === null) return '';
    const derived = resolved.derive();
    if (derived.length !== rows.length) return '';
    for (let index = 0; index < rows.length; index++) {
      if (derived[index].node !== rows[index].node ||
        derived[index].start !== rows[index].start ||
        derived[index].end !== rows[index].end) {
        return '';
      }
    }
    return resolved.toJson();
  }

  private selectedPeriodTableName(): string {
    if (this.rebindTargetId === null) return '';
    const target = this.periodTableOptions.find((option: PeriodTableOption): boolean =>
      option.id === this.rebindTargetId);
    return target !== undefined ? target.name : '';
  }

  private async confirmRebind(): Promise<void> {
    if (!this.repo || !this.table || this.rebindTargetId === null || this.saving) return;
    this.saving = true;
    try {
      const newTimeJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
      const newSmartConfigJson = this.encodeMatchingSmartPeriodConfig(this.timeRows, this.smartConfig);
      const newNodesPerDay = Math.max(this.timeRows.length, 1);
      const target = this.rebindTargetId;
      const periodContent = target !== null
        ? new PeriodTableEntity({
          id: target,
          name: this.selectedPeriodTableName(),
          nodesPerDay: newNodesPerDay,
          timeJson: newTimeJson,
          smartConfigJson: newSmartConfigJson
        })
        : null;
      const metadata = this.buildEdited(target, newTimeJson, newSmartConfigJson,
        newNodesPerDay, parseInt(this.maxWeekText));
      await this.repo.updateTableMetadataAndBind(metadata, target, periodContent);
      this.pendingNewTable = false;
      this.showRebindConfirm = false;
      this.rebindTargetId = null;
      this.hasChanges = false;
      router.back();
    } catch (e) {
      this.error = e instanceof Error ? e.message : String(e);
    } finally {
      this.saving = false;
    }
  }

  /**
   * 元数据 + 换绑写值 — 对齐 Android updateTableMetadataWithPeriodTable:
   * 只写名称/起始日期/总周数, 兼容列与绑定关系不动。
   */
  private buildMetadataOnly(maxWeek: number): TimeTableEntity {
    const current = this.table as TimeTableEntity;
    return new TimeTableEntity({
      id: current.id,
      name: this.name.trim() || current.name,
      startDate: this.startDate,
      maxWeek: maxWeek,
      nodesPerDay: current.nodesPerDay,
      timeJson: current.timeJson,
      color: current.color,
      isDefault: current.isDefault,
      smartConfigJson: current.smartConfigJson,
      createdAt: current.createdAt,
      periodTableId: current.periodTableId,
      preBindSnapshotJson: current.preBindSnapshotJson,
      reminderEnabled: current.reminderEnabled,
      reminderOverride: current.reminderOverride,
      importSourceJson: current.importSourceJson,
      jwSchoolSourceJson: current.jwSchoolSourceJson,
      jwSchoolSourceVerified: current.jwSchoolSourceVerified
    });
  }

  // ── 甲案 §4.1: 刷新「另有 N 张课表绑定」计数 ──
  private async refreshBoundCount(): Promise<void> {
    if (!this.repo || this.boundPeriodTable === null) {
      this.boundCount = 0;
      return;
    }
    this.boundCount = await this.repo.boundTableCount(this.boundPeriodTable.id);
  }

  /**
   * 甲案 §2.2 invariant ③: 点选只登记待执行策略, 不写库; 真正写入等下次保存。
   */
  private selectPolicy(policy: SchedulePolicy): void {
    // invariant ③: 只登记待执行策略, 不写库; 真正写入等下次保存
    this.pendingPolicy = policy;
    this.showConflictSheet = false;
  }

  /**
   * 甲案 §2.2 invariant ⑥: 「取消」/点外部 = 撤销本次作息改动,
   * 恢复草稿为原值; 其他字段草稿保留。
   */
  private cancelPolicy(): void {
    this.pendingPolicy = SchedulePolicy.NONE;
    this.showConflictSheet = false;
    this.timeRows = TimeTableUtils.parseTimeSlotRows(this.originalRowsJson);
    this.draftTimeJson = this.originalRowsJson;
    this.draftSmartConfigJson = this.originalSmartConfigJson;
  }

  /**
   * 普通字段 + 兼容列写值 — 对齐 Android editedTable.copy(...):
   * copy 语义 = 只改指定字段, 其余字段原样保留。
   */
  private buildEdited(
    periodTableId: number | null,
    newTimeJson: string,
    newSmartConfigJson: string,
    newNodesPerDay: number,
    maxWeek: number
  ): TimeTableEntity {
    const current = this.table as TimeTableEntity;
    return new TimeTableEntity({
      id: current.id,
      name: this.name.trim() || current.name,
      startDate: this.startDate,
      maxWeek: maxWeek,
      nodesPerDay: newNodesPerDay,
      timeJson: newTimeJson,
      color: current.color,
      isDefault: current.isDefault,
      smartConfigJson: newSmartConfigJson,
      createdAt: current.createdAt,
      periodTableId: periodTableId,
      preBindSnapshotJson: current.preBindSnapshotJson,
      reminderEnabled: current.reminderEnabled,
      reminderOverride: current.reminderOverride,
      importSourceJson: current.importSourceJson,
      jwSchoolSourceJson: current.jwSchoolSourceJson,
      jwSchoolSourceVerified: current.jwSchoolSourceVerified
    });
  }

  /**
   * 甲案 §3.1-§3.3: 执行已登记的作息策略 + 完成普通保存。
   * 三策略共用同一份草稿源 = 用户编辑后的 timeJson。
   */
  private async executePolicyAndSave(
    newTimeJson: string,
    newSmartConfigJson: string,
    newNodesPerDay: number,
    maxWeek: number
  ): Promise<void> {
    if (!this.repo || !this.table || this.boundPeriodTable === null) return;
    const repo = this.repo;
    const current = this.table;
    const boundId = this.boundPeriodTable.id;

    // 全程 UndoManager 批内 = 单撤回单元 — 对齐 Android executePolicyAndSave:
    // 绑定关系+作息内容一次回退; finally endBatch 保证异常路径也退出批。
    UndoManager.beginBatch();
    try {
      if (this.pendingPolicy === SchedulePolicy.DETACH_COPY) {
        // ① 写本表内置作息(兼容列) + 解绑共享表; 共享表与其他绑定课表零改动。
        // 解绑会恢复兼容列快照 → 顺序必须反过来: 先解绑, 再写内置列(草稿)保赢。
        await repo.bindPeriodTable(current.id, null);
        const detached = this.buildEdited(null, newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek);
        detached.preBindSnapshotJson = '';
        await repo.updateTableRemappingCourses(detached, this.originalRowsJson);
      } else if (this.pendingPolicy === SchedulePolicy.CREATE_NEW) {
        // ② 按课表名新建独立作息表(全局唯一名顺延) + 改绑; 共享表零改动
        const tables = await repo.getAllTables();
        const periodTables = await repo.getAllPeriodTables();
        const tableNames: string[] = tables.map((t: TimeTableEntity): string => t.name);
        const periodNames: string[] = periodTables.map((p: PeriodTableEntity): string => p.name);
        const uniqueName = suggestUniqueName(current.name, tableNames, periodNames, current.name);
        const created = new PeriodTableEntity({
          name: uniqueName,
          nodesPerDay: newNodesPerDay,
          timeJson: newTimeJson,
          smartConfigJson: newSmartConfigJson
        });
        const newId = await repo.insertPeriodTable(created);
        await repo.bindPeriodTable(current.id, newId);
        await repo.updateTableRemappingCourses(
          this.buildEdited(newId, newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek), this.originalRowsJson);
      } else if (this.pendingPolicy === SchedulePolicy.SYNC) {
        // ③ 写回共享作息表, 保持绑定; 全部绑定课表读到新作息
        const shared = new PeriodTableEntity({
          id: boundId,
          name: this.boundPeriodTable.name,
          nodesPerDay: newNodesPerDay,
          timeJson: newTimeJson,
          smartConfigJson: newSmartConfigJson,
          comboScheduleJson: this.boundPeriodTable.comboScheduleJson,
          createdAt: this.boundPeriodTable.createdAt
        });
        await repo.updateTableMetadataWithPeriodTable(
          this.buildEdited(boundId, newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek), shared);
      }

      // 策略执行完清 pendingSchedulePolicy — 下次保存不再弹窗(invariant ④)
      this.pendingPolicy = SchedulePolicy.NONE;
    } finally {
      UndoManager.endBatch();
    }
  }

  // ── 删除 ──
  async deleteTable(): Promise<void> {
    try {
      if (!this.repo || !this.table) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_not_deletable')));
      await this.repo.deleteTable(this.table.id);
      this.showDeleteConfirm = false;
      router.back();
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.edit_table_title'),
          onBack: (): void => { this.handleBack(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%')
      .height('100%');

      // ── 删除确认对话框 (AlertDialog) ──
      if (this.showDeleteConfirm) {
        this.DeleteConfirmDialog();
      }

      // ── 放弃更改确认对话框 ──
      if (this.showRebindConfirm) {
        this.RebindConfirmDialog();
      }

      // ── 甲案 §4.1: 三选项 BottomSheet — onSelect 只登记策略不写库(invariant ③);
      // 「取消」/点外部 = 撤销本次作息改动, 其他字段草稿保留(invariant ⑥) ──
      if (this.showConflictSheet && this.boundPeriodTable !== null) {
        ScheduleConflictBottomSheet({
          periodTableName: this.boundPeriodTable.name,
          boundTableCount: this.boundCount,
          visible: true,
          isDark: this.isDark,
          onSelect: (policy: SchedulePolicy) => { this.selectPolicy(policy); },
          onCancel: () => { this.cancelPolicy(); }
        });
      }
    }
  }

  @Builder
  PageBody() {
    Scroll(this.scroller) {
        Column({ space: 12 }) {
          Row().height(16);

          // ── 基础信息 ──
          Column() {
            Text($r('app.string.edit_table_basic_info'))
              .fontSize(14).fontWeight(600)
              .fontColor(colors(this.isDark).onSurface);
            Column({ space: 12 }) {
              TextInput({ text: this.name, placeholder: $r('app.string.edit_table_name') })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                .borderRadius(SleepyShapes.medium)
                .padding(16)
                .onChange((v: string) => { this.name = v; this.hasChanges = true; });

              DatePickerField({
                value: this.startDate,
                label: getContext(this).resourceManager.getStringSync($r('app.string.edit_table_start_date')),
                isDark: this.isDark,
                onValueChange: (value: string): void => {
                  this.startDate = value;
                  this.hasChanges = true;
                }
              })

              TextInput({ text: this.maxWeekText, placeholder: '20' })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                .borderRadius(SleepyShapes.medium)
                .padding(16)
                .type(InputType.Number)
                .onChange((v: string) => {
                  // 仅允许数字
                  this.maxWeekText = v.replace(/[^0-9]/g, '');
                  this.hasChanges = true;
                });
            };
          }
          .width('100%')
          .padding(16)
          // CardSection: shapes.extraLarge=28, LiquidGlass 分支 FlClashGlassShape(26f)
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 28)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 节次时间表（可折叠）─
          Column() {
            // 折叠标题栏
            Row() {
              Column() {
                Text($r('app.string.edit_table_time_slots'))
                  .fontSize(14).fontWeight(600)
                  .fontColor(colors(this.isDark).onSurface);
                Text(getContext(this).resourceManager.getStringSync($r('app.string.n_periods').id, this.timeRows.length) + ' · ' +
                  (this.timeSlotsExpanded
                    ? getContext(this).resourceManager.getStringSync($r('app.string.collapse'))
                    : getContext(this).resourceManager.getStringSync($r('app.string.expand'))))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);

              if (this.timeSlotsExpanded) {
                Image($r('app.media.ic_chevron_up'))
                  .width(20).height(20)
                  .fillColor(colors(this.isDark).onSurfaceVariant);
              } else {
                Image($r('app.media.ic_chevron_down'))
                  .width(20).height(20)
                  .fillColor(colors(this.isDark).onSurfaceVariant);
              }
            }
            .width('100%')
            .padding(16)
            .onClick(() => { this.timeSlotsExpanded = !this.timeSlotsExpanded; });

            // 展开的编辑区
            if (this.timeSlotsExpanded) {
              TimeSlotEditor({
                rows: $timeRows,
                smartConfig: this.smartConfig,
                isDark: this.isDark,
                onRowsChange: (rows: TimeSlotRow[]): void => {
                  this.hasChanges = true;
                  this.applyTimeRows(rows);
                },
                onSmartConfigChange: (config: SmartPeriodConfig): void => {
                  this.hasChanges = true;
                  this.onSmartConfigChange(config);
                },
                periodTableOptions: this.periodTableOptions,
                selectedPeriodTableId: this.pendingBind,
                onSelectPeriodTable: (id: number | null): void => { this.onPeriodTableSelect(id); }
              });
            }
          }
          .width('100%')
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.extraLarge)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 节假日规则入口 — 对齐 Android AppearanceNavigationRow(settings_holiday_title_rules) ──
          Row() {
            Text($r('app.string.settings_holiday_title_rules'))
              .fontSize(14).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface)
              .layoutWeight(1);
            Image($r('app.media.ic_chevron_right'))
              .width(20).height(20)
              .fillColor(colors(this.isDark).onSurfaceVariant);
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: 16, right: 16 })
          .borderRadius(SleepyShapes.large)
          .backgroundColor(colors(this.isDark).surfaceContainer)
          .onClick(() => { router.pushUrl({ url: 'pages/HolidaySettingsPage', params: { tableId: this.tableId } }); });

          // ── 错误信息 ──
          if (this.error) {
            Text(this.error)
              .fontSize(14).fontColor(colors(this.isDark).error)
              .padding({ left: 4 });
          }

          // ── 甲案 §4.2: 待执行提醒 — 登记策略后常驻; 「修改」重弹三选项(草稿不丢) ──
          if (this.pendingPolicy !== SchedulePolicy.NONE) {
            this.PendingPolicyBannerView();
          }

          // ── 保存按钮 — Android SleepyGlassActionButton(非glass): Button min40 + large16 +
          // ContentPadding h24v8 + Icon(Check 默认18) + Spacer8 + labelLarge14 ──
          // glass 分支 (EditTableScreen.kt:507-517 SleepyGlassActionButton → GlasmioProminentActionButton
          // Large=50, GlasmioChromeBridge.kt:458-499 + GlasmioButtonDefaults.LargeHeight=50 字节码):
          // Capsule + hPad20 + Row spacedBy4 + Icon20(Rounded.Check kt:513) + labelLarge.copy(17/18 W510);
          // tintColor 未传 → 主题默认玻璃 accent=primary, 内容按 prominent 亮度白/黑
          if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
            Button() {
              Row({ space: 4 }) {
                Path()
                  .width(20).height(20)
                  .commands(GLASMIO_ROUNDED_CHECK_PATH)
                  .fill(glasmioProminentContent(colors(this.isDark).primary));
                Text($r('app.string.edit_table_save'))
                  .fontSize(17)
                  .lineHeight(18)
                  .fontWeight(510)
                  .fontColor(glasmioProminentContent(colors(this.isDark).primary));
              }
              .alignItems(VerticalAlign.Center)
            }
            .type(ButtonType.Capsule)
            .width('100%')
            .constraintSize({ minHeight: 50 })
            .padding({ left: 20, right: 20 })
            .backgroundColor(glasmioProminentContainer(colors(this.isDark).primary, this.isDark))
            .onClick(() => this.save());
          } else {
            Row({ space: 8 }) {
              Image($r('app.media.ic_check'))
                .width(18).height(18)
                .fillColor(colors(this.isDark).onPrimary);
              Text($r('app.string.edit_table_save'))
                .fontSize(14).fontColor(colors(this.isDark).onPrimary).fontWeight(FontWeight.Medium);
            }
            .width('100%').constraintSize({ minHeight: 40 })
            .justifyContent(FlexAlign.Center)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .borderRadius(16)
            .backgroundColor(colors(this.isDark).primary)
            .onClick(() => this.save());
          }

          // ── 删除按钮（非新建时显示） ──
          if (!this.isNew && !this.pendingNewTable) {
            // glass 分支 (kt:521-537): tintColor=colors.error → defaultGlassColors(isDark,error);
            // deleteTint=Unspecified(kt:532-533) → 图标/文字继承 prominent 内容色
            if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
              Button() {
                Row({ space: 4 }) {
                  Path()
                    .width(20).height(20)
                    .commands(GLASMIO_ROUNDED_DELETE_PATH)
                    .fill(glasmioProminentContent(colors(this.isDark).error));
                  Text($r('app.string.edit_table_delete'))
                    .fontSize(17)
                    .lineHeight(18)
                    .fontWeight(510)
                    .fontColor(glasmioProminentContent(colors(this.isDark).error));
                }
                .alignItems(VerticalAlign.Center)
              }
              .type(ButtonType.Capsule)
              .width('100%')
              .constraintSize({ minHeight: 50 })
              .padding({ left: 20, right: 20 })
              .backgroundColor(glasmioProminentContainer(colors(this.isDark).error, this.isDark))
              .onClick(() => { this.openDeleteConfirm(); });
            } else {
              Row({ space: 8 }) {
                Image($r('app.media.ic_delete')).width(18).height(18).fillColor(colors(this.isDark).onErrorContainer);
                Text($r('app.string.edit_table_delete')).fontSize(14).fontColor(colors(this.isDark).onErrorContainer).fontWeight(FontWeight.Medium);
              }
              .width('100%').constraintSize({ minHeight: 40 })
              .justifyContent(FlexAlign.Center)
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .borderRadius(16)
              .backgroundColor(colors(this.isDark).errorContainer)
              .onClick(() => { this.openDeleteConfirm(); });
            }
          }

          Row().height(16);
        }.width('100%').padding({ left: 16, right: 16 });
      }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .onDidScroll((): void => {
      this.scrollY = this.scroller.currentOffset().yOffset;
    });
  }

  // ── 甲案 §4.2: 待执行提醒 Banner ──
  // 对齐 Android PendingPolicyBanner: 策略文案 + 「修改」按钮(重弹三选项, 草稿不丢)
  private policyLabel(): string {
    if (this.pendingPolicy === SchedulePolicy.DETACH_COPY) {
      return getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_detach_title'));
    }
    if (this.pendingPolicy === SchedulePolicy.CREATE_NEW) {
      return getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_create_title'));
    }
    if (this.pendingPolicy === SchedulePolicy.SYNC) {
      return getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_sync_sub_only'));
    }
    return '';
  }

  @Builder
  PendingPolicyBannerView() {
    // Android PendingPolicyBanner: clip(large16) + secondaryContainer + padding(h16,v12) +
    // Info icon height18 + controlGap8 + bodyMedium14 weight1 + GlassTextButton
    // minHeight48 + contentPadding(h12,v6) + labelLarge14 SemiBold primary
    Row({ space: 8 }) {
      Image($r('app.media.ic_info'))
        .height(18)
        .fillColor(colors(this.isDark).onSecondaryContainer);

      Text(getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_banner_format').id, this.policyLabel()))
        .fontSize(14)
        .fontColor(colors(this.isDark).onSecondaryContainer)
        .layoutWeight(1);

      Text($r('app.string.schedule_conflict_banner_modify'))
        .fontSize(14).fontWeight(600)
        .fontColor(colors(this.isDark).primary)
        .constraintSize({ minHeight: 48 })
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .onClick(() => {
          this.reopenConflictSheet();
        });
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    // PendingPolicyBanner.kt:58: clip(glass FlClashGlassShape(26f) / classic shapes.large16)
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 16)
    .backgroundColor(colors(this.isDark).secondaryContainer);
  }

  /** 「修改」= 重新弹三选项(不清空作息草稿) */
  private reopenConflictSheet(): void {
    this.refreshBoundCount().then(() => {
      this.showConflictSheet = true;
    }).catch((e: Error): void => {
      console.error(`[EditTable] reopenConflictSheet failed: ${e.message}`);
    });
  }

  @Builder
  RebindConfirmDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (EditTableScreen.kt:589-630): actions 在 confirm 槽 (kt:628),
        // text 尾 Spacer12+actions 仅 classic (kt:622)
        Column() {
          Column() {
            Text($r('app.string.period_table_bind_preview_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 8 }) {
              Text($r('app.string.period_table_bind_preview_body'))
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_confirm')),
            onConfirm: (): void => { this.confirmRebind(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => {
              this.showRebindConfirm = false;
              this.rebindTargetId = null;
            },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .hitTestBehavior(HitTestMode.Transparent);
      } else {
        Column() {
          Text($r('app.string.period_table_bind_preview_title'))
            .fontSize(24)
            .fontColor(colors(this.isDark).onSurface)
            .padding({ top: 24, left: 24, right: 24 });

          Text($r('app.string.period_table_bind_preview_body'))
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ top: 12, left: 24, right: 24 });

          Column() {
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_confirm')),
              onConfirm: (): void => { this.confirmRebind(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => {
                this.showRebindConfirm = false;
                this.rebindTargetId = null;
              },
              isDark: this.isDark
            })
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 12, bottom: 24 });
        }
        .width('80%')
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#00000020' });
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => {
      this.showRebindConfirm = false;
      this.rebindTargetId = null;
    });
  }

  /** 打开删除确认前读取课程数 — 对齐 Android: 有课程时提示连带删除的课程数 */
  private async openDeleteConfirm(): Promise<void> {
    this.courseCount = this.repo ? await this.repo.countCourses(this.tableId) : 0;
    this.showDeleteConfirm = true;
  }

  // ── DeleteConfirmDialog (Kotlin: AlertDialog) ──
  @Builder DeleteConfirmDialog() {
    // 全屏遮罩
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (EditTableScreen.kt:544-585): actions 在 confirm 槽 (kt:562),
        // text 尾 Spacer12+actions 仅 classic (kt:577)
        Column() {
          Column() {
            Text($r('app.string.edit_table_delete_confirm'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 8 }) {
              Text(this.courseCount > 0
                ? getContext(this).resourceManager.getStringSync($r('app.string.edit_table_delete_msg_count').id, this.name, this.courseCount)
                : getContext(this).resourceManager.getStringSync($r('app.string.edit_table_delete_msg').id, this.name))
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
            onConfirm: (): void => { this.deleteTable(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDeleteConfirm = false; },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .hitTestBehavior(HitTestMode.Transparent);
      } else {
        Column() {
          Text($r('app.string.edit_table_delete_confirm'))
            .fontSize(24)
            .fontColor(colors(this.isDark).onSurface)
            .padding({ top: 24, left: 24, right: 24 });

          Text(this.courseCount > 0
            ? getContext(this).resourceManager.getStringSync($r('app.string.edit_table_delete_msg_count').id, this.name, this.courseCount)
            : getContext(this).resourceManager.getStringSync($r('app.string.edit_table_delete_msg').id, this.name))
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ top: 12, left: 24, right: 24 });

          Column() {
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
              onConfirm: (): void => { this.deleteTable(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.showDeleteConfirm = false; },
              destructive: true,
              isDark: this.isDark
            })
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 12, bottom: 24 });
        }
        .width('80%')
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#00000020' });
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => { this.showDeleteConfirm = false; });
  }
}

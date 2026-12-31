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
import { DateUtils, fullDate, lastMondayDate } from '../utils/DateUtils';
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
  dialogShellBackground, dialogShellBlur, dialogActionsInConfirmSlot,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import { withAlpha } from '../utils/HolidayGrey';
import { suggestUniqueName } from './PeriodTablesPage';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { SleepyFilledTextField } from '../components/SleepyFilledTextField';
import { SettingsLayout } from '../components/SettingsLayout';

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
  /** 正在删除 (防止连点两次) */
  private deleting: boolean = false;
  /** 选中的作息表内容还没读回, 此时保存会把旧节次写进新表 */
  private bindLoading: boolean = false;
  /** 周数输入有误 — 对齐 Android isError 只标周数框 */
  @State maxWeekInvalid: boolean = false;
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

      if (this.tableId <= 0) {
        await this.createProvisionalTable();
      }
      this.table = await this.repo.getTable(this.tableId);
      if (this.table === null) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_not_found'));
        return;
      }
      this.isNew = false;
      this.name = this.table.name;
      this.startDate = this.table.startDate;
      this.maxWeekText = `${this.table.maxWeek}`;
      this.pendingBind = this.table.periodTableId;
      this.periodTableOptions = (await this.repo.getAllPeriodTables()).map(
        (period: PeriodTableEntity): PeriodTableOption => ({
          id: period.id,
          name: period.name,
          nodesPerDay: period.nodesPerDay
        })
      );
      // 甲案 §2.1: 编辑区展示当前生效作息 (绑定 → 共享作息表; 未绑定 → 本表兼容列)
      this.showScheduleOf(await this.repo.effectivePeriodTable(this.tableId));
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  /**
   * 从空课表页、导入页进入时没有课表 id: 先建一张临时课表再编辑, 与课表列表页的新建同路。
   * 这样换绑作息表、按课表设置节假日都有真实 id 可写; 不保存返回时由 discardPendingNewTable 删除。
   */
  private async createProvisionalTable(): Promise<void> {
    if (!this.repo) return;
    const tables: TimeTableEntity[] = await this.repo.getAllTables();
    const names: string[] = tables.map((t: TimeTableEntity): string => t.name);
    let index: number = tables.length + 1;
    let name: string = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
    while (names.includes(name)) {
      index++;
      name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
    }
    this.previousDefaultId = tables.find((t: TimeTableEntity): boolean => t.isDefault)?.id ?? 0;
    this.tableId = await this.repo.insertTable(new TimeTableEntity({
      name: name,
      startDate: fullDate(lastMondayDate()),
      isDefault: tables.length === 0,
      timeJson: DEFAULT_TIME_JSON
    }));
    this.pendingNewTable = true;
  }

  /**
   * 编辑区切到指定作息表的内容 (null = 本表自己的节次), 并以它为新的原值基线。
   * 对齐 Android EditTableScreen: pendingBind 一变, slotRows / smartConfig / 基线整组换掉。
   */
  private showScheduleOf(period: PeriodTableEntity | null): void {
    if (this.table === null) return;
    this.boundPeriodTable = period;
    this.timeRows = TimeTableUtils.parseTimeSlotRows(period !== null ? period.timeJson : this.table.timeJson);
    const storedConfig = SmartPeriodConfig.fromJson(period !== null ? period.smartConfigJson : this.table.smartConfigJson);
    this.smartConfig = this.resolveConfig(this.timeRows, storedConfig);
    // 基线用与保存时同一套编码, 只改名称时才不会被误判成改了作息
    this.originalRowsJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
    this.originalSmartConfigJson = this.encodeMatchingSmartPeriodConfig(this.timeRows, this.smartConfig);
    this.draftTimeJson = this.originalRowsJson;
    this.draftSmartConfigJson = this.originalSmartConfigJson;
    this.pendingPolicy = SchedulePolicy.NONE;
  }

  private resolveConfig(rows: TimeSlotRow[], stored: SmartPeriodConfig | null): SmartPeriodConfig {
    const resolved = resolveAutoPeriodConfig(rows, stored);
    if (resolved !== null) return resolved;
    const fallback = new SmartPeriodConfig();
    fallback.totalPeriods = Math.max(rows.length, 1);
    const firstRow = rows.length > 0 ? rows[0] : null;
    fallback.startTime = firstRow !== null && firstRow.start.trim() !== '' ? firstRow.start : '08:00';
    return fallback;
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
    if (this.saving || this.handlingBack || this.deleting) return true;
    // 弹窗开着时返回键先关弹窗, 不退出编辑页
    if (this.showConflictSheet) {
      this.cancelPolicy();
      return true;
    }
    if (this.showRebindConfirm) {
      this.closeRebindConfirm();
      return true;
    }
    if (this.showDeleteConfirm) {
      this.showDeleteConfirm = false;
      return true;
    }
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
      this.maxWeekInvalid = false;
      if (!this.repo || !this.table) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));
      }
      if (this.bindLoading) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_period_loading'));
        return;
      }

      const maxWeek = parseInt(this.maxWeekText);
      if (isNaN(maxWeek) || maxWeek <= 0) {
        this.maxWeekInvalid = true;
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_max_week_error'));
        return;
      }

      // 验证日期格式, 并拒绝日历上不存在的日期
      if (!DateUtils.isValidIsoDate(this.startDate)) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_validation_error'));
        return;
      }

      const validation = validatePeriodRows(this.timeRows);
      if (validation.kind !== 'valid') {
        this.error = validation.errorMessage(getContext(this));
        return;
      }

      this.error = '';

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

      if (bindChanged && this.pendingBind === null) {
        // 改回本表自己的节次: 不影响其他课表, 直接保存 (Android 同样不弹确认)
        await this.repo.updateTableMetadataAndBind(updated, null);
        this.pendingNewTable = false;
        saved = true;
        router.back();
        return;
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
    // 手动改时间后自动配置跟着重推, 切回自动模式才不会用旧配置盖掉新时间
    const resolved = resolveAutoPeriodConfig(rows, this.smartConfig);
    if (resolved !== null) this.smartConfig = resolved;
    const draftJson = TimeTableUtils.buildTimeJsonFromRows(rows);
    this.updateDraft(draftJson, this.encodeMatchingSmartPeriodConfig(rows, this.smartConfig));
  }

  private onSmartConfigChange(config: SmartPeriodConfig): void {
    this.smartConfig = config;
    const draftJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
    this.updateDraft(draftJson, this.encodeMatchingSmartPeriodConfig(this.timeRows, config));
  }

  private onPeriodTableSelect(id: number | null): void {
    if (id === this.pendingBind) return;
    this.pendingBind = id;
    this.hasChanges = true;
    this.loadSelectedSchedule(id);
  }

  /** 选了别的作息表后读出它的内容再显示; 读取期间又改选时丢弃过期结果 */
  private async loadSelectedSchedule(id: number | null): Promise<void> {
    if (!this.repo) return;
    this.bindLoading = true;
    try {
      const period: PeriodTableEntity | null = id !== null ? await this.repo.getPeriodTable(id) : null;
      if (this.pendingBind !== id) return;
      if (id !== null && period === null) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
      }
      this.showScheduleOf(period);
      this.bindLoading = false;
    } catch (e) {
      if (this.pendingBind !== id) return;
      console.error('EditTablePage: load selected schedule failed', e);
      this.bindLoading = false;
      // 读不到就退回保存过的绑定, 不留下“选了但内容不对”的状态
      this.pendingBind = this.table !== null ? this.table.periodTableId : null;
      this.error = e instanceof Error ? e.message : String(e);
    }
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

  private closeRebindConfirm(): void {
    this.showRebindConfirm = false;
    this.rebindTargetId = null;
  }

  private async confirmRebind(): Promise<void> {
    if (!this.repo || !this.table || this.rebindTargetId === null || this.saving) return;
    this.saving = true;
    try {
      const newTimeJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
      const newSmartConfigJson = this.encodeMatchingSmartPeriodConfig(this.timeRows, this.smartConfig);
      const newNodesPerDay = Math.max(this.timeRows.length, 1);
      const target = this.rebindTargetId;
      const stored: PeriodTableEntity | null = await this.repo.getPeriodTable(target);
      if (stored === null) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
      }
      // 只换节次内容, 名称、组合作息与创建时间沿用库里的值 (Android target.copy(...))
      const periodContent = new PeriodTableEntity({
        id: stored.id,
        name: stored.name,
        nodesPerDay: newNodesPerDay,
        timeJson: newTimeJson,
        smartConfigJson: newSmartConfigJson,
        comboScheduleJson: stored.comboScheduleJson,
        createdAt: stored.createdAt
      });
      const metadata = this.buildEdited(target, newTimeJson, newSmartConfigJson,
        newNodesPerDay, parseInt(this.maxWeekText));
      await this.repo.updateTableMetadataAndBind(metadata, target, periodContent);
      this.pendingNewTable = false;
      this.closeRebindConfirm();
      this.hasChanges = false;
      router.back();
    } catch (e) {
      // 弹窗会盖住页面上的错误文字, 先关掉
      this.closeRebindConfirm();
      this.error = e instanceof Error ? e.message : String(e);
    } finally {
      this.saving = false;
    }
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
    this.smartConfig = this.resolveConfig(this.timeRows, SmartPeriodConfig.fromJson(this.originalSmartConfigJson));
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
      startDate: DateUtils.normalizeStartDate(this.startDate),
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
    if (this.deleting) return;
    this.deleting = true;
    // 先关弹窗: 删除失败时错误文字在页面上, 不能被弹窗盖住
    this.showDeleteConfirm = false;
    try {
      if (!this.repo || !this.table) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_not_deletable')));
      await this.repo.deleteTable(this.table.id);
      router.back();
    } catch (e) {
      this.deleting = false;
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
              .fontSize(SettingsLayout.cardTitleStyle.fontSize)
              .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
              .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface);
            Column({ space: 12 }) {
              SleepyFilledTextField({
                value: this.name,
                label: $r('app.string.edit_table_name'),
                isDark: this.isDark,
                onValueChange: (v: string): void => { this.name = v; this.hasChanges = true; }
              })

              DatePickerField({
                value: this.startDate,
                label: getContext(this).resourceManager.getStringSync($r('app.string.edit_table_start_date')),
                isDark: this.isDark,
                onValueChange: (value: string): void => {
                  this.startDate = value;
                  this.hasChanges = true;
                }
              })

              SleepyFilledTextField({
                value: this.maxWeekText,
                label: $r('app.string.edit_table_max_week'),
                isDark: this.isDark,
                numeric: true,
                isError: this.maxWeekInvalid,
                onValueChange: (v: string): void => {
                  // 仅允许数字
                  this.maxWeekText = v.replace(/[^0-9]/g, '');
                  this.maxWeekInvalid = false;
                  this.hasChanges = true;
                }
              })
            }
            .width('100%')
            .margin({ top: 12 });
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(16)
          // CardSection: shapes.extraLarge=28, LiquidGlass 分支 FlClashGlassShape(26f)
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 28)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 节次时间表（可折叠）─
          Column() {
            // 折叠标题栏
            Row() {
              Column({ space: SettingsLayout.descriptionGap }) {
                Text($r('app.string.edit_table_time_slots'))
                  .fontSize(SettingsLayout.cardTitleStyle.fontSize)
                  .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
                  .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
                  .fontColor(colors(this.isDark).onSurface);
                Text(getContext(this).resourceManager.getStringSync($r('app.string.n_periods').id, this.timeRows.length) + ' · ' +
                  (this.timeSlotsExpanded
                    ? getContext(this).resourceManager.getStringSync($r('app.string.collapse'))
                    : getContext(this).resourceManager.getStringSync($r('app.string.expand'))))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize)
                  .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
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
              Column() {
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
              .width('100%')
              .padding({ left: 16, right: 16, bottom: 16 });
            }
          }
          .width('100%')
          .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.extraLarge)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 节假日规则入口 — 对齐 Android AppearanceNavigationRow(settings_holiday_title_rules) ──
          Row() {
            Text($r('app.string.settings_holiday_title_rules'))
              .fontSize(SettingsLayout.itemStyle.fontSize)
              .lineHeight(SettingsLayout.itemStyle.lineHeight)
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
              .width('100%')
              .padding({ left: 4, right: 4 });
          }

          // ── 甲案 §4.2: 待执行提醒 — 登记策略后常驻; 「修改」重弹三选项(草稿不丢) ──
          if (this.pendingPolicy !== SchedulePolicy.NONE) {
            this.PendingPolicyBannerView();
          }

          // ── 保存按钮 — Android SleepyGlassActionButton(非glass): Button min40 + large16 +
          // ContentPadding h24v8 + Icon(Check 默认18) + Spacer8 + labelLarge14 ──
          // glass 分支 (EditTableScreen.kt:507-517 SleepyGlassActionButton → GlasmioProminentActionButton
          // Large=50, GlasmioChromeBridge.kt:458-499 + GlasmioButtonDefaults.LargeHeight=50 字节码):
          // Capsule + hPad20 + Row spacedBy4 + Icon20(Rounded.Check kt:513) + labelLarge.copy(14/20 W510);
          // tintColor 未传 → 主题默认玻璃 accent=primary, 内容按 prominent 亮度白/黑
          if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
            Button() {
              Row({ space: 4 }) {
                Image($r('app.media.ic_check_rounded'))
                  .fillColor(glasmioProminentContent(colors(this.isDark).primary))
                  .width(20).height(20);
                Text($r('app.string.edit_table_save'))
                  .fontSize(14)
                  .lineHeight(20)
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
            .width('100%').constraintSize({ minHeight: 48 })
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
                  Image($r('app.media.ic_delete_rounded'))
                    .fillColor(glasmioProminentContent(colors(this.isDark).error))
                    .width(20).height(20);
                  Text($r('app.string.edit_table_delete'))
                    .fontSize(14)
                    .lineHeight(20)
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
              .width('100%').constraintSize({ minHeight: 48 })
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
      if (this.boundPeriodTable !== null) this.showConflictSheet = true;
    }).catch((e: Error): void => {
      console.error(`[EditTable] reopenConflictSheet failed: ${e.message}`);
    });
  }

  @Builder
  RebindConfirmDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (EditTableScreen.kt:589-630): actions 在 confirm 槽 (kt:628),
        // text 尾 Spacer+actions 仅 classic (kt:622)
        Column() {
          Column() {
            Text($r('app.string.period_table_bind_preview_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: SettingsLayout.descriptionGap }) {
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
              this.closeRebindConfirm();
            },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        // 卡片空白处认领点击, 不让遮罩误关弹窗
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.period_table_bind_preview_title'))
            .fontSize(dialogTitleFontSize(false))
            .lineHeight(dialogTitleLineHeight(false))
            .fontWeight(dialogTitleWeight(false))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ top: 24, left: 24, right: 24 });

          Text($r('app.string.period_table_bind_preview_body'))
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%')
            .padding({ top: 12, left: 24, right: 24 });

          Column() {
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_confirm')),
              onConfirm: (): void => { this.confirmRebind(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => {
                this.closeRebindConfirm();
              },
              isDark: this.isDark
            })
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 12, bottom: 24 });
        }
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#20000000' })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => {
      this.closeRebindConfirm();
    });
  }

  /** 打开删除确认前读取课程数 — 对齐 Android: 有课程时提示连带删除的课程数 */
  private async openDeleteConfirm(): Promise<void> {
    try {
      this.courseCount = this.repo ? await this.repo.countCourses(this.tableId) : 0;
    } catch (e) {
      console.error('EditTablePage: count courses failed', e);
      this.courseCount = 0;
    }
    this.showDeleteConfirm = true;
  }

  // ── DeleteConfirmDialog (Kotlin: AlertDialog) ──
  @Builder DeleteConfirmDialog() {
    // 全屏遮罩
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (EditTableScreen.kt:544-585): actions 在 confirm 槽 (kt:562),
        // text 尾 Spacer+actions 仅 classic (kt:577)
        Column() {
          Column() {
            Text($r('app.string.edit_table_delete_confirm'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: SettingsLayout.descriptionGap }) {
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
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        // 卡片空白处认领点击, 不让遮罩误关弹窗
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.edit_table_delete_confirm'))
            .fontSize(dialogTitleFontSize(false))
            .lineHeight(dialogTitleLineHeight(false))
            .fontWeight(dialogTitleWeight(false))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ top: 24, left: 24, right: 24 });

          Text(this.courseCount > 0
            ? getContext(this).resourceManager.getStringSync($r('app.string.edit_table_delete_msg_count').id, this.name, this.courseCount)
            : getContext(this).resourceManager.getStringSync($r('app.string.edit_table_delete_msg').id, this.name))
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%')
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
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#20000000' })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => { this.showDeleteConfirm = false; });
  }
}

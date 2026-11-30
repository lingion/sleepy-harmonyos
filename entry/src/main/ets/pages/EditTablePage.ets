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
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { DateUtils } from '../utils/DateUtils';
import { AppPrefs } from "../utils/AppPrefs";
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { ScheduleConflictBottomSheet, SchedulePolicy } from '../components/ScheduleConflictBottomSheet';
import { suggestUniqueName } from './PeriodTablesPage';

@Entry
@Component
struct EditTablePage {
  @State name: string = '';
  @State startDate: string = DateUtils.fullDate(new Date());
  @State maxWeekText: string = '20';
  @State timeRows: TimeSlotRow[] = [];
  @State timeSlotsExpanded: boolean = false;
  @State error: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';

  @State showDeleteConfirm: boolean = false;
  @State showDiscardConfirm: boolean = false;
  @State hasChanges: boolean = false;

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
  private boundPeriodTable: PeriodTableEntity | null = null;
  /** 作息草稿的 timeJson — 对齐 Android ScheduleEditPolicyState.draftEffectiveSchedule */
  private draftTimeJson: string = '';
  /** 作息草稿的智慧节次配置 */
  private draftSmartConfigJson: string = '';
  /** 是否正在保存 (防止重复提交) */
  private saving: boolean = false;

  private tableId: number = 0;
  private isNew: boolean = true;
  private repo: ScheduleRepository | null = null;
  private table: TimeTableEntity | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      const params = router.getParams() as Record<string, Object>;
      this.tableId = (params?.['tableId'] as number) ?? 0;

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
        } else {
          this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_table_not_found_with_id', this.tableId));
        }
      } else {
        // 新建模式
        this.isNew = true;
        this.timeRows = TimeTableUtils.parseTimeSlotRows(DEFAULT_TIME_JSON);
      }
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  // ── 保存 ──
  async save(): Promise<void> {
    if (this.saving) {
      return;
    }
    try {
      if (!this.repo) throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_table_data_not_loaded')));

      const maxWeek = parseInt(this.maxWeekText);
      if (isNaN(maxWeek) || maxWeek <= 0) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_max_week_format_error'));
        return;
      }

      // 验证日期格式
      const dateRegex = /^\d{4}-\d{2}-\d{2}$/;
      if (!dateRegex.test(this.startDate)) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_start_date_format_error'));
        return;
      }

      // 验证时间 slot
      const validSlots = this.timeRows.length > 0 &&
        this.timeRows.every(r =>
          /^\d{2}:\d{2}$/.test(r.start) && /^\d{2}:\d{2}$/.test(r.end) && r.start < r.end
        );
      if (!validSlots) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_time_format_error'));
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
        router.back();
        return;
      }

      if (!this.table) return;

      const newTimeJson = TimeTableUtils.buildTimeJsonFromRows(this.timeRows);
      // 智慧节次配置: 本页不提供编辑器, 保持原值。
      // 绑定共享表 → 真值在共享表; 未绑定 → 真值在本表兼容列。
      const newSmartConfigJson = this.boundPeriodTable !== null ?
        this.boundPeriodTable.smartConfigJson : this.table.smartConfigJson;
      const newNodesPerDay = Math.max(this.timeRows.length, 1);

      // 甲案 §2.2 不变量 ①: 未改作息 → hasScheduleChanged=false。
      // 本页的作息草稿载体 = 共享作息表内容(绑定时) 或 本表兼容列(未绑定时)。
      //
      // 对齐 Android EditTableScreen §459-478:
      //   ①保存前把当前输入同步进草稿(updateDraft) —— 恢复的文本字段可能比
      //     ViewModel 里的草稿新, 先对齐再判断能不能动共享数据;
      //   ②updateDraft 内: 草稿 ≠ 原值 → 已登记策略自动作废(invariant ⑤)
      //   ③hasScheduleChanged() && 策略 == NONE → 弹三选项拦下本次保存
      //   ④策略 != NONE → 执行策略
      if (this.boundPeriodTable !== null) {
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
          this.saving = true;
          await this.executePolicyAndSave(newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek);
          this.saving = false;
          router.back();
          return;
        }
      }

      this.saving = true;
      if (this.boundPeriodTable !== null) {
        // 未改作息但绑着共享表 → 元数据 + 共享作息表的单事务原子双写。
        // 改了作息的路径已在上面的三选项闸门处理。
        const shared = new PeriodTableEntity({
          id: this.boundPeriodTable.id,
          name: this.boundPeriodTable.name,
          nodesPerDay: newNodesPerDay,
          timeJson: newTimeJson,
          smartConfigJson: newSmartConfigJson,
          comboScheduleJson: this.boundPeriodTable.comboScheduleJson,
          createdAt: this.boundPeriodTable.createdAt
        });
        await this.repo.updatePeriodTable(shared);
        // 元数据写入 — 兼容列不动 (对齐 Android updateTableMetadataWithPeriodTable)
        await this.repo.updateTable(this.buildMetadataOnly(maxWeek));
      } else {
        // 未绑定 → 写本表兼容列
        // nodesPerDay 沿用原值 (对齐 Android: updateTableRemappingCourses 不改 nodesPerDay)
        const updated = new TimeTableEntity({
          id: this.table.id,
          name: this.name.trim() || this.table.name,
          startDate: this.startDate,
          maxWeek: maxWeek,
          nodesPerDay: this.table.nodesPerDay,
          timeJson: newTimeJson,
          color: this.table.color,
          isDefault: this.table.isDefault,
          smartConfigJson: newSmartConfigJson,
          createdAt: this.table.createdAt,
          periodTableId: null,
          preBindSnapshotJson: '',
          reminderEnabled: this.table.reminderEnabled,
          reminderOverride: this.table.reminderOverride,
          importSourceJson: this.table.importSourceJson,
          jwSchoolSourceJson: this.table.jwSchoolSourceJson,
          jwSchoolSourceVerified: this.table.jwSchoolSourceVerified
        });
        await this.repo.updateTable(updated);
      }
      this.saving = false;
      router.back();
    } catch (e) {
      this.saving = false;
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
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
    this.updateDraft(draftJson, this.draftSmartConfigJson);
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
        await repo.updateTable(detached);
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
        await repo.updateTable(this.buildEdited(newId, newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek));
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
        await repo.updatePeriodTable(shared);
        await repo.updateTable(this.buildEdited(boundId, newTimeJson, newSmartConfigJson, newNodesPerDay, maxWeek));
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
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => { this.handleBack(); });
        Text(this.isNew ? $r('app.string.pg_new_table_name') : $r('app.string.edit_table_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      // ── 主体内容 ──
      Scroll() {
        Column({ space: 14 }) {
          Row().height(2);

          // ── 基础信息 ──
          Column() {
            Text($r('app.string.edit_table_basic_info'))
              .fontSize(16).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface);
            Row().height(4);
            Column() {
              // 名称
              TextInput({ text: this.name, placeholder: $r('app.string.edit_table_name') })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
                .padding(16)
                .onChange((v: string) => { this.name = v; this.hasChanges = true; });

              // 起始日期
              TextInput({ text: this.startDate, placeholder: $r('app.string.pg_start_date_hint_hm') })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
                .padding(16)
                .onChange((v: string) => { this.startDate = v; this.hasChanges = true; });

              // 总周数
              TextInput({ text: this.maxWeekText, placeholder: '20' })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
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
          .borderRadius(22)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 节次时间表（可折叠）─
          Column() {
            // 折叠标题栏
            Row() {
              Column() {
                Text($r('app.string.pg_time_slots_section'))
                  .fontSize(16).fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).onSurface);
                Text(getContext(this).resourceManager.getStringSync($r('app.string.pg_slot_count_toggle', this.timeRows.length,
                  this.timeSlotsExpanded
                    ? getContext(this).resourceManager.getStringSync($r('app.string.pg_collapse_short'))
                    : getContext(this).resourceManager.getStringSync($r('app.string.pg_expand_short')))))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);

              Text(this.timeSlotsExpanded ? '▲' : '▼')
                .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
            }
            .width('100%')
            .padding(16)
            .onClick(() => { this.timeSlotsExpanded = !this.timeSlotsExpanded; });

            // 展开的编辑区
            if (this.timeSlotsExpanded) {
              Column({ space: 6 }) {
                ForEach(this.timeRows, (r: TimeSlotRow, i: number) => {
                  Row() {
                    Text(`${r.node}`)
                      .fontSize(13).fontWeight(FontWeight.Bold)
                      .fontColor(colors(this.isDark).primary)
                      .width(28).textAlign(TextAlign.Center);

                    TextInput({ text: r.start, placeholder: '08:00' })
                      .fontSize(13).fontColor(colors(this.isDark).onSurface)
                      .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                      .borderRadius(10)
                      .width(72).padding({ left: 8, right: 8, top: 6, bottom: 6 })
                      .onChange((v: string) => {
                        this.hasChanges = true;
                        this.applyTimeRows(this.timeRows.map((row: TimeSlotRow, index: number): TimeSlotRow => {
                          if (index !== i) return row;
                          const next = new TimeSlotRow();
                          next.node = row.node;
                          next.start = v;
                          next.end = row.end;
                          return next;
                        }));
                      });

                    Text('~').fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
                      .margin({ left: 4, right: 4 });

                    TextInput({ text: r.end, placeholder: '08:45' })
                      .fontSize(13).fontColor(colors(this.isDark).onSurface)
                      .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                      .borderRadius(10)
                      .width(72).padding({ left: 8, right: 8, top: 6, bottom: 6 })
                      .onChange((v: string) => {
                        this.hasChanges = true;
                        this.applyTimeRows(this.timeRows.map((row: TimeSlotRow, index: number): TimeSlotRow => {
                          if (index !== i) return row;
                          const next = new TimeSlotRow();
                          next.node = row.node;
                          next.start = row.start;
                          next.end = v;
                          return next;
                        }));
                      });

                    Blank();

                    Text('✕')
                      .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
                      .padding(4)
                      .onClick(() => {
                        this.hasChanges = true;
                        this.applyTimeRows(TimeTableUtils.removeAndRenumber(this.timeRows, r.node));
                      });
                  }.width('100%');
                }, (r: TimeSlotRow) => `${r.node}`);

                // 添加一节
                Row() {
                  Text($r('app.string.add_period'))
                    .fontSize(13).fontColor(colors(this.isDark).primary)
                    .fontWeight(FontWeight.Medium);
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 10, bottom: 10 })
                .borderRadius(12)
                .backgroundColor(colors(this.isDark).primaryContainer)
                .onClick(() => {
                  this.hasChanges = true;
                  this.applyTimeRows(TimeTableUtils.appendEmptyRow(this.timeRows));
                });
              }.padding({ left: 16, right: 16, bottom: 16 });
            }
          }
          .width('100%')
          .borderRadius(22)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 甲案 §4.2: 待执行提醒 — 登记策略后常驻; 「修改」重弹三选项(草稿不丢) ──
          if (this.pendingPolicy !== SchedulePolicy.NONE) {
            this.PendingPolicyBannerView();
          }

          // ── 错误信息 ──
          if (this.error) {
            Text(this.error)
              .fontSize(13).fontColor(colors(this.isDark).error)
              .padding({ left: 4 });
          }

          // ── 保存按钮 ──
          Row() {
            Text('✓').fontSize(18).fontColor('#FFF').fontWeight(FontWeight.Bold);
            Text($r('app.string.save')).fontSize(15).fontColor('#FFF').fontWeight(FontWeight.Medium);
          }
          .width('100%').height(54)
          .justifyContent(FlexAlign.Center)
          .borderRadius(18)
          .backgroundColor(colors(this.isDark).primary)
          .onClick(() => this.save());

          // ── 删除按钮（非新建时显示） ──
          if (!this.isNew) {
            Row() {
              Text('🗑').fontSize(16).fontColor(colors(this.isDark).onErrorContainer);
              Text($r('app.string.edit_table_delete')).fontSize(15).fontColor(colors(this.isDark).onErrorContainer).fontWeight(FontWeight.Medium);
            }
            .width('100%').height(48)
            .justifyContent(FlexAlign.Center)
            .borderRadius(18)
            .backgroundColor(colors(this.isDark).errorContainer)
            .onClick(() => { this.showDeleteConfirm = true; });
          }

          Row().height(28);
        }.width('100%').padding({ left: 16, right: 16 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);

      // ── 删除确认对话框 (AlertDialog) ──
      if (this.showDeleteConfirm) {
        this.DeleteConfirmDialog();
      }

      // ── 放弃更改确认对话框 ──
      if (this.showDiscardConfirm) {
        this.DiscardConfirmDialog();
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
    Row() {
      Text('ⓘ')
        .fontSize(15)
        .fontColor(colors(this.isDark).onSecondaryContainer)
        .width(20).textAlign(TextAlign.Center);

      Text($r('app.string.schedule_conflict_banner_format', this.policyLabel()))
        .fontSize(13)
        .fontColor(colors(this.isDark).onSecondaryContainer)
        .layoutWeight(1)
        .maxLines(2);

      Text($r('app.string.schedule_conflict_banner_modify'))
        .fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).primary)
        .padding({ left: 12, right: 4, top: 6, bottom: 6 })
        .onClick(() => {
          this.reopenConflictSheet();
        });
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 16, right: 12, top: 12, bottom: 12 })
    .borderRadius(18)
    .backgroundColor(colors(this.isDark).secondaryContainer);
  }

  /** 「修改」= 重新弹三选项(不清空作息草稿) */
  private reopenConflictSheet(): void {
    this.refreshBoundCount().then(() => {
      this.showConflictSheet = true;
    });
  }

  // ── handleBack (带未保存提醒) ──
  handleBack(): void {
    if (this.hasChanges) {
      this.showDiscardConfirm = true;
    } else {
      router.back();
    }
  }

  // ── onBackPress 系统返回键拦截 ──
  onBackPress(): boolean | void {
    if (this.hasChanges) {
      this.showDiscardConfirm = true;
      return true; // 拦截系统返回
    }
    // 无更改时允许默认返回行为
    return false;
  }

  // ── DiscardConfirmDialog ──
  @Builder DiscardConfirmDialog() {
    Column() {
      Column() {
        Text($r('app.string.pg_discard_changes'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ top: 24, left: 24, right: 24 });

        Text($r('app.string.pg_discard_confirm_body'))
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ top: 12, left: 24, right: 24 })
          .maxLines(3);

        Row({ space: 12 }) {
          Button($r('app.string.pg_keep_editing'))
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDiscardConfirm = false; });

          Button($r('app.string.pg_discard'))
            .fontSize(14).fontColor('#FFF')
            .backgroundColor(colors(this.isDark).error)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => {
              this.showDiscardConfirm = false;
              router.back();
            });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('80%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.showDiscardConfirm = false; });
  }

  // ── DeleteConfirmDialog (Kotlin: AlertDialog) ──
  @Builder DeleteConfirmDialog() {
    // 全屏遮罩
    Column() {
      Column() {
        Text($r('app.string.confirm_delete'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ top: 24, left: 24, right: 24 });

        Text($r('app.string.edit_table_delete_msg', this.name))
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ top: 12, left: 24, right: 24 })
          .maxLines(3);

        Row({ space: 12 }) {
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDeleteConfirm = false; });

          Button($r('app.string.delete'))
            .fontSize(14).fontColor('#FFF')
            .backgroundColor(colors(this.isDark).error)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => this.deleteTable());
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('80%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.showDeleteConfirm = false; });
  }
}
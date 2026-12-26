/**
 * ScheduleRepository — 1:1 翻译自 Kotlin ScheduleRepository.kt (915 lines)
 *
 * 课表仓库 — 业务数据访问的唯一入口。
 * UI 层只调这个类，不直接碰 DAO。
 *
 * 源文件: ScheduleRepository.kt
 * 适配: Flow → callback observe / RdbStore → SleepyDatabase DAO
 *
 * ArkTS API 12 验证语法。
 */

import { SleepyDatabase, CourseDao, TimeTableDao } from '../database/SleepyDatabase';
import { PeriodTableDao } from '../database/PeriodTableDao';
import { ImportDraftDao } from '../database/ImportDraftDao';
import { CalendarImportRecordDao } from '../database/CalendarImportRecordDao';
import { CourseColorDao } from '../database/CourseColorDao';
import { CourseEntity, TimeTableEntity, TimeSlotRow } from './ScheduleData';
import { PeriodTableEntity, dropOrphanRuleSlots, hydrateTable, mergePeriodRowEdits } from './PeriodTableData';
import { ImportDraftEntity } from './ImportDraftData';
import { CalendarImportRecordEntity } from './CalendarImportRecordData';
import { CourseColorEntity, GLOBAL_TABLE_KEY } from './CourseColorData';
import { UndoManager, UndoSnapshot, TableSideData } from './UndoManager';
import reminderAgentManager from '@ohos.reminderAgentManager';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { suggestUniqueName } from '../utils/TimeTableUtils';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { CalendarAlarmScheduler } from '../utils/CalendarAlarmScheduler';
import { Context } from '@kit.AbilityKit';
import { knownNameToGroupId, normalizedImportGroups } from '../utils/ImportGroupPolicy';
import * as CourseColorUtil from '../utils/CourseColorUtil';
import { resolveThemeScheme } from '../theme/ThemeResolver';
import {
  getCourseColorModeWithoutContext, getCourseColorSeedHueWithoutContext,
  getThemeKeyWithoutContext, isDarkModeWithoutContext, prefsContextOrNull,
  clearHolidayTransfers, setHolidayTransfers, getCurrentTableIdWithoutContext,
  getCurrentTableId, setCurrentTableId, clearCurrentTableId
} from '../utils/AppPrefs';
import { resolveReminderTableScope } from '../widgets/ReminderTableScope';
import { diff as rowKeyDiff, courseEquals, courseListEquals, tableEquals, tableEqualsForSave, periodEquals, DiffResult } from './RowKeyDiffer';
import { getHolidayTransfers } from '../utils/AppPrefs';
import { CourseOccurrence, CourseOccurrences } from './CourseOccurrence';
import { reclaimUnusedEdgeNodes, timeToNode, parseTimeSlotRows, parseClockMinutes, firstMissingCourseNode, mergeMostComplete } from '../utils/TimeTableUtils';
import { selectIncoming, timeJsonForAppend } from '../utils/CourseImportPolicy';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { remapCourseNodes, remapRenumberedEdgeCourses } from '../utils/PeriodTableEdgeRemapping';

/**
 * 简易 UUID 生成器 (等同 java.util.UUID.randomUUID())
 * 用于 assignGroupIds 中给课程组分配唯一 ID
 */
function randomUUID(): string {
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, c => {
    const r = Math.random() * 16 | 0;
    return (c === 'x' ? r : (r & 0x3 | 0x8)).toString(16);
  });
}

export class ScheduleRepository {
  /** 数据写入后的附加动作, 由应用入口注册, 仓库本身不依赖通知能力 */
  private static dataChangedHook: (() => void) | null = null;

  static setDataChangedHook(hook: () => void): void {
    ScheduleRepository.dataChangedHook = hook;
  }

  private courseDao: CourseDao;
  private tableDao: TimeTableDao;
  private periodTableDao: PeriodTableDao;
  private importDraftDao: ImportDraftDao;
  private calendarImportRecordDao: CalendarImportRecordDao;
  private courseColorDao: CourseColorDao;
  private database: SleepyDatabase;

  // 观察者注册表必须跨页面/跨 Repository 实例共享：
  // 添加课程页、导入页和课表页通常各自创建 Repository；如果使用实例字段，
  // 一个页面写入数据后，另一个页面永远收不到刷新通知。
  private static allTablesCallbacks: Map<string, (tables: TimeTableEntity[]) => void> = new Map();
  private static tableCallbacks: Map<number, Map<string, (table: TimeTableEntity | null) => void>> = new Map();
  private static coursesCallbacks: Map<number, Map<string, (courses: CourseEntity[]) => void>> = new Map();
  private static coursesByDayCallbacks: Map<string, (courses: CourseEntity[]) => void> = new Map();
  private static tablesRevision: number = 0;
  /** 提醒重排合并窗口与运行状态 (跨 Repository 实例共享) */
  private static readonly RESCHEDULE_DELAY_MS: number = 400;
  private static rescheduleTimer: number = -1;
  private static rescheduleRunning: boolean = false;
  private static reschedulePending: boolean = false;
  private static coursesRevision: Map<number, number> = new Map();
  // Previewer 的 relationalStore 只是 mock：insert 常返回 0，随后 query 永远为空。
  // 保留一个轻量内存镜像，让 Previewer 也能验证完整 UI 闭环；真机仍以 RDB 为主。
  private static previewTables: TimeTableEntity[] = [];
  private static previewCourses: CourseEntity[] = [];
  private static previewNextTableId: number = 1;
  private static previewNextCourseId: number = 1;

  constructor(db: SleepyDatabase) {
    this.database = db;
    this.courseDao = db.courseDao!;
    this.tableDao = db.timeTableDao!;
    this.periodTableDao = db.periodTableDao!;
    this.importDraftDao = db.importDraftDao!;
    this.calendarImportRecordDao = db.calendarImportRecordDao!;
    this.courseColorDao = db.courseColorDao!;
  }

  // ═══════════════════════════════════════════════════════════════════
  // 撤回 / 取消撤回 (对齐 Android ScheduleRepository.kt 第 29-103 行)
  // ═══════════════════════════════════════════════════════════════════

  /** 有可撤回的操作 — 对齐 Kotlin `val canUndo: Boolean get() = UndoManager.hasSnapshot` */
  get canUndo(): boolean { return UndoManager.hasSnapshot; }

  /** 有可取消的撤回 — 对齐 Kotlin `val canRedo: Boolean get() = UndoManager.hasRedoSnapshot` */
  get canRedo(): boolean { return UndoManager.hasRedoSnapshot; }

  /**
   * 公开写方法执行前调用 — 拍下改动前的全库状态。
   * 复合动作(如导入)入口先 `UndoManager.beginBatch()`, 批内只保首个快照=动作前时点。
   *
   * 对齐 Kotlin `private suspend fun captureForUndo()`。
   */
  private async captureForUndo(): Promise<void> {
    UndoManager.capture(
      await this.tableDao.getAll(),
      await this.courseDao.getAll(),
      (await this.tableDao.getDefault())?.id ?? null,
      await this.periodTableDao.getAll(),
      this.selectedTableId()
    );
  }

  /** 取一份当前库态 — 内部用: 给 undo / redo 的反向槽用。 */
  private async snapshotCurrent(): Promise<UndoSnapshot> {
    return new UndoSnapshot(
      await this.periodTableDao.getAll(),
      await this.tableDao.getAll(),
      await this.courseDao.getAll(),
      (await this.tableDao.getDefault())?.id ?? null,
      this.selectedTableId()
    );
  }

  /** 当前选中的课表 id; 无上下文或未选时为 null */
  private selectedTableId(): number | null {
    const context: Context | null = prefsContextOrNull();
    return context === null ? null : getCurrentTableId(context);
  }

  /**
   * 把快照整库写回。
   *
   * 恢复顺序 period_tables → time_tables → courses(issue#40)。
   * time_tables.periodTableId 指向 period_tables.id — 先插 periodTables
   * 保证引用目标先存在; 先课程后课表会触发外键约束闪退。
   *
   * 对齐 Kotlin `private suspend fun applySnapshot(snap)`，整库恢复共用一次提交。
   */
  private async applySnapshot(snap: UndoSnapshot): Promise<void> {
    const presentIds: number[] = (await this.tableDao.getAll()).map((t: TimeTableEntity): number => t.id);
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      await this.courseDao.deleteAll();
      await this.tableDao.deleteAll();
      await this.periodTableDao.deleteAll();
      await this.periodTableDao.insertAll(snap.periodTables);
      await this.tableDao.insertAll(snap.tables);
      await this.courseDao.insertAllKeepingIds(snap.courses);
      if (snap.defaultTableId !== null) {
        await this.tableDao.setDefault(snap.defaultTableId);
      }
    });
    this.restoreSelection(snap, presentIds);
  }

  /**
   * 当时的当前课表因本次恢复重新出现, 或现在的当前课表因恢复消失时, 选中项跟随快照;
   * 否则保留撤回点之后的切表 (对位 Android applySnapshot)。
   */
  private restoreSelection(snap: UndoSnapshot, presentIds: number[]): void {
    const context: Context | null = prefsContextOrNull();
    const previous: number | null = snap.currentTableId;
    if (context === null || previous === null) return;
    const restoredIds: number[] = snap.tables.map((t: TimeTableEntity): number => t.id);
    if (restoredIds.indexOf(previous) < 0) return;
    const current: number | null = getCurrentTableId(context);
    if (presentIds.indexOf(previous) < 0 || current === null || restoredIds.indexOf(current) < 0) {
      setCurrentTableId(context, previous);
    }
  }

  /**
   * 撤回最近一次改动: 清三表→按外键顺序重插快照→恢复 default→刷 widget/通知。
   * false = 无可撤回。
   *
   * 对齐 Kotlin `suspend fun restoreLastSnapshot(): Boolean`。
   */
  async restoreLastSnapshot(): Promise<boolean> {
    const undoSnap: UndoSnapshot | null = UndoManager.poll();
    if (undoSnap === null) return false;
    let redoSnap: UndoSnapshot;
    try {
      // 把「撤回前」库态(=当前库态)落入 redo 槽, 用户点取消撤回时再恢复回去。
      redoSnap = await this.snapshotCurrent();
      UndoManager.restoring = true;
      try {
        await this.applySnapshot(undoSnap);
      } finally {
        UndoManager.restoring = false;
      }
    } catch (e) {
      // 写库失败已回滚, 快照放回撤回栈, 用户可以再试
      UndoManager.reinsertForRedoSymmetry(undoSnap);
      throw new Error(e instanceof Error ? e.message : String(e));
    }
    redoSnap.sideData = await this.swapTableSideData(undoSnap.sideData);
    UndoManager.recordRedo(redoSnap);
    this.onDataChanged();
    return true;
  }

  /**
   * 取消最近一次撤回: redo 槽快照恢复回库, undo 槽收回当前库态。
   * false = 无可取消。
   *
   * 对齐 Kotlin `suspend fun redoLastUndo(): Boolean`。
   */
  async redoLastUndo(): Promise<boolean> {
    const redoSnap: UndoSnapshot | null = UndoManager.pollRedo();
    if (redoSnap === null) return false;
    let undoSnap: UndoSnapshot;
    try {
      undoSnap = await this.snapshotCurrent();
      UndoManager.restoring = true;
      try {
        await this.applySnapshot(redoSnap);
      } finally {
        UndoManager.restoring = false;
      }
    } catch (e) {
      UndoManager.recordRedo(redoSnap);
      throw new Error(e instanceof Error ? e.message : String(e));
    }
    undoSnap.sideData = await this.swapTableSideData(redoSnap.sideData);
    // 把「刚恢复到的 redo 起点之前那一刻」重新填回 undo 槽,
    // 用户再次点撤回应能回到「被我们撤回来的那次修改之前的库态」。
    UndoManager.reinsertForRedoSymmetry(undoSnap);
    this.onDataChanged();
    return true;
  }

  // ═══════════════════════════════════════════════════════════════════
  // TimeTable
  // ═══════════════════════════════════════════════════════════════════

  /** 在仓库边界执行复合课程编辑，确保多个 DAO 写入原子提交。 */
  async runInTransaction<T>(work: () => Promise<T>): Promise<T> {
    return await this.database.runInTransaction<T>(work);
  }

  /** 等同 Kotlin: fun observeAllTables(): Flow<List<TimeTableEntity>> */
  observeAllTables(onChange: (tables: TimeTableEntity[]) => void): () => void {
    const key = randomUUID();
    ScheduleRepository.allTablesCallbacks.set(key, onChange);
    // 立即推送当前值
    this.tableDao.getAll().then((tables: TimeTableEntity[]) => {
      const result = tables.length > 0 ? tables : ScheduleRepository.previewTables;
      onChange(result);
    }).catch((error: Error): void => {
      console.error(`[ScheduleRepository] observeAllTables failed: ${error.message}`);
      // Android Flow 映射：失败时推送空列表，确保 UI 不卡在加载态
      onChange([]);
    });
    return () => { ScheduleRepository.allTablesCallbacks.delete(key); };
  }

  /** 等同 Kotlin: fun observeTable(id: Long): Flow<TimeTableEntity?> */
  observeTable(id: number, onChange: (table: TimeTableEntity | null) => void): () => void {
    const key = randomUUID();
    let inner = ScheduleRepository.tableCallbacks.get(id);
    if (!inner) { inner = new Map(); ScheduleRepository.tableCallbacks.set(id, inner); }
    inner.set(key, onChange);
    this.tableDao.getById(id).then(onChange).catch((error: Error): void => {
      console.error(`[ScheduleRepository] observeTable failed: ${error.message}`);
      // 失败时推送 null，匹配 Flow 错误降级
      onChange(null);
    });
    return () => {
      const m = ScheduleRepository.tableCallbacks.get(id);
      if (m) { m.delete(key); if (m.size === 0) ScheduleRepository.tableCallbacks.delete(id); }
    };
  }

  /** 等同 Kotlin: suspend fun getAllTables(): List<TimeTableEntity> */
  async getAllTables(): Promise<TimeTableEntity[]> {
    const tables = await this.tableDao.getAll();
    if (tables.length === 0 && ScheduleRepository.previewTables.length > 0) {
      return ScheduleRepository.previewTables.map(t => new TimeTableEntity({
        id: t.id, name: t.name, startDate: t.startDate, maxWeek: t.maxWeek,
        nodesPerDay: t.nodesPerDay, timeJson: t.timeJson, color: t.color,
        isDefault: t.isDefault, smartConfigJson: t.smartConfigJson, createdAt: t.createdAt
      }));
    }
    return tables;
  }

  /** 等同 Kotlin: suspend fun getTable(id: Long): TimeTableEntity? */
  async getTable(id: number): Promise<TimeTableEntity | null> { return this.tableDao.getById(id); }

  /**
   * 开启提醒的课表生效值(id → 生效开关) — 等同 Kotlin getReminderTables() (#143 每表独立提醒):
   * 任一表做过手动覆盖 → 完全按各表 reminderOverride; 否则只有选中表参与提醒。
   * "选中表" = AppPrefs 当前选中课表 id(getCurrentTableIdWithoutContext),
   * 与 Android resolveReminderTables(tables) = resolveReminderTableScope(tables,
   * AppPrefs.getCurrentTableId(...)) 同源(ScheduleRepository.kt:118-119)。
   */
  async getReminderTables(): Promise<Map<number, boolean>> {
    const tables: TimeTableEntity[] = await this.tableDao.getAll();
    const selectedId: number | null = getCurrentTableIdWithoutContext();
    return resolveReminderTableScope(tables, selectedId === null ? -1 : selectedId);
  }

  /**
   * 提醒表观察流 — 等同 Kotlin observeReminderTables()(ScheduleRepository.kt:114):
   * observeAll().map(resolveReminderTables), 推给 UI 的行值已折入生效开关,
   * 与写入事务同一 selectedId 口径, 展示值与写入判定不打架。
   */
  observeReminderTables(onChange: (tables: TimeTableEntity[]) => void): () => void {
    const mapTables = (tables: TimeTableEntity[]): void => {
      const selectedId: number | null = getCurrentTableIdWithoutContext();
      const scope: Map<number, boolean> =
        resolveReminderTableScope(tables, selectedId === null ? -1 : selectedId);
      onChange(tables.map((t: TimeTableEntity): TimeTableEntity => {
        t.reminderEnabled = scope.get(t.id) === true;
        return t;
      }));
    };
    const key = randomUUID();
    ScheduleRepository.allTablesCallbacks.set(key, mapTables);
    // 立即推送当前值(与 observeAllTables 同语义, 失败推空列表)
    this.tableDao.getAll().then(mapTables).catch((error: Error): void => {
      console.error(`[ScheduleRepository] observeReminderTables failed: ${error.message}`);
      onChange([]);
    });
    return () => { ScheduleRepository.allTablesCallbacks.delete(key); };
  }

  /**
   * 课表级提醒开关写入 — 等同 Kotlin ScheduleRepository.setTableReminderEnabled (#143):
   * 首次手动改动时把当前全部生效值冻结成 override(否则第一次切开关会把整个作用域
   * 翻进"按 override"模式且其余表全成 false); 再写目标表。目标表不存在 → false 不动库。
   * 读-判-冻结-写整体在单事务内(kt:311-326 db.withTransaction), 插入失败整体回滚;
   * selectedId = AppPrefs.getCurrentTableId, 与 resolveReminderTables 同源。
   */
  async setTableReminderEnabled(id: number, enabled: boolean): Promise<boolean> {
    const changed: boolean = await this.database.runInTransaction<boolean>(async (): Promise<boolean> => {
      const tables: TimeTableEntity[] = await this.tableDao.getAll();
      const selectedId: number | null = getCurrentTableIdWithoutContext();
      const effective: Map<number, boolean> =
        resolveReminderTableScope(tables, selectedId === null ? -1 : selectedId);
      const target: TimeTableEntity | undefined = tables.find((t: TimeTableEntity): boolean => t.id === id);
      if (target === undefined) return false;
      if (effective.get(id) === enabled) return false;
      await this.captureForUndo();
      // 首次手动改动: 冻结整个可见作用域 — 对齐 Android "Freeze the entire visible selection"
      let customized: boolean = false;
      for (const t of tables) {
        if (t.reminderOverride !== null && t.reminderOverride !== undefined) {
          customized = true;
          break;
        }
      }
      if (!customized) {
        for (const t of tables) {
          const eff: boolean | undefined = effective.get(t.id);
          if (eff !== undefined) {
            await this.tableDao.setReminderEnabled(t.id, eff);
          }
        }
      }
      return (await this.tableDao.setReminderEnabled(id, enabled)) > 0;
    });
    if (!changed) return false;
    this.notifyAllTables();
    this.notifyTable(id);
    // 提醒开关页保存后自己等待一次重排, 这里只刷小组件, 避免两轮重排并发
    this.refreshWidgets();
    return true;
  }

  /** 等同 Kotlin: suspend fun getDefaultTable(): TimeTableEntity? */
  async getDefaultTable(): Promise<TimeTableEntity | null> { return this.tableDao.getDefault(); }

  /**
   * 等同 Kotlin: suspend fun insertTable(table: TimeTableEntity): Long
   * 若 isDefault=true 或这是第一个课表，自动设为默认
   */
  async insertTable(table: TimeTableEntity): Promise<number> {
    // 建表前拍快照 — 撤回后这张表不该存在(对齐 Android insertTable 的 captureForUndo)
    await this.captureForUndo();
    const databaseId = await this.tableDao.insert(table);
    // Previewer mock may return 0 and not persist rows. Use a positive local id
    // and mirror the row so UI navigation can still be tested end-to-end.
    const id = databaseId > 0 ? databaseId : ScheduleRepository.previewNextTableId++;
    table.id = id;
    if (databaseId <= 0) {
      const copy = new TimeTableEntity({
        id: id, name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
        nodesPerDay: table.nodesPerDay, timeJson: table.timeJson, color: table.color,
        isDefault: table.isDefault, smartConfigJson: table.smartConfigJson, createdAt: table.createdAt || Date.now()
      });
      ScheduleRepository.previewTables.push(copy);
    }
    try {
      if (table.isDefault || await this.tableDao.count() === 1) {
        await this.tableDao.setDefault(id);
        const local = ScheduleRepository.previewTables.find(t => t.id === id);
        if (local) {
          for (const t of ScheduleRepository.previewTables) t.isDefault = t.id === id;
        }
      }
      this.notifyAllTables();
      this.notifyTable(id);
      this.notifyWidget();
    } catch (e) {
      const detail: string = e instanceof Error ? e.message : String(e);
      console.error(`[ScheduleRepository] insertTable post-ops failed: ${detail}`);
      // 用户可见的错误文案走资源 (wc_repo_insert_post_failed), 按当前语言取;
      // 资源上下文不可用时只抛原始错误信息, 不再拼旧中文模板
      const ctx: Context | null = prefsContextOrNull();
      throw new Error(ctx !== null
        ? ctx.resourceManager.getStringByNameSync('wc_repo_insert_post_failed', id, detail)
        : detail);
    }
    return id;
  }

  /** 等同 Kotlin: suspend fun updateTable(table: TimeTableEntity) */
  async updateTable(table: TimeTableEntity): Promise<void> {
    // 改课表前拍快照 — 撤回后课表回到改之前(对齐 Android updateTable 的 captureForUndo)
    await this.captureForUndo();
    await this.tableDao.update(table);
    this.notifyAllTables();
    this.notifyTable(table.id);
    this.notifyWidget();
  }

  private static ownTimeTimeToNode(startTime: string, endTime: string,
    timeJson: string): [number, number] | null {
    const rows = parseTimeSlotRows(timeJson).slice()
      .sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
    if (rows.length === 0) return null;
    const startMinutes = parseClockMinutes(startTime);
    const endMinutes = parseClockMinutes(endTime);
    if (startMinutes < 0 || endMinutes < 0) return null;
    let startIndex = 0;
    for (let index = 0; index < rows.length; index++) {
      if (parseClockMinutes(rows[index].start) <= startMinutes) startIndex = index;
    }
    let endIndex = startIndex;
    for (let index = startIndex + 1; index < rows.length; index++) {
      if (parseClockMinutes(rows[index].start) < endMinutes) endIndex = index;
    }
    const startNode = rows[startIndex].node;
    const endNode = rows[endIndex].node;
    if (endNode < startNode) return null;
    return [startNode, endNode - startNode + 1];
  }

  private static cloneCourse(course: CourseEntity): CourseEntity {
    return new CourseEntity({
      id: course.id, groupId: course.groupId, tableId: course.tableId,
      courseName: course.courseName, teacher: course.teacher, room: course.room,
      note: course.note, alias: course.alias, day: course.day,
      startNode: course.startNode, step: course.step, startWeek: course.startWeek,
      endWeek: course.endWeek, type: course.type, selectedWeeks: course.selectedWeeks,
      color: course.color, colorMode: course.colorMode, ownTime: course.ownTime,
      isIrregularNode: course.isIrregularNode, isIrregularTime: course.isIrregularTime,
      startTime: course.startTime, endTime: course.endTime,
      credit: course.credit, level: course.level, fixedDate: course.fixedDate
    });
  }

  private static courseFromTable(table: TimeTableEntity,
    name: string | undefined,
    startDate: string | undefined,
    maxWeek: number | undefined,
    timeJson: string | undefined,
    smartConfigJson: string | undefined,
    nodesPerDay: number | undefined): TimeTableEntity {
    const finalName = name !== undefined ? name : table.name;
    const finalStartDate = startDate !== undefined ? startDate : table.startDate;
    const finalMaxWeek = maxWeek !== undefined ? maxWeek : table.maxWeek;
    const finalTimeJson = timeJson !== undefined ? timeJson : table.timeJson;
    const finalSmartConfigJson = smartConfigJson !== undefined ? smartConfigJson : table.smartConfigJson;
    const finalNodesPerDay = nodesPerDay !== undefined ? nodesPerDay : table.nodesPerDay;
    return new TimeTableEntity({
      id: table.id, name: finalName, startDate: finalStartDate, maxWeek: finalMaxWeek,
      nodesPerDay: finalNodesPerDay, timeJson: finalTimeJson,
      color: table.color, isDefault: table.isDefault, smartConfigJson: finalSmartConfigJson,
      createdAt: table.createdAt, periodTableId: table.periodTableId,
      preBindSnapshotJson: table.preBindSnapshotJson,
      reminderEnabled: table.reminderEnabled, reminderOverride: table.reminderOverride,
      importSourceJson: table.importSourceJson,
      jwSchoolSourceJson: table.jwSchoolSourceJson,
      jwSchoolSourceVerified: table.jwSchoolSourceVerified
    });
  }

  private async updateTableMetadata(table: TimeTableEntity,
    writeTimeDomain: boolean = false): Promise<void> {
    const current = await this.tableDao.getById(table.id);
    if (current === null) return;
    const merged = ScheduleRepository.courseFromTable(
      current,
      table.name,
      table.startDate,
      table.maxWeek,
      writeTimeDomain ? table.timeJson : undefined,
      writeTimeDomain ? table.smartConfigJson : undefined,
      writeTimeDomain ? table.nodesPerDay : undefined
    );
    if (!tableEquals(merged, current)) {
      // 改名、改日期、改周数同样是一次可撤回的改动 (对齐 Android updateTableMetadata)
      await this.captureForUndo();
      await this.tableDao.update(merged);
    }
    this.notifyAllTables();
    this.notifyTable(table.id);
    this.notifyWidget();
  }

  private async updateSharedPeriodPreservingEdgeCourses(
    table: PeriodTableEntity
  ): Promise<void> {
    const previous = await this.periodTableDao.getById(table.id);
    if (previous !== null && previous.timeJson !== table.timeJson) {
      const boundIds = await this.periodTableDao.boundTableIds(table.id);
      for (const tableId of boundIds) {
        const courses = await this.courseDao.getByTable(tableId);
        const remapped = remapRenumberedEdgeCourses(
          courses, previous.timeJson, table.timeJson
        );
        const changed: CourseEntity[] = [];
        for (let index = 0; index < remapped.length; index++) {
          if (!courseEquals(remapped[index], courses[index])) changed.push(remapped[index]);
        }
        for (const course of changed) await this.courseDao.update(course);
      }
    }
    table.updatedAt = Date.now();
    await this.periodTableDao.update(table);
  }

  async updateTableMetadataWithPeriodTable(table: TimeTableEntity,
    periodTable: PeriodTableEntity): Promise<void> {
    const current = await this.tableDao.getById(table.id);
    if (current === null) return;
    const existing = await this.periodTableDao.getById(periodTable.id);
    if (existing === null) return;
    await this.captureForUndo();
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      await this.tableDao.update(ScheduleRepository.courseFromTable(
        current, table.name, table.startDate, table.maxWeek,
        undefined, undefined, undefined
      ));
      await this.updateSharedPeriodPreservingEdgeCourses(periodTable);
    });
    this.notifyAllTables();
    this.notifyTable(table.id);
    this.notifyWidget();
  }

  async updateTableMetadataAndBind(table: TimeTableEntity,
    periodTableId: number | null,
    periodContent: PeriodTableEntity | null = null): Promise<void> {
    const current = await this.tableDao.getById(table.id);
    if (current === null) return;
    if (periodTableId !== null) {
      const target = await this.periodTableDao.getById(periodTableId);
      if (target === null) return;
    }
    if (periodContent !== null) {
      const content = await this.periodTableDao.getById(periodContent.id);
      if (content === null) return;
    }
    if (current.periodTableId === periodTableId && periodContent === null) {
      await this.updateTableMetadata(table, periodTableId === null);
      return;
    }
    await this.captureForUndo();
    let next: TimeTableEntity;
    if (current.periodTableId === null && periodTableId !== null) {
      next = TimeTableEntity.snapshotForBind(current, periodTableId);
    } else if (current.periodTableId !== null && periodTableId === null) {
      next = TimeTableEntity.restoredForUnbind(current);
      next.timeJson = table.timeJson;
      next.smartConfigJson = table.smartConfigJson;
      next.nodesPerDay = table.nodesPerDay;
    } else {
      next = ScheduleRepository.courseFromTable(
        current, undefined, undefined, undefined, undefined, undefined, undefined
      );
      next.periodTableId = periodTableId;
    }
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      if (periodContent !== null) {
        await this.updateSharedPeriodPreservingEdgeCourses(periodContent);
      }
      await this.tableDao.update(ScheduleRepository.courseFromTable(
        next, table.name, table.startDate, table.maxWeek,
        undefined, undefined, undefined
      ));
    });
    this.notifyAllTables();
    this.notifyTable(table.id);
    this.notifyWidget();
  }

  async updateTableRemappingCourses(table: TimeTableEntity,
    previousTimeJson: string | null = null): Promise<void> {
    const current = await this.tableDao.getById(table.id);
    if (current === null) return;
    const bound = current.periodTableId !== null
      ? await this.periodTableDao.getById(current.periodTableId) : null;
    const oldJson = previousTimeJson !== null ? previousTimeJson
      : (bound !== null ? bound.timeJson : current.timeJson);
    await this.captureForUndo();
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      await this.tableDao.update(table);
      if (table.timeJson !== oldJson) {
        const courses = await this.courseDao.getByTable(table.id);
        const edges = remapRenumberedEdgeCourses(courses, oldJson, table.timeJson);
        const remapped = courses.map((course: CourseEntity, index: number): CourseEntity => {
          if (course.isIrregularNode) return edges[index];
          if (course.ownTime) {
            const mapped = ScheduleRepository.ownTimeTimeToNode(
              course.startTime, course.endTime, table.timeJson
            );
            if (mapped === null) return ScheduleRepository.cloneCourse(course);
            return ScheduleRepository.courseFromCourse(course, mapped[0], mapped[1]);
          }
          const mappedNodes = remapCourseNodes(
            course.startNode, course.step, oldJson, table.timeJson
          );
          return ScheduleRepository.courseFromCourse(course, mappedNodes[0], mappedNodes[1]);
        });
        const changed: CourseEntity[] = [];
        for (let index = 0; index < remapped.length; index++) {
          if (!courseEquals(remapped[index], courses[index])) changed.push(remapped[index]);
        }
        for (const course of changed) await this.courseDao.update(course);
      }
    });
    this.notifyAllTables();
    this.notifyTable(table.id);
    this.notifyWidget();
  }

  private static courseFromCourse(course: CourseEntity, startNode: number,
    step: number): CourseEntity {
    const fresh = ScheduleRepository.cloneCourse(course);
    fresh.startNode = startNode;
    fresh.step = step;
    return fresh;
  }

  /**
   * 等同 Kotlin: suspend fun deleteTable(id: Long)
   * @param purgeOutsideDb 是否同时清掉不在数据库里的调休安排与闹钟。覆盖恢复在事务里删表,
   *   回滚救不回这两样, 所以传 false, 由它在提交成功后自己清
   */
  async deleteTable(id: number, purgeOutsideDb: boolean = true): Promise<void> {
    // 删表前拍快照 — 撤回后这张表连同它的课一起回来(对齐 Android deleteTable)
    await this.captureForUndo();
    if (purgeOutsideDb) {
      await this.deleteAndHandOver(id);
      // issue#44: 同步清该表调休映射(SharedPreferences 孤儿 key 防残留) — Android :500 同款
      await this.purgeTableSideData([id]);
    } else {
      // 覆盖恢复已在事务里且马上整库重建: 不另指继任者, 事务也不能嵌套
      await this.tableDao.deleteById(id);
    }
    this.notifyAllTables();
    this.notifyTable(id);
    this.notifyWidget();
  }

  /**
   * 删表并交接: 删的是默认表时在同一事务里指定最新创建的一张继任, 否则界面、小组件、
   * 提醒会各自回落到不同的表; 删的是当前选中表时改选默认表。
   */
  private async deleteAndHandOver(id: number): Promise<void> {
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      const wasDefault: boolean = (await this.tableDao.getDefault())?.id === id;
      await this.tableDao.deleteById(id);
      if (!wasDefault) return;
      const rest: TimeTableEntity[] = await this.tableDao.getAll();
      if (rest.length > 0) await this.tableDao.setDefault(rest[0].id);
    });
    const context: Context | null = prefsContextOrNull();
    if (context === null || getCurrentTableId(context) !== id) return;
    const successor: TimeTableEntity | null = await this.tableDao.getDefault();
    if (successor !== null) {
      setCurrentTableId(context, successor.id);
    } else {
      clearCurrentTableId(context);
    }
  }

  /** 清掉这些课表在库外的调休安排与闹钟, 原值挂到撤回快照上 */
  async purgeTableSideData(ids: number[]): Promise<void> {
    UndoManager.attachSideData(await this.swapTableSideData(
      ids.map((id: number): TableSideData => new TableSideData(id, [], []))));
  }

  /** 把各课表库外数据换成 entries 里的内容, 返回换下来的原值供反向恢复 */
  private async swapTableSideData(entries: TableSideData[]): Promise<TableSideData[]> {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) return entries;
    const previous: TableSideData[] = [];
    for (const entry of entries) {
      const taken: TableSideData = new TableSideData(entry.tableId, [], []);
      taken.alarmsOnly = entry.alarmsOnly;
      if (!entry.alarmsOnly) {
        try {
          taken.transfers = getHolidayTransfers(ctx, entry.tableId).slice();
          if (entry.transfers.length > 0) {
            setHolidayTransfers(ctx, entry.tableId, entry.transfers);
          } else {
            clearHolidayTransfers(ctx, entry.tableId);
          }
        } catch (e) {
          console.error('ScheduleRepository: swap holiday transfers failed', e);
        }
      }
      try {
        const scheduler: CalendarAlarmScheduler = new CalendarAlarmScheduler(ctx);
        const removed: Map<number, reminderAgentManager.ReminderRequest[]> =
          await scheduler.cancelForTables([entry.tableId]);
        taken.alarms = removed.get(entry.tableId) ?? [];
        if (entry.alarms.length > 0) {
          await scheduler.republish(entry.tableId, entry.alarms);
        }
      } catch (e) {
        console.error('ScheduleRepository: swap calendar alarms failed', e);
      }
      previous.push(taken);
    }
    return previous;
  }

  /** 撤掉该课表导入日历时排下的第一节闹钟, 否则删表后仍会响 */
  private async cancelCalendarAlarms(id: number): Promise<void> {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) return;
    try {
      await new CalendarAlarmScheduler(ctx).cancelForTables([id]);
    } catch (e) {
      console.error('ScheduleRepository: cancelCalendarAlarms failed', e);
    }
  }

  /** 弃置尚未保存的新表；删除与默认表恢复在同一事务内完成。 */
  async discardNewTable(id: number, previousDefaultId: number): Promise<number | null> {
    await this.captureForUndo();
    const fallbackId: number | null = await this.database.runInTransaction<number | null>(
      async (): Promise<number | null> => {
        await this.tableDao.deleteById(id);
        const remaining: TimeTableEntity[] = await this.tableDao.getAll();
        const fallback: TimeTableEntity | undefined = remaining.find(
          (table: TimeTableEntity): boolean => table.id === previousDefaultId)
          ?? remaining.find((table: TimeTableEntity): boolean => table.isDefault)
          ?? remaining[0];
        if (fallback === undefined) return null;
        await this.tableDao.setDefault(fallback.id);
        return fallback.id;
      });
    await this.cancelCalendarAlarms(id);
    this.notifyAllTables();
    this.notifyTable(id);
    this.notifyWidget();
    return fallbackId;
  }

  /**
   * 等同 Kotlin: suspend fun setDefault(id: Long)
   *
   * v7.10.16i 不捕获快照: 切表(选择哪个表是当前表)是导航动作, 不是课表数据改动 —
   * 捕获会让撤回键亮起、点了把用户切回原表(用户 2026-09-03「撤回键不是返回键」)。
   * 导入建新表路径的快照由同批内的 insertTable/insertCourses 捕获, 不受影响。
   */
  async setDefault(id: number): Promise<void> {
    await this.tableDao.setDefault(id);
    this.notifyAllTables();
    this.notifyWidget();
  }

  /** 等同 Kotlin: suspend fun tableCount(): Int */
  async tableCount(): Promise<number> { return this.tableDao.count(); }

  // ═══════════════════════════════════════════════════════════════════
  // Course
  // ═══════════════════════════════════════════════════════════════════

  /** 等同 Kotlin: fun observeCourses(tableId: Long): Flow<List<CourseEntity>> */
  observeCourses(tableId: number, onChange: (courses: CourseEntity[]) => void): () => void {
    const key = randomUUID();
    let inner = ScheduleRepository.coursesCallbacks.get(tableId);
    if (!inner) { inner = new Map(); ScheduleRepository.coursesCallbacks.set(tableId, inner); }
    inner.set(key, onChange);
    this.courseDao.getByTable(tableId).then((courses: CourseEntity[]) => {
      const result = courses.length > 0
        ? courses
        : ScheduleRepository.previewCourses.filter(c => c.tableId === tableId);
      onChange(result);
    }).catch((error: Error): void => {
      console.error(`[ScheduleRepository] observeCourses failed: ${error.message}`);
      // 失败时推送空列表
      onChange([]);
    });
    return () => {
      const m = ScheduleRepository.coursesCallbacks.get(tableId);
      if (m) { m.delete(key); if (m.size === 0) ScheduleRepository.coursesCallbacks.delete(tableId); }
    };
  }

  /** 等同 Kotlin: fun observeCoursesByDay(tableId: Long, day: Int): Flow<List<CourseEntity>> */
  observeCoursesByDay(tableId: number, day: number, onChange: (courses: CourseEntity[]) => void): () => void {
    const key = `${tableId}-${day}`;
    ScheduleRepository.coursesByDayCallbacks.set(key, onChange);
    this.courseDao.getByTableAndDayOnce(tableId, day).then(onChange).catch((error: Error): void => {
      console.error(`[ScheduleRepository] observeCoursesByDay failed: ${error.message}`);
      // 失败时推送空列表
      onChange([]);
    });
    return () => { ScheduleRepository.coursesByDayCallbacks.delete(key); };
  }

  /** 等同 Kotlin: suspend fun getCoursesByDayOnce(tableId: Long, day: Int): List<CourseEntity> */
  async getCoursesByDayOnce(tableId: number, day: number): Promise<CourseEntity[]> {
    return this.courseDao.getByTableAndDayOnce(tableId, day);
  }

  /** 等同 Kotlin: suspend fun getCourses(tableId: Long): List<CourseEntity> */
  async getCourses(tableId: number): Promise<CourseEntity[]> {
    const courses = await this.courseDao.getByTable(tableId);
    return courses.length > 0 ? courses : ScheduleRepository.previewCourses.filter(c => c.tableId === tableId);
  }

  /** 等同 Kotlin: suspend fun getCourse(id: Long): CourseEntity? */
  async getCourse(id: number): Promise<CourseEntity | null> {
    return this.courseDao.getById(id);
  }

  /**
   * 全库课程 — 等同 Kotlin `ScheduleRepository.getAllCourses()` (courseDao.getAll())。
   *
   * 用途: 课程配色重排要按全库 groupId (不分课表) 编排色相 —— 色相跟课程身份走,
   * 与课表无关 (course_colors 表键恒为 __global__)。
   */
  async getAllCourses(): Promise<CourseEntity[]> {
    const courses: CourseEntity[] = await this.courseDao.getAll();
    return courses.length > 0 ? courses : ScheduleRepository.previewCourses.slice();
  }

  /**
   * 等同 Kotlin: suspend fun insertCourse(course: CourseEntity): Long
   * 插入后通知 Widget 更新
   */
  async insertCourse(course: CourseEntity): Promise<number> {
    // 加课前拍快照 — 撤回后这门课不该存在(对齐 Android insertCourse 的 captureForUndo)
    await this.captureForUndo();
    const id = await this.courseDao.insert(course);
    await this.persistNewGroupHuesForNewRows([course]);
    this.notifyWidget();
    this.notifyCoursesForTable(course.tableId);
    return id;
  }

  /**
   * 等同 Kotlin: suspend fun insertCourses(courses: List<CourseEntity>): List<Long>
   * 自动给每门课分配 groupId：同名+同tableId 的课程共享一个 groupId
   */
  async insertCourses(courses: CourseEntity[]): Promise<number[]> {
    // 批量加课前拍快照 — 对齐 Android insertCourses 的 captureForUndo
    await this.captureForUndo();
    const roster: Map<string, string> = await this.knownNameRoster();
    const withGroupIds: CourseEntity[] = this.assignGroupIds(courses, roster);
    const ids = await this.courseDao.insertAll(withGroupIds);
    const finalIds: number[] = [];
    for (let i = 0; i < withGroupIds.length; i++) {
      const databaseId = ids[i];
      const id = databaseId > 0 ? databaseId : ScheduleRepository.previewNextCourseId++;
      withGroupIds[i].id = id;
      finalIds.push(id);
      if (databaseId <= 0) {
        ScheduleRepository.previewCourses.push(withGroupIds[i]);
      }
    }
    await this.persistNewGroupHuesForNewRows(withGroupIds);
    this.notifyWidget();
    const tableIds = new Set(courses.map(c => c.tableId));
    for (const tid of tableIds) {
      this.notifyCoursesForTable(tid);
    }
    return finalIds;
  }

  /**
   * 等同 Kotlin: suspend fun insertCoursesKeepingGroups(courses: List<CourseEntity>)
   * 绕过认亲与 groupId 再分配 — 行自带 groupId 原样落库。
   * 权威分区(sleepy-v1 token 分区)必须走这条路, 否则分区会被静默合并。
   */
  async insertCoursesKeepingGroups(courses: CourseEntity[]): Promise<number[]> {
    // 批量加课前拍快照 — 对齐 Android insertCoursesKeepingGroups 的 captureForUndo
    await this.captureForUndo();
    const rows: CourseEntity[] = courses.map((c: CourseEntity): CourseEntity => {
      const copy: CourseEntity = new CourseEntity({
        id: c.id, groupId: c.groupId, tableId: c.tableId, courseName: c.courseName,
        teacher: c.teacher, room: c.room, note: c.note, alias: c.alias, day: c.day,
        startNode: c.startNode, step: c.step, startWeek: c.startWeek, endWeek: c.endWeek,
        type: c.type, selectedWeeks: c.selectedWeeks, color: c.color, colorMode: c.colorMode, ownTime: c.ownTime,
        isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
        startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level,
        fixedDate: c.fixedDate
      });
      if (copy.groupId.trim().length === 0) {
        copy.groupId = randomUUID();
      }
      return copy;
    });
    const ids = await this.courseDao.insertAll(rows);
    const finalIds: number[] = [];
    for (let i = 0; i < rows.length; i++) {
      const databaseId = ids[i];
      const id = databaseId > 0 ? databaseId : ScheduleRepository.previewNextCourseId++;
      rows[i].id = id;
      finalIds.push(id);
      if (databaseId <= 0) {
        ScheduleRepository.previewCourses.push(rows[i]);
      }
    }
    // 权威分区导入同样会产生新组 → 也要补持久色相 (spec §2.3 时机4 / §2.4)
    await this.persistNewGroupHuesForNewRows(rows);
    this.notifyWidget();
    const tableIds = new Set(courses.map(c => c.tableId));
    for (const tid of tableIds) {
      this.notifyCoursesForTable(tid);
    }
    return finalIds;
  }

  /**
   * 全库同名课 → 旧 groupId 名册 — 认亲(spec §2.4)。
   * 同名冲突取首个(按 id 升序), 结果确定。
   */
  async knownNameRoster(): Promise<Map<string, string>> {
    return knownNameToGroupId(await this.courseDao.getAll());
  }

  /** 等同 Kotlin: suspend fun updateCourse(course: CourseEntity) */
  async updateCourse(course: CourseEntity): Promise<void> {
    // 改课前拍快照 — 撤回后课程回到改之前(对齐 Android updateCourse 的 captureForUndo)
    await this.captureForUndo();
    await this.courseDao.update(course);
    this.notifyWidget();
    this.notifyCoursesForTable(course.tableId);
  }

  /** 等同 Kotlin: suspend fun getGroupCourses(tableId: Long, groupId: String): List<CourseEntity> */
  async getGroupCourses(tableId: number, groupId: string): Promise<CourseEntity[]> {
    return this.courseDao.getByGroupId(tableId, groupId);
  }

  /**
   * 等同 Kotlin: suspend fun updateCourseGroup(tableId: Long, groupId: String, newCourses: List<CourseEntity>)
   * 编辑课程组：删除同 groupId 全部记录，插入新草稿
   *
   * ⚠️ 注意：如 DAO.replaceAll 可用，优先使用原子替换避免中间态数据丢失。
   * 当前实现：delete → insert，若 insert 失败课程数据将丢失。
   */
  async updateCourseGroup(tableId: number, groupId: string, newCourses: CourseEntity[]): Promise<void> {
    try {
      // 改课组前拍快照 — 撤回后整组课回到改之前
      // (对齐 Android saveCourseDraft 事务内的 captureForUndo)
      await this.captureForUndo();
      await this.database.runInTransaction<void>(async (): Promise<void> => {
        await this.courseDao.deleteByGroupId(tableId, groupId);
        await this.courseDao.insertAll(newCourses);
      });
      this.notifyWidget();
      this.notifyCoursesForTable(tableId);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      console.error(`[ScheduleRepository] updateCourseGroup failed: ${msg}`);
      // 重新抛出，让调用方 ViewModel 的 try/catch 捕获并展示错误;
      // 展示文案走资源 (wc_repo_update_group_failed), 按当前语言取
      const ctx: Context | null = prefsContextOrNull();
      throw new Error(ctx !== null
        ? ctx.resourceManager.getStringByNameSync('wc_repo_update_group_failed', msg)
        : msg);
    }
  }

  /** 等同 Kotlin: suspend fun deleteCourse(id: Long) */
  async deleteCourse(id: number): Promise<void> {
    // 删课前拍快照 — 撤回后这门课回来(对齐 Android deleteCourse 的 captureForUndo)
    await this.captureForUndo();
    const course = await this.courseDao.getById(id);
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      await this.courseDao.deleteById(id);
      if (course !== null) await this.reclaimUnusedEdgeNodes(course.tableId);
    });
    this.notifyWidget();
    if (course !== null) this.notifyCourseTableChanged(course.tableId);
  }

  /** 等同 Kotlin: suspend fun deleteCourseGroup(tableId: Long, groupId: String) */
  async deleteCourseGroup(tableId: number, groupId: string): Promise<void> {
    // 空分组号不能当删除条件, 否则整表未分组的课会被一起删掉 (对齐 Android 的防呆判断)
    if (groupId.trim().length === 0) return;
    // 删课组前拍快照 — 撤回后整组课回来(对齐 Android deleteCourseGroup 的 captureForUndo)
    await this.captureForUndo();
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      await this.courseDao.deleteByGroupId(tableId, groupId);
      await this.reclaimUnusedEdgeNodes(tableId);
    });
    this.notifyWidget();
    this.notifyCourseTableChanged(tableId);
  }

  /** 等同 Kotlin: suspend fun countCourses(tableId: Long): Int */
  async countCourses(tableId: number): Promise<number> { return this.courseDao.countByTable(tableId); }

  /** 等同 Kotlin: suspend fun totalCourseCount(): Int */
  async totalCourseCount(): Promise<number> { return this.courseDao.totalCount(); }

  /**
   * 等同 Kotlin: suspend fun replaceCourses(tableId: Long, courses: List<CourseEntity>)
   * 覆盖式导入（先删后插）
   *
   * authoritativeGroups = true 时保留解析端已生成的 groupId(sleepy-v1 token 分区)。
   */
  async replaceCourses(tableId: number, courses: CourseEntity[], authoritativeGroups: boolean = false): Promise<void> {
    // 覆盖导入前拍快照 — 撤回后目标表回到覆盖前
    // (对齐 Android updateImportedCourses 事务内的 captureForUndo)
    await this.captureForUndo();
    const withGroupIds: CourseEntity[] = authoritativeGroups
      ? courses.map((c: CourseEntity): CourseEntity => {
        const copy: CourseEntity = new CourseEntity({
          id: c.id, groupId: c.groupId, tableId: c.tableId, courseName: c.courseName,
          teacher: c.teacher, room: c.room, note: c.note, alias: c.alias, day: c.day,
          startNode: c.startNode, step: c.step, startWeek: c.startWeek, endWeek: c.endWeek,
          type: c.type, selectedWeeks: c.selectedWeeks, color: c.color, colorMode: c.colorMode, ownTime: c.ownTime,
          isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
          startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level,
          fixedDate: c.fixedDate
        });
        if (copy.groupId.trim().length === 0) {
          copy.groupId = randomUUID();
        }
        return copy;
      })
      : this.assignGroupIds(courses, await this.knownNameRoster());
    await this.courseDao.replaceAll(tableId, withGroupIds);
    // 覆盖导入会产生新组 → 也要补持久色相 (spec §2.3 时机4 / §2.4)
    await this.persistNewGroupHuesForNewRows(withGroupIds);
    this.notifyWidget();
    this.notifyCoursesForTable(tableId);
  }

  async updateImportedCourses(tableId: number, courses: CourseEntity[],
    incomingTimeJson: string = ''): Promise<void> {
    const table: TimeTableEntity | null = await this.tableDao.getById(tableId);
    if (table === null) {
      throw new Error('Target timetable no longer exists');
    }
    const existing: CourseEntity[] = await this.courseDao.getByTable(tableId);
    const existingIds: Set<number> = new Set<number>();
    for (const course of existing) {
      existingIds.add(course.id);
    }
    const retained: number[] = [];
    for (const course of courses) {
      if (course.id > 0) {
        retained.push(course.id);
      }
    }
    const retainedSet: Set<number> = new Set<number>(retained);
    if (retained.length !== retainedSet.size) {
      throw new Error('Updated course IDs must be unique and belong to the target timetable');
    }
    for (const id of retained) {
      if (!existingIds.has(id)) {
        throw new Error('Updated course IDs must be unique and belong to the target timetable');
      }
    }

    const bound: PeriodTableEntity | null = table.periodTableId !== null
      ? await this.periodTableDao.getById(table.periodTableId)
      : null;
    const effectiveTimeJson: string = bound !== null ? bound.timeJson : table.timeJson;
    const effectiveNodesPerDay: number = bound !== null ? bound.nodesPerDay : table.nodesPerDay;
    let incomingMaxNode: number = 0;
    for (const course of courses) {
      const endNode: number = course.startNode + course.step - 1;
      if (endNode > incomingMaxNode) {
        incomingMaxNode = endNode;
      }
    }
    const extended: string = mergeMostComplete(
      effectiveTimeJson, incomingTimeJson, Math.max(effectiveNodesPerDay, incomingMaxNode));
    await this.captureForUndo();

    const generatedGroups: Map<string, string> = new Map<string, string>();
    const rows: CourseEntity[] = courses.map((course: CourseEntity): CourseEntity => {
      const copy: CourseEntity = new CourseEntity({
        id: course.id, groupId: course.groupId, tableId: course.tableId,
        courseName: course.courseName, teacher: course.teacher, room: course.room,
        note: course.note, alias: course.alias, day: course.day,
        startNode: course.startNode, step: course.step, startWeek: course.startWeek,
        endWeek: course.endWeek, type: course.type, selectedWeeks: course.selectedWeeks,
        color: course.color, colorMode: course.colorMode, ownTime: course.ownTime,
        isIrregularNode: course.isIrregularNode, isIrregularTime: course.isIrregularTime,
        startTime: course.startTime, endTime: course.endTime,
        credit: course.credit, level: course.level, fixedDate: course.fixedDate
      });
      copy.id = Math.max(copy.id, 0);
      copy.tableId = tableId;
      if (copy.groupId.trim().length === 0) {
        const key = copy.courseName.trim().toLowerCase();
        const generated = generatedGroups.get(key);
        copy.groupId = generated !== undefined ? generated : randomUUID();
        if (generated === undefined) {
          generatedGroups.set(key, copy.groupId);
        }
      }
      return copy;
    });

    const retainedIds: Set<number> = new Set<number>();
    for (const course of rows) {
      if (course.id > 0) {
        retainedIds.add(course.id);
      }
    }
    const deletedIds: number[] = [];
    for (const course of existing) {
      if (!retainedIds.has(course.id)) {
        deletedIds.push(course.id);
      }
    }
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      for (const id of deletedIds) {
        await this.courseDao.deleteById(id);
      }
      for (const course of rows) {
        if (course.id > 0) {
          await this.courseDao.update(course);
        }
      }
      const inserts: CourseEntity[] = rows.filter(
        (course: CourseEntity): boolean => course.id === 0);
      if (inserts.length > 0) {
        await this.courseDao.insertAll(inserts);
        await this.persistNewGroupHuesForNewRows(inserts);
      }

      let maxNode: number = 0;
      for (const row of parseTimeSlotRows(extended)) {
        if (row.node > maxNode) {
          maxNode = row.node;
        }
      }
      if (maxNode <= 0) {
        maxNode = effectiveNodesPerDay;
      }
      if (bound !== null) {
        bound.timeJson = extended;
        bound.nodesPerDay = maxNode;
        await this.periodTableDao.update(bound);
      }
      let incomingMaxEndWeek: number = table.maxWeek;
      for (const row of rows) {
        incomingMaxEndWeek = Math.max(incomingMaxEndWeek, row.endWeek);
      }
      table.maxWeek = incomingMaxEndWeek;
      if (bound === null) {
        table.timeJson = extended;
        table.nodesPerDay = maxNode;
      }
      await this.tableDao.update(table);
      await this.tableDao.setDefault(tableId);
    });
    this.notifyWidget();
    this.notifyCourseTableChanged(tableId);
  }

  // ═══════════════════════════════════════════════════════════════════
  // 导入写入路径 — 对齐 Android ScheduleRepository.kt:133-308 (github/main c55bed567)
  // ═══════════════════════════════════════════════════════════════════

  /**
   * Back up and append in one action; a failed write leaves no partial backup.
   * 对齐 Android appendImportedCourses (ScheduleRepository.kt:134-195):
   * 备份、插课、改课表行在同一个数据库事务里提交, 中途失败整体回滚。
   */
  async appendImportedCourses(
    tableId: number,
    incoming: CourseEntity[],
    incomingTimeJson: string,
    incomingNodes: number,
    backupOriginal: boolean,
    appendConflicts: boolean,
    authoritativeGroups: boolean,
    backupName: string
  ): Promise<number> {
    // 读取、冲突过滤、节次覆核与撤销快照和写入同一事务, 中间不会插进别的改动
    const added: number = await this.database.runInTransaction<number>(async (): Promise<number> => {
      const table: TimeTableEntity | null = await this.tableDao.getById(tableId);
      if (table === null) {
        throw new Error('Target timetable no longer exists');
      }
      const bound: PeriodTableEntity | null = table.periodTableId !== null
        ? await this.periodTableDao.getById(table.periodTableId)
        : null;
      const effectiveTimeJson: string = bound !== null ? bound.timeJson : table.timeJson;
      const effectiveNodesPerDay: number = bound !== null ? bound.nodesPerDay : table.nodesPerDay;
      const existing: CourseEntity[] = await this.courseDao.getByTable(tableId);
      let incomingMaxEnd: number = 0;
      for (const c of incoming) {
        const end: number = c.startNode + c.step - 1;
        if (end > incomingMaxEnd) { incomingMaxEnd = end; }
      }
      const extended: string = timeJsonForAppend(
        effectiveTimeJson, incomingTimeJson, Math.max(incomingNodes, incomingMaxEnd), bound !== null);
      const accepted: CourseEntity[] = selectIncoming(incoming, existing, appendConflicts, extended);
      if (accepted.length === 0) { return 0; }
      // 覆核: 课程必须都有对应作息行 (Android requireImportPeriodCoverage → slot_time_required)
      const missingNode: number | null = firstMissingCourseNode(accepted, parseTimeSlotRows(extended));
      if (missingNode !== null) {
        const ctx: Context | null = prefsContextOrNull();
        const msg: string = ctx !== null
          ? ctx.resourceManager.getStringByNameSync('slot_time_required', missingNode)
          : `slot_time_required:${missingNode}`;
        throw new Error(msg);
      }
      await this.captureForUndo();
      if (backupOriginal) {
        const effective: TimeTableEntity = bound === null ? table
          : table.withPeriodFields(bound.nodesPerDay, bound.timeJson, bound.smartConfigJson);
        await this.insertImportBackup(effective, existing, backupName);
      }
      // Imported group IDs must not merge with a group already present in the target.
      const groups: Map<string, string> = new Map();
      const emptyRoster: Map<string, string> = new Map();
      const base: CourseEntity[] = authoritativeGroups
        ? accepted
        : this.assignGroupIds(accepted, emptyRoster);
      const prepared: CourseEntity[] = base.map((c: CourseEntity): CourseEntity => {
        if (c.groupId.trim().length === 0) {
          return this.copyCourseForTable(c, tableId, randomUUID());
        }
        let mapped: string | undefined = groups.get(c.groupId);
        if (mapped === undefined) {
          mapped = randomUUID();
          groups.set(c.groupId, mapped);
        }
        return this.copyCourseForTable(c, tableId, mapped);
      });
      await this.insertCoursesForImport(prepared);
      await this.persistNewGroupHuesForNewRows(prepared);
      let maxNode: number = effectiveNodesPerDay;
      for (const r of parseTimeSlotRows(extended)) {
        if (r.node > maxNode) { maxNode = r.node; }
      }
      let acceptedMaxEndWeek: number = 0;
      for (const c of accepted) {
        if (c.endWeek > acceptedMaxEndWeek) { acceptedMaxEndWeek = c.endWeek; }
      }
      table.maxWeek = Math.max(table.maxWeek, acceptedMaxEndWeek);
      table.timeJson = bound !== null ? table.timeJson : extended;
      table.nodesPerDay = bound !== null ? table.nodesPerDay : maxNode;
      await this.tableDao.update(table);
      // The import result, never its backup, remains the active timetable.
      await this.tableDao.setDefault(tableId);
      return accepted.length;
    });
    if (added === 0) { return 0; }
    this.notifyAllTables();
    this.notifyTable(tableId);
    this.notifyCoursesForTable(tableId);
    this.notifyWidget();
    return added;
  }

  /**
   * 导入改动课表之前先复制一份, 返回备份的课表 id; 须在导入事务里调用。
   * 对齐 Android insertImportBackup。effective 是套用绑定作息后的课表。
   */
  private async insertImportBackup(
    effective: TimeTableEntity, existing: CourseEntity[], backupName: string
  ): Promise<number> {
    const tableNames: string[] = (await this.tableDao.getAll()).map((t: TimeTableEntity): string => t.name);
    const periodNames: string[] = (await this.periodTableDao.getAll()).map((p: PeriodTableEntity): string => p.name);
    // Freeze the effective bell schedule so a later shared-schedule update cannot change the backup.
    const backup: TimeTableEntity = new TimeTableEntity({
      id: 0,
      name: suggestUniqueName(backupName, tableNames, periodNames),
      startDate: effective.startDate,
      maxWeek: effective.maxWeek,
      nodesPerDay: effective.nodesPerDay,
      timeJson: effective.timeJson,
      color: effective.color,
      isDefault: false,
      periodTableId: null,
      smartConfigJson: effective.smartConfigJson,
      importSourceJson: effective.importSourceJson,
      preBindSnapshotJson: '',
      reminderEnabled: false,
      reminderOverride: null,
      jwSchoolSourceJson: '',
      jwSchoolSourceVerified: false,
      createdAt: Date.now()
    });
    const backupId: number = await this.insertTableForImport(backup);
    await this.insertCoursesForImport(existing.map((c: CourseEntity): CourseEntity => {
      return this.copyCourseForTable(c, backupId, c.groupId);
    }));
    return backupId;
  }

  /**
   * 用导入内容覆盖一张课表的名称、开学日期、作息与课程, 全部写入共用一个事务。
   * 课表 id、颜色与提醒设置保留; 共享作息表只会换绑, 不会被改写。
   * 对齐 Android replaceTableWithImport。
   */
  async replaceTableWithImport(
    tableId: number,
    imported: TimeTableEntity,
    courses: CourseEntity[],
    periodTable: PeriodTableEntity | null,
    bindPeriodTableId: number | null,
    keepGroups: boolean,
    backupName: string | null
  ): Promise<void> {
    if (courses.length === 0) {
      throw new Error('Replacing a timetable needs at least one course');
    }
    if (imported.maxWeek <= 0) {
      throw new Error('Week count must be positive');
    }
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      const table: TimeTableEntity | null = await this.tableDao.getById(tableId);
      if (table === null) {
        throw new Error('Target timetable no longer exists');
      }
      const bound: PeriodTableEntity | null = bindPeriodTableId !== null
        ? await this.periodTableDao.getById(bindPeriodTableId) : null;
      if (bindPeriodTableId !== null && bound === null) {
        throw new Error('Selected period table no longer exists');
      }
      const coverageJson: string = bound !== null ? bound.timeJson
        : (periodTable !== null ? periodTable.timeJson : imported.timeJson);
      const missing: number | null = firstMissingCourseNode(courses, parseTimeSlotRows(coverageJson));
      if (missing !== null) {
        const ctx: Context | null = prefsContextOrNull();
        throw new Error(ctx !== null
          ? ctx.resourceManager.getStringByNameSync('slot_time_required', missing)
          : `slot_time_required:${missing}`);
      }
      await this.captureForUndo();
      if (backupName !== null) {
        const current: PeriodTableEntity | null = table.periodTableId !== null
          ? await this.periodTableDao.getById(table.periodTableId) : null;
        const existing: CourseEntity[] = await this.courseDao.getByTable(tableId);
        const backupId: number = await this.insertImportBackup(hydrateTable(table, current), existing, backupName);
        // 插入失败时接口可能只返回 -1 而不抛错, 所以删除之前先确认备份真的写进去了
        if ((await this.courseDao.getByTable(backupId)).length !== existing.length) {
          throw new Error('Backup was not saved');
        }
      }
      // 删除之前读名册: 再次导入的同名课程沿用原来的颜色
      const roster: Map<string, string> = await this.knownNameRoster();
      const otherNames: string[] = (await this.tableDao.getAll())
        .filter((t: TimeTableEntity): boolean => t.id !== tableId)
        .map((t: TimeTableEntity): string => t.name);
      const periodNames: string[] = (await this.periodTableDao.getAll()).map((p: PeriodTableEntity): string => p.name);
      const name: string = imported.name === table.name ? table.name
        : suggestUniqueName(imported.name, otherNames, periodNames);
      let periodId: number | null = bindPeriodTableId;
      if (periodId === null && periodTable !== null) {
        periodId = await this.periodTableDao.insert(new PeriodTableEntity({
          name: suggestUniqueName(periodTable.name, otherNames.concat([name]), periodNames),
          nodesPerDay: periodTable.nodesPerDay,
          timeJson: periodTable.timeJson,
          smartConfigJson: periodTable.smartConfigJson,
          comboScheduleJson: periodTable.comboScheduleJson
        }));
        if (periodId <= 0) { throw new Error('Period table was not saved'); }
      }
      const rows: CourseEntity[] = courses.map((c: CourseEntity): CourseEntity => {
        return this.copyCourseForTable(c, tableId, c.groupId);
      });
      const prepared: CourseEntity[] = keepGroups ? rows : this.assignGroupIds(rows, roster);
      await this.courseDao.deleteByTableId(tableId);
      const ids: number[] = await this.courseDao.insertAll(prepared);
      if (ids.length !== prepared.length || ids.some((id: number): boolean => id <= 0)) { throw new Error('Courses were not saved'); }
      await this.persistNewGroupHuesForNewRows(prepared);
      table.name = name;
      table.startDate = imported.startDate;
      table.maxWeek = imported.maxWeek;
      table.nodesPerDay = imported.nodesPerDay;
      table.timeJson = imported.timeJson;
      table.smartConfigJson = imported.smartConfigJson;
      table.periodTableId = periodId;
      table.preBindSnapshotJson = '';
      table.importSourceJson = imported.importSourceJson;
      table.jwSchoolSourceJson = imported.jwSchoolSourceJson;
      table.jwSchoolSourceVerified = imported.jwSchoolSourceVerified;
      await this.tableDao.update(table);
      await this.tableDao.setDefault(tableId);
    });
    // 以前导入系统日历时排的第一节闹钟对应旧课程, 清掉; 原值挂到撤回快照上
    const alarms: TableSideData = new TableSideData(tableId, [], []);
    alarms.alarmsOnly = true;
    UndoManager.attachSideData(await this.swapTableSideData([alarms]));
    // 课表页优先显示选中的课表, 只设默认不会切过去
    const context: Context | null = prefsContextOrNull();
    if (context !== null) { setCurrentTableId(context, tableId); }
    this.notifyAllTables();
    this.notifyTable(tableId);
    this.notifyCoursesForTable(tableId);
    this.notifyWidget();
  }

  /**
   * Create a timetable from parsed import data — new-table write path.
   * All writes share one RDB transaction, so a failed import leaves nothing behind.
   * 对齐 Android importNewTable:
   * 周数正数闸 → 绑定作息存在闸 → 课程节次覆核 → 快照 → 首表默认 →
   * 作息落库(名称避让) → 课表落库(名称避让, 首表默认) → 课程落库 → 认亲/保留分组。
   */
  async importNewTable(
    table: TimeTableEntity,
    courses: CourseEntity[],
    periodTable: PeriodTableEntity | null,
    bindPeriodTableId: number | null,
    keepGroups: boolean
  ): Promise<number> {
    if (table.maxWeek <= 0) {
      throw new Error('Week count must be positive');
    }
    const bound: PeriodTableEntity | null = bindPeriodTableId !== null
      ? await this.periodTableDao.getById(bindPeriodTableId)
      : null;
    if (bindPeriodTableId !== null && bound === null) {
      throw new Error('Selected period table no longer exists');
    }
    if (bindPeriodTableId === null || bound !== null) {
      const coverageJson: string = bound !== null ? bound.timeJson
        : (periodTable !== null ? periodTable.timeJson : table.timeJson);
      const missing: number | null = firstMissingCourseNode(courses, parseTimeSlotRows(coverageJson));
      if (missing !== null) {
        const ctx: Context | null = prefsContextOrNull();
        throw new Error(ctx !== null
          ? ctx.resourceManager.getStringByNameSync('slot_time_required', missing)
          : `slot_time_required:${missing}`);
      }
    }
    await this.captureForUndo();
    const tableNames: string[] = (await this.tableDao.getAll()).map((t: TimeTableEntity): string => t.name);
    const periodNames: string[] = (await this.periodTableDao.getAll()).map((p: PeriodTableEntity): string => p.name);
    const isFirst: boolean = (await this.tableDao.count()) === 0;
    const newId: number = await this.database.runInTransaction<number>(async (): Promise<number> => {
      let periodId: number | null = bindPeriodTableId;
      if (periodId === null && periodTable !== null) {
        const period = new PeriodTableEntity({
          name: suggestUniqueName(periodTable.name, tableNames.concat([table.name]), periodNames),
          nodesPerDay: periodTable.nodesPerDay,
          timeJson: periodTable.timeJson,
          smartConfigJson: periodTable.smartConfigJson,
          comboScheduleJson: periodTable.comboScheduleJson
        });
        periodId = await this.periodTableDao.insert(period);
      }
      table.periodTableId = periodId;
      table.isDefault = isFirst;
      table.name = suggestUniqueName(table.name, tableNames, periodNames);
      const insertedId: number = await this.insertTableForImport(table);
      const rows: CourseEntity[] = courses.map((c: CourseEntity): CourseEntity => {
        return this.copyCourseForTable(c, insertedId, c.groupId);
      });
      const prepared: CourseEntity[] = keepGroups
        ? rows
        : normalizedImportGroups(rows, await this.knownNameRoster(), randomUUID);
      await this.insertCoursesForImport(prepared);
      await this.persistNewGroupHuesForNewRows(prepared);
      if (isFirst) {
        await this.tableDao.setDefault(insertedId);
      }
      return insertedId;
    });
    this.notifyAllTables();
    this.notifyTable(newId);
    this.notifyCoursesForTable(newId);
    this.notifyWidget();
    return newId;
  }

  /**
   * Per-field course copy for the import write path — id reset to 0 so the
   * DAO inserts a fresh row; only tableId/groupId are overridden.
   */
  private copyCourseForTable(c: CourseEntity, tableId: number, groupId: string): CourseEntity {
    return new CourseEntity({
      id: 0, groupId: groupId, tableId: tableId, courseName: c.courseName,
      teacher: c.teacher, room: c.room, note: c.note, alias: c.alias, day: c.day,
      startNode: c.startNode, step: c.step, startWeek: c.startWeek, endWeek: c.endWeek,
      type: c.type, selectedWeeks: c.selectedWeeks, color: c.color, colorMode: c.colorMode, ownTime: c.ownTime,
      isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
      startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level,
      fixedDate: c.fixedDate
    });
  }

  /**
   * Raw table insert for the import path — no captureForUndo (the caller
   * takes one snapshot for the whole import), no setDefault, no notifications.
   * Mirrors the Previewer mock like insertTable so UI tests still navigate.
   */
  private async insertTableForImport(table: TimeTableEntity): Promise<number> {
    const databaseId: number = await this.tableDao.insert(table);
    const id: number = databaseId > 0 ? databaseId : ScheduleRepository.previewNextTableId++;
    table.id = id;
    if (databaseId <= 0) {
      const copy = new TimeTableEntity({
        id: id, name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
        nodesPerDay: table.nodesPerDay, timeJson: table.timeJson, color: table.color,
        isDefault: table.isDefault, smartConfigJson: table.smartConfigJson, createdAt: table.createdAt || Date.now()
      });
      ScheduleRepository.previewTables.push(copy);
    }
    return id;
  }

  /**
   * Raw bulk insert for the import path — no captureForUndo, no hues, no
   * notifications; mirrors the Previewer mock like insertCoursesKeepingGroups.
   */
  private async insertCoursesForImport(rows: CourseEntity[]): Promise<void> {
    const ids = await this.courseDao.insertAll(rows);
    for (let i = 0; i < rows.length; i++) {
      const databaseId = ids[i];
      const id = databaseId > 0 ? databaseId : ScheduleRepository.previewNextCourseId++;
      rows[i].id = id;
      if (databaseId <= 0) {
        ScheduleRepository.previewCourses.push(rows[i]);
      }
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // PeriodTable (issue#40 独立时间节次表)
  // ═══════════════════════════════════════════════════════════════════

  /** 等同 Kotlin: suspend fun getAllPeriodTables(): List<PeriodTableEntity> */
  async getAllPeriodTables(): Promise<PeriodTableEntity[]> {
    return this.periodTableDao.getAll();
  }

  /** 等同 Kotlin: suspend fun getPeriodTable(id: Long): PeriodTableEntity? */
  async getPeriodTable(id: number): Promise<PeriodTableEntity | null> {
    return this.periodTableDao.getById(id);
  }

  /** 等同 Kotlin: fun observeAllPeriodTables(): Flow<List<PeriodTableEntity>> */
  observeAllPeriodTables(onChange: (tables: PeriodTableEntity[]) => void): () => void {
    return this.periodTableDao.observeAll(onChange);
  }

  /**
   * 有效时间节次表解析 — 绑定表存在 → 返回它;
   * 绑定指向已删除的 id 或未绑定 → null, 调用方回退自身兼容列。
   */
  async effectivePeriodTable(tableId: number): Promise<PeriodTableEntity | null> {
    const table: TimeTableEntity | null = await this.tableDao.getById(tableId);
    if (table === null) return null;
    const boundId: number | null = table.periodTableId;
    if (boundId === null) return null;
    return this.periodTableDao.getById(boundId);
  }

  /** 新建时间节次表, 返回新 id */
  async insertPeriodTable(table: PeriodTableEntity): Promise<number> {
    // 建作息表前拍快照 — 撤回后这张作息表不该存在
    // (对齐 Android insertPeriodTable 的 captureForUndo)
    await this.captureForUndo();
    const now: number = Date.now();
    if (table.createdAt === 0) {
      table.createdAt = now;
      table.updatedAt = now;
    }
    return this.periodTableDao.insert(table);
  }

  /** 复制时间节次表 — 原表与原绑定关系零改动, 返回新副本 id。源不存在返回 -1 */
  /**
   * v7.10.15 创建课表副本(一键, 无弹窗) — 全量复制表配置+全部课程:
   *   - 命名按「原名2/3」自动顺延去重 (suggestUniqueName, 名单含课表名与作息表名,
   *     全域互斥, 与 Android 同口径从"原名2"起跳)
   *   - 副本不接管默认表 (isDefault=false), 不切当前选中
   *   - reminderOverride 清空 / 教务源字段清空 (Android source.copy 同款);
   *     preBindSnapshotJson / importSourceJson / periodTableId 原样携带 (Android copy 未清)
   *   - groupId 整组映射新 UUID — 同一门课的节次共享新组 ID, 副本内仍可整组编辑;
   *     走 insertCoursesKeepingGroups 绕过认亲, 携带的组 ID 不被重分配
   *   - 建表+插课是一个撤回动作 — beginBatch 保首快照, 撤回一次整步回退
   *     (v7.10.16w: 此前两步写两次覆盖快照, 撤回只删掉课程行留下空表壳)
   *
   * 等同 Android ScheduleViewModel.duplicateTable (ledger 核实的一键口径):
   * 源不存在返回 -1。
   */
  async duplicateTable(id: number, requestedName?: string): Promise<number> {
    const source: TimeTableEntity | null = await this.getTable(id);
    if (source === null) return -1;
    const tables: TimeTableEntity[] = await this.getAllTables();
    const periods: PeriodTableEntity[] = await this.getAllPeriodTables();
    const name: string = requestedName !== undefined && requestedName.length > 0
      ? requestedName
      : suggestUniqueName(
          source.name,
          tables.map((t: TimeTableEntity): string => t.name),
          periods.map((p: PeriodTableEntity): string => p.name)
        );
    const courses: CourseEntity[] = await this.getCourses(id);
    UndoManager.beginBatch();
    let newId: number = -1;
    try {
      const copy: TimeTableEntity = new TimeTableEntity({
        name: name,
        startDate: source.startDate,
        maxWeek: source.maxWeek,
        nodesPerDay: source.nodesPerDay,
        timeJson: source.timeJson,
        color: source.color,
        isDefault: false,
        smartConfigJson: source.smartConfigJson,
        createdAt: Date.now(),
        periodTableId: source.periodTableId,
        preBindSnapshotJson: source.preBindSnapshotJson,
        reminderEnabled: source.reminderEnabled,
        reminderOverride: null,
        importSourceJson: source.importSourceJson,
        jwSchoolSourceJson: '',
        jwSchoolSourceVerified: false
      });
      // 建表与插课同一事务, 中途失败不留空表或缺课的副本
      newId = await this.database.runInTransaction<number>(async (): Promise<number> => {
        const inserted: number = await this.insertTable(copy);
        if (courses.length > 0 && inserted > 0) {
          // groupId 整组映射新 UUID — 同一门课的节次共享新组 ID, 副本内仍可整组编辑
          const groupMap: Map<string, string> = new Map<string, string>();
          for (const c of courses) {
            groupMap.set(c.groupId, randomUUID());
          }
          await this.insertCoursesKeepingGroups(courses.map((c: CourseEntity): CourseEntity => {
            return new CourseEntity({
              id: 0,
              groupId: groupMap.get(c.groupId) ?? c.groupId,
              tableId: inserted,
              courseName: c.courseName,
              teacher: c.teacher,
              room: c.room,
              note: c.note,
              alias: c.alias,
              day: c.day,
              startNode: c.startNode,
              step: c.step,
              startWeek: c.startWeek,
              endWeek: c.endWeek,
              type: c.type,
              selectedWeeks: c.selectedWeeks,
              color: c.color,
              colorMode: c.colorMode,
              ownTime: c.ownTime,
              isIrregularNode: c.isIrregularNode,
              isIrregularTime: c.isIrregularTime,
              startTime: c.startTime,
              endTime: c.endTime,
              credit: c.credit,
              level: c.level,
              fixedDate: c.fixedDate
            });
          }));
        }
        return inserted;
      });
    } catch (e) {
      // 事务内已通知过观察者, 回滚后再通知一次撤掉半成品
      this.notifyAllTables();
      throw new Error(e instanceof Error ? e.message : String(e));
    } finally {
      UndoManager.endBatch();
    }
    this.notifyWidget();
    return newId;
  }

  async copyPeriodTable(sourceId: number): Promise<number> {
    return this.copyPeriodTableAs(sourceId, '');
  }

  /** 按指定名复制时间节次表 — 返回新副本 id, 源不存在返回 -1 */
  async copyPeriodTableAs(sourceId: number, newName: string): Promise<number> {
    const src: PeriodTableEntity | null = await this.periodTableDao.getById(sourceId);
    if (src === null) return -1;
    // 复制前拍快照 — 撤回后副本消失, 原表原样
    // (对齐 Android copyPeriodTable / copyPeriodTableAs 的 captureForUndo)
    await this.captureForUndo();
    const copy: PeriodTableEntity = new PeriodTableEntity({
      id: 0,
      name: newName === '' ? src.name : newName,
      nodesPerDay: src.nodesPerDay,
      timeJson: src.timeJson,
      smartConfigJson: src.smartConfigJson,
      comboScheduleJson: src.comboScheduleJson,
      createdAt: Date.now(),
      updatedAt: Date.now()
    });
    return this.periodTableDao.insert(copy);
  }

  /** 修改时间节次表内容 — 更新实体 + updatedAt */
  async updatePeriodTable(table: PeriodTableEntity): Promise<void> {
    await this.captureForUndo();
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      await this.updateSharedPeriodPreservingEdgeCourses(table);
    });
    this.notifyWidget();
    const boundIds = await this.periodTableDao.boundTableIds(table.id);
    for (const tableId of boundIds) {
      this.notifyTable(tableId);
    }
    this.notifyAllTables();
  }

  /**
   * 删除时间节次表 — 先把绑定作息冻结进每张课表, 再移除共享作息来源。
   * ignoreBoundGuard 为备份覆盖流程保留兼容参数; 删除前仍处理任何绑定, 避免悬空引用。
   */
  async deletePeriodTable(id: number, ignoreBoundGuard: boolean = false): Promise<boolean> {
    const period: PeriodTableEntity | null = await this.periodTableDao.getById(id);
    if (period === null) return false;
    const boundTables: TimeTableEntity[] = await this.tableDao.getAllBoundTo(id);
    await this.captureForUndo();
    await this.database.runInTransaction<void>(async (): Promise<void> => {
      for (const table of boundTables) {
        const frozen = new TimeTableEntity({
          id: table.id, name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
          nodesPerDay: period.nodesPerDay, timeJson: period.effectiveTimeJson(), color: table.color,
          isDefault: table.isDefault, smartConfigJson: period.smartConfigJson,
          createdAt: table.createdAt, periodTableId: null, preBindSnapshotJson: '',
          reminderEnabled: table.reminderEnabled, reminderOverride: table.reminderOverride,
          importSourceJson: table.importSourceJson, jwSchoolSourceJson: table.jwSchoolSourceJson,
          jwSchoolSourceVerified: table.jwSchoolSourceVerified
        });
        await this.tableDao.update(frozen);
      }
      await this.periodTableDao.deleteById(id);
    });
    this.notifyAllTables();
    for (const table of boundTables) this.notifyTable(table.id);
    this.notifyWidget();
    return true;
  }

  /** 引用此时间节次表的课表数量 */
  async boundTableCount(periodTableId: number): Promise<number> {
    return this.periodTableDao.boundTableCount(periodTableId);
  }

  /** 绑定到指定作息表的全部课表 */
  async getTablesBoundTo(periodTableId: number): Promise<TimeTableEntity[]> {
    return this.tableDao.getAllBoundTo(periodTableId);
  }

  /**
   * 绑定/解绑独立作息表 — 绑定是单向指针, 不改本课表的兼容列。
   * 首次绑定(null → 非 null)时把兼容列存入 preBindSnapshotJson;
   * 解绑时恢复首次绑定前的兼容列并清空快照。
   */
  async bindPeriodTable(timeTableId: number, periodTableId: number | null): Promise<void> {
    const table: TimeTableEntity | null = await this.tableDao.getById(timeTableId);
    if (table === null) return;
    if (periodTableId !== null) {
      const target: PeriodTableEntity | null = await this.periodTableDao.getById(periodTableId);
      if (target === null) return;
    }
    if (table.periodTableId === periodTableId) return;
    // 绑定/解绑前拍快照 — 撤回后绑定关系回到绑之前
    // (对齐 Android bindPeriodTable 的 captureForUndo)
    await this.captureForUndo();
    let next: TimeTableEntity;
    if (table.periodTableId === null && periodTableId !== null) {
      next = TimeTableEntity.snapshotForBind(table, periodTableId);
    } else if (table.periodTableId !== null && periodTableId === null) {
      next = TimeTableEntity.restoredForUnbind(table);
    } else {
      next = new TimeTableEntity({
        id: table.id, name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
        nodesPerDay: table.nodesPerDay, timeJson: table.timeJson, color: table.color,
        isDefault: table.isDefault, smartConfigJson: table.smartConfigJson, createdAt: table.createdAt,
        periodTableId: periodTableId, preBindSnapshotJson: table.preBindSnapshotJson,
        reminderEnabled: table.reminderEnabled, reminderOverride: table.reminderOverride,
        importSourceJson: table.importSourceJson, jwSchoolSourceJson: table.jwSchoolSourceJson,
        jwSchoolSourceVerified: table.jwSchoolSourceVerified
      });
    }
    await this.tableDao.update(next);
    this.notifyAllTables();
    this.notifyTable(timeTableId);
    this.notifyWidget();
  }

  // ═══════════════════════════════════════════════════════════════════
  // ImportDraft (issue#39 导入草稿)
  // ═══════════════════════════════════════════════════════════════════

  /** 等同 Kotlin: suspend fun get(id: String): ImportDraftEntity? */
  async getImportDraft(id: string): Promise<ImportDraftEntity | null> {
    return this.importDraftDao.getById(id);
  }

  /** 等同 Kotlin: suspend fun getAll(): List<ImportDraftEntity> */
  async getAllImportDrafts(): Promise<ImportDraftEntity[]> {
    return this.importDraftDao.getAll();
  }

  /** 保存草稿 — id 由调用方提供, 同一 id 重试幂等 */
  async saveImportDraft(draft: ImportDraftEntity): Promise<void> {
    await this.importDraftDao.upsert(draft);
  }

  /** 更新草稿内容 */
  async updateImportDraft(draft: ImportDraftEntity): Promise<void> {
    await this.importDraftDao.update(draft);
  }

  /** 删除草稿 */
  async deleteImportDraft(id: string): Promise<void> {
    await this.importDraftDao.deleteById(id);
  }

  /** 清空全部草稿 */
  async clearAllImportDrafts(): Promise<void> {
    await this.importDraftDao.deleteAll();
  }

  // ═══════════════════════════════════════════════════════════════════
  // CalendarImportRecord (系统日历导入记录)
  // ═══════════════════════════════════════════════════════════════════

  /** 某课表下由 Sleepy 管理的全部日历事件记录 */
  async getCalendarImportRecords(tableId: number): Promise<CalendarImportRecordEntity[]> {
    return this.calendarImportRecordDao.forTable(tableId);
  }

  /** 按 (课表, 课程, 日期, 日历) 四元组查唯一记录 */
  async findCalendarImportRecord(
    tableId: number, courseId: number, eventDate: string, calendarId: number
  ): Promise<CalendarImportRecordEntity | null> {
    return this.calendarImportRecordDao.find(tableId, courseId, eventDate, calendarId);
  }

  /** 写入/覆盖一条日历导入记录 */
  async upsertCalendarImportRecord(record: CalendarImportRecordEntity): Promise<number> {
    return this.calendarImportRecordDao.upsert(record);
  }

  /** 删除一条日历导入记录 */
  async deleteCalendarImportRecord(id: number): Promise<void> {
    await this.calendarImportRecordDao.deleteById(id);
  }

  /** 清空某课表的全部日历导入记录 */
  async deleteCalendarImportRecordsForTable(tableId: number): Promise<void> {
    await this.calendarImportRecordDao.deleteForTable(tableId);
  }

  // ═══════════════════════════════════════════════════════════════════
  // CourseColor (课程持久色相)
  // ═══════════════════════════════════════════════════════════════════

  /**
   * 刷新渲染用持久色相快照 — 对齐 Android `CourseHueStore.refresh(ctx)`。
   *
   * CLASSIC 档 → 空快照 (红线: 渲染零变化, 走 stableHue 老路径);
   * 其它档 → 直读 course_colors 表并写入进程级快照, 订阅方 (@StorageProp
   * STORAGE_KEY_COURSE_HUE_VERSION) 随之重渲染。
   *
   * 失败语义: 读表失败 → 空快照 → 全线回落 stableHue。配色是增值数据,
   * 任何异常不得影响课程渲染主流程。
   */
  async refreshCourseHueSnapshot(): Promise<Map<string, number>> {
    try {
      const mode: number = getCourseColorModeWithoutContext();
      if (mode === CourseColorUtil.COURSE_COLOR_MODE_CLASSIC) {
        CourseColorUtil.CourseHueStore.clear();
        return new Map<string, number>();
      }
      const map: Map<string, number> = await this.courseColorDao.getHueMap(GLOBAL_TABLE_KEY);
      CourseColorUtil.CourseHueStore.setHueMap(map);
      return map;
    } catch (e) {
      console.error('ScheduleRepository: refreshCourseHueSnapshot failed', e);
      return new Map<string, number>();
    }
  }

  /** 渲染取色: groupId → hue 全量映射 */
  async getCourseHueMap(tableKey: string = GLOBAL_TABLE_KEY): Promise<Map<string, number>> {
    return this.courseColorDao.getHueMap(tableKey);
  }

  /** 渲染兜底查单值 — 查无返回 null, 调用方按 safeArcHue 实时算 */
  async getCourseHue(groupId: string, tableKey: string = GLOBAL_TABLE_KEY): Promise<number | null> {
    return this.courseColorDao.getHue(tableKey, groupId);
  }

  /** 全表重算落库 — 同 (tableKey, groupId) 覆盖 */
  async upsertCourseColors(rows: CourseColorEntity[]): Promise<void> {
    await this.courseColorDao.upsertAll(rows);
  }

  /** 单课补色 — 幂等 */
  async upsertCourseColor(row: CourseColorEntity): Promise<void> {
    await this.courseColorDao.upsert(row);
  }

  /** 清理某维度的全部配色行 */
  async clearCourseColors(tableKey: string = GLOBAL_TABLE_KEY): Promise<void> {
    await this.courseColorDao.clear(tableKey);
  }

  /**
   * 全表重算 (spec §2.3 时机 1/2/3/6 — 模式切换/主题变化/种子变化/手动重排)。
   * 移植自 Android `util/CourseColorWriteGlue.kt` 的 recalcWithAnchor。
   *
   * 语义钉死:
   *   - anchor=null (CLASSIC 或解析失败) → 零写 — 表不动, 渲染走 stableHue;
   *   - 换 anchor 重排**所有**组 (与 persistNewGroupHues 的「钉死既有组」相反);
   *   - 顺序 = 调用方传入序 (显式排序保确定性);
   *   - 异常吞掉返回已写部分 (配色是增值数据红线)。
   *
   * @param anchor anchor 色相; null = CLASSIC (零写)
   * @param gids 全部非空白 groupId (调用方保证顺序)
   * @return 实际写入的组数
   */
  async recalcCourseColors(anchor: number | null, gids: string[]): Promise<number> {
    if (anchor === null) return 0;
    try {
      const distinct: string[] = [];
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < gids.length; i++) {
        const gid: string = gids[i];
        if (gid.trim().length === 0 || seen.has(gid)) continue;
        seen.add(gid);
        distinct.push(gid);
      }
      const plan: Map<string, number> = CourseColorUtil.planHuesForGroups(anchor, [], distinct);
      if (plan.size === 0) return 0;
      const rows: CourseColorEntity[] = [];
      plan.forEach((hue: number, gid: string): void => {
        rows.push(new CourseColorEntity({ tableKey: GLOBAL_TABLE_KEY, groupId: gid, hue: hue }));
      });
      await this.courseColorDao.upsertAll(rows);
      // 写侧提交后刷新渲染快照 (对齐 Android CourseColorWriteGlue 的 CourseHueStore.invalidate)
      await this.refreshCourseHueSnapshot();
      return rows.length;
    } catch (e) {
      console.error('ScheduleRepository: recalcCourseColors failed', e);
      return 0;
    }
  }

  /**
   * 为新组补持久色相 (spec §2.4「新课只增不改」)。
   * 移植自 Android `util/CourseColorWriteGlue.kt` 的 persistNewGroupHues。
   *
   * 红线:
   *   - anchor=null (CLASSIC 档) 绝不写表 — 升级零变化;
   *   - 钉死性: 既有组 hue 永不被本方法移动, 只给「表中查无」的新组补色;
   *   - 异常吞掉降级为不写 (查无 hue → 渲染回落 stableHue 老路径)。
   *
   * @param anchor anchor 色相; null = CLASSIC (零写)
   * @param entities 本批课程实体 (取其 groupId)
   * @return 本次写入的 gid→hue
   */
  async persistNewGroupHues(anchor: number | null, entities: CourseEntity[]): Promise<Map<string, number>> {
    const written: Map<string, number> = new Map<string, number>();
    if (anchor === null) return written;
    try {
      const persisted: Map<string, number> = await this.courseColorDao.getHueMap(GLOBAL_TABLE_KEY);
      const newGids: string[] = [];
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < entities.length; i++) {
        const gid: string = entities[i].groupId;
        if (gid.trim().length === 0 || persisted.has(gid) || seen.has(gid)) continue;
        seen.add(gid);
        newGids.push(gid);
      }
      if (newGids.length === 0) return written;
      const existing: number[] = [];
      persisted.forEach((hue: number): void => { existing.push(hue); });
      const plan: Map<string, number> = CourseColorUtil.planHuesForGroups(anchor, existing, newGids);
      if (plan.size === 0) return written;
      const rows: CourseColorEntity[] = [];
      plan.forEach((hue: number, gid: string): void => {
        rows.push(new CourseColorEntity({ tableKey: GLOBAL_TABLE_KEY, groupId: gid, hue: hue }));
        written.set(gid, hue);
      });
      await this.courseColorDao.upsertAll(rows);
      // 写侧提交后刷新渲染快照 (对齐 Android CourseColorWriteGlue 的 CourseHueStore.invalidate)
      await this.refreshCourseHueSnapshot();
      return written;
    } catch (e) {
      console.error('ScheduleRepository: persistNewGroupHues failed', e);
      return written;
    }
  }

  /**
   * 插入路径自动补色 — 对齐 Android `CourseColorWriteGlue.persistNewGroupHues`
   * 在 insertCourses / replaceCourses / 导入路线的调用点。
   *
   * anchor 从当前偏好解析 (FOLLOW_THEME → 主题 primary 色相; CUSTOM → 种子色相),
   * CLASSIC 档 → anchor=null → 零写 (升级零变化红线)。
   *
   * 红线: 配色是增值数据 — 任何异常一律吞掉降级为不写, 绝不阻断课程落库主流程。
   */
  private async persistNewGroupHuesForNewRows(entities: CourseEntity[]): Promise<void> {
    try {
      const anchor: number | null = this.resolveAnchorFromPrefs();
      if (anchor === null) return;
      await this.persistNewGroupHues(anchor, entities);
    } catch (e) {
      console.error('ScheduleRepository: persistNewGroupHuesForNewRows failed', e);
    }
  }

  /**
   * 当前 anchor 解析 — 对齐 Android `CourseColorWriteGlue.resolveAnchor(ctx, mode)`。
   *
   * CLASSIC → null (不派生); FOLLOW_THEME → 主题 primary 的色相;
   * CUSTOM → 种子色相 (未初始化回落主题色相)。
   *
   * 主题色板与 App 端渲染同源 (theme/ThemeResolver.resolveThemeScheme) — 保证
   * 写侧 anchor 与读侧渲染的 primary 完全一致。
   */
  private resolveAnchorFromPrefs(): number | null {
    const mode: number = getCourseColorModeWithoutContext();
    if (mode === CourseColorUtil.COURSE_COLOR_MODE_CLASSIC) return null;
    const seed: number = getCourseColorSeedHueWithoutContext();
    const themeKey: string = getThemeKeyWithoutContext();
    const isDark: boolean = isDarkModeWithoutContext();
    const primary: string = resolveThemeScheme(themeKey, isDark, null).primary;
    return CourseColorUtil.resolveAnchorFromTheme(primary, mode, seed);
  }

  // ═══════════════════════════════════════════════════════════════════
  //  Course editor save pipeline — Android saveCourseDraft (kt:752-783)
  // ═══════════════════════════════════════════════════════════════════


  /**
   * 课程编辑器保存管线 — 对齐 Android ScheduleRepository.saveCourseDraft (kt:752-783)。
   *
   * 保存前校验「编辑器打开时的预期快照」与现库一致, 防止静默覆盖并发改动:
   *   - 课表行逐字段等值 (tableEqualsForSave, 绑定作息时节次三项交给下面的作息行比较)
   *   - 课程列表逐位等值 (courseListEquals)
   *   - 绑定作息行等值 (periodEquals — Android 比较水合后表格; 鸿蒙直接
   *     比较 period 行, 并发改作息同样拒存)
   *   - 调休 transfers 与预期一致 (JSON 序列化比较)
   *
   * 快照校验、撤回捕获和所有 DAO 写入都在同一个 RDB 事务内。
   *
   * 与 Android 的已记档差异:
   *   - pruneDefaultTopPrefs 跳过 (ConflictLayout 在组件层, repo 引入成环;
   *     鸿蒙视图装载时已做同等修剪)
   *   - 组合作息 effectiveTimeJson 校验不解析 combo (鸿蒙装载链同口径)
   *   - 签名多 expectedPeriod 一参 (页面装载时单独捕获)
   */
  async saveCourseDraft(drafts: CourseEntity[], editingGroup: string | null,
    expectedCourses: CourseEntity[], expectedTable: TimeTableEntity, timeJson: string,
    expectedTransfers: HolidayTransferEntry[],
    expectedPeriod: PeriodTableEntity | null): Promise<boolean> {
    const saved: boolean = await this.database.runInTransaction<boolean>(async (): Promise<boolean> => {
      const table: TimeTableEntity | null = await this.tableDao.getById(expectedTable.id);
      if (table === null) return false;
      const period: PeriodTableEntity | null = table.periodTableId !== null
        ? await this.periodTableDao.getById(table.periodTableId) : null;
      const liveTransfers: HolidayTransferEntry[] | null = this.getTransfersForTable(table.id);
      if (!tableEqualsForSave(table, expectedTable)
        || !courseListEquals(await this.courseDao.getByTable(table.id), expectedCourses)
        || (liveTransfers !== null
          && JSON.stringify(expectedTransfers) !== JSON.stringify(liveTransfers))
        || (table.periodTableId !== null && (period === null || expectedPeriod === null
          || !periodEquals(period, expectedPeriod)))) return false;
      await this.captureForUndo();
      if (timeJson !== expectedTable.timeJson) {
        // Android kt:763-765: 作息变了写 period 行, 无绑定写 table 行
        if (period !== null) {
          const p: PeriodTableEntity = period;
          if (p.comboScheduleJson.trim() === '') {
            p.timeJson = timeJson;
          } else {
            // 页面的整串是套用当季后的值, 只并入新增或改过的节次行
            mergePeriodRowEdits(p, expectedTable.timeJson, timeJson);
          }
          // Android kt:764 为 Kotlin copy(timeJson=...), updatedAt 保留库中原值, 不盖戳
          await this.periodTableDao.update(p);
        } else {
          const t: TimeTableEntity = table;
          t.timeJson = timeJson;
          await this.tableDao.update(t);
        }
      }
      // Android kt:767-777: 编辑模式走 RowKeyDiffer 增量写, 新建走 assignGroupIds + 组色 hue 落库
      if (editingGroup !== null) {
        const gRows: CourseEntity[] =
          expectedCourses.filter((c: CourseEntity): boolean => c.groupId === editingGroup);
        const d: DiffResult = rowKeyDiff(drafts, gRows);
        for (const id of d.toDelete) {
          await this.courseDao.deleteById(id);
        }
        for (const row of d.toUpdate) {
          await this.courseDao.update(row);
        }
        if (d.toInsert.length > 0) {
          await this.courseDao.insertAll(d.toInsert);
        }
        await this.mergeMatchingCourseRows(table.id, editingGroup);
      } else {
        const rows: CourseEntity[] =
          this.assignGroupIds(drafts, knownNameToGroupId(await this.courseDao.getAll()));
        await this.courseDao.insertAll(rows);
        await this.persistNewGroupHuesForNewRows(rows);
      }
      await this.reclaimUnusedEdgeNodes(table.id);
      return true;
    });
    if (saved) this.onDataChanged();
    return saved;
  }

  /** 单次课程编辑：快照校验、拆行、替换、合并及边缘节次回收共用一次提交。 */
  async saveOccurrence(occurrence: CourseOccurrence, replacement: CourseEntity | null,
    expectedCourses: CourseEntity[], expectedTable: TimeTableEntity,
    expectedTransfers: HolidayTransferEntry[], expectedPeriod: PeriodTableEntity | null): Promise<boolean> {
    const saved: boolean = await this.database.runInTransaction<boolean>(async (): Promise<boolean> => {
      const table: TimeTableEntity | null = await this.tableDao.getById(expectedTable.id);
      if (table === null) return false;
      const period: PeriodTableEntity | null = table.periodTableId !== null
        ? await this.periodTableDao.getById(table.periodTableId) : null;
      const liveTransfers: HolidayTransferEntry[] | null = this.getTransfersForTable(table.id);
      if (!tableEqualsForSave(table, expectedTable)
        || !courseListEquals(await this.courseDao.getByTable(table.id), expectedCourses)
        || (liveTransfers !== null && JSON.stringify(expectedTransfers) !== JSON.stringify(liveTransfers))
        || (table.periodTableId !== null && (period === null || expectedPeriod === null
          || !periodEquals(period, expectedPeriod)))) return false;
      const current: CourseEntity | null = await this.courseDao.getById(occurrence.course.id);
      if (current === null || !courseEquals(current, occurrence.course)) return false;
      const remaining: CourseEntity[] = CourseOccurrences.without(
        occurrence.course, occurrence.sourceDate, table.startDate);
      await this.captureForUndo();
      await this.courseDao.deleteById(occurrence.course.id);
      const rows: CourseEntity[] = remaining.slice();
      if (replacement !== null) {
        const rep: CourseEntity = ScheduleRepository.cloneCourse(replacement);
        rep.id = remaining.length === 0 ? occurrence.course.id : 0;
        rep.tableId = table.id;
        rep.groupId = occurrence.course.groupId;
        rows.push(rep);
      }
      await this.courseDao.insertAllKeepingIds(rows);
      if (replacement !== null) await this.mergeMatchingCourseRows(table.id, occurrence.course.groupId);
      await this.reclaimUnusedEdgeNodes(table.id);
      return true;
    });
    if (saved) this.onDataChanged();
    return saved;
  }

  /**
   * 给列表中的课程分配 groupId（等同 Kotlin assignGroupIds → normalizedImportGroups）：
   *   - 认亲优先: 全库同名课继承旧 groupId, 颜色跨导入/跨表不变
   *   - 其次行自带 gid: 解析端已生成的分组(sleepy-v1 token 分区)原样保留
   *   - 最后按规范化课名分组, 每组生成一个 UUID
   */
  private assignGroupIds(courses: CourseEntity[], roster: Map<string, string> = new Map<string, string>()): CourseEntity[] {
    return normalizedImportGroups(courses, roster, randomUUID);
  }

  // ── 通知 helpers ────────────────────────────────────────────────

  /** 行合并 (Android mergeMatchingCourseRows kt:819-829) — 共享保存事务的撤回快照与变更通知 */
  private async mergeMatchingCourseRows(tableId: number, groupId: string): Promise<void> {
    if (groupId.trim().length === 0) {
      return;
    }
    const original: CourseEntity[] = await this.courseDao.getByGroupId(tableId, groupId);
    const merged: CourseEntity[] = CourseOccurrences.mergeMatchingRows(original);
    const retainedIds: Set<number> = new Set<number>();
    for (const row of merged) {
      retainedIds.add(row.id);
    }
    const removed: number[] = [];
    for (const row of original) {
      if (!retainedIds.has(row.id)) { removed.push(row.id); }
    }
    const updates: CourseEntity[] = [];
    for (const row of merged) {
      const src: CourseEntity | undefined =
        original.find((o: CourseEntity): boolean => o.id === row.id);
      if (src === undefined || !courseEquals(src, row)) { updates.push(row); }
    }
    for (const id of removed) {
      await this.courseDao.deleteById(id);
    }
    for (const row of updates) {
      await this.courseDao.update(row);
    }
  }

  /**
   * issue#23 修: 删课/删组后扫描 timeJson, 回收无人引用的边缘节次节点
   * (Android reclaimUnusedEdgeNodes kt:847-875)。绕过 updateTable 的
   * captureForUndo — 撤回快照在调用方已捕获完整删前状态, 不叠加中间快照。
   */
  private async reclaimUnusedEdgeNodes(tableId: number): Promise<void> {
    const table: TimeTableEntity | null = await this.tableDao.getById(tableId);
    if (table === null) {
      return;
    }
    const period: PeriodTableEntity | null = table.periodTableId !== null
      ? await this.periodTableDao.getById(table.periodTableId)
      : null;
    const timeJson: string = period !== null ? period.timeJson : table.timeJson;
    // 共享槽位可能被其他课表引用 — 全体 owner 表的课都算占用 (kt:851-853)
    const owners: TimeTableEntity[] = period === null
      ? [table]
      : (await this.tableDao.getAll()).filter(
        (t: TimeTableEntity): boolean => t.periodTableId === period.id);
    const remaining: CourseEntity[] = [];
    for (const owner of owners) {
      const rows: CourseEntity[] = await this.courseDao.getByTable(owner.id);
      for (const r of rows) { remaining.push(r); }
    }
    const used: Set<number> = new Set<number>();
    for (const c of remaining) {
      const resolved: [number, number] | null = c.ownTime
        ? timeToNode(c.startTime, c.endTime, timeJson)
        : null;
      const effStart: number = c.ownTime && resolved !== null ? resolved[0] : c.startNode;
      const end: number = Math.max(effStart + c.step - 1, effStart);
      for (let n = effStart; n <= end; n++) {
        used.add(n);
      }
      // 防御: 存储的 startNode 也算「用户意图」, 保留节点防误回收 (kt:863-866)
      const storedEnd: number = c.startNode + c.step - 1;
      for (let n = c.startNode; n <= storedEnd; n++) {
        used.add(n);
      }
    }
    const reclaimed: string = reclaimUnusedEdgeNodes(timeJson, used);
    if (reclaimed !== timeJson) {
      if (period !== null) {
        const p: PeriodTableEntity = period;
        p.timeJson = reclaimed;
        dropOrphanRuleSlots(p);
        // Android kt:872 为 Kotlin copy(timeJson = reclaimed), updatedAt 保留库中原值, 不盖戳
        await this.periodTableDao.update(p);
      } else {
        const t: TimeTableEntity = table;
        t.timeJson = reclaimed;
        await this.tableDao.update(t);
      }
    }
  }

  /** 当前表调休 transfers — 保存校验口径; 取不到 context 时 null (该项校验降级跳过, 记档) */
  private getTransfersForTable(tableId: number): HolidayTransferEntry[] | null {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) {
      return null;
    }
    return getHolidayTransfers(ctx, tableId);
  }

  /**
   * 全库数据变更后的统一收尾 — 对齐 Android `private suspend fun onDataChanged()`。
   *
   * Android 做两件事: 刷 widget + 重排提醒通知(ReminderRescheduler.request())。
   * 鸿蒙端对应: 刷 widget(WidgetUpdater.refreshAll)+ 重排课程提醒
   * (CourseNotificationScheduler.scheduleAll)。
   *
   * 撤回/取消撤回走这条路径 —— 恢复后课表内容变了, 提醒必须按新课表重排,
   * 否则还按撤回前的课程表响铃(Android 同样在 restoreLastSnapshot 里调 onDataChanged)。
   */
  private onDataChanged(): void {
    this.notifyAllTables();
    this.notifyAllCourses();
    this.notifyWidget();
  }

  /** 通知所有已注册的课程观察者 — 撤回是整库改动, 所有表的课都要刷新 */
  private notifyAllCourses(): void {
    const tableIds: Set<number> = new Set<number>();
    for (const tid of ScheduleRepository.coursesCallbacks.keys()) tableIds.add(tid);
    for (const tid of ScheduleRepository.coursesByDayCallbacks.keys()) {
      const parsed: number = parseInt(tid.split('-')[0]);
      if (!isNaN(parsed)) tableIds.add(parsed);
    }
    for (const tid of tableIds) {
      this.notifyCoursesForTable(tid);
    }
  }

  /**
   * 重排课程提醒通知 — 对齐 Android `ReminderRescheduler.request()`。
   *
   * 提醒调度器需要 context, 这里走 AppPrefs 存的 app context 兜底
   * (prefsContextOrNull — 与 theme/ThemeResolver.appContext() 同款);
   * 取不到 context 就跳过 — 提醒重排失败不应影响撤回本身。
   */
  private rescheduleNotifications(): void {
    // 一次保存可能连写多个仓库方法 — 合并成一次重排, 避免并发取消与发布互相穿插
    if (ScheduleRepository.rescheduleTimer !== -1) clearTimeout(ScheduleRepository.rescheduleTimer);
    ScheduleRepository.rescheduleTimer = setTimeout((): void => {
      ScheduleRepository.rescheduleTimer = -1;
      ScheduleRepository.runReschedule();
    }, ScheduleRepository.RESCHEDULE_DELAY_MS);
  }

  /** 真正执行重排; 上一轮还没跑完时只记下「还要再跑一轮」, 保证最后一次按最新数据排。 */
  private static async runReschedule(): Promise<void> {
    if (ScheduleRepository.rescheduleRunning) {
      ScheduleRepository.reschedulePending = true;
      return;
    }
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) return;
    ScheduleRepository.rescheduleRunning = true;
    try {
      do {
        ScheduleRepository.reschedulePending = false;
        await new CourseNotificationScheduler(ctx).scheduleAll();
      } while (ScheduleRepository.reschedulePending);
    } catch (e) {
      console.error(`[ScheduleRepository] rescheduleNotifications failed: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      ScheduleRepository.rescheduleRunning = false;
    }
  }

  private notifyAllTables(): void {
    this.tableDao.getAll().then(tables => {
      // Snapshot observers before callbacks mutate/unsubscribe.
      const callbacks = Array.from(ScheduleRepository.allTablesCallbacks.values());
      for (const cb of callbacks) {
        try { cb(tables); } catch (e) {
          console.error(`[ScheduleRepository] table observer callback failed: ${e}`);
        }
      }
    }).catch((error: Error): void => {
      console.error(`[ScheduleRepository] notifyAllTables failed: ${error.message}`);
    });
  }

  private notifyTable(id: number): void {
    const innerMap = ScheduleRepository.tableCallbacks.get(id);
    if (!innerMap || innerMap.size === 0) return;
    this.tableDao.getById(id).then(table => {
      for (const cb of innerMap.values()) {
        cb(table);
      }
    }).catch((error: Error): void => {
      console.error(`[ScheduleRepository] notifyTable failed: ${error.message}`);
    });
  }

  /** 课程写入连带改了课表行 (节次回收、周数延长) 时, 课表与课程观察者都要刷新。 */
  private notifyCourseTableChanged(tableId: number): void {
    this.notifyAllTables();
    this.notifyTable(tableId);
    this.notifyCoursesForTable(tableId);
  }

  private notifyCoursesForTable(tableId: number): void {
    // 通知通用 courses 观察者 — 只通知注册了该 tableId 的回调
    const innerMap = ScheduleRepository.coursesCallbacks.get(tableId);
    if (innerMap && innerMap.size > 0) {
      this.courseDao.getByTable(tableId).then(courses => {
        for (const cb of innerMap.values()) {
          cb(courses);
        }
      }).catch((error: Error): void => {
        console.error(`[ScheduleRepository] notifyCoursesForTable failed: ${error.message}`);
      });
    }
    // 通知按天观察者 — 仅在回调已注册的 day 上重查
    for (let day = 1; day <= 7; day++) {
      const dayKey = `${tableId}-${day}`;
      const dayCb = ScheduleRepository.coursesByDayCallbacks.get(dayKey);
      if (!dayCb) continue;
      this.courseDao.getByTableAndDayOnce(tableId, day).then(dayCourses => {
        dayCb(dayCourses);
      }).catch((error: Error): void => {
        console.error(`[ScheduleRepository] notifyCoursesByDay failed: ${error.message}`);
      });
    }
  }

  /**
   * Widget 更新通知
   * 等同 Kotlin WidgetUpdater.notifyDataChanged(SleepyApp.get())
   * ArkTS 中 Form Kit 通过 onUpdateForm 自动更新，此处为钩子
   *
   * Android 的 onDataChanged 在每个写方法后都会同时重排提醒; 这里同样一起触发,
   * 否则改课、删课、导入后当天已排的提醒仍按旧课表响。
   */
  private notifyWidget(): void {
    this.rescheduleNotifications();
    this.refreshWidgets();
    if (ScheduleRepository.dataChangedHook !== null) {
      ScheduleRepository.dataChangedHook();
    }
  }

  private refreshWidgets(): void {
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error(`[ScheduleRepository] notifyWidget failed: ${e.message}`);
    });
  }
}

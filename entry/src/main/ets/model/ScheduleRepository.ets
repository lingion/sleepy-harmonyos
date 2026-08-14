/**
 * ScheduleRepository — 1:1 翻译自 Kotlin ScheduleRepository.kt (130 lines)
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
import { CourseEntity, TimeTableEntity } from './ScheduleData';
import { WidgetUpdater } from '../widgets/WidgetUpdater';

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
  private courseDao: CourseDao;
  private tableDao: TimeTableDao;

  // 观察者注册表必须跨页面/跨 Repository 实例共享：
  // 添加课程页、导入页和课表页通常各自创建 Repository；如果使用实例字段，
  // 一个页面写入数据后，另一个页面永远收不到刷新通知。
  private static allTablesCallbacks: Map<string, (tables: TimeTableEntity[]) => void> = new Map();
  private static tableCallbacks: Map<number, Map<string, (table: TimeTableEntity | null) => void>> = new Map();
  private static coursesCallbacks: Map<number, Map<string, (courses: CourseEntity[]) => void>> = new Map();
  private static coursesByDayCallbacks: Map<string, (courses: CourseEntity[]) => void> = new Map();
  private static tablesRevision: number = 0;
  private static coursesRevision: Map<number, number> = new Map();
  // Previewer 的 relationalStore 只是 mock：insert 常返回 0，随后 query 永远为空。
  // 保留一个轻量内存镜像，让 Previewer 也能验证完整 UI 闭环；真机仍以 RDB 为主。
  private static previewTables: TimeTableEntity[] = [];
  private static previewCourses: CourseEntity[] = [];
  private static previewNextTableId: number = 1;
  private static previewNextCourseId: number = 1;

  constructor(db: SleepyDatabase) {
    this.courseDao = db.courseDao!;
    this.tableDao = db.timeTableDao!;
  }

  // ═══════════════════════════════════════════════════════════════════
  // TimeTable
  // ═══════════════════════════════════════════════════════════════════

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

  /** 等同 Kotlin: suspend fun getDefaultTable(): TimeTableEntity? */
  async getDefaultTable(): Promise<TimeTableEntity | null> { return this.tableDao.getDefault(); }

  /**
   * 等同 Kotlin: suspend fun insertTable(table: TimeTableEntity): Long
   * 若 isDefault=true 或这是第一个课表，自动设为默认
   */
  async insertTable(table: TimeTableEntity): Promise<number> {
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
      console.error(`[ScheduleRepository] insertTable post-ops failed: ${e instanceof Error ? e.message : String(e)}`);
      throw new Error(`课表创建后设置失败 (id=${id}): ${e instanceof Error ? e.message : String(e)}`);
    }
    return id;
  }

  /** 等同 Kotlin: suspend fun updateTable(table: TimeTableEntity) */
  async updateTable(table: TimeTableEntity): Promise<void> {
    await this.tableDao.update(table);
    this.notifyAllTables();
    this.notifyTable(table.id);
    this.notifyWidget();
  }

  /** 等同 Kotlin: suspend fun deleteTable(id: Long) */
  async deleteTable(id: number): Promise<void> {
    await this.tableDao.deleteById(id);
    this.notifyAllTables();
    this.notifyTable(id);
    this.notifyWidget();
  }

  /** 等同 Kotlin: suspend fun setDefault(id: Long) */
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
   * 等同 Kotlin: suspend fun insertCourse(course: CourseEntity): Long
   * 插入后通知 Widget 更新
   */
  async insertCourse(course: CourseEntity): Promise<number> {
    const id = await this.courseDao.insert(course);
    this.notifyWidget();
    this.notifyCoursesForTable(course.tableId);
    return id;
  }

  /**
   * 等同 Kotlin: suspend fun insertCourses(courses: List<CourseEntity>): List<Long>
   * 自动给每门课分配 groupId：同名+同tableId 的课程共享一个 groupId
   */
  async insertCourses(courses: CourseEntity[]): Promise<number[]> {
    const withGroupIds = this.assignGroupIds(courses);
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
    this.notifyWidget();
    const tableIds = new Set(courses.map(c => c.tableId));
    for (const tid of tableIds) {
      this.notifyCoursesForTable(tid);
    }
    return finalIds;
  }

  /** 等同 Kotlin: suspend fun updateCourse(course: CourseEntity) */
  async updateCourse(course: CourseEntity): Promise<void> {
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
      await this.courseDao.deleteByGroupId(tableId, groupId);
      await this.courseDao.insertAll(newCourses);
      this.notifyWidget();
      this.notifyCoursesForTable(tableId);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      console.error(`[ScheduleRepository] updateCourseGroup failed: ${msg}`);
      // 重新抛出，让调用方 ViewModel 的 try/catch 捕获并展示错误
      throw new Error(`更新课程组失败: ${msg}`);
    }
  }

  /** 等同 Kotlin: suspend fun deleteCourse(id: Long) */
  async deleteCourse(id: number): Promise<void> {
    const course = await this.courseDao.getById(id);
    await this.courseDao.deleteById(id);
    this.notifyWidget();
    if (course) this.notifyCoursesForTable(course.tableId);
  }

  /** 等同 Kotlin: suspend fun deleteCourseGroup(tableId: Long, groupId: String) */
  async deleteCourseGroup(tableId: number, groupId: string): Promise<void> {
    await this.courseDao.deleteByGroupId(tableId, groupId);
    this.notifyWidget();
    this.notifyCoursesForTable(tableId);
  }

  /** 等同 Kotlin: suspend fun countCourses(tableId: Long): Int */
  async countCourses(tableId: number): Promise<number> { return this.courseDao.countByTable(tableId); }

  /** 等同 Kotlin: suspend fun totalCourseCount(): Int */
  async totalCourseCount(): Promise<number> { return this.courseDao.totalCount(); }

  /**
   * 等同 Kotlin: suspend fun replaceCourses(tableId: Long, courses: List<CourseEntity>)
   * 覆盖式导入（先删后插）
   */
  async replaceCourses(tableId: number, courses: CourseEntity[]): Promise<void> {
    const withGroupIds = this.assignGroupIds(courses);
    await this.courseDao.replaceAll(tableId, withGroupIds);
    this.notifyWidget();
    this.notifyCoursesForTable(tableId);
  }

  // ═══════════════════════════════════════════════════════════════════
  // Private helpers
  // ═══════════════════════════════════════════════════════════════════

  /**
   * 给列表中的课程分配 groupId（等同 Kotlin assignGroupIds）：
   *   - groupId 为空的按 courseName 分组，每组生成一个 UUID
   *   - groupId 非空的保持不变（手动编辑时已有 groupId）
   */
  private assignGroupIds(courses: CourseEntity[]): CourseEntity[] {
    const nameToGroupId = new Map<string, string>();
    return courses.map(c => {
      if (c.groupId !== '') return c;
      let gid = nameToGroupId.get(c.courseName);
      if (!gid) {
        gid = randomUUID();
        nameToGroupId.set(c.courseName, gid);
      }
      return new CourseEntity({
        id: c.id, groupId: gid, tableId: c.tableId, courseName: c.courseName,
        teacher: c.teacher, room: c.room, note: c.note, day: c.day,
        startNode: c.startNode, step: c.step, startWeek: c.startWeek,
        endWeek: c.endWeek, type: c.type, color: c.color, ownTime: c.ownTime,
        startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level
      });
    });
  }

  // ── 通知 helpers ────────────────────────────────────────────────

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
   */
  private notifyWidget(): void {
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error(`[ScheduleRepository] notifyWidget failed: ${e.message}`);
    });
  }
}
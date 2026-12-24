/**
 * CourseReminderWindow — 课前提醒的 7 天前瞻窗口计算
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/widget/notification/CourseNotificationScheduler.kt
 *     - companion object { BEFORE_CLASS_WINDOW_DAYS = 7 }
 *     - collectTableSlots(): 枚举 today + 6 天, 逐天取课, 算 notifyEpoch = classStart - minutes
 *     - DateUtils.currentWeek / DateUtils.semesterStatus: 周次口径与学期范围判定
 *
 * 语义对齐要点:
 *   - 窗口长度固定 7 个日历天(含今天), 与 Android 一致
 *   - 学期范围外的天整段跳过(Android 用 semesterStatus != IN_RANGE 防呆)
 *   - 周次按"学期开始日归一到所在周周一"计算(Android DateUtils.mondayOf 口径)
 *   - 已过触发点(notifyEpoch <= now)的槽位不排
 *   - 每个"课程在某一天的这次课"是一个独立槽位(Android 用 requestCode = 2000 + courseId
 *     保留最早一次; 鸿蒙侧提前把窗口内每次课都排出来, 故槽位按"课次"而非"课程"划分,
 *     课程 id 与日期一起参与通知 id 计算, 见 CourseNotificationScheduler.beforeClassNotificationId)
 *
 * 本文件是纯计算模块(不碰数据库/通知 API), 便于单独验证。
 */

import { CourseEntity, TimeTableEntity, NodeTime, parseNodes } from '../model/ScheduleData';
import { parseDate } from './WidgetData';

/** 课前提醒预排窗口天数 — 对齐 Android BEFORE_CLASS_WINDOW_DAYS = 7 */
export const REMINDER_WINDOW_DAYS: number = 7;

const MS_PER_DAY: number = 24 * 60 * 60 * 1000;

/** 一节课在窗口内的一次具体课次 */
export class ReminderSlot {
  /** 所属课表 id */
  tableId: number = 0;
  /** 课程 id */
  courseId: number = 0;
  courseName: string = '';
  room: string = '';
  teacher: string = '';
  /** 上课开始 "HH:mm" */
  startTime: string = '';
  /** 下课结束 "HH:mm"(取不到时为空串) */
  endTime: string = '';
  /** 开始节次 */
  startNode: number = 0;
  /** 连上节数 */
  step: number = 1;
  /** 上课时刻(毫秒) */
  classEpochMs: number = 0;
  /** 下课时刻(毫秒), 0 = 未知 */
  classEndEpochMs: number = 0;
  /** 提醒触发时刻 = 上课时刻 - minutes */
  notifyEpochMs: number = 0;
  /** 课程日期 "yyyy-MM-dd" */
  dateKey: string = '';
  /** 该日期对应的学期周次 */
  weekNumber: number = 0;

  /** 稳定键: 同一次课次在多次重排之间必须算出同一个值 */
  get slotKey(): string {
    return `${this.courseId}@${this.dateKey}`;
  }
}

export class CourseReminderWindow {
  /** 窗口内的 7 天(从今天 00:00 起, 逐日递增) */
  static windowDates(today: Date): Date[] {
    const dates: Date[] = [];
    const base = new Date(today.getFullYear(), today.getMonth(), today.getDate());
    for (let i = 0; i < REMINDER_WINDOW_DAYS; i++) {
      const d = new Date(base.getTime());
      d.setDate(base.getDate() + i);
      dates.push(d);
    }
    return dates;
  }

  /** 归一到所在周的周一 — 对齐 Android DateUtils.mondayOf */
  static mondayOf(date: Date): Date {
    const d = new Date(date.getFullYear(), date.getMonth(), date.getDate());
    const dow = d.getDay() === 0 ? 7 : d.getDay();
    d.setDate(d.getDate() - (dow - 1));
    return d;
  }

  /** 1=周一 ... 7=周日 */
  static dayOfWeek(date: Date): number {
    const g = date.getDay();
    return g === 0 ? 7 : g;
  }

  /** "yyyy-MM-dd" */
  static formatDate(date: Date): string {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  /** 学期周次(1-based) — 对齐 Android DateUtils.currentWeek(周一归一口径) */
  static currentWeek(startDate: string, date: Date): number {
    const start = CourseReminderWindow.mondayOf(parseDate(startDate));
    const target = new Date(date.getFullYear(), date.getMonth(), date.getDate());
    const days = Math.floor((target.getTime() - start.getTime()) / MS_PER_DAY);
    return Math.max(1, Math.floor(days / 7) + 1);
  }

  /** 学期范围内 — 对齐 Android DateUtils.semesterStatus == IN_RANGE */
  static isInSemester(startDate: string, maxWeek: number, date: Date): boolean {
    const start = CourseReminderWindow.mondayOf(parseDate(startDate));
    const target = new Date(date.getFullYear(), date.getMonth(), date.getDate());
    if (target.getTime() < start.getTime()) return false;
    const days = Math.floor((target.getTime() - start.getTime()) / MS_PER_DAY);
    return Math.floor(days / 7) + 1 <= maxWeek;
  }

  /**
   * 计算窗口内所有需要提醒的课次。
   *
   * @param table 当前课表
   * @param coursesByDow 按星期几(1=周一)缓存的课程列表
   * @param minutes 课前提前分钟数
   * @param nowMs 当前时间戳(毫秒)
   * @param allowDate 该日期是否允许提醒(节假日策略闸门; null = 不限制)
   * @param nodesForDate 每天解析作息节点(组合作息按日期水合, 对齐 Android
   *   hydratedWith(periodTable, date)); null = 用 table.timeJson 解析一次。
   * @param coursesForDate 该日的取课函数(调休映射 + fixedDate 口径, 对齐 Android
   *   BeforeClassEnv.coursesOn); 传入时优先于 coursesByDow + 自然星期几路径。
   * @param adjustNotifyMs 触发时刻改写(上课勿扰推迟); 返回负数 = 该课次不排。
   *   必须在「已过触发点」过滤之前生效, 否则原始时刻之后的重排会丢掉推迟中的提醒。
   */
  static buildSlots(
    table: TimeTableEntity,
    coursesByDow: Map<number, CourseEntity[]>,
    minutes: number,
    nowMs: number,
    allowDate: ((date: Date) => boolean) | null,
    nodesForDate: ((date: Date) => NodeTime[]) | null = null,
    coursesForDate: ((date: Date) => CourseEntity[]) | null = null,
    today: Date | null = null,
    adjustNotifyMs: ((notifyMs: number, classStartMs: number) => number) | null = null
  ): ReminderSlot[] {
    const result: ReminderSlot[] = [];
    const fallbackNodes: NodeTime[] = parseNodes(table.timeJson);
    // 窗口锚 = 调用方时钟 (nowMs 同源); today 仅供测试注入, 生产路径不传。
    // 此前混用 new Date() 与 nowMs 两个时钟, 跨日测试必漂移。
    const dates: Date[] = CourseReminderWindow.windowDates(today !== null ? today : new Date(nowMs));

    for (let i = 0; i < dates.length; i++) {
      const date = dates[i];
      if (allowDate !== null && !allowDate(date)) continue;

      const nodes: NodeTime[] = nodesForDate !== null ? nodesForDate(date) : fallbackNodes;
      let list: CourseEntity[];
      if (coursesForDate !== null) {
        // 调休映射口径 — Android coursesOn(table, date) = HolidayTransferOps.coursesForDate
        // (补班日取源日课、放假日无课、fixedDate 单次课独立成行; 学期判定按映射源日在
        // coursesForDate 内部做, 故此处不再对目标日整段套 isInSemester)。
        list = coursesForDate(date);
      } else {
        if (!CourseReminderWindow.isInSemester(table.startDate, table.maxWeek, date)) continue;
        const week: number = CourseReminderWindow.currentWeek(table.startDate, date);
        const dow: number = CourseReminderWindow.dayOfWeek(date);
        const natural: CourseEntity[] = coursesByDow.has(dow)
          ? (coursesByDow.get(dow) as CourseEntity[]) : [];
        list = natural.filter((c: CourseEntity): boolean => c.inWeek(week));
      }

      for (const course of list) {
        const slot = CourseReminderWindow.buildSlot(table, course, date, nodes, minutes);
        if (slot === null) continue;
        if (adjustNotifyMs !== null) {
          const fireMs: number = adjustNotifyMs(slot.notifyEpochMs, slot.classEpochMs);
          if (fireMs < 0) continue;
          slot.notifyEpochMs = fireMs;
        }
        if (slot.notifyEpochMs <= nowMs) continue;
        result.push(slot);
      }
    }

    result.sort((a: ReminderSlot, b: ReminderSlot): number => a.notifyEpochMs - b.notifyEpochMs);
    return result;
  }

  /** 单个课次 → 槽位; 时间非法或缺节次表 → null(跳过) */
  private static buildSlot(
    table: TimeTableEntity,
    course: CourseEntity,
    date: Date,
    nodes: NodeTime[],
    minutes: number
  ): ReminderSlot | null {
    const startStr: string = CourseReminderWindow.resolveStartTime(course, nodes);
    if (startStr === '') return null;
    const startParts: string[] = startStr.split(':');
    const sh: number = Number(startParts[0]);
    const sm: number = Number(startParts[1]);
    if (isNaN(sh) || isNaN(sm) || sh < 0 || sh > 23 || sm < 0 || sm > 59) return null;

    const classStart: number = new Date(
      date.getFullYear(), date.getMonth(), date.getDate(), sh, sm, 0, 0
    ).getTime();

    const slot = new ReminderSlot();
    slot.tableId = table.id;
    slot.courseId = course.id;
    slot.courseName = course.courseName;
    slot.room = course.room;
    slot.teacher = course.teacher;
    slot.startTime = startStr;
    slot.endTime = CourseReminderWindow.resolveEndTime(course, nodes);
    slot.startNode = course.startNode;
    slot.step = course.step;
    slot.classEpochMs = classStart;
    slot.notifyEpochMs = classStart - minutes * 60 * 1000;
    slot.dateKey = CourseReminderWindow.formatDate(date);
    slot.weekNumber = CourseReminderWindow.currentWeek(table.startDate, date);

    if (slot.endTime !== '') {
      const endParts: string[] = slot.endTime.split(':');
      const eh: number = Number(endParts[0]);
      const em: number = Number(endParts[1]);
      if (!isNaN(eh) && !isNaN(em) && eh >= 0 && eh <= 23 && em >= 0 && em <= 59) {
        slot.classEndEpochMs = new Date(
          date.getFullYear(), date.getMonth(), date.getDate(), eh, em, 0, 0
        ).getTime();
      }
    }
    return slot;
  }

  /** 开始时间: ownTime 优先, 否则按开始节次查作息表 */
  private static resolveStartTime(course: CourseEntity, nodes: NodeTime[]): string {
    if (course.ownTime && course.startTime.trim() !== '') return course.startTime.trim();
    const node: NodeTime | undefined = nodes.find((n: NodeTime) => n.node === course.startNode);
    return node ? node.start : '';
  }

  /** 结束时间: ownTime 优先, 否则按 (开始节次 + 连上节数 - 1) 查作息表 */
  private static resolveEndTime(course: CourseEntity, nodes: NodeTime[]): string {
    if (course.ownTime && course.endTime.trim() !== '') return course.endTime.trim();
    const endNode: number = course.startNode + course.step - 1;
    const node: NodeTime | undefined = nodes.find((n: NodeTime) => n.node === endNode);
    return node ? node.end : '';
  }
}

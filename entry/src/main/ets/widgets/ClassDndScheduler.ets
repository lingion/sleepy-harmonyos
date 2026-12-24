/**
 * ClassDndScheduler — 上课勿扰
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/widget/notification/ClassDndScheduler.kt
 *     - buildIntervals(): 未来 7 天课程区间, 节假日策略闸门 + 调休映射取课
 *     - isCurrentlyInClass(): now ∈ [start, end)
 *     - nextBoundaries(): 最近的下一次开始 / 下一次结束
 *     - courseInterval(): 单门课 → (start, end), 时间非法 → 跳过
 *     - applyDnd(): 进入勿扰前快照用户 filter, 离开时恢复
 *
 * 平台差异(必读):
 *   HarmonyOS 没有面向普通三方应用的系统级勿扰开关。查证 SDK 6.0.1.112:
 *     - /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.notificationManager.d.ts
 *       没有 setInterruptionFilter / setDoNotDisturb 之类的 API
 *     - grep 全 SDK 的 "DoNotDisturb|setDoNotDisturb|interruption" 无命中
 *     - reminderAgentManager 的 ReminderRequest 也没有 silent / dnd 字段
 *   唯一能表达"勿扰"的通道是通知槽的 bypassDnd / notificationLevel:
 *     /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/notification/notificationSlot.d.ts
 *     - bypassDnd?: boolean  ("Whether to bypass DND mode in the system")
 *     - notificationLevel?: notificationManager.SlotLevel  (LEVEL_MIN..LEVEL_DEFAULT)
 *   但那只能影响"别人的通知"，管不了自己这条 reminder 自己的响铃。
 *
 *   因此本文件实现等效行为:
 *     1) 计算未来 7 天的课程区间(与 Android 完全同口径);
 *     2) 若开关打开, 触发时刻落在某个上课区间内的提醒推迟到下课时刻(等效"上课时段静音");
 *        下课已晚于本节课开始(撞课)时才不排;
 *     3) 对外提供 inClass / nextBoundaries 供上层做状态判断。
 *   与 Android 的差别: Android 是"响铃被静音, 通知当时就出现在通知栏";
 *   鸿蒙这里是"下课时才弹出该条提醒"。这是平台能力差异导致的结果。
 */

import { CourseEntity, TimeTableEntity, NodeTime, parseNodes } from '../model/ScheduleData';
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { KEY_CLASS_DND_ENABLED, getHolidayTransfers } from '../utils/AppPrefs';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { CourseReminderWindow, REMINDER_WINDOW_DAYS } from './CourseReminderWindow';
import { PrefsMirror } from '../utils/PrefsMirror';

const PREF_FILE: string = 'sleepy_prefs';

/** 一节课的时间区间 */
export class ClassInterval {
  startMs: number = 0;
  endMs: number = 0;
  courseId: number = 0;
  courseName: string = '';
  dateKey: string = '';
}

/** 下一次课程边界; null = 窗口内无未来边界 */
export class ClassDndBoundaries {
  nextStartMs: number = -1;
  nextEndMs: number = -1;
}

export class ClassDndScheduler {
  /**
   * 构建未来 7 天的课程区间。
   *
   * issue#44: 窗口取课走 HolidayTransferOps.coursesForDate 映射口径
   * (对齐 Android ClassDndScheduler.kt:182 经 repo.getCoursesForDate):
   * 补班日为调课挪来的课排勿扰, 放假日不排。
   *
   * @param context 页面/调度方 context (拉取该表调休映射用)
   * @param table 当前课表
   * @param courses 该课表全部课程行
   * @param allowDate 节假日闸门(与提醒调度同一口径); null = 不限制
   * @param nodesForDate 每天解析作息节点(组合作息按日期水合, 对齐 Android
   *   buildIntervals 的 hydratedWith(periodTable, date)); null = 用 table.timeJson 解析一次。
   */
  static buildIntervals(
    context: Context,
    table: TimeTableEntity,
    courses: CourseEntity[],
    allowDate: ((date: Date) => boolean) | null,
    nodesForDate: ((date: Date) => NodeTime[]) | null = null
  ): ClassInterval[] {
    const result: ClassInterval[] = [];
    const fallbackNodes: NodeTime[] = parseNodes(table.timeJson);
    const dates: Date[] = CourseReminderWindow.windowDates(new Date());
    // 按表拉取调休映射 (getHolidayTransfers 内部按 tableId 缓存)
    const transfers: HolidayTransferEntry[] = getHolidayTransfers(context, table.id);

    for (let i = 0; i < dates.length; i++) {
      const date: Date = dates[i];
      if (allowDate !== null && !allowDate(date)) continue;

      const dateKey: string = CourseReminderWindow.formatDate(date);
      const list: CourseEntity[] = HolidayTransferOps.coursesForDate(
        dateKey, table.startDate, table.maxWeek, courses, transfers);

      const nodes: NodeTime[] = nodesForDate !== null ? nodesForDate(date) : fallbackNodes;
      for (const course of list) {
        const interval: ClassInterval | null = ClassDndScheduler.courseInterval(course, date, nodes);
        if (interval !== null) result.push(interval);
      }
    }

    result.sort((a: ClassInterval, b: ClassInterval): number => a.startMs - b.startMs);
    return result;
  }

  /** 单门课 → 区间; 时间不可解析 / 非法 / 结束不晚于开始 → null(跳过) */
  static courseInterval(course: CourseEntity, date: Date, nodes: NodeTime[]): ClassInterval | null {
    let startStr: string = '';
    if (course.ownTime && course.startTime.trim() !== '') {
      startStr = course.startTime.trim();
    } else {
      const node: NodeTime | undefined = nodes.find((n: NodeTime) => n.node === course.startNode);
      if (node) startStr = node.start;
    }
    if (startStr === '') return null;

    let endStr: string = '';
    if (course.ownTime && course.endTime.trim() !== '') {
      endStr = course.endTime.trim();
    } else {
      const endNode: number = course.startNode + course.step - 1;
      const node: NodeTime | undefined = nodes.find((n: NodeTime) => n.node === endNode);
      if (node) endStr = node.end;
    }
    if (endStr === '') return null;

    const sp: string[] = startStr.split(':');
    const ep: string[] = endStr.split(':');
    const sh: number = Number(sp[0]);
    const sm: number = Number(sp[1]);
    const eh: number = Number(ep[0]);
    const em: number = Number(ep[1]);
    if (isNaN(sh) || isNaN(sm) || isNaN(eh) || isNaN(em)) return null;
    if (sh < 0 || sh > 23 || sm < 0 || sm > 59 || eh < 0 || eh > 23 || em < 0 || em > 59) return null;

    const start: number = new Date(
      date.getFullYear(), date.getMonth(), date.getDate(), sh, sm, 0, 0).getTime();
    const end: number = new Date(
      date.getFullYear(), date.getMonth(), date.getDate(), eh, em, 0, 0).getTime();
    if (end <= start) return null; // 跨天课罕见, 保守跳过(与 Android 一致)

    const interval = new ClassInterval();
    interval.startMs = start;
    interval.endMs = end;
    interval.courseId = course.id;
    interval.courseName = course.courseName;
    interval.dateKey = CourseReminderWindow.formatDate(date);
    return interval;
  }

  /** 当前时刻是否在某节课区间内 [start, end) */
  static isCurrentlyInClass(intervals: ClassInterval[], nowMs: number): boolean {
    for (const i of intervals) {
      if (nowMs >= i.startMs && nowMs < i.endMs) return true;
    }
    return false;
  }

  /** 未来边界: 只取仍在未来的最早开始 / 最早结束 */
  static nextBoundaries(intervals: ClassInterval[], nowMs: number): ClassDndBoundaries {
    const b = new ClassDndBoundaries();
    for (const i of intervals) {
      if (i.startMs > nowMs && (b.nextStartMs < 0 || i.startMs < b.nextStartMs)) b.nextStartMs = i.startMs;
      if (i.endMs > nowMs && (b.nextEndMs < 0 || i.endMs < b.nextEndMs)) b.nextEndMs = i.endMs;
    }
    return b;
  }

  /**
   * 上课勿扰生效时的实际触发时刻。
   *
   * 落在更早开始的课的区间 [start, end) 内 → 推迟到下课时刻(课连着上时继续顺延);
   * 本节课自己的区间不参与(课间为 0 时下课时刻就是上课时刻, 仍要提醒)。
   *
   * @returns 触发时刻(毫秒); -1 = 下课已晚于本节课开始, 这条不排
   */
  static deferredNotifyMs(intervals: ClassInterval[], notifyMs: number, classStartMs: number): number {
    let fireMs: number = notifyMs;
    let moved: boolean = true;
    while (moved) {
      moved = false;
      for (const i of intervals) {
        if (i.startMs < classStartMs && fireMs >= i.startMs && fireMs < i.endMs) {
          fireMs = i.endMs;
          moved = true;
        }
      }
    }
    return fireMs > classStartMs ? -1 : fireMs;
  }

  /** 上课勿扰开关是否打开(AppPrefs.KEY_CLASS_DND_ENABLED, 默认 false) */
  static isEnabled(context: Context): boolean {
    try {
      const prefs: preferences.Preferences | undefined =
        preferences.getPreferencesSync(context, { name: PREF_FILE });
      if (!prefs) return false;
      const value: preferences.ValueType = PrefsMirror.resolve<boolean>(PREF_FILE, KEY_CLASS_DND_ENABLED,
        prefs.getSync(KEY_CLASS_DND_ENABLED, false) as boolean, false);
      if (value === null || value === undefined) return false;
      return value as boolean;
    } catch (e) {
      console.error('ClassDndScheduler: isEnabled failed', e);
      return false;
    }
  }

  static setEnabled(context: Context, enabled: boolean): void {
    PrefsMirror.set(PREF_FILE, KEY_CLASS_DND_ENABLED, enabled);
    const prefs: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: PREF_FILE });
    if (!prefs) return;
    prefs.putSync(KEY_CLASS_DND_ENABLED, enabled);
    prefs.flush();
  }

  /** 窗口天数(与提醒窗口一致) */
  static get windowDays(): number {
    return REMINDER_WINDOW_DAYS;
  }
}

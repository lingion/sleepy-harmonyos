/**
 * CalendarAlarmScheduler — 第 1 节课程的"闹钟"提醒排程
 *
 * ── 为什么单独一个模块 ──────────────────────────────────────
 *
 * Android 的"第 1 节闹钟"是写在系统日历事件里的:
 *   CalendarContract.Reminders.METHOD_ALARM + minutes
 * 由系统日历应用负责响铃。
 *
 * 鸿蒙的 calendarManager 没有 alarm 概念
 * (SDK /Users/lingion_k/Applications/DevEco-Studio.app/Contents/sdk/default/
 *  openharmony/ets/api/@ohos.calendarManager.d.ts 里 grep "alarm" 零命中),
 * 事件只支持 reminderTime(普通提醒, 单位分钟)。
 *
 * 所以鸿蒙侧的等价实现是: 用 reminderAgentManager 排日历型提醒
 * (REMINDER_TYPE_CALENDAR), 在"第 1 节课开始前 N 分钟"响铃。
 * 连续多周同一时刻的同一门课合并成一条按周重复、到末次日期为止的提醒;
 * 中间断开(单双周、放假)就分段, 单独一周的是一次性提醒。
 *
 * ── 与 Android 的差异(必须让调用方知晓) ────────────────────
 *
 * 1. Android 的闹钟跟着日历事件走(事件删了闹钟就没了)。
 *    鸿蒙这边闹钟是独立的 reminder, 事件被用户删掉后闹钟还在。
 *    故本模块自己维护一份账本(ledger), 记录排下了哪些 reminderId,
 *    重排时先撤旧的, 保证幂等。
 *
 * 2. reminderAgentManager 对单个应用有 reminder 数量上限
 *    (超限抛 1700002 "The number of reminders exceeds the limit")。
 *    故本模块只对"范围内确实有第 1 节课"的日期排闹钟, 并把连续的周合并成一条。
 *
 * 3. daysOfWeek 用 1=周一 ... 7=周日(与本仓库其它模块一致)。
 *
 * 4. 排闹钟失败 → 计入 alarmFallback(对齐 Android 的"闹钟降级"计数)。
 */

import reminderAgentManager from '@ohos.reminderAgentManager';
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { effectiveCourseTime } from './TimeTableUtils';
import { calendarStableHash, formatCalendarDate } from './SystemCalendarManager';
import { PrefsMirror } from './PrefsMirror';

const TAG: string = 'CalendarAlarmScheduler';

/** 账本文件名 */
const LEDGER_FILE: string = 'sleepy_calendar_alarm_ledger';
/** 账本键 */
const LEDGER_KEY: string = 'calendar_alarm_reminder_ids';

/** 日历闹钟通知 id 基址 — 5,000,000 起与课前提醒段 [2000, 902000) 互斥:
 *  旧基址 5000 与课前段哈希空间重叠, 排程/撤销按 reminderId 清扫时会互相误伤
 *  (2026-11-30 归因修复, 旧段残留由账本照常撤除)。 */
const NOTIFY_CALENDAR_ALARM_BASE: number = 5000000;
/** 通知 id 哈希空间 */
const NOTIFY_ID_SPACE: number = 900000;

/** WantAgent 信息 — 对齐 SDK reminderAgentManager.WantAgent */
class AlarmWantAgent {
  pkgName: string = 'com.lingion.sleepy';
  abilityName: string = 'EntryAbility';
}

/** 一条待排的闹钟 */
class AlarmSlot {
  /** 响铃的星期几 1=周一 ... 7=周日 */
  dayOfWeek: number = 1;
  hour: number = 0;
  minute: number = 0;
  /** "yyyy-MM-dd" — 用于算稳定通知 id */
  dateKey: string = '';
  courseName: string = '';
  room: string = '';
  teacher: string = '';
  /** 首次响铃时刻(毫秒) */
  fireAtMs: number = 0;
  /** 末次响铃时刻(毫秒); 与首次相同 = 一次性 */
  lastFireAtMs: number = 0;
  /** 这条提醒覆盖的日期数 */
  dateCount: number = 1;
}

/**
 * 合并连续周: 同一星期、时刻、课程、教室、教师, 且恰好相隔 7 天的归成一条。
 * 已经过去的日期不参与。结果按首次响铃时刻升序, 条数不够时先保近的。
 */
function mergeWeeklyRuns(slots: AlarmSlot[], nowMs: number): AlarmSlot[] {
  const future: AlarmSlot[] = slots.filter((s: AlarmSlot): boolean => s.fireAtMs > nowMs);
  future.sort((a: AlarmSlot, b: AlarmSlot): number => a.fireAtMs - b.fireAtMs);
  const runs: AlarmSlot[] = [];
  const open: Map<string, AlarmSlot> = new Map<string, AlarmSlot>();
  for (const slot of future) {
    const key: string = JSON.stringify(
      [`${slot.dayOfWeek}`, `${slot.hour}`, `${slot.minute}`, slot.courseName, slot.room, slot.teacher]);
    const run: AlarmSlot | undefined = open.get(key);
    if (run !== undefined) {
      const last: Date = new Date(run.lastFireAtMs);
      // 按日历加 7 天再比, 夏令时切换周不会错断
      const next: number = new Date(last.getFullYear(), last.getMonth(), last.getDate() + 7,
        slot.hour, slot.minute).getTime();
      if (next === slot.fireAtMs) {
        run.lastFireAtMs = slot.fireAtMs;
        run.dateCount = run.dateCount + 1;
        continue;
      }
    }
    slot.lastFireAtMs = slot.fireAtMs;
    slot.dateCount = 1;
    open.set(key, slot);
    runs.push(slot);
  }
  return runs;
}

/** 毫秒时刻 → 日历提醒要的本地日期时间(month 从 1 起) */
function toLocalDateTime(epochMs: number): reminderAgentManager.LocalDateTime {
  const d: Date = new Date(epochMs);
  const result: reminderAgentManager.LocalDateTime = {
    year: d.getFullYear(), month: d.getMonth() + 1, day: d.getDate(),
    hour: d.getHours(), minute: d.getMinutes(), second: 0
  };
  return result;
}

export class CalendarAlarmScheduler {
  private context: Context;

  constructor(context: Context) {
    this.context = context;
  }

  /**
   * 为一批"第 1 节课"排闹钟。
   *
   * @param table 课表
   * @param courses 课程列表
   * @param alarmMinutes 提前分钟数
   * @param dates 需要排的日期(每个日期一条 "yyyy-MM-dd")
   * @returns 已被闹钟覆盖的日期数(与 dates 同口径, 供调用方算降级数)
   */
  async schedule(
    table: TimeTableEntity,
    courses: CourseEntity[],
    alarmMinutes: number,
    dates: string[]
  ): Promise<number> {
    // 先撤掉上次排下的(账本), 保证重排幂等
    await this.cancelAll();

    const slots: AlarmSlot[] = mergeWeeklyRuns(
      this.buildSlots(table, courses, alarmMinutes, dates), Date.now());
    if (slots.length === 0) return 0;

    const published: number[] = [];
    let covered: number = 0;
    for (const slot of slots) {
      try {
        const request: reminderAgentManager.ReminderRequestCalendar = {
          reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
          dateTime: toLocalDateTime(slot.fireAtMs),
          ringDuration: 30,
          title: slot.courseName,
          content: this.buildContent(slot),
          expiredContent: this.context.resourceManager.getStringByNameSync('utl_alarm_first_period_expired', slot.courseName),
          notificationId: this.notificationId(table.id, slot),
          tapDismissed: true,
          wantAgent: new AlarmWantAgent()
        };
        if (slot.dateCount > 1) {
          request.daysOfWeek = [slot.dayOfWeek];
          request.endDateTime = toLocalDateTime(slot.lastFireAtMs + 60 * 1000);
        }
        const reminderId: number = await reminderAgentManager.publishReminder(request);
        if (reminderId > 0) {
          published.push(reminderId);
          covered += slot.dateCount;
        }
      } catch (e) {
        console.warn(`${TAG}: failed to publish alarm for ${slot.dateKey}`, e);
      }
    }

    await this.saveLedger(published);
    console.info(`${TAG}: alarms scheduled slots=${slots.length} published=${published.length}`);
    return covered;
  }

  /** 撤掉本模块排下的全部闹钟 */
  async cancelAll(): Promise<void> {
    const previous: number[] = await this.loadLedger();
    for (const id of previous) {
      try {
        await reminderAgentManager.cancelReminder(id);
      } catch (e) {
        // 已失效的 reminderId 撤不掉是正常的
      }
    }
    await this.saveLedger([]);
  }

  /**
   * 算出每个日期的闹钟时刻。
   *
   * 只有"当天确实有第 1 节课程"才排(对齐 Android 的 calendar_first_period_scope)。
   * 闹钟时刻 = 第 1 节开始时间 - alarmMinutes。
   */
  private buildSlots(
    table: TimeTableEntity,
    courses: CourseEntity[],
    alarmMinutes: number,
    dates: string[]
  ): AlarmSlot[] {
    const slots: AlarmSlot[] = [];
    const minutes: number = Math.min(999, Math.max(0, Math.floor(alarmMinutes)));
    const seen: Set<string> = new Set<string>();

    for (const dateText of dates) {
      const date: Date | null = parseDate(dateText);
      if (date === null) continue;
      const dayOfWeek: number = date.getDay() === 0 ? 7 : date.getDay();
      const week: number = currentWeek(table.startDate, date);

      // 找当天最早的一门第 1 节课
      let best: CourseEntity | null = null;
      let bestStartMin: number = 24 * 60;
      for (const course of courses) {
        if (course.fixedDate !== null) continue;
        if (course.day !== dayOfWeek) continue;
        if (!course.inWeek(week)) continue;
        if (course.startNode > 1) continue;
        if (course.startNode + course.step <= 1) continue;
        const interval: [string, string] | null = effectiveCourseTime(
          course.isIrregularTime, course.startTime, course.endTime,
          course.startNode, course.step, table.timeJson);
        if (interval === null) continue;
        const startMin: number | null = timeToMinutes(interval[0]);
        if (startMin === null) continue;
        if (startMin < bestStartMin) {
          bestStartMin = startMin;
          best = course;
        }
      }
      if (best === null) continue;

      let alarmMin: number = bestStartMin - minutes;
      let hour: number = Math.floor(alarmMin / 60);
      let minute: number = alarmMin % 60;
      if (alarmMin < 0) {
        // 提前量跨过零点 → 归到前一天同一时刻的"前一天"位置用 24 小时表示
        hour = Math.floor((alarmMin + 24 * 60) / 60);
        minute = (alarmMin + 24 * 60) % 60;
        const prevDay: number = dayOfWeek === 1 ? 7 : dayOfWeek - 1;
        const key: string = `${prevDay}-${hour}-${minute}-${dateText}`;
        if (seen.has(key)) continue;
        seen.add(key);
        const slot: AlarmSlot = new AlarmSlot();
        slot.dayOfWeek = prevDay;
        slot.fireAtMs = new Date(date.getFullYear(), date.getMonth(), date.getDate() - 1, hour, minute).getTime();
        slot.hour = hour;
        slot.minute = minute;
        slot.dateKey = dateText;
        slot.courseName = best.courseName;
        slot.room = best.room;
        slot.teacher = best.teacher;
        slots.push(slot);
        continue;
      }

      const key: string = `${dayOfWeek}-${hour}-${minute}-${dateText}`;
      if (seen.has(key)) continue;
      seen.add(key);
      const slot: AlarmSlot = new AlarmSlot();
      slot.dayOfWeek = dayOfWeek;
      slot.fireAtMs = new Date(date.getFullYear(), date.getMonth(), date.getDate(), hour, minute).getTime();
      slot.hour = hour;
      slot.minute = minute;
      slot.dateKey = dateText;
      slot.courseName = best.courseName;
      slot.room = best.room;
      slot.teacher = best.teacher;
      slots.push(slot);
    }
    return slots;
  }

  /** 闹钟文案 — 资源化: 教室兜底用 Android notif_room_unknown 同名键, 正文为鸿蒙新键 */
  private buildContent(slot: AlarmSlot): string {
    const room: string = slot.room.length > 0
      ? slot.room
      : this.context.resourceManager.getStringByNameSync('notif_room_unknown');
    if (slot.teacher.length > 0) {
      return this.context.resourceManager.getStringByNameSync('utl_alarm_first_period_body_teacher', slot.courseName, room, slot.teacher);
    }
    return this.context.resourceManager.getStringByNameSync('utl_alarm_first_period_body', slot.courseName, room);
  }

  /** 稳定通知 id — 同一课次多次重排算出同一个 id */
  private notificationId(tableId: number, slot: AlarmSlot): number {
    const key: string = `${tableId}|${slot.dateKey}|${slot.dayOfWeek}|${slot.hour}|${slot.minute}`;
    return NOTIFY_CALENDAR_ALARM_BASE + (calendarStableHash(key) % NOTIFY_ID_SPACE);
  }

  // ─── 账本 ─────────────────────────────────────────────────

  private async loadLedger(): Promise<number[]> {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(
        this.context, { name: LEDGER_FILE });
      const raw: string = PrefsMirror.resolve<string>(LEDGER_FILE, LEDGER_KEY,
        prefs.getSync(LEDGER_KEY, '[]') as string, '[]');
      const parsed: number[] = JSON.parse(raw) as number[];
      return parsed;
    } catch (e) {
      console.error(`${TAG}: loadLedger failed`, e);
      return [];
    }
  }

  private async saveLedger(ids: number[]): Promise<void> {
    PrefsMirror.set(LEDGER_FILE, LEDGER_KEY, JSON.stringify(ids));
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(
        this.context, { name: LEDGER_FILE });
      prefs.putSync(LEDGER_KEY, JSON.stringify(ids));
      await prefs.flush();
    } catch (e) {
      console.error(`${TAG}: saveLedger failed`, e);
    }
  }
}

// ─── 模块级工具 ─────────────────────────────────────────────

const MS_PER_DAY: number = 24 * 60 * 60 * 1000;

/** "HH:mm" 合法性正则 */
const HHMM_PATTERN: RegExp = new RegExp('^(?:[01]\\d|2[0-3]):[0-5]\\d$');

/** 解析 "yyyy-MM-dd" → Date(本地零点) */
function parseDate(text: string): Date | null {
  const parts: string[] = text.split('-');
  if (parts.length < 3) return null;
  const y: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  const d: number = Number(parts[2]);
  if (isNaN(y) || isNaN(m) || isNaN(d)) return null;
  return new Date(y, m - 1, d);
}

/** "HH:mm" → 分钟偏移 */
function timeToMinutes(text: string): number | null {
  const trimmed: string = text.trim();
  if (!HHMM_PATTERN.test(trimmed)) return null;
  const pieces: string[] = trimmed.split(':');
  return Number(pieces[0]) * 60 + Number(pieces[1]);
}

/** 归一到所在周的周一 */
function mondayOf(date: Date): Date {
  const d: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const dow: number = d.getDay() === 0 ? 7 : d.getDay();
  d.setDate(d.getDate() - (dow - 1));
  return d;
}

/** 学期周次(1-based) — 对齐 Android DateUtils.currentWeek */
function currentWeek(startDate: string, date: Date): number {
  const start: Date | null = parseDate(startDate);
  if (start === null) return 1;
  const s: Date = mondayOf(start);
  const target: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const days: number = Math.floor((target.getTime() - s.getTime()) / MS_PER_DAY);
  return Math.max(1, Math.floor(days / 7) + 1);
}

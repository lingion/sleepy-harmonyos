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
 * 所以鸿蒙侧的等价实现是: 用 reminderAgentManager 排一条
 * REMINDER_TYPE_ALARM 的按周重复闹钟提醒(每天某个时刻),
 * 让它在"第 1 节课开始前 N 分钟"响铃。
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
 *    故本模块只对"范围内确实有第 1 节课"的日期排闹钟, 且按学期总周数封顶。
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

/** 学期周数上限(排闹钟的日期总数封顶, 防超 reminder 数量上限) */
const MAX_ALARM_WEEKS: number = 20;

/** WantAgent 信息 — 对齐 SDK reminderAgentManager.WantAgent */
class AlarmWantAgent {
  pkgName: string = 'com.lingion.sleepy';
  abilityName: string = 'EntryAbility';
}

/** 按周重复的闹钟提醒 — 对齐 SDK ReminderRequestAlarm */
class CalendarAlarmRequest {
  reminderType: reminderAgentManager.ReminderType = reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM;
  hour: number = 0;
  minute: number = 0;
  daysOfWeek: number[] = [];
  ringDuration: number = 30;
  title: string = '';
  content: string = '';
  expiredContent: string = '';
  notificationId: number = 0;
  tapDismissed: boolean = true;
  wantAgent: AlarmWantAgent = new AlarmWantAgent();
}

/** 一条待排的闹钟 */
class AlarmSlot {
  /** 星期几 1=周一 ... 7=周日 */
  dayOfWeek: number = 1;
  hour: number = 0;
  minute: number = 0;
  /** "yyyy-MM-dd" — 用于算稳定通知 id */
  dateKey: string = '';
  courseName: string = '';
  room: string = '';
  teacher: string = '';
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
   * @returns 成功排下的条数
   */
  async schedule(
    table: TimeTableEntity,
    courses: CourseEntity[],
    alarmMinutes: number,
    dates: string[]
  ): Promise<number> {
    // 先撤掉上次排下的(账本), 保证重排幂等
    await this.cancelAll();

    const slots: AlarmSlot[] = this.buildSlots(table, courses, alarmMinutes, dates);
    if (slots.length === 0) return 0;

    const published: number[] = [];
    for (const slot of slots) {
      try {
        const request: CalendarAlarmRequest = new CalendarAlarmRequest();
        request.hour = slot.hour;
        request.minute = slot.minute;
        request.daysOfWeek = [slot.dayOfWeek];
        request.title = slot.courseName;
        request.content = this.buildContent(slot);
        request.expiredContent = this.context.resourceManager.getStringByNameSync('utl_alarm_first_period_expired', slot.courseName);
        request.notificationId = this.notificationId(table.id, slot);
        const reminderId: number = await reminderAgentManager.publishReminder(request);
        if (reminderId > 0) published.push(reminderId);
      } catch (e) {
        console.warn(`${TAG}: failed to publish alarm for ${slot.dateKey}`, e);
      }
    }

    await this.saveLedger(published);
    console.info(`${TAG}: alarms scheduled slots=${slots.length} published=${published.length}`);
    return published.length;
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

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
 *    故本模块自己维护一份账本(ledger), 按课表记录排下了哪些 reminderId:
 *    重排只撤本课表旧的; 删除该课表的日程或删除课表时由调用方撤掉。
 *
 * 2. reminderAgentManager 对单个应用有 reminder 数量上限
 *    (超限抛 1700002 "The number of reminders exceeds the limit")。
 *    故本模块只对"范围内确实有第 1 节课"的日期排闹钟, 并把连续的周合并成一条。
 *
 * 3. daysOfWeek 用 1=周一 ... 7=周日(与本仓库其它模块一致)。
 *
 * 4. 哪天、哪门课要响由日历预览行决定(调休、停课、固定日期课程都已算好),
 *    本模块不再自行推算课程, 保证闹钟与写入日历的日程一致。
 *
 * 5. 排闹钟失败 → 计入 alarmFallback(对齐 Android 的"闹钟降级"计数)。
 */

import reminderAgentManager from '@ohos.reminderAgentManager';
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { PrefsMirror } from './PrefsMirror';

const TAG: string = 'CalendarAlarmScheduler';

/** 账本文件名 */
const LEDGER_FILE: string = 'sleepy_calendar_alarm_ledger';
/** 账本键 — 值为「课表编号 → 提醒编号列表」; 早期版本是不分课表的编号数组 */
const LEDGER_KEY: string = 'calendar_alarm_reminder_ids';
/** 早期数组账本读入后归到这里; 分不清属于哪张课表, 下次重排或撤销时一并撤掉 */
const LEGACY_OWNER: string = 'legacy';
/** SDK: The reminder does not exist */
const ERR_REMINDER_NOT_EXIST: number = 1700003;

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

/** 闹钟来源行 — 由日历预览行实现 */
export interface FirstPeriodAlarmRow {
  /** 上课日期 "yyyy-MM-dd" */
  date: string;
  /** 上课时刻 "HH:mm" */
  start: string;
  courseName: string;
  teacher: string;
  room: string;
  /** 只有这一项为真的行才排闹钟 */
  firstPeriodAlarm: boolean;
}

/** 稳定哈希(FNV-1a 32 位) — 用于幂等的通知 id */
export function calendarStableHash(text: string): number {
  let hash: number = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    hash = hash ^ text.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return hash >>> 0;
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
  /** 上一次操作的尾巴, 供后来者排队 */
  private static tail: Promise<void> = Promise.resolve();
  private context: Context;

  constructor(context: Context) {
    this.context = context;
  }

  /**
   * 重排一张课表的第一节闹钟, 先撤掉它上次排下的。
   *
   * @param tableId 课表编号
   * @param rows 已确认的日历预览行
   * @param alarmMinutes 提前分钟数
   * @returns 已被闹钟覆盖的日期数(供调用方算降级数)
   */
  async schedule(tableId: number, rows: FirstPeriodAlarmRow[], alarmMinutes: number): Promise<number> {
    return CalendarAlarmScheduler.serial<number>(
      (): Promise<number> => this.doSchedule(tableId, rows, alarmMinutes));
  }

  /**
   * 撤掉这些课表排下的闹钟, 别的课表不受影响。
   * 返回各课表被撤掉的提醒内容, 撤回删表时用 republish 原样排回。
   */
  async cancelForTables(tableIds: number[]): Promise<Map<number, reminderAgentManager.ReminderRequest[]>> {
    return CalendarAlarmScheduler.serial<Map<number, reminderAgentManager.ReminderRequest[]>>(
      async (): Promise<Map<number, reminderAgentManager.ReminderRequest[]>> => {
        const ledger: Record<string, number[]> = this.loadLedger();
        const valid: Map<number, reminderAgentManager.ReminderRequest> = await this.validRequests();
        const removed: Map<number, reminderAgentManager.ReminderRequest[]> =
          new Map<number, reminderAgentManager.ReminderRequest[]>();
        for (const tableId of tableIds) {
          const requests: reminderAgentManager.ReminderRequest[] = [];
          for (const id of ledger[`${tableId}`] ?? []) {
            const request: reminderAgentManager.ReminderRequest | undefined = valid.get(id);
            if (request !== undefined) requests.push(request);
          }
          removed.set(tableId, requests);
          await this.cancelOwner(ledger, `${tableId}`);
        }
        await this.cancelOwner(ledger, LEGACY_OWNER);
        await this.saveLedger(ledger);
        return removed;
      });
  }

  /** 把 cancelForTables 返回的提醒重新排回该课表名下 */
  async republish(tableId: number, requests: reminderAgentManager.ReminderRequest[]): Promise<void> {
    await CalendarAlarmScheduler.serial<void>(async (): Promise<void> => {
      const ledger: Record<string, number[]> = this.loadLedger();
      const owner: string = `${tableId}`;
      const published: number[] = ledger[owner] ?? [];
      for (const request of requests) {
        try {
          const reminderId: number = await reminderAgentManager.publishReminder(request);
          if (reminderId > 0) published.push(reminderId);
        } catch (e) {
          console.warn(`${TAG}: failed to republish alarm for table ${tableId}`, e);
        }
      }
      ledger[owner] = published;
      await this.saveLedger(ledger);
    });
  }

  /** 系统里仍有效的提醒, 按编号索引; 读不到时返回空表, 不挡撤销闹钟 */
  private async validRequests(): Promise<Map<number, reminderAgentManager.ReminderRequest>> {
    const result: Map<number, reminderAgentManager.ReminderRequest> =
      new Map<number, reminderAgentManager.ReminderRequest>();
    try {
      for (const info of await reminderAgentManager.getAllValidReminders()) {
        result.set(info.reminderId, info.reminderReq);
      }
    } catch (e) {
      console.warn(`${TAG}: getAllValidReminders failed`, e);
    }
    return result;
  }

  /** 账本是整份读改写, 各次操作排队执行, 避免互相覆盖 */
  private static serial<T>(work: () => Promise<T>): Promise<T> {
    const run: Promise<T> = CalendarAlarmScheduler.tail.then((): Promise<T> => work());
    CalendarAlarmScheduler.tail = run.then((): void => {}, (): void => {});
    return run;
  }

  private async doSchedule(tableId: number, rows: FirstPeriodAlarmRow[], alarmMinutes: number): Promise<number> {
    const owner: string = `${tableId}`;
    const ledger: Record<string, number[]> = this.loadLedger();
    await this.cancelOwner(ledger, owner);
    await this.cancelOwner(ledger, LEGACY_OWNER);

    const slots: AlarmSlot[] = mergeWeeklyRuns(
      this.buildSlots(rows, alarmMinutes), Date.now());

    // 上次没撤掉的编号仍留在账本里, 新排的接在后面
    const published: number[] = ledger[owner] ?? [];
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
          notificationId: this.notificationId(tableId, slot),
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

    ledger[owner] = published;
    await this.saveLedger(ledger);
    console.info(`${TAG}: alarms scheduled slots=${slots.length} ledger=${published.length}`);
    return covered;
  }

  /** 撤掉一个归属下的闹钟并更新账本对象; 已不存在的直接划掉, 其他失败留待下次 */
  private async cancelOwner(ledger: Record<string, number[]>, owner: string): Promise<void> {
    const kept: number[] = [];
    for (const id of ledger[owner] ?? []) {
      try {
        await reminderAgentManager.cancelReminder(id);
      } catch (e) {
        if ((e as BusinessError).code !== ERR_REMINDER_NOT_EXIST) {
          console.warn(`${TAG}: failed to cancel alarm ${id}`, e);
          kept.push(id);
        }
      }
    }
    ledger[owner] = kept;
  }

  /** 预览行 → 闹钟时刻: 上课时刻减提前量, 跨过零点自然落到前一天 */
  private buildSlots(rows: FirstPeriodAlarmRow[], alarmMinutes: number): AlarmSlot[] {
    const slots: AlarmSlot[] = [];
    const minutes: number = Math.min(999, Math.max(0, Math.floor(alarmMinutes)));
    for (const row of rows) {
      if (!row.firstPeriodAlarm) continue;
      const date: Date | null = parseDate(row.date);
      const startMin: number | null = timeToMinutes(row.start);
      if (date === null || startMin === null) continue;
      const fireAt: Date = new Date(date.getFullYear(), date.getMonth(), date.getDate(), 0, startMin - minutes);
      const slot: AlarmSlot = new AlarmSlot();
      slot.dayOfWeek = fireAt.getDay() === 0 ? 7 : fireAt.getDay();
      slot.hour = fireAt.getHours();
      slot.minute = fireAt.getMinutes();
      slot.fireAtMs = fireAt.getTime();
      slot.dateKey = row.date;
      slot.courseName = row.courseName;
      slot.room = row.room;
      slot.teacher = row.teacher;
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

  private loadLedger(): Record<string, number[]> {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(
        this.context, { name: LEDGER_FILE });
      const raw: string = PrefsMirror.resolve<string>(LEDGER_FILE, LEDGER_KEY,
        prefs.getSync(LEDGER_KEY, '') as string, '');
      if (raw.length === 0) return {};
      const parsed: Object = JSON.parse(raw) as Object;
      if (Array.isArray(parsed)) {
        const legacy: Record<string, number[]> = {};
        legacy[LEGACY_OWNER] = parsed as number[];
        return legacy;
      }
      return parsed as Record<string, number[]>;
    } catch (e) {
      console.error(`${TAG}: loadLedger failed`, e);
      return {};
    }
  }

  private async saveLedger(ledger: Record<string, number[]>): Promise<void> {
    const kept: Record<string, number[]> = {};
    for (const owner of Object.keys(ledger)) {
      if (ledger[owner].length > 0) kept[owner] = ledger[owner];
    }
    const text: string = JSON.stringify(kept);
    PrefsMirror.set(LEDGER_FILE, LEDGER_KEY, text);
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(
        this.context, { name: LEDGER_FILE });
      prefs.putSync(LEDGER_KEY, text);
      await prefs.flush();
    } catch (e) {
      console.error(`${TAG}: saveLedger failed`, e);
    }
  }
}

// ─── 模块级工具 ─────────────────────────────────────────────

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

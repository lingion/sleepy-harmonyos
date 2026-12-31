/**
 * CourseNotificationScheduler — 课程提醒调度器
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/widget/notification/CourseNotificationScheduler.kt
 *   app/src/main/java/com/lingion/sleepy/widget/notification/DailyAgendaLoader.kt
 *
 * 与旧版鸿蒙实现的差别(本次补齐的差距):
 *   1. 通知 id 唯一化: 旧版所有课前提醒都用 notificationId = 2000, 互相覆盖。
 *      现在按 (课表, 课程, 日期) 算稳定唯一 id, 见 beforeClassNotificationId。
 *   2. 7 天前瞻窗口: 旧版只排当天。现在排未来 7 个日历天(含今天)的每节课。
 *   3. 节假日静音: 按 HolidayReminderPolicy 判定, 节假日(默认不提醒)不排。
 *   4. 上课勿扰: 按 ClassDndScheduler 判定, 落在上课区间内的提醒推迟到下课时刻。
 *   5. 重排幂等: 本地账本记录已排的 reminderId, 重排时先撤旧的再排新的。
 *
 * HarmonyOS 用 reminderAgentManager 代替 AlarmManager:
 *   全部提醒都用 REMINDER_TYPE_CALENDAR (dateTime = 本地日期时间, 不设重复 = 一次性)。
 *   不用 REMINDER_TYPE_TIMER: 它的 triggerTimeInSeconds 是倒计时秒数, 不是触发时刻。
 *   不用 REMINDER_TYPE_ALARM 每天重复: 提醒触发时不执行代码, 正文只能提前写好,
 *   每天重复等于把同一天的课反复播报。
 *   API 查证: /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.reminderAgentManager.d.ts
 *     - publishReminder(reminderReq: ReminderRequest): Promise<number>
 *     - cancelReminder(reminderId: number): Promise<void>
 *     - getAllValidReminders(): Promise<Array<ReminderInfo>>(ReminderInfo 带 reminderId)
 *     - ReminderRequestCalendar.dateTime: LocalDateTime(year / month 从 1 起 / day / hour / minute)
 *     - ReminderRequest.notificationId / title / content / expiredContent / wantAgent / tapDismissed / ringDuration
 */

import reminderAgentManager from '@ohos.reminderAgentManager';
import { preferences } from '@kit.ArkData';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { Context } from '@kit.AbilityKit';
import { CourseEntity, NodeTime, TimeTableEntity, parseNodes } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { STR, initStr } from './WidgetData';
import {
  isBeforeClassFluidEnabled, isBeforeClassBannerEnabled, getBeforeClassFluidFields,
  isBeforeClassEnabled, getBeforeClassMinutes, isDailyReminderEnabled,
  getDailyReminderTime, isReminderEnabled, getHolidayTransfers
} from '../utils/AppPrefs';
import {
  isTomorrowReminderEnabled, getTomorrowReminderTime, isTodayReminderEnabled, isSummaryViaCalendar
} from '../utils/ReminderPrefs';
import { SummaryCalendarItem, syncSummaryCalendar } from '../utils/SummaryCalendarReminder';
import { WidgetTableResolver } from './WidgetTableResolver';
import { coursesForDate, courseStartTime } from './ReminderPreview';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { CourseReminderWindow, ReminderSlot, REMINDER_WINDOW_DAYS } from './CourseReminderWindow';
import { HolidayReminderPolicy } from './HolidayReminderPolicy';
import { ensureYearLoaded } from '../utils/HolidayManager';
import { ClassDndScheduler, ClassInterval } from './ClassDndScheduler';
import {
  resolveReminderTableScope, notificationSourceLabels
} from './ReminderTableScope';
import {
  DailyAgenda, DailyAgendaItem, buildDailyAgenda
} from './DailyAgenda';
import {
  DEEP_LINK_TARGET_AGENDA, AGENDA_PARAM_DATE, AGENDA_URI_PREFIX
} from '../entryability/CardDeepLink';
import { persistPrefs, PrefsMirror } from '../utils/PrefsMirror';

const TAG = 'CourseNotificationScheduler';

// 通知 id 常量 — 对齐 Android CourseNotificationScheduler
const NOTIFY_DAILY = 1001;
/**
 * 明日预告通知 id — 对齐 Android NOTIFY_TOMORROW_DAILY = 1002。
 * Android 侧: 今日摘要用 1001, 前一天晚上的明日预览用 1002, 两条通知并存不互相覆盖。
 * 鸿蒙端同理: 每日提醒排 NOTIFY_DAILY, 明日预告排 NOTIFY_TOMORROW_DAILY。
 */
const NOTIFY_TOMORROW_DAILY = 1002;
/** 课前提醒通知 id 基址 — 对齐 Android NOTIFY_BEFORE_CLASS_BASE = 2000 */
const NOTIFY_BEFORE_CLASS_BASE = 2000;
/** 课前提醒 id 的哈希空间大小(2000 + [0, 900000) 之内) */
const BEFORE_CLASS_ID_SPACE = 900000;
/**
 * 单个应用可发布的后台代理提醒条数上限 — HarmonyOS reminderAgentManager 硬限制。
 * SDK 只在 publishReminder 上声明 1700002「The number of reminders exceeds the limit」,
 * 数值见官方错误码文档 (errorcode-reminderagentmanager):
 *   API 版本 26.0.0 及以上 → 单个普通应用最多 64 个提醒;
 *   API 25 及以下 → 最多 30 个。
 * 超限时 publish 直接抛错, 因此排程前必须按剩余配额截断, 且截断要保「最早触发」的那批
 * (对齐 Android collectTableSlots 的先到先得 = 最早一次语义; 升序截断天然优先保今明两天)。
 *
 * 同一错误码还有第二种含义: 手机、平板、PC/2in1 上的普通应用须向华为申请代理提醒权益,
 * 没有权益时上限视为 0, 第一条就抛 1700002 — 见 isAgentReminderDenied。
 */
const AGENT_REMINDER_LIMIT_LEGACY = 30;
const AGENT_REMINDER_LIMIT_API26 = 64;

/** 按设备 API 版本取配额上限 — deviceInfo.sdkApiVersion >= 26 用 64, 否则 30 */
export function agentReminderLimit(): number {
  return deviceInfo.sdkApiVersion >= 26 ? AGENT_REMINDER_LIMIT_API26 : AGENT_REMINDER_LIMIT_LEGACY;
}

/**
 * 系统是否没有给应用开放代理提醒: 报了条数超限, 但本轮一条没排上, 应用名下也没有有效提醒。
 * 真正排满时至少有一项大于 0。
 */
export function isAgentReminderDenied(limitRejected: boolean, published: number, occupied: number): boolean {
  return limitRejected && published === 0 && occupied === 0;
}

/** 每日摘要第 2 天起的通知 id 段 [1100, 1200); 第 1 天沿用 1001 */
const NOTIFY_DAILY_AHEAD_BASE = 1100;
/** 明日预告第 2 天起的通知 id 段 [1200, 1300); 第 1 天沿用 1002 */
const NOTIFY_TOMORROW_AHEAD_BASE = 1200;
const NOTIFY_SUMMARY_AHEAD_END = 1300;
/**
 * 每日摘要与明日预告一次排几天。
 * 课前提醒也开启时少排几天, 给它留出配额: 上限只有 30 条, 每天课多时
 * 课前提醒本身也只够排四天左右。
 */
const SUMMARY_DAYS_ALONE = 7;
const SUMMARY_DAYS_SHARED = 4;
/** 1700001 — 应用通知被关闭 */
const ERR_NOTIFICATION_DISABLED = 1700001;
/** 1700002 — 提醒条数超限 */
const ERR_REMINDER_LIMIT = 1700002;

const LEDGER_FILE = 'sleepy_reminder_ledger';
const LEDGER_KEY = 'before_class_reminder_ids';

/** WantAgent 信息 — 对齐 SDK reminderAgentManager.WantAgent */
class ReminderWantAgent {
  pkgName: string = 'com.lingion.sleepy';
  abilityName: string = 'EntryAbility';
}

/**
 * 带议程深链的 WantAgent — 对齐 Android DailyAgendaActivity.pendingIntent:
 *   Intent(context, DailyAgendaActivity::class.java).apply {
 *     data = Uri.parse(DailyAgendaRoute.identity(date))   // sleepy://daily-agenda/<date>
 *     putExtra(DailyAgendaRoute.EXTRA_DATE, date.toString())
 *   }
 *
 * 鸿蒙对应 SDK reminderAgentManager.WantAgent 的 uri / parameters 两个字段
 * (两者都是 @since 12; 本项目 compatibleSdkVersion 是 6.0.1(21), 可用)。
 *
 * 不带 uri 的 ReminderWantAgent = 只打开 app — 对齐 Android openAppIntent(context)
 * (课前提醒走这条, 不进议程)。
 */
class AgendaWantAgent extends ReminderWantAgent {
  uri: string = '';
  parameters: Record<string, Object> = {};
}

/** 毫秒时刻 → 日历提醒要的本地日期时间(month 从 1 起) */
export function reminderLocalDateTime(epochMs: number): reminderAgentManager.LocalDateTime {
  const d: Date = new Date(epochMs);
  const result: reminderAgentManager.LocalDateTime = {
    year: d.getFullYear(),
    month: d.getMonth() + 1,
    day: d.getDate(),
    hour: d.getHours(),
    minute: d.getMinutes(),
    second: d.getSeconds()
  };
  return result;
}

/** 一次重排的结果 — 供提醒页如实反馈, 不再只写日志 */
export class ReminderScheduleOutcome {
  published: number = 0;
  failed: number = 0;
  /** 因系统条数上限没有排上的课次数 */
  quotaSkipped: number = 0;
  /** 系统拒绝发布的原因是应用通知被关闭 */
  notificationDisabled: boolean = false;
  /** 系统对发布请求返回过 1700002 */
  limitRejected: boolean = false;
  /** 应用没有代理提醒权益, 所有提醒都排不上 */
  agentReminderDenied: boolean = false;
  /** 没有权益, 但每日摘要已写进系统日历, 由日历提醒 */
  summaryInCalendar: boolean = false;
}

/**
 * 摘要通知的标题+正文对 — 对齐 Android sendScheduleSummary 里 build(title, text)
 * 的两字段形态 (Android 另以 BigTextStyle 提供多行展开, 鸿蒙 reminder 无对应字段)。
 */
class SummaryNotificationContent {
  title: string = '';
  content: string = '';
}

export class CourseNotificationScheduler {
  private context: Context;
  private outcome: ReminderScheduleOutcome = new ReminderScheduleOutcome();
  /** 本轮应响的全部摘要, 没有代理提醒权益时改写进系统日历 */
  private summaryItems: SummaryCalendarItem[] = [];

  /** 重排队列: 撤旧与排新跨多次异步调用, 两轮交错会留下重复提醒 */
  private static tail: Promise<void> = Promise.resolve();
  /** 已排队但还没开始的整轮重排; 连续拨动开关时合并成一轮 */
  private static waiting: Promise<ReminderScheduleOutcome> | null = null;
  /** 最近一轮重排的权益判定; 启动时已排过一轮, 提醒页打开即可读到 */
  static agentReminderDenied: boolean = false;
  /** 最近一轮重排是否已把每日摘要写进系统日历 */
  static summaryInCalendar: boolean = false;

  constructor(context: Context) {
    this.context = context;
  }

  /**
   * 调度所有通知。
   * 原 Kotlin: scheduleAll()
   */
  scheduleAll(): Promise<ReminderScheduleOutcome> {
    const queued: Promise<ReminderScheduleOutcome> | null = CourseNotificationScheduler.waiting;
    if (queued !== null) {
      return queued;
    }
    const run: Promise<ReminderScheduleOutcome> =
      CourseNotificationScheduler.tail.then((): Promise<ReminderScheduleOutcome> => {
        CourseNotificationScheduler.waiting = null;
        return this.scheduleAllNow();
      });
    CourseNotificationScheduler.waiting = run;
    CourseNotificationScheduler.tail = run.then((): void => {}, (): void => {});
    return run;
  }

  /** 取消所有通知。原 Kotlin: cancelAll() */
  cancelAll(): Promise<void> {
    const run: Promise<void> =
      CourseNotificationScheduler.tail.then(async (): Promise<void> => {
        await this.cancelAllNow();
        this.outcome = new ReminderScheduleOutcome();
        this.summaryItems = [];
        await this.syncCalendarFallback();
      });
    CourseNotificationScheduler.tail = run.then((): void => {}, (): void => {});
    return run;
  }

  private async scheduleAllNow(): Promise<ReminderScheduleOutcome> {
    this.outcome = new ReminderScheduleOutcome();
    this.summaryItems = [];
    CourseNotificationScheduler.agentReminderDenied = false;
    CourseNotificationScheduler.summaryInCalendar = false;
    // 六语言支持: 排程前先载入当前语言的字符串资源 (STR 字段 + 通知文案)
    initStr(this.context);
    // 节假日年数据预热 — 节假日判定闭包是同步的(见 HolidayReminderPolicy 头注释),
    // 先把排程窗口覆盖的年份(今天..今天+8 天, 跨年也被窗口覆盖)拉进缓存, 预热后
    // 同步判定与 Android suspend 取数同值; 失败不中断排程(网络失败 = 放行提醒,
    // 与 Android fetchFailed 语义一致)。
    try {
      const warmBase: Date = new Date();
      const years: number[] = [];
      for (let i = 0; i <= 8; i++) {
        const d = new Date(warmBase.getFullYear(), warmBase.getMonth(), warmBase.getDate() + i);
        const y: number = d.getFullYear();
        if (years.indexOf(y) < 0) years.push(y);
      }
      await ensureYearLoaded(this.context, years);
    } catch (e) {
      console.error(`${TAG}: holiday warm-up failed`, e);
    }
    await this.cancelAllNow();

    if (!isReminderEnabled(this.context)) {
      await this.syncCalendarFallback();
      return this.outcome;
    }

    if (isDailyReminderEnabled(this.context)) {
      // 对齐 Android CourseNotificationScheduler.scheduleAll() 第 132-136 行:
      //   isDailyReminderEnabled 为真时, 再看两个子开关分别排今日摘要与明日预告。
      //   今日摘要 = KEY_TODAY_REMINDER_ENABLED(默认开),
      //   明日预告 = KEY_TOMORROW_REMINDER_ENABLED(默认关)。
      if (isTodayReminderEnabled(this.context)) {
        await this.scheduleDaily();
      }
      if (isTomorrowReminderEnabled(this.context)) {
        await this.scheduleTomorrowReminder();
      }
    }
    if (isBeforeClassEnabled(this.context)) {
      await this.scheduleBeforeClassWindow();
    }
    if (this.outcome.limitRejected) {
      this.outcome.agentReminderDenied = isAgentReminderDenied(
        true, this.outcome.published, await this.countOwnValidReminders());
      CourseNotificationScheduler.agentReminderDenied = this.outcome.agentReminderDenied;
    }
    await this.syncCalendarFallback();
    return this.outcome;
  }

  /**
   * 用户启用系统日历提醒后, 每轮重排都对账一次: 没有权益或通知被关闭时写入本轮摘要,
   * 应用自己能提醒或提醒已关闭时清空, 避免同一条摘要响两次。
   */
  private async syncCalendarFallback(): Promise<void> {
    if (!isSummaryViaCalendar(this.context)) return;
    const needed: boolean = this.outcome.agentReminderDenied || this.outcome.notificationDisabled;
    const items: SummaryCalendarItem[] = needed ? this.summaryItems : [];
    const synced: boolean = await syncSummaryCalendar(this.context, items);
    this.outcome.summaryInCalendar = synced && needed;
    CourseNotificationScheduler.summaryInCalendar = this.outcome.summaryInCalendar;
  }

  private async cancelAllNow(): Promise<void> {
    try {
      const reminders = await reminderAgentManager.getAllValidReminders();
      for (const r of reminders) {
        // 只撤本模块名下的通知 — 所有权按 notificationId 判:
        // 每日摘要 1001 / 明日预告 1002 / 课前段 [2000, 902000);
        // 日历闹钟段 [5000000, 5900000) 与未知条目不得误伤 (2026-11-30 归因修复)
        // notificationId 在 SDK 类型上是可选字段(number | undefined), 无值视为非本模块
        const nid: number = r.reminderReq.notificationId ?? -1;
        const mine: boolean = nid === NOTIFY_DAILY || nid === NOTIFY_TOMORROW_DAILY ||
          (nid >= NOTIFY_DAILY_AHEAD_BASE && nid < NOTIFY_SUMMARY_AHEAD_END) ||
          (nid >= NOTIFY_BEFORE_CLASS_BASE &&
            nid < NOTIFY_BEFORE_CLASS_BASE + BEFORE_CLASS_ID_SPACE);
        if (!mine) {
          continue;
        }
        try {
          await reminderAgentManager.cancelReminder(r.reminderId);
        } catch (error) {
          console.error(`${TAG}: cancel reminder ${r.reminderId} failed`, error);
          // 继续撤其余的, 不因单条失败中断
        }
      }
      await this.saveLedger([]);
      console.info(`${TAG}: all reminders cancelled`);
    } catch (e) {
      console.error(`${TAG}: cancelAll failed`, e);
    }
  }

  // ═══════════ 每日提醒 ═══════════

  /**
   * 构建摘要通知的标题与正文 — 对齐 Android sendScheduleSummary (真源 627-703 行)
   * build(title, text) 两字段形态, 标题不再复用渠道名/开关文案:
   *   议程空 → title = notif_daily_title_no_course / notif_tomorrow_title_no_course,
   *     text = notif_daily_text_no_course / notif_tomorrow_text_no_course
   *   议程非空 → title = notif_daily_title / notif_tomorrow_title (%1$d = 条数),
   *     text = agenda_first(议程首行)
   * notif_date_* 键不加: 触发时刻 relativeDay 恒为 0/1, else 分支不可达(两平台同构;
   * 鸿蒙预计算的每日目标日期恒为今天、明日预告恒为明天)。
   * 首行 = Android DailyAgendaItem.notificationLine 最小移植:
   * "<开始时间|agenda_time_unknown> · <课名> · <教室|notif_room_unknown>"。
   * 多表来源标注〔表名〕与 BigTextStyle 多行展开清单鸿蒙无对应形态(平台差异记档)。
   * 失败兜底沿用旧实现: content = STR.notif_channel_daily_desc, title 落渠道名
   * STR.notif_channel_daily (语义=渠道名, 见 WidgetData.initStr)。
   *
   * @param targetDate 须与深链 agendaDate 同源, 否则标题说的那天点不开对应议程
   * @param isTomorrow true = 明日预告(notif_tomorrow_* 键), false = 今日摘要
   */
  private async buildSummaryContent(
    tables: TimeTableEntity[], targetDate: Date, isTomorrow: boolean
  ): Promise<SummaryNotificationContent> {
    const result: SummaryNotificationContent = new SummaryNotificationContent();
    const rm = this.context.resourceManager;
    try {
      const db: SleepyDatabase | null = SleepyDatabase.getInstance();
      if (db === null) {
        return this.buildNoCourseContent(isTomorrow);
      }
      // 多表聚合 — 对齐 Android DailyAgendaLoader.loadDailyAgenda + buildDailyAgenda:
      // 逐表取当天课 → Identity 合并 → 标题计合并条目数, 正文 = agenda_first(首条)。
      const courses: CourseEntity[] = [];
      const starts: string[] = [];
      const ends: string[] = [];
      const tableByCourseId: Map<number, TimeTableEntity> = new Map<number, TimeTableEntity>();
      for (const table of tables) {
        const nodes: NodeTime[] = parseNodes(await this.effectiveTimeJson(table, targetDate));
        const all: CourseEntity[] = await db.courseDao.getByTable(table.id);
        // 与提醒页预览走同一个取课函数, 保证"预览里写的"和"通知里发的"是同一批课。
        for (const course of coursesForDate(targetDate, table, all, nodes)) {
          courses.push(course);
          starts.push(courseStartTime(course, nodes));
          ends.push(this.courseEndTime(course, nodes));
          tableByCourseId.set(course.id, table);
        }
      }
      if (courses.length === 0) {
        return this.buildNoCourseContent(isTomorrow);
      }
      const agenda: DailyAgenda = buildDailyAgenda(courses, starts, ends, tables, tableByCourseId);
      if (agenda.items.length === 0) {
        return this.buildNoCourseContent(isTomorrow);
      }
      const unknownTime: string = rm.getStringByNameSync('agenda_time_unknown');
      const unknownRoom: string = rm.getStringByNameSync('notif_room_unknown');
      // 来源标注含全部开启提醒的表(含当天被节假日拦掉的) — 对齐 Android
      // buildDailyAgenda(date, summary, enabledTables) 的 sourceTables 口径。
      const labels: Map<number, string> =
        notificationSourceLabels(tables, rm.getStringByNameSync('agenda_table_unknown'));
      const first: DailyAgendaItem = agenda.items[0];
      result.title = rm.getStringByNameSync(isTomorrow ? 'notif_tomorrow_title' : 'notif_daily_title', agenda.items.length);
      result.content = rm.getStringByNameSync('agenda_first', first.notificationLine(unknownTime, unknownRoom, labels));
      return result;
    } catch (e) {
      console.error(`${TAG}: buildSummaryContent failed`, e);
      result.title = STR.notif_channel_daily;
      result.content = STR.notif_channel_daily_desc;
      return result;
    }
  }

  /**
   * 每表独立提醒: 开启提醒的全部课表(ReminderTableScope 语义) —
   * 对齐 Android ScheduleRepository.getReminderTables()。
   * "选中的表"取鸿蒙端现行当前表口径(WidgetTableResolver), 行为等价
   * Android getCurrentTableId 缺省时的回退链(默认表 → 第一张)。
   */
  private async resolveReminderTables(): Promise<TimeTableEntity[]> {
    const db: SleepyDatabase | null = await WidgetTableResolver.ensureDatabase(this.context);
    if (db === null) return [];
    const tables: TimeTableEntity[] = await db.timeTableDao.getAll();
    const current: TimeTableEntity | null = await WidgetTableResolver.resolveCurrentTable();
    const scope: Map<number, boolean> =
      resolveReminderTableScope(tables, current === null ? -1 : current.id);
    const enabled: TimeTableEntity[] = [];
    for (const t of tables) {
      if (scope.get(t.id) === true) enabled.push(t);
    }
    return enabled;
  }

  /**
   * 有效作息 timeJson — 绑定独立作息表时用绑定表的作息(组合作息按日期水合),
   * 否则自身兼容列 — 对齐 Android hydratedWith(periodTable, date) 的取值口径。
   */
  private async effectiveTimeJson(table: TimeTableEntity, date: Date): Promise<string> {
    try {
      const db: SleepyDatabase | null = await WidgetTableResolver.ensureDatabase(this.context);
      if (db === null) return table.timeJson;
      const boundId: number | null = table.periodTableId;
      if (boundId === null) return table.timeJson;
      const period: PeriodTableEntity | null = await db.periodTableDao.getById(boundId);
      if (period !== null) {
        const ymd: number = date.getFullYear() * 10000 + (date.getMonth() + 1) * 100 + date.getDate();
        return period.effectiveTimeJson(ymd);
      }
    } catch (e) {
      console.error(`${TAG}: effectiveTimeJson failed`, e);
    }
    return table.timeJson;
  }

  /** 课次结束 "HH:mm" — 对齐 Android DailyAgendaItem 的 end 解析 */
  private courseEndTime(course: CourseEntity, nodes: NodeTime[]): string {
    if (course.ownTime && course.endTime.trim() !== '') {
      return course.endTime.trim();
    }
    const endNode: number = course.startNode + course.step - 1;
    const node: NodeTime | undefined = nodes.find((n: NodeTime): boolean => n.node === endNode);
    return node ? node.end : '';
  }

  /** no-course 分支 — 对齐 Android agenda.items.isEmpty() 段, 文案按 isTomorrow 选键 */
  private buildNoCourseContent(isTomorrow: boolean): SummaryNotificationContent {
    const result: SummaryNotificationContent = new SummaryNotificationContent();
    const rm = this.context.resourceManager;
    result.title = rm.getStringByNameSync(isTomorrow ? 'notif_tomorrow_title_no_course' : 'notif_daily_title_no_course');
    result.content = rm.getStringByNameSync(isTomorrow ? 'notif_tomorrow_text_no_course' : 'notif_daily_text_no_course');
    return result;
  }

  /**
   * 今日摘要。
   *
   * Android 每天触发一次闹钟, 触发时现算当天的课。鸿蒙提醒触发时不执行代码,
   * 正文只能提前写好, 所以逐日各排一条, 每条写它自己那天的课;
   * 节假日闸门也按那一天判定。每次重排(启动/回前台/改设置/改课表)整体刷新。
   *
   * 点击行为对齐 Android DailyAgendaActivity.pendingIntent(context, targetDate):
   * wantAgent 带 uri + parameters, 点开的议程就是正文说的那一天。
   */
  private async scheduleDaily(): Promise<void> {
    await this.scheduleSummaries(getDailyReminderTime(this.context), 7, false);
  }

  /**
   * 明日预告(前一天晚上推送次日课程摘要)。
   * 对齐 Android TomorrowNotifyReceiver: 目标日期 = 触发日 + 1 天;
   * 通知 id 与今日摘要分开, 两条并存。
   */
  private async scheduleTomorrowReminder(): Promise<void> {
    await this.scheduleSummaries(getTomorrowReminderTime(this.context), 22, true);
  }

  private async scheduleSummaries(timeStr: string, fallbackHour: number, isTomorrow: boolean): Promise<void> {
    const parts = timeStr.split(':');
    // 钳制到合法范围 — 对齐 Android scheduleDailyAlarm: 破损 pref("07:60"/负数)不触发异常
    const hourRaw = parseInt(parts[0]);
    const hour = isNaN(hourRaw) ? fallbackHour : Math.max(0, Math.min(23, hourRaw));
    const minuteRaw = parseInt(parts[1]);
    const minute = isNaN(minuteRaw) ? 0 : Math.max(0, Math.min(59, minuteRaw));
    const label: string = isTomorrow ? 'tomorrow reminder' : 'daily reminder';
    try {
      const tables: TimeTableEntity[] = await this.resolveReminderTables();
      // 没有开启提醒的课表时不发摘要, 否则每天收到一条「无课」
      if (tables.length === 0) {
        console.info(`${TAG}: no reminder-enabled table, skip ${label}`);
        return;
      }
      const now: Date = new Date();
      const days: number = isBeforeClassEnabled(this.context) ? SUMMARY_DAYS_SHARED : SUMMARY_DAYS_ALONE;
      let index: number = 0;
      let stopped: boolean = false;
      // 今天已过点就从明天起排, 仍排满 days 条
      for (let offset = 0; index < days && offset <= days; offset++) {
        const fireAt: Date = new Date(
          now.getFullYear(), now.getMonth(), now.getDate() + offset, hour, minute, 0, 0);
        if (fireAt.getTime() <= now.getTime()) continue;
        const slot: number = index;
        index++;
        const targetDate: Date = new Date(
          fireAt.getFullYear(), fireAt.getMonth(), fireAt.getDate() + (isTomorrow ? 1 : 0));
        // 每表独立提醒 + 节假日闸门 — 对齐 Android loadDailyAgenda 的 suppressed 语义:
        // 开启提醒的表逐表过 HolidayReminderPolicy, 全被拦 → 这一天静默不发
        const active: TimeTableEntity[] = [];
        for (const t of tables) {
          if (HolidayReminderPolicy.allowsReminder(this.context, targetDate, t.id)) {
            active.push(t);
          }
        }
        if (active.length === 0) {
          console.info(`${TAG}: ${label} suppressed by holiday policy for ` +
            `${CourseReminderWindow.formatDate(targetDate)}`);
          continue;
        }
        const summary: SummaryNotificationContent =
          await this.buildSummaryContent(active, targetDate, isTomorrow);
        const item: SummaryCalendarItem = new SummaryCalendarItem();
        item.startEpochMs = fireAt.getTime();
        item.title = summary.title;
        item.content = summary.content;
        this.summaryItems.push(item);
        // 系统已拒绝时不再发布, 但余下各天仍要收集, 供系统日历使用
        if (stopped) continue;
        const request: reminderAgentManager.ReminderRequestCalendar = {
          reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
          dateTime: reminderLocalDateTime(fireAt.getTime()),
          ringDuration: 30,
          title: summary.title,
          content: summary.content,
          expiredContent: summary.content,
          notificationId: this.summaryNotificationId(slot, isTomorrow),
          tapDismissed: true,
          wantAgent: this.buildAgendaWantAgent(targetDate)
        };
        stopped = !await this.publishSummary(request, label);
      }
      console.info(`${TAG}: ${label} scheduled at ${hour}:${String(minute).padStart(2, '0')}`);
    } catch (e) {
      this.outcome.failed++;
      console.error(`${TAG}: schedule ${label} failed`, e);
    }
  }

  private summaryNotificationId(slot: number, isTomorrow: boolean): number {
    if (slot === 0) {
      return isTomorrow ? NOTIFY_TOMORROW_DAILY : NOTIFY_DAILY;
    }
    return (isTomorrow ? NOTIFY_TOMORROW_AHEAD_BASE : NOTIFY_DAILY_AHEAD_BASE) + slot;
  }

  /** 发布一条摘要; 返回 false = 后面的也不必再试(通知被关闭或条数已满) */
  private async publishSummary(
    request: reminderAgentManager.ReminderRequestCalendar, label: string
  ): Promise<boolean> {
    try {
      await reminderAgentManager.publishReminder(request);
      this.outcome.published++;
      return true;
    } catch (e) {
      console.error(`${TAG}: publish ${label} failed`, e);
      const code: number = (e as BusinessError).code ?? 0;
      return !this.recordPublishFailure(code);
    }
  }

  /** 记录一次发布失败; 返回 true = 同类失败会一直出现, 应停止继续发布 */
  private recordPublishFailure(code: number): boolean {
    if (code === ERR_REMINDER_LIMIT) {
      this.outcome.quotaSkipped++;
      this.outcome.limitRejected = true;
      return true;
    }
    this.outcome.failed++;
    if (code === ERR_NOTIFICATION_DISABLED) {
      this.outcome.notificationDisabled = true;
      return true;
    }
    return false;
  }

  /**
   * 构造带议程深链的 WantAgent — 对齐 Android DailyAgendaActivity.pendingIntent。
   *
   * uri        = "sleepy://daily-agenda/<yyyy-MM-dd>"  (对齐 DailyAgendaRoute.identity)
   * parameters = { target: 'agenda', agendaDate: '<yyyy-MM-dd>' }
   *              (对齐 Intent 的 EXTRA_DATE + 深链 target)
   *
   * Android 用绝对日期而不是"今天+N", 是为了让旧通知的点击仍然指向那个具体日期
   * (DailyAgendaRoute 注释: "Calendar dates, rather than relative day offsets,
   * keep old notification taps stable")。鸿蒙同样用绝对日期。
   */
  private buildAgendaWantAgent(targetDate: Date): AgendaWantAgent {
    const dateText: string = CourseReminderWindow.formatDate(targetDate);
    const params: Record<string, Object> = {};
    params['target'] = DEEP_LINK_TARGET_AGENDA;
    params[AGENDA_PARAM_DATE] = dateText;
    const agent = new AgendaWantAgent();
    agent.uri = `${AGENDA_URI_PREFIX}${dateText}`;
    agent.parameters = params;
    return agent;
  }

  // ═══════════ 课前提醒(7 天窗口) ═══════════

  /**
   * 排未来 7 天(含今天)的每节课前 N 分钟提醒。
   *
   * 对齐 Android scheduleNext7DaysExactAlarms / resyncBeforeClassLocked:
   *   - 枚举窗口内 7 天, 逐天取课
   *   - 学期范围外的天整段跳过
   *   - 节假日策略不允许的日子不排
   *   - 已过触发点的不排
   *   - 同一次课次只排一条
   */
  async scheduleBeforeClassWindow(): Promise<void> {
    if (!isBeforeClassEnabled(this.context)) return;

    // 先撤掉上次排下的(账本), 保证重排幂等
    const previous: number[] = await this.loadLedger();
    for (const id of previous) {
      try {
        await reminderAgentManager.cancelReminder(id);
      } catch (e) {
        // 已失效的 reminderId 撤不掉是正常的
      }
    }
    await this.saveLedger([]);

    // 每表独立提醒 — 对齐 Android resyncBeforeClassLocked: 逐张开启提醒的表收集
    // 未来槽位(courseId 全局唯一, 跨表通知 id 不冲突); 无可提醒表 → 不排任何课前提醒。
    const tables: TimeTableEntity[] = await this.resolveReminderTables();
    if (tables.length === 0) {
      console.info(`${TAG}: no reminder-enabled table, skip before-class scheduling`);
      return;
    }

    const db = await WidgetTableResolver.ensureDatabase(this.context);
    if (!db) return;

    // 来源标注 — 对齐 Android notificationSourceLabels(enabledTables): 仅多表时有标注
    const rm = this.context.resourceManager;
    const labels: Map<number, string> =
      notificationSourceLabels(tables, rm.getStringByNameSync('agenda_table_unknown'));
    // 流体云单卡严格跟随当前表 — 对齐 Android BeforeClassNotifyReceiver 的
    // isFluid && currentTableId != resolvedTableId → drop; 鸿蒙把触发改在排程时。
    const currentTable: TimeTableEntity | null = await WidgetTableResolver.resolveCurrentTable();
    const currentTableId: number = currentTable === null ? -1 : currentTable.id;

    const minutes: number = getBeforeClassMinutes(this.context);
    const nowMs: number = Date.now();

    const published: number[] = [];
    let suppressed: number = 0;
    const dndEnabled: boolean = ClassDndScheduler.isEnabled(this.context);

    // 候选槽位先收集后发布 — 鸿蒙 reminderAgent 有每应用条数硬上限(见 agentReminderLimit),
    // Android 走 AlarmManager 无此限制, 所以截断必须显式做, 且按 notifyEpochMs 升序保最早。
    const candidates: ReminderSlot[] = [];
    const dndKept: Map<number, boolean> = new Map<number, boolean>();

    for (const table of tables) {
      const allCourses: CourseEntity[] = await db.courseDao.getByTable(table.id);
      const coursesByDow: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
      for (const c of allCourses) {
        if (!coursesByDow.has(c.day)) coursesByDow.set(c.day, []);
        const bucket: CourseEntity[] = coursesByDow.get(c.day) as CourseEntity[];
        bucket.push(c);
      }

      // 每天按日期水合作息节点(组合作息按日期切换) — 对齐 Android hydratedWith(periodTable, date)
      const boundId: number | null = table.periodTableId;
      const period: PeriodTableEntity | null = boundId !== null
        ? await db.periodTableDao.getById(boundId) : null;
      const nodesForDate = (date: Date): NodeTime[] => {
        if (period !== null) {
          const ymd: number = date.getFullYear() * 10000 + (date.getMonth() + 1) * 100 + date.getDate();
          return parseNodes(period.effectiveTimeJson(ymd));
        }
        return parseNodes(table.timeJson);
      };

      // 节假日闸门(与 Android HolidayReminderPolicyAdapter 同一口径, 按表传 tableId)
      const allowDate = (date: Date): boolean => {
        try {
          return HolidayReminderPolicy.allowsReminder(this.context, date, table.id);
        } catch (e) {
          console.error(`${TAG}: holiday policy failed`, e);
          return true;
        }
      };

      // 取课口径 — 对齐 Android BeforeClassEnv.coursesOn(table, date):
      // HolidayTransferOps.coursesForDate (补班日取源日课 / 放假日无课 / fixedDate 单次课),
      // 与提醒页预览、每日摘要正文同一个函数, 保证「预览里写的」和「闹钟排的」是同一批课。
      const tableTransfers: HolidayTransferEntry[] = getHolidayTransfers(this.context, table.id);
      const coursesOn = (date: Date): CourseEntity[] => HolidayTransferOps.coursesForDate(
        CourseReminderWindow.formatDate(date), table.startDate, table.maxWeek, allCourses, tableTransfers);

      // 上课勿扰: 落在上课区间内的提醒推迟到下课(平台差异, 见 ClassDndScheduler 头注释)
      // issue#44: 勿扰窗口走映射口径取课 (补班日覆盖挪来的课, 放假日不排)
      const intervals: ClassInterval[] = dndEnabled
        ? ClassDndScheduler.buildIntervals(this.context, table, allCourses, allowDate, nodesForDate) : [];
      const deferForDnd = (notifyMs: number, classStartMs: number): number => {
        const fireMs: number = ClassDndScheduler.deferredNotifyMs(intervals, notifyMs, classStartMs);
        if (fireMs < 0 && classStartMs > nowMs) suppressed++;
        return fireMs;
      };

      // 推迟在 buildSlots 内部、按当前时刻过滤之前完成: 原始时刻已过但下课未到时重排仍要排上
      const slots: ReminderSlot[] = CourseReminderWindow.buildSlots(
        table, coursesByDow, minutes, nowMs, allowDate, nodesForDate, coursesOn, null, deferForDnd);
      for (const slot of slots) {
        candidates.push(slot);
      }
    }

    // 触发时刻升序 — 与 Android「天按时间顺序遍历, 先到先得 = 最早一次」同口径
    candidates.sort((a: ReminderSlot, b: ReminderSlot): number => a.notifyEpochMs - b.notifyEpochMs);

    // 剩余配额 = 上限(API<=25 30 / API>=26 64) - 本应用已占用的代理提醒条数。
    // 占用含共享同一配额池的全部条目: 今日摘要/明日预告 ALARM + 日历闹钟
    // (CalendarAlarmScheduler) — 只统计本模块会低估占用、导致 publish 连续抛 1700002。
    const occupied: number = await this.countOwnValidReminders();
    let budget: number = Math.max(0, agentReminderLimit() - occupied);
    let quotaHit: number = 0;

    for (const slot of candidates) {
      if (budget <= 0) {
        quotaHit++;
        continue;
      }
      const reminderId: number = await this.publishBeforeClass(
        slot, labels.get(slot.tableId) ?? '', currentTableId);
      if (reminderId > 0) {
        published.push(reminderId);
        budget--;
        continue;
      }
      // publishBeforeClass 内部已区分失败原因: 返回 -2 = 命中 1700002 配额上限,
      // 后续一律不再尝试(保最早已排下的那批); 返回 -1 = 单条被跳过/普通失败, 继续下一条。
      if (reminderId === -2) {
        quotaHit += 1;
        budget = 0;
      }
      // 通知被系统关闭: 每一条都会同样失败, 不再逐条重试
      if (reminderId === -3) {
        break;
      }
    }
    this.outcome.published += published.length;
    this.outcome.quotaSkipped += quotaHit;

    await this.saveLedger(published);
    console.info(`${TAG}: before-class window scheduled: tables=${tables.length}, ` +
      `published=${published.length}, dndSuppressed=${suppressed}, quotaSkipped=${quotaHit}, ` +
      `occupied=${occupied}, windowDays=${REMINDER_WINDOW_DAYS}`);
  }

  /**
   * 本应用当前占用的代理提醒条数 — 用于课前提醒的配额截断。
   * getValidReminders 只返回本应用发布的提醒 (API 9 起可用, 无 201 权限门槛),
   * 故直接取全长即为配额占用: 系统日历闹钟(CalendarAlarmScheduler)与课前提醒
   * 共用同一个配额池 (API<=25 30 条 / API>=26 64 条),
   * 只统计本模块会低估占用、导致 publish 连续抛 1700002。
   * 取不到(权限/接口异常)时按保守值 0 处理: 宁可让 publish 抛 1700002 后停止,
   * 也不要因为统计失败把提醒整段排空。
   */
  private async countOwnValidReminders(): Promise<number> {
    try {
      const reminders: reminderAgentManager.ReminderRequest[] =
        await reminderAgentManager.getValidReminders();
      return reminders.length;
    } catch (e) {
      console.error(`${TAG}: countOwnValidReminders failed`, e);
      return 0;
    }
  }

  /**
   * 排一条课前提醒。
   * 返回 reminderId(>0 已发布, -1 单条跳过或失败, -2 条数已满, -3 应用通知被关闭)。
   */
  private async publishBeforeClass(slot: ReminderSlot, sourceLabel: string, currentTableId: number): Promise<number> {
    const app = this.context;

    // Android BeforeClassNotifyReceiver: 流体云单卡严格跟随当前表 —
    // isFluid && currentTableId != resolvedTableId → 整条不弹; 鸿蒙在排程时判定。
    // 非 fluid(横幅)形态下非当前表的提醒照发, 文本尾带〔表名〕来源标注。
    const fluid: boolean = isBeforeClassFluidEnabled(app);
    const banner: boolean = isBeforeClassBannerEnabled(app);
    if (fluid && currentTableId >= 0 && slot.tableId !== currentTableId) {
      console.info(`${TAG}: skip fluid-mode slot from non-current table ` +
        `${slot.tableId} (current ${currentTableId})`);
      return -1;
    }
    if (!banner && !fluid) return -1;

    const courseName: string = slot.courseName;
    const startTime: string = slot.startTime;
    const roomStr: string = slot.room ? slot.room : STR.notif_room_unknown;
    const teacher: string = slot.teacher ? slot.teacher : '';

    // Android BeforeClassNotifyReceiver.handle: banner 正文 =
    // notif_before_class_compact(startTime|agenda_time_unknown, roomStr) + 〔来源标注〕;
    // 标题恒为 courseName(不区分形态); notif_before_class_text[_with_teacher] 是旧文案, 真源已不用。
    const rm = app.resourceManager;
    const timeStr: string = startTime !== '' ? startTime : rm.getStringByNameSync('agenda_time_unknown');
    let contentText: string = rm.getStringByNameSync('notif_before_class_compact', timeStr, roomStr);
    if (sourceLabel !== '') {
      contentText = `${contentText}〔${sourceLabel}〕`;
    }

    // Android: fluid 文本由 fields 组装 (name,time,room,teacher · 分隔)
    let fluidText: string = courseName;
    if (fluid) {
      const fields: string[] = getBeforeClassFluidFields(app);
      const parts: string[] = [];
      if (fields.indexOf('name') >= 0) parts.push(courseName);
      if (fields.indexOf('time') >= 0) parts.push(startTime);
      if (fields.indexOf('room') >= 0 && slot.room !== '') parts.push(roomStr);
      if (fields.indexOf('teacher') >= 0 && teacher !== '') parts.push(teacher);
      fluidText = (parts.length > 0 ? parts : [courseName]).join('  ·  ');
    }

    try {
      // Android fallback: setContentTitle(courseName) 两形态同; text = fluid ? fluidText : compact
      const request: reminderAgentManager.ReminderRequestCalendar = {
        reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
        dateTime: reminderLocalDateTime(slot.notifyEpochMs),
        ringDuration: 30,
        title: courseName,
        content: fluid ? fluidText : contentText,
        expiredContent: rm.getStringByNameSync('wc_notif_before_class_expired', courseName),
        notificationId: this.beforeClassNotificationId(slot),
        tapDismissed: true,
        // 只打开 app, 不带议程参数 — 对齐 Android openAppIntent(context)
        wantAgent: new ReminderWantAgent()
      };
      const reminderId: number = await reminderAgentManager.publishReminder(request);
      return reminderId;
    } catch (e) {
      const code: number = (e as BusinessError).code ?? 0;
      if (code === ERR_REMINDER_LIMIT) {
        console.warn(`${TAG}: reminder quota exhausted at ${slot.courseName}, stop scheduling`);
        this.outcome.limitRejected = true;
        return -2;
      }
      console.warn(`${TAG}: failed to schedule before-class reminder for ${slot.courseName}`, e);
      return this.recordPublishFailure(code) ? -3 : -1;
    }
  }

  /**
   * 课前提醒通知 id —— 稳定唯一映射。
   *
   * Android 规则: requestCode = NOTIFY_BEFORE_CLASS_BASE(2000) + course.id,
   *   同一课程共用一个 requestCode, 后排的闹钟原地覆盖先排的(每课程只保留最早一次)。
   *
   * 鸿蒙规则: reminderAgent 的 notificationId 是"通知本身"的 id, 同 id 互相覆盖;
   *   而我们要的是同一课程的每一次课都独立成一条通知, 所以 id 必须带上课次信息。
   *
   * 映射方式: notificationId = 2000 + hash(tableId | courseId | dateKey) % 900000,
   *   其中 hash 是 FNV-1a 32 位。同一课次在多次重排之间算出同一个 id(稳定),
   *   不同课次几乎必然不同(900000 个槽位)。
   */
  private beforeClassNotificationId(slot: ReminderSlot): number {
    const key: string = `${slot.tableId}|${slot.courseId}|${slot.dateKey}`;
    return NOTIFY_BEFORE_CLASS_BASE +
      (CourseNotificationScheduler.stableHash(key) % BEFORE_CLASS_ID_SPACE);
  }

  /** FNV-1a 32 位哈希 — 稳定、无依赖、跨进程一致 */
  private static stableHash(text: string): number {
    let hash: number = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      hash = hash ^ text.charCodeAt(i);
      // 32 位乘法用 Math.imul 保持一致
      hash = Math.imul(hash, 0x01000193) >>> 0;
    }
    return hash >>> 0;
  }

  // ═══════════ 账本 ═══════════

  /**
   * 已排提醒的 reminderId 账本。
   * 重排时先撤旧的, 保证幂等(Android 用 armedCodes 账本做同一件事)。
   */
  private async loadLedger(): Promise<number[]> {
    try {
      const prefs = preferences.getPreferencesSync(this.context, { name: LEDGER_FILE });
      const raw = PrefsMirror.resolve<string>(LEDGER_FILE, LEDGER_KEY,
        prefs.getSync(LEDGER_KEY, '[]') as string, '[]');
      const arr: number[] = [];
      const parsed: number[] = JSON.parse(raw) as number[];
      for (const id of parsed) {
        if (!isNaN(id)) arr.push(id);
      }
      return arr;
    } catch (e) {
      console.error(`${TAG}: loadLedger failed`, e);
      return [];
    }
  }

  private async saveLedger(ids: number[]): Promise<void> {
    PrefsMirror.set(LEDGER_FILE, LEDGER_KEY, JSON.stringify(ids));
    try {
      const prefs = preferences.getPreferencesSync(this.context, { name: LEDGER_FILE });
      prefs.putSync(LEDGER_KEY, JSON.stringify(ids));
      persistPrefs(prefs, TAG);
    } catch (e) {
      console.error(`${TAG}: saveLedger failed`, e);
    }
  }
}

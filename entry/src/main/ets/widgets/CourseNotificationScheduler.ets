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
 *   4. 上课勿扰: 按 ClassDndScheduler 判定, 落在上课区间内的提醒不排。
 *   5. 重排幂等: 本地账本记录已排的 reminderId, 重排时先撤旧的再排新的。
 *
 * HarmonyOS 用 reminderAgentManager 代替 AlarmManager:
 *   定时器提醒 = REMINDER_TYPE_TIMER (triggerTimeInSeconds, 一次性)
 *   每日重复   = REMINDER_TYPE_ALARM (hour/minute/daysOfWeek)
 *   API 查证: /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.reminderAgentManager.d.ts
 *     - publishReminder(reminderReq: ReminderRequest): Promise<number>
 *     - cancelReminder(reminderId: number): Promise<void>
 *     - getAllValidReminders(): Promise<Array<ReminderInfo>>(ReminderInfo 带 reminderId)
 *     - ReminderRequestTimer.triggerTimeInSeconds / ReminderRequestAlarm.hour|minute|daysOfWeek
 *     - ReminderRequest.notificationId / title / content / expiredContent / wantAgent / tapDismissed / ringDuration
 */

import reminderAgentManager from '@ohos.reminderAgentManager';
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { CourseEntity, NodeTime, TimeTableEntity, parseNodes } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { STR, initStr } from './WidgetData';
import {
  isBeforeClassFluidEnabled, isBeforeClassBannerEnabled, getBeforeClassFluidFields,
  isBeforeClassEnabled, getBeforeClassMinutes, isDailyReminderEnabled,
  getDailyReminderTime, isReminderEnabled
} from '../utils/AppPrefs';
import { isTomorrowReminderEnabled, getTomorrowReminderTime, isTodayReminderEnabled } from '../utils/ReminderPrefs';
import { WidgetTableResolver } from './WidgetTableResolver';
import { coursesForDate, courseStartTime } from './ReminderPreview';
import { CourseReminderWindow, ReminderSlot, REMINDER_WINDOW_DAYS } from './CourseReminderWindow';
import { HolidayReminderPolicy } from './HolidayReminderPolicy';
import { ClassDndScheduler, ClassInterval } from './ClassDndScheduler';
import {
  DEEP_LINK_TARGET_AGENDA, AGENDA_PARAM_DATE, AGENDA_URI_PREFIX
} from '../entryability/CardDeepLink';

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

/** 每日重复提醒 — 对齐 SDK ReminderRequestAlarm */
class DailyAlarmRequest {
  reminderType: reminderAgentManager.ReminderType = reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM;
  hour: number = 0;
  minute: number = 0;
  daysOfWeek: number[] = [];
  ringDuration: number = 30;
  title: string = '';
  content: string = '';
  notificationId: number = 0;
  tapDismissed: boolean = true;
  expiredContent: string = '';
  wantAgent: AgendaWantAgent = new AgendaWantAgent();
}

/** 一次性定时提醒 — 对齐 SDK ReminderRequestTimer */
class BeforeClassTimerRequest {
  reminderType: reminderAgentManager.ReminderType = reminderAgentManager.ReminderType.REMINDER_TYPE_TIMER;
  triggerTimeInSeconds: number = 0;
  ringDuration: number = 30;
  title: string = '';
  content: string = '';
  expiredContent: string = '';
  notificationId: number = 0;
  tapDismissed: boolean = true;
  /**
   * 课前提醒的 wantAgent — 对齐 Android BeforeClassNotifyReceiver 的
   * setContentIntent(openAppIntent(context)): 只打开 app, 不带议程参数。
   */
  wantAgent: ReminderWantAgent = new ReminderWantAgent();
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

  constructor(context: Context) {
    this.context = context;
  }

  /**
   * 调度所有通知。
   * 原 Kotlin: scheduleAll()
   */
  async scheduleAll(): Promise<void> {
    // 六语言支持: 排程前先载入当前语言的字符串资源 (STR 字段 + 通知文案)
    initStr(this.context);
    await this.cancelAll();

    if (!isReminderEnabled(this.context)) return;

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
  }

  /**
   * 取消所有通知。
   * 原 Kotlin: cancelAll()
   */
  async cancelAll(): Promise<void> {
    try {
      const reminders = await reminderAgentManager.getAllValidReminders();
      for (const r of reminders) {
        // 只撤本模块名下的通知 — 所有权按 notificationId 判:
        // 每日摘要 1001 / 明日预告 1002 / 课前段 [2000, 902000);
        // 日历闹钟段 [5000000, 5900000) 与未知条目不得误伤 (2026-11-30 归因修复)
        // notificationId 在 SDK 类型上是可选字段(number | undefined), 无值视为非本模块
        const nid: number = r.reminderReq.notificationId ?? -1;
        const mine: boolean = nid === NOTIFY_DAILY || nid === NOTIFY_TOMORROW_DAILY ||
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
  private async buildSummaryContent(targetDate: Date, isTomorrow: boolean): Promise<SummaryNotificationContent> {
    const result: SummaryNotificationContent = new SummaryNotificationContent();
    const rm = this.context.resourceManager;
    try {
      const table: TimeTableEntity | null = await WidgetTableResolver.resolveCurrentTable();
      const db: SleepyDatabase | null = SleepyDatabase.getInstance();
      if (table === null || db === null) {
        return this.buildNoCourseContent(isTomorrow);
      }
      const nodes: NodeTime[] = parseNodes(table.timeJson);
      const all: CourseEntity[] = await db.courseDao.getByTable(table.id);
      // 与提醒页预览走同一个取课函数, 保证"预览里写的"和"通知里发的"是同一批课。
      const visible: CourseEntity[] = coursesForDate(targetDate, table, all, nodes);
      if (visible.length === 0) {
        return this.buildNoCourseContent(isTomorrow);
      }
      const first: CourseEntity = visible[0];
      const startTime: string = courseStartTime(first, nodes);
      const unknownTime: string = rm.getStringByNameSync('agenda_time_unknown');
      const room: string = first.room.trim() === '' ? rm.getStringByNameSync('notif_room_unknown') : first.room;
      const line: string = `${startTime === '' ? unknownTime : startTime} · ${first.courseName} · ${room}`;
      result.title = rm.getStringByNameSync(isTomorrow ? 'notif_tomorrow_title' : 'notif_daily_title', visible.length);
      result.content = rm.getStringByNameSync('agenda_first', line);
      return result;
    } catch (e) {
      console.error(`${TAG}: buildSummaryContent failed`, e);
      result.title = STR.notif_channel_daily;
      result.content = STR.notif_channel_daily_desc;
      return result;
    }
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
   * 每日提醒(今日摘要)。
   * 原 Kotlin: scheduleDaily() — 内容在触发时由 DailyNotifyReceiver 动态生成。
   * 鸿蒙无触发回调, 改为调度时预计算当天动态内容。
   *
   * 点击行为对齐 Android:
   *   Android 每日摘要通知的 contentIntent = DailyAgendaActivity.pendingIntent(context, targetDate)
   *   鸿蒙 wantAgent 带 uri + parameters, 点击后进 EntryAbility → 深链 → 议程页
   */
  private async scheduleDaily(): Promise<void> {
    const timeStr = getDailyReminderTime(this.context);
    const parts = timeStr.split(':');
    const hourRaw = parseInt(parts[0]);
    const hour = isNaN(hourRaw) ? 7 : hourRaw;
    const minuteRaw = parseInt(parts[1]);
    const minute = isNaN(minuteRaw) ? 0 : minuteRaw;

    try {
      // 目标日期 = 今天 — 对齐 Android DailyNotifyReceiver 的 LocalDate.now(AppClock)。
      // 正文与深链日期共用同一个 Date 实例, 保证"正文说的那天"和"点开的议程那天"一致。
      const targetDate: Date = new Date();
      // 节假日闸门 — 对齐 Android sendScheduleSummary 的 loaded.suppressed 提前返回
      // (DailyNotifyReceiver 与 TomorrowNotifyReceiver 共用该函数, 闸门对今日摘要与
      // 明日预告都生效): 排程时刻预判, 与明日预告同口径, 目标日期 = 今天。
      const gateTable = await WidgetTableResolver.resolveCurrentTable();
      if (gateTable !== null && !HolidayReminderPolicy.allowsReminder(this.context, targetDate)) {
        console.info(`${TAG}: daily reminder suppressed by holiday policy for ` +
          `${CourseReminderWindow.formatDate(targetDate)}`);
        return;
      }
      const summary: SummaryNotificationContent = await this.buildSummaryContent(targetDate, false);
      const request = new DailyAlarmRequest();
      request.hour = hour;
      request.minute = minute;
      request.daysOfWeek = [1, 2, 3, 4, 5, 6, 7];
      request.ringDuration = 30;
      // 标题对齐 Android: notif_daily_title(条数) / notif_daily_title_no_course;
      // STR.notif_channel_daily 语义是渠道名(wc_notif_channel_daily), 不再当通知标题用
      request.title = summary.title;
      request.content = summary.content;
      request.notificationId = NOTIFY_DAILY;
      request.expiredContent = summary.content;
      request.wantAgent = this.buildAgendaWantAgent(targetDate);
      await reminderAgentManager.publishReminder(request);
      console.info(`${TAG}: daily reminder scheduled at ${hour}:${String(minute).padStart(2, '0')} content="${summary.content}"`);
    } catch (e) {
      console.error(`${TAG}: scheduleDaily failed`, e);
    }
  }

  /**
   * 明日预告提醒(前一天晚上推送明日课程摘要)。
   *
   * 对齐 Android 真源:
   *   widget/notification/CourseNotificationScheduler.kt
   *     - 第 200-207 行 scheduleTomorrowReminder(): 用明日预告时间排一个
   *       每天重复的闹钟(AlarmManager.INTERVAL_DAY)
   *     - 第 609-627 行 TomorrowNotifyReceiver: 触发时 targetDate =
   *       LocalDate.now(AppClock).plusDays(1), 正文用 sendScheduleSummary 的
   *       明日分支(notif_tomorrow_title / notif_tomorrow_text_no_course)
   *     - 通知 id = NOTIFY_TOMORROW_DAILY = 1002, 与今日摘要的 1001 并存
   *
   * 平台差异(鸿蒙 reminderAgent 没有触发回调):
   *   Android 在闹钟触发时现算明天的课; 鸿蒙只能在排程时预计算内容。
   *   排程形态与 Android 一致(每天重复), 内容在每次重排(启动/回前台/改设置)时刷新。
   *   为了让"下一次触发"看到的是正确的明天, 目标日期取"下一次触发日 + 1 天"。
   */
  private async scheduleTomorrowReminder(): Promise<void> {
    const timeStr = getTomorrowReminderTime(this.context);
    const parts = timeStr.split(':');
    const hourRaw = parseInt(parts[0]);
    // 兜底 22:00 — 对齐 Android scheduleTomorrowReminder 的 fallbackHour = 22
    const hour = isNaN(hourRaw) ? 22 : Math.max(0, Math.min(23, hourRaw));
    const minuteRaw = parseInt(parts[1]);
    const minute = isNaN(minuteRaw) ? 0 : Math.max(0, Math.min(59, minuteRaw));

    try {
      // 下一次触发日: 今天还没到点 → 今天; 已过点 → 明天。
      const now: Date = new Date();
      const today: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate());
      const notYet: boolean = now.getHours() < hour ||
        (now.getHours() === hour && now.getMinutes() < minute);
      const nextFiring: Date = new Date(today.getTime());
      if (!notYet) nextFiring.setDate(nextFiring.getDate() + 1);
      // 目标日期 = 下一次触发日的次日 — 对齐 Android TomorrowNotifyReceiver 的
      // LocalDate.now(AppClock).plusDays(1)(在触发那一刻算的"明天")。
      const targetDate: Date = new Date(nextFiring.getTime());
      targetDate.setDate(targetDate.getDate() + 1);

      // 节假日闸门 — 对齐 Android sendScheduleSummary 的 loaded.suppressed 提前返回
      // (DailyAgendaLoader: enabledTables 非空且全部 allowReminder=false → suppressed → 不发通知)。
      // Android 在触发时刻判定; 鸿蒙没有触发回调, 在排程时刻预判同一条件:
      // 当前课表存在且目标日期(下一次触发日的次日)被 HolidayReminderPolicy 判定为
      // 不允许提醒(法定节假日/调休放假日按子开关、普通周末按子开关)时, 不发布这条明日预告。
      // 闹钟本体是每天重复的, 下一次 app 启动/回前台/改设置的重排会按新目标日期重新判定。
      const gateTable = await WidgetTableResolver.resolveCurrentTable();
      if (gateTable !== null && !HolidayReminderPolicy.allowsReminder(this.context, targetDate)) {
        console.info(`${TAG}: tomorrow reminder suppressed by holiday policy for ` +
          `${CourseReminderWindow.formatDate(targetDate)}`);
        return;
      }

      const summary: SummaryNotificationContent = await this.buildSummaryContent(targetDate, true);
      const request = new DailyAlarmRequest();
      request.hour = hour;
      request.minute = minute;
      request.daysOfWeek = [1, 2, 3, 4, 5, 6, 7];
      request.ringDuration = 30;
      // 标题对齐 Android 明日分支: notif_tomorrow_title(条数) /
      // notif_tomorrow_title_no_course, 不再复用设置开关文案 reminder_tomorrow_toggle_title
      request.title = summary.title;
      request.content = summary.content;
      request.notificationId = NOTIFY_TOMORROW_DAILY;
      request.expiredContent = summary.content;
      request.wantAgent = this.buildAgendaWantAgent(targetDate);
      await reminderAgentManager.publishReminder(request);
      console.info(`${TAG}: tomorrow reminder scheduled at ${hour}:${String(minute).padStart(2, '0')} ` +
        `target=${CourseReminderWindow.formatDate(targetDate)} content="${summary.content}"`);
    } catch (e) {
      console.error(`${TAG}: scheduleTomorrowReminder failed`, e);
    }
  }

  /**
   * 构造带议程深链的 WantAgent — 对齐 Android DailyAgendaActivity.pendingIntent。
   *
   * uri        = "sleepy://daily-agenda/<yyyy-MM-dd>"  (对齐 DailyAgendaRoute.identity)
   * parameters = { target: 'agenda', agendaDate: '<yyyy-MM-dd>' }
   *              (对齐 Intent 的 EXTRA_DATE + 深链 target)
   *
   * 日期用调度当天的"今天"。Android 侧每日摘要通知在触发时刻才算出 targetDate,
   * 鸿蒙没有触发回调, 只能在排程时算好; 排程在每次 app 启动/回前台时重跑,
   * 所以日期会随重排刷新到当天。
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

    const table = await WidgetTableResolver.resolveCurrentTable();
    if (!table) {
      console.info(`${TAG}: no table, skip before-class scheduling`);
      return;
    }

    const db = SleepyDatabase.getInstance();
    if (!db) return;

    const allCourses: CourseEntity[] = await db.courseDao.getByTable(table.id);
    const coursesByDow: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
    for (const c of allCourses) {
      if (!coursesByDow.has(c.day)) coursesByDow.set(c.day, []);
      const bucket: CourseEntity[] = coursesByDow.get(c.day) as CourseEntity[];
      bucket.push(c);
    }

    const minutes: number = getBeforeClassMinutes(this.context);
    const nowMs: number = Date.now();

    // 节假日闸门(与 Android HolidayReminderPolicyAdapter 同一口径)
    const allowDate = (date: Date): boolean => {
      try {
        return HolidayReminderPolicy.allowsReminder(this.context, date);
      } catch (e) {
        console.error(`${TAG}: holiday policy failed`, e);
        return true;
      }
    };

    const slots: ReminderSlot[] = CourseReminderWindow.buildSlots(
      table, coursesByDow, minutes, nowMs, allowDate);

    // 上课勿扰: 落在上课区间内的提醒不排(平台差异, 见 ClassDndScheduler 头注释)
    const dndEnabled: boolean = ClassDndScheduler.isEnabled(this.context);
    let intervals: ClassInterval[] = [];
    if (dndEnabled) {
      // issue#44: 勿扰窗口走映射口径取课 (补班日覆盖挪来的课, 放假日不排)
      intervals = ClassDndScheduler.buildIntervals(this.context, table, allCourses, allowDate);
    }

    const published: number[] = [];
    let suppressed: number = 0;

    for (const slot of slots) {
      if (dndEnabled && ClassDndScheduler.isSuppressed(intervals, slot.notifyEpochMs)) {
        suppressed++;
        continue;
      }
      const reminderId: number = await this.publishBeforeClass(slot);
      if (reminderId > 0) published.push(reminderId);
    }

    await this.saveLedger(published);
    console.info(`${TAG}: before-class window scheduled: slots=${slots.length}, ` +
      `published=${published.length}, dndSuppressed=${suppressed}, ` +
      `windowDays=${REMINDER_WINDOW_DAYS}`);
  }

  /**
   * 排一条课前提醒。
   * 返回 reminderId(>0 表示已发布, -1 表示失败)。
   */
  private async publishBeforeClass(slot: ReminderSlot): Promise<number> {
    const app = this.context;

    // Android line 420: banner / fluid 两个形态都关 → 不排
    const fluid: boolean = isBeforeClassFluidEnabled(app);
    const banner: boolean = isBeforeClassBannerEnabled(app);
    if (!banner && !fluid) return -1;

    const courseName: string = slot.courseName;
    const startTime: string = slot.startTime;
    const roomStr: string = slot.room ? slot.room : STR.notif_room_unknown;
    const teacher: string = slot.teacher ? slot.teacher : '';

    // Android: banner 标准通知文本 (Android 同名资源 notif_before_class_text[_with_teacher])
    const rm = app.resourceManager;
    let contentText: string;
    if (teacher === '') {
      contentText = rm.getStringByNameSync('notif_before_class_text', courseName, startTime, roomStr);
    } else {
      contentText = rm.getStringByNameSync('notif_before_class_text_with_teacher', courseName, startTime, roomStr, teacher);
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
      const request = new BeforeClassTimerRequest();
      request.triggerTimeInSeconds = Math.floor(slot.notifyEpochMs / 1000);
      request.ringDuration = 30;
      // Android line 472-473: fluid → title=courseName, text=fluidText; banner → title=固定, text=正文
      request.title = fluid ? courseName : STR.notif_before_class_title;
      request.content = fluid ? fluidText : contentText;
      request.expiredContent = rm.getStringByNameSync('wc_notif_before_class_expired', courseName);
      request.notificationId = this.beforeClassNotificationId(slot);
      const reminderId: number = await reminderAgentManager.publishReminder(request);
      return reminderId;
    } catch (e) {
      console.warn(`${TAG}: failed to schedule before-class reminder for ${slot.courseName}`, e);
      return -1;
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
      const raw = prefs.getSync(LEDGER_KEY, '[]') as string;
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
    try {
      const prefs = preferences.getPreferencesSync(this.context, { name: LEDGER_FILE });
      prefs.putSync(LEDGER_KEY, JSON.stringify(ids));
      prefs.flush();
    } catch (e) {
      console.error(`${TAG}: saveLedger failed`, e);
    }
  }
}

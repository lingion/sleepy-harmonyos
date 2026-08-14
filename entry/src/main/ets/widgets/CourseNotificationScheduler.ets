/**
 * CourseNotificationScheduler — 完整翻译 CourseNotificationScheduler.kt
 * 课程通知调度器 — 支持每日提醒 + 每节课前提醒。
 *
 * 每日提醒：在用户指定时间发送今日课程摘要。
 * 课前提醒：每天凌晨调度当天每节课前 N 分钟的通知。
 *
 * HarmonyOS 使用 @ohos.reminderAgentManager 代替 AlarmManager
 * 使用 @ohos.notificationManager 代替 NotificationCompat
 */

import reminderAgentManager from '@ohos.reminderAgentManager';
import { CourseEntity, TimeTableEntity, parseNodes, courseTimeString } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import {
  STR, AppPrefs, todayDate, parseDate, dayOfWeek,
  currentWeek, todayDayOfWeek
} from './WidgetData';
import {
  isBeforeClassFluidEnabled, isBeforeClassBannerEnabled, getBeforeClassFluidFields
} from '../utils/AppPrefs';
import { WidgetTableResolver } from './WidgetTableResolver';

const TAG = 'CourseNotificationScheduler';

// 通知渠道常量
const CHANNEL_DAILY = 'sleepy_daily';
const CHANNEL_BEFORE_CLASS = 'sleepy_before_class';
const NOTIFY_DAILY = 1001;
class WantAgentInfo {
  pkgName: string = 'com.lingion.sleepy';
  abilityName: string = 'MainAbility';
}

class AlarmRequest {
  reminderType: reminderAgentManager.ReminderType = reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM;
  hour: number = 0;
  minute: number = 0;
  daysOfWeek: number[] = [];
  ringDuration: number = 30;
  title: string = '';
  content: string = '';
  wantAgent: WantAgentInfo = new WantAgentInfo();
  notificationId: number = 0;
  // For REMINDER_TYPE_TIMER (one-shot): seconds since epoch
  triggerTimeInSeconds: number = 0;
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
    await this.cancelAll();

    if (!AppPrefs.isReminderEnabled(this.context)) return;

    if (AppPrefs.isDailyReminderEnabled(this.context)) {
      await this.scheduleDaily();
    }
    if (AppPrefs.isBeforeClassEnabled(this.context)) {
      await this.scheduleBeforeClassDaily();
    }
  }

  /**
   * 取消所有通知。
   * 原 Kotlin: cancelAll()
   */
  async cancelAll(): Promise<void> {
    try {
      // 取消所有 reminderAgent 的定时提醒
      const reminders = await reminderAgentManager.getAllValidReminders();
      for (const r of reminders) {
        try {
          await reminderAgentManager.cancelReminder(r.reminderId);
        } catch (error) {
          console.error(`${TAG}: cancel reminder ${r.reminderId} failed`, error);
          // Continue canceling remaining reminders instead of aborting
        }
      }
      console.info(`${TAG}: all reminders cancelled`);
    } catch (e) {
      console.error(`${TAG}: cancelAll failed`, e);
    }
  }

  // ═══════════ 每日提醒 ═══════════

  /**
   * 构建今日每日提醒的动态内容。
   * 复刻 Android DailyNotifyReceiver: 查当天课表生成
   *   有课: "今日 X 号 您有 N 节课 第一节课 <课名> 于 HH:mm 在 <教室> 上课"
   *   无课: "今日 X 号 今日无课"
   *
   * 鸿蒙 reminderAgent 触发时不执行代码(无 BroadcastReceiver 回调),
   * 因此在调度时刻预计算当天内容; EntryAbility.onForeground 每次 reschedule
   * 会让用户每天打开 app 时内容刷新为当天实际课程。
   */
  private async buildDailyContent(): Promise<string> {
    try {
      const table = await WidgetTableResolver.resolveCurrentTable();
      if (!table) return '今日还没有课表，快去创建吧';

      const today = new Date();
      const dow = todayDayOfWeek(today);
      const week = currentWeek(table.startDate, today);

      const db = SleepyDatabase.getInstance();
      if (!db) return '今日还没有课表，快去创建吧';

      const all = await db.courseDao.getByTableAndDayOnce(table.id, dow);
      const visible = all.filter((c: CourseEntity) => c.inWeek(week))
        .sort((a: CourseEntity, b: CourseEntity) => a.startNode - b.startNode);

      const dayOfMonth: number = today.getDate();
      if (visible.length === 0) {
        return `今日 ${dayOfMonth} 号 今日无课`;
      }

      const first = visible[0];
      const nodes = parseNodes(table.timeJson);
      // 取第一节课开始时间 (优先 ownTime, 否则按节次查 timeJson)
      let startTime: string = first.startTime;
      if (!first.ownTime || !startTime) {
        const node = nodes.find(n => n.node === first.startNode);
        startTime = node ? node.start : '';
      }
      const parts: string[] = [`今日 ${dayOfMonth} 号 您有 ${visible.length} 节课`];
      if (startTime) {
        parts.push(`第一节 ${first.courseName} 于 ${startTime}`);
        if (first.room) parts.push(`在 ${first.room}`);
        parts.push('上课');
      }
      return parts.join(' ');
    } catch (e) {
      console.error(`${TAG}: buildDailyContent failed`, e);
      return STR.notif_channel_daily_desc;
    }
  }

  /**
   * 每日提醒。
   * 原 Kotlin: scheduleDaily() — 内容在触发时由 DailyNotifyReceiver 动态生成。
   * 鸿蒙无触发回调, 改为调度时预计算当天动态内容。
   */
  private async scheduleDaily(): Promise<void> {
    const timeStr = AppPrefs.getDailyReminderTime(this.context);
    const parts = timeStr.split(':');
    const hourRaw = parseInt(parts[0]);
    const hour = isNaN(hourRaw) ? 7 : hourRaw;
    const minuteRaw = parseInt(parts[1]);
    const minute = isNaN(minuteRaw) ? 0 : minuteRaw;

    try {
      const content = await this.buildDailyContent();
      const reminder = new AlarmRequest();
      reminder.hour = hour;
      reminder.minute = minute;
      reminder.daysOfWeek = [1, 2, 3, 4, 5, 6, 7];
      reminder.ringDuration = 30;
      reminder.title = STR.notif_channel_daily;
      reminder.content = content;
      reminder.notificationId = NOTIFY_DAILY;
      await reminderAgentManager.publishReminder(reminder);
      console.info(`${TAG}: daily reminder scheduled at ${hour}:${String(minute).padStart(2, '0')} content="${content}"`);
    } catch (e) {
      console.error(`${TAG}: scheduleDaily failed`, e);
      throw new Error('每日提醒调度失败');
    }
  }

  // ═══════════ 课前提醒调度器 ═══════════

  /**
   * 每天 00:05 触发的课前提醒调度。
   * 原 Kotlin: scheduleBeforeClassDaily()
   */
  private async scheduleBeforeClassDaily(): Promise<void> {
    try {
      const reminder = new AlarmRequest();
      reminder.hour = 0;
      reminder.minute = 5;
      reminder.daysOfWeek = [1, 2, 3, 4, 5, 6, 7];
      reminder.ringDuration = 10;
      reminder.title = '课程调度';
      reminder.content = '每日课前提醒调度';
      reminder.notificationId = 1002;
      await reminderAgentManager.publishReminder(reminder);
      console.info(`${TAG}: before-class daily scheduler set at 00:05`);
    } catch (e) {
      console.error(`${TAG}: scheduleBeforeClassDaily failed`, e);
      throw new Error('课前提醒调度失败');
    }

    // 立即调度今天的课前提醒
    await this.scheduleTodayBeforeClassAlarms();
  }

  /**
   * 查询今天的课程并调度每节课前 N 分钟的提醒。
   * 原 Kotlin: scheduleTodayBeforeClassAlarms()
   */
  async scheduleTodayBeforeClassAlarms(): Promise<void> {
    const app = this.context;
    if (!AppPrefs.isBeforeClassEnabled(app)) return;

    const minutes = AppPrefs.getBeforeClassMinutes(app);
    const today = new Date();
    const dow = todayDayOfWeek(today);

    const table = await WidgetTableResolver.resolveCurrentTable();
    if (!table) return;

    const week = currentWeek(table.startDate, today);
    const db = SleepyDatabase.getInstance();
    if (!db) return;

    const allCourses = await db.courseDao.getByTableAndDayOnce(table.id, dow);
    const visible = allCourses.filter(c => c.inWeek(week)).sort((a, b) => a.startNode - b.startNode);

    const nodes = parseNodes(table.timeJson);
    const now = Date.now();

    for (let index = 0; index < visible.length; index++) {
      const course = visible[index];

      // 获取开始时间
      let startTimeStr: string | null = null;
      if (course.ownTime && course.startTime) {
        startTimeStr = course.startTime;
      } else {
        const node = nodes.find(n => n.node === course.startNode);
        if (node) {
          const timeParts: string[] = node.start.split(':');
          const h: number = Number(timeParts[0]);
          const m: number = Number(timeParts[1]);
          startTimeStr = `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
        }
      }
      if (!startTimeStr) continue;

      const timeParts: string[] = startTimeStr.split(':');
      const h: number = Number(timeParts[0]);
      const m: number = Number(timeParts[1]);
      const classStart = new Date(today.getFullYear(), today.getMonth(), today.getDate(), h, m);
      const notifyTime = new Date(classStart.getTime() - minutes * 60 * 1000);

      // 只调度未来的提醒
      if (notifyTime.getTime() <= now) continue;

      try {
        // ── 忠实翻译 Android BeforeClassNotifyReceiver (line 418-446) ──
        const fluid: boolean = isBeforeClassFluidEnabled(app);
        const banner: boolean = isBeforeClassBannerEnabled(app);
        // Android line 420: if (!banner && !fluid) return
        if (!banner && !fluid) continue;

        const courseName: string = course.courseName;
        const startTime: string = startTimeStr;
        const roomStr: string = course.room ? course.room : '未知教室';
        const teacher: string = course.teacher ? course.teacher : '';

        // Android: banner 标准通知文本
        let contentText: string;
        if (teacher === '') {
          contentText = `下节课 ${courseName} 于 ${startTime} 在 ${roomStr} 上课`;
        } else {
          contentText = `下节课 ${courseName} 于 ${startTime} 在 ${roomStr} 上课，老师：${teacher}`;
        }

        // Android: fluid 文本由 fields 组装 (name,time,room,teacher · 分隔)
        let fluidText: string = courseName;
        if (fluid) {
          const fields: string[] = getBeforeClassFluidFields(app);
          const parts: string[] = [];
          if (fields.indexOf('name') >= 0) parts.push(courseName);
          if (fields.indexOf('time') >= 0) parts.push(startTime);
          if (fields.indexOf('room') >= 0 && course.room !== '') parts.push(roomStr);
          if (fields.indexOf('teacher') >= 0 && teacher !== '') parts.push(teacher);
          fluidText = (parts.length > 0 ? parts : [courseName]).join('  ·  ');
        }

        // One-shot timer alarm (matching Android alarmManager.set() — NOT repeating)
        const reminder = new AlarmRequest();
        reminder.reminderType = reminderAgentManager.ReminderType.REMINDER_TYPE_TIMER;
        reminder.triggerTimeInSeconds = Math.floor(notifyTime.getTime() / 1000);
        reminder.ringDuration = 30;
        // Android line 472-473: fluid → title=courseName, text=fluidText; banner → title=固定, text=正文
        if (fluid) {
          reminder.title = courseName;
          reminder.content = fluidText;
        } else {
          reminder.title = STR.notif_before_class_title;
          reminder.content = contentText;
        }
        // Android uses single NOTIFY_BEFORE_CLASS_BASE (2000) for all — notifications replace
        reminder.notificationId = 2000;
        await reminderAgentManager.publishReminder(reminder);
      } catch (e) {
        console.warn(`${TAG}: failed to schedule alarm for ${course.courseName}`, e);
      }
    }
    console.info(`${TAG}: scheduled ${visible.length} before-class alarms for today`);
  }
}
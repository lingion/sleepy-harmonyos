/**
 * 每日摘要与明日预告的系统日历提醒。
 *
 * 手机上的普通应用没有代理提醒权益时 publishReminder 一律失败, 摘要只能借系统日历响。
 * 事件写在应用自建的独立日历里, 不与用户的日历和「导入课程」写入的事件混放, 因此可以整体对账。
 * 只在用户于提醒页主动启用后写入。
 */
import { calendarManager } from '@kit.CalendarKit';
import { common } from '@kit.AbilityKit';
import { hasCalendarPermissions } from './SystemCalendarManager';

const TAG: string = 'SummaryCalendarReminder';
const ACCOUNT_NAME: string = 'SleepyDailySummary';
/** 事件时长; 零时长事件在日历里不可见 */
const EVENT_DURATION_MS: number = 5 * 60 * 1000;
/** 已响过的事件保留一天: 立即删除会把还没看的提醒一起撤掉 */
const KEEP_PAST_MS: number = 24 * 60 * 60 * 1000;

export class SummaryCalendarItem {
  id: number = 0;
  startEpochMs: number = 0;
  title: string = '';
  content: string = '';
}

export class SummaryCalendarPlan {
  removeIds: number[] = [];
  add: SummaryCalendarItem[] = [];
}

/** 对账: 内容没变的事件原样保留, 多余的删除, 缺少的补上 */
export function planSummaryCalendar(
  existing: SummaryCalendarItem[], wanted: SummaryCalendarItem[], nowMs: number
): SummaryCalendarPlan {
  const plan: SummaryCalendarPlan = new SummaryCalendarPlan();
  const kept: Set<string> = new Set<string>();
  const wantedKeys: Set<string> = new Set<string>();
  for (const item of wanted) {
    wantedKeys.add(`${item.startEpochMs}|${item.title}|${item.content}`);
  }
  for (const item of existing) {
    const key: string = `${item.startEpochMs}|${item.title}|${item.content}`;
    if (item.startEpochMs <= nowMs) {
      if (nowMs - item.startEpochMs > KEEP_PAST_MS) plan.removeIds.push(item.id);
    } else if (wantedKeys.has(key) && !kept.has(key)) {
      kept.add(key);
    } else {
      plan.removeIds.push(item.id);
    }
  }
  for (const item of wanted) {
    if (!kept.has(`${item.startEpochMs}|${item.title}|${item.content}`)) plan.add.push(item);
  }
  return plan;
}

/** 把日历对账到 wanted; 空数组 = 清空。返回 false = 没有权限或写入失败, 摘要不会响 */
export async function syncSummaryCalendar(context: common.Context, wanted: SummaryCalendarItem[]): Promise<boolean> {
  if (!hasCalendarPermissions(context)) return false;
  try {
    const manager: calendarManager.CalendarManager = calendarManager.getCalendarManager(context);
    let calendar: calendarManager.Calendar | null = null;
    for (const candidate of await manager.getAllCalendars()) {
      if (candidate.getAccount().name === ACCOUNT_NAME) {
        calendar = candidate;
        break;
      }
    }
    if (calendar === null) {
      if (wanted.length === 0) return true;
      const account: calendarManager.CalendarAccount = {
        name: ACCOUNT_NAME,
        type: calendarManager.CalendarType.LOCAL,
        displayName: context.resourceManager.getStringByNameSync('reminder_summary_calendar_name')
      };
      calendar = await manager.createCalendar(account);
      const config: calendarManager.CalendarConfig = { enableReminder: true };
      await calendar.setConfig(config);
    }
    const existing: SummaryCalendarItem[] = [];
    for (const event of await calendar.getEvents()) {
      const item: SummaryCalendarItem = new SummaryCalendarItem();
      item.id = event.id ?? 0;
      item.startEpochMs = event.startTime;
      item.title = event.title ?? '';
      item.content = event.description ?? '';
      existing.push(item);
    }
    const plan: SummaryCalendarPlan = planSummaryCalendar(existing, wanted, Date.now());
    for (const id of plan.removeIds) {
      await calendar.deleteEvent(id);
    }
    for (const item of plan.add) {
      const event: calendarManager.Event = {
        type: calendarManager.EventType.NORMAL,
        title: item.title,
        description: item.content,
        startTime: item.startEpochMs,
        endTime: item.startEpochMs + EVENT_DURATION_MS,
        isAllDay: false,
        reminderTime: [0]
      };
      await calendar.addEvent(event);
    }
    return true;
  } catch (e) {
    console.error(`${TAG}: sync failed`, e);
    return false;
  }
}

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

// 应用没有代理提醒权益时, 今日摘要与明日预告改由系统日历提醒。
const read = (p) => readFileSync(new URL(`../../entry/src/main/${p}`, import.meta.url), 'utf8');
const source = read('ets/utils/SummaryCalendarReminder.ets');
const scheduler = read('ets/widgets/CourseNotificationScheduler.ets');
const page = read('ets/pages/ReminderPage.ets');
const systemCalendar = read('ets/utils/SystemCalendarManager.ets');

const pure = source.slice(source.indexOf('const KEEP_PAST_MS'), source.indexOf('/** 把日历对账到 wanted'));
const plan = new Function(`${stripTypeScriptTypes(pure).replaceAll('export ', '')}; return planSummaryCalendar;`)();
const HOUR = 3600_000;
const NOW = 1_000 * HOUR;
const item = (id, hours, title = '今天有 2 节课') => ({ id, startEpochMs: NOW + hours * HOUR, title, content: '首节' });

test('内容没变的事件不重写, 避免每次回前台都增删日历', () => {
  const result = plan([item(1, 2), item(2, 26)], [item(0, 2), item(0, 26)], NOW);
  assert.deepEqual([result.removeIds, result.add.length], [[], 0]);
});

test('改了时间或课程: 删旧补新', () => {
  const result = plan([item(1, 2)], [item(0, 3), item(0, 26, '明天有 1 节课')], NOW);
  assert.deepEqual(result.removeIds, [1]);
  assert.equal(result.add.length, 2);
});

test('刚响过的事件保留一天, 更早的清掉, 重复的只留一条', () => {
  assert.deepEqual(plan([item(1, -1), item(2, -30)], [], NOW).removeIds, [2]);
  assert.deepEqual(plan([item(1, 2), item(2, 2)], [item(0, 2)], NOW).removeIds, [2]);
});

test('关闭提醒后清空未来事件', () => {
  assert.deepEqual(plan([item(1, 2), item(2, 26)], [], NOW).removeIds, [1, 2]);
});

test('被系统拒绝后仍收集余下各天的摘要', () => {
  const body = scheduler.slice(scheduler.indexOf('private async scheduleSummaries('), scheduler.indexOf('private summaryNotificationId('));
  assert.ok(body.indexOf('this.summaryItems.push(item)') < body.indexOf('if (stopped) continue;'));
  assert.ok(body.indexOf('if (stopped) continue;') < body.indexOf('this.publishSummary('));
  assert.doesNotMatch(body, /publishSummary\(request, label\)\) return/);
});

test('只有用户启用后才写日历, 有权益时清空以免重复提醒', () => {
  const body = scheduler.slice(scheduler.indexOf('private async syncCalendarFallback('), scheduler.indexOf('private async cancelAllNow('));
  assert.match(body, /if \(!isSummaryViaCalendar\(this\.context\)\) return;/);
  assert.match(page, /requestCalendarPermissions\(ctx\)[\s\S]{0,300}setSummaryViaCalendar\(ctx, true\);\s*await this\.applyNotifications\(\)/);
  assert.match(source, /reminderTime: \[0\]/);
});

// 取出真实方法放进空类里执行, 依赖由参数注入
const runMethod = (source, start, end, deps) => {
  const method = stripTypeScriptTypes(`class Host { ${source.slice(source.indexOf(start), source.indexOf(end))} }`
    .replace('private async', 'async'));
  return new Function(...Object.keys(deps), `${method}; return new Host();`)(...Object.values(deps));
};

test('摘要日历不能作为导入课程的目标, 否则对账会删掉导入的课', async () => {
  const calendar = (id, name) => ({ id, getAccount: () => ({ name, type: 'local', displayName: name }) });
  const load = async (calendars) => {
    const host = runMethod(systemCalendar, 'async writableCalendars()', '/** 没有可用日历时建一个本地日历', {
      SUMMARY_CALENDAR_ACCOUNT: 'SleepyDailySummary',
      SystemCalendarInfo: class { constructor(id) { this.id = id; } },
      calendarTypeRank: () => 0
    });
    host.manager = { getAllCalendars: async () => calendars };
    host.calendarCache = new Map();
    host.ensureLocalCalendar = async () => ['created'];
    return host.writableCalendars();
  };
  const summary = calendar(1, 'SleepyDailySummary');
  assert.deepEqual((await load([summary, calendar(2, 'phone')])).map((c) => c.id), [2]);
  assert.deepEqual(await load([summary]), ['created'], '只剩摘要日历时另建一个导入用的日历');
  assert.match(systemCalendar, /export const SUMMARY_CALENDAR_ACCOUNT: string = 'SleepyDailySummary';/);
  assert.match(source, /getAccount\(\)\.name === SUMMARY_CALENDAR_ACCOUNT/);
});

test('通知被关闭时摘要仍留在系统日历, 有权益且通知正常时才清空', async () => {
  const sync = async (outcome) => {
    let written = null;
    const host = runMethod(scheduler, 'private async syncCalendarFallback(', 'private async cancelAllNow(', {
      isSummaryViaCalendar: () => true,
      syncSummaryCalendar: async (_context, items) => { written = items; return true; },
      CourseNotificationScheduler: {}
    });
    host.outcome = outcome;
    host.summaryItems = ['摘要'];
    await host.syncCalendarFallback();
    return [written, host.outcome.summaryInCalendar];
  };
  assert.deepEqual(await sync({ agentReminderDenied: false, notificationDisabled: true }), [['摘要'], true]);
  assert.deepEqual(await sync({ agentReminderDenied: true, notificationDisabled: false }), [['摘要'], true]);
  assert.deepEqual(await sync({ agentReminderDenied: false, notificationDisabled: false }), [[], false]);
});

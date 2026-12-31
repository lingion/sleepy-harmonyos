import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

// 应用没有代理提醒权益时, 今日摘要与明日预告改由系统日历提醒。
const read = (p) => readFileSync(new URL(`../../entry/src/main/${p}`, import.meta.url), 'utf8');
const source = read('ets/utils/SummaryCalendarReminder.ets');
const scheduler = read('ets/widgets/CourseNotificationScheduler.ets');
const page = read('ets/pages/ReminderPage.ets');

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
  assert.match(body, /agentReminderDenied \? this\.summaryItems : \[\]/);
  assert.match(page, /requestCalendarPermissions\(ctx\)[\s\S]{0,300}setSummaryViaCalendar\(ctx, true\);\s*await this\.applyNotifications\(\)/);
  assert.match(source, /reminderTime: \[0\]/);
});

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

// 手机、平板上的普通应用没有获得代理提醒权益时, 系统把条数上限视为 0,
// 每次 publishReminder 都抛 1700002。提醒页必须把它和"条数排满"区分开并告知用户。
const read = (p) => readFileSync(new URL(`../../entry/src/main/${p}`, import.meta.url), 'utf8');
const scheduler = read('ets/widgets/CourseNotificationScheduler.ets');
const page = read('ets/pages/ReminderPage.ets');
const exportPage = read('ets/pages/ExportPage.ets');
const LANGS = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];

function body(src, signature) {
  const start = src.indexOf(signature);
  assert.ok(start >= 0, `缺少 ${signature}`);
  const open = src.indexOf('{', start);
  let depth = 0;
  for (let i = open; i < src.length; i++) {
    if (src[i] === '{') depth++;
    if (src[i] === '}' && --depth === 0) return src.slice(open + 1, i);
  }
  throw new Error(`${signature} 没有闭合`);
}

const denied = () => new Function('limitRejected', 'published', 'occupied',
  body(scheduler, 'export function isAgentReminderDenied('));

test('系统报条数超限而应用一条提醒都没有: 判为没有代理提醒权益', () => {
  assert.equal(denied()(true, 0, 0), true);
});

test('真正排满、或系统没有拒绝过: 不判为没有权益', () => {
  assert.equal(denied()(true, 12, 30), false, '本轮排上了一部分');
  assert.equal(denied()(true, 0, 30), false, '名额被日历闹钟占满');
  assert.equal(denied()(false, 0, 0), false, '近几天没课');
});

test('摘要和课前提醒两条发布路径都记录系统拒绝', () => {
  assert.match(body(scheduler, 'private recordPublishFailure('),
    /ERR_REMINDER_LIMIT\) \{[\s\S]{0,160}?this\.outcome\.limitRejected = true;/);
  assert.match(body(scheduler, 'private async publishBeforeClass('),
    /ERR_REMINDER_LIMIT\) \{[\s\S]{0,160}?this\.outcome\.limitRejected = true;/);
});

test('整轮重排的每个出口都更新判定, 关掉总开关后不残留', () => {
  const run = body(scheduler, 'private async scheduleAllNow(');
  const reset = run.indexOf('CourseNotificationScheduler.agentReminderDenied = false;');
  assert.ok(reset >= 0 && reset < run.indexOf('isReminderEnabled(this.context)'));
  assert.ok(run.indexOf('isAgentReminderDenied(') > run.indexOf('scheduleBeforeClassWindow()'));
});

test('提醒页显示说明, 重新进入页面仍显示, 并能转到系统日历导入', () => {
  assert.match(body(page, 'private async applyNotifications('), /this\.reminderDenied = outcome\.agentReminderDenied;/);
  assert.match(body(page, 'onPageShow('), /this\.reminderDenied = this\.masterEnabled && CourseNotificationScheduler\.agentReminderDenied;/);
  assert.match(page, /if \(this\.masterEnabled && this\.reminderDenied\)[\s\S]{0,900}reminder_agent_denied[\s\S]{0,2000}url: 'pages\/ExportPage', params: \{ openCalendarImport: true \}/);
});

test('导出页在首个 await 之前读参数, 载入后打开日历导入', () => {
  const appear = body(exportPage, 'async aboutToAppear(');
  assert.ok(appear.indexOf('router.getParams()') >= 0);
  assert.ok(appear.indexOf('router.getParams()') < appear.indexOf('await '));
  assert.ok(appear.lastIndexOf('this.openCalendarImport()') > appear.indexOf('await this.loadCourses()'));
});

test('只开总开关、没选任何提醒时有提示', () => {
  assert.match(page, /if \(this\.masterEnabled && !this\.hasActiveReminder\(\)\)[\s\S]{0,200}reminder_none_selected/);
  const active = new Function(body(page, 'private hasActiveReminder('));
  const run = (state) => active.call({ beforeClassEnabled: false, dailyEnabled: false, todayEnabled: true, tomorrowEnabled: false, ...state });
  assert.equal(run({}), false);
  assert.equal(run({ beforeClassEnabled: true }), true);
  assert.equal(run({ dailyEnabled: true }), true);
  assert.equal(run({ dailyEnabled: true, todayEnabled: false }), false);
});

test('六个语言都有新文案', () => {
  for (const lang of LANGS) {
    const names = JSON.parse(read(`resources/${lang}/element/string.json`)).string.map((s) => s.name);
    for (const key of ['reminder_agent_denied', 'reminder_use_system_calendar', 'reminder_none_selected']) {
      assert.equal(names.filter((n) => n === key).length, 1, `${lang} ${key}`);
    }
  }
});

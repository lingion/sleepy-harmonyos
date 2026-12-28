// 日期规则卡内的全宽按钮上下各留 rowInset — 对齐 Android ReminderScreen (lingion/sleepy#574)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const page = fs.readFileSync(new URL('../../entry/src/main/ets/pages/ReminderPage.ets', import.meta.url), 'utf8');

test('假期规则入口按钮上下留白一致', () => {
  const from = page.indexOf("Button($r('app.string.reminder_date_rules_advanced_button'))");
  const button = page.slice(from, page.indexOf('.onClick', from));
  assert.match(button, /\.margin\(\{ top: SettingsLayout\.rowInset, bottom: SettingsLayout\.rowInset \}\)/);
});

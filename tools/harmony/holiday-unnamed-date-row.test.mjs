// 日期管理行: 未命名假期只显示一次日期, 上下边距 12 — 对齐 Android HolidayDateManagementRow。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const page = fs.readFileSync(new URL('../../entry/src/main/ets/pages/HolidaySettingsPage.ets', import.meta.url), 'utf8');
const from = page.indexOf('ForEach(this.dateManagementRows()');
const row = page.slice(from, page.indexOf('(row: HolidayDateRow) => JSON.stringify', from));

test('名称为空时标题已是日期, 不再重复一行', () => {
  assert.match(row, /if \(row\.seg\.name\.trim\(\)\.length > 0\) \{\s*Text\(this\.segmentDateLabel\(row\.seg\)\)/);
  assert.match(row, /Text\(row\.seg\.name\.trim\(\)\.length > 0 \? holidayDisplayName\(row\.seg\.name\) : this\.segmentDateLabel\(row\.seg\)\)/);
});

test('行上下边距 12', () => {
  assert.match(row, /\.padding\(\{ top: 12, bottom: 12, left: 16, right: 16 \}\)/);
});

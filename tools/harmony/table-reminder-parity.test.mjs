import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const page = readFileSync(new URL('../../entry/src/main/ets/pages/TableReminderPage.ets', import.meta.url), 'utf8');

test('table reminder list follows database updates and releases its observer', () => {
  // Android TableReminderViewModel 默认构造 = repository.observeReminderTables()
  // (TableReminderScreen.kt:73 → ScheduleRepository.kt:114), 行值已折入 scope。
  assert.match(page, /this\.repo\.observeReminderTables\(\(tables: TimeTableEntity\[\]\): void =>/);
  assert.match(page, /aboutToDisappear\(\): void[\s\S]*?this\.unsubscribeTables\(\)/);
});

test('table reminder rows prevent duplicate writes until the database write completes', () => {
  assert.match(page, /if \(!this\.repo \|\| this\.pendingTableIds\.includes\(table\.id\)\) return/);
  assert.match(page, /this\.pendingTableIds = this\.pendingTableIds\.concat\(\[table\.id\]\)/);
  assert.match(page, /isInteractive: !this\.pendingTableIds\.includes\(table\.id\)/);
  assert.match(page, /finally \{\s*this\.pendingTableIds = this\.pendingTableIds\.filter/);
});

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const page = readFileSync(new URL('../../entry/src/main/ets/pages/EditTablePage.ets', import.meta.url), 'utf8');
const tablesPage = readFileSync(new URL('../../entry/src/main/ets/pages/AllTablesPage.ets', import.meta.url), 'utf8');

test('new timetable save locks re-entry before the first asynchronous write', () => {
  const save = page.match(/async save\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(save.indexOf('this.saving = true;') < save.indexOf('await this.repo.tableCount()'));
  assert.ok(save.indexOf('this.saving = true;') < save.indexOf('await this.repo.insertTable(newTable)'));
});

test('every timetable save acquires the lock before repository access or other awaits', () => {
  const save = page.match(/async save\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(save, /if \(this\.saving\) \{\s*return;\s*\}\s*this\.saving = true;/);
  assert.ok(save.indexOf('this.saving = true;') < save.indexOf('await this.repo'));
  assert.doesNotMatch(save, /if \(this\.isNew\) \{\s*this\.saving = true;/);
});

test('edit timetable back action is ignored while saving', () => {
  assert.match(page, /onBack: \(\): void => \{\s*this\.handleBack\(\);\s*\}/);
});

test('new timetable route marks its provisional row and retains the previous default', () => {
  assert.match(tablesPage, /const previousDefaultId = this\.tables\.find\(t => t\.isDefault\)\?\.id \?\? 0/);
  assert.match(tablesPage, /this\.editParams\(id, previousDefaultId, true\)/);
  assert.match(tablesPage, /private editParams\(id: number, previousDefaultId: number = 0, pendingNew: boolean = false\)/);
});

test('pending timetable is deleted and prior default restored on button or system back', () => {
  assert.match(page, /private async discardPendingNewTable\(\): Promise<void>[\s\S]*?await this\.repo\.discardNewTable\(this\.tableId, this\.previousDefaultId\)/);
  assert.match(page, /onBackPress\(\): boolean[\s\S]*?this\.handleBack\(\)[\s\S]*?return true/);
});

test('provisional timetable editor never shows the destructive delete action', () => {
  assert.match(page, /if \(!this\.isNew && !this\.pendingNewTable\)/);
});

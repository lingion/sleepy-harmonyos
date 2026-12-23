import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const schedule = readFileSync(new URL('../../entry/src/main/ets/pages/SchedulePage.ets', import.meta.url), 'utf8');
const periodEditor = readFileSync(new URL('../../entry/src/main/ets/pages/PeriodTableEditPage.ets', import.meta.url), 'utf8');

test('schedule pager disables edge effects using supported bounded Tabs API', () => {
  assert.match(schedule, /Tabs\(\{\s*index:\s*this\.swiperIndex,\s*controller:\s*this\.tabsController\s*\}\)\s*\{[\s\S]*?TabContent\(\)/);
  assert.match(schedule, /ForEach\(this\.getPagerPages\(\)/);
  assert.match(schedule, /Tabs\(\{\s*index:\s*this\.swiperIndex,\s*controller:\s*this\.tabsController\s*\}\)/);
  assert.match(schedule, /\.barHeight\(0, true\)/);
  assert.match(schedule, /\.animationDuration\(300\)/);
  assert.match(schedule, /\.animationCurve\(floatPageEasing\(\)\)/);
  assert.match(schedule, /\.edgeEffect\(EdgeEffect\.None\)/);
  assert.doesNotMatch(schedule, /Swiper\(\)[\s\S]*?\.edgeEffect\(/);
});


test('schedule manual-add paths preserve the Android AddCourse route (MainActivity onManualAdd = navigator.openAddCourse, 无 ImportSheet 中转)', () => {
  // MainActivity.kt Tab.Schedule: onManualAdd = { navigator.openAddCourse() } → AddCourseScreen(当前表)
  assert.match(schedule, /async manualAddCourse\(\): Promise<void>[\s\S]*?url: 'pages\/AddCoursePage',[\s\S]*?tableId: this\.selectedTableId/);
  // NoCourseState 主按钮: 回调优先, 缺省回落直推 AddCoursePage(当前表)
  assert.match(schedule, /NoCourseState\(\)[\s\S]*?schedule_manual_first[\s\S]*?this\.onManualAddCourse\(this\.selectedTableId\)[\s\S]*?url: 'pages\/AddCoursePage', params: \{ tableId: this\.selectedTableId \}/);
  // NoCourseState 次按钮 = onGoImport: 切课表管理 + openAddTable(新建流, 不带 addingCourses)
  assert.match(schedule, /schedule_go_manage[\s\S]*?this\.onGoManage\(\);[\s\S]*?url: 'pages\/imports\/AddTablePage' \}\)\.catch\(this\.onPushFailed\);/);
});

test('period table save locks before preview reads and final writes', () => {
  const prepare = periodEditor.match(/private async prepareSave\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(prepare, /if \(this\.saving\) return;\s*this\.saving = true;/);
  const confirm = periodEditor.match(/private async confirmSave\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(confirm, /if \(this\.saving\)/);
  assert.match(periodEditor, /private handleBack\(\): void \{\s*if \(this\.saving\) return;\s*router\.back\(\);/);
});

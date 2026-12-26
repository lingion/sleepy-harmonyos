import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = (p) => readFileSync(new URL(`../../entry/src/main/ets/widgets/${p}`, import.meta.url), 'utf8');
const cards = read('WidgetCards.ets');
const wide = cards.slice(cards.indexOf('export struct WeekGridWideWidgetCard'));

test('宽网格表头高亮今天', () => {
  assert.match(wide, /d\.isToday === 1 \? this\.schemePrimary\(\) : this\.schemeOnSurfaceVariant\(\)/);
  assert.match(wide, /d\.isToday === 1 \? FontWeight\.Bold : FontWeight\.Normal/);
  assert.match(wide, /\.fontColor\(this\.dayHeaderColor\(d\)\)/);
});

test('竖排宽卡有星期日期表头, 卡片与发布端的节次容量都扣掉表头', () => {
  assert.match(wide, /headerH\(\): number \{ return this\.vertical\(\) \? 24 : 34; \}/);
  assert.match(wide, /wvd-\$\{JSON\.stringify\(d\)\}/);
  assert.match(wide, /this\.faceH\(\) - 12 - this\.headerH\(\)\) \/ 36/);
  assert.match(read('WidgetPublisher.ets'), /Math\.floor\(\(hDp - 12 - 24\) \/ 36\)/);
});

test('宽网格下发学期状态, 学期外无课时给文字提示', () => {
  const publisher = read('WidgetPublisher.ets');
  assert.match(publisher, /built\.semesterStatus = this\.todayStatusNum\(ctx\.semesterStatus\);/);
  assert.match(publisher, /payload\.semesterStatus = wd\.semesterStatus;/);
  assert.match(wide, /@LocalStorageProp\('semesterStatus'\)/);
  assert.match(wide, /this\.semesterOutEmpty\(\)[\s\S]*?semester_not_started[\s\S]*?today_semester_out_hint/);
});

test('宽网格学期内展示日没有课时, 竖排说明本周无课, 横排说明这几天没有课程', () => {
  const cards = readFileSync(new URL('../../entry/src/main/ets/widgets/WidgetCards.ets', import.meta.url), 'utf8');
  const wide = cards.slice(cards.indexOf('export struct WeekGridWideWidgetCard'));
  assert.match(wide, /private shownDaysEmpty\(\): boolean \{\s*return this\.semesterStatus === 0\s*&& this\.parseDays\(\)\.every\(/);
  assert.match(wide, /if \(this\.shownDaysEmpty\(\)\) \{\s*Text\(this\.vertical\(\) \? \$r\('app\.string\.widget_week_no_course'\) : \$r\('app\.string\.widget_wide_grid_no_course'\)\)/);
  for (const locale of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const strings = JSON.parse(readFileSync(new URL(`../../entry/src/main/resources/${locale}/element/string.json`, import.meta.url), 'utf8'));
    assert.ok(strings.string.some((entry) => entry.name === 'widget_wide_grid_no_course' && entry.value !== ''), locale);
  }
});

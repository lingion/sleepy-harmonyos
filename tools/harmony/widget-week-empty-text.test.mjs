import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = (p) => readFileSync(new URL(`../../entry/src/main/${p}`, import.meta.url), 'utf8');

test('周网格: 有课表但本周无课时显示本周无课, 只有没有课表才提示创建', () => {
  const cards = read('ets/widgets/WidgetCards.ets');
  const grid = cards.slice(cards.indexOf('export struct WeekGridWidgetCard'), cards.indexOf('export struct TwoDayWidgetCard'));
  assert.match(grid, /this\.hasTable \? \$r\('app\.string\.widget_week_no_course'\) : \$r\('app\.string\.widget_create_schedule'\)/);
  assert.match(grid, /if \(this\.semesterStatus !== 0 \|\| !this\.hasTable\) \{/);
  for (const lang of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const list = JSON.parse(read(`resources/${lang}/element/string.json`)).string;
    assert.ok(list.some((s) => s.name === 'widget_week_no_course'), lang);
  }
});

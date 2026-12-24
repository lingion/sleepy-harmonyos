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

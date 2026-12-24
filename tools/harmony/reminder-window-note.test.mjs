import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = (p) => readFileSync(new URL(`../../entry/src/main/${p}`, import.meta.url), 'utf8');

test('提醒页说明只提前排几天, 六个语言都有文案', () => {
  assert.match(read('ets/pages/ReminderPage.ets'), /app\.string\.reminder_window_note/);
  for (const lang of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const list = JSON.parse(read(`resources/${lang}/element/string.json`)).string;
    assert.ok(list.some((s) => s.name === 'reminder_window_note' && s.value.includes('7')), lang);
  }
});

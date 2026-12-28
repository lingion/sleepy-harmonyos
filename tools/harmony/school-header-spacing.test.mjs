// 学校分组标题上方留白 — 对齐 Android SectionHeader 的 16 (lingion/sleepy#572)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const page = fs.readFileSync(new URL('../../entry/src/main/ets/pages/imports/SchoolSelectScreen.ets', import.meta.url), 'utf8');

test('分组标题上方合计留白 16', () => {
  const space = Number(/List\(\{ space: (\d+), scroller: this\.scroller \}\)/.exec(page)[1]);
  const top = Number(/SectionHeaderBuilder\(letter: string\) \{[\s\S]*?\.padding\(\{ top: (\d+) \}\)/.exec(page)[1]);
  assert.equal(space + top, 16);
});

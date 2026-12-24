// SectionHeader 在液态玻璃主题下走分组标题分支, 对齐安卓 SettingsCards.kt。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const ROOT = path.resolve(import.meta.dirname, '../..');
const cards = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/components/SettingsCards.ets'), 'utf8');
const start = cards.indexOf('export struct SectionHeader {');
const header = cards.slice(start, cards.indexOf('\n}', start));

test('液态玻璃主题用分组标题, 经典主题保持原排版', () => {
  const [glass, classic] = header.slice(header.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)')).split('} else {');
  assert.match(glass, /SettingsSectionTitle\(\{ title: this\.title \}\)/);
  assert.match(glass, /this\.hasSubtitle\(\)/);
  assert.match(classic, /SettingsLayout\.headingStyle\.fontSize/);
});

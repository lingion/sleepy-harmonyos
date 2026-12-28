// 分组标题只有 SettingsSectionTitle 一个入口, 玻璃中等、经典半粗, 对齐安卓 SettingsLayout.kt。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const ROOT = path.resolve(import.meta.dirname, '../..');
const read = (file) => fs.readFileSync(path.join(ROOT, 'entry/src/main/ets', file), 'utf8');
const layout = read('components/SettingsLayout.ets');
const cards = read('components/SettingsCards.ets');
const start = layout.indexOf('export struct SettingsSectionTitle {');
const header = layout.slice(start, layout.indexOf('\n}', start));

test('液态玻璃分组标题中等字重, 经典主题半粗, 字号同为 14', () => {
  assert.notEqual(start, -1);
  assert.match(header, /SettingsLayout\.headingStyle\.fontSize/);
  assert.match(header, /DOCK_THEME_LIQUID_GLASS\s*\? FontWeight\.Medium : SettingsLayout\.headingStyle\.fontWeight/);
  assert.match(header, /secondaryContentColor/);
  assert.doesNotMatch(cards, /struct SectionHeader\b/);
});

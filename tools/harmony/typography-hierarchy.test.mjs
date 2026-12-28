// 字号层级与标签栏排布: 令牌数值、标题说明控件的顺序、放不下时上下排。静态核对, 规则见
// docs/design/typography-hierarchy.md。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const ROOT = path.resolve(import.meta.dirname, '../..');
const read = (file) => fs.readFileSync(path.join(ROOT, 'entry/src/main/ets', file), 'utf8').replace(/\r\n/g, '\n');

const theme = read('theme/Theme.ets');
const layout = read('components/SettingsLayout.ets');
const cards = read('components/SettingsCards.ets');
const shell = read('components/GlassDialogShell.ets');

const block = (source, marker) => {
  const start = source.indexOf(marker);
  assert.notEqual(start, -1, `缺少 ${marker}`);
  const end = source.indexOf('\n}', start);
  return source.slice(start, end);
};

/** 依次出现, 顺序不对即失败 */
const assertOrder = (source, markers) => {
  let from = 0;
  for (const marker of markers) {
    const at = source.indexOf(marker, from);
    assert.notEqual(at, -1, `顺序中缺少或错位: ${marker}`);
    from = at + marker.length;
  }
};

test('字号令牌数值', () => {
  for (const [name, size, line] of [
    ['headlineMedium', 28, 36], ['titleLarge', 22, 28], ['titleMedium', 16, 24],
    ['titleSmall', 14, 20], ['bodyMedium', 14, 20], ['bodySmall', 12, 16]
  ]) {
    assert.match(theme, new RegExp(`${name}: \\{ fontSize: ${size}, lineHeight: ${line} \\}`));
  }
});

test('设置角色只有标题类加粗, 行标题与说明为常规', () => {
  const style = (name) => block(layout, `static readonly ${name}: SettingsTextStyle`);
  assert.match(style('cardTitleStyle'), /bodyMedium\.fontSize[\s\S]*fontWeight: 600/);
  assert.match(style('itemStyle'), /bodyMedium\.fontSize[\s\S]*fontWeight: 400/);
  assert.match(style('descriptionStyle'), /bodySmall\.fontSize[\s\S]*fontWeight: 400/);
  assert.doesNotMatch(layout, /letterSpacing/);
});

test('主标签页大标题 28 粗体, 三个主标签页都使用', () => {
  const title = block(layout, 'export struct MainTabTitle');
  assert.match(title, /headlineMedium\.fontSize/);
  assert.match(title, /FontWeight\.Bold/);
  for (const page of ['pages/TodayPage.ets', 'pages/MinePage.ets', 'pages/ManagementPage.ets']) {
    assert.match(read(page), /MainTabTitle\(\{/, page);
  }
  assert.doesNotMatch(read('pages/MinePage.ets'), /mine_subtitle/);
});

test('分组标题 14, 玻璃中等、经典半粗, 左边线与卡内内缩一致', () => {
  const header = block(layout, 'export struct SettingsSectionTitle');
  assert.match(header, /headingStyle\.fontSize/);
  assert.match(header, /DOCK_THEME_LIQUID_GLASS\s*\? FontWeight\.Medium : SettingsLayout\.headingStyle\.fontWeight/);
  assert.match(block(layout, 'static readonly headingStyle: SettingsTextStyle'), /titleSmall\.fontSize[\s\S]*fontWeight: 600/);
  assert.match(header, /left: SettingsLayout\.cardInset/);
});

test('对话框标题 22 常规', () => {
  assert.match(block(shell, 'export function dialogTitleFontSize'), /titleLarge\.fontSize/);
  assert.match(block(shell, 'export function dialogTitleLineHeight'), /titleLarge\.lineHeight/);
  assert.match(block(shell, 'export function dialogTitleWeight'), /400/);
});

test('经典平铺卡顺序为标题、说明、控件、附加内容', () => {
  const card = block(cards, 'export struct SettingsFlatCard');
  const classic = card.slice(card.indexOf('} else {', card.indexOf('  build() {')));
  assertOrder(classic, ['Text(this.title)', 'Text(this.subtitle)', 'this.Choices()', 'this.content()']);
  assert.doesNotMatch(classic, /SegmentedSwitcher|Row\(/);
});

test('选项放得下时等宽撑满, 放不下时按原顺序上下排', () => {
  const control = block(cards, 'export struct SettingsChoiceControl');
  assert.match(control, /\* this\.labels\.length \+ SleepySpacing\.xs <= this\.containerWidth/);
  assertOrder(control, ['if (this.fits())', 'SegmentedSwitcher({', ".width('100%')", '} else if (this.onPage)',
    'this.ChoiceRows()', '} else {', 'this.ChoiceRows()']);
  assert.match(control, /ForEach\(this\.labels, /);
  assert.doesNotMatch(control, /minFontSize|TextOverflow|maxLines|\.reverse\(|\.sort\(/);
});

test('分组标题不放进带 space 的列, 到卡片只留标题自带的 8', () => {
  const dir = path.join(ROOT, 'entry/src/main/ets/pages');
  for (const name of fs.readdirSync(dir).filter((file) => file.endsWith('.ets'))) {
    assert.doesNotMatch(read(`pages/${name}`),
      /Column\(\{ space: [^}]*\}\) \{\s*(?:\/\/[^\n]*\n\s*)*SettingsSectionTitle\(/, name);
  }
  assert.match(read('pages/ScheduleDisplayPage.ets'),
    /settings_display_views_section'\) \}\);\s*(?:\/\/[^\n]*\n\s*)*SettingsCard\(/);
});

test('下拉框标题按行标题样式', () => {
  const dialog = read('components/CalendarImportDialog.ets');
  const at = dialog.indexOf("Text($r('app.string.calendar_target_label'))");
  assert.notEqual(at, -1);
  const title = dialog.slice(at, dialog.indexOf('Select(', at));
  assert.match(title, /itemStyle\.fontSize/);
  assert.doesNotMatch(title, /cardTitleStyle/);
});

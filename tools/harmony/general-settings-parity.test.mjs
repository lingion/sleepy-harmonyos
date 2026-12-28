// GeneralSettingsPage 契约 (2026-12-13 general_settings)。
//
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2)。
//   GeneralSettingsScreen.kt:75-90 语言 = GlassLanguageMenu(= SingleChoiceDropdown):
//     LazyColumn 首项无分组标题; Column spacedBy8 { title(titleSmall Medium onSurface); 值面 };
//     SingleChoiceDropdown.kt:147 buttonHeight=MediumContainerHeight(56),
//     textStyleFor(56)=titleMedium16, contentPaddingFor(hasEndIcon)=h24v16, CornerFull 胶囊。
//   kt:93-113 性能 = settingsSection(settings_performance) { SettingsGroupedList {
//     SettingToggleRow(high_refresh, showTopSeparator=false) } }; 切换即写偏好+apply。
//   kt:115-158 编辑操作 = settingsSection(settings_editing) { editorContent }:
//     标题列 spacedBy(descriptionGap){headingStyle 标题 + descriptionStyle 实验说明};
//     settings_undo_mode itemStyle; SegmentedSwitcher(0/1/2, containerColor=Highest);
//     undoDepth>0 → TextField(label=depth_label, supportingText=count_hint,
//       isError=解析>0 不成立, Number, singleLine, fieldShape, fieldColors);
//     Glasmio → SettingsGroupedList{SettingsGroupedContent(h20 v16)};
//     classic → clip(shapes.large)+surfaceContainer+padding16, spacedBy12。
//   SettingsLayout.kt:537-550 SettingsSection: top = first?0:(sectionGap-cardGap);
//     SettingsSectionTitle h16 底 headerGap8。
//   Theme.kt:403-405 fieldShape=medium12; :433-455 fieldColors Highest 无描线。
//
// 红绿: GENERAL_SETTINGS_ROOT 指向 git show HEAD 导出树时红(HEAD 语言 Select 48/14/24、
//   编辑卡无 Glasmio 分支、输入框手搓边框非共享字段), 工作树绿。
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.GENERAL_SETTINGS_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const ANDROID_REPO = process.env.GENERAL_SETTINGS_ANDROID_REPO ?? process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const kt = (p) => execFileSync('git', ['-C', ANDROID_REPO, 'show', `github/main:${p}`], { encoding: 'utf8' });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const page = read('entry/src/main/ets/pages/GeneralSettingsPage.ets');
const field = read('entry/src/main/ets/components/SleepyFilledTextField.ets');

const builder = (src, name) => {
  const i = src.indexOf(`@Builder ${name}(`);
  if (i < 0) {
    const j = src.indexOf(`@Builder\n  ${name}(`);
    if (j < 0) return '';
    const k = src.indexOf('\n  }', j);
    return src.slice(j, k < 0 ? src.length : k);
  }
  const k = src.indexOf('\n  }', i);
  return src.slice(i, k < 0 ? src.length : k);
};

// ── Android 真源防回退 ──

test('GS-K1 语言 = SettingsGroupedList 内的 GlassLanguageMenu, 首项无分组标题; SingleChoiceDropdown Medium 档', () => {
  const src = kt(`${KT_UI}/screen/mine/GeneralSettingsScreen.kt`);
  assert.match(src, /SettingsGroupedList \{\s*com\.lingion\.sleepy\.ui\.component\.liquidglass\.GlassLanguageMenu\(/);
  assert.match(src, /padding\(horizontal = SettingsLayout\.cardInset, vertical = SettingsLayout\.controlGap\)/);
  assert.match(src, /title = stringResource\(R\.string\.settings_language\)/);
  const dd = kt(`${KT_UI}/component/liquidglass/SingleChoiceDropdown.kt`);
  assert.match(dd, /val buttonHeight = ButtonDefaults\.MediumContainerHeight/);
  assert.match(dd, /verticalArrangement = Arrangement\.spacedBy\(SettingsLayout\.controlGap\)/);
  assert.match(dd, /Text\(title, style = SettingsLayout\.itemStyle, color = MaterialTheme\.colorScheme\.onSurface\)/);
  assert.match(dd, /contentPaddingFor\(buttonHeight, hasEndIcon = true\)/);
  const lm = kt(`${KT_UI}/component/liquidglass/GlassLanguageMenu.kt`);
  assert.match(lm, /\) = SingleChoiceDropdown\(/);
});

test('GS-K2 编辑卡两种风格同一结构 + TextField isError/supportingText + 卡内选择轨道 Highest', () => {
  const src = kt(`${KT_UI}/screen/mine/GeneralSettingsScreen.kt`);
  assert.match(src, /SettingsGroupedList \{\s*SettingsGroupedContent\(verticalInset = SettingsLayout\.rowInset, content = editorContent\)/);
  assert.doesNotMatch(src, /\.padding\(16\.dp\)/);
  assert.match(kt(`${KT_UI}/component/SettingsLayout.kt`), /val rowInset[^\n]*Spacing\.sm/);
  assert.match(src, /SettingsChoiceControl\(/);
  assert.doesNotMatch(src, /onPage = true/);
  assert.match(kt(`${KT_UI}/component/SettingsCards.kt`), /containerColor = if \(onPage\) null else colors\.surfaceContainerHighest/);
  assert.match(src, /isError = customDepth\.toIntOrNull\(\)\?\.let \{ it > 0 \} != true/);
  assert.match(src, /supportingText = \{ Text\(stringResource\(R\.string\.settings_undo_count_hint\)\) \}/);
  assert.match(src, /label = \{ Text\(stringResource\(R\.string\.settings_undo_depth_label\)\) \}/);
  assert.match(src, /shape = SleepyTheme\.fieldShape/);
});

// ── 鸿蒙实现契约 ──

test('GS-H1 语言: SettingsGroupedList 卡面 + 标题 itemStyle 常规 onSurface + 间距与上下内距 controlGap; Select Medium 档 56/16/28 胶囊 h24v16', () => {
  const lang = page.slice(page.indexOf('── 语言'), page.indexOf('── 性能'));
  assert.match(lang, /SettingsGroupedList\(\) \{\s*Column\(\{ space: SettingsLayout\.controlGap \}\)/);
  assert.match(lang, /left: SettingsLayout\.cardInset,\s*right: SettingsLayout\.cardInset,\s*top: SettingsLayout\.controlGap,\s*bottom: SettingsLayout\.controlGap/);
  assert.match(lang, /SettingsLayout\.itemStyle\.fontSize/);
  assert.match(lang, /\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
  assert.match(lang, /\.fontColor\(colors\(this\.isDark\)\.onSurface\)/);
  const menu = builder(page, 'LanguageMenu');
  assert.match(menu, /\.constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(menu, /\.font\(\{ size: 16, weight: FontWeight\.Medium \}\)/);
  assert.match(menu, /\.borderRadius\(28\)/);
  assert.match(menu, /\.padding\(\{ left: 24, right: 24, top: 16, bottom: 16 \}\)/);
  assert.match(menu, /\.selectedOptionBgColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
  assert.doesNotMatch(menu, /\.height\(48\)/);
  assert.doesNotMatch(menu, /\.borderRadius\(24\)/);
});

test('GS-H2 性能: settingsSection 间距 sectionGap-cardGap + SettingsGroupedList + showTopSeparator=false + 即时 apply', () => {
  const perf = page.slice(page.indexOf('── 性能'), page.indexOf('── 编辑操作'));
  assert.match(perf, /SettingsSectionTitle\(\{ title: \$r\('app\.string\.settings_performance'\) \}\)/);
  assert.match(perf, /SettingsGroupedList\(\)/);
  assert.match(perf, /showTopSeparator: false/);
  assert.match(perf, /\.padding\(\{ top: SettingsLayout\.sectionGap - SettingsLayout\.cardGap \}\)/);
  assert.match(page, /AppPrefs\.setHighRefresh\(value\);\s*\/\/[^\n]*\n\s*applyHighRefreshRate\(value\);/);
});

test('GS-H3 编辑卡两种风格同一结构: SettingsGroupedList + GroupedContent(cardInset, 上下 rowInset)', () => {
  const edit = page.slice(page.indexOf('── 编辑操作'), page.indexOf('.padding({ top: SettingsLayout.pageInset'));
  assert.match(edit, /SettingsGroupedList\(\) \{\s*SettingsGroupedContent\(\{\s*horizontalInset: SettingsLayout\.cardInset,\s*verticalInset: SettingsLayout\.rowInset,/);
  assert.doesNotMatch(edit, /dockTheme|\.padding\(SettingsLayout\.cardInset\)/);
  const content = builder(page, 'UndoEditorContent');
  assert.ok(content.length > 0, 'UndoEditorContent builder 缺失');
  assert.match(content, /settings_undo_depth/);
  assert.match(content, /settings_undo_experiment/);
  assert.match(content, /SettingsLayout\.itemStyle\.fontSize/);
  assert.match(content, /this\.UndoModeSwitcher\(\)/);
  assert.match(content, /if \(this\.undoDepth > 0\)/);
  assert.equal((edit.match(/this\.UndoEditorContent\(\)/g) ?? []).length, 1);
});

test('GS-H4 UndoModeSwitcher 走 SettingsChoiceControl(卡内轨道 Highest); 三档语义 0/-1/输入值兜底 5', () => {
  const sw = builder(page, 'UndoModeSwitcher');
  assert.match(sw, /SettingsChoiceControl\(\{/);
  assert.doesNotMatch(sw, /onPage: true/);
  assert.match(sw, /next = 0;/);
  assert.match(sw, /next = -1;/);
  assert.match(sw, /UndoManager\.DEFAULT_MAX_DEPTH/);
  assert.match(page, /private applyUndoDepth\(value: number\): void \{[\s\S]*?setUndoDepth\(getContext\(this\), value\);\s*UndoManager\.applyMaxDepth\(value\);/);
});

test('GS-H5 输入框 = SleepyFilledTextField(isError + supportingText + numeric), 手搓边框形态已删', () => {
  const input = builder(page, 'UndoDepthInput');
  assert.match(input, /SleepyFilledTextField\(\{/);
  assert.match(input, /label: \$r\('app\.string\.settings_undo_depth_label'\)/);
  assert.match(input, /supportingText: \$r\('app\.string\.settings_undo_count_hint'\)/);
  assert.match(input, /isError: !this\.undoDepthInputValid\(\)/);
  assert.match(input, /numeric: true/);
  assert.match(input, /value\.length > 6 \|\| !\/\^\\d\*\$\/\.test\(value\)/);
  assert.doesNotMatch(input, /\.border\(\{/);
  assert.doesNotMatch(input, /TextInput\(/);
});

test('GS-H6 SleepyFilledTextField: isError 标签 error 色 + supportingText h16 top4 12sp 槽', () => {
  assert.match(field, /@Prop isError: boolean = false;/);
  assert.match(field, /@Prop supportingText: ResourceStr = '';/);
  assert.match(field, /this\.isError\s*\?\s*colors\(this\.isDark\)\.error/);
  assert.match(field, /if \(this\.supportingText !== ''\)/);
  assert.match(field, /\.fontColor\(this\.isError \? colors\(this\.isDark\)\.error : colors\(this\.isDark\)\.onSurfaceVariant\)/);
  assert.match(field, /\.padding\(\{ left: 16, right: 16, top: 4 \}\)/);
});

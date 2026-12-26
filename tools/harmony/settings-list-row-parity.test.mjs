// SettingsListRow Glasmio 委托 + ExportItem 双分支 ↔ Android 契约 (2026-12-13)。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2)。
//   SettingsLayout.kt:333-392 SettingsListRow:
//     isGlasmioSettings → SettingsPreferenceEntry(title, description=subtitle.takeIf{isNotBlank},
//       leading, onClick, enabled, showTopSeparator,
//       trailing = if (!detail.isNullOrBlank() || trailing != null || showDisclosure) {
//         Row(spacedBy16, CenterVertically){ detail?→Text(itemStyle, secondaryContentColor);
//           trailing?.invoke(); showDisclosure→Box(w8, heightIn min22){SfIcon chevron.forward 22 tertiaryContent} }
//       } else null, titleColor, onClickRole, toggleableState);
//     不传 titleFontWeight / verticalPadding (Glasmio 行高由 Entry minH+v12/8 决定)。
//   SettingsLayout.kt:452-530 SettingsPreferenceEntry Glasmio 本体无 showDisclosure/chevron。
//   ExportScreen.kt:583-629 ExportItem: Glasmio → SettingsPreferenceEntry(leading=Icon 23 accent,
//     onClick, showTopSeparator), 无 44 底板/无 headingStyle600/无 v14; Material 分支保持原样。
//   ShareScheduleSheet.kt / PeriodTableShareSheet.kt 复用同一 ExportItem。
//   GlasmioChromeBridge.kt:110 accent = MaterialTheme.colorScheme.primary。
//   @Consume 宿主链: SettingsPreferenceEntry 消费 settingsRowsAlreadyInset, 全部宿主页/弹窗组件必须 @Provide。
// 红绿: SETTINGS_LIST_ROW_PARITY_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-slr) 时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.SETTINGS_LIST_ROW_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', androidRoot, 'show', `${revision}:${p}`], { encoding: 'utf8' });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const layout = read('entry/src/main/ets/components/SettingsLayout.ets');
const exportPage = read('entry/src/main/ets/pages/ExportPage.ets');
const shareSheet = read('entry/src/main/ets/components/ShareScheduleSheet.ets');
const periodSheet = read('entry/src/main/ets/components/PeriodTableShareSheet.ets');

const structBody = (src, name) => {
  const i = src.indexOf(`export struct ${name} {`);
  assert.ok(i >= 0, `struct ${name} missing`);
  const j = src.indexOf('{', i);
  let depth = 0;
  let k = j;
  while (k < src.length) {
    if (src[k] === '{') depth++;
    else if (src[k] === '}') {
      depth--;
      if (depth === 0) break;
    }
    k++;
  }
  return src.slice(j, k + 1);
};

const builderBody = (src, sig) => {
  const i = src.indexOf(sig);
  assert.ok(i >= 0, `builder ${sig} missing`);
  const j = src.indexOf('{', i);
  let depth = 0;
  let k = j;
  while (k < src.length) {
    if (src[k] === '{') depth++;
    else if (src[k] === '}') {
      depth--;
      if (depth === 0) break;
    }
    k++;
  }
  return src.slice(j, k + 1);
};

test('SLR-K1 Android SettingsListRow Glasmio 委托 Entry, trailing 条件 = detail||trailing||showDisclosure, Row spacedBy16 (kt:350-381)', () => {
  const ktLayout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  const i = ktLayout.indexOf('fun SettingsListRow(');
  assert.ok(i >= 0);
  const body = ktLayout.slice(i, ktLayout.indexOf('fun SettingsPreferenceEntry(', i));
  assert.match(body, /if \(SettingsLayout\.isGlasmioSettings\) \{\s*\n\s*SettingsPreferenceEntry\(/);
  assert.match(body, /description = subtitle\?\.takeIf \{ it\.isNotBlank\(\) \}/);
  assert.match(body, /trailing = if \(!detail\.isNullOrBlank\(\) \|\| trailing != null \|\| showDisclosure\)/);
  assert.match(body, /horizontalArrangement = Arrangement\.spacedBy\(16\.dp\)/);
  assert.match(body, /Text\(detail, style = SettingsLayout\.itemStyle, color = SettingsLayout\.secondaryContentColor\(\)\)/);
  assert.match(body, /Box\(Modifier\.width\(16\.dp\)\.heightIn\(min = 22\.dp\), contentAlignment = Alignment\.Center\)/);
  assert.match(body, /requiredSize\(22\.dp\)/);
  assert.match(body, /tint = LocalGlassColors\.current\.tertiaryContent/);
  // Glasmio 委托不传 titleFontWeight / verticalPadding
  const delegate = body.slice(body.indexOf('SettingsPreferenceEntry('), body.indexOf('} else {'));
  assert.doesNotMatch(delegate, /titleFontWeight/);
  assert.doesNotMatch(delegate, /verticalPadding/);
});

test('SLR-K2 Android Entry Glasmio 本体无 showDisclosure/chevron; Material 分支委托不传 showDisclosure (kt:452-530)', () => {
  const ktLayout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  const i = ktLayout.indexOf('fun SettingsPreferenceEntry(');
  const body = ktLayout.slice(i, ktLayout.indexOf('fun SettingsSection(', i));
  const glass = body.slice(0, body.indexOf('} else {'));
  assert.doesNotMatch(glass, /showDisclosure/);
  assert.doesNotMatch(glass, /chevron/);
  const material = body.slice(body.indexOf('} else {'));
  assert.match(material, /SettingsListRow\(/);
  assert.doesNotMatch(material, /showDisclosure/);
});

test('SLR-K3 Android ExportItem Glasmio = Entry(裸 Icon 23 accent), Material = 28 底板 + itemStyle + v12', () => {
  const ktExport = kt(`${KT_UI}/screen/mine/ExportScreen.kt`);
  const i = ktExport.indexOf('internal fun ExportItem(');
  assert.ok(i >= 0);
  const body = ktExport.slice(i, ktExport.indexOf('internal fun stamp()', i));
  assert.match(body, /if \(SettingsLayout\.isGlasmioSettings\) \{\s*\n\s*com\.lingion\.sleepy\.ui\.component\.SettingsPreferenceEntry\(/);
  assert.match(body, /tint = io\.github\.neoruaa\.glasmio\.core\.LocalGlassColors\.current\.accent, modifier = Modifier\.size\(23\.dp\)/);
  const glass = body.slice(0, body.indexOf('val colors = MaterialTheme.colorScheme'));
  assert.doesNotMatch(glass, /44\.dp/);
  assert.doesNotMatch(glass, /headingStyle/);
  assert.match(body, /\.padding\(horizontal = SettingsLayout\.cardInset, vertical = 12\.dp\)/);
  assert.match(body, /\.size\(28\.dp\)\s*\.clip\(SleepyTheme\.shapes\.small\)\s*\.background\(colors\.primaryContainer\)/);
  assert.match(body, /modifier = Modifier\.size\(18\.dp\)/);
  assert.match(body, /Spacer\(modifier = Modifier\.size\(SettingsLayout\.controlGap\)\)/);
  assert.match(body, /Text\(text = title, style = SettingsLayout\.itemStyle, color = colors\.onSurface\)/);
  assert.doesNotMatch(body, /headingStyle/);
  const bridge = kt(`${KT_UI}/component/liquidglass/GlasmioChromeBridge.kt`);
  assert.match(bridge, /val accent = MaterialTheme\.colorScheme\.primary/);
});

test('SLR-H1 SettingsListRow Glasmio 分支委托 Entry, 不传 titleFontWeight/verticalPadding, showDisclosure 恒 0', () => {
  const row = structBody(layout, 'SettingsListRow');
  const glassIdx = row.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)');
  assert.ok(glassIdx > 0, 'SettingsListRow 必须有 dockTheme Glasmio 分支');
  const elseIdx = row.indexOf('} else {', glassIdx);
  const glass = row.slice(glassIdx, elseIdx);
  assert.match(glass, /SettingsPreferenceEntry\(\{/);
  assert.match(glass, /description: this\.subtitle/);
  assert.match(glass, /hasTrailing: this\.glassTrailingVisible\(\)/);
  // Entry 已无 showDisclosure 参数 — 箭头经 SettingsRowGlassTrailing 组合行尾传入
  // 行尾必须经 @Builder 方法包装 (内联组件 lambda 会触发 ArkTS class constructor without new)
  assert.match(glass, /trailing: \(\): void => \{ this\.GlassTrailing\(\); \}/);
  assert.match(row, /@Builder\s+GlassTrailing\(\)/);
  assert.match(row, /showDisclosure: this\.disclosureVisible\(\)/);
  assert.doesNotMatch(glass, /showDisclosure: 0/);
  assert.match(glass, /titleColor: this\.titleColor/);
  assert.match(glass, /toggleableState: this\.toggleableState/);
  assert.match(glass, /hasLeadingInset: this\.hasLeadingInset/);
  // 委托调用块内不得传 titleFontWeight / verticalPadding (注释提及不算)
  const callStart = glass.indexOf('SettingsPreferenceEntry({');
  const call = glass.slice(callStart);
  assert.doesNotMatch(call, /titleFontWeight:/);
  assert.doesNotMatch(call, /verticalPadding:/);
  assert.match(row, /private glassTrailingVisible\(\): boolean \{\s*\n\s*return this\.hasDetail\(\) \|\| this\.hasTrailing \|\| this\.disclosureVisible\(\);/);
});

test('SLR-H2 SettingsRowGlassTrailing = Row space16 + detail itemStyle + chevron Box(w16,minH22) 22 tertiary', () => {
  const i = layout.indexOf('struct SettingsRowGlassTrailing {');
  assert.ok(i >= 0, 'SettingsRowGlassTrailing 组件必须存在');
  const body = layout.slice(i, layout.indexOf('export struct SettingsGroupedList', i));
  assert.match(body, /Row\(\{ space: 16 \}\)/);
  assert.match(body, /Text\(this\.detail\)\s*\n\s*\.fontSize\(SettingsLayout\.itemStyle\.fontSize\)/);
  assert.match(body, /\.fontColor\(SettingsLayout\.secondaryContentColor\(this\.isDark\)\)/);
  assert.match(body, /Image\(\$r\('app\.media\.ic_chevron_right'\)\)\s*\n\s*\.width\(22\)\.height\(22\)\s*\n\s*\.fillColor\(SettingsLayout\.tertiaryContentColor\(this\.isDark\)\)/);
  assert.match(body, /\.width\(16\)\s*\n\s*\.constraintSize\(\{ minHeight: 22 \}\)/);
  assert.match(body, /\.alignItems\(VerticalAlign\.Center\)/);
});

test('SLR-H3 SettingsPreferenceEntry 本体无 showDisclosure/chevron (kt:452-530), Material 委托不传 showDisclosure', () => {
  const entry = structBody(layout, 'SettingsPreferenceEntry');
  const glassIdx = entry.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)');
  const elseIdx = entry.indexOf('} else {', glassIdx);
  const glass = entry.slice(glassIdx, elseIdx);
  assert.doesNotMatch(glass, /showDisclosure/);
  assert.doesNotMatch(glass, /ic_chevron_right/);
  assert.doesNotMatch(entry, /showDisclosure: number/);
  const material = entry.slice(elseIdx);
  assert.match(material, /SettingsListRow\(\{/);
  assert.doesNotMatch(material, /showDisclosure/);
});

test('SLR-H4 ExportPage.ExportItem 双分支: Glasmio Entry(23 primary) / Material SettingsListRow(itemStyle+v12+28)', () => {
  const item = builderBody(exportPage, '@Builder ExportItem(');
  const glassIdx = item.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)');
  assert.ok(glassIdx > 0);
  const elseIdx = item.indexOf('} else {', glassIdx);
  const glass = item.slice(glassIdx, elseIdx);
  const material = item.slice(elseIdx);
  assert.match(glass, /SettingsPreferenceEntry\(\{/);
  assert.match(glass, /description: subtitle/);
  assert.match(glass, /showTopSeparator: showTopSeparator/);
  assert.doesNotMatch(glass, /titleFontWeight/);
  assert.doesNotMatch(glass, /verticalPadding/);
  assert.match(material, /SettingsListRow\(\{/);
  assert.doesNotMatch(material, /titleFontWeight:/);
  assert.doesNotMatch(material, /verticalPadding:/);
  const tile = builderBody(exportPage, '@Builder ExportLeading(');
  assert.match(tile, /\.width\(28\)\.height\(28\)\.borderRadius\(SleepyShapes\.small\)/);
  assert.equal((tile.match(/\.width\(18\)\.height\(18\)\.fillColor\(colors\(this\.isDark\)\.onPrimaryContainer\)/g) ?? []).length, 6);
  // 两个分享弹窗复用同一行几何
  for (const [name, src] of [['ShareScheduleSheet', shareSheet], ['PeriodTableShareSheet', periodSheet]]) {
    const row = builderBody(src, 'ExportItem(icon: Resource');
    const classic = row.slice(row.indexOf('} else {'));
    assert.match(classic, /\.width\(18\)\.height\(18\)\.fillColor\(colors\(this\.isDark\)\.onPrimaryContainer\)/, name);
    assert.match(classic, /\.width\(28\)\.height\(28\)\.borderRadius\(SleepyShapes\.small\)/, name);
    assert.match(classic, /\.fontSize\(SettingsLayout\.itemStyle\.fontSize\)\s*\.lineHeight\(SettingsLayout\.itemStyle\.lineHeight\)\s*\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/, name);
    assert.doesNotMatch(classic, /headingStyle/, name);
    assert.match(classic, /\.margin\(\{ left: SettingsLayout\.controlGap \}\)/, name);
    assert.match(classic, /\.padding\(\{ left: SettingsLayout\.cardInset, right: SettingsLayout\.cardInset, top: 12, bottom: 12 \}\)/, name);
  }
  const leading = builderBody(exportPage, '@Builder ExportGlassLeading(');
  const icons = leading.match(/\.width\(23\)\.height\(23\)\.fillColor\(colors\(this\.isDark\)\.primary\)/g) ?? [];
  assert.equal(icons.length, 6, '六个图标全部 Glasmio 23 primary');
  assert.doesNotMatch(leading, /44/);
});

test('SLR-H5 ShareScheduleSheet / PeriodTableShareSheet ExportItem 双分支同构 (kt 复用 ExportScreen.ExportItem)', () => {
  for (const [name, src] of [['ShareScheduleSheet', shareSheet], ['PeriodTableShareSheet', periodSheet]]) {
    const item = builderBody(src, 'ExportItem(icon: Resource');
    const glassIdx = item.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)');
    assert.ok(glassIdx > 0, `${name} ExportItem 缺 Glasmio 分支`);
    const elseIdx = item.indexOf('} else {', glassIdx);
    const glass = item.slice(glassIdx, elseIdx);
    assert.match(glass, /SettingsPreferenceEntry\(\{/);
    // leading 经 @Builder 方法包装, 视觉契约在 ExportGlassLeading 内
    assert.match(glass, /leading: \(\): void => \{ this\.ExportGlassLeading\(icon\); \}/);
    assert.match(src, /@Builder\s+ExportGlassLeading\(icon: Resource\)/);
    assert.match(src, /\.width\(23\)\.height\(23\)\.fillColor\(colors\(this\.isDark\)\.primary\)/);
    assert.match(glass, /showTopSeparator: false/);
    assert.doesNotMatch(glass, /\.width\(44\)\.height\(44\)/);
    // 弹窗组件自 Provide (宿主链不依赖页面)
    assert.match(src, /@Provide\(\{allowOverride: 'settingsRowsAlreadyInset'\}\) rowsAlreadyInset: boolean = false;/);
    assert.match(src, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
  }
});

test('SLR-H6 @Consume 宿主链闭包: 全部消费 SettingsListRow/Entry/Footer/ToggleRow/Option/Card 的页面与弹窗都有 @Provide', () => {
  const consumers = [
    'pages/ScheduleDisplayPage.ets', 'pages/ReminderPage.ets',
    'pages/WidgetSettingsPage.ets', 'pages/WidgetEditPage.ets', 'pages/CustomThemeEditorPage.ets',
    'pages/ExportPage.ets', 'pages/WidgetManagementPage.ets', 'pages/AppearancePage.ets',
    'pages/GeneralSettingsPage.ets', 'pages/PeriodHeaderSettingsPage.ets',
    'pages/SchedulePage.ets', 'pages/PeriodTableEditPage.ets',
    'pages/imports/AddTablePage.ets', 'pages/imports/JwImportPage.ets', 'pages/imports/ExternalImportPage.ets'
  ];
  for (const p of consumers) {
    const src = read(`entry/src/main/ets/${p}`);
    assert.match(src, /@Provide\(\{allowOverride: 'settingsRowsAlreadyInset'\}\) rowsAlreadyInset: boolean = false;/, `${p} 缺根 Provide`);
  }
  // ImportSheet 是组件, 宿主 = 三个 imports 页 (上面已断言); 两个分享弹窗自 Provide (SLR-H5)
  const importSheet = read('entry/src/main/ets/components/ImportSheet.ets');
  assert.match(importSheet, /SettingsListRow\(\{/);
  // SettingsGroupedContent @Provide true 覆写点仍在
  assert.match(layout, /@Provide\(\{allowOverride: 'settingsRowsAlreadyInset'\}\) rowsAlreadyInset: boolean = true;/);
});

test('SLR-H7 SettingsFlatCard 补 @Provide materialOptionRowInset=0; 既有 6 页根 Provide 双键齐备', () => {
  const cards = read('entry/src/main/ets/components/SettingsCards.ets');
  const flat = structBody(cards, 'SettingsFlatCard');
  assert.match(flat, /@Provide\(\{allowOverride: 'settingsMaterialOptionRowInset'\}\) materialOptionRowInset: number = 0;/);
  for (const p of ['pages/ReminderPage.ets', 'pages/WidgetSettingsPage.ets',
    'pages/WidgetEditPage.ets', 'pages/CustomThemeEditorPage.ets', 'pages/ScheduleDisplayPage.ets']) {
    const src = read(`entry/src/main/ets/${p}`);
    assert.match(src, /@Provide\(\{allowOverride: 'settingsMaterialOptionRowInset'\}\) materialOptionRowInset: number = 0;/, `${p} 缺 materialOptionRowInset 根 Provide`);
  }
});

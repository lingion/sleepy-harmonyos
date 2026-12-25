// ReminderPage 卡壳/开关行/时间行 Glasmio 双分支契约 (2026-12-13 reminder_ui)。
//
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2)。
//   ReminderScreen.kt:1466-1480 ReminderCard 双分支:
//     Glasmio → SettingsGroupedList { SettingsGroupedContent { content } } (默认 16 内缩);
//     Material → clip(UiStyle==LiquidGlass ? FlClashGlassShape(26f) : shapes.large)
//       + surfaceContainer + padding(16)。总开关/课前/每日/假期/DND/可靠性 6 卡全部经它。
//   ReminderScreen.kt:1481-1502 IconBox 双分支:
//     Glasmio → 裸 Icon 23dp tint=color(primary), 无底板;
//     Material → Box 36 clip(small) primaryContainer + Icon 20 onPrimaryContainer。
//   ReminderScreen.kt:1382-1462 ReminderToggleRow 双分支:
//     Glasmio → SettingsListRow(trailing Switch, onClick 翻转, showDisclosure=false,
//       showTopSeparator 透传, titleColor=onSurface);
//     Material → Row padding(vertical 8) + itemStyle 标题 + bodySmall 副标题(可空) + Switch。
//   ReminderScreen.kt:1347-1375 ReminderTimeRow 双分支:
//     Glasmio → SettingsListRow(detail=time, onClick, showDisclosure=false);
//     Material → Row padding(vertical 12) + label itemStyle + time bodyLarge(16) Medium primary。
//   SettingsLayout.kt:79-86 headingStyle: Material=titleSmall+600 / Glasmio=labelLarge+Medium(500)。
//   ReminderScreen.kt:1180-1207 DND 行 = ReminderToggleRow(showTopSeparator = false)。
//   ReminderScreen.kt:1509-1567 ReminderReliabilityCard 标题 = titleSmall(14/20, 500)。
//   SettingsCards.kt:259 tabWidth Material=(w+32)*n+8; :187 Glasmio=(w+28)*n;
//     :262-265 controlHeight minimum = liquidGlass?48:44。
//   SegmentedSwitcher.kt:220 restingShape=RoundedCornerShape(12.dp)(非全圆角), 容器 r14 高 44 内距 4。
//
// 红绿: REMINDER_UI_ROOT 指向 git show HEAD 导出树时红(HEAD 卡壳恒 r16、IconBox 无 Glasmio
//   分支、ToggleRow 恒 SettingToggleRow、TimeRow 恒 Material), 工作树绿。kt 断言恒从 github/main 抽取。
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.REMINDER_UI_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const ANDROID_REPO = process.env.REMINDER_UI_ANDROID_REPO ?? process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const kt = (p) => execFileSync('git', ['-C', ANDROID_REPO, 'show', `github/main:${p}`], { encoding: 'utf8' });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const page = read('entry/src/main/ets/pages/ReminderPage.ets');
const cards = read('entry/src/main/ets/components/SettingsCards.ets');
const switcher = read('entry/src/main/ets/components/SegmentedSwitcher.ets');

const builder = (src, name) => {
  const i = src.indexOf(`@Builder ${name}(`);
  if (i < 0) return '';
  const j = src.indexOf('\n  }', i);
  return src.slice(i, j < 0 ? src.length : j);
};

// ── Android 真源防回退 ──

test('RU-K1 ReminderCard 双分支 (kt:1466-1480)', () => {
  const src = kt(`${KT_UI}/screen/mine/ReminderScreen.kt`);
  const card = src.slice(src.indexOf('private fun ReminderCard('), src.indexOf('private fun IconBox('));
  assert.match(card, /SettingsLayout\.isGlasmioSettings/);
  assert.match(card, /SettingsGroupedList \{\s*SettingsGroupedContent \{ content\(\) \}/);
  assert.match(card, /FlClashGlassShape\(26f\)/);
  assert.match(card, /SleepyTheme\.shapes\.large/);
  assert.match(card, /\.background\(colors\.surfaceContainer\)\s*\.padding\(16\.dp\)/);
});

test('RU-K2 IconBox 双分支: Glasmio 裸 23 primary / Material 36 small 底板 + 20 (kt:1481-1502)', () => {
  const src = kt(`${KT_UI}/screen/mine/ReminderScreen.kt`);
  const box = src.slice(src.indexOf('private fun IconBox('), src.indexOf('private fun SubDivider('));
  assert.match(box, /SettingsLayout\.isGlasmioSettings/);
  assert.match(box, /Modifier\.size\(23\.dp\)/);
  assert.match(box, /\.size\(36\.dp\)/);
  assert.match(box, /SleepyTheme\.shapes\.small/);
  assert.match(box, /colors\.primaryContainer/);
  assert.match(box, /Modifier\.size\(20\.dp\)/);
});

test('RU-K3 ReminderToggleRow / ReminderTimeRow Glasmio 走 SettingsListRow, showDisclosure=false (kt:1347-1462)', () => {
  const src = kt(`${KT_UI}/screen/mine/ReminderScreen.kt`);
  const time = src.slice(src.indexOf('private fun ReminderTimeRow('), src.indexOf('private fun ReminderToggleRow('));
  assert.match(time, /SettingsLayout\.isGlasmioSettings/);
  assert.match(time, /detail = time/);
  assert.match(time, /showDisclosure = false/);
  assert.match(time, /padding\(vertical = 12\.dp\)/);
  const toggle = src.slice(src.indexOf('private fun ReminderToggleRow('), src.indexOf('private fun fluidPrimaryLabel('));
  assert.match(toggle, /SettingsListRow\(/);
  assert.match(toggle, /onClick = \{ onCheckedChange\(!checked\) \}/);
  assert.match(toggle, /showDisclosure = false/);
  assert.match(toggle, /showTopSeparator = showTopSeparator/);
  assert.match(toggle, /padding\(vertical = 8\.dp\)/);
});

test('RU-K4 headingStyle: Material 600 / Glasmio labelLarge Medium; DND showTopSeparator=false; 可靠性标题 titleSmall (kt)', () => {
  const layout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  const hs = layout.slice(layout.indexOf('val headingStyle'), layout.indexOf('val itemStyle'));
  assert.match(hs, /labelLarge\.copy\(/);
  assert.match(hs, /FontWeight\.Medium/);
  assert.match(hs, /titleSmall\.copy\(fontWeight = FontWeight\.SemiBold\)/);
  const src = kt(`${KT_UI}/screen/mine/ReminderScreen.kt`);
  const dnd = src.slice(src.indexOf('reminder_class_dnd_title'));
  assert.match(dnd.slice(0, 900), /showTopSeparator = false/);
  const rel = src.slice(src.indexOf('private fun ReminderReliabilityCard('));
  assert.match(rel, /settings_reminder_permissions\), style = MaterialTheme\.typography\.titleSmall/);
});

test('RU-K5 SettingsCards tabWidth/controlHeight + SegmentedSwitcher restingShape 12 (kt:259/262-265/220)', () => {
  const src = kt(`${KT_UI}/component/SettingsCards.kt`);
  assert.match(src, /\+ 32\.dp\) \* options\.size \+ 8\.dp/);
  assert.match(src, /if \(LocalUiStyle\.current == UiStyle\.LiquidGlass\) 48\.dp else 44\.dp/);
  const sw = kt(`${KT_UI}/component/SegmentedSwitcher.kt`);
  assert.match(sw, /val restingShape = if \(glassActive\) RoundedCornerShape\(50\) else RoundedCornerShape\(12\.dp\)/);
  assert.match(sw, /val trackShape = if \(glassActive\) RoundedCornerShape\(50\) else RoundedCornerShape\(14\.dp\)/);
});

// ── 鸿蒙实现契约 ──

test('RU-H1 ReminderCardShell: Glasmio SettingsGroupedList+SettingsGroupedContent / Material dockTheme 26:large + surfaceContainer + 左右 16', () => {
  // ArkTS arkts-no-standalone-this 禁止 @Builder 方法参数收含 this 的 lambda,
  // 卡壳落地为 @Component ReminderCardShell + @BuilderParam 尾随闭包(与 SettingsGroupedList 同法)
  const i = page.indexOf('struct ReminderCardShell {');
  assert.ok(i >= 0, 'ReminderCardShell 组件缺失');
  const card = page.slice(page.lastIndexOf('@Component', i), page.indexOf('@Entry', i));
  assert.match(card, /@BuilderParam content: \(\) => void;/);
  assert.match(card, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  assert.match(card, /SettingsGroupedList\(\) \{\s*SettingsGroupedContent\(\{ verticalInset: 0, verticalSpace: 0 \}\) \{\s*this\.content\(\)/);
  assert.match(card, /DOCK_THEME_LIQUID_GLASS\s*\?\s*SettingsLayout\.liquidGlassGroupShapeRadius\(\)\s*:\s*SleepyShapes\.large/);
  assert.match(card, /\.backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\)/);
  // 上下内距只由行提供, 卡壳只留左右
  assert.match(card, /\.padding\(\{ left: SettingsLayout\.cardInset, right: SettingsLayout\.cardInset \}\)/);
  assert.doesNotMatch(card, /\.padding\(16\)/);
});

test('RU-H2 六张卡全部经 ReminderCardShell, 页内无裸 padding(16).borderRadius(16) 卡壳', () => {
  const calls = (page.match(/ReminderCardShell\(\) \{/g) ?? []).length;
  assert.equal(calls, 6);
  assert.ok(!/\.padding\(16\)\.borderRadius\(16\)/.test(page), '仍存在恒 r16 裸卡壳');
});

test('RU-H3 SwitchRow: IconBox 双分支(裸23 primary / 36 small 底板+20 onPrimaryContainer), 标题 itemStyle 常规', () => {
  const row = builder(page, 'SwitchRow');
  assert.match(row, /this\.glasmioSettings\(\)/);
  assert.match(row, /this\.SwitchRowIcon\(\$\$\.icon, 23\)/);
  assert.match(row, /this\.SwitchRowIconBox\(\$\$\.icon\)/);
  assert.match(row, /SettingsLayout\.itemStyle\.fontSize/);
  assert.match(row, /\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
  assert.match(row, /\.constraintSize\(\{ minHeight: \$\$\.minRowHeight \?\? 52 \}\)/);
  assert.match(row, /\.padding\(\{ top: SettingsLayout\.rowInset, bottom: SettingsLayout\.rowInset \}\)/);
  const box = builder(page, 'SwitchRowIconBox');
  assert.match(box, /this\.SwitchRowIcon\(icon, 20\)/);
  assert.match(page, /return this\.glasmioSettings\(\) \? colors\(this\.isDark\)\.primary : colors\(this\.isDark\)\.onPrimaryContainer;/);
  assert.match(box, /\.width\(36\)\.height\(36\)\.borderRadius\(SleepyShapes\.small\)/);
  assert.match(box, /\.backgroundColor\(colors\(this\.isDark\)\.primaryContainer\)/);
});

test('RU-H4 ReminderToggleRow: Glasmio SettingsListRow(trailing Switch/整行翻转/showDisclosure 0/hasLeadingInset) / Material v12 min52 + itemStyle', () => {
  const row = builder(page, 'ReminderToggleRow');
  assert.match(row, /ReminderToggleRow\(\$\$: ReminderToggleRowParams\)/);
  assert.match(row, /SettingsListRow\(\{/);
  assert.match(row, /hasTrailing: true/);
  assert.match(row, /trailing: \(\): void => \{ this\.RowSwitch\(\{ checked: \$\$\.checked, onCheckedChange: \$\$\.onCheckedChange \}\); \}/);
  assert.match(row, /onActivated: \(\): void => \{ \$\$\.onCheckedChange\(!\$\$\.checked\); \}/);
  assert.match(row, /showDisclosure: 0/);
  assert.match(row, /showTopSeparator: \$\$\.showTopSeparator \?\? true/);
  assert.match(row, /hasLeadingInset: true/);
  assert.match(row, /toggleableState: \$\$\.checked \? 2 : 1/);
  assert.match(row, /interactionRole: AccessibilityRoleType\.SWITCH/);
  assert.match(row, /\.padding\(\{ top: SettingsLayout\.rowInset, bottom: SettingsLayout\.rowInset \}\)/);
  assert.match(row, /\.constraintSize\(\{ minHeight: SettingsLayout\.minRowHeight \}\)/);
  assert.match(row, /SettingsLayout\.itemStyle\.fontSize/);
  assert.match(row, /if \(\$\$\.subtitle !== ''\)/);
});

test('RU-H5 ReminderTimeRow: Glasmio SettingsListRow(detail=time, showDisclosure 0) / Material v12 + labelLarge Medium primary', () => {
  const row = builder(page, 'ReminderTimeRow');
  assert.match(row, /detail: \$\$\.time/);
  assert.match(row, /showDisclosure: 0/);
  assert.match(row, /hasOnClick: true/);
  assert.match(row, /\.padding\(\{ top: 12, bottom: 12 \}\)/);
  // 示例紧跟标题放在同一行里, 不再另起一段隔开
  assert.match(row, /subtitle: \$\$\.example/);
  assert.match(row, /Column\(\{ space: SettingsLayout\.descriptionGap \}\) \{\s*Text\(\$\$\.label\)[\s\S]*?Text\(\$\$\.example\)/);
  // 能点的状态行只占文字高度, 点按范围用 responseRegion 外扩
  assert.doesNotMatch(page, /=== false \? 48 : 0/);
  assert.match(row, /\.fontSize\(SleepyTypography\.labelLarge\.fontSize\)\.fontWeight\(FontWeight\.Medium\)\.fontColor\(colors\(this\.isDark\)\.primary\)/);
});

test('RU-H6 每日/明日时间行走 ReminderTimeRow 委托; DND 行 showTopSeparator=false; ToggleRow 委托 ReminderToggleRow', () => {
  assert.match(page, /this\.ReminderTimeRow\(\{ label: \$r\('app\.string\.reminder_daily_time_label'\), time: this\.dailyTime,/);
  assert.match(page, /this\.ReminderTimeRow\(\{ label: \$r\('app\.string\.reminder_tomorrow_time_label'\), time: this\.tomorrowTime,/);
  const dnd = page.slice(page.indexOf('reminder_class_dnd_title'));
  assert.match(dnd.slice(0, 700), /ClassDndScheduler\.setEnabled\(getContext\(this\), on\);\s*this\.applyNotifications\(\);\s*\}, showTopSeparator: false \}\)/);
  const tr = builder(page, 'ToggleRow');
  assert.match(tr, /this\.ReminderToggleRow\(\{ title: \$\$\.title, subtitle: \$\$\.subtitle, checked: \$\$\.checked, onCheckedChange: \$\$\.onCheckedChange \}\)/);
  assert.ok(!/SettingToggleRow\(/.test(page), 'ReminderPage 仍在用 SettingToggleRow');
});

test('RU-H7 假期规则卡标题 itemStyle + 可靠性标题 cardTitleStyle', () => {
  const holiday = page.slice(page.indexOf('reminder_date_rules_title'));
  assert.match(holiday.slice(0, 600), /\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
  const rel = page.slice(page.indexOf("Text($r('app.string.settings_reminder_permissions'))"));
  assert.match(rel.slice(0, 400), /SettingsLayout\.cardTitleStyle\.fontSize/);
  assert.match(rel.slice(0, 400), /SettingsLayout\.cardTitleStyle\.lineHeight/);
  assert.match(rel.slice(0, 400), /SettingsLayout\.cardTitleStyle\.fontWeight/);
});

test('RU-H8 SettingsChoiceControl 段宽 (w+12)*n+4; controlHeight min 48/44; 无死常量', () => {
  assert.match(cards, /const CHOICE_SEGMENT_PAD: number = 12;/);
  assert.match(cards, /\(this\.segmentWidth\(\) \+ CHOICE_SEGMENT_PAD\) \* this\.labels\.length \+ SleepySpacing\.xs <= this\.containerWidth/);
  assert.match(cards, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 48 : CHOICE_CONTROL_MIN_HEIGHT/);
  assert.ok(!/SEGMENTED_SWITCHER_HEIGHT|FLAT_/.test(cards), '死常量回潮');
});

test('RU-H9 SegmentedSwitcher 双分支: classic thumb r12/轨道 r14/高 44; glass r50% 胶囊/inset 2-0-2/visual max32/occupied?:48/surfaceContainerHigh (kt:219-264/370/484)', () => {
  // classic 几何保留
  assert.match(switcher, /return this\.glass\(\) \? '50%' : 12;/);
  assert.match(switcher, /return this\.glass\(\) \? '50%' : 14;/);
  assert.match(switcher, /return 44;/);
  assert.ok(!/\.borderRadius\(18\)/.test(switcher), 'thumb r18 回潮');
  // glass 几何 (kt:219-221/255/259-264)
  assert.match(switcher, /@Prop occupiedHeight: number = 0;/);
  assert.match(switcher, /return this\.glass\(\) \? 2 : 4;/);   // verticalInset
  assert.match(switcher, /return this\.glass\(\) \? 0 : 4;/);   // horizontalInset
  assert.match(switcher, /return this\.glass\(\) \? 2 : 0;/);   // lensInset
  assert.match(switcher, /Math\.max\(32, maxTextH \+ 4\)/);      // visualHeight
  assert.match(switcher, /this\.occupiedHeight > 0 \? this\.occupiedHeight : 48/);
  assert.match(switcher, /Math\.max\(occupied, this\.visualHeight\(\)\)/);
  assert.match(switcher, /surfaceContainerHigh : colors\(this\.isDark\)\.surfaceContainer;/);
  // badge glass 9/11 (kt:223-227)
  assert.match(switcher, /\.fontSize\(this\.glass\(\) \? 9 : 11\)/);
  assert.match(switcher, /\.lineHeight\(this\.glass\(\) \? 11 : 15\)/);
});

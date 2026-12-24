// ScheduleDisplayPage ↔ Android ScheduleDisplayScreen/ScheduleDisplayGroups 契约 (2026-12-13)。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2)。
//   Screen kt:186-247: 单 Scroll + Column(spacedBy cardGap) + padding(bottom = Spacing.lg + navExtra);
//     SettingsSection(common, first) / SettingsSection(views) {
//       SettingsCard(week){WeekDisplaySettings} / SettingsCard(grid){GridDisplaySettings} /
//       AppearanceNavigationRow / SettingsCard(conflict){DisplaySettingsGroup(rich=true){
//         ScheduleDisplayContent(CONFLICT)}} / SettingsCard(holiday){HolidayDisplaySettings} }。
//   Groups kt:44-70 DisplaySettingsGroup: Glasmio → SettingsGroupedList{rich?GroupedContent(h20 v16):裸};
//     Material → Surface(shapes.large, surfaceContainer){Column padding16 spacedBy12}。
//   Groups kt:254/302 Week/Grid = DisplaySettingsGroup(rich=true){ Content(section) ← Column(spacedBy8); 行集 };
//   Groups kt:381 Holiday = DisplaySettingsGroup(rich=true){ 开关×3 + 样式标题 + Switcher(v12, Highest) } 无内层列;
//   Screen kt:121-131 CONFLICT Switcher containerColor=Highest; Groups kt:307-317/400-410 同;
//   Groups kt:352-356 晚间时间 = TimePickerField(value, label="", width150) 共享非 compact 字段;
//   SettingsLayout kt:59/61 LocalSettingsRowsAlreadyInset=false / LocalMaterialOptionRowInset=0 根默认;
//   SettingsLayout kt:452-530 SettingsPreferenceEntry Glasmio: minH 68/52, v12/8, h alreadyInset?0:16,
//     trailing Spacer12, leading Box(h4)+Spacer12。
// 红绿: SCHEDULE_DISPLAY_PARITY_ROOT 指向 git show HEAD 导出树时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.SCHEDULE_DISPLAY_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const readShared = (p) => fs.readFileSync(path.join(repoRoot, p), 'utf8');
const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', androidRoot, 'show', `${revision}:${p}`], { encoding: 'utf8' });
const KT_MINE = 'app/src/main/java/com/lingion/sleepy/ui/screen/mine';
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const page = read('entry/src/main/ets/pages/ScheduleDisplayPage.ets');
const layout = readShared('entry/src/main/ets/components/SettingsLayout.ets');
const pickers = readShared('entry/src/main/ets/components/DateTimePickers.ets');

const builder = (src, name) => {
  const i = src.indexOf(`@Builder ${name}(`);
  assert.ok(i >= 0, `builder ${name} missing`);
  const j = src.indexOf('{', src.indexOf(')', i));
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

test('SD-K1 Android 四组均经 DisplaySettingsGroup(richContent=true), CONFLICT 无子标题 (Screen kt:236, Groups kt:254/302/381)', () => {
  const groups = kt(`${KT_MINE}/ScheduleDisplayGroups.kt`);
  const screen = kt(`${KT_MINE}/ScheduleDisplayScreen.kt`);
  for (const fn of ['WeekDisplaySettings', 'GridDisplaySettings', 'HolidayDisplaySettings']) {
    const i = groups.indexOf(`internal fun ${fn}(`);
    assert.ok(i >= 0, fn);
    assert.match(groups.slice(i, i + 1600), /DisplaySettingsGroup\(richContent = true\)/, fn);
  }
  const conflict = screen.slice(screen.indexOf('settings_conflict_style'), screen.indexOf('settings_appearance_holidays'));
  assert.match(conflict, /DisplaySettingsGroup\(richContent = true\)/);
  assert.match(conflict, /DisplayStyleSection\.CONFLICT/);
  // section != ALL 时不画 labelMedium 子标题
  const content = screen.slice(screen.indexOf('fun ScheduleDisplayContent('));
  assert.match(content, /if \(section == DisplayStyleSection\.ALL\) \{\s*\/\/[\s\S]*?Text\(/);
});

test('SD-K2 Android 三处 SegmentedSwitcher containerColor=Highest; trigger 分段无覆写 (Screen kt:121-131, Groups kt:307-317/400-410)', () => {
  const screen = kt(`${KT_MINE}/ScheduleDisplayScreen.kt`);
  const groups = kt(`${KT_MINE}/ScheduleDisplayGroups.kt`);
  const conflict = screen.slice(screen.indexOf('settings_conflict_stack'));
  assert.match(conflict.slice(0, 900), /containerColor = MaterialTheme\.colorScheme\.surfaceContainerHighest/);
  const grid = groups.slice(groups.indexOf('settings_grid_sub_room'));
  assert.match(grid.slice(0, 700), /containerColor = MaterialTheme\.colorScheme\.surfaceContainerHighest/);
  const holiday = groups.slice(groups.indexOf('settings_holiday_style_grey'));
  assert.match(holiday.slice(0, 700), /containerColor = MaterialTheme\.colorScheme\.surfaceContainerHighest/);
  const trigger = groups.slice(groups.indexOf('settings_nearest_busy_day_trigger\''));
  const triggerBlock = trigger.slice(0, trigger.indexOf('SettingToggleRow', 100));
  assert.ok(!/containerColor/.test(triggerBlock), 'trigger switcher keeps default surfaceContainer');
});

test('SD-K3 Android 晚间时间 = 共享 TimePickerField(label="", width150), 内层 Content Column spacedBy8 (Groups kt:352-356, Screen kt:68)', () => {
  const groups = kt(`${KT_MINE}/ScheduleDisplayGroups.kt`);
  const evening = groups.slice(groups.indexOf('settings_grid_evening_start'));
  assert.match(evening.slice(0, 700), /TimePickerField\(/);
  assert.match(evening.slice(0, 700), /label = ""/);
  assert.match(evening.slice(0, 700), /Modifier\.width\(150\.dp\)/);
  const screen = kt(`${KT_MINE}/ScheduleDisplayScreen.kt`);
  const content = screen.slice(screen.indexOf('fun ScheduleDisplayContent('), screen.indexOf('@OptIn'));
  assert.match(content, /Column\(modifier = modifier, verticalArrangement = Arrangement\.spacedBy\(8\.dp\)\)/);
});

test('SD-H1 DisplayGroupShell 双分支: Glasmio GroupedList+GroupedContent(h20 v16) / Material large16+surfaceContainer+padding16 space cardGap', () => {
  const i = page.indexOf('struct DisplayGroupShell {');
  assert.ok(i >= 0, 'DisplayGroupShell missing');
  const shell = page.slice(page.lastIndexOf('@Component', i), page.indexOf('@Entry', i));
  assert.match(shell, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  assert.match(shell, /SettingsGroupedList\(\) \{/);
  assert.match(shell, /horizontalInset: 20,\s*verticalInset: 16/);
  assert.match(shell, /Column\(\{ space: SettingsLayout\.cardGap \}\)/);
  assert.match(shell, /\.padding\(16\)/);
  assert.match(shell, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(shell, /\.backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\)/);
});

test('SD-H2 四个 content builder 全部经 DisplayGroupShell(rich=true), 无裸卡壳/多余闭合层', () => {
  for (const name of ['WeekContent', 'GridContent', 'ConflictContent', 'HolidayContent']) {
    const body = builder(page, name);
    assert.match(body, /DisplayGroupShell\(\{ richContent: true \}\)/, `${name} must route through shell`);
    assert.ok(!/\.borderRadius\(SleepyShapes\.large\)/.test(body), `${name} has bare card shell`);
  }
  // WEEK/GRID/CONFLICT 内层 Column spacedBy8 = Android ScheduleDisplayContent; HOLIDAY 无内层列
  assert.match(builder(page, 'WeekContent'), /Column\(\{ space: 8 \}\)/);
  assert.match(builder(page, 'GridContent'), /Column\(\{ space: 8 \}\)/);
  assert.match(builder(page, 'ConflictContent'), /Column\(\{ space: 8 \}\)/);
  assert.ok(!/Column\(\{ space: 8 \}\)/.test(builder(page, 'HolidayContent')), 'Holiday has no inner spaced column');
});

test('SD-H3 三处 containerHighest: true; trigger 分段保持默认', () => {
  const grid = builder(page, 'GridContent');
  const gridSwitcher = grid.slice(grid.indexOf('settings_grid_sub_room'));
  assert.match(gridSwitcher.slice(0, 800), /containerHighest: true/);
  const conflict = builder(page, 'ConflictContent');
  assert.match(conflict, /containerHighest: true/);
  const holiday = builder(page, 'HolidayContent');
  assert.match(holiday, /containerHighest: true/);
  const trigger = page.slice(page.indexOf("settings_nearest_busy_day_trigger'"));
  const triggerBlock = trigger.slice(0, trigger.indexOf('settings_nearest_busy_day_trigger_sub'));
  assert.ok(!/containerHighest/.test(triggerBlock), 'trigger switcher keeps default surfaceContainer');
});

test('SD-H4 晚间时间字段 = 共享 TimePickerField(label="", width150), 手搓 Text 字段与 openEveningTimePicker 已删', () => {
  const grid = builder(page, 'GridContent');
  const evening = grid.slice(grid.indexOf('settings_grid_evening_start'));
  assert.match(evening.slice(0, 900), /TimePickerField\(\{/);
  assert.match(evening.slice(0, 900), /label: ''/);
  assert.match(evening.slice(0, 900), /\}\)\.width\(150\)/);
  assert.match(evening.slice(0, 900), /setGridEveningStart\(getContext\(this\), v\)/);
  assert.ok(!page.includes('openEveningTimePicker'), 'hand-rolled picker must be removed');
  assert.ok(!/\.width\(150\)\.height\(56\)\.padding\(16\)/.test(page), 'hand-rolled field geometry must be removed');
});

test('SD-H5 TimePickerField label 空串原样透传 (kt Text(label) 真空标签), 不再回退 course_field_week', () => {
  const tp = pickers.slice(pickers.indexOf('export struct TimePickerField'));
  const resolved = tp.slice(tp.indexOf('private resolvedLabel()'), tp.indexOf('private compactHorizontalPadding()'));
  assert.match(resolved, /return this\.label;/);
  assert.ok(!resolved.includes('course_field_week'), 'empty label must stay empty (Groups kt:355 label="")');
});

test('SD-H6 页底 padding = sectionGap(24) 对齐 Spacing.lg + navExtra(子页0); 页面根 Provide 两 CompositionLocal 默认值', () => {
  assert.match(page, /bottom: SettingsLayout\.sectionGap \}/);
  assert.match(page, /@Provide\(\{allowOverride: 'settingsMaterialOptionRowInset'\}\) materialOptionRowInset: number = 0;/);
  assert.match(page, /@Provide\(\{allowOverride: 'settingsRowsAlreadyInset'\}\) rowsAlreadyInset: boolean = false;/);
  const ktLayout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  assert.match(ktLayout, /LocalSettingsRowsAlreadyInset = compositionLocalOf \{ false \}/);
  assert.match(ktLayout, /LocalMaterialOptionRowInset = compositionLocalOf \{ 0\.dp \}/);
});

test('SD-H7 SettingsGroupedContent Provide rowsAlreadyInset=true; SettingsGroupedList 圆角双分支 26/16', () => {
  assert.match(layout, /@Provide\(\{allowOverride: 'settingsRowsAlreadyInset'\}\) rowsAlreadyInset: boolean = true;/);
  const list = layout.slice(layout.indexOf('export struct SettingsGroupedList'), layout.indexOf('export struct SettingsGroupedRowSurface'));
  assert.match(list, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS\s*\n\s*\? SettingsLayout\.liquidGlassGroupShapeRadius\(\) : SettingsLayout\.groupShapeRadius\(\)/);
});

test('SD-H8 SettingsPreferenceEntry Glasmio 分支: minH 68/52 + v12/8 + h alreadyInset?0:16 + trailing Spacer12 + leading h4+Spacer12 (kt:452-530)', () => {
  const entry = layout.slice(layout.indexOf('export struct SettingsPreferenceEntry'), layout.indexOf('export struct SettingsSection {'));
  assert.match(entry, /@Consume\('settingsRowsAlreadyInset'\) rowsAlreadyInset: boolean;/);
  assert.match(entry, /\(this\.hasDescription\(\) \|\| this\.hasContent\) \? 68 : SettingsLayout\.minRowHeight/);
  assert.match(entry, /\(this\.hasDescription\(\) \|\| this\.hasContent\) \? 12 : 8/);
  assert.match(entry, /\(this\.hasLeadingInset \|\| this\.rowsAlreadyInset\) \? 0 : SettingsLayout\.cardInset/);
  assert.match(entry, /\.padding\(\{ left: 4, right: 4 \}\)/);
  assert.match(entry, /Column\(\)\.width\(12\)/);
  // kt:452-530 Entry 本体无 showDisclosure/chevron — 箭头只在 SettingsListRow Glasmio trailing (kt:370-381)
  assert.doesNotMatch(entry, /ic_chevron_right/);
  assert.doesNotMatch(entry, /showDisclosure/);
  const trailing = layout.slice(layout.indexOf('struct SettingsRowGlassTrailing'), layout.indexOf('export struct SettingsGroupedList'));
  assert.match(trailing, /\.width\(8\)\s*\n\s*\.constraintSize\(\{ minHeight: 22 \}\)/);
  assert.match(trailing, /SettingsLayout\.tertiaryContentColor\(this\.isDark\)/);
  const ktLayout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  assert.match(ktLayout, /val minimumHeight = if \(hasDescription \|\| content != null\) 68\.dp else 52\.dp/);
  assert.match(ktLayout, /padding\(vertical = if \(content != null \|\| hasDescription\) 12\.dp else 8\.dp\)/);
  assert.match(ktLayout, /tertiaryContent = MaterialTheme\.colorScheme\.onSurfaceVariant\.copy\(alpha = \.72f\)/);
});

test('SD-H9 ToggleRow Glasmio 走 SettingsPreferenceEntry(trailing Switch/整行翻转/Role.Switch), Material 走 SettingToggleRow', () => {
  const row = builder(page, 'ToggleRow');
  assert.match(row, /this\.glasmioSettings\(\)/);
  assert.match(row, /SettingsPreferenceEntry\(\{/);
  assert.match(row, /interactionRole: AccessibilityRoleType\.SWITCH/);
  assert.match(row, /toggleableState: \$\$\.checked \? 2 : 1/);
  assert.match(row, /SettingToggleRow\(\{/);
});

test('SD-H10 灰显样式/实验室标题双分支保留: Glasmio SettingsFooter / classic itemStyle 14 (Groups kt:325-330/395-398)', () => {
  const grid = builder(page, 'GridContent');
  const exp = grid.slice(grid.indexOf('settings_appearance_advanced_experimental') - 200);
  assert.match(exp, /SettingsFooter\(\{ text: \$r\('app\.string\.settings_appearance_advanced_experimental'\) \}\)/);
  assert.match(exp, /Divider\(\)\.color\(SettingsLayout\.separatorColor\(this\.isDark\)\)/);
  const holiday = builder(page, 'HolidayContent');
  assert.match(holiday, /SettingsFooter\(\{ text: \$r\('app\.string\.settings_holiday_style'\) \}\)/);
  assert.match(holiday, /Text\(\$r\('app\.string\.settings_holiday_style'\)\)\.fontSize\(14\)/);
  // Switcher padding(vertical=12) 无水平 margin
  assert.match(holiday, /\.margin\(\{ top: 12, bottom: 12 \}\)/);
});

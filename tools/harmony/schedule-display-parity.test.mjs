// ScheduleDisplayPage ↔ Android ScheduleDisplayScreen/ScheduleDisplayGroups 契约 (2026-12-13)。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2)。
//   DisplaySettingsGroup = SettingsGroupedList(content): 只给卡面, 行自带内距, 不再有 richContent 与第二层内距。
//   DisplayBlock: 滑杆、多选控件等非标准行的内距(左右 displayBlockInset, 上下 rowInset, 间距 cardGap)。
//   Week/Grid/Conflict/Holiday 直接放进折叠卡 SettingsCard, 不再套 DisplaySettingsGroup。
//   多选控件统一走 SettingsChoiceControl(轨道高 44, 卡内 surfaceContainerHighest)。
//   晚间时间 = TimePickerField(value, label="", width150) 共享非 compact 字段。
//   SettingsPreferenceEntry 液态玻璃: 最小高 minRowHeight, 文字列上下 rowInset, 前导图标无额外左右内距。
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

test('SD-K1 Android 分组只给卡面, Week/Grid/Holiday/Conflict 直接用 DisplayBlock, 只有 ALL 画子标题', () => {
  const groups = kt(`${KT_MINE}/ScheduleDisplayGroups.kt`);
  const screen = kt(`${KT_MINE}/ScheduleDisplayScreen.kt`);
  assert.match(groups, /internal fun DisplaySettingsGroup\(content: @Composable ColumnScope\.\(\) -> Unit\) = SettingsGroupedList\(content\)/);
  assert.match(groups, /internal fun DisplayBlock[\s\S]{0,300}?\.padding\(horizontal = displayBlockInset\(\), vertical = SettingsLayout\.rowInset\),\s*verticalArrangement = Arrangement\.spacedBy\(SettingsLayout\.cardGap\)/);
  for (const fn of ['WeekDisplaySettings', 'GridDisplaySettings', 'HolidayDisplaySettings']) {
    const i = groups.indexOf(`internal fun ${fn}(`);
    assert.ok(i >= 0, fn);
    const next = groups.indexOf('internal fun ', i + 20);
    const body = groups.slice(i, next < 0 ? groups.length : next);
    assert.match(body, /DisplayBlock \{/, fn);
    assert.doesNotMatch(body, /DisplaySettingsGroup/, fn);
  }
  const conflictStart = screen.search(/title = stringResource\(R\.string\.settings_conflict_style\),\s*expanded/);
  assert.ok(conflictStart >= 0, 'conflict card');
  const conflict = screen.slice(conflictStart, screen.indexOf('settings_appearance_holidays', conflictStart));
  assert.match(conflict, /DisplayBlock \{\s*ScheduleDisplayContent\(\s*section = DisplayStyleSection\.CONFLICT/);
  assert.doesNotMatch(conflict, /DisplaySettingsGroup/);
  // section != ALL 时不画子标题
  const content = screen.slice(screen.indexOf('fun ScheduleDisplayContent('));
  assert.match(content, /if \(section == DisplayStyleSection\.ALL\) \{\s*\/\/[\s\S]*?Text\(/);
});

test('SD-K2 Android 四处多选走 SettingsChoiceControl: 轨道 44, 卡内 Highest, 调用处不覆写', () => {
  const screen = kt(`${KT_MINE}/ScheduleDisplayScreen.kt`);
  const groups = kt(`${KT_MINE}/ScheduleDisplayGroups.kt`);
  const cards = kt(`${KT_UI}/component/SettingsCards.kt`);
  assert.match(cards, /trackHeight = 44\.dp,\s*containerColor = if \(onPage\) null else colors\.surfaceContainerHighest/);
  for (const [src, key] of [
    // 冲突样式的选项列表写在控件前面, 用选中下标定位控件内部
    [screen, 'options.mapIndexed { index, (_, label) -> index to label }'],
    [groups, 'R.string.settings_grid_sub_room)'],
    [groups, 'R.string.settings_holiday_style_grey)'],
    [groups, 'R.string.settings_nearest_busy_day_trigger_after_classes)'],
  ]) {
    const at = src.indexOf(key);
    assert.ok(at >= 0, key);
    const start = src.lastIndexOf('SettingsChoiceControl(', at);
    assert.ok(start >= 0 && at - start < 500, key);
    const call = src.slice(start, src.indexOf('onSelect', at) + 200);
    assert.doesNotMatch(call, /containerColor|onPage = true/, key);
  }
});

test('SD-K3 Android 晚间时间 = 共享 TimePickerField(label="", width150), 内层 Content Column 间距 cardGap', () => {
  const groups = kt(`${KT_MINE}/ScheduleDisplayGroups.kt`);
  const evening = groups.slice(groups.indexOf('settings_grid_evening_start'));
  assert.match(evening.slice(0, 700), /TimePickerField\(/);
  assert.match(evening.slice(0, 700), /label = ""/);
  assert.match(evening.slice(0, 700), /Modifier\.width\(150\.dp\)/);
  const screen = kt(`${KT_MINE}/ScheduleDisplayScreen.kt`);
  const content = screen.slice(screen.indexOf('fun ScheduleDisplayContent('), screen.indexOf('@OptIn'));
  assert.match(content, /Column\(modifier = modifier, verticalArrangement = Arrangement\.spacedBy\(SettingsLayout\.cardGap\)\)/);
});

test('SD-H1 DisplayGroupShell 只包 SettingsGroupedList; DisplayBlock 给非标准行内距', () => {
  const i = page.indexOf('struct DisplayGroupShell {');
  assert.ok(i >= 0, 'DisplayGroupShell missing');
  const shell = page.slice(i, page.indexOf('@Component', i));
  assert.match(shell, /build\(\) \{\s*SettingsGroupedList\(\) \{\s*this\.content\(\)\s*\}\s*\}/);
  assert.doesNotMatch(page, /richContent|SettingsGroupedContent\(/);
  const j = page.indexOf('struct DisplayBlock {');
  assert.ok(j >= 0, 'DisplayBlock missing');
  const block = page.slice(j, page.indexOf('@Entry', j));
  assert.match(block, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? SettingsLayout\.cardInset : this\.materialInset/);
  assert.match(block, /Column\(\{ space: SettingsLayout\.cardGap \}\)/);
  assert.match(block, /top: SettingsLayout\.rowInset,\s*bottom: SettingsLayout\.rowInset/);
  // 直接放进分组列表的行与块必须显式带上经典样式的左右内距
  const body = page.slice(page.indexOf('PageBody() {'), page.indexOf('private cardBlockInset('));
  assert.equal((body.match(/DisplayGroupShell\(\) \{/g) ?? []).length, 3);
  const toggles = (body.match(/this\.ToggleRow\(\{/g) ?? []).length;
  assert.equal(toggles, 9);
  assert.equal((body.match(/rowInset: SettingsLayout\.cardInset \}\);/g) ?? []).length, toggles);
  assert.match(body, /DisplayBlock\(\{ materialInset: SettingsLayout\.cardInset \}\)/);
  assert.equal((body.match(/this\.GroupDivider\(\);/g) ?? []).length, 2);
});

test('SD-H2 四个 content builder 直接放进折叠卡: 无第二层分组, 非标准行走 DisplayBlock', () => {
  for (const name of ['WeekContent', 'GridContent', 'ConflictContent', 'HolidayContent']) {
    const body = builder(page, name);
    assert.doesNotMatch(body, /DisplayGroupShell|SettingsGroupedList/, name);
    assert.equal((body.match(/DisplayBlock\(\) \{/g) ?? []).length, 1, name);
    assert.doesNotMatch(body, /space: 8 \}|SleepyShapes\.large|rowInset: SettingsLayout\.cardInset/, name);
  }
  // 副信息多选与两条滑杆同在一个块里
  assert.match(builder(page, 'GridContent'), /DisplayBlock\(\) \{[\s\S]*settings_pill_corner[\s\S]*settings_grid_sub_info[\s\S]*\n    \}\n\s*this\.ToggleRow\(\{ label: \$r\('app\.string\.settings_grid_alias'\)/);
});

test('SD-H3 四处多选一走 SettingsChoiceControl, 卡内轨道 Highest', () => {
  for (const name of ['GridContent', 'ConflictContent', 'HolidayContent']) {
    assert.match(builder(page, name), /SettingsChoiceControl\(\{/, name);
  }
  assert.equal((page.match(/SettingsChoiceControl\(\{/g) ?? []).length, 4);
  assert.doesNotMatch(page, /SegmentedSwitcher\(\{|onPage: true/);
  assert.match(readShared('entry/src/main/ets/components/SettingsCards.ets'), /containerHighest: !this\.onPage/);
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

test('SD-H8 SettingsPreferenceEntry 液态玻璃: 最小高 minRowHeight, 文字列上下 rowInset, 前导 + Spacer12', () => {
  const entry = layout.slice(layout.indexOf('export struct SettingsPreferenceEntry'), layout.indexOf('export struct SettingsSection {'));
  assert.match(entry, /@Consume\('settingsRowsAlreadyInset'\) rowsAlreadyInset: boolean;/);
  assert.match(entry, /\.constraintSize\(\{ minHeight: SettingsLayout\.minRowHeight \}\)/);
  assert.doesNotMatch(entry, /\b68\b|glassVerticalPadding|\? 12 : 8|left: 4, right: 4/);
  assert.match(entry, /\.layoutWeight\(1\)\s*\.alignItems\(HorizontalAlign\.Start\)\s*\.padding\(\{ top: SettingsLayout\.rowInset, bottom: SettingsLayout\.rowInset \}\)/);
  assert.match(entry, /\(this\.hasLeadingInset \|\| this\.rowsAlreadyInset\) \? 0 : SettingsLayout\.cardInset/);
  assert.match(entry, /Column\(\)\.width\(12\)/);
  assert.equal((entry.match(/\.opacity\(SettingsLayout\.enabledAlpha\(this\.isInteractive\)\)/g) ?? []).length, 2);
  // Entry 本体无 showDisclosure/chevron — 箭头只在 SettingsListRow 液态玻璃尾部
  assert.doesNotMatch(entry, /ic_chevron_right/);
  assert.doesNotMatch(entry, /showDisclosure/);
  const trailing = layout.slice(layout.indexOf('struct SettingsRowGlassTrailing'), layout.indexOf('export struct SettingsGroupedList'));
  assert.match(trailing, /\.width\(16\)\s*\n\s*\.constraintSize\(\{ minHeight: 22 \}\)/);
  assert.match(trailing, /SettingsLayout\.tertiaryContentColor\(this\.isDark\)/);
  assert.match(layout, /static tertiaryContentColor\(isDark: boolean\): string \{\s*return withAlpha\(colors\(isDark\)\.onSurfaceVariant, SettingsAlpha\.highContent\);/);
  const ktLayout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  const ktEntry = ktLayout.slice(ktLayout.indexOf('fun SettingsPreferenceEntry('), ktLayout.indexOf('fun SettingsSection('));
  assert.match(ktEntry, /\.heightIn\(min = SettingsLayout\.minRowHeight\)/);
  assert.doesNotMatch(ktEntry, /68\.dp/);
  assert.match(ktEntry, /modifier = Modifier\.weight\(1f\)\.padding\(vertical = SettingsLayout\.rowInset\)/);
  assert.match(ktEntry, /Box\(Modifier\.alpha\(if \(enabled\) 1f else SleepyTheme\.Alpha\.disabled\)\) \{ leading\(\) \}/);
  assert.match(ktLayout, /tertiaryContent = MaterialTheme\.colorScheme\.onSurfaceVariant\.copy\(alpha = SleepyTheme\.Alpha\.highContent\)/);
});

test('SD-H9 ToggleRow Glasmio 走 SettingsPreferenceEntry(trailing Switch/整行翻转/Role.Switch), Material 走 SettingToggleRow', () => {
  const row = builder(page, 'ToggleRow');
  assert.match(row, /this\.glasmioSettings\(\)/);
  assert.match(row, /SettingsPreferenceEntry\(\{/);
  assert.match(row, /interactionRole: AccessibilityRoleType\.SWITCH/);
  assert.match(row, /toggleableState: \$\$\.checked \? 2 : 1/);
  assert.match(row, /SettingToggleRow\(\{/);
});

test('SD-H10 灰显样式标题走 itemStyle; 说明文字两种风格同一画法, 不用页脚组件', () => {
  const grid = builder(page, 'GridContent');
  assert.match(grid, /Divider\(\)\.color\(SettingsLayout\.separatorColor\(this\.isDark\)\);\s*Text\(\$r\('app\.string\.settings_appearance_advanced_experimental'\)\)[\s\S]*?top: SettingsLayout\.rowInset \}\);/);
  assert.match(grid, /this\.setGridAdaptive\(v\);\s*\}, showTopSeparator: false \}\)/);
  for (const name of ['GridContent', 'HolidayContent', 'VisibleDaysContent']) {
    assert.doesNotMatch(builder(page, name), /SettingsFooter/, name);
  }
  assert.match(builder(page, 'VisibleDaysContent'), /descriptionStyle\.fontSize[\s\S]*?left: this\.cardBlockInset\(\), right: this\.cardBlockInset\(\)/);
  assert.match(builder(page, 'HolidayContent'), /Text\(\$r\('app\.string\.settings_holiday_style'\)\)\s*\.fontSize\(SettingsLayout\.itemStyle\.fontSize\)[\s\S]*SettingsChoiceControl\(\{/);
  const groups = kt(`${KT_MINE}/ScheduleDisplayGroups.kt`);
  assert.doesNotMatch(groups, /SettingsFooter/);
  assert.match(groups, /HorizontalDivider\(color = SettingsLayout\.separatorColor\(\)\)\s*Text\(\s*stringResource\(R\.string\.settings_appearance_advanced_experimental\)/);
});

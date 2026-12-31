import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';

// 证据链: Android 真源 /tmp/parity/android-main @ b356e2349 (v1.1.0):
//   AddCourseScreen.kt:701-719 (TopAppBar M3 默认, 顶栏无删除动作),
//   :756-793 (基础信息卡 TextField 浮动标签 + spacedBy12),
//   :940-957 (删除入口=列表底部 errorContainer 按钮),
//   :979-993 (删除确认 text=Column spacedBy8+Spacer12+DialogActionButtons),
//   :569-576 (saveError text=Text(message), confirm=DialogActionButtons(ok)),
//   :605-629 (组色确认 bodySmall+Spacer12+DialogActionButtons),
//   :1918-1940 (非常规时间 Row spacedBy12 + TimePickerField weight1 ×2, 无～),
//   :1981-2032 (候选弹层 heightIn max360+scroll+spacedBy8+medium12 行),
//   :2043-2133 (新建槽位/槽位编辑 TimePickerField+双按钮 FlowRow space8),
//   :2141-2191 (GroupColorSection labelLarge 标题+FlowRow SpaceBetween),
//   :2201-2296 (ColorSection course_color labelLarge+spacedBy8/10),
//   SingleOccurrenceCourseForm.kt:60-90 (topBar titleLarge+saving 禁返回;
//   bottomBar h16v8 spacedBy8+occurrence_busy), :104-148 (单卡 spacedBy12+
//   校验红字 joinToString, 无 ValidationCard; SingleOccurrenceField=TextField)。
// M3 rc01 字节码 (javap AlertDialogKt/AlertDialogDefaults):
//   标题 headlineSmall24/32+TitlePadding 底16; DialogPadding24 四边;
//   TextPadding 水平24; containerColor=surfaceContainerHigh; shape=28;
//   按钮槽 FlowRow mainAxisSpacing8, 正文与按钮槽间无额外 spacer。
// 红绿: ADD_COURSE_PARITY_ROOT 指 git show HEAD 导出树时红, 工作树绿。

const root = process.env.ADD_COURSE_PARITY_ROOT ?? new URL('../../', import.meta.url).pathname;
const read = (p) => readFileSync(join(root, p), 'utf8');
const page = read('entry/src/main/ets/pages/AddCoursePage.ets');
const repoRoot = new URL('../../', import.meta.url).pathname;
const readShared = (p) => readFileSync(join(repoRoot, p), 'utf8');

test('AC1 完整编辑器顶栏 = M3 TopAppBar h64 + 返回48盒24图标 + titleLarge22/28 Normal; 顶栏无删除图标 (kt:701-719)', () => {
  const bar = page.match(/\/\/ ── Kotlin TopAppBar[\s\S]*?\.backgroundColor\(colors\(this\.isDark\)\.background\);/)?.[0] ?? '';
  assert.ok(bar.length > 0);
  assert.match(bar, /\.width\(48\)\.height\(48\)/);
  assert.match(bar, /\.width\(24\)\.height\(24\)/);
  assert.match(bar, /SleepyTypography\.titleLarge\.fontSize/);
  assert.match(bar, /FontWeight\.Normal/);
  assert.match(bar, /\.height\(64\)/);
  assert.doesNotMatch(bar, /ic_delete/);
  assert.doesNotMatch(bar, /fontSize\(18\)/);
});

test('AC2 单次课顶栏 = titleLarge Normal + saving 禁返回 0.38; 底栏 h16v8+space8+occurrence_busy+更多 saving 禁用 (SingleOccurrenceCourseForm.kt:60-90)', () => {
  const layout = page.match(/SingleOccurrenceLayout\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(layout.length > 0);
  assert.match(layout, /SleepyTypography\.titleLarge\.fontSize/);
  assert.match(layout, /\.enabled\(!this\.saving\)/);
  assert.match(layout, /this\.saving \? 0\.38 : 1/);
  assert.match(layout, /occurrence_busy/);
  assert.match(layout, /Column\(\{ space: 8 \}\)/);
  assert.match(layout, /top: 8, bottom: 8 \}/);
  assert.match(layout, /\.enabled\(!this\.saving\)\s*\n\s*\.opacity\(this\.saving \? 0\.38 : 1\)/);
  assert.doesNotMatch(layout, /fontSize\(18\)/);
  // 窗口没有设全屏布局, 系统已让开手势条, 页面不再重复避让
  assert.doesNotMatch(page, /bottomInset|getWindowAvoidArea/);
});

test('AC3 单次课正文 = 单卡 spacedBy12 + 摘要 bodyMedium + 校验红字 join 换行, 无 ValidationCard/独立 errorMessage 行 (kt:104-135)', () => {
  const layout = page.match(/SingleOccurrenceLayout\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(layout, /Column\(\{ space: 12 \}\)/);
  assert.match(layout, /SleepyTypography\.bodyMedium\.fontSize/);
  assert.match(layout, /join\('\\n'\)/);
  assert.doesNotMatch(layout, /this\.ValidationCard/);
  assert.doesNotMatch(layout, /this\.errorMessage/);
  assert.match(layout, /\.padding\(16\);/);
});

test('AC4 字段 = 共享 SleepyFilledTextField 浮动标签 (label 非 placeholder), 基础信息卡 spacedBy12; 旧裸 TextInput+placeholder 形态已删 (kt:756-793)', () => {
  const basic = page.match(/BasicInfoFields\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(basic.length > 0);
  assert.match(basic, /Column\(\{ space: 12 \}\)/);
  assert.match(basic, /SleepyFilledTextField\(\{/);
  assert.match(basic, /fieldId: 'addCourseNameInput'/);
  assert.doesNotMatch(basic, /TextInput\(/);
  const field = readShared('entry/src/main/ets/components/SleepyFilledTextField.ets');
  assert.match(field, /constraintSize\(\{ minHeight: this\.multiline \? 72 : 56 \}\)/);
  assert.match(field, /surfaceContainerHighest/);
  assert.match(field, /SleepyShapes\.medium/);
  assert.match(field, /this\.focused \|\| this\.value !== ''/);
  assert.match(field, /\.padding\(\{ left: 16, right: 16, top: 8, bottom: 8 \}\)/);
  // 全页不再有旧手输 TimeField
  assert.doesNotMatch(page, /TimeField\(label: Resource/);
  assert.doesNotMatch(page, /this\.TimeField\(/);
});

test('AC5 非常规时间 = Row space12 + TimePickerField weight1 ×2, 无～分隔 (kt:1918-1940)', () => {
  assert.doesNotMatch(page, /Text\('～'\)/);
  const row = page.match(/Row\(\{ space: 12 \}\) \{\s*Column\(\) \{\s*TimePickerField\(\{[\s\S]*?start_time[\s\S]*?end_time[\s\S]*?\}\s*\.width\('100%'\)/)?.[0] ?? '';
  assert.ok(row.length > 0);
  assert.match(row, /layoutWeight\(1\)/);
});

test('AC6 删除/saveError/组色确认 = classic titleLarge 22 常规标题底16 + 壳24 High extraLarge 84% + glass 壳 helper/confirm 槽 + DialogActionButtons (kt:979-993/569-576/605-629)', () => {
  for (const name of ['DeleteConfirmDialog', 'SaveErrorDialog', 'GroupColorConfirmDialog']) {
    const dlg = page.match(new RegExp(name + '\\(\\) \\{[\\s\\S]*?\\n  \\}'))?.[0] ?? '';
    assert.ok(dlg.length > 0, name);
    // classic 分支保留原 Material 断言 (M3 rc01 AlertDialogDefaults)
    assert.match(dlg, /SleepyTypography\.titleLarge\.fontSize/, name);
    assert.match(dlg, /\.padding\(\{ bottom: 16 \}\)/, name);
    assert.match(dlg, /\.padding\(24\)/, name);
    assert.match(dlg, /surfaceContainerHigh/, name);
    assert.match(dlg, /\.borderRadius\(SleepyShapes\.extraLarge\)/, name);
    assert.match(dlg, /\.width\('84%'\)/, name);
    // scrim 双分支 helper: classic 返回 '#99000000', glass withAlpha('#000000', 0.2/0.48)
    assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/, name);
    assert.match(dlg, /DialogActionButtons\(\{/, name);
    assert.doesNotMatch(dlg, /fontSize\(18\)/, name);
    assert.doesNotMatch(dlg, /'#66000000'/, name);
    // glass 分支: helper 调用形态 + actions confirm 槽 (kt:991/571/608)
    assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/, name);
    assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/, name);
    assert.match(dlg, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/, name);
    assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/, name);
    assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/, name);
    assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/, name);
    assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/, name);
    assert.match(dlg, /fontSize\(dialogTitleFontSize\(true\)\)/, name);
    assert.match(dlg, /lineHeight\(dialogTitleLineHeight\(true\)\)/, name);
    assert.match(dlg, /fontWeight\(dialogTitleWeight\(true\)\)/, name);
    assert.match(dlg, /margin\(\{ bottom: dialogTitleGap\(true\) \}\)/, name);
    assert.match(dlg, /margin\(\{ left: 24, right: 24 \}\)/, name);
  }
  const del = page.match(/DeleteConfirmDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(del, /Column\(\{ space: 8 \}\)/);
  assert.match(del, /Row\(\)\.height\(12\)/);
  assert.match(del, /destructive: true/);
  const grp = page.match(/GroupColorConfirmDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(grp, /Column\(\{ space: 8 \}\)/);
  assert.match(grp, /SleepyTypography\.bodySmall\.fontSize/);
  assert.match(grp, /hasCustomColorHex\(this\.pendingGroupColorHex/);
  assert.match(grp, /app\.string\.action_confirm/);
});

test('AC7 候选/新建槽位/槽位编辑弹层 = classic titleLarge 22 常规 + 壳24 High 84% + glass 壳 helper/裸键槽 + TimePickerField + 双键 space8 min40 large16 (kt:1981-2133)', () => {
  const cand = page.match(/EdgeCandidatePickerDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(cand.length > 0);
  assert.match(cand, /SleepyTypography\.titleLarge\.fontSize/);
  assert.match(cand, /constraintSize\(\{ maxHeight: 360 \}\)/);
  assert.match(cand, /Scroll\(\)/);
  assert.match(cand, /SleepyTypography\.bodyMedium\.fontSize/);
  assert.match(cand, /\.borderRadius\(SleepyShapes\.medium\)/);
  assert.match(cand, /\.padding\(24\)/);
  assert.match(cand, /\.width\('84%'\)/);
  assert.match(cand, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  // glass: 壳 helper + 行 12 (kt:1994) + 单键 EdgeGlassAction confirm 槽 (kt:2023-2031)
  assert.match(cand, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/);
  assert.match(cand, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(cand, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/);
  assert.match(cand, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(cand, /padding\(dialogContentPadding\(true\)\)/);
  assert.match(cand, /EdgeGlassAction\(\{/);
  const candGlass = cand.slice(cand.indexOf('dialogActionsInConfirmSlot'), cand.indexOf('} else {'));
  assert.match(candGlass, /\.borderRadius\(12\)/);
  assert.doesNotMatch(candGlass, /Button\(\$r\('app\.string\.cancel'\)\)/);
  for (const name of ['NewEdgeSlotDialog', 'SlotEditDialog']) {
    const dlg = page.match(new RegExp(name + '\\(\\) \\{[\\s\\S]*?\\n  \\}'))?.[0] ?? '';
    assert.ok(dlg.length > 0, name);
    assert.match(dlg, /SleepyTypography\.titleLarge\.fontSize/, name);
    assert.match(dlg, /Column\(\{ space: 12 \}\)/, name);
    assert.match(dlg, /TimePickerField\(\{/, name);
    assert.match(dlg, /Row\(\{ space: 8 \}\)/, name);
    assert.match(dlg, /constraintSize\(\{ minHeight: 40 \}\)/, name);
    assert.match(dlg, /\.borderRadius\(SleepyShapes\.large\)/, name);
    assert.match(dlg, /\.padding\(24\)/, name);
    assert.match(dlg, /\.width\('84%'\)/, name);
    assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/, name);
    assert.doesNotMatch(dlg, /this\.TimeField\(/, name);
    assert.doesNotMatch(dlg, /fontSize\(18\)/, name);
    // glass: 壳 helper + 双键 EdgeGlassAction equalCells (kt:2065-2081/2116-2133)
    assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/, name);
    assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/, name);
    assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/, name);
    assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/, name);
    const dlgGlass = dlg.slice(dlg.indexOf('dialogActionsInConfirmSlot'), dlg.indexOf('} else {'));
    const glassKeys = dlgGlass.match(/EdgeGlassAction\(\{/g) ?? [];
    assert.equal(glassKeys.length, 2, name + ' glass 双键');
    assert.match(dlgGlass, /\.layoutWeight\(1\)/, name);
    assert.match(dlgGlass, /\.padding\(16\)/, name);
  }
});

test('AC8 组色节 = labelLarge 标题独立行 + SpaceBetween 色样行/按钮组 + min40 medium12 labelMedium 按钮 (kt:2141-2191)', () => {
  const sec = page.match(/GroupColorSection\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(sec.length > 0);
  assert.match(sec, /Column\(\{ space: 8 \}\)/);
  assert.match(sec, /app\.string\.course_group_color/);
  assert.match(sec, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(sec, /SleepyTypography\.labelSmall\.fontSize/);
  assert.match(sec, /SleepyTypography\.labelMedium\.fontSize/);
  assert.match(sec, /constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(sec, /\.borderRadius\(SleepyShapes\.medium\)/);
  assert.match(sec, /wrap: FlexWrap\.Wrap,\s*justifyContent: FlexAlign\.SpaceBetween/);
  assert.doesNotMatch(sec, /\.height\(32\)/);
});

test('AC9 颜色行 = course_color labelLarge + Column space8 + 圆点行 space10 + labelSmall (kt:2201-2296)', () => {
  const row = page.match(/ColorRow\(\$\$: MeetingBlockParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(row.length > 0);
  assert.match(row, /app\.string\.course_color/);
  assert.doesNotMatch(row, /course_field_color/);
  assert.match(row, /Column\(\{ space: 8 \}\)/);
  assert.match(row, /Row\(\{ space: 10 \}\)/);
  assert.match(row, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(row, /SleepyTypography\.labelSmall\.fontSize/);
  assert.doesNotMatch(row, /\.margin\(\{ top: 12 \}\)/);
});

test('AC10 色点 = IconButton 48 触达包 32 圆; AUTO 选中 primaryContainer/onPrimaryContainer 无描边; CUSTOM 未选色「＋」16sp 文本 (kt:2493-2543)', () => {
  const auto = page.match(/AutoColorDot\(\$\$: ColorDotParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(auto.length > 0);
  assert.match(auto, /\.width\(48\)\s*\n\s*\.height\(48\)/);
  assert.match(auto, /\.width\(32\)/);
  assert.match(auto, /\$\$\.selected \? colors\(this\.isDark\)\.primaryContainer : colors\(this\.isDark\)\.surfaceVariant/);
  assert.match(auto, /\$\$\.selected \? colors\(this\.isDark\)\.onPrimaryContainer : colors\(this\.isDark\)\.onSurfaceVariant/);
  assert.doesNotMatch(auto, /\.border\(/);
  const custom = page.match(/CustomColorDot\(\$\$: CustomColorDotParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(custom.length > 0);
  assert.match(custom, /\.width\(48\)\s*\n\s*\.height\(48\)/);
  assert.match(custom, /Text\('＋'\)/);
  assert.match(custom, /\.fontSize\(16\)/);
  assert.doesNotMatch(custom, /ic_add/);
  assert.doesNotMatch(custom, /\.border\(/);
  assert.doesNotMatch(custom, /\.margin\(\{ left: 8 \}\)/);
});

test('AC11 同名提示 = Column space8 + bodySmall error + FlowRow space8 FilledTonal h48 large16; 回焦按形态选框 (kt:1068-1103)', () => {
  const prompt = page.match(/SameNameCoursePrompt\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(prompt.length > 0);
  assert.match(prompt, /Column\(\{ space: 8 \}\)/);
  assert.match(prompt, /SleepyTypography\.bodySmall\.fontSize/);
  assert.match(prompt, /Flex\(\{ wrap: FlexWrap\.Wrap, space: \{ main: LengthMetrics\.vp\(8\), cross: LengthMetrics\.vp\(8\) \} \}\)/);
  assert.match(prompt, /\.height\(48\)/);
  assert.match(prompt, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.doesNotMatch(prompt, /\.margin\(\{ top: 8 \}\)/);
  assert.match(page, /this\.showFullEditor \? 'addCourseNameInput' : 'addCourseNameInputEditor'/);
});

test('AC12 时段卡头 = 卡 large16/LG26 High 底 padding14 + Row space8 min48 + 标题组 space4 卡片标题 14 半粗 + 48盒24图标 删除叉/箭头 (kt:1459-1509)', () => {
  const mbe = page.match(/MeetingBlockEditor\(\$\$: MeetingBlockParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(mbe.length > 0);
  assert.match(mbe, /Column\(\{ space: 12 \}\)/);
  assert.match(mbe, /Row\(\{ space: 8 \}\)/);
  assert.match(mbe, /Column\(\{ space: SettingsLayout\.descriptionGap \}\)/);
  assert.match(mbe, /SettingsLayout\.cardTitleStyle\.fontSize/);
  assert.match(mbe, /\.fontWeight\(SettingsLayout\.cardTitleStyle\.fontWeight\)/);
  assert.match(mbe, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(mbe, /\.width\(48\)\.height\(48\)/);
  assert.match(mbe, /\.width\(24\)\.height\(24\)/);
  assert.match(mbe, /ic_close/);
  assert.match(mbe, /ic_chevron_down/);
  assert.match(mbe, /\.padding\(14\)/);
  assert.match(mbe, /meetingCardRadius\(\)/);
  assert.match(mbe, /errorContainer : colors\(this\.isDark\)\.surfaceContainerHigh/);
  assert.match(page, /private meetingCardRadius\(\): number \{\s*return this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 26 : SleepyShapes\.large;/);
  // issues 在 AccordionContent 之外: Column space4 + labelSmall error
  assert.match(mbe, /Column\(\{ space: 4 \}\)/);
  assert.match(mbe, /SleepyTypography\.labelSmall\.fontSize/);
});

test('AC13 时段展开区 = 显式 Column space12 + 两滑杆 top4 + SettingsChoiceControl + 3×SleepyFilledTextField + ColorRow (kt:1508-1653)', () => {
  const mbe = page.match(/MeetingBlockEditor\(\$\$: MeetingBlockParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  const expanded = mbe.match(/if \(this\.blockById\(\$\$\.blockId\)\.expanded\) \{[\s\S]*?── if \(this\.blockById\(\$\$\.blockId\)\.expanded\)/)?.[0] ?? '';
  assert.ok(expanded.length > 0);
  assert.match(expanded, /Column\(\{ space: 12 \}\)/);
  assert.match(expanded, /\.margin\(\{ top: 4 \}\)/);
  assert.doesNotMatch(expanded, /\.margin\(\{ top: 10 \}\)/);
  assert.match(expanded, /SettingsChoiceControl\(\{/);
  assert.doesNotMatch(expanded, /SegmentedSwitcher/);
  const fields = expanded.match(/SleepyFilledTextField\(\{/g) ?? [];
  assert.equal(fields.length, 3);
  assert.match(expanded, /multiline: true/);
  assert.match(expanded, /this\.ColorRow\(\{ blockId: \$\$\.blockId \}\)/);
  assert.match(expanded, /this\.MultiDayPicker\(\{ blockId: \$\$\.blockId \}\)/);
  assert.match(expanded, /this\.IrregularOptionsSection\(\{ blockId: \$\$\.blockId \}\)/);
  assert.match(expanded, /this\.MultiWeekPicker\(\{ blockId: \$\$\.blockId \}\)/);
});

test('AC14 非常规折叠栏 = medium12/LG12 Highest 底 + 栏头 h12v8 min48 space2 卡片标题 14 半粗 + chevron48/24 + 展开区 12/12/0/12 space12 + 槽位行 space10 编辑图标48/24 (kt:1774-1940)', () => {
  const sec = page.match(/IrregularOptionsSection\(\$\$: MeetingBlockParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(sec.length > 0);
  assert.match(sec, /Column\(\{ space: SettingsLayout\.descriptionGap \}\)/);
  assert.match(sec, /SettingsLayout\.cardTitleStyle\.fontSize/);
  assert.match(sec, /\.fontWeight\(SettingsLayout\.cardTitleStyle\.fontWeight\)/);
  assert.match(sec, /\.padding\(\{ left: 12, right: 12, top: 8, bottom: 8 \}\)/);
  assert.match(sec, /\.padding\(\{ left: 12, right: 12, bottom: 12 \}\)/);
  assert.match(sec, /Column\(\{ space: 12 \}\)/);
  assert.match(sec, /Row\(\{ space: 10 \}\)/);
  assert.match(sec, /ic_edit/);
  assert.match(sec, /\.width\(48\)\.height\(48\)/);
  assert.match(sec, /\.borderRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 12 : SleepyShapes\.medium\)/);
  assert.match(sec, /surfaceContainerHighest/);
  assert.match(sec, /numeric: true/);
  assert.match(sec, /irregular_duration_label/);
});

test('AC15 SwitchRow = SpaceBetween 垂直居中 + 文本列 weight1 end12 space4 行标题 14 常规/说明 12 + 无外置 margin (kt:1407-1438)', () => {
  const sr = page.match(/SwitchRow\(\$\$: AddCourseSwitchRowParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(sr.length > 0);
  assert.match(sr, /Column\(\{ space: SettingsLayout\.descriptionGap \}\)/);
  assert.match(sr, /SettingsLayout\.itemStyle\.fontSize/);
  assert.match(sr, /SettingsLayout\.descriptionStyle\.fontSize/);
  assert.match(sr, /\.padding\(\{ right: 12 \}\)/);
  // 文本列占满剩余宽度即可把开关推到右边, 再放弹性空白会和它平分宽度, 长文案被压成半宽
  assert.match(sr, /\.layoutWeight\(1\)/);
  assert.doesNotMatch(sr, /Blank\(\)/);
  assert.match(sr, /\.alignItems\(VerticalAlign\.Center\)/);
  assert.doesNotMatch(sr, /\.margin\(/);
  assert.doesNotMatch(sr, /\.fontSize\(14\)/);
});

test('AC16 MultiDayPicker/MultiWeekPicker = Column space8 + h40 medium12/LG12 色块 + labelLarge14 Medium + 行 spacedBy8/6 + 尾格 Spacer + 无外置 margin (kt:2357-2442)', () => {
  const md = page.match(/MultiDayPicker\(\$\$: MeetingBlockParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(md.length > 0);
  assert.match(md, /Column\(\{ space: 8 \}\)/);
  assert.match(md, /Row\(\{ space: 8 \}\)/);
  assert.match(md, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(md, /\.height\(40\)/);
  assert.match(md, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 12 : SleepyShapes\.medium/);
  assert.doesNotMatch(md, /\.margin\(\{ top: 10 \}\)/);
  const mw = page.match(/MultiWeekPicker\(\$\$: MeetingBlockParams\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(mw.length > 0);
  assert.match(mw, /Column\(\{ space: 8 \}\)/);
  assert.match(mw, /Row\(\{ space: 6 \}\)/);
  assert.match(mw, /SleepyTypography\.labelMedium\.fontSize/);
  assert.match(mw, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(mw, /spacerSlots\(7 - row\.length\)/);
  assert.doesNotMatch(mw, /\.margin\(\{ right:/);
  assert.doesNotMatch(mw, /\.margin\(\{ top:/);
});

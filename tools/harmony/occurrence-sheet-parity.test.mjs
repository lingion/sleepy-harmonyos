// OccurrenceEditorSheet ↔ Android OccurrenceEditor.kt + OccurrenceSaveDialogs.kt 契约 (2026-12-12)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   kt:141-146 Column padding(Spacing.md=16) + spacedBy(12) + 尾部 Spacer16;
//   kt:150-170 非编辑态菜单双分支 (glass=DialogActionButtons, 非玻璃=两个 tonal
//     SleepyGlassActionButton: adjust=secondaryContainer, delete=errorContainer);
//   kt:172-190 DateRow = Surface(groupShape()=large16, surfaceContainer)
//     + Row padding16 spacedBy12 + labelMedium 标签 + bodyLarge 值 + CalendarMonth24 primary;
//   kt:192-227 IntRangeSlider / TextField(node/step/start/end/room, fieldShape, fieldColors);
//   kt:213-222 Checkbox 行 Text bodyLarge 无间距;
//   kt:232-243 保存按钮双分支 (glass=DialogActionButtons, 非玻璃=SleepyGlassActionButton);
//   kt:245 error Text 无 style = M3 默认 bodyLarge;
//   OccurrenceSaveDialogs.kt:99-121 Host = AlertDialog(title headlineSmall,
//     message heightIn(max=300).verticalScroll, Spacer16, DialogActionButtons(
//     confirm=choices[0], dismiss=conflict_detail_go_back, destructive));
//   kt:86/:275 无效日期 = occurrence_invalid_date; confirmConflicts joinToString 不截断。
// M3 rc01 字节码: BottomSheet scrim 0.32 / container SurfaceContainerLow / 顶角 28 /
//   DragHandle 32×4 extraLarge28 onSurfaceVariant@0.4 上下 22;
//   SleepyGlassActionButton Material 分支 = ButtonDefaults MinHeight40 + Buttons.shape(large16)
//   + ContentPadding h24v8 + labelLarge14 Medium (GlasmioChromeBridge.kt:458-499)。
// 红绿: OCCURRENCE_PARITY_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-sheets) 时红,
// 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.OCCURRENCE_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const occ = read('entry/src/main/ets/components/OccurrenceEditorSheet.ets');

test('O1 壳三件套: scrim #52000000 + surfaceContainerLow + 顶角28 + DragHandle 32×4@0.4 v22', () => {
  assert.match(occ, /backgroundColor\(sheetScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.doesNotMatch(occ, /backgroundColor\('#40000000'\)/);
  assert.match(occ, /backgroundColor\(sheetBackground\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(occ, /topLeft: sheetTopRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.match(occ, /\.width\(32\)\.height\(4\)/);
  assert.match(occ, /withAlpha\(colors\(this\.isDark\)\.onSurfaceVariant, 0\.4\)/);
  assert.match(occ, /\.padding\(\{ top: 22, bottom: 22 \}\)/);
  assert.match(occ, /import \{ withAlpha \} from '\.\.\/utils\/HolidayGrey'/);
});

test('O2 内容 Column = padding16 + spacedBy(12), 逐项 margin 全部移除, 尾部 Spacer16 保留', () => {
  assert.match(occ, /Column\(\{ space: 12 \}\)/);
  assert.match(occ, /\.padding\(16\)/);
  assert.doesNotMatch(occ, /\.padding\(20\)/);
  assert.match(occ, /Row\(\)\.height\(16\)/);
  // 旧逐项 margin (kt 由 spacedBy 提供) 禁止回潮; AlertDialog 标题 bottom16 除外
  assert.doesNotMatch(occ, /\.margin\(\{ top: \d+ \}\)/);
  assert.doesNotMatch(occ, /\.margin\(\{ left: 8 \}\)/);
});

test('O3 副标题 bodyMedium(14/20), error 文本 bodyLarge(16/24) 无 margin (kt:145/:245)', () => {
  assert.match(occ, /\.fontSize\(SleepyTypography\.bodyMedium\.fontSize\)\s*\.lineHeight\(SleepyTypography\.bodyMedium\.lineHeight\)\s*\.fontColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
  assert.match(occ, /Text\(this\.error\)\s*\.fontSize\(SleepyTypography\.bodyLarge\.fontSize\)\s*\.lineHeight\(SleepyTypography\.bodyLarge\.lineHeight\)\s*\.fontColor\(colors\(this\.isDark\)\.error\)/);
  assert.doesNotMatch(occ, /\.fontSize\(13\)/);
});

test('O4 node/step/room 用 SleepyFilledTextField, start/end 用时间选择器, busy 时都停用', () => {
  assert.match(occ, /import \{ SleepyFilledTextField \} from '\.\/SleepyFilledTextField'/);
  const fields = occ.match(/SleepyFilledTextField\(\{/g) ?? [];
  assert.equal(fields.length, 3, 'node/step/room 共 3 处');
  for (const key of ['occurrence_node', 'occurrence_step', 'course_room']) {
    assert.ok(occ.includes(`label: $r('app.string.${key}')`), `缺字段 label ${key}`);
  }
  const enabled = occ.match(/fieldEnabled: !this\.busy/g) ?? [];
  assert.equal(enabled.length, 3);
  assert.match(occ, /import \{ TimePickerField \} from '\.\/DateTimePickers'/);
  for (const field of ['start', 'end']) {
    assert.match(occ, new RegExp(
      `TimePickerField\\(\\{\\s*value: this\\.${field},[^]*?occurrence_${field}[^]*?this\\.${field} = v;[^]*?\\.enabled\\(!this\\.busy\\)`));
  }
  const numeric = occ.match(/numeric: true/g) ?? [];
  assert.equal(numeric.length, 2, 'node/step 数字键盘');
  // 旧「裸 TextInput + 11sp 外挂标签」形态必须移除
  assert.doesNotMatch(occ, /TextInput\(/);
  assert.doesNotMatch(occ, /\.fontSize\(11\)/);
});

test('O5 DateRow = large16 圆角 + labelMedium 标签 + bodyLarge 值 + Row space12 + 左列 weight(1) (kt:172-190)', () => {
  const dateRow = occ.slice(occ.indexOf('DateRow() {'), occ.indexOf('private openDatePicker'));
  assert.match(dateRow, /Row\(\{ space: 12 \}\)/);
  assert.match(dateRow, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.doesNotMatch(dateRow, /\.borderRadius\(14\)/);
  assert.match(dateRow, /SleepyTypography\.labelMedium\.fontSize/);
  assert.match(dateRow, /SleepyTypography\.bodyLarge\.fontSize/);
  assert.match(dateRow, /\.layoutWeight\(1\)/);
  assert.match(dateRow, /\.width\(24\)\.height\(24\)/);
  assert.match(dateRow, /fillColor\(colors\(this\.isDark\)\.primary\)/);
});

test('O6 Checkbox 行文本 bodyLarge(16/24), 无 left8 间距 (kt:213-222)', () => {
  const idx = occ.indexOf("app.string.occurrence_custom_time')");
  assert.ok(idx > 0);
  const seg = occ.slice(idx, idx + 400);
  assert.match(seg, /\.fontSize\(SleepyTypography\.bodyLarge\.fontSize\)/);
  assert.doesNotMatch(seg, /\.margin\(/);
});

test('O7 非编辑态菜单双分支: dockTheme glass=DialogActionButtons, classic=tonal 双钮 (kt:150-170)', () => {
  assert.match(occ, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string/);
  assert.match(occ, /import \{ DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME \} from '\.\/DockThemeSelector'/);
  // 底部面板外观与弹窗遮罩走共享令牌, 只有内容结构不同的四处自己分支。
  assert.equal((occ.match(/if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/g) ?? []).length, 2, '菜单 + 保存');
  assert.equal((occ.match(/if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/g) ?? []).length, 2, '两弹窗槽位');
  assert.equal((occ.match(/dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)/g) ?? []).length, 2, '两弹窗遮罩');
  // classic 菜单: adjust=secondaryContainer, delete=errorContainer, 全宽 min40 tonal
  const adjust = occ.indexOf("Button($r('app.string.occurrence_adjust'))");
  assert.ok(adjust > 0);
  const adjustSeg = occ.slice(adjust, adjust + 700);
  assert.match(adjustSeg, /\.width\('100%'\)/);
  assert.match(adjustSeg, /constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(adjustSeg, /backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
  assert.match(adjustSeg, /fontColor\(colors\(this\.isDark\)\.onSecondaryContainer\)/);
  const del = occ.indexOf("Button($r('app.string.occurrence_delete'))");
  assert.ok(del > 0);
  const delSeg = occ.slice(del, del + 700);
  assert.match(delSeg, /backgroundColor\(colors\(this\.isDark\)\.errorContainer\)/);
  assert.match(delSeg, /fontColor\(colors\(this\.isDark\)\.onErrorContainer\)/);
});

test('O8 保存按钮双分支: classic = min40 + large16 + h24v8 + labelLarge14 Medium, 无 top16 margin (kt:232-243)', () => {
  const save = occ.indexOf("Button(this.busy ? $r('app.string.occurrence_busy')");
  assert.ok(save > 0);
  const seg = occ.slice(save, save + 800);
  assert.match(seg, /constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(seg, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(seg, /FontWeight\.Medium/);
  assert.match(seg, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.match(seg, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.doesNotMatch(seg, /\.margin\(/);
  // glass 分支 DialogActionButtons confirm 双标签
  assert.match(occ, /this\.busy \? \$r\('app\.string\.occurrence_busy'\) : \$r\('app\.string\.occurrence_save'\)\),\s*onConfirm/);
});

test('O9 决策弹窗双分支: classic M3(24/28/84%/headlineSmall底16/max300/Spacer16 text尾) + glass(320/34/h30v22-4/17-21/16-19/confirm槽/scrim0.2|0.48) (kt:99-121)', () => {
  for (const name of ['QuestionDialog(', 'ConflictDialog()']) {
    const start = occ.indexOf(`@Builder\n  ${name}`);
    assert.ok(start > 0, `${name} 缺失`);
    const body = occ.slice(start, occ.indexOf('\n  }', occ.indexOf('.onClick(() => {', start)) + 4);
    // classic 分支 (M3 AlertDialog, 既有几何防回归)
    assert.match(body, /\.padding\(24\)/);
    assert.match(body, /SleepyTypography\.headlineSmall\.fontSize/);
    assert.match(body, /\.margin\(\{ bottom: 16 \}\)/);
    assert.match(body, /constraintSize\(\{ maxHeight: 300 \}\)/);
    assert.match(body, /SleepyTypography\.bodyMedium\.fontSize/);
    assert.match(body, /DialogActionButtons\(\{/);
    assert.match(body, /app\.string\.conflict_detail_go_back/);
    assert.match(body, /dialogShellWidth\(false\)/);
    assert.match(body, /surfaceContainerHigh\)/);
    assert.match(body, /Row\(\)\.height\(16\)/);
    // glass 分支 (GlassAlertDialog native)
    assert.match(body, /dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
    assert.match(body, /dialogShellMaxWidth\(true\)/);
    assert.match(body, /dialogShellRadius\(true\)/);
    assert.match(body, /dialogContentPadding\(true\)/);
    assert.match(body, /dialogTitleFontSize\(true\)/);
    assert.match(body, /dialogBodyFontSize\(true\)/);
    assert.match(body, /dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)/);
    // 旧裸 Button 透明底形态必须移除
    assert.doesNotMatch(body, /backgroundColor\('transparent'\)/);
  }
  // 旧 back 键取消 (kt dismiss=conflict_detail_go_back) 禁止回潮
  assert.doesNotMatch(occ, /Button\(\$r\('app\.string\.back'\)\)/);
});

test('O10 conflictLines 不截断: 无 slice(0,6), ConflictDialog 单 Text join 换行 (kt confirmConflicts)', () => {
  assert.doesNotMatch(occ, /\.slice\(0, 6\)/);
  assert.match(occ, /this\.conflictLines = details;/);
  assert.match(occ, /Text\(this\.conflictLines\.join\('\\n'\)\)/);
});

test('O11 无效日期键 = occurrence_invalid_date, cmp_date_out_of_semester 清零 (kt:86/:275)', () => {
  const hits = occ.match(/app\.string\.occurrence_invalid_date/g) ?? [];
  assert.equal(hits.length, 1, '保存前校验一处; 日历里学期外日期直接不可选');
  assert.match(occ, /isSelectable: \(y: number, m0: number, d: number\): boolean => this\.dateSelectable\(y, m0, d\)/);
  assert.doesNotMatch(occ, /cmp_date_out_of_semester/);
});

test('O12 保存管线契约保持: repo.saveOccurrence 单事务入口, 无逐条写库, IntRangeSlider 幽灵基线在位', () => {
  assert.match(occ, /repo\.saveOccurrence\(/);
  assert.doesNotMatch(occ, /^\s{8}await repo\.(updateCourse|insertCourse|deleteCourse)\(/m);
  assert.match(occ, /import \{ IntRangeSlider \} from '\.\/IntRangeSlider'/);
  assert.match(occ, /initialStart: this\.ghostBaseline\[0\]/);
  assert.match(occ, /initialEnd: this\.ghostBaseline\[0\] \+ this\.ghostBaseline\[1\] - 1/);
  assert.match(occ, /this\.showDeleteConfirm = this\.startDeleteConfirm/);
});

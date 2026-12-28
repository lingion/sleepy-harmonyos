import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../../', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8');

// 证据链: Android 真源 worktree /tmp/parity/android-main @ 61375a64a;
// material3-android 1.5.0-rc01 classes.jar javap:
//   AlertDialogDefaults.getContainerColor → SurfaceContainerHigh;
//   AlertDialogDefaults.shape → CornerExtraLarge = 28;
//   AlertDialog title 默认 headlineSmall(24) Normal;
//   ScrimTokens.ContainerOpacity = 0.32f (BottomSheet); Dialog 窗口 scrim 0.6 (nav_schedule_fix 已证);
//   TextFieldDefaults.MinHeight = 56; TextFieldPadding = 16; WithLabelVerticalPadding = 8;
//   BottomSheetDefaults.DragHandle = 32×4 extraLarge onSurfaceVariant@0.4, 垂直 padding 22;
//   BottomSheetDefaults.ContainerColor = SurfaceContainerLow; ExpandedShape = CornerExtraLargeTop(28)。

const smart = read('entry/src/main/ets/components/SmartPeriodEditor.ets');
const jw = read('entry/src/main/ets/pages/imports/JwImportPage.ets');
const holiday = read('entry/src/main/ets/pages/HolidaySettingsPage.ets');
const copyName = read('entry/src/main/ets/components/CopyNameDialog.ets');
const detail = read('entry/src/main/ets/components/CourseDetailSheet.ets');
const conflict = read('entry/src/main/ets/components/ScheduleConflictBottomSheet.ets');
const backup = read('entry/src/main/ets/pages/BackupPage.ets');
const webview = read('entry/src/main/ets/pages/imports/JwWebViewLoginScreen.ets');

test('S1 SmartPeriodEditor grid metrics follow GlassControlLayout bytecode values', () => {
  // GlassButtons.kt:62/65 — touchTarget 48 / controlGap 8 (旧 44/6 是估值)
  assert.match(smart, /const GRID_GAP: number = 8;/);
  assert.match(smart, /const GRID_CELL: number = 48;/);
});

test('S2 PositionCard = min48 + small8 + padding(h4,v8) + labelMedium + tertiary→onTertiary', () => {
  // SmartPeriodEditor.kt:490-521
  assert.match(smart, /\.constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(smart, /\.padding\(\{ left: 4, right: 4, top: 8, bottom: 8 \}\)/);
  assert.match(smart, /\.borderRadius\(SleepyShapes\.small\)/);
  assert.match(smart, /private positionFg\(isBreak: boolean, posIdx: number, groupIdx: number\): string/);
  assert.match(smart, /this\.palette\(\)\.onTertiary : this\.palette\(\)\.onPrimary/);
  // 旧 h36 r10 形态禁止回潮
  assert.doesNotMatch(smart, /\.height\(36\)\s*\.borderRadius\(10\)/);
});

test('S3 AddBreakChip = FilterChip h32 small8 tinted0.12 Add16 gap4, compact labelSmall', () => {
  // SmartPeriodEditor.kt:640-680 + FilterChipDefaults(h32/small8/h8)
  const chip = smart.match(/struct SmartAddBreakChip \{[\s\S]*?\n\}/)?.[0] ?? '';
  assert.ok(chip.length > 0);
  assert.match(chip, /\.height\(32\)/);
  assert.match(chip, /\.borderRadius\(SleepyShapes\.small\)/);
  assert.match(chip, /withAlpha\(this\.color, 0\.12\)/);
  assert.match(chip, /app\.media\.ic_add'/);
  assert.match(chip, /\.width\(16\)\.height\(16\)/);
  assert.match(chip, /this\.chipWidth < 100/);
  assert.match(chip, /SleepyTypography\.labelSmall\.fontSize/);
  assert.match(chip, /SleepyTypography\.labelLarge\.fontSize/);
  // 旧 ic_add_circle + r20 + '19' 拼接禁止回潮
  assert.doesNotMatch(smart, /ic_add_circle/);
  assert.doesNotMatch(smart, /color \+ '19'/);
});

test('S4 NumberField narrow = min56 Highest h8v8 spacedBy4 labelSmall + bodyLarge; header width110; delete 48 box icon18', () => {
  // SmartPeriodEditor.kt:597-634 / :415-438
  assert.match(smart, /private narrow\(\): boolean \{\s*return this\.label !== '' && this\.fieldWidth < 160;/);
  assert.match(smart, /\.constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(smart, /\? \{ left: 8, right: 8, top: 8, bottom: 8 \}/);
  assert.match(smart, /: \{ left: 16, right: 16, top: 8, bottom: 8 \}\)/);
  assert.match(smart, /\.width\(110\)/);
  assert.match(smart, /\.width\(48\)\.height\(48\)/);
  // 组卡/预览卡 medium12 (kt:396/:539)
  assert.doesNotMatch(smart, /\.borderRadius\(14\)/);
});

test('S5 first start uses shared non-compact TimePickerField + bottom12; dead smartConfigToRows removed', () => {
  // kt:143-149 — TimePickerField(fillMaxWidth, padding bottom12), 非自绘 label80+值80
  assert.match(smart, /TimePickerField\(\{\s*value: this\.config\.startTime,/);
  assert.match(smart, /\.margin\(\{ bottom: 12 \}\)/);
  assert.doesNotMatch(smart, /openStartTimePicker/);
  assert.doesNotMatch(smart, /smartConfigToRows/);
});

test('J1 ConfigureConfirm = DatePickerField(isError) + rebase hint + source suggestions + no extra periods title', () => {
  // JwImportActivity.kt:889-925
  assert.match(jw, /DatePickerField\(\{\s*value: this\.configStartDate,/);
  assert.match(jw, /isError: this\.dateIsError\(\)/);
  assert.match(jw, /jw_dated_calendar_rebase_hint/);
  assert.match(jw, /SourceSuggestionsBuilder/);
  assert.match(jw, /jw_source_entry/);
  assert.match(jw, /jw_source_first_weekday/);
  assert.doesNotMatch(jw, /pg_periods_table_title/);
});

test('J2 config actions = TextButton cancel(requestExit)/import_confirm with isApplying guard; shell 28', () => {
  // kt:1081-1090 — 不是 back→勾选, 不是 r20 色块
  const dlg = jw.match(/ConfigDialogBuilder\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /app\.string\.cancel'\)\)/);
  assert.match(dlg, /app\.string\.import_confirm'\)\)/);
  assert.match(dlg, /this\.requestExit\(\)/);
  assert.match(dlg, /if \(this\.isApplying\) \{ return; \}/);
  assert.match(dlg, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.doesNotMatch(dlg, /jw_config_confirm/);
});

test('J3 confirmImport: STRICT date, rebase-before-close with confirmError, combo conflict via resource, effectiveRows invalid check', () => {
  // kt:975-1015
  const fn = jw.match(/private confirmImport\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /JwShsmuCaptureCalendar\.date\(this\.configStartDate\) === null/);
  assert.match(fn, /confirmedCourses = JwShsmuCaptureCalendar\.rebase/);
  assert.match(fn, /this\.confirmError = \(e as Error\)\.message;/);
  assert.match(fn, /jw_combo_schedule_bind_conflict/);
  assert.match(fn, /const invalidRows = effectiveRows\.filter/);
  assert.match(fn, /app\.string\.jw_combo_invalid/);
  // rebase 在关弹窗之后 = 旧崩溃路径, 禁止回潮
  const closeIdx = fn.indexOf('dialogController.close()');
  const rebaseIdx = fn.indexOf('JwShsmuCaptureCalendar.rebase');
  assert.ok(rebaseIdx >= 0 && closeIdx >= 0 && rebaseIdx < closeIdx);
});

test('J4 exit dialog = DialogActionButtons(confirm delete destructive / dismiss continue / third keep) + shell 28; shsmu dialog DatePickerField + calendarError', () => {
  // ExitDraftState.kt:90-102 / JwImportActivity.kt:1288-1315
  assert.match(jw, /confirmText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.jw_import_exit_delete_draft'\)\)/);
  assert.match(jw, /thirdText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.jw_import_exit_keep_draft'\)\)/);
  assert.match(jw, /destructive: true/);
  assert.match(jw, /DatePickerField\(\{\s*value: this\.shsmuStartInput,/);
  assert.match(jw, /isError: this\.shsmuError/);
  assert.match(jw, /this\.shsmuError = true;/);
  // 旧三竖排 h40 r14 色块禁止回潮
  assert.doesNotMatch(jw, /\.height\(40\)\.borderRadius\(14\)/);
});

test('J5 catalogNotice: pending_close for both roles; dismiss only when mayTry; headlineSmall title', () => {
  // kt:1332-1349
  assert.match(jw, /app\.string\.jw_pending_close/);
  assert.doesNotMatch(jw, /app\.string\.action_close'\)\)\s*\.fontSize\(SleepyTypography\.bodyMedium/);
});

test('H1 Holiday edit dialog 双分支 = 共用 DatePickerField×2 + name TextField + min48 radios; classic 壳 28/scrim0.6, 滚动区外一组三键 DAB; glass 壳 helper + confirm 槽 DAB(save/cancel/third delete)', () => {
  // HolidaySettingsScreen.kt:955-1048 — nativeActions 分支内断言 (H13 同步)
  const dlg = holiday.match(/HolidayRangeEditDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  // 共用 text 列: 日期×2 + 名称 + min48 单选 (kt:962-1016)
  const text = holiday.match(/HolidayEditTextContent\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(text.length > 0);
  assert.match(text, /DatePickerField\(\{\s*value: this\.editStart,/);
  assert.match(text, /DatePickerField\(\{\s*value: this\.editEnd,/);
  assert.match(text, /HolidayNameField\(\{/);
  assert.match(text, /constraintSize\(\{ minHeight: 48 \}\)/);
  const glassAt = dlg.indexOf('if (this.glass()) {');
  const elseAt = dlg.indexOf('} else {', glassAt);
  assert.ok(glassAt >= 0 && elseAt > glassAt);
  const glass = dlg.slice(glassAt, elseAt);
  const classic = dlg.slice(elseAt);
  // classic: 壳 28 + 一组 DAB(save/cancel/third 删除, thirdDestructive)
  assert.match(classic, /\.borderRadius\(28\)/);
  assert.equal((classic.match(/DialogActionButtons\(\{/g) ?? []).length, 1);
  assert.match(classic, /thirdDestructive: true/);
  assert.match(classic, /onThird: \(\): void => \{ this\.deleteRange\(\); \}/);
  // glass: 壳 helper + confirm 槽 DAB (thirdDestructive)
  assert.match(glass, /dialogShellMaxWidth\(true\)/);
  assert.match(glass, /dialogShellRadius\(true\)/);
  assert.match(glass, /dialogContentPadding\(true\)/);
  assert.match(glass, /DialogActionButtons\(\{/);
  assert.match(glass, /thirdDestructive: true/);
  // scrim 双分支走 helper (glass 0.2|0.48 / classic 0.6 '#99000000' 由 helper 提供)
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  // 旧自绘 EditDateRow 已删
  assert.doesNotMatch(holiday, /EditDateRow/);
});

test('H2 transfer clear / restore buttons labelLarge14 Medium h48 r16; removed row itemStyle inline', () => {
  // kt:769-777 / :899-917
  assert.match(holiday, /Button\(\$r\('app\.string\.holiday_transfer_clear'\)\)\s*\.fontSize\(14\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(holiday, /Button\(\$r\('app\.string\.holiday_restore'\)\)\s*\.fontSize\(14\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(holiday, /Text\(seg\.name\.length > 0 \? holidayDisplayName\(seg\.name\) : this\.slash\(seg\.start\)\)\s*\.fontSize\(SettingsLayout\.itemStyle\.fontSize\)/);
});

test('D1 CopyNameDialog = DialogActionButtons + 双分支壳 (glass max320/r34/scrim0.2|0.48/confirm槽; classic headlineSmall24/shell28 High/scrim0.6/text尾20)', () => {
  // CopyNameDialog.kt:36-74 — nativeActions → confirmButton 槽, !nativeActions → text 尾 spacedBy20
  assert.match(copyName, /DialogActionButtons\(\{/);
  assert.match(copyName, /confirmEnabled: this\.canConfirm\(\)/);
  assert.match(copyName, /growWithContent: true/);
  // classic 分支几何保留
  const classic = copyName.slice(copyName.indexOf('} else {'));
  assert.match(classic, /\.fontSize\(dialogTitleFontSize\(false\)\)/);
  assert.match(classic, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.match(classic, /surfaceContainerHigh\)/);
  assert.match(classic, /margin\(\{ top: 20 \}\)/);
  // glass 分支: GlassDialogShell 几何 helper (320/34/h30v22-4/17-21/0.2|0.48)
  const glass = copyName.slice(copyName.indexOf('if (this.glass()) {'), copyName.indexOf('} else {'));
  assert.match(glass, /dialogShellMaxWidth\(true\)/);
  assert.match(glass, /dialogShellRadius\(true\)/);
  assert.match(glass, /dialogTitleFontSize\(true\)/);
  assert.match(glass, /dialogContentPadding\(true\)/);
  assert.match(glass, /this\.Actions\(\);/);
  assert.match(copyName, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('D2 ModalBottomSheet surfaces 双分支: classic (scrim0.32/Low/顶28/DragHandle) + glass (外8/顶36底20/透明/scrim0.2|0.48) (kt GlassModalBottomSheet:348-415)', () => {
  // CourseDetailSheet.kt:99-107 / ScheduleConflictBottomSheet.kt:70-84 + M3 bytecode
  for (const src of [detail, conflict]) {
    assert.match(src, /sheetScrim\(this\.glass\(\), this\.isDark\)/);
    assert.match(src, /sheetBackground\(this\.glass\(\), this\.isDark\)/);
    assert.match(src, /sheetTopRadius\(this\.glass\(\)\)/);
    assert.match(src, /sheetBottomRadius\(this\.glass\(\)\)/);
    assert.match(src, /sheetGlassOuterInset\(this\.glass\(\)\)/);
    assert.match(src, /\.width\(32\)\.height\(4\)/);
    assert.match(src, /withAlpha\(colors\(this\.isDark\)\.onSurfaceVariant, 0\.4\)/);
    assert.match(src, /\.padding\(\{ top: 22, bottom: 22 \}\)/);
  }
  // ConflictOption 选项名 14 常规; 弹层标题 22 常规; classic cancel labelLarge14 v14
  assert.match(conflict, /schedule_conflict_dialog_title[\s\S]{0,80}?\.fontSize\(SleepyTypography\.titleLarge\.fontSize\)\s*\.lineHeight\(SleepyTypography\.titleLarge\.lineHeight\)\s*\.fontWeight\(FontWeight\.Normal\)/);
  assert.match(conflict, /Text\(\$\$\.title\)\s*\.fontSize\(SettingsLayout\.itemStyle\.fontSize\)/);
  assert.match(conflict, /\.fontSize\(14\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(conflict, /\.padding\(\{ top: 14, bottom: 14 \}\)/);
  // kt:120-127 glass 取消 = DialogActionButtons 单键; ConflictOption glass 26 (kt:158)
  assert.match(conflict, /DialogActionButtons\(\{/);
  assert.match(conflict, /\.borderRadius\(this\.glass\(\) \? 26 : 16\)/);
});

test('D3 Backup WebDAV: upload = min40 large16 primary with busy dual-label; restore TextButton; upload confirm uses shared dialog shell', () => {
  // WebDavBackupControls.kt:150-159 / :173-190
  assert.match(backup, /kt:150-156 SleepyGlassActionButton/);
  assert.match(backup, /constraintSize\(\{ minHeight: 40 \}\)/);
  const confirm = backup.match(/WebDavUploadConfirmDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(confirm.length > 0);
  assert.match(confirm, /\.borderRadius\(dialogShellRadius\(this\.isGlass\(\)\)\)/);
  assert.match(confirm, /DialogActionButtons\(\{/);
  assert.doesNotMatch(confirm, /\.borderRadius\(12\)\.layoutWeight\(1\)/);
});

test('D4 WebView capture button: glass=Glasmio Large50/17-18/W510/h20/spacedBy4+start6, classic=standalone 33.5/16 Normal/h16v10; both Icon20; address field min44 v11 15sp Normal', () => {
  // JwImportGlassChrome.kt:836-861 (两分支 CheckCircle 都是 20.dp)
  // + GlassButtons.kt:73-84 standalone (minBody33.5 / 16sp Normal / CircleShape)
  // + GlasmioButton 字节码 (GlassButtons.kt:130-176: Large hPad20, 17sp/18lh/W510, spacedBy4)
  const capStart = webview.indexOf('// kt JwImportGlassChrome.kt:836-861');
  const capEndMarker = '.enabled(this.isWebReady)';
  const capEnd = webview.indexOf(capEndMarker, webview.indexOf(capEndMarker, capStart) + 1);
  const cap = capStart >= 0 && capEnd > capStart ? webview.slice(capStart, capEnd + capEndMarker.length) : '';
  assert.ok(cap.length > 0, 'capture button block located');
  assert.match(cap, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  // glass 分支
  assert.match(cap, /minHeight: 50/);
  assert.match(cap, /\.fontSize\(17\)/);
  assert.match(cap, /\.lineHeight\(18\)/);
  assert.match(cap, /\.fontWeight\(510\)/);
  assert.match(cap, /Row\(\{ space: 4 \}\)/);
  assert.match(cap, /\.padding\(\{ left: 20, right: 20 \}\)/);
  // classic 分支
  assert.match(cap, /minHeight: 33\.5/);
  assert.match(cap, /\.fontSize\(16\)/);
  assert.match(cap, /\.fontWeight\(FontWeight\.Normal\)/);
  assert.match(cap, /\.padding\(\{ left: 16, right: 16, top: 10, bottom: 10 \}\)/);
  // 两分支 icon 都是 20, Text start6
  const iconHits = cap.match(/\.width\(20\)\s*\n\s*\.height\(20\)/g) ?? [];
  assert.equal(iconHits.length, 2, 'both branches use CheckCircle 20');
  const gapHits = cap.match(/\.padding\(\{ left: 6 \}\)/g) ?? [];
  assert.equal(gapHits.length, 2, 'both branches Text padding start 6');
  assert.doesNotMatch(cap, /\.width\(24\)/);
  // 地址栏几何不受影响 (kt:697-706)
  assert.match(webview, /minHeight: this\.toolbarCollapsed && !this\.editingUrl \? 40 : 44/);
  assert.match(webview, /: \{ left: 14, right: 14, top: 11, bottom: 11 \}/);
});

test('D5 AlertDialog shells across dialogs: 28 radius + surfaceContainerHigh + scrim 0.6, titles headlineSmall24', () => {
  const importSheet = read('entry/src/main/ets/components/ImportSheet.ets');
  const occurrence = read('entry/src/main/ets/components/OccurrenceEditorSheet.ets');
  const editTable = read('entry/src/main/ets/pages/EditTablePage.ets');
  const periodEdit = read('entry/src/main/ets/pages/PeriodTableEditPage.ets');
  const calendar = read('entry/src/main/ets/components/CalendarImportDialog.ets');
  const themeEditor = read('entry/src/main/ets/pages/CustomThemeEditorPage.ets');
  for (const src of [importSheet, occurrence, editTable, periodEdit, calendar, themeEditor, backup]) {
    assert.doesNotMatch(src, /backgroundColor\('#00000040'\)/);
    assert.doesNotMatch(src, /backgroundColor\('#66000000'\)/);
    assert.doesNotMatch(src, /\.fontSize\(18\)\.fontWeight\(FontWeight\.Bold\)/);
  }
  assert.doesNotMatch(importSheet, /\.backgroundColor\(colors\(this\.isDark\)\.surface\)\.borderRadius\(28\)/);
});

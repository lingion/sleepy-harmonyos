// 弹窗壳 LiquidGlass 双分支存在性契约 — dialog_shell_sheets 属地 4 文件 (2026-12-13)。
// Android 真源: git -C ~/sleepy show github/main:<path> (= 2821323d2)。
// 权威几何: GlassOverlayContent.kt:168-216 NativeGlassAlertContent
//   (宽 max320 / r34 / 内容 h30 v22-4 / 标题 17/21 SemiBold / 标题→正文 7 / 正文 14/20),
//   scrim NativeLight/DarkModalDimAmount 0.2/0.48 (GlassOverlays.kt:58-59);
//   动作组 inset16 gap8 (NativeGlassAlertActionMetrics kt:85-91),
//   TextButton/GlassButton 在 confirm/dismiss 槽收敛 NativeGlassAlertActionButton
//   (GlassButtons.kt:249-256/:339-346, min48 胶囊 r24 actionColor@0.12 + 17/21 Medium h12v8)。
// 壳 helper = components/GlassDialogShell.ets (共享真源, 恒从工作树读)。
// 红绿: DIALOG_SHELL_SHEETS_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-shellsheets) 时红,
//   工作树绿。classic 几何不变量由各既有契约 (dialog-field H1/J2/J4、holiday H13 等) 分支内锁定。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.DIALOG_SHELL_SHEETS_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const readWork = (p) => fs.readFileSync(path.join(repoRoot, p), 'utf8');
const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = process.env.SLEEPY_ANDROID_REVISION || execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', androidRoot, 'show', `${revision}:${p}`],
  { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const calendar = read('entry/src/main/ets/components/CalendarImportDialog.ets');
const importSheet = read('entry/src/main/ets/components/ImportSheet.ets');
const holiday = read('entry/src/main/ets/pages/HolidaySettingsPage.ets');
const jw = read('entry/src/main/ets/pages/imports/JwImportPage.ets');
const shell = readWork('entry/src/main/ets/components/GlassDialogShell.ets');

/** @Builder 方法体 (2 空格缩进收尾) */
const builder = (src, name) => {
  const m = src.match(new RegExp(`${name}\\(\\) \\{[\\s\\S]*?\\n  \\}`));
  assert.ok(m, `builder ${name} missing`);
  return m[0];
};

/** builder 内 glass 分支切片 —  brace 深度扫描定位同层 else (内部 if/else 不截断) */
const glassBranch = (block) => {
  const marker = 'if (this.glass()) {';
  const at = block.indexOf(marker);
  assert.ok(at >= 0, 'glass branch missing');
  let depth = 0;
  let i = at + marker.length - 1; // 指向 if 的开 brace
  for (; i < block.length; i++) {
    const ch = block[i];
    if (ch === '{') depth++;
    else if (ch === '}') {
      depth--;
      if (depth === 0) {
        const rest = block.slice(i, i + 12);
        assert.ok(/^\}\s*else\s*\{/.test(rest), `glass branch must end with } else {: ${rest}`);
        return block.slice(at, i);
      }
    }
  }
  assert.fail('unbalanced glass branch');
};

/** glass 壳 helper 调用形态 — 缺一即回潮手搓几何 */
const assertShellHelpers = (glass) => {
  assert.match(glass, /dialogShellMaxWidth\(true\)/);
  assert.match(glass, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(glass, /dialogContentPadding\(true\)/);
  assert.match(glass, /dialogShellBackground\(true, this\.isDark\)/);
  assert.match(glass, /dialogShellBlur\(true\)/);
  assert.match(glass, /margin\(\{ left: 24, right: 24 \}\)/);
};

// ═══════════ K: Android 真源锚 (git show 抽取) ═══════════

test('K1 kt 锚: NativeGlassAlertContent 320/h30v22-4/17-21/14-20 + 动作组 inset16 + 槽位收敛', () => {
  const overlay = kt(`${KT_UI}/component/liquidglass/GlassOverlayContent.kt`);
  assert.match(overlay, /internal fun NativeGlassAlertContent\(/);
  assert.match(overlay, /widthIn\(max = 320\.dp\)\.fillMaxWidth\(\)/);
  assert.match(overlay, /padding\(start = 30\.dp, end = 30\.dp, top = 22\.dp, bottom = 4\.dp\)/);
  assert.match(overlay, /fun nativeGlassAlertActionTextStyle\(\)[^=]*= MaterialTheme\.typography\.labelLarge\.copy\(\s*fontSize = SleepyTextStyle\.glassBody\(\)\.fontSize, lineHeight = 21\.sp, fontWeight = FontWeight\.Medium/);
  assert.match(kt(`${KT_UI}/theme/Theme.kt`), /fun glassBody\(\) = TextStyle\(fontSize = 17\.sp, lineHeight = 21\.sp\)/);
  assert.match(overlay, /ProvideTextStyle\(MaterialTheme\.typography\.bodyMedium\.copy\(\s*fontSize = 14\.sp, lineHeight = 20\.sp/);
  assert.match(overlay, /val inset = 16\.dp/);
  assert.match(overlay, /internal fun NativeGlassAlertActionButton\(/);
  assert.match(overlay, /containerColor = actionColor\.copy\(alpha = \.12f\), contentColor = actionColor/);
  const buttons = kt(`${KT_UI}/component/liquidglass/GlassButtons.kt`);
  assert.match(buttons, /if \(hasGlass\(\) && LocalGlassAlertAction\.current\) \{\s*\n\s*NativeGlassAlertActionButton\(/);
});

test('K2 kt 锚: 4 文件全部弹窗 nativeActions confirm 槽存在', () => {
  const cal = kt(`${KT_UI}/screen/mine/CalendarImportDialog.kt`);
  assert.match(cal, /confirmButton = \{ if \(nativeActions\) actions\(\) \}/);
  const calConfirms = cal.match(/AlertDialog\(/g) ?? [];
  assert.ok(calConfirms.length >= 3, 'CalendarImportDialog 主弹窗/FinalConfirm/DeleteConfirm');
  const imp = kt(`${KT_UI}/screen/imports/ImportSheet.kt`);
  assert.match(imp, /confirmButton = \{ if \(nativeActions\) purePeriodActions\(\) \}/);
  assert.match(imp, /confirmButton = \{ if \(nativeActions\) actions\(\) \}/);
  assert.match(imp, /if \(nativeActions\) \{\s*\n\s*Column\(Modifier\.nativeGlassAlertActionGroupLayout\(\)/);
  const hol = kt(`${KT_UI}/screen/mine/HolidaySettingsScreen.kt`);
  assert.match(hol, /thirdText = if \(isNew\) null else stringResource\(R\.string\.holiday_delete_range\)/);
  assert.match(hol, /thirdDestructive = true/);
  assert.doesNotMatch(hol, /if \(!isNew && !nativeActions\)/);
  const holAt = hol.indexOf('val actions: @Composable () -> Unit');
  assert.ok(holAt >= 0);
  const holDialog = hol.slice(holAt);
  assert.match(holDialog, /verticalScroll\(rememberScrollState\(\)\)[\s\S]*?if \(!nativeActions\) actions\(\)/);
  assert.match(holDialog, /confirmButton = \{ if \(nativeActions\) actions\(\) \}/);
  const exit = kt(`${KT_UI}/screen/imports/ExitDraftState.kt`);
  assert.match(exit, /confirmButton = \{ if \(nativeActions\) actions\(\) \}/);
  assert.match(exit, /Spacer\(Modifier\.height\(20\.dp\)\)/);
  const jwPreview = kt(`${KT_UI}/screen/imports/JwImportPreviewStage.kt`);
  assert.match(jwPreview, /GlassAlertDialog as AlertDialog/);
  assert.match(jwPreview, /R\.string\.update_from_jw_title/);
  const jwDialogs = kt(`${KT_UI}/screen/imports/JwImportDialogs.kt`);
  assert.match(jwDialogs, /GlassAlertDialog as AlertDialog/);
  assert.match(jwDialogs, /R\.string\.jw_catalog_pending_message/);
});

test('K3 共享 helper 真源: GlassDialogShell 几何值 (320/34/0.2|0.48/22-28-400/7/14-20/h30v22-4)', () => {
  assert.match(shell, /return glass \? 320 : 560;/);
  assert.match(shell, /return glass \? 34 : 28;/);
  assert.match(shell, /withAlpha\('#000000', isDark \? 0\.48 : 0\.2\)/);
  assert.match(shell, /return SleepyTypography\.titleLarge\.fontSize;/);
  assert.match(shell, /return SleepyTypography\.titleLarge\.lineHeight;/);
  assert.match(shell, /function dialogTitleWeight\(glass: boolean\): number \{\s*return 400;/);
  assert.match(shell, /return glass \? 7 : 16;/);
  assert.match(shell, /function dialogBodyFontSize\(glass: boolean\): number \{\s*return 14;/);
  assert.match(shell, /function dialogBodyLineHeight\(glass: boolean\): number \{\s*return 20;/);
  assert.match(shell, /return \{ left: 30, right: 30, top: 22, bottom: 4 \};/);
  assert.match(shell, /return glass \? BlurStyle\.COMPONENT_THICK : BlurStyle\.NONE;/);
});

// ═══════════ C: CalendarImportDialog (kt:124-358 / :362-377 / :382-410) ═══════════

test('C1 主弹窗双分支: glass 壳 helper + confirm 槽 DAB(自带 inset16 无外包 padding); text max560 spacedBy10', () => {
  const dlg = builder(calendar, 'MainDialog');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /dialogTitleFontSize\(true\)/);
  assert.match(glass, /dialogTitleGap\(true\)/);
  assert.match(glass, /constraintSize\(\{ maxHeight: this\.scrollMax\(560\) \}\)/);
  assert.match(glass, /Column\(\{ space: 10 \}\)/);
  assert.match(glass, /this\.MainTextContent\(\);/);
  // confirm 槽 DialogActionButtons 裸挂 (kt:357), 无外层 padding
  assert.match(glass, /DialogActionButtons\(\{[\s\S]*?\}\)\s*\n\s*\.width\('100%'\);/);
  assert.doesNotMatch(glass, /\.padding\(16\)/);
  // classic: Spacer4 + actions 尾 (kt:351-353)
  const classic = dlg.slice(dlg.indexOf('} else {'));
  assert.match(classic, /Column\(\)\.height\(4\);/);
  assert.match(classic, /DialogActionButtons\(\{/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('C2 预览/确认导入/删除键双形态: glass=GlassAction(min48 r24 @0.12 17 Medium h12v8), 删除 destructive=error', () => {
  const act = calendar.match(/struct CalendarGlassAction \{[\s\S]*?\n\}/)?.[0] ?? '';
  assert.ok(act.length > 0);
  assert.match(act, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(act, /\.fontSize\(17\)/);
  assert.match(act, /\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(act, /withAlpha\(this\.actionColor, 0\.12\)/);
  assert.match(act, /\.borderRadius\(24\)/);
  assert.match(act, /padding\(\{ left: 12, right: 12, top: 8, bottom: 8 \}\)/);
  const text = builder(calendar, 'MainTextContent');
  const hits = text.match(/if \(this\.glass\(\)\) \{/g) ?? [];
  assert.ok(hits.length >= 3, 'calendar_preview_action/calendar_confirm_import/calendar_delete_managed 三处双形态');
  assert.match(text, /actionColor: colors\(this\.isDark\)\.error/);
});

test('C3 FinalConfirm/DeleteConfirm 双分支: glass 壳 helper + 双键 equalCells(Row space8 layoutWeight1 padding16); DeleteConfirm confirm=error', () => {
  for (const name of ['FinalConfirmDialog', 'DeleteConfirmDialog']) {
    const dlg = builder(calendar, name);
    const glass = glassBranch(dlg);
    assertShellHelpers(glass);
    assert.match(glass, /dialogTitleFontSize\(true\)/);
    assert.match(glass, /dialogBodyFontSize\(true\)/);
    assert.match(glass, /Row\(\{ space: 8 \}\)/);
    assert.equal((glass.match(/\.layoutWeight\(1\)/g) ?? []).length, 2);
    assert.match(glass, /\.padding\(16\)/);
    assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  }
  const del = glassBranch(builder(calendar, 'DeleteConfirmDialog'));
  assert.match(del, /actionColor: colors\(this\.isDark\)\.error/);
});

// ═══════════ I: ImportSheet (kt:286-307 错误弹窗除外的 5 弹窗) ═══════════

test('I1 FormatDetailDialog 双分支: glass 壳 helper + 单键 GlassAction inset16; copy_prompt glass=min48 胶囊 @0.12 17 Medium / classic=height48 large16', () => {
  const dlg = builder(importSheet, 'FormatDetailDialog');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /ImportGlassAction\(\{/);
  assert.match(glass, /\.padding\(16\)/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  const text = builder(importSheet, 'FormatDetailContent');
  const at = text.indexOf('if (this.glass()) {');
  const elseAt = text.indexOf('} else {', at);
  assert.ok(at >= 0 && elseAt > at, 'copy_prompt 双分支');
  const g = text.slice(at, elseAt);
  const c = text.slice(elseAt);
  assert.match(g, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(g, /\.borderRadius\(24\)/);
  assert.match(g, /withAlpha\(colors\(this\.isDark\)\.primary, 0\.12\)/);
  assert.match(g, /\.fontSize\(17\)/);
  assert.match(c, /\.width\('100%'\)\.height\(48\)/);
  assert.match(c, /\.borderRadius\(16\)/);
});

test('I2 PreviewDialog 双分支: glass 壳 helper + confirm 槽整组(开关区 top16+行 h16=总 inset16, space12) + DAB 裸挂; text 区无开关/actions', () => {
  const dlg = builder(importSheet, 'PreviewDialog');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /Column\(\{ space: 12 \}\) \{\s*\n\s*this\.PreviewOptionSwitches\(\);/);
  assert.match(glass, /\.padding\(\{ top: 16 \}\)/);
  assert.match(glass, /DialogActionButtons\(\{[\s\S]*?\}\)\s*\n\s*\.width\('100%'\);/);
  assert.doesNotMatch(glass, /\.padding\(16\)/);
  // 开关行 h16 是 classic 不变量 (行内自带), glass 容器只补 top16
  const switches = builder(importSheet, 'PreviewOptionSwitches');
  assert.equal((switches.match(/padding\(\{ left: 16, right: 16 \}\)/g) ?? []).length, 3);
  // glass text 区 (PreviewTextContent) 不含开关与动作
  const text = builder(importSheet, 'PreviewTextContent');
  assert.doesNotMatch(text, /PreviewOptionSwitches/);
  assert.doesNotMatch(text, /DialogActionButtons/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('I3 ConfirmDialog 双分支: glass 壳 helper + 17/21/600 标题 + ConfirmActions confirm 槽裸 DAB; classic text 尾 padding16', () => {
  const dlg = builder(importSheet, 'ConfirmDialog');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /dialogTitleFontSize\(true\)/);
  assert.match(glass, /dialogTitleLineHeight\(true\)/);
  assert.match(glass, /dialogTitleWeight\(true\)/);
  assert.match(glass, /this\.ConfirmTextContent\(\);/);
  assert.match(glass, /this\.ConfirmActions\(\);/);
  const actions = builder(importSheet, 'ConfirmActions');
  const at = actions.indexOf('if (this.glass()) {');
  const elseAt = actions.indexOf('} else {', at);
  assert.ok(at >= 0 && elseAt > at);
  const g = actions.slice(at, elseAt);
  const c = actions.slice(elseAt);
  assert.match(g, /DialogActionButtons\(\{[\s\S]*?\}\)\s*\n\s*\.width\('100%'\);/);
  assert.doesNotMatch(g, /\.padding\(16\)/);
  assert.match(c, /\}\.width\('100%'\)\.padding\(16\);/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('I4 PurePeriodDialog 双分支: glass 壳 helper + PurePeriodActions confirm 槽裸 DAB(confirmEnabled 三条件); classic text 尾 padding16', () => {
  const dlg = builder(importSheet, 'PurePeriodDialog');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /this\.PurePeriodTextContent\(\);/);
  assert.match(glass, /this\.PurePeriodActions\(\);/);
  const actions = builder(importSheet, 'PurePeriodActions');
  assert.match(actions, /DialogActionButtons\(\{[\s\S]*?\}\)\s*\n\s*\.width\('100%'\);/);
  assert.match(actions, /confirmEnabled: !this\.loading && this\.purePeriodName\.trim\(\)\.length > 0 && !this\.pureNameTaken\(\)/);
  assert.doesNotMatch(actions, /\.padding\(16\)/);
  const classic = dlg.slice(dlg.indexOf('} else {'));
  assert.match(classic, /\}\.width\('100%'\)\.padding\(16\);/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('I5 ExistingTablesDialog 双分支: glass 壳 helper + 源表行 standalone(33.5/16 Normal/透明胶囊/h12v6) + 单键 GlassAction inset16; classic min40 行保留', () => {
  const dlg = builder(importSheet, 'ExistingTablesDialog');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /constraintSize\(\{ minHeight: 33\.5 \}\)/);
  assert.match(glass, /\.fontSize\(16\)\.fontWeight\(FontWeight\.Normal\)/);
  assert.match(glass, /\.backgroundColor\(Color\.Transparent\)/);
  assert.match(glass, /padding\(\{ left: 12, right: 12, top: 6, bottom: 6 \}\)/);
  // 外层命中盒 48 (GlassControlLayout.touchTarget kt:62), 光学体与命中区分离
  assert.match(glass, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(glass, /ImportGlassAction\(\{/);
  assert.match(glass, /\.padding\(16\)/);
  const classic = dlg.slice(dlg.indexOf('} else {'));
  assert.match(classic, /constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(classic, /\.fontSize\(14\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('I6 解析按钮双分支: glass 无固定 48 高(min50 Glasmio Large + 16 Normal), classic height48 + labelLarge14 Medium (kt:907-921)', () => {
  const body = builder(importSheet, 'SheetBody');
  const at = body.indexOf('if (this.glass()) {');
  const elseAt = body.indexOf('} else {', at);
  assert.ok(at >= 0 && elseAt > at);
  const g = body.slice(at, elseAt);
  const c = body.slice(elseAt, body.indexOf('\n            }', elseAt));
  assert.match(g, /constraintSize\(\{ minHeight: 50 \}\)/);
  assert.match(g, /\.fontSize\(16\)\.fontWeight\(FontWeight\.Normal\)/);
  assert.doesNotMatch(g, /\.height\(48\)/);
  assert.match(c, /\.width\('100%'\)\.height\(48\)\.borderRadius\(16\)/);
  assert.match(c, /\.fontSize\(14\)\.fontWeight\(FontWeight\.Medium\)/);
});

// ═══════════ H: HolidaySettingsPage (kt:955-1048) ═══════════

test('H1 HolidayRangeEditDialog 双分支: glass 壳 helper + confirm 槽 DAB(save enabled=datesValid / cancel / third=delete_range thirdDestructive); text 无删除块; classic 同一组三键', () => {
  const dlg = builder(holiday, 'HolidayRangeEditDialog');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /dialogTitleFontSize\(true\)/);
  assert.match(glass, /confirmText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.save'\)\)/);
  assert.match(glass, /confirmEnabled: this\.editDatesValid\(\)/);
  assert.match(glass, /thirdText: this\.editIsNew \? '' : getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.holiday_delete_range'\)\)/);
  assert.match(glass, /thirdDestructive: true/);
  assert.match(glass, /DialogActionButtons\(\{[\s\S]*?\}\)\s*\n\s*\.width\('100%'\);/);
  assert.doesNotMatch(glass, /\.padding\(16\)/);
  const text = builder(holiday, 'HolidayEditTextContent');
  assert.doesNotMatch(text, /DialogActionButtons/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

// ═══════════ J: JwImportPage (kt:765-784 / :856-1090 / :1291-1315 / :1327-1350 / ExitDraftState:83-113) ═══════════

test('J1 ConfigDialogBuilder 双分支: glass 壳 helper + caller 标题列(17/21/600 + Spacer4 + count) + 双键 equalCells; classic 宽令牌/surface/extraLarge 原样', () => {
  const dlg = builder(jw, 'ConfigDialogBuilder');
  const glass = glassBranch(dlg);
  assertShellHelpers(glass);
  assert.match(glass, /dialogTitleFontSize\(true\)/);
  assert.match(glass, /margin\(\{ top: 4 \}\)/);
  assert.match(glass, /constraintSize\(\{ maxHeight: this\.scrollMax\(360, 220\) \}\)/);
  assert.match(glass, /Row\(\{ space: 8 \}\)/);
  assert.equal((glass.match(/\.layoutWeight\(1\)/g) ?? []).length, 2);
  assert.match(glass, /JwGlassAction\(\{/);
  assert.match(glass, /this\.requestExit\(\)/);
  assert.match(glass, /if \(this\.isApplying\) \{ return; \}/);
  const classic = dlg.slice(dlg.indexOf('} else {'));
  assert.match(classic, /\.width\(dialogShellWideWidth\(\)\)/);
  assert.match(classic, /backgroundColor\(this\.colors\(\)\.surface\)/);
  assert.match(classic, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
});

test('J2 catalogNotice 双分支: glass 壳 helper + mayTry 双键/pending 单键 GlassAction; 正文 16/19; classic 标准宽/24 原样', () => {
  const at = jw.indexOf('if (this.catalogNoticeSchool) {');
  assert.ok(at >= 0);
  const block = jw.slice(at, jw.indexOf('// ── SHSMU 学期起始日弹窗', at));
  const glass = glassBranch(block);
  assertShellHelpers(glass);
  assert.match(glass, /dialogBodyFontSize\(true\)/);
  assert.match(glass, /Row\(\{ space: 8 \}\)/);
  assert.equal((glass.match(/JwGlassAction\(\{/g) ?? []).length, 3, 'mayTry 双键 + pending 单键');
  assert.match(glass, /app\.string\.jw_catalog_try/);
  assert.match(glass, /app\.string\.jw_pending_close/);
  assert.match(block, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  const classic = block.slice(block.indexOf('} else {'));
  assert.match(classic, /\.width\(dialogShellWidth\(false\)\)/);
  assert.match(classic, /\.padding\(24\)/);
});

test('J3 shsmuStartDialog 双分支: glass 壳 helper + DatePickerField(isError) + 双键 equalCells; classic 标准宽 原样', () => {
  const at = jw.lastIndexOf('if (this.shsmuStartDialog) {'); // 返回键处理里也有同名判断, 取 build 里的那处
  assert.ok(at >= 0);
  const block = jw.slice(at, jw.indexOf('if (this.showExitConfirm) {', at));
  const glass = glassBranch(block);
  assertShellHelpers(glass);
  assert.match(glass, /DatePickerField\(\{\s*value: this\.shsmuStartInput,/);
  assert.match(glass, /isError: this\.shsmuError/);
  assert.match(glass, /Row\(\{ space: 8 \}\)/);
  assert.equal((glass.match(/\.layoutWeight\(1\)/g) ?? []).length, 2);
  assert.match(glass, /this\.replyShsmuStart\(false\)/);
  assert.match(glass, /this\.replyShsmuStart\(true\)/);
  assert.match(block, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('J4 showExitConfirm 双分支: glass 壳 helper + confirm 槽三键 DAB(delete destructive/continue/keep) 裸挂; classic Spacer20(margin top20) 原样 (ExitDraftState.kt:83-113)', () => {
  const at = jw.lastIndexOf('if (this.showExitConfirm) {');
  assert.ok(at >= 0);
  const block = jw.slice(at, jw.indexOf('// ── 逐组勾选弹窗', at));
  const glass = glassBranch(block);
  assertShellHelpers(glass);
  assert.match(glass, /dialogBodyFontSize\(true\)/);
  assert.match(glass, /confirmText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.jw_import_exit_delete_draft'\)\)/);
  assert.match(glass, /thirdText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.jw_import_exit_keep_draft'\)\)/);
  assert.match(glass, /destructive: true/);
  assert.match(glass, /DialogActionButtons\(\{[\s\S]*?\}\)\s*\n\s*\.width\('100%'\);/);
  assert.doesNotMatch(glass, /margin\(\{ top: 20 \}\)/);
  const classic = block.slice(block.indexOf('} else {'));
  assert.match(classic, /\.margin\(\{ top: 20 \}\)/);
  assert.match(block, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
});

test('J5 更新确认弹窗双分支 (kt:765-784): 状态驱动 showUpdateConfirm; glass 壳 helper + summary/no_changes + confirm enabled=!isApplying&&hasChanges; 无 AlertDialog.show 残留', () => {
  assert.doesNotMatch(jw, /AlertDialog\.show\(/);
  assert.match(jw, /@State showUpdateConfirm: boolean = false;/);
  const at = jw.indexOf('if (this.showUpdateConfirm && this.updateDiff !== null) {');
  assert.ok(at >= 0);
  const block = jw.slice(at);
  const glass = glassBranch(block);
  assertShellHelpers(glass);
  assert.match(glass, /app\.string\.update_from_jw_title/);
  assert.match(glass, /app\.string\.update_from_jw_summary/);
  assert.match(glass, /app\.string\.update_from_jw_no_changes/);
  assert.match(glass, /btnEnabled: !this\.isApplying && this\.updateHasChanges\(\)/);
  assert.match(glass, /Row\(\{ space: 8 \}\)/);
  assert.equal((glass.match(/\.layoutWeight\(1\)/g) ?? []).length, 2);
  assert.match(block, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  // dismiss = requestExit (kt:766/783)
  const dismiss = jw.match(/private dismissUpdateConfirm\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(dismiss, /this\.requestExit\(\);/);
});

test('J6 JwGlassAction = NativeGlassAlertActionButton 形态 (min48 r24 @0.12 17 Medium h12v8); 无 Button.lineHeight', () => {
  const act = jw.match(/struct JwGlassAction \{[\s\S]*?\n\}/)?.[0] ?? '';
  assert.ok(act.length > 0);
  assert.match(act, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(act, /\.fontSize\(17\)/);
  assert.match(act, /\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(act, /withAlpha\(this\.actionColor, 0\.12\)/);
  assert.match(act, /\.borderRadius\(24\)/);
  assert.match(act, /padding\(\{ left: 12, right: 12, top: 8, bottom: 8 \}\)/);
  for (const src of [calendar, importSheet, holiday, jw]) {
    // Button 属性链禁 .lineHeight (ArkTS 硬限制); Text.lineHeight 合法 — 只查 Button( 起链
    const buttonChains = src.match(/Button\([\s\S]*?(?=\n\s*\n|\n\s*(?:Text|Row|Column|Toggle|Scroll|Image|Stack|Blank|TextInput|DatePickerField|DialogActionButtons|ImportGlassAction|CalendarGlassAction|JwGlassAction|SettingsListRow|ForEach|if|\/\/)\b)/g) ?? [];
    for (const chain of buttonChains) {
      assert.ok(!/\.lineHeight\(/.test(chain), `Button 属性链带 .lineHeight: ${chain.slice(0, 100)}`);
    }
  }
});

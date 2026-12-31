// 弹窗壳双分支契约 — 5 个属地页面全部弹窗的 LiquidGlass 分支存在性 + P2 圆角/按钮档。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2), kt 锚现场抽取。
// 覆盖 15 个弹窗:
//   AddCoursePage: ColorPicker/DeleteConfirm/SaveError/GroupColorConfirm (DialogActionButtons confirm 槽)
//     + EdgeCandidatePicker(单键)/NewEdgeSlot/SlotEdit(双键) (裸 GlassButton → EdgeGlassAction)
//   CustomThemeEditorPage: ColorPicker/DeleteConfirm
//   WidgetEditPage: Confirm(scroll)/AppearanceColorPicker
//   EditTablePage: RebindConfirm/DeleteConfirm
//   PeriodTableEditPage: SavePreview/DeleteConfirm
// glass 壳几何 = GlassAlertDialog(GlassOverlays.kt:103-215) + NativeGlassAlertContent
//   (GlassOverlayContent.kt NativeGlassAlertContent): max320/r34/h30v22-4/标题17-21 SemiBold/Spacer7/正文14-20/
//   scrim 0.2/0.48; actions 移壳底 confirm 槽, text 尾 Spacer+actions 仅 classic。
// P2: PendingPolicyBanner 26:large16 (kt:58); EditTable/PeriodEdit 保存/删除 Glasmio Large50
//   Capsule 档 (GlasmioChromeBridge.kt:404-499 + GlasmioButtonDefaults.LargeHeight=50 字节码);
//   PeriodEdit TopBar GlasmioIsolatedIconButton 44/20 onBackground (kt:179-196);
//   名称卡/节次卡 26:extraLarge (kt:219/241)。
// 红绿: DIALOG_SHELL_PAGES_ROOT 指 git show HEAD 导出树 (/tmp/parity/redcheck-shellpages) 时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.DIALOG_SHELL_PAGES_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
// 共享组件恒从工作树读 (红树只导出 5 个独占页面)
const readWork = (p) => fs.readFileSync(path.join(repoRoot, p), 'utf8');
const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', androidRoot, 'show', `${revision}:${p}`], { encoding: 'utf8' });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const addCourse = read('entry/src/main/ets/pages/AddCoursePage.ets');
const theme = read('entry/src/main/ets/pages/CustomThemeEditorPage.ets');
const widgetEdit = read('entry/src/main/ets/pages/WidgetEditPage.ets');
const editTable = read('entry/src/main/ets/pages/EditTablePage.ets');
const periodEdit = read('entry/src/main/ets/pages/PeriodTableEditPage.ets');
const shellHelpers = readWork('entry/src/main/ets/components/GlassDialogShell.ets');
const settingsCards = readWork('entry/src/main/ets/components/SettingsCards.ets');

/** 安卓源切片: 两端锚点都必须存在 */
const between = (src, from, to) => {
  const i = src.indexOf(from);
  const j = src.indexOf(to, i + from.length);
  assert.ok(i >= 0 && j > i, `slice ${from}`);
  return src.slice(i, j);
};
/** 安卓源里标题等引用了 R.string.<id> 的 AlertDialog 调用段 */
const dialogWith = (src, id) => {
  const hit = src.split(/\bAlertDialog\(/).slice(1).find((d) => d.includes(`R.string.${id})`));
  assert.ok(hit, `AlertDialog ${id}`);
  return hit;
};
const builder = (src, name) => src.match(new RegExp(name + '\\(\\) \\{[\\s\\S]*?\\n  \\}'))?.[0] ?? '';
// 顶层双分支收口 = 与 if (dialogActionsInConfirmSlot…) 同缩进的 } else {
// (WidgetEdit ConfirmDialog 外包 if(showConfirmDialog) 缩进 8, 其余页缩进 6;
//  内层 ForEach if(c.exists) 的 else 缩进更深, 不会误切)
const elseIndexOf = (dlg, from) => {
  const ifPos = dlg.indexOf('if (dialogActionsInConfirmSlot', from);
  assert.ok(ifPos >= 0, 'confirm 槽 if 存在');
  const lineStart = dlg.lastIndexOf('\n', ifPos) + 1;
  const indent = dlg.slice(lineStart, ifPos);
  return dlg.indexOf('\n' + indent + '} else {', ifPos);
};
const glassSlice = (dlg) => {
  const i = dlg.indexOf('dialogActionsInConfirmSlot');
  const j = elseIndexOf(dlg, 0);
  assert.ok(i >= 0 && j > i, 'glass/classic 双分支切分');
  return dlg.slice(i, j);
};
const classicSlice = (dlg) => {
  const j = elseIndexOf(dlg, 0);
  assert.ok(j > 0, 'classic 分支存在');
  return dlg.slice(j);
};

// 每个弹窗的 glass 壳 helper 调用形态 (测试断言 helper 名, 不接受字面量替代)
function assertGlassShell(dlg, label) {
  assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/, label);
  assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/, label);
  assert.match(dlg, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/, label);
  assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/, label);
  assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/, label);
  assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/, label);
  assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/, label);
  assert.match(dlg, /fontSize\(dialogTitleFontSize\(true\)\)/, label);
  assert.match(dlg, /lineHeight\(dialogTitleLineHeight\(true\)\)/, label);
  assert.match(dlg, /fontWeight\(dialogTitleWeight\(true\)\)/, label);
  assert.match(dlg, /margin\(\{ bottom: dialogTitleGap\(true\) \}\)/, label);
  // 两侧留白由外层或面板提供; 点击由面板的空 onClick 接住 (设置域由 settings-audit 锁定),
  // 其余页面仍保留 Transparent 写法, 两种都接受
  assert.match(dlg, /\.(margin|padding)\(\{ left: 24, right: 24 \}\)/, label);
  assert.match(dlg, /HitTestMode\.Transparent|\.onClick\(\(\)(: void)? => \{\s*\}\)/, label);
  // scrim helper (classic 分支返回原值)
  assert.match(dlg, /dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)/, label);
  // glass 分支正文 helper (caller 显式 style 覆盖的正文允许保留 caller 字号)
  const g = glassSlice(dlg);
  assert.match(g, /fontSize\(dialogTitleFontSize\(true\)\)/, label + ' glass 标题');
}

// DialogActionButtons 型弹窗: glass actions 在壳底 confirm 槽 (紧贴内容 Column, 无额外 padding),
// text 尾不再渲染 actions 与 Spacer12; classic 保留原 Material 壳。
function assertConfirmSlotDialog(src, name, classicWidth, extraClassic) {
  const dlg = builder(src, name);
  assert.ok(dlg.length > 0, name + ' builder 存在');
  assertGlassShell(dlg, name);
  const g = glassSlice(dlg);
  assert.match(g, /DialogActionButtons\(\{/, name + ' glass confirm 槽');
  assert.match(g, /\.width\('100%'\)/, name + ' glass actions 满宽');
  assert.doesNotMatch(g, /(Blank|Row)\(\)\.height\(12\)/, name + ' glass text 尾无 Spacer12');
  assert.doesNotMatch(g, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 24 \}\)/, name + ' glass actions 无 Material padding');
  const c = classicSlice(dlg);
  assert.match(c, /DialogActionButtons\(\{/, name + ' classic actions 保留');
  if (classicWidth) {
    assert.match(c, new RegExp("\\.width\\('" + classicWidth + "'\\)"), name + ' classic 宽保留');
  }
  assert.match(c, /surfaceContainerHigh/, name + ' classic High 底保留');
  if (extraClassic) { extraClassic(c, name); }
  return dlg;
}

// ═══════════ K: Android 真源锚 (git show 现场抽取, 行号证据) ═══════════

test('K1 glass 壳几何真源: GlassOverlays scrim 0.2/0.48 + FlClashGlassShape(34); GlassOverlayContent max320/h30v22-4/17-21 SemiBold/Spacer7/14-20', () => {
  const overlays = kt(`${KT_UI}/component/liquidglass/GlassOverlays.kt`).split('\n');
  assert.match(overlays[57], /NativeLightModalDimAmount = 0\.2f/);
  assert.match(overlays[58], /NativeDarkModalDimAmount = 0\.48f/);
  assert.match(overlays[138], /carrierShape = shape \?: FlClashGlassShape\(34f\)/);
  const content = kt(`${KT_UI}/component/liquidglass/GlassOverlayContent.kt`);
  const alert = between(content, 'internal fun NativeGlassAlertContent(', 'private enum class AlertActionSlot');
  assert.match(alert, /widthIn\(max = 320\.dp\)\.fillMaxWidth\(\)/);
  assert.match(alert, /padding\(start = 30\.dp, end = 30\.dp, top = 22\.dp, bottom = 4\.dp\)/);
  assert.match(alert, /fontSize = SleepyTextStyle\.glassBody\(\)\.fontSize, lineHeight = 21\.sp,\s*fontWeight = FontWeight\.SemiBold/);
  assert.match(kt(`${KT_UI}/theme/Theme.kt`), /fun glassBody\(\) = TextStyle\(fontSize = 17\.sp, lineHeight = 21\.sp\)/);
  assert.match(alert, /if \(text != null\) Spacer\(Modifier\.height\(7\.dp\)\)/);
  assert.match(alert, /fontSize = 14\.sp, lineHeight = 20\.sp/);
  // 共享 helper 与真源一致
  assert.match(shellHelpers, /return glass \? 34 : 28;/);
  assert.match(shellHelpers, /return glass \? 320 : 560;/);
  assert.match(shellHelpers, /withAlpha\('#000000', isDark \? 0\.48 : 0\.2\)/);
  assert.match(shellHelpers, /return \{ left: 30, right: 30, top: 22, bottom: 4 \};/);
  assert.match(shellHelpers, /function dialogBodyFontSize\(glass: boolean\): number \{\s*return 14;/);
  assert.match(shellHelpers, /function dialogBodyLineHeight\(glass: boolean\): number \{\s*return 20;/);
});

test('K2 各弹窗 confirm 槽/text 尾真源: ColorPicker/AddCourse/CustomTheme/WidgetEdit/EditTable/PeriodTableEdit, 对话框列距与经典间隔 descriptionGap', () => {
  const cp = kt(`${KT_UI}/component/ColorPickerDialog.kt`).split('\n');
  assert.match(cp[79], /val nativeActions = LocalUiStyle\.current == UiStyle\.LiquidGlass/);
  assert.match(cp[144], /if \(!nativeActions\) actions\(\)/);
  assert.match(cp[147], /confirmButton = \{ if \(nativeActions\) actions\(\) \}/);
  const ac = kt(`${KT_UI}/screen/edit/AddCourseScreen.kt`);
  assert.match(dialogWith(ac, 'confirm_delete'), /confirmButton = \{ if \(nativeActions\) deleteActions\(\) \}/);
  assert.match(ac, /confirmButton = \{ if \(nativeActions\) groupColorActions\(\) \}/);
  const edge = between(ac, 'private fun EdgeCandidatePickerDialog(', 'private fun NewEdgeSlotDialog(');
  assert.match(edge, /FlClashGlassShape\(12f\) else SleepyTheme\.shapes\.medium/);
  const ct = kt(`${KT_UI}/screen/mine/CustomThemeEditorScreen.kt`);
  const ctDelete = dialogWith(ct, 'theme_editor_delete_confirm');
  assert.match(ctDelete, /if \(!nativeDialogActions\)/);
  assert.match(ctDelete, /confirmButton = \{ if \(nativeDialogActions\) actions\(\) \}/);
  const we = kt(`${KT_UI}/screen/widget/WidgetEditScrollSection.kt`).split('\n');
  assert.match(we[81], /confirmButton = \{ if \(nativeDialogActions\) actions\(\) \}/);
  const wa = kt(`${KT_UI}/screen/widget/WidgetEditAppearanceSection.kt`);
  assert.equal((wa.match(/^\s+ColorPickerDialog\(/gm) ?? []).length, 1);
  const et = kt(`${KT_UI}/screen/mine/EditTableScreen.kt`);
  const pe = kt(`${KT_UI}/screen/mine/PeriodTableEditScreen.kt`);
  const pairs = [[et, 'edit_table_delete_confirm'], [et, 'period_table_bind_preview_title'],
    [pe, 'period_table_save_preview_title'], [pe, 'period_table_delete_confirm']];
  for (const [src, id] of pairs) {
    const d = dialogWith(src, id);
    assert.match(d, /if \(!nativeDialogActions\)/, id);
    assert.match(d, /confirmButton = \{ if \(nativeDialogActions\) actions\(\) \}/, id);
    assert.match(d, /spacedBy\(SettingsLayout\.descriptionGap\)/, id);
    assert.match(d, /Spacer\(modifier = Modifier\.height\(SettingsLayout\.descriptionGap\)\)/, id);
  }
  // 鸿蒙: 四个弹窗的正文列距与经典动作间隔同档
  for (const [src, name] of [[editTable, 'RebindConfirmDialog'], [editTable, 'DeleteConfirmDialog'],
    [periodEdit, 'SavePreviewDialog'], [periodEdit, 'DeleteConfirmDialog']]) {
    const dlg = builder(src, name);
    assert.match(dlg, /Column\(\{ space: SettingsLayout\.descriptionGap \}\)/, name);
    assert.doesNotMatch(dlg, /Column\(\{ space: 8 \}\)/, name);
  }
  for (const name of ['SavePreviewDialog', 'DeleteConfirmDialog']) {
    const c = classicSlice(builder(periodEdit, name));
    assert.match(c, /Row\(\)\.height\(SettingsLayout\.descriptionGap\);/, name);
    assert.doesNotMatch(c, /margin\(\{ top: 8 \}\)/, name);
  }
});

test('K3 P2 真源: Banner 26:large; PE Isolated + 卡26; ET/PE Rounded/tint; Bridge prominent Large + 14/20 标签', () => {
  const themeKt = kt(`${KT_UI}/theme/Theme.kt`);
  assert.match(themeKt, /val glassCardShape = FlClashGlassShape\(26f\)/);
  const banner = kt(`${KT_UI}/screen/mine/PendingPolicyBanner.kt`);
  assert.match(banner, /SleepyTheme\.glassCardShape else SleepyTheme\.shapes\.large/);
  const pe = kt(`${KT_UI}/screen/mine/PeriodTableEditScreen.kt`);
  assert.equal((pe.match(/^\s*GlasmioIsolatedIconButton\(/gm) ?? []).length, 2);
  assert.equal((pe.match(/SleepyTheme\.glassCardShape else SleepyTheme\.shapes\.extraLarge/g) ?? []).length, 2);
  const et = kt(`${KT_UI}/screen/mine/EditTableScreen.kt`);
  for (const src of [pe, et]) {
    assert.match(src, /SleepyGlassActionButton\([\s\S]*?Icons\.Rounded\.Check else Icons\.Outlined\.Check/);
    assert.match(src, /tintColor = colors\.error,[\s\S]*?Icons\.Rounded\.Delete else Icons\.Outlined\.Delete/);
  }
  assert.equal((et.match(/heightIn\(min = SleepyTheme\.Buttons\.regularHeight\)/g) ?? []).length, 2);
  assert.match(themeKt, /val regularHeight = 48\.dp/);
  const bridge = kt(`${KT_UI}/component/liquidglass/GlasmioChromeBridge.kt`);
  const isolated = between(bridge, 'internal fun GlasmioIsolatedIconButton(', 'internal fun GlasmioProminentActionButton(');
  assert.match(isolated, /iconSize: Dp = 20\.dp/);
  const prominent = between(bridge, 'internal fun GlasmioProminentActionButton(', 'internal fun SleepyGlassActionButton(');
  assert.match(prominent, /GlasmioButtonSize\.Large -> GlasmioButtonDefaults\.LargeHeight/);
  assert.match(prominent, /defaultGlassColors\(isDark, tintColor\)/);
  assert.match(prominent, /fontSize = 14\.sp, lineHeight = 20\.sp/);
  // 共享 IsolatedIconButton 组件几何 = 44 盒 / 20 图标 (字节码实证口径)
  assert.match(settingsCards, /const GLASMIO_ISOLATED_ICON_BOX: number = 44;/);
  assert.match(settingsCards, /const GLASMIO_ISOLATED_ICON_SIZE: number = 20;/);
});

// ═══════════ P: 页面 glass 分支存在性 ═══════════

test('P1 五页 dockTheme 接入 + GlassDialogShell helper import', () => {
  for (const [src, label] of [[addCourse, 'AddCourse'], [theme, 'CT'], [widgetEdit, 'WE'], [editTable, 'ET'], [periodEdit, 'PE']]) {
    assert.match(src, /@StorageProp\(STORAGE_KEY_DOCK_THEME\)/, label + ' dockTheme');
    assert.match(src, /from '\.\.\/components\/GlassDialogShell';/, label + ' helper import');
    assert.match(src, /dialogActionsInConfirmSlot/, label + ' confirm 槽 helper');
    assert.match(src, /dialogShellScrim/, label + ' scrim helper');
  }
  // PE 原无 dockTheme, 初值必须 DOCK_THEME_CLASSIC
  assert.match(periodEdit, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
  assert.match(periodEdit, /import \{ DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME \} from '\.\.\/components\/DockThemeSelector';/);
});

test('P2 AddCourse 4 个 DialogActionButtons 弹窗 glass confirm 槽 + classic 84%/24 保留', () => {
  for (const name of ['ColorPickerDialog', 'DeleteConfirmDialog', 'SaveErrorDialog', 'GroupColorConfirmDialog']) {
    assertConfirmSlotDialog(addCourse, name, '84%', (c, label) => {
      assert.match(c, /\.padding\(24\)/, label + ' classic padding24');
      assert.match(c, /\.borderRadius\(SleepyShapes\.extraLarge\)/, label + ' classic 28');
    });
  }
  const del = builder(addCourse, 'DeleteConfirmDialog');
  assert.match(glassSlice(del), /destructive: true/);
  assert.match(glassSlice(del), /fontSize\(dialogBodyFontSize\(true\)\)/);
  const grp = builder(addCourse, 'GroupColorConfirmDialog');
  // caller 显式 bodySmall 保留 (kt:605-629 色样行/msg 显式 style)
  assert.match(glassSlice(grp), /SleepyTypography\.bodySmall\.fontSize/);
});

test('P3 AddCourse 3 个裸键弹层 glass = EdgeGlassAction 槽 (单键/双键 equalCells inset16 gap8) + 行12', () => {
  const cand = builder(addCourse, 'EdgeCandidatePickerDialog');
  assert.ok(cand.length > 0);
  assertGlassShell(cand, 'EdgeCandidatePicker');
  const cg = glassSlice(cand);
  const singleKeys = cg.match(/EdgeGlassAction\(\{/g) ?? [];
  assert.equal(singleKeys.length, 1, '候选弹层单键');
  assert.match(cg, /\.padding\(16\)/, '单键组 inset16');
  assert.match(cg, /\.borderRadius\(12\)/, 'glass 行 FlClashGlassShape(12) kt:1994');
  assert.match(cg, /constraintSize\(\{ maxHeight: 360 \}\)/);
  assert.doesNotMatch(cg, /Button\(\$r\('app\.string\.cancel'\)\)/);
  for (const name of ['NewEdgeSlotDialog', 'SlotEditDialog']) {
    const dlg = builder(addCourse, name);
    assert.ok(dlg.length > 0, name);
    assertGlassShell(dlg, name);
    const g = glassSlice(dlg);
    const keys = g.match(/EdgeGlassAction\(\{/g) ?? [];
    assert.equal(keys.length, 2, name + ' 双键');
    assert.match(g, /Row\(\{ space: 8 \}\)/, name + ' gap8');
    assert.match(g, /\.layoutWeight\(1\)/, name + ' equalCells');
    assert.match(g, /\.padding\(16\)/, name + ' inset16');
    assert.match(g, /TimePickerField\(\{/, name + ' 字段保留');
    assert.match(g, /btnEnabled: parseHm\(/, name + ' confirm enabled=parseHm 双非null');
    const c = classicSlice(dlg);
    assert.match(c, /\.width\('84%'\)/, name + ' classic 84%');
    assert.match(c, /constraintSize\(\{ minHeight: 40 \}\)/, name + ' classic min40');
  }
  // EdgeGlassAction 形态 = NativeGlassAlertActionButton (GlassOverlayContent.kt:331-377)
  const key = addCourse.match(/struct EdgeGlassAction \{[\s\S]*?\n\}/)?.[0] ?? '';
  assert.ok(key.length > 0);
  assert.match(key, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(key, /\.borderRadius\(24\)/);
  assert.match(key, /withAlpha\(this\.actionColor, 0\.12\)/);
  assert.match(key, /\.fontSize\(17\)/);
  assert.match(key, /\.lineHeight\(21\)/);
});

test('P4 CustomThemeEditor 2 弹窗 glass confirm 槽 + classic 保留 (picker 84%/24, delete 84%/28)', () => {
  assertConfirmSlotDialog(theme, 'ColorPickerDialog', '84%', (c, label) => {
    assert.match(c, /\.padding\(24\)/, label);
    assert.match(c, /\.borderRadius\(SleepyShapes\.extraLarge\)/, label);
  });
  assertConfirmSlotDialog(theme, 'DeleteConfirmDialog', '84%', (c, label) => {
    assert.match(c, /\.borderRadius\(28\)/, label);
    assert.match(c, /Column\(\)\.height\(12\)/, label + ' classic Spacer12 保留');
    assert.match(c, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 24 \}\)/, label + ' classic actions padding 保留');
  });
  const del = builder(theme, 'DeleteConfirmDialog');
  assert.match(glassSlice(del), /destructive: true/);
});

test('P5 WidgetEdit 2 弹窗 glass confirm 槽; Confirm 遮罩走壳令牌, classic 280-560 保留, picker classic 84%/24 保留', () => {
  const confirm = assertConfirmSlotDialog(widgetEdit, 'ConfirmDialog', null, (c, label) => {
    assert.match(c, /\.padding\(24\)/, label);
    assert.match(c, /\.borderRadius\(28\)/, label);
    assert.match(c, /constraintSize\(\{ minWidth: 280, maxWidth: 560 \}\)/, label + ' classic 宽约束');
    assert.match(c, /\.margin\(\{ top: 4 \}\)/, label + ' classic actions margin 保留');
  });
  assert.match(confirm, /\.backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.doesNotMatch(confirm, /#66000000/);
  assertConfirmSlotDialog(widgetEdit, 'AppearanceColorPickerDialog', '84%', (c, label) => {
    assert.match(c, /\.padding\(24\)/, label);
    assert.match(c, /\.borderRadius\(SleepyShapes\.extraLarge\)/, label);
  });
});

test('P6 EditTable 2 弹窗 glass confirm 槽 + classic 84%/28/High/shadow16 保留', () => {
  for (const name of ['RebindConfirmDialog', 'DeleteConfirmDialog']) {
    const dlg = assertConfirmSlotDialog(editTable, name, '84%', (c, label) => {
      assert.match(c, /\.borderRadius\(28\)/, label);
      assert.match(c, /\.shadow\(\{ radius: 16, color: '#20000000' \}\)/, label + ' classic shadow 保留');
      assert.match(c, /\.padding\(\{ left: 24, right: 24, top: 12, bottom: 24 \}\)/, label + ' classic actions padding 保留');
    });
    assert.match(glassSlice(dlg), /fontSize\(dialogBodyFontSize\(true\)\)/, name);
  }
  const del = builder(editTable, 'DeleteConfirmDialog');
  assert.match(glassSlice(del), /destructive: true/);
  assert.match(glassSlice(del), /edit_table_delete_msg_count/);
  assert.match(glassSlice(del), /edit_table_delete_msg'/);
  const rebind = builder(editTable, 'RebindConfirmDialog');
  assert.match(glassSlice(rebind), /period_table_bind_preview_title/);
  assert.match(glassSlice(rebind), /period_table_bind_preview_body/);
});

test('P7 PeriodEdit 2 弹窗 glass confirm 槽 + classic 84%/extraLarge/High/shadow16/descriptionGap 间隔 + 8行截断插值', () => {
  for (const name of ['SavePreviewDialog', 'DeleteConfirmDialog']) {
    const dlg = assertConfirmSlotDialog(periodEdit, name, '84%', (c, label) => {
      assert.match(c, /\.borderRadius\(SleepyShapes\.extraLarge\)/, label);
      assert.match(c, /\.shadow\(\{ radius: 16, color: '#20000000' \}\)/, label);
      assert.match(c, /Row\(\)\.height\(SettingsLayout\.descriptionGap\)/, label + ' classic 间隔');
      assert.match(c, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 24 \}\)/, label + ' classic actions padding 保留');
    });
    assert.match(glassSlice(dlg), /fontSize\(dialogBodyFontSize\(true\)\)/, name);
  }
  const preview = builder(periodEdit, 'SavePreviewDialog');
  const pg = glassSlice(preview);
  assert.match(pg, /slice\(0, 8\)/);
  assert.match(pg, /change\.oldTime\.length > 0 \? change\.oldTime : '\?'/);
  assert.match(pg, /change\.newTime\.length > 0 \? change\.newTime : '\?'/);
  // caller 显式 bodySmall 保留 (kt:414-421)
  assert.match(pg, /\.fontSize\(12\)/);
  assert.match(pg, /period_table_preview_more/);
  const del = builder(periodEdit, 'DeleteConfirmDialog');
  assert.match(glassSlice(del), /destructive: true/);
  assert.match(glassSlice(del), /if \(this\.boundCount\(\) > 0\)/);
  assert.match(glassSlice(del), /period_table_delete_bound_hint/);
});

// ═══════════ P2 补充任务: 圆角/按钮档 ═══════════

// Glasmio Large 档断言 (GlassButtons.kt 字节码: LargeHeight=50/hPad20/spacedBy4/Capsule/W510; 标签 14/20 见 GlasmioChromeBridge)
function assertGlasmioLarge(block, label, tint, contentExpr) {
  assert.match(block, /\.type\(ButtonType\.Capsule\)/, label + ' Capsule');
  assert.match(block, /\.constraintSize\(\{ minHeight: 50 \}\)/, label + ' Large=50');
  assert.match(block, /\.padding\(\{ left: 20, right: 20 \}\)/, label + ' hPad20');
  assert.match(block, /Row\(\{ space: 4 \}\)/, label + ' spacedBy4');
  assert.match(block, /\.fontSize\(14\)/, label + ' 14sp');
  assert.match(block, /\.lineHeight\(20\)/, label + ' 20lh');
  assert.match(block, /\.fontWeight\(510\)/, label + ' W510');
  assert.match(block, new RegExp('app\\.media\\.ic_' + (tint === 'check' ? 'check' : 'delete') + '_rounded'), label + ' Rounded 图标');
  assert.match(block, /\.width\(20\)\.height\(20\)/, label + ' Icon20');
  assert.match(block, contentExpr, label + ' prominent 容器');
}

test('P8 EditTable PendingPolicyBanner glass 26 / classic 16 (PendingPolicyBanner.kt:58)', () => {
  const banner = builder(editTable, 'PendingPolicyBannerView');
  assert.ok(banner.length > 0);
  assert.match(banner, /\.borderRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 26 : 16\)/);
  assert.match(banner, /backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
});

test('P9 EditTable 保存/删除 glass Glasmio Large 档 + 删除 error tint 继承; classic min48 h24v8 r16', () => {
  const saveBlock = editTable.match(/\/\/ ── 保存按钮[\s\S]*?\/\/ ── 删除按钮/)?.[0] ?? '';
  assert.ok(saveBlock.length > 0);
  const split = saveBlock.indexOf('} else {');
  assert.ok(split > 0);
  const saveGlass = saveBlock.slice(0, split);
  const saveClassic = saveBlock.slice(split);
  assert.match(saveGlass, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assertGlasmioLarge(saveGlass, 'ET save', 'check', /glasmioProminentContainer\(colors\(this\.isDark\)\.primary, this\.isDark\)/);
  assert.match(saveGlass, /glasmioProminentContent\(colors\(this\.isDark\)\.primary\)/);
  assert.match(saveClassic, /\.constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(saveClassic, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.match(saveClassic, /\.borderRadius\(16\)/);
  assert.match(saveClassic, /backgroundColor\(colors\(this\.isDark\)\.primary\)/);
  assert.match(saveClassic, /\.width\(18\)\.height\(18\)/);
  const delBlock = editTable.match(/if \(!this\.isNew && !this\.pendingNewTable\) \{[\s\S]*?Row\(\)\.height\(16\);/)?.[0] ?? '';
  assert.ok(delBlock.length > 0);
  const dSplit = delBlock.indexOf('} else {');
  assert.ok(dSplit > 0);
  const delGlass = delBlock.slice(0, dSplit);
  const delClassic = delBlock.slice(dSplit);
  assertGlasmioLarge(delGlass, 'ET delete', 'delete', /glasmioProminentContainer\(colors\(this\.isDark\)\.error, this\.isDark\)/);
  assert.match(delGlass, /glasmioProminentContent\(colors\(this\.isDark\)\.error\)/);
  assert.doesNotMatch(delGlass, /\.fontColor\(colors\(this\.isDark\)\.onErrorContainer\)/);
  assert.match(delClassic, /backgroundColor\(colors\(this\.isDark\)\.errorContainer\)/);
  assert.match(delClassic, /\.constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(delClassic, /\.borderRadius\(16\)/);
  // prominent 配色 helper 口径 (GlassTokensKt/NavigationMaterialRendererKt 字节码)
  assert.match(editTable, /function glasmioProminentContainer\(tintHex: string, isDark: boolean\): string \{\s*return withAlpha\(tintHex, isDark \? 0\.76 : 0\.84\);/);
  assert.match(editTable, /0\.2126 \* r \+ 0\.7152 \* g \+ 0\.0722 \* b/);
  assert.match(editTable, /lum \* 255 <= 195 \? '#FFFFFF' : '#000000'/);
});

test('P10 PeriodEdit TopBar glass = GlasmioIsolatedIconButton ×2 onBackground; classic Image48 padding12 原样', () => {
  const bar = builder(periodEdit, 'TopBarActions');
  assert.ok(bar.length > 0);
  const split = bar.indexOf('} else {');
  assert.ok(split > 0);
  const glass = bar.slice(0, split);
  const classic = bar.slice(split);
  assert.match(glass, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  const buttons = glass.match(/GlasmioIsolatedIconButton\(\{/g) ?? [];
  assert.equal(buttons.length, 2, 'share + copy 双键');
  assert.match(glass, /icon: \$r\('app\.media\.ic_share'\)/);
  assert.match(glass, /icon: \$r\('app\.media\.ic_content_copy'\)/);
  assert.match(glass, /contentDesc: \$r\('app\.string\.period_table_share_sheet_title'\)/);
  assert.match(glass, /contentDesc: \$r\('app\.string\.period_table_copy'\)/);
  const tints = glass.match(/tint: colors\(this\.isDark\)\.onBackground/g) ?? [];
  assert.equal(tints.length, 2, '两键 tint=onBackground (kt:185/192)');
  assert.match(classic, /\.width\(48\)\.height\(48\)/);
  assert.match(classic, /\.padding\(12\)/);
  assert.match(classic, /accessibilityText\(\$r\('app\.string\.period_table_share_sheet_title'\)\)/);
  assert.match(classic, /accessibilityText\(\$r\('app\.string\.period_table_copy'\)\)/);
});

test('P11 PeriodEdit 名称卡/节次卡 glass 26 / classic extraLarge (kt:219/241)', () => {
  const hits = periodEdit.match(/\.borderRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 26 : SleepyShapes\.extraLarge\)/g) ?? [];
  assert.equal(hits.length, 2, '名称卡 + 节次卡');
});

test('P12 PeriodEdit 保存/删除 glass Glasmio Large 档 + saving 禁用 0.12/0.38 + 删除 error tint; classic 原样', () => {
  const saveBlock = periodEdit.match(/\/\/ ── 保存按钮[\s\S]*?\/\/ ── 删除按钮/)?.[0] ?? '';
  assert.ok(saveBlock.length > 0);
  const split = saveBlock.indexOf('} else {');
  assert.ok(split > 0);
  const saveGlass = saveBlock.slice(0, split);
  const saveClassic = saveBlock.slice(split);
  assertGlasmioLarge(saveGlass, 'PE save', 'check', /glasmioProminentContainer\(colors\(this\.isDark\)\.primary, this\.isDark\)/);
  assert.match(saveGlass, /\.enabled\(!this\.saving\)/);
  assert.match(saveGlass, /withAlpha\(colors\(this\.isDark\)\.onSurface, 0\.12\)/);
  assert.match(saveGlass, /withAlpha\(colors\(this\.isDark\)\.onSurface, 0\.38\)/);
  assert.match(saveClassic, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(saveClassic, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.match(saveClassic, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(saveClassic, /\.width\(24\)\.height\(24\)/);
  const delBlock = periodEdit.match(/\/\/ ── 删除按钮[\s\S]*?\}\.width\('100%'\)\.padding\(\{ left: 16, right: 16, top: 16, bottom: 28 \}\);/)?.[0] ?? '';
  assert.ok(delBlock.length > 0);
  assert.match(delBlock, /if \(!this\.unsavedNew && !this\.isNew\) \{/);
  const dSplit = delBlock.indexOf('} else {');
  assert.ok(dSplit > 0);
  const delGlass = delBlock.slice(0, dSplit);
  const delClassic = delBlock.slice(dSplit);
  assertGlasmioLarge(delGlass, 'PE delete', 'delete', /glasmioProminentContainer\(colors\(this\.isDark\)\.error, this\.isDark\)/);
  assert.match(delGlass, /glasmioProminentContent\(colors\(this\.isDark\)\.error\)/);
  assert.match(delClassic, /backgroundColor\(colors\(this\.isDark\)\.errorContainer\)/);
  assert.match(delClassic, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(periodEdit, /function glasmioProminentContainer\(tintHex: string, isDark: boolean\): string \{\s*return withAlpha\(tintHex, isDark \? 0\.76 : 0\.84\);/);
  assert.match(periodEdit, /lum \* 255 <= 195 \? '#FFFFFF' : '#000000'/);
});

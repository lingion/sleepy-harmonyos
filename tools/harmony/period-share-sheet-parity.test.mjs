// PeriodTableShareSheet ↔ Android PeriodTableShareSheet.kt 契约 (2026-12-13)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   kt:57-65 标题 titleMedium.copy(SemiBold)=16/24/600, padding h16 v12;
//   kt:66-97 两个 ExportItem (Star/Code) + HorizontalDivider 0.5 hairline0.3 h16;
//   ExportScreen.kt ExportItem = Box28 small primaryContainer + Icon18
//     + controlGap12 + Column spacedBy(descriptionGap4) + itemStyle + bodySmall;
//   M3 ModalBottomSheet (rc01 字节码): scrim0.32 / surfaceContainerLow / 顶角28 /
//     DragHandle 32×4 extraLarge28 onSurfaceVariant@0.4 v22。
// 红绿: PERIOD_SHARE_PARITY_ROOT 指向 git show HEAD 导出树时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.PERIOD_SHARE_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const sheet = read('entry/src/main/ets/components/PeriodTableShareSheet.ets');

test('PS1 壳三件套: scrim0.32 / surfaceContainerLow / 顶角28', () => {
  assert.match(sheet, /backgroundColor\(sheetScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(sheet, /backgroundColor\(sheetBackground\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(sheet, /topLeft: sheetTopRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.doesNotMatch(sheet, /backgroundColor\('#40000000'\)/);
  assert.doesNotMatch(sheet, /topLeft: 24, topRight: 24/);
});

test('PS2 DragHandle 32×4 r28 onSurfaceVariant@0.4 上下22', () => {
  assert.match(sheet, /\.width\(32\)\.height\(4\)/);
  assert.match(sheet, /\.borderRadius\(28\)/);
  assert.match(sheet, /withAlpha\(colors\(this\.isDark\)\.onSurfaceVariant, 0\.4\)/);
  assert.match(sheet, /\.padding\(\{ top: 22, bottom: 22 \}\)/);
});

test('PS3 层序: 遮罩先渲染, 内容接住点击 — 关闭层不得盖住条目, 空白不穿透', () => {
  const build = sheet.slice(sheet.indexOf('build() {'));
  const scrimIdx = build.indexOf(".onClick(() => { this.hide(); });");
  const blockIdx = build.indexOf('.onClick((): void => {})');
  assert.ok(scrimIdx > 0, '遮罩点击层必须存在');
  assert.ok(blockIdx > scrimIdx, '内容点击层必须在遮罩之后渲染');
});

// AGC 审核 1.1.0 问题5(1)「新增作息表: 界面无法操作」: Sheet 根 Stack 的全屏宽高与 #52000000 遮罩
// 不随 visible 变化, 宿主页常挂即压暗并按 HitTestMode.Default 拦截整页触摸, 必须条件挂载。
test('PS9 宿主条件挂载: PeriodTableEditPage 只在 showShareSheet 为真时挂 Sheet', () => {
  const host = read('entry/src/main/ets/pages/PeriodTableEditPage.ets');
  const mounts = host.match(/PeriodTableShareSheet\(\{/g) ?? [];
  assert.equal(mounts.length, 1, '宿主里应只有一个挂载点');
  assert.match(host, /if \(this\.showShareSheet\) \{\s*PeriodTableShareSheet\(\{/);
});

test('PS4 标题 titleLarge 22/28 常规 padding h16v12 (kt:60-65)', () => {
  assert.match(sheet, /fontSize\(SleepyTypography\.titleLarge\.fontSize\)/);
  assert.match(sheet, /lineHeight\(SleepyTypography\.titleLarge\.lineHeight\)/);
  assert.match(sheet, /period_table_share_sheet_title[\s\S]{0,260}?\.fontWeight\(FontWeight\.Normal\)/);
  assert.doesNotMatch(sheet, /\.fontSize\(14\)\.fontWeight\(600\)/, '旧 14sp 标题禁止回潮');
});

test('PS5 ExportItem 双分支: Material 18/28 small; Glasmio 裸 23 accent=primary (kt:590-601/610-621)', () => {
  const start = sheet.indexOf('  ExportItem(icon: Resource');
  assert.ok(start > 0);
  const item = sheet.slice(start);
  const elseIdx = item.indexOf('} else {');
  assert.ok(elseIdx > 0, 'ExportItem 必须有 dockTheme 双分支');
  const glass = item.slice(0, elseIdx);
  const material = item.slice(elseIdx);
  assert.match(glass, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  assert.match(glass, /SettingsPreferenceEntry\(\{/);
  assert.match(glass, /leading: \(\): void => \{ this\.ExportGlassLeading\(icon\); \}/);
  assert.match(sheet, /@Builder\s+ExportGlassLeading\(icon: Resource\)/);
  assert.match(sheet, /\.width\(23\)\.height\(23\)\.fillColor\(colors\(this\.isDark\)\.primary\)/);
  assert.doesNotMatch(glass, /\.width\(44\)\.height\(44\)/);
  assert.match(material, /\.width\(18\)\.height\(18\)\.fillColor\(colors\(this\.isDark\)\.onPrimaryContainer\)/);
  assert.match(material, /\.width\(28\)\.height\(28\)\.borderRadius\(SleepyShapes\.small\)/);
  assert.doesNotMatch(material, /\.width\(23\)\.height\(23\)/);
});

test('PS6 ExportItem 文字 = itemStyle token + bodySmall token + space4 (kt:623-627)', () => {
  assert.match(sheet, /fontSize\(SettingsLayout\.itemStyle\.fontSize\)/);
  assert.match(sheet, /fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
  assert.match(sheet, /fontSize\(SleepyTypography\.bodySmall\.fontSize\)/);
  assert.match(sheet, /Column\(\{ space: SettingsLayout\.descriptionGap \}\)/);
  assert.doesNotMatch(sheet, /\.margin\(\{ top: 2 \}\)/);
});

test('PS7 行 padding cardInset v12 + controlGap + 底部24 + Divider 0.5 hairline0.3 h16', () => {
  assert.match(sheet, /\.padding\(\{ left: SettingsLayout\.cardInset, right: SettingsLayout\.cardInset, top: 12, bottom: 12 \}\)/);
  assert.match(sheet, /\.margin\(\{ left: SettingsLayout\.controlGap \}\)/);
  assert.match(sheet, /\.padding\(\{ bottom: 24 \}\)/);
  assert.match(sheet, /\.height\(0\.5\)/);
  assert.match(sheet, /\.opacity\(0\.3\)/);
});

test('PS8 两个条目顺序: 原生(Star) → JSON(Code), 标题/副标题键与 kt 一致', () => {
  const nativeIdx = sheet.indexOf('period_table_share_native_title');
  const jsonIdx = sheet.indexOf('period_table_share_json_title');
  assert.ok(nativeIdx > 0 && jsonIdx > nativeIdx);
  assert.match(sheet, /period_table_share_native_sub/);
  assert.match(sheet, /period_table_share_json_sub/);
  assert.match(sheet, /ic_star'/);
  assert.match(sheet, /ic_code'/);
});

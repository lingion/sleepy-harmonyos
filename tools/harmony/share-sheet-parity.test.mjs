// ShareScheduleSheet / ScheduleData.nodeString / EdgePeek ↔ Android 契约 (2026-12-12)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   ShareScheduleSheet.kt — ModalBottomSheet 默认壳 (M3 rc01 字节码: scrim 0.32,
//     surfaceContainerLow, 顶部 28, DragHandle 32×4 extraLarge28 onSurfaceVariant@0.4 v22);
//     标题 titleMedium.copy(SemiBold)=16/600 padding h16v12;
//   ExportScreen.kt ExportItem — Row h cardInset v12 + Box28 small primaryContainer
//     + Icon18 onPrimaryContainer + controlGap12 + Column spacedBy(descriptionGap4)
//     + itemStyle + bodySmall12;
//   CourseEntity.kt:152-171 — nodeString 默认 course_node_format("$start-$end" 单参 %1$s),
//     shortNodeString 默认 course_period_range(两数字参 %1$d/%2$d);
//   EdgePeek.kt:119 — labelMedium.copy(fontWeight=SemiBold, fontSize=11*scale)。
// 红绿: SHARE_PARITY_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-sheets) 时红,
// 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.SHARE_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const sheet = read('entry/src/main/ets/components/ShareScheduleSheet.ets');
const data = read('entry/src/main/ets/model/ScheduleData.ets');
const peek = read('entry/src/main/ets/components/EdgePeek.ets');

/** 提取函数体 (从签名行到下一个同级缩进闭括号)。 */
function fnBody(src, signature) {
  const start = src.indexOf(signature);
  assert.ok(start >= 0, `signature not found: ${signature}`);
  const rest = src.slice(start);
  const end = rest.indexOf('\n  }');
  return rest.slice(0, end >= 0 ? end + 4 : rest.length);
}

test('SS1 壳三件套: scrim #52000000 + surfaceContainerLow + 顶部 28 (M3 ModalBottomSheet)', () => {
  assert.match(sheet, /backgroundColor\(sheetScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.doesNotMatch(sheet, /#40000000/);
  assert.match(sheet, /backgroundColor\(sheetBackground\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(sheet, /topLeft: sheetTopRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.doesNotMatch(sheet, /topLeft: 24, topRight: 24/);
});

test('SS2 DragHandle 32×4 r28 onSurfaceVariant@0.4 上下 22 (BottomSheetDefaults)', () => {
  assert.match(sheet, /import \{ withAlpha \} from '\.\.\/utils\/HolidayGrey'/);
  assert.match(sheet, /\.width\(32\)\.height\(4\)/);
  assert.match(sheet, /\.borderRadius\(28\)/);
  assert.match(sheet, /withAlpha\(colors\(this\.isDark\)\.onSurfaceVariant, 0\.4\)/);
  assert.match(sheet, /\.padding\(\{ top: 22, bottom: 22 \}\)/);
});

test('SS3 点击层序: 遮罩先渲染, 内容后渲染并接住点击 (条目可点, 空白不穿透到遮罩)', () => {
  const build = fnBody(sheet, '  build() {');
  const scrimIdx = build.indexOf('.onClick(() => { this.hide(); });');
  const contentIdx = build.indexOf('.onClick((): void => {})');
  assert.ok(scrimIdx >= 0, 'scrim onClick missing');
  assert.ok(contentIdx >= 0, 'content onClick missing');
  assert.ok(scrimIdx < contentIdx, '遮罩必须先于内容渲染, 否则盖住条目');
  assert.match(sheet, /Stack\(\{ alignContent: Alignment\.Bottom \}\)/);
});

test('SS4 标题 = titleLarge 22 常规; padding h16v12', () => {
  assert.match(sheet, /share_sheet_title[\s\S]{0,80}?\.fontSize\(SleepyTypography\.titleLarge\.fontSize\)\s*\.lineHeight\(SleepyTypography\.titleLarge\.lineHeight\)\s*\.fontWeight\(FontWeight\.Normal\)/);
  assert.doesNotMatch(sheet, /\.fontSize\(16\)\.fontWeight\(/);
  assert.match(sheet, /padding\(\{ left: 16, right: 16, top: 12, bottom: 12 \}\)/);
});

test('SS5 ExportItem 双分支: Material 18/28 small primaryContainer; Glasmio 裸 23 accent=primary (kt:590-601/610-621)', () => {
  const item = fnBody(sheet, '  ExportItem(icon: Resource');
  const elseIdx = item.indexOf('} else {');
  assert.ok(elseIdx > 0, 'ExportItem 必须有 dockTheme 双分支');
  const glass = item.slice(0, elseIdx);
  const material = item.slice(elseIdx);
  // Glasmio: SettingsPreferenceEntry + 裸 Icon 23 tint primary, 无 44 底板
  assert.match(glass, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  assert.match(glass, /SettingsPreferenceEntry\(\{/);
  assert.match(glass, /leading: \(\): void => \{ this\.ExportGlassLeading\(icon\); \}/);
  assert.match(sheet, /@Builder\s+ExportGlassLeading\(icon: Resource\)/);
  assert.match(sheet, /\.width\(23\)\.height\(23\)\.fillColor\(colors\(this\.isDark\)\.primary\)/);
  assert.doesNotMatch(glass, /\.width\(44\)\.height\(44\)/);
  // Material: 18/28/small primaryContainer
  assert.match(material, /\.width\(18\)\.height\(18\)\.fillColor\(colors\(this\.isDark\)\.onPrimaryContainer\)/);
  assert.doesNotMatch(material, /\.width\(23\)\.height\(23\)/);
  assert.match(material, /\.width\(28\)\.height\(28\)\.borderRadius\(SleepyShapes\.small\)/);
  assert.match(material, /backgroundColor\(colors\(this\.isDark\)\.primaryContainer\)/);
});

test('SS6 ExportItem 标题 itemStyle token + 副标题 bodySmall token + spacedBy4 (kt:622-627)', () => {
  const item = fnBody(sheet, '  ExportItem(icon: Resource');
  assert.match(sheet, /import \{ SettingsLayout, SettingsPreferenceEntry \} from '\.\/SettingsLayout'/);
  assert.match(item, /SettingsLayout\.itemStyle\.fontSize/);
  assert.match(item, /SettingsLayout\.itemStyle\.fontWeight/);
  assert.match(item, /SleepyTypography\.bodySmall\.fontSize/);
  assert.match(item, /Column\(\{ space: 4 \}\)/);
  assert.doesNotMatch(item, /\.fontSize\(15\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.doesNotMatch(item, /margin\(\{ top: 2 \}\)/);
});

test('SS7 ExportItem 行 padding cardInset v12 + controlGap + Divider hairline 保留', () => {
  const item = fnBody(sheet, '  ExportItem(icon: Resource');
  assert.match(item, /padding\(\{ left: SettingsLayout\.cardInset, right: SettingsLayout\.cardInset, top: 12, bottom: 12 \}\)/);
  assert.match(item, /margin\(\{ left: SettingsLayout\.controlGap \}\)/);
  assert.match(sheet, /\.height\(0\.5\)/);
  assert.match(sheet, /\.opacity\(0\.3\)/);
});

test('SD1 nodeString 默认 = course_node_format + %1$s 单参 "start-end" (kt:152-160)', () => {
  const fn = fnBody(data, '  nodeString(nodeRangeFmt: string');
  assert.match(fn, /resText\('course_node_format'\)/);
  assert.match(fn, /\.replace\('%1\$s', `\$\{this\.startNode\}-\$\{this\.endNode\}`\)/);
  assert.doesNotMatch(fn, /course_node_range/);
});

test('SD2 shortNodeString 默认 = course_period_range + %1$d/%2$d 双数字参 (kt:163-171)', () => {
  const fn = fnBody(data, '  shortNodeString(nodeRangeFmt: string');
  assert.match(fn, /resText\('course_period_range'\)/);
  assert.match(fn, /\.replace\('%1\$d', String\(this\.startNode\)\)/);
  assert.match(fn, /\.replace\('%2\$d', String\(this\.endNode\)\)/);
  assert.doesNotMatch(fn, /short_node_range/);
});

test('SD3 显式传参路径保留 %d-%d 双替换; ownTime 分支保留', () => {
  for (const sig of ['  nodeString(nodeRangeFmt: string', '  shortNodeString(nodeRangeFmt: string']) {
    const fn = fnBody(data, sig);
    assert.match(fn, /if \(nodeRangeFmt !== ''\)/);
    assert.match(fn, /nodeRangeFmt\.replace\('%d', String\(this\.startNode\)\)\.replace\('%d', String\(this\.endNode\)\)/);
    assert.match(fn, /this\.ownTime && this\.startTime\.trim\(\) !== '' && this\.endTime\.trim\(\) !== ''/);
    assert.match(fn, /timeRangeFmt\.replace\('%s', this\.startTime\)\.replace\('%s', this\.endTime\)/);
  }
});

test('EP1 EdgePeek 周标签 SemiBold(600), 非 Medium (kt:119)', () => {
  assert.match(peek, /\.fontSize\(11 \* this\.peekScale\)\s*\n\s*(\/\/[^\n]*\n\s*)?\.fontWeight\(600\)/);
  assert.doesNotMatch(peek, /\.fontWeight\(FontWeight\.Medium\)/);
});

test('EP2 EdgePeek 头注释更新为已接线事实 (FloatDragLayer 消费点), 无死代码闸旧话', () => {
  assert.doesNotMatch(peek, /死代码闸/);
  assert.match(peek, /FloatDragLayer\.ets:35-37/);
  assert.match(peek, /:813-831/);
});

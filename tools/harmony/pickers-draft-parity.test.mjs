// DateTimePickers / ImportDraftSheet / CourseSelectionSheet / QuickAddCapsule
// ↔ Android 契约 (2026-12-13)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   ui/component/DateTimePickers.kt:434-614 — DatePickerField (kt:452-480:
//     TextField label/singleLine/weight1/fieldShape/isError/fieldColors +
//     IconButton start4 / Icon 24 primary / contentDescription=select_date);
//     TimePickerField (kt:542-579: compact heightIn(min56)/Highest/h(2|4)v8/
//     spacedBy2/labelSmall11/bodyMedium14 降 bodySmall12; 非 compact
//     TextField(enabled=false) + Box clickable, kt:583-612 TimePickerDialog)。
//   ui/component/QuickAddCourse.kt:65-111 — kt:88 controlFill(primaryContainer)
//     (GlassControlModifier.kt:294-295 玻璃宿主→透明), kt:89 Material 才有
//     border(1, primary, medium12), kt:92 Text("+", headlineSmall, onPrimaryContainer),
//     kt:41/:98/:107 handle 14 / 16×3 r50 primary。
//   ui/screen/imports/CourseSelectionSheet.kt — kt:112-171 TopAppBar 64/h4,
//     title titleLarge + labelSmall 计数 (kt:129-141), kt:148-165 GlassTextButton
//     (GlassButtons.kt:325-336 → Material TextButton), kt:174-182 LazyColumn
//     16/16/+8/+24 spacedBy12, kt:187-221 Row clip(large16|FlClashGlassShape26)
//     start4/end16/v12 + Checkbox 无 margin + titleMedium SemiBold + labelSmall,
//     kt:229-244 MetaLine icon14 + bodySmall + start6。
//   ui/screen/imports/ExitDraftState.kt — Android 无草稿列表弹层 (平台专有),
//     壳按 M3 ModalBottomSheet 三件套统一 (M3 rc01 字节码, 同 ShareScheduleSheet)。
// M3 rc01 字节码 (javap, /tmp/parity/m3rc):
//   CheckboxKt: CheckboxSize=20 / RadiusSize=2 / CheckboxDefaultPadding=2 /
//     minimumInteractiveComponentSize=48; CheckboxDefaults.uncheckedBorderColor=onSurfaceVariant。
//   ButtonDefaults: MinWidth=58 / MinHeight=40 (precision=36 分支不走) /
//     contentPaddingFor(40)=SmallContentPadding h12v8; ButtonKt defaultMinSize(58,40)。
//   AppBarKt: getTopAppBarHorizontalPadding=4 / SingleRowTopAppBar title 列
//     padding(horizontal=4) / expandedHeight=64。
// 红绿: PICKERS_PARITY_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-sheets2)
// 时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.PICKERS_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const dp = read('entry/src/main/ets/components/DateTimePickers.ets');
const id = read('entry/src/main/ets/components/ImportDraftSheet.ets');
const cs = read('entry/src/main/ets/components/CourseSelectionSheet.ets');
const qa = read('entry/src/main/ets/components/QuickAddCapsule.ets');

// ─────────────────────────── DateTimePickers ───────────────────────────

test('DP1 DatePickerField 字段容器: 浮动标签在容器内, min56 + h16v8 + medium12 + Highest (kt:452-465 TextField fieldShape/fieldColors)', () => {
  // 旧版标签外挂在 TextInput 之上 (margin left16 bottom4), 容器色只落在 TextInput;
  // Android TextField 是单容器: 浮动标签 + 输入同处 Highest 填充盒内。
  assert.ok(!dp.includes(".margin({ left: 16, bottom: 4 })"),
    'floating label must live inside the field container, not outside the TextInput');
  const container = dp.indexOf('constraintSize({ minHeight: 56 })');
  assert.ok(container > 0, 'DatePickerField container needs minHeight 56');
  const block = dp.slice(container, container + 400);
  assert.match(block, /padding\(\{ left: 16, right: 16, top: 8, bottom: 8 \}\)/);
  assert.match(block, /borderRadius\(SleepyShapes\.medium\)/);
  assert.match(block, /backgroundColor\(colors\(this\.isDark\)\.surfaceContainerHighest\)/);
  // TextInput 本体透明, 不再自带容器色
  assert.match(dp, /\.backgroundColor\(Color\.Transparent\)/);
});

test('DP2 isError 语义保留: labelColor error 优先 + isDark prop 存在 (kt:441 isError / JwImportPage J1/J4 消费)', () => {
  assert.match(dp, /@Prop isError: boolean = false;/);
  assert.match(dp, /if \(this\.isError\) \{\s*return colors\(this\.isDark\)\.error;/);
  assert.match(dp, /return this\.focused \? colors\(this\.isDark\)\.primary : colors\(this\.isDark\)\.onSurfaceVariant;/);
});

test('DP3 日历按钮: 48 触达盒 + start4 + Icon 24 primary + select_date 无障碍 (kt:466-479 IconButton)', () => {
  const idx = dp.indexOf("accessibilityText($r('app.string.select_date'))");
  assert.ok(idx > 0, 'IconButton needs select_date contentDescription');
  const block = dp.slice(idx - 400, idx + 200);
  assert.match(block, /\.width\(48\)/);
  assert.match(block, /\.height\(48\)/);
  assert.match(block, /margin\(\{ left: 4 \}\)/);
  assert.match(block, /ic_calendar_month/);
  assert.match(block, /fillColor\(colors\(this\.isDark\)\.primary\)/);
});

test('DP4 日期回调 ?? 而非 ||: month=0(一月) 不得被 falsy 吞掉 (kt:487-494 selectedDateMillis 非空才写)', () => {
  assert.ok(!/result\.(year|month|day) \|\|/.test(dp), '|| swallows month=0 / day=0 boundaries');
  assert.match(dp, /const y = result\.year \?\? now\.getFullYear\(\);/);
  assert.match(dp, /const m = \(result\.month \?\? now\.getMonth\(\)\) \+ 1;/);
  assert.match(dp, /const d = result\.day \?\? now\.getDate\(\);/);
});

test('TP1 TimePickerField 非 compact: TextField(enabled=false) 浮动标签容器内 + 整块点击 (kt:542-579 Box clickable + kt:569-578)', () => {
  assert.match(dp, /@Prop compact: boolean = false;/);
  const nc = dp.indexOf('} else {');
  assert.ok(nc > 0, 'non-compact branch must exist');
  const block = dp.slice(nc);
  // 浮动标签 (聚焦或有值浮起), 不是常显上标签
  assert.match(block, /if \(this\.floated\(\)\) \{/);
  assert.match(block, /constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(block, /backgroundColor\(colors\(this\.isDark\)\.surfaceContainerHighest\)/);
  assert.match(block, /this\.focused = true;\s*this\.openPicker\(\);/);
});

test('TP2 compact 几何: h(2|4) by maxWidth<68 + v8 + spacedBy2 居中 + labelSmall11 + bodyMedium14 测量降 12 (kt:553-568)', () => {
  assert.match(dp, /return this\.fieldWidth < 68 \? 2 : 4;/);
  assert.match(dp, /Column\(\{ space: 2 \}\)/);
  assert.match(dp, /measureTextSize/);
  assert.match(dp, /return width \+ pad \* 2 > this\.fieldWidth \? 12 : 14;/);
  const compact = dp.indexOf('if (this.compact) {');
  assert.ok(compact > 0);
  const block = dp.slice(compact, dp.indexOf('} else {'));
  assert.match(block, /\.fontSize\(11\)/);
  assert.match(block, /alignItems\(HorizontalAlign\.Center\)/);
  assert.match(block, /left: this\.compactHorizontalPadding\(\)/);
});

test('TP3 时间弹窗 = MaterialTimePickerDialog, 确认 pad2 + onValueChange 转发 (kt:585-590)', () => {
  const tp = dp.slice(dp.indexOf('export struct TimePickerField'));
  assert.ok(!tp.includes('TimePickerDialog.show'), '系统 TimePickerDialog.show 必须移除');
  assert.match(tp, /new CustomDialogController\(\{/);
  // 2026-12-17 AGC 复审: builder 必须直接是 @CustomDialog 组件调用 (agc-runtime-contract C1) —
  // this.TimeBuilder() 会在构造控制器时当场执行并得到 undefined, 点时间字段毫无反应
  assert.match(tp, /builder: MaterialTimePickerDialog\(\{/);
  assert.doesNotMatch(tp, /builder: this\./);
  assert.match(tp, /MaterialTimePickerDialog\(\{/);
  assert.match(tp, /initialHour: tpFieldInitialHour\(this\.value\)/);
  assert.match(tp, /initialMinute: tpFieldInitialMinute\(this\.value\)/);
  const confirm = tp.slice(tp.indexOf('onConfirm:'));
  assert.match(confirm, /this\.value = `\$\{tpPad2\(hour\)\}:\$\{tpPad2\(minute\)\}`;/);
  assert.match(confirm, /this\.onValueChange\(this\.value\)/);
  assert.match(confirm, /this\.closeTimePicker\(\);/);
});

// ─────────────────────────── QuickAddCapsule ───────────────────────────

test('QA1 中心 Text("+") headlineSmall 24/32, 非图标 (kt:92)', () => {
  assert.ok(!qa.includes("app.media.ic_add"), 'Android uses Text("+"), not an icon asset');
  assert.match(qa, /Text\('\+'\)/);
  assert.match(qa, /\.fontSize\(24\)/);
  assert.match(qa, /\.lineHeight\(32\)/);
  assert.match(qa, /fontColor\(colors\(this\.isDark\)\.onPrimaryContainer\)/);
});

test('QA2 填充与描边: Material 原色不透明 (无 E6/无 shadow); 玻璃外观同底色、无描边 (kt:88-89 glassControl tint)', () => {
  assert.ok(!qa.includes("'E6'"), 'E6 translucent fill is invented, Android controlFill has no alpha');
  assert.ok(!qa.includes('.shadow('), 'Android capsule has no shadow');
  assert.match(qa, /\.backgroundColor\(colors\(this\.isDark\)\.primaryContainer\)/);
  assert.ok(!qa.includes('Color.Transparent'), '没有玻璃层时透明底会让胶囊看不见');
  assert.match(qa, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS\s*\? \{ width: 0 \} : \{ width: 1, color: colors\(this\.isDark\)\.primary \}/);
  assert.match(qa, /\.borderRadius\(12\)/);
});

test('QA3 拖拽把手: 高度 14 + 视觉 16×3 r50 primary + 起/止无障碍文案 (kt:41/:98/:107)', () => {
  assert.match(qa, /QUICK_ADD_HANDLE_HEIGHT: number = 14;/);
  assert.match(qa, /\.width\(16\)\s*\.height\(3\)\s*\.borderRadius\(50\)/);
  assert.match(qa, /backgroundColor\(colors\(this\.isDark\)\.primary\)/);
  assert.match(qa, /app\.string\.occurrence_quick_add_start/);
  assert.match(qa, /app\.string\.occurrence_quick_add_end/);
  assert.match(qa, /accessibilityText\(getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.occurrence_quick_add'\)\.id, this\.startNode, this\.endNode\)\)/);
});

// ─────────────────────────── CourseSelectionSheet ───────────────────────────

test('CS1 Checkbox: 48 触达盒内 24 视觉(20 mark+2 padding), 无 12/12 margin, 未选色 onSurfaceVariant (kt:195-201 + CheckboxKt 字节码)', () => {
  assert.ok(!cs.includes('.margin({ left: 12, right: 12 })'),
    'kt Checkbox has no extra margin; M3 minimumInteractive handles spacing');
  const cb = cs.indexOf('Checkbox({ name: group.id })');
  assert.ok(cb > 0);
  const block = cs.slice(cb - 300, cb + 700);
  assert.match(block, /\.width\(48\)\.height\(48\)/);
  assert.match(block, /\.width\(24\)\.height\(24\)/);
  assert.match(block, /\.padding\(2\)/);
  assert.match(block, /unselectedColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
  assert.ok(!block.includes('.outline'), 'M3 uncheckedBorderColor = onSurfaceVariant, not outline');
});

test('CS2 顶栏动作 = TextButton 档: min 58×40 + h12v8 + 48 触达盒 (kt:148-165 GlassTextButton → Material, ButtonDefaults MinWidth=58/MinHeight=40)', () => {
  assert.ok(!cs.includes('constraintSize({ minHeight: 48, minWidth: 48 })'),
    'TextButton min is 58×40, not 48×48');
  const hits = cs.match(/constraintSize\(\{ minHeight: 40, minWidth: 58 \}\)/g) ?? [];
  assert.equal(hits.length, 2, 'both toggle-all and confirm need the TextButton min');
  const pads = cs.match(/padding\(\{ left: 12, right: 12, top: 8, bottom: 8 \}\)/g) ?? [];
  assert.equal(pads.length, 2, 'SmallContentPadding h12v8');
  const touch = cs.match(/constraintSize\(\{ minHeight: 48 \}\)/g) ?? [];
  assert.equal(touch.length, 2, 'minimumInteractiveComponentSize 48 wrapper');
});

test('CS3 TopBar 排版: 64 高 / h4 / titleLarge + labelSmall 计数(无 top2 margin) / title 列 left4 (kt:112-171 + AppBarKt 字节码)', () => {
  assert.match(cs, /\.height\(64\)/);
  assert.match(cs, /\.padding\(\{ left: 4, right: 4 \}\)/);
  assert.match(cs, /fontSize\(SleepyTypography\.titleLarge\.fontSize\)/);
  const count = cs.indexOf("$r('app.string.select_courses_count'");
  assert.ok(count > 0);
  const block = cs.slice(count, count + 400);
  assert.match(block, /fontSize\(SleepyTypography\.labelSmall\.fontSize\)/);
  assert.ok(!block.includes('.margin({ top: 2 })'), 'M3 Column has no extra gap');
  assert.match(cs, /\.margin\(\{ left: 4 \}\)/);
  assert.ok(!cs.includes('.margin({ left: 8 })'), 'title padding horizontal is 4, not 8');
});

test('CS4 卡片: large16 / 玻璃 26 + start4/end16/v12 + surfaceContainer (kt:187-192)', () => {
  assert.match(cs, /return this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 26 : SleepyShapes\.large;/);
  assert.match(cs, /\.borderRadius\(this\.cardRadius\(\)\)/);
  assert.match(cs, /\.padding\(\{ left: 4, right: 16, top: 12, bottom: 12 \}\)/);
  assert.match(cs, /backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\)/);
});

test('CS5 课程名 titleMedium SemiBold600 + ifBlank 兜底 + arrangements labelSmall (kt:206-219)', () => {
  assert.match(cs, /group\.courseName\.trim\(\)\.length > 0 \? group\.courseName : \$r\('app\.string\.course_detail_title'\)/);
  const title = cs.indexOf('fontSize(SleepyTypography.titleMedium.fontSize)');
  assert.ok(title > 0);
  const block = cs.slice(title, title + 200);
  assert.match(block, /\.fontWeight\(600\)/);
  const arr = cs.indexOf("$r('app.string.course_list_arrangements'");
  assert.ok(arr > 0);
  assert.match(cs.slice(arr, arr + 300), /fontSize\(SleepyTypography\.labelSmall\.fontSize\)/);
});

test('CS6 列表 contentPadding 16/16/+8/+24 + spacedBy12; MetaLine icon14 + bodySmall + start6 (kt:174-182, :229-244)', () => {
  assert.match(cs, /List\(\{ space: 12 \}\)/);
  assert.match(cs, /padding\(\{ left: 16, right: 16, top: 8, bottom: 24 \}\)/);
  const meta = cs.indexOf('MetaLine(icon: Resource, text: string)');
  assert.ok(meta > 0);
  const block = cs.slice(meta);
  assert.match(block, /\.width\(14\)\.height\(14\)/);
  assert.match(block, /fontSize\(SleepyTypography\.bodySmall\.fontSize\)/);
  assert.match(block, /margin\(\{ left: 6 \}\)/);
});

// ─────────────────────────── ImportDraftSheet ───────────────────────────

test('ID1 壳 = M3 ModalBottomSheet 三件套: scrim #52000000 / surfaceContainerLow / 顶角28 / DragHandle 32×4 r28 @0.4 v22', () => {
  assert.ok(!id.includes('#40000000'), 'old scrim must go');
  assert.match(id, /backgroundColor\(sheetScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(id, /backgroundColor\(sheetBackground\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(id, /topLeft: sheetTopRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.match(id, /\.width\(32\)\.height\(4\)/);
  assert.match(id, /withAlpha\(colors\(this\.isDark\)\.onSurfaceVariant, 0\.4\)/);
  assert.match(id, /padding\(\{ top: 22, bottom: 22 \}\)/);
  assert.ok(!id.includes("width('92%')"), 'M3 sheet is full-width');
});

test('ID2 层序: scrim 先渲染 onClick=dismiss, 内容后渲染并自己接住点击', () => {
  const scrim = id.indexOf('.onClick(() => { if (this.onDismiss) this.onDismiss(); });');
  const block = id.indexOf('.onClick((): void => {})');
  assert.ok(scrim > 0, 'dismiss layer must exist');
  assert.ok(block > scrim, 'content layer must render after the scrim');
});

test('ID3 排版 token: 标题 titleMedium 600 / 行 bodyLarge+bodySmall / 空态 bodyMedium / 图标钮 48 盒 24 图标 + 无障碍', () => {
  assert.ok(!id.includes('.fontSize(20).fontWeight(FontWeight.Bold)'), 'old bold title must go');
  assert.match(id, /fontSize\(SleepyTypography\.titleMedium\.fontSize\)/);
  assert.match(id, /fontSize\(SleepyTypography\.bodyLarge\.fontSize\)/);
  assert.match(id, /fontSize\(SleepyTypography\.bodySmall\.fontSize\)/);
  assert.match(id, /fontSize\(SleepyTypography\.bodyMedium\.fontSize\)/);
  const boxes = id.match(/\.width\(48\)\.height\(48\)/g) ?? [];
  assert.equal(boxes.length, 2, 'restore/delete need 48 touch boxes');
  assert.match(id, /accessibilityText\(\$r\('app\.string\.import_draft_restore'\)\)/);
  assert.match(id, /accessibilityText\(\$r\('app\.string\.import_draft_delete'\)\)/);
});

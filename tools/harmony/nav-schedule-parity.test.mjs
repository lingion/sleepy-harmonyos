import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../../', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8');

const nav = read('entry/src/main/ets/components/PillNavigationBar.ets');
const schedule = read('entry/src/main/ets/pages/SchedulePage.ets');
const allTables = read('entry/src/main/ets/pages/AllTablesPage.ets');
const mine = read('entry/src/main/ets/pages/MinePage.ets');
const floatLayer = read('entry/src/main/ets/components/FloatDragLayer.ets');

// 证据链: Android 真源 worktree /tmp/parity/android-main @ 61375a64a;
// material3-android 1.5.0-rc01 classes.jar javap (~/.gradle 缓存)。

test('P1 material nav constants follow NavigationBarKt bytecode, not the stale 4/4 audit', () => {
  // NavigationBarKt static{}: IndicatorVerticalPadding = (ActiveIndicatorHeight 32 - IconSize 24) / 2 = 4
  assert.match(nav, /static readonly indicatorVerticalPadding: number = 4;/);
  // NavigationBarKt.getIndicatorVerticalOffset(): bipush 12 → 12dp,
  // 唯一调用点 NavigationBarItem$lambda$7$0$0 (offset(y=12)), 该 lambda 仅供 indicatorRipple 层
  // (NavigationBarKt$lambda$7$2: layoutId("indicatorRipple") + clip(CornerFull) + RippleKt.ripple)。
  assert.match(nav, /static readonly indicatorVerticalOffset: number = 12;/);
  // 指示器带顶: placeLabelAndIcon itemHeight=icon24+pad4+toLabel4+label16=48,
  // topSpace=max((minHeight80-48)/2, pad4)=16, indicatorY=topSpace-pad=12;
  // 与 emulator 实测 11.05dp 在量测误差内一致, 保留实测锚点 11 (渲染实证优先于槽位推算)。
  assert.match(nav, /static readonly indicatorBandTop: number = 11;/);
  // 指示器位置只走带顶公式; 12dp offset 是 ripple 层量, 禁止参与指示器定位
  assert.match(nav, /private materialIndicatorTop\(\): number \{\s*return MaterialNavSpec\.indicatorBandTop;\s*\}/);
  assert.match(nav, /y: this\.materialIndicatorTop\(\)/);
  assert.doesNotMatch(nav, /y: MaterialNavSpec\.indicatorVerticalOffset/);
});

test('P2 grouped week label width keeps the Android +8dp pad', () => {
  // ScheduleScreen.kt:687 — maxOf(32.dp, numberTextWidth + 8.dp)
  assert.match(schedule, /private toolbarGroupedLabelWidth\(\): number \{\s*return Math\.max\(32, this\.toolbarNumberWidth \+ 8\);\s*\}/);
  // 中央槽 Grouped 宽 = 2×32 箭头 + 2×1 竖线 + 序号胶囊宽 (ScheduleScreen.kt:707-709)
  // 紧凑箭头恒为 32, 与动作钮热区 48/36 无关; 宽度公式集中在 utils/ScheduleToolbarPlan
  const plan = read('entry/src/main/ets/utils/ScheduleToolbarPlan.ets');
  assert.match(plan, /TOOLBAR_GROUPED_ARROW: number = 32;/);
  assert.match(plan, /return 2 \* TOOLBAR_GROUPED_ARROW \+ 2 \+ m\.groupedLabelWidth;/);
});

test('P3 week picker cells are 44dp circles with spacedBy(8) semantics', () => {
  // ScheduleWeekPicker.kt:49-50 spacedBy(8.dp, CenterHorizontally)/spacedBy(8.dp); :55 size(44.dp).clip(CircleShape)
  const overlay = schedule.match(/WeekPickerOverlay\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(overlay.length > 0);
  assert.match(overlay, /\.width\(44\)\s*\.height\(44\)/);
  assert.match(overlay, /\.borderRadius\(22\)/);
  assert.match(overlay, /space: \{ main: LengthMetrics\.vp\(8\), cross: LengthMetrics\.vp\(8\) \}/);
  assert.match(overlay, /justifyContent: FlexAlign\.Center/);
  // spacedBy 语义: 边缘不额外多 4 — 格子不带 margin, 旧 40+margin(4) 形态禁止回潮
  assert.doesNotMatch(overlay, /\.margin\(4\)/);
  assert.doesNotMatch(overlay, /\.width\(40\)\s*\.height\(40\)/);
});

test('P4 dock label sweeps selectionColors unselected→selected, never onSurface', () => {
  // PillNavigationBar.kt DockNavigationBar 标签: lerp(selectionColors.unselectedContent, selectionColors.selectedContent, iconCov)
  // SelectionColors.kt:14-20 — unselected=onSurfaceVariant, selected=onSecondaryContainer
  const dock = nav.match(/DockBody\(\) \{[\s\S]*\n\}/)?.[0] ?? '';
  const label = dock.match(/Text\(item\.label\)[\s\S]*?\.maxLines\(1\)/)?.[0] ?? '';
  assert.ok(label.length > 0);
  assert.match(label, /this\.selection\(\)\.unselectedContent,\s*this\.selection\(\)\.selectedContent/);
  assert.doesNotMatch(label, /colors\(this\.isDark\)\.onSurface\b/);
});

test('P5 unselected table marker stays a 12dp rounded square in both themes', () => {
  // AllTablesScreen.kt:172 — clip(glass ? FlClashGlassShape(12f) : SleepyTheme.shapes.medium); Theme.kt:343 medium=12
  assert.match(allTables, /\.width\(this\.markerSize\(table\)\)\.height\(this\.markerSize\(table\)\)\s*(?:\/\/[^\n]*\n\s*)*\.borderRadius\(12\)/);
  assert.doesNotMatch(allTables, /borderRadius\(this\.markerSize\(table\) \/ 2\)/);
});

test('P6 classic mine rows keep the 52dp Material minimum, 68 only for glass with detail', () => {
  // SettingsLayout.kt:72 minRowHeight=52; :405 Material 分支 heightIn(min=52);
  // :469/:491 Glasmio 分支 (hasDescription || content != null) ? 68 : 52
  assert.match(mine, /private mineRowMinHeight\(detail: ResourceStr\): number \{\s*if \(this\.dockTheme !== DOCK_THEME_LIQUID_GLASS\) \{\s*return SettingsLayout\.minRowHeight;\s*\}\s*return this\.hasDetail\(detail\) \? 68 : SettingsLayout\.minRowHeight;\s*\}/);
  assert.match(mine, /\.constraintSize\(\{ minHeight: this\.mineRowMinHeight\(\$\$\.detail\) \}\)/);
  assert.doesNotMatch(mine, /minHeight: this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 68 : 52/);
});

test('P7 new-table tonal button uses the bare Icon 24dp default and 40dp MinHeight', () => {
  // AllTablesScreen.kt:287-296 — SleepyGlassActionButton(tonal=true, modifier=fillMaxWidth) 无 height/ctaHeight;
  // GlasmioChromeBridge.kt:481-490 → FilledTonalButton 默认; ButtonKt(Button.kt:170) defaultMinSize(MinWidth, MinHeight);
  // ButtonDefaults.getMinHeight 非 precision-pointer 分支 = ButtonSmallTokens.ContainerHeight 40;
  // Icon 无 size 覆盖 → IconKt.DefaultIconSizeModifier = size(24.dp) (18dp IconSize 只被 Button 自带 icon 槽消费)。
  const btn = allTables.match(/\/\/ 新建按钮[\s\S]*?createAndEdit\(\)\);/)?.[0] ?? '';
  assert.ok(btn.length > 0);
  assert.match(btn, /\.width\(24\)\.height\(24\)/);
  assert.match(btn, /\.width\('100%'\)\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(btn, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.doesNotMatch(btn, /\.width\(20\)\.height\(20\)/);
  assert.doesNotMatch(btn, /\.height\(48\)/);
});

test('extra: full week label chip clips at shapes.medium 12, not 14', () => {
  // ScheduleScreen.kt:791-792 — glassControl(shape=shapes.medium).clip(shapes.medium); Theme.kt:343 medium=12
  const labelBox = schedule.match(/WeekLabelBox\(grouped: boolean\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  const full = labelBox.match(/\} else \{[\s\S]*?onWeekLabelTap\(\);[\s\S]*?\}/)?.[0] ?? '';
  assert.ok(full.length > 0);
  assert.match(full, /\.padding\(\{ left: 14, right: 14, top: 4, bottom: 4 \}\)/);
  assert.match(full, /\.borderRadius\(SleepyShapes\.medium\)/);
  assert.doesNotMatch(full, /\.borderRadius\(14\)/);
  // SleepyShapes.medium 必须仍是 12 (Theme.kt:343 同源)
  const theme = read('entry/src/main/ets/theme/Theme.ets');
  assert.match(theme, /medium: 12,/);
});

test('extra: drop highlight radius matches the 12dp floating card corner', () => {
  // Android 无独立虚线高亮 (磁吸浮卡即落点投影, CourseTableView.kt:704-757);
  // 浮卡圆角 CourseTableView.kt:1735 RoundedCornerShape((12*scale*cornerRatio).dp), scale=1 → 12;
  // 鸿蒙高亮 = 浮卡外扩 4dp, 同心圆角 12+4=16。
  const hi = floatLayer.match(/\/\/ 落点高亮[\s\S]*?position\(\{ x: this\.renderX\(\) - 4, y: this\.renderY\(\) - 4 \}\);/)?.[0] ?? '';
  assert.ok(hi.length > 0);
  assert.match(hi, /\.width\(this\.floatW \+ 8\)\s*\.height\(this\.floatH \+ 8\)/);
  assert.match(hi, /\.borderRadius\(16\)/);
  assert.doesNotMatch(hi, /\.borderRadius\(14\)/);
});

test('extra: placeholder dim follows SleepyTheme.Alpha.dragDim 0.38', () => {
  // Theme.kt:400 dragDim=0.38; CourseTableView.kt:1759 dragDimmed → graphicsLayer{alpha=dragDim};
  // Android 原占位卡保留课程配色仅降透明度, 鸿蒙 surface 蒙层等效 alpha = 1-0.38 = 0.62。
  const dim = floatLayer.match(/\/\/ 原格压暗[\s\S]*?position\(\{ x: this\.originX, y: this\.originY \}\);/)?.[0] ?? '';
  assert.ok(dim.length > 0);
  assert.match(dim, /\.opacity\(0\.62\)/);
  assert.doesNotMatch(dim, /\.opacity\(0\.55\)/);
});

test('extra: schedule dialog scrims match the platform dialog window dim 0.6', () => {
  // GlassAlertDialog classic 分支 (GlassOverlays.kt:126-140) → MaterialAlertDialog, 无自绘 scrim
  // (AlertDialogKt 0 处 scrim 引用); Compose DialogWrapper(ui-android 1.12.1) theme=0 走
  // activity dialogTheme → ThemeOverlay.Material.Dialog 无 backgroundDim 覆盖 →
  // framework Theme backgroundDimAmount=0.6 (platforms/android-36 themes.xml:54)。
  // M3 ScrimTokens.ContainerOpacity=0.32 只被 BottomSheetDefaults.ScrimColor 消费, 与 AlertDialog 无关。
  const weekOverlay = schedule.match(/WeekPickerOverlay\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  const tableOverlay = schedule.match(/TableSwitcherOverlay\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(weekOverlay, /\.backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(tableOverlay, /\.backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.doesNotMatch(weekOverlay, /#00000040|#00000052/);
  assert.doesNotMatch(tableOverlay, /#00000040|#00000052/);
});

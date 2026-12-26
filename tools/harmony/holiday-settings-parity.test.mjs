// HolidaySettingsPage ↔ Android HolidaySettingsScreen.kt 契约 (2026-12-12)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   kt:264-305 年份导航卡 (h8v4 / shapes.large / headingStyle + h16);
//   kt:307-345 数据源卡 (h16v6 / HolidayDataSourceAction 48dp 盒恒占位);
//   kt:350-389 调休说明卡 (卡内 heading + spacedBy4, 无外置 SectionHeader);
//   kt:400-467 映射卡 + 日期管理 (AccordionHeader h16v8 min48, 展开区 start16/end16/bottom12);
//   kt:475-507 维护组 (孤儿卡 h16v12 space4 行v4 / 已删除卡 h16v8 行v6 + hairline 分隔);
//   kt:527-560 HolidayDataSourceAction; kt:783-873 HolidayTransferRow (ArrowForward18+Spacer10,
//   rightLabel 未映射='—'); kt:891-935 HolidayRemovedCard; kt:938-1049 HolidayRangeEditDialog。
// 灰显四开关属 ScheduleDisplayGroups.HolidayDisplaySettings (不在本页);
// 提醒五开关属 ReminderScreen (不在本页); Android 无静态表兜底 (HolidayManager.kt 全文无 static)。
// M3 rc01 字节码: ButtonDefaults.MinHeight=40 / shape=CornerFull / ContentPadding h24v8;
// SingleChoiceDropdown Medium 档 = MediumContainerHeight 56 / titleMedium16 / 图标24 gap8。
// 红绿: HOLIDAY_PARITY_ROOT 指向 git show HEAD 导出树时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.HOLIDAY_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const readShared = (p) => fs.readFileSync(path.join(repoRoot, p), 'utf8');

const page = read('entry/src/main/ets/pages/HolidaySettingsPage.ets');

test('H1 灰显设置区已迁出: 本页无 pg_holiday_display_section/pg_grey_note/pg_rules_note/灰显四开关/预览', () => {
  for (const key of ['pg_holiday_display_section', 'pg_grey_note', 'pg_rules_note',
    'pg_preview_title', 'pg_preview_no_table', 'pg_preview_no_courses_week']) {
    assert.ok(!page.includes(key), `stale key in page: ${key}`);
  }
  assert.ok(!page.includes('HolidayGreyPreview'), 'preview builder must move out');
  assert.ok(!page.includes('greyDaysForTableWeek'), 'grey computation must move out');
  assert.ok(!/isHolidayGreyHoliday|setHolidayGreyHoliday|setHolidayStyle/.test(page),
    'grey toggles belong to ScheduleDisplayPage');
});

test('H2 提醒五开关已迁出: 本页无 KEY_HOLIDAY_REMINDER_* 读写', () => {
  assert.ok(!page.includes('KEY_HOLIDAY_REMINDER_'), 'reminder toggles belong to ReminderPage');
  assert.ok(!/rulesEnabled|publicHolidayReminder|ordinaryWeekendReminder/.test(page));
});

test('H3 死键已从 6 语言删除 (Android 全仓无此文案)', () => {
  for (const loc of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const names = new Set(JSON.parse(
      readShared(`entry/src/main/resources/${loc}/element/string.json`)).string.map((x) => x.name));
    for (const key of ['pg_holiday_display_section', 'pg_grey_note', 'pg_rules_note',
      'pg_preview_title', 'pg_preview_no_table', 'pg_preview_no_courses_week']) {
      assert.ok(!names.has(key), `${loc} still defines ${key}`);
    }
  }
});

test('H4 无静态表兜底: 页面不 import staticYearEntries, 拉取失败即 Failed (kt:222-225)', () => {
  assert.ok(!page.includes('staticYearEntries'), 'Android HolidayManager has no static fallback');
  assert.ok(!page.includes("yearDataState = 'empty'"), 'Android load() has no Empty branch');
  assert.match(page, /entries\.length === 0 && isYearFetchFailed/);
});

test('H5 数据源卡: 48dp 刷新盒恒占位 + h16v6 + cardTitleStyle (kt:307-345, :527-560)', () => {
  const card = page.match(/\/\/ ── 数据源卡[\s\S]*?backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\);/)?.[0] ?? '';
  assert.ok(card.length > 0);
  assert.match(card, /\.width\(48\)\.height\(48\)/);
  assert.match(card, /LoadingProgress\(\)\.width\(18\)\.height\(18\)/);
  assert.match(card, /\.width\(20\)\.height\(20\)/);
  assert.match(card, /padding\(\{ left: 16, right: 16, top: 6, bottom: 6 \}\)/);
  assert.match(card, /SettingsLayout\.cardTitleStyle\.fontSize/);
  assert.ok(!card.includes('holiday_data_empty'), 'Empty hint row does not exist in Android load()');
});

test('H6 调休说明卡: 卡内 holiday_makeup_title heading + spacedBy4, 无外置 SectionHeader (kt:350-389)', () => {
  assert.ok(!/this\.SectionHeader\(\$r\('app\.string\.holiday_makeup_title'\)/.test(page),
    'Android has no SectionHeader above the makeup card');
  const card = page.match(/\/\/ ── issue#44 调休说明卡[\s\S]*?backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\);/)?.[0] ?? '';
  assert.ok(card.length > 0);
  assert.match(card, /Column\(\{ space: 4 \}\)/);
  assert.match(card, /app\.string\.holiday_makeup_title/);
  assert.match(card, /SettingsLayout\.cardTitleStyle/);
  // SingleChoiceDropdown: title schedule_switch_table 在上 + Medium 档值面 min56/titleMedium16
  assert.match(card, /app\.string\.schedule_switch_table/);
  assert.match(card, /constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(card, /font\(\{ size: 16, weight: FontWeight\.Medium \}\)/);
});

test('H7 映射卡: AccordionHeader h16v8 min48 + chevron 48 盒; 副标题=段日期; 展开区 16/16/12 (kt:683-706)', () => {
  const card = page.match(/ForEach\(this\.transferGroups\(\)[\s\S]*?\(g: TransferGroup\)(?:: string)? =>\s*JSON\.stringify\([^\n]*\);/)?.[0] ?? '';
  assert.ok(card.length > 0);
  assert.match(card, /padding\(\{ left: 16, right: 16, top: 8, bottom: 8 \}\)/);
  assert.match(card, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(card, /\.width\(48\)\.height\(48\)/);
  assert.match(card, /padding\(\{ left: 16, right: 16, bottom: 12 \}\)/);
  assert.match(card, /this\.slash\(g\.start\)/, 'subtitle = segmentDateLabel, not raw ISO arrow');
  assert.ok(!card.includes('g.dates[0]} → '), 'raw ISO arrow subtitle is not Android');
  assert.match(card, /this\.TransferRow\(dateKey, g\.segId\)/, 'onPick passes seg.id (kt:411)');
});

test('H8 TransferRow: ArrowForward18 + Spacer10 + Medium 档下拉; 未映射值面 = — (kt:783-873)', () => {
  const row = page.match(/@Builder\n  TransferRow[\s\S]*?\.alignItems\(VerticalAlign\.Center\);/)?.[0] ?? '';
  assert.ok(row.length > 0);
  assert.match(row, /\.width\(18\)\.height\(18\)/);
  assert.match(row, /Column\(\)\.width\(10\)/);
  assert.match(row, /constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(row, /backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
  const label = page.match(/private rowSelectedLabel[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(label, /return '—';/);
  assert.ok(!label.includes('holiday_makeup_unset'), 'unset label only lives in menu options');
});

test('H9 日期管理行: h16v12 + descriptionGap4 + 编辑钮 48 盒包 24 图标 (kt:575-620)', () => {
  const rows = page.match(/ForEach\(this\.dateManagementRows\(\)[\s\S]*?\(row: HolidayDateRow\)(?:: string)? =>\s*JSON\.stringify\([^\n]*\);/)?.[0] ?? '';
  assert.ok(rows.length > 0);
  assert.match(rows, /Column\(\{ space: SettingsLayout\.descriptionGap \}\)/);
  assert.match(rows, /padding\(\{ top: 12, bottom: 12, left: 16, right: 16 \}\)/);
  assert.match(rows, /\.width\(48\)\.height\(48\)/);
  assert.match(rows, /\.width\(24\)\.height\(24\)/);
  assert.ok(!page.includes("seg.id.startsWith('static_')"), 'Android lists all merged.active segments');
});

test('H10 孤儿卡: h16v12 space4 + cardTitleStyle onSurfaceVariant + 行 v4 + 清除传 orphan (kt:731-780)', () => {
  const card = page.match(/if \(this\.orphanEntries\(\)\.length > 0\) \{[\s\S]*?surfaceContainer\);\n                \}/)?.[0] ?? '';
  assert.ok(card.length > 0);
  assert.match(card, /Column\(\{ space: 4 \}\)/);
  assert.match(card, /padding\(\{ left: 16, right: 16, top: 12, bottom: 12 \}\)/);
  assert.match(card, /padding\(\{ top: 4, bottom: 4 \}\)/);
  assert.match(card, /SettingsLayout\.cardTitleStyle/);
  assert.match(card, /saveTransfer\(entry\.sourceDate, null, 'orphan'\)/);
});

test('H11 已删除卡: SettingsSectionTitle 卡外 + h16v8 行 v6 + hairline 分隔线 (kt:490-497, :891-935)', () => {
  const block = page.match(/if \(this\.removedSegments\(\)\.length > 0\) \{[\s\S]*?\n                \}/)?.[0] ?? '';
  assert.ok(block.length > 0);
  assert.match(block, /Column\(\) \{\s*SettingsSectionTitle/);
  assert.match(block, /SettingsSectionTitle\(\{ title: \$r\('app\.string\.holiday_removed_section'\) \}\)/);
  assert.match(block, /padding\(\{ left: 16, right: 16, top: 8, bottom: 8 \}\)/);
  assert.match(block, /SettingsAlpha\.hairline/);
  assert.match(block, /index !== this\.removedSegments\(\)\.length - 1/);
});

test('H12 卡片圆角统一 cardRadius(): glass 26 / classic shapes.large16, 无裸 borderRadius(20) 卡', () => {
  assert.match(page, /private cardRadius\(\): number \{\n    return this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 26 : SleepyShapes\.large;/);
  assert.match(page, /@StorageProp\(STORAGE_KEY_DOCK_THEME\)/);
  // 弹窗胶囊按钮 borderRadius(20) 合法; 卡片不得再用 20
  const cardTwenties = page.match(/\.borderRadius\(20\)\.backgroundColor/g) ?? [];
  assert.equal(cardTwenties.length, 0);
});

test('H13 弹窗双分支: classic 与 glass 共用 DAB(save/cancel/third delete_range) 一组三键, classic 放在滚动区之外 (HolidayRangeEditDialog)', () => {
  const dlg = page.match(/HolidayRangeEditDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  const glassAt = dlg.indexOf('if (this.glass()) {');
  const elseAt = dlg.indexOf('} else {', glassAt);
  assert.ok(glassAt >= 0 && elseAt > glassAt, 'HolidayRangeEditDialog 必须有 glass/classic 双分支');
  const glass = dlg.slice(glassAt, elseAt);
  const classic = dlg.slice(elseAt);
  // classic: 只有一组三键, 位于滚动区之后, 参数与 glass 一致
  assert.equal((classic.match(/DialogActionButtons\(\{/g) ?? []).length, 1);
  assert.match(classic, /Scroll\(\) \{[\s\S]*?\.scrollBar\(BarState\.Off\);[\s\S]*?DialogActionButtons\(\{/);
  assert.match(classic, /confirmText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.save'\)\)/);
  assert.match(classic, /confirmEnabled: this\.editDatesValid\(\)/);
  assert.match(classic, /dismissText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.cancel'\)\)/);
  assert.match(classic, /thirdText: this\.editIsNew \? '' : getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.holiday_delete_range'\)\)/);
  assert.match(classic, /thirdDestructive: true/);
  assert.doesNotMatch(classic, /Button\(\$r\(/);
  assert.doesNotMatch(classic, /borderRadius\(20\)/);
  // classic 壳几何原样: 84% / padding24 / r28 / surfaceContainerHigh
  assert.match(classic, /\.width\('84%'\)/);
  assert.match(classic, /\.padding\(24\)/);
  assert.match(classic, /\.borderRadius\(28\)/);
  assert.match(classic, /surfaceContainerHigh\)/);
  // glass: GlassDialogShell helper 调用形态 (kt:955 NativeGlassAlertContent)
  assert.match(glass, /dialogShellMaxWidth\(true\)/);
  assert.match(glass, /dialogShellRadius\(true\)/);
  assert.match(glass, /dialogTitleFontSize\(true\)/);
  assert.match(glass, /dialogTitleLineHeight\(true\)/);
  assert.match(glass, /dialogTitleWeight\(true\)/);
  assert.match(glass, /dialogContentPadding\(true\)/);
  assert.match(glass, /dialogShellBackground\(true, this\.isDark\)/);
  assert.match(glass, /dialogShellBlur\(true\)/);
  assert.match(glass, /margin\(\{ left: 24, right: 24 \}\)/);
  // glass confirm 槽 = DAB(save/cancel/third=delete_range thirdDestructive, kt:1027-1039)
  assert.match(glass, /confirmText: getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.save'\)\)/);
  assert.match(glass, /confirmEnabled: this\.editDatesValid\(\)/);
  assert.match(glass, /thirdText: this\.editIsNew \? '' : getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.holiday_delete_range'\)\)/);
  assert.match(glass, /thirdDestructive: true/);
  // glass text 区不渲染删除块与 actions (删除收敛到 confirm 槽第三键)
  assert.doesNotMatch(glass, /destructive: true,\n/);
  // scrim 走 helper (glass 0.2|0.48 / classic 0.6)
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  // 共用 text 列不含删除块 (kt:1017 !isNew && !nativeActions)
  const text = page.match(/HolidayEditTextContent\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(text.length > 0);
  assert.doesNotMatch(text, /DialogActionButtons\(\{/);
});

test('H14 段覆盖变化只重排提醒; saveTransfer 才刷小组件 (kt:159-204)', () => {
  const after = page.match(/private afterRangeChange\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(after.length > 0);
  assert.ok(!after.includes('WidgetUpdater'), 'saveRange/deleteRange/restoreRange do not refresh widgets');
  assert.match(after, /this\.rescheduleReminders\(/);
  assert.match(page, /private rescheduleReminders\([\s\S]*?scheduleAll\(\)\.catch/);
  const save = page.match(/private saveTransfer[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(save, /WidgetUpdater\.refreshAll/);
});

test('H15 年份导航: cardTitleStyle + h16 边距 + 卡 h8v4; 页面内容 top16/bottom16 + cardGap (kt:264-305, :255-262)', () => {
  const nav = page.match(/Text\(`\$\{this\.year\}`\)[\s\S]*?margin\(\{ left: 16, right: 16 \}\);/)?.[0] ?? '';
  assert.ok(nav.length > 0);
  assert.match(nav, /SettingsLayout\.cardTitleStyle/);
  assert.match(page, /padding\(\{ left: 8, right: 8, top: 4, bottom: 4 \}\)/);
  assert.match(page, /padding\(\{ left: 16, right: 16, top: 16, bottom: 16 \}\)/);
  assert.match(page, /Column\(\{ space: SettingsLayout\.cardGap \}\)/);
});

test('H16 loadYearData: isLoading 恒随加载 + finally 复位 + force 重排提醒 (kt:205-231)', () => {
  const load = page.match(/private async loadYearData[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(load.length > 0);
  assert.match(load, /this\.dataSourceLoading = true;/);
  assert.match(load, /finally \{\n      if \(token === this\.loadToken\) \{\n        this\.dataSourceLoading = false;/);
  assert.match(load, /if \(force\) \{\n      this\.rescheduleReminders\(context\);/);
});

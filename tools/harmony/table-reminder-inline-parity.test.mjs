// 课表提醒内嵌卡双分支契约 (2026-12-13 table_reminder_inline)。
//
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2)。
//   TableReminderScreen.kt:154-165 TableReminderCard = SettingsCard(title=settings_table_reminder_scope,
//     expanded rememberSaveable) 内嵌 TableReminderContent(embeddedInGroup=true);
//   :171-273 TableReminderContent 双分支:
//     isGlasmioSettings → SettingsListRow 行集(embedded ? 裸行 : SettingsGroupedList)
//       + SettingsFooter(subtitle/master_off); 空态 SettingsGroupedContent(h16 v12);
//       showTopSeparator = embeddedInGroup || index > 0; showDisclosure=false;
//       onClickRole=Role.Switch; toggleableState; enabled = id !in pending。
//     classic → 副标题 bodyMedium 在顶 + 空态纯 Text + 独立行
//       clip(liquidGlass? FlClashGlassShape(26f) : shapes.large) + surfaceContainer
//       + toggleable(role Switch) + padding(cardInset) + spacedBy(cardGap),
//       表名 headingStyle, Switch onCheckedChange=null。
//   ReminderScreen.kt:635 页内槽位 = TableReminderCard(masterEnabled), 恒在(含总开关关闭时);
//     :249 onOpenTableReminder 形参存在但全文件无消费点(死参数, 路由保留不设 UI 入口)。
//   SleepyNavHost.kt:457-463 TableReminder 路由保留(遗留目的地)。
//   SettingsLayout.kt:75-76 isGlasmioSettings = LocalUiStyle==LiquidGlass && LocalGlassHost!=null;
//     Theme.kt:626 GlassHost(enabled = uiStyle==LiquidGlass) 全应用包裹 → 等价 uiStyle。
//   SettingsCards.kt:123 SettingsCard cardShape = isLiquidGlass ? FlClashGlassShape(26f) : large。
//   SettingsLayout.kt:289-311 SettingsFooter Material 分支 padding h16 v8 + descriptionStyle。
//   ScheduleRepository.kt:114 observeReminderTables = observeAll().map(resolveReminderTables);
//     :118-119 resolveReminderTables = resolveReminderTableScope(tables, AppPrefs.getCurrentTableId);
//     :311-326 setTableReminderEnabled 整体 db.withTransaction, 读-判-冻结-写原子。
//
// 红绿: TABLE_REMINDER_INLINE_ROOT 指向 git show HEAD 导出树时红(HEAD 无 Glasmio 分支/
//   observeReminderTables/事务化写入), 工作树绿。kt 断言恒从主仓 github/main 抽取。
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.TABLE_REMINDER_INLINE_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const ANDROID_REPO = process.env.TABLE_REMINDER_INLINE_ANDROID_REPO ?? process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const kt = (p) => execFileSync('git', ['-C', ANDROID_REPO, 'show', `github/main:${p}`], { encoding: 'utf8' });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const reminder = read('entry/src/main/ets/pages/ReminderPage.ets');
const cards = read('entry/src/main/ets/components/SettingsCards.ets');
const repository = read('entry/src/main/ets/model/ScheduleRepository.ets');

// ── Android 真源防回退 ──

test('TR-K1 内嵌卡 = SettingsCard 包 TableReminderContent(embeddedInGroup=true), 页内恒在 (kt:154-165, ReminderScreen:635)', () => {
  const src = kt(`${KT_UI}/screen/mine/TableReminderScreen.kt`);
  const card = src.slice(src.indexOf('internal fun TableReminderCard('), src.indexOf('internal fun TableReminderContent('));
  assert.match(card, /SettingsCard\(/);
  assert.match(card, /R\.string\.settings_table_reminder_scope/);
  assert.match(card, /embeddedInGroup = true/);
  const reminderKt = kt(`${KT_UI}/screen/mine/ReminderScreen.kt`);
  assert.match(reminderKt, /TableReminderCard\(masterEnabled = masterEnabled\)/);
});

test('TR-K2 onOpenTableReminder 是死参数, 路由保留 (NavHost:457-463, ReminderScreen:249 无消费点)', () => {
  const reminderKt = kt(`${KT_UI}/screen/mine/ReminderScreen.kt`);
  const hits = [...reminderKt.matchAll(/onOpenTableReminder/g)];
  assert.equal(hits.length, 1, '形参声明外不得有消费点 — 有则鸿蒙需补入口');
  const nav = kt(`${KT_UI}/nav/SleepyNavHost.kt`);
  assert.match(nav, /entry<SleepyRoute\.TableReminder>/);
});

test('TR-K3 Content 双分支: 内嵌时两种风格都是说明在顶+行集, 独立页玻璃才用分组列表+页脚', () => {
  const src = kt(`${KT_UI}/screen/mine/TableReminderScreen.kt`);
  const content = src.slice(src.indexOf('internal fun TableReminderContent('));
  assert.match(content, /if \(SettingsLayout\.isGlasmioSettings\)/);
  assert.match(content, /showTopSeparator = embeddedInGroup \|\| index > 0/);
  assert.match(content, /showDisclosure = false/);
  assert.match(content, /onClickRole = Role\.Switch/);
  assert.match(content, /SettingsGroupedContent\(horizontalInset = 16\.dp, verticalInset = 12\.dp\)/);
  assert.match(content, /if \(embeddedInGroup\) \{\s*Text\(\s*description,\s*modifier = Modifier\s*\.padding\(horizontal = SettingsLayout\.cardInset\)\s*\.padding\(bottom = SettingsLayout\.controlGap\),\s*style = SettingsLayout\.descriptionStyle,\s*color = colors\.onSurfaceVariant,\s*\)\s*rowsContent\(\)\s*\} else \{\s*SettingsGroupedList\(content = rowsContent\)/);
  assert.match(content, /SettingsFooter\(description\)/);
  assert.match(content, /SleepyTheme\.glassCardShape else SleepyTheme\.shapes\.large/);
  assert.match(kt(`${KT_UI}/theme/Theme.kt`), /val glassCardShape = FlClashGlassShape\(26f\)/);
  assert.match(content, /onCheckedChange = null/);
});

test('TR-K4 isGlasmioSettings 口径 = uiStyle==LiquidGlass(GlassHost 全应用包裹) (SettingsLayout:75, Theme:626)', () => {
  const layout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  assert.match(layout, /LocalUiStyle\.current == UiStyle\.LiquidGlass && LocalGlassHost\.current != null/);
  const theme = kt(`${KT_UI}/theme/Theme.kt`);
  assert.match(theme, /GlassHost\(enabled = uiStyle == UiStyle\.LiquidGlass\)/);
});

// ── 鸿蒙对位 ──

test('TR-H1 ReminderPage 内嵌卡槽位恒在(不受 masterEnabled 门控), SettingsCard 折叠 (kt:635)', () => {
  const slot = reminder.slice(reminder.indexOf('── 课表提醒入口卡 ──'), reminder.indexOf('if (this.masterEnabled)'));
  assert.match(slot, /SettingsCard\(\{/);
  assert.match(slot, /settings_table_reminder_scope/);
  assert.match(slot, /this\.tableReminderExpanded = !this\.tableReminderExpanded/);
  assert.ok(!slot.includes('if (this.masterEnabled)'), '卡不得被总开关门控');
});

test('TR-H2 ReminderPage Content 双分支, 说明都在顶部, 不再卡里套分组列表和页脚', () => {
  const content = reminder.slice(reminder.indexOf('TableReminderContent() {'), reminder.indexOf('TableReminderRows(embeddedInGroup'));
  assert.match(content, /if \(this\.glasmioSettings\(\)\)/);
  assert.doesNotMatch(content, /SettingsGroupedList\(|SettingsFooter\(/);
  const subtitle = reminder.slice(reminder.indexOf('private tableReminderSubtitle()'), reminder.indexOf('private isTablePending('));
  assert.match(subtitle, /table_reminder_subtitle/);
  assert.match(subtitle, /table_reminder_master_off/);
  // 玻璃分支: 说明自带 cardInset 与底部 controlGap, 紧跟行集
  assert.match(content, /\.padding\(\{ left: SettingsLayout\.cardInset, right: SettingsLayout\.cardInset, bottom: SettingsLayout\.controlGap \}\);\s*this\.TableReminderRows\(true\)/);
  assert.equal((content.match(/Text\(this\.tableReminderSubtitle\(\)\)/g) ?? []).length, 2);
  // 上下内距只由行提供, 外层列不再叠加间距
  assert.doesNotMatch(content, /Column\(\{ space:/);
  assert.match(content, /Text\(this\.tableReminderSubtitle\(\)\)/);
  // classic 空态 = 纯文本, 无 padding 包裹
  const empty = content.slice(content.indexOf('table_reminder_empty'));
  assert.ok(!empty.slice(0, 300).includes('.padding({ top: 8'), 'classic 空态不得加 v8 padding');
});

test('TR-H3 行集: embedded 行 showTopSeparator 恒 true + Role.Switch + 无箭头; classic 行不再卡里套卡 (kt:222-243/194-216)', () => {
  const rowsStart = reminder.indexOf('TableReminderRows(embeddedInGroup: boolean) {');
  const rows = reminder.slice(rowsStart, reminder.indexOf('TableReminderEmptyText() {', rowsStart));
  assert.match(rows, /showTopSeparator: true,/);
  assert.match(rows, /showDisclosure: 0,/);
  assert.match(rows, /interactionRole: AccessibilityRoleType\.SWITCH/);
  assert.match(rows, /toggleableState: table\.reminderEnabled \? 2 : 1/);
  // 卡面、圆角与左右内距由外层 SettingsCard 提供, 行只留上下内距与最小高
  assert.doesNotMatch(rows, /borderRadius|backgroundColor|SettingsLayout\.cardInset/);
  assert.match(rows, /\.padding\(\{ top: SettingsLayout\.rowInset, bottom: SettingsLayout\.rowInset \}\)/);
  assert.match(rows, /\.constraintSize\(\{ minHeight: SettingsLayout\.minRowHeight \}\)/);
  assert.match(rows, /Row\(\{ space: 12 \}\)/);
  assert.match(rows, /\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
  // Glasmio 空态容器 h16 v12
  assert.match(rows, /horizontalInset: 16,\s*\n\s*verticalInset: 12,/);
});

test('TR-H4 Switch onCheckedChange=null 等价: hitTest None + 整行点击 + pending 拦截 (kt:200-215)', () => {
  const sw = reminder.slice(reminder.indexOf('TableReminderSwitch($$: TableSwitchParams) {'));
  assert.match(sw, /Toggle\(\{ type: ToggleType\.Switch, isOn: \$\$\.table\.reminderEnabled \}\)/);
  assert.match(sw, /\.hitTestBehavior\(HitTestMode\.None\)/);
  assert.match(sw, /\.enabled\(!this\.isTablePending\(\$\$\.table\)\)/);
  assert.match(reminder, /this\.toggleTableReminder\(table, !table\.reminderEnabled\)/);
});

test('TR-H6 提醒课表读口径: observeReminderTables 折入 scope (VM.kt:73, Repo.kt:114)', () => {
  assert.match(repository, /observeReminderTables\(onChange: \(tables: TimeTableEntity\[\]\) => void\): \(\) => void/);
  assert.match(repository, /resolveReminderTableScope\(tables, selectedId === null \? -1 : selectedId\)/);
});

test('TR-H7 scope 选中口径 = AppPrefs.getCurrentTableId(非 WidgetTableResolver 启发式) (Repo.kt:118-119)', () => {
  const reminderFns = repository.slice(repository.indexOf('async getReminderTables()'), repository.indexOf('async setTableReminderEnabled'));
  assert.match(reminderFns, /getCurrentTableIdWithoutContext\(\)/);
  assert.ok(!reminderFns.includes('WidgetTableResolver'), '提醒域选中口径不得走小组件启发式');
  const write = repository.slice(repository.indexOf('async setTableReminderEnabled'), repository.indexOf('async setTableReminderEnabled') + 2600);
  assert.match(write, /getCurrentTableIdWithoutContext\(\)/);
  assert.ok(!write.includes('WidgetTableResolver'));
});

test('TR-H8 setTableReminderEnabled 读-判-冻结-写单事务, 失败回滚 (Repo.kt:311-326)', () => {
  const write = repository.slice(repository.indexOf('async setTableReminderEnabled'), repository.indexOf('async setTableReminderEnabled') + 2600);
  assert.match(write, /runInTransaction<boolean>/);
  const txAt = write.indexOf('runInTransaction<boolean>');
  assert.ok(txAt < write.indexOf('await this.tableDao.getAll()'), '读库必须在事务内');
  assert.ok(txAt < write.indexOf('await this.captureForUndo()'));
  assert.ok(txAt < write.indexOf('await this.tableDao.setReminderEnabled(id, enabled)'));
  assert.match(write, /return \(await this\.tableDao\.setReminderEnabled\(id, enabled\)\) > 0;/);
});

test('TR-H9 SettingsCard 双分支 = Glasmio GroupedList+PreferenceEntry(26 经 GroupedList) / Material large16; FlatCard 圆角 26/16 (SettingsCards.kt:91-152)', () => {
  const card = cards.slice(cards.indexOf('export struct SettingsCard'), cards.indexOf('export struct SettingsFlatCard'));
  assert.match(card, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
  // Glasmio 分支 (kt:91-119): SettingsGroupedList { SettingsPreferenceEntry(trailing chevron, sep=false); 裸 Column content }
  assert.match(card, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\) \{\s*SettingsGroupedList\(\) \{\s*SettingsPreferenceEntry\(\{/);
  assert.match(card, /showTopSeparator: false/);
  assert.match(card, /AccordionGlassChevron/);
  // Material 分支: large16, 内容只有左右 cardInset, 上下内距由行自己提供
  assert.match(card, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(card, /this\.content\(\)\s*\}\s*\.width\('100%'\)\s*\.alignItems\(HorizontalAlign\.Start\)\s*\.padding\(\{\s*left: SettingsLayout\.cardInset,\s*right: SettingsLayout\.cardInset\s*\}\)/);
  // Glasmio 26 圆角由 SettingsGroupedList 承载 (SettingsLayout groupShape Glasmio=26)
  const layoutSrc = read('entry/src/main/ets/components/SettingsLayout.ets');
  const list = layoutSrc.slice(layoutSrc.indexOf('export struct SettingsGroupedList'), layoutSrc.indexOf('export struct SettingsGroupedRowSurface'));
  assert.match(list, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS\s*\n\s*\? SettingsLayout\.liquidGlassGroupShapeRadius\(\) : SettingsLayout\.groupShapeRadius\(\)/);
  const flat = cards.slice(cards.indexOf('export struct SettingsFlatCard'));
  // FlatCard 双分支 (kt:170-243): Glasmio → GroupedList(allowOverflow)+PreferenceEntry(content 选项集);
  // Material → large16 + cardInset v12
  assert.match(flat, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\) \{[\s\S]{0,200}SettingsGroupedList\(\{ allowOverflow: this\.hasOptions\(\) \}\)/);
  assert.match(flat, /hasContent: this\.hasOptions\(\)/);
  assert.match(flat, /GlassFlatChoices/);
  assert.match(flat, /\.borderRadius\(SleepyShapes\.large\)/);
  // 切换栏由 SettingsChoiceControl 承载, 卡内默认 Highest
  assert.match(flat, /SettingsChoiceControl\(\{/);
  assert.doesNotMatch(flat, /onPage: true/);
  assert.match(cards, /containerHighest: !this\.onPage/);
  // kt 真源同构
  const ktCards = kt(`${KT_UI}/component/SettingsCards.kt`);
  assert.match(ktCards, /val cardShape = if \(isLiquidGlass\) SleepyTheme\.glassCardShape else SleepyTheme\.shapes\.large/);
  assert.match(ktCards, /if \(SettingsLayout\.isGlasmioSettings\) \{\s*val stateDescription/);
});

test('TR-H10 SubDivider: Glasmio 后接列表行时不画, 后接其他内容仍画 separatorColor', () => {
  const sub = reminder.slice(reminder.indexOf('@Builder SubDivider(beforeListRow: boolean)'));
  assert.match(sub, /if \(!\(this\.glasmioSettings\(\) && beforeListRow\)\)/);
  assert.match(sub, /this\.glasmioSettings\(\)\s*\? SettingsLayout\.separatorColor\(this\.isDark\) : withAlpha\(colors\(this\.isDark\)\.outline, 0\.3\)/);
  // 课前卡里三处后接输入行、形态切换和流体云多选, 其余三处后接列表行
  assert.equal((reminder.match(/this\.SubDivider\(false\);/g) ?? []).length, 3);
  assert.equal((reminder.match(/this\.SubDivider\(true\);/g) ?? []).length, 3);
  const ktReminder = kt(`${KT_UI}/screen/mine/ReminderScreen.kt`);
  const ktSub = ktReminder.slice(ktReminder.indexOf('private fun SubDivider('));
  assert.match(ktSub, /if \(glass && beforeListRow\) return/);
  assert.match(ktSub, /color = if \(glass\) SettingsLayout\.separatorColor\(\)/);
  assert.equal((ktReminder.match(/SubDivider\(beforeListRow = false\)/g) ?? []).length, 3);
});

test('TR-H11 dockTheme 初值回退链 = ui_style → dock_theme → classic (AppPrefs.kt:426-431)', () => {
  // ReminderPage 用 @StorageProp; 值由 MainPage 底栏(PillNavigationBar
  // aboutToAppear readPref(KEY_UI_STYLE, readPref(KEY_DOCK_THEME))) 同步进 AppStorage,
  // 与 Android getUiStyle 的 contains(KEY_UI_STYLE)?KEY_UI_STYLE:KEY_DOCK_THEME 一致。
  const pill = read('entry/src/main/ets/components/PillNavigationBar.ets');
  assert.match(pill, /readPref<string>\(this\.getUIContext\(\)\.getHostContext\(\)!, KEY_UI_STYLE, readPref<string>\(this\.getUIContext\(\)\.getHostContext\(\)!, KEY_DOCK_THEME, DOCK_THEME_CLASSIC\)\)/);
  const ktPrefs = kt('app/src/main/java/com/lingion/sleepy/util/AppPrefs.kt');
  assert.match(ktPrefs, /val key = if \(prefs\.contains\(KEY_UI_STYLE\)\) KEY_UI_STYLE else KEY_DOCK_THEME/);
});

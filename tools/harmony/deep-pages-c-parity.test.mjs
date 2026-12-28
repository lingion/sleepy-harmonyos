// deep_pages_c 域契约 (2026-12-12): ReminderPage / DailyAgendaPage ↔ Android b356e2349。
// Android 真源证据 (worktree /tmp/parity/android-main @ b356e2349):
//   ReminderScreen.kt:585(总开关行无min52) / 620-632(权限 attention) / 691-714(分钟输入) /
//   735-754(形态 tab) / 756-775(fluid 标题+实验胶囊 labelSmall 11 + primary 12%) /
//   796-819(字段 hint=title 在上+tonal 值面) / 830-905(测试分裂按钮 tonal/primary) /
//   906-996(vendor/promoted 诊断+去设置) / 1049-1081(时间行 bodyLarge16) /
//   1090-1126(假期规则 headingStyle+inactive padding4) / 1180-1186(高级入口 tonal) /
//   1287-1343(单选择器双目标) / 1347-1374(TimeRow) / 1500-1506(SubDivider hairline0.3) /
//   1509-1564(ReliabilityCard loading 门+44 行高+点击直达);
//   BackgroundReliabilitySnapshot.kt:17-21(transport 三态) / BackgroundReliabilityProbe.kt:68-73(widgetBound);
//   TableReminderScreen.kt:76-108(PendingWrite target/returned+回声对账) / 200-215(整行 toggleable, Switch onCheckedChange=null);
//   ScheduleRepository.kt:114-119(observeReminderTables 折入 scope, selected=AppPrefs.getCurrentTableId);
//   DailyAgendaActivity.kt:83-91(repeatOnLifecycle STARTED 重读) / 101-147(列表结构与文案);
//   DailyScheduleSummary.kt:25-31(customTime 解析失败→null 不回退节次);
//   DailyAgenda.kt:44-49(end 计算 ownTime→parse(endTime), 否则 endNode)。
// 红绿: PARITY_SRC_DIR 指向 git show HEAD 导出树时本文件红, 工作树绿。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';
import vm from 'node:vm';
import ts from 'typescript';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const root = process.env.PARITY_SRC_DIR ?? repoRoot;
const read = (p) => readFileSync(join(root, p), 'utf8');

const reminder = read('entry/src/main/ets/pages/ReminderPage.ets');
const agenda = read('entry/src/main/ets/pages/DailyAgendaPage.ets');

// ═══════════ ReminderPage ↔ ReminderScreen.kt ═══════════

test('RC1 可靠性探测真实化: 代理提醒发布能力 + 已发布卡片数, 不再恒 null (Probe.kt:24-73)', () => {
  const fn = reminder.match(/private async refreshReliability\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /reminderAgentManager\.getValidReminders\(\)/);
  assert.match(fn, /if \(published\.length > 0\) \{\s*schedulerAvailable = true;/);
  assert.match(fn, /formProvider\.getPublishedRunningFormInfos\(\)/);
  assert.match(fn, /widgetBound = forms\.length > 0/);
  // 旧版恒 null 的假降级禁止回潮
  assert.doesNotMatch(fn, /schedulerAvailable: null/);
  assert.doesNotMatch(fn, /widgetBound: null/);
  assert.match(reminder, /import reminderAgentManager from '@ohos\.reminderAgentManager'/);
  assert.match(reminder, /import \{ formInfo, formProvider \} from '@kit\.FormKit'/);
});

test('RC2 transport 文案三态: 权限缺失/降级→degraded, 发布成功→ready (Snapshot.kt:17-21, kt:1529-1534)', () => {
  const fn = reminder.match(/private reminderTransportText\(\): string \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /notificationPermission === false \|\|\s*\n?\s*this\.reliability\.schedulerAvailable === false/);
  assert.match(fn, /reminder_reliability_degraded/);
  assert.match(fn, /schedulerAvailable === true/);
  assert.match(fn, /reminder_reliability_ready/);
  // 旧版 null→degraded 的误报禁止回潮
  assert.doesNotMatch(fn, /schedulerAvailable === null\s*\n?\s*\? rm\.getStringByNameSync\('reminder_reliability_degraded'\)/);
});

test('RC3 可靠性卡 loading 门 + 缺失行点击直达 (kt:1516-1553)', () => {
  // 2026-12-13 卡壳统一 ReminderCard(双分支)后, 区块 = 标记到闭包 "});" (RU-H1/H2 锁壳)
  const card = reminder.slice(reminder.indexOf('// ── 后台可靠性卡 ──'), reminder.indexOf('/** IconBox 图标体'));
  assert.ok(card.length > 0);
  assert.match(card, /if \(!this\.reliabilityLoaded\)/);
  assert.match(card, /app\.string\.loading/);
  // 状态行只占文字高度, 点按范围用不占版面的 responseRegion 外扩
  assert.doesNotMatch(card, /schedulerAvailable === false \? 48 : 0/);
  // 相邻两行向外各扩 12, 相向各扩 2 (行距 4 的一半), 点按区不重叠
  const regions = [...card.matchAll(/responseRegion\(\[\{ x: 0, y: 0, width: '100%', height: '100%' \}, \{ x: 0, y: -(\d+), width: '100%', height: \1 \}, \{ x: 0, y: '100%', width: '100%', height: (\d+) \}\]\)/g)]
    .map((m) => [Number(m[1]), Number(m[2])]);
  assert.deepEqual(regions, [[12, 2], [2, 12]]);
  assert.match(card, /this\.openVendorSettings\(\)/);
  assert.match(reminder, /@State reliabilityLoaded: boolean = false/);
  assert.match(reminder, /this\.reliabilityLoaded = true/);
  // widget 行不再按"不适用"渲染 — 现在有真值
  assert.doesNotMatch(card, /'reminder_reliability_widget', this\.reliability\.widgetBound, true/);
});

test('RC4 回前台对账+偏好回读+诊断刷新 (kt:308-321 ON_RESUME)', () => {
  const fn = reminder.match(/onPageShow\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /isLiveCardCasting\(\)/);
  assert.match(fn, /this\.readPrefs\(\)/);
  assert.match(fn, /this\.refreshReliability\(\)/);
});

test('RC5 每表开关 = PendingWrite(target,returned) + 回声对账 + scope 折入展示 (VM.kt:76-108, Repo.kt:114)', () => {
  assert.match(reminder, /class PendingTableWrite \{\s*\n\s*target: boolean = false;\s*\n\s*returned: boolean = false;/);
  assert.match(reminder, /@State pendingWrites: Map<number, PendingTableWrite>/);
  const ack = reminder.match(/private acknowledgeObservedTables\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(ack.length > 0);
  assert.match(ack, /!request\.returned \|\| table\.reminderEnabled !== request\.target/);
  const load = reminder.match(/private async loadSettings\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(load, /resolveReminderTableScope\(raw, selectedId === null \? -1 : selectedId\)/);
  assert.match(load, /getCurrentTableId\(getContext\(this\)\)/);
  // 行值 = 折入 scope 后的 reminderEnabled, 整行才是点击面 (kt:200-215)
  assert.match(reminder, /Toggle\(\{ type: ToggleType\.Switch, isOn: \$\$\.table\.reminderEnabled \}\)/);
  assert.match(reminder, /this\.toggleTableReminder\(table, !table\.reminderEnabled\)/);
  assert.doesNotMatch(reminder, /effectiveTableEnabled/);
  assert.doesNotMatch(reminder, /pendingTableWrites/);
});

test('RC6 单选择器双目标: openDailyTimePicker(target), 今日兜底7 明日兜底22 (kt:1287-1298)', () => {
  assert.match(reminder, /enum DailyReminderTimeTarget \{\s*\n\s*Today = 0,\s*\n\s*Tomorrow = 1/);
  const fn = reminder.match(/private openDailyTimePicker\(target: DailyReminderTimeTarget\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /target === DailyReminderTimeTarget\.Today \? 7 : 22/);
  // 2026-12-13 弹窗换自绘 MaterialTimePickerDialog (24h 恒真由表盘移植承载)
  assert.ok(!fn.includes('TimePickerDialog.show'), '系统时间弹窗必须移除');
  assert.match(fn, /new CustomDialogController\(\{/);
  // 2026-12-17 AGC 复审: builder 必须直接是 @CustomDialog 组件调用 (agc-runtime-contract C1) —
  // this.DailyTimeBuilder() 会在构造控制器时当场执行并得到 undefined, 弹窗永远打不开
  assert.match(fn, /builder: MaterialTimePickerDialog\(\{/);
  assert.doesNotMatch(fn, /builder: this\./);
  const builder = fn;
  assert.match(builder, /MaterialTimePickerDialog\(\{/);
  assert.match(builder, /titleKey: 'reminder_pick_time'/);
  assert.match(builder, /confirmKey: 'action_confirm'/);
  assert.match(builder, /dismissKey: 'action_cancel'/);
  assert.match(builder, /AppPrefs\.setDailyReminderTime\(newTime\)/);
  assert.match(builder, /ReminderPrefs\.setTomorrowReminderTime\(newTime\)/);
  assert.match(builder, /this\.applyNotifications\(\);/);
  assert.match(reminder, /this\.openDailyTimePicker\(DailyReminderTimeTarget\.Today\)/);
  assert.match(reminder, /this\.openDailyTimePicker\(DailyReminderTimeTarget\.Tomorrow\)/);
  assert.doesNotMatch(reminder, /openTomorrowTimePicker/);
});

test('RC7 时间行 labelLarge14+Medium; 分钟输入 120 宽 min56 Highest medium12 (kt:1368-1372, 691-714)', () => {
  // 2026-12-13 时间行改 ReminderTimeRow 委托(双分支); Material 值面 labelLarge Medium primary 在 builder 内
  assert.match(reminder, /this\.ReminderTimeRow\(\{ label: \$r\('app\.string\.reminder_daily_time_label'\), time: this\.dailyTime,/);
  assert.match(reminder, /this\.ReminderTimeRow\(\{ label: \$r\('app\.string\.reminder_tomorrow_time_label'\), time: this\.tomorrowTime,/);
  assert.match(reminder, /Text\(\$\$\.time\)\.fontSize\(SleepyTypography\.labelLarge\.fontSize\)\.fontWeight\(FontWeight\.Medium\)\.fontColor\(colors\(this\.isDark\)\.primary\)/);
  assert.doesNotMatch(reminder, /Text\(this\.dailyTime\)\.fontSize\(15\)/);
  assert.match(reminder, /\.width\(120\)\s*\n\s*\.constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(reminder, /this\.onMinutesInput\(value\)/);
  const commit = reminder.match(/private scheduleMinutesCommit\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(commit, /Math\.max\(1, Math\.min\(999, raw\)\)/);
  assert.match(commit, /\}, 500\)/);
});

test('RC8 实验胶囊 labelSmall11 + primary12% 底; fluid 标题 itemStyle 常规 (kt:756-775)', () => {
  assert.match(reminder, /reminder_experimental_tag'\)\)\.fontSize\(11\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(reminder, /withAlpha\(colors\(this\.isDark\)\.primary, 0\.12\)/);
  assert.doesNotMatch(reminder, /reminder_experimental_tag'\)\)\.fontSize\(10\)/);
  assert.match(reminder, /reminder_fluid_title'\)\)\s*\.fontSize\(SettingsLayout\.itemStyle\.fontSize\)\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
});

test('RC9 字段选择: hint 作 title 在上 + tonal 值面 (SingleChoiceDropdown.kt:147-210)', () => {
  const fluid = reminder.match(/if \(this\.fluidEnabled\) \{[\s\S]*?\n                \}/)?.[0] ?? '';
  assert.ok(fluid.length > 0);
  const hintAt = fluid.indexOf('reminder_fluid_fields_hint');
  const selectAt = fluid.indexOf('Select(this.fluidFieldOptions())');
  assert.ok(hintAt > 0 && selectAt > hintAt, 'hint(title) 必须在 Select 之前');
  assert.match(fluid, /\.backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
  assert.match(fluid, /reminder_fluid_note/);
});

test('RC15 能力摘要 capLabel: 权限缺失→notification_required, 否则 unknown (Adapters.kt:79-88, kt:936-943)', () => {
  const fluid = reminder.match(/if \(this\.fluidEnabled\) \{[\s\S]*?\n                \}/)?.[0] ?? '';
  assert.ok(fluid.length > 0);
  assert.match(fluid, /this\.reliability\.notificationPermission === false\s*\n?\s*\? \$r\('app\.string\.reminder_fluid_status_notification_required'\)\s*\n?\s*: \$r\('app\.string\.reminder_fluid_status_unknown'\)/);
  const capAt = fluid.indexOf('reminder_fluid_status_unknown');
  const goAt = fluid.indexOf('reminder_fluid_go_to_settings');
  assert.ok(capAt > 0 && goAt > capAt, 'capLabel 在去设置按钮之前 (kt:938→991)');
});

test('RC16 形态 tab 容器降一级 Highest + 闸门弹窗用 gate_go_settings 独立键 (kt:753/1244)', () => {
  // 切换栏统一走 SettingsChoiceControl: 卡内默认降一级 Highest, 仅 onPage 放在页面底色上
  assert.match(reminder, /SettingsChoiceControl\(\{\s*labels: this\.modeLabels\(\)/);
  const choice = readFileSync(new URL('../../entry/src/main/ets/components/SettingsCards.ets', import.meta.url), 'utf8');
  assert.match(choice, /containerHighest: !this\.onPage/);
  const gate = reminder.match(/FluidGateDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(gate, /reminder_fluid_gate_go_settings/);
  assert.doesNotMatch(gate, /reminder_fluid_go_to_settings/);
});

// 2026-12-13 修正: SleepyGlassActionButton Material 档非 48 高 — GlasmioChromeBridge.kt:458-499
// 走 FilledTonalButton/Button 默认 (ButtonDefaults.MinHeight=40, ContentPadding h24v8,
// shape=Buttons.shape=large16), kt 调用点无 heightIn(48)。旧断言 48 是错误基线, 已按
// javap 实证 (/tmp/parity/m3rc MinHeight=40) 与 OccurrenceEditorSheet 同口径改为 min40。
test('RC10 测试按钮: 未投=tonal, 投中=左tonal禁用+右primary, min40 h24v8 large16 (kt:830-905)', () => {
  const fluid = reminder.match(/if \(this\.fluidTesting\) \{[\s\S]*?\} else \{[\s\S]*?\n                    \}/)?.[0] ?? '';
  assert.ok(fluid.length > 0);
  assert.match(fluid, /reminder_fluid_test_status_casting/);
  assert.match(fluid, /\.enabled\(false\)/);
  assert.match(fluid, /reminder_fluid_test_stop_button/);
  assert.match(fluid, /reminder_fluid_test_button/);
  assert.equal((fluid.match(/\.constraintSize\(\{ minHeight: 40 \}\)\.borderRadius\(SleepyShapes\.large\)/g) ?? []).length, 3);
  assert.equal((fluid.match(/\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/g) ?? []).length, 3);
  assert.doesNotMatch(fluid, /\.height\(48\)/);
  assert.equal((fluid.match(/\.backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/g) ?? []).length, 2);
  assert.match(fluid, /Row\(\{ space: 8 \}\)/);
});

test('RC11 诊断块门控 + 去设置入口 + promoted 缺失 primary (kt:906-996)', () => {
  const fluid = reminder.match(/if \(this\.fluidEnabled\) \{[\s\S]*?\n                \}/)?.[0] ?? '';
  assert.match(fluid, /if \(this\.reliabilityLoaded\) \{/);
  assert.match(fluid, /reminder_reliability_vendor/);
  assert.match(fluid, /reminder_reliability_promoted/);
  assert.match(fluid, /promotedAvailable === false\s*\n?\s*\? colors\(this\.isDark\)\.primary/);
  assert.match(fluid, /reminder_fluid_go_to_settings/);
  assert.doesNotMatch(fluid, /constraintSize\(\{ minHeight: 48 \}\)/);
  // 12 号字单行约 16 高, 上下各扩 16 后不小于 48
  assert.match(fluid, /responseRegion\(\[\{ x: 0, y: 0, width: '100%', height: '100%' \}, \{ x: 0, y: -16, width: '100%', height: 16 \}, \{ x: 0, y: '100%', width: '100%', height: 16 \}\]\)/);
});

test('RC12 假期规则卡: itemStyle token + 单句说明 + 高级入口 tonal48 无 tableId:0 (kt:1090-1186)', () => {
  // 2026-12-13 卡壳统一 ReminderCard 后区块截到闭包; 标题两种风格同为常规
  const card = reminder.slice(reminder.indexOf('// ── 假期规则卡 ──'), reminder.indexOf('reminder_class_dnd_title'));
  assert.ok(card.length > 0);
  assert.match(card, /SettingsLayout\.itemStyle\.fontSize/);
  assert.match(card, /\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
  assert.doesNotMatch(card, /\.fontSize\(15\)\.fontWeight\(FontWeight\.Bold\)/);
  // 同卡一句说明只出现一次
  assert.doesNotMatch(card, /reminder_date_rules_(inactive|advanced_subtitle)/);
  // SleepyGlassActionButton Material 档 min40 (kt:1180-1186 无 heightIn), 上下各留行内距 (lingion/sleepy#574)
  assert.match(card, /reminder_date_rules_advanced_button'\)\)[\s\S]*?\.width\('100%'\)\.constraintSize\(\{ minHeight: 40 \}\)\.margin\(\{ top: SettingsLayout\.rowInset, bottom: SettingsLayout\.rowInset \}\)/);
  assert.match(card, /\.backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
  assert.match(card, /router\.pushUrl\(\{ url: 'pages\/HolidaySettingsPage' \}\)/);
  assert.doesNotMatch(card, /tableId: 0/);
});

test('RC13 总开关行无 min52, 课前/每日行 min52; attention 按钮 min40 Material 档 (kt:585/642/1006/622)', () => {
  assert.match(reminder, /this\.SwitchRow\(\{ icon: 'bell'[\s\S]*?\}, minRowHeight: 0 \}\);/);
  assert.match(reminder, /\$\$\.minRowHeight \?\? 52/);
  const attention = reminder.match(/settings_reminder_permissions_attention'\)\)[\s\S]*?scrollEdge/)?.[0] ?? '';
  // kt:622-631 SleepyGlassActionButton(tonal, fillMaxWidth) 无 heightIn → Material min40
  assert.match(attention, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(attention, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.doesNotMatch(attention, /\.height\(48\)/);
});

test('RC14 SubDivider = 1vp + outline30%; 页面内容 top16 (kt:1500-1506, 574-579)', () => {
  assert.match(reminder, /@Builder SubDivider\(beforeListRow: boolean\) \{\s*\n[\s\S]*?\.height\(1\)\s*\n?\s*\.backgroundColor\(this\.glasmioSettings\(\)\s*\? SettingsLayout\.separatorColor\(this\.isDark\) : withAlpha\(colors\(this\.isDark\)\.outline, 0\.3\)\)/);
  assert.doesNotMatch(reminder, /opacity\(0\.15\)/);
  assert.match(reminder, /\.padding\(\{ left: 16, right: 16, top: 16, bottom: 16 \}\)/);
});

// ═══════════ DailyAgendaPage ↔ DailyAgendaActivity.kt + today/ ═══════════

test('DA1 深链参数: agenda_date 键 + yyyy-MM-dd 严格解析 + 非法退页 (Route.kt:7-11, Activity:66-68)', () => {
  assert.match(agenda, /export const AGENDA_EXTRA_DATE: string = 'agenda_date'/);
  assert.match(agenda, /\^\(\\\\d\{4\}\)-\(\\\\d\{2\}\)-\(\\\\d\{2\}\)\$/);
  assert.match(agenda, /this\.invalidDate = true;\s*\n\s*this\.getUIContext\(\)\.getRouter\(\)\.back\(\)/);
});

test('DA2 回前台重读: repeatOnLifecycle(STARTED) 等价 onPageShow→refresh (Activity:83-91)', () => {
  assert.match(agenda, /private firstShowConsumed: boolean = false/);
  const fn = agenda.match(/onPageShow\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /if \(!this\.firstShowConsumed \|\| this\.invalidDate \|\| this\.repo === null\)/);
  assert.match(fn, /this\.refresh\(\)/);
  assert.match(agenda, /this\.firstShowConsumed = true/);
});

test('DA3 列表结构: 日期头→failed/loading/empty/count 分支→卡片→底部16 (Activity:101-147)', () => {
  const body = agenda.match(/PageBody\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(body.length > 0);
  const order = ['fullLocalizedDate', 'this.failed', 'agenda_load_error', 'retryable: true',
    'this.agenda === null', 'app.string.loading', 'items.length === 0', 'agenda_empty',
    'agenda_count', 'this.AgendaCard(item)', 'Blank().height(16)'];
  let last = -1;
  for (const token of order) {
    const at = body.indexOf(token);
    assert.ok(at > last, `${token} 顺序错位`);
    last = at;
  }
  assert.match(body, /Column\(\{ space: 12 \}\)/);
});

test('DA4 卡片四行: time(primary labelLarge14)→课名(titleMedium16)→教室(bodyMedium14)→来源(bodySmall12) (Activity:127-142)', () => {
  const card = agenda.match(/AgendaCard\(item: AgendaItem\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(card.length > 0);
  assert.match(card, /Column\(\{ space: 4 \}\)/);
  assert.match(card, /timeText[\s\S]*?\.fontSize\(14\)\s*\n\s*\.fontWeight\(FontWeight\.Medium\)\s*\n\s*\.fontColor\(colors\(this\.isDark\)\.primary\)/);
  assert.match(card, /Text\(item\.courseName\)\s*\n\s*\.fontSize\(16\)/);
  assert.match(card, /notif_room_unknown/);
  assert.match(card, /sourceNames[\s\S]*?\.fontSize\(12\)/);
  assert.match(card, /\.padding\(16\)\s*\n\s*\.borderRadius\(16\)\s*\n\s*\.backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\)/);
});

test('DA5 行为锁: customTime 解析失败→null 不回退节次; H:mm 归一; 非法钟点拒收 (Summary.kt:25-31, Agenda.kt:44-49)', () => {
  const head = agenda.slice(0, agenda.indexOf('@Entry'));
  assert.ok(head.length > 0);
  const js = ts.transpileModule(head, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const exportsObj = {};
  class CourseStub {
    constructor(init) { Object.assign(this, { courseName: '', room: '', teacher: '', startNode: 1, step: 1, ownTime: false, startTime: '', endTime: '' }, init); }
  }
  class TableStub {
    constructor(init) { Object.assign(this, { id: 1, name: '表', startDate: '2026-09-07', maxWeek: 20, timeJson: '[]', reminderEnabled: true, reminderOverride: null, periodTableId: null, isDefault: true }, init); }
  }
  vm.runInNewContext(js, {
    exports: exportsObj,
    require: (name) => {
      if (name.includes('ScheduleData')) {
        return { CourseEntity: CourseStub, TimeTableEntity: TableStub, NodeTime: class {}, parseNodes: (json) => JSON.parse(json) };
      }
      if (name.includes('HolidayTransferOps')) {
        return { HolidayTransferOps: { coursesForDate: () => [] } };
      }
      return {};
    },
    console
  });
  const norm = exportsObj.normalizeAgendaClock;
  assert.equal(typeof norm, 'function');
  assert.equal(norm('8:05'), '08:05');
  assert.equal(norm(' 09:30 '), '09:30');
  assert.equal(norm('24:00'), null);
  assert.equal(norm('08:60'), null);
  assert.equal(norm('8:5'), null);
  assert.equal(norm('abc'), null);
  assert.equal(norm(''), null);

  // buildAgenda 合并语义: 同课不同表合并, 同表不合并, 时间不完整不合并
  const build = exportsObj.buildAgenda;
  const mk = (tableId, start, end, extra = {}) => {
    const s = new exportsObj.AgendaSource();
    s.table = new TableStub({ id: tableId, name: `表${tableId}` });
    s.course = new CourseStub({ courseName: '高数', room: 'A101', teacher: '张', ...extra });
    s.startTime = start; s.endTime = end;
    return s;
  };
  let a = build([mk(1, '08:00', '09:40'), mk(2, '08:00', '09:40')]);
  assert.equal(a.items.length, 1);
  assert.equal(a.tableCount, 2);
  assert.equal(a.items[0].sources.length, 2);
  a = build([mk(1, '08:00', '09:40'), mk(1, '08:00', '09:40')]);
  assert.equal(a.items.length, 2, '同表重复课不合并');
  a = build([mk(1, '08:00', null), mk(2, '08:00', null)]);
  assert.equal(a.items.length, 2, '无结束时间不可判同课');
  a = build([mk(1, null, null), mk(2, '08:00', '09:40')]);
  assert.equal(a.items.length, 2);
  // timeText: start–end / 仅 start / 待定
  const item = a.items[1];
  assert.equal(item.timeText('时间待定'), '08:00–09:40');
  assert.equal(a.items[0].timeText('时间待定'), '时间待定');
  // sourceNames: " · " 连接 + 未命名兜底
  const merged = build([mk(1, '08:00', '09:40'), mk(2, '08:00', '09:40')]).items[0];
  assert.equal(merged.sourceNames('未命名课表'), '表1 · 表2');
});

test('DA6 课行时间取值源码锁: customTime 非空解析失败不回退节次表 (Summary.kt:25-31)', () => {
  const load = agenda.match(/private async loadAgenda\(target: Date\): Promise<Agenda> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(load.length > 0);
  assert.match(load, /const customTime: string = course\.ownTime \? course\.startTime\.trim\(\) : ''/);
  assert.match(load, /if \(customTime !== ''\) \{\s*\n\s*start = normalizeAgendaClock\(customTime\);\s*\n\s*\} else \{/);
  assert.match(load, /end = normalizeAgendaClock\(course\.endTime\)/);
  // 旧版"原样透传 trim 字符串"禁止回潮
  assert.doesNotMatch(load, /start = course\.startTime\.trim\(\);/);
  assert.doesNotMatch(load, /end = course\.endTime\.trim\(\);/);
});

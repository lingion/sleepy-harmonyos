/**
 * 设置域「代码看着对、真机上不对」回归锁。
 * 纯逻辑部分用 TypeScript 转译后真正执行 .ets 源码; 界面部分锁源码结构。
 * SETTINGS_AUDIT_ROOT 可指向另一份源码副本, 用来在修复前的版本上确认本文件会失败。
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';
import { scan } from './column-align-scan.mjs';

const here = new URL('../../', import.meta.url).pathname;
const ROOT = (process.env.SETTINGS_AUDIT_ROOT ?? here).replace(/\/$/, '');
const require = createRequire(path.join(here, 'package.json'));
const ts = require('typescript');
const ETS = 'entry/src/main/ets/';
const read = (p) => fs.readFileSync(path.join(ROOT, ETS, p), 'utf8');
/** 去掉整行注释, 避免说明文字里的旧写法被当成代码 */
const code = (p) => read(p).split('\n').filter((l) => !/^\s*(\/\/|\*|\/\*)/.test(l)).join('\n');

globalThis.ObservedV2 ??= (target) => target;
globalThis.Trace ??= () => {};
if (globalThis.AppStorage === undefined) {
  const store = new Map();
  globalThis.AppStorage = {
    setOrCreate: (k, v) => { store.set(k, v); }, get: (k) => store.get(k),
    set: (k, v) => { store.set(k, v); return true; }, has: (k) => store.has(k), delete: (k) => store.delete(k),
  };
}
globalThis.$r ??= (id) => ({ id });

/** 磁盘与进程内缓存分开的偏好替身: 取过一次的文件之后只读缓存, 与系统行为一致 */
function makePrefs() {
  const disk = new Map();
  const cache = new Map();
  return {
    disk,
    getPreferencesSync(_c, { name }) {
      if (!cache.has(name)) cache.set(name, new Map(disk.get(name) ?? []));
      const map = cache.get(name);
      const flush = () => { disk.set(name, new Map(map)); };
      return {
        getSync: (k, d) => (map.has(k) ? map.get(k) : d), putSync: (k, v) => { map.set(k, v); },
        hasSync: (k) => map.has(k), deleteSync: (k) => { map.delete(k); },
        getAllSync: () => Object.fromEntries(map), flush: async () => flush(), flushSync: flush, on() {}, off() {},
      };
    },
    removePreferencesFromCacheSync(_c, options) { cache.delete(options.name); },
  };
}

function setup({ failCode = 0 } = {}) {
  const prefs = makePrefs();
  const state = { live: new Map(), requests: [], nextId: 1, running: 0, overlap: false };
  const agent = {
    ReminderType: { REMINDER_TYPE_TIMER: 0, REMINDER_TYPE_CALENDAR: 1, REMINDER_TYPE_ALARM: 2 },
    async publishReminder(request) {
      if (failCode) { const e = new Error('inject'); e.code = failCode; throw e; }
      await new Promise((r) => setImmediate(r));
      const id = state.nextId++;
      state.requests.push(request); state.live.set(id, request);
      return id;
    },
    async cancelReminder(id) { await new Promise((r) => setImmediate(r)); state.live.delete(id); },
    async getValidReminders() { return [...state.live.values()]; },
    async getAllValidReminders() { return [...state.live].map(([reminderId, reminderReq]) => ({ reminderId, reminderReq })); },
  };
  const stubs = {
    '@kit.ArkData': { preferences: prefs },
    '@kit.AbilityKit': { ConfigurationConstant: { ColorMode: { COLOR_MODE_NOT_SET: -1, COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1 } } },
    '@kit.BasicServicesKit': { deviceInfo: { sdkApiVersion: 21 } },
    '@kit.NetworkKit': { http: { RequestMethod: { GET: 0 }, HttpDataType: { STRING: 0 },
      createHttp: () => ({ request: async () => { throw new Error('offline'); }, destroy() {} }) } },
    '@kit.CalendarKit': { calendarManager: {} }, '@kit.CryptoArchitectureKit': { cryptoFramework: {} },
    '@kit.ArkTS': { util: {} }, '@kit.ArkUI': {}, '@kit.FormKit': { formProvider: {}, formBindingData: {}, formInfo: {} },
    '@kit.PerformanceAnalysisKit': { hilog: { info() {}, warn() {}, error() {} } },
    '@ohos.reminderAgentManager': { __esModule: true, default: agent },
    '@ohos.app.ability.abilityDelegatorRegistry': { __esModule: true, default: { getAbilityDelegator: () => null } },
  };
  const cache = new Map();
  const load = (file) => {
    const full = file.endsWith('.ets') ? file : `${file}.ets`;
    if (cache.has(full)) return cache.get(full).exports;
    const module = { exports: {} };
    cache.set(full, module);
    const js = ts.transpileModule(fs.readFileSync(full, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true },
    }).outputText;
    vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: full })((spec) => {
      if (Object.hasOwn(stubs, spec)) return stubs[spec];
      assert.ok(spec.startsWith('.'), `缺少替身: ${spec}`);
      return load(path.resolve(path.dirname(full), spec));
    }, module, module.exports);
    return module.exports;
  };
  const ctx = { resourceManager: { getStringByNameSync: (n, ...a) => [n, ...a].join(' '), getStringSync: (r) => String(r) } };
  return { prefs, state, ctx, load: (p) => load(path.join(ROOT, ETS, p)) };
}

const TIME_JSON = JSON.stringify([
  { node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' },
]);
const pad = (n) => String(n).padStart(2, '0');
const dateKey = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
const addDays = (n) => { const d = new Date(); return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n); };

/** 一张每天第 1 节都有课的课表 */
function schedulerFixture(options) {
  const env = setup(options);
  const { CourseEntity, TimeTableEntity } = env.load('model/ScheduleData.ets');
  const monday = addDays(-7 - ((new Date().getDay() + 6) % 7));
  const table = new TimeTableEntity({ id: 1, name: '表一', startDate: dateKey(monday), maxWeek: 30,
    timeJson: TIME_JSON, isDefault: true, reminderEnabled: true });
  const courses = [1, 2, 3, 4, 5, 6, 7].map((day) => new CourseEntity({
    id: day, tableId: 1, courseName: `课${day}`, day, startNode: 1, step: 1, startWeek: 1, endWeek: 30 }));
  env.load('database/SleepyDatabase.ets').SleepyDatabase.instance = {
    courseDao: { getByTable: async () => courses, countByTable: async () => courses.length },
    timeTableDao: { getAll: async () => [table] }, periodTableDao: { getById: async () => null },
  };
  const y = new Date().getFullYear();
  const seed = new Map([['reminder_master', true], ['before_class_enabled', false], ['before_class_minutes', 10],
    ['before_class_mode', 'banner'], ['daily_reminder', true], ['today_reminder', true],
    ['daily_reminder_time', '07:00'], ['tomorrow_reminder', false]]);
  for (const year of [y, y + 1]) { seed.set(`holiday_entries_${year}`, '[]'); seed.set(`holiday_entries_${year}_loaded`, true); }
  env.prefs.disk.set('sleepy_prefs', seed);
  const { CourseNotificationScheduler } = env.load('widgets/CourseNotificationScheduler.ets');
  const { AppPrefs } = env.load('utils/AppPrefs.ets');
  if (AppPrefs.context === null || AppPrefs.context === undefined) AppPrefs.context = env.ctx;
  return { ...env, scheduler: new CourseNotificationScheduler(env.ctx), seed, table, courses, CourseNotificationScheduler };
}
const at = (d) => new Date(d.year, d.month - 1, d.day, d.hour, d.minute, d.second ?? 0);

test('课前提醒按本地日期时间排, 时刻等于上课前 10 分钟', async () => {
  const f = schedulerFixture(); f.seed.set('before_class_enabled', true); f.seed.set('daily_reminder', false);
  await f.scheduler.scheduleBeforeClassWindow();
  assert.ok(f.state.requests.length > 0);
  for (const r of f.state.requests) {
    assert.equal(r.reminderType, 1, '倒计时型在改时区或改系统时间后会偏');
    assert.equal(`${pad(r.dateTime.hour)}:${pad(r.dateTime.minute)}`, '07:50');
    assert.ok(at(r.dateTime).getTime() > Date.now());
  }
});

test('每日摘要逐日各排一条, 不打开应用也不会只响第一天', async () => {
  const f = schedulerFixture();
  await f.scheduler.scheduleAll();
  const days = f.state.requests.map((r) => dateKey(at(r.dateTime)));
  assert.ok(days.length >= 6, `应覆盖一周, 实际 ${days.length}`);
  assert.equal(new Set(days).size, days.length);
  assert.equal(new Set(f.state.requests.map((r) => r.notificationId)).size, days.length, '通知编号重复会互相覆盖');
});

test('连点触发的多次重排串行执行, 不留下重复提醒', async () => {
  const f = schedulerFixture();
  await f.scheduler.scheduleAll();
  const once = f.state.live.size;
  await Promise.all([1, 2, 3, 4].map(() => new f.CourseNotificationScheduler(f.ctx).scheduleAll()));
  assert.equal(f.state.live.size, once);
  await Promise.all([f.scheduler.scheduleAll(), f.scheduler.cancelAll()]);
  assert.equal(f.state.live.size, 0, '最后一步是关闭, 不能有残留');
});

test('排程结果如实返回: 通知被关与发布失败可区分', async () => {
  const off = await schedulerFixture({ failCode: 1700001 }).scheduler.scheduleAll();
  assert.equal(off?.notificationDisabled, true);
  const bad = await schedulerFixture({ failCode: 401 }).scheduler.scheduleAll();
  assert.equal(bad?.notificationDisabled, false);
  assert.ok(bad.failed > 0);
});

test('第一节闹钟: 连续周合并, 中断处分段, 过去日期不排, 返回覆盖的日期数', async () => {
  const f = schedulerFixture();
  const { CalendarAlarmScheduler } = f.load('utils/CalendarAlarmScheduler.ets');
  const first = 1 + ((8 - new Date().getDay()) % 7 || 7);
  const base = addDays(first).getDay() === 1 ? first : first - 1;
  const dates = [-7, 0, 7, 14, 28].map((n) => dateKey(addDays(base + n)));
  const past = dateKey(addDays(base - 14));
  const covered = await new CalendarAlarmScheduler(f.ctx).schedule(f.table.id, [past, ...dates.slice(1)].map((date) => ({
    date, start: '08:00', courseName: '课1', teacher: '', room: '', firstPeriodAlarm: true })), 20);
  assert.equal(covered, 4);
  assert.equal(f.state.requests.length, 2);
  const [run, single] = f.state.requests;
  assert.deepEqual(run.daysOfWeek, [1]);
  assert.equal(dateKey(at(run.dateTime)), dates[1]);
  assert.equal(dateKey(at(run.endDateTime)), dates[3]);
  assert.ok(at(run.endDateTime) > at({ ...run.dateTime, day: run.endDateTime.day, month: run.endDateTime.month, year: run.endDateTime.year }));
  assert.equal(single.daysOfWeek, undefined);
  assert.equal(dateKey(at(single.dateTime)), dates[4]);
});

test('节假日磁盘缓存写入的裸数组能读回', () => {
  const { parseCachedEntries } = setup().load('utils/HolidayManager.ets');
  const list = parseCachedEntries('[{"date":"2026-10-01","name":"国庆节","type":"public_holiday"}]');
  assert.equal(list.length, 1);
  assert.equal(list[0].date, '2026-10-01');
  assert.equal(parseCachedEntries('{"dates":[{"date":"2026-10-02","name":"x","type":"public_holiday"}]}').length, 1);
  assert.equal(parseCachedEntries('坏数据').length, 0);
});

test('另一进程写盘后, reloadFromDisk 之前读旧值, 之后读新值', () => {
  const { prefs, ctx, load } = setup();
  const { AppPrefs } = load('utils/AppPrefs.ets');
  prefs.disk.set('sleepy_prefs', new Map([['theme_key', 'default']]));
  AppPrefs.context = ctx;
  assert.equal(AppPrefs.getThemeKey(), 'default');
  prefs.disk.set('sleepy_prefs', new Map([['theme_key', 'ocean']]));
  assert.equal(AppPrefs.getThemeKey(), 'default');
  AppPrefs.reloadFromDisk(ctx);
  assert.equal(AppPrefs.getThemeKey(), 'ocean');
});

test('偏好写入后立即落盘', () => {
  const { prefs, ctx, load } = setup();
  const { AppPrefs } = load('utils/AppPrefs.ets');
  AppPrefs.context = ctx;
  AppPrefs.setThemeKey('ocean');
  assert.equal(prefs.disk.get('sleepy_prefs')?.get('theme_key'), 'ocean');
});

test('小组件库给系统的参数与卡片清单逐一对应', () => {
  const { buildFormManagerWant } = setup().load('utils/WidgetGalleryForms.ets');
  const forms = JSON.parse(fs.readFileSync(path.join(ROOT, 'entry/src/main/resources/base/profile/form_config.json'), 'utf8')).forms;
  const keys = [...new Set([...read('pages/WidgetGalleryPage.ets').matchAll(/'((?:weekgrid|today|weeklist|weekview|twoday)\d\d[vh]?)'/g)].map((m) => m[1]))];
  assert.equal(keys.length, 15);
  const names = keys.map((key) => {
    const want = buildFormManagerWant(key);
    assert.equal(want.abilityName, 'ScheduleWidget');
    assert.equal(want.parameters['ohos.extra.param.key.module_name'], 'entry');
    const form = forms.find((x) => x.name === want.parameters['ohos.extra.param.key.form_name']);
    assert.ok(form, key);
    assert.equal({ 2: '2*2', 3: '2*4', 4: '4*4' }[want.parameters['ohos.extra.param.key.form_dimension']], form.defaultDimension, key);
    return form.name;
  });
  assert.equal(new Set(names).size, 15);
  assert.match(read('pages/WidgetGalleryPage.ets'), /openFormManager\(buildFormManagerWant\(key\)\)/);
});

test('范围滑杆两拇指重叠时能朝手指方向拖开', () => {
  const src = read('components/IntRangeSlider.ets').match(/export function pickRangeThumb[\s\S]*?\n\}/)?.[0];
  assert.ok(src);
  const pick = vm.runInThisContext(`(${ts.transpileModule(src.replace('export ', ''), {}).outputText.trim().replace(/;$/, '')})`);
  assert.equal(pick(100, 100, 90), 1);
  assert.equal(pick(100, 100, 110), 2);
  assert.equal(pick(100, 200, 120), 1);
  assert.equal(pick(100, 200, 180), 2);
});

const FILES = ['components/SettingsCards.ets', 'components/SettingsLayout.ets', 'components/SegmentedSwitcher.ets',
  'components/UpdateChangelogDialog.ets', 'components/SleepySubpageScaffold.ets', 'components/IntRangeSlider.ets',
  'pages/ReminderPage.ets', 'pages/TableReminderPage.ets', 'pages/HolidaySettingsPage.ets', 'pages/AppearancePage.ets',
  'pages/CustomThemeEditorPage.ets', 'pages/ScheduleDisplayPage.ets', 'pages/PeriodHeaderSettingsPage.ets',
  'pages/GeneralSettingsPage.ets', 'pages/AboutPage.ets', 'pages/MinePage.ets', 'pages/WidgetSettingsPage.ets',
  'pages/WidgetManagementPage.ets', 'pages/WidgetGalleryPage.ets', 'pages/WidgetEditPage.ets'];

test('负责范围内没有带尺寸的 Blank、测试框架接口', () => {
  for (const f of [...FILES, 'utils/AppPrefs.ets', 'theme/ThemeResolver.ets']) {
    const s = code(f);
    assert.doesNotMatch(s, /abilityDelegatorRegistry/, f);
    assert.doesNotMatch(s, /Blank\(\s*\d|Blank\(\)\s*\.(width|height)\(/, f);
  }
});

test('设置控件的展示字段随父页面更新', () => {
  for (const f of ['components/SettingsCards.ets', 'components/SettingsLayout.ets', 'components/SleepySubpageScaffold.ets']) {
    const structs = code(f).match(/^(export )?struct \w+ \{[\s\S]*?^\}/gm) ?? [];
    assert.ok(structs.length > 0, f);
    const bad = structs.join('\n').split('\n').filter((l) => /^ {2}[a-z]\w*: (ResourceStr|Resource|string|number|boolean|AccessibilityRoleType)\b/.test(l));
    assert.deepEqual(bad, [], f);
  }
});

test('行构建器用对象字面量传参', () => {
  for (const [f, names] of [['pages/ScheduleDisplayPage.ets', ['SliderRow', 'DpSliderRow']],
    ['pages/MinePage.ets', ['MineRow']], ['pages/ReminderPage.ets', ['ReminderTimeRow']]]) {
    for (const n of names) {
      assert.match(read(f), new RegExp(`\\b${n}\\(\\$\\$: \\w+\\) \\{`), n);
      assert.match(read(f), new RegExp(`this\\.${n}\\(\\{`), n);
    }
  }
  assert.match(read('components/UpdateChangelogDialog.ets'), /this\.MarkdownView\(\)/);
});

test('列表键包含会变化的内容', () => {
  assert.match(read('pages/TableReminderPage.ets'), /table-\$\{table\.id\}-\$\{index\}-\$\{table\.reminderEnabled\}-\$\{table\.name\}/);
  assert.match(read('pages/WidgetManagementPage.ets'), /\$\{item\.formName\}_\$\{item\.tableName\}/);
  assert.match(read('components/UpdateChangelogDialog.ets'), /block-\$\{index\}-\$\{JSON\.stringify\(block\)\}/);
  assert.match(read('pages/WidgetGalleryPage.ets'), /ForEach\(this\.expandedGroups\(\)/);
});

test('弹窗面板接住点击, 不会点正文就关闭', () => {
  for (const f of ['pages/WidgetEditPage.ets', 'pages/CustomThemeEditorPage.ets', 'pages/HolidaySettingsPage.ets',
    'components/UpdateChangelogDialog.ets']) {
    assert.doesNotMatch(code(f), /HitTestMode\.Transparent/, f);
    assert.match(code(f), /\.onClick\(\((?:\w+: ClickEvent)?\)(: void)? => \{\s*\}\)/, f);
  }
});

test('拒绝或取消后开关弹回', () => {
  const edit = read('pages/WidgetEditPage.ets');
  assert.match(edit, /this\.scrollEnabled = true;\s*this\.showConfirmDialog = true;/);
  assert.match(edit, /private cancelScroll\(\): void \{\s*this\.showConfirmDialog = false;\s*this\.scrollEnabled = false;/);
  const master = read('pages/ReminderPage.ets').match(/private async onMasterToggle[\s\S]*?\n  \}/)[0];
  assert.match(master, /this\.masterEnabled = true;[\s\S]*if \(!granted\) \{\s*this\.masterEnabled = false;/);
  assert.match(read('pages/ScheduleDisplayPage.ets'), /this\.visibleDays = next;\s*setTimeout\(\(\): void => \{ this\.visibleDays = previous; \}, 0\);/);
});

test('滑杆百分比取最近档位', () => {
  assert.doesNotMatch(code('pages/ScheduleDisplayPage.ets'), /Math\.trunc\(/);
});

test('外链与复制失败有提示, 文案六种语言齐全', () => {
  const about = read('pages/AboutPage.ets');
  assert.match(about, /if \(!opened\) \{[\s\S]*?open_link_failed/);
  assert.match(about, /if \(!copied\) \{[\s\S]*?about_qq_copy_failed/);
  for (const l of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const s = new Map(JSON.parse(fs.readFileSync(path.join(ROOT, `entry/src/main/resources/${l}/element/string.json`), 'utf8')).string.map((x) => [x.name, x.value]));
    for (const k of ['open_link_failed', 'about_qq_copy_failed', 'reminder_schedule_failed', 'reminder_permission_denied']) assert.ok(s.get(k), `${l} ${k}`);
    assert.match(s.get('about_qq_copy_failed'), /%1\$s/);
  }
});

test('直接放在分组列表里的开关行与单选行显式给出左右内边距', () => {
  // 尾随闭包里的子组件挂在页面名下, 取不到 SettingsGroupedList 提供的内缩值
  const cards = read('components/SettingsCards.ets');
  for (const n of ['DisplayModeOption', 'SettingToggleRow']) {
    const s = cards.match(new RegExp(`^export struct ${n} \\{[\\s\\S]*?^\\}`, 'm'))[0];
    assert.match(s, /@Prop rowInset: number = -1;/, n);
    assert.match(s, /return this\.rowInset >= 0 \? this\.rowInset : this\.materialOptionRowInset;/, n);
    assert.match(s, /left: this\.horizontalInset\(\), right: this\.horizontalInset\(\)/, n);
    assert.match(s, /hasLeadingInset: this\.hasLeadingInset/, n);
  }
  for (const [f, count] of [['pages/GeneralSettingsPage.ets', 1], ['pages/WidgetEditPage.ets', 10]]) {
    const calls = code(f).match(/(?:SettingToggleRow|DisplayModeOption)\(\{[\s\S]*?\n\s*\}\)/g) ?? [];
    assert.equal(calls.length, count, f);
    for (const c of calls) assert.match(c, /rowInset: SettingsLayout\.cardInset/, `${f}\n${c}`);
  }
  assert.match(read('pages/WidgetSettingsPage.ets'), /SettingsGroupedList\(\) \{\s*SettingToggleRow\(\{\s*rowInset: SettingsLayout\.cardInset/);
  // 液态玻璃的富内容分组已经内缩 20, 行不能再叠加一层
  const display = read('pages/ScheduleDisplayPage.ets');
  assert.equal((display.match(/hasLeadingInset: \$\$\.hasLeadingInset \?\? true/g) ?? []).length, 2);
  assert.match(display, /hasLeadingInset: false, showTopSeparator: day > 1/);
});

test('说明文字左对齐, 不落到默认居中', () => {
  const files = ['pages/ReminderPage.ets', 'pages/TableReminderPage.ets', 'pages/HolidaySettingsPage.ets',
    'pages/AppearancePage.ets', 'pages/CustomThemeEditorPage.ets', 'pages/ScheduleDisplayPage.ets',
    'pages/PeriodHeaderSettingsPage.ets', 'pages/GeneralSettingsPage.ets', 'pages/AboutPage.ets', 'pages/MinePage.ets',
    'pages/WidgetGalleryPage.ets', 'pages/WidgetEditPage.ets', 'pages/WidgetSettingsPage.ets',
    'pages/WidgetManagementPage.ets', 'components/SettingsCards.ets', 'components/SettingsLayout.ets',
    'components/PrivacyConsentDialog.ets', 'components/UpdateChangelogDialog.ets'];
  // 表头样式预览里的时间与说明本来就居中
  const centered = [/^Text\('08:(00|45)'\)/, /^Text\(this\.previewLabelFor/, /^Text\(STYLE_CAPTIONS/];
  const bad = [];
  for (const f of files) {
    for (const [line, kind, text] of scan(read(f))) {
      if (kind !== 'Column' && !centered.some((r) => r.test(text))) bad.push(`${f}:${line} ${text}`);
    }
  }
  assert.deepEqual(bad, []);
  // 内容由外部传入的卡片外壳, 扫描看不到子项, 由外壳统一左对齐
  for (const [f, names] of [['components/SettingsLayout.ets', ['SettingsGroupedList', 'SettingsGroupedContent']],
    ['components/SettingsCards.ets', ['SettingsCard', 'SettingsFlatCard']], ['pages/ReminderPage.ets', ['ReminderCardShell']],
    ['pages/ScheduleDisplayPage.ets', ['DisplayGroupShell']], ['pages/PeriodHeaderSettingsPage.ets', ['DisplayGroupShell']]]) {
    for (const n of names) {
      const s = read(f).match(new RegExp(`^(?:export )?struct ${n} \\{[\\s\\S]*?^\\}`, 'm'))[0];
      const holders = [...s.matchAll(/^( *)Column\([^)]*\) \{\n(?:(?!^\1\}).*\n)*?\s*this\.content\(\)\n\1\}((?:\n\1 *\..*)*)/gm)];
      assert.ok(holders.length > 0, n);
      for (const h of holders) assert.match(h[2], /\.alignItems\(HorizontalAlign\.Start\)/, `${f} ${n}`);
    }
  }
  assert.match(read('pages/GeneralSettingsPage.ets'), /this\.UndoEditorContent\(\)\s*\}\s*\.width\('100%'\)\s*\.alignItems\(HorizontalAlign\.Start\)/);
});

test('可靠性文案按资源编号取值, 没有空的点击处理', () => {
  const page = code('pages/ReminderPage.ets');
  assert.doesNotMatch(page, /getStringByNameSync\(\s*(name|'reminder_reliability|value \?|nullIs|this\.masterEnabled)/);
  assert.match(page, /private reliabilityText\(name: Resource,/);
  assert.doesNotMatch(page, /\.onClick\(\(\): void => \{\s*\}\)/);
});

test('图标内边距不会吃掉整个图标', () => {
  for (const f of fs.readdirSync(path.join(ROOT, ETS, 'pages')).filter((x) => /^(Reminder|TableReminder|Holiday|Appearance|CustomTheme|ScheduleDisplay|PeriodHeader|General|About|Mine|Widget)/.test(x))) {
    for (const m of code(`pages/${f}`).matchAll(/\.width\((\d+)\)\.height\(\1\)\.padding\((\d+)\)/g)) {
      assert.ok(Number(m[1]) > Number(m[2]) * 2, `${f} ${m[0]}`);
    }
  }
  const holiday = code('pages/HolidaySettingsPage.ets');
  assert.equal((holiday.match(/\.width\(YEAR_BUTTON_SIZE\)\.height\(YEAR_BUTTON_SIZE\)/g) ?? []).length, 2);
});

test('面向用户的在用文案不写安卓专有能力', () => {
  for (const l of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const s = new Map(JSON.parse(fs.readFileSync(path.join(ROOT, `entry/src/main/resources/${l}/element/string.json`), 'utf8')).string.map((x) => [x.name, x.value]));
    for (const k of ['theme_system_desc', 'webdav_privacy_notice']) assert.doesNotMatch(s.get(k), /Android|Material You/, `${l} ${k}`);
    assert.match(s.get('webdav_privacy_notice'), /HUKS/, l);
  }
});

const OWNED = () => [
  ...fs.readdirSync(path.join(ROOT, ETS, 'pages')).filter((x) => /^(Reminder|TableReminder|Holiday|Appearance|CustomTheme|ScheduleDisplay|PeriodHeader|General|About|Mine|Widget|Backup)\w*\.ets$/.test(x)).map((x) => `pages/${x}`),
  ...['SettingsCards', 'SettingsLayout', 'PrivacyConsentDialog', 'UpdateChangelogDialog', 'GlassDialogShell', 'SleepySubpageScaffold', 'SegmentedSwitcher', 'IntRangeSlider'].map((x) => `components/${x}.ets`),
];

test('弹窗阴影颜色按 ARGB 写, 不是全透明', () => {
  for (const f of OWNED()) {
    for (const m of code(f).matchAll(/\.shadow\(\{[^}]*color: '#([0-9A-Fa-f]{8})'/g)) {
      assert.notEqual(m[1].slice(0, 2), '00', `${f} ${m[0]}`);
    }
  }
});

test('小组件刷新失败要留日志, 且不冒充设置保存失败', () => {
  let calls = 0;
  for (const f of OWNED()) {
    const s = code(f);
    for (const m of s.matchAll(/WidgetUpdater\.refreshAll\(\)/g)) {
      calls += 1;
      // 每处自带 catch, 错误不外抛给保存流程
      const tail = s.slice(m.index, m.index + 700);
      assert.match(tail, /^WidgetUpdater\.refreshAll\(\)(\.then\([\s\S]*?\}\))?(\.catch\(\(e: Error\): void => \{|;\s*\} catch \(e\) \{)\s*console\.error\(/, `${f} 第 ${calls} 处`);
    }
  }
  assert.ok(calls >= 7);
});

test('弹窗面板接住点击, 不穿到遮罩', () => {
  for (const f of OWNED()) assert.doesNotMatch(code(f), /HitTestMode\.Transparent/, f);
});

/** 更新弹窗的真实状态枚举 */
const PHASE = Object.fromEntries([...read('components/UpdateChangelogDialog.ets')
  .match(/export enum UpdateDialogPhase \{[\s\S]*?\n\}/)[0].matchAll(/^  (\w+) = (\d+)/gm)].map((m) => [m[1], Number(m[2])]));

/** 取出页面的 onBackPress 真正执行 */
function back(file, self) {
  const m = read(file).match(/^  onBackPress\(\): boolean(?: \| void)? \{\n[\s\S]*?^  \}/m);
  assert.ok(m, `${file} 缺少 onBackPress`);
  const js = ts.transpileModule(`class P {\n${m[0]}\n}\nP;`, { compilerOptions: { target: 'ES2022' } }).outputText;
  const P = vm.runInNewContext(js, { UpdateDialogPhase: PHASE });
  return P.prototype.onBackPress.call(self);
}

test('页内弹窗打开时返回键先关弹窗, 关完才退页', () => {
  const holiday = { editTarget: { id: 'x' } };
  assert.equal(back('pages/HolidaySettingsPage.ets', holiday), true);
  assert.equal(holiday.editTarget, null);
  assert.equal(back('pages/HolidaySettingsPage.ets', holiday), false);

  const about = { showDebugUnlock: true, updatePhase: PHASE.UPDATE_AVAILABLE, dismissDebugUnlock() { this.showDebugUnlock = false; } };
  assert.equal(back('pages/AboutPage.ets', about), true);
  assert.deepEqual([about.showDebugUnlock, about.updatePhase], [false, PHASE.UPDATE_AVAILABLE]);
  assert.equal(back('pages/AboutPage.ets', about), true);
  assert.equal(about.updatePhase, 0);
  assert.equal(back('pages/AboutPage.ets', about), false);
  // 这两个状态不画弹窗, 返回键必须照常退页
  for (const p of [PHASE.CHECKING, PHASE.NO_UPDATE]) {
    assert.equal(back('pages/AboutPage.ets', { showDebugUnlock: false, updatePhase: p }), false, `状态 ${p}`);
  }
  const downloading = { showDebugUnlock: false, updatePhase: PHASE.DOWNLOADING };
  assert.equal(back('pages/AboutPage.ets', downloading), true);
  assert.equal(downloading.updatePhase, PHASE.DOWNLOADING);

  const backup = { showWebDavForgetConfirm: true, showWebDavSettings: true, busy: false };
  assert.equal(back('pages/BackupPage.ets', backup), true);
  assert.deepEqual([backup.showWebDavForgetConfirm, backup.showWebDavSettings], [false, true]);
  const theme = { pickingRole: 'primary', showDeleteConfirm: false };
  assert.equal(back('pages/CustomThemeEditorPage.ets', theme), true);
  assert.equal(theme.pickingRole, '');
  const widget = { showColorPicker: true, showConfirmDialog: false };
  assert.equal(back('pages/WidgetEditPage.ets', widget), true);
  assert.equal(back('pages/WidgetEditPage.ets', widget), false);
});

test('节假日数据在同意隐私政策后的启动动作里预取', () => {
  const body = code('utils/PrivacyConsent.ets').match(/function runConsentGatedStartup[\s\S]*?\n}\n/)[0];
  assert.match(body, /preloadHolidayData\(context\)\.catch\(/);
  // 同意之前不许联网: 入口里只能经由这个闸门触发
  assert.doesNotMatch(code('entryability/EntryAbility.ets'), /preloadHolidayData/);
});

test('分段选项的文字限一行并随段宽缩小, 不会伸出选中色块', () => {
  const s = read('components/SegmentedSwitcher.ets');
  assert.match(s, /\.maxLines\(1\)\s*\.minFontSize\(10\)\s*\.maxFontSize\([^)]*\)[\s\S]{0,120}\.constraintSize\(\{ maxWidth: this\.labelMaxWidth\(index\) \}\)/);
});

test('当前课表卡的日期说明用满整行, "查看全部"叠在右上角不占列宽', () => {
  const s = read('pages/ManagementPage.ets');
  assert.match(s, /Stack\(\{ alignContent: Alignment\.TopEnd \}\) \{\s*Column\([^)]*\) \{\s*Text\(\$r\('app\.string\.manage_current_table'\)\)/);
});

test('提醒可靠性各行高度一致: 只有可点的行才留最小点击高度', () => {
  assert.doesNotMatch(read('pages/ReminderPage.ets').split('reminderTransportText())')[1].slice(0, 2500), /minHeight: 44 \}/);
});

test('外观页"界面风格"标题与其他分组标题左边对齐', () => {
  assert.match(read('components/DockThemeSelector.ets'), /appearance_section_dock_theme'\)\)[\s\S]{0,260}\.padding\(\{ left: SettingsLayout\.cardInset/);
});

test('液态玻璃下「界面风格」标题与其他分组用同一个标题组件', () => {
  const s = code('components/DockThemeSelector.ets');
  assert.match(s, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\) \{\s*SettingsSectionTitle\(\{ title: \$r\('app\.string\.appearance_section_dock_theme'\) \}\);\s*\} else \{/);
});

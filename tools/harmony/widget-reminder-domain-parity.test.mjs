// widget/reminder 域修复契约 (2026-12-12 widget 域执行波次)。
// Android 真源证据 (worktree /tmp/parity/android-main @ 61375a64):
//   WidgetBitmapRenderers.kt:721/777/1120 — WeekList/WeekView 渲染读 AppPrefs.getVisibleDays;
//   WeekListWidget.kt:189 / WeekViewWidget.kt:214 — 数据层恒载 (1..7), 收窄在渲染层;
//   WidgetBitmapRenderers.kt:795/1102 + WeekGridWidgetProvider.kt:135 — SMALL && wDp<150f 升档闸;
//   CourseNotificationScheduler.kt:474-481 — coursesOn 走 courseDateForDate 反向映射 + fixedDate;
//   HarmonyOS errorcode-reminderagentmanager — API<=25 每应用 30 条, API>=26 64 条;
//   Android strings.xml 无 wc_notif_channel_daily (渠道名键是 notif_channel_daily, 活键)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = harmonyRoot.pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const harmony = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

// 状态管理 V2 装饰器只在 ArkUI 运行时存在, 这里用不改行为的替身
globalThis.ObservedV2 ??= (target) => target;
globalThis.Trace ??= () => {};

// ── 装载器: 业务模块走真实源码, @kit/@ohos 原生面走显式替身 ──
function makeLoader(nativeStubs) {
  const cache = new Map();
  function load(absPath) {
    const filename = absPath.endsWith('.ets') ? absPath : `${absPath}.ets`;
    if (cache.has(filename)) return cache.get(filename).exports;
    const module = { exports: {} };
    cache.set(filename, module);
    const compiled = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
    }).outputText;
    const requireLocal = (specifier) => {
      if (Object.prototype.hasOwnProperty.call(nativeStubs, specifier)) return nativeStubs[specifier];
      assert.ok(specifier.startsWith('.'), `Native dependency without stub: ${specifier} (from ${filename})`);
      return load(path.resolve(path.dirname(filename), specifier));
    };
    vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
      requireLocal, module, module.exports);
    return module.exports;
  }
  return (relative) => load(path.resolve(ROOT, relative));
}

const LOCALES = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
const stringTables = {};
for (const locale of LOCALES) {
  stringTables[locale] = new Map(JSON.parse(
    harmony(`entry/src/main/resources/${locale}/element/string.json`)).string.map((x) => [x.name, x.value]));
}
function makeResourceManager(locale = 'base') {
  return {
    getStringByNameSync(name, ...args) {
      const table = stringTables[locale] ?? stringTables.base;
      assert.ok(table.has(name), `missing resource key: ${name} (${locale})`);
      let value = table.get(name);
      args.forEach((arg, i) => {
        value = value.replace(`%${i + 1}$d`, String(arg)).replace(`%${i + 1}$s`, String(arg));
      });
      return value;
    },
  };
}
function makePreferences() {
  const files = new Map();
  return {
    getPreferencesSync(_context, options) {
      if (!files.has(options.name)) files.set(options.name, new Map());
      const map = files.get(options.name);
      return {
        getSync: (key, fallback) => (map.has(key) ? map.get(key) : fallback),
        putSync: (key, value) => { map.set(key, value); },
        flush: async () => {},
        deleteSync: (key) => { map.delete(key); },
      };
    },
    __set(name, key, value) {
      if (!files.has(name)) files.set(name, new Map());
      files.get(name).set(key, value);
    },
  };
}
function makeReminderAgent(options = {}) {
  const state = {
    published: [], attempts: [], cancelled: [],
    validReminders: options.validReminders ?? [],
    legacyValid: options.legacyValid ?? null,
    failCodes: options.failCodes ?? {},
    nextId: 9000,
  };
  return {
    ReminderType: { REMINDER_TYPE_TIMER: 1, REMINDER_TYPE_ALARM: 2, REMINDER_TYPE_CALENDAR: 3 },
    async publishReminder(request) {
      state.attempts.push(request);
      const code = state.failCodes[request.notificationId];
      if (code !== undefined) { const e = new Error(`inject ${code}`); e.code = code; throw e; }
      const id = state.nextId++;
      state.published.push({ id, request });
      return id;
    },
    async cancelReminder(id) { state.cancelled.push(id); },
    async getAllValidReminders() { return state.validReminders; },
    async getValidReminders() { return state.legacyValid ?? state.validReminders.map((r) => r.reminderReq ?? r); },
    __state: state,
  };
}
function makeNativeStubs({ prefs, reminder, sdkApiVersion = 21 }) {
  return {
    '@kit.ArkData': { preferences: prefs },
    '@kit.AbilityKit': {},
    '@kit.BasicServicesKit': { deviceInfo: { sdkApiVersion } },
    '@ohos.reminderAgentManager': { __esModule: true, default: reminder },
    '@ohos.app.ability.abilityDelegatorRegistry': {
      __esModule: true,
      default: {
        getAbilityDelegator: () => ({ startAbility: async () => {} }), getArguments: () => ({}),
      },
    },
    '@kit.NetworkKit': {
      http: {
        RequestMethod: { GET: 0 }, HttpDataType: { STRING: 0 },
        createHttp: () => ({ request: async () => { throw new Error('offline test env'); }, destroy: () => {} }),
      },
    },
    '@kit.CalendarKit': { calendarManager: {} },
    '@kit.FormKit': { formProvider: {}, formBindingData: {}, formInfo: {} },
    '@kit.PerformanceAnalysisKit': { hilog: { info() {}, warn() {}, error() {} } },
    '@kit.CryptoArchitectureKit': { cryptoFramework: {} },
    '@kit.ArkTS': { util: {} },
  };
}
const makeContext = (prefs, locale = 'base') => ({ resourceManager: makeResourceManager(locale) });

// ═══════════ 任务 1: form_config.json ═══════════

test('form_config: 15 forms carry displayName/description on the same live key, isDynamic=true, no scheduledUpdateTime', () => {
  const forms = JSON.parse(harmony('entry/src/main/resources/base/profile/form_config.json')).forms;
  assert.equal(forms.length, 15);
  for (const form of forms) {
    assert.equal(form.displayName, form.description, form.name);
    assert.match(form.displayName, /^\$string:[a-z0-9_]+$/, form.name);
    const key = form.displayName.slice('$string:'.length);
    for (const locale of LOCALES) {
      assert.ok(stringTables[locale].has(key), `${form.name}: ${key} missing in ${locale}`);
    }
    // 静态卡片不响应 onClick/postCardAction, 点击会完全没有反应
    assert.equal(form.isDynamic, true, form.name);
    assert.equal(form.scheduledUpdateTime, undefined, form.name);
    assert.equal(form.updateEnabled, true, form.name);
    assert.equal(form.updateDuration, 1, form.name);
  }
});

// ═══════════ 任务 2: 显示星期在 WeekList/WeekView 生效 ═══════════

test('WeekList/WeekView keep the Android full-week load and narrow columns by visibleDays before serializing', () => {
  const scheduleWidget = harmony('entry/src/main/ets/widgets/WidgetPublisher.ets');
  const body = (name) => {
    const start = scheduleWidget.indexOf(`private async ${name}(`);
    assert.ok(start >= 0, `${name} not found`);
    const next = scheduleWidget.indexOf('\n  private async ', start + 1);
    return scheduleWidget.slice(start, next < 0 ? scheduleWidget.length : next);
  };
  for (const name of ['updateWeekList', 'updateWeekView']) {
    const text = body(name);
    // Android WeekListWidget.kt:189 / WeekViewWidget.kt:214 — 数据层 (1..7) 全周装载
    assert.match(text, /loadWeekData\(context, formId, isNearestBusyDayWidgetWeekList\(context\)\);/, `${name} must keep full-week load`);
    // Android WidgetBitmapRenderers.kt:777/1120 — 渲染列按 visibleDays 收窄
    assert.match(text, /const weekDays: DayData\[\] = this\.shownWeekDays\(data\.days, data\.visibleDays\);/, name);
    assert.match(text, /shownCompactDays\([\s\S]*?, data\.visibleDays\)/, `${name} compact face must narrow too`);
    // payload 显式下发 visibleDays (任务要求「下发并按 visibleDays 收窄」)
    assert.match(text, /payload\.visibleDaysJson = JSON\.stringify\(data\.visibleDays\)/, `${name} must publish visibleDays`);
  }
  // shownWeekDays 语义 = Android visibleDaysForRender(keepDateOrder=false): 空集回退全周, 否则过滤+星序
  assert.match(scheduleWidget, /private shownWeekDays\(days: DayData\[\], visibleDays: number\[\]\): DayData\[\] \{\s*if \(visibleDays\.length === 0\) return days;/);
});

// ═══════════ 任务 3: 「·小」档 150vp 升档闸 (三族) ═══════════

test('WeekList/WeekView small cards gate the compact face on measured width < 150vp', () => {
  const widgetCards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
  const listSeg = widgetCards.slice(widgetCards.indexOf('export struct WeekListWidgetCard'), widgetCards.indexOf('export struct WeekViewWidgetCard'));
  const viewSeg = widgetCards.slice(widgetCards.indexOf('export struct WeekViewWidgetCard'), widgetCards.indexOf('export struct WeekGridWidgetCard'));
  for (const seg of [listSeg, viewSeg]) {
    assert.match(seg, /private compactFace\(\): boolean \{\s*return this\.smallVariant === 1 && this\.cardW > 0 && this\.cardW < 150/);
    assert.match(seg, /this\.cardW = newSize\.width as number/);
    assert.match(seg, /@LocalStorageProp\('compactDaysJson'\)/);
  }
});

test('WeekGrid small card carries both faces and upgrades to the full grid at measured width >= 150vp', () => {
  const widgetCards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
  const gridSeg = widgetCards.slice(widgetCards.indexOf('export struct WeekGridWidgetCard'), widgetCards.indexOf('export struct TwoDayWidgetCard'));
  // Android WeekGridWidgetProvider.kt:135 — SMALL && wDp<150f 才走今日脸; 卡内实测宽兜底
  assert.match(gridSeg, /@LocalStorageProp\('smallVariant'\) smallVariant: number = 0;/);
  assert.match(gridSeg, /@State cardW: number = 0;/);
  assert.match(gridSeg, /this\.cardW = newSize\.width as number/);
  assert.match(gridSeg, /private gridFullFace\(\): boolean \{\s*return this\.smallVariant === 1 && this\.cardW >= 150;/);
  assert.match(gridSeg, /if \(this\.minMode === 1 && !this\.gridFullFace\(\)\)/);
  // 升档后的网格几何按实测宽重算 (provider 典型值只作回退)
  assert.match(gridSeg, /private effWDp\(\): number/);
  assert.match(gridSeg, /private effDayW\(\): number/);
});

test('WeekGrid provider publishes the full-grid face alongside the today face for small variants', () => {
  const scheduleWidget = harmony('entry/src/main/ets/widgets/WidgetPublisher.ets');
  const start = scheduleWidget.indexOf('private async updateWeekGrid(');
  const next = scheduleWidget.indexOf('\n  private async ', start + 1);
  const text = scheduleWidget.slice(start, next);
  // 既有闸 (widget-boundary-family-parity 同款): getFormRect 实测宽 >=150 直接走全量管线
  assert.match(text, /const gridRect = await this\.formRectVp\(formId\);\s*if \(parseInt\(formDimension\) === 2 && !\(gridRect !== null && gridRect\.width >= 150\)\) \{\s*await this\.updateToday\(formId, true, true\);/);
  // 新增: 取不到真实宽时今日脸 + 全量网格脸合并进同一份绑定 (updateForm 整包替换, 不能分两次推)
  assert.match(scheduleWidget, /private async publishWeekGridFullFace\(formId: string, formDimension: string = '2',\s*gridRect: formInfo\.Rect \| null = null, publish: boolean = true\): Promise<FormBindingPayload>/);
  const todayStart = scheduleWidget.indexOf('private async updateToday(');
  const todayNext = scheduleWidget.indexOf('\n  private async ', todayStart + 1);
  const todayText = scheduleWidget.slice(todayStart, todayNext);
  assert.match(todayText, /if \(minMode && weekGridFamily\) \{\s*const gridFace: FormBindingPayload = await this\.publishWeekGridFullFace\(formId, '2', null, false\);/);
  assert.match(todayText, /payload\.daysJson = gridFace\.daysJson; payload\.slotsJson = gridFace\.slotsJson;/);
  assert.match(todayText, /payload\.smallVariant = 1;/);
  const fullStart = scheduleWidget.indexOf('private async publishWeekGridFullFace(');
  const fullNext = scheduleWidget.indexOf('\n  private async ', fullStart + 1);
  const fullText = scheduleWidget.slice(fullStart, fullNext);
  assert.match(fullText, /bindingPayload\.minMode = 0;/);
  assert.match(fullText, /bindingPayload\.smallVariant = parseInt\(formDimension\) === 2 \? 1 : 0;/);
  // Android WeekGridWidgetProvider.loadWeekData 同为 (1..7) 全周装载, 列在出列时按 visibleDays 收窄
  assert.match(fullText, /loadWeekData\(context, formId, isNearestBusyDayWidgetWeekGrid\(context\)\);/, 'full grid face loads the full week');
  assert.match(fullText, /const sortedDays = \[\.\.\.data\.visibleDays\]\.sort\(\(a, b\) => a - b\);/, 'full grid face narrows columns by visibleDays');
});

// ═══════════ 任务 4: 课前提醒取课口径 (行为测试) ═══════════

const TIME_JSON = JSON.stringify([
  { node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' },
  { node: 3, start: '10:00', end: '10:45' }, { node: 4, start: '10:55', end: '11:40' },
]);

function reminderFixture() {
  const prefs = makePreferences();
  const reminder = makeReminderAgent();
  const load = makeLoader(makeNativeStubs({ prefs, reminder }));
  const { CourseEntity, TimeTableEntity } = load('entry/src/main/ets/model/ScheduleData.ets');
  const { CourseReminderWindow } = load('entry/src/main/ets/widgets/CourseReminderWindow.ets');
  const { HolidayTransferOps } = load('entry/src/main/ets/utils/HolidayTransferOps.ets');
  const { HolidayTransferEntry } = load('entry/src/main/ets/utils/WeekDisplayResolver.ets');
  return { prefs, reminder, load, CourseEntity, TimeTableEntity, CourseReminderWindow, HolidayTransferOps, HolidayTransferEntry };
}

test('buildSlots via coursesForDate schedules fixedDate courses and transfer-mapped days (Android coursesOn:474-481)', () => {
  const { CourseEntity, TimeTableEntity, CourseReminderWindow, HolidayTransferOps, HolidayTransferEntry } = reminderFixture();
  // 今天 2026-12-12(周六)。学期 2026-09-07 起 20 周 → 窗口全部在学期内。
  const table = new TimeTableEntity({ id: 1, startDate: '2026-09-07', maxWeek: 20, timeJson: TIME_JSON });
  const fixed = new CourseEntity({ id: 9, courseName: '单次课', day: 1, startNode: 1, step: 2, fixedDate: '2026-12-15' });
  const monday = new CourseEntity({ id: 1, courseName: '周一课', day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 20 });
  const saturday = new CourseEntity({ id: 2, courseName: '周六课', day: 6, startNode: 3, step: 1, startWeek: 1, endWeek: 20 });
  const all = [fixed, monday, saturday];
  // 调休: 2026-12-14(周一) 放假, 课挪到 2026-12-13(周日) 补上
  const transfers = [new HolidayTransferEntry('2026-12-14', '2026-12-13')];
  const coursesOn = (date) => HolidayTransferOps.coursesForDate(
    CourseReminderWindow.formatDate(date), table.startDate, table.maxWeek, all, transfers);
  const nowMs = new Date(2026, 11, 12, 0, 0, 0).getTime();
  const slots = CourseReminderWindow.buildSlots(table, new Map(), 10, nowMs, null, null, coursesOn);
  const keys = slots.map((s) => `${s.courseId}@${s.dateKey}`);
  // fixedDate 课精确命中 (自然 dow 分桶会漏: fixed.day=1 而 12-15 是周二? 12-15 是周二 — day=1 不匹配)
  assert.ok(keys.includes('9@2026-12-15'), `fixedDate course must be scheduled: ${keys}`);
  // 补班日 12-13(周日) 取源日 12-14(周一) 的课
  assert.ok(keys.includes('1@2026-12-13'), `makeup workday must take source-day courses: ${keys}`);
  // 放假日 12-14 无自然课
  assert.ok(!keys.includes('1@2026-12-14'), `holiday source day must be empty: ${keys}`);
  // 自然周六课照常
  assert.ok(keys.includes('2@2026-12-12'), `natural Saturday course must be scheduled: ${keys}`);
  // 升序
  for (let i = 1; i < slots.length; i++) assert.ok(slots[i - 1].notifyEpochMs <= slots[i].notifyEpochMs);
});

test('scheduler feeds buildSlots the HolidayTransferOps.coursesForDate entry (same as ReminderPreview)', () => {
  const cns = harmony('entry/src/main/ets/widgets/CourseNotificationScheduler.ets');
  assert.match(cns, /const coursesOn = \(date: Date\): CourseEntity\[\] => HolidayTransferOps\.coursesForDate\(/);
  assert.match(cns, /CourseReminderWindow\.buildSlots\(\s*table, coursesByDow, minutes, nowMs, allowDate, nodesForDate, coursesOn, null, deferForDnd\)/);
  const win = harmony('entry/src/main/ets/widgets/CourseReminderWindow.ets');
  // coursesForDate 分支内不得再套本地 inWeek/isInSemester 二次过滤 (学期判定在映射源日侧)
  const branch = win.slice(win.indexOf('if (coursesForDate !== null) {'), win.indexOf('} else {'));
  const branchCode = branch.split('\n').filter((line) => !line.trim().startsWith('//')).join('\n');
  assert.doesNotMatch(branchCode, /inWeek|isInSemester/);
});

// ═══════════ 任务 5: reminder 配额 (行为测试) ═══════════

function quotaFixture({ sdkApiVersion = 21, occupied = 0, coursesPerDay = 8 } = {}) {
  const prefs = makePreferences();
  const validReminders = [];
  for (let i = 0; i < occupied; i++) {
    validReminders.push({ reminderId: 500 + i, reminderReq: { notificationId: 5000000 + i } });
  }
  const reminder = makeReminderAgent({ validReminders });
  const load = makeLoader(makeNativeStubs({ prefs, reminder, sdkApiVersion }));
  const { CourseEntity, TimeTableEntity } = load('entry/src/main/ets/model/ScheduleData.ets');
  const { CourseNotificationScheduler } = load('entry/src/main/ets/widgets/CourseNotificationScheduler.ets');
  const { SleepyDatabase } = load('entry/src/main/ets/database/SleepyDatabase.ets');
  const ctx = makeContext(prefs);
  // 学期从下周一开始 → 今天无课, 窗口内未来 6 天有课, 全部槽位在未来
  const table = new TimeTableEntity({ id: 1, name: '表一', startDate: '2026-12-14', maxWeek: 20, timeJson: TIME_JSON, isDefault: true });
  const courses = [];
  for (let dow = 1; dow <= 6; dow++) {
    for (let k = 0; k < coursesPerDay; k++) {
      courses.push(new CourseEntity({
        id: dow * 100 + k, courseName: `课${dow}-${k}`, day: dow,
        startNode: (k % 4) + 1, step: 1, startWeek: 1, endWeek: 20,
      }));
    }
  }
  SleepyDatabase.instance = {
    courseDao: { getByTable: async () => courses, countByTable: async () => courses.length },
    timeTableDao: { getAll: async () => [table] },
    periodTableDao: { getById: async () => null },
  };
  prefs.__set('sleepy_prefs', 'before_class_enabled', true);
  prefs.__set('sleepy_prefs', 'before_class_minutes', 10);
  prefs.__set('sleepy_prefs', 'before_class_mode', 'banner');
  // 节假日年数据预置为空缓存, 避免测试打网络
  for (const year of [2026, 2027]) {
    prefs.__set('sleepy_prefs', `holiday_entries_${year}`, '[]');
    prefs.__set('sleepy_prefs', `holiday_entries_${year}_loaded`, true);
  }
  const scheduler = new CourseNotificationScheduler(ctx);
  return { scheduler, reminder, prefs, load };
}

test('before-class window truncates to the shared 30-reminder quota, earliest notifyEpoch first (API<=25)', async () => {
  const { scheduler, reminder } = quotaFixture({ sdkApiVersion: 21, occupied: 10, coursesPerDay: 8 });
  await scheduler.scheduleBeforeClassWindow();
  const published = reminder.__state.published;
  assert.equal(published.length, 20, `30 - 10 occupied = 20 slots, got ${published.length}`);
  const triggers = published.map((p) => {
    const d = p.request.dateTime;
    return Date.UTC(d.year, d.month - 1, d.day, d.hour, d.minute, d.second);
  });
  for (let i = 1; i < triggers.length; i++) assert.ok(triggers[i - 1] <= triggers[i], 'earliest-first order');
  // 截断后不得继续尝试发布 (静默丢课只允许发生在预算外)
  assert.equal(reminder.__state.attempts.length, 20);
});

test('API>=26 raises the per-app quota to 64', async () => {
  const { scheduler, reminder } = quotaFixture({ sdkApiVersion: 26, occupied: 10, coursesPerDay: 12 });
  await scheduler.scheduleBeforeClassWindow();
  // 候选 6 天 × 12 = 72 > 54 剩余配额
  assert.equal(reminder.__state.published.length, 54);
});

test('quota accounting uses getValidReminders and includes calendar-alarm entries', async () => {
  const cns = harmony('entry/src/main/ets/widgets/CourseNotificationScheduler.ets');
  assert.match(cns, /reminderAgentManager\.getValidReminders\(\)/);
  const { scheduler, reminder } = quotaFixture({ sdkApiVersion: 21, occupied: 29, coursesPerDay: 2 });
  await scheduler.scheduleBeforeClassWindow();
  assert.equal(reminder.__state.published.length, 1, '29 occupied (calendar alarms share the pool) leaves exactly 1 slot');
});

test('1700002 at publish time stops the loop instead of silently dropping the rest', async () => {
  const { scheduler, reminder } = quotaFixture({ sdkApiVersion: 21, occupied: 0, coursesPerDay: 2 });
  // 第一条成功后注入配额错误 (模拟统计与真实配额不一致)
  const original = reminder.publishReminder.bind(reminder);
  let calls = 0;
  reminder.publishReminder = async (request) => {
    calls++;
    if (calls === 3) { const e = new Error('limit'); e.code = 1700002; throw e; }
    return original(request);
  };
  await scheduler.scheduleBeforeClassWindow();
  assert.equal(reminder.__state.published.length, 2);
  assert.equal(calls, 3, 'must stop after the first 1700002, not keep trying');
});

test('上课勿扰推迟中的提醒在原始时刻与下课之间重排仍会排上', async () => {
  const { scheduler, reminder, prefs, load } = quotaFixture({ coursesPerDay: 0 });
  const { CourseEntity, TimeTableEntity } = load('entry/src/main/ets/model/ScheduleData.ets');
  const { SleepyDatabase } = load('entry/src/main/ets/database/SleepyDatabase.ets');
  const { KEY_CLASS_DND_ENABLED } = load('entry/src/main/ets/utils/AppPrefs.ets');
  const table = new TimeTableEntity({ id: 1, name: '表一', startDate: '2026-12-14', maxWeek: 1, timeJson: TIME_JSON, isDefault: true });
  const courses = [['08:00', '09:35'], ['09:45', '11:20']].map(([startTime, endTime], i) => new CourseEntity({
    id: i + 1, courseName: `课${i + 1}`, day: 1, startNode: i + 1, step: 1, startWeek: 1, endWeek: 1,
    ownTime: true, startTime, endTime,
  }));
  SleepyDatabase.instance.courseDao.getByTable = async () => courses;
  SleepyDatabase.instance.timeTableDao.getAll = async () => [table];
  prefs.__set('sleepy_prefs', 'before_class_minutes', 15);
  prefs.__set('sleepy_prefs', KEY_CLASS_DND_ENABLED, true);

  // 周一 9:32: 第二节原始触发时刻 9:30 已过, 推迟后的 9:35 未到
  const RealDate = globalThis.Date;
  const nowMs = new RealDate(2026, 11, 14, 9, 32).getTime();
  globalThis.Date = class extends RealDate {
    constructor(...args) { super(...(args.length === 0 ? [nowMs] : args)); }
    static now() { return nowMs; }
  };
  try {
    await scheduler.scheduleBeforeClassWindow();
  } finally {
    globalThis.Date = RealDate;
  }
  assert.deepEqual(
    reminder.__state.published.map((p) => [p.request.title, p.request.dateTime.hour, p.request.dateTime.minute]),
    [['课2', 9, 35]]);
});

// ═══════════ 任务 6: wc_notif_channel_daily 死键 ═══════════

test('wc_notif_channel_daily is absent from all six locales and no code or comment references it', () => {
  for (const locale of LOCALES) {
    assert.ok(!stringTables[locale].has('wc_notif_channel_daily'), `${locale} still defines the dead key`);
    assert.ok(!stringTables[locale].has('wc_notif_channel_daily_desc'), `${locale} still defines the dead desc key`);
  }
  const etsRoot = path.join(ROOT, 'entry/src/main/ets');
  const offenders = [];
  const walk = (dir) => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name.endsWith('.ets') && fs.readFileSync(full, 'utf8').includes('wc_notif_channel_daily')) {
        offenders.push(full);
      }
    }
  };
  walk(etsRoot);
  assert.deepEqual(offenders, []);
});

test('live Android channel-name keys notif_channel_daily/_desc stay defined in all six locales', () => {
  // Android CourseNotificationScheduler.kt:81-83 用 notif_channel_daily 注册通知渠道 — 活键, 不得误删
  for (const locale of LOCALES) {
    assert.ok(stringTables[locale].has('notif_channel_daily'), locale);
    assert.ok(stringTables[locale].has('notif_channel_daily_desc'), locale);
  }
});

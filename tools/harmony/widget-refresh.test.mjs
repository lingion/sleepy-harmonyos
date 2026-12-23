// 小组件取数与刷新的行为测试: 加载真实源码, 只替换系统接口、数据库和偏好。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ts = createRequire(new URL('../../package.json', import.meta.url))('typescript');
const ETS = path.join(ROOT, 'entry/src/main/ets');

function loadWith(relative, stubs) {
  const compiled = ts.transpileModule(fs.readFileSync(path.join(ETS, relative), 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename: relative })((spec) => {
    assert.ok(Object.hasOwn(stubs, spec), `缺少替身: ${spec}`);
    return stubs[spec];
  }, module, module.exports);
  return module.exports;
}
const hilog = { info() {}, warn() {}, error() {} };

// ── 选表 ──
function resolver({ tables = [], counts = {}, selected = null, bound = null, dbError = null, queryError = null }) {
  const db = {
    timeTableDao: {
      getAll: async () => { if (queryError) throw queryError; return tables; },
      getById: async (id) => tables.find((t) => t.id === id) ?? null,
    },
    courseDao: { countByTable: async (id) => counts[id] ?? 0 },
    periodTableDao: { getById: async () => null },
  };
  return loadWith('widgets/WidgetTableResolver.ets', {
    '@kit.AbilityKit': {}, '../model/ScheduleData': {}, '../model/PeriodTableData': {},
    '../database/SleepyDatabase': {
      SleepyDatabase: { getInstance: () => null, init: async () => { if (dbError) throw dbError; return db; } },
    },
    '../utils/AppPrefs': {
      getCurrentTableId: () => selected, getCurrentTableIdWithoutContext: () => selected, prefsContextOrNull: () => ({}),
    },
    './WidgetBindingPrefs': { getWidgetTableBinding: () => bound },
  });
}
const table = (id, isDefault = false) => ({ id, isDefault, name: `表${id}`, periodTableId: null });

test('数据库打不开或查询失败时抛错, 不当作没有课表', async () => {
  for (const opts of [{ dbError: new Error('locked') }, { queryError: new Error('io') }]) {
    const { WidgetTableResolver, WidgetReadError } = resolver(opts);
    await assert.rejects(WidgetTableResolver.requireTableForForm({}, '1'), WidgetReadError);
    // 其余调用方沿用返回 null 的旧约定
    assert.equal(await WidgetTableResolver.resolveTableForForm({}, '1'), null);
  }
});

test('只有一张课表都没有时才返回 null', async () => {
  const none = resolver({});
  assert.equal(await none.WidgetTableResolver.requireTableForForm({}, '1'), null);
  const empty = resolver({ tables: [table(1), table(2, true)] });
  assert.equal((await empty.WidgetTableResolver.requireTableForForm({}, '1')).id, 2);
  const noDefault = resolver({ tables: [table(7)] });
  assert.equal((await noDefault.WidgetTableResolver.requireTableForForm({}, '1')).id, 7);
});

test('选表顺序: 绑定表, 当前选中, 有课的默认表, 课最多的表', async () => {
  const tables = [table(1, true), table(2), table(3)];
  const pick = async (o) => (await resolver({ tables, ...o }).WidgetTableResolver.requireTableForForm({}, '1')).id;
  assert.equal(await pick({ counts: { 1: 1, 2: 5 }, selected: 2, bound: 3 }), 3);
  assert.equal(await pick({ counts: { 1: 1, 2: 5 }, selected: 3 }), 3);
  assert.equal(await pick({ counts: { 1: 1, 2: 5 } }), 1);
  assert.equal(await pick({ counts: { 2: 2, 3: 5 } }), 3);
  assert.equal(await pick({ counts: { 1: 1 }, bound: 99 }), 1); // 绑定的课表已删除
});

// ── 主 App 刷新 ──
function updater({ forms, publish }) {
  return loadWith('widgets/WidgetUpdater.ets', {
    '@kit.AbilityKit': {}, '@kit.PerformanceAnalysisKit': { hilog },
    '@kit.FormKit': { formProvider: { getPublishedRunningFormInfos: async () => forms }, formInfo: {} },
    '../utils/AppPrefs': { prefsContextOrNull: () => ({}) },
    '../utils/WidgetDateNavPrefs': { reloadTodayNav() {} },
    './WidgetPublisher': { WidgetPublisher: class { publish(...a) { return publish(...a); } } },
  }).WidgetUpdater;
}
const FORMS = [{ formId: 'a', formName: 'TodayWidgetCard', dimension: 2 }, { formId: 'b', formName: 'WeekGridWidgetCard', dimension: 4 }];

test('主 App 刷新时逐张推完整数据, 带上卡片名和尺寸', async () => {
  const calls = [];
  await updater({ forms: FORMS, publish: async (...a) => { calls.push(a); } }).refreshAll();
  assert.deepEqual(calls, [['a', 'TodayWidgetCard', '2'], ['b', 'WeekGridWidgetCard', '4']]);
});

test('一张失败不影响其他卡片, 只重试失败的那张, 用尽次数后抛错', async () => {
  const calls = [];
  const u = updater({ forms: FORMS, publish: async (id) => { calls.push(id); if (id === 'a') throw new Error('x'); } });
  await assert.rejects(u.refreshAll(), /1 form/);
  assert.deepEqual(calls, ['a', 'b', 'a', 'a']);
});

test('刷新途中数据又变了: 不并发推送, 结束后补跑一轮, 两个调用都等到最新数据', async () => {
  let active = 0; let peak = 0; let value = 1; const shown = [];
  const u = updater({ forms: [FORMS[0]], publish: async () => {
    active++; peak = Math.max(peak, active);
    const read = value;
    await new Promise((r) => setTimeout(r, 10));
    shown.push(read); active--;
  } });
  const first = u.refreshAll();
  await new Promise((r) => setTimeout(r, 3));
  value = 2;
  await Promise.all([first, u.refreshAll()]);
  assert.equal(peak, 1);
  assert.deepEqual(shown, [1, 2]);
});

test('生产代码里没有任何地方向卡片推空对象', () => {
  const walk = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (
    e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith('.ets') ? [path.join(d, e.name)] : []));
  const bad = walk(ETS).filter((f) => /createFormBindingData\(\s*(\{\s*\})?\s*\)/.test(fs.readFileSync(f, 'utf8')));
  assert.deepEqual(bad, []);
});

// ── 添加卡片 ──
function widgetAbility({ log = [], failures = 0 }) {
  return loadWith('widgets/ScheduleWidget.ets', {
    '@kit.AbilityKit': {}, '@kit.PerformanceAnalysisKit': { hilog },
    '@kit.FormKit': {
      FormExtensionAbility: class { context = {}; }, formBindingData: { createFormBindingData: (d) => d },
      formInfo: { FormParam: { IDENTITY_KEY: 'id', NAME_KEY: 'name', DIMENSION_KEY: 'dim' } },
    },
    './WidgetData': { initStr() {} }, 
    '../utils/AppPrefs': { AppPrefs: { init() {}, reloadFromDisk: (_c, files) => log.push(['reload', ...files]) } },
    './WidgetCards': {
      parseCardEvent: (m) => ({ target: m }), TODAY_NAV_PREV: 'prev', TODAY_NAV_NEXT: 'next', TODAY_NAV_RESET: 'reset',
    }, '../utils/WidgetDateNavPrefs': {}, './WidgetBindingPrefs': {},
    './TodayWidgetAppearance': {},
    './WidgetPublisher': {
      FormLoadingData: class { loading = 1; },
      WidgetPublisher: class {
        async publish(...a) { log.push(a); if (failures-- > 0) throw new Error('locked'); }
        handleTodayNav(...a) { log.push(a); }
      },
    },
  }).default;
}
const RELOAD = ['reload', 'widget_instance_prefs'];

test('添加卡片后立即取数推送, 首次失败会再试', async () => {
  const log = [];
  const Ability = widgetAbility({ log, failures: 1 });
  const first = new Ability().onAddForm({ parameters: { id: '42', name: 'TodayWidgetCard', dim: 2 } });
  assert.equal(first.loading, 1);
  await new Promise((r) => setTimeout(r, 1100));
  const card = ['42', 'TodayWidgetCard', '2'];
  assert.deepEqual(log, [RELOAD, card, RELOAD, card]);
});

test('卡片进程常驻时, 定时刷新和今日翻页都先从磁盘重读设置再取数', async () => {
  const log = [];
  const ability = new (widgetAbility({ log }))();
  await ability.onUpdateForm('7');
  ability.onFormEvent('7', 'next');
  assert.deepEqual(log, [RELOAD, ['7'], RELOAD, ['7', 'next']]);
});

// ── 点击卡片 ──
const { readDeepLink } = loadWith('entryability/CardDeepLink.ets', { '@kit.AbilityKit': {} });
test('点击参数平铺或打包成 JSON 字符串都能解析出同样的目标', () => {
  const params = { target: 'today', courseId: 12, day: 3, startNode: 2 };
  const flat = readDeepLink({ parameters: { ...params } });
  assert.equal(flat.target, 'today');
  assert.equal(flat.courseId, 12);
  assert.deepEqual(readDeepLink({ parameters: { params: JSON.stringify(params) } }), flat);
  assert.deepEqual(readDeepLink({ parameters: { params } }), flat);
});
test('点编辑按钮时, 卡片没带实例编号就用系统给的编号', () => {
  const p = readDeepLink({ parameters: { params: '{"target":"widgetConfigure"}', 'ohos.extra.param.key.form_identity': '77' } });
  assert.equal(p.target, 'widgetConfigure');
  assert.equal(p.widgetFormId, '77');
});
test('普通启动或损坏的参数不产生跳转, 也不抛错', () => {
  assert.equal(readDeepLink({}), null);
  assert.equal(readDeepLink({ parameters: { params: '{bad' } }), null);
});

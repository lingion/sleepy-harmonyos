// 改时间/改时区后重排提醒 — 对齐 Android BootReceiver (lingion/sleepy#566)。
// 执行 EntryAbility 本体, 系统事件与排程器换成记录调用的替身。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const source = fs.readFileSync(new URL('../../entry/src/main/ets/entryability/EntryAbility.ets', import.meta.url), 'utf8')
  .replace(/^\uFEFF/, '');

const TIME = 'usual.event.TIME_CHANGED';
const ZONE = 'usual.event.TIMEZONE_CHANGED';

function launch({ consented = true } = {}) {
  const calls = { schedule: 0, widgets: 0, live: 0, unsubscribed: [] };
  const subscriptions = [];
  const commonEventManager = {
    Support: { COMMON_EVENT_TIME_CHANGED: TIME, COMMON_EVENT_TIMEZONE_CHANGED: ZONE },
    createSubscriberSync: (info) => ({ info }),
    subscribe: (subscriber, callback) => subscriptions.push({ subscriber, callback }),
    unsubscribe: (subscriber) => calls.unsubscribed.push(subscriber),
  };
  const noop = () => {};
  // 本测试不关心的启动步骤一律空实现
  const anything = () => new Proxy({ __esModule: true }, {
    get: (target, key) => key in target ? target[key] : noop,
  });
  const stubs = {
    '@kit.AbilityKit': { UIAbility: class { context = {}; } },
    '@kit.BasicServicesKit': { commonEventManager },
    '@kit.PerformanceAnalysisKit': { hilog: { info: noop, warn: noop, error: noop } },
    '../model/ScheduleRepository': { ScheduleRepository: { setDataChangedHook: noop } },
    '../model/UndoManager': { UndoManager: { applyDepthFromPrefs: noop } },
    '../widgets/CourseNotificationScheduler': { CourseNotificationScheduler: class {
      async scheduleAll() { calls.schedule++; }
    } },
    '../widgets/WidgetUpdater': { WidgetUpdater: { refreshAll: async () => { calls.widgets++; } } },
    '../utils/LiveCard': {
      reconcileLiveCard: async () => { calls.live++; },
      reconcileLiveCardAfterDataChange: noop,
      ensureNotificationPermission: async () => true,
    },
    '../utils/PrivacyConsent': {
      publishPrivacyConsentState: () => consented, hasPrivacyConsent: () => consented, runConsentGatedStartup: noop,
    },
  };
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`)(
    (spec) => stubs[spec] ?? anything(), module, module.exports);
  globalThis.AppStorage ??= { setOrCreate: noop };
  const ability = new module.exports.default();
  ability.onCreate({ parameters: {} }, {});
  return { ability, calls, subscriptions };
}

const settle = () => new Promise((resolve) => setImmediate(resolve));
const reset = (calls) => { calls.schedule = 0; calls.widgets = 0; calls.live = 0; };

test('进程存活时订阅改时间与改时区两个系统事件', () => {
  const { subscriptions } = launch();
  assert.equal(subscriptions.length, 1);
  assert.deepEqual(subscriptions[0].subscriber.info.events, [TIME, ZONE]);
});

test('收到事件后重排提醒、刷新小组件并对账实况卡', async () => {
  const { calls, subscriptions } = launch();
  await settle();
  for (const event of [TIME, ZONE]) {
    reset(calls);
    subscriptions[0].callback(null, { event });
    await settle();
    assert.deepEqual([calls.schedule, calls.widgets, calls.live], [1, 1, 1], event);
  }
});

test('未同意隐私政策时只刷新小组件, 不排程', async () => {
  const { calls, subscriptions } = launch({ consented: false });
  subscriptions[0].callback(null, { event: TIME });
  await settle();
  assert.deepEqual([calls.schedule, calls.widgets, calls.live], [0, 1, 0]);
});

test('销毁时退订', () => {
  const { ability, calls, subscriptions } = launch();
  ability.onDestroy();
  assert.deepEqual(calls.unsubscribed, [subscriptions[0].subscriber]);
});

test('进程不在时发生的改动, 回前台同样重排并刷新', async () => {
  const { ability, calls } = launch();
  await settle();
  reset(calls);
  ability.onForeground();
  await settle();
  assert.deepEqual([calls.schedule, calls.widgets, calls.live], [1, 1, 1]);
});

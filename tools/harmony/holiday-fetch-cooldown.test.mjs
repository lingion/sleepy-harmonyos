// 节假日拉取失败冷却 — 对齐 Android HolidayManager (lingion/sleepy#567)。
// 执行 HolidayManager 本体, 网络与单调时钟换成可控替身。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = new URL('../../entry/src/main/ets/', import.meta.url).pathname;

const BODY = '{"dates":[{"date":"2031-01-01","name":"元旦","type":"public_holiday"}]}';
const YEAR = 2031; // 静态表不覆盖的年份
const MINUTE = 60000;

function setup() {
  const net = { online: false, requests: 0 };
  const clock = { uptime: 1000 };
  const stored = new Map();
  const pref = {
    getSync: (key, fallback) => stored.has(key) ? stored.get(key) : fallback,
    putSync: (key, value) => stored.set(key, value),
    flush: async () => {},
    flushSync: () => {},
  };
  const stubs = {
    '@kit.ArkData': { preferences: { getPreferencesSync: () => pref, removePreferencesFromCacheSync: () => {} } },
    '@kit.AbilityKit': {},
    '@kit.BasicServicesKit': { systemDateTime: { TimeType: { STARTUP: 0, ACTIVE: 1 }, getUptime: () => clock.uptime } },
    '@kit.NetworkKit': { http: { RequestMethod: { GET: 0 }, HttpDataType: { STRING: 0 }, createHttp: () => ({
      request: async () => {
        net.requests++;
        if (!net.online) throw new Error('offline');
        return { responseCode: 200, result: BODY };
      },
      destroy() {},
    }) } },
    './AppPrefs': { registerDiskReloadHook: () => {} },
    './PrefsMirror': { PrefsMirror: { resolve: (name, key, value) => value, set: () => {}, put: () => {}, record: () => {} }, persistPrefs: () => {} },
  };
  const cache = new Map();
  const load = (file) => {
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} };
    cache.set(file, module);
    const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
    }).outputText;
    vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: file })((spec) => {
      if (Object.hasOwn(stubs, spec)) return stubs[spec];
      assert.ok(spec.startsWith('.'), `缺少替身: ${spec}`);
      return load(`${path.resolve(path.dirname(file), spec)}.ets`);
    }, module, module.exports);
    return module.exports;
  };
  return { api: load(path.join(ETS, 'utils/HolidayManager.ets')), net, clock };
}

test('拉取失败后 5 分钟内直接返回空, 仍标记为失败, 之后重试', async () => {
  const { api, net, clock } = setup();
  assert.deepEqual(await api.getYearEntries({}, YEAR), []);
  clock.uptime += MINUTE;
  assert.deepEqual(await api.getYearEntries({}, YEAR), []);
  assert.equal(net.requests, 1);
  assert.equal(api.isYearFetchFailed(YEAR), true);
  clock.uptime += 4 * MINUTE;
  net.online = true;
  assert.equal((await api.getYearEntries({}, YEAR)).length, 1);
  assert.equal(net.requests, 2);
  assert.equal(api.isYearFetchFailed(YEAR), false);
});

test('手动刷新不受冷却限制, 成功后读得到数据', async () => {
  const { api, net } = setup();
  await api.getYearEntries({}, YEAR);
  net.online = true;
  assert.equal((await api.refreshYearEntries({}, YEAR)).length, 1);
  assert.equal(net.requests, 2);
  assert.equal((await api.getYearEntries({}, YEAR)).length, 1);
  assert.equal(net.requests, 2);
});

test('冷却按年份分开', async () => {
  const { api, net } = setup();
  await api.getYearEntries({}, YEAR);
  await api.getYearEntries({}, YEAR + 1);
  assert.equal(net.requests, 2);
});

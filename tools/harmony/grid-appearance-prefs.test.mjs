// 网格卡片文字与节次栏尺寸偏好的读写 — 对齐安卓 util/GridAppearancePrefsTest.kt(v1.1.3)。
// 默认值/往返/越界收口三组用例, 执行 GridCardTextSpec.ets 与 PeriodHeaderFormatter.ets 本体,
// preferences/Context/AppStorage 换成可控替身 (与 holiday-fetch-cooldown.test.mjs 同一手法)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = new URL('../../entry/src/main/ets/', import.meta.url).pathname;

function setup() {
  const stored = new Map();
  const storage = new Map();
  globalThis.AppStorage = {
    setOrCreate: (k, v) => storage.set(k, v),
    get: (k) => storage.get(k),
    set: (k, v) => storage.set(k, v),
  };
  const pref = {
    getSync: (key, fallback) => (stored.has(key) ? stored.get(key) : fallback),
    putSync: (key, value) => stored.set(key, value),
    flush: async () => {},
    flushSync: () => {},
  };
  const stubs = {
    '@kit.ArkData': { preferences: { getPreferencesSync: () => pref, removePreferencesFromCacheSync: () => {} } },
    '@kit.AbilityKit': {},
    './PrefsMirror': {
      PrefsMirror: {
        resolve: (name, key, value) => value,
        get: () => undefined,
        set: () => {},
        put: () => {},
        record: () => {},
      },
    },
  };
  const cache = new Map();
  const load = (file) => {
    if (cache.has(file)) {
      return cache.get(file).exports;
    }
    const module = { exports: {} };
    cache.set(file, module);
    const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
    }).outputText;
    vm.runInThisContext(`(function(require, module, exports) {${js}\n})`, { filename: file })((spec) => {
      if (Object.hasOwn(stubs, spec)) {
        return stubs[spec];
      }
      assert.ok(spec.startsWith('.'), `缺少替身: ${spec}`);
      return load(`${path.resolve(path.dirname(file), spec)}.ets`);
    }, module, module.exports);
    return module.exports;
  };
  return {
    cardText: load(path.join(ETS, 'utils/GridCardTextSpec.ets')),
    header: load(path.join(ETS, 'utils/PeriodHeaderFormatter.ets')),
  };
}

const context = {};

test('未设置时的默认值等于引入设置前的外观', () => {
  const { cardText, header } = setup();
  const spec = cardText.getGridCardText(context);
  assert.equal(spec.name.scale, 1);
  assert.equal(spec.name.maxLines, 6);
  assert.equal(spec.name.x, 0.5);
  assert.equal(spec.name.y, 0.5);
  assert.equal(spec.sub.scale, 1);
  assert.equal(spec.sub.maxLines, 2);
  assert.equal(spec.sub.x, 0.5);
  assert.equal(spec.sub.y, 1);
  assert.equal(header.getPeriodHeaderFontScale(context), 1);
  assert.equal(header.getPeriodHeaderWidthScale(context), 1);
});

test('课程名/副信息八个字段各自往返不丢不串', () => {
  const { cardText } = setup();
  const spec = new cardText.GridCardTextSpec(
    new cardText.GridTextSpec(1.25, 3, 0.1, 0.2),
    new cardText.GridTextSpec(0.8, 4, 0.9, 0.6),
  );
  cardText.setGridCardText(context, spec);
  const read = cardText.getGridCardText(context);
  assert.ok(cardText.equalsGridCardTextSpec(spec, read), JSON.stringify(read));
});

test('越界值在写入时收口到合法范围', () => {
  const { cardText, header } = setup();
  cardText.setGridCardText(context, new cardText.GridCardTextSpec(
    new cardText.GridTextSpec(9, 99, -1, 2),
    new cardText.GridTextSpec(0, 0, 2, -1),
  ));
  const read = cardText.getGridCardText(context);
  assert.equal(read.name.scale, 1.6);
  assert.equal(read.name.maxLines, 10);
  assert.equal(read.name.x, 0);
  assert.equal(read.name.y, 1);
  assert.equal(read.sub.scale, 0.7);
  assert.equal(read.sub.maxLines, 1);
  assert.equal(read.sub.x, 1);
  assert.equal(read.sub.y, 0);

  header.setPeriodHeaderFontScale(context, 5);
  header.setPeriodHeaderWidthScale(context, 0);
  assert.equal(header.getPeriodHeaderFontScale(context), 1.5);
  assert.equal(header.getPeriodHeaderWidthScale(context), 0.7);
});

test('八个键一次写入只广播一次版本号, 冷启动发布函数无条件 +1', () => {
  const { cardText } = setup();
  assert.equal(globalThis.AppStorage.get(cardText.STORAGE_KEY_GRID_CARD_TEXT_VERSION), undefined);
  cardText.setGridCardText(context, cardText.defaultGridCardTextSpec());
  assert.equal(globalThis.AppStorage.get(cardText.STORAGE_KEY_GRID_CARD_TEXT_VERSION), 1);
  cardText.setGridCardText(context, cardText.defaultGridCardTextSpec());
  assert.equal(globalThis.AppStorage.get(cardText.STORAGE_KEY_GRID_CARD_TEXT_VERSION), 2, '每次写入只加一次, 不是按字段数累加');
  cardText.publishGridCardTextPrefs(context);
  assert.equal(globalThis.AppStorage.get(cardText.STORAGE_KEY_GRID_CARD_TEXT_VERSION), 3,
    '恢复备份后的重新发布必须能让版本号前进, 不能只在未设置时才赋初值');
});

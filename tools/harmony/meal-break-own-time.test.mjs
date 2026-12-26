// 午休识别按课程自己的时间 — 对齐 Android MealBreakDetectorTest (lingion/sleepy#569)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = new URL('../../entry/src/main/ets/', import.meta.url).pathname;

const cache = new Map();
function load(file) {
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: file })((spec) => {
    if (!spec.startsWith('.')) return {};
    return load(`${path.resolve(path.dirname(file), spec)}.ets`);
  }, module, module.exports);
  return module.exports;
}

const { MealBreakDetector } = load(path.join(ETS, 'utils/MealBreakDetector.ets'));
const { effectiveCourseTime } = load(path.join(ETS, 'utils/TimeTableUtils.ets'));

const NOON = JSON.stringify([['10:00', '10:45'], ['11:00', '11:45'], ['13:15', '14:00']]
  .map(([start, end], i) => ({ node: i + 1, start, end })));
const own = (startTime, endTime, isIrregularTime = true) =>
  ({ startNode: 1, step: 1, ownTime: true, isIrregularTime, startTime, endTime });
const breaks = (course) => MealBreakDetector.detect(NOON, [course]).map((b) => [b.afterRowIndex, b.minutes]);

test('自定义时间占用午休时不画长休息', () => {
  assert.deepEqual(breaks(own('11:30', '12:30')), []);
});

test('只标了 ownTime 的导入课同样按自己的时间', () => {
  assert.deepEqual(breaks(own('11:30', '12:30', false)), []);
});

test('恰好在午休开始时下课仍算长休息', () => {
  assert.deepEqual(breaks(own('11:00', '11:45', false)), [[1, 90]]);
});

test('自定义时间接受单位数小时与秒, 输出归一为 HH:mm', () => {
  assert.deepEqual(effectiveCourseTime(true, ' 8:00 ', '9:5:30', 1, 1, NOON), ['08:00', '09:05']);
  for (const bad of ['', '8', '24:00', '08:60', 'a:00', '08:00:60']) {
    assert.equal(effectiveCourseTime(true, bad, '10:00', 1, 1, NOON), null, bad);
  }
});

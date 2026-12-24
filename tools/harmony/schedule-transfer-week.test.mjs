// 周视图调休回归: 每一列按该列日期取课, 「改这一次」按点击列取日期。执行真实 .ets 源码。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = path.join(ROOT, 'entry/src/main/ets');
const anySystem = new Proxy({}, { get: () => ({}) });

const cache = new Map();
function load(abs) {
  const file = abs.endsWith('.ets') ? abs : `${abs}.ets`;
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  const req = (s) => (s.startsWith('@') ? anySystem : load(path.resolve(path.dirname(file), s)));
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: file })(req, module, module.exports);
  return module.exports;
}
const at = (rel) => load(path.join(ETS, rel));

const { HolidayTransferOps } = at('utils/HolidayTransferOps.ets');
const { CourseEntity } = at('model/ScheduleData.ets');
const { DateUtils } = at('utils/DateUtils.ets');

const START = '2026-09-07'; // 第 1 周周一
const course = (id, day, extra = {}) => new CourseEntity(
  { id, tableId: 1, courseName: `c${id}`, day, startNode: 1, step: 2, startWeek: 1, endWeek: 18, ...extra });
// 第 4 周周四放假, 补到第 5 周周六
const transfers = [{ sourceDate: '2026-10-01', targetDate: '2026-10-10', segmentId: '' }];
const rows = [course(1, 4, { endWeek: 4 }), course(2, 1), course(3, 6, { startWeek: 4, endWeek: 4 })];
const week = (n, list = transfers) => HolidayTransferOps.coursesForWeek(n, START, 18, rows, list)
  .map((c) => `${c.id}@${c.day}`).sort();

test('跨周补班: 放假日列清空, 补班列显示来源周的课', () => {
  assert.deepEqual(week(4), ['2@1', '3@6']);
  assert.deepEqual(week(5), ['1@6', '2@1']);
  assert.equal(rows[0].day, 4, '只生成显示副本');
});

test('来源日与补班日星期相同也要换周取课', () => {
  const sameDow = [{ sourceDate: '2026-10-01', targetDate: '2026-10-08', segmentId: '' }];
  assert.deepEqual(week(4, sameDow), ['2@1', '3@6']);
  assert.deepEqual(week(5, sameDow), ['1@4', '2@1']);
});

test('没有调休时仍按周次过滤', () => {
  assert.deepEqual(week(4, []), ['1@4', '2@1', '3@6']);
});

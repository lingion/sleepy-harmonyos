// 带季节作息的节次表在课程编辑页增改课前课后节次: 只并入那几行, 不能用当季整串覆盖基准。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import ts from 'typescript';

const ROOT = 'entry/src/main/ets/';
const cache = new Map();
function load(file) {
  const full = path.normalize(ROOT + file);
  if (cache.has(full)) return cache.get(full).exports;
  const module = { exports: {} };
  cache.set(full, module);
  const js = ts.transpileModule(fs.readFileSync(full, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const stub = new Proxy(function () {}, { get: (_t, k) => (k === Symbol.toPrimitive ? () => '' : k === 'then' ? undefined : stub), apply: () => stub });
  const require = id => id.startsWith('.')
    ? load(path.relative(ROOT, path.join(path.dirname(full), id)) + '.ets') : stub;
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`)(require, module, module.exports);
  return module.exports;
}
const { PeriodTableEntity, mergePeriodRowEdits, dropOrphanRuleSlots } = load('model/PeriodTableData.ets');
const { validateSchedule } = load('model/EffectivePeriodResolver.ets');
const { insertEdgeNode, updateEdgeNodeTimes } = load('utils/TimeTableUtils.ets');

const BASE = JSON.stringify([
  { node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' },
]);
const COMBO = JSON.stringify({ name: '冬夏', publicSchedules: [{ name: '夏季', startDate: '2026-05-01',
  endDate: '2026-09-30', timeSlots: [{ number: 2, startTime: '09:05', endTime: '09:50' }] }] });
const SUMMER = 20260601;
const WINTER = 20261201;
const period = () => new PeriodTableEntity({ id: 1, timeJson: BASE, comboScheduleJson: COMBO });
const at = (p, date) => JSON.parse(validateSchedule(p.timeJson, p.comboScheduleJson).resolve(date))
  .map(r => `${r.node} ${r.start}-${r.end}`);

for (const [edge, node, start, end] of [['after', 3, '10:00', '10:45'], ['before', 0, '07:10', '07:50']]) {
  test(`当季新增${edge}节次只并入新行, 基准不变且两个版本都能解析到`, () => {
    const p = period();
    const shown = p.effectiveTimeJson(SUMMER);
    mergePeriodRowEdits(p, shown, insertEdgeNode(shown, edge, start, end));
    assert.deepEqual(at(p, WINTER), ['1 08:00-08:45', '2 08:55-09:40', `${node} ${start}-${end}`]);
    assert.deepEqual(at(p, SUMMER), ['1 08:00-08:45', '2 09:05-09:50', `${node} ${start}-${end}`]);
  });
}

test('改过的节次同时写进基准与带该节次差异项的版本', () => {
  const p = period();
  p.timeJson = insertEdgeNode(p.timeJson, 'after', '10:00', '10:45');
  const combo = JSON.parse(p.comboScheduleJson);
  combo.publicSchedules[0].timeSlots.push({ number: 3, startTime: '10:10', endTime: '10:55' });
  p.comboScheduleJson = JSON.stringify(combo);
  const shown = p.effectiveTimeJson(SUMMER);
  mergePeriodRowEdits(p, shown, updateEdgeNodeTimes(shown, 3, '11:00', '11:45'));
  assert.equal(at(p, SUMMER)[2], '3 11:00-11:45');
  assert.equal(at(p, WINTER)[2], '3 11:00-11:45');
  assert.equal(at(p, WINTER)[1], '2 08:55-09:40');
});

test('基准回收节次后版本里的悬空差异项一并去掉', () => {
  const p = period();
  p.timeJson = JSON.stringify([JSON.parse(BASE)[0]]);
  dropOrphanRuleSlots(p);
  assert.deepEqual(at(p, SUMMER), ['1 08:00-08:45']);
});

test('保存管线只在没有季节作息时整串写入', () => {
  const repo = fs.readFileSync(ROOT + 'model/ScheduleRepository.ets', 'utf8');
  const body = repo.match(/async saveCourseDraft\([\s\S]*?\n  \}/)[0];
  assert.match(body, /if \(p\.comboScheduleJson\.trim\(\) === ''\) \{\s*p\.timeJson = timeJson;[\s\S]*mergePeriodRowEdits\(p, expectedTable\.timeJson, timeJson\)/);
});

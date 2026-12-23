// 绑定作息的课表: 页面拿到的是套用作息后的值, 库里课表行是绑定前的旧值。
// 保存校验必须放行这种差异, 同时仍拦住真正的并发改动; 编辑页的时间底稿必须来自作息行。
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
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const stub = new Proxy(function () {}, { get: (_t, k) => (k === Symbol.toPrimitive ? () => '' : k === 'then' ? undefined : stub), apply: () => stub });
  const require = id => {
    if (!id.startsWith('.')) return stub;
    const rel = path.relative(ROOT, path.join(path.dirname(full), id)) + '.ets';
    return /^model\//.test(rel) && !/Repository|Undo/.test(rel) ? load(rel) : stub;
  };
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`)(require, module, module.exports);
  return module.exports;
}
const { TimeTableEntity } = load('model/ScheduleData.ets');
const { PeriodTableEntity, hydrateTable } = load('model/PeriodTableData.ets');
const { tableEquals, tableEqualsForSave } = load('model/RowKeyDiffer.ets');
const page = fs.readFileSync(ROOT + 'pages/AddCoursePage.ets', 'utf8');
const repo = fs.readFileSync(ROOT + 'model/ScheduleRepository.ets', 'utf8');

const OLD = '[{"node":1,"start":"08:00","end":"08:45"}]';
const NEW = '[{"node":1,"start":"08:30","end":"09:15"}]';
const raw = extra => new TimeTableEntity({ id: 7, createdAt: 1, name: '课表', nodesPerDay: 10, timeJson: OLD, periodTableId: 3, ...extra });
const period = new PeriodTableEntity({ id: 3, createdAt: 1, updatedAt: 1, name: '春季', nodesPerDay: 12, timeJson: NEW, smartConfigJson: '{"a":1}' });

test('套用作息后的课表与库中原表比较: 逐字段不等, 保存校验放行', () => {
  const shown = hydrateTable(raw(), period);
  assert.equal(shown.timeJson, NEW);
  assert.equal(shown.nodesPerDay, 12);
  assert.equal(tableEquals(raw(), shown), false);
  assert.equal(tableEqualsForSave(raw(), shown), true);
  assert.equal(tableEqualsForSave(raw(), raw()), true, '传原表的调用方不受影响');
});

test('课表其余字段被别处改过仍判为过期; 未绑定作息时时间表改动也判为过期', () => {
  const shown = hydrateTable(raw(), period);
  assert.equal(tableEqualsForSave(raw({ name: '改名' }), shown), false);
  assert.equal(tableEqualsForSave(raw({ startDate: '2026-09-01' }), shown), false);
  assert.equal(tableEqualsForSave(raw({ periodTableId: 4 }), shown), false);
  assert.equal(tableEqualsForSave(raw({ periodTableId: null }), raw({ periodTableId: null, timeJson: NEW })), false);
});

test('套用作息不改原对象, 作息已删时原样返回', () => {
  const table = raw();
  hydrateTable(table, period);
  assert.equal(table.timeJson, OLD);
  assert.equal(hydrateTable(table, null), table);
});

test('两条课程保存管线都用保存校验口径, 作息行仍单独比较', () => {
  for (const name of ['saveCourseDraft', 'saveOccurrence']) {
    const body = repo.match(new RegExp(`async ${name}\\([\\s\\S]*?\\n  \\}`))[0];
    assert.match(body, /!tableEqualsForSave\(table, expectedTable\)/, name);
    assert.match(body, /!periodEquals\(period, expectedPeriod\)/, name);
  }
});

test('课程编辑页只通过套用作息的入口载入课表', () => {
  assert.equal((page.match(/repo\.getTable\(/g) ?? []).length, 1);
  assert.match(page, /this\.table = raw === null \? null : hydrateTable\(raw, this\.expectedPeriod\)/);
});

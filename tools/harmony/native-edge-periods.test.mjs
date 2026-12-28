// sleepy-v1 的课前时段(节号 <=0)、回车归一、二次表头, 以及作息表合并对课前时段的保留。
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

const cache = new Map();
function load(file) {
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const stubs = {
    '@kit.AbilityKit': {},
    '../utils/AppPrefs': { prefsContextOrNull: () => null },
    './AppPrefs': { prefsContextOrNull: () => null },
  };
  const requireLocal = (id) => {
    if (stubs[id]) return stubs[id];
    assert.ok(id.startsWith('.'), `缺少替身: ${id}`);
    return load(`${path.resolve(path.dirname(file), id)}.ets`);
  };
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${code}\n})`, { filename: file })(
    requireLocal, module, module.exports);
  return module.exports;
}

const parser = load(path.join(ETS, 'parser/SleepyNativeParser.ets'));
const exporter = load(path.join(ETS, 'parser/SleepyNativeExporter.ets'));
const timeUtils = load(path.join(ETS, 'utils/TimeTableUtils.ets'));
const { CourseEntity } = load(path.join(ETS, 'model/ScheduleData.ets'));

const EDGE_JSON = '[{"node":-1,"start":"06:30","end":"07:10","edge":"before"},' +
  '{"node":0,"start":"07:20","end":"08:00","edge":"before"},' +
  '{"node":1,"start":"08:20","end":"09:05"}]';

const course = (name, startNode, extra = {}) => new CourseEntity({
  courseName: name, day: 1, startNode: startNode, step: 1, startWeek: 1, endWeek: 16, ...extra,
});
const parse = (text) => parser.parseNative(text, 0, '', text);
const file = (...lines) => ['#sleepy-v1', 'T表|2026-09-07|20|12', ...lines].join('\n');
const shape = (rows) => rows.map((r) => [r.node, r.start, r.end, r.edgeClass ?? '']);

test('课前时段往返后节号、节次时间与 edge 标记都保留', () => {
  const courses = [course('晨跑', -1), course('早读', 0), course('高数', 1)];
  const text = exporter.exportNativeFile('表', '2026-09-07', 20, 12, EDGE_JSON, courses,
    new exporter.PeriodTableExport(3, '作息', 12, EDGE_JSON));
  const result = parse(text);
  assert.deepEqual(result.courses.map((c) => [c.courseName, c.startNode, c.step, c.isIrregularNode]).sort((a, b) => a[1] - b[1]),
    [['晨跑', -1, 1, true], ['早读', 0, 1, true], ['高数', 1, 1, false]]);
  assert.deepEqual(JSON.parse(result.timeJson), JSON.parse(EDGE_JSON));
  assert.deepEqual(JSON.parse(result.periodTable.timeJson), JSON.parse(EDGE_JSON));
  assert.deepEqual(result.droppedLines, []);
});

test('跨 0 的节次区间可解析, 低于 -30 的时间行丢弃', () => {
  const result = parse(file('N-30|01:00|01:30', 'N-31|00:10|00:40', 'N-1|06:30|07:10',
    'N0|07:20|08:00', 'C早课|1|-1-0|1-16'));
  assert.deepEqual(result.courses.map((c) => [c.startNode, c.step]), [[-1, 2]]);
  assert.deepEqual(JSON.parse(result.timeJson).map((r) => r.node), [-30, -1, 0]);
  assert.equal(result.droppedLines.length, 1);
});

test('只在 Pn 里声明的课前节号同样保留', () => {
  const result = parse(file('P作息|1|12', 'Pn0|07:20|08:00', 'C早读|1|0|1-16'));
  assert.equal(result.courses[0].startNode, 0);
});

test('未声明时间行的课前节号钳到第 1 节并上报', () => {
  const one = parse(file('C早读|1|0|1-16'));
  assert.deepEqual([one.courses[0].startNode, one.courses[0].step, one.courses[0].isIrregularNode], [1, 1, false]);
  assert.equal(one.droppedLines.length, 1);
  const range = parse(file('C早读|1|-2--1|1-16'));
  assert.deepEqual([range.courses[0].startNode, range.courses[0].step], [1, 1]);
  const spanning = parse(file('C早读|1|0-2|1-16'));
  assert.deepEqual([spanning.courses[0].startNode, spanning.courses[0].step], [1, 2]);
});

test('第二个 T 表头进丢弃列表并给出二次表头提示', () => {
  const result = parse(file('C高数|1|1|1-16', 'T另一张表|2026-09-07|20|12'));
  assert.equal(result.tableName, '表');
  assert.equal(result.droppedLines.length, 1);
  const single = parse(file('C高数|1|1|1-16'));
  assert.equal(result.warnings.length, single.warnings.length + 1);
});

test('导出前把回车归一为换行, 不让它切断整行', () => {
  assert.equal(exporter.sleepyEscape('a\r\nb\rc'), 'a\\nb\\nc');
  const text = exporter.exportNativeFile('表', '2026-09-07', 20, 12, '',
    [course('高数', 1, { note: '带电脑\r交作业' })]);
  assert.ok(!text.includes('\r'));
  const result = parse(text);
  assert.equal(result.courses[0].note, '带电脑\n交作业');
  assert.deepEqual(result.droppedLines, []);
});

test('合并作息表时课前时段原样保留并排在第 1 节之前', () => {
  const merged = timeUtils.parseTimeSlotRows(timeUtils.mergeMostComplete('', EDGE_JSON, 2));
  assert.deepEqual(merged.map((r) => r.node), [-1, 0, 1, 2]);
  assert.deepEqual(shape(merged).slice(0, 2),
    [[-1, '06:30', '07:10', 'before'], [0, '07:20', '08:00', 'before']]);
});

test('课前时段: 来入方缺时间时沿用现有行', () => {
  const current = '[{"node":0,"start":"07:20","end":"08:00","edge":"before"}]';
  const incoming = '[{"node":0,"start":"","end":"","edge":"before"}]';
  const merged = timeUtils.parseTimeSlotRows(timeUtils.mergeMostComplete(current, incoming, 1));
  assert.deepEqual(shape(merged)[0], [0, '07:20', '08:00', 'before']);
  assert.deepEqual(merged.map((r) => r.node), [0, 1]);
});

test('合并出的标准节次保留来源行的 edge 标记', () => {
  const json = '[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"21:00","end":"","edge":"after"}]';
  const merged = timeUtils.parseTimeSlotRows(timeUtils.mergeMostComplete('', json, 0));
  assert.equal(merged[1].edgeClass, 'after');
});

test('补节次时只参照第 1 节之后的行, 不接在课前时段后面', () => {
  const json = '[{"node":0,"start":"09:00","end":"09:40","edge":"before"}]';
  const merged = timeUtils.parseTimeSlotRows(timeUtils.mergeMostComplete('', json, 1));
  assert.deepEqual(merged.map((r) => r.node), [0, 1]);
  assert.equal(merged[1].start, '08:00');
});

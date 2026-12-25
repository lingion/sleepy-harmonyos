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

const page = fs.readFileSync(path.join(ETS, 'pages/SchedulePage.ets'), 'utf8');
function openEditor(projected, detailWeek) {
  const from = page.indexOf('  openOccurrenceEditor(): void {');
  const body = page.slice(from, page.indexOf('\n  }\n', from) + 4);
  const js = ts.transpileModule(`class P { ${body} }; P`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  const asked = [];
  const toasts = [];
  const P = vm.runInNewContext(js, {
    DateUtils,
    $r: (key) => key,
    CourseOccurrences: { resolve: (row, date, list) => {
      asked.push(date);
      return HolidayTransferOps.courseDateForDate(date, list) === null ? null : { row, date };
    } },
  });
  const self = Object.assign(new P(), { detailCourse: projected, detailWeek, courses: rows, transfers,
    showOccurrenceEditor: false, showCourseDetail: true, currentTable: () => ({ startDate: START }),
    str: (key) => key, toast: (m) => toasts.push(m) });
  self.openOccurrenceEditor();
  return { self, asked, toasts };
}

test('调休挪来的课「改这一次」按点击列的日期打开编辑层', () => {
  const moved = HolidayTransferOps.coursesForWeek(5, START, 18, rows, transfers).find((c) => c.id === 1);
  const { self, asked, toasts } = openEditor(moved, 5);
  assert.deepEqual(asked, ['2026-10-10']);
  assert.equal(self.showOccurrenceEditor, true);
  assert.deepEqual(toasts, []);
});

test('取不到这一次课时给出提示', () => {
  const { self, toasts } = openEditor(course(1, 4), 4); // 10 月 1 日已放假
  assert.equal(self.showOccurrenceEditor, false);
  assert.deepEqual(toasts, ['app.string.occurrence_stale']);
});

const table = fs.readFileSync(path.join(ETS, 'components/CourseTableView.ets'), 'utf8');
const { findClusters } = at('components/ConflictLayout.ets');
function normalCards(courses) {
  const method = (head) => {
    const from = table.indexOf(`  private ${head}(`);
    assert.ok(from >= 0, head);
    return table.slice(from, table.indexOf('\n  }\n', from) + 4);
  };
  const body = ['conflictClustersFor', 'clusteredIds', 'dayNormalCourses', 'dayCourses'].map(method).join('');
  const js = ts.transpileModule(`class V { ${body} }; V`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  const V = vm.runInNewContext(js, { findClusters });
  const view = Object.assign(new V(), { courses, timeJson: '' });
  return (day) => Array.from(view.dayNormalCourses(day), (c) => c.id);
}
const week5 = (list) => normalCards(HolidayTransferOps.coursesForWeek(5, START, 18, list, transfers));

test('原列成簇时, 补班列的同一门课仍显示普通卡', () => {
  const cards = week5([course(1, 4), course(4, 4, { startWeek: 5 })]);
  assert.deepEqual(cards(4), []);
  assert.deepEqual(cards(6), [1]);
});

test('补班列成簇时, 原列的同一门课仍显示普通卡', () => {
  const cards = week5([course(1, 4), course(5, 4, { endWeek: 4 })]);
  assert.deepEqual(cards(4), [1]);
  assert.deepEqual(cards(6), []);
});

// 首页、周视图、冲突卡、底栏与安全区的回归契约。
// 纯函数直接执行真实 .ets 源码, 界面结构用源码断言。
// 安卓真源: ScheduleToolbarLayout.kt, ScheduleScreen.kt TopBar, CourseTableView.kt FullWeekView。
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
const read = (p) => fs.readFileSync(path.join(ETS, p), 'utf8').replace(/^\uFEFF/, '');

/** 执行真实 .ets 纯函数模块, 系统模块用替身 */
function makeLoader(stubs = {}) {
  const cache = new Map();
  function load(abs) {
    const file = abs.endsWith('.ets') ? abs : `${abs}.ets`;
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} };
    cache.set(file, module);
    const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
    }).outputText;
    const req = (s) => {
      if (Object.prototype.hasOwnProperty.call(stubs, s)) return stubs[s];
      assert.ok(s.startsWith('.'), `缺少系统模块替身: ${s} (${file})`);
      return load(path.resolve(path.dirname(file), s));
    };
    vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: file })(req, module, module.exports);
    return module.exports;
  }
  return (rel) => load(path.join(ETS, rel));
}

/** 截出一个方法体 (两空格缩进的结构体成员) */
function member(source, signature) {
  const at = source.indexOf(signature);
  assert.ok(at >= 0, `找不到成员: ${signature}`);
  const end = source.indexOf('\n  }\n', at);
  return source.slice(at, end + 4);
}

// ───────────────────────── 顶栏 ─────────────────────────

const schedule = read('pages/SchedulePage.ets');

test('顶栏三槽在任何宽度与状态组合下互不重叠且不越界', () => {
  const { resolveScheduleToolbarPlan } = makeLoader()('utils/ScheduleToolbarPlan.ets');
  let checked = 0;
  for (let width = 320; width <= 840; width += 4) {
    for (const actionSize of [36, 48]) {
      for (const hasHistory of [false, true]) {
        for (const scaleUncommitted of [false, true]) {
          for (const labelWidth of [28 + 36, 28 + 52, 28 + 90, 28 + 150]) {
            for (const groupedLabelWidth of [32, 44]) {
              const p = resolveScheduleToolbarPlan({
                width, actionSize, hasHistory, scaleUncommitted, labelWidth, groupedLabelWidth });
              const at = JSON.stringify({ width, actionSize, hasHistory, scaleUncommitted, labelWidth, p });
              const eps = 1e-6;
              assert.ok(p.fit > 0 && p.fit <= 1, at);
              assert.ok(p.startX >= -eps, at);
              assert.ok(p.startX + p.startWidth * p.fit <= p.centerX + eps, `左槽压住中槽 ${at}`);
              assert.ok(p.centerX + p.centerWidth * p.fit <= p.endX + eps, `中槽压住右槽 ${at}`);
              assert.ok(p.endX + p.endWidth * p.fit <= width + eps, `右槽越界 ${at}`);
              assert.ok(p.startY >= 6 - eps && p.centerY >= 6 - eps, at);
              checked++;
            }
          }
        }
      }
    }
  }
  assert.ok(checked > 8000);
});

test('顶栏宽度公式与安卓一致', () => {
  const m = makeLoader()('utils/ScheduleToolbarPlan.ets');
  const base = { width: 360, actionSize: 48, hasHistory: true, scaleUncommitted: true, labelWidth: 80, groupedLabelWidth: 32 };
  assert.equal(m.toolbarStartWidth(base, 8, 1), 48 + 73 + 56);
  assert.equal(m.toolbarStartWidth(base, 0, 1), 48 + 65 + 48);
  assert.equal(m.toolbarEndWidth(base, 8, 1), 104);
  assert.equal(m.toolbarCenterWidth(base, true), 64 + 2 + 32);
  assert.equal(m.toolbarCenterWidth(base, false), 96 + 16 + 80);
  // 宽屏走第一档, 不缩放
  const wide = m.resolveScheduleToolbarPlan({ ...base, width: 840 });
  assert.deepEqual([wide.grouped, wide.inset, wide.gap, wide.sideScale, wide.fit], [false, 12, 8, 1, 1]);
});

test('顶栏界面直接读取最新方案, 不再把方案按值传给子构建函数', () => {
  assert.doesNotMatch(schedule, /\w+\(plan: \w+\)/);
  assert.doesNotMatch(schedule, /TopBarCenterSlot\(grouped|TopBarSwitchTableButton\(scale|onTap: \(\) => void, scale|scale: number, onTap/);
  const bar = member(schedule, '  TopBar() {');
  for (const attr of ['startX', 'centerX', 'endX', 'startY', 'centerY', 'endY', 'height']) {
    assert.match(bar, new RegExp(`this\\.toolbarPlan\\(\\)\\.${attr}\\b`));
  }
  // 量测节点不得自带内边距, 否则紧凑序号宽会多算一份
  const measure = bar.slice(bar.indexOf('this.toolbarNumberWidth = ') - 260, bar.indexOf('this.toolbarNumberWidth = '));
  assert.doesNotMatch(measure, /padding\(\{ left: 4/);
});

// ───────────────────────── 周视图 ─────────────────────────

const tableView = read('components/CourseTableView.ets');
const weekView = tableView.slice(tableView.indexOf('export struct FullWeekView'));

test('周视图栏宽、缩放、徽标与等高换算', () => {
  const g = makeLoader()('utils/WeekViewGeometry.ets');
  assert.equal(g.weekLaneWidth(306, 6, 2), 150);
  assert.equal(g.weekLaneWidth(0, 6, 2), 150, '未量到宽度时按满档显示');
  assert.equal(g.weekLaneScale(150), 1);
  assert.equal(g.weekLaneScale(120), 0.8);
  assert.equal(g.weekLaneScale(60), 0.6);
  assert.equal(g.weekLaneHidesSide(109.9), true);
  assert.equal(g.weekLaneHidesSide(110), false);
  // 360 宽七天: 格宽 (360-32-36)/7, 再扣左右各 6
  assert.ok(Math.abs(g.weekStripCellInner(360, 1, 7) - ((360 - 32 - 36) / 7 - 12)) < 1e-9);
  assert.equal(g.weekBadgeText('2 门', 2, 20, 21), '2 门');
  assert.equal(g.weekBadgeText('2 门', 2, 22, 21), '2');
  assert.equal(g.weekStripMinHeight(1, [0, 90, 150, 999], [1, 2]), 166, '取可见天自然高加上下内边距');
  assert.equal(g.weekStripMinHeight(1, [0, 40, 50], [1, 2]), 132);
  assert.equal(g.weekStripMinHeight(0.7, [0, 40, 50], [1, 2]), 132 * 0.7);
});

test('周视图同时段课并排在一行内, 不再把权重当成高度', () => {
  const card = member(weekView, '  DetailDayCard(day: number) {');
  const row = member(weekView, '  WeekLaneRowContent(');
  assert.match(card, /WeekLaneFrame\(/);
  assert.match(row, /Row\(\{ space: 6 \* this\.effScaleW\(\) \}\) \{/);
  assert.match(row, /\.alignItems\(VerticalAlign\.Top\)/);
  assert.doesNotMatch(row, /margin/);
  assert.doesNotMatch(weekView, /Blank\(/);
});

test('周视图侧栏与徽标不再折行, 底色头部与安卓一致', () => {
  const lesson = member(weekView, '  LessonRow(course: CourseEntity');
  assert.match(lesson, /\.width\(42 \* this\.lessonScale\(laneCount\)\)/);
  assert.match(lesson, /ForEach\(this\.sideLines\(course, day\)/);
  assert.match(lesson, /\.maxLines\(1\)/);
  assert.match(lesson, /\.padding\(9 \* this\.lessonScale\(laneCount\)\)/);
  assert.doesNotMatch(weekView, /\.width\(42\)/);
  const cell = member(weekView, '  DaySummaryCell(day: number) {');
  assert.match(cell, /this\.badgeText\(day\)[\s\S]{0,400}\.maxLines\(1\)/);
  assert.match(cell, /constraintSize\(\{ minHeight: this\.stripMinHeight\(\) \}\)/);
  assert.doesNotMatch(cell, /\.height\(132/);
  const card = member(weekView, '  DetailDayCard(day: number) {');
  assert.match(card, /surfaceContainerLow/);
  assert.doesNotMatch(card, /transparent|\.border\(/);
  assert.match(member(weekView, '  private dayHeader('), /shortDateChinese/);
  assert.match(schedule, /FullWeekView\(\{[\s\S]*?timeJsonByDay: this\.weekTimeJsons\(pageIndex \+ 1\)[\s\S]*?showDate: this\.showDate/);
});

test('周视图列表键随课程内容变化', () => {
  const keys = [...weekView.matchAll(/`(?:mini|lane|wlrow)-[^`]*`/g)].map((m) => m[0]);
  assert.equal(keys.length, 3);
  for (const key of keys) assert.match(key, /courseKey\(|laneRowKey\(/, key);
});

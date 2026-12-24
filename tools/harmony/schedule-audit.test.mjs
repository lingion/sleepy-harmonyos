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
      if (stubs.anySystem !== undefined && s.startsWith('@')) return stubs.anySystem;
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
  for (const attr of ['startX', 'centerX', 'endX']) {
    assert.match(bar, new RegExp(`this\\.toolbarPlan\\(\\)\\.${attr}\\b`));
  }
  // 行高与纵向位置改按可见控件计算 (安卓 ScheduleToolbarLayout 的 visualHeight),
  // 不再直接取方案里按触摸位行高算的高与纵坐标; 数值契约见 schedule-header-spacing-parity.test.mjs
  assert.match(bar, /\.height\(this\.toolbarHeaderHeight\(\)\)/);
  assert.equal((bar.match(/y: this\.toolbarSideSlotY\(\) \}\)/g) ?? []).length, 2);
  assert.equal((bar.match(/y: this\.toolbarCenterSlotY\(\) \}\)/g) ?? []).length, 1);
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

const conflictCards = read('components/ConflictCards.ets');
const cardsGrid = tableView.slice(tableView.indexOf('export struct CardsGridView'), tableView.indexOf('export struct FullWeekView'));

test('冲突卡列表键含几何尺寸与内容, 列宽从 0 变为真实值时重建子卡', () => {
  const body = conflictCards.slice(conflictCards.indexOf('export struct ConflictClusterCard'), conflictCards.indexOf('struct ConflictCourseCardView'));
  assert.doesNotMatch(body, /=> `(lane|card|mark|flap|flaps|dash)-\$\{[^`]*\.(id|courseId|y)\}`\)/, '键不能只含编号或坐标');
  const card = member(conflictCards, 'private cardKey(');
  for (const part of ['w', 'h', 'x', 'y', 'JSON.stringify(course)', 'this.isGrey', 'this.useAlias', 'this.courseBgOf(course)', 'this.subTextOf(course)']) {
    assert.ok(card.includes(part), `卡片键缺少 ${part}`);
  }
  assert.match(body, /\.width\(this\.colW\)\s*\n\s*\.height\(this\.clusterHeight\(\)\)\s*\n\s*\.hitTestBehavior\(HitTestMode\.Transparent\)/, '簇根容器只占簇本身, 不能遮住同列其他课');
  assert.doesNotMatch(body, /Blank\(\)/);
});

test('卡片文字行数不超出卡高', () => {
  const geo = makeLoader()('utils/WeekViewGeometry.ets');
  for (let h = 20; h <= 400; h += 7) {
    for (const reserved of [0, 11, 22]) {
      const lines = geo.linesThatFit(h, 13, reserved, 6);
      assert.ok(lines >= 1 && lines <= 6);
      if (lines > 1) assert.ok(lines * 13 + reserved <= h, `${h}/${reserved}`);
    }
  }
  assert.equal(geo.estimatedLines('文化素质教育基地', 9, 40, 2), 2);
  assert.equal(geo.estimatedLines('A101', 9, 40, 2), 1);
});

test('冲突卡在各样式与列宽下都占满列宽 (最多让出露边量), 且不越出本列', () => {
  const L = makeLoader({ '@kit.ArkData': {}, '@kit.AbilityKit': {}, '@ohos.app.ability.abilityDelegatorRegistry': {} })('components/ConflictLayout.ets');
  const cards = read('components/ConflictCards.ets');
  const forms = [...cards.matchAll(/CONFLICT_VARIANT_(\w+)/g)].map((m) => L[`CONFLICT_VARIANT_${m[1]}`]);
  assert.ok(new Set(forms).size >= 4 && !forms.includes(undefined));
  for (const form of new Set(forms)) for (const colW of [34, 44, 60, 120]) for (const inset of [4, 12, 20]) for (const top of [true, false]) {
    const r = L.conflictCardRectFrac(2, 2, top, form, colW, 70, 4, 1, inset, null, null);
    assert.ok(r.x >= 0 && r.x + r.width <= colW, `越界 ${form}/${colW}`);
    assert.ok(r.width >= colW - inset, `过窄 ${form}/${colW}/${inset}: ${r.width}`);
  }
});

test('网格宿主量到列宽后才渲染冲突簇, 键含列宽与行几何', () => {
  assert.match(cardsGrid, /ForEach\(this\.dayColW > 0 \? this\.renderableClustersFor\(day\) : \[\]/);
  const key = member(cardsGrid, 'private clusterHostKey(');
  for (const part of ['this.dayColW', 'this.rowYs()', 'this.pitch()', 'this.clusterAnchorY(cluster)', 'this.topOverrideFor(cluster)', 'this.rotationStepOf(cluster)', 'courseKey(']) {
    assert.ok(key.includes(part), `簇键缺少 ${part}`);
  }
  assert.match(cardsGrid, /contentSpanDpOf: \(fromRow: number, toRow: number\): number =>/);
  assert.match(member(cardsGrid, 'private gridTimeSlots('), /this\.renderRows\(\)/, '簇卡槽位表必须与网格行表同一份, 含占位行');
});

test('网格方案缓存随课程与作息内容失效, 不再只看数量', () => {
  assert.doesNotMatch(cardsGrid, /planCacheKey|courses\.length\}#/);
  for (const prop of ['courses: CourseEntity[]', 'slots: TimeSlotRow[]', 'visibleDays: number[]', 'timeJson: string']) {
    assert.ok(cardsGrid.includes(`@Prop @Watch('onLayoutInput') ${prop}`), `${prop} 变化要让方案失效`);
  }
  assert.match(member(cardsGrid, 'private renderPlan('), /this\.planVersion !== this\.layoutVersion/);
  assert.match(member(cardsGrid, 'private displayedRows('), /this\.allCourses/, '晚间收起按整学期课程判定');
});

test('网格表头、时间栏与课程卡的键和取值都跟随内容更新', () => {
  assert.doesNotMatch(cardsGrid, /=> `head-\$\{day\}`|=> `course-\$\{day\}-\$\{course\.id\}`/);
  assert.match(cardsGrid, /this\.SingleTimeHead\(row, idx\)/);
  assert.match(cardsGrid, /this\.CourseOverlayCard\(course\)/);
  assert.match(cardsGrid, /this\.DayHeadCell\(day\)/);
});

test('长课间带只计一次, 分隔线贴在带的上下边', () => {
  const lines = member(cardsGrid, 'private horizontalLineYs(');
  assert.doesNotMatch(lines, /rowExtentAt\([^)]*\) \+ this\.bandH\(\)/);
  assert.match(lines, /this\.renderRows\(\)/);
  assert.match(member(cardsGrid, 'private bandSpans('), /new Span\(ys\[idx\] \+ this\.rowHeightAt\(idx\), ys\[idx\] \+ this\.rowExtentAt\(idx\)\)/);
  assert.match(member(cardsGrid, 'private bandAfterIndex('), /this\.renderRows\(\)/);
});

test('颜色透明度不再接在颜色串末尾', () => {
  for (const p of ['pages/SchedulePage.ets', 'pages/MainPage.ets', 'pages/TodayPage.ets', 'pages/DailyAgendaPage.ets',
    'components/CourseTableView.ets', 'components/ConflictCards.ets', 'components/PillNavigationBar.ets',
    'components/FloatDragLayer.ets', 'components/CourseSelectionSheet.ets', 'components/CourseDetailSheet.ets']) {
    assert.doesNotMatch(read(p), /\)\.[a-zA-Z]+ \+ '[0-9A-Fa-f]{2}'/, p);
  }
});

test('拖拽几何使用网格真实行表与列宽', () => {
  const load = makeLoader({ '@kit.ArkData': {}, '@kit.AbilityKit': {} });
  const g = load('components/FloatDragGeometry.ets');
  const m = new g.FloatGridMetrics();
  m.gridTop = 80; m.dayLeft = 60; m.dayColW = 40; m.viewportH = 300; m.contentH = 700; m.scrollY = 120;
  // 第 2 与第 3 节之间有长课间带, 第 4 节较高
  m.rowNodes = [1, 2, 3, 4, 5]; m.rowTops = [0, 70, 164, 234, 340]; m.rowHeights = [66, 66, 66, 102, 66];
  const geo = new g.GridGeometry(340, 400, 7, 12, false, m);
  assert.equal(geo.gridTop(), 80);
  assert.equal(geo.dayColLeft(3), 180);
  assert.equal(geo.maxNode(), 5);
  assert.equal(geo.maxScroll(), 400);
  assert.equal(geo.rowTopContentY(3), 164);
  assert.equal(geo.snapNodeAtContentY(150, 1), 3);
  assert.equal(geo.nodeAtContentY(250), 4);
  const lite = new g.CourseEntityLite(); lite.id = 1; lite.day = 2; lite.startNode = 2; lite.step = 2;
  const rect = geo.courseTopLeft(lite, 1, 120);
  assert.equal(rect.y, 80 + 70 - 120);
  assert.equal(rect.h, 164 + 66 - 70);
  const cell = g.snapDropTarget(geo, [lite], 9, [1, 2, 3], 0, 232, 2);
  assert.equal(cell.node, 4);
  assert.equal(g.snapDropTarget(geo, [lite], 9, [1, 2, 3], 1, 70, 1), null, '目标格已有课');
});

test('跟随系统切换深浅色时, 小组件刷新失败要被接住', () => {
  const main = read('pages/MainPage.ets');
  assert.match(main, /WidgetUpdater\.refreshAll\(\)\.catch\(/);
  assert.doesNotMatch(main, /WidgetUpdater\.refreshAll\(\);/);
});

test('拖拽层与网格共用真实几何, 边缘翻页看手指位置', () => {
  const layer = read('components/FloatDragLayer.ets');
  const start = member(layer, 'private onPanStart(');
  assert.ok(start.indexOf('this.edgePointerValid =') > start.indexOf('this.startEdgeDriver()'), '起表会清掉指针有效位');
  assert.match(member(layer, 'private geo('), /this\.liveMetrics\(\)/);
  assert.match(schedule, /gridMetrics: \(\): FloatGridMetrics \| null =>/);
  assert.match(schedule, /onMetricsReady: \(read/);
});

test('系统已避让过手势条, 底栏与课表不再叠加一次, 底色延伸进安全区', () => {
  const main = read('pages/MainPage.ets');
  const pill = read('components/PillNavigationBar.ets');
  for (const source of [main, pill, schedule]) {
    assert.doesNotMatch(source, /bottomInset/);
    assert.doesNotMatch(source, /getWindowAvoidArea/);
  }
  const build = main.slice(main.lastIndexOf('  build() {'));
  assert.match(build, /\.backgroundColor\(colors\(this\.isDark\)\.background\)\s*\.expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.TOP, SafeAreaEdge\.BOTTOM\]\);\s*\}\s*\}\s*$/);
  assert.match(member(pill, 'FixedBody() {'), /\.expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.BOTTOM\]\)/);
});

test('底栏选中态随外部切换, 徽标变化能重绘, 首帧选中项就着色', () => {
  const pill = read('components/PillNavigationBar.ets');
  assert.match(pill, /@Prop @Watch\('onSelectedIndexChanged'\) selectedIndex/);
  assert.match(member(pill, 'private onSelectedIndexChanged('), /this\.startSweep\(/);
  assert.match(pill, /nav-\$\{index\}-\$\{item\.route\}-\$\{item\.badge\}/);
  assert.doesNotMatch(member(pill, 'private dockIconCoverageFor('), /this\.sweepProgress/);
  const main = read('pages/MainPage.ets');
  assert.doesNotMatch(main, /this\.navItems\[i\]\.label = /);
  assert.doesNotMatch(main, /railPlain\(slot: number, showDot/);
  assert.match(member(main, 'onPageShow('), /STORAGE_KEY_HOME_SHOWN/);
});

// ───────────────────────── 拖拽换位只改这一次 ─────────────────────────

const kitStub = new Proxy({}, { get: () => ({}) });
let moveCache = null;
function moveModules() {
  if (moveCache !== null) return moveCache;
  const load = makeLoader({ anySystem: kitStub });
  moveCache = {
    move: load('utils/FloatOccurrenceMove.ets'),
    data: load('model/ScheduleData.ets'),
    occ: load('model/CourseOccurrence.ets'),
  };
  return moveCache;
}
function moveFixture(data, extra = {}) {
  const course = new data.CourseEntity();
  Object.assign(course, { id: 7, groupId: 'g', tableId: 1, courseName: '高等数学', day: 2, startNode: 1, step: 2,
    startWeek: 1, endWeek: 16, type: 0, fixedDate: null }, extra);
  const table = new data.TimeTableEntity({ id: 1, name: '表', startDate: '2026-03-02', maxWeek: 16, nodesPerDay: 6,
    timeJson: JSON.stringify([1, 2, 3, 4, 5, 6].map((n) => (
      { node: n, start: `${String(7 + n).padStart(2, '0')}:00`, end: `${String(7 + n).padStart(2, '0')}:45` }))) });
  return { course, table };
}

test('拖拽换位只拆出起拖那一周, 其余周的原行不动', () => {
  const { move, data, occ } = moveModules();
  const { course, table } = moveFixture(data);
  const plan = move.planFloatMove([course], course, table, [], 5, 5, 4, 3, 2);
  assert.ok(plan !== null);
  assert.equal(plan.changed, true);
  assert.equal(plan.crossWeek, false);
  assert.equal(plan.spanOnly, false);
  assert.equal(plan.occurrence.sourceDate, '2026-03-31');
  assert.equal(plan.targetDate, '2026-04-02');
  assert.equal(plan.edited.startNode, 3);
  const rest = occ.CourseOccurrences.without(plan.original, plan.occurrence.sourceDate, table.startDate);
  assert.deepEqual(rest.map((r) => [r.startWeek, r.endWeek, r.day, r.startNode]), [[1, 4, 2, 1], [6, 16, 2, 1]]);
});

test('翻页后松手: 从起拖周取这一次, 落到松手周; 同格跨周也算移动', () => {
  const { move, data } = moveModules();
  const { course, table } = moveFixture(data);
  const plan = move.planFloatMove([course], course, table, [], 6, 5, 2, 1, 2);
  assert.equal(plan.crossWeek, true);
  assert.equal(plan.changed, true);
  assert.equal(plan.occurrence.sourceDate, '2026-03-31');
  assert.equal(plan.targetDate, '2026-04-07');
});

test('原位松手不算移动; 目标节次不在作息内或课已不在库中时拒绝', () => {
  const { move, data } = moveModules();
  const { course, table } = moveFixture(data);
  assert.equal(move.planFloatMove([course], course, table, [], 5, 5, 2, 1, 2).changed, false);
  assert.equal(move.planFloatMove([course], course, table, [], 5, 5, 2, 6, 2), null);
  assert.equal(move.planFloatMove([], course, table, [], 5, 5, 3, 1, 2), null);
});

test('自定义时间的课换格后取目标首节开始与末节结束', () => {
  const { move, data } = moveModules();
  const { course, table } = moveFixture(data, { ownTime: true, startTime: '08:00', endTime: '09:45' });
  const plan = move.planFloatMove([course], course, table, [], 5, 5, 3, 3, 2);
  assert.equal(plan.edited.startTime, '10:00');
  assert.equal(plan.edited.endTime, '11:45');
  assert.equal(plan.edited.ownTime, true);
});

test('拖拽落库走单次课保存事务, 期望值用库中原表, 不再整行覆盖', () => {
  const body = member(schedule, 'private async commitDragMove(');
  assert.doesNotMatch(body, /updateCourse\(/);
  assert.match(body, /planFloatMove\(/);
  assert.match(body, /CourseOccurrences\.conflictDetails\(/);
  assert.match(body, /repo\.saveOccurrence\(plan\.occurrence, replacement, snapshot, raw, transfers, period\)/);
  const layer = read('components/FloatDragLayer.ets');
  assert.match(member(layer, 'private finishDrag('), /this\.week === this\.originWeek/);
  assert.match(member(layer, 'private finishDrag('), /this\.originWeek/);
});

// ───────────────────────── 首页数据与换周 ─────────────────────────

test('返回首页会重读设置与调休; 换表设置或作息后等水合完再算周次', () => {
  assert.match(schedule, /@StorageProp\(STORAGE_KEY_HOME_SHOWN\) @Watch\('onHomeShown'\)/);
  const shown = member(schedule, 'private onHomeShown(');
  for (const key of ['getDisplayMode', 'isShowDate', 'getVisibleDays', 'getHolidayTransfers', 'rehydrate']) {
    assert.ok(shown.includes(key), `返回首页要重读 ${key}`);
  }
  assert.match(schedule, /@State private transfers: HolidayTransferEntry\[\]/);
  const rehydrate = member(schedule, 'private async rehydrate(');
  assert.ok(rehydrate.indexOf('await this.refreshEffectiveTable()') < rehydrate.indexOf('this.recalcWeekDisplay('));
  assert.doesNotMatch(schedule, /^\s*this\.refreshEffectiveTable\(\);/m);
});

test('程序翻页的中途回调不改选中周, 手势翻页算手动选周', () => {
  assert.doesNotMatch(schedule, /syncingFromState/);
  const change = member(schedule, 'private onPagerChanged(');
  assert.match(change, /this\.pendingPagerIndex >= 0/);
  assert.match(change, /this\.weekSelectionManual = true/);
  assert.match(schedule, /\.onGestureSwipe\(/);
});

test('弹层遮罩按 ARGB 写透明度, 课表列表键含名称与选中态', () => {
  assert.doesNotMatch(schedule, /#000000(99|20)/);
  assert.equal((schedule.match(/dialogShellScrim\(/g) ?? []).length, 2);
  assert.match(schedule, /`\$\{table\.id\}-\$\{table\.name\}-\$\{table\.id === this\.selectedTableId\}`/);
});

test('首页不再调用拿不到界面上下文就抛错的旧接口', () => {
  for (const file of ['pages/SchedulePage.ets', 'pages/MainPage.ets']) {
    const source = read(file).replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
    assert.doesNotMatch(source, /[^.\w]getContext\(this\)/, file);
    assert.doesNotMatch(source, /[^.\w]promptAction\.showToast/, file);
    assert.doesNotMatch(source, /[^.\w]router\.(pushUrl|back|replaceUrl|getParams)/, file);
  }
});

// ───────────────────────── 今日页、议程页与课程弹层 ─────────────────────────

test('今日页: 列表键含内容, 回到首页刷新日期, 加载失败有重试', () => {
  const today = read('pages/TodayPage.ets');
  assert.doesNotMatch(today, /`\$\{(course|row\.courses\[0\])\.id\}`/);
  assert.match(today, /@StorageProp\(STORAGE_KEY_HOME_SHOWN\) @Watch\('onHomeShown'\)/);
  const shown = member(today, 'private onHomeShown(');
  assert.match(shown, /this\.todayDate = new Date\(\)/);
  assert.match(shown, /getHolidayTransfers/);
  assert.match(today, /if \(this\.errorMessage !== ''\)/);
  assert.match(today, /this\.retryLoad\(\)/);
  assert.match(today, /Stat\(spec: StatSpec\)/);
  assert.match(today, /WeekLaneFrame\(\{/);
  assert.doesNotMatch(today, /Blank\(\)/);
  assert.doesNotMatch(today, /[^.\w]getContext\(this\)|[^.\w]router\./);
});

test('议程页: 首次初始化失败后重试会重新打开数据库, 列表键含内容', () => {
  const agenda = read('pages/DailyAgendaPage.ets');
  const refresh = member(agenda, 'async refresh(');
  assert.match(refresh, /if \(this\.repo === null\)/);
  assert.match(refresh, /SleepyDatabase\.init/);
  assert.doesNotMatch(agenda, /=> `agenda-\$\{index\}`/);
  assert.doesNotMatch(agenda.replace(/\/\*[\s\S]*?\*\//g, ''), /[^.\w]getContext\(this\)|[^.\w]router\.(back|getParams)/);
});

test('课程弹层: 点内容区不穿透到遮罩, 内容过长可滚动', () => {
  const detail = read('components/CourseDetailSheet.ets');
  assert.doesNotMatch(detail, /HitTestMode\.Transparent/);
  assert.match(detail, /Scroll\(\)[\s\S]*constraintSize\(\{ maxHeight: '90%' \}\)/);
  assert.match(detail, /DetailRow\(spec: DetailRowSpec\)/);
  const report = read('components/ConflictDetailReport.ets');
  assert.doesNotMatch(report, /HitTestMode\.Transparent/);
  const sheet = read('components/CourseSelectionSheet.ets');
  assert.doesNotMatch(sheet, /\(group: ImportCourseGroup\) => group\.id\)/);
});

// ───────────────────────── 返回键与浮层 ─────────────────────────

/** 用真实登记模块执行某个组件的 syncBackLayers, 状态由用例给出 */
function runSync(back, file, host) {
  const source = `(function(self){${member(read(file), 'private syncBackLayers(').replace('private syncBackLayers(): void', '').trim()}})`;
  const js = ts.transpileModule(source.replace(/\bthis\b/g, 'self'), {
    compilerOptions: { target: ts.ScriptTarget.ES2021 },
  }).outputText;
  new Function('syncBackLayer', `return ${js.trim().replace(/;$/, '')}`)(back.syncBackLayer)(host);
}

test('返回键: 后打开的浮层先关, 重复登记不改次序, 离场后不再拦截', () => {
  const { syncBackLayer, releaseBackLayers, closeTopBackLayer } = makeLoader()('utils/BackLayers.ets');
  const a = {};
  const b = {};
  const log = [];
  const open = (owner, name) => syncBackLayer(owner, name, true, () => { log.push(name); syncBackLayer(owner, name, false, () => {}); });
  assert.equal(closeTopBackLayer(), false);
  open(a, '网格');
  open(b, '详情');
  open(a, '网格');
  assert.equal(closeTopBackLayer(), true);
  assert.equal(closeTopBackLayer(), true);
  assert.equal(closeTopBackLayer(), false);
  assert.deepEqual(log, ['详情', '网格']);
  open(a, '甲');
  open(b, '乙');
  releaseBackLayers(b);
  assert.equal(closeTopBackLayer(), true);
  assert.deepEqual(log, ['详情', '网格', '甲']);
  assert.equal(closeTopBackLayer(), false);
});

test('返回键: 首页每种浮层打开时先关浮层, 关完才轮到页签与退出', () => {
  const back = makeLoader()('utils/BackLayers.ets');
  const page = {
    showCourseDetail: false, showShareSheet: false, showOccurrenceEditor: false,
    menuOpen: false, showTablePicker: false, quickAddActive: false,
    dismissCourseDialog() { this.showCourseDetail = false; },
    dismissOccurrenceEditor() { this.showOccurrenceEditor = false; },
    closeQuickAdd() { this.quickAddActive = false; },
  };
  const names = ['showCourseDetail', 'showShareSheet', 'showOccurrenceEditor', 'menuOpen', 'showTablePicker', 'quickAddActive'];
  const sync = () => runSync(back, 'pages/SchedulePage.ets', page);
  for (const name of names) {
    page[name] = true;
    sync();
    assert.equal(back.closeTopBackLayer(), true, name);
    assert.equal(page[name], false, `${name} 没有关闭`);
    sync();
    assert.equal(back.closeTopBackLayer(), false, name);
    assert.match(schedule, new RegExp(`@State @Watch\\('syncBackLayers'\\) ${name}: boolean`));
  }
  const today = { detailCourse: { id: 1 } };
  runSync(back, 'pages/TodayPage.ets', today);
  assert.equal(back.closeTopBackLayer(), true);
  assert.equal(today.detailCourse, null);
  runSync(back, 'pages/TodayPage.ets', today);
  // 选课弹层只在自己那一周可见时参与
  const grid = { pickerVisible: true, pickerOccurrenceMode: true, pageActive: false };
  runSync(back, 'components/CourseTableView.ets', grid);
  assert.equal(back.closeTopBackLayer(), false);
  grid.pageActive = true;
  runSync(back, 'components/CourseTableView.ets', grid);
  assert.equal(back.closeTopBackLayer(), true);
  assert.equal(grid.pickerVisible, false);
  runSync(back, 'components/CourseTableView.ets', grid);
  // 拖拽浮层: 等待确认落库时吃掉返回键但不收层
  const float = { lifted: { id: 1 }, pendingCommit: true, clearFloat() { this.lifted = null; } };
  runSync(back, 'components/FloatDragLayer.ets', float);
  assert.equal(back.closeTopBackLayer(), true);
  assert.notEqual(float.lifted, null);
  float.pendingCommit = false;
  assert.equal(back.closeTopBackLayer(), true);
  assert.equal(float.lifted, null);
});

test('返回键: 主页面先问浮层, 各组件离场注销, 回首页时底栏跟随同一状态', () => {
  const main = read('pages/MainPage.ets');
  const back = member(main, 'onBackPress(): boolean');
  assert.ok(back.indexOf('closeTopBackLayer()') < back.indexOf('this.selectedIndex'), '必须先问浮层');
  assert.match(back, /if \(closeTopBackLayer\(\)\) \{\s*return true;/);
  for (const file of ['pages/SchedulePage.ets', 'pages/TodayPage.ets', 'components/CourseTableView.ets', 'components/FloatDragLayer.ets']) {
    assert.match(member(read(file), 'aboutToDisappear(): void'), /releaseBackLayers\(this\)/, file);
  }
  // 返回键与点底栏改同一个状态, 两种底栏都由它派生
  assert.match(back, /this\.selectedIndex = homeIndex/);
  assert.equal(main.match(/selectedIndex: this\.selectedOrderedIndex\(\)/g).length, 2);
  assert.match(read('components/PillNavigationBar.ets'), /@Prop @Watch\('onSelectedIndexChanged'\) selectedIndex/);
});

test('单次课编辑: 点弹层内容不关弹层, 返回键先关确认弹层', () => {
  const sheet = read('components/OccurrenceEditorSheet.ets');
  assert.doesNotMatch(sheet, /HitTestMode\.Transparent/);
  assert.equal(sheet.match(/\.onClick\(\(\): void => \{\}\)/g).length, 5);
  assert.match(member(sheet, 'aboutToDisappear(): void'), /releaseBackLayers\(this\)/);
  const back = makeLoader()('utils/BackLayers.ets');
  const host = { showDeleteConfirm: true, showConflictConfirm: false, cancelConflict() { this.showConflictConfirm = false; } };
  let editorOpen = true;
  back.syncBackLayer({}, '编辑弹层', true, () => { editorOpen = false; });
  for (const name of ['showDeleteConfirm', 'showConflictConfirm']) {
    host[name] = true;
    runSync(back, 'components/OccurrenceEditorSheet.ets', host);
    assert.equal(back.closeTopBackLayer(), true);
    assert.equal(host[name], false, name);
    assert.equal(editorOpen, true, '确认弹层开着时编辑弹层不能先关');
    runSync(back, 'components/OccurrenceEditorSheet.ets', host);
    assert.match(sheet, new RegExp(`@State @Watch\\('syncBackLayers'\\) ${name}: boolean`));
  }
  back.closeTopBackLayer();
  assert.equal(editorOpen, false);
});

test('显示哪张课表: 在别的页面切换过就跟着换, 即使首页之前手动选过', () => {
  const src = member(schedule, 'private pickTableId(').replace('private pickTableId', 'pickTableId');
  const js = ts.transpileModule(`class P { ${src} }; P`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  let saved = null;
  const P = vm.runInNewContext(js, { getCurrentTableId: () => saved });
  const page = Object.assign(new P(), { manualSelectDone: true, selectedTableId: 1, hostContext: () => null });
  const tables = [{ id: 1 }, { id: 2, isDefault: true }, { id: 3 }];
  saved = 3;
  assert.equal(page.pickTableId(tables), 3);
  saved = 9; // 已删除
  assert.equal(page.pickTableId(tables), 1);
  page.manualSelectDone = false;
  assert.equal(page.pickTableId(tables), 2);
  assert.equal(page.pickTableId([{ id: 5 }]), 5);
  assert.equal(schedule.match(/this\.pickTableId\(/g).length, 2);
});

test('调休换到别的星期显示时, 自选周跟着课程走', () => {
  const load = makeLoader({ anySystem: new Proxy({}, { get: () => ({}) }) });
  const { HolidayTransferOps } = load('utils/HolidayTransferOps.ets');
  const { CourseEntity } = load('model/ScheduleData.ets');
  const c = new CourseEntity({ id: 1, tableId: 1, courseName: 'A', day: 1, startWeek: 1, endWeek: 9, selectedWeeks: '1,4,9' });
  // 2026-09-07 是第 1 周周一, 补到同周周六
  const [moved] = HolidayTransferOps.coursesForWeek(1, '2026-09-07', 9, [c],
    [{ sourceDate: '2026-09-07', targetDate: '2026-09-12', segmentId: '' }]);
  assert.equal(moved.day, 6);
  for (const k of Object.keys(c)) if (k !== 'day') assert.deepEqual(moved[k], c[k], k);
});

test('去系统设置: 两处都用同一个入口, 打不开时有提示', () => {
  const helper = read('utils/AppDetailsSettings.ets');
  assert.match(helper, /application_info_entry/);
  for (const f of ['pages/ReminderPage.ets', 'pages/imports/SchoolSelectScreen.ets']) {
    const s = read(f);
    assert.match(s, /openAppDetails\((ctx|context)\)\.catch/);
    assert.match(s, /pg_open_settings_failed/);
    assert.ok(!s.includes('want.action.app.details'), f);
  }
});

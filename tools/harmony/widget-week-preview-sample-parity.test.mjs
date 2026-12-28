// 周族小组件编辑预览的样例课兜底对齐契约。
// 安卓真源: ui/screen/widget/WidgetAppearancePreview.kt 的 WeekData.withSampleFallback
// 与 loadOtherBitmap; 数据层 widget/WeekGridWidgetProvider.kt、WeekListWidget.kt、
// WeekViewWidget.kt、WidgetWeekDataLoader.kt; 渲染层 widget/WidgetBitmapRenderers.kt。
// 鸿蒙实现: entry/src/main/ets/widgets/WidgetAppearancePreview.ets 的 loadOtherPreview。
// 第 4 节另锁全量周网格「占位文案还是画网格」的判定: 安卓看七天全量, 鸿蒙由下发端
// (WidgetPublisher.ets 的 publishWeekGridFullFace 与 loadOtherPreview) 按七天全量给出
// weekHasCourses, WidgetCards.ets 的 WeekGridWidgetCard 据此判定。
// SLEEPY_WEEK_PREVIEW_ROOT 可把鸿蒙侧指向另一棵源码树, 用来做改动前后的红绿对照。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
const harmonyBase = (process.env.SLEEPY_WEEK_PREVIEW_ROOT ?? harmonyRoot.pathname).replace(/\/$/, '');
const harmony = (p) => readFileSync(path.join(harmonyBase, p), 'utf8');
// 工作树不在主检出旁边时, 用 SLEEPY_ANDROID_ROOT 指定安卓仓 (与 check-*.mjs 同名变量)
const androidRoot = process.env.SLEEPY_ANDROID_ROOT
  ? new URL(`file://${process.env.SLEEPY_ANDROID_ROOT.replace(/\/?$/, '/')}`)
  : new URL('../../../../../sleepy/', import.meta.url);
const android = (p) => execFileSync('git', [
  '-C', androidRoot.pathname, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:${p}`,
], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const ANDROID_UI = 'app/src/main/java/com/lingion/sleepy/ui/screen/widget';
const ANDROID_WIDGET = 'app/src/main/java/com/lingion/sleepy/widget';
const androidPreview = android(`${ANDROID_UI}/WidgetAppearancePreview.kt`);
const harmonyPreview = harmony('entry/src/main/ets/widgets/WidgetAppearancePreview.ets');
const harmonyWide = harmony('entry/src/main/ets/widgets/WidgetWidePreview.ets');
const harmonyCards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
const harmonyPublisher = harmony('entry/src/main/ets/widgets/WidgetPublisher.ets');

/** 取 start 到 end 之间的源码段; 任一标记缺失即失败 */
function between(source, start, end, label) {
  const from = source.indexOf(start);
  assert.ok(from >= 0, `${label}: 找不到起始标记 ${start}`);
  const to = source.indexOf(end, from + start.length);
  assert.ok(to > from, `${label}: 找不到结束标记 ${end}`);
  return source.slice(from, to);
}

const androidFallback = () => between(androidPreview,
  'internal fun WeekData.withSampleFallback(', 'suspend fun loadOtherBitmap(', 'Android withSampleFallback');
const androidLoadOther = () => between(androidPreview,
  'suspend fun loadOtherBitmap(', 'suspend fun loadToday(', 'Android loadOtherBitmap');
// 单列序列化: 各列课程经它算课程数、分栏与取色
const harmonyPreviewColumn = () => between(harmonyPreview, 'function previewColumn(', 'export async function loadOtherPreview(', 'Harmony previewColumn');
const harmonyLoadOther = () => harmonyPreview.slice(harmonyPreview.indexOf('export async function loadOtherPreview('));
const harmonyFallbackBlock = () => between(harmonyLoadOther(),
  'let weekHasCourse: boolean', 'const withColor: boolean', 'Harmony 样例兜底段');

// ═══════════ 1. 安卓真源: 兜底条件、注入位置、结果 ═══════════

test('Android keeps real week data only when it has a table, has days and any day has courses', () => {
  assert.match(androidFallback(),
    /if \(hasTable && days\.isNotEmpty\(\) && days\.any \{ it\.courses\.isNotEmpty\(\) \}\) return this/);
});

test('Android builds Monday-to-Sunday empty days with the default period table when there are no days', () => {
  const body = androidFallback();
  assert.match(body, /val baseDays = days\.ifEmpty \{/);
  assert.match(body, /val monday = today\.minusDays\(\(today\.dayOfWeek\.value - 1\)\.toLong\(\)\)/);
  assert.match(body, /\(0L until 7\)\.map \{ offset ->\s*val date = monday\.plusDays\(offset\)/);
  assert.match(body, /DayData\(date, date\.dayOfWeek\.value, emptyList\(\), TimeTableUtils\.DEFAULT_TIME_JSON\)/);
});

test('Android injects the sample courses only into the day whose date equals today and forces hasTable', () => {
  const body = androidFallback();
  assert.match(body, /val courses = sampleCourses\(context, today\)/);
  assert.match(body, /baseDays\.map \{ d -> if \(d\.date == today\) d\.copy\(courses = courses\) else d \}/);
  assert.match(body, /return copy\(days = patchedDays, hasTable = true\)/);
  // 样例课的星期就是今天的星期, 与被注入那一天的 dayOfWeek 一致
  const samples = between(androidPreview, 'internal fun sampleCourses(', 'internal fun todaySample(', 'Android sampleCourses');
  assert.equal(samples.match(/day = today\.dayOfWeek\.value/g)?.length, 2);
});

test('Android applies the fallback to the week family before any renderer consumes the data', () => {
  const body = androidLoadOther();
  const applied = body.search(/\}\)\.copy\(appearance = appearance\)\s*\.withSampleFallback\(context, LocalDate\.now\(AppClock\)\)/);
  assert.ok(applied >= 0, '周族数据链上缺少 withSampleFallback');
  for (const consumer of ['renderWeekList(', 'renderWeekView(', 'weekGridMinimumTodayData(', 'WeekGridWidgetProvider.renderBitmap(']) {
    const at = body.indexOf(consumer);
    assert.ok(at > applied, `${consumer} 必须在兜底之后`);
  }
});

// ═══════════ 2. 安卓真源: 七天数据层与可见星期只在渲染时收窄 ═══════════

test('Android week loaders always emit seven days dated by dateFor, and renderers narrow by visible days', () => {
  for (const file of ['WeekGridWidgetProvider.kt', 'WeekListWidget.kt', 'WeekViewWidget.kt']) {
    assert.match(android(`${ANDROID_WIDGET}/${file}`),
      /val days = \(1\.\.7\)\.map \{ (dow|dayOfWeek) ->\s*val date = source\.dateFor\(\1\)/, file);
  }
  const loader = android(`${ANDROID_WIDGET}/WidgetWeekDataLoader.kt`);
  assert.match(loader, new RegExp([
    'fun dateFor\\(dayOfWeek: Int\\): java\\.time\\.LocalDate =\\s*',
    'if \\(display\\.semesterStatus == DateUtils\\.SemesterStatus\\.BEFORE_START && ',
    'display\\.status == com\\.lingion\\.sleepy\\.util\\.WeekDisplayStatus\\.NORMAL\\)\\s*',
    'DateUtils\\.dateOfWeek\\(table\\.startDate, 1, dayOfWeek\\)\\s*',
    'else DateUtils\\.dateOfWeekDay\\(display\\.targetDate, dayOfWeek\\)',
  ].join('')));
  const renderers = android(`${ANDROID_WIDGET}/WidgetBitmapRenderers.kt`);
  assert.match(renderers, /val filtered = if \(visibleDays\.isEmpty\(\)\) days\s*else days\.filter \{ it\.dayOfWeek in visibleDays \}/);
  assert.match(android(`${ANDROID_WIDGET}/WeekGridWidgetProvider.kt`), /val sortedDays = data\.visibleDays\.sorted\(\)/);
});

// ═══════════ 3. 鸿蒙实现: 日期口径、判定范围、注入位置 ═══════════

test('Harmony week column dates follow Android dateFor and both loops share one helper', () => {
  const helper = between(harmonyPreview, 'function previewWeekDate(', '/** 周族列序列化', 'Harmony previewWeekDate');
  assert.match(helper, new RegExp([
    'return \\(ctx !== null && ctx\\.semesterStatus === SemesterStatus\\.BEFORE_START && !jump && table !== null\\)\\s*',
    '\\? DateUtils\\.dateOfWeek\\(table\\.startDate, 1, dow\\)\\s*',
    ': DateUtils\\.dateOfWeekDay\\(anchor, dow\\);',
  ].join('')));
  const body = harmonyLoadOther();
  // 可见列、整周有没有课、兜底后的整周七天课程, 日期都出自这个函数, 函数体外不再直接算
  assert.match(body, /previewWeekDate\(table, ctx, jump, anchor, dow\)/);
  assert.doesNotMatch(body, /DateUtils\.dateOfWeek(Day)?\(/);
  assert.match(body, /const jump: boolean = ctx !== null && ctx\.enabled && ctx\.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY;/);
  assert.match(body, /const anchor: Date = jump && ctx !== null \? ctx\.targetDate : today;/);
});

/** 去掉 ArkTS 的变量类型标注与箭头函数参数、返回值标注, 余下是可直接执行的脚本 */
const stripTypes = (code) => code
  .replace(/\b(const|let) (\w+): [A-Za-z\[\]]+ =/g, '$1 $2 =')
  .replace(/\((\w+): \w+\): \w+ =>/g, '($1) =>');

/**
 * 把一段源码去掉类型标注后当普通脚本执行, 返回 result 表达式的值。
 * scope 给出段内用到的全部外部名字的替身, self 是段内 this 的替身。
 */
function runSegment(code, scope, result, self = undefined) {
  const script = stripTypes(code);
  assert.doesNotMatch(script, /\b(const|let) \w+:/, '源码段里还有没去掉的类型标注');
  const names = Object.keys(scope);
  return new Function(...names, `${script}\nreturn ${result};`).apply(self, names.map((name) => scope[name]));
}

/**
 * 把兜底段去掉类型标注后当普通脚本执行, 依赖全部由调用方给替身。
 * 可见列 dayDates 在 weekDates 里的位置就是可见星期 daysToLoad。
 * weekCourses / weekPool 是兜底之后的整周七天课程, 源码里没有时为 undefined。
 */
function runHarmonyFallback(input) {
  const script = stripTypes(harmonyFallbackBlock());
  assert.doesNotMatch(script, /\b(const|let) \w+:/, '兜底段里还有没去掉的类型标注');
  const calls = { sampleCourses: 0, weekColumnCourses: 0 };
  // 节次与两端样例课一致: 1-2 节与 3-4 节
  const samples = [
    { id: -1, day: input.todayDow, startNode: 1, step: 2 },
    { id: -2, day: input.todayDow, startNode: 3, step: 2 },
  ];
  const run = new Function('table', 'all', 'transfers', 'ctx', 'jump', 'anchor', 'context', 'today', 'todayStr',
    'pool', 'dayCourses', 'dayDates', 'daysToLoad', 'weekColumnCourses', 'previewWeekDate', 'sampleCourses', 'formatDate',
    `${script}\nreturn { weekHasCourse, sampleFallback,
      weekCourses: typeof weekCourses === 'undefined' ? undefined : weekCourses,
      weekPool: typeof weekPool === 'undefined' ? undefined : weekPool };`);
  const pool = [];
  for (const courses of input.dayCourses) { pool.push(...courses); }
  const daysToLoad = input.dayDates.map((date) => input.weekDates.indexOf(date) + 1);
  assert.ok(daysToLoad.every((dow) => dow >= 1), '可见列日期必须取自 weekDates');
  const result = run(input.table, [], [], null, false, input.today, {}, input.today, input.today,
    pool, input.dayCourses, input.dayDates, daysToLoad,
    (table, all, transfers, date) => { calls.weekColumnCourses++; return table.byDate[date] ?? []; },
    (table, ctx, jump, anchor, dow) => input.weekDates[dow - 1],
    () => { calls.sampleCourses++; return samples; },
    (date) => date);
  return { ...result, pool, calls, samples, dayCourses: input.dayCourses };
}

const WEEK = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const realCourse = { id: 7, day: 6, startNode: 5, step: 4 };

test('Harmony leaves the week untouched when any of the seven days has a course, even a hidden one', () => {
  // 可见列只有周一到周五且全空, 被隐藏的周六有课: 安卓 days.any 为真, 不注入
  const hidden = runHarmonyFallback({
    table: { byDate: { sat: [realCourse] } }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: WEEK.slice(0, 5), dayCourses: [[], [], [], [], []],
  });
  assert.equal(hidden.sampleFallback, false);
  assert.equal(hidden.calls.sampleCourses, 0);
  assert.deepEqual(hidden.dayCourses, [[], [], [], [], []]);
  assert.deepEqual(hidden.pool, []);

  // 可见列里本来就有课: 不再查其余日子, 也不取样例
  const visible = runHarmonyFallback({
    table: { byDate: {} }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: WEEK, dayCourses: [[], [realCourse], [], [], [], [], []],
  });
  assert.equal(visible.sampleFallback, false);
  assert.equal(visible.calls.sampleCourses, 0);
  assert.equal(visible.calls.weekColumnCourses, 0);
  assert.deepEqual(visible.dayCourses[1], [realCourse]);
  assert.deepEqual(visible.pool, [realCourse]);
});

test('Harmony injects the samples only into the column dated today when the whole week is empty', () => {
  const result = runHarmonyFallback({
    table: { byDate: {} }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: WEEK, dayCourses: [[], [], [], [], [], [], []],
  });
  assert.equal(result.sampleFallback, true);
  assert.equal(result.calls.weekColumnCourses, 7);
  assert.equal(result.calls.sampleCourses, 1);
  assert.deepEqual(result.dayCourses.map((courses) => courses.length), [0, 0, 2, 0, 0, 0, 0]);
  // 取色池与列数据是同一批样例课, 后续取色、并排分道、课数都走真实课的路径
  assert.deepEqual(result.pool, result.samples);
  assert.ok(result.dayCourses[2].every((course) => course.day === 3));
});

test('Harmony injects into the default week when there is no table at all', () => {
  const result = runHarmonyFallback({
    table: null, today: 'sun', todayDow: 7, weekDates: WEEK,
    dayDates: WEEK, dayCourses: [[], [], [], [], [], [], []],
  });
  assert.equal(result.sampleFallback, true);
  assert.equal(result.calls.weekColumnCourses, 0);
  assert.deepEqual(result.dayCourses.map((courses) => courses.length), [0, 0, 0, 0, 0, 0, 2]);
});

test('Harmony has no column to inject into when today is hidden or the previewed week is not this week', () => {
  // 今天 (周三) 不在可见星期里
  const hiddenToday = runHarmonyFallback({
    table: { byDate: {} }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: ['mon', 'tue', 'thu', 'fri'], dayCourses: [[], [], [], []],
  });
  assert.equal(hiddenToday.sampleFallback, true);
  assert.deepEqual(hiddenToday.dayCourses, [[], [], [], []]);
  // 学期未开始: 展示的是第 1 周, 没有哪一列的日期等于今天
  const firstWeek = WEEK.map((day) => `week1-${day}`);
  const beforeStart = runHarmonyFallback({
    table: { byDate: {} }, today: 'wed', todayDow: 3, weekDates: firstWeek,
    dayDates: firstWeek, dayCourses: [[], [], [], [], [], [], []],
  });
  assert.equal(beforeStart.sampleFallback, true);
  assert.deepEqual(beforeStart.dayCourses.map((courses) => courses.length), [0, 0, 0, 0, 0, 0, 0]);
  assert.deepEqual(beforeStart.pool, []);
});

// ═══════════ 4. 全量周网格: 占位文案还是画网格, 两端都看整周七天 ═══════════

const androidGrid = android(`${ANDROID_WIDGET}/WeekGridWidgetProvider.kt`);

test('Android full week grid judges emptiness, row count and semester status on all seven days', () => {
  assert.match(androidGrid, /fun weekGridEmptyState\(data: WeekData\): WeekGridEmptyState\? = when \{\s*data\.hasTable && data\.days\.any \{ it\.courses\.isNotEmpty\(\) \} -> null\s*data\.semesterStatus != DateUtils\.SemesterStatus\.IN_RANGE -> WeekGridEmptyState\.OUT_OF_SEMESTER\s*!data\.hasTable \|\| data\.days\.isEmpty\(\) -> WeekGridEmptyState\.NO_TABLE\s*else -> WeekGridEmptyState\.NO_COURSE/);
  assert.match(androidGrid, /WeekGridEmptyState\.NO_COURSE ->\s*R\.string\.widget_week_no_course to R\.string\.today_rest/);
  const judged = androidGrid.indexOf('val emptyState = weekGridEmptyState(data)');
  const narrowed = androidGrid.indexOf('val sortedDays = data.visibleDays.sorted()');
  assert.ok(narrowed >= 0 && narrowed < judged, '可见星期只决定列, 不参与占位判定');
  // 行数与长课间检测同样取七天全量, 被隐藏的课也会撑起空网格的行数
  assert.match(androidGrid, /val maxNode = \(data\.days\.flatMap \{ it\.courses \}\s*\.maxOfOrNull \{ it\.startNode \+ it\.step - 1 \} \?: allSlots\.size\)\s*\.coerceAtLeast\(1\)/);
  assert.match(androidGrid, /val allCourses = data\.days\.flatMap \{ it\.courses \}/);
  assert.match(androidGrid, /MealBreakDetector\.detect\(timeJson, allCourses\)/);
  assert.doesNotMatch(between(androidGrid, 'val sortedDays = data.visibleDays.sorted()', 'val emptyState = weekGridEmptyState(data)', 'Android 网格布局段'),
    /data\.days\.filter/);
  // 列按可见星期取, 当天数据从七天里按星期查
  assert.match(androidGrid, /for \(\(idx, dow\) in sortedDays\.withIndex\(\)\) \{\s*val cellX = [^\n]+\s*val dayData = data\.days\.firstOrNull \{ it\.dayOfWeek == dow \}/);
  // 学期结束后是否回到学期内, 也看七天里有没有课
  assert.match(androidGrid, /semesterStatus = if \(days\.any \{ it\.courses\.isNotEmpty\(\) \} && display\.semesterStatus == DateUtils\.SemesterStatus\.AFTER_END\) DateUtils\.SemesterStatus\.IN_RANGE else display\.semesterStatus/);
});

/** 上面锁住的安卓口径: week 为周一到周日七天的课程, visibleDays 只决定列 */
function androidGridFace(hasTable, week, visibleDays) {
  const all = week.flat();
  return {
    face: (!hasTable || week.length === 0 || week.every((courses) => courses.length === 0)) ? 'placeholder' : 'grid',
    maxNode: Math.max(all.length > 0 ? Math.max(...all.map((c) => c.startNode + c.step - 1)) : 1, 1),
    columns: [...visibleDays].sort((a, b) => a - b).map((dow) => week[dow - 1].length),
  };
}

const harmonyGridCard = () => between(harmonyCards,
  'export struct WeekGridWidgetCard {', '@Builder LoadingState()', 'Harmony WeekGridWidgetCard');

/**
 * 执行卡片 build 里「加载态之后、网格之前」那条分支的真实条件, 得到卡片画哪一张脸。
 * state.weekHasCourses 缺省时取卡片属性自己的默认值, 即旧绑定数据不含该字段的情形。
 */
function harmonyGridCardFace(state) {
  const source = harmonyGridCard();
  const branch = source.match(
    /\} else if \(this\.loading\) \{\s*this\.LoadingState\(\)\s*\} else if \(([\s\S]+?)\) \{\s*this\.EmptyTableState\(\)\s*\} else \{\s*this\.GridContent\(\)/);
  assert.ok(branch, '找不到卡片的占位分支');
  const declared = source.match(/@LocalStorageProp\('weekHasCourses'\) weekHasCourses: number = (-?\d+);/);
  const card = {
    hasTable: state.hasTable,
    weekHasCourses: state.weekHasCourses ?? (declared ? Number(declared[1]) : undefined),
    parseDays: () => state.columns.map((courses) => ({ courses })),
  };
  const method = source.match(/private weekEmpty\(\): boolean \{([\s\S]+?)\n  \}/);
  if (method) { card.weekEmpty = new Function(stripTypes(method[1])); }
  return new Function(`return (${stripTypes(branch[1])});`).call(card) ? 'placeholder' : 'grid';
}

test('Harmony grid card draws the grid whenever the week has courses, and the placeholder only for an empty week', () => {
  // 整周有课但可见列全空: 画网格
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: 1, columns: [[], [], [], [], []] }), 'grid');
  // 可见星期为空集时没有任何列, 安卓照样画只有节次列的网格
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: 1, columns: [] }), 'grid');
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: 0, columns: [[], [], [], [], []] }), 'placeholder');
  // 字段已下发时只认字段, 不再回头看列
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: 0, columns: [[realCourse]] }), 'placeholder');
  // 没有课表永远是占位
  assert.equal(harmonyGridCardFace({ hasTable: 0, weekHasCourses: 1, columns: [[realCourse]] }), 'placeholder');
});

test('Harmony grid card keeps the column based judgment for binding data that predates weekHasCourses', () => {
  assert.match(harmonyGridCard(), /@LocalStorageProp\('weekHasCourses'\) weekHasCourses: number = -1;/);
  // 字段缺失 → 默认 -1 → 按下发的列判定, 与加字段之前的显示逐一相同
  assert.equal(harmonyGridCardFace({ hasTable: 1, columns: [[], [realCourse], []] }), 'grid');
  assert.equal(harmonyGridCardFace({ hasTable: 1, columns: [[], [], []] }), 'placeholder');
  assert.equal(harmonyGridCardFace({ hasTable: 1, columns: [] }), 'placeholder');
  assert.equal(harmonyGridCardFace({ hasTable: 0, columns: [[realCourse]] }), 'placeholder');
  // 下发端的载荷默认值同为 -1: 不含网格脸的下发不会误报整周无课
  const payloadClass = between(harmonyPublisher, 'export class FormBindingPayload {', 'export class FormLoadingData', 'Harmony FormBindingPayload');
  assert.match(payloadClass, /\n  weekHasCourses: number = -1;\n/);
});

const harmonyPublishGrid = () => between(harmonyPublisher,
  'private async publishWeekGridFullFace(', 'private async updateWeekGridWide(', 'Harmony publishWeekGridFullFace');

/**
 * 真实桌面卡片的下发, 各步都执行源码原文, 依赖由替身给出:
 * loadWeekData 的装载循环 → publishWeekGridFullFace 的行数、整周课程汇总、可见星期排序、
 * 逐列出列循环、weekHasCourses 赋值。week 为周一到周日七天的课程。
 */
function harmonyPublishedGrid(week, visibleDays) {
  const body = harmonyPublishGrid();
  const call = body.match(/const data = await this\.loadWeekData\(context, formId, (?:(true|false), )?isNearestBusyDayWidgetWeekGrid\(context\)\);/);
  assert.ok(call, '找不到全量网格的周数据装载调用');
  const loader = between(harmonyPublisher, 'private async loadWeekData(', 'private weekColumnCourses(', 'Harmony loadWeekData');
  // 学期内、未跳转: 第 dow 列的日期记作 d<dow>, 取课替身按日期回 week 里那一天
  const loadedDates = [];
  const days = runSegment(
    between(loader, 'const transfers: HolidayTransferEntry[] =', 'hilog.info(DOMAIN, TAG, `loadWeekData:', 'Harmony 周数据装载循环'),
    {
      useVisibleDays: call[1] === 'true', visibleDays,
      context: {}, table: { id: 1, startDate: 'start', timeJson: 'time-json' }, all: [],
      ctx: { semesterStatus: 0 }, jump: false, anchorDate: 'anchor',
      SemesterStatus: { BEFORE_START: 1 },
      getHolidayTransfers: () => [],
      DateUtils: { dateOfWeek: () => assert.fail('学期内不该取第 1 周的日期') },
      dateOfWeekDay: (anchor, dow) => `d${dow}`,
      DayData: class {
        constructor(date, dayOfWeek, courses, timeJson) { Object.assign(this, { date, dayOfWeek, courses, timeJson }); }
      },
    },
    'days',
    { weekColumnCourses: (table, all, transfers, date) => { loadedDates.push(date); return week[Number(date.slice(1)) - 1]; } });
  const data = { visibleDays, days, showDate: false };
  const maxNode = runSegment(
    between(body, 'const rawMaxNode = data.days.reduce(', '// Time slots', 'Harmony 网格行数段'), { data }, 'maxNode');
  const allWeekCourses = runSegment(
    between(body, 'const allWeekCourses: CourseEntity[] = [];', 'const sortedDayData: FormDayData[] = [];', 'Harmony 整周课程段'),
    { data }, 'allWeekCourses');
  const sorted = body.match(/\n    const sortedDays = (.+);\n/);
  assert.ok(sorted, '找不到全量网格取列星期的那一行');
  const sortedDays = runSegment('', { data }, sorted[1]);
  const sortedDayData = runSegment(
    between(body, 'const sortedDayData: FormDayData[] = [];', '// Slot data', 'Harmony 网格出列段'),
    {
      data, sortedDays, allWeekCourses, colorCtx: {},
      formatDate: (date) => String(date), localizedDay: (dow) => `day${dow}`, shortDate: (date) => String(date),
      FormDayData: class { courses = []; }, FormCourseData: class {},
      gridDayLanes: () => [], widgetCourseColor: () => '#000000', isDarkOnColor: () => false,
      widgetCourseTimeText: () => '', greyOf: () => false,
    },
    'sortedDayData',
    { groupRowsOf: () => [] });
  assert.match(body, /bindingPayload\.daysJson=JSON\.stringify\(sortedDayData\);/);
  const flag = body.match(/bindingPayload\.weekHasCourses = (.+?);/);
  const weekHasCourses = flag ? runSegment('', { allWeekCourses, data, sortedDayData }, flag[1]) : undefined;
  return {
    loadedDays: days.map((day) => day.dayOfWeek),
    loadedDates,
    maxNode,
    weekHasCourses,
    columnDays: sortedDayData.map((item) => item.dow),
    columns: sortedDayData.map((item) => item.courses),
  };
}

const ALL_SEVEN = [1, 2, 3, 4, 5, 6, 7];

test('Harmony home screen grid matches Android when only a hidden day has courses', () => {
  // 可见星期周一到周五全空, 被隐藏的周六有一门 5-8 节的课
  const week = [[], [], [], [], [], [realCourse], []];
  const visibleDays = [5, 3, 1, 2, 4];
  const expected = androidGridFace(true, week, visibleDays);
  assert.deepEqual(expected, { face: 'grid', maxNode: 8, columns: [0, 0, 0, 0, 0] });
  const published = harmonyPublishedGrid(week, visibleDays);
  // 装载七天, 每天取一次课; 出列只有可见的五天, 按星期升序
  assert.deepEqual(published.loadedDays, ALL_SEVEN);
  assert.deepEqual(published.loadedDates, ALL_SEVEN.map((dow) => `d${dow}`));
  assert.deepEqual(published.columnDays, [1, 2, 3, 4, 5]);
  assert.equal(published.weekHasCourses, 1);
  assert.equal(published.maxNode, expected.maxNode);
  assert.deepEqual(published.columns.map((courses) => courses.length), expected.columns);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: published.weekHasCourses, columns: published.columns }), expected.face);
});

test('Harmony home screen grid matches Android for a busy visible week and for a week with no course at all', () => {
  const early = { id: 3, day: 2, startNode: 1, step: 2 };
  const busy = [[], [early], [], [], [], [realCourse], []];
  const visibleDays = [1, 2, 3, 4, 5];
  const busyExpected = androidGridFace(true, busy, visibleDays);
  assert.deepEqual(busyExpected, { face: 'grid', maxNode: 8, columns: [0, 1, 0, 0, 0] });
  const busyPublished = harmonyPublishedGrid(busy, visibleDays);
  assert.deepEqual(busyPublished.loadedDays, ALL_SEVEN);
  assert.deepEqual(busyPublished.columnDays, visibleDays);
  // 周二那一列装的就是周二的课, 被隐藏的周六的课不进任何一列
  assert.deepEqual(busyPublished.columns.map((courses) => courses.map((course) => course.id)), [[], [early.id], [], [], []]);
  assert.equal(busyPublished.weekHasCourses, 1);
  // 行数由被隐藏的周六那门课撑到第 8 节, 不是可见列里的第 2 节
  assert.equal(busyPublished.maxNode, busyExpected.maxNode);
  assert.deepEqual(busyPublished.columns.map((courses) => courses.length), busyExpected.columns);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: busyPublished.weekHasCourses, columns: busyPublished.columns }), 'grid');

  const empty = [[], [], [], [], [], [], []];
  assert.equal(androidGridFace(true, empty, visibleDays).face, 'placeholder');
  const emptyPublished = harmonyPublishedGrid(empty, visibleDays);
  assert.deepEqual(emptyPublished.loadedDays, ALL_SEVEN);
  assert.equal(emptyPublished.weekHasCourses, 0);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: emptyPublished.weekHasCourses, columns: emptyPublished.columns }), 'placeholder');
});

test('Harmony small grid merges the full grid face judgment into the today face binding', () => {
  const today = between(harmonyPublisher, 'if (minMode && weekGridFamily) {', 'const binding = formBindingData.createFormBindingData(payload);', 'Harmony 双脸合并段');
  assert.match(today, /const gridFace: FormBindingPayload = await this\.publishWeekGridFullFace\(formId, '2', null, false\);/);
  assert.match(today, /payload\.weekHasCourses = gridFace\.weekHasCourses;/);
  assert.match(today, /payload\.maxNode = gridFace\.maxNode;/);
  assert.match(today, /payload\.daysJson = gridFace\.daysJson;/);
});

/** 编辑预览: 执行兜底段得到整周课程, 再执行网格几何段里算行数与 weekHasCourses 的原文 */
function harmonyPreviewGrid(input) {
  const result = runHarmonyFallback(input);
  const body = harmonyLoadOther();
  const gridBlock = body.slice(body.indexOf("if (formName.startsWith('WeekGrid')) {"));
  // 可见列的 dayCourses / pool 与整周的 weekCourses / weekPool 都在作用域里, 取哪一个由源码决定
  const scope = { dayCourses: result.dayCourses, pool: result.pool, weekCourses: result.weekCourses, weekPool: result.weekPool };
  const maxNode = runSegment(
    between(gridBlock, 'let maxNode: number = 1;', 'const timeJson: string', 'Harmony 预览行数段'), scope, 'maxNode');
  const flag = gridBlock.match(/fields\['weekHasCourses'\] = (.+?);/);
  const weekHasCourses = flag ? runSegment('', scope, flag[1]) : undefined;
  assert.match(body, /'daysJson': JSON\.stringify\(columns\),/);
  return { ...result, maxNode, weekHasCourses, columns: result.dayCourses };
}

test('Harmony edit preview with today hidden and an empty week draws the grid like Android', () => {
  // 今天 (周三) 被隐藏, 没有课表: 安卓把样例课放进被隐藏的周三, 七天里有课 → 画网格,
  // 可见列全空, 行数由样例课撑到第 4 节
  const preview = harmonyPreviewGrid({
    table: null, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: ['mon', 'tue', 'thu', 'fri'], dayCourses: [[], [], [], []],
  });
  assert.equal(preview.sampleFallback, true);
  assert.equal(preview.calls.sampleCourses, 1);
  assert.ok(preview.dayCourses.every((courses) => courses.length === 0));
  assert.deepEqual(preview.pool, []);
  const expected = androidGridFace(true, [[], [], preview.samples, [], [], [], []], [1, 2, 4, 5]);
  assert.deepEqual(expected, { face: 'grid', maxNode: 4, columns: [0, 0, 0, 0] });
  assert.deepEqual(preview.weekCourses, [[], [], preview.samples, [], [], [], []]);
  assert.equal(preview.weekHasCourses, 1);
  assert.equal(preview.maxNode, expected.maxNode);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: preview.weekHasCourses, columns: preview.columns }), expected.face);
});

test('Harmony edit preview counts courses in the visible columns towards the whole week', () => {
  // 有课表, 可见列周一到周五, 周二有课, 被隐藏的周末无课: 最常见的情形
  const early = { id: 3, day: 2, startNode: 1, step: 2 };
  const late = { id: 4, day: 2, startNode: 5, step: 4 };
  const preview = harmonyPreviewGrid({
    table: { byDate: {} }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: WEEK.slice(0, 5), dayCourses: [[], [early, late], [], [], []],
  });
  assert.equal(preview.sampleFallback, false);
  assert.equal(preview.calls.sampleCourses, 0);
  assert.deepEqual(preview.weekCourses, [[], [early, late], [], [], [], [], []]);
  assert.deepEqual(preview.weekPool, [early, late]);
  const expected = androidGridFace(true, preview.weekCourses, [1, 2, 3, 4, 5]);
  assert.deepEqual(expected, { face: 'grid', maxNode: 8, columns: [0, 2, 0, 0, 0] });
  assert.equal(preview.weekHasCourses, 1);
  assert.equal(preview.maxNode, expected.maxNode);
  assert.deepEqual(preview.columns.map((courses) => courses.length), expected.columns);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: preview.weekHasCourses, columns: preview.columns }), expected.face);

  // 可见列与被隐藏的星期都有课: 整周课程按星期顺序汇总, 两边都算
  const mixed = harmonyPreviewGrid({
    table: { byDate: { sat: [realCourse] } }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: WEEK.slice(0, 5), dayCourses: [[], [early], [], [], []],
  });
  assert.deepEqual(mixed.weekCourses, [[], [early], [], [], [], [realCourse], []]);
  assert.deepEqual(mixed.weekPool, [early, realCourse]);
  assert.equal(mixed.weekHasCourses, 1);
  assert.equal(mixed.maxNode, androidGridFace(true, mixed.weekCourses, [1, 2, 3, 4, 5]).maxNode);
});

test('Harmony edit preview with an empty week and today visible carries the samples in the whole week', () => {
  // 整周无课, 今天 (周三) 在可见列里: 样例课既在周三那一列, 也在整周课程里
  const preview = harmonyPreviewGrid({
    table: { byDate: {} }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: WEEK.slice(0, 5), dayCourses: [[], [], [], [], []],
  });
  assert.equal(preview.sampleFallback, true);
  assert.deepEqual(preview.weekCourses, [[], [], preview.samples, [], [], [], []]);
  assert.deepEqual(preview.weekPool, preview.samples);
  const expected = androidGridFace(true, preview.weekCourses, [1, 2, 3, 4, 5]);
  assert.deepEqual(expected, { face: 'grid', maxNode: 4, columns: [0, 0, 2, 0, 0] });
  assert.equal(preview.weekHasCourses, 1);
  assert.equal(preview.maxNode, expected.maxNode);
  assert.deepEqual(preview.columns.map((courses) => courses.length), expected.columns);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: preview.weekHasCourses, columns: preview.columns }), expected.face);
});

test('Harmony edit preview counts real courses on hidden days for the judgment and the row count', () => {
  // 有课表, 可见列周一到周五全空, 被隐藏的周六有课: 不注入样例, 仍画网格, 行数到第 8 节
  const preview = harmonyPreviewGrid({
    table: { byDate: { sat: [realCourse] } }, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: WEEK.slice(0, 5), dayCourses: [[], [], [], [], []],
  });
  assert.equal(preview.sampleFallback, false);
  assert.equal(preview.calls.sampleCourses, 0);
  assert.deepEqual(preview.weekCourses, [[], [], [], [], [], [realCourse], []]);
  const expected = androidGridFace(true, preview.weekCourses, [1, 2, 3, 4, 5]);
  assert.equal(preview.weekHasCourses, 1);
  assert.equal(preview.maxNode, expected.maxNode);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: preview.weekHasCourses, columns: preview.columns }), 'grid');
});

test('Harmony edit preview before the semester starts has no sample anywhere in the week, as on Android', () => {
  // 展示第 1 周且整周无课: 七天里没有日期等于今天的一天, 安卓兜底后仍是七天全空 → 占位
  const firstWeek = WEEK.map((day) => `week1-${day}`);
  const preview = harmonyPreviewGrid({
    table: { byDate: {} }, today: 'wed', todayDow: 3, weekDates: firstWeek,
    dayDates: firstWeek.slice(0, 5), dayCourses: [[], [], [], [], []],
  });
  assert.equal(preview.sampleFallback, true);
  assert.deepEqual(preview.weekCourses, [[], [], [], [], [], [], []]);
  assert.equal(preview.weekHasCourses, 0);
  assert.equal(harmonyGridCardFace({ hasTable: 1, weekHasCourses: preview.weekHasCourses, columns: preview.columns }), 'placeholder');
});

test('Harmony edit preview feeds the whole week into the grid row count and long break detection', () => {
  const body = harmonyLoadOther();
  const gridBlock = body.slice(body.indexOf("if (formName.startsWith('WeekGrid')) {"));
  assert.match(gridBlock, /for \(const c of weekPool\) \{ maxNode = Math\.max\(maxNode, c\.startNode \+ c\.step - 1\); \}/);
  assert.match(gridBlock, /MealBreakDetector\.detectDisplayRowIndexes\(timeJson, weekPool, displayedNodeEnds\)/);
  // 列表与周视图不读这个字段, 只有网格族下发
  assert.equal(body.match(/fields\['weekHasCourses'\]/g)?.length, 1);
  // 样例课节次两端一致, 上面的行数期望才成立
  const samples = between(harmonyPreview, 'export function sampleCourses(', '/** 预览取色上下文', 'Harmony sampleCourses');
  assert.match(samples, /math\.startNode = 1;\s*math\.step = 2;/);
  assert.match(samples, /english\.startNode = 3;\s*english\.step = 2;/);
  const androidSamples = between(androidPreview, 'internal fun sampleCourses(', 'internal fun todaySample(', 'Android sampleCourses');
  assert.equal(androidSamples.match(/startNode = 1, step = 2,/g)?.length, 1);
  assert.equal(androidSamples.match(/startNode = 3, step = 2,/g)?.length, 1);
});

// ═══════════ 5. 鸿蒙实现: 兜底在消费之前, hasTable 与作息 ═══════════

test('Harmony applies the fallback after the column dates are known and before anything consumes the courses', () => {
  const body = harmonyLoadOther();
  const columnsLoaded = body.indexOf('dayDates.push(date);');
  const fallback = body.indexOf('let weekHasCourse: boolean');
  assert.ok(columnsLoaded >= 0 && fallback > columnsLoaded, '兜底必须在各列日期算完之后');
  for (const consumer of [
    'const courses: CourseEntity[] = dayCourses[i];',
    'columns.push(previewColumn(dow, date, courses, table, pool,',
    'const weekCourses: CourseEntity[][] = [];',
    'for (const c of weekPool) {',
    'MealBreakDetector.detectDisplayRowIndexes(timeJson, weekPool,',
  ]) {
    const at = body.indexOf(consumer);
    assert.ok(at > fallback, `${consumer} 必须在兜底之后`);
  }
  const column = harmonyPreviewColumn();
  assert.match(column, /column\.courseCount = courses\.length;/);
  assert.match(column, /widgetCourseColor\(c, pool\.filter\(/);
  assert.match(column, /fc\.day = c\.day \|\| dow;/);
});

test('Harmony reports hasTable whenever the fallback ran and uses the default periods without a table', () => {
  const body = harmonyLoadOther();
  assert.match(body, /const sampleFallback: boolean = !weekHasCourse;/);
  assert.match(body, /'hasTable': \(table !== null \|\| sampleFallback\) \? 1 : 0,/);
  assert.doesNotMatch(body, /'hasTable': table !== null \? 1 : 0/);
  assert.match(harmonyPreviewColumn(), /gridDayLanes\(courses, table !== null \? table\.timeJson : DEFAULT_TIME_JSON\)/);
  assert.match(body, /const timeJson: string = table !== null \? table\.timeJson : DEFAULT_TIME_JSON;/);
  const samples = between(harmonyPreview, 'export function sampleCourses(', '/** 预览取色上下文', 'Harmony sampleCourses');
  assert.match(samples, /const dow: number = dayOfWeek\(today\);/);
  assert.match(samples, /math\.day = dow;/);
  assert.match(samples, /english\.day = dow;/);
});

// ═══════════ 6. 宽档: 安卓编辑页不走 loadOtherBitmap, 宽档预览不注入样例 ═══════════

test('Android edit page never routes wide grids through loadOtherBitmap, and the wide loader has no fallback', () => {
  const section = android(`${ANDROID_UI}/WidgetEditAppearanceSection.kt`);
  assert.match(section, /val wideGridPreview = WidgetEditWideGridSection\.appliesTo\(scope\.receiverSimpleName\)/);
  assert.match(section, /val sharedPreview = standardPreview \|\| wideGridPreview/);
  assert.match(section, /value = if \(sharedPreview\) null else withContext\(Dispatchers\.IO\) \{\s*WidgetAppearancePreview\.loadOtherBitmap\(/);
  assert.match(section, /if \(wideGridPreview\) \{\s*null\s*\} else if \(!standardPreview\)/);
  const wideLoader = android(`${ANDROID_WIDGET}/WeekGridWidePreviewLoader.kt`);
  assert.doesNotMatch(wideLoader, /withSampleFallback|sampleCourses/);
  assert.match(wideLoader, /frames\.all \{ frame -> frame\.data\.days\.all \{ it\.courses\.isEmpty\(\) \} \} -> WideGridPreviewStatus\.EMPTY/);
});

test('Harmony wide preview keeps the Android wide loader behavior: no samples, empty window stays EMPTY', () => {
  assert.match(harmonyLoadOther(),
    /if \(formName === 'WeekGridWideWidgetCard' \|\| formName === 'WeekGridWideHWidgetCard'\) \{\s*return null;/);
  assert.doesNotMatch(harmonyWide, /sampleCourses|WidgetAppearancePreview/);
  assert.match(harmonyWide, /if \(!table\) \{ snapshot\.status = WIDE_PREVIEW_NO_TABLE; return snapshot; \}/);
  assert.match(harmonyWide, /snapshot\.status = total === 0 \? WIDE_PREVIEW_EMPTY : WIDE_PREVIEW_READY;/);
});

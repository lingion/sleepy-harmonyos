// 周族小组件编辑预览的样例课兜底对齐契约。
// 安卓真源: ui/screen/widget/WidgetAppearancePreview.kt 的 WeekData.withSampleFallback
// 与 loadOtherBitmap; 数据层 widget/WeekGridWidgetProvider.kt、WeekListWidget.kt、
// WeekViewWidget.kt、WidgetWeekDataLoader.kt; 渲染层 widget/WidgetBitmapRenderers.kt。
// 鸿蒙实现: entry/src/main/ets/widgets/WidgetAppearancePreview.ets 的 loadOtherPreview。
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
  assert.equal(body.match(/previewWeekDate\(table, ctx, jump, anchor, dow\)/g)?.length, 2);
  assert.match(body, /const jump: boolean = ctx !== null && ctx\.enabled && ctx\.status === WEEK_DISPLAY_STATUS_NEAREST_BUSY_DAY;/);
  assert.match(body, /const anchor: Date = jump && ctx !== null \? ctx\.targetDate : today;/);
});

/** 把兜底段去掉类型标注后当普通脚本执行, 依赖全部由调用方给替身 */
function runHarmonyFallback(input) {
  const script = harmonyFallbackBlock().replace(/\b(const|let) (\w+): [A-Za-z\[\]]+ =/g, '$1 $2 =');
  assert.doesNotMatch(script, /\b(const|let) \w+:/, '兜底段里还有没去掉的类型标注');
  const calls = { sampleCourses: 0, weekColumnCourses: 0 };
  const samples = [{ id: -1, day: input.todayDow }, { id: -2, day: input.todayDow }];
  const run = new Function('table', 'all', 'transfers', 'ctx', 'jump', 'anchor', 'context', 'today', 'todayStr',
    'pool', 'dayCourses', 'dayDates', 'weekColumnCourses', 'previewWeekDate', 'sampleCourses', 'formatDate',
    `${script}\nreturn { weekHasCourse, sampleFallback };`);
  const pool = [];
  for (const courses of input.dayCourses) { pool.push(...courses); }
  const result = run(input.table, [], [], null, false, input.today, {}, input.today, input.today,
    pool, input.dayCourses, input.dayDates,
    (table, all, transfers, date) => { calls.weekColumnCourses++; return table.byDate[date] ?? []; },
    (table, ctx, jump, anchor, dow) => input.weekDates[dow - 1],
    () => { calls.sampleCourses++; return samples; },
    (date) => date);
  return { ...result, pool, calls, samples, dayCourses: input.dayCourses };
}

const WEEK = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const realCourse = { id: 7, day: 6 };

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

// 今天被隐藏时的全量网格是两端已知差异: 安卓的占位判定看含隐藏日的七天全量, 样例课
// 落在被隐藏的今天也算有课, 于是画出可见列全空的网格; 鸿蒙卡片只收到可见列, 全空即占位。
// 这里把两端各自的判定口径锁住, 任何一端改了口径都要回来重新核对这条差异。
test('Full week grid with today hidden: Android judges emptiness on all seven days, Harmony on visible columns', () => {
  const grid = android(`${ANDROID_WIDGET}/WeekGridWidgetProvider.kt`);
  const emptyBranch = grid.indexOf('if (!data.hasTable || data.days.isEmpty() || data.days.all { it.courses.isEmpty() }) {');
  const narrowed = grid.indexOf('val sortedDays = data.visibleDays.sorted()');
  assert.ok(emptyBranch >= 0, '安卓网格占位判定不再是 hasTable / days 全量口径');
  assert.ok(narrowed >= 0 && narrowed < emptyBranch, '可见星期只决定列, 不参与占位判定');
  // 行数同样取七天全量, 被隐藏的样例课也会撑起空网格的行数
  assert.match(grid, /val maxNode = \(data\.days\.flatMap \{ it\.courses \}\s*\.maxOfOrNull \{ it\.startNode \+ it\.step - 1 \} \?: allSlots\.size\)/);
  assert.doesNotMatch(between(grid, 'val sortedDays = data.visibleDays.sorted()', 'data.days.all { it.courses.isEmpty() }', 'Android 网格布局段'),
    /data\.days\.filter/);

  const cards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
  const gridCard = between(cards, 'export struct WeekGridWidgetCard {', '@Builder LoadingState()', 'Harmony WeekGridWidgetCard');
  assert.match(gridCard, new RegExp([
    '\\} else if \\(!this\\.hasTable \\|\\| this\\.parseDays\\(\\)\\.length === 0\\s*',
    '\\|\\| this\\.parseDays\\(\\)\\.every\\(\\(day: WeekGridDayItem\\): boolean => day\\.courses\\.length === 0\\)\\) \\{\\s*',
    'this\\.EmptyTableState\\(\\)',
  ].join('')));
  // 鸿蒙下发给卡片的列只有可见星期, 行数也只看这些列
  const body = harmonyLoadOther();
  assert.match(body, /const daysToLoad: number\[\] = visibleDays\.length > 0 \? visibleDays : \[1, 2, 3, 4, 5, 6, 7\];/);
  assert.match(body, /for \(let i = 0; i < daysToLoad\.length; i\+\+\) \{[\s\S]*?columns\.push\(column\);/);
  assert.match(body, /'daysJson': JSON\.stringify\(columns\),/);
  // 今天被隐藏时兜底仍然生效 (hasTable 置 1), 只是没有列可放样例课
  const hiddenToday = runHarmonyFallback({
    table: null, today: 'wed', todayDow: 3, weekDates: WEEK,
    dayDates: ['mon', 'tue', 'thu', 'fri'], dayCourses: [[], [], [], []],
  });
  assert.equal(hiddenToday.sampleFallback, true);
  assert.equal(hiddenToday.calls.sampleCourses, 1);
  assert.ok(hiddenToday.dayCourses.every((courses) => courses.length === 0));
  assert.deepEqual(hiddenToday.pool, []);
});

// ═══════════ 4. 鸿蒙实现: 兜底在消费之前, hasTable 与作息 ═══════════

test('Harmony applies the fallback after the column dates are known and before anything consumes the courses', () => {
  const body = harmonyLoadOther();
  const columnsLoaded = body.indexOf('dayDates.push(date);');
  const fallback = body.indexOf('let weekHasCourse: boolean');
  assert.ok(columnsLoaded >= 0 && fallback > columnsLoaded, '兜底必须在各列日期算完之后');
  for (const consumer of [
    'const courses: CourseEntity[] = dayCourses[i];',
    'column.courseCount = courses.length;',
    'gridDayLanes(courses,',
    'widgetCourseColor(c, pool.filter(',
    'for (const courses of dayCourses) {',
    'MealBreakDetector.detectDisplayRowIndexes(timeJson, pool,',
  ]) {
    const at = body.indexOf(consumer);
    assert.ok(at > fallback, `${consumer} 必须在兜底之后`);
  }
  assert.match(body, /fc\.day = c\.day \|\| dow;/);
});

test('Harmony reports hasTable whenever the fallback ran and uses the default periods without a table', () => {
  const body = harmonyLoadOther();
  assert.match(body, /const sampleFallback: boolean = !weekHasCourse;/);
  assert.match(body, /'hasTable': \(table !== null \|\| sampleFallback\) \? 1 : 0,/);
  assert.doesNotMatch(body, /'hasTable': table !== null \? 1 : 0/);
  assert.match(body, /gridDayLanes\(courses, table !== null \? table\.timeJson : DEFAULT_TIME_JSON\)/);
  assert.match(body, /const timeJson: string = table !== null \? table\.timeJson : DEFAULT_TIME_JSON;/);
  const samples = between(harmonyPreview, 'export function sampleCourses(', '/** 预览取色上下文', 'Harmony sampleCourses');
  assert.match(samples, /const dow: number = dayOfWeek\(today\);/);
  assert.match(samples, /math\.day = dow;/);
  assert.match(samples, /english\.day = dow;/);
});

// ═══════════ 5. 宽档: 安卓编辑页不走 loadOtherBitmap, 宽档预览不注入样例 ═══════════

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

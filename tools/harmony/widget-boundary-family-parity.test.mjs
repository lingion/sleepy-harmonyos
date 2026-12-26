import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
// 工作树不在主检出旁边时, 用 SLEEPY_ANDROID_ROOT 指定安卓仓 (与 check-*.mjs 同名变量)
const androidRoot = process.env.SLEEPY_ANDROID_ROOT
  ? new URL(`file://${process.env.SLEEPY_ANDROID_ROOT.replace(/\/?$/, '/')}`)
  : new URL('../../../../../sleepy/', import.meta.url);
const harmony = (path) => readFileSync(new URL(path, harmonyRoot), 'utf8');
const android = (path) => execFileSync('git', [
  '-C', androidRoot.pathname, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:${path}`,
], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const scheduleWidget = harmony('entry/src/main/ets/widgets/WidgetPublisher.ets');
const androidScheduler = android('app/src/main/java/com/lingion/sleepy/widget/WidgetBoundaryScheduler.kt');

/** 取某个 struct 方法体 — 从声明行到下一个同级方法声明。 */
function body(name) {
  const start = scheduleWidget.indexOf(`private async ${name}(`);
  assert.ok(start >= 0, `${name} not found`);
  const next = scheduleWidget.indexOf('\n  private async ', start + 1);
  return scheduleWidget.slice(start, next < 0 ? scheduleWidget.length : next);
}

test('Android boundary families are the window-anchor widgets only', () => {
  assert.match(androidScheduler, /BOUNDARY_FAMILIES: List<Class<\*>> = ALL_WIDGET_VARIANTS\s*\.map \{ it\.receiverClass \}\s*\.filter \{\s*TodayWidgetReceiver::class\.java\.isAssignableFrom\(it\) \|\|\s*TwoDayWidgetReceiver::class\.java\.isAssignableFrom\(it\) \|\|\s*it == WeekGridSmallWidgetProvider::class\.java\s*\}/);
  // 按登记表展开: 两个基类本身、它们的子类、WeekGrid 小档
  const widgetDir = 'app/src/main/java/com/lingion/sleepy/widget';
  const registered = [...android(`${widgetDir}/WidgetVariantInfo.kt`)
    .matchAll(/WidgetVariantInfo\((\w+)::class\.java/g)].map((m) => m[1]);
  const family = registered.filter((cls) => {
    if (['TodayWidgetReceiver', 'TwoDayWidgetReceiver', 'WeekGridSmallWidgetProvider'].includes(cls)) return true;
    if (!/^(Today|TwoDay)/.test(cls)) return false;
    return new RegExp(`class ${cls} : (TodayWidgetReceiver|TwoDayWidgetReceiver)\\(\\)`)
      .test(android(`${widgetDir}/${cls}.kt`));
  });
  assert.deepEqual(family.sort(), ['TodaySmallWidgetReceiver', 'TodayWideWidgetReceiver', 'TodayWidgetReceiver',
    'TwoDaySmallWidgetReceiver', 'TwoDayWideWidgetReceiver', 'TwoDayWidgetReceiver', 'WeekGridSmallWidgetProvider']);
});

test('every boundary family card reaches a pipeline that arms boundaries', () => {
  const dispatch = body('dispatch');
  for (const [card, call] of [['TodayWidgetCard', 'updateToday'], ['TodaySmallWidgetCard', 'updateToday'],
    ['TodayWideWidgetCard', 'updateToday'], ['TwoDayWidgetCard', 'updateTwoDay'], ['TwoDaySmallWidgetCard', 'updateTwoDay'],
    ['TwoDayWideWidgetCard', 'updateTwoDay'], ['WeekGridSmallWidgetCard', 'updateWeekGrid']]) {
    assert.match(dispatch, new RegExp(`case '${card}':(?:\\s*case '\\w+':)*\\s*await this\\.${call}\\(`), card);
  }
});

test('TwoDay without a today column still arms midnight like any placed Android widget', () => {
  assert.match(androidScheduler, /ALL_WIDGET_VARIANTS\.any \{[\s\S]*?candidates \+= wideBoundaryEpoch\(now\.toLocalDate\(\)\.plusDays\(1\)\.atStartOfDay\(\)\)/);
  assert.match(body('updateTwoDay'), /if \(todayDay\) \{\s*await this\.scheduleNextBoundary\(formId, todayDay\.courses, todayDay\.timeJson\);\s*\} else \{[^}]*await this\.scheduleNextBoundary\(formId, \[\], ''\);\s*\}/);
});

test('Today and TwoDay arm the next course boundary, WeekList/WeekView/WeekGrid only arm midnight', () => {
  assert.match(body('updateToday'), /await this\.scheduleNextBoundary\(formId, data\.courses, data\.timeJson\);/);
  assert.match(body('updateTwoDay'), /await this\.scheduleNextBoundary\(formId, todayDay\.courses, todayDay\.timeJson\);/);
  for (const name of ['updateWeekList', 'updateWeekView', 'updateWeekGrid']) {
    assert.match(body(name), /await this\.scheduleNextBoundary\(formId, \[\], ''\);/);
    assert.doesNotMatch(body(name), /scheduleNextBoundary\(formId, (?!\[\])|scheduleWideVerticalBoundary/);
  }
});

test('WeekGrid small delegates to the Today pipeline so it inherits boundary arming', () => {
  // Android WeekGridWidgetProvider.kt:135 — 只有 SMALL 且 wDp < 150f 才走今日脸；
  // 卡片被拖大到 ≥150vp 必须回全量网格排版。真实宽度取 formProvider.getFormRect(API 20)，
  // 取不到（低版本 / 预览器）时保持旧「2*2 = 小档」行为，不引入回归。
  assert.match(body('updateWeekGrid'), /const gridRect = await this\.formRectVp\(formId\);\s*if \(parseInt\(formDimension\) === 2 && !\(gridRect !== null && gridRect\.width >= 150\)\) \{\s*await this\.updateToday\(formId, true, true\);/);
});

test('wide grid arms per-period window shift only for the vertical face', () => {
  assert.match(body('updateWeekGridWide'), /if \(wideMode === WIDE_MODE_VERTICAL\) \{\s*await this\.scheduleWideVerticalBoundary\(formId, wd\.periods, payload\.hDp\);/);
  assert.match(androidScheduler, /for \(id in awm\.getAppWidgetIds\(ComponentName\(context, WeekGridVerticalWidgetProvider::class\.java\)\)\)/);
});

test('boundary minute is end+1 and falls back to next local midnight', () => {
  assert.match(androidScheduler, /nextBoundaryMin\(endMins: List<Int>, nowMin: Int\): Int\? =\s*endMins\.asSequence\(\)\.map \{ it \+ 1 \}\.filter \{ it > nowMin \}\.minOrNull\(\)/);
  assert.match(body('scheduleNextBoundary'), /const boundary = end \+ 1;/);
  assert.match(body('scheduleNextBoundary'), /Math\.max\(5, Math\.min\(24 \* 60 - nowMin, 24 \* 60\)\)/);
});

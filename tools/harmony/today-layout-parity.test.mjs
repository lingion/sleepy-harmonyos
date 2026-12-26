// 今日页间距与分组标题对照 — Android ui/screen/today/TodayScreen.kt、ui/component/SleepyEmptyState.kt
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';

const KT = 'app/src/main/java/com/lingion/sleepy/ui';
const kt = (path) => execFileSync('git', ['show', `github/main:${path}`], {
  cwd: process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy', encoding: 'utf8', maxBuffer: 1 << 24,
});
const today = readFileSync(new URL('../../entry/src/main/ets/pages/TodayPage.ets', import.meta.url), 'utf8');
const between = (src, from, to) => {
  const start = src.indexOf(from);
  const end = src.indexOf(to, start);
  assert.ok(start >= 0 && end > start, from);
  return src.slice(start, end);
};

test('Android 今日页: 行距 12, 分组标题上留白 12, 分栏间距 8, 状态标签上下 4', () => {
  const src = kt(`${KT}/screen/today/TodayScreen.kt`);
  assert.equal(src.match(/verticalArrangement = Arrangement\.spacedBy\(12\.dp\)/g).length, 2);
  assert.equal(src.match(/modifier = Modifier\.padding\(top = 12\.dp\)/g).length, 2);
  assert.equal(src.match(/R\.string\.today_section_title/g).length, 2);
  assert.equal(src.match(/val laneGap = 8\.dp/g).length, 2);
  assert.match(src.slice(src.indexOf('private fun Stat(')), /padding\(horizontal = 12\.dp, vertical = 4\.dp\)/);
  const empty = kt(`${KT}/component/SleepyEmptyState.kt`);
  assert.match(empty, /\.padding\(SleepyTheme\.Spacing\.lg\)/);
  assert.match(empty, /titleMedium\.copy\(fontWeight = FontWeight\.SemiBold\)/);
});

test('鸿蒙今日页使用相同间距, 分组标题不借用组件名称', () => {
  assert.match(between(today, 'Scroll() {', 'this.TodayHeader();'), /Column\(\{ space: 12 \}\)/);
  const head = between(today, '@Builder TodaySectionHead()', 'private laneIndexes(');
  assert.match(head, /app\.string\.today_section_title/);
  assert.doesNotMatch(today, /widget_today_label/);
  assert.match(head, /top: 12 \}\)/);
  const lanes = between(today, '@Builder TodayConflictRow(', '@Builder Stat(');
  assert.match(lanes, /gap: 8, /);
  assert.equal(lanes.match(/\(\{ space: 8 \}\)/g).length, 2);
  assert.match(between(today, '@Builder Stat(', '@Builder PeriodConflictBanner('), /top: 4, bottom: 4 \}\)/);
  const empty = between(today, '@Builder EmptyToday()', 'private courseDisplayTime(');
  assert.match(empty, /\.padding\(24\)/);
  assert.equal(empty.match(/\.fontWeight\(600\)/g).length, 3);
});

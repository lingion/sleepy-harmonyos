import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const read = path => readFileSync(fileURLToPath(new URL(`../../entry/src/main/ets/${path}`, import.meta.url)), 'utf8');
const slice = (source, start, end) => {
  const from = source.indexOf(start);
  assert.ok(from >= 0, `找不到 ${start}`);
  const to = source.indexOf(end, from + start.length);
  return source.slice(from, to < 0 ? source.length : to);
};

test('所有课表页: 每行内容靠左, 导入时间与课表名同一左缘', () => {
  const row = slice(read('pages/AllTablesPage.ets'), '@Builder TableRow(', '@Builder TableIdentity(');
  assert.match(row, /\n {4}\}\n {4}\.width\('100%'\)\n {4}\.alignItems\(HorizontalAlign\.Start\)/);
});

test('网格表头: 每格与下方课程卡同宽同位, 底色与网格外框一致', () => {
  const grid = read('components/CourseTableView.ets');
  const head = slice(grid, '  DayHeadCell(day: number) {', '\n  }\n');
  const card = slice(grid, '  CourseOverlayCard(course: CourseEntity) {', '\n  }\n');
  const cardWidth = card.match(/\n {4}\.width\('(\d+)%'\)/)[1];
  assert.match(head, new RegExp(`\\.width\\('${cardWidth}%'\\)`));
  assert.doesNotMatch(head, /\.margin\(\{ left:/);
  const bar = slice(grid, '// ── 表头 ──', '// ── 网格主体');
  assert.doesNotMatch(bar, /backgroundColor\(colors\(this\.isDark\)\.surface\)/);
});

test('今日页: 并排课程把课名放在时间下方, 课名占满整栏', () => {
  const today = read('pages/TodayPage.ets');
  assert.match(slice(today, '@Builder TodayConflictRow(', '@Builder Stat('), /this\.TodayStackedCourseCard\(course\)/);
  const stacked = slice(today, '@Builder TodayStackedCourseCard(', '\n  }\n');
  assert.match(stacked, /^@Builder TodayStackedCourseCard\(course: CourseEntity\) \{\n {4}Column\(/);
  assert.doesNotMatch(stacked, /\.width\(76\)/);
  assert.ok(stacked.indexOf('this.TodayCourseTime(course)') < stacked.indexOf('this.TodayCourseInfo(course)'));
});

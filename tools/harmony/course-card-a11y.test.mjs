// 课表课程卡的读屏描述: 位置表达的星期与节次、停课灰显都要能念出来。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');
const view = read('entry/src/main/ets/components/CourseTableView.ets');

test('网格卡与周视图课程行合成一个节点并带完整描述', () => {
  for (const head of ['  CourseOverlayCard(course: CourseEntity) {', '  LessonRow(course: CourseEntity']) {
    const at = view.indexOf(head);
    assert.ok(at >= 0, head);
    const body = view.slice(at, view.indexOf('\n  }\n', at));
    assert.match(body, /\.accessibilityGroup\(true\)/, head);
    assert.match(body, /\.accessibilityText\(courseSpokenText\(/, head);
  }
  const spoken = view.slice(view.indexOf('function courseSpokenText('));
  const body = spoken.slice(0, spoken.indexOf('\n}\n'));
  for (const piece of [/dayName\(ctx, day\)/, /periodRangeLabel\(/, /course\.room/, /course_a11y_day_off/]) {
    assert.match(body, piece);
  }
});

test('停课灰显说明六种语言都有', () => {
  for (const locale of ['base', 'en_US', 'es_ES', 'ja_JP', 'zh_CN', 'zh_TW']) {
    const strings = JSON.parse(read(`entry/src/main/resources/${locale}/element/string.json`)).string;
    assert.ok(strings.some((s) => s.name === 'course_a11y_day_off' && s.value.length > 0), locale);
  }
});

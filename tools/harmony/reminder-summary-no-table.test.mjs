import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const src = readFileSync(new URL('../../entry/src/main/ets/widgets/CourseNotificationScheduler.ets', import.meta.url), 'utf8');

test('没有开启提醒的课表时不排每日摘要', () => {
  const body = src.slice(src.indexOf('private async scheduleSummaries('), src.indexOf('private summaryNotificationId('));
  assert.match(body, /if \(tables\.length === 0\) \{[\s\S]*?return;/);
  assert.ok(body.indexOf('if (tables.length === 0)') < body.indexOf('publishSummary('));
});

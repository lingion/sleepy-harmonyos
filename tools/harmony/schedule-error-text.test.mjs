import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = (p) => readFileSync(new URL(`../../entry/src/main/ets/${p}`, import.meta.url), 'utf8');

const page = read('pages/SchedulePage.ets');

test('课表主页的错误页和吐司不显示异常原文', () => {
  assert.match(page, /detail: \$r\('app\.string\.pg_retry_or_log'\),/);
  assert.doesNotMatch(page, /detail: this\.error/);
  assert.doesNotMatch(page, /this\.toast\(message\)/);
  assert.doesNotMatch(page, /this\.toast\(e instanceof Error/);
});

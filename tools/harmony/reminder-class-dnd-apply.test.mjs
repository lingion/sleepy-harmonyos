import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = (p) => readFileSync(new URL(`../../entry/src/main/ets/${p}`, import.meta.url), 'utf8');

test('切换上课自动勿扰后立即重排提醒', () => {
  assert.match(read('pages/ReminderPage.ets'),
    /ClassDndScheduler\.setEnabled\(getContext\(this\), on\);\s*this\.applyNotifications\(\);/);
});

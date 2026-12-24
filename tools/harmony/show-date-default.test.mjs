// 表头显示日期的出厂默认与安卓, iOS, 网页端一致。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

test('表头显示日期缺省开启', () => {
  const prefs = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/utils/AppPrefs.ets'), 'utf8');
  assert.match(prefs, /isShowDate\(context: Context\): boolean \{ return readPref\(context, KEY_SHOW_DATE, true\); \}/);
});

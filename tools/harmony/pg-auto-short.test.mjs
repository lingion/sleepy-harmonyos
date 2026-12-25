import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

test('取色盘自动色点的短标签表示自动, 不是起始', () => {
  const expected = { base: '自', zh_CN: '自', zh_TW: '自', en_US: 'Auto', es_ES: 'Auto', ja_JP: '自' };
  for (const [lang, value] of Object.entries(expected)) {
    const json = JSON.parse(readFileSync(
      new URL(`../../entry/src/main/resources/${lang}/element/string.json`, import.meta.url), 'utf8'));
    assert.equal(json.string.find((s) => s.name === 'pg_auto_short').value, value, lang);
  }
});

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = (p) => readFileSync(new URL(`../../entry/src/main/ets/${p}`, import.meta.url), 'utf8');

test('周列表与周视图小档预览下发紧凑脸数据', () => {
  const preview = read('widgets/WidgetAppearancePreview.ets');
  assert.match(preview, /'smallVariant': compact \? 1 : 0,/);
  assert.match(preview, /'compactDaysJson': compactColumns\.length > 0 \? JSON\.stringify\(compactColumns\) : '',/);
});

test('小档预览容器固定为 140 宽, 卡片才会选到紧凑脸', () => {
  const page = read('pages/WidgetEditPage.ets');
  assert.match(page, /if \(this\.isCompactFamily\(\)\) \{ return 140; \}/);
  assert.match(page, /\.width\(this\.isCompactFamily\(\) \? this\.appearancePreviewW\(\) : '100%'\)/);
});

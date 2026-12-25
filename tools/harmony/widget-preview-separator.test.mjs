import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const preview = readFileSync(new URL('../../entry/src/main/ets/widgets/WidgetAppearancePreview.ets', import.meta.url), 'utf8');

test('周视图预览读取分隔线开关, 与桌面卡片一致', () => {
  assert.match(preview, /'showSeparator': AppPrefs\.isWidgetSeparator\(context\) \? 1 : 0,/);
});

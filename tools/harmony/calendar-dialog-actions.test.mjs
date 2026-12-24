// 日历导入主弹窗的底部动作: 导入与删除各有自己的按钮, 底部不得再放两个行为相同的键。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const source = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/components/CalendarImportDialog.ets'), 'utf8');
const main = source.slice(source.indexOf('  MainDialog()'), source.indexOf('  MainTextContent()'));

test('日历导入主弹窗两种外壳的底部都只有一个关闭键', () => {
  const actions = main.match(/DialogActionButtons\(\{[\s\S]*?\}\)/g) ?? [];
  assert.equal(actions.length, 2);
  for (const block of actions) {
    assert.match(block, /confirmText: [^\n]*app\.string\.action_close/);
    assert.doesNotMatch(block, /dismissText/);
  }
});

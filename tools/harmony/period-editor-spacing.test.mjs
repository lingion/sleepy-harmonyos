// 节次编辑器留白 — 对齐 Android TimeSlotEditor / SmartPeriodEditor (lingion/sleepy#569 #574)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const read = (name) => fs.readFileSync(new URL(`../../entry/src/main/ets/components/${name}.ets`, import.meta.url), 'utf8');
const manual = read('TimeSlotEditor');
const smart = read('SmartPeriodEditor');
const between = (source, from, to) => source.slice(source.indexOf(from), source.indexOf(to, source.indexOf(from)));

test('作息表绑定行: 行距 8, 上下 12, 最小高 48', () => {
  assert.match(between(manual, 'BindTabBuilder() {', 'BindChoiceRow(id'), /Column\(\{ space: 8 \}\)/);
  const row = between(manual, 'BindChoiceRow(id: number', 'ManualEditorBuilder() {');
  assert.match(row, /\.padding\(\{ left: 12, right: 12, top: 12, bottom: 12 \}\)/);
  assert.match(row, /\.constraintSize\(\{ minHeight: 48 \}\)/);
});

test('手动编辑: 表头左右 16 下 8, 行距与内边距 8', () => {
  const list = between(manual, 'ManualEditorBuilder() {', 'ManualRowBuilder(node: number) {');
  assert.match(list, /\.padding\(\{ left: 16, right: 16, bottom: 8 \}\)/);
  assert.match(list, /Column\(\{ space: 8 \}\)/);
  assert.match(list, /\.padding\(8\);/);
  const row = between(manual, 'ManualRowBuilder(node: number) {', 'private isBlankRow');
  assert.match(row, /\.padding\(\{ left: 8, right: 8, top: 8, bottom: 8 \}\)/);
  assert.equal(row.match(/\.padding\(\{ left: 8, right: 8, bottom: 4 \}\)/g).length, 2);
});

test('智能排课: 标题只留下方 12, 各区块间距与安卓一致', () => {
  const body = between(smart, '  build() {\n    Column() {\n      // ── 输入区标题', 'AssignmentGroupSectionBuilder(isBreak');
  assert.equal(body.match(/\.padding\(\{ bottom: 12 \}\)/g).length, 5, '四处区块标题与错误行');
  assert.doesNotMatch(body, /left: 4/);
  assert.match(body, /\.margin\(\{ bottom: 8 \}\);\s*\/\/ ── 第一节开始时间/);
  assert.equal(body.match(/\.width\('100%'\)\s*(?:\/\/[^\n]*\s*)?\.margin\(\{ bottom: 8 \}\);/g).length, 3, '时长行与两行添加按钮');
  assert.match(body, /\.margin\(\{ top: 12 \}\);\s*this\.PreviewListBuilder\(\)/);
  const group = between(smart, 'AssignmentGroupSectionBuilder(isBreak: boolean', 'GroupHeaderBuilder(isBreak: boolean');
  assert.match(group, /\.margin\(\{ bottom: 12 \}\)/);
  const header = between(smart, 'GroupHeaderBuilder(isBreak: boolean, groupIdx: number) {', 'AssignmentGridBuilder(isBreak: boolean');
  assert.match(header, /\.margin\(\{ bottom: 12 \}\)/);
  assert.match(between(smart, 'PreviewListBuilder() {\n', 'PreviewRowBuilder(slot, i)'), /Column\(\{ space: 4 \}\)/);
});

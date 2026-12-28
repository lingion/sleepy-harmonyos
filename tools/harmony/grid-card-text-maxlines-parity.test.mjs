// 网格卡片文字行数上限收口接线 — 对齐安卓 Text(maxLines=...) 带 Constraints.maxHeight 测量
// 的效果: 超出可用高度的行会被省略号截断, 不会真的画出设置值允许的全部行数
// (932c0c43c/#576 走查修复)。用静态源码走查确认 GridCardTextView.ets 真的把
// GridCardTextLayout.clampedMaxLines() 的收口结果喂给 measureTextSize 与 Text.maxLines,
// 而不是直接用设置值 this.nameLines/this.subLines。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const source = fs.readFileSync(`${ROOT}/entry/src/main/ets/components/GridCardTextView.ets`, 'utf8');

test('clampedMaxLines 已导入并在 measureBoxes() 里被调用两次(课程名/副信息各一次)', () => {
  assert.match(source, /import\s*\{[^}]*clampedMaxLines[^}]*\}\s*from\s*'\.\.\/utils\/GridCardTextLayout'/s);
  const calls = source.match(/clampedMaxLines\(/g) ?? [];
  assert.equal(calls.length, 2, 'clampedMaxLines 必须分别给课程名和副信息收口一次');
});

test('副信息的行数上限按 subMaxHeight 的可用高度收口, 不是直接用设置值 this.subLines', () => {
  const measureBoxes = source.slice(source.indexOf('private measureBoxes()'), source.indexOf('build() {'));
  assert.match(measureBoxes, /subMaxHeight\(this\.innerH, this\.subLines,/);
  assert.match(measureBoxes, /clampedSubLines: number = .*clampedMaxLines\(this\.subLines, subAvail,/);
  assert.doesNotMatch(measureBoxes, /maxLines:\s*this\.subLines\b/, '副信息测量不得再直接用设置值当行数上限');
});

test('课程名的行数上限用副信息测量后的剩余高度收口, 不是直接用设置值 this.nameLines', () => {
  const measureBoxes = source.slice(source.indexOf('private measureBoxes()'), source.indexOf('build() {'));
  assert.match(measureBoxes, /clampedNameLines: number = clampedMaxLines\(this\.nameLines, nameAvail,/);
  assert.doesNotMatch(measureBoxes, /maxLines:\s*this\.nameLines\b/, '课程名测量不得再直接用设置值当行数上限');
});

test('Text.maxLines 用测量时同一个收口后的行数, 不是重新读设置值', () => {
  assert.match(source, /\.maxLines\(this\.measureBoxes\(\)\.nameMaxLines\)/);
  assert.match(source, /\.maxLines\(this\.measureBoxes\(\)\.subMaxLines\)/);
  assert.doesNotMatch(source, /\.maxLines\(this\.nameLines\)/);
  assert.doesNotMatch(source, /\.maxLines\(this\.subLines\)/);
});

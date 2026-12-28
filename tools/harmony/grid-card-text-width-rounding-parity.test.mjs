// 网格卡片文字宽度取整 — 测量必须用渲染时实际生效的字号/行高/宽度(含 gridScale), 不能用
// 未缩放的值再线性乘 gridScale 近似; 文本框宽度向测得宽度上取整到整数再加 1px 安全余量,
// 但不超过可用宽度 (932c0c43c/#576 走查修复)。用静态源码走查确认接线, 不跑 ArkUI 渲染。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const source = fs.readFileSync(`${ROOT}/entry/src/main/ets/components/GridCardTextView.ets`, 'utf8');
const measureBoxes = source.slice(source.indexOf('private measureBoxes()'), source.indexOf('build() {'));

test('测量用的 constraintWidth/fontSize/lineHeight 都已乘 gridScale, 与渲染时的 Text 属性同一组值', () => {
  assert.match(measureBoxes, /measureW: number = \(this\.innerW > 0 \? this\.innerW : 1\) \* this\.gridScale/);
  assert.match(measureBoxes, /fontSize: 9 \* this\.subScale \* this\.gridScale/);
  assert.match(measureBoxes, /fontSize: 10 \* this\.nameScale \* this\.gridScale/);
  assert.doesNotMatch(measureBoxes, /fontSize: 9 \* this\.subScale,/, '不得再用未缩放字号测量');
  assert.doesNotMatch(measureBoxes, /fontSize: 10 \* this\.nameScale,/, '不得再用未缩放字号测量');
});

test('文本框宽度向测得宽度上取整加 1px, 并封顶到可用宽度, 不是直接用测得宽度', () => {
  assert.match(measureBoxes, /nameBoxW: number = Math\.min\(Math\.ceil\(Math\.max\(nameW, 1\)\) \+ 1, measureW\)/);
  assert.match(measureBoxes, /subBoxW: number = Math\.min\(Math\.ceil\(Math\.max\(subW, 1\)\) \+ 1, measureW\)/);
});

test('left() 的笔画范围(inkRight)仍用测得的原始宽度 nameW/subW, 不用取整后的框宽', () => {
  assert.match(measureBoxes, /left\(measureW, nameBoxW, 0, nameW, this\.nameX\)/);
  assert.match(measureBoxes, /left\(measureW, subBoxW, 0, subW, this\.subX\) : 0/);
});

test('measureBoxes() 的输出已经是最终渲染坐标, build() 不再对 width/position 额外乘 gridScale', () => {
  const build = source.slice(source.indexOf('build() {'));
  assert.match(build, /\.width\(this\.measureBoxes\(\)\.nameBoxW\)/);
  assert.match(build, /\.width\(this\.measureBoxes\(\)\.subBoxW\)/);
  assert.doesNotMatch(build, /this\.measureBoxes\(\)\.nameBoxW \* this\.gridScale/);
  assert.doesNotMatch(build, /this\.measureBoxes\(\)\.nameLeft \* this\.gridScale/);
  assert.doesNotMatch(build, /this\.measureBoxes\(\)\.subBoxW \* this\.gridScale/);
  assert.doesNotMatch(build, /this\.measureBoxes\(\)\.subLeft \* this\.gridScale/);
});

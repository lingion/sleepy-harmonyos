// 卡片源码只能使用 SDK 声明里标了 @form 的接口; 用了不支持的接口, 卡片内容会空白或点击无反应。
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = (p) => readFileSync(join(root, p), 'utf8');
const strip = (s) => s.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:])\/\/.*$/gm, '$1');
const cards = strip(read('entry/src/main/ets/widgets/WidgetCards.ets'));

test('每张卡片都是动态卡, 否则卡面点击事件不会触发', () => {
  const forms = JSON.parse(read('entry/src/main/resources/base/profile/form_config.json')).forms;
  assert.equal(forms.length, 15);
  assert.deepEqual(forms.filter((f) => f.isDynamic !== true).map((f) => f.name), []);
});

test('卡片源码不使用卡片渲染进程不支持的接口', () => {
  for (const [name, re] of [
    ['onAreaChange', /\.onAreaChange\(/],
    ['Scroll 组件', /\bScroll\(/],
    ['scrollable', /\.scrollable\(/],
    ['heightAdaptivePolicy', /\.heightAdaptivePolicy\(/],
    ['把 UIContext 传给 postCardAction', /post\w+\(this\.getUIContext\(\)/],
  ]) {
    assert.doesNotMatch(cards, re, `卡片不能使用 ${name}`);
  }
});

test('间隔不用带数字的 Blank: 它会吃掉主轴全部剩余空间', () => {
  assert.doesNotMatch(cards, /\bBlank\(\s*[\d.'"]/);
});

test('翻页三角朝向正确: 前一天尖角在左, 后一天尖角在右, 且位于按钮中央', () => {
  assert.match(cards, /\$\$\.pointLeft \? \$r\('app\.media\.ic_nav_prev_day'\) : \$r\('app\.media\.ic_nav_next_day'\)/);
  const pts = (n) => [...read(`entry/src/main/resources/base/media/${n}.svg`)
    .match(/ d="([^"]+)"/)[1].matchAll(/([\d.]+) ([\d.]+)/g)].map((m) => [Number(m[1]), Number(m[2])]);
  const p = pts('ic_nav_prev_day'); const n = pts('ic_nav_next_day');
  assert.ok(p[0][0] < p[1][0] && p[0][0] < p[2][0]);
  assert.ok(n[0][0] > n[1][0] && n[0][0] > n[2][0]);
  for (const tri of [p, n]) for (const k of [0, 1]) {
    const v = tri.map((q) => q[k]);
    assert.equal((Math.min(...v) + Math.max(...v)) / 2, 8);
  }
});

test('列表键包含条目内容: 只用编号做键时, 数据更新后卡面仍显示旧内容', () => {
  const keys = [...cards.matchAll(/\}, \((\w+): (\w+)(?:, \w+: number)?\)(?:: string)? => (.+)\)$/gm)];
  assert.ok(keys.length >= 15);
  for (const [line, name, type] of keys) {
    if (type === 'number') continue;
    assert.match(line, new RegExp(`JSON\\.stringify\\(${name}\\)`), line);
  }
});

test('加载中不画占位日期和翻页条', () => {
  assert.doesNotMatch(cards, /dateLabel: string = '1\/1'/);
  assert.match(cards, /this\.navButtons === 1 && this\.loading !== 1/);
});

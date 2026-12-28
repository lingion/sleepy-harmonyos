// 网格预览尺寸快照 — 对齐 Android ui/component/GridMetrics.kt 的 GridEnvironment.last /
// rememberGridPreviewMetrics (932c0c43c/#576 系列提交「设置页预览与课表网格采用同一套尺寸」)。
// 用真实 TypeScript 编译执行 GridPreviewEnvironment.ets (纯逻辑无 import, 无需剥类型标注)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const FILE = path.join(ROOT, 'entry/src/main/ets/utils/GridPreviewEnvironment.ets');

function load() {
  const js = ts.transpileModule(fs.readFileSync(FILE, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  const module = { exports: {} };
  vm.runInThisContext(`(function(module, exports) {${js}\n})`, { filename: FILE })(module, module.exports);
  return module.exports;
}

function env(G, overrides) {
  const e = new G.GridPreviewEnvironment();
  e.slotHeightDp = overrides.slotHeightDp ?? 60;
  e.rowGapDp = overrides.rowGapDp ?? 4;
  e.dayColWidthDp = overrides.dayColWidthDp ?? 100;
  e.scale = overrides.scale ?? 1;
  e.cornerRatio = overrides.cornerRatio ?? 1;
  e.totalContentWidthDp = overrides.totalContentWidthDp ?? 0;
  return e;
}

test('网格从未发布快照时, getGridPreviewEnvironment 返回 null', () => {
  const G = load();
  assert.equal(G.getGridPreviewEnvironment(), null);
});

test('publishGridPreviewEnvironment 后, getGridPreviewEnvironment 能原样读回同一份快照', () => {
  const G = load();
  const e = env(G, { slotHeightDp: 72, rowGapDp: 5, dayColWidthDp: 120, scale: 1.1, cornerRatio: 0.8, totalContentWidthDp: 360 });
  G.publishGridPreviewEnvironment(e);
  const got = G.getGridPreviewEnvironment();
  assert.equal(got.slotHeightDp, 72);
  assert.equal(got.rowGapDp, 5);
  assert.equal(got.dayColWidthDp, 120);
  assert.equal(got.scale, 1.1);
  assert.equal(got.cornerRatio, 0.8);
  assert.equal(got.totalContentWidthDp, 360);
});

test('再次 publish 会覆盖上一份快照, 不是累加或忽略', () => {
  const G = load();
  G.publishGridPreviewEnvironment(env(G, { slotHeightDp: 60 }));
  G.publishGridPreviewEnvironment(env(G, { slotHeightDp: 90 }));
  assert.equal(G.getGridPreviewEnvironment().slotHeightDp, 90);
});

test('previewCardOuterHeightDp: 占 periods 节课的高度 = periods×slotHeightDp + (periods-1)×rowGapDp, 与 CourseTableView.cardHOf 等权重行的结果同口径', () => {
  const G = load();
  const e = env(G, { slotHeightDp: 60, rowGapDp: 4 });
  // 1 节课不含内部间隙, 直接等于 slotH; 2 节课含 1 道行间 gap。
  assert.equal(G.previewCardOuterHeightDp(e, 1), 60);
  assert.equal(G.previewCardOuterHeightDp(e, 2), 2 * 60 + 4);
  assert.equal(G.previewCardOuterHeightDp(e, 3), 3 * 60 + 2 * 4);
});

test('previewCardOuterHeightDp: 结果最低封到 1, 不会因为行高为 0 变成 0 或负数', () => {
  const G = load();
  const e = env(G, { slotHeightDp: 0, rowGapDp: 10 });
  assert.equal(G.previewCardOuterHeightDp(e, 1), 1);
});

test('previewCardOuterHeightDp: periods 非法(0 或负数)按 1 节课处理, 不产生负的内部间隙项', () => {
  const G = load();
  const e = env(G, { slotHeightDp: 60, rowGapDp: 4 });
  assert.equal(G.previewCardOuterHeightDp(e, 0), 60);
  assert.equal(G.previewCardOuterHeightDp(e, -1), 60);
});

test('previewCardOuterWidthDp: 卡片外宽 = 日列宽 × 0.92, 与真实卡片 92% 日列宽同口径', () => {
  const G = load();
  const e = env(G, { dayColWidthDp: 100 });
  assert.equal(G.previewCardOuterWidthDp(e), 92);
});

test('previewCardInnerHeightDp/previewCardInnerWidthDp: 换算回未乘 scale 的逻辑单位并扣 8, 与 cardInnerH/cardInnerW 同口径', () => {
  const G = load();
  const e = env(G, { slotHeightDp: 60, rowGapDp: 4, dayColWidthDp: 100, scale: 2 });
  // outerH(1 period) = 60, innerH = 60/2 - 8 = 22
  assert.equal(G.previewCardInnerHeightDp(e, 1), 22);
  // outerW = 92, innerW = 92/2 - 8 = 38
  assert.equal(G.previewCardInnerWidthDp(e), 38);
});

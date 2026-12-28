// 节次栏列宽/字号取舍 — 对齐 Android ui/component/PeriodHeaderColumnSizing.kt (932c0c43c/#576)。
// Android 真源: app/src/test/java/com/lingion/sleepy/ui/component/PeriodHeaderColumnSizingTest.kt (v1.1.3)。
// 字号 (fontScale) 与宽度 (widthScale) 两个用户滑杆在 PeriodHeaderGeometry.ets 的
// solvePeriodHeaderSize/maxHeaderTextScale/periodHeaderColumnSizeVp 汇合; 本文件逐条对照安卓单测。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.PARITY_SRC_DIR ?? harmonyRoot.pathname.replace(/\/$/, '');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const exists = (p) => fs.existsSync(path.join(ROOT, p));

// 纯函数抽取执行 (与 period-header-parity.test.mjs 同一手法): 去掉 import/export, 剥类型标注。
function loadGeometry() {
  const p = 'entry/src/main/ets/utils/PeriodHeaderGeometry.ets';
  assert.ok(exists(p), 'PeriodHeaderGeometry.ets 缺失');
  let src = read(p);
  src = src.replace(/^import[\s\S]*?;\s*$/m, '');
  src = src.replace(/export type HeaderMeasureFn[^;]+;/, '');
  src = src.replace(/export /g, '');
  src = src.replace(/: \(textScale: number\) => number/g, '');
  src = src.replace(/: \(\(textScale: number\) => number\) \| null/g, '');
  src = src.replace(/: (number|string|boolean|HeaderMeasureFn|PeriodHeaderMetrics|PeriodHeaderPlacement|LegacyDashRowInk|LegacyDashColumnVertical|LegacyDashColumn|LegacyDashPlacement|PeriodHeaderAdaptiveFont|HeaderRowConstraint|HeaderSlotInput|PeriodHeaderSizeResult)(\[\])?(\s*\|\s*null)?/g, '');
  const stub = `const PeriodHeaderFormatter = {
    fullLabel: (n, s) => '第' + n + '节',
    range: (a, b, s) => a === b ? String(a) : a + '-' + b,
  };\n`;
  src = src.replace(/\bprivate /g, '');
  src = src.replace(/^(\s+)(startWidth|endWidth|labelWidth|showX|timeSize|labelSize|widthDp|textScale)\s*$/gm, '$1$2;');
  const fn = new Function(stub + src + `
    return { PeriodHeaderMetrics, solvePlacement, solveColumnPlacement,
      computeHeaderFont, headerFontForColumn, headerFontForPreview,
      legacyDashColumnPx, legacyCenteredColumnPx, legacyColumnVerticalFit,
      threeLineWidthVp, legacyLineWidthVp, legacyTimeWidthVp, HeaderSlotInput, LegacyDashRowInk,
      PeriodHeaderAdaptiveFont, PeriodHeaderSizeResult,
      solvePeriodHeaderSize, maxHeaderTextScale, threeLineColumnWidthVp, periodHeaderColumnSizeVp,
      PERIOD_HEADER_CARD_PAD_DP, PERIOD_HEADER_MIN_WIDTH_DP, PERIOD_HEADER_MIN_TEXT_SCALE,
      PERIOD_HEADER_MAX_WIDTH_FRACTION, HEADER_MAX_LABEL_SP };`);
  return fn();
}

const pad = 6;
const textWidth = 50;
const total = 360;
const scales = (() => { const out = []; for (let i = 14; i <= 30; i++) out.push(i / 20); return out; })();

function solve(G, { font = 1, width = 1, maxText = 2, text = textWidth } = {}) {
  return G.solvePeriodHeaderSize(font, width, maxText, 46, pad, total, (ts) => pad + text * ts);
}

test('默认值: 列宽按内容宽+pad 收口到下限, 字号跟随行高上限', () => {
  const G = loadGeometry();
  let r = solve(G);
  assert.equal(r.widthDp, 56);
  assert.equal(r.textScale, 1);
  r = solve(G, { text: 30 });
  assert.equal(r.widthDp, 46);
  assert.equal(r.textScale, 1);
  // 行高装不下默认字号时字号按行高收口, 默认列宽不变
  r = solve(G, { maxText: 0.8 });
  assert.equal(r.widthDp, 56);
  assert.ok(Math.abs(r.textScale - 0.8) < 1e-9);
});

test('任意取值下文字都放得进列宽, 且不缩到可读下限以下', () => {
  const G = loadGeometry();
  for (const font of scales) {
    for (const width of scales) {
      for (const text of [30, 50, 90, 200]) {
        const r = solve(G, { font, width, text });
        const at = `font=${font} width=${width} text=${text} ${JSON.stringify(r)}`;
        assert.ok(pad + text * r.textScale <= r.widthDp + 0.01, at);
        assert.ok(r.textScale >= G.PERIOD_HEADER_MIN_TEXT_SCALE - 0.001, at);
        assert.ok(r.textScale <= font + 0.001, at);
      }
    }
  }
});

test('列宽跟随宽度滑杆单调变化, 封顶于网格总宽的占比', () => {
  const G = loadGeometry();
  const widths = scales.map((w) => solve(G, { width: w }).widthDp);
  const sorted = [...widths].sort((a, b) => a - b);
  assert.deepEqual(widths, sorted);
  assert.ok(widths[0] < 56 && widths[widths.length - 1] > 56);
  const capped = solve(G, { width: 1.5, text: 100 });
  assert.ok(Math.abs(capped.widthDp - total * G.PERIOD_HEADER_MAX_WIDTH_FRACTION) < 0.01);
  // 默认宽度本身就超过上限时保持默认, 不被动收窄
  const wide = solve(G, { text: 200 });
  assert.ok(Math.abs(wide.widthDp - 206) < 0.01);
});

test('收窄列宽先吃掉预留余量, 吃完才缩字', () => {
  const G = loadGeometry();
  const drawnText = 35;
  const drawn = (width) => G.solvePeriodHeaderSize(
    1, width, 1, 46, pad, total,
    (ts) => pad + textWidth * ts,
    (ts) => pad + drawnText * ts,
  );
  const full = drawn(1);
  assert.equal(full.widthDp, 56);
  assert.equal(full.textScale, 1);
  assert.equal(drawn(0.8).textScale, 1);
  for (const width of scales) {
    const r = drawn(width);
    assert.ok(pad + drawnText * r.textScale <= r.widthDp + 0.01, `${width} ${JSON.stringify(r)}`);
  }
  assert.ok(drawn(0.7).textScale < 1);
});

test('预留宽度比实际要画的窄时, 列宽长到实际绘制宽度', () => {
  const G = loadGeometry();
  const r = G.solvePeriodHeaderSize(1, 1, 1, 46, pad, total, (ts) => pad + textWidth * ts, (ts) => pad + 70 * ts);
  assert.equal(r.widthDp, 76);
  assert.equal(r.textScale, 1);
});

test('放大字号被行高上限封顶', () => {
  const G = loadGeometry();
  assert.ok(Math.abs(solve(G, { font: 1.5 }).textScale - 1.5) < 0.001);
  assert.ok(Math.abs(solve(G, { font: 1.5, maxText: 1.2 }).textScale - 1.2) < 0.001);
  assert.ok(Math.abs(solve(G, { font: 1.5, maxText: 0.8 }).textScale - 0.8) < 0.001);
  // 矮行里调小字号仍然有效
  assert.ok(Math.abs(solve(G, { font: 0.8, maxText: 0.8 }).textScale - 0.64) < 0.001);
});

test('三行文字刚好占满行高时没有放大余量, 行高富余时能放大', () => {
  const G = loadGeometry();
  const font = G.headerFontForPreview(80, 50);
  const max = (h) => G.maxHeaderTextScale(h, 1, 1, font.labelSize, false);
  assert.ok(Math.abs(max(50) - 1) < 0.001);
  assert.ok(max(80) > 1.4);
});

test('legacy 两行字号跟涨直到贴满行高; 隐藏时间后放大余量更大', () => {
  const G = loadGeometry();
  const max = (hideTime) => G.maxHeaderTextScale(59.5, 1, 1, null, hideTime);
  assert.ok(Math.abs(max(false) - 2) < 0.001);
  assert.ok(max(true) > max(false));
  const maxAt = (h) => G.maxHeaderTextScale(h, 1, 1, null, false);
  // 两行文字共 28.75dp: 行高只差间距时不缩字, 再矮才缩
  assert.ok(Math.abs(maxAt(29) - 1) < 0.001);
  assert.ok(Math.abs(maxAt(14.375) - 0.5) < 0.001);
});

// 确定性测量桩: 每字符 = fontSize/2 vp (与 period-header-parity.test.mjs 同口径)
const measure = (text, fontSize) => text.length * fontSize / 2;
const slot = (G, node, start, end) => {
  const s = new G.HeaderSlotInput();
  s.nodeStart = node; s.nodeEnd = node; s.displayStart = start; s.displayEnd = end;
  return s;
};

test('periodHeaderColumnSizeVp 整合: legacy 布局宽度/字号滑杆都能改变结果', () => {
  const G = loadGeometry();
  const slots = [slot(G, 1, '08:00', '08:45'), slot(G, 2, '08:55', '09:40')];
  const base = G.periodHeaderColumnSizeVp(slots, 'arabic', 1, measure, null, 0, false, false, false, 60, 360, 1, 1);
  const widerSlider = G.periodHeaderColumnSizeVp(slots, 'arabic', 1, measure, null, 0, false, false, false, 60, 360, 1, 1.3);
  const biggerFont = G.periodHeaderColumnSizeVp(slots, 'arabic', 1, measure, null, 0, false, false, false, 60, 360, 1.3, 1);
  assert.ok(widerSlider.widthDp > base.widthDp, 'widthScale 变大 → 列更宽');
  assert.ok(biggerFont.textScale > base.textScale, 'fontScale 变大 → 字更大');
});

test('periodHeaderColumnSizeVp 整合: 三行布局同样响应宽度/字号滑杆', () => {
  const G = loadGeometry();
  const slots = [slot(G, 1, '08:00', '08:45'), slot(G, 2, '08:55', '09:40')];
  const font = G.headerFontForColumn(240, 50, []);
  const base = G.periodHeaderColumnSizeVp(slots, 'arabic', 1, measure, font, 0, false, false, false, 50, 360, 1, 1);
  const widerSlider = G.periodHeaderColumnSizeVp(slots, 'arabic', 1, measure, font, 0, false, false, false, 50, 360, 1, 1.3);
  assert.ok(widerSlider.widthDp > base.widthDp, 'widthScale 变大 → 三行列也更宽');
});

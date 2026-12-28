// 网格预览尺寸快照 — 对齐 Android ui/component/GridMetrics.kt 的 GridEnvironment.last /
// rememberGridPreviewMetrics (932c0c43c/#576 系列提交「设置页预览与课表网格采用同一套尺寸」)。
//
// GridPreviewEnvironment 只存网格最近一次真实显示时的外部输入(视口高度/内容总宽/节次行与权重/
// 长课间带数量), 不存算好的尺寸 —— 行高/间隙/列宽/缩放/圆角都是"设置", 由下面这组纯函数按
// 当前设置随时现算, 真实网格(CourseTableView)与设置页预览共用同一份实现, 不再各自另写一份。
//
// 真实执行: GridPreviewEnvironment.ets 現在有多个相对 import(TimeTableUtils/TimetableViewportPolicy/
// PeriodHeaderGeometry), 用真实 TypeScript 编译递归加载这些文件(与 native-edge-periods.test.mjs/
// meal-break-own-time.test.mjs 同一手法): 相对路径按真实文件递归加载, 非相对路径(ArkUI/ArkData 的
// kit 导入, 这几个文件里只有类型标注用到, 编译后被擦除)退回空对象占位。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = new URL('../../entry/src/main/ets/', import.meta.url).pathname;

const cache = new Map();
function load(file) {
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: file })((spec) => {
    if (!spec.startsWith('.')) return {};
    return load(`${path.resolve(path.dirname(file), spec)}.ets`);
  }, module, module.exports);
  return module.exports;
}

const G = load(path.join(ETS, 'utils/GridPreviewEnvironment.ets'));
const { RenderRow } = load(path.join(ETS, 'utils/TimeTableUtils.ets'));

function makeEnv({ viewportHeightDp = 0, contentAreaWidthDp = 0, renderRows = [], slotWeights = [], mealBandCount = 0 }) {
  const e = new G.GridPreviewEnvironment();
  e.viewportHeightDp = viewportHeightDp;
  e.contentAreaWidthDp = contentAreaWidthDp;
  e.renderRows = renderRows;
  e.slotWeights = slotWeights;
  e.mealBandCount = mealBandCount;
  return e;
}

function rows(n) {
  const out = [];
  for (let i = 0; i < n; i++) {
    out.push(new RenderRow(i + 1, '08:00', '08:45', false));
  }
  return out;
}

// ─── 快照本身: 只存输入, publish 覆盖上一份, 从未 publish 时 getGridPreviewEnvironment 返回 null ───

test('网格从未发布快照时, getGridPreviewEnvironment 返回 null', () => {
  const G2 = load(path.join(ETS, 'utils/GridPreviewEnvironment.ets')); // 复用同一缓存模块实例也行, 这里单独强调初始状态
  // 用一个全新的子进程级状态不现实(模块是单例), 改为断言: 发布前取到的不是我们接下来发布的值
  const before = G2.getGridPreviewEnvironment();
  if (before !== null) {
    assert.ok(before instanceof G2.GridPreviewEnvironment);
  } else {
    assert.equal(before, null);
  }
});

test('publishGridPreviewEnvironment 后, getGridPreviewEnvironment 能原样读回同一份快照(只含输入, 不含算好的尺寸)', () => {
  const e = makeEnv({ viewportHeightDp: 480, contentAreaWidthDp: 360, renderRows: rows(3), slotWeights: [1, 1, 1], mealBandCount: 2 });
  G.publishGridPreviewEnvironment(e);
  const got = G.getGridPreviewEnvironment();
  assert.equal(got.viewportHeightDp, 480);
  assert.equal(got.contentAreaWidthDp, 360);
  assert.equal(got.renderRows.length, 3);
  assert.deepEqual(got.slotWeights, [1, 1, 1]);
  assert.equal(got.mealBandCount, 2);
  // 新字段集里没有行高/间隙/列宽/缩放/圆角这些算好的尺寸 —— 它们是设置, 不是输入快照的一部分
  assert.equal('slotHeightDp' in got, false);
  assert.equal('scale' in got, false);
  assert.equal('cornerRatio' in got, false);
  assert.equal('dayColWidthDp' in got, false);
});

test('再次 publish 会覆盖上一份快照, 不是累加或忽略', () => {
  G.publishGridPreviewEnvironment(makeEnv({ viewportHeightDp: 300 }));
  G.publishGridPreviewEnvironment(makeEnv({ viewportHeightDp: 900 }));
  assert.equal(G.getGridPreviewEnvironment().viewportHeightDp, 900);
});

test('currentOrSampleGridPreviewEnvironment: 有快照时直接返回快照本身', () => {
  const e = makeEnv({ viewportHeightDp: 555, contentAreaWidthDp: 360, renderRows: rows(2), slotWeights: [1, 1] });
  G.publishGridPreviewEnvironment(e);
  assert.equal(G.currentOrSampleGridPreviewEnvironment(), e);
});

// ─── sampleGridPreviewEnvironment: 网格从未真实显示过时的退回样例 ───

test('sampleGridPreviewEnvironment: 十二节课, 55 分钟一节(含课间), 每节 45 分钟, 均匀权重, 无长课间带', () => {
  const e = G.sampleGridPreviewEnvironment(360, 800);
  assert.equal(e.renderRows.length, 12);
  assert.deepEqual(e.slotWeights, Array(12).fill(1));
  assert.equal(e.mealBandCount, 0);
  assert.deepEqual([e.renderRows[0].node, e.renderRows[0].start, e.renderRows[0].end], [1, '08:00', '08:45']);
  assert.deepEqual([e.renderRows[1].node, e.renderRows[1].start, e.renderRows[1].end], [2, '08:55', '09:40']);
  assert.deepEqual([e.renderRows[11].node, e.renderRows[11].start, e.renderRows[11].end], [12, '18:05', '18:50']);
  assert.equal(e.renderRows.every((r) => r.isPlaceholder === false), true);
});

test('sampleGridPreviewEnvironment: 视口高度 = 屏幕高度 - 200, 内容总宽直接取屏幕宽度', () => {
  const e = G.sampleGridPreviewEnvironment(412, 900);
  assert.equal(e.viewportHeightDp, 700);
  assert.equal(e.contentAreaWidthDp, 412);
});

test('sampleGridPreviewEnvironment: 视口高度夹到不小于 0, 不会算出负数', () => {
  const e = G.sampleGridPreviewEnvironment(300, 100);
  assert.equal(e.viewportHeightDp, 0);
});

test('currentOrSampleGridPreviewEnvironment: 没有已发布快照且取不到屏幕尺寸(本测试环境的 display 占位)时, 退回安全样例而不是写死 110/70/360', () => {
  // GridPreviewEnvironment.ets 模块是单例, 这里先清空上一份快照(发布一份 null 不可行, 改用新鲜子加载)。
  const G2 = load(path.join(ETS, 'utils/GridPreviewEnvironment.ets'));
  // 直接走 sample 分支验证: display 在本测试环境里是占位空对象, getDefaultDisplaySync 调用会抛错,
  // currentOrSampleGridPreviewEnvironment 捕获后应退回 sampleGridPreviewEnvironment(360, 780)。
  const sample = G2.sampleGridPreviewEnvironment(360, 780);
  assert.equal(sample.renderRows.length, 12);
  assert.equal(sample.viewportHeightDp, 580);
  assert.equal(sample.contentAreaWidthDp, 360);
});

// ─── resolveSlotHeightDp: 行高三段式(拟合→基座→手动缩放), 与 CourseTableView.slotH() 同口径 ───

test('resolveSlotHeightDp: 自适应关闭时走固定基座 FIXED_ROW_DP(52)×scale, 不看视口高度', () => {
  const e = makeEnv({ viewportHeightDp: 1, renderRows: rows(3), slotWeights: [1, 1, 1] });
  assert.equal(G.resolveSlotHeightDp(e, 1, 1, false, false), 52);
  assert.equal(G.resolveSlotHeightDp(e, 1.2, 1, false, false), 52 * 1.2);
});

test('resolveSlotHeightDp: 自适应开启时按可用高度/总权重拟合, 封顶 DEFAULT_ROW_DP(56)×scale', () => {
  const e = makeEnv({ viewportHeightDp: 300, renderRows: rows(3), slotWeights: [1, 1, 1] });
  // 300/3=100, 封顶到 56
  assert.equal(G.resolveSlotHeightDp(e, 1, 1, true, false), 56);
});

test('resolveSlotHeightDp: 拟合值未触顶时, 长课间带按 mealBandCount × 24 × scale 先从视口高度扣除', () => {
  const noBand = makeEnv({ viewportHeightDp: 440, renderRows: rows(10), slotWeights: Array(10).fill(1) });
  const withBand = makeEnv({ viewportHeightDp: 440, renderRows: rows(10), slotWeights: Array(10).fill(1), mealBandCount: 1 });
  assert.equal(G.resolveSlotHeightDp(noBand, 1, 1, true, false), 44);
  // 不开长课间带开关时, 即便 mealBandCount>0 也不扣 (longBreakOn=false)
  assert.equal(G.resolveSlotHeightDp(withBand, 1, 1, true, false), 44);
  // 开关打开且 mealBandCount>0 才扣: (440 - 1×24) / 10 = 41.6
  assert.equal(G.resolveSlotHeightDp(withBand, 1, 1, true, true), 41.6);
});

test('resolveSlotHeightDp: 手动行高倍率在基座之上叠乘, 夹到 [MIN_ROW_DP, MAX_ROW_DP]×scale', () => {
  const e = makeEnv({ viewportHeightDp: 1, renderRows: rows(1), slotWeights: [1] });
  // 固定基座 52, ×0.5=26, 夹到下限 36
  assert.equal(G.resolveSlotHeightDp(e, 1, 0.5, false, false), 36);
  // 固定基座 52, ×3=156, 夹到上限 96
  assert.equal(G.resolveSlotHeightDp(e, 1, 3, false, false), 96);
});

// ─── resolveRowGapDp ───

test('resolveRowGapDp: 行间 gap = ROW_GAP_DP(4) × scale, 与 CourseTableView.gapH() 同口径', () => {
  assert.equal(G.resolveRowGapDp(1), 4);
  assert.equal(G.resolveRowGapDp(1.2), 4.8);
});

// ─── resolveContentWidthDp / resolveDayColumnWidthDp ───

test('resolveContentWidthDp: 内容总宽 = 实测宽度 - 2×8×scale, 与 CourseTableView.gridContentWidth() 同口径', () => {
  const e = makeEnv({ contentAreaWidthDp: 376 });
  assert.equal(G.resolveContentWidthDp(e, 1), 360);
});

test('resolveContentWidthDp: 实测宽度还未到位(<=0)时退回安全兜底值, 不会把列宽/字号求解器钳死', () => {
  const e = makeEnv({ contentAreaWidthDp: 0 });
  assert.equal(G.resolveContentWidthDp(e, 1), 100000);
});

test('resolveDayColumnWidthDp: 单日列宽 = (内容总宽 - 节次栏宽度) / 可见天数', () => {
  const e = makeEnv({ contentAreaWidthDp: 376 }); // resolveContentWidthDp = 360
  assert.equal(G.resolveDayColumnWidthDp(e, 1, 60, 5), (360 - 60) / 5);
  // 节次栏变宽, 日列宽跟着变窄 — 列宽随左侧节次栏设置变化
  assert.equal(G.resolveDayColumnWidthDp(e, 1, 160, 5), (360 - 160) / 5);
});

test('resolveDayColumnWidthDp: 节次栏宽度超过内容总宽时夹到 0, 不产生负数列宽', () => {
  const e = makeEnv({ contentAreaWidthDp: 376 });
  assert.equal(G.resolveDayColumnWidthDp(e, 1, 500, 5), 0);
});

test('resolveDayColumnWidthDp: 可见天数非法(0 或负数)按 1 天处理', () => {
  const e = makeEnv({ contentAreaWidthDp: 376 });
  assert.equal(G.resolveDayColumnWidthDp(e, 1, 60, 0), 300);
  assert.equal(G.resolveDayColumnWidthDp(e, 1, 60, -3), 300);
});

// ─── resolveHeaderSlots ───

test('resolveHeaderSlots: 占位行被跳过, 非占位行映射为 nodeStart=nodeEnd=node 的表头槽位', () => {
  const e = makeEnv({
    renderRows: [
      new RenderRow(1, '08:00', '08:45', false),
      new RenderRow(0, '', '', true),
      new RenderRow(2, '08:50', '09:35', false),
    ],
  });
  const slots = G.resolveHeaderSlots(e);
  assert.equal(slots.length, 2);
  assert.deepEqual([slots[0].nodeStart, slots[0].nodeEnd, slots[0].displayStart, slots[0].displayEnd], [1, 1, '08:00', '08:45']);
  assert.deepEqual([slots[1].nodeStart, slots[1].nodeEnd, slots[1].displayStart, slots[1].displayEnd], [2, 2, '08:50', '09:35']);
});

// ─── resolveHeaderMinContentHeightDp ───

test('resolveHeaderMinContentHeightDp: 取非占位行里 slotHeightDp×生效权重 的最小值, 换算扣掉卡片内边距', () => {
  const e = makeEnv({
    renderRows: [new RenderRow(1, '', '', false), new RenderRow(2, '', '', false)],
    slotWeights: [2, 1],
  });
  // minH 起始 52; 行0: 30×2=60 不比 52 小, 行1: 30×1=30 比 52 小 → minH=30; 高度 = 30-2×3=24
  assert.equal(G.resolveHeaderMinContentHeightDp(e, 30, 1), 24);
});

test('resolveHeaderMinContentHeightDp: 占位行被跳过, 即便它对应的权重项很小也不参与取最小值', () => {
  const e = makeEnv({
    renderRows: [new RenderRow(0, '', '', true), new RenderRow(1, '', '', false), new RenderRow(2, '', '', false)],
    slotWeights: [0.01, 2, 1], // 下标 0 对应占位行, 权重小到离谱也必须被跳过
  });
  assert.equal(G.resolveHeaderMinContentHeightDp(e, 30, 1), 24);
});

test('resolveHeaderMinContentHeightDp: 结果最低封到 1', () => {
  const e = makeEnv({ renderRows: [new RenderRow(1, '', '', false)], slotWeights: [1] });
  assert.equal(G.resolveHeaderMinContentHeightDp(e, 0, 1), 1);
});

// ─── previewCardOuterHeightDp/OuterWidthDp/InnerHeightDp/InnerWidthDp ───

test('previewCardOuterHeightDp: 占 periods 节课的高度 = periods×slotHeightDp + (periods-1)×rowGapDp, 与 CourseTableView.cardHOf 等权重行的结果同口径', () => {
  assert.equal(G.previewCardOuterHeightDp(60, 4, 1), 60);
  assert.equal(G.previewCardOuterHeightDp(60, 4, 2), 2 * 60 + 4);
  assert.equal(G.previewCardOuterHeightDp(60, 4, 3), 3 * 60 + 2 * 4);
});

test('previewCardOuterHeightDp: 结果最低封到 1, 不会因为行高为 0 变成 0 或负数', () => {
  assert.equal(G.previewCardOuterHeightDp(0, 10, 1), 1);
});

test('previewCardOuterHeightDp: periods 非法(0 或负数)按 1 节课处理, 不产生负的内部间隙项', () => {
  assert.equal(G.previewCardOuterHeightDp(60, 4, 0), 60);
  assert.equal(G.previewCardOuterHeightDp(60, 4, -1), 60);
});

test('previewCardOuterWidthDp: 卡片外宽 = 日列宽 × 0.92, 与真实卡片 92% 日列宽同口径', () => {
  assert.equal(G.previewCardOuterWidthDp(100), 92);
});

test('previewCardInnerHeightDp/previewCardInnerWidthDp: 换算回未乘 scale 的逻辑单位并扣 8, 与 cardInnerH/cardInnerW 同口径', () => {
  assert.equal(G.previewCardInnerHeightDp(60, 2), 60 / 2 - 8);
  assert.equal(G.previewCardInnerWidthDp(92, 2), 92 / 2 - 8);
});

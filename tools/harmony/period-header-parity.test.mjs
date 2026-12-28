// 节次表头几何/渲染契约 (2026-12-12)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   ui/component/PeriodHeaderLayoutModel.kt — 悬挂模型/自适应字号/dash 轴/垂直解;
//   ui/component/PeriodHeaderCellContent.kt — threeLineWidthDp/legacyTimeWidthDp/双布局渲染;
//   ui/component/CourseTableView.kt:329-628,1643-1697 — timeW 实测列宽/整列共享/SingleTimeHeadCell;
//   ui/screen/mine/PeriodHeaderSettingsScreen.kt:157-290 — 预览与网格同一宽度/字号函数。
// 红绿: PARITY_SRC_DIR 指向 git show HEAD 导出树时几何文件缺失/硬钉 68/无 three_line 全红。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.PARITY_SRC_DIR ?? harmonyRoot.pathname.replace(/\/$/, '');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const exists = (p) => fs.existsSync(path.join(ROOT, p));

// 纯函数抽取执行: 去掉 import/export, 注入 PeriodHeaderFormatter 桩 (range/fullLabel 语义同真源)
function loadGeometry() {
  const p = 'entry/src/main/ets/utils/PeriodHeaderGeometry.ets';
  assert.ok(exists(p), 'PeriodHeaderGeometry.ets 缺失 (Android PeriodHeaderLayoutModel.kt 等价物)');
  let src = read(p);
  src = src.replace(/^import[\s\S]*?;\s*$/m, '');
  src = src.replace(/export type HeaderMeasureFn[^;]+;/, '');
  src = src.replace(/export /g, '');
  // 去类型标注 (纯数据算法, 参数/返回值/变量标注可安全剥离)
  // 函数类型参数 (PeriodHeaderColumnSizing 的 reservedWidthAt/drawnWidthAt) 整体剥除, 需先于下方通用剥离
  src = src.replace(/: \(textScale: number\) => number/g, '');
  src = src.replace(/: \(\(textScale: number\) => number\) \| null/g, '');
  src = src.replace(/: (number|string|boolean|HeaderMeasureFn|PeriodHeaderMetrics|PeriodHeaderPlacement|LegacyDashRowInk|LegacyDashColumnVertical|LegacyDashColumn|LegacyDashPlacement|PeriodHeaderAdaptiveFont|HeaderRowConstraint|HeaderSlotInput)(\[\])?(\s*\|\s*null)?/g, '');
  const stub = `const PeriodHeaderFormatter = {
    fullLabel: (n, s) => '第' + n + '节',
    range: (a, b, s) => a === b ? String(a) : a + '-' + b,
  };\n`;
  // class 字段声明剥成构造器赋值兼容形: 无初始值字段行删除, 有初始值字段改 this 赋值不可行 →
  // 直接把无分号字段声明补分号 (JS class fields 语法 Node 支持), private 修饰符剥离
  src = src.replace(/\bprivate /g, '');
  src = src.replace(/^(\s+)(startWidth|endWidth|labelWidth|showX|timeSize|labelSize)\s*$/gm, '$1$2;');
  src = src.replace(/: (PeriodHeaderSizeResult)(\[\])?(\s*\|\s*null)?/g, '');
  const fn = new Function(stub + src + `
    return { PeriodHeaderMetrics, solvePlacement, solveColumnPlacement,
      computeHeaderFont, headerFontForColumn, headerFontForPreview,
      legacyDashColumnPx, legacyCenteredColumnPx, legacyColumnVerticalFit,
      threeLineWidthVp, legacyLineWidthVp, legacyTimeWidthVp, HeaderSlotInput, LegacyDashRowInk,
      PERIOD_HEADER_CARD_PAD_DP };`);
  return fn();
}

const slot = (G, node, start, end) => {
  const s = new G.HeaderSlotInput();
  s.nodeStart = node; s.nodeEnd = node; s.displayStart = start; s.displayEnd = end;
  return s;
};
// 确定性测量桩: 每字符 = fontSize/2 vp
const measure = (text, fontSize) => text.length * fontSize / 2;

test('悬挂模型端点异锚: u=-1 标签右缘贴时间左缘, u=+1 标签左缘贴时间右缘, u=0 中点重合', () => {
  const G = loadGeometry();
  const m = new G.PeriodHeaderMetrics(30, 30, 20, false);
  const pm = G.solvePlacement(m, -1);
  assert.equal(pm.labelLeft + 20, pm.timeBaseLeft, 'u=-1: labelRight == timeLeft');
  const pp = G.solvePlacement(m, 1);
  assert.equal(pp.labelLeft, pp.timeBaseLeft + 30, 'u=+1: labelLeft == timeRight');
  const p0 = G.solvePlacement(m, 0);
  assert.equal(p0.labelLeft + 10, p0.timeBaseLeft + 15, 'u=0: 中点重合');
  assert.equal(m.inkWidth(0), 30, 'u=0 标签(20)悬于时间块(30)中央 → 包络=30');
  assert.equal(m.inkWidth(1), 50, 'u=+1 包络 = timeMax + labelWidth');
});

test('整列排布: 基准行=最宽行, 全列 contentWidth 一致, 时间中点对齐', () => {
  const G = loadGeometry();
  const rows = [new G.PeriodHeaderMetrics(30, 30, 10, false), new G.PeriodHeaderMetrics(30, 30, 40, false)];
  const ps = G.solveColumnPlacement(rows, 0.3);
  assert.equal(ps[0].contentWidth, ps[1].contentWidth, '全列一张宽');
  const mid0 = ps[0].timeBaseLeft + 15;
  const mid1 = ps[1].timeBaseLeft + 15;
  assert.ok(Math.abs(mid0 - mid1) < 1e-9, '时间中点对时间中点');
});

test('自适应字号: 高度上限 (h+2.5)/3.75, 钳 [11,16]; time=label-1 钳 [10,14]; 墨迹闸投影', () => {
  const G = loadGeometry();
  const f = G.computeHeaderFont(240, 52, 0, 0, 0);
  assert.ok(Math.abs(f.labelSize - (52 + 2.5) / 3.75) < 1e-9, 'heightCap 唯一驱动');
  assert.ok(Math.abs(f.timeSize - (f.labelSize - 1)) < 1e-9, 'time = label - 1');
  const big = G.computeHeaderFont(240, 500, 0, 0, 0);
  assert.equal(big.labelSize, 16); assert.equal(big.timeSize, 14);
  const tiny = G.computeHeaderFont(240, 10, 0, 0, 0);
  assert.ok(tiny.labelSize < 11 && tiny.labelSize >= 0.1, '矮卡不硬钳 MIN, 按比例缩');
  // 墨迹闸: 基准 12sp 测 ink=300, label 14.53 → 投影 363 > 卡宽 240 → 回缩 240/363
  const guard = G.computeHeaderFont(240, 52, 300, 0, 0);
  const noGuard = G.computeHeaderFont(240, 52, 0, 0, 0);
  const expect = 240 / (300 * noGuard.labelSize / 12);
  assert.ok(Math.abs(guard.labelSize - noGuard.labelSize * expect) < 1e-9);
});

test('legacy dash 轴: 轴=dash 字形中心, 串左缘=轴−start−dash/2, 列宽=左右最大延伸+2pad', () => {
  const G = loadGeometry();
  const r = new G.LegacyDashRowInk();
  r.labelPx = 24; r.timeLeftPx = 27.5; r.dashPx = 5.5; r.timeRightPx = 27.5;
  const col = G.legacyDashColumnPx([r], 0);
  assert.equal(col.dashCenterX, Math.max(12, 27.5 + 2.75));
  assert.equal(col.columnWidthPx, 30.25 + 30.25);
  assert.equal(col.placements[0].timeLeft, col.dashCenterX - 27.5 - 2.75);
  const cen = G.legacyCenteredColumnPx([r], 0);
  assert.equal(cen.placements[0].timeLeft, cen.dashCenterX - (27.5 + 5.5 + 27.5) / 2, 'center=整串居中');
});

test('垂直解: gap 优先被吞, 吞完才缩字 (minScale 0.6)', () => {
  const G = loadGeometry();
  const r = new G.LegacyDashRowInk();
  r.labelHeightPx = 14; r.timeHeightPx = 13; r.labelPx = 10; r.timeLeftPx = 10; r.timeRightPx = 10;
  const fit = G.legacyColumnVerticalFit([r], 46, 0.6, 2);
  assert.equal(fit.fontScale, 1);
  assert.equal(fit.labelTopPx, (46 - 29) / 2);
  const tight = G.legacyColumnVerticalFit([r], 28, 0.6, 2);
  assert.equal(tight.fontScale, 1, '负余量 1 < gap 2 → 吞 gap 不缩字');
  assert.equal(tight.timeTopPx - tight.labelTopPx, 14 + 1);
  const tiny = G.legacyColumnVerticalFit([r], 20, 0.6, 2);
  assert.ok(Math.abs(tiny.fontScale - 20 / 27) < 1e-9, 'gap 吃完按 union 缩');
});

test('列宽函数: three 投影 16/12 + 2pad; legacy hideTime 下限 36; 与 Kotlin 公式逐值一致', () => {
  const G = loadGeometry();
  const slots = [slot(G, 12, '08:00', '08:45')];
  // three: start=end=27.5(5字×11/2), label('12')=12(2字×12/2); u=0 ink = max(27.5, ...) 按模型
  const m = new G.PeriodHeaderMetrics(27.5, 27.5, 12, false);
  const expect3 = m.inkWidth(0) * (16 / 12) + 6;
  assert.ok(Math.abs(G.threeLineWidthVp(slots, 'arabic', 1, measure, 0, false) - expect3) < 1e-9);
  // legacy dash: left=max(6,27.5+2.75)=30.25 right=30.25 → 60.5+6
  assert.ok(Math.abs(G.legacyTimeWidthVp(slots, 'arabic', 1, measure, false, false, false) - 66.5) < 1e-9);
  // hideTime: label 12 + 6 = 18 → 下限 36
  assert.equal(G.legacyTimeWidthVp(slots, 'arabic', 1, measure, false, true, false), 36);
});

test('网格消费: 八键订阅 + 实测列宽/字号 (禁 68 硬钉) + 双布局 Cell + 整列共享', () => {
  const view = read('entry/src/main/ets/components/CourseTableView.ets');
  for (const key of ['STORAGE_KEY_PERIOD_HEADER_LAYOUT', 'STORAGE_KEY_PERIOD_HEADER_HANGING',
    'STORAGE_KEY_PERIOD_HEADER_SHOW_X', 'STORAGE_KEY_PERIOD_HEADER_HIDE_TIME',
    'STORAGE_KEY_PERIOD_HEADER_TIME_ALIGNMENT', 'STORAGE_KEY_PERIOD_HEADER_FONT_SCALE',
    'STORAGE_KEY_PERIOD_HEADER_WIDTH_SCALE']) {
    assert.ok(view.includes(key), `网格必须订阅 ${key} (Android SingleTimeHeadCell 直读 AppPrefs)`);
  }
  assert.ok(!/const TIME_W: number = 68/.test(view), '68dp 硬钉是 Android 明令禁止的 (禁硬钉 68dp)');
  // 2026-12-28 走查修复: gridContentWidth() 原先为了避免循环依赖, 自己按
  // threeLineWidthVp/legacyTimeWidthVp 重新估算一遍节次栏宽度再反推总宽(dayColW 不可用时
  // 用这个估算兜底), 这条断言原来检查的就是"那份估算有没有复用共享函数"。现在 gridContentWidth()
  // 直接读网格外层容器 onAreaChange 测得的真实总宽(与节次栏/日列怎么分宽无关), 不再需要任何
  // 节次栏宽度估算, threeLineWidthVp/legacyTimeWidthVp 在这个文件里不再出现是预期行为,
  // 不是遗漏——断言改成核对新的测宽/取总宽路径。
  assert.match(view, /gridRowAreaW/, '网格外层容器必须把 onAreaChange 测得的真实宽度记下来');
  assert.match(view, /resolveGridContentWidthVp\(this\.gridRowAreaW/,
    '网格内容总宽必须直接用容器实测宽度, 不能从 dayColW 反推(会形成循环依赖, 见 commit 历史)');
  assert.ok(!/const dayWidth: number = this\.dayColW/.test(view),
    'gridContentWidth() 不得再从 dayColW 反推总宽');
  // 932c0c43c/#576: 列宽/字号改由 periodHeaderColumnSizeVp 统一取舍 (46dp 下限并入 solve 的
  // minWidthDp, 不再是单独的 Math.max(raw, 46*scale) 硬钉), 字号与宽度两个滑杆必须真正传入。
  assert.match(view, /periodHeaderColumnSizeVp\(/, '列宽/字号必须走统一取舍函数 PeriodHeaderColumnSizing');
  assert.match(view, /this\.periodHeaderFontScale, this\.periodHeaderWidthScale/,
    '字号/宽度两个滑杆必须真正传进取舍函数, 不能只停在偏好读写层');
  assert.match(view, /ThreeLineHead|ThreeLineInk/, '三行渲染分支缺失');
  assert.match(view, /LegacyHead/, 'legacy dash 轴渲染分支缺失');
  assert.match(view, /headerColumnFont\(\)/, '整列统一字号 (forColumn)');
  assert.match(view, /headerColumnPlacements\(\)/, '整列统一排布 (solveColumnPlacement)');
  assert.match(view, /headerLegacyAxis\(\)/, '列级 dash 轴');
  assert.ok(!/periodLabel\(getContext/.test(view), '表头不得再套 period_format_node「第X节」(Android 直用 range/fullLabel)');
  assert.match(view, /surfaceContainerLow/, 'SingleTimeHeadCell 卡底 = surfaceContainerLow');
});

test('设置页预览: 同一宽度/字号函数 + hanging/showX/hideTime/center 全参传递', () => {
  const page = read('entry/src/main/ets/pages/PeriodHeaderSettingsPage.ets');
  // 2026-12-28 走查修复: previewWidth/previewFont 原先各自按 scale=1 用 threeLineWidthVp/
  // legacyTimeWidthVp 估算自然列宽, 再用 headerFontForPreview(maxW, 52) 只按高度算字号 —
  // 两者都完全不认 periodHeaderFontScale/periodHeaderWidthScale 这两个滑杆, 拖动时 5 个
  // 样式预览卡纹丝不动。现在改为走与网格完全相同的 periodHeaderColumnSizeVp 统一求解函数,
  // 这条断言原来检查的就是"预览有没有复用共享的估算函数", 现在改成核对新的真实求解路径,
  // 并核对两个滑杆真的传进去了(不是只停在偏好读写层)。
  assert.match(page, /periodHeaderColumnSizeVp\(/, '预览列宽/字号必须走与网格相同的统一取舍函数');
  assert.match(page, /this\.periodHeaderFontScale, this\.periodHeaderWidthScale/,
    '预览必须真正传入字号/宽度两个滑杆, 拖动时要跟着变');
  assert.doesNotMatch(page, /threeLineWidthVp|legacyTimeWidthVp|headerFontForPreview/,
    '旧的按 scale=1 估算自然列宽/只按高度定字号的写法必须删除, 不能新旧两套并存');
  assert.match(page, /solvePlacement\(m, this\.hangingUnits\)/, '预览逐卡 solvePlacement');
  assert.ok(!page.includes('hangingOffset'), '旧 ±half 平移近似必须删除 (端点异锚模型)');
});

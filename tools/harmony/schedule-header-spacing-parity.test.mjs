// 课表页头部间距与安卓对齐的契约: 间距按可见边缘计算, 两种界面风格共用同一组数值。
// 安卓真源: ScheduleToolbarLayout.kt (ScheduleHeaderSpacing 与 visualHeight),
// ScheduleScreen.kt (TopBar 与 ScheduleViewSwitcher), CourseTableView.kt (FullWeekView 的 WeekStrip)。
// 鸿蒙侧除源码断言外, 还转译并执行真实的顶栏方案模块与页面里的行高函数, 按真实数值核对可见边缘。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import test from 'node:test';
import vm from 'node:vm';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');

const harmonyRoot = new URL('../../', import.meta.url);
const harmony = (path) => readFileSync(new URL(path, harmonyRoot), 'utf8');
// 工作树不在主检出旁边时, 用 SLEEPY_ANDROID_ROOT 指定安卓仓 (与 check-*.mjs 同名变量)。
// 走查修复: 默认值原先按相对路径从本文件向上找 5 层 `../../../../../sleepy/`, 只适配
// "harmony 仓与 sleepy 仓同级" 这一种布局; 本仓常见的 worktree 布局(harmony 仓多一层
// sleepy-worktrees/<name>/ 目录)下会反推到 /Users/sleepy/ 这种不存在的路径。改用与
// feature-parity.test.mjs/glasmio-branch-closure-parity.test.mjs 同样的硬编码绝对路径
// 兜底, 不再依赖"相对本文件向上几层"这种随目录深度变化的推算。
const androidRoot = new URL(
  `file://${(process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy').replace(/\/?$/, '/')}`,
);
const android = (path) => execFileSync('git', [
  '-C', androidRoot.pathname, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:${path}`,
], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const androidUi = 'app/src/main/java/com/lingion/sleepy/ui';
const androidLayout = android(`${androidUi}/screen/schedule/ScheduleToolbarLayout.kt`);
const androidScreen = android(`${androidUi}/screen/schedule/ScheduleScreen.kt`);
const androidTable = android(`${androidUi}/component/CourseTableView.kt`);

const page = harmony('entry/src/main/ets/pages/SchedulePage.ets');
const planPath = 'entry/src/main/ets/utils/ScheduleToolbarPlan.ets';
const tableView = harmony('entry/src/main/ets/components/CourseTableView.ets');

const GLASS = 'liquid_glass_stub';
const CLASSIC = 'classic_stub';

/** 取出一个成员函数的完整源码 (到同缩进的右花括号为止) */
function member(source, signature) {
  const at = source.indexOf(signature);
  assert.ok(at >= 0, `找不到成员: ${signature}`);
  const end = source.indexOf('\n  }\n', at);
  assert.ok(end > at, `成员没有结尾: ${signature}`);
  return source.slice(at, end + 4);
}

function numberConst(source, name) {
  const hit = source.match(new RegExp(`const ${name}: number = (\\d+(?:\\.\\d+)?);`));
  assert.ok(hit, `找不到常量: ${name}`);
  return Number(hit[1]);
}

function androidSpacing(name) {
  const body = androidLayout.match(/internal object ScheduleHeaderSpacing \{([\s\S]*?)\n\}/)?.[1] ?? '';
  const hit = body.match(new RegExp(`val ${name} = (\\d+)\\.dp`));
  assert.ok(hit, `安卓 ScheduleHeaderSpacing 缺少 ${name}`);
  return Number(hit[1]);
}

const transpile = (source) => ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
}).outputText;

/** 转译并执行一段模块源码, 返回它的导出 */
function runModule(source, filename, globals = {}) {
  const module = { exports: {} };
  const names = Object.keys(globals);
  const noRequire = (name) => assert.fail(`${filename} 不应依赖其它模块: ${name}`);
  vm.runInThisContext(
    `(function(require,module,exports,${names.join(',')}){${transpile(source)}\n})`, { filename },
  )(noRequire, module, module.exports, ...names.map((name) => globals[name]));
  return module.exports;
}

// 真实的顶栏方案 (纯函数模块, 不依赖界面运行时)
const { resolveScheduleToolbarPlan, TOOLBAR_GROUPED_ARROW } = runModule(harmony(planPath), planPath);

/** 把鸿蒙页面里顶栏纵向布局的成员函数原样取出, 装进一个可执行的类; 用到时才取, 缺成员只让相关用例失败 */
const loadHeaderMath = () => runModule(
  `export class HeaderMath {\n${[
    '  private toolbarTouchSize(scale: number): number {',
    '  private toolbarVisualHeight(grouped: boolean, fit: number): number {',
    '  private toolbarHeaderHeight(): number {',
    '  private toolbarSlotY(slotHeight: number, grouped: boolean, fit: number): number {',
    '  private toolbarSideSlotY(): number {',
    '  private toolbarCenterSlotY(): number {',
  ].map((signature) => member(page, signature)).join('\n')}\n}\n`,
  'SchedulePage.ets#HeaderMath',
  {
    SCHEDULE_HEADER_BELOW_STATUS_BAR: numberConst(page, 'SCHEDULE_HEADER_BELOW_STATUS_BAR'),
    SCHEDULE_HEADER_BETWEEN_ROWS: numberConst(page, 'SCHEDULE_HEADER_BETWEEN_ROWS'),
    TOOLBAR_GROUPED_ARROW,
    DOCK_THEME_LIQUID_GLASS: GLASS,
  },
).HeaderMath;

/**
 * 按给定量测算出顶栏各可见控件的上下边缘 (相对顶栏顶边, 即状态栏底边)。
 * 方案由真实的 resolveScheduleToolbarPlan 给出, 位置与整体高由页面里的真实函数给出;
 * 各槽的真实高按界面结构独立列出 (见下面「槽的真实高」用例锁住的结构):
 * 侧槽 = 触摸位 × 侧缩放; 中槽收拢 = 32, 完整 = 翻周钮触摸位与周次胶囊中较高者。
 * 槽内子项沿交叉轴居中, 整槽以左上角为原点按 fit 缩放。
 */
function header({
  glass, width, labelHeight = 19, labelWidth = 28 + 52, groupedLabelWidth = 32,
  hasHistory = false, scaleUncommitted = false,
}) {
  const HeaderMath = loadHeaderMath();
  const h = new HeaderMath();
  h.dockTheme = glass ? GLASS : CLASSIC;
  h.toolbarLabelHeight = labelHeight;
  const touch = glass ? 36 : 48;
  const circle = glass ? 36 : 32;
  const plan = resolveScheduleToolbarPlan({
    width, actionSize: touch, hasHistory, scaleUncommitted, labelWidth, groupedLabelWidth });
  h.toolbarPlan = () => plan;
  const height = h.toolbarHeaderHeight();
  const edges = (slotY, slotHeight, itemHeight) => {
    const top = slotY + (slotHeight - itemHeight) / 2 * plan.fit;
    return { top, bottom: top + itemHeight * plan.fit, below: height - (top + itemHeight * plan.fit) };
  };
  const sideSlot = touch * plan.sideScale;
  const capsule = labelHeight + 8;
  const centerSlot = plan.grouped ? 32 : Math.max(touch, capsule);
  const sideY = h.toolbarSideSlotY();
  const centerY = h.toolbarCenterSlotY();
  return {
    plan, height, sideY, centerY,
    sideTouch: edges(sideY, sideSlot, sideSlot),
    sideCircle: edges(sideY, sideSlot, circle * plan.sideScale),
    // 中槽的可见控件: 收拢形态只有 32 高的周次组; 完整形态有翻周钮的可见圆与周次胶囊
    centerVisible: plan.grouped
      ? [edges(centerY, centerSlot, 32)]
      : [edges(centerY, centerSlot, circle), edges(centerY, centerSlot, capsule)],
  };
}

/** 从宽到窄找出第一个让真实方案满足条件的宽度 */
function headerWhere(options, accept) {
  for (let width = 840; width >= 120; width -= 2) {
    const h = header({ ...options, width });
    if (accept(h.plan)) return h;
  }
  return assert.fail(`没有宽度能让方案满足条件: ${accept}`);
}

const near = (actual, expected, message) =>
  assert.ok(Math.abs(actual - expected) < 1e-9, `${message}: 期望 ${expected}, 实际 ${actual}`);

test('间距数值: 状态栏到顶栏 4, 相邻两行之间 12, 鸿蒙与安卓相等', () => {
  assert.equal(androidSpacing('belowStatusBar'), 4);
  assert.equal(androidSpacing('betweenRows'), 12);
  assert.equal(numberConst(page, 'SCHEDULE_HEADER_BELOW_STATUS_BAR'), androidSpacing('belowStatusBar'));
  assert.equal(numberConst(page, 'SCHEDULE_HEADER_BETWEEN_ROWS'), androidSpacing('betweenRows'));
});

test('安卓顶栏: 上留白 4 下留白 12, 行高按可见控件算, 触摸位在行内居中', () => {
  assert.match(androidScreen,
    /\.padding\(top = ScheduleHeaderSpacing\.belowStatusBar, bottom = ScheduleHeaderSpacing\.betweenRows\)/);
  assert.match(androidScreen,
    /val labelHeight = with\(density\) \{ measurer\.measure\(weekLabel, labelStyle, softWrap = false\)\.size\.height\.toDp\(\) \} \+ 8\.dp/);
  assert.match(androidScreen,
    /val fullVisualHeight = maxOf\(if \(liquidGlassControlsEnabled\(\)\) 36\.dp else 32\.dp, labelHeight\)/);
  assert.match(androidScreen,
    /visualHeight = \{ if \(it == WeekControlDensity\.Grouped\) 32\.dp else fullVisualHeight \}/);
  // 行高 = 可见高 × 整行缩放; 子项按自身高在行内居中, 比行高时上下各溢出一半
  assert.match(androidLayout,
    /val height = constraints\.constrainHeight\(ceil\(\(visualHeight\?\.invoke\(chosen\)\?\.roundToPx\(\) \?: maxOf\(left\.height, right\.height, middle\.height\)\) \* fitScale\)\.toInt\(\)\)/);
  const centered = androidLayout.match(/translationY = \(height - (?:child|middle)\.height \* fitScale\) \/ 2/g) ?? [];
  assert.equal(centered.length, 2);
});

test('鸿蒙顶栏: 位置与高度都走可见行高, 周标签文字高与宽取自同一个量测节点', () => {
  const bar = member(page, '  TopBar() {');
  assert.ok(bar.includes('.position({ x: this.toolbarPlan().startX, y: this.toolbarSideSlotY() })'), '左槽没有按可见行高定位');
  assert.ok(bar.includes('.position({ x: this.toolbarPlan().centerX, y: this.toolbarCenterSlotY() })'), '中槽没有按可见行高定位');
  assert.ok(bar.includes('.position({ x: this.toolbarPlan().endX, y: this.toolbarSideSlotY() })'), '右槽没有按可见行高定位');
  assert.match(bar, /\.width\('100%'\)\s*\.height\(this\.toolbarHeaderHeight\(\)\)/);
  // 方案里按触摸位行高算的高与纵坐标不再用于界面
  assert.doesNotMatch(bar, /this\.toolbarPlan\(\)\.(?:height|startY|centerY|endY)\b/);
  assert.match(bar,
    /this\.toolbarLabelWidth = newArea\.width as number;\s*this\.toolbarLabelHeight = newArea\.height as number;/);
});

test('槽的真实高: 侧槽由触摸位决定, 完整中槽不定高而由翻周钮与周次胶囊撑开, 收拢中槽 32', () => {
  // 三个槽都以左上角为原点缩放, 纵向位置才能按「实高 × fit」居中
  const bar = member(page, '  TopBar() {');
  assert.equal((bar.match(/\.scale\(\{ x: this\.toolbarPlan\(\)\.fit, y: this\.toolbarPlan\(\)\.fit, centerX: 0, centerY: 0 \}\)/g) ?? []).length, 3);
  for (const slot of ['  TopBarStartSlot() {', '  TopBarCenterSlot() {', '  TopBarEndSlot() {']) {
    assert.doesNotMatch(member(page, slot), /\.height\(|alignItems\(/, `${slot} 不应定高或改交叉轴对齐`);
  }
  const touchSeat = /\.width\(this\.toolbarTouchSize\(this\.toolbarPlan\(\)\.sideScale\)\)\s*\.height\(this\.toolbarTouchSize\(this\.toolbarPlan\(\)\.sideScale\)\)/;
  assert.match(member(page, '  ToolbarIconButton(icon: Resource, label: Resource, onTap: () => void) {'), touchSeat);
  assert.match(member(page, '  TopBarSwitchTableButton() {'), touchSeat);
  for (const nav of ['  WeekNavLeft() {', '  WeekNavRight() {']) {
    const body = member(page, nav);
    assert.match(body, /\.width\(this\.toolbarTouchSize\(1\)\)\s*\.height\(this\.toolbarTouchSize\(1\)\)/);
    assert.match(body, /\.width\(this\.toolbarActionWidth\(1\)\)\s*\.height\(this\.toolbarActionWidth\(1\)\)/);
  }
  // 周次胶囊上下各 4 内边距, 对应安卓 labelHeight 里的 + 8; 撤回胶囊与收拢周次组都是 32
  assert.match(member(page, '  WeekLabelBox(grouped: boolean) {'),
    /\.padding\(\{ left: 14, right: 14, top: 4, bottom: 4 \}\)/);
  assert.match(member(page, '  GroupedWeekCapsule() {'), /\n    \.height\(32\)/);
  assert.match(member(page, '  UndoRedoCapsule() {'), /\n    \.height\(32 \* this\.toolbarPlan\(\)\.sideScale\)/);
  assert.equal(TOOLBAR_GROUPED_ARROW, 32);
  // 触摸位与可见圆的尺寸: 液态玻璃 36 与 36, 其余 48 与 32 (安卓 actionSize 与 fullVisualHeight 的按钮项)
  assert.match(androidScreen, /val actionSize = if \(liquidGlassControlsEnabled\(\)\) 36\.dp else 48\.dp/);
  assert.match(member(page, '  private toolbarTouchSize(scale: number): number {'),
    /return \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 36 : 48\) \* scale;/);
  assert.match(member(page, '  private toolbarActionWidth(scale: number): number {'),
    /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\) return 36 \* scale;\s*return 32 \* scale;/);
});

test('普通风格: 48 触摸位里的 32 可见圆上距 4 下距 12, 触摸位上下各溢出 8', () => {
  const h = header({ glass: false, width: 600 });
  assert.deepEqual([h.plan.grouped, h.plan.fit, h.plan.sideScale], [false, 1, 1]);
  near(h.height, 4 + 32 + 12, '顶栏整体高');
  near(h.sideTouch.top, 4 - 8, '触摸位顶边');
  near(h.sideCircle.top, 4, '可见圆顶边');
  near(h.sideCircle.below, 12, '可见圆底边到下一行');
  near(h.centerY, h.sideY, '中槽与侧槽同高同位');
  near(h.centerVisible[0].top, 4, '翻周钮可见圆顶边');
  near(h.centerVisible[0].below, 12, '翻周钮可见圆底边到下一行');
  // 触摸位底边仍在顶栏内, 落在下方 12 留白里
  assert.ok(h.sideTouch.below >= 0);
});

test('液态玻璃风格: 36 按钮全部可见, 上距 4 下距 12, 没有溢出', () => {
  const h = header({ glass: true, width: 600 });
  assert.deepEqual([h.plan.grouped, h.plan.fit, h.plan.sideScale], [false, 1, 1]);
  near(h.height, 4 + 36 + 12, '顶栏整体高');
  near(h.sideY, 4, '按钮顶边');
  near(h.sideTouch.below, 12, '按钮底边到下一行');
  near(h.centerY, 4, '中槽顶边');
});

test('两种风格的可见边缘间距相同', () => {
  const classic = header({ glass: false, width: 600 });
  const glass = header({ glass: true, width: 600 });
  near(classic.sideCircle.top, glass.sideCircle.top, '可见顶边');
  near(classic.sideCircle.below, glass.sideCircle.below, '可见底边到下一行');
});

test('收拢形态: 行高固定 32, 周次组上距 4 下距 12', () => {
  for (const glass of [false, true]) {
    const h = headerWhere({ glass, hasHistory: true, scaleUncommitted: true },
      (p) => p.grouped && p.fit === 1);
    near(h.height, 4 + 32 + 12, `整体高 glass=${glass}`);
    near(h.centerY, 4, `周次组顶边 glass=${glass}`);
    near(h.centerVisible[0].below, 12, `周次组底边到下一行 glass=${glass}`);
    // 侧槽已缩到不高于 32, 在行内居中
    near((h.sideTouch.top + h.sideTouch.bottom) / 2, 4 + 16, `侧槽中线 glass=${glass}`);
    assert.ok(h.sideTouch.top >= 4, `侧槽不溢出 glass=${glass}`);
  }
});

test('整行等比缩小时可见行高同比缩小, 上下留白不缩', () => {
  for (const glass of [false, true]) {
    const h = headerWhere({ glass, hasHistory: true, scaleUncommitted: true }, (p) => p.fit < 0.9);
    assert.equal(h.plan.grouped, true);
    near(h.height, 4 + 32 * h.plan.fit + 12, `整体高 glass=${glass}`);
    near(h.centerVisible[0].top, 4, `周次组顶边 glass=${glass}`);
    near(h.centerVisible[0].below, 12, `周次组底边到下一行 glass=${glass}`);
  }
});

test('大字号: 周次胶囊高过按钮甚至高过触摸位时, 胶囊顶边仍是 4, 下方仍是 12', () => {
  // 胶囊高 = 文字高 + 8。三档: 高过可见按钮但不超过普通触摸位 (36, 仅普通风格), 等于普通触摸位 (48),
  // 高过两种风格的触摸位 (58)
  for (const glass of [false, true]) {
    for (const labelHeight of [28, 40, 50]) {
      const at = `glass=${glass} 文字高=${labelHeight}`;
      const capsule = labelHeight + 8;
      const h = header({ glass, width: 600, labelHeight });
      assert.deepEqual([h.plan.grouped, h.plan.fit], [false, 1], at);
      near(h.height, 4 + capsule + 12, `整体高 ${at}`);
      const label = h.centerVisible[1];
      near(label.top, 4, `胶囊顶边 ${at}`);
      near(label.below, 12, `胶囊底边到下一行 ${at}`);
      // 按钮在同一条中线上
      near((h.sideCircle.top + h.sideCircle.bottom) / 2, 4 + capsule / 2, `侧槽按钮中线 ${at}`);
      near((h.centerVisible[0].top + h.centerVisible[0].bottom) / 2, 4 + capsule / 2, `翻周钮中线 ${at}`);
    }
  }
});

test('任何宽度、状态与字号组合下: 最高的可见控件上距 4 下距 12, 其余可见控件与它同中线', () => {
  let checked = 0;
  const eps = 1e-9;
  for (const glass of [false, true]) {
    for (let width = 200; width <= 840; width += 16) {
      for (const hasHistory of [false, true]) {
        for (const scaleUncommitted of [false, true]) {
          for (const labelHeight of [16, 19, 26, 32, 44, 60]) {
            const h = header({ glass, width, hasHistory, scaleUncommitted, labelHeight });
            const at = JSON.stringify({ glass, width, hasHistory, scaleUncommitted, labelHeight, plan: h.plan });
            const visible = [h.sideCircle, ...h.centerVisible];
            const top = Math.min(...visible.map((v) => v.top));
            const below = Math.min(...visible.map((v) => v.below));
            assert.ok(Math.abs(top - 4) < eps, `可见顶边 ${top} ${at}`);
            assert.ok(Math.abs(below - 12) < eps, `可见底边到下一行 ${below} ${at}`);
            const middle = (h.height - 12 + 4) / 2;
            for (const v of visible) {
              assert.ok(Math.abs((v.top + v.bottom) / 2 - middle) < eps, `中线 ${at}`);
            }
            checked++;
          }
        }
      }
    }
  }
  assert.ok(checked > 1500);
});

test('安卓切换栏: 无顶部内边距, 底部 12, 两种风格同值; 液态玻璃占位高 32', () => {
  const switcher = androidScreen.match(/internal fun ScheduleViewSwitcher\([\s\S]*?\n\}/)?.[0] ?? '';
  assert.ok(switcher.length > 0, '安卓缺少 ScheduleViewSwitcher');
  assert.match(switcher, /\.padding\(start = 16\.dp, end = 16\.dp, bottom = ScheduleHeaderSpacing\.betweenRows\)/);
  assert.doesNotMatch(switcher, /vertical =|top =/);
  assert.match(switcher, /occupiedHeight = if \(liquidGlassControlsEnabled\(\)\) 32\.dp else null/);
  assert.match(androidScreen, /if \(showViewSwitcher\) \{\s*ScheduleViewSwitcher\(viewMode, onViewModeChange\)\s*\}/);
});

test('鸿蒙切换栏: 无顶部内边距, 底部 12, 不随风格变; 液态玻璃占位高 32', () => {
  const content = member(page, '  ScheduleContent() {');
  const switcher = content.match(/if \(this\.showViewSwitcher\) \{[\s\S]*?\n        \}\n/)?.[0] ?? '';
  assert.ok(switcher.length > 0, '找不到切换栏分支');
  const paddings = switcher.match(/\.padding\(\{[\s\S]*?\}\)/g) ?? [];
  assert.deepEqual(paddings, ['.padding({ left: 16, right: 16, bottom: SCHEDULE_HEADER_BETWEEN_ROWS })']);
  assert.match(switcher, /occupiedHeight: this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 32 : 0,/);
});

test('隐藏切换栏时顶栏仍在, 它自带的下留白 12 直接落到课表内容上', () => {
  const content = member(page, '  ScheduleContent() {');
  const bar = content.indexOf('this.TopBar();');
  const branch = content.indexOf('if (this.showViewSwitcher) {');
  const grid = content.indexOf('ScheduleGridGestureLayer({');
  assert.ok(bar >= 0 && bar < branch && branch < grid, '顺序应为 顶栏, 切换栏, 课表内容');
  // 顶栏在切换栏分支之外, 切换栏分支里只有切换栏自己
  const branchBody = content.match(/if \(this\.showViewSwitcher\) \{[\s\S]*?\n        \}\n/)?.[0] ?? '';
  assert.doesNotMatch(branchBody, /TopBar\(\)/);
  // 下留白算在顶栏自己的高里, 与切换栏是否显示无关
  for (const glass of [false, true]) {
    near(header({ glass, width: 600 }).sideCircle.below, 12, `顶栏可见底边到下一行 glass=${glass}`);
  }
});

test('周视图摘要条: 不再自带顶部留白, 只留底部 12', () => {
  const androidWeek = androidTable.slice(androidTable.indexOf('fun FullWeekView('));
  assert.match(androidWeek,
    /WeekStrip\([\s\S]*?modifier = Modifier\.padding\(start = 16\.dp, end = 16\.dp, bottom = 12\.dp\)\s*\)/);
  assert.doesNotMatch(androidWeek, /modifier = Modifier\.padding\(horizontal = 16\.dp, vertical = 6\.dp\)/);

  const weekView = tableView.slice(tableView.indexOf('export struct FullWeekView'));
  const strip = weekView.match(/\/\/ 七天摘要条[\s\S]*?\.onAreaChange/)?.[0] ?? '';
  assert.ok(strip.length > 0, '找不到七天摘要条');
  const paddings = strip.match(/\.padding\(\{[\s\S]*?\}\)/g) ?? [];
  assert.deepEqual(paddings, ['.padding({ left: 16, right: 16, bottom: 12 })']);
});

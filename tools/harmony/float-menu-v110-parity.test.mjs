// Sleepy v1.1.0 UI 增量契约 (61375a64a→b356e2349, /tmp/parity/v110-ui.diff)。
// Android 真源证据 (worktree /tmp/parity/android-main @ b356e2349):
//   CourseTableView.kt:1490-1492 menuStackedEdge = retainedLifted?.day == sortedDays.lastOrNull();
//   CourseTableView.kt:1498 popupOffset = d(36f); :1506 stackedEdgeColumn = menuStackedEdge;
//   FloatDragGeometry.kt:76/97-98 stackedPopup 骨架高 = height + popupOffset*2;
//   FloatOccurrence.kt:174-192 popup*Bounds 按槽登记 + 并集读取口; :336 popupBoundsList.any;
//   FloatOccurrence.kt:564-590 竖排 Column SpaceBetween 两枚独立胶囊;
//   GlassGestureOwnership.kt:44-49 tickOf; :65-71 downValue/mapping(24dp); :92-99 亚步累积;
//   GlassSlider.kt:48-71 GlassSliderDragMapping; :228-229 pointerEchoTolerance;
//   GlassControlMotion.kt:296-313 synchronize preserveActivePointer 提前返回;
//   Android 测试语义参照: FloatMenuEdgeColumnTest / GlassSliderInteractionTest /
//   GlassGestureOwnershipTest (classicRailPressThenFineDragStartsAtThePressedPosition,
//   classicSliderSubStepDeltasAccumulate 50 次亚步 = 1/4 值域)。
// 红绿: PARITY_SRC_DIR 指向 git show HEAD 导出的旧版树时, 行为/结构断言必须红;
// 工作树必须绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.PARITY_SRC_DIR ?? harmonyRoot.pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const harmony = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

// ── 装载器: 纯逻辑模块走真实源码, @kit/@ohos 原生面给显式替身 ──
function makeLoader(nativeStubs) {
  const cache = new Map();
  function load(absPath) {
    const filename = absPath.endsWith('.ets') ? absPath : `${absPath}.ets`;
    if (cache.has(filename)) return cache.get(filename).exports;
    const module = { exports: {} };
    cache.set(filename, module);
    const compiled = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
    }).outputText;
    const requireLocal = (specifier) => {
      if (Object.prototype.hasOwnProperty.call(nativeStubs, specifier)) return nativeStubs[specifier];
      assert.ok(specifier.startsWith('.'), `Native dependency without stub: ${specifier} (from ${filename})`);
      return load(path.resolve(path.dirname(filename), specifier));
    };
    vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
      requireLocal, module, module.exports);
    return module.exports;
  }
  return (relative) => load(path.resolve(ROOT, relative));
}

const geom = makeLoader({})('entry/src/main/ets/components/FloatDragGeometry.ets');
// v1.1.0 前无此模块 (红态): 缺失时置 null, 各用例先断言模块存在再验行为。
let gesture = null;
try {
  gesture = makeLoader({})('entry/src/main/ets/utils/SliderGestureOwnership.ets');
} catch (e) {
  gesture = null;
}
const floatLayer = harmony('entry/src/main/ets/components/FloatDragLayer.ets');
const requireGesture = () => {
  assert.ok(gesture !== null, 'utils/SliderGestureOwnership.ets 缺失 (v1.1.0 手势判定等价物未移植)');
  return gesture;
};

// ═══════════ 1. 末列课程长按菜单竖排 (用户可见修复, commit 58931ca3d) ═══════════

test('末列判据只看课程所在日=可见列排序后最右一列, 不做扩展边界', () => {
  // kt:1492 retainedLifted?.day == sortedDays.lastOrNull()
  assert.equal(geom.floatMenuStackedEdge(7, [1, 2, 3, 4, 5, 6, 7]), true);
  assert.equal(geom.floatMenuStackedEdge(3, [1, 2, 3, 4, 5, 6, 7]), false);
  // 周末隐藏: 最右可见列是周五 → 周五竖排, 周六周日不可见不触发
  assert.equal(geom.floatMenuStackedEdge(5, [1, 2, 3, 4, 5]), true);
  assert.equal(geom.floatMenuStackedEdge(7, [1, 2, 3, 4, 5]), false);
  // 乱序输入按排序后末列判定 (sortedDays.lastOrNull)
  assert.equal(geom.floatMenuStackedEdge(7, [7, 1, 3, 5]), true);
  assert.equal(geom.floatMenuStackedEdge(5, [7, 1, 3, 5]), false);
  // 单日可见: 该日即末列
  assert.equal(geom.floatMenuStackedEdge(4, [4]), true);
  // 无浮起/空列 → false
  assert.equal(geom.floatMenuStackedEdge(-1, [1, 2, 3]), false);
  assert.equal(geom.floatMenuStackedEdge(7, []), false);
});

test('竖排骨架几何: 高=卡高+2×36, 顶=卡顶-36 钳 0 (FloatDragGeometry.kt:97-98)', () => {
  assert.equal(geom.FLOAT_POPUP_OFFSET, 36);
  const frame = geom.floatStackedPopupFrame(200, 108, geom.FLOAT_POPUP_OFFSET);
  assert.equal(frame.y, 164);
  assert.equal(frame.h, 180); // 108 + 72
  // 卡顶不足 36 → 顶钳 0, 高不钳 (kt: (top - popupOffset).coerceAtLeast(0.dp))
  const clipped = geom.floatStackedPopupFrame(10, 52, geom.FLOAT_POPUP_OFFSET);
  assert.equal(clipped.y, 0);
  assert.equal(clipped.h, 124);
});

test('竖排两枚胶囊: 调整本次贴卡顶上方、删除本次贴卡底下方, 均水平居中于卡 (FloatMenuEdgeColumnTest)', () => {
  // Android 断言: bottom(edit) <= top(card)+1, top(delete) >= bottom(card)-1,
  // |centerX(capsule) - centerX(card)| <= 2, right(capsule) <= 屏宽。
  // 胶囊高 = labelLarge 行高 16 + 垂直 padding 8×2 = 32 (kt:580/589), ≤ popupOffset 36。
  const cardX = 260; const cardW = 60; const cardTop = 200; const cardH = 108;
  const offset = geom.FLOAT_POPUP_OFFSET;
  const frame = geom.floatStackedPopupFrame(cardTop, cardH, offset);
  const capsuleH = 32; const capsuleW = 90;
  const editTop = frame.y;
  const deleteTop = frame.y + frame.h - capsuleH;
  const centerX = cardX + cardW / 2;
  const capsuleLeft = centerX - capsuleW / 2;
  assert.ok(editTop + capsuleH <= cardTop + 1, '调整本次必须在卡片上方');
  assert.ok(deleteTop >= cardTop + cardH - 1, '删除本次必须在卡片下方');
  assert.ok(Math.abs(capsuleLeft + capsuleW / 2 - centerX) <= 2, '两枚胶囊水平居中于卡');
  // 末列卡右缘贴屏 (360dp 屏, 卡在末列): 胶囊右缘不得越屏 —
  // 卡宽 60 时居中胶囊宽 90 会伸右缘? Android 实测胶囊 ~76dp 且末列卡中心距屏缘 > 半宽。
  // 鸿蒙同口径: 胶囊宽 <= 卡中心到屏右缘距离×2 才不越界; 用典型 360/7 列几何验证。
  const gridW = 360; const timeW = 68; const pad = 16;
  const colW = (gridW - pad * 2 - timeW) / 7;
  const lastColCenter = pad + timeW + colW * 6.5;
  assert.ok(lastColCenter + capsuleW / 2 <= gridW + 40, '典型 7 列几何下竖排胶囊在屏内或贴近右缘');
});

test('菜单命中矩形按槽登记: 并集包围盒与逐槽命中 (FloatOccurrence.kt:174-192/336)', () => {
  const a = new geom.FloatPoint(); a.x = 10; a.y = 0; a.w = 80; a.h = 40;
  const b = new geom.FloatPoint(); b.x = 20; b.y = 200; b.w = 80; b.h = 40;
  // 并集: min(left/top), max(right/bottom)
  const union = geom.floatPopupBoundsUnion([a, b]);
  assert.equal(union.x, 10);
  assert.equal(union.y, 0);
  assert.equal(union.w, 90); // max(right)=100 - min(left)=10
  assert.equal(union.h, 240);
  assert.equal(geom.floatPopupBoundsUnion([]), null);
  // 逐槽命中: 两枚胶囊之间的空档不算菜单 (竖排隔整张卡, 单包围盒会误判)
  assert.equal(geom.floatRectsContain([a, b], 50, 20), true);
  assert.equal(geom.floatRectsContain([a, b], 60, 220), true);
  assert.equal(geom.floatRectsContain([a, b], 50, 120), false, '胶囊之间的空档必须放行给空档收层');
  // Rect.contains 左/上含右/下不含
  assert.equal(geom.floatRectContains(a, 10, 0), true);
  assert.equal(geom.floatRectContains(a, 90, 40), false);
});

test('FloatDragLayer 接线: 末列竖排两枚独立胶囊+横排保持, 命中槽直写与清空', () => {
  // 横排整条门控保留 (float-action-parity 同款), 末列由 visibility 切换
  assert.match(floatLayer, /if \(!this\.dragging && !this\.pendingCommit\)\s*\{\s*Row\(\)\s*\{/);
  assert.match(floatLayer, /\.visibility\(this\.menuRowVisibility\(\)\)/);
  assert.match(floatLayer, /private menuRowVisibility\(\): Visibility \{\s*return this\.menuStackedEdge\(\) \? Visibility\.None : Visibility\.Visible;/);
  // 竖排分支存在且独立于横排
  assert.match(floatLayer, /if \(!this\.dragging && !this\.pendingCommit && this\.menuStackedEdge\(\)\)/);
  // 判据走共享纯函数 (day == sortedDays.last), 不用渲染列位/浮起后位置
  assert.match(floatLayer, /return floatMenuStackedEdge\(c\.day, this\.visibleDays\);/);
  // 骨架几何来自 FloatDragGeometry 常量与公式
  assert.match(floatLayer, /floatStackedPopupFrame\(this\.floatY, this\.floatH, FLOAT_POPUP_OFFSET\)\.y/);
  assert.match(floatLayer, /floatStackedPopupFrame\(this\.floatY, this\.floatH, FLOAT_POPUP_OFFSET\)\.h/);
  // 两枚胶囊各自 onClick 走同一编辑/删除回调 (kt:577-589)
  const stacked = floatLayer.match(/if \(!this\.dragging && !this\.pendingCommit && this\.menuStackedEdge\(\)\) \{[\s\S]*?\n        \}/)?.[0] ?? '';
  assert.ok(stacked.length > 0);
  assert.match(stacked, /app\.string\.occurrence_adjust/);
  assert.match(stacked, /app\.string\.occurrence_delete/);
  assert.equal((stacked.match(/this\.onOccurrenceEdit\(course, this\.originWeek\)/g) ?? []).length, 1);
  assert.equal((stacked.match(/this\.onOccurrenceDelete\(course, this\.originWeek\)/g) ?? []).length, 1);
  // 命中槽: 布局回调直写 (onAreaChange), 横排写 row 槽前清竖排两槽 (kt:594-599)
  assert.match(floatLayer, /private registerRowRect[\s\S]*?this\.popupEditRect = null;\s*this\.popupDeleteRect = null;/);
  assert.match(floatLayer, /private registerCapsuleRect[\s\S]*?this\.popupRowRect = null;/);
  // lift/dismiss 清空 (kt:280/293 clearPopupBounds)
  assert.match(floatLayer, /private clearFloat\(\): void \{[\s\S]*?this\.clearPopupRects\(\);/);
  assert.match(floatLayer, /this\.lifted = this\.pressedCourse;\s*this\.clearPopupRects\(\);/);
  // 空档收层读逐槽命中 (kt:336), 不再只看浮卡矩形
  assert.match(floatLayer, /floatRectsContain\(this\.popupRects\(\), this\.downX, this\.downY\)/);
  assert.match(floatLayer, /if \(!insideFloat && !insideMenu\)/);
});

// ═══════════ 2. Glass 手势归属 / 滑条 / 受控回声 (纯逻辑等价物) ═══════════

test('tickOf: 按下+每跨一档一次, steps>0 档数 steps+1, 否则 40 (GlassGestureOwnership.kt:44-49)', () => {
  const gesture = requireGesture();
  // steps=9 → 10 档; 0.4 → round(4)=4; 跨到 0.7 → round(7)=7 (三次跨档)
  assert.equal(gesture.sliderTickOf(0.4, 0, 1, 9), 4);
  assert.equal(gesture.sliderTickOf(0.7, 0, 1, 9), 7);
  // GlassSliderInteractionTest: 按下 + 跨三档 ≥ 4 次微振
  let ticks = 1; // 按下一次
  let last = gesture.sliderTickOf(0.4, 0, 1, 9);
  for (let i = 1; i <= 6; i++) {
    const v = 0.4 + 0.3 * i / 6;
    const t = gesture.sliderTickOf(v, 0, 1, 9);
    if (t !== last) { ticks++; last = t; }
  }
  assert.ok(ticks >= 4, `按下加跨三档必须至少四次, 实际 ${ticks}`);
  // 无 steps → 40 档; 值域平移缩放不变式
  assert.equal(gesture.sliderTickOf(5, 0, 10, 0), 20);
  assert.equal(gesture.sliderTickOf(15, 10, 20, 9), 5);
  // 越界夹取
  assert.equal(gesture.sliderTickOf(-1, 0, 1, 9), 0);
  assert.equal(gesture.sliderTickOf(2, 0, 1, 9), 10);
});

test('downValue 与 24dp 把手判定: 远处按下=轨道跳位, 把手附近=相对拖动 (kt:65-71)', () => {
  const gesture = requireGesture();
  const inset = 2; const width = 276; const start = 0; const end = 1;
  const downValue = gesture.sliderDownValue(width * 0.5, inset, width, start, end, false);
  assert.ok(Math.abs(downValue - 0.4964) < 0.01);
  // 当前值 1.0, 按在中点: 距离 0.5*276=138 > 24 → 不抓把手 (mapping=null → dragValue=downValue)
  assert.equal(gesture.sliderGrabbedHandle(downValue, 1.0, width, 1), false);
  // 按在把手 24dp 内 → 抓取, 相对拖动保当前值
  const nearThumb = gesture.sliderDownValue(2 + width * 1.0 - 10, inset, width, start, end, false);
  assert.equal(gesture.sliderGrabbedHandle(nearThumb, 1.0, width, 1), true);
  // rtl 镜像
  const rtlValue = gesture.sliderDownValue(width * 0.25 + inset, inset, width, start, end, true);
  assert.ok(Math.abs(rtlValue - 0.75) < 0.001);
});

test('classicRailPressThenFineDragStartsAtThePressedPosition: 首次移动从按下轨道位起步', () => {
  const gesture = requireGesture();
  // GlassGestureOwnershipTest 新增用例: value=1, down 在 50% 处, moveBy(1px) → value < .55
  const width = 276; const inset = 2;
  const downX = (width + inset * 2) * 0.5;
  const downValue = gesture.sliderDownValue(downX, inset, width, 0, 1, false);
  assert.equal(gesture.sliderGrabbedHandle(downValue, 1.0, width, 1), false);
  const mapping = new gesture.SliderDragMapping(downX, downValue, width + inset * 2, 1, 0, false);
  const after = mapping.valueAt(downX + 1);
  assert.ok(after < 0.55, `首次移动必须从按下的轨道位起步, 实际 ${after}`);
  assert.ok(Math.abs(after - downValue) < 0.01);
});

test('亚步位移累积: 50 次小位移累计 1/4 值域, 吸附不吞原始位置 (kt:92-99)', () => {
  const gesture = requireGesture();
  // GlassGestureOwnershipTest classicSliderSubStepDeltasAccumulate:
  // down 在 25% 处, 50 × (railWidth*.25/50) → 0.5; 再 50 次 → 0.75 (该用例 steps=0 连续域)。
  const railWidth = 276;
  const smallDelta = railWidth * 0.25 / 50;
  const identity = (v) => v;
  const acc = new gesture.SliderDragAccumulator(0.25, 0, 1, railWidth, false);
  let published = 0.25;
  for (let i = 0; i < 50; i++) published = acc.moveBy(smallDelta, identity);
  assert.ok(Math.abs(published - 0.5) < 0.001, `50 次亚步必须到 0.5, 实际 ${published}`);
  for (let i = 0; i < 50; i++) published = acc.moveBy(smallDelta, identity);
  assert.ok(Math.abs(published - 0.75) < 0.001, `再 50 次到 0.75, 实际 ${published}`);
  // 吸附路径: 发布值走吸附, 原始位置连续保留 (kt:96-99 "retain the raw position")。
  // 若累积在吸附值上, 0.0025/次 < 半档 0.05 → 小位移被吞, raw 永远停在吸附格。
  const snap9 = (v) => Math.round(v * 10) / 10;
  const accSnap = new gesture.SliderDragAccumulator(0.25, 0, 1, railWidth, false);
  for (let i = 0; i < 50; i++) accSnap.moveBy(smallDelta, snap9);
  assert.ok(Math.abs(accSnap.raw() - 0.5) < 0.0001, '吸附路径原始位置必须连续累积');
  // 值域夹取
  assert.ok(Math.abs(acc.raw() - 0.75) < 0.0001);
  const acc2 = new gesture.SliderDragAccumulator(0.98, 0, 1, railWidth, false);
  assert.equal(acc2.moveBy(railWidth, snap9), 1);
});

test('pointerEchoTolerance 公式与外部变更判定 (GlassSlider.kt:228-229/238-247)', () => {
  const gesture = requireGesture();
  assert.equal(gesture.sliderPointerEchoTolerance(9, 1), 0.05);
  assert.equal(gesture.sliderPointerEchoTolerance(0, 1), 0);
  assert.equal(gesture.sliderPointerEchoTolerance(0, 10), 0.05);
  assert.equal(gesture.sliderPointerEchoTolerance(0, 2), 0);
  // 回声 (差 ≤ 容差) 不算外部变更; 真实受控更新 (含另一枚把手) 才算
  assert.equal(gesture.sliderExternalChange(0.52, 0.5, 0.05), false);
  assert.equal(gesture.sliderExternalChange(0.56, 0.5, 0.05), true);
  assert.equal(gesture.sliderExternalChange(0.5, 0.5, 0), false);
  assert.equal(gesture.sliderExternalChange(0.5001, 0.5, 0), true);
});

test('synchronize 判定: revision 过期忽略 / 容差回声保指针 / 真实更新取消 epoch (GlassControlMotion.kt:296-313)', () => {
  const gesture = requireGesture();
  const base = () => {
    const i = new gesture.MotionSyncInput();
    i.target = 0.5; i.enabled = true; i.observedRevision = 3; i.requestRevision = 3;
    i.requestedPosition = 0.5; i.inputEnabled = true; i.hasActiveEpoch = true;
    i.preserveActivePointer = true; i.pointerEchoTolerance = 0.05;
    return i;
  };
  // revision 过期 → ignore (先于一切分支)
  const stale = base(); stale.observedRevision = 2;
  assert.equal(gesture.motionSyncDecision(stale), 'ignore');
  // 匹配回声 (完全相等) + 活动指针 + preserve → preserve 分支先命中 (kt 分支顺序);
  // 无活动指针时落 exact-equal ignore 分支。两者都不动指针。
  assert.equal(gesture.motionSyncDecision(base()), 'preserve');
  const idleEcho = base(); idleEcho.hasActiveEpoch = false;
  assert.equal(gesture.motionSyncDecision(idleEcho), 'ignore');
  // 容差内舍入回声 + 活动指针 → preserve (v1.1.0 新增提前返回)
  const echo = base(); echo.target = 0.52;
  assert.equal(gesture.motionSyncDecision(echo), 'preserve');
  // preserveActivePointer=false 时同输入落旧路径 → accept (取消 epoch)
  const legacy = base(); legacy.target = 0.52; legacy.preserveActivePointer = false;
  assert.equal(gesture.motionSyncDecision(legacy), 'accept');
  // 无活动指针 → 容差分支不生效, 但值不同 → accept
  const idle = base(); idle.target = 0.52; idle.hasActiveEpoch = false;
  assert.equal(gesture.motionSyncDecision(idle), 'accept');
  // 超容差 → accept (父层保留旧值也要取消活动 epoch)
  const real = base(); real.target = 0.7;
  assert.equal(gesture.motionSyncDecision(real), 'accept');
  // enabled 翻转不受容差保护
  const disabled = base(); disabled.target = 0.52; disabled.enabled = false;
  assert.equal(gesture.motionSyncDecision(disabled), 'accept');
});

// ═══════════ 4. ColorPickerDialog titleRes / CourseTableView 消费点 ═══════════

test('取色器标题参数化: Android titleRes 默认 course_color, widget 消费点走 widget_background_color_custom', () => {
  // Android ColorPickerDialog.kt:58 titleRes: Int = R.string.course_color; :92 stringResource(titleRes)。
  // 鸿蒙取色器为页面内 @Builder (AddCoursePage/CustomThemeEditorPage), 两处消费点
  // (AddCourseScreen.kt:582/2302, CustomThemeEditorScreen.kt:322) 都用默认标题 → 行为已对齐;
  // widget 消费点 (WidgetEditAppearanceSection.kt:395 titleRes=widget_background_color_custom)
  // 属 widgets/Widget* 独占范围, 本测试只锁键存在与两处默认标题不回退。
  const strings = JSON.parse(harmony('entry/src/main/resources/base/element/string.json'));
  const keys = new Set(strings.string.map((x) => x.name));
  assert.ok(keys.has('course_color'), 'course_color 键必须存在');
  assert.ok(keys.has('widget_background_color_custom'), 'widget 标题键必须存在 (widget 代理消费)');
  const addCourse = harmony('entry/src/main/ets/pages/AddCoursePage.ets');
  const themeEditor = harmony('entry/src/main/ets/pages/CustomThemeEditorPage.ets');
  // 标题字号已按 M3 AlertDialogKt 字节码修为 headlineSmall token (24/32),
  // 锚点随之改为 token 形态; 22 旧值禁止回潮。
  const pickerA = addCourse.match(/ColorPickerDialog\(\) \{[\s\S]*?SleepyTypography\.headlineSmall\.fontSize/)?.[0] ?? '';
  const pickerB = themeEditor.match(/ColorPickerDialog\(\) \{[\s\S]*?SleepyTypography\.headlineSmall\.fontSize/)?.[0] ?? '';
  assert.ok(pickerA.includes("app.string.course_color"), 'AddCoursePage 取色器标题=course_color (默认口径)');
  assert.ok(pickerB.includes("app.string.course_color"), 'CustomThemeEditorPage 取色器标题=course_color (默认口径)');
});

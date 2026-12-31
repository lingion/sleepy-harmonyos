// MaterialTimePickerDialog 契约 — M3 rc01 TimePicker 表盘移植。
// Android 真源: git show github/main DateTimePickers.kt:522-612 / ReminderScreen.kt:1289-1343;
// 字节码真值: /tmp/parity/tpkt.txt / analog-full2.txt / circular.txt / cdn-fresh.txt /
// motionscheme-exp.txt (material3 1.5.0-rc01 javap 快照, 行号见实现头注释)。
// 纯逻辑模块 (TimePickerGeometry / TimePickerAnalogState) 走 ts.transpileModule 真跑,
// 数值断言直接对公式; UI 结构断言读源码。
// 红绿: TIMEPICKER_PARITY_ROOT 指向 git show HEAD 导出的旧版树时必须红 (模块缺失),
// 工作树必须绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.TIMEPICKER_PARITY_ROOT ?? harmonyRoot.pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const readShared = (p) => fs.readFileSync(path.join(harmonyRoot.pathname, p), 'utf8');
const ANDROID = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', ANDROID, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', ANDROID, 'show', `${revision}:${p}`], { encoding: 'utf8' });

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

let geom = null;
let analogMod = null;
try {
  geom = makeLoader({})('entry/src/main/ets/components/TimePickerGeometry.ets');
  analogMod = makeLoader({})('entry/src/main/ets/components/TimePickerAnalogState.ets');
} catch (e) {
  geom = null;
  analogMod = null;
}
const requireGeom = () => {
  assert.ok(geom !== null, 'TimePickerGeometry.ets 缺失 (表盘几何未移植)');
  return geom;
};
const requireAnalog = () => {
  assert.ok(analogMod !== null, 'TimePickerAnalogState.ets 缺失 (状态机未移植)');
  return analogMod;
};

const dialog = (() => {
  try { return read('entry/src/main/ets/components/MaterialTimePickerDialog.ets'); } catch (e) { return ''; }
})();
const pickers = read('entry/src/main/ets/components/DateTimePickers.ets');
const reminder = read('entry/src/main/ets/pages/ReminderPage.ets');
const near = (a, b, eps = 1e-6) => assert.ok(Math.abs(a - b) < eps, `${a} !~ ${b}`);

// ─────────────────────────── 几何/角度真值 (数值真跑) ───────────────────────────

test('TPG1 Tokens: 256/8/48/2/96×80/8/24/36/24/101÷256/69÷256/74/384/330/238/200', () => {
  const g = requireGeom();
  assert.equal(g.TP_CLOCK_DIAL_SIZE, 256);
  assert.equal(g.TP_SELECTOR_CENTER, 8);
  assert.equal(g.TP_SELECTOR_HANDLE, 48);
  assert.equal(g.TP_TRACK_WIDTH, 2);
  assert.equal(g.TP_TIME_SELECTOR_W, 96);
  assert.equal(g.TP_TIME_SELECTOR_H, 80);
  assert.equal(g.TP_TIME_SELECTOR_CORNER, 8);
  assert.equal(g.TP_SEPARATOR_W, 24);
  assert.equal(g.TP_DISPLAY_FACE_SPACER, 36);
  assert.equal(g.TP_FACE_BOTTOM_SPACER, 24);
  near(g.TP_OUTER_RATIO, 101 / 256);
  near(g.TP_INNER_RATIO, 69 / 256);
  assert.equal(g.TP_MAX_DISTANCE, 74);
  assert.equal(g.TP_MAX_HEIGHT, 384);
  assert.equal(g.TP_MID_HEIGHT, 330);
  assert.equal(g.TP_MID_SIZE, 238);
  assert.equal(g.TP_MIN_SIZE, 200);
});

test('TPG2 表盘数列: Hours=[12,1..11] Minutes=[0,5..55] ExtraHours=[12..23]; 外圈 %12 分支', () => {
  const g = requireGeom();
  assert.deepEqual(g.tpHours(), [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
  assert.deepEqual(g.tpMinutes(), [0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55]);
  assert.deepEqual(g.tpExtraHours(), [12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23]);
  // is24hour=true → 原值; selection=Minute → 原值; 12h+Hour → %12
  assert.equal(g.tpOuterLabel(12, true, g.TP_SELECTION_HOUR), 12);
  assert.equal(g.tpOuterLabel(12, false, g.TP_SELECTION_HOUR), 0);
  assert.equal(g.tpOuterLabel(12, false, g.TP_SELECTION_MINUTE), 12);
});

test('TPG3 角度公式: hourAngle/minuteAngle/normalize/toHour/toMinute/offsetAngle (字节码 float 字面量)', () => {
  const g = requireGeom();
  near(g.tpHourAngle(0), -1.5707964);
  near(g.tpHourAngle(3), 0.5235988 * 3 - 1.5707964);
  near(g.tpHourAngle(15), 0.5235988 * 3 - 1.5707964); // 15%12=3
  near(g.tpMinuteAngle(15), 0.10471976 * 15 - 1.5707964);
  near(g.tpNormalize(-0.5), 6.283185307179586 - 0.5);
  near(g.tpNormalize(7), 7 - 6.283185307179586);
  // toHour: 12 点方向 (a=-π/2f) → 0; 3 点 (a=0) → 3
  assert.equal(g.tpToHour(-1.5707964), 0);
  assert.equal(g.tpToHour(0), 3);
  assert.equal(g.tpToMinute(-1.5707964), 0);
  assert.equal(g.tpToMinute(0), 15);
  near(g.tpOffsetAngle(-2), -2 + 1.5707964 + 6.2831855);
  near(g.tpOffsetAngle(0), 1.5707964);
});

test('TPG4 endValueForAnimation 最短路径: 跨 ±π 展开不跳变 (analog-full2.txt:431-465)', () => {
  const g = requireGeom();
  // current=3.0, target=-3.0: d=6.0>π → d-=2π → -0.283; end=3.0-(-0.283)=3.283
  const end = g.tpEndValueForAnimation(3.0, -3.0);
  near(end, 3.0 + (6.2831855 - 6.0), 1e-4);
  // current=-3.0, target=3.0: d=-6.0<=-π → +2π → 0.283; end=-3.283
  const end2 = g.tpEndValueForAnimation(-3.0, 3.0);
  near(end2, -3.0 - (6.2831855 - 6.0), 1e-4);
  // 同角不动
  near(g.tpEndValueForAnimation(1.0, 1.0), 1.0);
});

test('TPG5 吸附: Minute 5 分钟档 / Hour 30° 档, Math.rint 五取偶 (tpkt:3140-3181)', () => {
  const g = requireGeom();
  // onTap 的输入角是 tpAtan(dy,dx) 输出 (atan 域 0..2π: 0=6点, π/2=9点, π=12点, 3π/2=3点)。
  // 分钟 m 的屏幕角 = m*step − π/2, atan 域 = (m+30)*step。
  // 7 分钟方向 (37*step) → rint(37/5)=7 → 35*step (=5 分钟); 8 分钟 (38*step) → 40*step (=10 分钟)
  const th7 = 0.10471976 * 7 - Math.PI / 2;
  const a7 = g.tpAtan(Math.sin(th7), Math.cos(th7));
  near(a7, 0.10471976 * 37, 1e-4);
  near(g.tpSnapAngle(a7, g.TP_SELECTION_MINUTE), 0.10471976 * 35, 1e-4);
  const th8 = 0.10471976 * 8 - Math.PI / 2;
  const a8 = g.tpAtan(Math.sin(th8), Math.cos(th8));
  near(a8, 0.10471976 * 38, 1e-4);
  near(g.tpSnapAngle(a8, g.TP_SELECTION_MINUTE), 0.10471976 * 40, 1e-4);
  // 2.4 小时方向 → 2; 2.6 → 3 (atan 域 0..2π)
  const h24 = 0.5235988 * 2.4;
  near(g.tpSnapAngle(h24, g.TP_SELECTION_HOUR), 0.5235988 * 2, 1e-5);
  const h26 = 0.5235988 * 2.6;
  near(g.tpSnapAngle(h26, g.TP_SELECTION_HOUR), 0.5235988 * 3, 1e-5);
  // 恰半档 (2.5) → rint 取偶 → 2; 3.5 → 4
  near(g.tpSnapAngle(0.5235988 * 2.5, g.TP_SELECTION_HOUR), 0.5235988 * 2, 1e-5);
  near(g.tpSnapAngle(0.5235988 * 3.5, g.TP_SELECTION_HOUR), 0.5235988 * 4, 1e-5);
});

test('TPG6 moveSelector ±12: isPm 远圈减12 / 近圈不变; am 近圈加12 (tpkt:3040-3140)', () => {
  const g = requireGeom();
  const maxDist = g.tpMaxDistOf(256);
  near(maxDist, 74);
  assert.equal(g.tpMoveSelectorHour(15, 80, maxDist), 3);   // pm 外圈 → 3
  assert.equal(g.tpMoveSelectorHour(15, 50, maxDist), 15);  // pm 内圈 → 保持
  assert.equal(g.tpMoveSelectorHour(3, 50, maxDist), 15);   // am 内圈 → 15
  assert.equal(g.tpMoveSelectorHour(3, 80, maxDist), 3);    // am 外圈 → 保持
  assert.equal(g.tpMoveSelectorHour(15, 74, maxDist), 3);   // d>=maxDist 边界
});

test('TPG7 CircularLayout 摆放: 12 点 i=0 在正上方, int 除法 floor (circular.txt)', () => {
  const g = requireGeom();
  const p0 = g.tpCircularLayoutPos(0, 12, 256, 101 / 256, 48, 48);
  // radius=101, x=128-24=104, y=128-101-24=3
  assert.equal(p0[0], 104);
  assert.equal(p0[1], 3);
  const p3 = g.tpCircularLayoutPos(3, 12, 256, 101 / 256, 48, 48);
  // i=3 → 3 点方向: x=128+101-24=205, y=104
  assert.equal(p3[0], 205);
  assert.equal(p3[1], 104);
  const p6 = g.tpCircularLayoutPos(6, 12, 256, 101 / 256, 48, 48);
  assert.equal(p6[0], 104);
  assert.equal(p6[1], 205);
  // 200 档: radius=78.90625, floor(200/2)=100
  const q0 = g.tpCircularLayoutPos(0, 12, 200, 101 / 256, 48, 48);
  assert.equal(q0[0], 76);
  assert.equal(q0[1], Math.round(100 - 200 * 101 / 256 - 24));
});

test('TPG8 selectorPos/handleRadius/maxDist 缩放: 200/238/256 三档 (tpkt:3333-3560, cdn-fresh:112-149)', () => {
  const g = requireGeom();
  near(g.tpSelectorHandleRadius(256), 24);
  near(g.tpSelectorHandleRadius(200), 24 * 200 / 256);
  near(g.tpMaxDistOf(238), 74 * 238 / 256);
  // 12 点方向 hour=0 am: radius=101, r=max(101-24,0)+24=101 → pos=(128, 128-101)
  const p = g.tpSelectorPos(-Math.PI / 2, 256, true, 0, g.TP_SELECTION_HOUR);
  near(p[0], 128, 1e-4);
  near(p[1], 27, 1e-4);
  // pm Hour → 内圈 69: pos=(128, 128-69)
  const q = g.tpSelectorPos(-Math.PI / 2, 256, true, 15, g.TP_SELECTION_HOUR);
  near(q[0], 128, 1e-4);
  near(q[1], 59, 1e-4);
  // Minute 档 pm 也走外圈
  const r = g.tpSelectorPos(-Math.PI / 2, 256, true, 15, g.TP_SELECTION_MINUTE);
  near(r[1], 27, 1e-4);
});

test('TPG9 自适应三档 + getHourForDisplay + pad2 + Kotlin toIntOrNull 语义', () => {
  const g = requireGeom();
  assert.equal(g.tpFaceSizeForHeight(400), 256);
  assert.equal(g.tpFaceSizeForHeight(384), 256);
  assert.equal(g.tpFaceSizeForHeight(330), 238);
  assert.equal(g.tpFaceSizeForHeight(329), 200);
  assert.equal(g.tpFaceSizeForHeight(100), 200);
  assert.equal(g.tpHourForDisplay(0, true), 0);
  assert.equal(g.tpHourForDisplay(23, true), 23);
  assert.equal(g.tpHourForDisplay(0, false), 12);
  assert.equal(g.tpHourForDisplay(15, false), 3);
  assert.equal(g.tpPad2(7), '07');
  assert.equal(g.tpPad2(22), '22');
  // substringBefore/After + toIntOrNull ?: 8/0 (kt:536-538)
  assert.equal(g.tpFieldInitialHour('07:30'), 7);
  assert.equal(g.tpFieldInitialMinute('07:30'), 30);
  assert.equal(g.tpFieldInitialHour(''), 8);
  assert.equal(g.tpFieldInitialMinute(''), 0);
  assert.equal(g.tpFieldInitialHour('abc'), 8);
  // Kotlin substringAfter 无分隔符返回原串: '9' → minute=9
  assert.equal(g.tpFieldInitialMinute('9'), 9);
  assert.equal(g.tpFieldInitialHour('9'), 9);
  assert.equal(g.kotlinToIntOrNull('12x'), null);
  assert.equal(g.kotlinToIntOrNull('+5'), 5);
  assert.equal(g.kotlinToIntOrNull('2147483648'), null);
});

test('TPG10 弹簧真值: DefaultSpatial 0.8/380 → damping≈31.19; DefaultEffects 1.0/1600 → 80', () => {
  const g = requireGeom();
  assert.equal(g.TP_SPATIAL_STIFFNESS, 380);
  near(g.TP_SPATIAL_DAMPING, 0.8 * 2 * Math.sqrt(380), 1e-9);
  assert.equal(g.TP_EFFECTS_STIFFNESS, 1600);
  near(g.TP_EFFECTS_DAMPING, 80, 1e-9);
  assert.match(dialog, /interpolating-spring\(0, 1, \$\{TP_SPATIAL_STIFFNESS\}, \$\{TP_SPATIAL_DAMPING\.toFixed\(4\)\}\)/);
  assert.match(dialog, /interpolating-spring\(0, 1, \$\{TP_EFFECTS_STIFFNESS\}, \$\{TP_EFFECTS_DAMPING\.toFixed\(4\)\}\)/);
});

// ─────────────────────────── 状态机 (真跑) ───────────────────────────

test('TPS1 初值与 setHourInput/setMinuteInput: 仅当前档重置 anim (analog-full2:695-762)', () => {
  const { TimePickerAnalogState } = requireAnalog();
  const g = requireGeom();
  const st = new TimePickerAnalogState(9, 30, null);
  near(st.getCurrentAngle(), g.tpHourAngle(9));
  st.setMinute(45); // Hour 档 → anim 不动
  near(st.getCurrentAngle(), g.tpHourAngle(9));
  st.setSelection(g.TP_SELECTION_MINUTE); // 切档不重置 anim (:946-951)
  near(st.getCurrentAngle(), g.tpHourAngle(9));
  st.setMinute(50); // Minute 档 → anim 重置
  near(st.getCurrentAngle(), g.tpMinuteAngle(50));
});

test('TPS2 rotateTo Hour: toHour→%12→setHourInput(±isPm12); snap/animate 分支 (rotateto2.txt)', () => {
  const { TimePickerAnalogState } = requireAnalog();
  const g = requireGeom();
  const calls = [];
  const driver = { snap: (a) => calls.push(['snap', a]), animate: (f, t) => calls.push(['animate', f, t]) };
  const st = new TimePickerAnalogState(9, 0, driver); // am
  // 6 点方向 = atan 域 0: toHour(0)=3 → hourAngle=3*step → toHour(3*step)=6 → am → hour=6
  // (rotateto2.txt:71-128 双转换, 两次 toHour 的 +π/2 偏置正好抵消)
  st.rotateTo(0, false);
  assert.equal(st.hour, 6);
  assert.equal(calls.length, 1);
  assert.equal(calls[0][0], 'snap');
  near(calls[0][1], g.tpOffsetAngle(0), 1e-5);
  // pm: hour=15, 旋到 6 点方向 (atan 域 0) → 6 → +12=18
  const st2 = new TimePickerAnalogState(15, 0, driver);
  st2.rotateTo(0, false);
  assert.equal(st2.hour, 18);
  // 9 点方向 = atan 域 π/2 → 9 → pm +12=21
  const st2b = new TimePickerAnalogState(15, 0, driver);
  st2b.rotateTo(Math.PI / 2, false);
  assert.equal(st2b.hour, 21);
  // animate=true → animate 调用 (endValueForAnimation 展开)
  const st3 = new TimePickerAnalogState(9, 0, driver);
  const before = calls.length;
  st3.rotateTo(0, true);
  assert.equal(calls[before][0], 'animate');
});

test('TPS3 rotateTo Minute + dragEnd 顺序: 先 setSelection(Minute) 再 onGestureEnd', () => {
  const { TimePickerAnalogState } = requireAnalog();
  const g = requireGeom();
  const st = new TimePickerAnalogState(9, 0, null);
  st.setSelection(g.TP_SELECTION_MINUTE);
  // 15 分方向 = atan 域 3π/2: toMinute(3π/2)=60%60=0 → minuteAngle=0 → toMinute(0)=15
  st.rotateTo(3 * Math.PI / 2, false);
  assert.equal(st.minute, 15);
  near(st.getCurrentAngle(), g.tpOffsetAngle(3 * Math.PI / 2), 1e-5);
  // 45 分方向 = atan 域 π/2: toMinute(π/2)=30 → minuteAngle=π → toMinute(π)=45
  st.rotateTo(Math.PI / 2, false);
  assert.equal(st.minute, 45);
  // setMinuteInput 重置 anim 到当前档角度 → isUpdated=true → onGestureEnd(animateToCurrent) 提前 return
  st.setMinute(st.minute);
  assert.ok(st.isUpdated());
  const before = st.getCurrentAngle();
  st.onGestureEnd();
  near(st.getCurrentAngle(), before, 1e-9);
});

test('TPS4 syncExternal: userOverride=false 时同步, 之后 true 不再覆盖 (tpkt:2385 LaunchedEffect)', () => {
  const { TimePickerAnalogState } = requireAnalog();
  const st = new TimePickerAnalogState(8, 0, null);
  st.syncExternal(10, 20);
  assert.equal(st.hour, 10);
  assert.equal(st.minute, 20);
  st.syncExternal(11, 30); // userOverride=true → 忽略
  assert.equal(st.hour, 10);
  assert.equal(st.minute, 20);
  // rotateTo 会重置 userOverride=false (analog-full2:569-680)
  st.rotateTo(0, false);
  st.syncExternal(12, 40);
  assert.equal(st.hour, 12);
  assert.equal(st.minute, 40);
});

// ─────────────────────────── UI 结构 (源码断言) ───────────────────────────

test('TPU1 弹窗存在 + 壳双分支: glass max320 confirm 槽 / Material 84% r28 标题22 text尾Spacer12', () => {
  assert.ok(dialog.length > 0, 'MaterialTimePickerDialog.ets 必须存在');
  assert.match(dialog, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
  assert.match(dialog, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/);
  assert.match(dialog, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/);
  assert.match(dialog, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/);
  assert.match(dialog, /\.width\(dialogShellWidth\(false\)\)/);
  assert.match(dialog, /borderRadius\(dialogShellRadius\(false\)\)/);
  assert.match(dialog, /SleepyTypography\.titleLarge\.fontSize/);
  assert.match(dialog, /\.margin\(\{ top: 12 \}\)/); // kt Spacer(12) + actions()
  assert.match(dialog, /Column\(\{ space: 8 \}\)/); // kt text Column spacedBy(8)
});

test('TPU2 布局: 竖 Column{显示行;36;表盘;24} / 横 Row{显示行;36;自适应表盘}; display 宽高判型', () => {
  assert.match(dialog, /display\.getDefaultDisplaySync\(\)/);
  assert.match(dialog, /this\.horizontal = hDp < wDp;/);
  assert.match(dialog, /Row\(\)\.height\(TP_DISPLAY_FACE_SPACER\)/);
  assert.match(dialog, /Row\(\)\.height\(TP_FACE_BOTTOM_SPACER\)/);
  assert.match(dialog, /Row\(\)\.width\(TP_DISPLAY_FACE_SPACER\)/);
  assert.match(dialog, /tpFaceSizeForHeight\(this\.bodyHeight\)/);
});

test('TPU3 TimeSelector 96×80 r8 border2 primary; 选中 primaryContainer/onPrimaryContainer; 分隔符 offset y−4', () => {
  assert.match(dialog, /\.width\(TP_TIME_SELECTOR_W\)/);
  assert.match(dialog, /\.height\(TP_TIME_SELECTOR_H\)/);
  assert.match(dialog, /\.borderRadius\(TP_TIME_SELECTOR_CORNER\)/);
  assert.match(dialog, /\.border\(\{ width: 2, color: colors\(this\.isDark\)\.primary \}\)/);
  assert.match(dialog, /colors\(this\.isDark\)\.primaryContainer/);
  assert.match(dialog, /colors\(this\.isDark\)\.onPrimaryContainer/);
  assert.match(dialog, /colors\(this\.isDark\)\.surfaceContainerHighest/);
  assert.match(dialog, /Text\(':'\)/);
  assert.match(dialog, /\.offset\(\{ x: 0, y: -4 \}\)/);
  assert.match(dialog, /SleepyTypography\.displayLarge\.fontSize/);
});

test('TPU4 drawSelector 六步 z 序: destination-out → content → xor → 线2 → 圆心4 → destination-over', () => {
  const draw = dialog.slice(dialog.indexOf('private draw(): void'), dialog.indexOf('private drawFaceDigits'));
  const iClear = draw.indexOf("'destination-out'");
  const iContent = draw.indexOf('this.drawFaceDigits(ctx, d)');
  const iXor = draw.indexOf("'xor'");
  const iLine = draw.indexOf('ctx.lineTo(ex, ey)');
  const iCenter = draw.indexOf('TP_SELECTOR_CENTER / 2');
  const iDst = draw.indexOf("'destination-over'");
  assert.ok(iClear > 0 && iContent > iClear && iXor > iContent && iLine > iXor && iCenter > iLine && iDst > iCenter,
    'drawSelector 六步顺序必须与 tpkt:20598-20880 一致');
  assert.match(draw, /ctx\.lineWidth = TP_TRACK_WIDTH;/);
  assert.match(draw, /tpSelectorHandleRadius\(d\)/);
  assert.match(draw, /tpSelectorPos\(this\.angle, d, true, st\.hour, this\.selection\)/);
  assert.match(draw, /px - handleR \* Math\.cos\(ang\)/);
  // 离屏位图的尺寸与缩放单位在高密度屏上会错位, 数字改为直接画在主画布
  assert.doesNotMatch(dialog, /OffscreenCanvas\(/);
});

test('TPU5 手势: tap 吸附+moveSelector 先于 rotateTo(animate=true)+delay100 切分钟; drag rotateTo(false); dragEnd 先切档再 onGestureEnd', () => {
  const tap = dialog.slice(dialog.indexOf('private onTapAt'), dialog.indexOf('private handleTouch'));
  assert.match(tap, /tpSnapAngle\(a, this\.selection\)/);
  const iMove = tap.indexOf('tpMoveSelectorHour');
  const iRotate = tap.indexOf('st.rotateTo(a, true)');
  assert.ok(iMove > 0 && iRotate > iMove, 'moveSelector 必须先于 rotateTo (tpkt:192 先于 :264)');
  assert.match(tap, /setTimeout\([\s\S]*?this\.setSelection\(TP_SELECTION_MINUTE\);[\s\S]*?\}, 100\)/);
  const touch = dialog.slice(dialog.indexOf('private handleTouch'), dialog.indexOf('private onNumberTap'));
  assert.match(touch, /st\.rotateTo\(a, false\)/);
  const iSel = touch.indexOf('this.setSelection(TP_SELECTION_MINUTE)');
  const iEnd = touch.indexOf('st.onGestureEnd()');
  assert.ok(iSel > 0 && iEnd > iSel, 'dragEnd 先切档再收尾 (pointerInputDragNode$1$1$1)');
  assert.match(dialog, /TouchType\.Down/);
  assert.match(dialog, /TouchType\.Move/);
  assert.match(dialog, /TouchType\.Up/);
});

test('TPU6 ClockText 48 盒 bodyLarge16/24 恒 onSurface; Crossfade 双档; 内圈仅 Hour 档渲染逻辑', () => {
  assert.match(dialog, /\.width\(48\)/);
  assert.match(dialog, /SleepyTypography\.bodyLarge\.fontSize/);
  assert.match(dialog, /tpCircularLayoutPos\(index, 12, this\.faceSize/);
  assert.match(dialog, /hourFaceAlpha/);
  assert.match(dialog, /minuteFaceAlpha/);
  // 内圈 ExtraHours 只在小时面 (hourFaceAlpha)
  const face = dialog.slice(dialog.indexOf('ClockFace()'), dialog.indexOf('private numberPos'));
  assert.match(face, /tpExtraHours\(\)/);
  assert.match(face, /this\.hourFaceAlpha/);
});

test('TPU7 无障碍: minute_suffix / hour_24h_suffix 参数化 getStringSync; 6 语言键存在', () => {
  assert.match(dialog, /\$r\('app\.string\.time_picker_minute_suffix'\)\.id, n/);
  assert.match(dialog, /\$r\('app\.string\.time_picker_hour_24h_suffix'\)\.id, n/);
  for (const loc of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const names = JSON.parse(readShared(`entry/src/main/resources/${loc}/element/string.json`)).string.map((e) => e.name);
    assert.ok(names.includes('time_picker_hour_24h_suffix'), `${loc} 缺 hour_24h_suffix`);
    assert.ok(names.includes('time_picker_minute_suffix'), `${loc} 缺 minute_suffix`);
  }
  // AAR 原值 (剥引号): zh 小时/分钟, en hours/minutes, es horas/minutos, ja 時間/分, tw 時/分鐘
  const val = (loc, k) => JSON.parse(readShared(`entry/src/main/resources/${loc}/element/string.json`)).string.find((e) => e.name === k).value;
  assert.equal(val('base', 'time_picker_hour_24h_suffix'), '%1$d 小时');
  assert.equal(val('zh_TW', 'time_picker_hour_24h_suffix'), '%1$d 時');
  assert.equal(val('en_US', 'time_picker_minute_suffix'), '%1$d minutes');
  assert.equal(val('es_ES', 'time_picker_hour_24h_suffix'), '%1$d horas');
  assert.equal(val('ja_JP', 'time_picker_minute_suffix'), '%1$d 分');
});

test('TPU8 is24Hour 恒 true: 无 PeriodSelector/SupportingText/TimeInput 渲染', () => {
  // 只看 build/@Builder 渲染体, 头注释里的名词说明不算渲染
  const body = dialog.slice(dialog.indexOf('build() {'));
  assert.ok(!body.includes('PeriodToggle'), '24h 不渲染 AM/PM 切换');
  assert.ok(!body.includes('SupportingText'), '表盘路径不渲染 supporting text');
  assert.ok(!body.includes('TimeInput('), '键盘输入模式不移植 (字段本体可手输)');
});

// ─────────────────────────── 调用侧 (Android 真源对照) ───────────────────────────

test('TPC1 TimePickerField: kt:536-538 初值 substringBefore/After ?: 8/0; kt:585-611 AlertDialog 壳', () => {
  const k = kt('app/src/main/java/com/lingion/sleepy/ui/component/DateTimePickers.kt');
  assert.match(k, /initialHour = value\.substringBefore\(":"\)\.toIntOrNull\(\) \?: 8/);
  assert.match(k, /initialMinute = value\.substringAfter\(":"\)\.toIntOrNull\(\) \?: 0/);
  assert.match(k, /is24Hour = true/);
  assert.match(k, /stringResource\(R\.string\.select_time\), color = colors\.onSurface/);
  const tp = pickers.slice(pickers.indexOf('export struct TimePickerField'));
  assert.ok(!tp.includes('TimePickerDialog.show'));
  assert.match(tp, /initialHour: tpFieldInitialHour\(this\.value\)/);
  assert.match(tp, /initialMinute: tpFieldInitialMinute\(this\.value\)/);
  assert.match(tp, /customStyle: true/);
  assert.match(tp, /alignment: DialogAlignment\.Center/);
  assert.match(tp, /autoCancel: true/);
});

test('TPC2 ReminderScreen: reminder_pick_time / 安卓确认键 ok (鸿蒙 action_confirm 同文案) / action_cancel / 今日7明日22', () => {
  const k = kt('app/src/main/java/com/lingion/sleepy/ui/screen/mine/ReminderScreen.kt');
  assert.match(k, /R\.string\.reminder_pick_time/);
  assert.match(k, /confirmText = stringResource\(R\.string\.ok\),[\s\S]{0,1500}?R\.string\.reminder_pick_time/);
  assert.match(k, /R\.string\.action_cancel/);
  assert.match(k, /if \(target == DailyReminderTimeTarget\.Today\) 7 else 22/);
  // 2026-12-17: 弹窗入参直接写在 openDailyTimePicker 的 builder: MaterialTimePickerDialog({...}) 里 (agc-runtime-contract C1)
  const builder = reminder.slice(reminder.indexOf('private openDailyTimePicker('));
  assert.match(builder, /titleKey: 'reminder_pick_time'/);
  assert.match(builder, /confirmKey: 'action_confirm'/);
  assert.match(builder, /dismissKey: 'action_cancel'/);
  assert.match(builder, /AppPrefs\.setDailyReminderTime\(newTime\)/);
  assert.match(builder, /ReminderPrefs\.setTomorrowReminderTime\(newTime\)/);
  assert.match(builder, /this\.applyNotifications\(\);/);
  assert.ok(!reminder.includes('TimePickerDialog.show'), 'ReminderPage 系统时间弹窗必须移除');
});

test('TPC3 全仓无残留系统 TimePickerDialog.show (ScheduleDisplayPage 走 TimePickerField 共享弹窗)', () => {
  // 排除注释行 (MaterialTimePickerDialog 头注释提到旧 API 名); 只查真实调用
  const residual = [];
  const walk = (dir) => {
    for (const name of fs.readdirSync(dir)) {
      const p = path.join(dir, name);
      const stat = fs.statSync(p);
      if (stat.isDirectory()) { walk(p); continue; }
      if (!name.endsWith('.ets')) continue;
      const lines = fs.readFileSync(p, 'utf8').split('\n');
      lines.forEach((line, i) => {
        const t = line.trim();
        if (t.startsWith('*') || t.startsWith('//') || t.startsWith('/*')) return;
        if (t.includes('TimePickerDialog.show')) residual.push(`${p}:${i + 1}`);
      });
    }
  };
  walk(path.join(ROOT, 'entry/src/main/ets'));
  assert.deepEqual(residual, [], `残留系统时间弹窗: ${residual.join(', ')}`);
});

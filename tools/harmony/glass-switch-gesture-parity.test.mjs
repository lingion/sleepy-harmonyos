// GlassSwitch 手势让位对齐契约 (2026-12-13 glass_switch_gesture_parity)。
//
// Android 真源: github/main = 2821323d292312fcbd23bc7bc92b42345a6e66dd,
//   app/src/main/java/com/lingion/sleepy/ui/component/liquidglass/GlassSwitch.kt
//   差异提交 2821323d2 「fix(glass): 开关纵向滑动让位页面滚动，横向拖动才全程持有 (#535)」
//   基线 worktree /tmp/parity/android-main @ b356e2349 (旧 GlassSwitch 在 DOWN 即
//   down.consume() + glassGestureOwnership(enabled) 全程持有手势)。
//
// #535 新契约 (下方 KT_CONTRACT 逐条从 github/main 源码抽取并断言):
//   1. 摘除 glassGestureOwnership; DOWN 不立即持有 (var ownsGesture: Boolean? = null)。
//   2. 未越 touchSlop 前不消费任何 move (if (ownsGesture == true) pointer.consume())。
//   3. 判定顺序: 第二指加入 → true; ady > slop 且 ady >= adx → false (纵向先越
//      slop: driver.cancel 放下镜片、不翻转、整段让给祖先滚动容器); adx > slop → true
//      (横向先越 slop 锁定全程持有, 含后续纵向偏航)。
//   4. 轻点仍在松手翻转 (val target = if (moved) position >= .5f else !checkedAtStart)。
//
// 鸿蒙平台结论 (本测试锁定的现状, 主代理 2026-12-13 已核实):
//   鸿蒙端没有自研液态玻璃开关拖拽实现。全部开关用 ArkUI 原生
//   Toggle({ type: ToggleType.Switch })。原生 Toggle 本身就是经典 Material 开关
//   行为: 纵向滑动让位祖先滚动容器、轻点翻转、无 DOWN 抢占; #535 修的正是让
//   GlassSwitch 回到这个经典行为。因此鸿蒙侧是「平台原生行为等价」, 无需改动,
//   也不得发明新组件。本文件锁定:
//   A. Android github/main 源码仍满足 #535 契约 (真源防回退);
//   B. 鸿蒙无 glassGestureOwnership / DOWN 抢占 / PanGesture 劫持开关的等价物;
//   C. 全部开关仍是原生 Toggle(Switch) + onChange 松手翻转接线, 无 onTouch/
//      PanGesture/gesture() 附着; 设置开关行 (SettingToggleRow) 保持原生形态。
//
// 红树说明 (如实): 修复前红树省略 — 鸿蒙从来没有旧实现可红 (git show HEAD 与工作树
//   的开关文件同为原生 Toggle, 本契约在 HEAD 上同样绿, 这是防回归锁定而非行为修复)。
//   GLASS_SWITCH_PARITY_ROOT 环境变量仍可把鸿蒙侧断言指向任意导出树复核。
//   Android 侧断言另配 ANDROID_GLASS_SWITCH_KT 指向 kt 快照 (默认读
//   `git -C ~/sleepy show github/main:...GlassSwitch.kt` 实时真源)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';
import os from 'node:os';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.GLASS_SWITCH_PARITY_ROOT ?? harmonyRoot.pathname.replace(/\/$/, '');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const listEts = (dir) => {
  const out = [];
  const walk = (d) => {
    for (const entry of fs.readdirSync(d, { withFileTypes: true })) {
      const full = path.join(d, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name.endsWith('.ets')) out.push(full);
    }
  };
  walk(path.join(ROOT, dir));
  return out;
};

// ── Android 真源: github/main 的 GlassSwitch.kt ──
const KT_REL = 'app/src/main/java/com/lingion/sleepy/ui/component/liquidglass/GlassSwitch.kt';
function androidKt() {
  if (process.env.ANDROID_GLASS_SWITCH_KT) {
    return fs.readFileSync(process.env.ANDROID_GLASS_SWITCH_KT, 'utf8');
  }
  const repo = process.env.SLEEPY_ANDROID_ROOT ?? path.join(os.homedir(), 'sleepy');
  return execFileSync('git', ['-C', repo, 'show', `github/main:${KT_REL}`],
    { encoding: 'utf8', maxBuffer: 8 * 1024 * 1024 });
}
const kt = androidKt();
// awaitEachGesture 手势体 (pointerInput 块), 排除文件尾部 parent-owned 观察器。
const gestureBody = kt.slice(kt.indexOf('awaitEachGesture {'), kt.indexOf('private data class ParentSwitchPress'));
assert.ok(gestureBody.length > 500, 'github/main GlassSwitch.kt 手势体抽取失败');

// ═══ A. Android #535 新契约在真源上成立 (逐条源码证据) ═══

test('GS-A1 摘除 glassGestureOwnership: 修饰链只剩 toggleable, 无 DOWN 即持有', () => {
  assert.ok(!kt.includes('glassGestureOwnership'),
    '#535 摘除 glassGestureOwnership(enabled) (kt 旧 :76); 真源回退即红');
  assert.match(kt, /\.toggleable\(/, 'toggleable 保留 (松手点击翻转通道)');
  assert.ok(!gestureBody.includes('down.consume()'),
    'DOWN 不立即持有手势 (旧版 down.consume() 已删, 换 ownsGesture 三态)');
  assert.match(gestureBody, /var ownsGesture: Boolean\? = null/,
    'DOWN 后 ownsGesture=null: 轴未定');
});

test('GS-A2 slop 判定顺序: 第二指 → 纵向让位 → 横向锁定 → 未定 (when 分支顺序)', () => {
  const whenBlock = gestureBody.slice(gestureBody.indexOf('ownsGesture = when {'));
  const iSecond = whenBlock.indexOf('it.id != down.id && it.pressed');
  const iVertical = whenBlock.indexOf('ady > viewConfiguration.touchSlop && ady >= adx -> false');
  const iHorizontal = whenBlock.indexOf('adx > viewConfiguration.touchSlop -> true');
  const iElse = whenBlock.indexOf('else -> null');
  assert.ok(iSecond > 0, '第二指分支存在: event.changes.any { it.id != down.id && it.pressed } -> true');
  assert.ok(iVertical > iSecond, '纵向让位分支在第二指之后 (kt:131)');
  assert.ok(iHorizontal > iVertical, '横向锁定分支在纵向之后 (kt:132) — 纵向占优优先');
  assert.ok(iElse > iHorizontal, '未越 slop 保持 null (kt:133)');
  // 纵向判定必须含 ady >= adx 平局归纵向 (对角同越 slop 时让位滚动)。
  assert.match(gestureBody, /ady > viewConfiguration\.touchSlop && ady >= adx -> false/);
});

test('GS-A3 纵向先越 slop → driver.cancel 放下镜片, 不翻转, 整段让给祖先滚动', () => {
  const cancelBranch = gestureBody.slice(gestureBody.indexOf('if (ownsGesture == false) {'));
  const branchBody = cancelBranch.slice(0, cancelBranch.indexOf('}') + 1);
  assert.match(branchBody, /released = true/, 'released=true 阻止 finally 二次 cancel');
  assert.match(branchBody, /driver\.cancel\(epoch, receivedNanos, pointer\.uptimeMillis\)/,
    '放下镜片走 driver.cancel (kt:137)');
  assert.match(branchBody, /break/, '整段退出, 让给祖先滚动容器');
  assert.ok(!branchBody.includes('update?.invoke'), '让位分支绝不翻转 onCheckedChange');
  assert.ok(!branchBody.includes('driver.release'), '让位不是 release (不 activate)');
});

test('GS-A4 横向先越 slop → 锁定全程持有, move 只在 ownsGesture==true 时 consume', () => {
  assert.match(gestureBody, /if \(ownsGesture == true\) pointer\.consume\(\)/,
    '未越 slop 前不消费任何 move; 锁定后才 consume (kt:147)');
  // 锁定后无解锁路径: ownsGesture 只在 null 时赋值, true 不会再变 false。
  const decisionGate = gestureBody.indexOf('if (ownsGesture == null) {');
  assert.ok(decisionGate > 0, '判定仅在轴未定时进入 — true 后含纵向偏航仍持有');
  const afterGate = gestureBody.slice(decisionGate);
  assert.ok(!/ownsGesture = false/.test(afterGate.slice(afterGate.indexOf('}'))),
    '锁定后无降级分支');
  // moved 仍由横向 |dx| > slop 判定, 纵向偏航不改 position 轴。
  assert.match(gestureBody, /if \(kotlin\.math\.abs\(dx\) > viewConfiguration\.touchSlop\) moved = true/);
});

test('GS-A5 第二指加入已进行中的手势 → 保持持有到最后一指抬起', () => {
  assert.match(gestureBody,
    /event\.changes\.any \{ it\.id != down\.id && it\.pressed \} -> true/,
    '第二指分支直接判 true (kt:130), 优先于纵/横 slop 判定');
  // 持有期 up 分支只处理 down.id 主指, 第二指抬起不触发 release/cancel。
  assert.match(gestureBody, /val pointer = event\.changes\.firstOrNull \{ it\.id == down\.id \}/,
    '事件流只跟主指; 其余手指抬起不解除持有');
});

test('GS-A6 轻点仍在松手翻转: 未 moved → !checkedAtStart, moved → position >= .5f', () => {
  assert.match(gestureBody,
    /val target = if \(moved\) position >= \.5f else !checkedAtStart/,
    '轻点 (未越 slop) 松手翻转; 拖动松手按位置定档 (kt:116)');
  assert.match(gestureBody, /if \(released && target != checkedAtStart\) update\?\.invoke\(target\)/,
    '目标与起手不同才回调');
});

// ═══ B. 鸿蒙无 DOWN 抢占 / 手势劫持等价物 (平台原生行为等价的前提) ═══

// 全部开关用点 (2026-12-13 全仓 grep 实证, 11 处 Switch + 1 处 Checkbox):
const SWITCH_SITES = [
  'entry/src/main/ets/components/SettingsCards.ets',
  'entry/src/main/ets/components/CalendarImportDialog.ets',
  'entry/src/main/ets/components/ImportSheet.ets',
  'entry/src/main/ets/pages/AddCoursePage.ets',
  'entry/src/main/ets/pages/AboutPage.ets',
  'entry/src/main/ets/pages/ReminderPage.ets',
];

test('GS-B1 全仓无自研玻璃开关: GlassSwitch 只存在于注释, 无 toggleable/自研拖动开关', () => {
  const files = listEts('entry/src/main/ets');
  const hits = [];
  for (const f of files) {
    const src = fs.readFileSync(f, 'utf8');
    for (const line of src.split('\n')) {
      if (/GlassSwitch|glassGestureOwnership|SwitchGesture|SwitchMotion|switchDrag|GlassToggle/i.test(line)) {
        const trimmed = line.trim();
        // 唯一合法命中: SettingsCards.ets 头注释里列举 Android Glasmio 组件名。
        const isComment = trimmed.startsWith('*') || trimmed.startsWith('//') || trimmed.startsWith('/*');
        if (!isComment) hits.push(`${path.relative(ROOT, f)}: ${trimmed}`);
      }
    }
  }
  assert.deepEqual(hits, [],
    '发现非注释的自研玻璃开关实现 — 若有, 必须按 #535 契约做行为对齐而不是本现状锁定');
  // 反向证据: SettingsCards 注释确实提到 Android GlassSwitch (Glasmio 分支整体省略)。
  assert.match(read('entry/src/main/ets/components/SettingsCards.ets'),
    /\*.*GlassSwitch/, '注释证据位丢失 (Android Glasmio 分支省略说明)');
});

test('GS-B2 每个开关用点都是原生 Toggle(Switch) 且无手势/触摸劫持', () => {
  for (const rel of SWITCH_SITES) {
    const src = read(rel);
    assert.match(src, /Toggle\(\{ type: ToggleType\.Switch, isOn:/,
      `${rel}: 开关必须是 ArkUI 原生 Toggle(Switch) — 原生即纵向让位滚动+轻点翻转`);
    // 提取每个 Toggle(...) 起到分号/下一个组件的属性链, 检查无手势附着。
    let idx = src.indexOf('Toggle({ type: ToggleType.Switch');
    while (idx >= 0) {
      // 属性链窗口: 到下一个空行分隔的组件声明或 600 字符 (取小者)。
      const tail = src.slice(idx, idx + 600);
      const stop = tail.search(/\n\s*\n|\n\s*(Text|Row|Column|Button|Toggle|Stack|Blank)\(/);
      const chain = stop > 0 ? tail.slice(0, stop) : tail;
      assert.ok(!/\.(onTouch|gesture|parallelGesture|priorityGesture)\(/.test(chain),
        `${rel}: Toggle 属性链不得附着 onTouch/gesture 劫持 (DOWN 抢占等价物): ${chain.slice(0, 120)}`);
      idx = src.indexOf('Toggle({ type: ToggleType.Switch', idx + 1);
    }
  }
});

test('GS-B3 SettingToggleRow 保持原生形态: onChange 松手翻转 + 无 slop/拖动跟手逻辑', () => {
  const src = read('entry/src/main/ets/components/SettingsCards.ets');
  const row = src.slice(src.indexOf('export struct SettingToggleRow'));
  const rowBody = row.slice(0, row.indexOf('\n}\n') + 3);
  // 2026-12-14: 按值字段在父状态变化后不刷新 Toggle 视觉 (Previewer 实测),
  // checked 改 @Prop + $$ 双向绑定; 原生形态断言接受两种绑定写法。
  assert.match(rowBody, /Toggle\(\{ type: ToggleType\.Switch, isOn: (\$\$)?this\.checked \}\)/,
    '设置开关行 = 原生 Toggle (SettingsCards.ets:325)');
  assert.match(rowBody, /@Prop checked: boolean/,
    'checked 必须 @Prop — 父状态变化传播到 Toggle 视觉 (2026-12-14 运行时修复)');
  assert.match(rowBody, /\.onChange\(\(on: boolean\) => \{/,
    '轻点翻转走原生 onChange (松手触发, 对齐 kt toggleable onValueChange)');
  assert.ok(!/onTouch|PanGesture|touchSlop|slop|dragging|GestureGroup/.test(rowBody),
    '开关行不得引入自研 slop/拖动/手势归属逻辑 (原生 Toggle 已内建让位语义)');
  assert.match(rowBody, /\.accessibilityRole\(AccessibilityRoleType\.SWITCH\)/,
    '无障碍 Role.Switch 对应保留');
  assert.match(rowBody, /\.accessibilityChecked\(this\.checked\)/);
});

const CANVAS_PAN_HOSTS = [
  'entry/src/main/ets/components/MaterialTimePickerDialog.ets',
  'entry/src/main/ets/pages/AddCoursePage.ets',
];

test('GS-B4 全仓 PanGesture/触摸拦截清单不含开关宿主行 (让位滚动不被劫持)', () => {
  const files = listEts('entry/src/main/ets');
  const panHosts = [];
  for (const f of files) {
    const src = fs.readFileSync(f, 'utf8');
    if (/PanGesture\(|onTouchIntercept|TouchTestStrategy/.test(src)) {
      panHosts.push(path.relative(ROOT, f));
    }
  }
  // 2026-12-13 实证清单: 浮层拖动/快捷胶囊/JwWebView 下拉, 均非开关宿主。
  const allowed = new Set([
    'entry/src/main/ets/components/FloatDragLayer.ets',
    'entry/src/main/ets/components/QuickAddCapsule.ets',
    'entry/src/main/ets/pages/imports/JwWebViewLoginScreen.ets',
    // 取色画布与时间表盘: 手势只挂在 Canvas 上。
    ...CANVAS_PAN_HOSTS,
  ]);
  for (const h of panHosts) {
    assert.ok(allowed.has(h),
      `新增手势宿主 ${h} — 若涉及开关/滚动让位, 须先核 #535 契约再更新本清单`);
  }
  // 开关用点文件与手势宿主零交集。
  for (const rel of CANVAS_PAN_HOSTS) {
    const chains = read(rel).split('PanGesture(').slice(0, -1);
    assert.ok(chains.length > 0, `${rel} 已无拖动手势, 从清单移除`);
    for (const before of chains) {
      const canvas = before.lastIndexOf('Canvas(this.');
      assert.ok(canvas >= 0, `${rel} 的拖动手势不在 Canvas 上`);
      assert.doesNotMatch(before.slice(canvas), /Toggle\(|\n\s*\}\s*\n\s*\./, `${rel} 的拖动手势不在 Canvas 上`);
    }
  }
  for (const rel of SWITCH_SITES) {
    if (CANVAS_PAN_HOSTS.includes(rel)) continue;
    assert.ok(!panHosts.includes(rel), `${rel} 同时是开关宿主与 PanGesture 宿主 — 疑似劫持`);
  }
});

test('GS-B5 原生 Toggle 无 DOWN 抢占等价物: 全仓无 glassGestureOwnership 移植件', () => {
  // Android 旧 glassGestureOwnership 的鸿蒙移植件只存在于滑杆域
  // (SliderGestureOwnership.ets, GlassSlider 用); 开关域必须没有对应物。
  const files = listEts('entry/src/main/ets');
  for (const f of files) {
    const rel = path.relative(ROOT, f);
    const src = fs.readFileSync(f, 'utf8');
    if (/glassGestureOwnership/.test(src)) {
      // 允许注释里引用 Android 文件名做证据 (SliderGestureOwnership 头注释)。
      const codeLines = src.split('\n').filter((l) => {
        const t = l.trim();
        return !t.startsWith('*') && !t.startsWith('//') && !t.startsWith('/*');
      });
      assert.ok(!codeLines.some((l) => l.includes('glassGestureOwnership')),
        `${rel}: 出现 glassGestureOwnership 代码等价物 — 开关域禁止 DOWN 抢占`);
    }
  }
});

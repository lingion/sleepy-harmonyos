// 滑杆消费端接线契约 (主代理收口波, 2026-12-12)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   OccurrenceEditor.kt:192-205 — 单次课节次用 IntRangeSlider(双头+幽灵基线), 非单头 Slider;
//   IntRangeSlider.kt:70 hasTwoStops = maxValue >= minValue + 1 (单档退化静态读数);
//   IntRangeSlider.kt:99-107 GlassRangeSlider(value=displayStart..displayEnd, steps=max-min-1);
//   ScheduleDisplayScreen.kt:73/85/97 非玻璃 onValueChange = (it*20).toInt()/20f 截断量化,
//     onFinished 落库同量化; :138/149/160 dp 档 roundToInt。
// 红绿: PARITY_SRC_DIR 指向 git show HEAD 导出树时 1/2/3 红 (HEAD 无共享组件/单头滑杆/无量化),
// 工作树全绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.PARITY_SRC_DIR ?? harmonyRoot.pathname.replace(/\/$/, '');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const exists = (p) => fs.existsSync(path.join(ROOT, p));

test('IntRangeSlider 为共享导出组件 (AddCoursePage 与 OccurrenceEditorSheet 共用)', () => {
  assert.ok(exists('entry/src/main/ets/components/IntRangeSlider.ets'),
    '共享组件文件缺失 (Android ui/component/IntRangeSlider.kt 是公共组件)');
  const comp = read('entry/src/main/ets/components/IntRangeSlider.ets');
  assert.match(comp, /export struct IntRangeSlider/, '必须导出');
  const occ = read('entry/src/main/ets/components/OccurrenceEditorSheet.ets');
  assert.match(occ, /import \{ IntRangeSlider \} from '\.\/IntRangeSlider'/, 'OccurrenceEditorSheet 必须引用共享组件');
  assert.match(occ, /IntRangeSlider\(\{/, '单次课节次必须用双头 IntRangeSlider (OccurrenceEditor.kt:192)');
  assert.match(occ, /initialStart: this\.ghostBaseline\[0\]/, '幽灵基线 = 打开弹层时原始区间 (kt:202-203)');
  assert.match(occ, /initialEnd: this\.ghostBaseline\[0\] \+ this\.ghostBaseline\[1\] - 1/, 'initialEnd = start+step-1');
  // 单头 Slider 旧实现必须移除 (NodeRowInner 内)
  const nodeRow = occ.slice(occ.indexOf('NodeRowInner'));
  const nodeRowBody = nodeRow.slice(0, nodeRow.indexOf('} else {'));
  assert.ok(!/(?<![A-Za-z])Slider\(\{/.test(nodeRowBody), 'NodeRowInner 标准域不得再用单头 Slider');
});

test('IntRangeSlider 单档退化: hasTwoStops = max >= min + 1 才画轨道', () => {
  const comp = read('entry/src/main/ets/components/IntRangeSlider.ets');
  assert.match(comp, /if \(this\.maxValue >= this\.minValue \+ 1\)/,
    '单档 (max<=min) 必须退化静态读数 (IntRangeSlider.kt:70)');
});

test('ScheduleDisplayPage 缩放系按 0.05 取最近档位 (双精度截断会把 1.15 存成 1.10)', () => {
  const page = read('entry/src/main/ets/pages/ScheduleDisplayPage.ets');
  for (const fn of ['moveGridScale', 'commitGridScale', 'moveWeekScale', 'commitWeekScale',
    'moveCornerRatio', 'commitCornerRatio']) {
    const body = page.slice(page.indexOf(`private ${fn}(`));
    const fnBody = body.slice(0, body.indexOf('\n  }'));
    assert.ok(fnBody.includes('Math.round(v * 20) / 20'),
      `${fn} 必须取最近的 1/20 档位`);
  }
  // dp 档保持 roundToInt
  assert.match(page, /private moveConflictStackInset\(v: number\): void \{\s*this\.conflictStackInset = Math\.round\(v\);/,
    'dp 档 roundToInt (kt:138)');
});

test('AddCoursePage 消费共享组件而非页内私有实现', () => {
  const page = read('entry/src/main/ets/pages/AddCoursePage.ets');
  assert.match(page, /import \{ IntRangeSlider \} from '\.\.\/components\/IntRangeSlider'/);
  assert.ok(!page.includes('struct IntRangeSlider'), '页内私有实现必须移除');
});

// ── M3 rc01 字节码实证收口 (2026-12-12 深夜): IntRangeSlider 视觉/手势 1:1 ──
// javap SliderTokens/SliderDefaults/SliderKt/RangeSliderState 结论:
//   TrackHeight=16, ThumbWidth=4, ThumbHeight=44, ThumbTrackGapSize=6,
//   TrackInsideCornerSize=2, StopIndicatorSize=4, TickSize=4;
//   inactiveTrack/activeTick/stop=secondaryContainer, active=primary, thumb=primary;
//   ThumbContent interactions 非空 → width/2 (按压 2×44);
//   RangeSliderLogic.compareOffsets 最近拇指, captureThumb 相对拖动;
//   sliderTapModifier 只有 onPress 无 onTap (轻点不吸附);
//   MaterialSliderGhost: 段 primary@0.25 h16 CornerFull + 两端 4×44 primary@0.40,
//   x=materialSliderGhostX(thumb4, track16); AnimatedVisibility sleepyPopupEnter/Exit。
test('IRS-M3 结构 = Column space4 + Row SpaceBetween(label 可选 + summary labelLarge SemiBold) + 无两端数字读数', () => {
  const comp = read('entry/src/main/ets/components/IntRangeSlider.ets');
  assert.match(comp, /Column\(\{ space: 4 \}\)/);
  assert.match(comp, /@Prop label: string = ''/);
  assert.match(comp, /Blank\(\)/);
  assert.match(comp, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(comp, /\.fontWeight\(600\)/);
  assert.ok(!comp.includes('String(this.internalStart)'), '两端数字读数是凭空多加 (Android 无)');
  assert.ok(!comp.includes('String(this.internalEnd)'), '同上');
  assert.ok(!comp.includes('.fontSize(13)'), '摘要 13sp 非 M3 labelLarge14');
});

test('IRS-M3 轨道/拇指几何 = h16 轨 + gap6 内角2 + 4×44 拇指按压减半 + stop4 圆 + tick4 圆', () => {
  const comp = read('entry/src/main/ets/components/IntRangeSlider.ets');
  assert.match(comp, /const trackH: number = 16/);
  assert.match(comp, /const gap: number = 6/);
  assert.match(comp, /const insideCorner: number = 2/);
  assert.match(comp, /this\.activeThumb === 1 \? 2 : 4/);
  assert.match(comp, /this\.activeThumb === 2 \? 2 : 4/);
  assert.match(comp, /y - 22, startW, 44/);
  assert.match(comp, /palette\.secondaryContainer/);
  assert.match(comp, /materialSliderGhostX\(width, f, steps, 4, trackH\)/);
  assert.match(comp, /arc\(gap, y, 2/);
  assert.match(comp, /arc\(width - gap, y, 2/);
  assert.ok(!comp.includes('lineWidth = 6'), '旧 6dp 线轨非 M3 16dp 色块轨');
  assert.ok(!comp.includes('arc(startX, y, 9'), '旧 9r 圆拇指非 M3 4×44 竖条');
});

test('IRS-M3 手势 = compareOffsets 最近拇指 + captureThumb 相对拖动 + 纵向占优拦 + Up 复位', () => {
  const comp = read('entry/src/main/ets/components/IntRangeSlider.ets');
  assert.match(comp, /export function sliderFrameVeto/);
  assert.match(comp, /Math\.abs\(deltaY\) > Math\.abs\(deltaX\)/);
  // 平局时抓能朝手指方向移动的那一个, 否则两拇指重叠后拖不开
  assert.match(comp, /this\.activeThumb = pickRangeThumb\(startOffset, endOffset, touch\.x\)/);
  assert.match(comp, /return x < startOffset \? 1 : 2;/);
  assert.match(comp, /dragAnchorOffset \+ \(x - this\.dragAnchorX\)/);
  assert.match(comp, /sliderFrameVeto\(dx, dy\)/);
  assert.match(comp, /this\.activeThumb = 0/);
  assert.match(comp, /changedTouches/);
});

test('IRS-M3 幽灵 = materialSliderGhostX 导出纯函数 + 段 h16 primary@40 + 两端 4×44 primary@66 + popup 过渡 + 不吃手势', () => {
  const comp = read('entry/src/main/ets/components/IntRangeSlider.ets');
  assert.match(comp, /export function materialSliderGhostX/);
  assert.match(comp, /Math\.round\(\(trackWidth - 2 \* corner\) \* f\) \+ corner/);
  assert.match(comp, /ghostColor\(palette\.primary, '40'\)/);
  assert.match(comp, /ghostColor\(palette\.primary, '66'\)/);
  assert.match(comp, /sleepyPopupTransition\(\)/);
  assert.match(comp, /hitTestBehavior\(HitTestMode\.None\)/);
  assert.match(comp, /responseRegion\(\{ x: 0, y: -2, width: '100%', height: 48 \}\)/);
  // 纯函数数值断言 (kt materialSliderGhostX 同式): W=340 thumb4 track16 steps15 f=0.5
  // trackWidth=336 corner=8 → round((336-16)*0.5)+8=168 → x=2+168=170
  const m = comp.match(/export function materialSliderGhostX[\s\S]*?\n\}/)[0];
  const fn = new Function('nodeWidth', 'frac', 'steps', 'thumbWidth', 'trackHeight',
    m.replace(/export function materialSliderGhostX\([^)]*\): number \{/, '').replace(/\}$/, '')
      .replace(/: number/g, ''));
  assert.equal(fn(340, 0.5, 15, 4, 16), 170);
  assert.equal(fn(340, 0, 15, 4, 16), 2);
  assert.equal(fn(340, 1, 15, 4, 16), 338);
});

test('IRS 消费端 = AddCoursePage 周范围滑杆 top8 + 应用按钮无外置 margin; 时段标题左距 cardInset space descriptionGap 分组标题样式; ValidationCard/CardSection token 化', () => {
  const page = read('entry/src/main/ets/pages/AddCoursePage.ets');
  const week = page.match(/WeekRangeRow\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(week.length > 0);
  assert.match(week, /\.margin\(\{ top: 8 \}\)/);
  assert.doesNotMatch(week, /\.margin\(\{ top: 10 \}\)/);
  assert.match(page, /Column\(\{ space: SettingsLayout\.descriptionGap \}\) \{\s*Text\(\$r\('app\.string\.meeting_slots'\)\)/);
  assert.match(page, /\.padding\(\{ left: SettingsLayout\.cardInset, right: SettingsLayout\.cardInset \}\)/);
  const vc = page.match(/ValidationCard\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(vc, /SettingsLayout\.cardTitleStyle\.fontSize/);
  assert.match(vc, /SleepyTypography\.bodySmall\.fontSize/);
  assert.match(vc, /SleepyTypography\.labelSmall\.fontSize/);
  assert.match(vc, /DOCK_THEME_LIQUID_GLASS \? 26 : SleepyShapes\.large/);
  const cs = page.match(/CardSection\(kind: number, title: Resource, subtitle: Resource\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(cs, /SettingsLayout\.cardTitleStyle\.fontSize/);
  assert.match(cs, /SettingsLayout\.descriptionStyle\.fontSize/);
  assert.match(cs, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
});

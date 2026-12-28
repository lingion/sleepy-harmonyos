// ConflictCards / ConflictDetailReport ↔ Android 冲突域契约 (2026-12-13)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   ui/component/ConflictCard.kt (1253L):
//     kt:143-146 conflictBorderColor (Compose luminance + lerp alpha 参与);
//     kt:149 foldFlapColor = lerp(topColor, Black, 0.28);
//     kt:439 onCourseLongClick 贯穿卡/Mark/flap/徽标; kt:518-521 chooseOccurrence;
//     kt:551-556 courseColorOf 灰显 = copy(alpha=Alpha.inactive=0.6), flap/虚线同色;
//     kt:1082-1083 effectiveBg/effectiveFg 灰显 0.6; kt:1098-1104 padding2 + border(灰后色) + padding4;
//     kt:1108-1121 课名 labelSmall.copy(10sp/13sp, SemiBold) 无副行居中;
//     kt:1126-1152 有副行 = Column SpaceBetween + 名字 Box weight(1f) 居中 + micro(9/11) alpha0.8;
//     kt:1164-1194 ConflictBadge = clip50% + background(surface), 无描边;
//     kt:1196-1253 ConflictCoursePickerDialog = M3 AlertDialog, 行 small8/v10h8/space8/max360,
//       Check 只标层代表 tint=primary; kt:1000-1022 onPick N≥3 分流 onPickFromBadge(target)。
//   ui/screen/edit/OccurrenceSaveDialogs.kt:
//     kt:95 confirmConflicts destructive=true; kt:100-124 Host = AlertDialog + 正文 max300 滚动
//       + Spacer16 + DialogActionButtons(confirm=save_anyway destructive, dismiss=go_back)。
//   Theme.kt:386 highContent=0.8; :395 inactive=0.6; :356 micro()=9sp/11sp。
// 红绿: CONFLICT_PARITY_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-sheets2) 时红,
// 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.CONFLICT_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const cards = read('entry/src/main/ets/components/ConflictCards.ets');
const report = read('entry/src/main/ets/components/ConflictDetailReport.ets');
const gridCardText = read('entry/src/main/ets/components/GridCardTextView.ets');
const cardViewStart = cards.indexOf('struct ConflictCourseCardView');
const cardView = cards.slice(cardViewStart, cards.indexOf('struct ConflictFlapCanvas'));
const picker = cards.slice(cards.indexOf('export struct ConflictCoursePickerSheet'));
const reportSheet = report.slice(report.indexOf('export struct ConflictReportSheet'));

test('C1 灰显 = bg/fg 各自 alpha 0.6 色域, 整卡 opacity 删除 (kt:1082-1083, Theme.kt:395)', () => {
  assert.match(cardView, /greyedBackground\(this\.bgHex, this\.isGrey\)/);
  assert.match(cardView, /greyedForeground\(this\.fgHex, this\.isGrey\)/);
  assert.ok(!/\.opacity\(this\.isGrey/.test(cardView), 'whole-card opacity dims the border too — not Android');
  assert.match(cardView, /backgroundColor\(this\.bgEffective\(\)\)/);
});

test('C2 描边由灰后色派生 (kt:1102 border(conflictBorderColor(effectiveBg)))', () => {
  assert.match(cardView, /border\(\{ width: CARD_BORDER_DP, color: conflictBorderColor\(this\.bgEffective\(\)\) \}\)/);
});

test('C3 课名 10sp/13sp SemiBold; 副行 micro 9/11 + alpha0.8 色域 (kt:1113-1116, :1145-1148, Theme.kt:356/386); ' +
  '932c0c43c/#576 起课名/副行文字与冲突簇卡片共用 GridCardTextView', () => {
  // 文字渲染已随 932c0c43c/#576(卡片文字可调字号/行数/位置)下沉到普通卡片与冲突簇卡片共用的
  // GridCardTextView(字号在安卓 10sp/13sp、9sp/11sp 基准上叠乘 GridCardTextSpec.scale), 不再是
  // ConflictCourseCardView 自己的 Text() 字面量; alpha0.8 仍在 ConflictCards 侧按原设计焊进色值
  // (而非组件 opacity 修饰符, 冲突卡片灰显/描边派生链不能再叠一层透明度)。
  assert.match(cardView, /GridCardTextView\(\{/, '课名/副行渲染必须走共享组件 GridCardTextView');
  assert.match(cardView, /subColor: withAlpha\(this\.fgEffective\(\), 0\.8\)/);
  assert.match(cardView, /subOpacity: 1/, 'alpha 已焊进 subColor, 组件级 opacity 必须关闭');
  assert.match(gridCardText, /10 \* this\.nameScale \* this\.gridScale/);
  assert.match(gridCardText, /13 \* this\.nameScale \* this\.gridScale/);
  assert.match(gridCardText, /9 \* this\.subScale \* this\.gridScale/);
  assert.match(gridCardText, /11 \* this\.subScale \* this\.gridScale/);
  assert.match(gridCardText, /\.fontWeight\(600\)/);
});

test('C4 有副行/无副行的两段位置统一由 GridCardTextLayout.tops 解出 (对应安卓 kt:1108-1152 的两种排布); ' +
  '冲突卡片把 GridCardTextSpec 的行数/位置真正传进去', () => {
  // 2026-12-28 走查修复: nameLines/subLines 必须是 spec.maxLines 原始设置(安卓
  // Text(maxLines = spec.maxLines) 同口径), 不能是本端预先按 estimatedLines/linesThatFit
  // 算好的"能放几行"上限 — 那样会把上限误当实际行数喂给高度计算(课程名从居中跳到卡片顶端),
  // 真实行数现在由 GridCardTextView 自己对测量结果收口(见 grid-card-text-layout.test.mjs
  // 的 resolveMeasuredHeights)。
  assert.match(cardView, /nameLines: this\.gridCardTextSpec\(\)\.name\.maxLines/, 'nameLines 必须是原始 maxLines 设置, 不是预估的"能放几行"');
  assert.match(cardView, /subLines: this\.gridCardTextSpec\(\)\.sub\.maxLines/, 'subLines 必须是原始 maxLines 设置, 不是预估的"能放几行"');
  assert.ok(!/estimatedLines\(|linesThatFit\(/.test(cardView), '冲突卡片不应再用行数估算喂高度计算');
  assert.match(cardView, /innerW: this\.innerW\(\)/, 'GridCardTextView 需要真实宽度做文字测量, 不能只给高度');
  assert.match(cardView, /nameX: this\.gridCardTextSpec\(\)\.name\.x/);
  assert.match(cardView, /nameY: this\.gridCardTextSpec\(\)\.name\.y/);
  assert.match(cardView, /subX: this\.gridCardTextSpec\(\)\.sub\.x/);
  assert.match(cardView, /subY: this\.gridCardTextSpec\(\)\.sub\.y/);
  assert.match(cardView, /middleNameAlign: this\.subText === '' \? TextAlign\.Center : TextAlign\.Start/,
    '安卓 ConflictCard.kt:1122 有副行时课程名换行后一直左对齐(middleNameAlign=Start), 本端此前遗漏');
  // 2026-12-28 走查修复: tops() 的高度入参从未缩放的 this.innerH 改成已乘 gridScale 的
  // innerHScaled(与渲染时实际生效的字号/行高同一套单位, 见 GridCardTextView.ets 文件头
  // "测量必须用渲染时实际生效的字号..." 一段), 不再是另一套布局, 只是单位换算。
  assert.match(gridCardText, /tops\(innerHScaled, hs\.name, hs\.sub, this\.nameY, hasSub \? this\.subY : 1\)/,
    '无副行时退化为安卓 subY=1f 的同一条路径, 不是另一套布局');
  assert.ok(!/Blank\(\)/.test(cardView.slice(cardView.indexOf('build()'))), 'Blank spacers must not come back');
});

test('C5 颜色派生 = Compose luminance(gamma 线性) + alpha 参与 lerp (kt:143-149)', () => {
  assert.match(cards, /0\.2126 \* linearChannel/);
  assert.match(cards, /0\.7152 \* linearChannel/);
  assert.match(cards, /0\.0722 \* linearChannel/);
  assert.match(cards, /Math\.pow\(\(c \+ 0\.055\) \/ 1\.055, 2\.4\)/);
  assert.ok(!/0\.299/.test(cards), 'BT.601 luma is not Compose luminance');
  assert.match(cards, /lerpArgbTo\(argb, isLight \? 0 : 255, t\)/);
  assert.match(cards, /lerpArgbTo\(argb, 0, 0\.28\)/);
});

test('C6 flap/虚线取色含灰显 courseColorOf, Canvas 用 rgba (kt:551-556, :893, :946)', () => {
  assert.match(cards, /private courseColorOf\(course: CourseEntity\): string \{\s*\n\s*return greyedBackground\(this\.courseBgOf\(course\), this\.isGrey\);/);
  assert.match(cards, /foldFlapColor\(this\.courseColorOf\(host\)\)/);
  assert.match(cards, /conflictBorderColor\(this\.courseColorOf\(item\.course\)\)/);
  assert.match(cards, /hexToRgba\(/);
});

test('C7 N 徽标无描边, 只 clip50%+surface (kt:1176-1181)', () => {
  const badge = cards.slice(cards.indexOf('if (this.showBadge())'));
  const block = badge.slice(0, badge.indexOf('ForEach') >= 0 ? badge.indexOf('ForEach') : badge.length);
  const badgeBlock = cards.match(/if \(this\.showBadge\(\)\) \{[\s\S]*?\.onClick\(\(\): void => \{ this\.fireBadgeClick\(\); \}\)[\s\S]*?\n          \}/)?.[0] ?? '';
  assert.ok(badgeBlock.length > 0);
  assert.ok(!badgeBlock.includes('.border('), 'Android ConflictBadge has no outlineVariant border');
  assert.match(badgeBlock, /\.backgroundColor\(colors\(this\.isDark\)\.surface\)/);
  assert.match(badgeBlock, /\.borderRadius\(50\)/);
  void block;
});

test('C8 长按通道双出口: 真卡 = onCourseLongClick(course); Mark/flap/徽标 = chooseOccurrence (kt:439/522-524/700/747/772/830/847/872/939/984)', () => {
  // kt:522-524 chooseOccurrence 仅在 onCourseLongClick 接线时存在, 置 pickingOccurrence=true 弹选课层;
  // Mark/flap/徽标长按全部走 chooseOccurrence, 不是直接长按顶课 (旧 longPressOfId/badgeLongPress 语义错误)。
  assert.match(cards, /onCourseLongClick\?: \(course: CourseEntity\) => void;/);
  assert.match(cards, /onChooseOccurrence\?: \(\) => void;/);
  assert.match(cards, /private fireLongPress\(course: CourseEntity\): void/);
  assert.match(cards, /private fireChooseOccurrence\(\): void/);
  const choose = cards.slice(cards.indexOf('private fireChooseOccurrence('));
  const chooseBody = choose.slice(0, choose.indexOf('\n  }'));
  assert.match(chooseBody, /this\.onCourseLongClick === null \|\| this\.onCourseLongClick === undefined/);
  assert.match(cards, /LongPressGesture\(\{ fingers: 1, repeat: false, duration: 500 \}\)/);
  assert.match(cards, /onCardLongPress: \(\): void => \{ this\.fireLongPress\(li\.course\); \}/);
  assert.match(cards, /onCardLongPress: \(\): void => \{ this\.fireLongPress\(g\.laid\.course\); \}/);
  assert.match(cards, /\.gesture\(this\.chooseOccurrencePress\(\)\)/);
  assert.ok(!/longPressOfId|badgeLongPress/.test(cards), 'Mark/flap/徽标长按不得直接回调顶课');
  const markHits = cards.slice(cards.indexOf('ForEach(this.markHitItems()'));
  assert.match(markHits.slice(0, markHits.indexOf('ForEach(this.flapItems()')), /chooseOccurrencePress/);
  const flapHits = cards.slice(cards.indexOf('ForEach(this.flapSwitchHits()'));
  assert.match(flapHits.slice(0, flapHits.indexOf('ForEach(this.outlineItems()')), /chooseOccurrencePress/);
  const badge = cards.slice(cards.indexOf('if (this.showBadge())'));
  assert.match(badge.slice(0, badge.indexOf('\n          }')), /chooseOccurrencePress/);
});

test('C9 选课弹窗 = 居中共享弹窗壳: 经典 0x99/High/28/84%/padding24, 液态玻璃走玻璃档 (kt:1197-1204)', () => {
  assert.match(picker, /Stack\(\{ alignContent: Alignment\.Center \}\)/);
  for (const token of ['dialogShellScrim', 'dialogShellWidth', 'dialogShellMaxWidth', 'dialogShellRadius',
    'dialogShellBackground', 'dialogShellBlur']) {
    assert.match(picker, new RegExp(`${token}\\(this\\.dockTheme === DOCK_THEME_LIQUID_GLASS`), token);
  }
  assert.match(picker, /dialogContentPadding\(false\)/);
  assert.doesNotMatch(picker, /\.width\('84%'\)/);
  assert.ok(!picker.includes("topLeft: 24"), 'bottom-sheet shell removed');
  assert.ok(!picker.includes('#40000000'), 'sheet scrim removed');
});

test('C10 弹窗标题 headlineSmall24/32 底16; 无副标题、无确认钮 (kt:1210 title 槽, :1250-1251 双空槽)', () => {
  assert.match(picker, /app\.string\.import_conflicts'\)\)\s*\n\s*\.fontSize\(dialogTitleFontSize\([^\n]*\n\s*\.lineHeight\(dialogTitleLineHeight\(/);
  assert.match(picker, /\.margin\(\{ bottom: dialogTitleGap\(/);
  assert.ok(!picker.includes('cmp_picker_layer_hint'), 'Android picker dialog has no subtitle line');
  assert.ok(!picker.includes('Button('), 'confirmButton={} dismissButton={} — no action buttons');
});

test('C11 弹窗行: small8 / v10h8 / space8 / max360, 无固定行高 (kt:1213-1231)', () => {
  assert.match(picker, /Column\(\{ space: 8 \}\)/);
  assert.match(picker, /borderRadius\(SleepyShapes\.small\)/);
  assert.match(picker, /padding\(\{ left: 8, right: 8, top: 10, bottom: 10 \}\)/);
  assert.match(picker, /constraintSize\(\{ maxHeight: 360 \}\)/);
  assert.ok(!/\.height\(44\)/.test(picker), 'rows have no fixed height in Android');
  assert.ok(!/\.height\(280\)/.test(picker), 'fixed 280 list replaced by heightIn(max 360)');
  assert.ok(!/margin\(\{ top: 4 \}\)/.test(picker), 'spacedBy(8) replaces per-row margin');
});

test('C12 Check 只标层代表且 tint=primary; 行文本 bodyMedium14/20 Medium (kt:1233-1247)', () => {
  assert.match(picker, /private showCheck\(course: CourseEntity\): boolean \{\s*\n\s*return this\.repOf\(course\) === course\.id && this\.isTopLayer\(course\);/);
  assert.match(picker, /if \(this\.showCheck\(course\)\)/);
  assert.match(picker, /\.fillColor\(colors\(this\.isDark\)\.primary\)/);
  assert.ok(!picker.includes('onPrimaryContainer)\n                      )'), 'check tint is primary, not onPrimaryContainer');
  assert.match(picker, /\.fontSize\(14\)\s*\n\s*\.lineHeight\(20\)\s*\n\s*\.fontWeight\(FontWeight\.Medium\)/);
});

test('C13 顶层判定 = 当前轮换序首位 (rotationLayerOrder ?: baseline).first() (kt:492-495, :1003)', () => {
  assert.match(picker, /overrideAwareLayerOrder\(this\.courses, this\.topOverrideId\)/);
  assert.match(picker, /applyLayerRotation\(base, step\)/);
  assert.match(picker, /const order: number\[\] = rot !== null \? rot : this\.baselineOrder\(\);/);
  assert.match(picker, /return order\[0\];/);
});

test('C14 点选分流: N≥3 = onPickFromBadge(基准序位置) 会话轮换; 否则 onPick (kt:1008-1020)', () => {
  assert.match(picker, /onPickFromBadge\?: \(target: number\) => void;/);
  assert.match(picker, /base\.length >= 3 && this\.onPickFromBadge !== null/);
  assert.match(picker, /const target: number = base\.indexOf\(this\.repOf\(course\)\);/);
  assert.match(picker, /if \(target >= 0\) \{\s*\n\s*this\.onPickFromBadge\(target\);/);
});

test('R1 冲突报告双分支: classic M3 居中壳(99/High/28/84%/24/22-28) + glass(320/34/h30v22-4/17-21/16-19/confirm槽) (OccurrenceSaveDialogs.kt:100-124)', () => {
  assert.match(reportSheet, /Stack\(\{ alignContent: Alignment\.Center \}\)/);
  // classic 分支保留 M3 几何
  assert.match(reportSheet, /\.width\('84%'\)/);
  assert.match(reportSheet, /borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.match(reportSheet, /backgroundColor\(colors\(this\.isDark\)\.surfaceContainerHigh\)/);
  assert.match(reportSheet, /\.padding\(24\)/);
  assert.match(reportSheet, /\.fontSize\(dialogTitleFontSize\(false\)\)\s*\.lineHeight\(dialogTitleLineHeight\(false\)\)\s*\.fontWeight\(dialogTitleWeight\(false\)\)/);
  // glass 分支 = GlassAlertDialog native 几何 + confirm 槽
  assert.match(reportSheet, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  assert.match(reportSheet, /dialogShellMaxWidth\(true\)/);
  assert.match(reportSheet, /dialogShellRadius\(true\)/);
  assert.match(reportSheet, /dialogContentPadding\(true\)/);
  assert.match(reportSheet, /dialogTitleFontSize\(true\)/);
  assert.match(reportSheet, /dialogBodyFontSize\(true\)/);
  assert.match(reportSheet, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  assert.match(reportSheet, /Blank\(\)\.height\(16\)/);
  assert.ok(!reportSheet.includes('cmp_conflict_sheet_sub'), 'Android dialog has no subtitle');
  assert.ok(!reportSheet.includes('#40000000'));
});

test('R2 正文 = joinToString("\\n") 单段 bodyMedium14/20, max300 滚动 + Spacer16 (kt:95, :114-118)', () => {
  assert.match(reportSheet, /return lines\.join\('\\n'\);/);
  assert.match(reportSheet, /Text\(this\.messageText\(\)\)\s*\n\s*\.fontSize\(14\)\s*\n\s*\.lineHeight\(20\)/);
  assert.match(reportSheet, /constraintSize\(\{ maxHeight: 300 \}\)/);
  assert.ok(!/ForEach\(this\.details/.test(reportSheet), 'per-item padded rows replaced by single joined Text');
});

test('R3 动作 = DialogActionButtons destructive confirm=save_anyway dismiss=go_back (kt:95, :104-109)', () => {
  assert.match(reportSheet, /DialogActionButtons\(\{/);
  assert.match(reportSheet, /confirmText: this\.getUIContext\(\)\.getHostContext\(\)!\.resourceManager\.getStringSync\(\$r\('app\.string\.conflict_detail_save_anyway'\)\)/);
  assert.match(reportSheet, /dismissText: this\.getUIContext\(\)\.getHostContext\(\)!\.resourceManager\.getStringSync\(\$r\('app\.string\.conflict_detail_go_back'\)\)/);
  assert.match(reportSheet, /destructive: true/);
  assert.ok(!/Button\(\$r\('app\.string\.conflict_detail/.test(reportSheet), 'bare Buttons replaced by DialogActionButtons');
});

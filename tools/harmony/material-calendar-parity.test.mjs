// MaterialCalendarDialog / DatePickerField.openPicker ↔ Android 契约 (2026-12-13)。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2):
//   ui/component/DateTimePickers.kt:434-517 DatePickerField — kt:483 DatePickerDialog;
//     kt:493 确认写回 ISO_LOCAL_DATE(yyyy-MM-dd); kt:498/:505 shape =
//     if (nativeDialogActions) null else SleepyTheme.shapes.medium;
//     kt:499/:510 maxLines = if (nativeDialogActions) Int.MAX_VALUE else 1;
//     kt:506-509 dismiss colors = secondaryContainer/onSecondaryContainer。
//   ui/component/DateTimePickers.kt:266-433 GlassDate* 自绘玻璃日历 —
//     kt:275 导航 Row height56 h12 + TextButton(monthLabel)+ArrowDropDown;
//     kt:300 body Box height336; kt:329-388 GlassDateMonth 星期行48 + 6行×48,
//     kt:374 日期格 size(40) CircleShape, kt:376 今天 BorderStroke(1.dp);
//     kt:390-433 GlassDateYears — kt:399 GridCells.Fixed(3), kt:400 height335 h12,
//     kt:401 spacedBy(16)+SpaceEvenly, kt:419 pill size(72,36), kt:421 当前年 BorderStroke(1.dp)。
//   ui/component/liquidglass/GlassOverlays.kt:284-345 GlassDatePickerDialog —
//     kt:304 carrierShape = FlClashGlassShape(34f); kt:334 widthIn(max = 360.dp)
//     (日历特例, 不是通用壳的 320); kt:336-338 NativeGlassAlertActionGroup 壳底动作组。
// M3 rc01 字节码 (javap -p -c, /tmp/parity/m3rc/tpcls, 导出快照 /tmp/parity/*.javap.txt):
//   DatePickerKt.javap.txt:5953/:5965 Month 日期格 size-VpY3zN4(40,40);
//   :8986 getRecommendedSizeForAccessibility=48; :5554/:5565 月网格 requiredHeight(6×48−divider),
//   :11134/:11156 星期行 requiredHeight(7×48−divider) h12; :8997 getMonthYearHeight=56;
//   :9008 getDatePickerHorizontalPadding=12; :9024 getYearsVerticalPadding=16;
//   :12770/:12782 YearPicker pill requiredSize(72,36); :7039/:7745 getCornerFull(胶囊);
//   :13059-13062 YearPicker GridCells$Fixed(3); :7096/:7659 BorderStroke(1dp);
//   :488 DatePickerHeader getHeadlineLarge(32/40), :497 header minHeight 120;
//   :3882 DatePickerTitle getLabelLarge(14/20 Medium, 不是 labelMedium12);
//   :4526 WeekDays getBodyLarge(16/24, 不是 bodySmall12); :4238/:7346 日期/年文字 bodyLarge;
//   :10337 DisplayModeToggleButton Icons.Filled.Edit; :13884/:13906 KeyboardArrowLeft/Right;
//   :14018 ArrowDropDown; :14412-14470 static{} TitlePadding(24,16,12,0)/HeadlinePadding(24,0,12,12)/
//   ModeTogglePadding(0,12,0,12); :4477 CalendarModel.getFirstDayOfWeek (Locale WeekFields)。
//   DatePickerDefaults.javap.txt:323 containerColor=SurfaceContainerHigh; :332/:341 title/headline=
//   OnSurfaceVariant; :350 weekday=OnSurface; :455/:464 dayContent=OnSurface; :480/:489 selectedDayContent=
//   OnPrimary; :430/:439 selectedDayContainer=Primary; :505-539 todayContent/todayDateBorder=Primary;
//   :566 divider=OutlineVariant; :1650-1668 getShape=CornerExtraLarge(28); :1740/:1741 YearRange 1900..2100;
//   :654/:660/:666 dateFormatter 默认骨架 yMMMM / yMMMd / yMMMMEEEEd。
//   DatePickerDialog.javap.txt:1731/:1745 requiredWidth(360)+heightIn(max=568);
//   :368/:379 DialogButtonsMainAxisSpacing/CrossAxisSpacing=8; :1809-1832 DialogButtonsPadding(0,0,6,8)。
// 首日OfWeek 真值: JDK CLDR zh_CN/en_US 均为 SUNDAY (java -Djava.locale.providers=CLDR W 实测),
//   任务口径"中文环境周一开头"不成立; 鸿蒙以 i18n.System.getFirstDayOfWeek (API18 系统设置,
//   MON=1..SUN=7) 为真源, i18n.getCalendar(locale).getFirstDayOfWeek (1=周日..7=周六) 兜底。
// 红绿: MATERIAL_CALENDAR_PARITY_ROOT 指向 git show HEAD 导出树
// (/tmp/parity/redcheck-calendar) 时红 — HEAD 版 DatePickerField 用系统 DatePickerDialog.show
// 且无 MaterialCalendarDialog; 工作树绿。共享件 (GlassDialogShell/DialogActionButtons/Theme/资源)
// 恒读工作树 readShared。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.MATERIAL_CALENDAR_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const readShared = (p) => fs.readFileSync(path.join(repoRoot, p), 'utf8');
const existsIn = (p) => fs.existsSync(path.join(ROOT, p));
const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', androidRoot, 'show', `${revision}:${p}`], { encoding: 'utf8' });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';
const KT_DTP = 'app/src/main/java/com/lingion/sleepy/ui/component/DateTimePickers.kt';
/** 安卓 DatePickerField 函数段 */
const ktDateField = () => {
  const src = kt(KT_DTP);
  const i = src.indexOf('fun DatePickerField(');
  const j = src.indexOf('fun TimePickerField(');
  assert.ok(i >= 0 && j > i, 'DatePickerField slice');
  return src.slice(i, j);
};
const KT_GLASS = 'app/src/main/java/com/lingion/sleepy/ui/component/liquidglass/GlassOverlays.kt';

const CAL_PATH = 'entry/src/main/ets/components/MaterialCalendarDialog.ets';
const dp = read('entry/src/main/ets/components/DateTimePickers.ets');
const cal = existsIn(CAL_PATH) ? read(CAL_PATH) : '';
const shell = readShared('entry/src/main/ets/components/GlassDialogShell.ets');

// DatePickerField 段 = 文件头到 TimePickerField 之前 (TimePickerField 主代理独占, 本测试只锁日期段)
const dpField = dp.slice(0, dp.indexOf('export struct TimePickerField'));

// ─────────────────────────── Android kt 真源 ───────────────────────────

test('MCK1 DatePickerField: DatePickerDialog + 确认按 UTC 换算后写回 ISO_LOCAL_DATE (yyyy-MM-dd)', () => {
  const field = ktDateField();
  assert.match(field, /DatePickerDialog\(/);
  assert.match(field, /atZone\(ZoneOffset\.UTC\)\.toLocalDate\(\)\s*onValueChange\(date\.format\(DateTimeFormatter\.ISO_LOCAL_DATE\)\)/);
});

test('MCK2 动作键走 DialogActionButtons: 经典按钮形状取全局按钮档 (large16), 文案 ok/cancel, 无选中时确认禁用', () => {
  const field = ktDateField();
  assert.match(field, /DialogActionButtons\(/);
  assert.doesNotMatch(field, /TextButton\(|FilledTonalButton\(/);
  assert.match(kt(`${KT_UI}/component/DialogActionButtons.kt`), /SleepyTheme\.Buttons\.shape/);
  assert.match(kt(`${KT_UI}/theme/Theme.kt`), /val shape: CornerBasedShape\s*get\(\) = SleepyShapes\.large/);
  // 经典按钮单行: 共享 BlockButton 仅 growWithContent 时放开行数, 日期弹窗不开启
  assert.match(kt(`${KT_UI}/component/DialogActionButtons.kt`), /maxLines = if \(growWithContent\) Int\.MAX_VALUE else 1/);
  assert.doesNotMatch(field, /growWithContent/);
  assert.match(field, /confirmText = stringResource\(R\.string\.ok\)/);
  assert.match(field, /dismissText = stringResource\(R\.string\.cancel\)/);
  assert.match(field, /confirmEnabled = datePickerState\.selectedDateMillis != null/);
  assert.match(field, /it\.year in DatePickerDefaults\.YearRange/);
});

test('MCK3 取消键配色 secondaryContainer/onSecondaryContainer (共享组件); 经典动作组水平内缩 12', () => {
  const field = ktDateField();
  assert.match(field, /DialogActionButtons\([\s\S]*?dismissText = stringResource\(R\.string\.cancel\)/);
  const buttons = kt(`${KT_UI}/component/DialogActionButtons.kt`);
  assert.match(buttons, /secondaryContainer/);
  assert.match(buttons, /onSecondaryContainer/);
  assert.match(readShared('entry/src/main/ets/components/DialogActionButtons.ets'),
    /container: colors\(this\.isDark\)\.secondaryContainer,\s*content: colors\(this\.isDark\)\.onSecondaryContainer/);
  assert.match(field, /modifier = if \(nativeActions\) Modifier else Modifier\.padding\(horizontal = 12\.dp\)/);
});

test('MCK4 GlassOverlays kt:304 FlClashGlassShape(34f) + kt:334 widthIn(max=360) + kt:336-338 NativeGlassAlertActionGroup', () => {
  const lines = kt(KT_GLASS).split('\n');
  assert.match(lines[303], /val carrierShape = FlClashGlassShape\(34f\)/);
  assert.match(lines[333], /widthIn\(max = 360\.dp\)\.fillMaxWidth\(\)/);
  assert.match(lines.slice(335, 338).join('\n'), /NativeGlassAlertActionGroup\(/);
});

test('MCK5 GlassDate* 几何真值 (导航56h12 / body336 / 格40 / 今天1dp / Fixed3+335h12+16 / pill72×36 / 当前年1dp)', () => {
  const src = kt(KT_DTP);
  const slice = (from, to) => {
    const i = src.indexOf(from);
    const j = src.indexOf(to);
    assert.ok(i >= 0 && j > i, `slice ${from}`);
    return src.slice(i, j);
  };
  const calendarKt = slice('private fun GlassDateCalendar(', 'private fun GlassDateMonth(');
  const month = slice('private fun GlassDateMonth(', 'private fun GlassDateYears(');
  const years = slice('private fun GlassDateYears(', 'fun DatePickerField(');
  assert.match(calendarKt, /height\(56\.dp\)\.padding\(horizontal = 12\.dp\)/);
  assert.match(calendarKt, /height\(336\.dp\)/);
  assert.match(month, /Modifier\.size\(40\.dp\)/);
  assert.match(month, /date == today && !selected\) BorderStroke\(1\.dp, colors\.todayDateBorderColor\)/);
  // 非本月不渲染
  assert.match(month, /if \(dateNumber in 1\.\.month\.lengthOfMonth\(\)\)/);
  assert.match(years, /GridCells\.Fixed\(3\)/);
  assert.match(years, /height\(335\.dp\)\.padding\(horizontal = 12\.dp\)/);
  assert.match(years, /spacedBy\(16\.dp\).*SpaceEvenly/);
  assert.match(years, /size\(width = 72\.dp, height = 36\.dp\)/);
  assert.match(years, /year == currentYear && !selected\) BorderStroke\(1\.dp, colors\.todayDateBorderColor\)/);
});

// ─────────────────────────── 鸿蒙实现 ───────────────────────────

test('MC1 DatePickerField.openPicker 移除系统 DatePickerDialog.show, 改 CustomDialogController + MaterialCalendarDialog', () => {
  assert.ok(!dpField.includes('DatePickerDialog.show'), '系统 DatePickerDialog.show 必须从 DatePickerField 移除');
  assert.match(dpField, /new CustomDialogController\(\{/);
  // 2026-12-17 AGC 复审: builder 必须直接是 @CustomDialog 组件调用 (agc-runtime-contract C1) —
  // this.CalendarBuilder() 会在构造控制器时当场执行并得到 undefined, 点日期字段毫无反应
  assert.match(dpField, /builder: MaterialCalendarDialog\(\{/);
  assert.doesNotMatch(dpField, /builder: this\./);
  assert.match(dpField, /customStyle: true/);
  assert.match(dpField, /alignment: DialogAlignment\.Center/);
  assert.match(dpField, /autoCancel: true/);
  assert.match(dpField, /MaterialCalendarDialog\(\{/);
  assert.match(dpField, /import \{ MaterialCalendarDialog \} from '\.\/MaterialCalendarDialog';/);
  // TimePickerField 已换自绘 MaterialTimePickerDialog (material-timepicker-parity 主责)
  const tp = dp.slice(dp.indexOf('export struct TimePickerField'));
  assert.ok(!tp.includes('TimePickerDialog.show'), 'TimePickerField 系统弹窗必须移除');
  assert.match(tp, /MaterialTimePickerDialog\(\{/);
});

test('MC2 自绘日历存在: 双分支壳复用 GlassDialogShell helper, glass maxWidth=360 日历特例 (不是 320), classic r28 宽 84%', () => {
  assert.ok(cal.length > 0, 'MaterialCalendarDialog.ets 必须存在');
  assert.match(cal, /export function calendarShellMaxWidth\(\): number \{\s*return 360;\s*\}/);
  assert.match(cal, /constraintSize\(\{ maxWidth: calendarShellMaxWidth\(\), maxHeight: 568 \}\)/);
  assert.match(cal, /dialogShellRadius\(this\.glass\(\)\)/);
  assert.match(cal, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  assert.match(cal, /dialogShellBackground\(this\.glass\(\), this\.isDark\)/);
  assert.match(cal, /dialogShellBlur\(this\.glass\(\)\)/);
  assert.match(cal, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(cal, /\.width\(dialogShellWidth\(false\)\)/);
  assert.ok(!/maxWidth: 320/.test(cal), '日历 glass 壳 360, 不是通用 320');
  // helper 真值: glass r34/scrim 0.2|0.48/classic #99000000/surfaceContainerHigh/COMPONENT_THICK
  assert.match(shell, /return glass \? 34 : 28;/);
  assert.match(shell, /withAlpha\('#000000', isDark \? 0\.48 : 0\.2\)/);
  assert.match(shell, /return '#99000000';/);
  assert.match(shell, /return glass \? Color\.Transparent : colors\(isDark\)\.surfaceContainerHigh;/);
  assert.match(shell, /return glass \? BlurStyle\.COMPONENT_THICK : BlurStyle\.NONE;/);
});

test('MC3 头部: title labelLarge 14/20 Medium onSurfaceVariant (kt:3882 字节码, 不是任务口径 labelMedium12) + headlineLarge 32/40 + min120 + TitlePadding(24,16,12) / HeadlinePadding(24,0,12,12) + divider outlineVariant', () => {
  assert.match(cal, /fontSize\(SleepyTypography\.labelLarge\.fontSize\)/);
  assert.match(cal, /lineHeight\(SleepyTypography\.labelLarge\.lineHeight\)/);
  assert.match(cal, /fontSize\(SleepyTypography\.headlineLarge\.fontSize\)/);
  assert.match(cal, /lineHeight\(SleepyTypography\.headlineLarge\.lineHeight\)/);
  assert.match(cal, /constraintSize\(\{ minHeight: 120 \}\)/);
  assert.match(cal, /padding\(\{ left: 24, right: 12, top: 16 \}\)/);
  assert.match(cal, /padding\(\{ left: 24, right: 12, bottom: 12 \}\)/);
  assert.match(cal, /app\.string\.select_date/);
  // title/headline 均 onSurfaceVariant (DatePickerDefaults :332/:341)
  const title = cal.indexOf("Text($r('app.string.select_date'))");
  assert.match(cal.slice(title, title + 400), /fontColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
  const headline = cal.indexOf('Text(this.headlineText())');
  assert.ok(headline > 0);
  assert.match(cal.slice(headline, headline + 500), /fontColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
  assert.match(cal, /Divider\(\)[\s\S]{0,120}color\(colors\(this\.isDark\)\.outlineVariant\)/);
});

test('MC4 格式化骨架: yMMMd headline (month short/day numeric/weekday short) + yMMMM 月份文本 + yMMMMEEEEd 无障碍 (DatePickerDefaults :654/:660/:666)', () => {
  assert.match(cal, /month: 'short', day: 'numeric', weekday: 'short'/);
  assert.match(cal, /year: 'numeric', month: 'long'/);
  assert.match(cal, /year: 'numeric', month: 'long', day: 'numeric', weekday: 'long'/);
  assert.match(cal, /new intl\.DateTimeFormat\(/);
  // 无选中时 headline 回退 select_date 资源 (M3 DatePickerHeadline null 分支)
  assert.match(cal, /if \(this\.selY < 0\) \{/);
});

test('MC5 月导航: 行 56 h12 + TextButton(monthLabel labelLarge + ArrowDropDown 旋转180) + 左右 chevron 48 触达盒 + mode toggle ic_edit/ic_calendar_month (字节码 :8997/:13884/:13906/:14018/:10337)', () => {
  assert.match(cal, /\.height\(56\)/);
  assert.match(cal, /padding\(\{ left: 12, right: 12 \}\)/);
  assert.match(cal, /ic_chevron_down/);
  assert.match(cal, /rotate\(\{ angle: this\.yearsVisible \? 180 : 0 \}\)/);
  assert.match(cal, /ic_chevron_left/);
  assert.match(cal, /ic_chevron_right/);
  const boxes = cal.match(/\.width\(48\)\.height\(48\)/g) ?? [];
  assert.ok(boxes.length >= 3, '左右月箭头 + mode toggle 至少 3 个 48 触达盒');
  assert.match(cal, /ic_edit/);
  assert.match(cal, /ic_calendar_month/);
  // 月份文本 = TextButton 继承 labelLarge (javap MonthsNavigation Text style=null → ButtonDefaults labelLarge)
  const label = cal.indexOf('this.monthLabel()');
  assert.ok(label > 0);
  assert.match(cal.slice(label, label + 400), /fontSize\(SleepyTypography\.labelLarge\.fontSize\)/);
  assert.match(cal.slice(label, label + 400), /fontColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
});

test('MC6 星期标签: bodyLarge 16/24 (字节码 :4526, 不是任务口径 bodySmall12) + weekdayContentColor=onSurface (:350) + 行48 + 首日OfWeek 走 i18n 系统设置/Calendar 兜底', () => {
  const wd = cal.indexOf('private weekdayLabel(');
  assert.ok(wd > 0);
  const block = cal.slice(wd, wd + 1600);
  // NARROW_STANDALONE 短名走已有 day_short_1..7 资源 (周一=1..周日=7), 不新增键;
  // 无障碍全名走 sw_day_names_full (周日=0..周六=6)
  assert.match(block, /day_short_/);
  assert.match(block, /sw_day_names_full/);
  const row = cal.indexOf('Text(this.weekdayLabel(');
  assert.ok(row > 0);
  const rowBlock = cal.slice(row, row + 900);
  assert.match(rowBlock, /fontSize\(SleepyTypography\.bodyLarge\.fontSize\)/);
  assert.match(rowBlock, /fontColor\(colors\(this\.isDark\)\.onSurface\)/);
  assert.match(cal, /firstDayOfWeekIndex\(\)/);
  assert.match(cal, /i18n\.System\.getFirstDayOfWeek\(\)/);
  assert.match(cal, /i18n\.getCalendar\(this\.localeTag\(\), 'gregory'\)\.getFirstDayOfWeek\(\)/);
  // WeekDay MON=1..SUN=7 → JS getDay (0=周日): (v % 7)
  assert.match(cal, /return v % 7;/);
});

test('MC7 日期网格: 6 行 ×48 (requiredHeight 6×48−divider) + 格 40×40 圆底 + 选中 primary/onPrimary + 今天 1dp primary 描边 + 非本月不渲染 + 数字 bodyLarge', () => {
  assert.match(cal, /constraintSize\(\{ minHeight: 287 \}\)/);
  assert.match(cal, /\.height\(48\)/);
  assert.match(cal, /\.width\(40\)\.height\(40\)/);
  assert.match(cal, /\.borderRadius\(20\)/);
  assert.match(cal, /colors\(this\.isDark\)\.primary : Color\.Transparent/);
  assert.match(cal, /colors\(this\.isDark\)\.onPrimary/);
  assert.match(cal, /\{ width: 1, color: colors\(this\.isDark\)\.primary \}/);
  assert.match(cal, /if \(n >= 1 && n <= this\.daysInMonth\(\)\) \{/);
  assert.match(cal, /fontSize\(SleepyTypography\.bodyLarge\.fontSize\)/);
  // dayContentColor=onSurface (:455), todayContentColor=primary (:505)
  const fg = cal.indexOf('private dayFg(');
  assert.ok(fg > 0);
  const block = cal.slice(fg, fg + 700);
  assert.match(block, /onPrimary/);
  assert.match(block, /\.primary;/);
  assert.match(block, /\.onSurface;/);
});

test('MC8 年网格: Fixed 3 列 + 335 高 h12 + 行距16 + pill 72×36 胶囊 + 选中 primary/onPrimary + 当前年 1dp 描边 + 范围 1900..2100 + 选年回月历', () => {
  assert.match(cal, /columnsTemplate\('1fr 1fr 1fr'\)/);
  assert.match(cal, /\.height\(335\)/);
  assert.match(cal, /rowsGap\(16\)/);
  assert.match(cal, /\.width\(72\)\.height\(36\)/);
  assert.match(cal, /\.borderRadius\(18\)/);
  assert.match(cal, /CALENDAR_YEAR_MIN: number = 1900;/);
  assert.match(cal, /CALENDAR_YEAR_MAX: number = 2100;/);
  const yfg = cal.indexOf('private yearFg(');
  assert.ok(yfg > 0);
  const block = cal.slice(yfg, yfg + 700);
  assert.match(block, /onPrimary/);
  assert.match(block, /\.primary;/);
  assert.match(block, /\.onSurfaceVariant;/);
  // 选年 → 更新显示月 + 关年网格 (kt GlassDateYears onYear: withYear + yearsVisible=false)
  const pick = cal.indexOf('private pickYear(');
  assert.ok(pick > 0);
  const pickBlock = cal.slice(pick, pick + 500);
  assert.match(pickBlock, /this\.yearsVisible = false;/);
});

test('MC9 动作按钮: 复用 DialogActionButtons ok/cancel 资源键, glass 壳底 confirm 槽 / classic 正文尾 DialogButtonsPadding(0,0,6,8) 叠加水平内缩 12; 无选中时确认禁用', () => {
  assert.match(cal, /import \{ DialogActionButtons \} from '\.\/DialogActionButtons';/);
  const uses = cal.match(/DialogActionButtons\(\{/g) ?? [];
  assert.equal(uses.length, 2, 'glass/classic 各一处');
  assert.match(cal, /app\.string\.ok/);
  assert.match(cal, /app\.string\.cancel/);
  assert.match(cal, /padding\(\{ left: 12, right: 18, bottom: 8 \}\)/);
  assert.equal((cal.match(/confirmEnabled: this\.selY >= 0/g) ?? []).length, 2);
  // 超出年范围的字段值不预选
  assert.match(cal, /parsed\[0\] >= CALENDAR_YEAR_MIN && parsed\[0\] <= CALENDAR_YEAR_MAX/);
  // glass: 动作组在壳底, 内容区不再重复渲染 (NativeGlassAlertActionGroup 语义)
  const glass = cal.indexOf('if (this.glass()) {');
  const classic = cal.indexOf('} else {', glass);
  assert.ok(glass > 0 && classic > glass);
  const glassBlock = cal.slice(glass, classic);
  assert.match(glassBlock, /DialogActionButtons\(\{/);
  assert.match(glassBlock, /\.onClick\(\(\): void => \{\}\)/);
});

test('MC10 确认经 onConfirm(DatePickerResult) → DatePickerField ?? 写回 yyyy-MM-dd → onValueChange; 取消/遮罩=关闭 (kt:487-494 语义)', () => {
  assert.match(cal, /onConfirm\?: \(result: DatePickerResult\) => void;/);
  const confirm = cal.indexOf('private confirmPick()');
  assert.ok(confirm > 0);
  const block = cal.slice(confirm, confirm + 900);
  assert.match(block, /this\.onConfirm\(\{ year: this\.selY, month: this\.selM, day: this\.selD \}\)/);
  assert.match(block, /this\.dismiss\(\);/);
  // 字段侧: onConfirm 沿用系统弹窗 onAccept 语义 (DatePickerResult.month 0-based), ?? + pad2 写回
  assert.match(dpField, /onConfirm: \(result: DatePickerResult\) => \{/);
  const oc = dpField.indexOf('onConfirm: (result: DatePickerResult) => {');
  const ocBlock = dpField.slice(oc, oc + 700);
  assert.match(ocBlock, /const y = result\.year \?\? now\.getFullYear\(\);/);
  assert.match(ocBlock, /const m = \(result\.month \?\? now\.getMonth\(\)\) \+ 1;/);
  assert.match(ocBlock, /const d = result\.day \?\? now\.getDate\(\);/);
  assert.match(ocBlock, /this\.value = `\$\{y\}-\$\{pad2\(m\)\}-\$\{pad2\(d\)\}`;/);
  assert.match(ocBlock, /this\.onValueChange\(this\.value\)/);
  // 遮罩点击 = 取消 (autoCancel 语义), 内容接住点击防穿透
  assert.match(cal, /backgroundColor\(dialogShellScrim\(this\.glass\(\), this\.isDark\)\)/);
  assert.match(cal, /\.onClick\(\(\): void => \{\}\)/);
});

test('MC11 DP4 契约保持: DatePickerField onConfirm 内 ?? 而非 || (month=0 边界); TimePickerField 确认回调 pad2 写回', () => {
  assert.ok(!/result\.(year|month|day) \|\|/.test(dp), '|| swallows month=0 / day=0 boundaries');
  assert.match(dpField, /const y = result\.year \?\? now\.getFullYear\(\);/);
  assert.match(dpField, /const m = \(result\.month \?\? now\.getMonth\(\)\) \+ 1;/);
  assert.match(dpField, /const d = result\.day \?\? now\.getDate\(\);/);
  const tp = dp.slice(dp.indexOf('export struct TimePickerField'));
  // 2026-12-13 时间弹窗换 MaterialTimePickerDialog: onConfirm(hour, minute) 直收数值
  assert.match(tp, /onConfirm: \(hour: number, minute: number\) => \{/);
  assert.match(tp, /this\.value = `\$\{tpPad2\(hour\)\}:\$\{tpPad2\(minute\)\}`;/);
  assert.match(tp, /if \(this\.onValueChange\) this\.onValueChange\(this\.value\);/);
});

test('MC12 ArkTS 形态: 无解构参数/嵌套具名函数; accessibilityText 只收 string|Resource; 主题判定 @StorageProp + DOCK_THEME_LIQUID_GLASS', () => {
  assert.match(cal, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
  assert.match(cal, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  assert.ok(!/\(\{[^)]*\}\s*:\s*/.test(cal), 'destructured parameter');
  const a11y = cal.match(/accessibilityText\(([^)]*)\)/g) ?? [];
  for (const a of a11y) {
    assert.ok(/accessibilityText\((\$r\(|this\.|'|"|getContext|String\()/.test(a), `accessibilityText 只收 string|Resource: ${a}`);
  }
  // 头注释平台差异段如实记录 (系统弹窗 → 自绘; 首日OfWeek 真源; Input 模式差异)
  assert.match(dp, /平台差异/);
  assert.match(dp, /MaterialCalendarDialog/);
  assert.match(cal, /平台差异/);
});

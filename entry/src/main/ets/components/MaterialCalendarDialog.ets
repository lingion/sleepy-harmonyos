/**
 * MaterialCalendarDialog — Material DatePicker 弹窗自绘移植 (替换系统 DatePickerDialog.show)
 *
 * Android 真源 git show github/main (2821323d2):
 *   ui/component/DateTimePickers.kt:483 DatePickerDialog(confirmButton=ok / dismissButton=cancel)
 *     + SleepyDatePicker (kt:158-170: glass → GlassDateEntry 透明容器, 否则 MaterialDatePicker);
 *   GlassDateCalendar kt:266-323: 导航 Row height56 h12, TextButton(monthLabel yMMMM)+Spacer8+
 *     ArrowDropDown(年网格开时旋转180), 右 Spacer(weight1)+左右 IconButton(48 触达盒,
 *     KeyboardArrowLeft/Right); body Box height336;
 *   GlassDateMonth kt:329-388: 星期行 height48 (NARROW_STANDALONE 短名, bodyLarge,
 *     weekdayContentColor), 6 行 ×7 列 height48, 日期格 size(40) CircleShape,
 *     选中 selectedDayContainer/Content, 今天且未选中 BorderStroke(1.dp, todayDateBorderColor),
 *     非本月不渲染 (dateNumber in 1..lengthOfMonth);
 *   GlassDateYears kt:390-433: LazyVerticalGrid GridCells.Fixed(3) height335 h12,
 *     spacedBy(16)+SpaceEvenly, pill size(72,36) CircleShape, 选中 primary/onPrimary,
 *     当前年未选中 BorderStroke(1.dp), 选年 → withYear + 关年网格;
 *   GlassOverlays.kt:304 carrierShape=FlClashGlassShape(34f), :334 widthIn(max=360.dp)
 *     (日历特例, 通用壳是 320), :336-338 NativeGlassAlertActionGroup 壳底动作组。
 *
 * M3 rc01 字节码 (javap -p -c /tmp/parity/m3rc/tpcls, 快照 /tmp/parity/*.javap.txt):
 *   DatePickerKt: 40×40 格 (:5953/:5965); 星期/日期行高 getRecommendedSizeForAccessibility=48
 *     (:8986), 月网格 requiredHeight(6×48−divider) (:5554/:5565), 星期行 requiredHeight(7×48−divider)
 *     (:11134/:11156); 导航行 getMonthYearHeight=56 (:8997); 水平内边距 12 (:9008);
 *     年 pill requiredSize(72,36) (:12770/:12782) + getCornerFull (:7039/:7745);
 *     年网格 GridCells$Fixed(3) (:13059-13062) + getYearsVerticalPadding=16 (:9024);
 *     BorderStroke(1dp) (:7096/:7659); header minHeight120 (:497) + headlineLarge (:488);
 *     DatePickerTitle labelLarge (:3882, 不是 labelMedium); WeekDays/日期/年文字 bodyLarge
 *     (:4526/:4238/:7346, 不是 bodySmall); mode toggle Icons.Filled.Edit (:10337);
 *     TitlePadding(24,16,12,0) / HeadlinePadding(24,0,12,12) / ModeTogglePadding(0,12,0,12)
 *     (static{} :14412-14470); 月导航箭头 KeyboardArrowLeft/Right (:13884/:13906),
 *     ArrowDropDown (:14018)。
 *   DatePickerDefaults: containerColor=surfaceContainerHigh (:323); title/headline/weekday 之外
 *     subhead/navigation/year=onSurfaceVariant (:332/:341/:359/:371/:380); weekday/dayContent=
 *     onSurface (:350/:455/:464); currentYear/todayContent/todayDateBorder/selectedDayContainer/
 *     selectedYearContainer=primary (:396/:430/:439/:505-539); selectedDay/YearContent=onPrimary
 *     (:405/:414/:480/:489); divider=outlineVariant (:566); shape=CornerExtraLarge 28 (:1650-1668);
 *     YearRange 1900..2100 (:1740/:1741); dateFormatter 骨架 yMMMM / yMMMd / yMMMMEEEEd
 *     (:654/:660/:666, DatePickerFormatterImpl.formatDate/formatMonthYear 走 formatWithSkeleton)。
 *   DatePickerDialog: requiredWidth(360)+heightIn(max=568) (:1731/:1745);
 *     DialogButtonsPadding(0,0,6,8) (:1809-1832), 主/交叉轴间距 8 (:368/:379)。
 *
 * 平台差异 (如实记录):
 *   - 首日OfWeek: Android 走 CalendarModel.getFirstDayOfWeek → WeekFields.of(locale)。
 *     JDK CLDR 实测 zh_CN/en_US/zh_TW 均为 SUNDAY (任务口径"中文环境周一开头"不成立)。
 *     鸿蒙以 i18n.System.getFirstDayOfWeek (API18, 系统设置, MON=1..SUN=7) 为真源,
 *     失败回退 i18n.getCalendar(locale,'gregory').getFirstDayOfWeek (1=周日..7=周六)。
 *   - 年切换: Android showModeToggle 的 Edit 图标切的是 DisplayMode.Input (手输文本);
 *     鸿蒙无对位输入弹窗, mode toggle 图标保留 ic_edit/ic_calendar_month, 点击切换年网格
 *     (与月份 TextButton+ArrowDropDown 同语义), Input 手输模式不移植 (字段本体可手输)。
 *   - 月翻页: Android HorizontalPager 滑动 + animateScrollToPage; 鸿蒙用左右箭头逐月切换,
 *     不接滑动手势 (点击语义完整)。
 *   - 年网格滚动定位: LazyVerticalGrid initialFirstVisibleItemIndex=(selectedYear-first-3);
 *     鸿蒙 Grid + Scroller.scrollToIndex 同口径。
 *   - 星期短名: NARROW_STANDALONE 对位已有 day_short_1..7 资源 (六语言), 无障碍全名走
 *     sw_day_names_full; 月份/大字标题走 intl.DateTimeFormat 骨架对位 (yMMMM / yMMMd),
 *     不新增资源键。headline 无选中时回退 select_date (M3 为 m3c_date_picker_no_selection_description)。
 *   - glass 载体透明+COMPONENT_THICK (PillNavigationBar 既有口径), 实时折射/按压 scale 不接。
 */
import { i18n, intl } from '@kit.LocalizationKit';
import { display } from '@kit.ArkUI';
import { colors, SleepyTypography } from '../theme/Theme';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import { DialogActionButtons } from './DialogActionButtons';
import {
  dialogShellBackground,
  dialogShellBlur,
  dialogShellRadius,
  dialogShellScrim,
  dialogShellWidth, dialogShellMaxWidth,
  dialogBlurOptions
} from './GlassDialogShell';

/** 年范围 1900..2100 (DatePickerDefaults static{} :1740/:1741) */
export const CALENDAR_YEAR_MIN: number = 1900;
export const CALENDAR_YEAR_MAX: number = 2100;

/** 日历 glass 壳宽 max360 (GlassOverlays kt:334 widthIn(max=360), 不是通用壳 320) */
export function calendarShellMaxWidth(): number {
  return 360;
}

/** 把 yyyy-MM-dd 解析为 {y,m0,d}; 无效返回 null (m0 = 0-based month) */
function parseYmd(value: string): number[] | null {
  const parts = value.split('-');
  if (parts.length === 3) {
    const y = parseInt(parts[0], 10);
    const m = parseInt(parts[1], 10);
    const d = parseInt(parts[2], 10);
    if (!Number.isNaN(y) && !Number.isNaN(m) && !Number.isNaN(d) && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      return [y, m - 1, d];
    }
  }
  return null;
}

@CustomDialog
export struct MaterialCalendarDialog {
  /** CustomDialogController 注入位 — ets-loader 要求 @CustomDialog 声明该成员; 关闭由调用方持有的控制器完成 */
  controller?: CustomDialogController;
  /** 当前字段值 yyyy-MM-dd; 空/无效 = 无选中 (headline 回退 select_date) */
  @Prop value: string = '';
  @Prop isDark: boolean = false;
  /** 确认 → DatePickerResult (month 0-based, 沿用系统弹窗 onAccept 语义, 调用方 pad2 写回 yyyy-MM-dd); 取消/遮罩 → onDismiss */
  onConfirm?: (result: DatePickerResult) => void;
  onDismiss?: () => void;
  /** 可选日期过滤 (m0 为 0 起算月份); 不传则全部可选。对齐安卓 SelectableDates */
  isSelectable?: (y: number, m0: number, d: number) => boolean;

  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  /** 选中日期 (selY<0 = 无选中) */
  @State private selY: number = -1;
  @State private selM: number = 0;
  @State private selD: number = 1;
  /** 显示月 (kt displayedMonthMillis) */
  @State private viewY: number = 2026;
  @State private viewM: number = 0;
  /** 年网格可见 (kt yearsVisible) */
  @State private yearsVisible: boolean = false;

  private yearScroller: Scroller = new Scroller();
  private today: Date = new Date();

  aboutToAppear(): void {
    const parsed = parseYmd(this.value);
    // 超出年范围的值不预选, 显示月回到今天 (对齐 Android DatePickerDefaults.YearRange 过滤)
    const inRange: boolean = parsed !== null && parsed[0] >= CALENDAR_YEAR_MIN && parsed[0] <= CALENDAR_YEAR_MAX;
    const base = parsed !== null && inRange ? parsed : [this.today.getFullYear(), this.today.getMonth(), this.today.getDate()];
    this.viewY = base[0];
    this.viewM = base[1];
    if (parsed !== null && inRange) {
      this.selY = parsed[0];
      this.selM = parsed[1];
      this.selD = parsed[2];
    }
  }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  /** 本地化标签: App 首选语言 + 系统地区拼 BCP47 (zh-Hans-CN 形态) */
  private localeTag(): string {
    let lang: string = 'zh-Hans';
    let region: string = 'CN';
    try {
      lang = i18n.System.getAppPreferredLanguage();
    } catch (e) {
      lang = 'zh-Hans';
    }
    try {
      region = i18n.System.getSystemRegion();
    } catch (e) {
      region = 'CN';
    }
    // 首选语言可能已带地区 (zh-Hans-CN、en-Latn-US), 再拼一次是无效标签, 会让格式化抛错
    const parts: string[] = lang.split('-');
    const last: string = parts[parts.length - 1];
    if (parts.length > 1 && last.length === 2 || region.length !== 2) {
      return lang;
    }
    return `${lang}-${region}`;
  }

  /** 按应用语言格式化; 标签不被系统接受时退回数字日期, 不让弹窗崩掉 */
  private formatDate(options: intl.DateTimeOptions, date: Date, fallback: string): string {
    try {
      return new intl.DateTimeFormat(this.localeTag(), options).format(date);
    } catch (e) {
      return fallback;
    }
  }

  private isoDate(y: number, m: number, d: number): string {
    return `${y}-${String(m + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
  }

  private selectable(y: number, m: number, d: number): boolean {
    return this.isSelectable === undefined || this.isSelectable(y, m, d);
  }

  /** 屏幕放不下整张日历时, 头部与月历在卡片内滚动, 动作按钮始终可见 */
  private contentMaxHeight(): number {
    let limit: number = 568;
    try {
      const d = display.getDefaultDisplaySync();
      limit = Math.min(limit, d.height / d.densityPixels - 96);
    } catch (e) {
      limit = 568;
    }
    // 动作区: 玻璃为上下各 16 留白加 48 高按钮, 经典为 48 高按钮加底部 8
    return Math.max(limit - (this.glass() ? 80 : 56), 160);
  }

  /**
   * 首日OfWeek → JS getDay 序 (0=周日..6=周六)。
   * 真源 i18n.System.getFirstDayOfWeek (API18 系统设置, MON=1..SUN=7);
   * 回退 i18n.getCalendar(locale).getFirstDayOfWeek (1=周日..7=周六 → v-1)。
   */
  private firstDayOfWeekIndex(): number {
    try {
      const v: number = i18n.System.getFirstDayOfWeek();
      if (v >= 1 && v <= 7) {
        return v % 7;
      }
    } catch (e) {
      // 系统 API 不可用 → Calendar 兜底
    }
    try {
      const v: number = i18n.getCalendar(this.localeTag(), 'gregory').getFirstDayOfWeek();
      if (v >= 1 && v <= 7) {
        return v - 1;
      }
    } catch (e) {
      // 兜底失败 → 周日开头 (JDK CLDR zh/en 默认)
    }
    return 0;
  }

  /** yMMMM 骨架 → 月份文本 (DatePickerDefaults :654) */
  private monthLabel(): string {
    return this.formatDate({ year: 'numeric', month: 'long' }, new Date(this.viewY, this.viewM, 1),
      this.isoDate(this.viewY, this.viewM, 1).substring(0, 7));
  }

  /** yMMMd 骨架 → 大字标题 (DatePickerDefaults :660); 无选中回退 select_date */
  private headlineText(): string | Resource {
    if (this.selY < 0) {
      return $r('app.string.select_date');
    }
    return this.formatDate({ month: 'short', day: 'numeric', weekday: 'short' },
      new Date(this.selY, this.selM, this.selD), this.isoDate(this.selY, this.selM, this.selD));
  }

  /** yMMMMEEEEd 骨架 → 日期格无障碍全名 (DatePickerDefaults :666) */
  private dayDescription(y: number, m: number, d: number): string {
    return this.formatDate({ year: 'numeric', month: 'long', day: 'numeric', weekday: 'long' },
      new Date(y, m, d), this.isoDate(y, m, d));
  }

  /** NARROW_STANDALONE 短名: day_short_1..7 (周一=1..周日=7), 按首日OfWeek 旋转 */
  private weekdayLabel(col: number): string {
    const jsDay: number = (this.firstDayOfWeekIndex() + col) % 7;
    const idx: number = jsDay === 0 ? 7 : jsDay;
    return getContext(this).resourceManager.getStringByNameSync('day_short_' + String(idx));
  }

  /** 无障碍全名: sw_day_names_full (周日=0..周六=6) */
  private weekdayFull(col: number): string {
    const jsDay: number = (this.firstDayOfWeekIndex() + col) % 7;
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.sw_day_names_full').id);
    return names[jsDay];
  }

  /** 格子序号 → 日期数字 (kt:352 dateNumber = row*7 + column - offset + 1) */
  private dayNumber(rowStart: number, col: number): number {
    return rowStart + col - this.monthOffset() + 1;
  }

  /** 非本月不渲染 (kt:354 if (dateNumber in 1..month.lengthOfMonth())) */
  private inMonth(n: number): boolean {
    if (n >= 1 && n <= this.daysInMonth()) {
      return true;
    }
    return false;
  }

  private daysInMonth(): number {
    return new Date(this.viewY, this.viewM + 1, 0).getDate();
  }

  /** 月首日偏移 (kt:331 offset = (dayOfWeek.value - firstDay.value + 7) % 7) */
  private monthOffset(): number {
    const first: number = new Date(this.viewY, this.viewM, 1).getDay();
    return (first - this.firstDayOfWeekIndex() + 7) % 7;
  }

  private monthIndex(y: number, m: number): number {
    return (y - CALENDAR_YEAR_MIN) * 12 + m;
  }

  private canPrev(): boolean {
    return this.monthIndex(this.viewY, this.viewM) > this.monthIndex(CALENDAR_YEAR_MIN, 0);
  }

  private canNext(): boolean {
    return this.monthIndex(this.viewY, this.viewM) < this.monthIndex(CALENDAR_YEAR_MAX, 11);
  }

  private shiftMonth(delta: number): void {
    const idx: number = this.monthIndex(this.viewY, this.viewM) + delta;
    const lo: number = this.monthIndex(CALENDAR_YEAR_MIN, 0);
    const hi: number = this.monthIndex(CALENDAR_YEAR_MAX, 11);
    if (idx < lo || idx > hi) {
      return;
    }
    this.viewY = CALENDAR_YEAR_MIN + Math.floor(idx / 12);
    this.viewM = idx % 12;
  }

  private isToday(y: number, m: number, d: number): boolean {
    return y === this.today.getFullYear() && m === this.today.getMonth() && d === this.today.getDate();
  }

  private isSelected(y: number, m: number, d: number): boolean {
    return this.selY === y && this.selM === m && this.selD === d;
  }

  /** 日期格容器色: 选中 primary, 其余透明 (kt:361-365) */
  private dayBg(y: number, m: number, d: number): ResourceColor {
    return this.isSelected(y, m, d) ? colors(this.isDark).primary : Color.Transparent;
  }

  /** 日期格字色: 选中 onPrimary / 今天 primary / 其余 onSurface (kt:366-372) */
  private dayFg(y: number, m: number, d: number): string {
    if (this.isSelected(y, m, d)) {
      return colors(this.isDark).onPrimary;
    }
    if (this.isToday(y, m, d)) {
      return colors(this.isDark).primary;
    }
    return colors(this.isDark).onSurface;
  }

  /** 今天且未选中 → 1dp primary 描边 (kt:376 BorderStroke(1.dp, todayDateBorderColor)) */
  private dayBorder(y: number, m: number, d: number): BorderOptions {
    if (this.isToday(y, m, d) && !this.isSelected(y, m, d)) {
      return { width: 1, color: colors(this.isDark).primary };
    }
    return { width: 0 };
  }

  private pickDay(d: number): void {
    if (!this.selectable(this.viewY, this.viewM, d)) {
      return;
    }
    this.selY = this.viewY;
    this.selM = this.viewM;
    this.selD = d;
  }

  /** 年网格容器色: 选中 primary, 其余透明 (kt:411) */
  private yearBg(y: number): ResourceColor {
    return y === this.viewY ? colors(this.isDark).primary : Color.Transparent;
  }

  /** 年文字色: 选中 onPrimary / 当前年 primary / 其余 onSurfaceVariant (kt:412-418) */
  private yearFg(y: number): string {
    if (y === this.viewY) {
      return colors(this.isDark).onPrimary;
    }
    if (y === this.today.getFullYear()) {
      return colors(this.isDark).primary;
    }
    return colors(this.isDark).onSurfaceVariant;
  }

  /** 当前年且未选中 → 1dp 描边 (kt:421) */
  private yearBorder(y: number): BorderOptions {
    if (y === this.today.getFullYear() && y !== this.viewY) {
      return { width: 1, color: colors(this.isDark).primary };
    }
    return { width: 0 };
  }

  /** 选年 → 显示月随年走 + 关年网格 (kt GlassDateYears onYear: withYear + yearsVisible=false) */
  private pickYear(y: number): void {
    this.viewY = y;
    this.yearsVisible = false;
  }

  private toggleYears(): void {
    this.yearsVisible = !this.yearsVisible;
  }

  /**
   * initialFirstVisibleItemIndex = (selectedYear - first - 3).coerceAtLeast(0) (kt:396)。
   * 滚动控制器要等网格挂载后才有对象可滚, 因此由网格出现时触发, 不能在切换开关时直接调用。
   */
  private scrollToViewYear(): void {
    const idx: number = Math.max(this.viewY - CALENDAR_YEAR_MIN - 3, 0);
    setTimeout((): void => {
      this.yearScroller.scrollToIndex(idx, false, ScrollAlign.START);
    }, 0);
  }

  private years(): number[] {
    const out: number[] = [];
    for (let y = CALENDAR_YEAR_MIN; y <= CALENDAR_YEAR_MAX; y++) {
      out.push(y);
    }
    return out;
  }

  private rowStarts(): number[] {
    return [0, 7, 14, 21, 28, 35];
  }

  private cols(): number[] {
    return [0, 1, 2, 3, 4, 5, 6];
  }

  /** 确认 = DatePickerResult 写回 (kt:487-494 ISO_LOCAL_DATE 语义, 调用方格式化 yyyy-MM-dd); 无选中时确认键禁用 */
  private confirmPick(): void {
    if (this.selY >= 0 && this.onConfirm) {
      this.onConfirm({ year: this.selY, month: this.selM, day: this.selD });
    }
    this.dismiss();
  }

  private dismiss(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩 — 点击空白 = 取消 (autoCancel 语义); glass 0.2|0.48, classic #99000000
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick((): void => { this.dismiss(); });

      if (this.glass()) {
        // glass 壳 = GlassDatePickerDialog (kt:304 r34 / kt:334 max360 / kt:336 壳底动作组)
        Column() {
          this.CalendarContent();
          // confirm 槽 — NativeGlassAlertActionGroup; DialogActionButtons 自带 glass 分支与 inset16
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            onConfirm: (): void => { this.confirmPick(); },
            confirmEnabled: this.selY >= 0,
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.dismiss(); },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: calendarShellMaxWidth(), maxHeight: 568 })
        .borderRadius(dialogShellRadius(this.glass()))
        .backgroundColor(dialogShellBackground(this.glass(), this.isDark))
        .backgroundBlurStyle(dialogShellBlur(this.glass()), dialogBlurOptions(this.isDark))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        // classic 壳 = M3 DatePickerDialog: surfaceContainerHigh / CornerExtraLarge 28 /
        // requiredWidth(360)+heightIn(max=568); 宽走既有口径 84% (dialogShellWidth(false))
        Column() {
          this.CalendarContent();
          // 动作区 = DialogButtonsPadding(0,0,6,8) (DatePickerDialog static{} :1809-1832)
          // 叠加 DatePickerField 经典样式的水平内缩 12, 合计左 12 右 18
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            onConfirm: (): void => { this.confirmPick(); },
            confirmEnabled: this.selY >= 0,
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.dismiss(); },
            isDark: this.isDark
          })
            .width('100%')
            .padding({ left: 12, right: 18, bottom: 8 });
        }
        .width(dialogShellWidth(false))
        .constraintSize({ maxWidth: dialogShellMaxWidth(false), maxHeight: 568 })
        .borderRadius(dialogShellRadius(this.glass()))
        .backgroundColor(dialogShellBackground(this.glass(), this.isDark))
        .backgroundBlurStyle(dialogShellBlur(this.glass()), dialogBlurOptions(this.isDark))
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%');
  }

  @Builder
  CalendarContent() {
    Scroll() {
      Column() {
        this.Header();
        this.CalendarBody();
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .constraintSize({ maxHeight: this.contentMaxHeight() })
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart);
  }

  /** 头部: title(labelLarge) + headline(headlineLarge) + mode toggle + divider; min120 */
  @Builder
  Header() {
    Column() {
      // DatePickerTitle — labelLarge 14/20 Medium onSurfaceVariant, TitlePadding(24,16,12,0)
      Text($r('app.string.select_date'))
        .fontSize(SleepyTypography.labelLarge.fontSize)
        .lineHeight(SleepyTypography.labelLarge.lineHeight)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .padding({ left: 24, right: 12, top: 16 });
      Row() {
        // DatePickerHeadline — headlineLarge 32/40 onSurfaceVariant, HeadlinePadding(24,0,12,12)
        Text(this.headlineText())
          .fontSize(SleepyTypography.headlineLarge.fontSize)
          .lineHeight(SleepyTypography.headlineLarge.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .padding({ left: 24, right: 12, bottom: 12 });
        // DisplayModeToggleButton — Icons.Filled.Edit/DateRange, ModeTogglePadding(0,12,0,12);
        // 鸿蒙点击切年网格 (Input 手输模式不移植, 见头注释平台差异)
        Stack() {
          Image(this.yearsVisible ? $r('app.media.ic_calendar_month') : $r('app.media.ic_edit'))
            .width(24)
            .height(24)
            .fillColor(colors(this.isDark).onSurfaceVariant);
        }
        .width(48).height(48)
        .margin({ right: 12, bottom: 12 })
        .accessibilityText($r('app.string.select_date'))
        .onClick((): void => { this.toggleYears(); });
      }
      .width('100%')
      .alignItems(VerticalAlign.Center);
      // HorizontalDivider(color = dividerColor = outlineVariant)
      Divider()
        .strokeWidth(1)
        .color(colors(this.isDark).outlineVariant);
    }
    .width('100%')
    .constraintSize({ minHeight: 120 })
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.SpaceBetween);
  }

  /** 月导航 + 星期行 + 月网格 / 年网格 (kt GlassDateCalendar) */
  @Builder
  CalendarBody() {
    Column() {
      // 导航 Row height56 h12 (kt:275 / getMonthYearHeight=56)
      Row() {
        // TextButton(monthLabel) + Spacer8 + ArrowDropDown (年网格开时旋转180)
        Row() {
          Text(this.monthLabel())
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .lineHeight(SleepyTypography.labelLarge.lineHeight)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(1);
          Image($r('app.media.ic_chevron_down'))
            .width(24)
            .height(24)
            .fillColor(colors(this.isDark).onSurfaceVariant)
            .margin({ left: 8 })
            .rotate({ angle: this.yearsVisible ? 180 : 0 });
        }
        .constraintSize({ minHeight: 40 })
        .padding({ left: 12, right: 12 })
        .borderRadius(20)
        .onClick((): void => { this.toggleYears(); });
        Blank();
        if (!this.yearsVisible) {
          // IconButton(48) KeyboardArrowLeft/Right, tint=navigationContentColor
          Stack() {
            Image($r('app.media.ic_chevron_left'))
              .width(24)
              .height(24)
              .fillColor(colors(this.isDark).onSurfaceVariant);
          }
          .width(48).height(48)
          .opacity(this.canPrev() ? 1 : 0.38)
          .accessibilityText($r('app.string.holiday_year_prev'))
          .onClick((): void => { this.shiftMonth(-1); });
          Stack() {
            Image($r('app.media.ic_chevron_right'))
              .width(24)
              .height(24)
              .fillColor(colors(this.isDark).onSurfaceVariant);
          }
          .width(48).height(48)
          .opacity(this.canNext() ? 1 : 0.38)
          .accessibilityText($r('app.string.holiday_year_next'))
          .onClick((): void => { this.shiftMonth(1); });
        }
      }
      .width('100%')
      .height(56)
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center);

      if (this.yearsVisible) {
        this.YearGrid();
      } else {
        this.MonthGrid();
      }
    }
    .width('100%');
  }

  /** 星期行48 + 6行×48 日期网格 (kt GlassDateMonth; requiredHeight 6×48−divider ≈ 287) */
  @Builder
  MonthGrid() {
    Column() {
      Row() {
        ForEach(this.cols(), (col: number) => {
          Stack() {
            Text(this.weekdayLabel(col))
              .fontSize(SleepyTypography.bodyLarge.fontSize)
              .lineHeight(SleepyTypography.bodyLarge.lineHeight)
              .fontColor(colors(this.isDark).onSurface);
          }
          .layoutWeight(1)
          .height(48)
          .accessibilityText(this.weekdayFull(col));
        }, (col: number) => `wd-${col}-${this.firstDayOfWeekIndex()}`);
      }
      .width('100%')
      .height(48);
      Column() {
        ForEach(this.rowStarts(), (rowStart: number) => {
          Row() {
            ForEach(this.cols(), (col: number) => {
              Stack() {
                // 非本月不渲染 (kt:354 dateNumber in 1..lengthOfMonth)
                if (this.inMonth(this.dayNumber(rowStart, col))) {
                  this.DayCell(this.dayNumber(rowStart, col));
                }
              }
              .layoutWeight(1)
              .height(48);
            }, (col: number) => `dc-${col}`);
          }
          .width('100%')
          .height(48);
        }, (rowStart: number) => `row-${rowStart}-${this.viewY}-${this.viewM}`);
      }
      .width('100%')
      .constraintSize({ minHeight: 287 });
    }
    .width('100%')
    .padding({ left: 12, right: 12 });
  }

  /** 单日格: 40×40 CircleShape(r20), 选中 primary 圆底 onPrimary 字, 今天 1dp 描边 */
  @Builder
  DayCell(n: number) {
    Stack() {
      Text(String(n))
        .fontSize(SleepyTypography.bodyLarge.fontSize)
        .lineHeight(SleepyTypography.bodyLarge.lineHeight)
        .fontColor(this.dayFg(this.viewY, this.viewM, n));
    }
    .width(40).height(40)
    .borderRadius(20)
    .backgroundColor(this.dayBg(this.viewY, this.viewM, n))
    .border(this.dayBorder(this.viewY, this.viewM, n))
    .opacity(this.selectable(this.viewY, this.viewM, n) ? 1 : 0.38)
    .accessibilityText(this.dayDescription(this.viewY, this.viewM, n))
    .onClick((): void => { this.pickDay(n); });
  }

  /** 年网格: Fixed(3) height335 h12 spacedBy16 + pill 72×36 (kt GlassDateYears) */
  @Builder
  YearGrid() {
    Grid(this.yearScroller) {
      ForEach(this.years(), (y: number) => {
        GridItem() {
          Stack() {
            Text(String(y))
              .fontSize(SleepyTypography.bodyLarge.fontSize)
              .lineHeight(SleepyTypography.bodyLarge.lineHeight)
              .fontColor(this.yearFg(y))
              .textAlign(TextAlign.Center);
          }
          .width(72).height(36)
          .borderRadius(18)
          .backgroundColor(this.yearBg(y))
          .border(this.yearBorder(y))
          .accessibilityText(String(y))
          .onClick((): void => { this.pickYear(y); });
        }
        .height(36);
      }, (y: number) => `y-${y}`);
    }
    .columnsTemplate('1fr 1fr 1fr')
    .rowsGap(16)
    .width('100%')
    .height(335)
    .onAppear((): void => { this.scrollToViewYear(); })
    .padding({ left: 12, right: 12 })
    .scrollBar(BarState.Off);
  }
}

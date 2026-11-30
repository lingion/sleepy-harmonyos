/**
 * HolidaySettingsPage — 节假日设置
 *
 * 对齐 Android HolidaySettingsScreen.kt 的真实能力, 但只显示鸿蒙端真正生效的项。
 *
 * 生效链(真实, 不只是展示):
 *   本页写入的键 → widgets/HolidayReminderPolicy.decideForDate 读取 →
 *   widgets/CourseNotificationScheduler 排提醒前用 allowsReminder(context, date) 过滤
 *
 * 本页写入的键(键名与 Android AppPrefs 完全一致, 不修改 AppPrefs.ets):
 *   KEY_HOLIDAY_REMINDER_RULES_ENABLED   节假日提醒规则总开关
 *   KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY  法定节假日是否提醒
 *   KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY  补班日是否提醒
 *   KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND 普通周末是否提醒
 *   KEY_HOLIDAY_OVERRIDES                自定义区间(JSON, 格式与 Android HolidayRangeOps 一致)
 *
 * 内置规则表 utils/HolidayRules.ets(2024-2027, 与 Android 同上游 holiday-calendar CN):
 *   规则本身不直接被提醒判定读取, 所以本页提供"应用到提醒判定"按钮,
 *   把该年条目以 public_holiday / transfer_workday 覆盖段写进 KEY_HOLIDAY_OVERRIDES,
 *   提醒判定(HolidayReminderPolicy)会真正把这些日期当作节假日 / 补班日。
 *   这样静态规则是真生效的, 而不是只列一张表。
 *
 * 不展示的项(避免假开关):
 *   KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY "调休放假日" — 当前提醒判定里
 *     TRANSFER_HOLIDAY 分类永远不会被命中(HolidayReminderPolicy.classify 的
 *     transferSources 恒为空, 鸿蒙端没有 Android 那份"放假日→补班日"映射数据),
 *     开关拨了不会有任何效果, 所以本页不提供。
 *     落在周六周日的法定节假日在鸿蒙端按"法定节假日"处理(受上面的开关管)。
 *
 * 节假日显示(灰显) — 对齐 Android ui/screen/mine/ScheduleDisplayGroups.kt:260-296
 * 的 HolidayDisplaySettings() 四项, 文案逐字照抄 Android strings.xml:
 *   settings_holiday_holiday        "法定节假日课程灰显"
 *   settings_holiday_holiday_sub    "法定节假日（如国庆、春节）当天的课程显示为灰色"
 *   settings_holiday_weekend        "周末课程灰显"
 *   settings_holiday_weekend_sub    "自动将周六、周日的课程显示为灰色"
 *   settings_appearance_workday_visible "补班日不灰显"
 *   settings_holiday_workday_sub    "开启周末灰显时，补班的周六、周日不灰显"
 *   settings_holiday_style          "灰显样式"
 *   settings_holiday_style_grey     "灰色"
 *   settings_holiday_style_strikethrough "灰色加删除线"
 *
 * 生效链(真实, 不只是展示):
 *   本页写入的键 → utils/HolidayGrey.ets 读取 → utils/HolidayRules.ets 判定 →
 *   课表渲染层(CourseTableView 的 CardsGridView / FullWeekView)按判定结果
 *   降底色 alpha, 样式为 strikethrough 时文字加删除线。
 */
import { router, promptAction } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import {
  AppPrefs,
  HOLIDAY_STYLE_GREY,
  HOLIDAY_STYLE_STRIKETHROUGH,
  KEY_HOLIDAY_OVERRIDES,
  KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY,
  KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND,
  KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY,
  KEY_HOLIDAY_REMINDER_RULES_ENABLED
} from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import {
  HolidayDateKind,
  HolidayOverrideEntry,
  HolidayRuleEntry,
  HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY,
  HOLIDAY_OVERRIDE_TRANSFER_WORKDAY,
  HOLIDAY_RULE_YEARS,
  holidayDateKey,
  holidayNameOn,
  holidayRuleEntriesForYear,
  holidayRulesAvailableForYear,
  readHolidayOverrides,
  writeHolidayOverrides
} from '../utils/HolidayRules';
import {
  greyDaysForTableWeek,
  greyedBackground,
  greyedForeground
} from '../utils/HolidayGrey';
import { DateUtils, dateOfWeek } from '../utils/DateUtils';
import { pickCourseColorWithGroupRows } from '../model/ScheduleData';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { textColorOnHex } from '../utils/CourseColorUtil';
import { SegmentedSwitcher } from '../components/NavigationComponents';

const PREF_FILE: string = 'sleepy_prefs';

/**
 * 灰显预览的一行 — 课表里的一门课, 带算好的灰显配色。
 *
 * 与课表页渲染的是同一套颜色算法(utils/HolidayGrey 的 greyedBackground /
 * greyedForeground), 所以预览里看到的样子就是课表里的样子。
 */
class HolidayPreviewRow {
  /** 课程名 */
  name: string = '';
  /** 星期几 — 周一 ... 周日 */
  dayLabel: string = '';
  /** 具体日期 — MM/DD */
  dateLabel: string = '';
  /** 该天的节日名 — 没有就空串 */
  holidayName: string = '';
  /** 课程卡底色 — 已含灰显降 alpha */
  bg: string = '';
  /** 课程卡文字色 — 已含灰显降 alpha */
  fg: string = '';
  /** 该课是否被置灰 */
  isGrey: boolean = false;
  /** 排序用的星期几序号 */
  dayIndex: number = 0;
}

/** 内置规则条目的覆盖段 id — 便于整年撤销 */
function staticEntryId(year: number, date: string, kind: HolidayDateKind): string {
  const suffix: string = kind === HolidayDateKind.MAKEUP_WORKDAY ? 'wd' : 'ph';
  return `static_${year}_${suffix}_${date}`;
}

function readPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: PREF_FILE });
  } catch (e) {
    console.error('HolidaySettingsPage: getPreferencesSync failed', e);
    return undefined;
  }
}

function readBool(context: Context, key: string, fallback: boolean): boolean {
  const prefs: preferences.Preferences | undefined = readPrefs(context);
  if (!prefs) return fallback;
  try {
    const value: preferences.ValueType = prefs.getSync(key, fallback);
    if (value === null || value === undefined) return fallback;
    return value as boolean;
  } catch (e) {
    return fallback;
  }
}

function writePref(context: Context, key: string, value: preferences.ValueType): void {
  const prefs: preferences.Preferences | undefined = readPrefs(context);
  if (!prefs) return;
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (e) {
    console.error('HolidaySettingsPage: writePref failed', e);
  }
}

@Entry
@Component
struct HolidaySettingsPage {
  @State rulesEnabled: boolean = false;
  @State publicHolidayReminder: boolean = true;
  @State makeupWorkdayReminder: boolean = true;
  @State ordinaryWeekendReminder: boolean = true;
  @State year: number = new Date().getFullYear();
  @State overrides: HolidayOverrideEntry[] = [];
  // ── 节假日显示(灰显) — 对齐 Android HolidayDisplaySettings 的四项 ──
  /** 法定节假日课程灰显 — Android AppPrefs.isHolidayGreyHoliday, 默认 true */
  @State greyHoliday: boolean = true;
  /** 周末课程灰显 — Android AppPrefs.isHolidayGreyWeekend, 默认 true */
  @State greyWeekend: boolean = true;
  /** 补班日不灰显 — Android AppPrefs.isHolidayIgnoreWorkday, 默认 true */
  @State ignoreWorkday: boolean = true;
  /** 灰显样式 grey / strikethrough — Android AppPrefs.getHolidayStyle, 默认 grey */
  @State holidayStyle: string = HOLIDAY_STYLE_GREY;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    const context: Context = getContext(this);
    this.rulesEnabled = readBool(context, KEY_HOLIDAY_REMINDER_RULES_ENABLED, false);
    this.publicHolidayReminder = readBool(context, KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY, true);
    this.makeupWorkdayReminder = readBool(context, KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY, true);
    this.ordinaryWeekendReminder = readBool(context, KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND, true);
    this.overrides = readHolidayOverrides(context);
    // 灰显四项 — 默认值与 Android AppPrefs 一致(都是 true, 样式 grey)
    this.greyHoliday = AppPrefs.isHolidayGreyHoliday();
    this.greyWeekend = AppPrefs.isHolidayGreyWeekend();
    this.ignoreWorkday = AppPrefs.isHolidayIgnoreWorkday();
    this.holidayStyle = AppPrefs.getHolidayStyle();
    // 灰显效果预览 — 用当前课表当周的真实课程渲染一遍
    this.loadPreview();
  }

  /** 本地化星期名 — day_names 数组资源, 对齐 Android HolidaySettingsScreen dayNames */
  private localDayName(day: number): string {
    if (day < 1 || day > 7) {
      return '';
    }
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

  private setBool(key: string, value: boolean): void {
    writePref(getContext(this), key, value);
  }

  // ── 节假日显示(灰显) ─────────────────────────────────────────────────

  /**
   * 灰显样式在分段选择器里的下标 — 对齐 Android SegmentedSwitcher 的
   * options = ["grey", "strikethrough"] 顺序。
   */
  private holidayStyleIndex(): number {
    return this.holidayStyle === HOLIDAY_STYLE_STRIKETHROUGH ? 1 : 0;
  }

  private setHolidayStyleByIndex(index: number): void {
    const style: string = index === 1 ? HOLIDAY_STYLE_STRIKETHROUGH : HOLIDAY_STYLE_GREY;
    this.holidayStyle = style;
    AppPrefs.setHolidayStyle(style);
  }

  // ── 灰显效果预览 ────────────────────────────────────────────────────
  //
  // 本页的四个开关如果只在课表页才看得出效果, 用户拨了开关不知道有没有用。
  // 所以本页直接把「当前周 + 当前课表的真实课程」拿来渲染一遍:
  // 置灰的课程按灰显样式画(底色降 alpha / 文字加删除线),
  // 未置灰的按正常样式画 —— 拨开关立刻能看到差别。
  //
  // 预览取数口径与课表页一致:
  //   课表 = 当前默认课表 (SchedulePage 的 currentTable 同款取法)
  //   周次 = 当前日期所在周 (DateUtils.currentWeek)
  //   判定 = utils/HolidayGrey.greyDaysForTableWeek (与课表页同一入口)

  /** 预览用的课程行 — 已按灰显结果算好底色与文字色 */
  @State previewRows: HolidayPreviewRow[] = [];
  /** 预览用的课表名 — 空串 = 没有课表 */
  @State previewTableName: string = '';
  /** 预览是否加载中 */
  @State previewLoading: boolean = false;

  private async loadPreview(): Promise<void> {
    this.previewLoading = true;
    try {
      const context: Context = getContext(this);
      const db: SleepyDatabase = await SleepyDatabase.init(context);
      const repo: ScheduleRepository = new ScheduleRepository(db);
      const tables: TimeTableEntity[] = await repo.getAllTables();
      const table: TimeTableEntity | undefined =
        tables.find((t: TimeTableEntity) => t.isDefault) ?? tables[0];
      if (table === undefined) {
        this.previewTableName = '';
        this.previewRows = [];
        return;
      }
      this.previewTableName = table.name;

      const week: number = DateUtils.currentWeek(table.startDate);
      const all: CourseEntity[] = await repo.getCourses(table.id);
      // 灰显判定 — 与课表页同一个入口
      const greyDays: Set<number> = greyDaysForTableWeek(context, table.startDate, week);
      const overrides: HolidayOverrideEntry[] = readHolidayOverrides(context);

      const rows: HolidayPreviewRow[] = [];
      for (const c of all) {
        if (!c.inWeek(week)) continue;
        const date: Date = dateOfWeek(table.startDate, week, c.day);
        const isGrey: boolean = greyDays.has(c.day);
        const bg: string = greyedBackground(
          pickCourseColorWithGroupRows(
            c, all.filter((o: CourseEntity) => o.groupId === c.groupId), this.isDark,
            false, colors(this.isDark).secondaryContainer),
          isGrey);
        const fg: string = greyedForeground(
          textColorOnHex(bg, this.isDark, colors(this.isDark).onSurface), isGrey);
        const row: HolidayPreviewRow = new HolidayPreviewRow();
        row.name = c.courseName;
        // 星期名走 day_names 数组资源, 对齐 Android HolidaySettingsScreen dayNames
        row.dayLabel = this.localDayName(c.day);
        row.dateLabel = DateUtils.shortDate(date);
        row.holidayName = holidayNameOn(date, overrides);
        row.bg = bg;
        row.fg = fg;
        row.isGrey = isGrey;
        row.dayIndex = c.day;
        rows.push(row);
      }
      rows.sort((a: HolidayPreviewRow, b: HolidayPreviewRow): number => a.dayIndex - b.dayIndex);
      this.previewRows = rows;
    } catch (e) {
      console.error('HolidaySettingsPage: loadPreview failed', e);
      this.previewRows = [];
    } finally {
      this.previewLoading = false;
    }
  }

  /** 开关变了 → 重算预览, 让效果立刻可见 */
  private refreshPreview(): void {
    this.loadPreview();
  }

  // ── 自定义区间 ──────────────────────────────────────────────────────

  private persistOverrides(entries: HolidayOverrideEntry[]): void {
    this.overrides = entries;
    writeHolidayOverrides(getContext(this), entries);
  }

  private addOverride(type: string, start: string, end: string, name: string): void {
    const entries: HolidayOverrideEntry[] = this.overrides.slice();
    const entry: HolidayOverrideEntry = new HolidayOverrideEntry(
      `custom_${Date.now()}`, name, start, end, type);
    entries.push(entry);
    this.persistOverrides(entries);
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_override_added')) });
  }

  private removeOverride(id: string): void {
    const entries: HolidayOverrideEntry[] = [];
    for (const e of this.overrides) {
      if (e.id !== id) entries.push(e);
    }
    this.persistOverrides(entries);
  }

  // ── 内置规则表 → 覆盖段 ─────────────────────────────────────────────

  /** 该年的内置条目是否已经写进覆盖段 */
  private yearApplied(): boolean {
    let count: number = 0;
    for (const e of this.overrides) {
      if (e.id.startsWith(`static_${this.year}_`)) {
        count++;
      }
    }
    return count > 0;
  }

  /** 把该年内置规则写入覆盖段, 提醒判定立即生效 */
  private applyYearRules(): void {
    const entries: HolidayRuleEntry[] = holidayRuleEntriesForYear(this.year);
    if (entries.length === 0) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_year_no_rules')) });
      return;
    }
    const kept: HolidayOverrideEntry[] = [];
    for (const e of this.overrides) {
      if (!e.id.startsWith(`static_${this.year}_`)) {
        kept.push(e);
      }
    }
    for (const r of entries) {
      const type: string = r.kind === HolidayDateKind.MAKEUP_WORKDAY
        ? HOLIDAY_OVERRIDE_TRANSFER_WORKDAY : HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY;
      const entry: HolidayOverrideEntry = new HolidayOverrideEntry(
        staticEntryId(this.year, r.date, r.kind),
        r.name, r.date, r.date, type);
      entry.sourceKey = 'static';
      kept.push(entry);
    }
    this.persistOverrides(kept);
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_year_rules_applied', this.year)) });
  }

  /** 撤销该年的内置规则(只撤内置的, 用户自建的保留) */
  private revokeYearRules(): void {
    const kept: HolidayOverrideEntry[] = [];
    for (const e of this.overrides) {
      if (!e.id.startsWith(`static_${this.year}_`)) {
        kept.push(e);
      }
    }
    this.persistOverrides(kept);
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_year_rules_revoked', this.year)) });
  }

  // ── 自定义区间的日期选择 ────────────────────────────────────────────

  private pickDate(title: string, current: string, onPicked: (value: string) => void): void {
    DatePickerDialog.show({
      start: new Date(2024, 0, 1),
      end: new Date(2035, 11, 31),
      selected: this.parseDate(current),
      onAccept: (result: DatePickerResult) => {
        const y: number = result.year ?? 2026;
        const m: number = (result.month ?? 0) + 1;
        const d: number = result.day ?? 1;
        const mm: string = m < 10 ? `0${m}` : `${m}`;
        const dd: string = d < 10 ? `0${d}` : `${d}`;
        onPicked(`${y}-${mm}-${dd}`);
      }
    });
  }

  private parseDate(value: string): Date {
    const parts: string[] = value.split('-');
    if (parts.length !== 3) {
      return new Date();
    }
    const y: number = Number(parts[0]);
    const m: number = Number(parts[1]);
    const d: number = Number(parts[2]);
    if (isNaN(y) || isNaN(m) || isNaN(d)) {
      return new Date();
    }
    return new Date(y, m - 1, d);
  }

  private addCustomHoliday(): void {
    const today: string = holidayDateKey(new Date());
    this.pickDate(getContext(this).resourceManager.getStringSync($r('app.string.pg_pick_holiday_date')), today, (picked: string) => {
      this.addOverride(HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY, picked, picked, getContext(this).resourceManager.getStringSync($r('app.string.pg_custom_holiday_name')));
    });
  }

  private addCustomWorkday(): void {
    const today: string = holidayDateKey(new Date());
    this.pickDate(getContext(this).resourceManager.getStringSync($r('app.string.pg_pick_workday_date')), today, (picked: string) => {
      this.addOverride(HOLIDAY_OVERRIDE_TRANSFER_WORKDAY, picked, picked, getContext(this).resourceManager.getStringSync($r('app.string.pg_custom_workday_name')));
    });
  }

  // ── 展示辅助 ────────────────────────────────────────────────────────

  private yearEntries(): HolidayRuleEntry[] {
    return holidayRuleEntriesForYear(this.year);
  }

  private userOverrides(): HolidayOverrideEntry[] {
    const out: HolidayOverrideEntry[] = [];
    for (const e of this.overrides) {
      if (!e.id.startsWith('static_')) {
        out.push(e);
      }
    }
    return out;
  }

  private staticAppliedCount(): number {
    let count: number = 0;
    for (const e of this.overrides) {
      if (e.id.startsWith(`static_${this.year}_`)) {
        count++;
      }
    }
    return count;
  }

  private kindLabel(kind: HolidayDateKind): string {
    if (kind === HolidayDateKind.MAKEUP_WORKDAY) {
      return getContext(this).resourceManager.getStringSync($r('app.string.holiday_type_workday'));
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.holiday_type_holiday'));
  }

  private typeLabel(type: string): string {
    if (type === HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY) {
      return getContext(this).resourceManager.getStringSync($r('app.string.holiday_type_holiday'));
    }
    if (type === HOLIDAY_OVERRIDE_TRANSFER_WORKDAY) {
      return getContext(this).resourceManager.getStringSync($r('app.string.holiday_type_workday'));
    }
    return type;
  }

  build() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.pg_holiday_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // ── 节假日显示(灰显) ──
          // 对齐 Android ScheduleDisplayGroups.kt:260-296 HolidayDisplaySettings()
          this.SectionHeader($r('app.string.pg_holiday_display_section'), $r('app.string.settings_holiday_entry_sub'));

          Column() {
            this.ToggleRow($r('app.string.settings_holiday_holiday'),
              $r('app.string.settings_holiday_holiday_sub'), this.greyHoliday, (v: boolean) => {
                this.greyHoliday = v;
                AppPrefs.setHolidayGreyHoliday(v);
                this.refreshPreview();
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

            this.ToggleRow($r('app.string.settings_holiday_weekend'),
              $r('app.string.settings_holiday_weekend_sub'), this.greyWeekend, (v: boolean) => {
                this.greyWeekend = v;
                AppPrefs.setHolidayGreyWeekend(v);
                this.refreshPreview();
              });

            // 补班日不灰显 — Android 只在周末灰显开启时才显示这一项
            // (ScheduleDisplayGroups.kt:277 的 if (weekendGrey))
            if (this.greyWeekend) {
              Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

              this.ToggleRow($r('app.string.settings_appearance_workday_visible'),
                $r('app.string.settings_holiday_workday_sub'), this.ignoreWorkday, (v: boolean) => {
                  this.ignoreWorkday = v;
                  AppPrefs.setHolidayIgnoreWorkday(v);
                  this.refreshPreview();
                });
            }

            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

            // 灰显样式 — Android 的 SegmentedSwitcher 两档
            Text($r('app.string.settings_holiday_style')).fontSize(15).fontColor(colors(this.isDark).onSurface)
              .padding({ top: 8, bottom: 8, left: 4, right: 4 });
            SegmentedSwitcher({
              labels: [
                getContext(this).resourceManager.getStringSync($r('app.string.settings_holiday_style_grey')),
                getContext(this).resourceManager.getStringSync($r('app.string.settings_holiday_style_strikethrough'))
              ],
              selectedIndex: this.holidayStyleIndex(),
              isDark: this.isDark,
              onSelect: (index: number) => {
                this.setHolidayStyleByIndex(index);
                this.refreshPreview();
              }
            })
              .margin({ left: 4, right: 4, bottom: 8 });

            // ── 效果预览 ──
            // 用当前课表当周的真实课程渲染一遍, 拨开关立刻看到差别。
            this.HolidayGreyPreview();

            Text($r('app.string.pg_grey_note'))
              .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).padding({ top: 4, left: 4 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          this.SectionHeader($r('app.string.pg_reminder_rules_section'), $r('app.string.pg_reminder_rules_sub'));

          Column() {
            Row() {
              Column() {
                Text($r('app.string.pg_enable_holiday_rules')).fontSize(15).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.pg_rules_master_sub')).fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
              Toggle({ type: ToggleType.Switch, isOn: this.rulesEnabled })
                .onChange((v: boolean) => {
                  this.rulesEnabled = v;
                  this.setBool(KEY_HOLIDAY_REMINDER_RULES_ENABLED, v);
                })
                .selectedColor(colors(this.isDark).primary);
            }.width('100%').padding({ top: 6, bottom: 6, left: 4, right: 4 });

            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

            this.ToggleRow($r('app.string.pg_public_no_reminder'), $r('app.string.pg_public_no_reminder_sub'), this.publicHolidayReminder, (v: boolean) => {
              this.publicHolidayReminder = v;
              this.setBool(KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY, v);
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

            this.ToggleRow($r('app.string.pg_workday_no_reminder'), $r('app.string.pg_workday_no_reminder_sub'), this.makeupWorkdayReminder, (v: boolean) => {
              this.makeupWorkdayReminder = v;
              this.setBool(KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY, v);
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);

            this.ToggleRow($r('app.string.pg_weekend_no_reminder'), $r('app.string.pg_weekend_no_reminder_sub'), this.ordinaryWeekendReminder, (v: boolean) => {
              this.ordinaryWeekendReminder = v;
              this.setBool(KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND, v);
            });
            Text($r('app.string.pg_transfer_note'))
              .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).padding({ top: 8, left: 4 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          this.SectionHeader($r('app.string.pg_rules_section'), $r('app.string.pg_rules_section_sub'));

          Column() {
            Row() {
              Text($r('app.string.pg_year_rules_title', this.year)).fontSize(15).fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
              Button($r('app.string.holiday_year_prev'))
                .fontSize(12).fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerHigh)
                .borderRadius(12).margin({ right: 8 })
                .onClick(() => { if (this.year > HOLIDAY_RULE_YEARS[0]) this.year = this.year - 1; });
              Button($r('app.string.holiday_year_next'))
                .fontSize(12).fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerHigh)
                .borderRadius(12)
                .onClick(() => { if (this.year < HOLIDAY_RULE_YEARS[HOLIDAY_RULE_YEARS.length - 1]) this.year = this.year + 1; });
            }.width('100%').padding({ bottom: 8 });

            if (!holidayRulesAvailableForYear(this.year)) {
              Text($r('app.string.pg_year_no_data', this.year))
                .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
            } else {
              Row() {
                Column() {
                  Text(this.yearApplied() ? $r('app.string.pg_year_rules_applied', this.year) : $r('app.string.pg_year_rules_pending', this.year))
                    .fontSize(13).fontColor(this.yearApplied()
                      ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant);
                  Text($r('app.string.pg_rules_written', this.staticAppliedCount()))
                    .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
                }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                Button(this.yearApplied() ? $r('app.string.pg_revoke') : $r('app.string.pg_apply_to_reminder'))
                  .fontSize(12)
                  .fontColor(this.yearApplied()
                    ? colors(this.isDark).onErrorContainer : colors(this.isDark).onPrimary)
                  .backgroundColor(this.yearApplied()
                    ? colors(this.isDark).errorContainer : colors(this.isDark).primary)
                  .borderRadius(12)
                  .onClick(() => {
                    if (this.yearApplied()) {
                      this.revokeYearRules();
                    } else {
                      this.applyYearRules();
                    }
                  });
              }.width('100%').padding({ top: 4, bottom: 10 });

              ForEach(this.yearEntries(), (entry: HolidayRuleEntry) => {
                Row() {
                  Text(entry.date).fontSize(13).fontColor(colors(this.isDark).onSurface);
                  Text(entry.name).fontSize(13).fontColor(colors(this.isDark).primary)
                    .layoutWeight(1).margin({ left: 12 });
                  Text(this.kindLabel(entry.kind)).fontSize(11)
                    .fontColor(colors(this.isDark).onSurfaceVariant);
                }.width('100%').padding({ top: 6, bottom: 6 });
              }, (entry: HolidayRuleEntry) => entry.date);
            }
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          this.SectionHeader($r('app.string.pg_custom_ranges'), $r('app.string.pg_custom_ranges_sub'));

          Column() {
            Row({ space: 8 }) {
              Button($r('app.string.pg_add_holiday_btn'))
                .fontSize(12).fontColor(colors(this.isDark).onPrimary)
                .backgroundColor(colors(this.isDark).primary)
                .borderRadius(12).layoutWeight(1)
                .onClick(() => { this.addCustomHoliday(); });
              Button($r('app.string.pg_add_workday_btn'))
                .fontSize(12).fontColor(colors(this.isDark).onPrimary)
                .backgroundColor(colors(this.isDark).primary)
                .borderRadius(12).layoutWeight(1)
                .onClick(() => { this.addCustomWorkday(); });
            }.width('100%').padding({ bottom: 10 });

            if (this.userOverrides().length === 0) {
              Text($r('app.string.pg_no_custom_ranges')).fontSize(13)
                .fontColor(colors(this.isDark).onSurfaceVariant);
            } else {
              ForEach(this.userOverrides(), (entry: HolidayOverrideEntry) => {
                Row() {
                  Column() {
                    Text(entry.name.length > 0 ? entry.name : $r('app.string.pg_custom_ranges')).fontSize(14)
                      .fontColor(colors(this.isDark).onSurface);
                    Text($r('app.string.pg_range_line', entry.start, entry.end, this.typeLabel(entry.type)))
                      .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant);
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                  Button($r('app.string.delete'))
                    .fontSize(12).fontColor(colors(this.isDark).onErrorContainer)
                    .backgroundColor(colors(this.isDark).errorContainer)
                    .borderRadius(12)
                    .onClick(() => { this.removeOverride(entry.id); });
                }.width('100%').padding({ top: 8, bottom: 8 });
              }, (entry: HolidayOverrideEntry) => entry.id);
            }
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Text($r('app.string.pg_rules_note'))
            .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 4, top: 4 });
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder ToggleRow(label: ResourceStr, subtitle: ResourceStr, checked: boolean, onCheckedChange: (v: boolean) => void) {
    Row() {
      Column() {
        Text(label).fontSize(15).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Toggle({ type: ToggleType.Switch, isOn: checked })
        .onChange(onCheckedChange)
        .selectedColor(colors(this.isDark).primary);
    }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
  }

  @Builder SectionHeader(title: ResourceStr, subtitle: ResourceStr) {
    Column() {
      Text(title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onBackground);
      Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
    }.width('100%').padding({ top: 8, left: 4 }).alignItems(HorizontalAlign.Start);
  }

  /**
   * 灰显效果预览 — 把当前课表当周的真实课程按当前设置画一遍。
   *
   * 与课表页渲染用的是同一套判定与配色(utils/HolidayGrey), 所以预览即所见。
   * 灰显样式为 strikethrough 时, 课程名加删除线 — 对齐 Android
   * CourseTableView.kt:1755 的 textDecoration 判定。
   */
  @Builder HolidayGreyPreview() {
    Column() {
      Text(this.previewTitle())
        .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
        .padding({ bottom: 6 });

      if (this.previewLoading) {
        Text($r('app.string.loading')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      } else if (this.previewRows.length === 0) {
        Text($r('app.string.pg_preview_no_courses_week')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      } else {
        ForEach(this.previewRows, (row: HolidayPreviewRow) => {
          Column() {
            Text(row.name)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(row.fg)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .decoration(this.previewDecoration());
            Text(`${row.dayLabel} ${row.dateLabel}${row.holidayName.length > 0 ? ' · ' + row.holidayName : ''}`)
              .fontSize(10)
              .fontColor(row.fg)
              .opacity(0.8);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(8)
          .borderRadius(10)
          .backgroundColor(row.bg)
          .margin({ bottom: 6 });
        }, (row: HolidayPreviewRow) => `${row.dayIndex}-${row.name}`);
      }
    }.width('100%').padding({ top: 6, left: 4, right: 4 });
  }

  /** 预览标题 — 说明这是哪张课表哪一周 */
  private previewTitle(): string {
    if (this.previewTableName.length === 0) {
      return getContext(this).resourceManager.getStringSync($r('app.string.pg_preview_no_table'));
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.pg_preview_title', this.previewTableName));
  }

  /**
   * 预览用的文字装饰 — 对齐 Android CourseTableView.kt:1755:
   *   val textDecoration = if (isGrey && effectiveHolidayStyle == "strikethrough") LineThrough else null
   */
  private previewDecoration(): TextDecorationOptions {
    if (this.holidayStyle === HOLIDAY_STYLE_STRIKETHROUGH) {
      return { type: TextDecorationType.LineThrough };
    }
    return { type: TextDecorationType.None };
  }
}

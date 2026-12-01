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
 * 不展示的项:
 *   KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY "调休放假日" — 提醒判定链的映射数据源
 *     尚未接线: HolidayReminderPolicy.decideForDate 的 transferSources 恒空
 *     (Android HolidayReminderPolicyAdapter.kt:18 的对位在鸿蒙端需要异步查表,
 *     其调用链穿过 CourseNotificationScheduler — 本任务禁改文件, 见交付报告)。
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
  KEY_HOLIDAY_REMINDER_RULES_ENABLED,
  getHolidayTransfers,
  updateHolidayTransfer
} from '../utils/AppPrefs';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import {
  HolidayOverrideEntry,
  HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY,
  HOLIDAY_OVERRIDE_TRANSFER_WORKDAY,
  holidayDateKey,
  holidayNameOn,
  readHolidayOverrides,
  writeHolidayOverrides
} from '../utils/HolidayRules';
import {
  HolidayEntry,
  TYPE_PUBLIC_HOLIDAY,
  TYPE_TRANSFER_WORKDAY,
  getYearEntries,
  refreshYearEntries,
  isYearFetchFailed,
  staticYearEntries,
  staticHolidayAvailableForYear,
  mergeHolidaySegments,
  expandSegmentDates
} from '../utils/HolidayManager';
import {
  greyDaysForTableWeek,
  greyedBackground,
  greyedForeground
} from '../utils/HolidayGrey';
import { DateUtils, dateOfWeek, shortDateSlash } from '../utils/DateUtils';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { pickCourseColorWithGroupRows } from '../model/ScheduleData';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { textColorOnHex } from '../utils/CourseColorUtil';
import { SegmentedSwitcher } from '../components/NavigationComponents';

const PREF_FILE: string = 'sleepy_prefs';

/** 年份导航边界 — 对齐 Android HolidaySettingsScreen.kt:95-96 (MIN_YEAR=2005 / MAX_YEAR=2049) */
const MIN_YEAR: number = 2005;
const MAX_YEAR: number = 2049;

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

/** 调休映射卡分组 — 同名连续放假日聚合一组 (本页 UI 用, 对齐 Android 按假期段分组) */
interface TransferGroup {
  key: string;
  name: string;
  dates: string[];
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
  // ── 联网数据源 — 对齐 Android HolidaySettingsScreen.kt:186-204 load + :261-321 数据源卡 ──
  /** 该年网络条目 (getYearEntries: 内存→磁盘→网络; 静态表年份离线回退静态表) */
  @State networkEntries: HolidayEntry[] = [];
  /** 数据源状态: loading / failed / empty / loaded — 对齐 Android HolidayUiState */
  @State yearDataState: string = 'loading';
  /** 数据源卡刷新中 (按钮位转圈占位, 行高稳定 — Android HolidayDataSourceAction 同款) */
  @State dataSourceLoading: boolean = false;
  // ── issue#44 调休映射(按课表, 放假日→补班日) — 对齐 Android HolidaySettingsScreen.kt:136-152 ──
  /** 卡内课表切换 — 只切"正在编辑哪张表", 不动全局选中课表 (Android :138 activeTableId) */
  @State activeTableId: number = 0;
  /** 当前编辑课表的映射列表 (Android :144 transfers) */
  @State transfers: HolidayTransferEntry[] = [];
  /** 全部课表 (卡内切换下拉用, Android vmState.tables) */
  @State tables: TimeTableEntity[] = [];
  /** 展开的映射组 key (Android :141-143 expandedGroups; 初次折叠, 手动展开保持) */
  @State expandedGroups: string[] = [];
  /** 年度法定节假日日期集合 — 孤儿判定用 (Android :459-462 yearDates) */
  private yearHolidayDates: Set<string> = new Set<string>();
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
    // 调休映射卡初始化 — 课表清单 + 默认表 + 该表映射 (对齐 Android :137-152)
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(context));
      this.tables = await repo.getAllTables();
      const def: TimeTableEntity | undefined =
        this.tables.find((t: TimeTableEntity): boolean => t.isDefault);
      this.activeTableId = (def !== undefined ? def.id : (this.tables.length > 0 ? this.tables[0].id : 0));
      this.reloadTransfers();
      this.refreshYearDates();
    } catch (e) {
      this.tables = [];
      this.activeTableId = 0;
    }
    // 联网数据源 — 该年条目异步拉取 (内存→磁盘→网络; 静态表年份离线回退静态表)
    await this.loadYearData(false);
  }

  /**
   * 该年条目加载/刷新 — 对齐 Android HolidaySettingsScreen.kt:186-204 load:
   * force=false 走缓存优先 (getYearEntries), force=true 强制绕缓存重拉
   * (refreshYearEntries, 失败回退旧缓存)。状态机 Loading/Failed/Empty/Loaded。
   */
  private async loadYearData(force: boolean): Promise<void> {
    const context: Context = getContext(this);
    if (force) {
      this.dataSourceLoading = true;
    } else {
      this.yearDataState = 'loading';
    }
    try {
      const entries: HolidayEntry[] = force
        ? await refreshYearEntries(context, this.year)
        : await getYearEntries(context, this.year);
      this.networkEntries = entries;
      if (entries.length === 0 && isYearFetchFailed(this.year)) {
        this.yearDataState = 'failed';
      } else if (entries.length === 0) {
        this.yearDataState = 'empty';
      } else {
        this.yearDataState = 'loaded';
      }
    } catch (e) {
      console.error('HolidaySettingsPage: loadYearData failed', e);
      this.networkEntries = staticYearEntries(this.year);
      this.yearDataState = this.networkEntries.length > 0 ? 'loaded' : 'failed';
    }
    this.overrides = readHolidayOverrides(context);
    this.refreshYearDates();
  }

  /** 重读当前编辑课表的映射 — 对齐 Android :144 transfers (activeTableId 变更同步) */
  private reloadTransfers(): void {
    if (this.activeTableId === 0) {
      this.transfers = [];
      return;
    }
    this.transfers = getHolidayTransfers(getContext(this), this.activeTableId);
  }

  /**
   * 年度法定节假日日期集合 — 孤儿判定用 (Android :459-462 yearDates):
   * 取合并后生效段的放假日 (网络数据 + 用户覆盖段), 不再只看静态表。
   */
  private refreshYearDates(): void {
    this.yearHolidayDates = new Set<string>();
    for (const seg of this.activeSegments()) {
      if (seg.type === HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY) {
        for (const d of expandSegmentDates(seg)) {
          this.yearHolidayDates.add(d);
        }
      }
    }
  }

  /**
   * 合并后生效段 — 对齐 Android merged.active: 网络条目 (离线静态表年份回退静态表)
   * 与用户覆盖段按 sourceKey 挂接合并。
   */
  private activeSegments(): HolidayOverrideEntry[] {
    const network: HolidayEntry[] =
      this.networkEntries.length > 0 ? this.networkEntries : staticYearEntries(this.year);
    return mergeHolidaySegments(network, this.overrides).active;
  }

  /** 切表 — 对齐 Android SingleChoiceDropdown onSelect (:366-374) */
  private switchTransferTable(id: number): void {
    this.activeTableId = id;
    this.expandedGroups = [];
    this.reloadTransfers();
  }

  /** 展开组切换 — 对齐 Android toggleGroup (:140-143) */
  private toggleGroup(key: string): void {
    const idx: number = this.expandedGroups.indexOf(key);
    if (idx >= 0) {
      this.expandedGroups.splice(idx, 1);
    } else {
      this.expandedGroups.push(key);
    }
  }

  /**
   * 官方补班日集合 — 对齐 Android workdayDates (:238-244): 合并后生效段里
   * 补班段的日期全集, 去重升序 (网络段 + 用户自定义补班段)。
   */
  private workdayDates(): string[] {
    const out: string[] = [];
    for (const seg of this.activeSegments()) {
      if (seg.type !== HOLIDAY_OVERRIDE_TRANSFER_WORKDAY) continue;
      for (const d of expandSegmentDates(seg)) {
        if (!out.includes(d)) out.push(d);
      }
    }
    out.sort();
    return out;
  }

  /**
   * 放假日段分组 — 对齐 Android HolidayTransferCard 按合并后的放假日段分组
   * (网络数据 + 用户覆盖段 merge 后的 active 放假日段), 一个段一组。
   */
  private transferGroups(): TransferGroup[] {
    const groups: TransferGroup[] = [];
    for (const seg of this.activeSegments()) {
      if (seg.type !== HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY) continue;
      const dates: string[] = expandSegmentDates(seg);
      if (dates.length === 0) continue;
      const key: string = seg.sourceKey.length > 0 ? seg.sourceKey : seg.id;
      groups.push({ key: key, name: seg.name, dates: dates });
    }
    return groups;
  }

  /**
   * 孤儿映射 — sourceDate 已不在今年任何放假日集合 (Android :461-463 orphanEntries,
   * HolidayTransferOps.isOrphanFor 同语义)。
   */
  private orphanEntries(): HolidayTransferEntry[] {
    const out: HolidayTransferEntry[] = [];
    for (const t of this.transfers) {
      if (!this.yearHolidayDates.has(t.sourceDate)) {
        out.push(t);
      }
    }
    out.sort((a: HolidayTransferEntry, b: HolidayTransferEntry): number => {
      if (a.sourceDate < b.sourceDate) { return -1; }
      return a.sourceDate > b.sourceDate ? 1 : 0;
    });
    return out;
  }

  /** 设/清某放假日的映射 — 对齐 Android saveTransfer (:153-165) */
  private saveTransfer(sourceDate: string, targetDate: string | null, segmentId: string): void {
    if (this.activeTableId === 0) {
      return;
    }
    updateHolidayTransfer(getContext(this), this.activeTableId, sourceDate, targetDate, segmentId);
    this.reloadTransfers();
    // 前台视图由 SchedulePage 经 AppStorage 广播刷新; 绑定小组件与提醒重排
    // — 对齐 Android :159-164 WidgetUpdater.notifyDataChanged + ReminderRescheduler
    WidgetUpdater.refreshAll().catch((e: Error): void => {});
    new CourseNotificationScheduler(getContext(this)).scheduleAll();
  }

  /** 课表切换下拉选项 — 对齐 Android :366-374 SingleChoiceDropdown options */
  private tableOptions(): SelectOption[] {
    const opts: SelectOption[] = [];
    for (const t of this.tables) {
      opts.push({ value: t.name });
    }
    return opts;
  }

  private tableSelectedIndex(): number {
    for (let i: number = 0; i < this.tables.length; i++) {
      if (this.tables[i].id === this.activeTableId) {
        return i;
      }
    }
    return 0;
  }

  private tableSelectedLabel(): string {
    const idx: number = this.tableSelectedIndex();
    return this.tables.length > idx ? this.tables[idx].name : '';
  }

  /** 映射行下拉选项 — 对齐 Android :789-796: 补班日 + 无 + 其他日期… */
  private rowOptions(dateKey: string): SelectOption[] {
    const opts: SelectOption[] = [];
    const rm = getContext(this).resourceManager;
    for (const w of this.workdayDates()) {
      opts.push({ value: `${this.slash(w)} (${this.localDayName(this.dowOfDate(w))})` });
    }
    opts.push({ value: rm.getStringSync($r('app.string.holiday_makeup_unset')) });
    opts.push({ value: rm.getStringSync($r('app.string.holiday_transfer_pick_other')) });
    return opts;
  }

  /** 当前目标日在下拉里的下标 — 补班日 / 无 / 其他 — 对齐 Android selectedId 口径 */
  private rowSelectedIndex(dateKey: string): number {
    const hit: HolidayTransferEntry | null = HolidayTransferOps.transferFor(dateKey, this.transfers);
    const target: string | null = hit !== null ? hit.targetDate : null;
    const workdays: string[] = this.workdayDates();
    if (target === null) {
      return workdays.length;
    }
    const idx: number = workdays.indexOf(target);
    return idx >= 0 ? idx : workdays.length + 1;
  }

  private rowSelectedLabel(dateKey: string): string {
    const workdays: string[] = this.workdayDates();
    const idx: number = this.rowSelectedIndex(dateKey);
    if (idx < workdays.length) {
      return `${this.slash(workdays[idx])} (${this.localDayName(this.dowOfDate(workdays[idx]))})`;
    }
    const rm = getContext(this).resourceManager;
    if (idx === workdays.length) {
      return rm.getStringSync($r('app.string.holiday_makeup_unset'));
    }
    const hit: HolidayTransferEntry | null = HolidayTransferOps.transferFor(dateKey, this.transfers);
    if (hit !== null) {
      return `${this.slash(hit.targetDate)} (${this.localDayName(this.dowOfDate(hit.targetDate))})`;
    }
    return '—';
  }

  /** 行选择 — 对齐 Android onSelect/onDismissed + DatePicker (:797-818) */
  private onRowPick(dateKey: string, segmentId: string, index: number): void {
    const workdays: string[] = this.workdayDates();
    if (index < workdays.length) {
      this.saveTransfer(dateKey, workdays[index], segmentId);
      return;
    }
    if (index === workdays.length) {
      this.saveTransfer(dateKey, null, segmentId);
      return;
    }
    // 其他日期… — Android :806-816 DatePickerDialog (Asia/Shanghai 语义即本地日历日)
    this.pickDate(getContext(this).resourceManager.getStringSync(
      $r('app.string.holiday_transfer_pick_other')), dateKey,
      (picked: string): void => { this.saveTransfer(dateKey, picked, segmentId); });
  }

  /** 星期几 (1-7) */
  private dowOfDate(dateKey: string): number {
    const d: Date | null = this.parseDate(dateKey);
    if (d === null) {
      return 1;
    }
    const js: number = d.getDay();
    return js === 0 ? 7 : js;
  }

  /** 'yyyy-MM-dd' → 'M/d' */
  private slash(dateKey: string): string {
    const d: Date | null = this.parseDate(dateKey);
    return d !== null ? shortDateSlash(d) : dateKey;
  }

  /** 映射行 — 对齐 Android HolidayTransferRow (:728-822) */
  @Builder
  TransferRow(dateKey: string, segmentId: string) {
    Row() {
      Text(`${this.slash(dateKey)} (${this.localDayName(this.dowOfDate(dateKey))})`)
        .fontSize(15).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
      Text('→').fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ right: 8 });
      Select(this.rowOptions(dateKey))
        .selected(this.rowSelectedIndex(dateKey))
        .value(this.rowSelectedLabel(dateKey))
        .fontColor(colors(this.isDark).onSurface)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(12)
        .layoutWeight(1)
        .onSelect((index: number): void => {
          this.onRowPick(dateKey, segmentId, index);
        });
    }.width('100%').padding({ top: 6, bottom: 6 });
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
      // 灰显判定 — 与课表页同一个入口, 传 tableId 感知该表调休映射
      const greyDays: Set<number> = greyDaysForTableWeek(context, table.startDate, week, table.id);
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

  /**
   * 把该年条目写入覆盖段, 提醒判定立即生效 — 条目来源与数据源卡同源
   * (联网优先 getYearEntries, 离线静态表年份回退静态表), 不再只认静态表。
   */
  private applyYearRules(): void {
    const entries: HolidayEntry[] = this.displayEntries();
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
      const isWorkday: boolean = r.type === TYPE_TRANSFER_WORKDAY;
      const type: string = isWorkday ? HOLIDAY_OVERRIDE_TRANSFER_WORKDAY : HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY;
      const entry: HolidayOverrideEntry = new HolidayOverrideEntry(
        `static_${this.year}_${isWorkday ? 'wd' : 'ph'}_${r.date}`,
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

  /**
   * 该年条目平铺展示 — 联网优先 (数据源卡拉到的 networkEntries),
   * 静态表年份离线回退静态表; 与 Android 年卡条目列表同语义。
   */
  private displayEntries(): HolidayEntry[] {
    return this.networkEntries.length > 0 ? this.networkEntries : staticYearEntries(this.year);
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

  private kindLabel(entry: HolidayEntry): string {
    if (entry.type === TYPE_TRANSFER_WORKDAY) {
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
          // ── 年份导航 — 对齐 Android item 1 (:273-305): MIN_YEAR/MAX_YEAR 钳制,
          //    切年即重新拉取该年数据 (loadYearData(false), 缓存优先) ──
          Row() {
            Button($r('app.string.holiday_year_prev'))
              .fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerHigh)
              .borderRadius(12).margin({ right: 16 })
              .enabled(this.year > MIN_YEAR)
              .onClick(() => {
                if (this.year > MIN_YEAR) {
                  this.year = this.year - 1;
                  this.loadYearData(false);
                }
              });
            Text(`${this.year}`).fontSize(18).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Button($r('app.string.holiday_year_next'))
              .fontSize(14).fontColor(colors(this.isDark).onSurface)
              .backgroundColor(colors(this.isDark).surfaceContainerHigh)
              .borderRadius(12).margin({ left: 16 })
              .enabled(this.year < MAX_YEAR)
              .onClick(() => {
                if (this.year < MAX_YEAR) {
                  this.year = this.year + 1;
                  this.loadYearData(false);
                }
              });
          }.width('100%').justifyContent(FlexAlign.Center)
           .padding({ left: 8, right: 8, top: 4, bottom: 4 })
           .borderRadius(20).backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 数据源卡 — 对齐 Android item 2 (:307-345): 单行卡 标题+URL+刷新;
          //    Loading 态图标位转圈占位(行高稳定); Failed/Empty 提示行挂卡底 ──
          Column() {
            Row() {
              Text($r('app.string.holiday_data_source')).fontSize(15).fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).onSurface);
              Text($r('app.string.holiday_source_label'))
                .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1).margin({ left: 10, right: 4 });
              if (this.dataSourceLoading) {
                LoadingProgress().width(18).height(18).color(colors(this.isDark).primary);
              } else {
                Image($r('sys.symbol.arrow_clockwise'))
                  .width(20).height(20).fillColor(colors(this.isDark).onSurfaceVariant)
                  .onClick(() => { this.loadYearData(true); });
              }
            }.width('100%').alignItems(VerticalAlign.Center);

            if (this.yearDataState === 'failed') {
              Text($r('app.string.holiday_data_failed'))
                .fontSize(12).fontColor(colors(this.isDark).error)
                .width('100%').margin({ top: 4, bottom: 6 });
            } else if (this.yearDataState === 'empty') {
              Text($r('app.string.holiday_data_empty'))
                .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%').margin({ top: 4, bottom: 6 });
            }
          }.width('100%').padding({ left: 16, right: 12, top: 6, bottom: 6 })
           .borderRadius(20).backgroundColor(colors(this.isDark).surfaceContainer);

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

          // ── issue#44 调休映射 — 对齐 Android HolidaySettingsScreen.kt:350-389 说明卡
          //    + :611-652 映射卡 + :677-726 孤儿卡 ──
          this.SectionHeader($r('app.string.holiday_makeup_title'), $r('app.string.holiday_makeup_subtitle'));

          // 说明卡 + 卡内课表切换 (Android :350-389; 只切"正在编辑哪张表")
          Column() {
            Text(this.activeTableId === 0
              ? $r('app.string.holiday_makeup_no_table') as ResourceStr
              : $r('app.string.holiday_makeup_subtitle') as ResourceStr)
              .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).width('100%');
            Text($r('app.string.holiday_mapping_explanation'))
              .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%').margin({ top: 4 });
            if (this.activeTableId !== 0 && this.tables.length > 1) {
              Select(this.tableOptions())
                .selected(this.tableSelectedIndex())
                .value(this.tableSelectedLabel())
                .fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerHigh)
                .borderRadius(12)
                .width('100%')
                .margin({ top: 8 })
                .onSelect((index: number): void => {
                  const picked: TimeTableEntity | undefined = this.tables[index];
                  if (picked !== undefined) {
                    this.switchTransferTable(picked.id);
                  }
                });
            }
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 映射卡们 — 一个放假日段一组, 初次折叠 (Android :611-652)
          ForEach(this.transferGroups(), (g: TransferGroup) => {
            Column() {
              Row() {
                Column() {
                  Text(g.name.length > 0 ? g.name : g.key)
                    .fontSize(15).fontWeight(FontWeight.Medium)
                    .fontColor(colors(this.isDark).onSurface);
                  Text(`${g.dates[0]} → ${g.dates[g.dates.length - 1]}`)
                    .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
                }.alignItems(HorizontalAlign.Start).layoutWeight(1);
                Text(this.expandedGroups.indexOf(g.key) >= 0 ? '▾' : '▸')
                  .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
              }.width('100%').padding(14)
               .onClick((): void => { this.toggleGroup(g.key); });

              if (this.expandedGroups.indexOf(g.key) >= 0) {
                Column({ space: 8 }) {
                  ForEach(g.dates, (dateKey: string) => {
                    this.TransferRow(dateKey, g.key);
                  }, (dateKey: string) => dateKey);
                }.width('100%').padding({ left: 14, right: 14, bottom: 12 });
              }
            }.width('100%').borderRadius(20)
             .backgroundColor(colors(this.isDark).surfaceContainer);
          }, (g: TransferGroup) => g.key);

          // 孤儿映射卡 — 不自动删, 行尾"清除"手动处理 (Android :677-726, 用户决定 C1)
          if (this.orphanEntries().length > 0) {
            Column() {
              Text($r('app.string.holiday_transfer_orphan_title'))
                .fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).onSurfaceVariant);
              Text($r('app.string.holiday_transfer_orphan_hint'))
                .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              ForEach(this.orphanEntries(), (entry: HolidayTransferEntry) => {
                Row() {
                  Text(`${this.slash(entry.sourceDate)} → ${this.slash(entry.targetDate)} (${this.localDayName(this.dowOfDate(entry.targetDate))})`)
                    .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
                    .layoutWeight(1);
                  Button($r('app.string.holiday_transfer_clear'))
                    .fontSize(12).fontColor(colors(this.isDark).onSecondaryContainer)
                    .backgroundColor(colors(this.isDark).secondaryContainer)
                    .borderRadius(12)
                    .onClick((): void => { this.saveTransfer(entry.sourceDate, null, ''); });
                }.width('100%').padding({ top: 6, bottom: 6 });
              }, (entry: HolidayTransferEntry) => entry.sourceDate);
            }.width('100%').padding(16).borderRadius(20)
             .backgroundColor(colors(this.isDark).surfaceContainer);
          }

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
            Text($r('app.string.pg_year_rules_title', this.year)).fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).width('100%');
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

            ForEach(this.displayEntries(), (entry: HolidayEntry) => {
              Row() {
                Text(entry.date).fontSize(13).fontColor(colors(this.isDark).onSurface);
                Text(entry.name.length > 0 ? entry.name : this.kindLabel(entry)).fontSize(13)
                  .fontColor(colors(this.isDark).primary)
                  .layoutWeight(1).margin({ left: 12 });
                Text(this.kindLabel(entry)).fontSize(11)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }.width('100%').padding({ top: 6, bottom: 6 });
            }, (entry: HolidayEntry) => entry.date);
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

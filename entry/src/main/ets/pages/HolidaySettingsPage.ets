/**
 * HolidaySettingsPage — 节假日设置 (1:1 对齐 Android HolidaySettingsScreen.kt @ b356e2349)
 *
 * 页面结构 (Android LazyColumn item 顺序):
 *   年份导航卡 → 数据源卡 → 调休说明卡(卡内课表切换) → 映射卡×N →
 *   日期管理折叠组 → 维护折叠组(孤儿映射 + 已删除段)。
 *
 * 生效链(真实, 不只是展示):
 *   KEY_HOLIDAY_OVERRIDES 自定义区间(JSON, 与 Android HolidayRangeOps 同格式) →
 *   HolidayManager.mergeHolidaySegments 合并 → 灰显/提醒判定;
 *   调休映射 updateHolidayTransfer(同表互斥) → WidgetUpdater.refreshAll +
 *   CourseNotificationScheduler.scheduleAll (Android WidgetUpdater.notifyDataChanged
 *   + ReminderRescheduler.request 同位)。
 *
 * 灰显四开关(节假日/周末/补班日豁免/样式)在 Android 属课表显示设置
 * (ScheduleDisplayGroups.kt HolidayDisplaySettings), 不在本页 — 鸿蒙对位在
 * ScheduleDisplayPage.HolidayContent; 提醒五开关在 Android 属 ReminderScreen,
 * 鸿蒙对位在 ReminderPage 假期规则卡。
 *
 * 数据源: HolidayManager 联网(holiday-calendar CN) + 内存/磁盘缓存;
 * Android 无静态表兜底 — 拉取失败即 Failed 态, 本页同样不做静态兜底。
 */
import { router } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import { AppPrefs, getHolidayTransfers, updateHolidayTransfer } from '../utils/AppPrefs';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { WidgetTableResolver } from '../widgets/WidgetTableResolver';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { DatePickerField } from '../components/DateTimePickers';
import { MaterialCalendarDialog } from '../components/MaterialCalendarDialog';
import { DialogActionButtons } from '../components/DialogActionButtons';
import {
  HolidayOverrideEntry,
  HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY,
  HOLIDAY_OVERRIDE_TRANSFER_WORKDAY,
  HOLIDAY_OVERRIDE_REMOVED,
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
  mergeHolidaySegments,
  expandSegmentDates,
  holidayNetworkKeyOf,
  newHolidaySegmentId
} from '../utils/HolidayManager';
import { shortDateSlash } from '../utils/DateUtils';
import { holidayDisplayName, holidayNameToStore } from '../utils/HolidayNameText';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { SettingsLayout, SettingsAlpha, SettingsSectionTitle } from '../components/SettingsLayout';
import { DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';
import {
  dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogContentPadding, dialogShellBackground, dialogShellBlur
} from '../components/GlassDialogShell';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';

const PREF_FILE: string = 'sleepy_prefs';

/** 年份导航边界 — 对齐 Android HolidaySettingsScreen.kt:95-96 (MIN_YEAR=2005 / MAX_YEAR=2049) */
/** 年份箭头热区 — 对齐 Android IconButton 48dp */
const YEAR_BUTTON_SIZE: number = 48;
const MIN_YEAR: number = 2005;
const MAX_YEAR: number = 2049;

/** 'yyyy-MM-dd' 格式校验 — 弹窗手动输入防错 (格式合法即视为可解析日期) */
function isValidDateKey(s: string): boolean {
  if (s.length !== 10) return false;
  for (let i: number = 0; i < s.length; i++) {
    const c: string = s.charAt(i);
    if (i === 4 || i === 7) {
      if (c !== '-') return false;
    } else if (c < '0' || c > '9') {
      return false;
    }
  }
  return true;
}

/** 调休映射卡分组 — 同名连续放假日聚合一组 (本页 UI 用, 对齐 Android 按假期段分组) */
interface TransferGroup {
  key: string;
  name: string;
  start: string;
  end: string;
  segId: string;
  dates: string[];
}

/** 日期管理卡一行 (seg + 渲染稳定键, 网络段聚合 id 每次重算故用段键) */
interface HolidayDateRow {
  key: string;
  seg: HolidayOverrideEntry;
}

@Entry
@Component
struct HolidaySettingsPage {
  @State scrollY: number = 0;
  private scroller: Scroller = new Scroller();
  @State year: number = new Date().getFullYear();
  @State overrides: HolidayOverrideEntry[] = [];
  // ── 联网数据源 — 对齐 Android HolidaySettingsScreen.kt:186-204 load + :261-321 数据源卡 ──
  /** 该年网络条目 (getYearEntries: 内存→磁盘→网络; 静态表年份离线回退静态表) */
  @State networkEntries: HolidayEntry[] = [];
  /** 数据源状态: loading / failed / empty / loaded — 对齐 Android HolidayUiState */
  @State yearDataState: string = 'loading';
  /** 数据源卡刷新中 (按钮位转圈占位, 行高稳定 — Android HolidayDataSourceAction 同款) */
  @State dataSourceLoading: boolean = false;
  // ── 段编辑弹窗 — 对齐 Android editing/EditingTarget (HolidaySettingsScreen.kt:135) ──
  /** 当前编辑的段 (网络段为挂好 sourceKey 的副本); null = 弹窗关闭 */
  @State editTarget: HolidayOverrideEntry | null = null;
  /** true = 添加新自定义段 (Android isNew) */
  @State editIsNew: boolean = false;
  /** 弹窗字段 — Android remember(name/startText/endText/type) */
  @State editName: string = '';
  @State editStart: string = '';
  @State editEnd: string = '';
  @State editType: string = TYPE_PUBLIC_HOLIDAY;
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
  @State private yearHolidayDates: Set<string> = new Set<string>();
  /** 最近一次联网失败, 当前显示的是旧缓存或内置数据 */
  @State private refreshFailed: boolean = false;
  /** 每次选择后递增, 让下拉按真实映射重建 (选「其他日期」后取消时要回到原值) */
  @State private pickRevision: number = 0;
  /** 加载序号: 快速切换年份时丢弃晚到的旧年份结果 */
  private loadToken: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) private dockTheme: string = 'classic';

  async aboutToAppear(): Promise<void> {
    // 路由参数/context 必须在首个 await 前同步捕获 (await 后 UI context 可能失效, 100001)
    const context: Context = getContext(this);
    const routeParams = router.getParams() as Record<string, Object> | undefined;
    await AppPrefs.init(context);
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.overrides = readHolidayOverrides(context);
    // 调休映射卡初始化 — 课表清单 + 目标表 + 该表映射 (对齐 Android HolidaySettingsScreen.kt:149
    // activeTableId = initialTableId ?: tableId: 调用方指定的具体表优先 — 如
    // EditTablePage「节假日规则」入口传入正在编辑的那张表; 未传/该表已不存在时
    // 回退"当前选中表"(WidgetTableResolver.resolveCurrentTable, 与 Android
    // currentTableId = mainVm.state.currentTable 同口径), 而不是固定指向默认表 —
    // 此前固定指向默认表会导致从非默认表跳入时, 映射卡静默显示成另一张表的数据)
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(context));
      this.tables = await repo.getAllTables();
      const requestedTableId: number = (routeParams?.['tableId'] as number) ?? 0;
      const requested: TimeTableEntity | undefined =
        this.tables.find((t: TimeTableEntity): boolean => t.id === requestedTableId);
      if (requested !== undefined) {
        this.activeTableId = requested.id;
      } else {
        const current: TimeTableEntity | null = await WidgetTableResolver.resolveCurrentTable();
        const def: TimeTableEntity | undefined =
          this.tables.find((t: TimeTableEntity): boolean => t.isDefault);
        this.activeTableId = current !== null ? current.id
          : (def !== undefined ? def.id : (this.tables.length > 0 ? this.tables[0].id : 0));
      }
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
    const token: number = ++this.loadToken;
    const targetYear: number = this.year;
    this.refreshFailed = false;
    // Android isLoading = state is Loading, load() 开头置 true / finally 置 false —
    // 年份切换与手动刷新同样在数据源卡按钮位转圈
    this.dataSourceLoading = true;
    if (!force) {
      this.yearDataState = 'loading';
    }
    try {
      const entries: HolidayEntry[] = force
        ? await refreshYearEntries(context, targetYear)
        : await getYearEntries(context, targetYear);
      if (token !== this.loadToken) {
        return;
      }
      this.networkEntries = entries;
      // kt:222-225: 空 + 拉取失败 → Failed; 其余(含空成功) → Loaded
      this.refreshFailed = isYearFetchFailed(targetYear);
      if (entries.length === 0 && isYearFetchFailed(targetYear)) {
        this.yearDataState = 'failed';
      } else {
        this.yearDataState = 'loaded';
      }
    } catch (e) {
      console.error('HolidaySettingsPage: loadYearData failed', e);
      if (token !== this.loadToken) {
        return;
      }
      this.networkEntries = [];
      this.yearDataState = 'failed';
    } finally {
      if (token === this.loadToken) {
        this.dataSourceLoading = false;
      }
    }
    this.overrides = readHolidayOverrides(context);
    this.refreshYearDates();
    // kt:226: if (force) ReminderRescheduler.request()
    if (force) {
      this.rescheduleReminders(context);
    }
  }

  private rescheduleReminders(context: Context): void {
    new CourseNotificationScheduler(context).scheduleAll().catch((e: Error): void => {
      console.error('HolidaySettingsPage: reschedule reminders failed', e);
    });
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
   * 年度法定节假日日期集合 — 孤儿判定用 (Android kt:465-467 yearDates):
   * 取合并后生效段的放假日 (网络数据 + 用户覆盖段)。
   */
  private refreshYearDates(): void {
    const dates: Set<string> = new Set<string>();
    for (const seg of this.activeSegments()) {
      if (seg.type === HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY) {
        for (const d of expandSegmentDates(seg)) {
          dates.add(d);
        }
      }
    }
    this.yearHolidayDates = dates;
  }

  /**
   * 合并后生效段 — 对齐 Android merged.active: 网络条目与用户覆盖段按 sourceKey 挂接合并。
   */
  private activeSegments(): HolidayOverrideEntry[] {
    return mergeHolidaySegments(this.networkEntries, this.overrides).active;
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
   * (网络数据 + 用户覆盖段 merge 后的 active 放假日段), 一个段一组;
   * 组键对齐 Android groupKey 口径 (sourceKey → 用户段 id → 网络键, 重渲染稳定)。
   */
  private transferGroups(): TransferGroup[] {
    const userRangeIds: Set<string> = new Set<string>();
    for (const e of this.overrides) {
      userRangeIds.add(e.id);
    }
    const groups: TransferGroup[] = [];
    for (const seg of this.activeSegments()) {
      if (seg.type !== HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY) continue;
      const dates: string[] = expandSegmentDates(seg);
      if (dates.length === 0) continue;
      groups.push({
        key: this.segmentKeyOf(seg, userRangeIds), name: seg.name,
        start: seg.start, end: seg.end, segId: seg.id, dates: dates
      });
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
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error('HolidaySettingsPage: refreshAll failed', e.message);
    });
    this.rescheduleReminders(getContext(this));
  }

  /** 课表切换下拉选项 — 对齐 Android :366-374 SingleChoiceDropdown options */
  private tableOptions(): SelectOption[] {
    const opts: SelectOption[] = [];
    for (const t of this.tables) {
      opts.push({ value: t.name });
    }
    return opts;
  }

  /** 卡片圆角 — Android clip(glass ? FlClashGlassShape(26) : shapes.large=16) */
  /** 弹窗壳双分支 — kt:948 nativeActions = uiStyle==LiquidGlass && GlassHost 恒在场 */
  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  private cardRadius(): number {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.large;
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
    // Android rightLabel (kt:797-800): 未映射 = '—'; 已映射 = M/d (周X)。
    // 「无」只出现在下拉菜单项里, 不作为选中值面文案。
    const hit: HolidayTransferEntry | null = HolidayTransferOps.transferFor(dateKey, this.transfers);
    if (hit === null) {
      return '—';
    }
    return `${this.slash(hit.targetDate)} (${this.localDayName(this.dowOfDate(hit.targetDate))})`;
  }

  private otherDateController: CustomDialogController | null = null;

  /** 行选择 — 对齐 Android onSelect/onDismissed + DatePicker (:797-818) */
  private onRowPick(dateKey: string, segmentId: string, index: number): void {
    this.pickRevision++;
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
    this.pickDate(dateKey,
      (picked: string): void => { this.saveTransfer(dateKey, picked, segmentId); });
  }

  /** 星期几 (1-7) */
  private dowOfDate(dateKey: string): number {
    const d: Date = this.parseDate(dateKey);
    const js: number = d.getDay();
    return js === 0 ? 7 : js;
  }

  /** 'yyyy-MM-dd' → 'M/d' */
  private slash(dateKey: string): string {
    return shortDateSlash(this.parseDate(dateKey));
  }

  /** 段日期展示: 单日 M/d, 跨日 M/d – M/d — 对齐 Android segmentDateLabel (:563-568) */
  private segmentDateLabel(seg: HolidayOverrideEntry): string {
    if (seg.start === seg.end) {
      return this.slash(seg.start);
    }
    return `${this.slash(seg.start)} – ${this.slash(seg.end)}`;
  }

  /** 映射行 — 对齐 Android HolidayTransferRow (kt:783-873):
   *  bodyLarge16 左标签 weight1 + ArrowForward18 + Spacer10 + 下拉 weight1 (v6 行内距);
   *  下拉值面 = SingleChoiceDropdown Medium 档 FilledTonalButton (min56/titleMedium16/
   *  secondaryContainer/全圆角), 未映射显示 '—' */
  @Builder
  TransferRow(dateKey: string, segmentId: string) {
    Row() {
      Text(`${this.slash(dateKey)} (${this.localDayName(this.dowOfDate(dateKey))})`)
        .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
      Image($r('app.media.ic_arrow_forward')).width(18).height(18).fillColor(colors(this.isDark).onSurfaceVariant);
      Column().width(10);
      Select(this.rowOptions(dateKey))
        .selected(this.rowSelectedIndex(dateKey))
        .value(this.rowSelectedLabel(dateKey))
        .font({ size: 16, weight: FontWeight.Medium })
        .fontColor(colors(this.isDark).onSecondaryContainer)
        .selectedOptionFont({ size: 16, weight: FontWeight.Medium })
        .optionFont({ size: 16 })
        .selectedOptionBgColor(colors(this.isDark).secondaryContainer)
        .backgroundColor(colors(this.isDark).secondaryContainer)
        .borderRadius(28)
        .padding({ left: 24, right: 24, top: 16, bottom: 16 })
        .constraintSize({ minHeight: 56 })
        .layoutWeight(1)
        .onSelect((index: number): void => {
          this.onRowPick(dateKey, segmentId, index);
        });
    }.width('100%').padding({ top: 6, bottom: 6 })
     .alignItems(VerticalAlign.Center);
  }

  /** 本地化星期名 — day_names 数组资源, 对齐 Android HolidaySettingsScreen dayNames */
  private localDayName(day: number): string {
    if (day < 1 || day > 7) {
      return '';
    }
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

  // ── 自定义区间 ──────────────────────────────────────────────────────

  private persistOverrides(entries: HolidayOverrideEntry[]): void {
    this.overrides = entries;
    writeHolidayOverrides(getContext(this), entries);
  }

  /** 段覆盖变化后的统一收尾 — 重算派生集合 + 提醒重排
   *  (Android saveRange/deleteRange/restoreRange 只调 ReminderRescheduler.request,
   *   不调 WidgetUpdater.notifyDataChanged — 那是 saveTransfer 专属, kt:159-204) */
  private afterRangeChange(): void {
    this.refreshYearDates();
    this.rescheduleReminders(getContext(this));
  }

  /** 保存(新增或替换同 id)一段覆盖 — 对齐 Android saveRange (:159-166) */
  private saveRange(): void {
    const target: HolidayOverrideEntry | null = this.editTarget;
    if (target === null || !this.editDatesValid()) {
      return;
    }
    const next: HolidayOverrideEntry[] = [];
    for (const e of this.overrides) {
      if (e.id !== target.id) next.push(e);
    }
    const entry: HolidayOverrideEntry = new HolidayOverrideEntry(
      target.id, holidayNameToStore(target.name, this.editName), this.editStart, this.editEnd, this.editType);
    entry.sourceKey = target.sourceKey;
    next.push(entry);
    this.persistOverrides(next);
    this.afterRangeChange();
    this.editTarget = null;
  }

  /**
   * 删除一段 — 对齐 Android deleteRange (:168-181): 段 id 在 overrides 里 →
   * 直接移除; 是网络段(无对应覆盖) → 写 type=REMOVED + sourceKey 的覆盖挂接该网络段
   * (展示在"已删除"区块可恢复)。
   */
  private deleteRange(): void {
    const target: HolidayOverrideEntry | null = this.editTarget;
    if (target === null) {
      return;
    }
    let known: boolean = false;
    for (const e of this.overrides) {
      if (e.id === target.id) known = true;
    }
    const next: HolidayOverrideEntry[] = [];
    for (const e of this.overrides) {
      if (e.id !== target.id) next.push(e);
    }
    if (!known) {
      const entry: HolidayOverrideEntry = new HolidayOverrideEntry(
        newHolidaySegmentId(), target.name, target.start, target.end, HOLIDAY_OVERRIDE_REMOVED);
      entry.sourceKey = holidayNetworkKeyOf(target.type, target.start);
      next.push(entry);
    }
    this.persistOverrides(next);
    this.afterRangeChange();
    this.editTarget = null;
  }

  /** 恢复默认: 移除该 id 的覆盖(含 REMOVED 型), 网络段随之回来 — 对齐 Android restoreRange (:183-188) */
  private restoreRange(id: string): void {
    const next: HolidayOverrideEntry[] = [];
    for (const e of this.overrides) {
      if (e.id !== id) next.push(e);
    }
    this.persistOverrides(next);
    this.afterRangeChange();
  }

  // ── 内置规则表 → 覆盖段 ─────────────────────────────────────────────

  // ── 自定义区间的日期选择 ────────────────────────────────────────────

  private pickDate(current: string, onPicked: (value: string) => void): void {
    // 与日期字段共用自绘 Material 日历, 跟随应用自己的深浅色与界面风格
    this.otherDateController?.close();
    // builder 必须直接是 @CustomDialog 组件调用, 见 DateTimePickers.openPicker
    this.otherDateController = new CustomDialogController({
      builder: MaterialCalendarDialog({
        value: current,
        isDark: this.isDark,
        onConfirm: (result: DatePickerResult) => {
          const y: number = result.year ?? this.parseDate(current).getFullYear();
          const m: number = (result.month ?? 0) + 1;
          const d: number = result.day ?? 1;
          const mm: string = m < 10 ? `0${m}` : `${m}`;
          const dd: string = d < 10 ? `0${d}` : `${d}`;
          this.otherDateController?.close();
          onPicked(`${y}-${mm}-${dd}`);
        },
        onDismiss: () => { this.otherDateController?.close(); }
      }),
      customStyle: true,
      alignment: DialogAlignment.Center,
      autoCancel: true
    });
    this.otherDateController.open();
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

  /** 合并基准数据 — 联网条目 (Android merged 只在 Loaded 时存在, 无静态兜底) */
  private mergeBaseEntries(): HolidayEntry[] {
    return this.networkEntries;
  }

  /** 已删除段(可恢复) — 对齐 Android merged.removed (:454-462) */
  private removedSegments(): HolidayOverrideEntry[] {
    return mergeHolidaySegments(this.mergeBaseEntries(), this.overrides).removed;
  }

  /** 段稳定键 — 对齐 Android groupKey 口径: sourceKey → 用户段 id → 网络键 */
  private segmentKeyOf(seg: HolidayOverrideEntry, userRangeIds: Set<string>): string {
    if (seg.sourceKey.length > 0) return seg.sourceKey;
    return userRangeIds.has(seg.id) ? seg.id : holidayNetworkKeyOf(seg.type, seg.start);
  }

  /** 日期管理行 — 对齐 Android merged.active 逐段一行 (kt:432-436), 无剔除 */
  private dateManagementRows(): HolidayDateRow[] {
    const userRangeIds: Set<string> = new Set<string>();
    for (const e of this.overrides) {
      userRangeIds.add(e.id);
    }
    const out: HolidayDateRow[] = [];
    for (const seg of this.activeSegments()) {
      out.push({ key: this.segmentKeyOf(seg, userRangeIds), seg: seg });
    }
    return out;
  }

  /** 打开编辑弹窗(既有段) — 对齐 Android resolveEditTarget (:552-560):
   *  用户段原地编辑; 网络段复制并立即挂 sourceKey, 保存/删除按该键整段挂接替换 */
  private openSegmentEditor(seg: HolidayOverrideEntry): void {
    const userRangeIds: Set<string> = new Set<string>();
    for (const e of this.overrides) {
      userRangeIds.add(e.id);
    }
    if (userRangeIds.has(seg.id)) {
      this.editTarget = seg;
    } else {
      const copy: HolidayOverrideEntry = new HolidayOverrideEntry(
        seg.id, seg.name, seg.start, seg.end, seg.type);
      copy.sourceKey = holidayNetworkKeyOf(seg.type, seg.start);
      this.editTarget = copy;
    }
    this.editIsNew = false;
    this.editName = holidayDisplayName(seg.name);
    this.editStart = seg.start;
    this.editEnd = seg.end;
    this.editType = seg.type;
  }

  /** 打开编辑弹窗(新增) — 对齐 Android 添加按钮 (:448-455): 空名 + 该年 1 月 1 日 + 法定节假日 */
  private openNewSegmentEditor(): void {
    const jan1: string = `${this.year}-01-01`;
    this.editTarget = new HolidayOverrideEntry(newHolidaySegmentId(), '', jan1, jan1, TYPE_PUBLIC_HOLIDAY);
    this.editIsNew = true;
    this.editName = '';
    this.editStart = jan1;
    this.editEnd = jan1;
    this.editType = TYPE_PUBLIC_HOLIDAY;
  }

  /** 弹窗校验 — 对齐 Android datesValid: 起止均为有效 yyyy-MM-dd 且 end >= start */
  private editDatesValid(): boolean {
    if (this.editStart.length !== 10 || this.editEnd.length !== 10) {
      return false;
    }
    if (!isValidDateKey(this.editStart) || !isValidDateKey(this.editEnd)) {
      return false;
    }
    return this.editStart <= this.editEnd;
  }

  /** 弹窗错误提示显示条件 — 对齐 Android: !datesValid && (startText/endText 非空白) */
  private showEditDateError(): boolean {
    return !this.editDatesValid() && (this.editStart.length > 0 || this.editEnd.length > 0);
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

  /** 系统返回键: 段编辑弹窗开着时先关弹窗 */
  onBackPress(): boolean {
    if (this.editTarget !== null) {
      this.editTarget = null;
      return true;
    }
    return false;
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.settings_holiday_title_rules'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%').height('100%');

      // ── 段编辑弹窗 — 对齐 Android editing?.let { HolidayRangeEditDialog(...) } ──
      if (this.editTarget !== null) {
        this.HolidayRangeEditDialog();
      }
    }
    .width('100%').height('100%');
  }

  @Builder
  PageBody() {
    Column() {
      Scroll(this.scroller) {
        Column({ space: SettingsLayout.cardGap }) {
          // ── 年份导航 — 对齐 Android item 1 (:273-305): MIN_YEAR/MAX_YEAR 钳制,
          //    切年即重新拉取该年数据 (loadYearData(false), 缓存优先) ──
          Row() {
            Row() {
              Image($r('app.media.ic_chevron_left')).width(24).height(24)
                .fillColor(colors(this.isDark).onSurface);
            }
              .width(YEAR_BUTTON_SIZE).height(YEAR_BUTTON_SIZE)
              .justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
              .opacity(this.year > MIN_YEAR ? 1 : 0.38)
              .accessibilityText($r('app.string.holiday_year_prev'))
              .enabled(this.year > MIN_YEAR)
              .onClick(() => {
                if (this.year > MIN_YEAR) {
                  this.year = this.year - 1;
                  this.loadYearData(false);
                }
              });
            Text(`${this.year}`)
              .fontSize(SettingsLayout.cardTitleStyle.fontSize)
              .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
              .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface)
              .margin({ left: 16, right: 16 });
            Row() {
              Image($r('app.media.ic_chevron_right')).width(24).height(24)
                .fillColor(colors(this.isDark).onSurface);
            }
              .width(YEAR_BUTTON_SIZE).height(YEAR_BUTTON_SIZE)
              .justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
              .opacity(this.year < MAX_YEAR ? 1 : 0.38)
              .accessibilityText($r('app.string.holiday_year_next'))
              .enabled(this.year < MAX_YEAR)
              .onClick(() => {
                if (this.year < MAX_YEAR) {
                  this.year = this.year + 1;
                  this.loadYearData(false);
                }
              });
          }.width('100%').justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
           .padding({ left: 8, right: 8, top: 4, bottom: 4 })
           .borderRadius(this.cardRadius()).backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 数据源卡 — 对齐 Android item 2 (:307-345): 单行卡 标题+URL+刷新;
          //    Loading 态图标位转圈占位(行高稳定); Failed/Empty 提示行挂卡底 ──
          Column() {
            Row() {
              Text($r('app.string.holiday_data_source'))
                .fontSize(SettingsLayout.cardTitleStyle.fontSize)
                .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
                .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
                .fontColor(colors(this.isDark).onSurface);
              Text($r('app.string.holiday_source_label'))
                .fontSize(SettingsLayout.descriptionStyle.fontSize)
                .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1).margin({ left: 10 });
              // HolidayDataSourceAction (kt:527-560): 48dp 盒恒占位, loading/loaded 行高稳定
              Stack() {
                if (this.dataSourceLoading) {
                  LoadingProgress().width(18).height(18).padding(2).color(colors(this.isDark).primary);
                } else {
                  Image($r('app.media.ic_refresh'))
                    .width(20).height(20).fillColor(colors(this.isDark).onSurfaceVariant)
                    .accessibilityText($r('app.string.holiday_data_refresh'));
                }
              }
              .width(48).height(48)
              .onClick(() => {
                if (!this.dataSourceLoading) { this.loadYearData(true); }
              });
            }.width('100%').alignItems(VerticalAlign.Center);

            if (this.yearDataState === 'failed' || this.refreshFailed) {
              Text($r('app.string.holiday_data_failed'))
                .fontSize(SettingsLayout.descriptionStyle.fontSize)
                .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                .fontColor(colors(this.isDark).error)
                .width('100%').margin({ top: 4, bottom: 6 });
            }
          }.width('100%').padding({ left: 16, right: 16, top: 6, bottom: 6 })
           .borderRadius(this.cardRadius()).backgroundColor(colors(this.isDark).surfaceContainer);

          // ── issue#44 调休说明卡 — Android kt:350-389: 卡内卡片标题(holiday_makeup_title)
          //    + subtitle + explanation, spacedBy(4); 无外置 SectionHeader; 只切"正在编辑哪张表" ──
          Column({ space: 4 }) {
            Text($r('app.string.holiday_makeup_title'))
              .fontSize(SettingsLayout.cardTitleStyle.fontSize)
              .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
              .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
              .fontColor(colors(this.isDark).onSurface).width('100%');
            Text(this.activeTableId === 0
              ? $r('app.string.holiday_makeup_no_table') as ResourceStr
              : $r('app.string.holiday_makeup_subtitle') as ResourceStr)
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant).width('100%');
            Text($r('app.string.holiday_mapping_explanation'))
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');
            if (this.activeTableId !== 0 && this.tables.length > 1) {
              // SingleChoiceDropdown (Material 分支): title(titleSmall) 在上 + spacedBy(8) +
              // FilledTonalButton 值面 Medium 档 (min56 / titleMedium16 / 尾图标 24 gap8 / 全圆角)
              Column({ space: 8 }) {
                Text($r('app.string.schedule_switch_table'))
                  .fontSize(SettingsLayout.itemStyle.fontSize)
                  .lineHeight(SettingsLayout.itemStyle.lineHeight)
                  .fontWeight(SettingsLayout.itemStyle.fontWeight)
                  .fontColor(colors(this.isDark).onSurface).width('100%');
                Select(this.tableOptions())
                  .selected(this.tableSelectedIndex())
                  .value(this.tableSelectedLabel())
                  .font({ size: 16, weight: FontWeight.Medium })
                  .fontColor(colors(this.isDark).onSecondaryContainer)
                  .selectedOptionFont({ size: 16, weight: FontWeight.Medium })
                  .optionFont({ size: 16 })
                  .selectedOptionBgColor(colors(this.isDark).secondaryContainer)
                  .backgroundColor(colors(this.isDark).secondaryContainer)
                  .borderRadius(28)
                  .padding({ left: 24, right: 24, top: 16, bottom: 16 })
                  .constraintSize({ minHeight: 56 })
                  .width('100%')
                  .onSelect((index: number): void => {
                    const picked: TimeTableEntity | undefined = this.tables[index];
                    if (picked !== undefined) {
                      this.switchTransferTable(picked.id);
                    }
                  });
              }
              .width('100%').margin({ top: 4 });
            }
          }.width('100%').padding(16).borderRadius(this.cardRadius())
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 映射卡们 — 一个放假日段一组, 初次折叠 (Android :611-652)
          ForEach(this.transferGroups(), (g: TransferGroup) => {
            Column() {
              Row() {
                Column({ space: SettingsLayout.descriptionGap }) {
                  Text(g.name.length > 0 ? holidayDisplayName(g.name) : this.slash(g.dates[0]))
                    .fontSize(SettingsLayout.itemStyle.fontSize)
                    .lineHeight(SettingsLayout.itemStyle.lineHeight)
                    .fontWeight(SettingsLayout.itemStyle.fontWeight)
                    .fontColor(colors(this.isDark).onSurface);
                  Text(g.start === g.end ? this.slash(g.start) : `${this.slash(g.start)} – ${this.slash(g.end)}`)
                    .fontSize(SettingsLayout.descriptionStyle.fontSize)
                    .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                    .fontColor(colors(this.isDark).onSurfaceVariant);
                }.alignItems(HorizontalAlign.Start).layoutWeight(1);
                Stack() {
                  Image($r('app.media.ic_expand_more'))
                    .width(24).height(24).fillColor(colors(this.isDark).onSurfaceVariant)
                    .rotate({ angle: this.expandedGroups.indexOf(g.key) >= 0 ? 180 : 0 });
                }.width(48).height(48)
              }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
               .constraintSize({ minHeight: 48 })
               .alignItems(VerticalAlign.Center)
               .onClick((): void => { this.toggleGroup(g.key); });

              if (this.expandedGroups.indexOf(g.key) >= 0) {
                Column({ space: 8 }) {
                  ForEach(g.dates, (dateKey: string) => {
                    this.TransferRow(dateKey, g.segId);
                  }, (dateKey: string) => `${dateKey}-${this.pickRevision}`);
                }.width('100%').padding({ left: 16, right: 16, bottom: 12 });
              }
            }.width('100%').borderRadius(this.cardRadius())
             .backgroundColor(colors(this.isDark).surfaceContainer);
          }, (g: TransferGroup) => JSON.stringify([g.key, g.name, g.start, g.end, g.dates]));

          // ── 日期管理 — 对齐 Android settings_holiday_dates header + HolidayDateManagementRow
          //    (:575-599): 范围所有课表共用(scope 文案), 每段行尾编辑钮进弹窗, 网络段同样开放 ──
          this.GroupHeaderCard($r('app.string.settings_holiday_dates'), 'dates', $r('app.string.settings_holiday_dates_scope'));
          if (this.expandedGroups.indexOf('dates') >= 0) {
            Column({ space: SettingsLayout.cardGap }) {
              ForEach(this.dateManagementRows(), (row: HolidayDateRow) => {
                Row() {
                  Column({ space: SettingsLayout.descriptionGap }) {
                    Text(row.seg.name.length > 0 ? holidayDisplayName(row.seg.name) : this.segmentDateLabel(row.seg))
                      .fontSize(SettingsLayout.itemStyle.fontSize)
                      .lineHeight(SettingsLayout.itemStyle.lineHeight)
                      .fontWeight(SettingsLayout.itemStyle.fontWeight)
                      .fontColor(colors(this.isDark).onSurface);
                    Text(this.segmentDateLabel(row.seg))
                      .fontSize(SettingsLayout.descriptionStyle.fontSize)
                      .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                      .fontColor(colors(this.isDark).onSurfaceVariant);
                    Text(this.typeLabel(row.seg.type))
                      .fontSize(SettingsLayout.descriptionStyle.fontSize)
                      .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                      .fontColor(colors(this.isDark).onSurfaceVariant);
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                  Stack() {
                    Image($r('app.media.ic_edit'))
                      .width(24).height(24).fillColor(colors(this.isDark).onSurfaceVariant)
                      .accessibilityText($r('app.string.holiday_transfer_edit_segment'));
                  }.width(48).height(48)
                   .onClick(() => { this.openSegmentEditor(row.seg); });
                }.width('100%').padding({ top: 8, bottom: 8, left: 16, right: 16 })
                 .alignItems(VerticalAlign.Center)
                 .borderRadius(this.cardRadius()).backgroundColor(colors(this.isDark).surfaceContainer);
              }, (row: HolidayDateRow) => JSON.stringify([row.key, row.seg]));

              Button($r('app.string.holiday_add_entry'))
                .fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).onSecondaryContainer)
                .backgroundColor(colors(this.isDark).secondaryContainer)
                .constraintSize({ minHeight: 48 })
                .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                .borderRadius(SleepyShapes.large).width('100%')
                .onClick(() => { this.openNewSegmentEditor(); });
            }.width('100%').padding({ top: SettingsLayout.cardGap });
          }

          // 维护组 — 对齐 Android settings_holiday_maintenance 折叠组 (:475-507): 孤儿映射 + 已删除段
          if (this.orphanEntries().length > 0 || this.removedSegments().length > 0) {
            this.GroupHeaderCard($r('app.string.settings_holiday_maintenance'), 'maintenance');
            if (this.expandedGroups.indexOf('maintenance') >= 0) {
              Column({ space: SettingsLayout.cardGap }) {
                if (this.orphanEntries().length > 0) {
                  // HolidayOrphanCard (kt:731-780): h16v12 + spacedBy(4) + cardTitleStyle
                  // onSurfaceVariant + 行 v4 + bodyMedium14; 清除钮 48/large16 secondaryContainer
                  Column({ space: 4 }) {
                    Text($r('app.string.holiday_transfer_orphan_title'))
                      .fontSize(SettingsLayout.cardTitleStyle.fontSize)
                      .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
                      .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
                      .fontColor(colors(this.isDark).onSurfaceVariant).width('100%');
                    Text($r('app.string.holiday_transfer_orphan_hint'))
                      .fontSize(SettingsLayout.descriptionStyle.fontSize)
                      .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                      .fontColor(colors(this.isDark).onSurfaceVariant).width('100%');
                    ForEach(this.orphanEntries(), (entry: HolidayTransferEntry) => {
                      Row() {
                        Text(`${this.slash(entry.sourceDate)} → ${this.slash(entry.targetDate)} (${this.localDayName(this.dowOfDate(entry.targetDate))})`)
                          .fontSize(SettingsLayout.itemStyle.fontSize)
                          .lineHeight(SettingsLayout.itemStyle.lineHeight)
                          .fontColor(colors(this.isDark).onSurfaceVariant)
                          .layoutWeight(1);
                        Button($r('app.string.holiday_transfer_clear'))
                          .fontSize(14).fontWeight(FontWeight.Medium)
                          .fontColor(colors(this.isDark).onSecondaryContainer)
                          .backgroundColor(colors(this.isDark).secondaryContainer)
                          .height(48).borderRadius(SleepyShapes.large)
                          .onClick((): void => { this.saveTransfer(entry.sourceDate, null, 'orphan'); });
                      }.width('100%').padding({ top: 4, bottom: 4 })
                       .alignItems(VerticalAlign.Center);
                    }, (entry: HolidayTransferEntry) => `${entry.sourceDate}-${entry.targetDate}`);
                  }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
                   .borderRadius(this.cardRadius())
                   .backgroundColor(colors(this.isDark).surfaceContainer);
                }
                if (this.removedSegments().length > 0) {
                  // kt:490-497: SettingsSectionTitle(holiday_removed_section) 在卡外;
                  // HolidayRemovedCard (kt:891-935): h16v8, 行 v6, name 与日期均 itemStyle
                  // 均 onSurfaceVariant, Spacer12 + 恢复钮 48/large16, 行间 hairline 分隔线
                  Column() {
                    SettingsSectionTitle({ title: $r('app.string.holiday_removed_section') });
                    Column() {
                      ForEach(this.removedSegments(), (seg: HolidayOverrideEntry, index: number) => {
                        Column() {
                          Row() {
                            Text(seg.name.length > 0 ? holidayDisplayName(seg.name) : this.slash(seg.start))
                              .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight)
                              .fontColor(colors(this.isDark).onSurfaceVariant)
                              .layoutWeight(1);
                            Text(this.segmentDateLabel(seg))
                              .fontSize(SettingsLayout.itemStyle.fontSize)
                              .lineHeight(SettingsLayout.itemStyle.lineHeight)
                              .fontColor(colors(this.isDark).onSurfaceVariant);
                            Column().width(12);
                            Button($r('app.string.holiday_restore'))
                              .fontSize(14).fontWeight(FontWeight.Medium)
                              .fontColor(colors(this.isDark).onSecondaryContainer)
                              .backgroundColor(colors(this.isDark).secondaryContainer)
                              .height(48).borderRadius(SleepyShapes.large)
                              .onClick(() => { this.restoreRange(seg.id); });
                          }.width('100%').padding({ top: 6, bottom: 6 })
                           .alignItems(VerticalAlign.Center);
                          if (index !== this.removedSegments().length - 1) {
                            Divider().strokeWidth(SettingsLayout.dividerThickness)
                              .color(colors(this.isDark).outlineVariant)
                              .opacity(SettingsAlpha.hairline);
                          }
                        }.width('100%');
                      }, (seg: HolidayOverrideEntry, index: number) => `${seg.id}-${index}-${this.removedSegments().length}`);
                    }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
                     .borderRadius(this.cardRadius())
                     .backgroundColor(colors(this.isDark).surfaceContainer);
                  }.width('100%');
                }
              }.width('100%').padding({ top: SettingsLayout.cardGap });
            }
          }

        }
        .width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1).scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
    }
    .width('100%').height('100%');
  }

  // 折叠组标题卡 — 对齐 Android HolidayGroupHeader → AccordionHeader
  // (AccordionControls.kt:175-206: h16v8 + min48 + chevron 48 热区包 24 图标 rotate180)
  @Builder GroupHeaderCard(title: ResourceStr, groupKey: string, subtitle?: ResourceStr) {
    Row() {
      Column({ space: SettingsLayout.descriptionGap }) {
        Text(title)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface);
        if (subtitle !== undefined) {
          Text(subtitle)
            .fontSize(SettingsLayout.descriptionStyle.fontSize)
            .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant);
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Stack() {
        Image($r('app.media.ic_expand_more'))
          .width(24).height(24).fillColor(colors(this.isDark).onSurfaceVariant)
          .rotate({ angle: this.expandedGroups.indexOf(groupKey) >= 0 ? 180 : 0 });
      }.width(48).height(48)
    }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
     .constraintSize({ minHeight: 48 })
     .alignItems(VerticalAlign.Center)
     .borderRadius(this.cardRadius())
     .backgroundColor(colors(this.isDark).surfaceContainer)
     .onClick((): void => { this.toggleGroup(groupKey); });
  }

  /**
   * 段编辑弹窗 — 对齐 Android HolidayRangeEditDialog (:838-933):
   * 起止日期(输入+日历选择) + 名称 + 类型单选 + 校验 end>=start 禁保存 + 编辑态删除。
   * target 为网络段时已挂 sourceKey, 保存/删除按该键整段挂接替换。
   */
  @Builder
  HolidayRangeEditDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick(() => { this.editTarget = null; });

      if (this.glass()) {
        // glass 壳 — kt:955-1048 HolidayRangeEditDialog: NativeGlassAlertContent 几何,
        // 标题默认 → glass 17/21 SemiBold; text = 滚动列 spacedBy12 (删除块仅 classic);
        // confirm 槽 = DialogActionButtons(save/cancel/third=delete_range thirdDestructive,
        // kt:1027-1039), 自带 glass 分支与 inset16, 外面不再包 padding。
        Column() {
          Column() {
            Text(this.editIsNew ? $r('app.string.holiday_add_title') : $r('app.string.holiday_edit_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              Column({ space: 12 }) {
                this.HolidayEditTextContent();
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start);
            }
            .align(Alignment.TopStart)
            .width('100%')
            .constraintSize({ maxHeight: 480 })
            .scrollBar(BarState.Off);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.save')),
            onConfirm: (): void => { this.saveRange(); },
            confirmEnabled: this.editDatesValid(),
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.editTarget = null; },
            thirdText: this.editIsNew ? '' : getContext(this).resourceManager.getStringSync($r('app.string.holiday_delete_range')),
            onThird: (): void => { this.deleteRange(); },
            thirdDestructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width('100%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .borderRadius(dialogShellRadius(true))
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
      Column({ space: 12 }) {
        Text(this.editIsNew ? $r('app.string.holiday_add_title') : $r('app.string.holiday_edit_title'))
          .fontSize(SleepyTypography.titleLarge.fontSize).lineHeight(SleepyTypography.titleLarge.lineHeight)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%');

        Scroll() {
          Column({ space: 12 }) {
            this.HolidayEditTextContent();
          }.width('100%').alignItems(HorizontalAlign.Start);
        }
        .align(Alignment.TopStart)
        .width('100%')
        .flexShrink(1)
        .scrollBar(BarState.Off);

        if (!this.editIsNew) {
          // kt:1017-1024 删除 = DialogActionButtons(destructive) 单键 (classic 才在 text 内)
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.holiday_delete_range')),
            onConfirm: (): void => { this.deleteRange(); },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }

        // kt:1040-1048 confirm=Button(save, enabled=datesValid) / dismiss=FilledTonalButton(cancel)
        // M3 rc01 默认 Button: MinHeight=40 (ButtonSmallTokens, javap 实证), shape=CornerFull 胶囊,
        // ContentPadding=h24v8, labelLarge14 Medium; AlertDialog FlowRow 尾对齐 spacedBy8
      Row({ space: 8 }) {
        Button($r('app.string.cancel'))
          .fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(20)
          .constraintSize({ minHeight: 40 })
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .onClick(() => { this.editTarget = null; });
        Button($r('app.string.save'))
          .fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onPrimary)
          .backgroundColor(colors(this.isDark).primary)
          .borderRadius(20)
          .constraintSize({ minHeight: 40 })
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .enabled(this.editDatesValid())
          .onClick(() => { this.saveRange(); });
      }.width('100%').justifyContent(FlexAlign.End);
      }
      .width('84%')
      .constraintSize({ maxWidth: dialogShellMaxWidth(false), maxHeight: '90%' })
      .onClick((): void => {})
      .padding(24)
      .borderRadius(28)
      .backgroundColor(colors(this.isDark).surfaceContainerHigh)
      .shadow({ radius: 16, color: '#20000000' });
      }
    }
    .width('100%').height('100%');
  }

  /** 段编辑弹窗 text 列 — kt:962-1016 (两分支共用: scope 提示 + 起止日期 + 名称 + 类型单选 + 校验行) */
  @Builder
  HolidayEditTextContent() {
      Text($r('app.string.settings_holiday_dates_scope'))
        .fontSize(SettingsLayout.descriptionStyle.fontSize)
        .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%');

      // kt:969-982 起止日期 — DatePickerField(isError)
      DatePickerField({
        value: this.editStart,
        label: getContext(this).resourceManager.getStringSync($r('app.string.holiday_name_label_date')),
        isError: this.editStart.trim().length > 0 && !isValidDateKey(this.editStart),
        isDark: this.isDark,
        onValueChange: (v: string): void => { this.editStart = v; }
      })
        .width('100%');
      DatePickerField({
        value: this.editEnd,
        label: getContext(this).resourceManager.getStringSync($r('app.string.holiday_name_label_end')),
        isError: this.editEnd.trim().length > 0 &&
          (!isValidDateKey(this.editEnd) || (isValidDateKey(this.editStart) && this.editEnd < this.editStart)),
        isDark: this.isDark,
        onValueChange: (v: string): void => { this.editEnd = v; }
      })
        .width('100%');

      // kt:983-991 名称 TextField label 浮起形态
      HolidayNameField({
        value: this.editName,
        label: getContext(this).resourceManager.getStringSync($r('app.string.holiday_name_label')),
        isDark: this.isDark,
        onValueChange: (v: string): void => { this.editName = v; }
      })
        .width('100%');

      // 类型单选 — 对齐 Android selectableGroup 两个 RadioButton
      Column() {
        Row() {
          Radio({ value: TYPE_PUBLIC_HOLIDAY, group: 'holiday_edit_type' })
            .checked(this.editType === TYPE_PUBLIC_HOLIDAY)
            .onChange((on: boolean) => { if (on) { this.editType = TYPE_PUBLIC_HOLIDAY; } });
          Text(getContext(this).resourceManager.getStringSync($r('app.string.holiday_type_holiday')))
            .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurface).margin({ left: 12 });
        }.width('100%').constraintSize({ minHeight: 48 });

        Row() {
          Radio({ value: TYPE_TRANSFER_WORKDAY, group: 'holiday_edit_type' })
            .checked(this.editType === TYPE_TRANSFER_WORKDAY)
            .onChange((on: boolean) => { if (on) { this.editType = TYPE_TRANSFER_WORKDAY; } });
          Text(getContext(this).resourceManager.getStringSync($r('app.string.holiday_type_workday')))
            .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurface).margin({ left: 12 });
        }.width('100%').constraintSize({ minHeight: 48 });
      }.width('100%');

      if (this.showEditDateError()) {
        Text($r('app.string.holiday_date_invalid'))
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(colors(this.isDark).error)
          .width('100%');
      }
  }

  /** 弹窗日期行 — label + 手动输入 + 日历图标 (Android DatePickerField 同构);
   *  which: 'start'/'end' 区分写入字段 (Resource 对象无法用 === 比较, 禁作判别参数) */
}

/** kt:983-991 TextField(label=holiday_name_label) — M3 filled 浮起标签形态 */
@Component
struct HolidayNameField {
  @Prop @Watch('syncText') value: string = '';
  @Prop label: string = '';
  @Prop isDark: boolean = false;
  onValueChange?: (value: string) => void;
  @State text: string = '';
  @State focused: boolean = false;

  aboutToAppear(): void { this.text = this.value; }
  private syncText(): void { this.text = this.value; }
  private floated(): boolean { return this.focused || this.text !== ''; }

  build() {
    Column() {
      if (this.floated()) {
        Text(this.label)
          .fontSize(12)
          .fontColor(this.focused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
          .width('100%')
          .margin({ bottom: 4 });
      }
      TextInput({ text: this.text, placeholder: this.floated() ? '' : this.label })
        .fontSize(16)
        .fontColor(colors(this.isDark).onSurface)
        .placeholderColor(colors(this.isDark).onSurfaceVariant)
        .caretColor(colors(this.isDark).primary)
        .backgroundColor(Color.Transparent)
        .borderRadius(0)
        .padding(0)
        .height(24)
        .maxLines(1)
        .width('100%')
        .onFocus(() => { this.focused = true; })
        .onBlur(() => { this.focused = false; })
        .onChange((v: string): void => {
          this.text = v;
          if (this.onValueChange) { this.onValueChange(v); }
        });
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .borderRadius(SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest);
  }
}

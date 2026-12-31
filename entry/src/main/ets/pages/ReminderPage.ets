/**
 * ReminderPage — 提醒
 * 完整翻译 ReminderScreen.kt (b356e2349 版 1564 行)
 * 保留: 总开关卡 + 每日提醒卡(时间选择 + 示例) + 每节课前提醒卡(分钟 + 横幅 + 流体云 + 字段选择)
 *       + 假期规则卡 + 上课勿扰卡 + 后台可靠性卡 + 课表提醒作用域卡
 * 平台差异: Android 用 rememberLauncherForActivityResult 请求 POST_NOTIFICATIONS;
 *           HarmonyOS 由 reminderAgentManager 调度, 总开关仅写 pref + schedule/cancel。
 *           Android exactAlarmAllowed 对应鸿蒙"代理提醒发布能力":
 *           系统发布过代理提醒(getValidReminders 非空) = 精确(ready);
 *           最近一次排程失败且一条未发布 = 降级(degraded); 权限未授 = 缺失(missing),
 *           口径对齐 BackgroundReliabilitySnapshot.reminderTransportState()。
 *           Android 厂商电池页候选链(BatteryOptimizationIntents.kt)在鸿蒙无对应
 *           settings action, 可靠性卡电池行点击落应用通知设置页(可管理后台行为)。
 *
 * 本次补齐的两处缺口(对齐 Android ReminderScreen.kt):
 *   1. 明日预告 — Android 第 269-270 / 1072-1087 / 1300 行:
 *      「明日预告」开关 + 「明日预告时间」选择器 + 明日预览文本。
 *      鸿蒙端调度侧见 widgets/CourseNotificationScheduler.ets 的 scheduleTomorrowReminder()
 *      (对应 Android NOTIFY_TOMORROW_DAILY = 1002)。
 *   2. 预览文本 — Android 第 194-247 行的 buildDailyPreviewText /
 *      buildBeforeClassPreviewText 读真实课表算文本, 鸿蒙端原来写死示例文案。
 *      算法搬到 widgets/ReminderPreview.ets, 与通知正文共用同一套取课函数。
 */
import { router, promptAction } from '@kit.ArkUI';
import notificationManager from '@ohos.notificationManager';
import reminderAgentManager from '@ohos.reminderAgentManager';
import { formInfo, formProvider } from '@kit.FormKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { openAppDetails } from '../utils/AppDetailsSettings';
import { AppPrefs, BEFORE_CLASS_MODE_BANNER, BEFORE_CLASS_MODE_FLUID, getCurrentTableId } from '../utils/AppPrefs';
import { ReminderPrefs, setSummaryViaCalendar } from '../utils/ReminderPrefs';
import { requestCalendarPermissions } from '../utils/SystemCalendarManager';
import { HolidayReminderPolicy } from '../widgets/HolidayReminderPolicy';
import { ClassDndScheduler } from '../widgets/ClassDndScheduler';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { SettingsCard, SettingsChoiceControl } from '../components/SettingsCards';
import {
  SettingsLayout, SettingsGroupedContent, SettingsGroupedList, SettingsListRow
} from '../components/SettingsLayout';
import {
  STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS
} from '../components/DockThemeSelector';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { TimeTableEntity } from '../model/ScheduleData';
import { CourseNotificationScheduler, ReminderScheduleOutcome } from '../widgets/CourseNotificationScheduler';
import { resolveReminderTableScope } from '../widgets/ReminderTableScope';
import {
  startTestCast, stopLiveCard, isLiveCardCasting,
  checkFluidCastGate, FluidCastGate,
  requestNotificationPermissionOnce as requestLiveCardNotificationPermissionOnce
} from '../utils/LiveCard';
import {
  ReminderSchedulePreview, loadReminderSchedulePreview,
  buildDailyPreviewText, buildBeforeClassPreviewText
} from '../widgets/ReminderPreview';
import {
  dialogShellScrim, dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellBackground, dialogShellBlur,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap, dialogContentPadding,
  dialogBodyFontSize, dialogBodyLineHeight, dialogActionsPadding,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import { DialogActionButtons } from '../components/DialogActionButtons';
import { MaterialTimePickerDialog } from '../components/MaterialTimePickerDialog';
import { tpPad2 } from '../components/TimePickerGeometry';

/** 提醒后台可靠性快照 — 对齐 Android BackgroundReliabilitySnapshot 的平台可用部分 */
class ReminderReliabilityState {
  notificationPermission: boolean | null = null;
  /** Android exactAlarmAllowed 的鸿蒙等价: 代理提醒发布能力; null = 未知 */
  schedulerAvailable: boolean | null = null;
  batteryOptimizationIgnored: boolean | null = null;
  widgetBound: boolean | null = null;
  vendorAvailable: boolean | null = null;
  promotedAvailable: boolean | null = null;
}

/** 每日摘要时间选择目标 — 对齐 Android DailyReminderTimeTarget */
enum DailyReminderTimeTarget {
  Today = 0,
  Tomorrow = 1
}

/** Android TableReminderViewModel.PendingWrite — target=目标值, returned=写入已回执 */
class PendingTableWrite {
  target: boolean = false;
  returned: boolean = false;
}

/**
 * ReminderCardShell — Android ReminderScreen.kt:1466-1480 ReminderCard 双分支:
 * Glasmio → SettingsGroupedList { SettingsGroupedContent { content } } (默认 16 内缩);
 * Material → clip(liquidGlass?26:large) + surfaceContainer + 左右 16; 上下内距由行提供。
 * ArkTS 禁止向 @Builder 方法参数传含 this 的 lambda(arkts-no-standalone-this),
 * 故用 @Component + @BuilderParam 尾随闭包承载(与 SettingsGroupedList 同法)。
 */
interface ReminderToggleRowParams {
  title: ResourceStr;
  subtitle: ResourceStr;
  checked: boolean;
  onCheckedChange: (v: boolean) => void;
  showTopSeparator?: boolean;
}

interface ReminderSwitchRowParams {
  icon: string;
  title: ResourceStr;
  subtitle: ResourceStr;
  checked: boolean;
  onCheckedChange: (v: boolean) => void;
  minRowHeight?: number;
}

interface TableSwitchParams {
  table: TimeTableEntity;
}

/** 开关行参数 — ArkTS 显式 interface (arkts-no-untyped-obj-literals) */
interface ReminderTimeRowParams {
  label: ResourceStr;
  time: string;
  example: string;
  onTap: () => void;
}

interface ReminderRowSwitchParams {
  checked: boolean;
  onCheckedChange: (v: boolean) => void;
}

@Component
struct ReminderCardShell {
  @BuilderParam content: () => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  build() {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      // 上下内距只由行(或卡内文字段)提供, 卡片不再叠加一层
      SettingsGroupedList() {
        SettingsGroupedContent({ verticalInset: 0, verticalSpace: 0 }) {
          this.content()
        }
      }
    } else {
      Column() {
        this.content()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS
        ? SettingsLayout.liquidGlassGroupShapeRadius() : SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer)
      .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset })
    }
  }
}

@Entry
@Component
struct ReminderPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsFooter/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** Android LocalMaterialOptionRowInset 根默认 0.dp (SettingsLayout.kt:61) */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;
  @State masterEnabled: boolean = false;
  @State dailyEnabled: boolean = false;
  @State dailyTime: string = '07:00';
  /** 时间弹窗控制器与参数快照 (openDailyTimePicker 写入, 弹窗每次 open() 时现取) */
  private dailyTimeController: CustomDialogController | null = null;
  private dailyPickerHour: number = 7;
  private dailyPickerMinute: number = 0;
  private dailyPickerTarget: DailyReminderTimeTarget = DailyReminderTimeTarget.Today;
  @State todayEnabled: boolean = true;
  @State tomorrowEnabled: boolean = false;
  @State tomorrowTime: string = '22:00';
  @State beforeClassEnabled: boolean = false;
  @State beforeClassMins: number = 10;
  /** Android minutesInput — 可空原始输入, debounce 500ms 后 coerceIn(1,999) 落库 */
  @State minutesInput: string = '10';
  private minutesDebounceTimer: number = -1;
  /** 课前提醒形态(互斥 tab, #105) — "banner" | "fluid" */
  @State beforeClassMode: string = BEFORE_CLASS_MODE_BANNER;
  /** 形态派生: 流体分支可见性 — 对齐 Android fluidEnabled */
  @State fluidEnabled: boolean = false;
  @State fluidPrimary: string = 'room';
  /** 测试投放进行中 — 对齐 Android fluidTesting */
  @State fluidTesting: boolean = false;
  private testPollTimer: number = -1;
  @State notificationError: string = '';
  /** 系统没有给应用开放代理提醒, 任何提醒都不会响 */
  @State reminderDenied: boolean = false;
  @State summaryInCalendar: boolean = false;
  /** 投放闸门拦截弹窗正文; 空串 = 弹窗关闭 */
  @State fluidGateMessage: string = '';
  /** 真实课表预览数据 — 对齐 Android 的 schedulePreview state */
  @State preview: ReminderSchedulePreview | null = null;
  @State dateRulesEnabled: boolean = false;
  @State publicHolidayReminder: boolean = true;
  @State transferHolidayReminder: boolean = true;
  @State makeupWorkdayReminder: boolean = true;
  @State ordinaryWeekendReminder: boolean = true;
  @State classDndEnabled: boolean = false;
  @State tableReminderExpanded: boolean = false;
  @State tables: TimeTableEntity[] = [];
  @State tablesLoaded: boolean = false;
  /** Android TableReminderViewModel.PendingWrite(target, returned) — 写入回执 + Room 回声对账 */
  @State pendingWrites: Map<number, PendingTableWrite> = new Map<number, PendingTableWrite>();
  @State reliability: ReminderReliabilityState = new ReminderReliabilityState();
  /** Android reliabilitySnapshot != null — 首轮探测完成后才渲染诊断行 */
  @State reliabilityLoaded: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** Android SettingsLayout.isGlasmioSettings — uiStyle==LiquidGlass 且 GlassHost 在场(全应用恒真) */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  /** 内容区滚动偏移 — 驱动 SleepySubpageScaffold 顶栏滚动变色 (对应 Android nestedScroll 接线) */
  @State scrollY: number = 0;
  /** 内容区 Scroller — 在 onDidScroll 中回填 scrollY, 对齐已迁移子页惯例 */
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.readPrefs();
    await this.loadPreview();
    await this.loadSettings();
  }

  /** 偏好回读 — Android 各 remember 初值在组合期现读; 鸿蒙进页/回前台同款刷新 */
  private readPrefs(): void {
    this.masterEnabled = AppPrefs.isReminderEnabled();
    this.dailyEnabled = AppPrefs.isDailyReminderEnabled();
    this.dailyTime = AppPrefs.getDailyReminderTime();
    this.todayEnabled = ReminderPrefs.isTodayReminderEnabled();
    this.tomorrowEnabled = ReminderPrefs.isTomorrowReminderEnabled();
    this.tomorrowTime = ReminderPrefs.getTomorrowReminderTime();
    this.beforeClassEnabled = AppPrefs.isBeforeClassEnabled();
    this.beforeClassMins = AppPrefs.getBeforeClassMinutes();
    this.minutesInput = String(this.beforeClassMins);
    this.beforeClassMode = AppPrefs.getBeforeClassMode();
    this.fluidEnabled = this.beforeClassMode === BEFORE_CLASS_MODE_FLUID;
    this.fluidPrimary = AppPrefs.getBeforeClassFluidPrimary();
  }

  /**
   * 回前台对账 — 对齐 Android DisposableEffect ON_RESUME(ReminderScreen.kt:308-321):
   * 先对账投放状态(2 分钟窗口到期自停后按钮复位), 再刷可靠性快照。
   */
  onPageShow(): void {
    if (this.fluidTesting && !isLiveCardCasting()) {
      this.fluidTesting = false;
      this.stopTestPolling();
    }
    this.readPrefs();
    this.reminderDenied = this.masterEnabled && CourseNotificationScheduler.agentReminderDenied;
    this.summaryInCalendar = CourseNotificationScheduler.summaryInCalendar;
    this.refreshReliability();
  }

  aboutToDisappear(): void {
    this.stopTestPolling();
    if (this.minutesDebounceTimer !== -1) {
      clearTimeout(this.minutesDebounceTimer);
      this.minutesDebounceTimer = -1;
    }
  }

  /** 3 秒轮询投放存活 — 对齐 Android LaunchedEffect(fluidTesting) { delay(3000); if (!isFluidCastActive()) fluidTesting = false } */
  private startTestPolling(): void {
    this.stopTestPolling();
    this.testPollTimer = setInterval((): void => {
      if (!isLiveCardCasting()) {
        this.fluidTesting = false;
        this.stopTestPolling();
      }
    }, 3000);
  }

  private stopTestPolling(): void {
    if (this.testPollTimer >= 0) {
      clearInterval(this.testPollTimer);
      this.testPollTimer = -1;
    }
  }

  /**
   * 载入真实课表预览 — 对齐 Android ReminderScreen.kt 第 328-330 行的
   * LaunchedEffect(Unit) { schedulePreview = loadReminderSchedulePreview() }。
   *
   * 预览只读当前课表, 不参与提醒调度; 没有可用课表时按 Android 回落静态示例文案。
   */
  private async loadPreview(): Promise<void> {
    try {
      this.preview = await loadReminderSchedulePreview();
    } catch (e) {
      console.error('ReminderPage: loadPreview failed', e);
      this.preview = null;
    }
  }

  private async loadSettings(): Promise<void> {
    this.dateRulesEnabled = HolidayReminderPolicy.isRulesEnabled(getContext(this));
    this.publicHolidayReminder = HolidayReminderPolicy.isPublicHolidayEnabled(getContext(this));
    this.transferHolidayReminder = HolidayReminderPolicy.isTransferHolidayEnabled(getContext(this));
    this.makeupWorkdayReminder = HolidayReminderPolicy.isMakeupWorkdayEnabled(getContext(this));
    this.ordinaryWeekendReminder = HolidayReminderPolicy.isOrdinaryWeekendEnabled(getContext(this));
    this.classDndEnabled = ClassDndScheduler.isEnabled(getContext(this));
    try {
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      // Android observeReminderTables() = 原始表 + resolveReminderTables 折入生效开关
      // (ScheduleRepository.kt:114); 选中口径 = AppPrefs.getCurrentTableId,
      // 与 repo.setTableReminderEnabled 写入事务同一解析, 展示值与写入判定不打架。
      const raw: TimeTableEntity[] = await new ScheduleRepository(db).getAllTables();
      const selectedId: number | null = getCurrentTableId(getContext(this));
      const scope: Map<number, boolean> =
        resolveReminderTableScope(raw, selectedId === null ? -1 : selectedId);
      this.tables = raw.map((t: TimeTableEntity): TimeTableEntity => {
        t.reminderEnabled = scope.get(t.id) === true;
        return t;
      });
    } catch (e) {
      console.error('ReminderPage: load tables failed', e);
    }
    this.tablesLoaded = true;
    await this.refreshReliability();
  }

  private async refreshReliability(): Promise<void> {
    let notificationPermission: boolean | null = null;
    try {
      notificationPermission = await notificationManager.isNotificationEnabled();
    } catch (e) {
      console.warn('ReminderPage: check notification permission failed', e);
    }
    let vendorAvailable: boolean | null = null;
    try {
      vendorAvailable = await liveViewManager.isLiveViewEnabled();
    } catch (e) {
      console.warn('ReminderPage: check live view capability failed', e);
    }
    // Android exactAlarmAllowed → 鸿蒙代理提醒发布能力:
    // 有已发布的代理提醒 = 可用; 最近一次排程报错且一条都没有 = 降级; 其余保持未知。
    let schedulerAvailable: boolean | null = null;
    if (notificationPermission === true && AppPrefs.isReminderEnabled()) {
      try {
        const published = await reminderAgentManager.getValidReminders();
        // 没有已发布的提醒不等于故障: 子开关没开或近几天没课都是如此
        if (published.length > 0) {
          schedulerAvailable = true;
        } else if (this.notificationError !== '' || this.reminderDenied) {
          schedulerAvailable = false;
        }
      } catch (e) {
        console.warn('ReminderPage: getValidReminders failed', e);
      }
    }
    // Android widgetBound(AppWidgetManager 五族 provider) → 鸿蒙已发布卡片数 > 0
    let widgetBound: boolean | null = null;
    try {
      const formsRaw = await formProvider.getPublishedRunningFormInfos();
      const forms: formInfo.RunningFormInfo[] = Array.isArray(formsRaw) ? formsRaw : [];
      widgetBound = forms.length > 0;
    } catch (e) {
      console.warn('ReminderPage: getPublishedRunningFormInfos failed', e);
    }
    // HarmonyOS 无 isIgnoringBatteryOptimizations 等公开探针 → 未知(不适用), 如实降级
    this.reliability = {
      notificationPermission,
      schedulerAvailable,
      batteryOptimizationIgnored: null,
      widgetBound,
      vendorAvailable,
      // Android promoted ongoing notifications have no HarmonyOS equivalent.
      promotedAvailable: null
    } as ReminderReliabilityState;
    this.reliabilityLoaded = true;
  }

  private async requestNotificationPermissionForReliability(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const granted: boolean = await requestLiveCardNotificationPermissionOnce(ctx);
    await this.refreshReliability();
    if (!granted) {
      this.openVendorSettings();
    }
  }

  private reliabilityStatus(value: boolean | null, nullIsNotApplicable: boolean = false): string {
    const rm = getContext(this).resourceManager;
    if (value === null) {
      return rm.getStringSync(nullIsNotApplicable
        ? $r('app.string.reminder_reliability_not_applicable').id : $r('app.string.reminder_reliability_unknown').id);
    }
    return rm.getStringSync(value
      ? $r('app.string.reminder_reliability_ready').id : $r('app.string.reminder_reliability_missing').id);
  }

  private reliabilityText(name: Resource, value: boolean | null, nullIsNotApplicable: boolean = false): string {
    return getContext(this).resourceManager
      .getStringSync(name.id, this.reliabilityStatus(value, nullIsNotApplicable));
  }

  private reminderTransportText(): string {
    const rm = getContext(this).resourceManager;
    // 对齐 Android ReminderScreen.kt:1529-1534 when(reminderTransportState()):
    //   BLOCKED_NOTIFICATION_PERMISSION / DEGRADED_INEXACT_ALARM → degraded;
    //   READY → exactAlarmAllowed ? ready : missing
    let status: string;
    if (this.reliability.notificationPermission === false ||
      this.reliability.schedulerAvailable === false) {
      status = rm.getStringSync($r('app.string.reminder_reliability_degraded').id);
    } else if (this.reliability.schedulerAvailable === true) {
      status = rm.getStringSync($r('app.string.reminder_reliability_ready').id);
    } else {
      status = this.reliabilityStatus(this.reliability.schedulerAvailable);
    }
    return rm.getStringSync($r('app.string.reminder_reliability_exact_alarm').id, status);
  }

  private tableReminderSubtitle(): string {
    return getContext(this).resourceManager
      .getStringSync(this.masterEnabled
        ? $r('app.string.table_reminder_subtitle').id : $r('app.string.table_reminder_master_off').id);
  }

  private isTablePending(table: TimeTableEntity): boolean {
    return this.pendingWrites.has(table.id);
  }

  /** Android SettingsLayout.isGlasmioSettings = LocalUiStyle==LiquidGlass && LocalGlassHost!=null */
  private glasmioSettings(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  /**
   * 每表开关写入 — 对齐 Android TableReminderViewModel.setEnabled +
   * acknowledgeObservedTables(TableReminderScreen.kt:80-108):
   * 一表同时只允许一笔在途写; 写入回执后仍要等列表回声(值等于目标)才释放禁用态;
   * 表被删除同样释放。行展示值 = 数据库值(未决期间 Toggle 禁用防连点)。
   */
  private async toggleTableReminder(table: TimeTableEntity, enabled: boolean): Promise<void> {
    if (this.isTablePending(table)) return;
    const request: PendingTableWrite = { target: enabled, returned: false };
    const next: Map<number, PendingTableWrite> = new Map<number, PendingTableWrite>(this.pendingWrites);
    next.set(table.id, request);
    this.pendingWrites = next;
    try {
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      const repo = new ScheduleRepository(db);
      await repo.setTableReminderEnabled(table.id, enabled);
      if (this.pendingWrites.get(table.id) === request) {
        request.returned = true;
        const raw: TimeTableEntity[] = await repo.getAllTables();
        const selectedId: number | null = getCurrentTableId(getContext(this));
        const scope: Map<number, boolean> =
          resolveReminderTableScope(raw, selectedId === null ? -1 : selectedId);
        this.tables = raw.map((t: TimeTableEntity): TimeTableEntity => {
          t.reminderEnabled = scope.get(t.id) === true;
          return t;
        });
        this.acknowledgeObservedTables();
      }
      await this.refreshReliability();
      await this.applyNotifications();
    } catch (e) {
      console.error('ReminderPage: toggle table reminder failed', e);
      const cleaned: Map<number, PendingTableWrite> = new Map<number, PendingTableWrite>(this.pendingWrites);
      if (cleaned.get(table.id) === request) {
        cleaned.delete(table.id);
        this.pendingWrites = cleaned;
      }
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.table_reminder_save_failed'))
      });
    }
  }

  /** 回声对账 — Android acknowledgeObservedTables: 表不存在或已回显目标值才清 pending */
  private acknowledgeObservedTables(): void {
    if (this.pendingWrites.size === 0) return;
    const next: Map<number, PendingTableWrite> = new Map<number, PendingTableWrite>();
    this.pendingWrites.forEach((request: PendingTableWrite, id: number): void => {
      const table: TimeTableEntity | undefined =
        this.tables.find((t: TimeTableEntity): boolean => t.id === id);
      if (table !== undefined && (!request.returned || table.reminderEnabled !== request.target)) {
        next.set(id, request);
      }
    });
    this.pendingWrites = next;
  }

  /** Android onValueChange: digits 过滤, 空串保留, <=999 才接受 */
  private onMinutesInput(txt: string): void {
    const digits: string = txt.replace(/[^0-9]/g, '');
    if (digits.length === 0) {
      this.minutesInput = '';
    } else {
      const v: number = parseInt(digits, 10) || 0;
      if (v <= 999) {
        this.minutesInput = digits;
      }
    }
    this.scheduleMinutesCommit();
  }

  /** Android LaunchedEffect(minutesInput): debounce 500ms → coerceIn(1,999) 落库 + 重排 */
  private scheduleMinutesCommit(): void {
    if (this.minutesDebounceTimer !== -1) {
      clearTimeout(this.minutesDebounceTimer);
    }
    this.minutesDebounceTimer = setTimeout((): void => {
      this.minutesDebounceTimer = -1;
      if (this.minutesInput.length === 0) {
        return;
      }
      const raw: number = parseInt(this.minutesInput, 10);
      if (Number.isNaN(raw)) {
        return;
      }
      const v: number = Math.max(1, Math.min(999, raw));
      this.beforeClassMins = v;
      AppPrefs.setBeforeClassMinutes(v);
      this.applyNotifications();
    }, 500);
  }

  private async applyNotifications(): Promise<void> {
    try {
      this.notificationError = '';
      const scheduler = new CourseNotificationScheduler(getContext(this));
      const outcome: ReminderScheduleOutcome = await scheduler.scheduleAll();
      this.notificationError = this.describeOutcome(outcome);
      this.reminderDenied = outcome.agentReminderDenied;
      this.summaryInCalendar = outcome.summaryInCalendar;
    } catch (e) {
      console.error('ReminderPage: applyNotifications failed', e);
      this.notificationError = this.pageString($r('app.string.reminder_schedule_failed'));
    }
    await this.refreshReliability();
  }

  private pageString(res: Resource): string {
    return getContext(this).resourceManager.getStringSync(res);
  }

  /** 排程结果说明; 空串 = 全部排好。条数排满只影响较远的课次, 重开应用会补排, 不算错误; 没有权益另由 reminderDenied 说明 */
  private describeOutcome(outcome: ReminderScheduleOutcome): string {
    if (outcome.notificationDisabled) {
      return this.pageString($r('app.string.reminder_permission_denied'));
    }
    if (outcome.failed > 0) {
      return this.pageString($r('app.string.reminder_schedule_failed'));
    }
    return '';
  }

  /** 每日摘要改由系统日历提醒: 取得日历权限后重排一次, 结果由 summaryInCalendar 反映 */
  private async enableSummaryCalendar(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    if (!await requestCalendarPermissions(ctx)) {
      this.notificationError = this.pageString($r('app.string.calendar_permission_denied'));
      return;
    }
    setSummaryViaCalendar(ctx, true);
    await this.applyNotifications();
    if (this.reminderDenied && !this.summaryInCalendar) {
      this.notificationError = this.pageString($r('app.string.reminder_schedule_failed'));
    }
  }

  /** 总开关之下是否真的选了某一种提醒 */
  private hasActiveReminder(): boolean {
    return this.beforeClassEnabled || (this.dailyEnabled && (this.todayEnabled || this.tomorrowEnabled));
  }

  private async onMasterToggle(on: boolean): Promise<void> {
    if (on) {
      // 先跟随手指置为开: 状态一直是关的话, 拒绝授权后没有变化可通知, 开关会停在开的样子
      this.masterEnabled = true;
      const ctx = getContext(this) as common.UIAbilityContext;
      const granted: boolean = await requestLiveCardNotificationPermissionOnce(ctx);
      if (!granted) {
        this.masterEnabled = false;
        AppPrefs.setReminderEnabled(false);
        this.notificationError = this.pageString($r('app.string.reminder_permission_denied'));
        await this.refreshReliability();
        return;
      }
      AppPrefs.setReminderEnabled(true);
      await this.applyNotifications();
    } else {
      // ★ 关闭 master 只设 pref=false + cancelAll; 不覆写子开关
      this.masterEnabled = false;
      this.notificationError = '';
      this.reminderDenied = false;
      AppPrefs.setReminderEnabled(false);
      const scheduler = new CourseNotificationScheduler(getContext(this));
      await scheduler.cancelAll();
    }
  }

  /**
   * 每日摘要时间选择 — 对齐 Android ReminderScreen.kt:1287-1343:
   * 同一个选择器编辑今日/明日两个目标(DailyReminderTimeTarget),
   * 初值解析失败时今日回落 7 点、明日回落 22 点, 24 小时制,
   * 确认 = 写对应偏好 + ReminderRescheduler.request(), 取消 = 只关弹窗。
   * 弹窗 = 自绘 Material 表盘 MaterialTimePickerDialog (与 TimePickerField 同款):
   * 标题 reminder_pick_time, 按钮 action_confirm/action_cancel,
   * 确认 %02d 写偏好 + applyNotifications() (= ReminderRescheduler.request())。
   */
  private openDailyTimePicker(target: DailyReminderTimeTarget): void {
    const selectedTime: string = target === DailyReminderTimeTarget.Today
      ? this.dailyTime : this.tomorrowTime;
    const parts: string[] = selectedTime.split(':');
    const fallbackHour: number = target === DailyReminderTimeTarget.Today ? 7 : 22;
    const h: number = parts.length > 0 && parts[0] !== '' ? Number(parts[0]) : fallbackHour;
    const m: number = parts.length > 1 && parts[1] !== '' ? Number(parts[1]) : 0;
    this.dailyPickerHour = Number.isNaN(h) ? fallbackHour : h;
    this.dailyPickerMinute = Number.isNaN(m) ? 0 : m;
    this.dailyPickerTarget = target;
    if (this.dailyTimeController) {
      this.dailyTimeController.close();
    }
    // builder 必须直接是 @CustomDialog 组件调用 (见 tools/harmony/agc-runtime-contract.test.mjs C1):
    // 写成 this.XxxBuilder() 会在构造时当场执行并得到 undefined, 弹窗永远打不开
    this.dailyTimeController = new CustomDialogController({
      builder: MaterialTimePickerDialog({
        initialHour: this.dailyPickerHour,
        initialMinute: this.dailyPickerMinute,
        titleKey: 'reminder_pick_time',
        confirmKey: 'action_confirm',
        dismissKey: 'action_cancel',
        isDark: this.isDark,
        // kt:1305-1322 确认 %02d → 写对应偏好 + ReminderRescheduler.request()
        onConfirm: (hour: number, minute: number) => {
          const newTime: string = `${tpPad2(hour)}:${tpPad2(minute)}`;
          if (this.dailyPickerTarget === DailyReminderTimeTarget.Today) {
            this.dailyTime = newTime;
            AppPrefs.setDailyReminderTime(newTime);
          } else {
            this.tomorrowTime = newTime;
            ReminderPrefs.setTomorrowReminderTime(newTime);
          }
          this.applyNotifications();
          this.closeDailyTimePicker();
        },
        onDismiss: () => { this.closeDailyTimePicker(); }
      }),
      customStyle: true,
      alignment: DialogAlignment.Center,
      autoCancel: true
    });
    this.dailyTimeController.open();
  }

  private closeDailyTimePicker(): void {
    if (this.dailyTimeController) {
      this.dailyTimeController.close();
      this.dailyTimeController = null;
    }
  }

  /**
   * 今日摘要预览文本 — 对齐 Android 的 todayPreviewText:
   *   schedulePreview?.let { buildDailyPreviewText(context, it.today, R.string.reminder_preview_today_date) }
   *   ?: stringResource(R.string.reminder_daily_preview)
   *
   * 没有课表时按 Android 回落到 reminder_daily_preview 静态示例；
   * 有课表但当天无课时, 使用真实日期的动态"暂无课程"文案。
   */
  private todayPreviewText(): string {
    const p: ReminderSchedulePreview | null = this.preview;
    if (p === null) return getContext(this).resourceManager.getStringSync($r('app.string.reminder_daily_preview'));
    return buildDailyPreviewText(p.today, 'reminder_preview_today_date');
  }

  /**
   * 明日预告预览文本 — 对齐 Android 的 tomorrowPreviewText:
   *   buildDailyPreviewText(context, it.tomorrow, R.string.reminder_preview_tomorrow_date)
   */
  private tomorrowPreviewText(): string {
    const p: ReminderSchedulePreview | null = this.preview;
    if (p === null) return getContext(this).resourceManager.getStringSync($r('app.string.reminder_tomorrow_preview'));
    return buildDailyPreviewText(p.tomorrow, 'reminder_preview_tomorrow_date');
  }

  /**
   * 课前提醒预览文本 — 对齐 Android 的 beforeClassPreviewText:
   *   buildBeforeClassPreviewText(context, it)
   */
  private beforeClassPreviewText(): string {
    const p: ReminderSchedulePreview | null = this.preview;
    if (p === null) return getContext(this).resourceManager.getStringSync($r('app.string.reminder_before_class_preview'));
    return buildBeforeClassPreviewText(p);
  }

  /** 分段选择器文案 — 资源解析成 string(SettingsChoiceControl 收 string[]) */
  private modeLabels(): string[] {
    const rm = getContext(this).resourceManager;
    return [
      rm.getStringSync($r('app.string.reminder_mode_banner')),
      rm.getStringSync($r('app.string.reminder_mode_fluid'))
    ];
  }

  /** 形态切换 — 对齐 Android SettingsChoiceControl.onSelect: 写 mode, 切回横幅真停投放 */
  private onSelectMode(mode: string): void {
    if (mode === this.beforeClassMode) {
      return;
    }
    this.beforeClassMode = mode;
    this.fluidEnabled = mode === BEFORE_CLASS_MODE_FLUID;
    AppPrefs.setBeforeClassMode(mode);
    if (mode === BEFORE_CLASS_MODE_BANNER) {
      // 切回横幅须真正停掉实况投放(仅撤通知不够, 15s 循环会让实况卡复活)
      stopLiveCard();
    }
    this.applyNotifications();
  }

  /**
   * 测试按钮点击路径 — 对齐 Android fluidTestPermissionLauncher + checkFluidCastGate:
   * 通知权限缺失先弹系统授权框(拒绝则停在原地), 通过后过闸门;
   * 闸门拦截弹"拦截弹窗"(列出缺失项), 用户可选"仍要投放"或"去设置"。
   */
  private async onTestClick(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const rm = ctx.resourceManager;
    let notifOk: boolean = false;
    try {
      notifOk = await requestLiveCardNotificationPermissionOnce(ctx);
    } catch (e) {
      console.warn('ReminderPage: notification permission request failed', e);
    }
    if (!notifOk) {
      promptAction.showToast({
        message: rm.getStringSync($r('app.string.reminder_fluid_test_permission_denied'))
      });
      return;
    }
    const gate: FluidCastGate = await checkFluidCastGate(ctx);
    if (gate === FluidCastGate.OK) {
      await this.beginTestCast();
      return;
    }
    const reasons: string[] = [];
    if (gate === FluidCastGate.NOTIFICATION) {
      reasons.push(rm.getStringSync($r('app.string.reminder_fluid_gate_notification')));
    }
    if (gate === FluidCastGate.VENDOR) {
      reasons.push(rm.getStringSync($r('app.string.reminder_fluid_gate_vendor')));
    }
    let message: string = rm.getStringSync($r('app.string.reminder_fluid_gate_message'));
    for (const r of reasons) {
      message = `${message}\n• ${r}`;
    }
    this.fluidGateMessage = message;
  }

  /** 真正发起测试投放 — 闸门放行 / 用户明知降级仍要投放都走这里 */
  private async beginTestCast(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    try {
      const ok: boolean = await startTestCast(ctx);
      if (ok) {
        promptAction.showToast({
          message: getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_test_started'))
        });
        this.fluidTesting = true;
        this.startTestPolling();
      } else {
        promptAction.showToast({
          message: getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_test_start_failed'))
        });
      }
    } catch (e) {
      console.warn('ReminderPage: start test cast failed', e);
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_test_start_failed'))
      });
    }
  }

  private openAppDetailsFallback(ctx: common.UIAbilityContext): void {
    openAppDetails(ctx).catch((e: BusinessError): void => {
      console.warn(`ReminderPage: open app details failed code=${e.code}`);
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.pg_open_settings_failed'))
      });
    });
  }

  /** 去通知设置 — 对齐 Android ACTION_APP_NOTIFICATION_SETTINGS 及应用详情页兜底。 */
  private openVendorSettings(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    notificationManager.openNotificationSettings(ctx).catch((e: BusinessError): void => {
      console.warn(`ReminderPage: open notification settings failed code=${e.code}`);
      this.openAppDetailsFallback(ctx);
    });
  }

  private fluidFieldOptions(): SelectOption[] {
    return [
      { value: this.fluidFieldLabel('name') },
      { value: this.fluidFieldLabel('time') },
      { value: this.fluidFieldLabel('room') },
      { value: this.fluidFieldLabel('countdown') }
    ];
  }

  private fluidFieldSelectedIndex(): number {
    if (this.fluidPrimary === 'name') return 0;
    if (this.fluidPrimary === 'time') return 1;
    if (this.fluidPrimary === 'room') return 2;
    return 3;
  }

  private onFluidFieldSelect(index: number): void {
    let key: string = '';
    if (index === 0) key = 'name';
    else if (index === 1) key = 'time';
    else if (index === 2) key = 'room';
    else if (index === 3) key = 'countdown';
    if (key === '') return;
    this.fluidPrimary = key;
    AppPrefs.setBeforeClassFluidPrimary(key);
    this.applyNotifications();
  }

  /** 结束投放 — 对齐 Android stop action: 失败弹 toast(reminder_fluid_test_stop_failed) */
  private onStopTestClick(): void {
    try {
      stopLiveCard();
      this.fluidTesting = false;
    } catch (e) {
      this.fluidTesting = false;
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_test_stop_failed'))
      });
    }
  }

  private fluidFieldLabel(key: string): string {
    if (key === 'name') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_name'));
    if (key === 'time') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_time'));
    if (key === 'countdown') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_countdown'));
    return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_room'));
  }

  onBackPress(): boolean | void {
    if (this.fluidGateMessage.length > 0) {
      this.fluidGateMessage = '';
      return true;
    }
    return false;
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.reminder_title'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%').height('100%');

      if (this.fluidGateMessage.length > 0) {
        this.FluidGateDialog();
      }
    }
    .width('100%').height('100%');
  }

  /** 投放闸门拦截弹窗 — 列出缺失项, 可选仍要投放或去设置 */
  @Builder
  FluidGateDialog() {
    Column() {
      Column() {
        Column() {
          Text($r('app.string.reminder_fluid_gate_title'))
            .fontSize(dialogTitleFontSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .lineHeight(dialogTitleLineHeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontWeight(dialogTitleWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: dialogTitleGap(this.dockTheme === DOCK_THEME_LIQUID_GLASS) });
          Text(this.fluidGateMessage)
            .fontSize(dialogBodyFontSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .lineHeight(dialogBodyLineHeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');
        }
        .width('100%')
        .padding(dialogContentPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS));
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_gate_go_settings').id),
            onConfirm: (): void => {
              this.fluidGateMessage = '';
              this.openVendorSettings();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_gate_cast_anyway').id),
            onDismiss: (): void => {
              this.fluidGateMessage = '';
              this.beginTestCast();
            },
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS));
      }
      .width(dialogShellWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS), maxHeight: '90%' })
      .margin({ left: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0, right: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0 })
      .borderRadius(dialogShellRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .backgroundColor(dialogShellBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.dockTheme === DOCK_THEME_LIQUID_GLASS), dialogBlurOptions(this.isDark))
      .onClick((): void => {});
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick((): void => { this.fluidGateMessage = ''; });
  }

  @Builder
  TableReminderContent() {
    // Android TableReminderContent(embeddedInGroup = true): 两种风格都是说明在顶、行集在下;
    // 卡面由外层 SettingsCard 提供, 不再卡里套分组列表, 也不用页脚。
    // 液态玻璃卡不给左右内距, 说明自带 cardInset 与底部 controlGap; 经典样式由卡片给左右内距。
    if (this.glasmioSettings()) {
      Column() {
        Text(this.tableReminderSubtitle())
          .width('100%')
          .fontSize(SettingsLayout.descriptionStyle.fontSize).lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset, bottom: SettingsLayout.controlGap });
        this.TableReminderRows(true)
      }
      .width('100%')
    } else {
      Column() {
        Text(this.tableReminderSubtitle())
          .width('100%')
          .fontSize(SettingsLayout.descriptionStyle.fontSize).lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        if (this.tablesLoaded && this.tables.length === 0) {
          // Android classic 空态 = 纯 Text(onSurfaceVariant), 上下 rowInset
          Text($r('app.string.table_reminder_empty'))
            .width('100%')
            .fontSize(SettingsLayout.descriptionStyle.fontSize).lineHeight(SettingsLayout.descriptionStyle.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset });
        }
        this.TableReminderRows(false)
      }
      .width('100%')
    }
  }

  /** 行集 — embeddedInGroup=true 走 SettingsListRow(分隔线/Role.Switch), false 走独立圆角行 */
  @Builder
  TableReminderRows(embeddedInGroup: boolean) {
    if (embeddedInGroup && this.tablesLoaded && this.tables.length === 0) {
      // Android: SettingsGroupedContent(horizontalInset 16, verticalInset 12) { Text(empty) }
      SettingsGroupedContent({
        horizontalInset: 16,
        verticalInset: 12,
        content: (): void => { this.TableReminderEmptyText(); }
      });
    }
    ForEach(this.tables, (table: TimeTableEntity, index: number) => {
      if (embeddedInGroup) {
        // Android kt:222-243 — SettingsListRow(title=表名, trailing=Switch,
        // showTopSeparator = embeddedInGroup || index > 0, showDisclosure=false,
        // onClickRole=Role.Switch, toggleableState, enabled = id !in pending)
        SettingsListRow({
          title: table.name,
          hasOnClick: true,
          isInteractive: !this.isTablePending(table),
          onActivated: (): void => { this.toggleTableReminder(table, !table.reminderEnabled); },
          hasTrailing: true,
          trailing: (): void => { this.TableReminderSwitch({ table: table }); },
          showDisclosure: 0,
          showTopSeparator: true,
          toggleableState: table.reminderEnabled ? 2 : 1,
          interactionRole: AccessibilityRoleType.SWITCH
        });
      } else {
        // Android classic — 行内嵌在外层 SettingsCard 里: 不带卡面与左右内距,
        // toggleable(role Switch, enabled=id!in pending) + 上下 rowInset + 最小高 + spacedBy 12;
        // 表名 itemStyle(14/20 常规), Switch onCheckedChange=null。
        Row({ space: 12 }) {
          Text(table.name)
            .fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontWeight(SettingsLayout.itemStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
          this.TableReminderSwitch({ table: table })
        }
        .width('100%').padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset })
        .constraintSize({ minHeight: SettingsLayout.minRowHeight })
        .accessibilityRole(AccessibilityRoleType.SWITCH)
        .accessibilityChecked(table.reminderEnabled)
        .onClick((): void => {
          if (this.isTablePending(table)) return;
          this.toggleTableReminder(table, !table.reminderEnabled);
        });
      }
    }, (table: TimeTableEntity): string => `reminder-table-${table.id}-${table.reminderEnabled}-${table.name}`);
  }

  @Builder
  TableReminderEmptyText() {
    Text($r('app.string.table_reminder_empty'))
      .fontSize(SettingsLayout.descriptionStyle.fontSize)
      .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
      .fontColor(colors(this.isDark).onSurfaceVariant);
  }

  @Builder
  TableReminderSwitch($$: TableSwitchParams) {
    // Android TableReminderContent: 行值 = 数据库 reminderEnabled(作用域解析已折入),
    // onCheckedChange = null — 整行 toggleable 才是点击面(TableReminderScreen.kt:200-215)
    Toggle({ type: ToggleType.Switch, isOn: $$.table.reminderEnabled })
      .enabled(!this.isTablePending($$.table))
      .selectedColor(colors(this.isDark).primary)
      .hitTestBehavior(HitTestMode.None);
  }

  @Builder
  PageBody() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.notificationError) {
            Text(this.notificationError).width('100%').fontSize(12).fontColor(colors(this.isDark).error).padding(12)
              .onClick((): void => { this.openVendorSettings(); });
          }

          // ── 总开关卡 ──
          ReminderCardShell() {
            // Android 总开关行无 heightIn(min 52), 仅 padding(vertical 4)(ReminderScreen.kt:585)
            this.SwitchRow({ icon: 'bell', title: $r('app.string.reminder_master_title'), subtitle: $r('app.string.reminder_master_sub'), checked: this.masterEnabled, onCheckedChange: (on: boolean) => {
              this.onMasterToggle(on);
            }, minRowHeight: 0 });
          }

          if (this.masterEnabled && !this.hasActiveReminder()) {
            Text($r('app.string.reminder_none_selected')).width('100%').fontSize(13)
              .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 12, right: 12 });
          }

          if (this.masterEnabled && this.reminderDenied) {
            Column({ space: 8 }) {
              Text($r('app.string.reminder_agent_denied')).width('100%').fontSize(13)
                .fontColor(colors(this.isDark).onErrorContainer);
              if (this.dailyEnabled && (this.todayEnabled || this.tomorrowEnabled)) {
                if (this.summaryInCalendar) {
                  Text($r('app.string.reminder_summary_in_calendar')).width('100%').fontSize(13)
                    .fontColor(colors(this.isDark).onErrorContainer);
                } else {
                  Button($r('app.string.reminder_summary_use_calendar'))
                    .width('100%').constraintSize({ minHeight: 40 })
                    .fontSize(14).fontWeight(FontWeight.Medium).borderRadius(SleepyShapes.large)
                    .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                    .fontColor(colors(this.isDark).onPrimary).backgroundColor(colors(this.isDark).primary)
                    .onClick((): void => { this.enableSummaryCalendar(); });
                }
              }
              Button($r('app.string.reminder_use_system_calendar'))
                .width('100%').constraintSize({ minHeight: 40 })
                .fontSize(14).fontWeight(FontWeight.Medium).borderRadius(SleepyShapes.large)
                .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                .fontColor(colors(this.isDark).onPrimary).backgroundColor(colors(this.isDark).primary)
                .onClick((): void => {
                  router.pushUrl({ url: 'pages/ExportPage', params: { openCalendarImport: true } });
                });
            }
            .width('100%').padding(12).borderRadius(SleepyShapes.large)
            .backgroundColor(colors(this.isDark).errorContainer);
          }

          if (this.reliability.notificationPermission === false ||
            this.reliability.schedulerAvailable === false) {
            Button($r('app.string.settings_reminder_permissions_attention'))
              // Android SleepyGlassActionButton(tonal) Material 档 = min40 + large16 + h24v8
              .width('100%').constraintSize({ minHeight: 40 })
              .fontSize(14).fontWeight(FontWeight.Medium).borderRadius(SleepyShapes.large)
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .fontColor(colors(this.isDark).onSecondaryContainer).backgroundColor(colors(this.isDark).secondaryContainer)
              .onClick((): void => { this.scroller.scrollEdge(Edge.Bottom); });
          }

          // ── 课表提醒入口卡 ──
          Column() {
            SettingsCard({
              title: $r('app.string.settings_table_reminder_scope'),
              expanded: this.tableReminderExpanded,
              onToggle: (): void => { this.tableReminderExpanded = !this.tableReminderExpanded; },
              content: (): void => { this.TableReminderContent(); }
            });
          }

          if (this.masterEnabled) {
            // ── 每节课前提醒卡 ──
            ReminderCardShell() {
              this.SwitchRow({ icon: 'school', title: $r('app.string.reminder_before_class_title'), subtitle: $r('app.string.reminder_before_class_sub'), checked: this.beforeClassEnabled, onCheckedChange: (on: boolean) => {
                this.beforeClassEnabled = on;
                AppPrefs.setBeforeClassEnabled(on);
                this.applyNotifications();
              } });
              if (this.beforeClassEnabled) {
                this.SubDivider(false);
                Row() {
                  Text($r('app.string.reminder_before_minutes_label')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                  Blank();
                  // Android ReminderScreen.kt:691-714 — TextField width120 + fieldShape +
                  // fieldColors + suffix(单位 bodyMedium onSurfaceVariant), 输入过滤 digits/<=999/可空
                  Row() {
                    TextInput({ text: this.minutesInput })
                      .layoutWeight(1)
                      .fontSize(16)
                      .fontColor(colors(this.isDark).onSurface)
                      .backgroundColor(Color.Transparent)
                      .padding({ left: 0, right: 4, top: 0, bottom: 0 })
                      .type(InputType.Number)
                      .maxLines(1)
                      .maxLength(3)
                      .onChange((value: string) => { this.onMinutesInput(value); });
                    Text($r('app.string.reminder_before_minutes_unit'))
                      .fontSize(14)
                      .fontColor(colors(this.isDark).onSurfaceVariant);
                  }
                  .width(120)
                  .constraintSize({ minHeight: 56 })
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 16, right: 16 })
                  .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                  .borderRadius(SleepyShapes.medium);
                }.padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.descriptionGap });
                Text(this.beforeClassPreviewText())
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ bottom: SettingsLayout.rowInset });
                this.SubDivider(false);
                // 形态互斥 tab(#105) — 对齐 Android SettingsChoiceControl 二选一:
                // 横幅 = 普通可划通知(手环同步天然兼容); 流体云 = 实况卡片, 带实验标签,
                // 用户自选即接受"系统不支持则无卡片"的代价, 不做静默回落。
                Column() {
                  Text($r('app.string.reminder_mode_label')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                  SettingsChoiceControl({
                    labels: this.modeLabels(),
                    selectedIndex: this.beforeClassMode === BEFORE_CLASS_MODE_FLUID ? 1 : 0,
                    onSelect: (index: number): void => {
                      this.onSelectMode(index === 1 ? BEFORE_CLASS_MODE_FLUID : BEFORE_CLASS_MODE_BANNER);
                    }
                  })
                    .margin({ top: SettingsLayout.controlGap });
                  if (this.beforeClassMode === BEFORE_CLASS_MODE_FLUID) {
                    Row() {
                      // Android SettingsLayout.itemStyle → 14 常规
                      Text($r('app.string.reminder_fluid_title'))
                        .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight)
                        .fontColor(colors(this.isDark).onSurface);
                      // Android labelSmall = 11sp; 胶囊底 = primary.copy(alpha = 0.12f)
                      Text($r('app.string.reminder_experimental_tag')).fontSize(11).fontWeight(FontWeight.Medium)
                        .fontColor(colors(this.isDark).primary)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(50)
                        .backgroundColor(withAlpha(colors(this.isDark).primary, 0.12))
                        .margin({ left: 6 });
                    }.margin({ top: 8, bottom: 4 });
                    Text($r('app.string.reminder_mode_fluid_sub')).fontSize(12)
                      .fontColor(colors(this.isDark).onSurfaceVariant);
                  } else {
                    Text($r('app.string.reminder_mode_banner_sub')).fontSize(12)
                      .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 8 });
                  }
                }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset });
                if (this.fluidEnabled) {
                  this.SubDivider(false);
                  Column() {
                    Text($r('app.string.reminder_fluid_fields')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                    // Android SingleChoiceDropdown: title(=fields_hint, titleSmall)在上,
                    // FilledTonalButton 值面在下, 二者 spacedBy(8.dp)
                    Text($r('app.string.reminder_fluid_fields_hint'))
                      .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight)
                      .fontColor(colors(this.isDark).onSurface)
                      .margin({ top: 6 });
                    Select(this.fluidFieldOptions())
                      .selected(this.fluidFieldSelectedIndex())
                      .value(this.fluidFieldLabel(this.fluidPrimary))
                      // Android SingleChoiceDropdown.kt:147 buttonHeight=MediumContainerHeight(56),
                      // textStyleFor(56)=titleMedium(16), contentPaddingFor(hasEndIcon)=h24v16,
                      // CornerFull 胶囊 (与 HolidaySettingsPage 课表切换/映射行同档)
                      .font({ size: 16, weight: FontWeight.Medium })
                      .fontColor(colors(this.isDark).onSecondaryContainer)
                      .selectedOptionFont({ size: 16, weight: FontWeight.Medium })
                      .optionFont({ size: 16 })
                      .selectedOptionBgColor(colors(this.isDark).secondaryContainer)
                      .width('100%')
                      .constraintSize({ minHeight: 56 })
                      .backgroundColor(colors(this.isDark).secondaryContainer)
                      .borderRadius(28)
                      .padding({ left: 24, right: 24, top: 16, bottom: 16 })
                      .margin({ top: 8 })
                      .onSelect((index: number): void => { this.onFluidFieldSelect(index); });
                    Text($r('app.string.reminder_fluid_note'))
                      .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                      .margin({ top: 6 });
                    // 实况测试段(#116/#151) — 对齐 Android settings_reminder_test_compatibility:
                    // 测试按钮点击走通知权限 + 闸门; 测试中显示"投放中(禁用) | 结束投放"分裂按钮,
                    // 3 秒轮询投放存活, 结束自动复位。
                    Text($r('app.string.settings_reminder_test_compatibility'))
                      .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight)
                      .fontColor(colors(this.isDark).onSurface).margin({ top: 12 });
                    if (this.fluidTesting) {
                      Row({ space: 8 }) {
                        // 左半: 投放中状态 — Android disabled SleepyGlassActionButton(tonal)
                        // Material 档 = min40 + large16 + h24v8 + labelLarge14 Medium
                        // (GlasmioChromeBridge.kt:458-499, 与 OccurrenceEditorSheet 同口径)
                        Button($r('app.string.reminder_fluid_test_status_casting'))
                          .fontSize(14).fontWeight(FontWeight.Medium)
                          .constraintSize({ minHeight: 40 }).borderRadius(SleepyShapes.large)
                          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                          .fontColor(colors(this.isDark).onSecondaryContainer)
                          .backgroundColor(colors(this.isDark).secondaryContainer)
                          .enabled(false)
                          .layoutWeight(1);
                        // 右半: 结束投放 — primary 强调 Button
                        Button($r('app.string.reminder_fluid_test_stop_button'))
                          .fontSize(14).fontWeight(FontWeight.Medium)
                          .constraintSize({ minHeight: 40 }).borderRadius(SleepyShapes.large)
                          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                          .fontColor(colors(this.isDark).onPrimary)
                          .backgroundColor(colors(this.isDark).primary)
                          .layoutWeight(1)
                          .onClick(() => { this.onStopTestClick(); });
                      }.width('100%').margin({ top: 12 });
                    } else {
                      // Android SleepyGlassActionButton(tonal = true) → FilledTonalButton Material 档
                      Button($r('app.string.reminder_fluid_test_button'))
                        .fontSize(14).fontWeight(FontWeight.Medium)
                        .constraintSize({ minHeight: 40 }).borderRadius(SleepyShapes.large)
                        .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                        .fontColor(colors(this.isDark).onSecondaryContainer)
                        .backgroundColor(colors(this.isDark).secondaryContainer)
                        .width('100%').margin({ top: 10 })
                        .onClick(() => { this.onTestClick(); });
                    }
                    // Android reliabilitySnapshot?.let { Column(padding top 10) { vendor; promoted } }
                    // — 探测未完成整块隐藏, 不提前渲染"未知"占位
                    if (this.reliabilityLoaded) {
                      Column() {
                        Text(this.reliabilityText($r('app.string.reminder_reliability_vendor'), this.reliability.vendorAvailable))
                          .fontSize(12)
                          .fontColor(colors(this.isDark).onSurfaceVariant)
                          .width('100%');
                        Text(this.reliabilityText(
                          $r('app.string.reminder_reliability_promoted'), this.reliability.promotedAvailable, true))
                          .fontSize(12)
                          .fontColor(this.reliability.promotedAvailable === false
                            ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
                          .width('100%');
                      }.width('100%').padding({ top: 10 });
                    }
                    // Android liveCardCapability?.let { capLabel + 去设置 }(kt:936-996) —
                    // DefaultVendorNotificationAdapter.inspect: 通知权限缺失→status_notification_required,
                    // 否则 UNKNOWN→status_unknown(鸿蒙无厂商私有探针, 恒走默认 adapter 分支)
                    if (this.reliabilityLoaded) {
                      Text(this.reliability.notificationPermission === false
                        ? $r('app.string.reminder_fluid_status_notification_required')
                        : $r('app.string.reminder_fluid_status_unknown'))
                        .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                        .width('100%').margin({ top: 4 });
                      Text($r('app.string.reminder_fluid_go_to_settings'))
                        .fontSize(14).fontColor(colors(this.isDark).primary)
                        .margin({ top: 4 })
                        .responseRegion([{ x: 0, y: 0, width: '100%', height: '100%' }, { x: 0, y: -16, width: '100%', height: 16 }, { x: 0, y: '100%', width: '100%', height: 16 }])
                        .onClick((): void => { this.openVendorSettings(); });
                    }
                  }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset });
                }
              }
            }

            // ── 每日提醒卡 ──
            ReminderCardShell() {
              this.SwitchRow({ icon: 'clock', title: $r('app.string.reminder_daily_title'), subtitle: $r('app.string.reminder_daily_sub'), checked: this.dailyEnabled, onCheckedChange: (on: boolean) => {
                this.dailyEnabled = on;
                AppPrefs.setDailyReminderEnabled(on);
                this.applyNotifications();
              } });
              if (this.dailyEnabled) {
                this.SubDivider(true);
                // ── 今日摘要 — 对齐 Android ReminderScreen.kt 第 1047-1060 行 ──
                this.ToggleRow({ title: $r('app.string.reminder_daily_today_toggle_title'), subtitle: $r('app.string.reminder_daily_today_toggle_sub'), checked: this.todayEnabled, onCheckedChange: (on: boolean) => {
                  this.todayEnabled = on;
                  ReminderPrefs.setTodayReminderEnabled(on);
                  this.applyNotifications();
                } });
                this.ReminderTimeRow({ label: $r('app.string.reminder_daily_time_label'), time: this.dailyTime, example: this.todayPreviewText(), onTap: (): void => { this.openDailyTimePicker(DailyReminderTimeTarget.Today); } })
                this.SubDivider(true);
                // ── 明日预告 — 对齐 Android ReminderScreen.kt 第 1072-1087 行 ──
                this.ToggleRow({ title: $r('app.string.reminder_tomorrow_toggle_title'), subtitle: $r('app.string.reminder_tomorrow_toggle_sub'), checked: this.tomorrowEnabled, onCheckedChange: (on: boolean) => {
                  this.tomorrowEnabled = on;
                  ReminderPrefs.setTomorrowReminderEnabled(on);
                  this.applyNotifications();
                } });
                this.ReminderTimeRow({ label: $r('app.string.reminder_tomorrow_time_label'), time: this.tomorrowTime, example: this.tomorrowPreviewText(), onTap: (): void => { this.openDailyTimePicker(DailyReminderTimeTarget.Tomorrow); } })
              }
            }
            // 系统代理提醒只能提前写好, 应用不启动就不会续排, 需要在页面上说明
            if (this.beforeClassEnabled || this.dailyEnabled) {
              Text($r('app.string.reminder_window_note'))
                .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%').padding({ left: 4, right: 4 });
            }
          }

          // ── 假期规则卡 ──
          ReminderCardShell() {
            Row({ space: 12 }) {
              Column({ space: 4 }) {
                Text($r('app.string.reminder_date_rules_title'))
                  .fontSize(SettingsLayout.itemStyle.fontSize)
                  .lineHeight(SettingsLayout.itemStyle.lineHeight)
                  .fontWeight(SettingsLayout.itemStyle.fontWeight)
                  .fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.reminder_date_rules_subtitle'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize)
                  .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
              Toggle({ type: ToggleType.Switch, isOn: this.dateRulesEnabled })
                .selectedColor(colors(this.isDark).primary)
                .onChange((on: boolean) => {
                  this.dateRulesEnabled = on;
                  HolidayReminderPolicy.setRulesEnabled(getContext(this), on);
                  this.applyNotifications();
                });
            }
            .width('100%')
            .constraintSize({ minHeight: SettingsLayout.minRowHeight })
            .padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset });
            if (this.dateRulesEnabled) {
              this.SubDivider(true);
              this.ToggleRow({ title: $r('app.string.reminder_date_rules_public_holiday'), subtitle: '', checked: this.publicHolidayReminder, onCheckedChange: (on: boolean) => {
                this.publicHolidayReminder = on;
                HolidayReminderPolicy.setPublicHolidayEnabled(getContext(this), on);
                this.applyNotifications();
              } });
              this.ToggleRow({ title: $r('app.string.reminder_date_rules_transfer_holiday'), subtitle: '', checked: this.transferHolidayReminder, onCheckedChange: (on: boolean) => {
                this.transferHolidayReminder = on;
                HolidayReminderPolicy.setTransferHolidayEnabled(getContext(this), on);
                this.applyNotifications();
              } });
              this.ToggleRow({ title: $r('app.string.reminder_date_rules_makeup_workday'), subtitle: '', checked: this.makeupWorkdayReminder, onCheckedChange: (on: boolean) => {
                this.makeupWorkdayReminder = on;
                HolidayReminderPolicy.setMakeupWorkdayEnabled(getContext(this), on);
                this.applyNotifications();
              } });
              this.ToggleRow({ title: $r('app.string.reminder_date_rules_ordinary_weekend'), subtitle: '', checked: this.ordinaryWeekendReminder, onCheckedChange: (on: boolean) => {
                this.ordinaryWeekendReminder = on;
                HolidayReminderPolicy.setOrdinaryWeekendEnabled(getContext(this), on);
                this.applyNotifications();
              } });
              Button($r('app.string.reminder_date_rules_advanced_button'))
                // Android SleepyGlassActionButton(tonal, fillMaxWidth.padding(vertical rowInset)) Material 档
                .width('100%').constraintSize({ minHeight: 40 }).margin({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset })
                .fontSize(14).fontWeight(FontWeight.Medium)
                .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                .borderRadius(SleepyShapes.large)
                .fontColor(colors(this.isDark).onSecondaryContainer)
                .backgroundColor(colors(this.isDark).secondaryContainer)
                .onClick(() => { router.pushUrl({ url: 'pages/HolidaySettingsPage' }); });
            }
          }

          if (this.masterEnabled) {
            ReminderCardShell() {
              // Android kt:1180-1207 — ReminderToggleRow(showTopSeparator = false)
              this.ReminderToggleRow({ title: $r('app.string.reminder_class_dnd_title'), subtitle: $r('app.string.reminder_class_dnd_sub'), checked: this.classDndEnabled, onCheckedChange: (on: boolean): void => {
                this.classDndEnabled = on;
                ClassDndScheduler.setEnabled(getContext(this), on);
                this.applyNotifications();
              }, showTopSeparator: false })
            }
          }

          // ── 后台可靠性卡 ──
          ReminderCardShell() {
            Column({ space: SettingsLayout.descriptionGap }) {
              Text($r('app.string.settings_reminder_permissions'))
                .fontSize(SettingsLayout.cardTitleStyle.fontSize)
                .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
                .fontWeight(SettingsLayout.cardTitleStyle.fontWeight).fontColor(colors(this.isDark).onSurface)
                .margin({ bottom: SettingsLayout.headerGap - SettingsLayout.descriptionGap });
              // Android ReminderReliabilityCard: snapshot == null → loading;
              // 快照就绪后逐行渲染, 缺失行 primary 色 + 点击直达对应系统入口
              if (!this.reliabilityLoaded) {
                Text($r('app.string.loading'))
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
              } else {
                Text(this.reliabilityText($r('app.string.reminder_reliability_notification'), this.reliability.notificationPermission))
                  .fontSize(12)
                  .onClick((): void => {
                    if (this.reliability.notificationPermission === false) {
                      this.requestNotificationPermissionForReliability();
                    }
                  })
                  .fontColor(this.reliability.notificationPermission === false
                    ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
                  .width('100%')
                  .responseRegion([{ x: 0, y: 0, width: '100%', height: '100%' }, { x: 0, y: -12, width: '100%', height: 12 }, { x: 0, y: '100%', width: '100%', height: 2 }]);
                // Android exactAlarmAllowed == false → primary + 点击进精确闹钟设置;
                // 鸿蒙无独立精确闹钟设置页, 降级/缺失点击落应用通知设置(可管理提醒行为)
                Text(this.reminderTransportText())
                  .fontSize(12)
                  .fontColor(this.reliability.schedulerAvailable === false
                    ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
                  .width('100%')
                  .responseRegion([{ x: 0, y: 0, width: '100%', height: '100%' }, { x: 0, y: -2, width: '100%', height: 2 }, { x: 0, y: '100%', width: '100%', height: 12 }])
                  .onClick((): void => {
                    if (this.reliability.schedulerAvailable === false) {
                      this.openVendorSettings();
                    }
                  });
                Text(this.reliabilityText(
                  $r('app.string.reminder_reliability_battery'), this.reliability.batteryOptimizationIgnored, true))
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%');
                  // Android launchBatterySettings 厂商候选链鸿蒙无对应 action, 电池优化态未知(不适用), 只作展示
                Text(this.reliabilityText(
                  $r('app.string.reminder_reliability_widget'), this.reliability.widgetBound))
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
                Text($r('app.string.settings_reminder_widget_optional'))
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
              }
            }
            .width('100%').alignItems(HorizontalAlign.Start)
            .padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset });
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


  /** 颜色在图标自己的绘制里取, 深浅色与主题切换才会跟着变 */
  private switchRowIconTint(): string {
    return this.glasmioSettings() ? colors(this.isDark).primary : colors(this.isDark).onPrimaryContainer;
  }

  /** IconBox 图标体 — 两分支共用, 避免 if 分支内重复选图 */
  @Builder SwitchRowIcon(icon: string, size: number) {
    if (icon === 'bell') {
      Image($r('app.media.ic_notifications')).width(size).height(size).fillColor(this.switchRowIconTint());
    } else if (icon === 'school') {
      Image($r('app.media.ic_school')).width(size).height(size).fillColor(this.switchRowIconTint());
    } else {
      Image($r('app.media.ic_access_time')).width(size).height(size).fillColor(this.switchRowIconTint());
    }
  }

  /** Material IconBox — Box 28 clip(small) primaryContainer + Icon 18 onPrimaryContainer */
  @Builder SwitchRowIconBox(icon: string) {
    Row() {
      this.SwitchRowIcon(icon, 18)
    }
    .width(28).height(28).borderRadius(SleepyShapes.small)
    .backgroundColor(colors(this.isDark).primaryContainer)
    .justifyContent(FlexAlign.Center);
  }

  /** 行尾 Switch — Glasmio SettingsListRow trailing (kt:1391-1403) */
  @Builder RowSwitch($$: ReminderRowSwitchParams) {
    Toggle({ type: ToggleType.Switch, isOn: $$.checked })
      .selectedColor(colors(this.isDark).primary)
      .onChange($$.onCheckedChange);
  }

  /**
   * ReminderToggleRow — Android ReminderScreen.kt:1382-1462 双分支:
   * Glasmio → SettingsListRow(trailing Switch, onClick 整行翻转, showDisclosure=false);
   * Material → Row padding(vertical 8) + itemStyle 标题 + bodySmall 副标题 + Switch。
   */
  @Builder ReminderToggleRow($$: ReminderToggleRowParams) {
    if (this.glasmioSettings()) {
      SettingsListRow({
        title: $$.title,
        subtitle: $$.subtitle,
        hasTrailing: true,
        trailing: (): void => { this.RowSwitch({ checked: $$.checked, onCheckedChange: $$.onCheckedChange }); },
        hasOnClick: true,
        onActivated: (): void => { $$.onCheckedChange(!$$.checked); },
        showDisclosure: 0,
        showTopSeparator: $$.showTopSeparator ?? true,
        hasLeadingInset: true,
        toggleableState: $$.checked ? 2 : 1,
        interactionRole: AccessibilityRoleType.SWITCH
      });
    } else {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text($$.title)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontColor(colors(this.isDark).onSurface);
          if ($$.subtitle !== '') {
            Text($$.subtitle)
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant);
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start);
        this.RowSwitch({ checked: $$.checked, onCheckedChange: $$.onCheckedChange })
      }
      .width('100%').padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset })
      .constraintSize({ minHeight: SettingsLayout.minRowHeight })
      .alignItems(VerticalAlign.Center);
    }
  }

  /**
   * ReminderTimeRow — Android ReminderScreen.kt:1347-1375 双分支:
   * Glasmio → SettingsListRow(detail=time, showDisclosure=false, onClick);
   * Material → Row padding(vertical 12) + label itemStyle + time bodyLarge(16) Medium primary。
   */
  @Builder ReminderTimeRow($$: ReminderTimeRowParams) {
    if (this.glasmioSettings()) {
      SettingsListRow({
        title: $$.label,
        subtitle: $$.example,
        detail: $$.time,
        hasOnClick: true,
        onActivated: (): void => { $$.onTap(); },
        showDisclosure: 0,
        hasLeadingInset: true
      });
    } else {
      Row({ space: 12 }) {
        Column({ space: SettingsLayout.descriptionGap }) {
          Text($$.label)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontColor(colors(this.isDark).onSurface);
          Text($$.example)
            .fontSize(SettingsLayout.descriptionStyle.fontSize)
            .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant);
        }.layoutWeight(1).alignItems(HorizontalAlign.Start);
        Text($$.time).fontSize(SleepyTypography.labelLarge.fontSize).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).primary);
      }
      .width('100%').padding({ top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .onClick((): void => { $$.onTap(); });
    }
  }

  @Builder SwitchRow($$: ReminderSwitchRowParams) {
    Row({ space: 12 }) {
      if (this.glasmioSettings()) {
        // Android IconBox Glasmio 分支: 28 方框居中放 23dp 图标 tint=color(primary), 无底板, 两种风格文字起点一致
        Row() {
          this.SwitchRowIcon($$.icon, 23)
        }
        .width(28).height(28)
        .justifyContent(FlexAlign.Center);
      } else {
        this.SwitchRowIconBox($$.icon)
      }
      Column({ space: 4 }) {
        Text($$.title)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface);
        Text($$.subtitle)
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      this.RowSwitch({ checked: $$.checked, onCheckedChange: $$.onCheckedChange })
    }
    .width('100%')
    .constraintSize({ minHeight: $$.minRowHeight ?? 52 })
    .padding({ top: SettingsLayout.rowInset, bottom: SettingsLayout.rowInset });
  }

  @Builder ToggleRow($$: ReminderToggleRowParams) {
    this.ReminderToggleRow({ title: $$.title, subtitle: $$.subtitle, checked: $$.checked, onCheckedChange: $$.onCheckedChange })
  }

  @Builder SubDivider(beforeListRow: boolean) {
    // Android SubDivider: 液态玻璃的列表行自带顶部分隔线, 后面跟列表行时不重复画;
    // 后面跟输入行、多选等其他内容时仍要画, 玻璃用 separatorColor, 经典用 outline 0.3
    if (!(this.glasmioSettings() && beforeListRow)) {
      Row().width('100%').height(1)
        .backgroundColor(this.glasmioSettings()
          ? SettingsLayout.separatorColor(this.isDark) : withAlpha(colors(this.isDark).outline, 0.3));
    }
  }
}

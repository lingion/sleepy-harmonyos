/**
 * ReminderPage — 提醒
 * 完整翻译 ReminderScreen.kt (578L)
 * 保留: 总开关卡 + 每日提醒卡(时间选择 + 示例) + 每节课前提醒卡(分钟 + 横幅 + 流体云 + 字段选择)
 * 平台差异: Android 用 rememberLauncherForActivityResult 请求 POST_NOTIFICATIONS;
 *           HarmonyOS 由 reminderAgentManager 调度, 总开关仅写 pref + schedule/cancel。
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
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppPrefs, BEFORE_CLASS_MODE_BANNER, BEFORE_CLASS_MODE_FLUID } from '../utils/AppPrefs';
import { ReminderPrefs } from '../utils/ReminderPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import {
  startTestCast, stopLiveCard, isLiveCardCasting,
  checkFluidCastGate, FluidCastGate, requestNotificationPermissionOnce
} from '../utils/LiveCard';
import {
  ReminderSchedulePreview, loadReminderSchedulePreview,
  buildDailyPreviewText, buildBeforeClassPreviewText
} from '../widgets/ReminderPreview';
import { SegmentedSwitcher } from '../components/SegmentedSwitcher';

@Entry
@Component
struct ReminderPage {
  @State masterEnabled: boolean = false;
  @State dailyEnabled: boolean = false;
  @State dailyTime: string = '07:00';
  @State todayEnabled: boolean = true;
  @State tomorrowEnabled: boolean = false;
  @State tomorrowTime: string = '22:00';
  @State beforeClassEnabled: boolean = false;
  @State beforeClassMins: number = 10;
  /** 课前提醒形态(互斥 tab, #105) — "banner" | "fluid" */
  @State beforeClassMode: string = BEFORE_CLASS_MODE_BANNER;
  /** 形态派生: 流体分支可见性 — 对齐 Android fluidEnabled */
  @State fluidEnabled: boolean = false;
  @State fluidPrimary: string = 'room';
  /** 测试投放进行中 — 对齐 Android fluidTesting */
  @State fluidTesting: boolean = false;
  private testPollTimer: number = -1;
  @State notificationError: string = '';
  /** 真实课表预览数据 — 对齐 Android 的 schedulePreview state */
  @State preview: ReminderSchedulePreview | null = null;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.masterEnabled = AppPrefs.isReminderEnabled();
    this.dailyEnabled = AppPrefs.isDailyReminderEnabled();
    this.dailyTime = AppPrefs.getDailyReminderTime();
    this.todayEnabled = ReminderPrefs.isTodayReminderEnabled();
    this.tomorrowEnabled = ReminderPrefs.isTomorrowReminderEnabled();
    this.tomorrowTime = ReminderPrefs.getTomorrowReminderTime();
    this.beforeClassEnabled = AppPrefs.isBeforeClassEnabled();
    this.beforeClassMins = AppPrefs.getBeforeClassMinutes();
    this.beforeClassMode = AppPrefs.getBeforeClassMode();
    this.fluidEnabled = this.beforeClassMode === BEFORE_CLASS_MODE_FLUID;
    this.fluidPrimary = AppPrefs.getBeforeClassFluidPrimary();
    await this.loadPreview();
  }

  /** 回前台对账测试态 — 投放已结束(2 分钟窗口自然到点)则复位按钮(Android LaunchedEffect 同效) */
  onPageShow(): void {
    if (this.fluidTesting && !isLiveCardCasting()) {
      this.fluidTesting = false;
      this.stopTestPolling();
    }
  }

  aboutToDisappear(): void {
    this.stopTestPolling();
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
   * 预览只读当前课表, 不参与提醒调度; 读失败时降级成"无课"文案, 不摆假数据。
   */
  private async loadPreview(): Promise<void> {
    try {
      this.preview = await loadReminderSchedulePreview();
    } catch (e) {
      console.error('ReminderPage: loadPreview failed', e);
      this.preview = null;
    }
  }

  private async applyNotifications(): Promise<void> {
    try {
      this.notificationError = '';
      const scheduler = new CourseNotificationScheduler(getContext(this));
      await scheduler.scheduleAll();
    } catch (e) {
      console.error('ReminderPage: applyNotifications failed', e);
      this.notificationError = e instanceof Error ? e.message : String(e);
    }
  }

  private async onMasterToggle(on: boolean): Promise<void> {
    if (on) {
      this.masterEnabled = true;
      AppPrefs.setReminderEnabled(true);
      await this.applyNotifications();
    } else {
      // ★ 关闭 master 只设 pref=false + cancelAll; 不覆写子开关
      this.masterEnabled = false;
      AppPrefs.setReminderEnabled(false);
      const scheduler = new CourseNotificationScheduler(getContext(this));
      await scheduler.cancelAll();
    }
  }

  private openDailyTimePicker(): void {
    const parts: string[] = this.dailyTime.split(':');
    const h: number = parts.length > 0 && parts[0] !== '' ? Number(parts[0]) : 7;
    const m: number = parts.length > 1 && parts[1] !== '' ? Number(parts[1]) : 0;
    const now = new Date();
    TimePickerDialog.show({
      selected: new Date(now.getFullYear(), now.getMonth(), now.getDate(),
        Number.isNaN(h) ? 7 : h, Number.isNaN(m) ? 0 : m),
      useMilitaryTime: true,
      onAccept: (result: TimePickerResult) => {
        const hh: number = result.hour || 0;
        const mm: number = result.minute || 0;
        const p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
        this.dailyTime = `${p(hh)}:${p(mm)}`;
        AppPrefs.setDailyReminderTime(this.dailyTime);
        this.applyNotifications();
      }
    });
  }

  /**
   * 明日预告时间选择器 — 对齐 Android ReminderScreen.kt 第 1300-1330 行
   * 的 DailyReminderTimeTarget.Tomorrow 分支。
   * 兜底时间 22:00 — 对齐 Android getTomorrowReminderTime 的默认值。
   */
  private openTomorrowTimePicker(): void {
    const parts: string[] = this.tomorrowTime.split(':');
    const h: number = parts.length > 0 && parts[0] !== '' ? Number(parts[0]) : 22;
    const m: number = parts.length > 1 && parts[1] !== '' ? Number(parts[1]) : 0;
    const now = new Date();
    TimePickerDialog.show({
      selected: new Date(now.getFullYear(), now.getMonth(), now.getDate(),
        Number.isNaN(h) ? 22 : h, Number.isNaN(m) ? 0 : m),
      useMilitaryTime: true,
      onAccept: (result: TimePickerResult) => {
        const hh: number = result.hour || 0;
        const mm: number = result.minute || 0;
        const p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
        this.tomorrowTime = `${p(hh)}:${p(mm)}`;
        ReminderPrefs.setTomorrowReminderTime(this.tomorrowTime);
        this.applyNotifications();
      }
    });
  }

  /**
   * 今日摘要预览文本 — 对齐 Android 的 todayPreviewText:
   *   schedulePreview?.let { buildDailyPreviewText(context, it.today, R.string.reminder_preview_today_date) }
   *   ?: stringResource(R.string.reminder_daily_preview)
   *
   * 鸿蒙端没有课表时不回落静态示例, 如实显示"暂无课程"。
   */
  private todayPreviewText(): string {
    const p: ReminderSchedulePreview | null = this.preview;
    if (p === null) return getContext(this).resourceManager.getStringSync($r('app.string.pg_preview_no_data_today'));
    return buildDailyPreviewText(p.today, getContext(this).resourceManager.getStringSync($r('app.string.today_today')));
  }

  /**
   * 明日预告预览文本 — 对齐 Android 的 tomorrowPreviewText:
   *   buildDailyPreviewText(context, it.tomorrow, R.string.reminder_preview_tomorrow_date)
   */
  private tomorrowPreviewText(): string {
    const p: ReminderSchedulePreview | null = this.preview;
    if (p === null) return getContext(this).resourceManager.getStringSync($r('app.string.pg_preview_no_data_tomorrow'));
    return buildDailyPreviewText(p.tomorrow, getContext(this).resourceManager.getStringSync($r('app.string.tomorrow')));
  }

  /**
   * 课前提醒预览文本 — 对齐 Android 的 beforeClassPreviewText:
   *   buildBeforeClassPreviewText(context, it)
   */
  private beforeClassPreviewText(): string {
    const p: ReminderSchedulePreview | null = this.preview;
    if (p === null) return getContext(this).resourceManager.getStringSync($r('app.string.pg_preview_no_data_future'));
    return buildBeforeClassPreviewText(p);
  }

  /** 分段选择器文案 — 资源解析成 string(SegmentedSwitcher 收 string[]) */
  private modeLabels(): string[] {
    const rm = getContext(this).resourceManager;
    return [
      rm.getStringSync($r('app.string.reminder_mode_banner')),
      rm.getStringSync($r('app.string.reminder_mode_fluid'))
    ];
  }

  /** 形态切换 — 对齐 Android SegmentedSwitcher.onSelect: 写 mode, 切回横幅真停投放 */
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
      notifOk = await requestNotificationPermissionOnce(ctx);
    } catch (e) {
      console.warn('ReminderPage: notification permission request failed', e);
    }
    if (!notifOk) {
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
    AlertDialog.show({
      title: rm.getStringSync($r('app.string.reminder_fluid_gate_title')),
      message: message,
      primaryButton: {
        value: rm.getStringSync($r('app.string.reminder_fluid_go_to_settings')),
        action: (): void => { this.openVendorSettings(); }
      },
      secondaryButton: {
        value: rm.getStringSync($r('app.string.reminder_fluid_gate_cast_anyway')),
        action: (): void => { this.beginTestCast(); }
      }
    });
  }

  /** 真正发起测试投放 — 闸门放行 / 用户明知降级仍要投放都走这里 */
  private async beginTestCast(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const ok: boolean = await startTestCast(ctx);
    if (ok) {
      this.fluidTesting = true;
      this.startTestPolling();
    }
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

  /** 去设置 — 对齐 Android 厂商设置链兜底: 打开系统应用详情页, 失败静默 */
  private openVendorSettings(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const params: Record<string, Object> = {};
    params['bundleName'] = 'com.lingion.sleepy';
    ctx.startAbility({
      action: 'ohos.want.action.app.details',
      parameters: params
    }).then((): void => {
      // 打开即视为到达
    }).catch((e: BusinessError): void => {
      console.warn(`ReminderPage: open app details failed code=${e.code}`);
    });
  }

  private fluidFieldLabel(key: string): string {
    if (key === 'name') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_name'));
    if (key === 'time') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_time'));
    if (key === 'countdown') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_countdown'));
    return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_room'));
  }

  build() {
    Column() {
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.reminder_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 16 }) {
          if (this.notificationError) {
            Text(this.notificationError).fontSize(13).fontColor(colors(this.isDark).error).padding(12);
          }

          // ── 总开关卡 ──
          Column() {
            this.SwitchRow('bell', $r('app.string.reminder_master_title'), $r('app.string.reminder_master_sub'), this.masterEnabled, (on: boolean) => {
              this.onMasterToggle(on);
            });
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          if (this.masterEnabled) {
            // ── 每日提醒卡 ──
            Column() {
              this.SwitchRow('clock', $r('app.string.reminder_daily_title'), $r('app.string.reminder_daily_sub'), this.dailyEnabled, (on: boolean) => {
                this.dailyEnabled = on;
                AppPrefs.setDailyReminderEnabled(on);
                this.applyNotifications();
              });
              if (this.dailyEnabled) {
                this.SubDivider();
                // ── 今日摘要 — 对齐 Android ReminderScreen.kt 第 1047-1060 行 ──
                this.ToggleRow($r('app.string.reminder_daily_today_toggle_title'), $r('app.string.reminder_daily_today_toggle_sub'), this.todayEnabled, (on: boolean) => {
                  this.todayEnabled = on;
                  ReminderPrefs.setTodayReminderEnabled(on);
                  this.applyNotifications();
                });
                Row() {
                  Text($r('app.string.reminder_daily_time_label')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                  Blank();
                  Text(this.dailyTime).fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).primary);
                }
                .width('100%').padding({ top: 12, bottom: 12, left: 4, right: 4 })
                .onClick(() => { this.openDailyTimePicker(); });
                Text(this.todayPreviewText())
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ left: 52, top: 8, bottom: 8, right: 4 });
                this.SubDivider();
                // ── 明日预告 — 对齐 Android ReminderScreen.kt 第 1072-1087 行 ──
                this.ToggleRow($r('app.string.reminder_tomorrow_toggle_title'), $r('app.string.reminder_tomorrow_toggle_sub'), this.tomorrowEnabled, (on: boolean) => {
                  this.tomorrowEnabled = on;
                  ReminderPrefs.setTomorrowReminderEnabled(on);
                  this.applyNotifications();
                });
                Row() {
                  Text($r('app.string.reminder_tomorrow_time_label')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                  Blank();
                  Text(this.tomorrowTime).fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).primary);
                }
                .width('100%').padding({ top: 12, bottom: 12, left: 4, right: 4 })
                .onClick(() => { this.openTomorrowTimePicker(); });
                Text(this.tomorrowPreviewText())
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ left: 52, top: 8, bottom: 8, right: 4 });
              }
            }
            .width('100%').padding(16).borderRadius(20)
            .backgroundColor(colors(this.isDark).surfaceContainer);

            // ── 每节课前提醒卡 ──
            Column() {
              this.SwitchRow('bell', $r('app.string.reminder_before_class_title'), $r('app.string.reminder_before_class_sub'), this.beforeClassEnabled, (on: boolean) => {
                this.beforeClassEnabled = on;
                AppPrefs.setBeforeClassEnabled(on);
                this.applyNotifications();
              });
              if (this.beforeClassEnabled) {
                this.SubDivider();
                Row() {
                  Text($r('app.string.reminder_before_minutes_label')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                  Blank();
                  TextInput({ text: String(this.beforeClassMins), placeholder: '1-999' })
                    .width(80).height(40).fontSize(15).fontColor(colors(this.isDark).primary)
                    .backgroundColor(colors(this.isDark).surface)
                    .borderRadius(20).textAlign(TextAlign.Center)
                    .border({ width: 1, color: colors(this.isDark).outlineVariant })
                    .type(InputType.Number)
                    .onChange((value: string) => {
                      const digits = value.replace(/[^0-9]/g, '');
                      if (digits.length > 0) {
                        const v = parseInt(digits) || 0;
                        this.beforeClassMins = Math.max(1, Math.min(999, v));
                      }
                      AppPrefs.setBeforeClassMinutes(this.beforeClassMins);
                      this.applyNotifications();
                    });
                  Text($r('app.string.reminder_before_minutes_unit')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant).margin({ left: 8 });
                }.padding({ top: 8, bottom: 8, left: 4, right: 4 });
                this.SubDivider();
                Text(this.beforeClassPreviewText())
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ left: 52, top: 8, bottom: 8, right: 4 });
                this.SubDivider();
                // 形态互斥 tab(#105) — 对齐 Android SegmentedSwitcher 二选一:
                // 横幅 = 普通可划通知(手环同步天然兼容); 流体云 = 实况卡片, 带实验标签,
                // 用户自选即接受"系统不支持则无卡片"的代价, 不做静默回落。
                Column() {
                  Text($r('app.string.reminder_mode_label')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                  SegmentedSwitcher({
                    labels: this.modeLabels(),
                    selectedIndex: this.beforeClassMode === BEFORE_CLASS_MODE_FLUID ? 1 : 0,
                    isDark: this.isDark,
                    onSelect: (index: number): void => {
                      this.onSelectMode(index === 1 ? BEFORE_CLASS_MODE_FLUID : BEFORE_CLASS_MODE_BANNER);
                    }
                  }).margin({ top: 8 });
                  if (this.beforeClassMode === BEFORE_CLASS_MODE_FLUID) {
                    Row() {
                      Text($r('app.string.reminder_fluid_title')).fontSize(12).fontWeight(FontWeight.Medium)
                        .fontColor(colors(this.isDark).onSurfaceVariant);
                      Text($r('app.string.reminder_experimental_tag')).fontSize(10)
                        .fontColor(colors(this.isDark).primary)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(50)
                        .backgroundColor(colors(this.isDark).primaryContainer)
                        .margin({ left: 6 });
                    }.margin({ top: 8 });
                    Text($r('app.string.reminder_mode_fluid_sub')).fontSize(12)
                      .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4 });
                  } else {
                    Text($r('app.string.reminder_mode_banner_sub')).fontSize(12)
                      .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 8 });
                  }
                }.width('100%').padding({ left: 4, right: 4, top: 8, bottom: 8 });
                if (this.fluidEnabled) {
                  this.SubDivider();
                  Column() {
                    Text($r('app.string.reminder_fluid_fields')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                    Row({ space: 8 }) {
                      ForEach(['name', 'time', 'room', 'countdown'], (key: string) => {
                        Text(this.fluidFieldLabel(key))
                          .fontSize(13)
                          .fontColor(this.fluidPrimary === key ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
                          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                          .borderRadius(16)
                          .backgroundColor(this.fluidPrimary === key ? colors(this.isDark).primaryContainer : colors(this.isDark).surface)
                          .onClick(() => {
                            this.fluidPrimary = key;
                            AppPrefs.setBeforeClassFluidPrimary(key);
                            this.applyNotifications();
                          });
                      }, (key: string) => key);
                    }.margin({ top: 8 });
                    Text($r('app.string.reminder_fluid_note'))
                      .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                      .margin({ top: 6 });
                    // 实况测试段(#116/#151) — 对齐 Android settings_reminder_test_compatibility:
                    // 测试按钮点击走通知权限 + 闸门; 测试中显示"投放中(禁用) | 结束投放"分裂按钮,
                    // 3 秒轮询投放存活, 结束自动复位。
                    Text($r('app.string.settings_reminder_test_compatibility')).fontSize(14).fontWeight(FontWeight.Medium)
                      .fontColor(colors(this.isDark).onSurface).margin({ top: 12 });
                    if (this.fluidTesting) {
                      Row() {
                        Button($r('app.string.reminder_fluid_test_status_casting'))
                          .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
                          .backgroundColor(colors(this.isDark).surfaceContainerHighest)
                          .enabled(false)
                          .layoutWeight(1);
                        Button($r('app.string.reminder_fluid_test_stop_button'))
                          .fontSize(13).fontColor(colors(this.isDark).onPrimary)
                          .backgroundColor(colors(this.isDark).primary)
                          .layoutWeight(1).margin({ left: 8 })
                          .onClick(() => { this.onStopTestClick(); });
                      }.width('100%').margin({ top: 10 });
                    } else {
                      Button($r('app.string.reminder_fluid_test_button'))
                        .fontSize(13).fontColor(colors(this.isDark).onPrimary)
                        .backgroundColor(colors(this.isDark).primary)
                        .width('100%').margin({ top: 10 })
                        .onClick(() => { this.onTestClick(); });
                    }
                  }.width('100%').padding({ left: 4, right: 4, top: 8, bottom: 8 });
                }
              }
            }
            .width('100%').padding(16).borderRadius(20)
            .backgroundColor(colors(this.isDark).surfaceContainer);
          }
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder SwitchRow(icon: string, title: ResourceStr, subtitle: ResourceStr, checked: boolean, onCheckedChange: (v: boolean) => void) {
    Row() {
      Row() {
        if (icon === 'bell') {
          Image($r('sys.symbol.bell')).width(20).height(20).fillColor(colors(this.isDark).onPrimaryContainer);
        } else {
          Image($r('sys.symbol.clock')).width(20).height(20).fillColor(colors(this.isDark).onPrimaryContainer);
        }
      }.width(36).height(36).borderRadius(10)
       .backgroundColor(colors(this.isDark).primaryContainer)
       .justifyContent(FlexAlign.Center);
      Column() {
        Text(title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).margin({ left: 12 }).alignItems(HorizontalAlign.Start);
      Toggle({ type: ToggleType.Switch, isOn: checked })
        .onChange(onCheckedChange)
        .selectedColor(colors(this.isDark).primary);
    }.width('100%').padding(4);
  }

  @Builder ToggleRow(title: ResourceStr, subtitle: ResourceStr, checked: boolean, onCheckedChange: (v: boolean) => void) {
    Row() {
      Column() {
        Text(title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Toggle({ type: ToggleType.Switch, isOn: checked })
        .onChange(onCheckedChange)
        .selectedColor(colors(this.isDark).primary);
    }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
  }

  @Builder SubDivider() {
    Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outline).opacity(0.15).margin({ left: 52 });
  }
}

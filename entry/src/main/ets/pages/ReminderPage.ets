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
import { router } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { ReminderPrefs } from '../utils/ReminderPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import {
  ReminderSchedulePreview, loadReminderSchedulePreview,
  buildDailyPreviewText, buildBeforeClassPreviewText
} from '../widgets/ReminderPreview';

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
  @State bannerEnabled: boolean = false;
  @State fluidEnabled: boolean = false;
  @State fluidPrimary: string = 'room';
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
    this.bannerEnabled = AppPrefs.isBeforeClassBannerEnabled();
    this.fluidEnabled = AppPrefs.isBeforeClassFluidEnabled();
    this.fluidPrimary = AppPrefs.getBeforeClassFluidPrimary();
    await this.loadPreview();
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

  private fluidFieldLabel(key: string): string {
    if (key === 'name') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_name'));
    if (key === 'time') return getContext(this).resourceManager.getStringSync($r('app.string.reminder_fluid_field_time'));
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
                this.ToggleRow($r('app.string.pg_banner_reminder'), $r('app.string.pg_banner_reminder_sub'), this.bannerEnabled, (on: boolean) => {
                  this.bannerEnabled = on;
                  AppPrefs.setBeforeClassBannerEnabled(on);
                  this.applyNotifications();
                });
                this.SubDivider();
                this.ToggleRow($r('app.string.reminder_fluid_title'), $r('app.string.pg_fluid_sub_hm'), this.fluidEnabled, (on: boolean) => {
                  this.fluidEnabled = on;
                  AppPrefs.setBeforeClassFluidEnabled(on);
                  this.applyNotifications();
                });
                if (this.fluidEnabled) {
                  this.SubDivider();
                  Column() {
                    Text($r('app.string.reminder_fluid_fields')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                    Row({ space: 8 }) {
                      ForEach(['name', 'time', 'room'], (key: string) => {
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

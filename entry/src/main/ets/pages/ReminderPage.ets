/**
 * ReminderPage — 提醒
 * 完整翻译 ReminderScreen.kt (578L)
 * 保留: 总开关卡 + 每日提醒卡(时间选择 + 示例) + 每节课前提醒卡(分钟 + 横幅 + 流体云 + 字段选择)
 * 平台差异: Android 用 rememberLauncherForActivityResult 请求 POST_NOTIFICATIONS;
 *           HarmonyOS 由 reminderAgentManager 调度, 总开关仅写 pref + schedule/cancel。
 */
import { router } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';

@Entry
@Component
struct ReminderPage {
  @State masterEnabled: boolean = false;
  @State dailyEnabled: boolean = false;
  @State dailyTime: string = '07:00';
  @State beforeClassEnabled: boolean = false;
  @State beforeClassMins: number = 10;
  @State bannerEnabled: boolean = false;
  @State fluidEnabled: boolean = false;
  @State fluidPrimary: string = 'room';
  @State notificationError: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.masterEnabled = AppPrefs.isReminderEnabled();
    this.dailyEnabled = AppPrefs.isDailyReminderEnabled();
    this.dailyTime = AppPrefs.getDailyReminderTime();
    this.beforeClassEnabled = AppPrefs.isBeforeClassEnabled();
    this.beforeClassMins = AppPrefs.getBeforeClassMinutes();
    this.bannerEnabled = AppPrefs.isBeforeClassBannerEnabled();
    this.fluidEnabled = AppPrefs.isBeforeClassFluidEnabled();
    this.fluidPrimary = AppPrefs.getBeforeClassFluidPrimary();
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

  private fluidFieldLabel(key: string): string {
    if (key === 'name') return '课程名称';
    if (key === 'time') return '上课时间';
    return '上课地点';
  }

  build() {
    Column() {
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text('提醒')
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
            this.SwitchRow('bell', '开启提醒', '允许 Sleepy 发送课程通知', this.masterEnabled, (on: boolean) => {
              this.onMasterToggle(on);
            });
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          if (this.masterEnabled) {
            // ── 每日提醒卡 ──
            Column() {
              this.SwitchRow('clock', '每日提醒', '每天在指定时间推送今日课程摘要', this.dailyEnabled, (on: boolean) => {
                this.dailyEnabled = on;
                AppPrefs.setDailyReminderEnabled(on);
                this.applyNotifications();
              });
              if (this.dailyEnabled) {
                this.SubDivider();
                Row() {
                  Text('提醒时间').fontSize(14).fontColor(colors(this.isDark).onSurface);
                  Blank();
                  Text(this.dailyTime).fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).primary);
                }
                .width('100%').padding({ top: 12, bottom: 12, left: 4, right: 4 })
                .onClick(() => { this.openDailyTimePicker(); });
                this.SubDivider();
                Text('示例：今日 15 号 您有 3 节课 第一节课 高等数学 于 08:00 在 教学楼A101 上课')
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ left: 52, top: 8, bottom: 8, right: 4 });
              }
            }
            .width('100%').padding(16).borderRadius(20)
            .backgroundColor(colors(this.isDark).surfaceContainer);

            // ── 每节课前提醒卡 ──
            Column() {
              this.SwitchRow('bell', '每节课前提醒', '在每节课开始前提醒下节课信息', this.beforeClassEnabled, (on: boolean) => {
                this.beforeClassEnabled = on;
                AppPrefs.setBeforeClassEnabled(on);
                this.applyNotifications();
              });
              if (this.beforeClassEnabled) {
                this.SubDivider();
                Row() {
                  Text('提前').fontSize(14).fontColor(colors(this.isDark).onSurface);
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
                  Text('分钟').fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant).margin({ left: 8 });
                }.padding({ top: 8, bottom: 8, left: 4, right: 4 });
                this.SubDivider();
                Text('示例：下节课 高等数学 于 08:00 在 教学楼A101 上课')
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                  .padding({ left: 52, top: 8, bottom: 8, right: 4 });
                this.SubDivider();
                this.ToggleRow('横幅提醒', '在系统通知栏显示课前横幅', this.bannerEnabled, (on: boolean) => {
                  this.bannerEnabled = on;
                  AppPrefs.setBeforeClassBannerEnabled(on);
                  this.applyNotifications();
                });
                this.SubDivider();
                this.ToggleRow('流体云 / 超级岛', '在支持的小米、OPPO 手机上显示实时课程卡片', this.fluidEnabled, (on: boolean) => {
                  this.fluidEnabled = on;
                  AppPrefs.setBeforeClassFluidEnabled(on);
                  this.applyNotifications();
                });
                if (this.fluidEnabled) {
                  this.SubDivider();
                  Column() {
                    Text('胶囊主显示内容').fontSize(14).fontColor(colors(this.isDark).onSurface);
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
                    Text('点击通知后可展开课程详情。具体是否显示为流体云/超级岛由手机系统、通知权限和厂商服务资格决定。')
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

  @Builder SwitchRow(icon: string, title: string, subtitle: string, checked: boolean, onCheckedChange: (v: boolean) => void) {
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

  @Builder ToggleRow(title: string, subtitle: string, checked: boolean, onCheckedChange: (v: boolean) => void) {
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

/**
 * MinePage — "我的" 页面 + 更多设置
 * ArkTS API 21 兼容重写 — 移除 const/@BuilderParam/尾随闭包/obj-literal-span
 */
import { router, promptAction } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { AppPrefs } from '../utils/AppPrefs';
import { getVersionName, getVersionCode } from '../utils/VersionUtils';
import { ALL_PRESETS, ThemePreset } from '../theme/ThemePresets';
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { exportWakeUpJson, exportWakeUpShareText, exportIcs } from '../parser/ScheduleExporter';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';

/** 导出快照 — Android: state.currentTable / state.courses */
class ExportSnapshot {
  table: TimeTableEntity;
  courses: CourseEntity[];
  constructor(table: TimeTableEntity, courses: CourseEntity[]) {
    this.table = table;
    this.courses = courses;
  }
}

@Component
export struct MinePage {
  @State tableCount: number = 0;
  @State courseCount: number = 0;
  @State currentWeek: number = 1;
  @StorageLink(STORAGE_KEY_IS_DARK) darkMode: boolean = false;
  @State showMoreSettings: boolean = false;
  @State showAbout: boolean = false;
  @State language: string = 'zh-CN';
  @State showExport: boolean = false;
  @State exportText: string = '';
  @State exportFormat: string = 'json'; // 'json' or 'ics'
  @State exportTableName: string = '';
  @State exportCourseCount: number = 0;
  @State exportStartDate: string = '';
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  @State reminderEnabled: boolean = false;
  @State dailyReminder: boolean = true;
  @State dailyTime: string = '07:00';
  @State beforeClass: boolean = false;
  @State beforeClassMins: number = 10;
  @State editingTime: boolean = false;
  @State bannerEnabled: boolean = true;
  @State fluidEnabled: boolean = false;
  @State fluidPrimary: string = 'room';
  @State showFluidPicker: boolean = false;
  @State vertPunct: boolean = false;
  @State widgetColorless: boolean = false;
  @State widgetSeparator: boolean = false;
  @StorageLink(STORAGE_KEY_THEME) currentThemeKey: string = 'default';
  @State showColorPalette: boolean = false;
  @State errorMessage: string = '';
  @State notificationError: string = '';


  private repo: ScheduleRepository | null = null;
  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
    this.darkMode = AppPrefs.isDarkMode();
    this.currentThemeKey = AppPrefs.getThemeKey();
    SleepyThemeContext.fromPrefs(this.darkMode, this.currentThemeKey);
    this.displayMode = AppPrefs.getDisplayMode();
    this.showDate = AppPrefs.isShowDate();
    this.visibleDays = AppPrefs.getVisibleDays();
    this.reminderEnabled = AppPrefs.isReminderEnabled();
    this.dailyReminder = AppPrefs.isDailyReminderEnabled();
    this.dailyTime = AppPrefs.getDailyReminderTime();
    this.beforeClass = AppPrefs.isBeforeClassEnabled();
    this.beforeClassMins = AppPrefs.getBeforeClassMinutes();
    this.bannerEnabled = AppPrefs.isBeforeClassBannerEnabled();
    this.fluidEnabled = AppPrefs.isBeforeClassFluidEnabled();
    this.fluidPrimary = AppPrefs.getBeforeClassFluidPrimary();
    this.vertPunct = AppPrefs.isVertPunctReplace();
    this.widgetColorless = AppPrefs.isWidgetColorless();
    this.widgetSeparator = AppPrefs.isWidgetSeparator();
    this.language = AppPrefs.getLanguage();
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
    const tables = await this.repo.getAllTables();
    this.tableCount = tables.length;
    if (tables.length > 0) {
      const table = tables.find(t => t.isDefault) ?? tables[0];
      const courses = await this.repo.getCourses(table.id);
      this.courseCount = new Set(courses.map(c => c.courseName)).size;
      this.currentWeek = DateUtils.currentWeek(table.startDate);
    }
    } catch (e) {
      console.error('MinePage: loadStats failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  build() {
    Column() {
      if (this.showMoreSettings) {
        this.MoreSettingsView();
      } else if (this.showExport) {
        this.ExportView();
      } else if (this.showAbout) {
        this.AboutView();
      } else {
        this.MineMainView();
      }
    }.width('100%').height('100%')
  }

  @Builder MineMainView() {
    Column() {
      Row() {
        Text('我的')
          .fontSize(24).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.darkMode).onBackground);
      }.width('100%').padding(16);

      Scroll() {
        Column() {
          this.StatsCard();

          if (this.errorMessage) {
            Text(this.errorMessage).fontSize(13).fontColor(colors(this.darkMode).error).padding(12);
          }
          if (this.notificationError) {
            Text(this.notificationError).fontSize(13).fontColor(colors(this.darkMode).error).padding(12);
          }

          Column() {
            this.SettingsItem('book', '课表管理', () => {
              router.pushUrl({ url: 'pages/AllTablesPage' });
            });
            this.Divider();
            this.SettingsItem('share', '导出课表', () => { this.exportCurrent(); });
            this.Divider();
            this.SettingsItem('bell', '课程提醒', () => {
              this.reminderEnabled = !this.reminderEnabled;
              AppPrefs.setReminderEnabled(this.reminderEnabled);
              this.applyNotifications();
            }, this.reminderEnabled);
            if (this.reminderEnabled) {
              this.Divider();
              this.SettingsItem('clock', '每日提醒', () => {
                this.dailyReminder = !this.dailyReminder;
                AppPrefs.setDailyReminderEnabled(this.dailyReminder);
                this.applyNotifications();
              }, this.dailyReminder);
              this.Divider();
              this.SettingsItem('clock', '提醒时间', () => { this.openDailyTimePicker(); }, false, this.dailyTime);
              this.Divider();
                this.SettingsItem('plus', '课前提醒', () => {
                this.beforeClass = !this.beforeClass;
                AppPrefs.setBeforeClassEnabled(this.beforeClass);
                this.applyNotifications();
              }, this.beforeClass, this.beforeClass ? `${this.beforeClassMins}分钟前` : '关闭');
              if (this.beforeClass) {
                this.Divider();
                Row() {
                  Text('提前').fontSize(14).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ left: 72 });
                  TextInput({ text: String(this.beforeClassMins), placeholder: '1-999' })
                    .width(72).height(40).fontSize(15).fontColor(colors(this.darkMode).primary)
                    .backgroundColor(colors(this.darkMode).surface)
                    .borderRadius(20).textAlign(TextAlign.Center)
                    .border({ width: 1, color: colors(this.darkMode).outlineVariant })
                    .type(InputType.Number)
                    .onChange((value: string) => {
                      const digits = value.replace(/[^0-9]/g, '');
                      const v = parseInt(digits) || 1;
                      this.beforeClassMins = Math.max(1, Math.min(999, v));
                      AppPrefs.setBeforeClassMinutes(this.beforeClassMins);
                      this.applyNotifications();
                    });
                  Text('分钟前提醒').fontSize(14).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ left: 8 });
                }.padding({ left: 0, right: 16, bottom: 8 });
                this.Divider();
                this.SettingsItem('bell', '横幅通知', () => {
                  this.bannerEnabled = !this.bannerEnabled;
                  AppPrefs.setBeforeClassBannerEnabled(this.bannerEnabled);
                  this.applyNotifications();
                }, this.bannerEnabled);
                this.Divider();
                this.SettingsItem('water', '灵动通知', () => {
                  this.fluidEnabled = !this.fluidEnabled;
                  AppPrefs.setBeforeClassFluidEnabled(this.fluidEnabled);
                  this.applyNotifications();
                }, this.fluidEnabled);
                if (this.fluidEnabled) {
                  this.Divider();
                  this.SettingsItem('text_alignleft', '灵动优先字段', () => {
                    this.showFluidPicker = !this.showFluidPicker;
                  }, false, this.fluidPrimaryLabel());
                  if (this.showFluidPicker) {
                    Row() {
                      ForEach(['name', 'time', 'room'], (key: string) => {
                        Text(this.fluidPrimaryDisplay(key))
                          .fontSize(13)
                          .fontColor(this.fluidPrimary === key ? colors(this.darkMode).primary : colors(this.darkMode).onSurfaceVariant)
                          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                          .borderRadius(16)
                          .backgroundColor(this.fluidPrimary === key ? colors(this.darkMode).primaryContainer : colors(this.darkMode).surface)
                          .margin({ right: 8 })
                          .onClick(() => {
                            this.fluidPrimary = key;
                            AppPrefs.setBeforeClassFluidPrimary(key);
                            this.showFluidPicker = false;
                            this.applyNotifications();
                          });
                      }, (key: string) => key);
                    }.padding({ left: 72, bottom: 8 });
                  }
                }
              }
            }
            this.Divider();
            this.SettingsItem('moon', '深色模式', () => {
              this.darkMode = !this.darkMode;
              AppPrefs.setDarkMode(this.darkMode);
              SleepyThemeContext.fromPrefs(this.darkMode, this.currentThemeKey);
            }, this.darkMode);
            this.Divider();
            this.SettingsItem('palette', '主题色', () => { this.showColorPalette = !this.showColorPalette; }, false, this.presetLabel());
            if (this.showColorPalette) {
              // 跟随系统选项
              Row() {
                Row()
                  .width(32).height(32).borderRadius(16)
                  .backgroundColor(colors(this.darkMode).primaryContainer)
                  .border({ width: this.currentThemeKey === 'system' ? 3 : 1,
                    color: this.currentThemeKey === 'system' ? colors(this.darkMode).primary : colors(this.darkMode).outlineVariant })
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => {
                    this.currentThemeKey = 'system';
                    AppPrefs.setThemeKey('system');
                    SleepyThemeContext.fromPrefs(this.darkMode, this.currentThemeKey);
                  });
                Text('跟随系统').fontSize(12).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ left: 6 });
              }.padding({ left: 72, bottom: 8 });
              Row() {
                ForEach(ALL_PRESETS, (p: ThemePreset) => {
                  Row()
                    .width(32).height(32).borderRadius(16)
                    .backgroundColor(p.light.primary)
                    .border({ width: this.currentThemeKey === p.key ? 3 : 1,
                      color: this.currentThemeKey === p.key ? colors(this.darkMode).primary : colors(this.darkMode).outlineVariant })
                    .onClick(() => {
                      this.currentThemeKey = p.key;
                      AppPrefs.setThemeKey(p.key);
                      SleepyThemeContext.fromPrefs(this.darkMode, this.currentThemeKey);
                    });
                }, (p: ThemePreset) => p.key);
              }.padding({ left: 72, right: 16, bottom: 8 });
            }
            this.Divider();
            this.SettingsItem('refresh', '刷新小组件', () => { this.refreshWidgets(); });
            this.Divider();
            this.SettingsItem('settings', '更多设置', () => { this.showMoreSettings = true; });
            this.Divider();
            this.SettingsItem('info', '关于 Sleepy', () => { this.showAbout = true; }, false, 'v1.0.0');
          }
          .width('100%')
          .borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);
        }.width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.darkMode).background);
  }

  private async exportCurrent(): Promise<void> {
    if (!this.repo) {
      promptAction.showToast({ message: '课表数据尚未加载' });
      return;
    }
    const tables = await this.repo.getAllTables();
    const table = tables.find(t => t.isDefault) ?? tables[0];
    if (!table) {
      promptAction.showToast({ message: '暂无可导出的课表' });
      return;
    }
    const courses = await this.repo.getCourses(table.id);
    this.exportTableName = table.name;
    this.exportCourseCount = new Set(courses.map(c => c.courseName)).size;
    this.exportStartDate = table.startDate;
    this.exportSnapshot = new ExportSnapshot(table, courses);
    this.exportText = exportWakeUpJson(table, courses);
    this.showExport = true;
  }

  /** 导出视图用:当前表+课程 快照 (Android: state.currentTable / state.courses) */
  private currentExportTable(): ExportSnapshot | null {
    return this.exportSnapshot;
  }

  private exportSnapshot: ExportSnapshot | null = null;

  /** Android ExportScreen stamp() — yyyyMMddHHmmss */
  private exportStamp(): string {
    const d = new Date();
    const p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
  }

  /** 保存导出文件 — 对齐 Android exportAndShare (HarmonyOS 无系统 chooser,保存到用户下载目录) */
  private async saveExportFile(fileName: string, content: string): Promise<void> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const downloads = ctx.filesDir; // app 沙箱目录 (HarmonyOS 无公共 Download 直写)
      const path = `${downloads}/Sleepy_${fileName}`;
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      fileIo.closeSync(file.fd);
      promptAction.showToast({ message: `已保存: Sleepy_${fileName}` });
    } catch (e) {
      console.error('MinePage: saveExportFile failed', e);
      promptAction.showToast({ message: `保存失败: ${e instanceof Error ? e.message : '未知错误'}` });
    }
  }

  /** 复制到剪贴板 — Android shareText 的 HarmonyOS 等价 */
  private copyExportText(content: string): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, content);
      pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: '已复制，可粘贴到任何聊天工具' });
    } catch (e) {
      console.error('MinePage: copy to clipboard failed', e);
      promptAction.showToast({ message: `复制失败: ${e instanceof Error ? e.message : '未知错误'}` });
    }
  }

  @Builder ExportView() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left')).width(24).height(24)
          .fillColor(colors(this.darkMode).onBackground)
          .onClick(() => { this.showExport = false; });
        Text('导出课表').fontSize(20).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.darkMode).onBackground).margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // 顶部信息卡 — Android: table.name + 课程数·开学日期
          Column() {
            Text(this.exportTableName).fontSize(16).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.darkMode).onPrimaryContainer);
            Text(`${this.exportCourseCount} 门课程 · 开学 ${this.exportStartDate}`)
              .fontSize(14).fontColor(colors(this.darkMode).onPrimaryContainer)
              .margin({ top: 4 });
          }
          .width('100%').padding(20).borderRadius(20)
          .backgroundColor(colors(this.darkMode).primaryContainer)
          .alignItems(HorizontalAlign.Start);

          // 格式选项卡 — Android: 3 ExportItem
          Column() {
            this.ExportItem('code', 'WakeUp 兼容 JSON',
              '完整课表结构，可被 WakeUp 课表等同类 App 直接导入',
              () => {
                const t = this.currentExportTable();
                if (t) {
                  this.saveExportFile(`${t.table.name}_${this.exportStamp()}.json`, exportWakeUpJson(t.table, t.courses));
                }
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outlineVariant).opacity(0.5);
            this.ExportItem('share', '分享文本',
              '短文本格式，可粘贴到任何聊天工具',
              () => {
                const t = this.currentExportTable();
                if (t) {
                  this.copyExportText(exportWakeUpShareText(t.table, t.courses));
                }
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outlineVariant).opacity(0.5);
            this.ExportItem('calendar', 'ICS 日历',
              '标准 iCalendar 格式，可导入系统日历 / Google / Apple Calendar',
              () => {
                const t = this.currentExportTable();
                if (t) {
                  this.saveExportFile(`${t.table.name}_${this.exportStamp()}.ics`, exportIcs(t.table, t.courses));
                }
              });
          }
          .width('100%').borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);

          // 预览 — Android 无此区;HarmonyOS 保留文本预览便于核对
          Column() {
            Text('内容预览').fontSize(12).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ bottom: 4 });
            Text(this.exportText).fontSize(11).fontColor(colors(this.darkMode).onSurface)
              .maxLines(8).textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%');
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer)
          .alignItems(HorizontalAlign.Start);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).width('100%').scrollBar(BarState.Off);
    }.width('100%').height('100%').backgroundColor(colors(this.darkMode).background);
  }

  @Builder
  ExportItem(icon: string, title: string, subtitle: string, onClick: () => void) {
    Row() {
      Row() {
        if (icon === 'code') {
          Image($r('sys.symbol.doc_text')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
        } else if (icon === 'share') {
          Image($r('sys.symbol.share')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
        } else {
          Image($r('sys.symbol.calendar')).width(20).height(20).fillColor(colors(this.darkMode).onPrimaryContainer);
        }
      }.width(40).height(40).borderRadius(12)
       .backgroundColor(colors(this.darkMode).primaryContainer)
       .justifyContent(FlexAlign.Center);

      Column() {
        Text(title).fontSize(15).fontColor(colors(this.darkMode).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ top: 2 });
      }.layoutWeight(1).margin({ left: 14 }).alignItems(HorizontalAlign.Start);

      Image($r('sys.symbol.chevron_right')).width(16).height(16)
        .fillColor(colors(this.darkMode).outlineVariant);
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .onClick(onClick);
  }

  /** Android ReminderScreen showTimePicker — TimePickerDialog 24h,确认写 pref + 重排 */
  private openDailyTimePicker(): void {
    const parts: string[] = this.dailyTime.split(':');
    const now = new Date();
    const h: number = parts.length > 0 && parts[0] !== '' ? Number(parts[0]) : 7;
    const m: number = parts.length > 1 && parts[1] !== '' ? Number(parts[1]) : 0;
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

  private async applyNotifications(): Promise<void> {
    try {
      this.notificationError = '';
      const scheduler = new CourseNotificationScheduler(getContext(this));
      await scheduler.scheduleAll();
    } catch (error) {
      console.error('MinePage: applyNotifications failed', error);
      this.notificationError = error instanceof Error ? error.message : String(error);
    }
  }
  private async refreshWidgets(): Promise<void> {
    await WidgetUpdater.refreshAll();
    promptAction.showToast({ message: '小组件刷新请求已发送' });
  }

  private presetLabel(): string {
    const key = this.currentThemeKey;
    if (key === 'default') return '默认';
    if (key === 'spring') return '春绿';
    if (key === 'ocean') return '海蓝';
    if (key === 'peach') return '蜜桃';
    if (key === 'slate') return '石板';
    if (key === 'system') return '跟随系统';
    return '默认';
  }

  private fluidPrimaryLabel(): string {
    return this.fluidPrimaryDisplay(this.fluidPrimary);
  }

  private fluidPrimaryDisplay(key: string): string {
    if (key === 'name') return '课程名';
    if (key === 'time') return '时间';
    return '教室';
  }

  @Builder StatsCard() {
    Row() {
      this.StatItem(`${this.tableCount}`, '课表数');
      this.VerticalDivider();
      this.StatItem(`${this.courseCount}`, '课程数');
      this.VerticalDivider();
      this.StatItem(`${this.currentWeek}`, '当前周');
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
    .padding({ top: 16, bottom: 16, left: 8, right: 8 })
    .borderRadius(20)
    .backgroundColor(colors(this.darkMode).surfaceContainer);
  }

  @Builder StatItem(value: string, label: string) {
    Column() {
      Text(value).fontSize(24).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).primary);
      Text(label).fontSize(11).fontColor(colors(this.darkMode).onSurfaceVariant);
    }.alignItems(HorizontalAlign.Center).layoutWeight(1);
  }

  @Builder VerticalDivider() {
    Row().width(1).height(36).backgroundColor(colors(this.darkMode).outline).opacity(0.18);
  }

  @Builder IconFor(name: string) {
    if (name === 'book') {
      Image($r('sys.symbol.book')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'share') {
      Image($r('sys.symbol.share')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'bell') {
      Image($r('sys.symbol.bell')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'clock') {
      Image($r('sys.symbol.calendar')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'moon') {
      Image($r('sys.symbol.moon')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'palette') {
      Image($r('sys.symbol.paintpalette')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'refresh') {
      Image($r('sys.symbol.arrow_clockwise')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'settings') {
      Image($r('sys.symbol.gearshape')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else if (name === 'info') {
      Image($r('sys.symbol.info_circle')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    } else {
      Image($r('sys.symbol.person')).width(20).height(20).fillColor(colors(this.darkMode).primary);
    }
  }

  @Builder SettingsItem(icon: string, label: string, onClick: () => void,
    hasToggle?: boolean, value?: string) {
    Row() {
      Row() {
        this.IconFor(icon);
      }.width(40).height(40).borderRadius(12)
       .backgroundColor(colors(this.darkMode).primaryContainer)
       .justifyContent(FlexAlign.Center);
      Text(label).fontSize(15).fontColor(colors(this.darkMode).onSurface)
        .layoutWeight(1).margin({ left: 16 });
      if (hasToggle !== undefined) {
        Toggle({ type: ToggleType.Switch, isOn: hasToggle })
          .onChange((v: boolean) => { onClick(); })
          .selectedColor(colors(this.darkMode).primary);
      } else if (value) {
        Text(value).fontSize(13).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ right: 4 });
      }
      Image($r('sys.symbol.chevron_right'))
        .width(16).height(16).fillColor(colors(this.darkMode).outlineVariant);
    }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 }).onClick(() => { if (hasToggle === undefined) { onClick(); } });
  }

  @Builder Divider() {
    Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outline).opacity(0.18).margin({ left: 72 });
  }

  @Builder MoreSettingsView() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left')).width(24).height(24).fillColor(colors(this.darkMode).onBackground)
          .onClick(() => { this.showMoreSettings = false; });
        Text('更多设置').fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.darkMode).onBackground).margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column() {
          // 语言
          Column() {
            Text('语言').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Row().height(4);
            this.LangRow('zh-CN', '简体中文', 0, 5);
            this.LangRow('zh-TW', '繁體中文', 1, 5);
            this.LangRow('en', 'English', 2, 5);
            this.LangRow('ja', '日本語', 3, 5);
            this.LangRow('es', 'Español', 4, 5);
          }.width('100%').padding(16).borderRadius(20).backgroundColor(colors(this.darkMode).surfaceContainer).margin({ bottom: 16 });

          // 显示模式
          Column() {
            Text('显示模式').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Row().height(4);
            this.DisplayModeOption('节次显示', '显示「第3-4节」格式', this.displayMode === 'node', () => {
              this.displayMode = 'node'; AppPrefs.setDisplayMode('node');
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outlineVariant).opacity(0.3);
            this.DisplayModeOption('时间显示', '显示「08:00-09:40」格式', this.displayMode === 'time', () => {
              this.displayMode = 'time'; AppPrefs.setDisplayMode('time');
            });
          }.width('100%').padding(16).borderRadius(20).backgroundColor(colors(this.darkMode).surfaceContainer).margin({ bottom: 16 });

          // 网格视图
          Column() {
            Text('网格视图').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Row().height(4);
            this.SettingToggleRow('显示日期', '在网格顶部显示具体日期', this.showDate,
              (v: boolean) => { this.showDate = v; AppPrefs.setShowDate(v); });
            Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outlineVariant).opacity(0.3);
            this.SettingToggleRow('标点压缩', '全角标点压缩为半角', this.vertPunct,
              (v: boolean) => { this.vertPunct = v; AppPrefs.setVertPunctReplace(v); });
          }.width('100%').padding(16).borderRadius(20).backgroundColor(colors(this.darkMode).surfaceContainer).margin({ bottom: 16 });

          // 小组件
          Column() {
            Text('小组件').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Row().height(4);
            this.SettingToggleRow('不染色', '小组件使用无色背景', this.widgetColorless,
              (v: boolean) => { this.widgetColorless = v; AppPrefs.setWidgetColorless(v); this.refreshWidgets(); });
            Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outlineVariant).opacity(0.3);
            this.SettingToggleRow('显示分隔线', '每节课之间显示分隔线', this.widgetSeparator,
              (v: boolean) => { this.widgetSeparator = v; AppPrefs.setWidgetSeparator(v); this.refreshWidgets(); });
          }.width('100%').padding(16).borderRadius(20).backgroundColor(colors(this.darkMode).surfaceContainer).margin({ bottom: 16 });

          // 可见天数
          Column() {
            Text('可见天数').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Row().height(4);
            Text('选择在课表中显示的天数').fontSize(12).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ bottom: 8 });
            ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
              Row() {
                Text(DateUtils.chineseDay(day)).fontSize(15).fontColor(colors(this.darkMode).onSurface).layoutWeight(1);
                Toggle({ type: ToggleType.Switch, isOn: this.visibleDays.has(day) })
                  .onChange((on: boolean) => {
                    const nd = new Set(this.visibleDays);
                    if (on) { nd.add(day); } else { nd.delete(day); }
                    if (nd.size > 0) { this.visibleDays = nd; AppPrefs.setVisibleDays(nd); }
                  }).selectedColor(colors(this.darkMode).primary);
              }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
            }, (day: number) => day.toString());
          }.width('100%').padding(16).borderRadius(20).backgroundColor(colors(this.darkMode).surfaceContainer).margin({ bottom: 16 });

          // 深色模式
          Column() {
            Text('深色模式').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Row().height(4);
            this.SettingToggleRow('深色模式', '切换深色/浅色外观', this.darkMode,
              (v: boolean) => { this.darkMode = v; AppPrefs.setDarkMode(v); SleepyThemeContext.fromPrefs(v, this.currentThemeKey); });
          }.width('100%').padding(16).borderRadius(20).backgroundColor(colors(this.darkMode).surfaceContainer).margin({ bottom: 16 });

          // 主题色
          Column() {
            Text('主题色').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Row().height(4);
            ForEach(ALL_PRESETS, (p: ThemePreset) => {
              Row() {
                Row().width(40).height(40).borderRadius(20).backgroundColor(p.light.primary);
                Text(p.key === 'default' ? '默认' : p.key === 'spring' ? '春绿' : p.key === 'ocean' ? '海蓝' :
                  p.key === 'peach' ? '蜜桃' : p.key === 'slate' ? '石板' : p.key)
                  .fontSize(15).fontColor(colors(this.darkMode).onSurface).layoutWeight(1).margin({ left: 12 });
                if (this.currentThemeKey === p.key) {
                  Text('✓').fontSize(16).fontColor(colors(this.darkMode).primary).fontWeight(FontWeight.Bold);
                }
              }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 })
               .onClick(() => { this.currentThemeKey = p.key; AppPrefs.setThemeKey(p.key); SleepyThemeContext.fromPrefs(this.darkMode, this.currentThemeKey); });
            }, (p: ThemePreset) => p.key);
          }.width('100%').padding(16).borderRadius(20).backgroundColor(colors(this.darkMode).surfaceContainer).margin({ bottom: 16 });
        }.width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }.layoutWeight(1).scrollBar(BarState.Off);
    }.width('100%').height('100%').backgroundColor(colors(this.darkMode).background);
  }

  @Builder LangRow(code: string, display: string, idx: number, total: number) {
    Row() {
      Text(display).fontSize(15)
        .fontColor(this.language === code ? colors(this.darkMode).primary : colors(this.darkMode).onSurface)
        .layoutWeight(1);
      if (this.language === code) {
        Text('✓').fontSize(16).fontColor(colors(this.darkMode).primary).fontWeight(FontWeight.Bold);
      }
    }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 })
     .onClick(() => { this.language = code; AppPrefs.setLanguage(code); promptAction.showToast({ message: `语言已切换为${display}` }); });
    if (idx < total - 1) {
      Row().width('100%').height(0.5).backgroundColor(colors(this.darkMode).outlineVariant).opacity(0.3);
    }
  }

  @Builder DisplayModeOption(label: string, subtitle: string, selected: boolean, onClick: () => void) {
    Row() {
      Column() {
        Text(label).fontSize(15).fontColor(selected ? colors(this.darkMode).primary : colors(this.darkMode).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.darkMode).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      if (selected) { Text('✓').fontSize(16).fontColor(colors(this.darkMode).primary).fontWeight(FontWeight.Bold); }
    }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 }).onClick(onClick);
  }

  @Builder SettingToggleRow(label: string, subtitle: string, checked: boolean, onCheckedChange: (v: boolean) => void) {
    Row() {
      Column() {
        Text(label).fontSize(15).fontColor(colors(this.darkMode).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.darkMode).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Toggle({ type: ToggleType.Switch, isOn: checked }).onChange(onCheckedChange).selectedColor(colors(this.darkMode).primary);
    }.width('100%').padding({ top: 4, bottom: 4, left: 4, right: 4 });
  }

  @Builder AboutView() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left')).width(24).height(24).fillColor(colors(this.darkMode).onBackground)
          .onClick(() => { this.showAbout = false; });
        Text('关于').fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.darkMode).onBackground).margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // ── App 名 + 动态版本号 ──
          Column() {
            Text('Sleepy 课表')
              .fontSize(24).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.darkMode).onSurface);
            Text(`v${getVersionName()} · build ${getVersionCode()}`)
              .fontSize(14).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ top: 4 });
          }
          .width('100%').alignItems(HorizontalAlign.Center).padding({ top: 8, bottom: 8 });

          // ── 版本信息卡片 ──
          Column() {
            Row() {
              Image($r('sys.symbol.info_circle')).width(20).height(20).fillColor(colors(this.darkMode).primary);
              Column() {
                Text('版本信息')
                  .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
                Text(`HarmonyOS 版 ${getVersionName()} (${getVersionCode()})`)
                  .fontSize(13).fontColor(colors(this.darkMode).onSurfaceVariant);
              }.margin({ left: 12 });
            }
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);

          // ── 作者卡片 ──
          Column() {
            Row() {
              Image($r('sys.symbol.person_fill')).width(20).height(20).fillColor(colors(this.darkMode).primary);
              Column() {
                Text('作者')
                  .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
                Text('Lingion')
                  .fontSize(13).fontColor(colors(this.darkMode).onSurfaceVariant);
              }.margin({ left: 12 }).layoutWeight(1);
              Image($r('sys.symbol.arrow_up_right')).width(16).height(16)
                .fillColor(colors(this.darkMode).primary)
                .onClick(() => { this.openLink('https://github.com/lingion'); });
            }
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);

          // ── 源码卡片 ──
          Column() {
            Row() {
              Image($r('sys.symbol.list_bullet')).width(20).height(20).fillColor(colors(this.darkMode).primary);
              Column() {
                Text('源码')
                  .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
                Text('github.com/lingion/sleepy')
                  .fontSize(13).fontColor(colors(this.darkMode).primary).decoration({ type: TextDecorationType.Underline });
              }.margin({ left: 12 }).layoutWeight(1);
              Image($r('sys.symbol.arrow_up_right')).width(16).height(16)
                .fillColor(colors(this.darkMode).primary)
                .onClick(() => { this.openLink('https://github.com/lingion/sleepy'); });
            }
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);

          // ── 许可卡片 ──
          Column() {
            Text('开源许可')
              .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Text('本项目基于 GPL-3.0 协议开源')
              .fontSize(13).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ top: 4 });
            Text('欢迎贡献代码和问题反馈')
              .fontSize(13).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ top: 2 });
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);

          // ── 技术栈 ──
          Column() {
            Text('技术栈')
              .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.darkMode).onSurface);
            Text('ArkTS + ArkUI · HarmonyOS NEXT')
              .fontSize(13).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ top: 4 });
            Text('SQLite RDB · Material You Design')
              .fontSize(13).fontColor(colors(this.darkMode).onSurfaceVariant).margin({ top: 2 });
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.darkMode).surfaceContainer);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.darkMode).background);
  }

  private openLink(url: string): void {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.default'],
        uri: url
      };
      ctx.startAbility(want);
    } catch (e) {
      console.error(`MinePage: openLink failed: ${e instanceof Error ? e.message : String(e)}`);
      promptAction.showToast({ message: '无法打开链接' });
    }
  }
}
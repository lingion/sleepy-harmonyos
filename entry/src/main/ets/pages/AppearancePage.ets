/**
 * AppearancePage — 外观与显示
 * 完整翻译 AppearanceScreen.kt (411L)
 * 保留: 分组① 主题色彩(跟随系统 + 5 预设) + 分组② 课程显示(时间显示/星期/日期) + 分组③ 小组件(底色/分隔线/竖排)
 * 平台差异: Android 有 themeMode(浅色/深色/跟随系统)三态; 本移植用 isDark 布尔简化, 故深色用单个开关。
 *           跟随系统配色(Material You 动态取色)为 Android 专有, HarmonyOS 无对应, themeKey='system' 回退默认色。
 */
import { router } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { ALL_PRESETS, ThemePreset, KEY_SYSTEM } from '../theme/ThemePresets';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { DateUtils } from '../utils/DateUtils';
import { WidgetUpdater } from '../widgets/WidgetUpdater';

@Entry
@Component
struct AppearancePage {
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageLink(STORAGE_KEY_THEME) currentThemeKey: string = 'default';
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  @State vertPunct: boolean = false;
  @State widgetColorless: boolean = false;
  @State widgetSeparator: boolean = false;

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    this.currentThemeKey = AppPrefs.getThemeKey();
    SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
    this.displayMode = AppPrefs.getDisplayMode();
    this.showDate = AppPrefs.isShowDate();
    this.visibleDays = AppPrefs.getVisibleDays();
    this.vertPunct = AppPrefs.isVertPunctReplace();
    this.widgetColorless = AppPrefs.isWidgetColorless();
    this.widgetSeparator = AppPrefs.isWidgetSeparator();
  }

  private async refreshWidgets(): Promise<void> {
    await WidgetUpdater.refreshAll();
  }

  private setThemeKey(key: string): void {
    this.currentThemeKey = key;
    AppPrefs.setThemeKey(key);
    SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
    this.refreshWidgets();
  }

  private setDisplayMode(mode: string): void {
    this.displayMode = mode;
    AppPrefs.setDisplayMode(mode);
    this.refreshWidgets();
  }

  build() {
    Column() {
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text('外观与显示')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // ── 分组① 主题色彩 ──
          this.SectionHeader('主题色彩');

          this.SystemThemeCard();

          // 5 套预设 2 列网格
          Grid() {
            ForEach(ALL_PRESETS, (p: ThemePreset) => {
              GridItem() {
                this.PresetThemeCard(p);
              };
            }, (p: ThemePreset) => p.key);
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(12)
          .rowsGap(12);

          // 深色模式 (port 用 isDark 布尔替代 Android 三态 themeMode)
          Column() {
            Row() {
              Column() {
                Text('深色模式').fontSize(15).fontColor(colors(this.isDark).onSurface);
                Text('切换深色/浅色外观').fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
              Toggle({ type: ToggleType.Switch, isOn: this.isDark })
                .onChange((v: boolean) => {
                  this.isDark = v;
                  AppPrefs.setDarkMode(v);
                  SleepyThemeContext.fromPrefs(v, this.currentThemeKey);
                })
                .selectedColor(colors(this.isDark).primary);
            }.width('100%').padding({ top: 4, bottom: 4, left: 4, right: 4 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 分隔线 ──
          Row().width('100%').height(1).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.4);

          // ── 分组② 课程显示 ──
          this.SectionHeader('课程显示', '同时影响课表和小组件');

          // 课程时间显示
          Column() {
            Text('课程时间显示').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
            Row().height(4);
            this.DisplayModeOption('统一显示节次', '所有课程显示为「第N节」', this.displayMode === 'node', () => { this.setDisplayMode('node'); });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.DisplayModeOption('统一显示时间', '所有课程显示为「HH:mm–HH:mm」', this.displayMode === 'time', () => { this.setDisplayMode('time'); });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 显示星期
          Column() {
            Text('显示星期').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
            Text('取消勾选的星期将在所有视图中隐藏').fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4, bottom: 8 });
            ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
              Row() {
                Text(DateUtils.chineseDay(day)).fontSize(15).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
                Toggle({ type: ToggleType.Switch, isOn: this.visibleDays.has(day) })
                  .onChange((on: boolean) => {
                    const nd = new Set(this.visibleDays);
                    if (on) { nd.add(day); } else { nd.delete(day); }
                    if (nd.size > 0) {
                      this.visibleDays = nd;
                      AppPrefs.setVisibleDays(nd);
                      this.refreshWidgets();
                    }
                  }).selectedColor(colors(this.isDark).primary);
              }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
            }, (day: number) => day.toString());
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // 课表显示日期
          Column() {
            this.SettingToggleRow('课表显示日期', '在每列表头显示具体日期（月/日）', this.showDate, (v: boolean) => {
              this.showDate = v;
              AppPrefs.setShowDate(v);
              this.refreshWidgets();
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 分隔线 ──
          Row().width('100%').height(1).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.4);

          // ── 分组③ 小组件 ──
          this.SectionHeader('小组件');

          Column() {
            Text('小组件设置').fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
            Row().height(4);
            this.SettingToggleRow('统一课程底色', '开启后课表和小组件的课程底色统一为中性灰，自定义颜色的课程不受影响', this.widgetColorless, (v: boolean) => {
              this.widgetColorless = v;
              AppPrefs.setWidgetColorless(v);
              this.refreshWidgets();
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.SettingToggleRow('周视图分隔线', '纯文字周视图中课程名之间是否显示分隔线', this.widgetSeparator, (v: boolean) => {
              this.widgetSeparator = v;
              AppPrefs.setWidgetSeparator(v);
              this.refreshWidgets();
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.SettingToggleRow('竖排标点优化', '课名竖排时将（）《》等横排符号替换为专用竖排符号（实验功能）', this.vertPunct, (v: boolean) => {
              this.vertPunct = v;
              AppPrefs.setVertPunctReplace(v);
              this.refreshWidgets();
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder SectionHeader(title: string, subtitle?: string) {
    Column() {
      Text(title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onBackground);
      if (subtitle) {
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }
    }.width('100%').padding({ top: 8, left: 4 }).alignItems(HorizontalAlign.Start);
  }

  @Builder SystemThemeCard() {
    Row() {
      Row() {
        Image($r('sys.symbol.wand_and_stars')).width(28).height(28).fillColor(colors(this.isDark).onPrimaryContainer);
      }.width(56).height(56).borderRadius(16)
       .backgroundColor(colors(this.isDark).primaryContainer)
       .justifyContent(FlexAlign.Center);
      Column() {
        Text('跟随系统').fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface);
        Text('跟随系统主题色').fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }.layoutWeight(1).margin({ left: 16 }).alignItems(HorizontalAlign.Start);
      if (this.currentThemeKey === KEY_SYSTEM) {
        Text('✓').fontSize(24).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
      }
    }
    .width('100%').padding(16).borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .border({
      width: this.currentThemeKey === KEY_SYSTEM ? 2 : 1,
      color: this.currentThemeKey === KEY_SYSTEM ? colors(this.isDark).primary : colors(this.isDark).outline
    })
    .onClick(() => { this.setThemeKey(KEY_SYSTEM); });
  }

  @Builder PresetThemeCard(p: ThemePreset) {
    Column() {
      Row({ space: 8 }) {
        Row().width(28).height(28).borderRadius(8).backgroundColor(p.light.primary);
        Row().width(28).height(28).borderRadius(8).backgroundColor(p.light.secondary);
        Row().width(28).height(28).borderRadius(8).backgroundColor(p.light.tertiary);
      };
      Row() {
        Text(p.displayName).fontSize(14).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        if (this.currentThemeKey === p.key) {
          Text('✓').fontSize(20).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
        }
      }.margin({ top: 12 });
    }
    .width('100%').padding(16).borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .border({
      width: this.currentThemeKey === p.key ? 2 : 1,
      color: this.currentThemeKey === p.key ? colors(this.isDark).primary : colors(this.isDark).outline
    })
    .onClick(() => { this.setThemeKey(p.key); });
  }

  @Builder DisplayModeOption(label: string, subtitle: string, selected: boolean, onClick: () => void) {
    Row() {
      Column() {
        Text(label).fontSize(15).fontColor(selected ? colors(this.isDark).primary : colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      if (selected) {
        Text('✓').fontSize(16).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
      }
    }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 }).onClick(onClick);
  }

  @Builder SettingToggleRow(label: string, subtitle: string, checked: boolean, onCheckedChange: (v: boolean) => void) {
    Row() {
      Column() {
        Text(label).fontSize(15).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      Toggle({ type: ToggleType.Switch, isOn: checked })
        .onChange(onCheckedChange)
        .selectedColor(colors(this.isDark).primary);
    }.width('100%').padding({ top: 4, bottom: 4, left: 4, right: 4 });
  }
}

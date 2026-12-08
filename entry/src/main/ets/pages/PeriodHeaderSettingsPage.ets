/**
 * PeriodHeaderSettingsPage — 节次表头设置
 *
 * 对齐 Android PeriodHeaderSettingsScreen.kt 的六项能力:
 *   表头样式 (arabic/chinese/financial/circled/roman, AppPrefs KEY_PERIOD_HEADER_STYLE)
 *   表头布局 (legacy / three_line, KEY_PERIOD_HEADER_LAYOUT)
 *   显示 "X" (KEY_PERIOD_HEADER_SHOW_X)
 *   隐藏时间行 (KEY_PERIOD_HEADER_HIDE_TIME, 仅 legacy)
 *   悬挂偏移 hanging (-1..1, KEY_PERIOD_HEADER_HANGING, 仅 three_line)
 *   时间对齐 (dash / center, KEY_PERIOD_HEADER_TIME_ALIGNMENT, legacy 且未隐藏时间)
 *
 * 持久层: utils/PeriodHeaderFormatter.ets 后半部的 period_header_* 读写层
 * (AppPrefs.ets 只导出键常量无读写函数且一行不许改; 键名/默认值与 Android AppPrefs.kt:838-893 对齐)。
 * 本页预览与「当前表头」实时消费 utils/PeriodHeaderFormatter.ets 的纯格式化函数
 * (真源 = Android PeriodHeaderFormatter.kt), 样式/显示 X 改动即刻反映到预览。
 *
 * 边界说明 (与旧注释的差异): 旧注释称六键"没有渲染层消费方, 做成开关看不出变化" —
 * 现在偏好层 + 预览消费已就位, 网格渲染层 (components/CourseTableView.ets) 已接线消费
 * 表头样式 (PeriodHeaderFormatter.range), 本页原编译可达闸方法 compileGateSmoke 与
 * 三个 util import 已随之删除 (编译可达性改由 CourseTableView 这一真实消费方保证)。
 */
import { router, promptAction } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import {
  PeriodHeaderFormatter, getPeriodHeaderStyle, setPeriodHeaderStyle,
  getPeriodHeaderLayout, setPeriodHeaderLayout,
  getPeriodHeaderHanging, setPeriodHeaderHanging,
  isPeriodHeaderShowX, setPeriodHeaderShowX,
  isPeriodHeaderHideTime, setPeriodHeaderHideTime,
  getPeriodHeaderTimeAlignment, setPeriodHeaderTimeAlignment
} from '../utils/PeriodHeaderFormatter';
import { SettingsFlatCard, SettingToggleRow } from '../components/SettingsCards';
import { SettingsLayout } from '../components/SettingsLayout';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';

// 表头样式档位 — 与 Android HeaderStylePreviews (PeriodHeaderSettingsScreen.kt:194-200) 同序
const STYLE_KEYS: string[] = ['arabic', 'chinese', 'financial', 'circled', 'roman'];
const STYLE_CAPTIONS: string[] = ['1  2  3', '一  二  三', '壹  贰  叁', '①  ②  ③', 'Ⅰ  Ⅱ  Ⅲ'];
// 布局/对齐档位 — 文案对齐 Android strings.xml:1025/1028/1035-1036
// 标签改由资源键直取: appearance_layout_legacy / appearance_layout_three_line /
// appearance_header_alignment_dash / appearance_header_alignment_center

@Entry
@Component
struct PeriodHeaderSettingsPage {
  // ── 表头偏好 (六键, 对齐 Android PeriodHeaderSettingsScreen 的六项能力) ──
  @State headerStyle: string = 'arabic';
  @State headerLayout: string = 'legacy';
  @State hangingUnits: number = 0;
  @State hangingBaseline: number = 0;
  @State sliderWidth: number = 0;
  @State showX: boolean = false;
  @State hideTime: boolean = false;
  @State timeAlignment: string = 'dash';
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      // 表头六键初值 — 经 utils/PeriodHeaderFormatter.ets 读写层 (AppPrefs.ets 未动)
      const ctx: Context = getContext(this);
      this.headerStyle = getPeriodHeaderStyle(ctx);
      this.headerLayout = getPeriodHeaderLayout(ctx);
      this.hangingUnits = getPeriodHeaderHanging(ctx);
      this.hangingBaseline = this.hangingUnits;
      this.showX = isPeriodHeaderShowX(ctx);
      this.hideTime = isPeriodHeaderHideTime(ctx);
      this.timeAlignment = getPeriodHeaderTimeAlignment(ctx);
    } catch (e) {
      console.error('PeriodHeaderSettingsPage: load failed', e);
      promptAction.showToast({ message: e instanceof Error ? e.message : String(e) });
    }
  }

  // ─── 表头偏好处理器 — 写 utils/PeriodHeaderFormatter.ets 读写层, @State 驱动预览 ──

  private selectStyle(styleKey: string): void {
    this.headerStyle = styleKey;
    setPeriodHeaderStyle(getContext(this), styleKey);
  }

  private selectLayout(layoutKey: string): void {
    this.headerLayout = layoutKey;
    setPeriodHeaderLayout(getContext(this), layoutKey);
  }

  private toggleShowX(v: boolean): void {
    this.showX = v;
    setPeriodHeaderShowX(getContext(this), v);
  }

  private toggleHideTime(v: boolean): void {
    this.hideTime = v;
    setPeriodHeaderHideTime(getContext(this), v);
  }

  private selectTimeAlignment(v: string): void {
    this.timeAlignment = v;
    setPeriodHeaderTimeAlignment(getContext(this), v);
  }

  /** 悬挂偏移 — Android GlassSlider steps=19 (0.1 步进); 拖动改状态, 松手落库 (SliderChangeMode.End) */
  private onHangingChange(value: number, mode: SliderChangeMode): void {
    const rounded: number = Math.round(value * 10) / 10;
    this.hangingUnits = rounded;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      setPeriodHeaderHanging(getContext(this), rounded);
    }
  }

  /** 预览标签 — 与 Android HeaderStylePreviews 同口径: 预览槽 = 单节 (node 12); showX 开 → fullLabel, 关 → range(12,12)=label */
  private previewLabelFor(styleKey: string): string {
    if (this.showX) {
      return PeriodHeaderFormatter.fullLabel(12, styleKey);
    }
    return PeriodHeaderFormatter.range(12, 12, styleKey);
  }

  private textWidth(text: string, fontSize: number, fontWeight: number = 400): number {
    const measured: SizeOptions = this.getUIContext().getMeasureUtils().measureTextSize({
      textContent: text, fontSize: fontSize, fontWeight: fontWeight
    });
    return px2vp(Number(measured.width));
  }

  private previewWidth(key: string): number {
    const labelWidth: number = this.textWidth(this.previewLabelFor(key), 12, 600);
    const timeWidth: number = this.textWidth('08:00', 10);
    if (this.headerLayout === 'three_line') {
      return Math.max(46, labelWidth + timeWidth + 6);
    }
    return Math.max(46, Math.max(labelWidth, this.hideTime ? 0 : this.textWidth('08:00-08:45', 10)) + 6);
  }

  private hangingOffset(key: string): number {
    return this.hangingUnits * (this.textWidth(this.previewLabelFor(key), 12, 600) + this.textWidth('08:00', 10)) / 2;
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.appearance_period_header'),
        onBack: (): void => { router.back(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.PageBody(); }
      })
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  PageBody() {
    Scroll(this.scroller) {
      Column({ space: SettingsLayout.cardGap }) {
        Column({ space: 8 }) {
          Text($r('app.string.appearance_header_preview'))
            .fontSize(SettingsLayout.headingStyle.fontSize)
            .fontWeight(SettingsLayout.headingStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface);
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(STYLE_KEYS, (key: string, index: number) => {
              Column({ space: 5 }) {
                Column() {
                  if (this.headerLayout === 'three_line') {
                    Text('08:00').fontSize(10).lineHeight(14).fontColor(colors(this.isDark).onSurfaceVariant)
                      .translate({ x: -this.hangingOffset(key) / 2 });
                  }
                  Text(this.previewLabelFor(key)).fontSize(12).lineHeight(14).fontWeight(600)
                    .fontColor(colors(this.isDark).onSurface)
                    .translate({ x: this.headerLayout === 'three_line' ? this.hangingOffset(key) / 2 : 0 });
                  if (this.headerLayout === 'three_line') {
                    Text('08:45').fontSize(10).lineHeight(14).fontColor(colors(this.isDark).onSurfaceVariant)
                      .translate({ x: -this.hangingOffset(key) / 2 });
                  } else if (!this.hideTime) {
                    Text('08:00-08:45').fontSize(10)
                      .fontColor(colors(this.isDark).onSurfaceVariant);
                  }
                }
                .width(this.previewWidth(key)).height(52).padding(3)
                .justifyContent(FlexAlign.Center).borderRadius(8)
                .backgroundColor(colors(this.isDark).surfaceContainerLow);
                Text(STYLE_CAPTIONS[index]).fontSize(11).lineHeight(16)
                  .fontColor(this.headerStyle === key ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant);
              }
              .constraintSize({ minWidth: 76 }).padding(6).margin({ right: 8, bottom: 8 })
              .borderRadius(12)
              .backgroundColor(this.headerStyle === key ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
              .accessibilitySelected(this.headerStyle === key)
              .onClick((): void => { this.selectStyle(key); });
            }, (key: string): string => key);
          }.width('100%');
        }.width('100%').alignItems(HorizontalAlign.Start);
        SettingsFlatCard({
          title: $r('app.string.appearance_header_layout'),
          options: [
            getContext(this).resourceManager.getStringSync($r('app.string.appearance_layout_legacy')),
            getContext(this).resourceManager.getStringSync($r('app.string.appearance_layout_three_line'))
          ],
          selectedKey: this.headerLayout === 'three_line' ? 1 : 0,
          onSelect: (index: number): void => { this.selectLayout(index === 1 ? 'three_line' : 'legacy'); }
        });
        Column({ space: 12 }) {
          SettingToggleRow({
            label: $r('app.string.appearance_header_show_x'), checked: this.showX,
            showTopSeparator: false,
            onCheckedChange: (value: boolean): void => { this.toggleShowX(value); }
          });
          if (this.headerLayout === 'legacy') {
            SettingToggleRow({
              label: $r('app.string.appearance_header_hide_time'),
              subtitle: $r('app.string.appearance_header_hide_time_sub'), checked: this.hideTime,
              onCheckedChange: (value: boolean): void => { this.toggleHideTime(value); }
            });
          } else {
            Text($r('app.string.appearance_header_hanging', `${this.hangingUnits >= 0 ? '+' : ''}${this.hangingUnits.toFixed(1)}`))
              .fontSize(SettingsLayout.itemStyle.fontSize).fontColor(colors(this.isDark).onSurfaceVariant);
            Stack({ alignContent: Alignment.Start }) {
              Slider({ value: this.hangingUnits, min: -1, max: 1, step: 0.1 })
                .width('100%').height(40).selectedColor(colors(this.isDark).primary)
                .onChange((value: number, mode: SliderChangeMode): void => { this.onHangingChange(value, mode); });
              if (Math.abs(this.hangingUnits - this.hangingBaseline) > 0.05) {
                Row().width(2).height(16).backgroundColor(colors(this.isDark).primary)
                  .position({ x: 12 + Math.max(0, this.sliderWidth - 24) * (this.hangingBaseline + 1) / 2, y: 12 })
                  .hitTestBehavior(HitTestMode.None).accessibilityLevel('no');
              }
            }.width('100%').height(40)
            .onAreaChange((_oldArea: Area, newArea: Area): void => { this.sliderWidth = Number(newArea.width); });
          }
        }.width('100%').padding(16).borderRadius(16).backgroundColor(colors(this.isDark).surfaceContainer);
        if (this.headerLayout === 'legacy' && !this.hideTime) {
          SettingsFlatCard({
            title: $r('app.string.appearance_header_time_alignment'),
            options: [
              getContext(this).resourceManager.getStringSync($r('app.string.appearance_header_alignment_dash')),
              getContext(this).resourceManager.getStringSync($r('app.string.appearance_header_alignment_center'))
            ],
            selectedKey: this.timeAlignment === 'center' ? 1 : 0,
            onSelect: (index: number): void => { this.selectTimeAlignment(index === 1 ? 'center' : 'dash'); }
          });
        }
      }.width('100%').padding(16);
    }.width('100%').height('100%').scrollBar(BarState.Off)
    .onDidScroll((): void => { this.scrollY = this.scroller.currentOffset().yOffset; });
  }

}

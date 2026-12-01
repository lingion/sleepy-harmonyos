/**
 * WidgetSettingsPage — 小组件设置
 *
 * 分两块:
 *   A. 已放置的小组件实例管理(对齐 Android WidgetManagementScreen 的"列出已放置实例")
 *      鸿蒙端对应 API: @kit.FormKit 的 formProvider.getPublishedRunningFormInfos()
 *      → 列出 formId / formName / dimension, 逐个刷新;
 *      加卡片走系统桌面长按, 应用内没有"发布小组件"的 API
 *      (@ohos.app.form.formProvider 里只有 updateForm / setFormNextRefreshTime /
 *       getFormsInfo / openFormManager 等, 没有 publishForm / deleteForm),
 *      所以只提供"打开系统小组件管理"这一条真实入口。
 *   B. 小组件显示选项 — 提供"小组件显示别名"一项(对齐 Android
 *      WidgetEditAliasSection 的「课程名显示」节, 全局一档)。
 *
 * B 部分逐键核对结论(全树 grep + 渲染层调用点实查):
 *   KEY_WIDGET_USE_ALIAS (widget_use_alias) — 有渲染消费方 ✓
 *     → widgets/ScheduleWidget.ets 的 updateToday / updateWeekList / updateWeekGrid /
 *       updateTwoDay 把 AppPrefs.isWidgetUseAlias(context) 写进 FormBindingPayload.useAlias,
 *       widgets/WidgetCards.ets 四个卡片用 @LocalStorageProp('useAlias') 订阅,
 *       课程名走 displayNameOf(courseName, alias, useAlias) — 与 Android
 *       WidgetEditAliasSection / WeekGridWidgetProvider 的 readPref(AppPrefs.isWidgetUseAlias) 同义。
 *     → 放在本页而非独立小组件编辑页: 鸿蒙端没有"小组件编辑页"这个载体
 *       (Android 的 WidgetEditScreen 是 AppWidget 配置 Activity, 鸿蒙端由系统桌面接管),
 *       本页是小组件相关选项的唯一落点。
 *   KEY_WIDGET_COLORLESS (widget_colorless) — 有渲染消费方 ✓(2026-11-30 修正)
 *     → Android 的 widget/ 目录(WidgetBitmapRenderers:315,815,1318 /
 *       WeekGridWidgetProvider:237 / WeekGridWideRenderer:191)只读
 *       AppPrefs.isWidgetColorless, 一个字都不读 course_colorless。
 *     → 鸿蒙端原先取错键(ScheduleWidget.buildColorContext 读的是 course_colorless),
 *       导致本键在小组件侧完全空转; 已改为读 isWidgetColorlessWithoutContext()。
 *     → 本页的开关在 Android 里叫「小组件统一课程底色」, 副标题强调
 *       "仅将小组件课程底色统一为中性底色，不影响 App 内和自定义颜色课程"。
 *   KEY_WIDGET_SEPARATOR (widget_separator) — 有渲染消费方 ✓
 *     → widgets/ScheduleWidget.ets 的 updateWeekList 把 AppPrefs.isWidgetSeparator(context)
 *       写进 payload.showSeparator, widgets/WidgetCards.ets 的 WeekListWidgetCard
 *       按它决定课程之间是否画分隔线(对齐 Android WeekViewWidget 的分隔线开关)。
 *   KEY_VERT_PUNCT (vert_punct_replace) — 已生效 (2026-11-30 竖排绘制 + payload 接线)
 *     → Android 端该开关作用于小组件课名的竖排绘制(WeekGridWidgetProvider 的
 *       tokenizeName + VERT_FORM_MAP, 把（）《》换成竖排形态)。鸿蒙端由
 *       原生 Column + 逐字 Text + rotate 拼出竖排 (竖排代理已落地), 且
 *       ScheduleWidget payload 已写 vertPunct 键 (合并接线补齐), 卡片侧
 *       @LocalStorageProp('vertPunct') 订阅后开关即刻生效。
 *   KEY_WIDGET_SCROLL_ENABLED (widget_scroll_enabled) — 死键已起活 (2026-11-30 绑定移植)
 *     → Android 真源: widget/WidgetScrollStore.kt (per-widgetId, 鸿蒙无 per-instance
 *       载体, 全局一档)。读写归 widgets/WidgetBindingPrefs.ets (AppPrefs.ets 此前只有
 *       键常量没有访问器); ScheduleWidget.onUpdateForm 把它写进 payload.scrollEnabled。
 *     → 卡片侧 (widgets/WidgetCards.ets, 竖排代理) 待补一根线:
 *         @LocalStorageProp('scrollEnabled') scrollEnabled: number = 0;
 *       List 传 enabled: this.scrollEnabled === 1。补线之前本开关的真实变化在
 *       payload 里 (刷新后卡片收到的 FormBindingData 有 scrollEnabled 键), 拨了真的变。
 *   KEY_COMPACT_TODAY_FIRST (compact_window_today_first) — 紧凑窗口方向 (2026-11-30 新增)
 *     → Android 真源: widget/WidgetCompactWindowStore.kt (AppPrefs.kt:98 键名同名,
 *       默认 true = 今日居第一位)。鸿蒙端两日卡片固定两栏: true = 今天/明天,
 *       false = 昨天/今天, 由 ScheduleWidget.updateTwoDay 在 payload 侧重排窗口,
 *       卡片侧无需订阅 (渲染顺序即 payload.daysJson 顺序)。
 */
import { router, promptAction } from '@kit.ArkUI';
import { Want } from '@kit.AbilityKit';
import { formProvider, formInfo, formBindingData } from '@kit.FormKit';
import { AppPrefs } from '../utils/AppPrefs';
import {
  isWidgetScrollEnabled, setWidgetScrollEnabled,
  isCompactTodayFirst, setCompactTodayFirst, isWideGridLabelRight, setWideGridLabelRight
} from '../widgets/WidgetBindingPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { WidgetTableResolver } from '../widgets/WidgetTableResolver';
import { TimeTableEntity } from '../model/ScheduleData';

/** 已放置的小组件实例 */
class PlacedWidget {
  formId: string = '';
  formName: ResourceStr = '';
  dimension: string = '';

  constructor(formId: string = '', formName: ResourceStr = '', dimension: string = '') {
    this.formId = formId;
    this.formName = formName;
    this.dimension = dimension;
  }
}

@Entry
@Component
struct WidgetSettingsPage {
  @State placed: PlacedWidget[] = [];
  @State widgetListLoaded: boolean = false;
  /** 小组件显示别名 — 对齐 Android WidgetEditAliasSection 的全局一档开关 */
  @State widgetUseAlias: boolean = false;
  /** 小组件统一课程底色 — 对齐 Android WidgetSettingsScreen 的 settings_widget_colorless */
  @State widgetColorless: boolean = false;
  /** 周视图小组件分隔线 — 对齐 Android WidgetSettingsScreen 的 settings_widget_separator */
  @State widgetSeparator: boolean = false;
  /** 竖排标点优化 — 对齐 Android WidgetSettingsScreen 高级选项的 settings_widget_vert_punct_experimental */
  @State vertPunct: boolean = false;
  /** 强制滚动 (实验) — 对齐 Android WidgetEditScrollSection, 鸿蒙全局一档 (默认关 = FIXED) */
  @State scrollEnabled: boolean = false;
  /** 滚动开关 Toggle 重挂载计数 — 确认框取消时强制回弹视觉状态 */
  @State scrollToggleTick: number = 0;
  /** 紧凑窗口方向 — 对齐 Android WidgetEditCompactWindowSection, 默认 true = 今日居第一位 */
  @State compactTodayFirst: boolean = true;
  /** 宽档日期标签侧 — 对齐 Android WidgetEditWideGridSection 的全局一档 (横排脸日期列在左/右) */
  @State wideLabelRight: boolean = false;
  /** 小组件当前跟随的课表名 — Android WidgetEditScheduleSection 的鸿蒙全局一档只读版 */
  @State boundTableName: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.widgetUseAlias = AppPrefs.isWidgetUseAlias();
    this.widgetColorless = AppPrefs.isWidgetColorless();
    this.widgetSeparator = AppPrefs.isWidgetSeparator();
    this.vertPunct = AppPrefs.isVertPunctReplace();
    this.scrollEnabled = isWidgetScrollEnabled(getContext(this));
    this.compactTodayFirst = isCompactTodayFirst(getContext(this));
    this.wideLabelRight = isWideGridLabelRight(getContext(this));
    await this.loadBoundTable();
    await this.loadPlaced();
  }

  /** 读小组件实际跟随的课表 (全局一档: 与主界面"当前课表"同源) */
  private async loadBoundTable(): Promise<void> {
    try {
      const table: TimeTableEntity | null = await WidgetTableResolver.resolveCurrentTable();
      this.boundTableName = table ? table.name : '';
    } catch (e) {
      console.error('WidgetSettingsPage: loadBoundTable failed', e);
      this.boundTableName = '';
    }
  }

  /** 列出桌面上的小组件实例 */
  private async loadPlaced(): Promise<void> {
    this.widgetListLoaded = true;
    const out: PlacedWidget[] = [];
    try {
      const running: formInfo.RunningFormInfo[] = await formProvider.getPublishedRunningFormInfos();
      for (const r of running) {
        const dim: string = r.dimension === 2 ? '2×2' : (r.dimension === 4 ? '4×4' : `${r.dimension}×${r.dimension}`);
        out.push(new PlacedWidget(r.formId, this.displayNameOf(r.formName), dim));
      }
    } catch (e) {
      console.error('WidgetSettingsPage: getPublishedRunningFormInfos failed', e);
    }
    this.placed = out;
  }

  /** formName 是 form_config.json 里的注册名, 映射成显示名 (资源键) */
  private displayNameOf(formName: string): ResourceStr {
    if (formName === 'TodayWidgetCard') return $r('app.string.pg_form_today');
    if (formName === 'WeekGridWidgetCard') return $r('app.string.view_full');
    if (formName === 'TwoDayWidgetCard') return $r('app.string.pg_today_tomorrow');
    if (formName === 'WeekListWidgetCard') return $r('app.string.pg_week_list');
    return formName;
  }

  private refreshWidgets(): void {
    WidgetUpdater.refreshAll().then(() => {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.mine_refresh_widgets_done')) });
    }).catch((e: Error): void => {
      console.error('WidgetSettingsPage: refreshWidgets failed', e.message);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_widget_refresh_failed')) });
    });
  }

  private async refreshOne(formId: string): Promise<void> {
    try {
      await formProvider.updateForm(formId, formBindingData.createFormBindingData({}));
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_refreshed')) });
    } catch (e) {
      console.error('WidgetSettingsPage: refreshOne failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_refresh_failed')) });
    }
  }

  /**
   * 小组件显示别名 — 对齐 Android WidgetEditAliasSection 的 onUseAliasChange。
   * 全局一档(渲染器无 widgetId, 与 Android 同先例), 改完刷全部小组件。
   */
  private setWidgetUseAlias(value: boolean): void {
    this.widgetUseAlias = value;
    AppPrefs.setWidgetUseAlias(value);
    this.refreshWidgets();
  }

  /**
   * 小组件统一课程底色 — 对齐 Android WidgetSettingsScreen 的 settings_widget_colorless。
   * 只管小组件课程底色, 不影响 App 内课程胶囊(App 内那个是 course_colorless)。
   */
  private setWidgetColorless(value: boolean): void {
    this.widgetColorless = value;
    AppPrefs.setWidgetColorless(value);
    this.refreshWidgets();
  }

  /** 周视图小组件分隔线 — 对齐 Android WidgetSettingsScreen 的 settings_widget_separator */
  private setWidgetSeparator(value: boolean): void {
    this.widgetSeparator = value;
    AppPrefs.setWidgetSeparator(value);
    this.refreshWidgets();
  }

  /** 竖排标点优化 — 对齐 Android WidgetSettingsScreen 高级选项的 settings_widget_vert_punct_experimental */
  private setVertPunct(value: boolean): void {
    this.vertPunct = value;
    AppPrefs.setVertPunctReplace(value);
    this.refreshWidgets();
  }

  /**
   * 强制滚动 (实验) — 对齐 Android WidgetEditScrollSection 的交互契约:
   * 开启前弹确认框如实告知风险 (依赖系统小组件服务, 部分设备可能空白/卡顿),
   * 取消即回弹不写入; 关闭无需确认。鸿蒙全局一档, 写入后刷全部小组件。
   */
  private onScrollToggle(on: boolean): void {
    if (!on) {
      this.scrollEnabled = false;
      setWidgetScrollEnabled(getContext(this), false);
      this.refreshWidgets();
      return;
    }
    AlertDialog.show({
      title: getContext(this).resourceManager.getStringSync($r('app.string.pg_force_scroll_title')),
      message: getContext(this).resourceManager.getStringSync($r('app.string.pg_force_scroll_msg')),
      primaryButton: {
        value: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
        action: () => {
          // 不写入, 拨回原状 — bump tick 强制 Toggle 重挂载以回弹视觉状态
          this.scrollToggleTick++;
        }
      },
      secondaryButton: {
        value: getContext(this).resourceManager.getStringSync($r('app.string.pg_enable')),
        action: () => {
          this.scrollEnabled = true;
          setWidgetScrollEnabled(getContext(this), true);
          this.refreshWidgets();
        }
      }
    });
  }

  /**
   * 紧凑窗口方向 — 对齐 Android WidgetEditCompactWindowSection 的两档:
   * true = 今日居第一位 (今天/明天), false = 今日居第二位 (昨天/今天)。
   * ScheduleWidget.updateTwoDay 在 payload 侧重排窗口, 改完刷全部小组件。
   */
  private setCompactTodayFirst(value: boolean): void {
    this.compactTodayFirst = value;
    setCompactTodayFirst(getContext(this), value);
    this.refreshWidgets();
  }
  /** 宽档日期标签侧切换 — 写全局一档后立即刷新已放置宽卡 (updateForms)**/
  private setWideLabelRight(value: boolean): void {
    this.wideLabelRight = value;
    setWideGridLabelRight(getContext(this), value);
    this.refreshWideCards();
  }

  /** 已放置宽卡即时重推 — 对齐 Android 编辑页改标签侧后 RemoteViews 立刷 */
  private async refreshWideCards(): Promise<void> {
    try {
      const hosts: formInfo.RunningFormInfo[] = await formProvider.getPublishedRunningFormInfos();
      for (const host of hosts) {
        if (host.formName === 'WeekGridWideWidgetCard' || host.formName === 'WeekGridWideHWidgetCard') {
          await formProvider.updateForm(host.formId, formBindingData.createFormBindingData({}));
        }
      }
    } catch (e) {
      console.error('WidgetSettingsPage: refreshWideCards failed', e);
    }
  }

  /** 打开系统小组件管理页(鸿蒙端加卡片的唯一途径) */
  private openFormManager(): void {
    try {
      const want: Want = {
        bundleName: 'com.lingion.sleepy'
      };
      formProvider.openFormManager(want);
    } catch (e) {
      console.error('WidgetSettingsPage: openFormManager failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_widget_manage_unsupported')) });
    }
  }

  build() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.pg_widget_settings'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // ── 小组件画廊入口 (对齐 Android WidgetGalleryScreen 的应用内画廊) ──
          this.SectionHeader($r('app.string.pg_gallery_section'), $r('app.string.pg_gallery_section_sub'));

          Column() {
            Row() {
              Column() {
                Text($r('app.string.pg_view_variants')).fontSize(15).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.pg_variants_summary'))
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
              Image($r('sys.symbol.chevron_right'))
                .width(20).height(20)
                .fillColor(colors(this.isDark).onSurfaceVariant);
            }.width('100%').padding(12)
            .borderRadius(20)
            .backgroundColor(colors(this.isDark).surfaceContainer)
            .onClick(() => {
              router.pushUrl({ url: 'pages/WidgetGalleryPage' });
            });
          }.width('100%');

          this.SectionHeader($r('app.string.pg_placed_section'), $r('app.string.pg_placed_section_sub'));

          // ── 全局外观 (对齐 Android WidgetSettingsScreen 的 settings_widget_global_appearance) ──
          this.SectionHeader($r('app.string.pg_global_appearance'), $r('app.string.pg_applies_all'));

          Column() {
            this.ToggleRow($r('app.string.settings_widget_colorless'),
              $r('app.string.settings_widget_colorless_sub'),
              this.widgetColorless, (v: boolean) => {
                this.setWidgetColorless(v);
              });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.ToggleRow($r('app.string.settings_widget_separator'),
              $r('app.string.settings_widget_separator_sub'),
              this.widgetSeparator, (v: boolean) => {
                this.setWidgetSeparator(v);
              });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 显示选项 (对齐 Android WidgetEditAliasSection 的「课程名显示」节) ──
          this.SectionHeader($r('app.string.pg_display_options'), $r('app.string.pg_applies_all'));

          Column() {
            this.ToggleRow($r('app.string.pg_widget_alias'), $r('app.string.pg_alias_sub'), this.widgetUseAlias, (v: boolean) => {
              this.setWidgetUseAlias(v);
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 滚动方式 (对齐 Android WidgetEditScrollSection「滚动方式」节, 全局一档) ──
          this.SectionHeader($r('app.string.widget_edit_section_scroll'), $r('app.string.pg_applies_all'));

          Column() {
            Row() {
              Column() {
                Text($r('app.string.pg_force_scroll_title'))
                  .fontSize(15).fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.pg_force_scroll_desc'))
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
              Toggle({ type: ToggleType.Switch, isOn: this.scrollEnabled })
                .key(`scrollToggle-${this.scrollToggleTick}`)
                .onChange((on: boolean): void => { this.onScrollToggle(on); })
                .selectedColor(colors(this.isDark).primary);
            }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 紧凑窗口 (对齐 Android WidgetEditCompactWindowSection「三天窗口档位」节, 全局一档) ──
          this.SectionHeader($r('app.string.pg_compact_window'), $r('app.string.pg_compact_window_sub'));

          Column() {
            this.CompactOptionRow($r('app.string.pg_compact_today_first_hm'), true, this.compactTodayFirst, (): void => {
              this.setCompactTodayFirst(true);
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.CompactOptionRow($r('app.string.pg_compact_today_second_hm'), false, this.compactTodayFirst, (): void => {
              this.setCompactTodayFirst(false);
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 宽档日期标签侧 (对齐 Android WidgetEditWideGridSection; 鸿蒙全局一档, 横排脸生效) ──
          this.SectionHeader($r('app.string.pg_wide_label_section'), $r('app.string.pg_wide_label_section_sub'));

          Column() {
            this.WideLabelOptionRow($r('app.string.pg_wide_label_left'), false, this.wideLabelRight, (): void => {
              this.setWideLabelRight(false);
            });
            Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
            this.WideLabelOptionRow($r('app.string.pg_wide_label_right'), true, this.wideLabelRight, (): void => {
              this.setWideLabelRight(true);
            });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 课表绑定 (对齐 Android WidgetEditScheduleSection; 鸿蒙无 per-instance 载体, 全局跟随当前课表) ──
          this.SectionHeader($r('app.string.pg_table_bind_section'), $r('app.string.pg_table_bind_section_sub'));

          Column() {
            Row() {
              Column() {
                Text($r('app.string.pg_follow_current_table'))
                  .fontSize(15).fontColor(colors(this.isDark).onSurface);
                Text(this.boundTableName !== '' ? $r('app.string.pg_bound_table_fmt', this.boundTableName)
                  : $r('app.string.pg_no_bound_table'))
                  .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
            }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 高级选项 (对齐 Android WidgetSettingsScreen 的 settings_widget_advanced) ──
          this.SectionHeader($r('app.string.pg_advanced_section'));

          Column() {
            this.ToggleRow($r('app.string.pg_vert_punct'),
              $r('app.string.settings_vert_punct_sub'),
              this.vertPunct, (v: boolean) => {
                this.setVertPunct(v);
              });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Column() {
            if (this.placed.length === 0) {
              Text($r('app.string.pg_no_widgets_yet')).fontSize(13)
                .fontColor(colors(this.isDark).onSurfaceVariant);
            } else {
              ForEach(this.placed, (w: PlacedWidget) => {
                Row() {
                  Column() {
                    Text(w.formName).fontSize(15).fontColor(colors(this.isDark).onSurface);
                    Text(w.dimension).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                  Button($r('app.string.pg_refresh'))
                    .fontSize(13).fontColor(colors(this.isDark).onPrimary)
                    .backgroundColor(colors(this.isDark).primary)
                    .borderRadius(12)
                    .onClick(() => { this.refreshOne(w.formId); });
                }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 });
              }, (w: PlacedWidget) => w.formId);
            }

            Row({ space: 12 }) {
              Button($r('app.string.pg_refresh_all'))
                .fontSize(14).fontColor(colors(this.isDark).onPrimary)
                .backgroundColor(colors(this.isDark).primary)
                .borderRadius(14).layoutWeight(1)
                .onClick(() => { this.refreshWidgets(); });
              Button($r('app.string.pg_open_widget_manage'))
                .fontSize(14).fontColor(colors(this.isDark).onSecondaryContainer)
                .backgroundColor(colors(this.isDark).secondaryContainer)
                .borderRadius(14).layoutWeight(1)
                .onClick(() => { this.openFormManager(); });
            }.width('100%').margin({ top: 14 });
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          Text($r('app.string.pg_widget_note'))
            .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 4, top: 4 });
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder SectionHeader(title: ResourceStr, subtitle: ResourceStr = '') {
    Column() {
      Text(title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onBackground);
      if (typeof subtitle === 'string' && subtitle.length > 0) {
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }
    }.width('100%').padding({ top: 8, left: 4 }).alignItems(HorizontalAlign.Start);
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

  /**
   * 紧凑窗口档位行 — 对齐 Android WidgetEditCompactWindowSection.OptionRow 的
   * RadioButton 两档 (checked 属性查证: sdk .../ets/component/radio.d.ts, since 11)。
   * 同 group 的两个 Radio 由 ArkUI 自动互斥。
   */
  @Builder CompactOptionRow(label: Resource, value: boolean, current: boolean, onSelect: () => void) {
    Row() {
      Radio({ value: getContext(this).resourceManager.getStringSync(label), group: 'compactWindow' })
        .checked(value === current)
        .onChange((on: boolean): void => {
          if (on) { onSelect(); }
        })
      Text(label).fontSize(15).fontColor(colors(this.isDark).onSurface).margin({ left: 8 });
    }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
  }

  @Builder WideLabelOptionRow(label: Resource, value: boolean, current: boolean, onSelect: () => void) {
    Row() {
      Radio({ value: getContext(this).resourceManager.getStringSync(label), group: 'wideLabel' })
        .checked(value === current)
        .onChange((on: boolean): void => {
          if (on) { onSelect(); }
        })
      Text(label).fontSize(15).fontColor(colors(this.isDark).onSurface).margin({ left: 8 });
    }.width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
  }

}

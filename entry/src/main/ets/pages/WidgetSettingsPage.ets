import { router, promptAction } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, SleepySpacing, SleepyShapes, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { formInfo, formProvider } from '@kit.FormKit';
import { SettingsCard, SettingToggleRow } from '../components/SettingsCards';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import {
  SettingsGroupedList, SettingsLayout, SettingsListRow, SettingsSectionTitle
} from '../components/SettingsLayout';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { widgetVariantByKey } from '../widgets/WidgetVariants';

/**
 * 小组件设置 — 对齐 Android ui/screen/mine/WidgetSettingsScreen.kt (origin/main 7eacabfde)。
 * 顺序: 添加或管理入口 → 全局外观折叠卡(无色/分隔线) → 共享课表显示入口 → 高级选项(竖排标点) → 刷新按钮(仅有已放置实例)。
 */
@Entry
@Component
struct WidgetSettingsPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsFooter/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** Android LocalMaterialOptionRowInset 根默认 0.dp (SettingsLayout.kt:61) */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;
  @State appearanceExpanded: boolean = true;
  @State widgetColorless: boolean = false;
  @State widgetSeparator: boolean = false;
  @State vertPunct: boolean = false;
  @State placedCount: number = 0;
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.widgetColorless = AppPrefs.isWidgetColorless();
    this.widgetSeparator = AppPrefs.isWidgetSeparator();
    this.vertPunct = AppPrefs.isVertPunctReplace();
    await this.loadPlaced();
  }

  onPageShow(): void {
    this.loadPlaced();
  }

  private async loadPlaced(): Promise<void> {
    try {
      const runningRaw = await formProvider.getPublishedRunningFormInfos();
      const running: formInfo.RunningFormInfo[] = Array.isArray(runningRaw) ? runningRaw : [];
      this.placedCount = running.filter((form: formInfo.RunningFormInfo): boolean =>
        widgetVariantByKey(form.formName, '').key.length > 0).length;
    } catch (e) {
      console.error('WidgetSettingsPage: loadPlaced failed', e);
      this.placedCount = 0;
    }
  }

  private refreshWidgets(showFeedback: boolean = false): void {
    WidgetUpdater.refreshAll().then((): void => {
      if (showFeedback) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.mine_refresh_widgets_done')) });
      }
    }).catch((e: Error): void => {
      console.error('WidgetSettingsPage: refreshWidgets failed', e.message);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_widget_refresh_failed')) });
    });
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.mine_widget'),
        onBack: (): void => { router.back(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.Body(); }
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  Body() {
    Scroll(this.scroller) {
      Column({ space: SleepySpacing.sm + SleepySpacing.xs }) {
        SettingsGroupedList() {
          SettingsListRow({
            title: $r('app.string.widget_manage_entry'),
            hasOnClick: true,
            onActivated: (): void => { router.pushUrl({ url: 'pages/WidgetManagementPage' }); },
            showTopSeparator: false,
            showDisclosure: 1
          });
        }

        SettingsCard({
          title: $r('app.string.settings_widget_global_appearance'),
          expanded: this.appearanceExpanded,
          onToggle: (): void => { this.appearanceExpanded = !this.appearanceExpanded; },
          content: (): void => { this.AppearanceCardContent(); }
        });

        SettingsGroupedList() {
          SettingsListRow({
            title: $r('app.string.settings_widget_shared_display'),
            subtitle: $r('app.string.settings_widget_shared_display_sub'),
            hasOnClick: true,
            onActivated: (): void => { router.pushUrl({ url: 'pages/ScheduleDisplayPage' }); },
            showTopSeparator: false,
            showDisclosure: 1
          });
        }

        Column() {
          SettingsSectionTitle({ title: $r('app.string.settings_widget_advanced') });
          SettingsGroupedList() {
            SettingToggleRow({
              rowInset: SettingsLayout.cardInset,
              label: $r('app.string.settings_widget_vert_punct_experimental'),
              subtitle: $r('app.string.settings_vert_punct_sub'),
              checked: this.vertPunct,
              showTopSeparator: false,
              onCheckedChange: (value: boolean): void => {
                this.vertPunct = value;
                AppPrefs.setVertPunctReplace(value);
                this.refreshWidgets();
              }
            });
          }
        }
        .width('100%')
        .margin({ top: SleepySpacing.xs });

        if (this.placedCount > 0) {
          Row({ space: SleepySpacing.xs }) {
            Image($r('app.media.ic_refresh'))
              .width(24).height(24)
              .fillColor(colors(this.isDark).onSecondaryContainer);
            Text($r('app.string.mine_refresh_widgets'))
              .fontSize(14).lineHeight(20).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSecondaryContainer);
          }
          .width('100%')
          .height(40)
          .justifyContent(FlexAlign.Center)
          .borderRadius(SleepyShapes.large)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .onClick((): void => { this.refreshWidgets(true); });
        }
      }
      .width('100%')
      .padding({
        left: SettingsLayout.pageInset,
        right: SettingsLayout.pageInset,
        top: SettingsLayout.pageInset,
        bottom: SleepySpacing.lg
      });
    }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .onDidScroll((): void => {
      this.scrollY = this.scroller.currentOffset().yOffset;
    });
  }

  @Builder
  AppearanceCardContent() {
    SettingToggleRow({
      label: $r('app.string.settings_widget_colorless'),
      subtitle: $r('app.string.settings_widget_colorless_sub'),
      checked: this.widgetColorless,
      showTopSeparator: this.dockTheme === DOCK_THEME_LIQUID_GLASS,
      onCheckedChange: (value: boolean): void => {
        this.widgetColorless = value;
        AppPrefs.setWidgetColorless(value);
        this.refreshWidgets();
      }
    });
    SettingToggleRow({
      label: $r('app.string.settings_widget_separator'),
      subtitle: $r('app.string.settings_widget_separator_sub'),
      checked: this.widgetSeparator,
      onCheckedChange: (value: boolean): void => {
        this.widgetSeparator = value;
        AppPrefs.setWidgetSeparator(value);
        this.refreshWidgets();
      }
    });
  }
}

import { router } from '@kit.ArkUI';
import { formInfo, formProvider } from '@kit.FormKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { SettingsGroupedList, SettingsLayout, SettingsListRow } from '../components/SettingsLayout';
import {
  WidgetVariant, widgetVariantByKey
} from '../widgets/WidgetVariants';
import { WidgetTableResolver } from '../widgets/WidgetTableResolver';

class PlacedWidgetItem {
  formId: string;
  formName: string;
  dimension: string;
  variantLabel: string;
  tableName: string;

  constructor(formId: string, formName: string, dimension: string, tableName: string, variantLabel: string) {
    this.formId = formId;
    this.formName = formName;
    this.dimension = dimension;
    this.tableName = tableName;
    this.variantLabel = variantLabel;
  }
}

class WidgetEditRouteParams {
  formId: string = '';
  formName: string = '';
}

function dimensionKey(info: formInfo.RunningFormInfo): string {
  const dimension: string = String(info.dimension || '');
  if (dimension === '2') return '22';
  if (dimension === '3') return '42';
  return '44';
}

// 与 Android WidgetVariantInfo.ALL_WIDGET_VARIANTS 注册顺序一致
const VARIANT_FORM_ORDER: string[] = [
  'WeekGridWidgetCard', 'WeekGridSmallWidgetCard', 'WeekGridWideWidgetCard', 'WeekGridWideHWidgetCard',
  'TodayWidgetCard', 'TodaySmallWidgetCard', 'WeekListWidgetCard', 'WeekListSmallWidgetCard',
  'WeekViewWidgetCard', 'WeekViewSmallWidgetCard', 'TwoDayWidgetCard', 'TwoDaySmallWidgetCard',
  'TodayWideWidgetCard', 'TwoDayWideWidgetCard', 'WeekListWideWidgetCard'
];

function formOrderRank(formName: string): number {
  const index: number = VARIANT_FORM_ORDER.indexOf(formName);
  return index < 0 ? VARIANT_FORM_ORDER.length : index;
}

function widgetVariantLabelKey(variant: WidgetVariant): string {
  return variant.labelKey;
}

@Entry
@Component
struct WidgetManagementPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  @State private items: PlacedWidgetItem[] = [];
  @State private scrollY: number = 0;
  private scroller: Scroller = new Scroller();
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    await this.loadPlacedForms();
  }

  onPageShow(): void {
    this.loadPlacedForms();
  }

  private async loadPlacedForms(): Promise<void> {
    try {
      const runningRaw = await formProvider.getPublishedRunningFormInfos();
      const running: formInfo.RunningFormInfo[] = Array.isArray(runningRaw) ? runningRaw : [];
      const rows: PlacedWidgetItem[] = [];
      for (const form of running) {
        const variant = widgetVariantByKey(form.formName, dimensionKey(form));
        const variantLabel = getContext(this).resourceManager.getStringByNameSync(widgetVariantLabelKey(variant));
        if (variant.key.length === 0) continue;
        const boundTable = await WidgetTableResolver.resolveBoundTable(getContext(this), form.formId);
        const tableName = boundTable ? boundTable.name : '';
        rows.push(new PlacedWidgetItem(
          form.formId,
          form.formName,
          dimensionKey(form),
          tableName,
          variantLabel
        ));
      }
      rows.sort((first: PlacedWidgetItem, second: PlacedWidgetItem): number =>
        formOrderRank(first.formName) - formOrderRank(second.formName) ||
        first.formId.length - second.formId.length || first.formId.localeCompare(second.formId));
      this.items = rows;
    } catch (e) {
      console.error('WidgetManagementPage: loadPlacedForms failed', e);
      this.items = [];
    }
  }

  private openEdit(item: PlacedWidgetItem): void {
    const params = new WidgetEditRouteParams();
    params.formId = item.formId;
    params.formName = item.formName;
    router.pushUrl({ url: 'pages/WidgetEditPage', params: params });
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.widget_manage_title'),
        onBack: (): void => { router.back(); },
        contentOffsetY: this.scrollY,
        actions: (): void => { this.TopBarActions(); },
        content: (): void => { this.Body(); }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background)
  }

  @Builder
  TopBarActions() {
    Column() {
      Image($r('app.media.ic_add'))
        .width(24)
        .height(24)
        .fillColor(colors(this.isDark).onBackground)
    }
    .width(48)
    .height(48)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .accessibilityText($r('app.string.widget_gallery_title'))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onClick((): void => { router.pushUrl({ url: 'pages/WidgetGalleryPage' }); });
  }

  @Builder
  Body() {
    if (this.items.length === 0) {
      Column({ space: 16 }) {
        Text($r('app.string.widget_manage_empty_v2'))
          .fontSize(16)
          .lineHeight(22)
          .fontColor(colors(this.isDark).onSurfaceVariant);
        Text($r('app.string.widget_gallery_title'))
          .fontSize(14)
          .lineHeight(20)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .height(40)
          .padding({ left: 24, right: 24 })
          .borderRadius(20)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick((): void => { router.pushUrl({ url: 'pages/WidgetGalleryPage' }); });
      }
      .width('100%')
      .height('100%')
      .padding(24)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      Scroll(this.scroller) {
        Column({ space: SettingsLayout.cardGap }) {
          SettingsGroupedList() {
            ForEach(this.items, (item: PlacedWidgetItem, index: number) => {
              SettingsListRow({
                title: item.variantLabel,
                subtitle: item.tableName.length > 0 ? item.tableName : $r('app.string.widget_edit_default_label'),
                hasOnClick: true,
                onActivated: (): void => { this.openEdit(item); },
                showTopSeparator: index > 0,
                showDisclosure: 1
              });
            }, (item: PlacedWidgetItem, index: number): string =>
            // 改绑课表后返回, 副标题随课表名变化; 首行没有分隔线, 顺序也要计入
            `${index}_${item.formId}_${item.formName}_${item.tableName}`)
          }
        }
        .width('100%')
        .padding(SettingsLayout.pageInset)
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .onDidScroll((): void => { this.scrollY = this.scroller.currentOffset().yOffset; });
    }
  }
}

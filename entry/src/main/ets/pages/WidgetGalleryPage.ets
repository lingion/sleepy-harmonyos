import { router, promptAction } from '@kit.ArkUI';
import { formProvider } from '@kit.FormKit';
import { AppPrefs } from '../utils/AppPrefs';
import { buildFormManagerWant } from '../utils/WidgetGalleryForms';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { SettingsLayout } from '../components/SettingsLayout';
import { SLEEPY_PRESS_SCALE, sleepyThumbSpring } from '../components/SleepyMotion';

const GALLERY_COLUMNS: number = 2;

class GalleryVariant {
  key: string;
  title: Resource;
  preview: Resource;
  widthDp: number;
  heightDp: number;

  constructor(key: string, title: Resource, preview: Resource, widthDp: number, heightDp: number) {
    this.key = key;
    this.title = title;
    this.preview = preview;
    this.widthDp = widthDp;
    this.heightDp = heightDp;
  }
}

class GalleryGroup {
  key: string;
  title: Resource;
  variants: GalleryVariant[];
  isMultiSize: boolean;

  constructor(key: string, title: Resource, variants: GalleryVariant[]) {
    this.key = key;
    this.title = title;
    this.variants = variants;
    this.isMultiSize = variants.length > 1;
  }
}

class GalleryPair {
  first: GalleryVariant;
  second: GalleryVariant | null;
  firstRatio: number;
  secondRatio: number;

  constructor(first: GalleryVariant, second: GalleryVariant | null, firstRatio: number, secondRatio: number) {
    this.first = first;
    this.second = second;
    this.firstRatio = firstRatio;
    this.secondRatio = secondRatio;
  }
}

function dominantRatio(variants: GalleryVariant[]): number {
  let leader: GalleryVariant = variants[0];
  for (const variant of variants) {
    if (variant.widthDp * variant.heightDp > leader.widthDp * leader.heightDp) {
      leader = variant;
    }
  }
  return leader.widthDp / leader.heightDp;
}

function elementRatios(variants: GalleryVariant[]): number[] {
  const ratios: number[] = [];
  for (let index = 0; index < variants.length; index++) {
    const rowStart: number = Math.floor(index / GALLERY_COLUMNS) * GALLERY_COLUMNS;
    ratios.push(dominantRatio(variants.slice(rowStart, rowStart + GALLERY_COLUMNS)));
  }
  return ratios;
}

function pairVariants(variants: GalleryVariant[]): GalleryPair[] {
  const pairs: GalleryPair[] = [];
  const ratios: number[] = elementRatios(variants);
  for (let index = 0; index < variants.length; index += GALLERY_COLUMNS) {
    const row: GalleryVariant[] = variants.slice(index, index + GALLERY_COLUMNS);
    const secondRatio: number = row.length > 1 ? ratios[index + 1] : ratios[index];
    pairs.push(new GalleryPair(row[0], row.length > 1 ? row[1] : null, ratios[index], secondRatio));
  }
  return pairs;
}

@Entry
@Component
struct WidgetGalleryPage {
  @State scrollY: number = 0;
  private scroller: Scroller = new Scroller();
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @State expandedGroupKey: string = '';
  /** 全局互斥按压态 — Android WidgetGalleryScreen.activePressedCardKey: 同一时刻只允许一张卡按压 */
  @State pressedCardKey: string = '';
  /** 变体卡 pin 后 2s 冷却 (Android cooling: receiverClass 名 → 冷却中, 防连点) */
  @State coolingKeys: string[] = [];
  private sawPageHidden: boolean = false;

  private readonly groups: GalleryGroup[] = [
    new GalleryGroup('weekgrid', $r('app.string.widget_week_grid_label'), [
      new GalleryVariant('weekgrid44', $r('app.string.widget_week_grid_label'), $r('app.media.widget_preview_weekgrid'), 300, 250),
      new GalleryVariant('weekgrid42v', $r('app.string.widget_week_grid_vertical_label'), $r('app.media.widget_preview_weekgrid_vertical'), 300, 160),
      new GalleryVariant('weekgrid42h', $r('app.string.widget_week_grid_horizontal_label'), $r('app.media.widget_preview_weekgrid_horizontal'), 300, 160),
      new GalleryVariant('weekgrid22', $r('app.string.widget_week_grid_small_label'), $r('app.media.widget_preview_weekgrid_small'), 110, 110)
    ]),
    new GalleryGroup('today', $r('app.string.widget_today_label'), [
      new GalleryVariant('today44', $r('app.string.widget_today_label'), $r('app.media.widget_preview_today'), 300, 250),
      new GalleryVariant('today42', $r('app.string.widget_today_wide_label'), $r('app.media.widget_preview_today_wide'), 300, 160),
      new GalleryVariant('today22', $r('app.string.widget_today_small_label'), $r('app.media.widget_preview_today_small'), 110, 110)
    ]),
    new GalleryGroup('weeklist', $r('app.string.widget_week_list_label'), [
      new GalleryVariant('weeklist44', $r('app.string.widget_week_list_label'), $r('app.media.widget_preview_weeklist'), 300, 250),
      new GalleryVariant('weeklist42', $r('app.string.widget_week_list_wide_label'), $r('app.media.widget_preview_weeklist_wide'), 300, 160),
      new GalleryVariant('weeklist22', $r('app.string.widget_week_list_small_label'), $r('app.media.widget_preview_weeklist_small'), 110, 110)
    ]),
    new GalleryGroup('weekview', $r('app.string.widget_week_view_label'), [
      new GalleryVariant('weekview44', $r('app.string.widget_week_view_label'), $r('app.media.widget_preview_weekview'), 300, 250),
      new GalleryVariant('weekview22', $r('app.string.widget_week_view_small_label'), $r('app.media.widget_preview_weekview_small'), 110, 110)
    ]),
    new GalleryGroup('twoday', $r('app.string.widget_twoday_label'), [
      new GalleryVariant('twoday44', $r('app.string.widget_twoday_label'), $r('app.media.widget_preview_twoday'), 300, 250),
      new GalleryVariant('twoday42', $r('app.string.widget_twoday_wide_label'), $r('app.media.widget_preview_twoday_wide'), 300, 160),
      new GalleryVariant('twoday22', $r('app.string.widget_twoday_small_label'), $r('app.media.widget_preview_twoday_small'), 110, 110)
    ])
  ];

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(AppPrefs.isDarkMode(), AppPrefs.getThemeKey());
  }

  onPageHide(): void {
    // Android ON_PAUSE/ON_STOP: 释放按压态并记账 (冷却保留到回页)
    this.sawPageHidden = true;
    this.pressedCardKey = '';
  }

  onPageShow(): void {
    // Android ON_RESUME: 经历过离页 → 清冷却
    this.pressedCardKey = '';
    if (this.sawPageHidden) {
      this.sawPageHidden = false;
      this.coolingKeys = [];
    }
  }

  aboutToDisappear(): void {
    for (const timer of this.coolingTimers) { clearTimeout(timer); }
    this.coolingTimers = [];
  }

  private coolingTimers: number[] = [];

  private beginCardPress(cardKey: string): void {
    if (this.pressedCardKey !== '' && this.pressedCardKey !== cardKey) { return; }
    this.pressedCardKey = cardKey;
  }

  private endCardPress(cardKey: string): void {
    if (this.pressedCardKey === cardKey) { this.pressedCardKey = ''; }
  }

  private isCooling(key: string): boolean {
    return this.coolingKeys.indexOf(key) >= 0;
  }

  private pinVariant(variant: GalleryVariant): void {
    if (this.isCooling(variant.key)) { return; }
    this.pressedCardKey = '';
    this.coolingKeys = this.coolingKeys.concat([variant.key]);
    this.openFormManager(variant.key);
    const timer: number = setTimeout((): void => {
      this.coolingKeys = this.coolingKeys.filter((key: string): boolean => key !== variant.key);
      this.coolingTimers = this.coolingTimers.filter((tid: number): boolean => tid !== timer);
    }, 2000);
    this.coolingTimers.push(timer);
  }

  private goBack(): void {
    router.back();
  }

  private baseName(group: GalleryGroup): string {
    return getContext(this).resourceManager.getStringSync(group.title).split(' · ')[0];
  }

  private openFormManager(key: string): void {
    try {
      formProvider.openFormManager(buildFormManagerWant(key));
    } catch (e) {
      promptAction.showToast({
        message: getContext(this).resourceManager.getStringSync($r('app.string.widget_add_unsupported_hint'))
      });
    }
  }

  private displayName(group: GalleryGroup): string {
    const base: string = this.baseName(group);
    return group.isMultiSize
      ? getContext(this).resourceManager.getStringSync($r('app.string.widget_multi_size_suffix')).replace('%1$s', base)
      : base;
  }

  private primaryPairs(): GalleryPair[] {
    return pairVariants(this.groups.map((group: GalleryGroup): GalleryVariant => group.variants[0]));
  }

  private expandedGroups(): GalleryGroup[] {
    const expanded: GalleryGroup[] = this.groups.filter((group: GalleryGroup): boolean => group.key === this.expandedGroupKey);
    return expanded.length > 0 ? [expanded[0]] : [];
  }

  private collapsedBefore(): GalleryGroup[] {
    const before: GalleryGroup[] = [];
    for (const group of this.groups) {
      if (group.key === this.expandedGroupKey) break;
      before.push(group);
    }
    return before;
  }

  private collapsedAfter(): GalleryGroup[] {
    const after: GalleryGroup[] = [];
    let found: boolean = false;
    for (const group of this.groups) {
      if (found) after.push(group);
      if (group.key === this.expandedGroupKey) found = true;
    }
    return after;
  }

  private groupPairs(groups: GalleryGroup[]): GalleryPair[] {
    const ratios: number[] = elementRatios(this.groups.map((group: GalleryGroup): GalleryVariant => group.variants[0]));
    const pairs: GalleryPair[] = [];
    for (let index = 0; index < groups.length; index += GALLERY_COLUMNS) {
      const row: GalleryGroup[] = groups.slice(index, index + GALLERY_COLUMNS);
      const firstRatio: number = ratios[this.groups.indexOf(row[0])];
      const secondRatio: number = row.length > 1 ? ratios[this.groups.indexOf(row[1])] : firstRatio;
      pairs.push(new GalleryPair(row[0].variants[0], row.length > 1 ? row[1].variants[0] : null, firstRatio, secondRatio));
    }
    return pairs;
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.widget_gallery_title'),
        onBack: (): void => { this.goBack(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.PageBody(); }
      })
    }
    .width('100%').height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  @Builder
  PageBody() {
    Column() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          ForEach(this.groupPairs(this.collapsedBefore()), (pair: GalleryPair) => {
            this.CollapsedRow(pair);
          }, (pair: GalleryPair) => `before_${pair.first.key}_${this.expandedGroupKey}`)

          // 用组名作键: 从一组直接点到另一组时整块重建, 标题与内容才会换
          ForEach(this.expandedGroups(), (group: GalleryGroup) => {
            this.ExpandedGroup(group);
          }, (group: GalleryGroup) => `expanded_group_${group.key}`)

          ForEach(this.groupPairs(this.collapsedAfter()), (pair: GalleryPair) => {
            this.CollapsedRow(pair);
          }, (pair: GalleryPair) => `after_${pair.first.key}_${this.expandedGroupKey}`)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 16 })
        .alignItems(HorizontalAlign.Center);
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
    }
    .width('100%').height('100%');
  }

  @Builder
  CollapsedRow(pair: GalleryPair) {
    Row({ space: 12 }) {
      this.CollapsedGroupCard(pair.first, pair.firstRatio);
      if (pair.second !== null && pair.second !== undefined) {
        this.CollapsedGroupCard(pair.second, pair.secondRatio);
      } else {
        Column().layoutWeight(1);
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  CollapsedGroupCard(variant: GalleryVariant, ratio: number) {
    Column({ space: 8 }) {
      Image(variant.preview)
        .width('100%')
        .aspectRatio(ratio)
        .objectFit(ImageFit.Contain)
        .accessibilityText(this.displayName(this.groups.find((group: GalleryGroup): boolean => group.variants[0].key === variant.key) as GalleryGroup));
      Row({ space: 8 }) {
        Text(this.displayName(this.groups.find((group: GalleryGroup): boolean => group.variants[0].key === variant.key) as GalleryGroup))
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(2)
          .textAlign(TextAlign.Center)
          .flexShrink(1);
        if ((this.groups.find((group: GalleryGroup): boolean => group.variants[0].key === variant.key) as GalleryGroup).isMultiSize) {
          Image($r('app.media.ic_expand_more'))
            .width(24).height(24)
            .fillColor(colors(this.isDark).onSurfaceVariant);
        }
      }.width('100%').justifyContent(FlexAlign.Center)
    }
    .layoutWeight(1)
    .scale({
      x: this.pressedCardKey === `collapsed_${variant.key}` && !this.isCooling(variant.key) ? SLEEPY_PRESS_SCALE : 1,
      y: this.pressedCardKey === `collapsed_${variant.key}` && !this.isCooling(variant.key) ? SLEEPY_PRESS_SCALE : 1
    })
    .animation({ curve: sleepyThumbSpring() })
    .enabled(!this.isCooling(variant.key))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityDescription($r('app.string.accordion_collapsed'))
    .onTouch((e: TouchEvent): void => {
      if (this.isCooling(variant.key)) { return; }
      if (e.type === TouchType.Down) {
        this.beginCardPress(`collapsed_${variant.key}`);
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        this.endCardPress(`collapsed_${variant.key}`);
      }
    })
    .onClick((): void => {
      this.pressedCardKey = '';
      const group: GalleryGroup | undefined = this.groups.find((candidate: GalleryGroup): boolean => candidate.variants[0].key === variant.key);
      if (group && group.isMultiSize) {
        this.expandedGroupKey = group.key;
      } else {
        this.pinVariant(variant);
      }
    });
  }

  @Builder
  ExpandedGroup(group: GalleryGroup) {
    Column() {
      Row({ space: 8 }) {
        Text(this.baseName(group))
          .fontSize(SettingsLayout.cardTitleStyle.fontSize)
          .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
          .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);
        Image($r('app.media.ic_expand_more'))
          .width(24).height(24)
          .rotate({ angle: 180 })
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .margin({ bottom: 10 })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityDescription($r('app.string.accordion_expanded'))
      .onClick((): void => { this.expandedGroupKey = ''; });

      Column({ space: 12 }) {
        ForEach(pairVariants(group.variants), (pair: GalleryPair) => {
          Row({ space: 12 }) {
            this.VariantCard(pair.first, pair.firstRatio);
            if (pair.second !== null && pair.second !== undefined) {
              this.VariantCard(pair.second, pair.secondRatio);
            } else {
              Column().layoutWeight(1);
            }
          }
          .width('100%')
        }, (pair: GalleryPair) => `expanded_${pair.first.key}`)
      }
      .width('100%');
    }
    .width('100%')
    .padding(SettingsLayout.cardInset)
    .borderRadius(SettingsLayout.groupShapeRadius())
    .backgroundColor(SettingsLayout.groupColor(this.isDark))
  }

  @Builder
  VariantCard(variant: GalleryVariant, ratio: number) {
    Column({ space: 8 }) {
      Image(variant.preview)
        .width('100%')
        .aspectRatio(ratio)
        .objectFit(ImageFit.Contain)
        .accessibilityText(variant.title);
      Text(getContext(this).resourceManager.getStringSync(variant.title))
        .fontSize(SettingsLayout.itemStyle.fontSize)
        .lineHeight(SettingsLayout.itemStyle.lineHeight)
        .fontWeight(SettingsLayout.itemStyle.fontWeight)
        .fontColor(colors(this.isDark).onSurface)
        .maxLines(2)
        .textAlign(TextAlign.Center);
    }
    .layoutWeight(1)
    .scale({
      x: this.pressedCardKey === `variant_${variant.key}` && !this.isCooling(variant.key) ? SLEEPY_PRESS_SCALE : 1,
      y: this.pressedCardKey === `variant_${variant.key}` && !this.isCooling(variant.key) ? SLEEPY_PRESS_SCALE : 1
    })
    .animation({ curve: sleepyThumbSpring() })
    .enabled(!this.isCooling(variant.key))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onTouch((e: TouchEvent): void => {
      if (this.isCooling(variant.key)) { return; }
      if (e.type === TouchType.Down) {
        this.beginCardPress(`variant_${variant.key}`);
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        this.endCardPress(`variant_${variant.key}`);
      }
    })
    .onClick((): void => {
      this.pinVariant(variant);
    });
  }
}

/**
 * 学校选择页 — 教务直连第一步 — 重写自 SchoolSelectScreen.kt (522L)
 *
 * 数据来自 rawfile/schools.json（与 Android 目录完全一致：4140 条）
 * 右侧字母索引栏可点击/滑动跳转到对应分组
 *
 * 所有函数完整保留：
 *   - looksLikeUrl / normalizeUrl
 *   - schoolSortKey / groupByLetter
 *   - SchoolSelectScreen (struct, 用作子组件)
 *   - SectionHeader / AlphabetIndexBar / SchoolRow / UrlDirectRow / EmptyState
 */

import { JwSchoolInfo, createJwSchoolInfo, JwSchoolInfoConstants, isSchoolSupported, isSchoolUnverified, isSchoolPending, isSchoolGrad, schoolStableKey, schoolCanImport } from '../../jw/JwSchoolInfo';
import { JwParserRegistry } from '../../jw/JwParserRegistry';
import { JwProtocol } from '../../jw/JwProtocol';
import { JwImportViewModel } from '../../jw/JwImportViewModel';
import { SchoolDomainMatch } from '../../jw/SchoolDomainMatch';
import { SchoolCityIndex } from '../../jw/SchoolCityIndex';
import { SchoolLocationState, LOC_STATE_IDLE, LOC_STATE_LOCATING, LOC_STATE_READY,
  LOC_STATE_PERMISSION_DENIED, LOC_STATE_ACCURACY_INSUFFICIENT, LOC_STATE_LOCATION_DISABLED,
  LOC_STATE_POSITION_UNAVAILABLE, LOC_STATE_UNAVAILABLE } from '../../jw/SchoolLocationLookup';
import { recentJwSchoolKeys, resolveRecentJwSchools } from '../../jw/RecentJwSchoolsPrefs';
import { SchoolSearchIndex } from '../../jw/SchoolSearchIndex';
import { common, Want, abilityAccessCtrl, bundleManager, PermissionRequestResult, Permissions } from '@kit.AbilityKit';
import { LightScheme, DarkScheme, WakeUpColorScheme, SleepyTypography, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes } from '../../theme/Theme';
import { resolveThemeScheme } from '../../theme/ThemeResolver';
import { SettingsLayout } from '../../components/SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../../components/DockThemeSelector';

// ─── URL 检测工具函数（完整保留 Kotlin looksLikeUrl / normalizeUrl）─────

function looksLikeUrl(s: string): boolean {
  const t = s.trim();
  if (t.startsWith("http://") || t.startsWith("https://")) return true;
  if (/^[a-zA-Z0-9][-a-zA-Z0-9]{0,62}\.[a-zA-Z]{2,}([/:].*)?$/.test(t)) return true;
  if (/^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}(:\d+)?(\/.*)?$/.test(t)) return true;
  return false;
}

function normalizeUrl(s: string): string {
  const t = s.trim();
  return (t.startsWith("http://") || t.startsWith("https://")) ? t : `https://${t}`;
}

// ─── 学校首字母分组数据结构（完整保留 Kotlin SchoolSection data class）───

class SchoolSection {
  letter: string;
  schools: JwSchoolInfo[];

  constructor(letter: string, schools: JwSchoolInfo[]) {
    this.letter = letter;
    this.schools = schools;
  }
}

/**
 * 生成学校的完整拼音排序键。
 * 使用 schools.json 中的 sortKeyFull 字段（完整拼音，如 "haerbingongchengdaxue"），
 * 保证同首字母内严格按拼音字典序排列（ha < hai < hang < he ... < hua < huanan）。
 * 完整保留 Kotlin schoolSortKey()
 */
function schoolSortKey(s: JwSchoolInfo): string {
  const firstLetter = (s.sortKey.length > 0 && /[a-zA-Z]/.test(s.sortKey[0]))
    ? s.sortKey[0].toUpperCase()
    : "★";
  // sortKeyFull 由 pypinyin 预生成，如 "haerbingongchengdaxue"
  // 缺失时 fallback 到 name（自定义 URL 场景）
  return `${firstLetter}|${s.sortKeyFull || s.name}`;
}

/** 把扁平学校列表按完整拼音排序后，按首字母分组 — 完整保留 Kotlin groupByLetter() */
function groupByLetter(schools: JwSchoolInfo[]): SchoolSection[] {
  if (schools.length === 0) return [];
  // 1. 按完整拼音排序
  const sorted = [...schools].sort((a, b) => {
    const ka = schoolSortKey(a);
    const kb = schoolSortKey(b);
    return ka.localeCompare(kb, 'zh');
  });
  // 2. 按首字母分组
  const groups = new Map<string, JwSchoolInfo[]>();
  for (const s of sorted) {
    const letter = (s.sortKey.length > 0 && /[a-zA-Z]/.test(s.sortKey[0]))
      ? s.sortKey[0].toUpperCase()
      : "★";
    if (!groups.has(letter)) {
      groups.set(letter, []);
    }
    groups.get(letter)!.push(s);
  }
  const result: SchoolSection[] = [];
  groups.forEach((schoolsInGroup, letter) => {
    result.push(new SchoolSection(letter, schoolsInGroup));
  });
  return result;
}

// ─── 主组件（子组件，被 JwImportPage 使用）─────────────────────────────

@Component
export struct SchoolSelectScreen {
  @Prop viewModel: JwImportViewModel = new JwImportViewModel();
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) themeKey: string = 'default';
  /** 底栏主题 — 对齐 Android SettingsLayout.isGlasmioSettings 的双分支开关口径 */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  onSchoolSelected: (school: JwSchoolInfo) => void = () => {};
  onBack: () => void = () => {};
  @State query: string = "";
  @State schools: JwSchoolInfo[] = [];
  @State private activeLetter: string = "";
  private scroller: Scroller = new Scroller();
  // AlphabetIndexBar 触摸坐标映射用
  @State private barHeight: number = 0;
  // ── 定位/最近学校状态(Android SchoolSelectScreen.kt:156-159/230-237 映射)──
  @State private locationState: SchoolLocationState = { state: LOC_STATE_IDLE, city: '' };
  @State private recentSchools: JwSchoolInfo[] = [];
  @State private recommendedExpanded: boolean = false;
  private locationListenerRegistered: boolean = false;
  private resumeLocationAfterSettings: boolean = false;
  private searchIndex: SchoolSearchIndex | null = null;
  private searchIndexSource: JwSchoolInfo[] | null = null;

  aboutToAppear(): void {
    try {
      this.viewModel.onSchoolsChanged(() => {
        this.schools = [...this.viewModel.schools];
        this.refreshRecentSchools();
      });
      // 触发初始加载
      if (this.viewModel.schools.length > 0) {
        this.schools = [...this.viewModel.schools];
      }
      // Android SchoolSelectScreen.kt:230-236 — 最近导入学校卡数据。
      this.refreshRecentSchools();
      // Android SchoolSelectScreen.kt:156 — schoolLocation StateFlow 订阅。
      if (!this.locationListenerRegistered) {
        this.locationListenerRegistered = true;
        this.viewModel.onSchoolLocationChanged((state: SchoolLocationState): void => {
          this.locationState = state;
          if (state.state !== LOC_STATE_READY) {
            this.recommendedExpanded = false;
          }
        });
      }
    } catch (e) {
      console.error(`[SchoolSelectScreen] aboutToAppear failed: ${e}`);
    }
  }

  onPageShow(): void {
    if (this.resumeLocationAfterSettings) {
      this.resumeLocationAfterSettings = false;
      this.viewModel.locateSchoolCity();
    }
  }

  aboutToDisappear(): void {
    // Android DisposableEffect cancels an in-flight lookup when this stage leaves.
    this.viewModel.cancelSchoolLocation();
  }

  /** Android RecentJwSchools.resolve(recentKeys, schools) — 显示层实时回目录解析。 */
  private refreshRecentSchools(): void {
    const keys: string[] = recentJwSchoolKeys(getContext(this) as common.Context);
    this.recentSchools = resolveRecentJwSchools(keys, this.schools);
  }

  // ── 定位动作(Android SchoolSelectScreen.kt:164-203 映射)──────────
  private hasLocationPermission(): boolean {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId: number = bundleInfo.appInfo.accessTokenId;
      const atManager = abilityAccessCtrl.createAtManager();
      return atManager.verifyAccessTokenSync(tokenId, 'ohos.permission.APPROXIMATELY_LOCATION')
        === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (e) {
      return false;
    }
  }

  /** 粗定位权限已有 → 直接定位; 否则先请求(以实际授权结果定精度模式)。 */
  private requestLocation(): void {
    if (this.hasLocationPermission()) {
      this.viewModel.locateSchoolCity();
      return;
    }
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const uiContext: common.Context = getContext(this);
      atManager.requestPermissionsFromUser(uiContext as common.UIAbilityContext,
        ['ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION'] as Permissions[])
        .then((result: PermissionRequestResult): void => {
          // 定位器按真实授权自判精度模式(Android launcher 回调同语义)。
          this.viewModel.locateSchoolCity();
        })
        .catch((e: Error): void => {
          this.viewModel.locateSchoolCity();
        });
    } catch (e) {
      this.viewModel.locateSchoolCity();
    }
  }

  /** Android retryLocation: 定位总开关被关 → 打开系统定位设置页, 返回本页自动重试。 */
  private retryLocation(): void {
    if (this.locationState.state === LOC_STATE_LOCATION_DISABLED) {
      try {
        const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
        const want: Want = {
          action: 'ohos.want.action.locationSetting',
          entities: ['entity.system.home'],
        };
        this.resumeLocationAfterSettings = true;
        context.startAbility(want).catch((e: Error): void => {
          // 无该设置页的 ROM: 保持手动选校可用。
          this.resumeLocationAfterSettings = false;
        });
        return;
      } catch (e) {
        // Keep manual lookup available.
        this.resumeLocationAfterSettings = false;
        return;
      }
    }
    this.requestLocation();
  }

  /** Android openPermissionSettings: 应用详情页(授权开关所在)。 */
  private openPermissionSettings(): void {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.appdetails',
        entities: ['entity.system.home'],
      };
      context.startAbility(want).catch((e: Error): void => {
      });
    } catch (e) {
    }
  }

  // ─── 计算属性 ──────────────────────────────────────────────────────
  // 注意：ArkTS 编译器会剥离 @Component struct 上的 get 访问器（编译产物中
  // 定义消失，调用点残留 → undefined 崩溃）。因此全部用普通方法替代。
  private safeColors(): WakeUpColorScheme {
    try {
      const candidate: WakeUpColorScheme = resolveThemeScheme(this.themeKey, this.isDark, null);
      if (candidate && typeof candidate.background === 'string' && typeof candidate.onSurface === 'string') {
        return candidate;
      }
    } catch (e) {
      console.warn(`[SchoolSelect] theme lookup failed: ${e}`);
    }
    return this.isDark ? DarkScheme : LightScheme;
  }

  // 完整保留 Kotlin filtered (remember(schools, query))
  private getFiltered(): JwSchoolInfo[] {
    if (!this.query.trim()) return this.schools;
    return this.getSearchIndex().search(this.query);
  }

  // 对齐 Android SchoolSearchIndex: 名称/完整拼音/拼音首字母/别名子串命中, 别名精确命中排前
  private getSearchIndex(): SchoolSearchIndex {
    if (this.searchIndex === null || this.searchIndexSource !== this.schools) {
      this.searchIndex = new SchoolSearchIndex(this.schools);
      this.searchIndexSource = this.schools;
    }
    return this.searchIndex;
  }

  private filtered(): JwSchoolInfo[] { return this.getFiltered(); }
  private isUrl(): boolean { return looksLikeUrl(this.query); }

  // 完整保留 Kotlin urlProtocol (detectProtocolFromUrl)
  private urlProtocol(): string | null {
    if (this.isUrl()) return this.viewModel.detectProtocolFromUrl(this.query);
    return null;
  }

  // 按字母分组（仅无搜索时显示分组+索引栏）— 完整保留 Kotlin sections
  private sections(): SchoolSection[] {
    return groupByLetter(this.filtered());
  }

  private showIndexBar(): boolean {
    return !this.query.trim() && this.sections().length > 1;
  }

  // ── 推荐/最近/域名匹配(Android SchoolSelectScreen.kt:216-259 映射)──
  private showRecommendations(): boolean {
    return this.query.trim().length === 0;
  }

  private showRecentSchools(): boolean {
    return this.query.trim().length === 0 && this.recentSchools.length > 0;
  }

  private currentCity(): string {
    return this.locationState.state === LOC_STATE_READY ? this.locationState.city : '';
  }

  private recommendedSchools(): JwSchoolInfo[] {
    const city: string = this.currentCity();
    if (city.length === 0) {
      return [];
    }
    return SchoolCityIndex.schoolsInCity(this.schools, city);
  }

  /** Android urlSelections — SchoolDomainMatch.selectionsForUrl 决定 URL 行形态。 */
  private urlSelections(): JwSchoolInfo[] {
    if (!this.isUrl()) {
      return [];
    }
    return SchoolDomainMatch.selectionsForUrl(
      normalizeUrl(this.query.trim()), this.schools, this.urlProtocol(), getContext(this).resourceManager.getStringSync($r('app.string.pg_custom_jw')));
  }

  /** 单条 URL 行时命中的目录学校(无命中 = 自定义条目, 显示协议而非校名)。 */
  private urlMatchedSchool(): JwSchoolInfo | null {
    const selections: JwSchoolInfo[] = this.urlSelections();
    if (selections.length !== 1) {
      return null;
    }
    const candidate: JwSchoolInfo = selections[0];
    const targetKey: string = schoolStableKey(candidate);
    for (const school of this.schools) {
      if (schoolStableKey(school) === targetKey) {
        return school;
      }
    }
    return null;
  }

  /** URL 单条命中时的统一点击入口。 */
  private onUrlRowClick(): void {
    const selections: JwSchoolInfo[] = this.urlSelections();
    if (selections.length === 1) {
      this.onSchoolSelected(selections[0]);
    }
  }

  /** URL 多候选列表的点击入口。 */
  private onUrlCandidateClick(school: JwSchoolInfo): void {
    this.onSchoolSelected(school);
  }

  // custom_url_entry 恒占一项; possible_schools 与 recent_schools 各在可见时占一项。
  // 字母索引的偏移必须跟着这三张卡一起变, 否则点击字母会跳错分组(Android SchoolSelectScreen.kt:244)。
  private sectionStartIndex(): number {
    return 1 + (this.showRecommendations() ? 1 : 0) + (this.showRecentSchools() ? 1 : 0);
  }

   // section letter → list index 映射 — 完整保留 Kotlin letterToIndex
  // (LazyColumn item index: section header 占 1 位, schools 紧跟其后)
  private getLetterToIndex(): Map<string, number> {
    const map = new Map<string, number>();
    let idx = this.sectionStartIndex();
    for (const sec of this.sections()) {
      map.set(sec.letter, idx);
      idx++; // header
      idx += sec.schools.length; // schools
    }
    return map;
  }

  // 滚动到指定字母分组 — 完整保留 Kotlin animateScrollToItem
  private scrollToLetter(letter: string): void {
    const letterToIndex = this.getLetterToIndex();
    const targetIdx = letterToIndex.get(letter);
    if (targetIdx !== undefined) {
      this.scroller.scrollToIndex(targetIdx);
    }
  }

  // 通过触摸 Y 坐标映射到字母 — 完整保留 Kotlin AlphabetIndexBar pointerInput 逻辑
  private mapTouchYToLetter(touchY: number, letters: string[]): void {
    if (this.barHeight <= 0 || letters.length === 0) return;
    const ratio = Math.max(0, Math.min(0.999, touchY / this.barHeight));
    const idx = Math.floor(ratio * letters.length);
    if (idx >= 0 && idx < letters.length) {
      this.activeLetter = letters[idx];
      this.scrollToLetter(letters[idx]);
    }
  }

  build() {
    Column() {
      // ── Top Bar（完整保留 Kotlin TopAppBar）───────────────────────
      Row() {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_arrow_back')).width(24).height(24).fillColor(this.safeColors().onBackground)
        }
        .width(48).height(48)
        .backgroundColor(Color.Transparent)
        .onClick(() => this.onBack())

        Text($r('app.string.select_school'))
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.safeColors().onBackground)
          .layoutWeight(1)
          .textAlign(TextAlign.Start)
          .margin({ left: 8 })
      }
      .width('100%')
      .height(64)
      .padding({ left: 4, right: 4 })
      .alignItems(VerticalAlign.Center)

      // ── Search Input（完整保留 Kotlin OutlinedTextField）──────────
      Column() {
        TextInput({ placeholder: $r('app.string.search_school_url'), text: this.query })
          .id('school_search')
          .width('100%')
          .height(56)
          .fontSize(16)
          .backgroundColor(this.safeColors().surfaceContainerHighest)
          .borderRadius(SleepyShapes.medium)
          .padding({ left: 12, right: 12 })
          .fontColor(this.safeColors().onSurface)
          .placeholderColor(this.safeColors().onSurfaceVariant)
          .onChange((value: string) => {
            this.query = value;
          })

        Text($r('app.string.school_pinyin_hint'))
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .padding({ left: 4, top: 4 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      // ── 计数行（完整保留 Kotlin Row with school count）───────────
      Row() {
        Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_catalog_counts').id, this.schools.length,
          this.schools.filter((s: JwSchoolInfo) => isSchoolSupported(s) && schoolCanImport(s, JwParserRegistry.supports(s.type))).length,
          this.schools.filter((s: JwSchoolInfo) => isSchoolUnverified(s)).length))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)

        if (this.query.trim()) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.school_match_count').id, this.filtered().length))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().primary)
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .padding({ left: 20, right: 20, top: 4, bottom: 4 })

      // ── URL 直接登录行(对齐 Android SchoolDomainMatch.selectionsForUrl 分支,
      // Kotlin SchoolSelectScreen.kt:343-365)──────────────────────────
      if (this.isUrl()) {
        if (this.urlSelections().length === 1) {
          this.UrlDirectRowBuilder(this.query.trim(), this.urlProtocol(),
            this.urlMatchedSchool(), () => {
              this.onUrlRowClick();
            })
        } else {
          // 共享 URL 返回全部候选, 用户自选; 绝不静默选中其一。
          List() {
            ForEach(this.urlSelections(), (school: JwSchoolInfo) => {
              ListItem() {
                Column() {
                  this.SchoolRowBuilder(school, () => {
                    this.onUrlCandidateClick(school);
                  })
                  Divider()
                    .strokeWidth(0.5)
                    .color(this.safeColors().outlineVariant)
                }
              }
            }, (school: JwSchoolInfo) => schoolStableKey(school))
          }
          .width('100%')
          .constraintSize({ maxHeight: 240 })
          .scrollBar(BarState.Off)
        }
      }

      // ── 空状态 / 列表（完整保留 Kotlin EmptyState / LazyColumn）───
      if (this.filtered().length === 0 && !this.isUrl()) {
        this.EmptyStateBuilder(this.schools.length === 0)
      } else if (!this.isUrl() || this.filtered().length > 0) {
        // ── 学校列表 + 字母索引栏 ──────────────────────────────────
        Row() {
          // 学校列表（完整保留 Kotlin LazyColumn with sections + items）
          List({ space: 2, scroller: this.scroller }) {
            // 最近导入学校卡(Android Kotlin:383-390 recent_schools item)— 空态不插项。
            if (this.showRecentSchools()) {
              ListItem() {
                this.RecentSchoolsCardBuilder()
              }
            }
            // 同城推荐卡(Android Kotlin:391-402 possible_schools item)。
            if (this.showRecommendations()) {
              ListItem() {
                this.PossibleSchoolsCardBuilder()
              }
            }
            // 自定义教务链接入口(Android Kotlin:405-413 custom_url_entry item)。
            ListItem() {
              Column() {
                this.CustomUrlEntryBuilder()
                Divider()
                  .strokeWidth(0.5)
                  .color(this.safeColors().outlineVariant)
              }
            }
            ForEach(this.sections(), (section: SchoolSection) => {
              // Section header
              ListItem() {
                this.SectionHeaderBuilder(section.letter)
              }

              // Schools
              ForEach(section.schools, (school: JwSchoolInfo) => {
                ListItem() {
                  Column() {
                    this.SchoolRowBuilder(school, () => {
                      this.onSchoolSelected(school);
                    })
                    Divider()
                      .strokeWidth(0.5)
                      .color(this.safeColors().outlineVariant)
                  }
                }
              }, (school: JwSchoolInfo) => schoolStableKey(school))
            }, (section: SchoolSection) => `header_${section.letter}`)
          }
          .layoutWeight(1)
          .height('100%')
          .divider({ strokeWidth: 0 })
          .padding({ left: 16, right: 16, top: 4, bottom: 4 })
          .scrollBar(BarState.Off)

          // 字母索引栏（完整保留 Kotlin AlphabetIndexBar + 触摸滑动）
          if (this.showIndexBar()) {
            this.AlphabetIndexBarBuilder(
              this.sections().map(s => s.letter)
            )
          }
        }
        .layoutWeight(1)
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.safeColors().background)
  }

  // ── SectionHeader Builder（完整保留 Kotlin SectionHeader）────────
  @Builder
  SectionHeaderBuilder(letter: string) {
    Row() {
      Text(letter)
        .fontSize(SleepyTypography.titleSmall.fontSize)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.safeColors().primary)
        .backgroundColor(this.safeColors().primaryContainer)
        .borderRadius(6)
        .padding({ left: 10, right: 10, top: 2, bottom: 2 })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 8, bottom: 8 })
  }

  // ── AlphabetIndexBar Builder（完整保留 Kotlin 原版触摸+滑动跳转逻辑）─
  // 使用 onTouch (TouchEvent) 获取绝对 Y 坐标映射到字母，
  // 完全复制 Kotlin awaitPointerEventScope(Press/Move) 的行为。
  @Builder
  AlphabetIndexBarBuilder(letters: string[]) {
    Column() {
      ForEach(letters, (letter: string) => {
        Text(letter)
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .fontColor(this.activeLetter === letter ? this.safeColors().primary : this.safeColors().onSurfaceVariant)
          .fontWeight(this.activeLetter === letter ? FontWeight.Bold : FontWeight.Normal)
          .backgroundColor(this.activeLetter === letter ? this.safeColors().primaryContainer : Color.Transparent)
          .borderRadius(4)
          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
          .width('100%')
          .textAlign(TextAlign.Center)
      }, (letter: string) => letter)
    }
    .width(32)
    .height('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
    .alignItems(HorizontalAlign.Center)
    .padding({ right: 4 })
    .onAreaChange((oldArea: Area, newArea: Area) => {
      // 记录 bar 高度和全局 Y 起始位置，用于 onTouch 坐标映射
      this.barHeight = newArea.height as number;
    })
    .hitTestBehavior(HitTestMode.Default)
    .onTouch((event: TouchEvent) => {
      if (this.barHeight <= 0 || letters.length === 0) return;
      // 完整保留 Kotlin 逻辑：Press 或 Move 时，获取绝对 Y → 计算比例 → 映射字母
      // 注意：event.touches 给出的是相对于被触摸组件的坐标（含父组件变换）
      // 但我们用的是 Column 的局部坐标，SpaceEvenly 分布下直接用触摸 Y/barHeight
      if (event.type === TouchType.Down || event.type === TouchType.Move) {
        const touch = event.touches[0];
        // change.touches[0].y 是相对当前组件的 y 坐标
        if (touch) {
          // 触摸点在 Column 内部的局部 Y 坐标
          const localY = touch.y;
          this.mapTouchYToLetter(localY, letters);
        }
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.activeLetter = "";
      }
      // 不消费事件，让点击也能生效
    })
  }

  // ── SchoolRow Builder（完整保留 Kotlin SchoolRow）────────────────
  @Builder
  SchoolRowBuilder(school: JwSchoolInfo, onClick: () => void) {
    Row() {
      // Icon box（完整保留 Kotlin Icons.Outlined.School）
      Row() {
        Image($r('app.media.ic_school'))
          .width(20)
          .height(20)
          .fillColor(this.safeColors().onPrimaryContainer)
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor(this.safeColors().primaryContainer)
      .justifyContent(FlexAlign.Center)

      // School info（完整保留 Kotlin column with name + url subtitle）
      Column() {
        Row() {
          if (school.status !== JwSchoolInfoConstants.STATUS_SUPPORTED && !isSchoolUnverified(school)) {
            Text(school.status === JwSchoolInfoConstants.STATUS_GRAD_PENDING
              ? `${getContext(this).resourceManager.getStringSync($r('app.string.jw_pending_pending'))} · ${getContext(this).resourceManager.getStringSync($r('app.string.jw_pending_grad'))}`
              : isSchoolPending(school) ? $r('app.string.jw_pending_pending') : isSchoolGrad(school) ? $r('app.string.jw_pending_grad') : $r('app.string.jw_pending_legacy'))
              .fontSize(SleepyTypography.labelSmall.fontSize)
              .fontColor(isSchoolPending(school) ? this.safeColors().onTertiaryContainer
                : isSchoolGrad(school) ? this.safeColors().onSecondaryContainer : this.safeColors().onSurfaceVariant)
              .backgroundColor(isSchoolPending(school) ? this.safeColors().tertiaryContainer
                : isSchoolGrad(school) ? this.safeColors().secondaryContainer : this.safeColors().surfaceVariant)
              .borderRadius(4)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .margin({ right: 6 })
          }
          Text(school.name)
            .fontSize(SleepyTypography.bodyLarge.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(schoolCanImport(school, JwParserRegistry.supports(school.type)) ? this.safeColors().onSurface : this.safeColors().onSurfaceVariant)
        }

        if (school.url) {
          Text(`${JwProtocol.displayName(school.type)} · ${school.url.replace('https://', '').replace('http://', '').replace(/\/$/, '')}`)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 14, bottom: 14 })
    .onClick(() => onClick())
  }

  // ── UrlDirectRow Builder（完整保留 Kotlin UrlDirectRow, 增 matchedSchool 参数:
  // Android Kotlin:863-880 — issue #25 域名命中显示校名, 比协议名更可确认）──
  @Builder
  UrlDirectRowBuilder(url: string, protocolType: string | null,
    matchedSchool: JwSchoolInfo | null, onClick: () => void) {
    Row() {
      // Icon box（完整保留 Kotlin Icons.Outlined.Link）
      Row() {
        Image($r('app.media.ic_link'))
          .width(20)
          .height(20)
          .fillColor(this.safeColors().onPrimary)
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor(this.safeColors().primary)
      .justifyContent(FlexAlign.Center)

      // Info（完整保留 Kotlin column with url + protocol detection）
      Column() {
        Text($r('app.string.url_direct_login'))
          .fontSize(SleepyTypography.bodyLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.safeColors().primary)

        Text(url)
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        // 完整保留 Kotlin protocolType 显示逻辑 + issue #25 域名命中分支
        if (matchedSchool !== null) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.url_match_school').id, matchedSchool.name))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().primary)
        } else if (protocolType) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.url_detected').id, JwProtocol.displayName(protocolType || "")))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().primary)
        } else {
          Text($r('app.string.url_auto_detect'))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
        }
      }
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 14, bottom: 14 })
    .onClick(() => onClick())
  }

  // ── EmptyState Builder（完整保留 Kotlin EmptyState）──────────────
  @Builder
  EmptyStateBuilder(isLoading: boolean) {
    Column() {
      Text(isLoading ? $r('app.string.loading') : $r('app.string.no_school_found'))
        .fontSize(SleepyTypography.bodyLarge.fontSize)
        .fontColor(this.safeColors().onSurfaceVariant)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  // ── 最近导入学校卡(Android SchoolSelectScreen.kt:461-491 RecentSchoolsCard)──
  @Builder
  RecentSchoolsCardBuilder() {
    Column() {
      Text($r('app.string.recent_import_schools'))
        .fontSize(SleepyTypography.titleMedium.fontSize)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.safeColors().primary)
      Text($r('app.string.recent_import_schools_hint'))
        .fontSize(SleepyTypography.bodySmall.fontSize)
        .fontColor(this.safeColors().onSurfaceVariant)
        .margin({ bottom: 4 })
      ForEach(this.recentSchools, (school: JwSchoolInfo) => {
        Column() {
          this.SchoolRowBuilder(school, () => {
            this.onSchoolSelected(school);
          })
          Divider()
            .strokeWidth(0.5)
            .color(this.safeColors().outlineVariant)
        }
      }, (school: JwSchoolInfo) => `recent_${schoolStableKey(school)}`)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(12)
    .borderRadius(SettingsLayout.groupShapeRadius())
    .backgroundColor(this.safeColors().surfaceContainer)
    .margin({ top: 8, bottom: 8 })
  }

  /**
   * 复数文案取值 — 对齐 Android pluralStringResource(R.plurals.X, count, varargs)。
   * 走 SDK 的 getIntPluralStringByNameSync (API 18+, 本工程 API 21), 按当前语言 CLDR
   * 规则选 one/other 形态; 任何异常回落 full 文案的普通字符串键, 保证不空。
   */
  private pluralText(key: string, count: number, city: string, countArg: number): ResourceStr {
    try {
      return getContext(this).resourceManager.getIntPluralStringByNameSync(key, count, city, countArg);
    } catch (e) {
      console.warn(`[SchoolSelect] plural ${key} unavailable: ${(e as Error).message}`);
      return getContext(this).resourceManager.getStringSync($r('app.string.school_location_city').id, city, countArg);
    }
  }

  /**
   * 定位卡状态文案 — 对齐 Android SchoolSelectScreen.kt:701-710 非 Glasmio 分支。
   * READY 态在 Android 是 R.plurals.school_location_city + pluralStringResource(count)，
   * 英语/西语有 one/other 两条形态; 鸿蒙侧用 getIntPluralStringByNameSync (API 18+) 取同一条
   * CLDR 复数形态, 参数顺序与 Android 一致 (city, count)。取不到时回落普通字符串键。
   */
  private locationStatusText(): ResourceStr {
    const state: string = this.locationState.state;
    if (state === LOC_STATE_READY) {
      const count: number = this.recommendedSchools().length;
      const key: string = this.dockTheme === DOCK_THEME_LIQUID_GLASS ?
        'school_location_city_compact' : 'school_location_city';
      return this.pluralText(key, count, this.locationState.city, count);
    }
    if (state === LOC_STATE_LOCATING) {
      return $r('app.string.school_location_loading');
    }
    if (state === LOC_STATE_PERMISSION_DENIED) {
      return this.dockTheme === DOCK_THEME_LIQUID_GLASS ?
        $r('app.string.school_location_denied_compact') : $r('app.string.school_location_denied');
    }
    if (state === LOC_STATE_ACCURACY_INSUFFICIENT) {
      return this.dockTheme === DOCK_THEME_LIQUID_GLASS ?
        $r('app.string.school_location_accuracy_compact') :
        $r('app.string.school_location_accuracy_insufficient');
    }
    if (state === LOC_STATE_LOCATION_DISABLED) {
      return this.dockTheme === DOCK_THEME_LIQUID_GLASS ?
        $r('app.string.school_location_disabled_compact') : $r('app.string.school_location_disabled');
    }
    if (state === LOC_STATE_POSITION_UNAVAILABLE) {
      return this.dockTheme === DOCK_THEME_LIQUID_GLASS ?
        $r('app.string.school_location_no_fix_compact') : $r('app.string.school_location_no_fix');
    }
    if (state === LOC_STATE_UNAVAILABLE) {
      return this.dockTheme === DOCK_THEME_LIQUID_GLASS ?
        $r('app.string.school_location_unavailable_compact') : $r('app.string.school_location_unavailable');
    }
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS ?
      $r('app.string.school_location_hint_compact') : $r('app.string.school_location_hint');
  }

  /** 定位按钮文案(Android Kotlin:537-542 同构)。 */
  private locateButtonLabel(): ResourceStr {
    const state: string = this.locationState.state;
    if (state === LOC_STATE_IDLE) {
      return $r('app.string.school_location_locate');
    }
    if (state === LOC_STATE_PERMISSION_DENIED) {
      return $r('app.string.school_location_enable');
    }
    if (state === LOC_STATE_LOCATION_DISABLED) {
      return $r('app.string.school_location_settings');
    }
    return $r('app.string.school_location_retry');
  }

  // ── 同城推荐卡(Android SchoolSelectScreen.kt:493-584 PossibleSchoolsCard)──
  @Builder
  PossibleSchoolsCardBuilder() {
    Column() {
      Row() {
        Column() {
          Text($r('app.string.possible_schools'))
            .fontSize(SleepyTypography.titleMedium.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.safeColors().primary)
          Text(this.locationStatusText())
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.locationState.state === LOC_STATE_LOCATING) {
          LoadingProgress()
            .width(20)
            .height(20)
            .margin({ right: 8 })
        } else {
          Text(this.locateButtonLabel())
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(this.safeColors().primary)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onClick(() => {
              this.retryLocation();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.locationState.state === LOC_STATE_READY) {
        if (this.recommendedSchools().length === 0) {
          Text(this.schools.length === 0 ? $r('app.string.loading') : $r('app.string.school_location_no_matches'))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .margin({ top: 8 })
        } else {
          Text($r('app.string.school_location_city_hint'))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
            .margin({ top: 8 })
          List() {
            ForEach(this.recommendedExpanded ? this.recommendedSchools()
              : this.recommendedSchools().slice(0, 5), (school: JwSchoolInfo) => {
              ListItem() {
                Column() {
                  this.SchoolRowBuilder(school, () => { this.onSchoolSelected(school); })
                  Divider().strokeWidth(0.5).color(this.safeColors().outlineVariant)
                }
              }
            }, (school: JwSchoolInfo) => `rec_${schoolStableKey(school)}`)
          }.width('100%').constraintSize({ maxHeight: 360 }).scrollBar(BarState.Off)
          if (this.recommendedSchools().length > 5) {
            Text(this.recommendedExpanded ? $r('app.string.school_location_collapse') : $r('app.string.school_location_show_all'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(this.safeColors().primary)
              .margin({ top: 4 })
              .onClick(() => {
                this.recommendedExpanded = !this.recommendedExpanded;
              })
          }
        }
      }
      if (this.locationState.state === LOC_STATE_PERMISSION_DENIED
        || this.locationState.state === LOC_STATE_ACCURACY_INSUFFICIENT
        || this.locationState.state === LOC_STATE_READY) {
        Text($r('app.string.school_location_permission_settings'))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().primary)
          .margin({ top: 8 })
          .onClick(() => {
            this.openPermissionSettings();
          })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(12)
    .borderRadius(SettingsLayout.groupShapeRadius())
    .backgroundColor(this.safeColors().surfaceContainer)
    .margin({ top: 8, bottom: 8 })
  }

  // ── 自定义教务链接入口(Android SchoolSelectScreen.kt:592-632 CustomUrlEntryRow)──
  @Builder
  CustomUrlEntryBuilder() {
    Row() {
      Row() {
        Image($r('app.media.ic_link'))
          .width(20)
          .height(20)
          .fillColor(this.safeColors().onPrimary)
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor(this.safeColors().primary)
      .justifyContent(FlexAlign.Center)

      Column() {
        Text($r('app.string.custom_url_entry'))
          .fontSize(SleepyTypography.bodyLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.safeColors().primary)
        Text($r('app.string.custom_url_entry_hint'))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .maxLines(1)
      }
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 14, bottom: 14 })
    .onClick(() => {
      // Android: searchFocusRequester.requestFocus() + keyboard.show()。
      try {
        focusControl.requestFocus('school_search');
      } catch (e) {
        console.error('[SchoolSelectScreen] focus search failed: ' + e);
      }
    })
  }
}

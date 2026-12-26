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
import { BusinessError } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';
import { common, abilityAccessCtrl, bundleManager, PermissionRequestResult, Permissions } from '@kit.AbilityKit';
import { openAppDetails } from '../../utils/AppDetailsSettings';
import { LightScheme, DarkScheme, WakeUpColorScheme, SleepyTypography, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes } from '../../theme/Theme';
import { resolveThemeScheme } from '../../theme/ThemeResolver';
import { SettingsLayout, SettingsSectionTitle } from '../../components/SettingsLayout';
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
    // 与安卓 compareBy(String) 一致按码位比较; 键是拼音, 不需要按区域规则排序
    return ka < kb ? -1 : (ka > kb ? 1 : 0);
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

// ─── 列表数据源: 分组标题与学校各占一行, 供 LazyForEach 按需创建 ─────────────

class SchoolListRow {
  key: string;
  letter: string;
  /** 空值表示这一行是分组标题 */
  school: JwSchoolInfo | null;

  constructor(key: string, letter: string, school: JwSchoolInfo | null) {
    this.key = key;
    this.letter = letter;
    this.school = school;
  }
}

/** 把分组摊平成行, 行号与列表项序号一一对应, 字母跳转直接用行号 */
function flattenSections(sections: SchoolSection[]): SchoolListRow[] {
  const rows: SchoolListRow[] = [];
  for (const section of sections) {
    rows.push(new SchoolListRow(`header_${section.letter}`, section.letter, null));
    for (const school of section.schools) {
      rows.push(new SchoolListRow(schoolStableKey(school), section.letter, school));
    }
  }
  return rows;
}

/** 目录有近三千所学校, 一次性建完全部列表项会让页面打开和每次输入都明显卡住 */
class SchoolRowsDataSource implements IDataSource {
  private rows: SchoolListRow[] = [];
  private listeners: DataChangeListener[] = [];

  setRows(rows: SchoolListRow[]): void {
    this.rows = rows;
    for (const listener of this.listeners) {
      listener.onDataReloaded();
    }
  }

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): SchoolListRow {
    return this.rows[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index: number = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }
}

// ─── 主组件（子组件，被 JwImportPage 使用）─────────────────────────────

@Component
export struct SchoolSelectScreen {
  /** 必须是普通引用: @Prop 会深拷贝出另一个实例, 目录与定位结果的通知就到不了这里 */
  viewModel: JwImportViewModel = new JwImportViewModel();
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) themeKey: string = 'default';
  /** 底栏主题 — 对齐 Android SettingsLayout.isGlasmioSettings 的双分支开关口径 */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  onSchoolSelected: (school: JwSchoolInfo) => void = () => {};
  onBack: () => void = () => {};
  /** 只抓取并展示结果、不保存课表的排错入口。 */
  onDiagnoseSchool: (school: JwSchoolInfo) => void = () => {};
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
  private readonly rowsSource: SchoolRowsDataSource = new SchoolRowsDataSource();
  private searchIndex: SchoolSearchIndex | null = null;
  private searchIndexSource: JwSchoolInfo[] | null = null;
  // 过滤、分组、网址匹配都要扫全目录, 同一次输入只算一遍
  private cacheQuery: string | null = null;
  private cacheSource: JwSchoolInfo[] | null = null;
  private cachedFiltered: JwSchoolInfo[] = [];
  private cachedSections: SchoolSection[] = [];
  private cachedUrlSelections: JwSchoolInfo[] = [];

  private readonly schoolsListener = (schools: JwSchoolInfo[]): void => {
    this.schools = [...schools];
    this.syncRows();
    this.refreshRecentSchools();
  };

  private readonly locationListener = (state: SchoolLocationState): void => {
    this.locationState = state;
    if (state.state !== LOC_STATE_READY) {
      this.recommendedExpanded = false;
    }
  };

  aboutToAppear(): void {
    // 从登录页返回时恢复上次的搜索词(Android rememberSaveable 同语义)
    this.query = this.viewModel.schoolQuery;
    // 两个订阅都会立即回调一次当前快照
    this.viewModel.onSchoolsChanged(this.schoolsListener);
    this.viewModel.onSchoolLocationChanged(this.locationListener);
  }

  aboutToDisappear(): void {
    this.viewModel.offSchoolsChanged(this.schoolsListener);
    this.viewModel.offSchoolLocationChanged(this.locationListener);
    // Android DisposableEffect cancels an in-flight lookup when this stage leaves.
    this.viewModel.cancelSchoolLocation();
  }

  private onQueryChange(value: string): void {
    if (value === this.query) {
      return;
    }
    this.query = value;
    this.viewModel.schoolQuery = value;
    this.syncRows();
  }

  private syncRows(): void {
    this.rowsSource.setRows(flattenSections(this.sections()));
  }

  /** 搜索词或目录变了才重算 */
  private refreshCache(): void {
    if (this.cacheQuery === this.query && this.cacheSource === this.schools) {
      return;
    }
    this.cacheQuery = this.query;
    this.cacheSource = this.schools;
    this.cachedFiltered = this.query.trim().length === 0 ? this.schools : this.getSearchIndex().search(this.query);
    this.cachedSections = groupByLetter(this.cachedFiltered);
    this.cachedUrlSelections = this.isUrl() ? SchoolDomainMatch.selectionsForUrl(
      normalizeUrl(this.query.trim()), this.schools, this.urlProtocol(),
      getContext(this).resourceManager.getStringSync($r('app.string.pg_custom_jw'))) : [];
  }

  /** Android RecentJwSchools.resolve(recentKeys, schools) — 显示层实时回目录解析。 */
  private refreshRecentSchools(): void {
    const keys: string[] = recentJwSchoolKeys(getContext(this) as common.Context);
    this.recentSchools = resolveRecentJwSchools(keys, this.schools);
  }

  // ── 定位动作(Android SchoolSelectScreen.kt:164-203 映射)──────────
  private hasPermission(permission: Permissions): boolean {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId: number = bundleInfo.appInfo.accessTokenId;
      const atManager = abilityAccessCtrl.createAtManager();
      return atManager.verifyAccessTokenSync(tokenId, permission)
        === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (e) {
      console.error('[SchoolSelectScreen] check permission failed: ' + String(e));
      return false;
    }
  }

  /** 粗定位权限已有 → 直接定位; 否则先请求(以实际授权结果定精度模式)。 */
  private requestLocation(): void {
    if (this.hasPermission('ohos.permission.APPROXIMATELY_LOCATION')) {
      this.viewModel.locateSchoolCity();
      return;
    }
    const permissions: Permissions[] = ['ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION'];
    abilityAccessCtrl.createAtManager()
      .requestPermissionsFromUser(getContext(this) as common.UIAbilityContext, permissions)
      .then((result: PermissionRequestResult): void => {
        // 用户以前拒绝过, 系统不会再弹授权框, 这里改为拉起权限设置面板, 否则按钮点了没反应
        const shown: boolean[] = result.dialogShownResults ?? [];
        const granted: boolean = result.authResults.indexOf(0) >= 0;
        if (!granted && shown.length > 0 && shown.indexOf(true) < 0) {
          this.openPermissionSettings();
          return;
        }
        // 定位器按真实授权自判精度模式(Android launcher 回调同语义)。
        this.viewModel.locateSchoolCity();
      })
      .catch((e: Error): void => {
        console.error('[SchoolSelectScreen] request permission failed: ' + e.message);
        this.viewModel.locateSchoolCity();
      });
  }

  /** Android retryLocation: 定位总开关被关 → 拉起系统的定位开关面板, 打开后自动重试。 */
  private retryLocation(): void {
    if (this.locationState.state !== LOC_STATE_LOCATION_DISABLED) {
      this.requestLocation();
      return;
    }
    abilityAccessCtrl.createAtManager()
      .requestGlobalSwitch(getContext(this) as common.UIAbilityContext, abilityAccessCtrl.SwitchType.LOCATION)
      .then((enabled: boolean): void => {
        if (enabled) {
          this.requestLocation();
        }
      })
      .catch((e: BusinessError): void => {
        // 12100013: 开关已经打开
        if (e.code === 12100013) {
          this.requestLocation();
          return;
        }
        console.error(`[SchoolSelectScreen] request location switch failed: ${e.code}`);
        this.toastSettingsFailed();
      });
  }

  /** Android openPermissionSettings: 缺权限时拉起权限设置面板, 权限齐全时打开应用详情页。 */
  private openPermissionSettings(): void {
    const missing: Permissions[] = [];
    if (!this.hasPermission('ohos.permission.APPROXIMATELY_LOCATION')) {
      missing.push('ohos.permission.APPROXIMATELY_LOCATION');
    }
    if (!this.hasPermission('ohos.permission.LOCATION')) {
      missing.push('ohos.permission.LOCATION');
    }
    if (missing.length === 0) {
      this.openAppDetails();
      return;
    }
    abilityAccessCtrl.createAtManager()
      .requestPermissionOnSetting(getContext(this) as common.UIAbilityContext, missing)
      .then((statuses: abilityAccessCtrl.GrantStatus[]): void => {
        if (statuses.indexOf(abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) >= 0) {
          this.viewModel.locateSchoolCity();
        }
      })
      .catch((e: BusinessError): void => {
        console.error(`[SchoolSelectScreen] request permission on setting failed: ${e.code}`);
        this.openAppDetails();
      });
  }

  private openAppDetails(): void {
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    openAppDetails(context).catch((e: BusinessError): void => {
      console.error(`[SchoolSelectScreen] open app details failed: ${e.code}`);
      this.toastSettingsFailed();
    });
  }

  private toastSettingsFailed(): void {
    promptAction.showToast({
      message: getContext(this).resourceManager.getStringSync($r('app.string.pg_open_settings_failed'))
    });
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
    this.refreshCache();
    return this.cachedFiltered;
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
    this.refreshCache();
    return this.cachedSections;
  }

  private sectionLetters(): string[] {
    return this.sections().map((section: SchoolSection): string => section.letter);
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
    this.refreshCache();
    return this.cachedUrlSelections;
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

  /** URL 单条命中且能导入时才提供排错按钮。 */
  private urlRowCanDiagnose(): boolean {
    const selections: JwSchoolInfo[] = this.urlSelections();
    return selections.length === 1 &&
      schoolCanImport(selections[0], JwParserRegistry.supports(selections[0].type));
  }

  /** URL 单条命中时的排错入口。 */
  private onUrlRowDiagnose(): void {
    const selections: JwSchoolInfo[] = this.urlSelections();
    if (selections.length === 1) {
      this.onDiagnoseSchool(selections[0]);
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

  /** 高亮当前滚动到的分组(Android activeLetter derivedStateOf 同语义) */
  private onFirstVisibleChange(first: number): void {
    const row: number = first - this.sectionStartIndex();
    const letter: string = row >= 0 && row < this.rowsSource.totalCount() ? this.rowsSource.getData(row).letter : '';
    if (this.activeLetter !== letter) {
      this.activeLetter = letter;
    }
  }

  // 通过触摸 Y 坐标映射到字母 — 完整保留 Kotlin AlphabetIndexBar pointerInput 逻辑
  private mapTouchYToLetter(touchY: number, letters: string[]): void {
    if (this.barHeight <= 0 || letters.length === 0) return;
    const ratio = Math.max(0, Math.min(0.999, touchY / this.barHeight));
    const idx = Math.floor(ratio * letters.length);
    if (idx >= 0 && idx < letters.length) {
      if (this.activeLetter !== letters[idx]) {
        this.activeLetter = letters[idx];
        this.scrollToLetter(letters[idx]);
      }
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
        .accessibilityText($r('app.string.back'))
        .onClick(() => this.onBack())

        Text($r('app.string.select_school'))
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.safeColors().onBackground)
          .layoutWeight(1)
          .textAlign(TextAlign.Start)
          .margin({ left: 8 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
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
            this.onQueryChange(value);
          })

        Text($r('app.string.school_pinyin_hint'))
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .padding({ left: 4, top: 4 })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      // ── 计数行（完整保留 Kotlin Row with school count）───────────
      Row() {
        Text(getContext(this).resourceManager.getStringSync($r('app.string.jw_catalog_counts').id, this.schools.length,
          this.schools.filter((s: JwSchoolInfo) => isSchoolSupported(s) && schoolCanImport(s, JwParserRegistry.supports(s.type))).length,
          this.schools.filter((s: JwSchoolInfo) => isSchoolUnverified(s)).length))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .layoutWeight(1)

        if (this.query.trim()) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.school_match_count').id, this.filtered().length))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().primary)
            .margin({ left: 8 })
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .padding({ left: 20, right: 20, top: 4, bottom: 4 })

      // ── URL 直接登录行(对齐 Android SchoolDomainMatch.selectionsForUrl 分支,
      // Kotlin SchoolSelectScreen.kt:343-365)──────────────────────────
      if (this.isUrl()) {
        if (this.urlSelections().length === 1) {
          this.UrlDirectRowBuilder()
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
        this.EmptyStateBuilder()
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
            LazyForEach(this.rowsSource, (row: SchoolListRow) => {
              ListItem() {
                if (row.school === null) {
                  this.SectionHeaderBuilder(row.letter)
                } else {
                  Column() {
                    this.SchoolRowBuilder(row.school, () => {
                      if (row.school !== null) {
                        this.onSchoolSelected(row.school);
                      }
                    })
                    Divider()
                      .strokeWidth(0.5)
                      .color(this.safeColors().outlineVariant)
                  }
                }
              }
            }, (row: SchoolListRow) => row.key)
          }
          .layoutWeight(1)
          .height('100%')
          .cachedCount(8)
          .onScrollIndex((start: number): void => { this.onFirstVisibleChange(start); })
          .padding({ left: 16, right: 16, top: 4, bottom: 4 })
          .scrollBar(BarState.Off)

          // 字母索引栏（完整保留 Kotlin AlphabetIndexBar + 触摸滑动）
          if (this.showIndexBar()) {
            this.AlphabetIndexBarBuilder()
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
    // 与设置页分组标题同一样式
    Column() {
      SettingsSectionTitle({ title: letter });
    }
    .width('100%')
    // 加上列表行距 2, 合计 16
    .padding({ top: 14 })
  }

  // ── AlphabetIndexBar Builder（完整保留 Kotlin 原版触摸+滑动跳转逻辑）─
  // 使用 onTouch (TouchEvent) 获取绝对 Y 坐标映射到字母，
  // 完全复制 Kotlin awaitPointerEventScope(Press/Move) 的行为。
  @Builder
  AlphabetIndexBarBuilder() {
    Column() {
      ForEach(this.sectionLetters(), (letter: string) => {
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
      // 完整保留 Kotlin 逻辑：Press 或 Move 时，获取绝对 Y → 计算比例 → 映射字母
      // 注意：event.touches 给出的是相对于被触摸组件的坐标（含父组件变换）
      // 但我们用的是 Column 的局部坐标，SpaceEvenly 分布下直接用触摸 Y/barHeight
      if (event.type === TouchType.Down || event.type === TouchType.Move) {
        const touch = event.touches[0];
        // change.touches[0].y 是相对当前组件的 y 坐标
        if (touch) {
          // 触摸点在 Column 内部的局部 Y 坐标
          const localY = touch.y;
          this.mapTouchYToLetter(localY, this.sectionLetters());
        }
      }
      // 不消费事件，让点击也能生效
    })
  }

  // ── 学校行右侧的排错按钮: 点按钮只进入排错, 点整行其余部分仍是导入 ──
  @Builder
  DiagnoseButtonBuilder(schoolName: string, onDiagnose: () => void) {
    Button({ type: ButtonType.Circle }) {
      Image($r('app.media.ic_bug_report'))
        .width(22)
        .height(22)
        .fillColor(this.safeColors().onSurfaceVariant)
    }
    .width(44)
    .height(44)
    .backgroundColor(Color.Transparent)
    .accessibilityText(getContext(this).resourceManager.getStringSync($r('app.string.jw_diag_school_action').id, schoolName))
    .onClick(() => onDiagnose())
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
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontWeight(SettingsLayout.itemStyle.fontWeight)
            .fontColor(schoolCanImport(school, JwParserRegistry.supports(school.type)) ? this.safeColors().onSurface : this.safeColors().onSurfaceVariant)
            .layoutWeight(1)
        }
        .width('100%')

        if (school.url) {
          Text(`${JwProtocol.displayName(school.type)} · ${school.url.replace('https://', '').replace('http://', '').replace(/\/$/, '')}`)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })

      // 没有可用教务入口的学校无法抓取, 因此不提供排错按钮
      if (schoolCanImport(school, JwParserRegistry.supports(school.type))) {
        this.DiagnoseButtonBuilder(school.name, () => { this.onDiagnoseSchool(school); })
      }
    }
    .width('100%')
    .padding({ left: 4, right: 4,
      top: schoolCanImport(school, JwParserRegistry.supports(school.type)) ? 12 : 14,
      bottom: schoolCanImport(school, JwParserRegistry.supports(school.type)) ? 12 : 14 })
    .onClick(() => onClick())
  }

  // ── UrlDirectRow Builder（完整保留 Kotlin UrlDirectRow, 增 matchedSchool 参数:
  // Android Kotlin:863-880 — issue #25 域名命中显示校名, 比协议名更可确认）──
  @Builder
  UrlDirectRowBuilder() {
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
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(this.safeColors().primary)

        Text(this.query.trim())
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        // 完整保留 Kotlin protocolType 显示逻辑 + issue #25 域名命中分支
        if (this.urlMatchedSchool() !== null) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.url_match_school').id, this.urlMatchedSchool()?.name ?? ''))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().primary)
        } else if (this.urlProtocol()) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.url_detected').id, JwProtocol.displayName(this.urlProtocol() ?? '')))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().primary)
        } else {
          Text($r('app.string.url_auto_detect'))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })

      if (this.urlRowCanDiagnose()) {
        this.DiagnoseButtonBuilder(this.urlMatchedSchool()?.name ?? this.query.trim(), () => { this.onUrlRowDiagnose(); })
      }
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: this.urlRowCanDiagnose() ? 12 : 14, bottom: this.urlRowCanDiagnose() ? 12 : 14 })
    .onClick((): void => { this.onUrlRowClick(); })
  }

  // ── EmptyState Builder（完整保留 Kotlin EmptyState）──────────────
  @Builder
  EmptyStateBuilder() {
    Column() {
      Text(this.schools.length === 0 ? $r('app.string.loading') : $r('app.string.no_school_found'))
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
        .fontSize(SettingsLayout.cardTitleStyle.fontSize)
        .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
        .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
        .fontColor(this.safeColors().onSurface)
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
            .fontSize(SettingsLayout.cardTitleStyle.fontSize)
            .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
            .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
            .fontColor(this.safeColors().onSurface)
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
            .constraintSize({ minHeight: 40 })
            .onClick(() => {
              this.retryLocation();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.locationState.state === LOC_STATE_READY) {
        if (this.recommendedSchools().length === 0) {
          Row({ space: 8 }) {
            if (this.schools.length === 0) {
              LoadingProgress()
                .width(20)
                .height(20)
            }
            Text(this.schools.length === 0 ? $r('app.string.loading') : $r('app.string.school_location_no_matches'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(this.safeColors().onSurfaceVariant)
          }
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
            .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
          if (this.recommendedSchools().length > 5) {
            Text(this.recommendedExpanded ? $r('app.string.school_location_collapse') : $r('app.string.school_location_show_all'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(this.safeColors().primary)
              .margin({ top: 4 })
              .constraintSize({ minHeight: 40 })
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
          .constraintSize({ minHeight: 40 })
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
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontWeight(SettingsLayout.itemStyle.fontWeight)
          .fontColor(this.safeColors().primary)
        Text($r('app.string.custom_url_entry_hint'))
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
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

import { router } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { DisplayModeOption, SettingToggleRow } from '../components/SettingsCards';
import {
  SettingsFooter, SettingsGroupedList, SettingsLayout, SettingsSectionTitle
} from '../components/SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { DialogActionButtons } from '../components/DialogActionButtons';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  dialogShellBackground, dialogShellBlur, dialogActionsInConfirmSlot,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import {
  getWidgetTableBinding, setWidgetTableBinding,
  isWidgetScrollEnabledFor, setWidgetScrollEnabledFor,
  isCompactTodayFirstFor, setCompactTodayFirstFor,
  isWideGridLabelRightFor, setWideGridLabelRightFor
} from '../widgets/WidgetBindingPrefs';
import { TimeTableEntity } from '../model/ScheduleData';
import {
  WeekGridWideWidgetCard, WIDE_MODE_VERTICAL, WIDE_MODE_HORIZONTAL
} from '../widgets/WidgetCards';
import {
  WidgetWidePreview, WidePreviewSnapshot,
  WIDE_PREVIEW_NO_TABLE, WIDE_PREVIEW_EMPTY, WIDE_PREVIEW_READY, WIDE_PREVIEW_ERROR,
  WIDE_PREVIEW_UNAVAILABLE,
  WIDE_PREVIEW_W_DP, WIDE_PREVIEW_H_DP
} from '../widgets/WidgetWidePreview';
import { initStr } from '../widgets/WidgetData';
import { preferences } from '@kit.ArkData';
import { TableObserver } from '../database/RdbRowHelpers';
import { CourseEntity } from '../model/ScheduleData';
import { formProvider } from '@kit.FormKit';
import {
  TodayWidgetAppearance, TodayWidgetAppearanceCore, TodayWidgetAppearanceStore, APPEARANCE_PREFS_NAME
} from '../widgets/TodayWidgetAppearance';
import { loadTodayPreview, loadTwoDayPreview, loadOtherPreview } from '../widgets/WidgetAppearancePreview';
import {
  TodayWidgetCard, TwoDayWidgetCard, WeekListWidgetCard, WeekViewWidgetCard, WeekGridWidgetCard
} from '../widgets/WidgetCards';
import { SettingsListRow, SettingsGroupedContent } from '../components/SettingsLayout';
import { widgetVariantByKey } from '../widgets/WidgetVariants';
import { hsvToHex, hsvToArgbHex, hexToHsv } from '../utils/CustomTheme';
import { luminanceHex } from '../utils/CourseColorUtil';
import { withAlpha } from '../utils/HolidayGrey';

/** 页面级 LocalStorage 必须经 @Entry(storage) 传入，子组件构造器才会绑定到它 */
const widePreviewStorage: LocalStorage = new LocalStorage();

@Entry(widePreviewStorage)
@Component
struct WidgetEditPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsFooter/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** Android LocalMaterialOptionRowInset 根默认 0.dp (SettingsLayout.kt:61) */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;
  @State private formId: string = '';
  @State private formName: string = '';
  @State private boundTableId: number | null = null;
  @State private tables: TimeTableEntity[] = [];
  @State private useAlias: boolean = false;
  @State private scrollEnabled: boolean = false;
  @State private compactTodayFirst: boolean = true;
  @State private labelSideRight: boolean = false;
  @State private showConfirmDialog: boolean = false;
  @State private scrollY: number = 0;
  private scroller: Scroller = new Scroller();
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** 宽档实时预览 — Android WidgetEditWideGridSection: LOADING 态由 -1 表达 */
  @State private widePreviewStatus: number = -1;
  @State private routeReady: boolean = false;
  private widePreviewSeq: number = 0;
  private widePreviewTicker: number = 0;
  private widePreviewSubscriptions: Array<() => void> = [];
  private wideCourseSubscriptions: Map<number, () => void> = new Map();
  private wideAppPrefs: preferences.Preferences | null = null;
  private wideInstancePrefs: preferences.Preferences | null = null;
  private widePrefListener: Callback<string> = (): void => { this.onWidePreferenceChange(); };
  /** 宽档已有帧标记 — Android WideGridPreviewContent: frames 非空才替换/才藏 message */
  @State widePreviewHasFrame: boolean = false;

  // ═══ 外观分区状态 — Android WidgetEditAppearanceSection (v110) ═══
  @State private appearance: TodayWidgetAppearance = new TodayWidgetAppearance();
  @State private customBackgroundColors: string[] = [];
  /** 拖动中的透明度 — Android var opacity by remember(widgetId) */
  @State private opacitySlider: number = 100;
  /** 幽灵基线锚进页时刻, 绝不接落库 setter (对齐 DisplaySlider 契约) */
  @State opacityBaseline: number = 100;
  @State private opacitySliderWidth: number = 0;
  @State private appearancePreviewReady: boolean = false;
  private appearancePreviewSeq: number = 0;
  @State private showColorPicker: boolean = false;
  @State private pickerHue: number = 0;
  @State private pickerSaturation: number = 0;
  @State private pickerValue: number = 1;
  @State pickerHueBaseline: number = 0;
  private svCanvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  private hueCanvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  private addSwatchCanvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  private appearancePrefs: preferences.Preferences | null = null;
  private appearancePrefListener: Callback<string> = (): void => { this.onAppearancePreferenceChange(); };
  private appearanceSubscriptions: Array<() => void> = [];
  private appearanceCourseSubscriptions: Map<number, () => void> = new Map();

  private isCompactFamily(): boolean {
    return this.formName === 'WeekListSmallWidgetCard' || this.formName === 'WeekViewSmallWidgetCard';
  }

  private isWideGridFamily(): boolean {
    return this.formName === 'WeekGridWideWidgetCard' || this.formName === 'WeekGridWideHWidgetCard';
  }

  private isGridFamily(): boolean {
    return this.formName === 'WeekGridWidgetCard' || this.formName === 'WeekGridSmallWidgetCard' || this.isWideGridFamily();
  }

  /** Android WidgetEditAppearanceSection.appliesTo — ALL_WIDGET_VARIANTS 全集 (15 form) */
  private appearanceApplies(): boolean {
    return widgetVariantByKey(this.formName, '2*2').key !== '';
  }

  /** Android isTwoDay — receiverSimpleName.startsWith("TwoDay") */
  private isTwoDayFamily(): boolean {
    return this.formName.startsWith('TwoDay');
  }

  /** Android isToday — receiverSimpleName.startsWith("Today") */
  private isTodayFamily(): boolean {
    return this.formName.startsWith('Today');
  }

  /** Android standardPreview — 今日/双日族: 预览 280×120 在 Appearance 分区头部 */
  private standardPreviewFamily(): boolean {
    return this.isTodayFamily() || this.isTwoDayFamily();
  }

  /** Android sharedPreview — 宽档预览由 WideGrid 分区承载, 外观分区不再画预览 */
  private sharedPreviewFamily(): boolean {
    return this.standardPreviewFamily() || this.isWideGridFamily();
  }

  /** 外观预览几何 — Android WidgetAppearancePreview.loadOtherBitmap:
   * 今日/双日 280×120; WeekGridSmall 今日脸 160×160; WeekGrid 280×250;
   * 周列表/周视图「·小」140×160; 其余周族 280×160 */
  private appearancePreviewW(): number {
    if (this.isCompactFamily()) { return 140; }
    return this.formName === 'WeekGridSmallWidgetCard' ? 160 : 280;
  }

  private appearancePreviewH(): number {
    if (this.standardPreviewFamily()) { return 120; }
    if (this.formName === 'WeekGridSmallWidgetCard') { return 160; }
    if (this.formName.startsWith('WeekGrid')) { return 250; }
    return 160;
  }

  private appearancePreviewFamily(): string {
    if (this.isTodayFamily() || this.formName === 'WeekGridSmallWidgetCard') { return 'today'; }
    if (this.isTwoDayFamily()) { return 'twoday'; }
    if (this.formName.startsWith('WeekList')) { return 'weeklist'; }
    if (this.formName.startsWith('WeekView')) { return 'weekview'; }
    return 'weekgrid';
  }

  async aboutToAppear(): Promise<void> {
    // 路由参数/context 必须在首个 await 前同步捕获 (await 后 UI context 可能失效, 100001)
    const pageContext: Context = getContext(this);
    const params = router.getParams() as Record<string, Object> | undefined;
    await AppPrefs.init(pageContext);
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.formId = params && params.formId ? String(params.formId) : '';
    this.formName = params && params.formName ? String(params.formName) : '';
    const configureFormId = AppStorage.get<string>('widgetConfigureFormId') ?? '';
    if (configureFormId.length > 0) {
      this.formId = configureFormId;
      AppStorage.delete('widgetConfigureFormId');
    }
    if (this.formId.length > 0) { await this.resolveFormName(); }
    this.useAlias = AppPrefs.isWidgetUseAlias();
    this.scrollEnabled = isWidgetScrollEnabledFor(pageContext, this.formId);
    this.compactTodayFirst = isCompactTodayFirstFor(pageContext, this.formId);
    this.labelSideRight = isWideGridLabelRightFor(pageContext, this.formId);
    this.boundTableId = getWidgetTableBinding(pageContext, this.formId);
    if (this.appearanceApplies()) {
      initStr(pageContext);
      this.appearance = TodayWidgetAppearanceStore.read(pageContext, this.formId);
      this.customBackgroundColors = TodayWidgetAppearanceStore.readCustomColors(pageContext);
      // 幽灵基线独立采样一次 — Android remember(widgetId) { Store.read(...).opacity }
      this.opacityBaseline = TodayWidgetAppearanceStore.read(pageContext, this.formId).opacity;
      this.opacitySlider = this.appearance.opacity;
    }
    await this.loadTables();
    this.routeReady = true;
    if (this.appearanceApplies()) {
      // 订阅/装载在 loadTables 之后 — ScheduleRepository 需要已初始化的数据库实例
      this.observeAppearancePreview();
      this.refreshAppearancePreview();
    }
    if (this.isWideGridFamily()) {
      initStr(pageContext);
      if (this.widePreviewSubscriptions.length === 0) { this.observeWidePreview(); }
      this.refreshWidePreview();
      if (this.widePreviewTicker === 0) {
        this.widePreviewTicker = setInterval((): void => { this.refreshWidePreview(); }, 60000);
      }
    }
  }

  onPageShow(): void {
    if (this.isWideGridFamily()) { this.refreshWidePreview(); }
    if (this.appearanceApplies()) { this.refreshAppearancePreview(); }
  }

  aboutToDisappear(): void {
    this.widePreviewSeq++;
    this.appearancePreviewSeq++;
    if (this.widePreviewTicker !== 0) {
      clearInterval(this.widePreviewTicker);
      this.widePreviewTicker = 0;
    }
    for (const unsubscribe of this.widePreviewSubscriptions) { unsubscribe(); }
    this.widePreviewSubscriptions = [];
    for (const unsubscribe of this.wideCourseSubscriptions.values()) { unsubscribe(); }
    this.wideCourseSubscriptions.clear();
    if (this.wideAppPrefs !== null) {
      this.wideAppPrefs.off('change', this.widePrefListener);
      this.wideAppPrefs = null;
    }
    if (this.wideInstancePrefs !== null) {
      this.wideInstancePrefs.off('change', this.widePrefListener);
      this.wideInstancePrefs = null;
    }
    for (const unsubscribe of this.appearanceSubscriptions) { unsubscribe(); }
    this.appearanceSubscriptions = [];
    for (const unsubscribe of this.appearanceCourseSubscriptions.values()) { unsubscribe(); }
    this.appearanceCourseSubscriptions.clear();
    if (this.appearancePrefs !== null) {
      this.appearancePrefs.off('change', this.appearancePrefListener);
      this.appearancePrefs = null;
    }
  }

  private async resolveFormName(): Promise<void> {
    try {
      const info = await formProvider.getPublishedRunningFormInfoById(this.formId);
      // 系统没有给出卡片名时保留入口页传来的名字, 否则外观与预览分区整段消失
      if (info.formName) { this.formName = info.formName; }
      this.labelSideRight = isWideGridLabelRightFor(getContext(this), this.formId);
    } catch (error) {
      console.error('WidgetEditPage: form lookup failed', error);
      this.widePreviewStatus = WIDE_PREVIEW_UNAVAILABLE;
    }
  }

  private onWidePreferenceChange(): void {
    this.isDark = AppPrefs.isDarkMode();
    this.useAlias = AppPrefs.isWidgetUseAlias();
    this.labelSideRight = isWideGridLabelRightFor(getContext(this), this.formId);
    this.refreshWidePreview();
    this.refreshAppearancePreview();
  }

  private observeWidePreview(): void {
    const repository = new ScheduleRepository(SleepyDatabase.getInstance() as SleepyDatabase);
    this.widePreviewSubscriptions.push(repository.observeAllTables((tables: TimeTableEntity[]): void => {
      this.loadTables();
      const currentTableIds: Set<number> = new Set(tables.map((table: TimeTableEntity): number => table.id));
      this.wideCourseSubscriptions.forEach((unsubscribe: () => void, tableId: number): void => {
        if (!currentTableIds.has(tableId)) {
          unsubscribe();
          this.wideCourseSubscriptions.delete(tableId);
        }
      });
      for (const table of tables) {
        if (this.wideCourseSubscriptions.has(table.id)) { continue; }
        const unsubscribe = repository.observeCourses(table.id, (_courses: CourseEntity[]): void => {
          this.refreshWidePreview();
        });
        this.wideCourseSubscriptions.set(table.id, unsubscribe);
      }
    }));
    this.widePreviewSubscriptions.push(repository.observeAllPeriodTables((): void => {
      this.refreshWidePreview();
    }));
    this.widePreviewSubscriptions.push(TableObserver.subscribe('course_colors', (): void => {
      this.refreshWidePreview();
    }));
    const context = getContext(this);
    this.wideAppPrefs = preferences.getPreferencesSync(context, { name: 'sleepy_prefs' });
    this.wideInstancePrefs = preferences.getPreferencesSync(context, { name: 'widget_instance_prefs' });
    this.wideAppPrefs.on('change', this.widePrefListener);
    this.wideInstancePrefs.on('change', this.widePrefListener);
  }

  /** 外观预览订阅 — Android previewTodayData/previewTwoDayData/otherPreviewBitmap 的
   * produceState 键 (widgetId/binding/useAlias/liveAppearance/themeKey) 的数据源失效面 */
  private observeAppearancePreview(): void {
    const repository = new ScheduleRepository(SleepyDatabase.getInstance() as SleepyDatabase);
    this.appearanceSubscriptions.push(repository.observeAllTables((tables: TimeTableEntity[]): void => {
      const currentTableIds: Set<number> = new Set(tables.map((table: TimeTableEntity): number => table.id));
      this.appearanceCourseSubscriptions.forEach((unsubscribe: () => void, tableId: number): void => {
        if (!currentTableIds.has(tableId)) {
          unsubscribe();
          this.appearanceCourseSubscriptions.delete(tableId);
        }
      });
      for (const table of tables) {
        if (this.appearanceCourseSubscriptions.has(table.id)) { continue; }
        const unsubscribe = repository.observeCourses(table.id, (_courses: CourseEntity[]): void => {
          this.refreshAppearancePreview();
        });
        this.appearanceCourseSubscriptions.set(table.id, unsubscribe);
      }
      this.refreshAppearancePreview();
    }));
    this.appearanceSubscriptions.push(repository.observeAllPeriodTables((): void => {
      this.refreshAppearancePreview();
    }));
    this.appearanceSubscriptions.push(TableObserver.subscribe('course_colors', (): void => {
      this.refreshAppearancePreview();
    }));
    const context = getContext(this);
    this.appearancePrefs = preferences.getPreferencesSync(context, { name: APPEARANCE_PREFS_NAME });
    this.appearancePrefs.on('change', this.appearancePrefListener);
  }

  /** 外观域变更 — 他处改写时同步色单; 外观状态本身由本分区 setter 持有 (Android scope.appearance) */
  private onAppearancePreferenceChange(): void {
    this.customBackgroundColors = TodayWidgetAppearanceStore.readCustomColors(getContext(this));
    if (this.isWideGridFamily()) { this.refreshWidePreview(); }
    this.refreshAppearancePreview();
  }

  onBackPress(): boolean {
    if (this.showColorPicker) {
      this.showColorPicker = false;
      return true;
    }
    if (!this.showConfirmDialog) { return false; }
    this.cancelScroll();
    return true;
  }

  private wideMode(): number {
    return this.formName === 'WeekGridWideHWidgetCard' ? WIDE_MODE_HORIZONTAL : WIDE_MODE_VERTICAL;
  }

  /** 装载一帧预览并注入 LocalStorage — 序号守卫防旧帧覆盖新帧 (Android transformLatest 同义) */
  private refreshWidePreview(): void {
    if (!this.isWideGridFamily()) { return; }
    if (this.formId.length === 0) {
      this.widePreviewStatus = WIDE_PREVIEW_UNAVAILABLE;
      return;
    }
    const seq: number = ++this.widePreviewSeq;
    this.widePreviewStatus = -1;
    // liveAppearance — Android LaunchedEffect(..., scope.appearance): 拖动中的外观直接进帧
    WidgetWidePreview.load(getContext(this), this.formId, this.wideMode(), this.labelSideRight, this.appearance)
      .then((snapshot: WidePreviewSnapshot): void => {
        if (seq !== this.widePreviewSeq) { return; }
        // frames 守卫 — Android WidgetEditWideGridSection:57-63:
        // if (it.frames.isNotEmpty() || previews.frames.isEmpty()) previews = it
        // 非 READY 快照无帧: 已有旧帧时保留旧帧只更新状态, 不抹已注入的 daysJson
        if (snapshot.status !== WIDE_PREVIEW_READY && this.widePreviewHasFrame) {
          this.widePreviewStatus = snapshot.status;
          return;
        }
        widePreviewStorage.setOrCreate('loading', 0);
        widePreviewStorage.setOrCreate('hasTable', snapshot.hasTable);
        widePreviewStorage.setOrCreate('isDark', snapshot.isDark);
        widePreviewStorage.setOrCreate('schemeJson', snapshot.schemeJson);
        widePreviewStorage.setOrCreate('daysJson', snapshot.daysJson);
        widePreviewStorage.setOrCreate('periodsJson', snapshot.periodsJson);
        widePreviewStorage.setOrCreate('wideMode', snapshot.wideMode);
        widePreviewStorage.setOrCreate('labelSide', snapshot.labelSide);
        widePreviewStorage.setOrCreate('showSeparators', snapshot.showSeparators);
        widePreviewStorage.setOrCreate('wDp', WIDE_PREVIEW_W_DP);
        widePreviewStorage.setOrCreate('hDp', WIDE_PREVIEW_H_DP);
        widePreviewStorage.setOrCreate('useAlias', snapshot.useAlias);
        widePreviewStorage.setOrCreate('colorless', snapshot.colorless);
        widePreviewStorage.setOrCreate('strike', snapshot.strike);
        widePreviewStorage.setOrCreate('showDate', snapshot.showDate);
        this.widePreviewHasFrame = snapshot.status === WIDE_PREVIEW_READY;
        this.widePreviewStatus = snapshot.status;
      }).catch((error: Error): void => {
        if (seq !== this.widePreviewSeq) { return; }
        console.error('WidgetEditPage: refreshWidePreview failed', error.message);
        this.widePreviewStatus = WIDE_PREVIEW_ERROR;
      });
  }

  /** 外观预览装载 — Android previewBitmap remember: liveAppearance 直接进 payload,
   * 预览与真卡共用卡片组件, 字段注入页面级 widePreviewStorage (@Entry(storage) 后代继承) */
  private refreshAppearancePreview(): void {
    if (!this.appearanceApplies() || this.isWideGridFamily() || this.formId.length === 0) { return; }
    const seq: number = ++this.appearancePreviewSeq;
    const live: TodayWidgetAppearance = new TodayWidgetAppearance(
      this.opacitySlider, this.appearance.courseColorMarker,
      this.appearance.showRemainingCourseCapsule, this.appearance.backgroundColorHex);
    const task: Promise<Record<string, string | number> | null> = this.isTwoDayFamily()
      ? loadTwoDayPreview(getContext(this), this.formId, live, this.scrollEnabled)
      : (this.isTodayFamily()
        ? loadTodayPreview(getContext(this), this.formId, live)
        : loadOtherPreview(getContext(this), this.formId, this.formName, live));
    task.then((fields: Record<string, string | number> | null): void => {
      if (seq !== this.appearancePreviewSeq || fields === null) { return; }
      const keys: string[] = Object.keys(fields);
      for (const key of keys) {
        widePreviewStorage.setOrCreate(key, fields[key]);
      }
      this.appearancePreviewReady = true;
    }).catch((error: Error): void => {
      if (seq !== this.appearancePreviewSeq) { return; }
      console.error('WidgetEditPage: refreshAppearancePreview failed', error.message);
    });
  }

  // ═══ 外观三 setter — Android WidgetEditViewModel v110 增量 (wseg13 +105-146) 1:1 ═══

  /** 刷新桌面卡片 — 失败只记日志; 页内预览不等它, 桌面刷新出错时预览仍要跟上 */
  private async refreshPlacedWidgets(): Promise<void> {
    try {
      await WidgetUpdater.refreshAll();
    } catch (e) {
      console.error('WidgetEditPage: refreshAll failed', e instanceof Error ? e.message : String(e));
    }
  }

  /** setAppearance: Store.write → state → WidgetUpdater.notifyDataChanged */
  private async setAppearance(next: TodayWidgetAppearance): Promise<void> {
    TodayWidgetAppearanceStore.write(getContext(this), this.formId, next);
    this.appearance = next;
    this.refreshAppearancePreview();
    this.refreshWidePreview();
    await this.refreshPlacedWidgets();
  }

  /** addCustomBackgroundColor: normalizeHex 非法即 return; 选中该色且 opacity==0 时置 85 */
  private async addCustomBackgroundColor(hex: string): Promise<void> {
    const normalized: string | null = TodayWidgetAppearanceCore.normalizeHex(hex);
    if (normalized === null) { return; }
    const updated: string[] = TodayWidgetAppearanceStore.addCustomColor(getContext(this), normalized);
    const current: TodayWidgetAppearance = this.appearance;
    const next: TodayWidgetAppearance = new TodayWidgetAppearance(
      current.opacity === 0 ? 85 : current.opacity,
      current.courseColorMarker, current.showRemainingCourseCapsule, normalized);
    TodayWidgetAppearanceStore.write(getContext(this), this.formId, next);
    this.appearance = next;
    this.customBackgroundColors = updated;
    this.opacitySlider = next.opacity;
    this.refreshAppearancePreview();
    this.refreshWidePreview();
    await this.refreshPlacedWidgets();
  }

  /** removeCustomBackgroundColor: 当前底色等于被删色 (忽略大小写) 时回落 null 并落库 */
  private async removeCustomBackgroundColor(hex: string): Promise<void> {
    const normalized: string | null = TodayWidgetAppearanceCore.normalizeHex(hex);
    if (normalized === null) { return; }
    const updated: string[] = TodayWidgetAppearanceStore.removeCustomColor(getContext(this), normalized);
    const current: TodayWidgetAppearance = this.appearance;
    let next: TodayWidgetAppearance = current;
    if (current.backgroundColorHex !== null
      && current.backgroundColorHex.toUpperCase() === normalized.toUpperCase()) {
      next = new TodayWidgetAppearance(current.opacity, current.courseColorMarker,
        current.showRemainingCourseCapsule, null);
      TodayWidgetAppearanceStore.write(getContext(this), this.formId, next);
    }
    this.appearance = next;
    this.customBackgroundColors = updated;
    this.refreshAppearancePreview();
    this.refreshWidePreview();
    await this.refreshPlacedWidgets();
  }

  /** 透明度滑条 — Android GlassSlider onValueChange: roundToInt + coerceIn(0,100), 变化才落库 */
  private onOpacitySlide(value: number): void {
    const rounded: number = Math.min(Math.max(Math.round(value), 0), 100);
    this.opacitySlider = rounded;
    if (rounded !== this.appearance.opacity) {
      this.setAppearance(new TodayWidgetAppearance(rounded, this.appearance.courseColorMarker,
        this.appearance.showRemainingCourseCapsule, this.appearance.backgroundColorHex));
    } else {
      this.refreshAppearancePreview();
    }
  }

  /** 色板点击 — Android ColorSwatchCircle onClick: opacity==0 → 85 且 bg=hex */
  private selectBackgroundColor(hex: string): void {
    const nextOpacity: number = this.appearance.opacity === 0 ? 85 : this.appearance.opacity;
    this.opacitySlider = nextOpacity;
    this.setAppearance(new TodayWidgetAppearance(nextOpacity, this.appearance.courseColorMarker,
      this.appearance.showRemainingCourseCapsule, hex));
  }

  /** 恢复默认外观 — Android SettingsListRow onClick: opacity=100 + TodayWidgetAppearance() */
  private resetAppearance(): void {
    this.opacitySlider = 100;
    this.setAppearance(new TodayWidgetAppearance());
  }

  /** 选中底色 (归一化) — Android selectedBgHex = Core.normalizeHex(appearance.backgroundColorHex) */
  private selectedBgHex(): string | null {
    return TodayWidgetAppearanceCore.normalizeHex(this.appearance.backgroundColorHex);
  }

  /** 可移除色 — Android removableHex = selectedBgHex?.takeIf { 在自定义色单中 (忽略大小写) } */
  private removableHex(): string | null {
    const selected: string | null = this.selectedBgHex();
    if (selected === null) { return null; }
    for (const hex of this.customBackgroundColors) {
      if (hex.toUpperCase() === selected.toUpperCase()) { return selected; }
    }
    return null;
  }

  /** 色板序列 — Android (PRESET_BACKGROUND_HEXES + customBackgroundColors).distinct() */
  private swatchHexes(): string[] {
    const out: string[] = [];
    const merged: string[] = TodayWidgetAppearanceCore.PRESET_BACKGROUND_HEXES.concat(this.customBackgroundColors);
    for (const hex of merged) {
      if (out.indexOf(hex) < 0) { out.push(hex); }
    }
    return out;
  }

  private swatchSelected(hex: string): boolean {
    const selected: string | null = this.selectedBgHex();
    return selected !== null && selected.toUpperCase() === hex.toUpperCase();
  }

  /** 打开取色器 — Android ColorPickerDialog(initialHex = selectedBgHex ?: formatRgbHex(surface)) */
  private openColorPicker(): void {
    const initial: string = this.selectedBgHex()
      ?? TodayWidgetAppearanceCore.formatRgbHex(
        TodayWidgetAppearanceCore.parseHexRgb(colors(this.isDark).surface) ?? 0xFFE6E0E9);
    const hsv: number[] = hexToHsv(initial);
    this.pickerHue = hsv[0];
    this.pickerSaturation = hsv[1];
    this.pickerValue = hsv[2];
    this.pickerHueBaseline = hsv[0];
    this.showColorPicker = true;
  }

  private confirmPicker(): void {
    const picked: string = hsvToHex(this.pickerHue, this.pickerSaturation, this.pickerValue);
    this.showColorPicker = false;
    this.addCustomBackgroundColor(picked);
  }

  private widePreviewMessage(): Resource {
    if (this.widePreviewStatus === WIDE_PREVIEW_NO_TABLE) { return $r('app.string.widget_create_schedule'); }
    if (this.widePreviewStatus === WIDE_PREVIEW_EMPTY) { return $r('app.string.widget_wide_grid_empty'); }
    if (this.widePreviewStatus === WIDE_PREVIEW_UNAVAILABLE) { return $r('app.string.widget_wide_grid_unavailable'); }
    if (this.widePreviewStatus === WIDE_PREVIEW_ERROR) { return $r('app.string.widget_wide_grid_preview_error'); }
    return $r('app.string.loading');
  }

  private async loadTables(): Promise<void> {
    const db = await SleepyDatabase.init(getContext(this));
    const repository = new ScheduleRepository(db);
    const all: TimeTableEntity[] = await repository.getAllTables();
    const rows: TimeTableEntity[] = [];
    for (const table of all) {
      const count: number = await repository.countCourses(table.id);
      if (count > 0) rows.push(table);
    }
    this.tables = rows;
    if (this.boundTableId !== null && !rows.some((table: TimeTableEntity): boolean => table.id === this.boundTableId)) {
      this.boundTableId = null;
    }
  }

  private async chooseBinding(tableId: number | null): Promise<void> {
    setWidgetTableBinding(getContext(this), this.formId, tableId);
    this.boundTableId = tableId;
    this.refreshWidePreview();
    this.refreshAppearancePreview();
    await this.refreshPlacedWidgets();
  }

  private async setAlias(value: boolean): Promise<void> {
    this.useAlias = value;
    AppPrefs.setWidgetUseAlias(value);
    this.refreshWidePreview();
    this.refreshAppearancePreview();
    await this.refreshPlacedWidgets();
  }

  private async setScroll(value: boolean): Promise<void> {
    this.scrollEnabled = value;
    setWidgetScrollEnabledFor(getContext(this), this.formId, value);
    this.refreshAppearancePreview();
    await this.refreshPlacedWidgets();
  }

  private async setCompact(value: boolean): Promise<void> {
    this.compactTodayFirst = value;
    setCompactTodayFirstFor(getContext(this), this.formId, value);
    await this.refreshPlacedWidgets();
  }

  private async setLabelSide(right: boolean): Promise<void> {
    this.labelSideRight = right;
    setWideGridLabelRightFor(getContext(this), this.formId, right);
    this.refreshWidePreview();
    await this.refreshPlacedWidgets();
  }

  /** 取消滚动确认 — 开关点下去时已经显示为开, 状态也先置开了, 这里放回关 */
  private cancelScroll(): void {
    this.showConfirmDialog = false;
    this.scrollEnabled = false;
  }

  private confirmScroll(): void {
    this.showConfirmDialog = false;
    this.setScroll(true);
  }

  build() {
    Column() {
      Stack() {
        SleepySubpageScaffold({
          title: $r('app.string.widget_edit_title'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.Body(); }
        })
        this.ConfirmDialog()
        this.AppearanceColorPickerDialog()
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background)
  }

  @Builder
  BindingRow(label: ResourceStr, tableId: number | null, showTopSeparator: boolean = false) {
    DisplayModeOption({
      rowInset: SettingsLayout.cardInset,
      label: label,
      subtitle: '',
      selected: this.boundTableId === tableId,
      showTopSeparator: showTopSeparator,
      onSelect: (): void => { this.chooseBinding(tableId); }
    })
  }

  /** 默认主题色板 — Android DefaultThemeSwatch: 36dp 圆, surfaceContainerHighest 底,
   * 选中 2dp primary 边框 + ic_check, 否则 ic_auto_awesome 18 */
  @Builder
  DefaultThemeSwatch() {
    Column() {
      Image($r(this.selectedBgHex() === null ? 'app.media.ic_check' : 'app.media.ic_auto_awesome'))
        .width(18).height(18)
        .fillColor(this.selectedBgHex() === null ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
    }
    .width(36).height(36)
    .borderRadius(18)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest)
    .border(this.selectedBgHex() === null
      ? { width: 2, color: colors(this.isDark).primary }
      : { width: 0, color: '#00000000' })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .margin({ right: 10, bottom: 10 })
    .accessibilityText($r('app.string.widget_background_color_default'))
    .onClick((): void => {
      this.setAppearance(new TodayWidgetAppearance(this.appearance.opacity,
        this.appearance.courseColorMarker, this.appearance.showRemainingCourseCapsule, null));
    })
  }

  /** 色板圆 — Android ColorSwatchCircle: 36dp, 选中 2dp primary 边框否则 1dp outlineVariant,
   * 选中 ic_check tint=luminance<0.5?白:黑 */
  @Builder
  ColorSwatchCircle(hex: string) {
    Column() {
      if (this.swatchSelected(hex)) {
        Image($r('app.media.ic_check'))
          .width(18).height(18)
          .fillColor(luminanceHex(hex) < 0.5 ? '#FFFFFF' : '#000000')
      }
    }
    .width(36).height(36)
    .borderRadius(18)
    .backgroundColor(hex)
    .border(this.swatchSelected(hex)
      ? { width: 2, color: colors(this.isDark).primary }
      : { width: 1, color: colors(this.isDark).outlineVariant })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .margin({ right: 10, bottom: 10 })
    .accessibilityText(hex)
    .onClick((): void => { this.selectBackgroundColor(hex); })
  }

  /** 添加自定义底色 — Android AddCustomColorButton: 36dp 虚线圆
   * (dash[8,6] 1.5dp onSurfaceVariant@0.6) + ic_add 18 */
  @Builder
  AddCustomColorButton() {
    Stack() {
      Canvas(this.addSwatchCanvasContext)
        .width(36).height(36)
        .onReady((): void => { this.drawAddSwatchRing(); })
      Image($r('app.media.ic_add'))
        .width(18).height(18)
        .fillColor(colors(this.isDark).onSurfaceVariant)
    }
    .width(36).height(36)
    .margin({ right: 10, bottom: 10 })
    .accessibilityText($r('app.string.widget_add_custom_color'))
    .onClick((): void => { this.openColorPicker(); })
  }

  private drawAddSwatchRing(): void {
    const ctx: CanvasRenderingContext2D = this.addSwatchCanvasContext;
    const w: number = ctx.width;
    const h: number = ctx.height;
    ctx.clearRect(0, 0, w, h);
    ctx.strokeStyle = withAlpha(colors(this.isDark).onSurfaceVariant, 0.6);
    ctx.lineWidth = 1.5;
    ctx.setLineDash([8, 6]);
    ctx.beginPath();
    ctx.arc(w / 2, h / 2, Math.min(w, h) / 2 - 1, 0, Math.PI * 2);
    ctx.stroke();
    ctx.setLineDash([]);
  }

  @Builder
  Body() {
    Scroll(this.scroller) {
      Column({ space: SettingsLayout.sectionGap }) {
        if (!this.routeReady) {
          LoadingProgress().width(32).height(32).color(colors(this.isDark).primary)
        } else {
        // 分区顺序不变量 — Android WidgetEditScreen.buildList (v110-edit.diff:44-54):
        // 带预览图的分区永远排在所有交互控件之前 — 网格族预览在 WideGrid 分区,
        // 今日/双日/其余族预览在 Appearance 分区头部, 谁承载预览谁先上:
        // WideGrid → Appearance → Schedule → Alias → Compact → Scroll
        if (this.isWideGridFamily()) {
          Column() {
            SettingsSectionTitle({ title: $r('app.string.widget_wide_grid_preview') });
            Column({ space: 12 }) {
              // message 只在无帧时显示 — Android message?.takeIf { previews.frames.isEmpty() }
              if (this.widePreviewStatus !== WIDE_PREVIEW_READY && !this.widePreviewHasFrame) {
                Text(this.widePreviewMessage())
                  .fontSize(SettingsLayout.itemStyle.fontSize)
                  .lineHeight(SettingsLayout.itemStyle.lineHeight)
                  .fontColor(colors(this.isDark).onSurface)
              }
              Column() {
                Text($r(this.formName === 'WeekGridWideWidgetCard' ? 'app.string.widget_wide_grid_vertical' : 'app.string.widget_wide_grid_horizontal'))
                  .fontSize(SettingsLayout.cardTitleStyle.fontSize)
                  .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
                  .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
                  .fontColor(colors(this.isDark).onSurface)
                Stack() {
                  if (this.widePreviewStatus === WIDE_PREVIEW_READY || this.widePreviewHasFrame) {
                    WeekGridWideWidgetCard()
                  } else if (this.widePreviewStatus === -1) {
                    LoadingProgress()
                      .width(40).height(40)
                      .color(colors(this.isDark).primary)
                  } else {
                    Text(this.widePreviewMessage())
                      .fontSize(SettingsLayout.itemStyle.fontSize)
                      .lineHeight(SettingsLayout.itemStyle.lineHeight)
                      .fontColor(colors(this.isDark).onSurface)
                  }
                }
                .width('100%')
                .aspectRatio(WIDE_PREVIEW_W_DP / WIDE_PREVIEW_H_DP)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(SettingsLayout.cardInset)
              .borderRadius(SettingsLayout.groupShapeRadius())
              .backgroundColor(SettingsLayout.groupColor(this.isDark))
              if (this.formName === 'WeekGridWideHWidgetCard') {
                SettingsGroupedList() {
                  DisplayModeOption({
                    rowInset: SettingsLayout.cardInset,
                    label: $r('app.string.widget_wide_grid_left'),
                    subtitle: '',
                    selected: !this.labelSideRight,
                    showTopSeparator: false,
                    onSelect: (): void => { this.setLabelSide(false); }
                  });
                  DisplayModeOption({
                    rowInset: SettingsLayout.cardInset,
                    label: $r('app.string.widget_wide_grid_right'),
                    subtitle: '',
                    selected: this.labelSideRight,
                    showTopSeparator: true,
                    onSelect: (): void => { this.setLabelSide(true); }
                  });
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }

        if (this.appearanceApplies()) {
          Column() {
            SettingsSectionTitle({ title: $r('app.string.widget_appearance_section_title') });
            Column({ space: SettingsLayout.cardGap }) {
              // 外观预览 — 非宽档族在分区头部 (分区顺序不变量); Android Box bg=Color(0xFF30362E)
              if (!this.isWideGridFamily()) {
                Column() {
                  Stack() {
                    if (!this.appearancePreviewReady) {
                      LoadingProgress()
                        .width(40).height(40)
                        .color(colors(this.isDark).primary)
                    } else if (this.appearancePreviewFamily() === 'today') {
                      TodayWidgetCard({ navButtons: 0 })
                    } else if (this.appearancePreviewFamily() === 'twoday') {
                      TwoDayWidgetCard()
                    } else if (this.appearancePreviewFamily() === 'weeklist') {
                      WeekListWidgetCard()
                    } else if (this.appearancePreviewFamily() === 'weekview') {
                      WeekViewWidgetCard()
                    } else {
                      WeekGridWidgetCard()
                    }
                  }
                  // 小档固定 140 宽: 卡片按实测宽度选紧凑脸 (<150vp), 铺满整行会回到全量排版
                  .width(this.isCompactFamily() ? this.appearancePreviewW() : '100%')
                  .aspectRatio(this.appearancePreviewW() / this.appearancePreviewH())
                  // Android 预览 Image 不可点 — 禁掉卡片自身的整卡路由
                  .enabled(false)
                }
                .width('100%')
                .padding(SettingsLayout.cardInset)
                .borderRadius(SettingsLayout.groupShapeRadius())
                .backgroundColor('#FF30362E')
                .alignItems(HorizontalAlign.Center)
              }
              SettingsGroupedList() {
                SettingsGroupedContent({ verticalSpace: SettingsLayout.headerGap }) {
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.widget_background_opacity').id, this.opacitySlider))
                    .fontSize(SettingsLayout.itemStyle.fontSize)
                    .lineHeight(SettingsLayout.itemStyle.lineHeight)
                    .fontColor(colors(this.isDark).onSurface)
                  Stack({ alignContent: Alignment.Start }) {
                    Slider({ value: this.opacitySlider, min: 0, max: 100, step: 1, style: SliderStyle.OutSet })
                      .width('100%').height(40)
                      .selectedColor(colors(this.isDark).primary)
                      .blockColor(colors(this.isDark).primary)
                      .trackColor(colors(this.isDark).surfaceContainerHighest)
                      .onChange((value: number, _mode: SliderChangeMode): void => { this.onOpacitySlide(value); })
                    // 幽灵基线 — Android GlassSlider ghostEpsilon=0.5, initialValue=进页采样
                    if (Math.abs(this.opacitySlider - this.opacityBaseline) > 0.5) {
                      Row().width(2).height(16).backgroundColor(colors(this.isDark).primary)
                        .position({
                          x: 12 + Math.max(0, this.opacitySliderWidth - 24) * this.opacityBaseline / 100,
                          y: 12
                        })
                        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
                    }
                  }
                  .width('100%').height(40)
                  .onAreaChange((_oldArea: Area, newArea: Area): void => {
                    this.opacitySliderWidth = Number(newArea.width);
                  })
                }
                // kt WidgetEditAppearanceSection.kt:263-266 — HorizontalDivider(h dividerInset)
                // 仅 Material 分支; Glasmio 由行内 glasmioGroupedListSeparator 承载
                if (this.dockTheme !== DOCK_THEME_LIQUID_GLASS) {
                  Row()
                    .width('100%')
                    .height(SettingsLayout.dividerThickness)
                    .margin({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset })
                    .backgroundColor(SettingsLayout.separatorColor(this.isDark))
                }
                SettingsGroupedContent({ verticalSpace: SettingsLayout.cardGap }) {
                  Row({ space: SettingsLayout.controlGap }) {
                    Text($r('app.string.widget_background_color'))
                      .fontSize(SettingsLayout.itemStyle.fontSize)
                      .lineHeight(SettingsLayout.itemStyle.lineHeight)
                      .fontColor(colors(this.isDark).onSurface)
                      .layoutWeight(1)
                    Text(this.selectedBgHex() ?? $r('app.string.widget_background_color_default'))
                      .fontSize(SettingsLayout.descriptionStyle.fontSize)
                      .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                      .fontColor(SettingsLayout.secondaryContentColor(this.isDark))
                    if (this.removableHex() !== null) {
                      Column() {
                        Image($r('app.media.ic_close'))
                          .width(16).height(16)
                          .fillColor(SettingsLayout.secondaryContentColor(this.isDark))
                      }
                      .width(28).height(28)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(HorizontalAlign.Center)
                      .accessibilityText($r('app.string.widget_remove_custom_color'))
                      .onClick((): void => {
                        const removable: string | null = this.removableHex();
                        if (removable !== null) { this.removeCustomBackgroundColor(removable); }
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  // 色板 FlowRow — Android spacedBy(10.dp) 双向
                  Flex({ wrap: FlexWrap.Wrap }) {
                    this.DefaultThemeSwatch()
                    ForEach(this.swatchHexes(), (hex: string) => {
                      this.ColorSwatchCircle(hex)
                    }, (hex: string): string => `swatch-${hex}`)
                    this.AddCustomColorButton()
                  }
                  .width('100%')
                }
                if (this.standardPreviewFamily()) {
                  // kt:344-349 — marker 前 Divider 仅 Material (Glasmio 行走 Entry 行内分隔线)
                  if (this.dockTheme !== DOCK_THEME_LIQUID_GLASS) {
                    Row()
                      .width('100%')
                      .height(SettingsLayout.dividerThickness)
                      .margin({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset })
                      .backgroundColor(SettingsLayout.separatorColor(this.isDark))
                  }
                  SettingToggleRow({
                    rowInset: SettingsLayout.cardInset,
                    label: $r('app.string.widget_course_color_marker'),
                    checked: this.appearance.courseColorMarker,
                    showTopSeparator: false,
                    onCheckedChange: (checked: boolean): void => {
                      this.setAppearance(new TodayWidgetAppearance(this.appearance.opacity, checked,
                        this.appearance.showRemainingCourseCapsule, this.appearance.backgroundColorHex));
                    }
                  });
                  // kt:360-365 — capsule 前 Divider 仅 Material
                  if (this.dockTheme !== DOCK_THEME_LIQUID_GLASS) {
                    Row()
                      .width('100%')
                      .height(SettingsLayout.dividerThickness)
                      .margin({ left: SettingsLayout.dividerInset, right: SettingsLayout.dividerInset })
                      .backgroundColor(SettingsLayout.separatorColor(this.isDark))
                  }
                  SettingToggleRow({
                    rowInset: SettingsLayout.cardInset,
                    label: $r('app.string.widget_show_remaining_course_capsule'),
                    checked: this.appearance.showRemainingCourseCapsule,
                    showTopSeparator: false,
                    onCheckedChange: (checked: boolean): void => {
                      this.setAppearance(new TodayWidgetAppearance(this.appearance.opacity,
                        this.appearance.courseColorMarker, checked, this.appearance.backgroundColorHex));
                    }
                  });
                }
                SettingsListRow({
                  title: $r('app.string.widget_reset_appearance'),
                  titleColor: colors(this.isDark).primary,
                  showDisclosure: 0,
                  hasOnClick: true,
                  showTopSeparator: true,
                  onActivated: (): void => { this.resetAppearance(); }
                })
              }
            }
            .width('100%')
          }
          .width('100%')
        }

        Column() {
          SettingsSectionTitle({ title: $r('app.string.widget_edit_section_schedule') });
          SettingsGroupedList() {
            this.BindingRow($r('app.string.widget_edit_default_label'), null);
            ForEach(this.tables, (table: TimeTableEntity) => {
              this.BindingRow(table.name, table.id, true);
            }, (table: TimeTableEntity): string => `${table.id}_${table.name}`)
          }
        }
        .width('100%')

        Column() {
          SettingsSectionTitle({ title: $r('app.string.widget_edit_section_alias') });
          SettingsGroupedList() {
            DisplayModeOption({
              rowInset: SettingsLayout.cardInset,
              label: $r('app.string.settings_name_original'),
              subtitle: '',
              selected: !this.useAlias,
              showTopSeparator: false,
              onSelect: (): void => { this.setAlias(false); }
            });
            DisplayModeOption({
              rowInset: SettingsLayout.cardInset,
              label: $r('app.string.settings_name_alias'),
              subtitle: '',
              selected: this.useAlias,
              showTopSeparator: true,
              onSelect: (): void => { this.setAlias(true); }
            });
          }
          // 课程名称显示是全局偏好 (与 Android 一致), 在单个小组件编辑页里要写明作用范围
          SettingsFooter({ text: $r('app.string.pg_applies_all') });
        }
        .width('100%')

        if (this.isCompactFamily()) {
          Column() {
            SettingsSectionTitle({ title: $r('app.string.widget_edit_compact_title') });
            SettingsGroupedList() {
              DisplayModeOption({
                rowInset: SettingsLayout.cardInset,
                label: $r('app.string.widget_edit_compact_today_first'),
                subtitle: '',
                selected: this.compactTodayFirst,
                showTopSeparator: false,
                onSelect: (): void => { this.setCompact(true); }
              });
              DisplayModeOption({
                rowInset: SettingsLayout.cardInset,
                label: $r('app.string.widget_edit_compact_today_second'),
                subtitle: '',
                selected: !this.compactTodayFirst,
                showTopSeparator: true,
                onSelect: (): void => { this.setCompact(false); }
              });
            }
          }
          .width('100%')
        }

        if (!this.isGridFamily()) {
          Column() {
            SettingsSectionTitle({ title: $r('app.string.settings_widget_advanced') });
            SettingsGroupedList() {
              SettingToggleRow({
                rowInset: SettingsLayout.cardInset,
                label: $r('app.string.widget_scroll_dialog_title'),
                subtitle: $r('app.string.widget_edit_scroll_subtitle'),
                checked: this.scrollEnabled,
                showTopSeparator: false,
                onCheckedChange: (value: boolean): void => {
                  if (value) {
                    this.scrollEnabled = true;
                    this.showConfirmDialog = true;
                  } else {
                    this.setScroll(false);
                  }
                }
              });
            }
          }
          .width('100%')
        }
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

  @Builder
  ConfirmDialog() {
    if (this.showConfirmDialog) {
      Column() {
        if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
          // glass 壳 (WidgetEditScrollSection.kt:57-85): actions 在 confirm 槽 (kt:82),
          // text 尾 Spacer12+actions 仅 classic (kt:75-79)
          Column() {
            Column() {
              Text($r('app.string.widget_scroll_dialog_title'))
                .fontSize(dialogTitleFontSize(true))
                .lineHeight(dialogTitleLineHeight(true))
                .fontWeight(dialogTitleWeight(true))
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .margin({ bottom: dialogTitleGap(true) });
              Column({ space: 8 }) {
                Text($r('app.string.widget_scroll_dialog_body'))
                  .fontSize(dialogBodyFontSize(true))
                  .lineHeight(dialogBodyLineHeight(true))
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%');
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start);
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(dialogContentPadding(true));
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.widget_scroll_dialog_confirm')),
              onConfirm: (): void => { this.confirmScroll(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.widget_scroll_dialog_cancel')),
              onDismiss: (): void => { this.cancelScroll(); },
              isDark: this.isDark
            })
              .width('100%');
          }
          .width(dialogShellWidth(true))
          .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
          .backgroundColor(dialogShellBackground(true, this.isDark))
          .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
          .borderRadius(dialogShellRadius(true))
          .onClick((): void => {});
        } else {
          Column({ space: 16 }) {
            Text($r('app.string.widget_scroll_dialog_title'))
              .fontSize(dialogTitleFontSize(false))
              .lineHeight(dialogTitleLineHeight(false))
              .fontWeight(dialogTitleWeight(false))
              .fontColor(colors(this.isDark).onSurface);
            Text($r('app.string.widget_scroll_dialog_body'))
              .fontSize(14)
              .lineHeight(20)
              .fontColor(colors(this.isDark).onSurfaceVariant);
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.widget_scroll_dialog_confirm')),
              onConfirm: (): void => { this.confirmScroll(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.widget_scroll_dialog_cancel')),
              onDismiss: (): void => { this.cancelScroll(); },
              isDark: this.isDark
            }).margin({ top: 4 })
          }
          .padding(24)
          .borderRadius(28)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .width('100%')
          .constraintSize({ minWidth: 280, maxWidth: 560 })
          .alignItems(HorizontalAlign.Start)
          .onClick((): void => {})
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 24, right: 24 })
      .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .onClick((): void => { this.cancelScroll(); })
    }
  }

  // ═══ 取色器 — Android ColorPickerDialog(titleRes=widget_background_color_custom);
  // SV 面板 + 色相条沿用仓内 CustomThemeEditorPage 实现 ═══
  @Builder
  AppearanceColorPickerDialog() {
    if (this.showColorPicker) {
      Column() {
        if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
          // glass 壳 (WidgetEditAppearanceSection.kt:391-403 复用 ColorPickerDialog.kt:80-150):
          // actions 在 confirm 槽 (kt:148), text 尾不再渲染 (kt:145)
          Column() {
            Column() {
              Text($r('app.string.widget_background_color_custom'))
                .fontSize(dialogTitleFontSize(true))
                .lineHeight(dialogTitleLineHeight(true))
                .fontWeight(dialogTitleWeight(true))
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .margin({ bottom: dialogTitleGap(true) });
              Column({ space: 12 }) {
                this.AppearanceSVPanel();
                this.AppearanceHueSlider();
                Row() {
                  Row()
                    .width(40).height(40).borderRadius(20)
                    .backgroundColor(hsvToHex(this.pickerHue, this.pickerSaturation, this.pickerValue));
                  Text(hsvToArgbHex(this.pickerHue, this.pickerSaturation, this.pickerValue))
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .lineHeight(SleepyTypography.labelLarge.lineHeight)
                    .fontColor(colors(this.isDark).onSurfaceVariant)
                    .margin({ left: 12 });
                }
                .width('100%')
                .alignItems(VerticalAlign.Center);
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start);
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(dialogContentPadding(true));
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
              onConfirm: (): void => { this.confirmPicker(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.showColorPicker = false; },
              isDark: this.isDark
            })
              .width('100%');
          }
          .width(dialogShellWidth(true))
          .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
          .backgroundColor(dialogShellBackground(true, this.isDark))
          .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
          .borderRadius(dialogShellRadius(true))
          .onClick((): void => {});
        } else {
          Column() {
            // 弹层标题 22 常规 + TitlePadding 底16;
            // 壳 DialogPadding 24 四边 + TextPadding 水平24 (非 precision-pointer)
            Text($r('app.string.widget_background_color_custom'))
              .fontSize(dialogTitleFontSize(false))
              .lineHeight(dialogTitleLineHeight(false))
              .fontWeight(dialogTitleWeight(false))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .padding({ bottom: 16 });
            Column({ space: 12 }) {
              this.AppearanceSVPanel();
              this.AppearanceHueSlider();
              Row() {
                Row()
                  .width(40).height(40).borderRadius(20)
                  .backgroundColor(hsvToHex(this.pickerHue, this.pickerSaturation, this.pickerValue));
                Text(hsvToArgbHex(this.pickerHue, this.pickerSaturation, this.pickerValue))
                  .fontSize(SleepyTypography.labelLarge.fontSize)
                  .lineHeight(SleepyTypography.labelLarge.lineHeight)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .margin({ left: 12 });
              }
              .width('100%')
              .alignItems(VerticalAlign.Center);
              DialogActionButtons({
                confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
                onConfirm: (): void => { this.confirmPicker(); },
                dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
                onDismiss: (): void => { this.showColorPicker = false; },
                isDark: this.isDark
              })
            }
          }
          .padding(24)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .borderRadius(SleepyShapes.extraLarge)
          .width('84%')
          .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
          .onClick((): void => {});
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
      .padding({ left: 24, right: 24 })
      .justifyContent(FlexAlign.Center)
      .onClick((): void => { this.showColorPicker = false; });
    }
  }

  /** SV 面板 — 横=饱和度(0→1), 纵=明度(1→0), 背景=当前色相 */
  @Builder
  AppearanceSVPanel() {
    Column() {
      Canvas(this.svCanvasContext)
        .width('100%')
        .height(200)
        .onReady((): void => { this.createAppearanceSVCanvas(); })
        .onTouch((event: TouchEvent): void => {
          const touch = event.touches[0];
          if (touch && (event.type === TouchType.Down || event.type === TouchType.Move)) {
            const width: number = this.svCanvasContext.width;
            const height: number = this.svCanvasContext.height;
            if (width <= 0 || height <= 0) { return; }
            this.pickerSaturation = Math.max(0, Math.min(1, touch.x / width));
            this.pickerValue = Math.max(0, Math.min(1, 1 - touch.y / height));
            this.createAppearanceSVCanvas();
          }
        });
    }
    .width('100%')
    .height(200)
    .borderRadius(SleepyShapes.large)
    .clip(true);
  }

  private createAppearanceSVCanvas(): void {
    const context: CanvasRenderingContext2D = this.svCanvasContext;
    const w: number = context.width;
    const h: number = context.height;
    context.fillStyle = hsvToHex(this.pickerHue, 1.0, 1.0);
    context.fillRect(0, 0, w, h);
    const whiteGrad: CanvasGradient = context.createLinearGradient(0, 0, w, 0);
    whiteGrad.addColorStop(0, 'rgba(255, 255, 255, 1)');
    whiteGrad.addColorStop(1, 'rgba(255, 255, 255, 0)');
    context.fillStyle = whiteGrad;
    context.fillRect(0, 0, w, h);
    const blackGrad: CanvasGradient = context.createLinearGradient(0, 0, 0, h);
    blackGrad.addColorStop(0, 'rgba(0, 0, 0, 0)');
    blackGrad.addColorStop(1, 'rgba(0, 0, 0, 1)');
    context.fillStyle = blackGrad;
    context.fillRect(0, 0, w, h);
    const cx: number = this.pickerSaturation * w;
    const cy: number = (1 - this.pickerValue) * h;
    context.beginPath();
    context.arc(cx, cy, 10, 0, Math.PI * 2);
    context.fillStyle = '#FFFFFF';
    context.fill();
    context.beginPath();
    context.arc(cx, cy, 10, 0, Math.PI * 2);
    context.strokeStyle = 'rgba(0, 0, 0, 0.3)';
    context.lineWidth = 2;
    context.stroke();
  }

  /** 色相滑条 — Android HueSlider: height48 + 幽灵双描条 (ghostEpsilon 0.5) */
  @Builder
  AppearanceHueSlider() {
    Column() {
      Canvas(this.hueCanvasContext)
        .width('100%')
        .height('100%')
        .onReady((): void => { this.createAppearanceHueCanvas(); })
        .onTouch((event: TouchEvent): void => {
          const touch = event.touches[0];
          if (touch && (event.type === TouchType.Down || event.type === TouchType.Move)) {
            const width: number = this.hueCanvasContext.width;
            if (width <= 0) { return; }
            this.pickerHue = Math.max(0, Math.min(360, touch.x / width * 360));
            this.createAppearanceHueCanvas();
            this.createAppearanceSVCanvas();
          }
        });
    }
    .width('100%')
    .height(48)
  }

  private createAppearanceHueCanvas(): void {
    const context: CanvasRenderingContext2D = this.hueCanvasContext;
    const w: number = context.width;
    const h: number = context.height;
    const stops: string[] = [
      hsvToHex(0, 1, 1), hsvToHex(60, 1, 1), hsvToHex(120, 1, 1), hsvToHex(180, 1, 1),
      hsvToHex(240, 1, 1), hsvToHex(300, 1, 1), hsvToHex(360, 1, 1)
    ];
    const gradient: CanvasGradient = context.createLinearGradient(0, 0, w, 0);
    for (let i = 0; i < stops.length; i++) {
      gradient.addColorStop(i / (stops.length - 1), stops[i]);
    }
    context.fillStyle = gradient;
    context.fillRect(0, 0, w, h);
    const cx: number = (this.pickerHue / 360) * w;
    const cy: number = h / 2;
    context.beginPath();
    context.arc(cx, cy, 10, 0, Math.PI * 2);
    context.fillStyle = '#FFFFFF';
    context.fill();
    context.beginPath();
    context.arc(cx, cy, 8, 0, Math.PI * 2);
    context.fillStyle = hsvToHex(this.pickerHue, 1, 1);
    context.fill();
    // 幽灵双描条 — Android singleSliderGhostVisible(hue, initialHue, 0.5)
    if (Number.isFinite(this.pickerHue) && Number.isFinite(this.pickerHueBaseline)
      && Math.abs(this.pickerHue - this.pickerHueBaseline) > 0.5) {
      const bx: number = (Math.max(0, Math.min(360, this.pickerHueBaseline)) / 360) * w;
      const coreW: number = 2;
      const strokeW: number = 1;
      context.fillStyle = 'rgba(0, 0, 0, 0.85)';
      context.fillRect(bx - coreW / 2 - strokeW, 0, coreW + 2 * strokeW, h);
      context.fillStyle = 'rgba(255, 255, 255, 0.95)';
      context.fillRect(bx - coreW / 2, 0, coreW, h);
    }
  }

}

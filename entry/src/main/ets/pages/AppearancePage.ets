/**
 * AppearancePage — 外观与显示
 * 完整翻译 AppearanceScreen.kt (411L)
 * 保留: 分组① 主题色彩(跟随系统 + 5 预设 + 自定义主题卡 + 新建卡) + 分组② 课程配色(三档 + 色相滑条 + 试算预览 + 重排) + 分组③ 课程显示(时间显示/星期/日期) + 分组④ 小组件(指路到小组件设置页)
 * 平台差异: themeMode(浅色/深色/跟随系统)三态已按 Android 对齐 (theme_mode 键 + mediaquery
 *           系统深浅信号, MainPage 监听联动); 跟随系统配色(Material You 动态取色)为 Android 专有, HarmonyOS 无对应, themeKey='system' 回退默认色。
 *           Android 的自定义主题编辑器是本页内的 overlay; 本移植把它做成独立页面
 *           pages/CustomThemeEditorPage(路由跳转), 网格卡的语义与 Android 一致。
 * 小组件开关归属: Android 的 AppearanceScreen 里没有小组件板块 ——
 *           widget_colorless / widget_separator / vert_punct_replace 三项都在
 *           WidgetSettingsScreen(全局外观 + 高级选项)。本移植原先把它们错放在本页,
 *           已移回小组件设置页, 本页只留一条指路, 与 Android 的页面归属一致。
 */
import { router, promptAction } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { ALL_PRESETS, ThemePreset, KEY_SYSTEM } from '../theme/ThemePresets';
import { SleepyThemeContext, SleepyTypography, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { WakeUpColorScheme } from '../theme/ColorScheme';
import { DateUtils } from '../utils/DateUtils';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import {
  CUSTOM_KEY_PREFIX, CustomTheme, deriveCustomScheme, loadCustomThemes
} from '../utils/CustomTheme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseEntity } from '../model/ScheduleData';
import { GLOBAL_TABLE_KEY } from '../model/CourseColorData';
import * as CourseColorUtil from '../utils/CourseColorUtil';
import { hsvToHex } from '../utils/CustomTheme';
import {
  getCourseColorMode, setCourseColorMode, getCourseColorSeedHue, setCourseColorSeedHue,
  isCourseColorless, setCourseColorless,
  STORAGE_KEY_COURSE_COLOR_MODE, STORAGE_KEY_COURSE_COLOR_SEED, STORAGE_KEY_COURSE_COLORLESS,
  getThemeMode, setThemeMode, isDarkMode, getSystemDarkSnapshot,
  THEME_MODE_SYSTEM, THEME_MODE_LIGHT, THEME_MODE_DARK, isNavDock, setNavDock
} from '../utils/AppPrefs';
import { SegmentedSwitcher } from '../components/NavigationComponents';
import { SectionHeader, DisplayModeOption, SettingToggleRow, SettingsFlatCard } from '../components/SettingsCards';
import { SettingsLayout, SettingsSectionTitle } from '../components/SettingsLayout';
import { DockThemeSelector } from '../components/DockThemeSelector';
import { DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';

/** 预览课组 — gid + 课名 (对齐 Android AppearanceScreen 的 PreviewCourseGroup) */
interface PreviewGroup {
  gid: string;
  name: string;
}

@Entry
@Component
struct AppearancePage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageLink(STORAGE_KEY_THEME) currentThemeKey: string = 'default';
  @State displayMode: string = 'node';
  @State showDate: boolean = false;
  @State visibleDays: Set<number> = new Set([1, 2, 3, 4, 5, 6, 7]);
  /** 深浅三态 — 对齐 Android AppearanceScreen themeMode (system/light/dark) */
  @State themeMode: string = THEME_MODE_SYSTEM;
  /** 底栏形态 — nav_dock 偏好 (false=贴底通栏, true=悬浮药丸 Dock) */
  @State navDock: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = 'classic';
  /** 已保存的自定义主题 — 对齐 Android 的 customThemes 列表 */
  @State customThemes: CustomTheme[] = [];
  /** 内容区滚动偏移 — 驱动 SleepySubpageScaffold 顶栏滚动变色 (对应 Android nestedScroll 接线) */
  @State scrollY: number = 0;
  /** 内容区 Scroller — 在 onDidScroll 中回填 scrollY, 对齐已迁移子页惯例 */
  private scroller: Scroller = new Scroller();

  // ── 课程配色三档 (spec §5) — 对齐 Android AppearanceScreen 的 CourseColorSection ──
  @StorageProp(STORAGE_KEY_COURSE_COLOR_MODE) courseColorMode: number = 0;
  @StorageProp(STORAGE_KEY_COURSE_COLOR_SEED) courseColorSeed: number = -1;
  @StorageProp(STORAGE_KEY_COURSE_COLORLESS) courseColorless: boolean = false;
  /** 滑条本地值 — 拖动只动本地, 松手才提交 (对齐 Android onValueChangeFinished) */
  @State sliderHue: number = 0;
  /** Android hueBaseline = CUSTOM 编辑区首次进组合时刻的 seed.coerceAtLeast(0) */
  @State hueBaseline: number = 0;
  @State hueBarWidth: number = 0;
  /** 预览用课组 (gid → 课名) — 取默认课表前 5 个不同组 */
  @State previewGroups: PreviewGroup[] = [];
  /** 持久色相快照 — 预览与渲染同源 (对齐 Android CourseHueStore.hueMapFlow) */
  @State persistedHues: Map<string, number> = new Map<string, number>();

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    this.themeMode = AppPrefs.getThemeMode();
    this.navDock = AppPrefs.isNavDock();
    this.currentThemeKey = AppPrefs.getThemeKey();
    SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
    this.displayMode = AppPrefs.getDisplayMode();
    this.showDate = AppPrefs.isShowDate();
    this.visibleDays = AppPrefs.getVisibleDays();
    this.customThemes = loadCustomThemes(getContext(this));
    // 课程配色三档初值 (Android: courseColorModeFlow / courseColorSeedHueFlow 的初值)
    this.courseColorMode = getCourseColorMode(getContext(this));
    this.courseColorSeed = getCourseColorSeedHue(getContext(this));
    this.courseColorless = isCourseColorless(getContext(this));
    this.sliderHue = this.courseColorSeed >= 0 ? this.courseColorSeed : 0;
    this.hueBaseline = Math.max(0, this.courseColorSeed);
    await this.loadPreviewGroups();
    await this.refreshPersistedHues();
  }

  /**
   * 从自定义主题编辑器返回时刷新列表与当前主题键 — 对齐 Android 的
   * customListVersion++ (编辑器保存/删除后网格列表重建)。
   * ArkUI 的页面再次显示会触发本回调(与 PeriodTablesPage 同款做法)。
   */
  onPageShow(): void {
    try {
      this.customThemes = loadCustomThemes(getContext(this));
      const key: string = AppPrefs.getThemeKey();
      if (key !== this.currentThemeKey) {
        this.currentThemeKey = key;
        SleepyThemeContext.fromPrefs(this.isDark, key);
        // 主题键在别处被改掉 (自定义主题编辑器保存/删除回落) → 同样走换主题重排
        // (对齐 Android LaunchedEffect(currentKey): 主题键一变就重算)
        this.recalcOnThemeChange();
      }
    } catch (e) {
      console.error('AppearancePage: onPageShow failed', e);
    }
  }

  /** 本地化星期名 — day_names 数组资源, 对齐 Android DateUtils.localizedDay */
  private localDayName(day: number): string {
    if (day < 1 || day > 7) {
      return '';
    }
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    return names[day - 1];
  }

  /** 刷新桌面卡片 — 失败只记日志: 外观本身已保存, 页面后续步骤不能因此中断 */
  private async refreshWidgets(): Promise<void> {
    try {
      await WidgetUpdater.refreshAll();
    } catch (e) {
      console.error('AppearancePage: refreshAll failed', e instanceof Error ? e.message : String(e));
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // 课程配色三档 (spec §5)
  // ═══════════════════════════════════════════════════════════════

  /**
   * 加载预览课组 — 对齐 Android AppearanceScreen 的 previewCourseGroups:
   * 默认课表前 5 个不同组 (gid → 课名); 空课表用占位名。
   */
  private async loadPreviewGroups(): Promise<void> {
    const groups: PreviewGroup[] = [];
    try {
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      const repo: ScheduleRepository = new ScheduleRepository(db);
      const table = await repo.getDefaultTable();
      const courses: CourseEntity[] = table !== null
        ? await repo.getCourses(table.id)
        : await repo.getAllCourses();
      const sorted: CourseEntity[] = courses.slice().sort((a: CourseEntity, b: CourseEntity): number => a.id - b.id);
      const seen: Set<string> = new Set<string>();
      for (const c of sorted) {
        if (c.groupId.trim().length === 0 || seen.has(c.groupId)) continue;
        seen.add(c.groupId);
        groups.push({ gid: c.groupId, name: c.courseName });
        if (groups.length >= 5) break;
      }
    } catch (e) {
      console.error('AppearancePage: loadPreviewGroups failed', e);
    }
    this.previewGroups = groups;
  }

  /** 读持久色相快照 — 对齐 Android CourseHueStore.hueMapFlow */
  private async refreshPersistedHues(): Promise<void> {
    try {
      const db: SleepyDatabase | null = SleepyDatabase.getInstance();
      if (db === null) {
        this.persistedHues = new Map<string, number>();
        return;
      }
      const map: Map<string, number> = await db.courseColorDao.getHueMap(GLOBAL_TABLE_KEY);
      this.persistedHues = map;
      CourseColorUtil.CourseHueStore.setHueMap(map);
    } catch (e) {
      console.error('AppearancePage: refreshPersistedHues failed', e);
      this.persistedHues = new Map<string, number>();
    }
  }

  /** 当前 anchor — 主题 primary 或用户种子色的色相; null = CLASSIC (不派生) */
  private currentAnchor(): number | null {
    const primary: string = colors(this.isDark).primary;
    return CourseColorUtil.resolveAnchorFromTheme(primary, this.courseColorMode, this.courseColorSeed);
  }

  /**
   * 全表重算 — 对齐 Android CourseColorWriteGlue.recalcAll:
   * 以 anchor 对全部 groupId 重新编排 hue 并 REPLACE 落库。
   * 返回重算组数 (0 = 表已一致或 CLASSIC 档零写)。
   */
  private async recalcAllCourses(): Promise<number> {
    try {
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      const repo: ScheduleRepository = new ScheduleRepository(db);
      const all: CourseEntity[] = await repo.getAllCourses();
      const gids: string[] = [];
      const seen: Set<string> = new Set<string>();
      const sorted: CourseEntity[] = all.slice().sort((a: CourseEntity, b: CourseEntity): number => a.id - b.id);
      for (const c of sorted) {
        if (c.groupId.trim().length === 0 || seen.has(c.groupId)) continue;
        seen.add(c.groupId);
        gids.push(c.groupId);
      }
      const anchor: number | null = this.currentAnchor();
      const n: number = await repo.recalcCourseColors(anchor, gids);
      await this.refreshPersistedHues();
      return n;
    } catch (e) {
      console.error('AppearancePage: recalcAllCourses failed', e);
      return 0;
    }
  }

  /**
   * 切档 — 对齐 Android AppearanceScreen 的 onModeChange:
   *   进 CUSTOM 且种子未初始化 → 播种为当前主题 anchor (滑条起点即所见);
   *   写档位 → 全表重排 (spec §2.3 时机1) → 刷新小组件。
   */
  private async onCourseColorModeChange(newMode: number): Promise<void> {
    // 进入任一配色档 → 关闭「统一底色」(Android: onModeChange 里 colorless=false)
    this.courseColorless = false;
    setCourseColorless(getContext(this), false);
    if (newMode !== this.courseColorMode) {
      if (newMode === CourseColorUtil.COURSE_COLOR_MODE_CUSTOM &&
        this.courseColorSeed === CourseColorUtil.COURSE_COLOR_SEED_UNSET) {
        // hueOf(primary) 与 FOLLOW_THEME anchor 同一解析函数 → 滑条起点=所见主题色
        const hue: number = CourseColorUtil.hueOfHex(colors(this.isDark).primary);
        this.courseColorSeed = hue;
        this.sliderHue = hue;
        this.hueBaseline = Math.max(0, hue);
        setCourseColorSeedHue(getContext(this), hue);
      }
      this.courseColorMode = newMode;
      setCourseColorMode(getContext(this), newMode);
      await this.recalcAllCourses();   // spec §2.3 时机1: 切档重排
      this.refreshWidgets();
    }
  }

  /** 统一底色 — 对齐 Android 的 onColorlessSelect */
  private onCourseColorlessSelect(): void {
    this.courseColorless = true;
    setCourseColorless(getContext(this), true);
  }

  /**
   * 种子色相提交 (松手) — 对齐 Android 的 onSeedCommit:
   * 写种子 → 全表重排 (spec §2.3 时机3) → 刷新小组件。
   */
  private async onSeedCommit(hue: number): Promise<void> {
    const accepted: number = Math.round(hue);
    this.sliderHue = accepted;
    this.courseColorSeed = accepted;
    setCourseColorSeedHue(getContext(this), accepted);
    await this.recalcAllCourses();     // spec §2.3 时机3: 种子变化重排
    this.refreshWidgets();
  }

  /** 手动重排 — 对齐 Android 的 onRecalc (spec §2.3 时机6), Toast 报真实重算组数 */
  private async onRecalc(): Promise<void> {
    const n: number = await this.recalcAllCourses();
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.course_color_recalc_done').id, n) });
    this.refreshWidgets();
  }

  /**
   * 预览色相 — 对齐 Android CourseColorSection 的 hues 计算:
   * 有持久记录 → 直读 (所见即主页所得);
   * 无记录 → 试算 (planHuesForGroups / stableHue), 不依赖 DB 写成功。
   */
  private previewHue(gid: string): number {
    const persisted: number | undefined = this.persistedHues.get(gid);
    if (persisted !== undefined) return persisted;
    const anchor: number | null = this.currentAnchor();
    if (anchor === null) return CourseColorUtil.stableHue(gid);
    const plan: Map<string, number> = CourseColorUtil.planHuesForGroups(anchor, [], this.previewGids());
    const planned: number | undefined = plan.get(gid);
    return planned !== undefined ? planned : CourseColorUtil.stableHue(gid);
  }

  /** 预览课组 id 列表 (空课表时用占位串) */
  private previewGids(): string[] {
    if (this.previewGroups.length > 0) {
      return this.previewGroups.map((g: PreviewGroup): string => g.gid);
    }
    return ['preview-1', 'preview-2', 'preview-3', 'preview-4', 'preview-5'];
  }

  /** 预览课名 (空课表时用占位串「示例」) */
  private previewName(index: number): string {
    if (this.previewGroups.length > 0) return this.previewGroups[index].name;
    return getContext(this).resourceManager.getStringSync($r('app.string.pg_sample_course'));
  }

  /** 预览底色 — 无色板时返回中性底 */
  private previewBg(gid: string): string {
    if (this.courseColorless) return colors(this.isDark).secondaryContainer;
    const hue: number = this.previewHue(gid);
    const s: number = this.isDark ? CourseColorUtil.S_DARK : CourseColorUtil.S_LIGHT;
    const l: number = this.isDark ? CourseColorUtil.L_DARK : CourseColorUtil.L_LIGHT;
    return CourseColorUtil.hslToHex(hue, s, l);
  }

  /** 预览文字色 — 按背景亮度自适应 (决策 D5-13) */
  private previewFg(bg: string): string {
    return CourseColorUtil.textColorOnHex(bg, this.isDark, colors(this.isDark).onSurface);
  }

  /**
   * 深浅三态选择 — 对齐 Android AppearanceScreen.kt:193-201 onSelect:
   * setThemeMode + applyTheme(重算有效深浅) + refreshWidgets +
   * FOLLOW_THEME 档重排 (recalcOnThemeChange 内部分档自检)。
   */
  private onThemeModeSelect(index: number): void {
    const modes: string[] = [THEME_MODE_SYSTEM, THEME_MODE_LIGHT, THEME_MODE_DARK];
    const mode: string = modes[index];
    if (mode === this.themeMode) {
      return;
    }
    this.themeMode = mode;
    setThemeMode(getContext(this), mode);
    this.isDark = isDarkMode(getContext(this), getSystemDarkSnapshot(getContext(this)));
    SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
    this.refreshWidgets();
    this.recalcOnThemeChange();
  }

  /** 深浅三态 → 分段下标 (system=0 / light=1 / dark=2, 对齐 Android options 顺序) */
  private themeModeIndex(): number {
    if (this.themeMode === THEME_MODE_LIGHT) {
      return 1;
    }
    if (this.themeMode === THEME_MODE_DARK) {
      return 2;
    }
    return 0;
  }

  /** 底栏形态切换 — 对齐 Android AppearanceScreen.kt:268-274 onSelect → AppPrefs.setNavDock */
  private onNavStyleSelect(index: number): void {
    const on: boolean = index === 1;
    if (on === this.navDock) {
      return;
    }
    this.navDock = on;
    setNavDock(getContext(this), on);
  }

  private setThemeKey(key: string): void {
    this.currentThemeKey = key;
    AppPrefs.setThemeKey(key);
    SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
    this.refreshWidgets();
    // spec §2.3 时机2「FOLLOW_THEME 下换主题 → 重排课表色」:
    // anchor = 主题 primary 的色相, 换主题即换 anchor → 表与新课补色必须同 anchor。
    // CUSTOM 档 anchor=种子(与主题无关), 不重算; CLASSIC 档重算内部自检零写。
    this.recalcOnThemeChange();
  }

  /**
   * 主题/深浅切换后的重排钩子 — 对齐 Android AppearanceScreen 的
   * LaunchedEffect(currentKey) + themeMode 切换分支。
   *
   * 只有 FOLLOW_THEME 档需要重排: 其 anchor 是主题 primary 的色相。
   * 深浅切换同样会改 primary 色相 (预设深浅 primary 不同), 一并重排。
   */
  private async recalcOnThemeChange(): Promise<void> {
    if (this.courseColorMode !== CourseColorUtil.COURSE_COLOR_MODE_FOLLOW_THEME) return;
    await this.recalcAllCourses();
    this.refreshWidgets();
  }

  private setDisplayMode(mode: string): void {
    this.displayMode = mode;
    AppPrefs.setDisplayMode(mode);
    this.refreshWidgets();
  }

  /** 打开自定义主题编辑器 — 新建(editingId 为空)或微调(带 editingId) */
  private openCustomThemeEditor(editingId: string): void {
    router.pushUrl({
      url: 'pages/CustomThemeEditorPage',
      params: {
        editingId: editingId,
        nextNumber: this.customThemes.length + 1
      }
    });
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.mine_appearance'),
        onBack: (): void => { router.back(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.PageBody(); }
      })
    }
    .width('100%').height('100%');
  }

  @Builder
  PageBody() {
      Scroll(this.scroller) {
        Column({ space: SettingsLayout.cardGap }) {
          // ── 外观 — Android settingsSection(theme_appearance, first=true): 标题 + 深浅 SegmentedSwitcher, 无卡片底 ──
          Column() {
            SettingsSectionTitle({ title: $r('app.string.theme_appearance') });
            SegmentedSwitcher({
              labels: [
                getContext(this).resourceManager.getStringByNameSync('theme_mode_system'),
                getContext(this).resourceManager.getStringByNameSync('theme_mode_light'),
                getContext(this).resourceManager.getStringByNameSync('theme_mode_dark')
              ],
              selectedIndex: this.themeModeIndex(),
              isDark: this.isDark,
              onSelect: (index: number): void => { this.onThemeModeSelect(index); }
            })
              .width('100%');
          }
          .width('100%');

          // ── 主题色彩 — Android settingsSection(appearance_section_theme) 内含 SystemThemeCard ──
          Column() {
            SettingsSectionTitle({ title: $r('app.string.appearance_section_theme') });
            this.SystemThemeCard();
          }
          .width('100%')
          .padding({ top: SettingsLayout.sectionGap - SettingsLayout.cardGap });

          // 主题网格 — 对齐 Android AppearanceScreen 的 ThemeGridCell 混排顺序:
          //   5 套预设卡 → 自定义主题卡 → 新建卡(加号永远排在整个网格末尾)
          Grid() {
            ForEach(ALL_PRESETS, (p: ThemePreset) => {
              GridItem() {
                this.PresetThemeCard(p);
              };
            }, (p: ThemePreset) => p.key);

            ForEach(this.customThemes, (t: CustomTheme) => {
              GridItem() {
                this.CustomThemeCard(t);
              };
            }, (t: CustomTheme) => JSON.stringify(t));

            GridItem() {
              this.NewThemeCard();
            };
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(SettingsLayout.cardGap)
          .rowsGap(SettingsLayout.cardGap);

          // ── 底部导航 — Android settingsSection(settings_appearance_navigation) 内含 SettingsFlatCard(底栏样式, 贴底/悬浮) ──
          Column() {
            SettingsSectionTitle({ title: $r('app.string.settings_appearance_navigation') });
            SettingsFlatCard({
              title: $r('app.string.settings_nav_style'),
              options: [
                getContext(this).resourceManager.getStringByNameSync('settings_nav_style_docked'),
                getContext(this).resourceManager.getStringByNameSync('settings_nav_style_floating')
              ],
              selectedKey: this.navDock ? 1 : 0,
              onSelect: (index: number): void => { this.onNavStyleSelect(index); }
            });
          }
          .width('100%')
          .padding({ top: SettingsLayout.sectionGap - SettingsLayout.cardGap });

          // ── 底栏材质 — Android non-Glasmio item 分支 ──
          DockThemeSelector();

          Column() {
            SettingsSectionTitle({ title: $r('app.string.appearance_section_course_color') });
            this.CourseColorSection();
          }
          .width('100%')
          .padding({ top: SettingsLayout.sectionGap - SettingsLayout.cardGap });
        }
        .width('100%')
        .padding({ left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, top: SettingsLayout.pageInset, bottom: SettingsLayout.pageInset });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1).scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
  }

  @Builder SystemThemeCard() {
    Row() {
      Row() {
        Image($r('app.media.ic_auto_awesome')).width(28).height(28).fillColor(colors(this.isDark).onPrimaryContainer);
      }.width(56).height(56).borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 16)
       .backgroundColor(colors(this.isDark).primaryContainer)
       .justifyContent(FlexAlign.Center);
      Column() {
        // 行文本 — Android SettingsLayout.kt:29 itemStyle = bodyMedium(14sp)
        Text($r('app.string.theme_system')).fontSize(SleepyTypography.titleMedium.fontSize)
          .lineHeight(SleepyTypography.titleMedium.lineHeight)
          .fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface);
        Text($r('app.string.theme_system_desc')).fontSize(SleepyTypography.bodySmall.fontSize)
          .lineHeight(SleepyTypography.bodySmall.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }.layoutWeight(1).margin({ left: 16 }).alignItems(HorizontalAlign.Start);
      if (this.currentThemeKey === KEY_SYSTEM) {
        // Path 命令按像素解释, viewPort 也要写 px (不写单位是 vp), 才会随尺寸缩放
        Shape() {
          Path().commands('M9.0 16.17 L4.83 12.0 L3.41 13.41 L9.0 19.0 L21.0 7.0 L19.59 5.59 Z');
        }
        .viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
        .width(24).height(24)
        .fill(colors(this.isDark).primary)
        .accessibilityText($r('app.string.selected'));
      }
    }
    .width('100%').padding(16).borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 16)
    .backgroundColor(this.currentThemeKey === KEY_SYSTEM
      ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
    .onClick(() => { this.setThemeKey(KEY_SYSTEM); });
  }

  @Builder PresetThemeCard(p: ThemePreset) {
    Column() {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          // Android scheme = if (background.red < 0.5) preset.light else preset.dark — 按当前深浅取板
          Row().width(28).height(28).borderRadius(8).backgroundColor(this.isDark ? p.dark.primary : p.light.primary);
          Row().width(28).height(28).borderRadius(8).backgroundColor(this.isDark ? p.dark.secondary : p.light.secondary);
          Row().width(28).height(28).borderRadius(8).backgroundColor(this.isDark ? p.dark.tertiary : p.light.tertiary);
        }.layoutWeight(1);
        // Android defaultMinSize(48) 与右侧 touchTarget 占位：未选中的预设卡不改变行高。
        Row().width(48).height(48);
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center);
      Row() {
        Text(p.displayName).fontSize(SleepyTypography.titleSmall.fontSize)
          .lineHeight(SleepyTypography.titleSmall.lineHeight)
          .fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
        Row() {
          if (this.currentThemeKey === p.key) {
            Shape() {
              Path().commands('M7.5 13.48 L4.03 10.0 L2.84 11.18 L7.5 15.83 L17.5 5.83 L16.32 4.66 Z');
            }
            .viewPort({ x: 0, y: 0, width: '20px', height: '20px' })
            .width(20).height(20)
            .fill(colors(this.isDark).primary)
            .accessibilityText($r('app.string.selected'));
          }
        }
        .width(20).height(20).justifyContent(FlexAlign.Center);
      }.width('100%').margin({ top: 12 });
    }
    .width('100%').padding(16).borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 16)
    .backgroundColor(this.currentThemeKey === p.key
      ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
    .onClick(() => { this.setThemeKey(p.key); });
  }

  /**
   * 自定义主题卡 — 与 PresetThemeCard 同构(三色板 + 名称 + 选中对勾),
   * 色板按当前深浅模式由 CustomSchemeDeriver 派生(对齐 Android CustomThemeCard)。
   * 编辑图标贴在色板行右端(对齐 Android 2026-09-13 用户定稿的图标位置)。
   */
  @Builder CustomThemeCard(theme: CustomTheme) {
    Column() {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          Row().width(28).height(28).borderRadius(8).backgroundColor(this.customSchemeOf(theme).primary);
          Row().width(28).height(28).borderRadius(8).backgroundColor(this.customSchemeOf(theme).secondary);
          Row().width(28).height(28).borderRadius(8).backgroundColor(this.customSchemeOf(theme).tertiary);
        }.layoutWeight(1);

        // 编辑入口 — 微调既有主题(Android: onEdit)
        Row() {
          Image($r('app.media.ic_edit'))
            .width(18).height(18).fillColor(colors(this.isDark).onSurfaceVariant)
            .accessibilityText($r('app.string.theme_custom_edit'));
        }
        .width(48).height(48).borderRadius(24)
         .backgroundColor(colors(this.isDark).surfaceContainerHighest)
         .justifyContent(FlexAlign.Center)
         .onClick(() => { this.openCustomThemeEditor(theme.id); });
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center);

      Row() {
        Text(theme.name.trim().length > 0 ? theme.name : $r('app.string.theme_new'))
          .fontSize(SleepyTypography.titleSmall.fontSize)
          .lineHeight(SleepyTypography.titleSmall.lineHeight)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);
        Row() {
          if (this.currentThemeKey === `${CUSTOM_KEY_PREFIX}${theme.id}`) {
            Shape() {
              Path().commands('M7.5 13.48 L4.03 10.0 L2.84 11.18 L7.5 15.83 L17.5 5.83 L16.32 4.66 Z');
            }
            .viewPort({ x: 0, y: 0, width: '20px', height: '20px' })
            .width(20).height(20)
            .fill(colors(this.isDark).primary)
            .accessibilityText($r('app.string.selected'));
          }
        }
        .width(20).height(20).justifyContent(FlexAlign.Center);
      }.width('100%').margin({ top: 12 });
    }
    .width('100%').padding(16).borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : 16)
    .backgroundColor(this.currentThemeKey === `${CUSTOM_KEY_PREFIX}${theme.id}`
      ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
    .onClick(() => { this.setThemeKey(`${CUSTOM_KEY_PREFIX}${theme.id}`); });
  }

  /** 自定义主题按当前深浅派生的色板 — 对齐 Android CustomSchemeDeriver.derive */
  private customSchemeOf(theme: CustomTheme): WakeUpColorScheme {
    return deriveCustomScheme(theme, this.isDark);
  }

  /**
   * 「新建主题」入口 — 对齐 Android NewThemeCard: 裸虚线圆圈 + 加号,
   * 无卡片无背景无文字, 只占一个网格单元。
   */
  @Builder NewThemeCard() {
    Row() {
      Stack({ alignContent: Alignment.Center }) {
        // Android DashedCircleWithPlus: Canvas 圆环 stroke 1.5, dash [6,5], radius=(40−1.5)/2
        Circle()
          .width(38.5).height(38.5)
          .fill(Color.Transparent)
          .stroke(colors(this.isDark).onSurface)
          .strokeWidth(1.5)
          .strokeDashArray([6, 5]);
        Image($r('app.media.ic_add'))
          .width(20).height(20).fillColor(colors(this.isDark).onSurface)
          .accessibilityText($r('app.string.theme_new'));
      }
      .width(40).height(40);
    }
    .width('100%').height(112)
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.openCustomThemeEditor(''); });
  }

  /**
   * 课程配色区 — 完整翻译 Android `CourseColorSection` (AppearanceScreen.kt:606)。
   *
   * 四选一: 统一底色 / 不跟随主题 / 跟随主题 / 自定义(种子色相)。
   * 自定义档显示色相滑条 (拖动只动本地值, 松手才提交 → 一次拖动只重算一次)。
   * 底部是试算预览 (走纯函数, 不依赖 DB 写成功 — 预览即所得) + 手动重排按钮。
   */
  @Builder
  CourseColorSection() {
    Column({ space: 4 }) {
      // ── 四档选择 (Android: SegmentedSwitcher 4 选项) ──
      // Android SegmentedSwitcher(containerColor = surfaceContainerHighest) — 弹簧 thumb + 逐字扫色,
      // 替换旧手搓 if(sel) 选中盒 Row (2026-10-20 用户裁定: 全 app 同款轨道式分段)
      SegmentedSwitcher({
        labels: [
          getContext(this).resourceManager.getStringByNameSync('course_color_uniform'),
          getContext(this).resourceManager.getStringByNameSync('course_color_classic'),
          getContext(this).resourceManager.getStringByNameSync('course_color_follow_theme'),
          getContext(this).resourceManager.getStringByNameSync('course_color_custom_seed')
        ],
        selectedIndex: this.courseColorSegmentIndex(),
        isDark: this.isDark,
        containerHighest: true,
        onSelect: (index: number): void => {
          if (index === 0) {
            this.onCourseColorlessSelect();
          } else if (index === 1) {
            this.onCourseColorModeChange(CourseColorUtil.COURSE_COLOR_MODE_CLASSIC);
          } else if (index === 2) {
            this.onCourseColorModeChange(CourseColorUtil.COURSE_COLOR_MODE_FOLLOW_THEME);
          } else {
            this.onCourseColorModeChange(CourseColorUtil.COURSE_COLOR_MODE_CUSTOM);
          }
        }
      });

      // ── 色相滑条 (仅 CUSTOM 档) ──
      if (!this.courseColorless && this.courseColorMode === CourseColorUtil.COURSE_COLOR_MODE_CUSTOM) {
        Row() {
        Text($r('app.string.course_color_seed_label'))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .lineHeight(SleepyTypography.bodySmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .layoutWeight(1);
          Text(`${Math.round(this.sliderHue)}°`)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .lineHeight(SleepyTypography.bodySmall.lineHeight)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSurface);
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 8 });

        this.HueSpectrumBar();
      }

      // ── 试算预览 (Android: course_color_preview) ──
        Text($r('app.string.course_color_preview'))
        .fontSize(SleepyTypography.labelMedium.fontSize)
        .lineHeight(SleepyTypography.labelMedium.lineHeight)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%')
        .margin({ top: 4 });

      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.previewGids(), (gid: string, index: number) => {
            Text(this.previewName(index))
              .fontSize(11)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor(this.previewFg(this.previewBg(gid)))
              .backgroundColor(this.previewBg(gid))
              .borderRadius(8)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 });
          }, (gid: string) => `preview-${gid}`);
        }
      }
      .align(Alignment.TopStart)
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off);

      // ── 手动重排 (Android: course_color_recalc) ──
      if (!this.courseColorless) {
        Row() {
          Text($r('app.string.course_color_recalc'))
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .lineHeight(SleepyTypography.labelLarge.lineHeight)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSecondaryContainer);
        }
        .width('100%')
        // FilledTonalButton 默认 ButtonDefaults.MinHeight = 40 (ButtonSmallTokens, javap 实测)
        .height(40)
        .margin({ top: 8 })
        .borderRadius(16)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(colors(this.isDark).secondaryContainer)
        .onClick(() => { this.onRecalc(); });
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }

  /** 四档分段索引 — colorless 优先, 否则按 mode (Android selected = if (colorless) null else mode) */
  private courseColorSegmentIndex(): number {
    if (this.courseColorless) {
      return 0;
    }
    if (this.courseColorMode === CourseColorUtil.COURSE_COLOR_MODE_CLASSIC) {
      return 1;
    }
    if (this.courseColorMode === CourseColorUtil.COURSE_COLOR_MODE_FOLLOW_THEME) {
      return 2;
    }
    return 3;
  }

  /**
   * 彩虹色相条 — Android AppearanceScreen 共享 HueSlider(ColorPickerDialog.kt:226):
   * HSV 7 档渐变(非 HSL), height48 无 clip 无圆角, 指示器白 r10px + 当前色相 r8px,
   * 幽灵基线双描条(黑@0.85 宽 2vp+2×1vp + 白@0.95 宽 2vp 满高)。
   * 非 glass: onHueChange/Commit 均 roundToInt。
   */
  @Builder
  HueSpectrumBar() {
    Row() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 90,
          colors: [
            [hsvToHex(0, 1, 1), 0],
            [hsvToHex(60, 1, 1), 0.1667],
            [hsvToHex(120, 1, 1), 0.3333],
            [hsvToHex(180, 1, 1), 0.5],
            [hsvToHex(240, 1, 1), 0.6667],
            [hsvToHex(300, 1, 1), 0.8333],
            [hsvToHex(360, 1, 1), 1]
          ]
        });
      // 幽灵双描条 — singleSliderGhostVisible(hue, baseline, 0.5)
      if (Math.abs(this.sliderHue - this.hueBaseline) > 0.5 && this.hueBarWidth > 0) {
        Column()
          .width(4)
          .height('100%')
          .backgroundColor('rgba(0, 0, 0, 0.85)')
          .position({ x: this.ghostX() - 2 });
        Column()
          .width(2)
          .height('100%')
          .backgroundColor('rgba(255, 255, 255, 0.95)')
          .position({ x: this.ghostX() - 1 });
      }
      // 指示器 — 白 r10px 外圈 + 当前色相 r8px 内圈 (px 半径, 非 vp)
      Row() {
        Row()
          .width(px2vp(16))
          .height(px2vp(16))
          .borderRadius(px2vp(8))
          .backgroundColor(hsvToHex(this.sliderHue, 1, 1));
      }
      .width(px2vp(20))
      .height(px2vp(20))
      .borderRadius(px2vp(10))
      .backgroundColor('#FFFFFFFF')
      .justifyContent(FlexAlign.Center)
      .position({ x: (this.sliderHue / 360) * this.hueBarWidth - px2vp(10) });
    }
    .layoutWeight(1)
    .height(48)
    .onAreaChange((_old: Area, current: Area) => {
      this.hueBarWidth = Number(current.width);
    })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Cancel) {
        // 外层滚动接管手势时收不到抬手, 以最后一次色相为准提交
        this.onSeedCommit(this.sliderHue);
        return;
      }
      if (event.touches.length === 0) {
        return;
      }
      const localX: number = event.touches[0].x;
      if (event.type === TouchType.Down || event.type === TouchType.Move) {
        this.setHueFromTouch(localX, false);
        return;
      }
      if (event.type === TouchType.Up) {
        this.setHueFromTouch(localX, true);
      }
    });
    }
    .width('100%')
    // Android modifier.fillMaxWidth().padding(horizontal=8).height(48) — 内距收窄轨道, 触点坐标同域
    .padding({ left: 8, right: 8 });
  }

  private ghostX(): number {
    return (Math.max(0, Math.min(360, this.hueBaseline)) / 360) * this.hueBarWidth;
  }

  private setHueFromTouch(localX: number, commit: boolean): void {
    if (this.hueBarWidth <= 0) {
      return;
    }
    const raw: number = Math.min(360, Math.max(0, (localX / this.hueBarWidth) * 360));
    // Android 非 glass: onHueChange = roundToInt; onHueCommit = roundToInt
    const hue: number = Math.round(raw);
    this.sliderHue = hue;
    if (commit) {
      this.onSeedCommit(hue);
    }
  }
}

/**
 * GeneralSettingsPage — 通用设置
 * 对齐 Android ui/screen/mine/GeneralSettingsScreen.kt (188 行)
 *
 * 三块, 与 Android 一致:
 *   1. 语言 — 五选一菜单 (Android 用 GlassLanguageMenu, 鸿蒙端用行内选择)
 *   2. 性能 — 高刷新率开关 (Android: AppPrefs.isHighRefresh + HighRefreshRate.apply)
 *   3. 编辑操作 — 撤回保留步数三档控件 (Android: AppPrefs.getUndoDepth + UndoManager.applyMaxDepth)
 *      关闭 / 指定步数 / 无限 三档分段选择器, 指定步数档配数字输入框;
 *      拨档或输入即写偏好并 UndoManager.applyMaxDepth 立即生效, 无需重启。
 */
import { router, promptAction } from '@kit.ArkUI';
import { i18n } from '@kit.LocalizationKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { applyHighRefreshRate } from '../utils/HighRefreshRate';
import { SegmentedSwitcher } from '../components/NavigationComponents';
import { SectionHeader, SettingToggleRow } from '../components/SettingsCards';
import { SettingsLayout, SettingsGroupedList, SettingsGroupedContent, SettingsSectionTitle } from '../components/SettingsLayout';
import { SleepyFilledTextField } from '../components/SleepyFilledTextField';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import { UndoManager, getUndoDepth, setUndoDepth } from '../model/UndoManager';

@Entry
@Component
struct GeneralSettingsPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  @State language: string = 'zh-CN';
  /** 高刷新率开关 — 对齐 Android GeneralSettingsScreen 的 highRefresh 开关 */
  @State highRefresh: boolean = true;
  /** 撤回深度 — -1 无限 / 0 关闭 / N 保留 N 步 (对齐 Android undoDepth state) */
  @State undoDepth: number = UndoManager.DEFAULT_MAX_DEPTH;
  /** 指定步数档的输入内容 — 对齐 Android customDepth state (非正数档兜底显示 "5") */
  @State customDepth: string = '5';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  /** 内容区滚动偏移 — 驱动 SleepySubpageScaffold 顶栏滚动变色 (对应 Android nestedScroll 接线) */
  @State scrollY: number = 0;
  /** 内容区 Scroller — 在 onDidScroll 中回填 scrollY, 对齐已迁移子页惯例 */
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.language = AppPrefs.getLanguage();
    this.highRefresh = AppPrefs.isHighRefresh();
    // 撤回深度 — 对齐 Android `undoDepth by remember { AppPrefs.getUndoDepth(context) }`
    // 与 `customDepth = if (undoDepth > 0) undoDepth.toString() else "5"`
    this.undoDepth = getUndoDepth(getContext(this));
    this.customDepth = this.undoDepth > 0 ? this.undoDepth.toString() : '5';
  }

  /**
   * 高刷新率开关 — 对齐 Android 的 onCheckedChange。
   * Android: AppPrefs.setHighRefresh + HighRefreshRate.apply(activity, on)
   * 鸿蒙:   写偏好 + displaySync 声明期望帧率(无窗口级 preferredDisplayModeId 可用)
   */
  private setHighRefresh(value: boolean): void {
    this.highRefresh = value;
    AppPrefs.setHighRefresh(value);
    // Android 切换时无 Toast, 这里只应用帧率声明
    applyHighRefreshRate(value);
  }

  /**
   * 三档/输入框的统一落点 — 对齐 Android setUndoDepth(value):
   * 更新本地状态 + 写偏好 + UndoManager.applyMaxDepth 立即生效
   * (0 清两栈 / 正数裁剪到最近 N 步 / 负数视为无限)。
   * 撤回深度的读写函数在 model/UndoManager.ets(getUndoDepth/setUndoDepth),
   * 键与偏好文件名和 Android AppPrefs 一致('sleepy_prefs' / 'undo_depth')。
   */
  private applyUndoDepth(value: number): void {
    this.undoDepth = value;
    setUndoDepth(getContext(this), value);
    UndoManager.applyMaxDepth(value);
  }

  /** 三档选中索引 — 对齐 Android `selected = when { undoDepth == 0 -> 0; undoDepth < 0 -> 2; else -> 1 }` */
  private undoModeIndex(): number {
    if (this.undoDepth === 0) { return 0; }
    if (this.undoDepth < 0) { return 2; }
    return 1;
  }

  /** 输入框当前值是否有效 — 对齐 Android `isError = (customDepth 解析 > 0) 不成立` */
  private undoDepthInputValid(): boolean {
    const parsed: number = Number.parseInt(this.customDepth);
    return !isNaN(parsed) && parsed > 0;
  }

  build() {
    Column() {
      SleepySubpageScaffold({
        title: $r('app.string.mine_general'),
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
          // ── 语言 — Android GlassLanguageMenu = SingleChoiceDropdown(title, ...):
          // LazyColumn 首项无分组标题; Column spacedBy8 { title(titleSmall Medium onSurface); 值面 }
          // (SingleChoiceDropdown.kt:147-152), 值面 = FilledTonalButton Medium 档 ──
          Column({ space: 8 }) {
            Text($r('app.string.settings_language'))
              .fontSize(SettingsLayout.headingStyle.fontSize)
              .lineHeight(SettingsLayout.headingStyle.lineHeight)
              .fontWeight(500)
              .fontColor(colors(this.isDark).onSurface);
            this.LanguageMenu();
          }
          .width('100%').alignItems(HorizontalAlign.Start);

          // ── 性能 — Android settingsSection(settings_performance): 标题贴内容, 段前补 sectionGap - cardGap ──
          Column() {
            SettingsSectionTitle({ title: $r('app.string.settings_performance') });
            SettingsGroupedList() {
              SettingToggleRow({
                rowInset: SettingsLayout.cardInset,
                label: $r('app.string.settings_high_refresh'),
                checked: this.highRefresh,
                showTopSeparator: false,
                onCheckedChange: (value: boolean): void => { this.setHighRefresh(value); }
              });
            }
          }
          .width('100%')
          .padding({ top: SettingsLayout.sectionGap - SettingsLayout.cardGap });

          // ── 编辑操作 — Android settingsSection(settings_editing) + Material 卡片(padding 16, 内部间距 cardGap) ──
          Column() {
            SettingsSectionTitle({ title: $r('app.string.settings_editing') });
            if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
              // Android kt:154-156 isGlasmioSettings → SettingsGroupedList {
              //   SettingsGroupedContent(horizontalInset 20, verticalInset 16, editorContent) }
              SettingsGroupedList() {
                SettingsGroupedContent({
                  horizontalInset: 20,
                  verticalInset: 16,
                  content: (): void => { this.UndoEditorContent(); }
                });
              }
            } else {
              // Android kt:157 classic → clip(shapes.large)+surfaceContainer+padding16, spacedBy12
              Column({ space: SettingsLayout.cardGap }) {
                this.UndoEditorContent()
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(SettingsLayout.cardInset)
              .borderRadius(SettingsLayout.groupShapeRadius())
              .backgroundColor(SettingsLayout.groupColor(this.isDark));
            }
          }
          .width('100%')
          .padding({ top: SettingsLayout.sectionGap - SettingsLayout.cardGap });
        }
        .width('100%')
        .padding({ top: SettingsLayout.pageInset, left: SettingsLayout.pageInset, right: SettingsLayout.pageInset, bottom: SettingsLayout.pageInset });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1).scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
  }


  /** 编辑操作卡内容 — Android editorContent(kt:120-153), 双分支共用 */
  @Builder
  UndoEditorContent() {

              Column({ space: SettingsLayout.descriptionGap }) {
                Text($r('app.string.settings_undo_depth'))
                  .fontSize(SettingsLayout.headingStyle.fontSize)
                  .lineHeight(SettingsLayout.headingStyle.lineHeight)
                  .fontWeight(SettingsLayout.headingStyle.fontWeight)
                  .fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.settings_undo_experiment'))
                  .fontSize(SettingsLayout.descriptionStyle.fontSize)
                  .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
                  .fontWeight(SettingsLayout.descriptionStyle.fontWeight)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start);

              Text($r('app.string.settings_undo_mode'))
                .fontSize(SettingsLayout.itemStyle.fontSize)
                .lineHeight(SettingsLayout.itemStyle.lineHeight)
                .fontWeight(SettingsLayout.itemStyle.fontWeight)
                .fontColor(colors(this.isDark).onSurface);

              this.UndoModeSwitcher();

              if (this.undoDepth > 0) {
                this.UndoDepthInput();
              }
  }

  /** 三档分段选择器 Builder — 对齐 Android SegmentedSwitcher(options) */
  @Builder
  UndoModeSwitcher() {
    SegmentedSwitcher({
      labels: [
        getContext(this).resourceManager.getStringSync($r('app.string.settings_undo_off')),
        getContext(this).resourceManager.getStringSync($r('app.string.settings_undo_limited')),
        getContext(this).resourceManager.getStringSync($r('app.string.settings_undo_unlimited'))
      ],
      selectedIndex: this.undoModeIndex(),
      isDark: this.isDark,
      // Android GeneralSettingsScreen.kt:135 containerColor = surfaceContainerHighest
      containerHighest: true,
      onSelect: (index: number) => {
        // 对齐 Android onSelect: 关闭→0, 无限→-1, 指定步数→输入值(无效兜底 5)
        let next: number = UndoManager.DEFAULT_MAX_DEPTH;
        if (index === 0) {
          next = 0;
        } else if (index === 2) {
          next = -1;
        } else {
          const parsed: number = Number.parseInt(this.customDepth);
          if (!isNaN(parsed) && parsed > 0) {
            next = parsed;
          }
          this.customDepth = next.toString();
        }
        this.applyUndoDepth(next);
      }
    }).width('100%');
  }

  /**
   * 指定步数数字输入框 — 对齐 Android TextField(kt:137-150):
   * label=settings_undo_depth_label, supportingText=settings_undo_count_hint,
   * isError=(解析>0 不成立), KeyboardType.Number, singleLine,
   * shape=fieldShape(medium12), colors=fieldColors(Highest 无描线)。
   * 共享 SleepyFilledTextField 承载浮动标签/错误态/辅助文案槽。
   */
  @Builder
  UndoDepthInput() {
    SleepyFilledTextField({
      value: this.customDepth,
      label: $r('app.string.settings_undo_depth_label'),
      supportingText: $r('app.string.settings_undo_count_hint'),
      isError: !this.undoDepthInputValid(),
      numeric: true,
      isDark: this.isDark,
      onValueChange: (value: string): void => {
        // 对齐 Android onValueChange: 只留数字、最多 6 位; 解析为正数才落深度
        if (value.length > 6 || !/^\d*$/.test(value)) { return; }
        this.customDepth = value;
        const parsed: number = Number.parseInt(value);
        if (!isNaN(parsed) && parsed > 0) {
          this.applyUndoDepth(parsed);
        }
      }
    });
  }

  /** 语言选择下拉 — 对齐 Android GlassLanguageMenu(单选下拉), 选中即写偏好, 不弹 Toast */
  @Builder LanguageMenu() {
    Select([
      { value: '简体中文' },
      { value: '繁體中文' },
      { value: 'English' },
      { value: '日本語' },
      { value: 'Español' }
    ])
      .selected(this.languageIndex())
      .value(this.languageDisplayName())
      // Android SingleChoiceDropdown.kt:147 buttonHeight=MediumContainerHeight(56),
      // textStyleFor(56)=titleMedium(16), contentPaddingFor(hasEndIcon)=h24v16, CornerFull 胶囊
      .width('100%')
      .constraintSize({ minHeight: 56 })
      .font({ size: 16, weight: FontWeight.Medium })
      .fontColor(colors(this.isDark).onSecondaryContainer)
      .selectedOptionFont({ size: 16, weight: FontWeight.Medium })
      .optionFont({ size: 16 })
      .selectedOptionBgColor(colors(this.isDark).secondaryContainer)
      .backgroundColor(colors(this.isDark).secondaryContainer)
      .borderRadius(28)
      .padding({ left: 24, right: 24, top: 16, bottom: 16 })
      .onSelect((index: number): void => { this.selectLanguage(index); });
  }

  /** 语言代码顺序 — 与下拉选项一一对应 (zh-CN / zh-TW / en / ja / es) */
  private languageCodeAt(index: number): string {
    if (index === 1) { return 'zh-TW'; }
    if (index === 2) { return 'en'; }
    if (index === 3) { return 'ja'; }
    if (index === 4) { return 'es'; }
    return 'zh-CN';
  }

  private languageIndex(): number {
    if (this.language === 'zh-TW') { return 1; }
    if (this.language === 'en') { return 2; }
    if (this.language === 'ja') { return 3; }
    if (this.language === 'es') { return 4; }
    return 0;
  }

  private languageDisplayName(): string {
    const idx: number = this.languageIndex();
    if (idx === 1) { return '繁體中文'; }
    if (idx === 2) { return 'English'; }
    if (idx === 3) { return '日本語'; }
    if (idx === 4) { return 'Español'; }
    return '简体中文';
  }

  private selectLanguage(index: number): void {
    const code: string = this.languageCodeAt(index);
    if (code === this.language) { return; }
    this.language = code;
    AppPrefs.setLanguage(code);
    try {
      i18n.System.setAppPreferredLanguage(code);
    } catch (e) {
      // 偏好已保存, 下次启动会再应用; 这里不能让点击处理中断
      console.error('GeneralSettingsPage: setAppPreferredLanguage failed', e instanceof Error ? e.message : String(e));
    }
  }
}

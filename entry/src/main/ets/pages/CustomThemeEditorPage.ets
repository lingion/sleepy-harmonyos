/**
 * CustomThemeEditorPage — 自定义主题创建/微调编辑器
 * 完整翻译 Android CustomThemeEditorScreen.kt (489L)
 *
 * 三动作区: 随机生成 / 选主色生成整套 / 逐角色手选。
 * 草稿语义: 全部改动只改内存草稿,底部「保存」才落 CustomThemeStore(preferences)。
 * 主色生成整套的邻近色逻辑: secondary = 色相 +40°、tertiary = 色相 −40°
 *   (M3 邻近色思想: 同主题氛围内拉开间隔, 避免互补色刺眼), 表面用该色相低 chroma。
 * 删除区: errorContainer 整宽色块(全 app 纯色块禁描边) → 确认对话框。
 *
 * 入参(router.pushUrl params):
 *   editingId   — 选中的既有主题 id; 空/缺省 = 新建
 *   nextNumber  — 新建时默认名「主题 N」的 N
 *   appThemeKey — 外观页当前应用的 theme_key(删除后判断是否需要回落默认)
 *
 * 平台差异:
 *   - Android 的取色器是自绘 Canvas(SV 面板 + 色相条); 本页用同样的 Canvas 方案,
 *     沿用仓内 AddCoursePage 的 SVPanel/HueSlider 实现(鸿蒙无 ColorPicker 组件可用,
 *     SDK component_config 里的 ColorPicker 无 ArkUI struct 声明)。
 *   - Android 的 BackHandler 分层返回(弹层优先)→ 本页用 onBackPress() 拦截实现。
 *   - Android 的 LiquidGlass 液态玻璃变体为 Android 专有, 本页统一走经典 Material 卡片。
 */
import { router, promptAction } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { AppPrefs, KEY_THEME } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { WakeUpColorScheme } from '../theme/ColorScheme';
import { KEY_DEFAULT } from '../theme/ThemePresets';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { DialogActionButtons } from '../components/DialogActionButtons';
import { SettingsSectionTitle, SettingsGroupedList, SettingsListRow, SettingsLayout } from '../components/SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  dialogShellBackground, dialogShellBlur, dialogActionsInConfirmSlot,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import {
  CustomTheme,
  CUSTOM_KEY_PREFIX,
  DEFAULT_SURFACE_CHROMA,
  DEFAULT_SURFACE_HUE,
  deleteCustomTheme,
  deriveCustomScheme,
  getCustomThemeById,
  hexToHsv,
  hsvToArgbHex,
  hsvToHex,
  loadCustomThemes,
  safeColor,
  saveCustomTheme,
  surfacePreviewHex
} from '../utils/CustomTheme';

// ── 取色器角色路由(对应 Android ROLE_* 常量)──
const ROLE_SEED_PRIMARY: string = 'seed_primary';
const ROLE_PRIMARY: string = 'primary';
const ROLE_SECONDARY: string = 'secondary';
const ROLE_TERTIARY: string = 'tertiary';
const ROLE_SURFACE: string = 'surface';

// ── 新建主题的默认种子(与 Android 逐值一致)──
const DEFAULT_PRIMARY: string = '#7C4DFF';
const DEFAULT_SECONDARY: string = '#546E7A';
const DEFAULT_TERTIARY: string = '#EF6C00';

// ── SettingsLayout 度量(与 Android SettingsLayout.kt 一致)──
const CARD_GAP: number = 12;
const SECTION_GAP: number = 24;
const HEADER_GAP: number = 8;
const DESCRIPTION_GAP: number = 4;
const PAGE_INSET: number = 16;
const CARD_INSET: number = 16;

@Entry
@Component
struct CustomThemeEditorPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsFooter/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** Android LocalMaterialOptionRowInset 根默认 0.dp (SettingsLayout.kt:61) */
  @Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageLink(STORAGE_KEY_THEME) currentThemeKey: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  // ── 草稿: 所有改动只动这里, 保存才落盘 ──
  @State draftId: string = '';
  @State draftName: string = '';
  @State draftPrimary: string = DEFAULT_PRIMARY;
  @State draftSecondary: string = DEFAULT_SECONDARY;
  @State draftTertiary: string = DEFAULT_TERTIARY;
  @State draftSurfaceHue: number = DEFAULT_SURFACE_HUE;
  @State draftSurfaceChroma: number = DEFAULT_SURFACE_CHROMA;
  /** Android draft.createdAt = remember(editing) 时刻固定 (kt:106-118), 保存不得重置既有创建时间 */
  @State draftCreatedAt: number = 0;
  /** 命名字段聚焦 — Material 浮动标签 + fieldColors focusedLabelColor=primary */
  @State private nameFocused: boolean = false;

  // ── 是否编辑既有主题(决定是否显示删除区)──
  @State isEditing: boolean = false;
  @State appThemeKey: string = 'default';

  // ── 取色器状态: '' = 关闭, 非空 = 正在编辑该角色的种子 ──
  @State pickingRole: string = '';
  @State pickerHue: number = 0;
  @State pickerSaturation: number = 0;
  @State pickerValue: number = 0;
  /** Android hueBaseline = 打开取色弹窗时刻的色相 — 幽灵基线 */
  @State pickerHueBaseline: number = 0;

  @State showDeleteConfirm: boolean = false;
  @State showDiscardConfirm: boolean = false;
  /** 进页时的草稿, 判断有没有未保存的改动 */
  private initialDraft: CustomTheme | null = null;
  @State manualExpanded: boolean = false;
  @State scrollY: number = 0;

  private svCanvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  private hueCanvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  private scroller: Scroller = new Scroller();

  // ── 生命周期 ──
  async aboutToAppear(): Promise<void> {
    try {
      const params: Record<string, Object> = router.getParams() as Record<string, Object>;
      const editingId: string = (params?.['editingId'] as string) || '';
      const nextNumber: number = (params?.['nextNumber'] as number) || 0;

      await AppPrefs.init(getContext(this));
      this.currentThemeKey = AppPrefs.getThemeKey();
      this.appThemeKey = this.currentThemeKey;
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);

      if (editingId.length > 0) {
        const editing: CustomTheme | null = getCustomThemeById(getContext(this), editingId);
        if (editing) {
          this.isEditing = true;
          this.draftId = editing.id;
          this.draftName = editing.name;
          this.draftPrimary = editing.primary;
          this.draftSecondary = editing.secondary;
          this.draftTertiary = editing.tertiary;
          this.draftSurfaceHue = editing.surfaceHue;
          this.draftSurfaceChroma = editing.surfaceChroma;
          this.draftCreatedAt = editing.createdAt;
          this.initialDraft = this.currentDraft();
          return;
        }
      }

      // 新建: 默认名「主题 N」(N = 既有主题数 + 1)
      const count: number = loadCustomThemes(getContext(this)).length;
      this.isEditing = false;
      this.draftId = '';
      this.draftName = getContext(this).resourceManager.getStringSync($r('app.string.theme_custom_default_name').id, nextNumber > 0 ? nextNumber : count + 1);
      this.draftPrimary = DEFAULT_PRIMARY;
      this.draftSecondary = DEFAULT_SECONDARY;
      this.draftTertiary = DEFAULT_TERTIARY;
      this.draftSurfaceHue = DEFAULT_SURFACE_HUE;
      this.draftSurfaceChroma = DEFAULT_SURFACE_CHROMA;
      this.draftCreatedAt = Math.floor(Date.now() / 1000);
      this.initialDraft = this.currentDraft();
    } catch (e) {
      console.error('CustomThemeEditorPage: aboutToAppear failed', e);
    }
  }

  // ── 系统返回键: 弹层开着时先关弹层, 有改动先确认, 否则退出编辑器 ──
  onBackPress(): boolean | void {
    if (this.pickingRole.length > 0) {
      this.pickingRole = '';
      return true;
    }
    if (this.showDiscardConfirm) {
      this.showDiscardConfirm = false;
      return true;
    }
    if (this.showDeleteConfirm) {
      this.showDeleteConfirm = false;
      return true;
    }
    if (this.isDirty()) {
      this.showDiscardConfirm = true;
      return true;
    }
    return false;
  }

  private isDirty(): boolean {
    const initial: CustomTheme | null = this.initialDraft;
    if (initial === null) return false;
    const draft: CustomTheme = this.currentDraft();
    return draft.name !== initial.name || draft.primary !== initial.primary ||
      draft.secondary !== initial.secondary || draft.tertiary !== initial.tertiary ||
      draft.surfaceHue !== initial.surfaceHue || draft.surfaceChroma !== initial.surfaceChroma;
  }

  /** 顶栏返回入口 */
  private requestBack(): void {
    if (this.isDirty()) {
      this.showDiscardConfirm = true;
      return;
    }
    router.back();
  }

  // ── 草稿快照 ──
  private currentDraft(): CustomTheme {
    return {
      id: this.draftId,
      name: this.draftName,
      primary: this.draftPrimary,
      secondary: this.draftSecondary,
      tertiary: this.draftTertiary,
      surfaceHue: this.draftSurfaceHue,
      surfaceChroma: this.draftSurfaceChroma,
      createdAt: this.draftCreatedAt
    };
  }

  // ── 取色器: 按角色取初始色 ──
  private roleInitialHex(role: string): string {
    if (role === ROLE_PRIMARY) return this.draftPrimary;
    if (role === ROLE_SECONDARY) return this.draftSecondary;
    if (role === ROLE_TERTIARY) return this.draftTertiary;
    if (role === ROLE_SURFACE) return surfacePreviewHex(this.draftSurfaceHue, this.draftSurfaceChroma);
    // ROLE_SEED_PRIMARY: 以当前主色为起点
    return this.draftPrimary;
  }

  private openPicker(role: string): void {
    const hsv: number[] = hexToHsv(this.roleInitialHex(role));
    this.pickerHue = hsv[0];
    this.pickerSaturation = hsv[1];
    this.pickerValue = hsv[2];
    this.pickerHueBaseline = hsv[0];
    this.pickingRole = role;
  }

  /**
   * 取色器确定: 按角色落草稿(表面角色只取色相, chroma 钳回 4-12)。
   *
   * 落盘 hex 格式与 Android 一致: 取色器确认值是 8 位 "#AARRGGBB"
   * (Android ColorPickerDialog 的 String.format("#%08X", HSVToColor(...))),
   * 而 seed 生成的邻居色用 6 位 "#RRGGBB"(Android hexAtHue)。
   *
   * 与 Android 的一处上游偏差(有意修正, 非 API 限制):
   *   Android 用 parseHexChannel(hex, 0/2/4) 取通道喂 CustomSchemeDeriver.rgbToHsv,
   *   但 (1) hex 是 ARGB,通道 0 是 alpha 不是 red;(2) 通道值是 0-255 字节数,
   *   而 rgbToHsv 期望 0-1。两个偏差叠加 → seedHue 恒为 0(红),
   *   "选主色生成整套" 会无视所选主色、永远配出橙/粉邻居色与红色调表面。
   *   本页按该功能的既定语义(见 Android 文件头注释 "secondary = 色相 +40°、
   *   tertiary = 色相 −40°")取所选颜色的真实色相,其余算法与 Android 逐值一致。
   */
  private confirmPicker(): void {
    const role: string = this.pickingRole;
    const hex: string = hsvToArgbHex(this.pickerHue, this.pickerSaturation, this.pickerValue);
    const hsv: number[] = hexToHsv(hex);
    const seedHue: number = hsv[0];

    if (role === ROLE_PRIMARY) {
      this.draftPrimary = hex;
    } else if (role === ROLE_SECONDARY) {
      this.draftSecondary = hex;
    } else if (role === ROLE_TERTIARY) {
      this.draftTertiary = hex;
    } else if (role === ROLE_SURFACE) {
      // 表面中性色: 选完自动降饱和 — 只取色相, chroma 钳回低饱和区间(4-12 推荐)
      this.draftSurfaceHue = seedHue;
      this.draftSurfaceChroma = Math.min(Math.max(this.draftSurfaceChroma, 4), 12);
    } else if (role === ROLE_SEED_PRIMARY) {
      // 选主色生成整套: secondary 色相 +40°、tertiary 色相 −40°(M3 邻近色)
      this.draftPrimary = hex;
      this.draftSecondary = hsvToHex(seedHue + 40, 0.45, 0.45);
      this.draftTertiary = hsvToHex(seedHue - 40, 0.55, 0.50);
      this.draftSurfaceHue = seedHue;
      this.draftSurfaceChroma = 8.0;
    }
    this.pickingRole = '';
  }

  // ── 随机生成: 4 源角色各随机 — 色相均匀随机、primary 高饱和、表面低 chroma(4-12)──
  private randomizeDraft(): void {
    const pHue: number = Math.random() * 360;
    const sHue: number = Math.random() * 360;
    const tHue: number = Math.random() * 360;
    this.draftPrimary = hsvToHex(pHue, 0.70, 0.55);
    this.draftSecondary = hsvToHex(sHue, 0.40, 0.50);
    this.draftTertiary = hsvToHex(tHue, 0.50, 0.55);
    this.draftSurfaceHue = Math.random() * 360;
    this.draftSurfaceChroma = 4.0 + Math.random() * 8.0;
  }

  // ── 保存 ──
  private async saveTheme(): Promise<void> {
    try {
      const draft: CustomTheme = this.currentDraft();
      // Android kt:283 draft.id.ifBlank { UUID.randomUUID() } — Previewer 的
      // generateRandomUUID 是 mock 返回空串, 空 id 会被 parseCustomThemes 丢弃,
      // 故空串时回落时间戳+随机数 id (真机 UUID 正常, 语义不变)。
      let id: string = draft.id.length > 0 ? draft.id : util.generateRandomUUID();
      if (id.trim().length === 0) {
        id = `t${Date.now()}_${Math.floor(Math.random() * 1000000)}`;
      }
      const saved: CustomTheme = {
        id: id,
        name: draft.name,
        primary: draft.primary,
        secondary: draft.secondary,
        tertiary: draft.tertiary,
        surfaceHue: draft.surfaceHue,
        surfaceChroma: draft.surfaceChroma,
        createdAt: draft.createdAt
      };
      saveCustomTheme(getContext(this), saved);
      // 保存即应用(与 Android AppearanceScreen 同语义): theme_key 落到本次保存的主题
      AppPrefs.setThemeKey(`${CUSTOM_KEY_PREFIX}${id}`);
      SleepyThemeContext.fromPrefs(this.isDark, `${CUSTOM_KEY_PREFIX}${id}`);
      // 保存的是当前主题时主题键不变, 界面要靠这里重新取色
      SleepyThemeContext.customThemeEdited();
      this.refreshWidgets();
      // Android onSaved (AppearanceScreen.kt:385-396): 落盘+应用+刷组件+关编辑器, 无 toast
      router.back();
    } catch (e) {
      console.error('CustomThemeEditorPage: save failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_save_failed')) });
    }
  }

  /** 小组件刷新在后台进行, 失败不影响已经完成的保存或删除 */
  private refreshWidgets(): void {
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error('CustomThemeEditorPage: refresh widgets failed', e);
    });
  }

  // ── 删除 ──
  private async deleteTheme(): Promise<void> {
    try {
      const id: string = this.draftId;
      if (id.length === 0) {
        this.showDeleteConfirm = false;
        return;
      }
      deleteCustomTheme(getContext(this), id);
      // 删除的正是当前应用主题 → 写回 default(与 unknown-key 回落语义一致)
      // Android onDeleted (AppearanceScreen.kt:397-407): refreshWidgets 只在命中当前主题时调用
      const hitCurrent: boolean = this.appThemeKey === `${CUSTOM_KEY_PREFIX}${id}`;
      if (hitCurrent) {
        AppPrefs.setThemeKey(KEY_DEFAULT);
        SleepyThemeContext.fromPrefs(this.isDark, KEY_DEFAULT);
        this.refreshWidgets();
      }
      this.showDeleteConfirm = false;
      router.back();
    } catch (e) {
      console.error('CustomThemeEditorPage: delete failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_delete_failed')) });
    }
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: this.isEditing ? $r('app.string.theme_custom_edit') : $r('app.string.theme_new'),
          onBack: (): void => { this.requestBack(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%')
      .height('100%');

      // ── 取色器弹窗 ──
      if (this.pickingRole.length > 0) {
        this.ColorPickerDialog();
      }

      // ── 放弃修改确认 ──
      if (this.showDiscardConfirm) {
        this.DiscardConfirmDialog();
      }

      // ── 删除确认 ──
      if (this.showDeleteConfirm) {
        this.DeleteConfirmDialog();
      }
    }
    .width('100%').height('100%');
  }

  @Builder
  PageBody() {
    Scroll(this.scroller) {
          Column({ space: CARD_GAP }) {
            // ── 命名 (kt:158-167: 裸 TextField + fieldColors, 浮动标签在字段内, 无外层卡) ──
            Column() {
              if (this.nameFocused || this.draftName !== '') {
                Text($r('app.string.theme_custom_name_label'))
                  .fontSize(12)
                  .fontColor(this.nameFocused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
                  .width('100%');
              }
              TextInput({
                text: this.draftName,
                placeholder: (this.nameFocused || this.draftName !== '') ? '' : $r('app.string.theme_custom_name_label')
              })
                .width('100%')
                .fontSize(SleepyTypography.bodyLarge.fontSize)
                .fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(Color.Transparent)
                .padding({ left: 0, right: 0, top: (this.nameFocused || this.draftName !== '') ? 0 : 8, bottom: (this.nameFocused || this.draftName !== '') ? 0 : 8 })
                .onEditChanged((isEditing: boolean) => { this.nameFocused = isEditing; })
                .onChange((value: string) => { this.draftName = value; });
            }
            .width('100%')
            .constraintSize({ minHeight: 56 })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .borderRadius(SleepyShapes.medium)
            .backgroundColor(colors(this.isDark).surfaceContainerHighest);

            // ── 实时预览分区 (kt:170-172 settingsSection(theme_editor_preview)):
            //    SettingsSection top = sectionGap - cardGap = 12 (父列已供 cardGap),
            //    标题 SettingsSectionTitle(h16 + bottom8) + DraftPreview ──
            Column() {
              SettingsSectionTitle({ title: $r('app.string.theme_editor_preview') })
              this.DraftPreview();
            }
            .width('100%')
            .margin({ top: SECTION_GAP - CARD_GAP });

            // ── 三动作区 ──
            if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
              // ── Glasmio (kt:172-232): Column(cardGap){ GroupedList{3 ActionEntry} + AccordionContent{ GroupedList{4 RoleRow} } } ──
              Column({ space: CARD_GAP }) {
                SettingsGroupedList() {
                  this.GlassActionEntry($r('app.media.ic_palette'), $r('app.string.theme_editor_from_seed'),
                    $r('app.string.theme_editor_from_seed_desc'), false, false, (): void => { this.openPicker(ROLE_SEED_PRIMARY); });
                  this.GlassActionEntry($r('app.media.ic_auto_awesome'), $r('app.string.theme_editor_random'),
                    $r('app.string.theme_editor_random_desc'), false, true, (): void => { this.randomizeDraft(); });
                  this.GlassActionEntry($r('app.media.ic_tune'), $r('app.string.theme_editor_manual'),
                    $r('app.string.theme_editor_manual_desc'), true, true, (): void => { this.manualExpanded = !this.manualExpanded; });
                }
                if (this.manualExpanded) {
                  SettingsGroupedList() {
                    this.GlassRoleRow($r('app.string.theme_role_primary'), $r('app.string.theme_role_primary_desc'),
                      ROLE_PRIMARY, false, (): void => { this.openPicker(ROLE_PRIMARY); });
                    this.GlassRoleRow($r('app.string.theme_role_secondary'), $r('app.string.theme_role_secondary_desc'),
                      ROLE_SECONDARY, true, (): void => { this.openPicker(ROLE_SECONDARY); });
                    this.GlassRoleRow($r('app.string.theme_role_tertiary'), $r('app.string.theme_role_tertiary_desc'),
                      ROLE_TERTIARY, true, (): void => { this.openPicker(ROLE_TERTIARY); });
                    this.GlassRoleRow($r('app.string.theme_role_surface'), $r('app.string.theme_role_surface_desc'),
                      ROLE_SURFACE, true, (): void => { this.openPicker(ROLE_SURFACE); });
                  }
                }
              }
            } else {
            Column({ space: CARD_GAP }) {
              this.ActionEntry($r('app.media.ic_palette'), $r('app.string.theme_editor_from_seed'),
                $r('app.string.theme_editor_from_seed_desc'), false, () => { this.openPicker(ROLE_SEED_PRIMARY); });

              this.ActionEntry($r('app.media.ic_auto_awesome'), $r('app.string.theme_editor_random'),
                $r('app.string.theme_editor_random_desc'), false, () => { this.randomizeDraft(); });

              Column() {
                // 手选入口 = AccordionHeader (kt:249-256 expanded 非 null → Surface 不整卡可点,
                // 标题行 h16 v8 min48 + ExpandMore 24 旋转; 图标 24 盒 40 + gap12 同 ActionEntry)
                Column() {
                  Row({ space: 8 }) {
                    Row() {
                      Row() {
                        Image($r('app.media.ic_tune')).width(24).height(24).fillColor(colors(this.isDark).primary);
                      }.width(40).height(40).justifyContent(FlexAlign.Center);
                      Column({ space: DESCRIPTION_GAP }) {
                        Text($r('app.string.theme_editor_manual')).fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
                        Text($r('app.string.theme_editor_manual_desc')).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
                      }.layoutWeight(1).margin({ left: 12 }).alignItems(HorizontalAlign.Start);
                    }.layoutWeight(1)
                    Stack() {
                      Image($r('app.media.ic_expand_more'))
                        .width(24).height(24)
                        .fillColor(colors(this.isDark).onSurfaceVariant)
                        .rotate({ angle: this.manualExpanded ? 180 : 0 });
                    }.width(48).height(48)
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 48 })
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => { this.manualExpanded = !this.manualExpanded; });
                }
                .width('100%')
                .borderRadius(SleepyShapes.large)
                .backgroundColor(colors(this.isDark).surfaceContainer);

                // AccordionContent(expanded = manualExpanded)
                if (this.manualExpanded) {
                  Column({ space: CARD_GAP }) {
                    this.RoleRow($r('app.string.theme_role_primary'), $r('app.string.theme_role_primary_desc'),
                      ROLE_PRIMARY, () => { this.openPicker(ROLE_PRIMARY); });
                    this.RoleRow($r('app.string.theme_role_secondary'), $r('app.string.theme_role_secondary_desc'),
                      ROLE_SECONDARY, () => { this.openPicker(ROLE_SECONDARY); });
                    this.RoleRow($r('app.string.theme_role_tertiary'), $r('app.string.theme_role_tertiary_desc'),
                      ROLE_TERTIARY, () => { this.openPicker(ROLE_TERTIARY); });
                    this.RoleRow($r('app.string.theme_role_surface'), $r('app.string.theme_role_surface_desc'),
                      ROLE_SURFACE,
                      () => { this.openPicker(ROLE_SURFACE); });
                  }.margin({ top: CARD_GAP });
                }
              }
            }
            }

            // ── 底部动作: 保存 (kt:283-297 SleepyGlassActionButton → Material Button 默认
            //    MinHeight 40 + ContentPadding h24 v8; Text titleMedium 16 Normal; large 16) ──
            Button($r('app.string.save'))
              .width('100%')
              .constraintSize({ minHeight: 40 })
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(SleepyShapes.large)
              .onClick(() => { this.saveTheme(); });

            // ── 删除区(仅微调既有主题时; kt:300-318 SleepyGlassActionButton errorContainer/
            //    onErrorContainer, Icon 18 + gap8 + labelLarge 14, MinHeight 40, large 16) ──
            if (this.isEditing) {
              Button() {
                Row({ space: 8 }) {
                  Image($r('app.media.ic_delete'))
                    .width(18).height(18).fillColor(colors(this.isDark).onErrorContainer);
                  Text($r('app.string.delete'))
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .lineHeight(SleepyTypography.labelLarge.lineHeight)
                    .fontColor(colors(this.isDark).onErrorContainer);
                }
                .justifyContent(FlexAlign.Center);
              }
              .width('100%')
              .constraintSize({ minHeight: 40 })
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .backgroundColor(colors(this.isDark).errorContainer)
              .borderRadius(SleepyShapes.large)
              .onClick(() => { this.showDeleteConfirm = true; });
            }
          }
          .width('100%')
          .padding({ left: PAGE_INSET, right: PAGE_INSET, top: PAGE_INSET, bottom: PAGE_INSET });
        }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .onDidScroll((): void => {
      this.scrollY = this.scroller.currentOffset().yOffset;
    });
  }

  // ═══════════════════════════════════════════════════════════
  //  动作入口卡 — 图标 + 标题 + 说明, 整卡可点
  // ═══════════════════════════════════════════════════════════
  @Builder
  ActionEntry(icon: Resource, title: Resource, desc: Resource, expanded: boolean, onClick: () => void) {
    Row() {
      Row() {
        Image(icon).width(24).height(24).fillColor(colors(this.isDark).primary);
      }.width(40).height(40).justifyContent(FlexAlign.Center);

      Column({ space: DESCRIPTION_GAP }) {
        Text(title).fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
        Text(desc).fontSize(12).lineHeight(16).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).margin({ left: 12 }).alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .padding(CARD_INSET)
    .borderRadius(SleepyShapes.large)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .onClick(onClick);
  }

  /**
   * Glasmio 动作行 — kt:412-440 ActionEntry Glasmio 分支:
   * SettingsListRow(title, subtitle=desc, leading=Icon22 primary,
   *   trailing = expanded!=null ? SfIcon chevron.up/down 17 tertiaryContent : null,
   *   onClick, showDisclosure = expanded==null, showTopSeparator)
   * hasExpanded: manual 行传 true → chevron 行尾 + 无箭头; seed/random false → 默认箭头。
   */
  @Builder
  GlassActionEntry(icon: Resource, title: Resource, desc: Resource,
    hasExpanded: boolean, showTopSeparator: boolean, onClick: () => void) {
    SettingsListRow({
      title: title,
      subtitle: desc,
      showTopSeparator: showTopSeparator,
      hasOnClick: true,
      onActivated: onClick,
      showDisclosure: hasExpanded ? 0 : -1,
      trailing: (): void => { this.ManualGlassChevron(); },
      hasTrailing: hasExpanded,
      leading: (): void => { this.GlassActionLeading(icon); },
      hasLeading: true
    });
  }

  @Builder
  GlassActionLeading(icon: Resource) {
    Image(icon).width(22).height(22).fillColor(colors(this.isDark).primary);
  }

  @Builder
  ManualGlassChevron() {
    Image(this.manualExpanded ? $r('app.media.ic_chevron_up') : $r('app.media.ic_chevron_down'))
      .width(17).height(17)
      .fillColor(SettingsLayout.tertiaryContentColor(this.isDark));
  }

  /**
   * Glasmio 角色行 — kt:470-485 RoleRow Glasmio 分支:
   * SettingsListRow(title, subtitle=desc, trailing=Box32 CircleShape swatch,
   *   onClick, showTopSeparator, showDisclosure=false)
   */
  @Builder
  GlassRoleRow(title: ResourceStr, desc: ResourceStr, role: string,
    showTopSeparator: boolean, onClick: () => void) {
    SettingsListRow({
      title: title,
      subtitle: desc,
      showTopSeparator: showTopSeparator,
      showDisclosure: 0,
      hasOnClick: true,
      onActivated: onClick,
      trailing: (): void => { this.GlassRoleSwatch(role); },
      hasTrailing: true
    });
  }

  @Builder
  GlassRoleSwatch(role: string) {
    Row()
      .width(32).height(32).borderRadius(16)
      .backgroundColor(safeColor(this.roleInitialHex(role), colors(this.isDark).surfaceVariant));
  }

  // ═══════════════════════════════════════════════════════════
  //  角色行 — 角色名 + 说明 + 当前色块, 点击弹取色器
  // ═══════════════════════════════════════════════════════════
  // 只传角色名, 颜色在元素里读草稿: 传颜色值进来不会随草稿更新
  @Builder
  RoleRow(title: ResourceStr, desc: ResourceStr, role: string, onClick: () => void) {
    Row() {
      Column({ space: DESCRIPTION_GAP }) {
        Text(title).fontSize(SettingsLayout.itemStyle.fontSize).lineHeight(SettingsLayout.itemStyle.lineHeight).fontWeight(SettingsLayout.itemStyle.fontWeight).fontColor(colors(this.isDark).onSurface);
        Text(desc).fontSize(12).lineHeight(16).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);

      Row()
        .width(32).height(32).borderRadius(16)
        .backgroundColor(safeColor(this.roleInitialHex(role), colors(this.isDark).surfaceVariant))
        .margin({ left: 12 });
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .borderRadius(SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .onClick(onClick);
  }

  // ═══════════════════════════════════════════════════════════
  //  迷你实时预览 — 顶栏条 + 一个胶囊 + 一张卡片样例
  //  用草稿派生 scheme 渲染, isDark 跟随当前页面模式
  // ═══════════════════════════════════════════════════════════
  @Builder
  DraftPreview() {
    Column() {
      this.PreviewContent();
    }
    .width('100%')
    .borderRadius(SleepyShapes.large)
    .clip(true)
    .backgroundColor(this.previewScheme().surface);
  }

  /** 草稿派生的 scheme(预览用) */
  private previewScheme(): WakeUpColorScheme {
    return deriveCustomScheme(this.currentDraft(), this.isDark);
  }

  @Builder
  PreviewContent() {
    Column() {
      // 顶栏条
      Row() {
        Row()
          .width(10).height(10).borderRadius(5)
          .backgroundColor(this.previewScheme().primary);
        Text($r('app.string.theme_editor_preview'))
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .lineHeight(SleepyTypography.labelLarge.lineHeight)
          .fontColor(this.previewScheme().onSurface)
          .margin({ left: 8 });
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.previewScheme().surfaceContainer);

      Column({ space: 8 }) {
        // 当前周胶囊(primary 族)
        Text(getContext(this).resourceManager.getStringSync($r('app.string.schedule_week_prefix').id, 8))
          .fontSize(SleepyTypography.labelMedium.fontSize)
          .lineHeight(SleepyTypography.labelMedium.lineHeight)
          .fontColor(this.previewScheme().onPrimary)
          .padding({ left: 12, right: 12, top: 4, bottom: 4 })
          .borderRadius(50)
          .backgroundColor(this.previewScheme().primary);

        // 课程卡样例(secondaryContainer 底 + tertiary 节次 chip)
        Column() {
          Text($r('app.string.theme_editor_preview_card_title'))
            .fontSize(SettingsLayout.cardTitleStyle.fontSize)
            .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
            .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
            .fontColor(this.previewScheme().onSecondaryContainer);
          Row({ space: 6 }) {
            Text('1-2')
              .fontSize(SleepyTypography.labelSmall.fontSize)
              .lineHeight(SleepyTypography.labelSmall.lineHeight)
              .fontColor(this.previewScheme().onTertiary)
              .padding({ left: 8, right: 8, top: 1, bottom: 1 })
              .borderRadius(50)
              .backgroundColor(this.previewScheme().tertiary);
            Text($r('app.string.theme_editor_preview_card_room'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .lineHeight(SleepyTypography.bodySmall.lineHeight)
              .fontColor(this.previewScheme().onSecondaryContainer);
          }.margin({ top: 2 });
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(10)
        .borderRadius(SleepyShapes.medium)
        .backgroundColor(this.previewScheme().secondaryContainer);
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(12);
    }
    .width('100%');
  }

  // ═══════════════════════════════════════════════════════════
  //  取色器 — HSV(SV 面板 + 色相条), 沿用仓内 AddCoursePage 实现
  // ═══════════════════════════════════════════════════════════
  @Builder
  ColorPickerDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (ColorPickerDialog.kt:80-150): actions 在 confirm 槽 (kt:148),
        // text 尾不再渲染 (kt:145 if(!nativeActions))
        Column() {
          Column() {
            Text($r('app.string.custom_theme_pick_color'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 12 }) {
              this.SVPanel();
              this.HueSlider();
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
            onDismiss: (): void => { this.pickingRole = ''; },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          // 对话框标题 titleLarge22/28 + TitlePadding 底16;
          // 壳 DialogPadding 24 四边 + TextPadding 水平24 (非 precision-pointer)
          Text($r('app.string.custom_theme_pick_color'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: 16 });

          Column({ space: 12 }) {
            this.SVPanel();
            this.HueSlider();

            // 预览 + Hex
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

            // Android ColorPickerDialog actions = DialogActionButtons(ok/cancel)
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
              onConfirm: (): void => { this.confirmPicker(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.pickingRole = ''; },
              isDark: this.isDark
            })
          }
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .alignItems(HorizontalAlign.Start)
        .onClick((): void => {});
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.pickingRole = ''; });
  }

  /** SV 面板 — 横=饱和度(0→1), 纵=明度(1→0), 背景色=当前色相 */
  @Builder
  SVPanel() {
    Column() {
      Canvas(this.svCanvasContext)
        .width('100%')
        .height(200)
        .onReady(() => { this.createSVCanvas(this.svCanvasContext); })
        .onTouch((event: TouchEvent) => {
          const touch = event.touches[0];
          if (touch && (event.type === TouchType.Down || event.type === TouchType.Move)) {
            const width: number = this.svCanvasContext.width;
            const height: number = this.svCanvasContext.height;
            if (width <= 0 || height <= 0) return;
            this.pickerSaturation = Math.max(0, Math.min(1, touch.x / width));
            this.pickerValue = Math.max(0, Math.min(1, 1 - touch.y / height));
            this.createSVCanvas(this.svCanvasContext);
          }
        });
    }
    .width('100%')
    .height(200)
    .borderRadius(SleepyShapes.large)
    .clip(true);
  }

  private createSVCanvas(context: CanvasRenderingContext2D): void {
    const w: number = context.width;
    const h: number = context.height;

    // 底层: 纯色相
    const hueHex: string = hsvToHex(this.pickerHue, 1.0, 1.0);
    context.fillStyle = hueHex;
    context.fillRect(0, 0, w, h);

    // 白色横向渐变(左→右)
    const whiteGrad: CanvasGradient = context.createLinearGradient(0, 0, w, 0);
    whiteGrad.addColorStop(0, 'rgba(255, 255, 255, 1)');
    whiteGrad.addColorStop(1, 'rgba(255, 255, 255, 0)');
    context.fillStyle = whiteGrad;
    context.fillRect(0, 0, w, h);

    // 黑色纵向渐变(上→下)
    const blackGrad: CanvasGradient = context.createLinearGradient(0, 0, 0, h);
    blackGrad.addColorStop(0, 'rgba(0, 0, 0, 0)');
    blackGrad.addColorStop(1, 'rgba(0, 0, 0, 1)');
    context.fillStyle = blackGrad;
    context.fillRect(0, 0, w, h);

    // 指示器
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

  /** 色相滑条 — Android HueSlider: height48 无 clip 无圆角 + 幽灵双描条 */
  @Builder
  HueSlider() {
    Column() {
      Canvas(this.hueCanvasContext)
        .width('100%')
        .height('100%')
        .onReady(() => { this.createHueCanvas(this.hueCanvasContext); })
        .onTouch((event: TouchEvent) => {
          const touch = event.touches[0];
          if (touch && (event.type === TouchType.Down || event.type === TouchType.Move)) {
            const width: number = this.hueCanvasContext.width;
            if (width <= 0) return;
            this.pickerHue = Math.max(0, Math.min(360, touch.x / width * 360));
            this.createHueCanvas(this.hueCanvasContext);
            this.createSVCanvas(this.svCanvasContext);
          }
        });
    }
    .width('100%')
    .height(48)
  }

  private createHueCanvas(context: CanvasRenderingContext2D): void {
    const w: number = context.width;
    const h: number = context.height;
    const stops: string[] = [
      hsvToHex(0, 1, 1),
      hsvToHex(60, 1, 1),
      hsvToHex(120, 1, 1),
      hsvToHex(180, 1, 1),
      hsvToHex(240, 1, 1),
      hsvToHex(300, 1, 1),
      hsvToHex(360, 1, 1)
    ];

    const gradient: CanvasGradient = context.createLinearGradient(0, 0, w, 0);
    for (let i: number = 0; i < stops.length; i++) {
      gradient.addColorStop(i / (stops.length - 1), stops[i]);
    }
    context.fillStyle = gradient;
    context.fillRect(0, 0, w, h);

    // 指示器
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

    // Android HueSlider ghost: singleSliderGhostVisible(hue, initialHue, 0.5) →
    // 黑@0.85 宽(2vp+2×1vp) + 白@0.95 宽2vp 满高
    if (Number.isFinite(this.pickerHue) && Number.isFinite(this.pickerHueBaseline) &&
      Math.abs(this.pickerHue - this.pickerHueBaseline) > 0.5) {
      const bx: number = (Math.max(0, Math.min(360, this.pickerHueBaseline)) / 360) * w;
      const coreW: number = 2;
      const strokeW: number = 1;
      context.fillStyle = 'rgba(0, 0, 0, 0.85)';
      context.fillRect(bx - coreW / 2 - strokeW, 0, coreW + 2 * strokeW, h);
      context.fillStyle = 'rgba(255, 255, 255, 0.95)';
      context.fillRect(bx - coreW / 2, 0, coreW, h);
    }
  }

  // ═══════════════════════════════════════════════════════════
  //  放弃修改确认 — 外壳与删除确认一致
  // ═══════════════════════════════════════════════════════════
  @Builder
  DiscardConfirmDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 actions 在 confirm 槽, classic 在正文尾部
        Column() {
          Column() {
            Text($r('app.string.theme_editor_discard_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 8 }) {
              Text($r('app.string.theme_editor_discard_body'))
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
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.theme_editor_discard_action')),
            onConfirm: (): void => { this.showDiscardConfirm = false; router.back(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDiscardConfirm = false; },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.theme_editor_discard_title'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .fontColor(colors(this.isDark).onSurface)
            .padding({ left: 24, right: 24, top: 24 });

          Text($r('app.string.theme_editor_discard_body'))
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ left: 24, right: 24, top: 14 });

          Column().height(12);
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.theme_editor_discard_action')),
            onConfirm: (): void => { this.showDiscardConfirm = false; router.back(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDiscardConfirm = false; },
            destructive: true,
            isDark: this.isDark
          })
          .padding({ left: 24, right: 24, top: 8, bottom: 24 });
        }
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .alignItems(HorizontalAlign.Start)
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#20000000' })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => { this.showDiscardConfirm = false; });
  }

  // ═══════════════════════════════════════════════════════════
  //  删除确认 — errorContainer 语义的破坏性确认
  // ═══════════════════════════════════════════════════════════
  @Builder
  DeleteConfirmDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (CustomThemeEditorScreen.kt:364-394): actions 在 confirm 槽 (kt:387),
        // text 尾 Spacer12+actions 仅 classic (kt:380)
        Column() {
          Column() {
            Text($r('app.string.theme_editor_delete_confirm'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 8 }) {
              Text($r('app.string.theme_editor_delete_confirm_body'))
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
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
            onConfirm: (): void => { this.deleteTheme(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDeleteConfirm = false; },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.theme_editor_delete_confirm'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .fontColor(colors(this.isDark).onSurface)
            .padding({ left: 24, right: 24, top: 24 });

          Text($r('app.string.theme_editor_delete_confirm_body'))
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
            .padding({ left: 24, right: 24, top: 14 });

          Column().height(12);
          // Android actions = DialogActionButtons(destructive)
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
            onConfirm: (): void => { this.deleteTheme(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDeleteConfirm = false; },
            destructive: true,
            isDark: this.isDark
          })
          .padding({ left: 24, right: 24, top: 8, bottom: 24 });
        }
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .alignItems(HorizontalAlign.Start)
        .borderRadius(28)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#20000000' })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => { this.showDeleteConfirm = false; });
  }
}

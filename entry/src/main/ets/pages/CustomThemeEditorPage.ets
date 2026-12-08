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
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { WakeUpColorScheme } from '../theme/ColorScheme';
import { KEY_DEFAULT } from '../theme/ThemePresets';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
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
const BUTTON_CTA_HEIGHT: number = 56;
const BUTTON_REGULAR_HEIGHT: number = 48;

@Entry
@Component
struct CustomThemeEditorPage {
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageLink(STORAGE_KEY_THEME) currentThemeKey: string = 'default';

  // ── 草稿: 所有改动只动这里, 保存才落盘 ──
  @State draftId: string = '';
  @State draftName: string = '';
  @State draftPrimary: string = DEFAULT_PRIMARY;
  @State draftSecondary: string = DEFAULT_SECONDARY;
  @State draftTertiary: string = DEFAULT_TERTIARY;
  @State draftSurfaceHue: number = DEFAULT_SURFACE_HUE;
  @State draftSurfaceChroma: number = DEFAULT_SURFACE_CHROMA;

  // ── 是否编辑既有主题(决定是否显示删除区)──
  @State isEditing: boolean = false;
  @State appThemeKey: string = 'default';

  // ── 取色器状态: '' = 关闭, 非空 = 正在编辑该角色的种子 ──
  @State pickingRole: string = '';
  @State pickerHue: number = 0;
  @State pickerSaturation: number = 0;
  @State pickerValue: number = 0;

  @State showDeleteConfirm: boolean = false;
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
          return;
        }
      }

      // 新建: 默认名「主题 N」(N = 既有主题数 + 1)
      const count: number = loadCustomThemes(getContext(this)).length;
      this.isEditing = false;
      this.draftId = '';
      this.draftName = getContext(this).resourceManager.getStringSync($r('app.string.theme_custom_default_name', nextNumber > 0 ? nextNumber : count + 1));
      this.draftPrimary = DEFAULT_PRIMARY;
      this.draftSecondary = DEFAULT_SECONDARY;
      this.draftTertiary = DEFAULT_TERTIARY;
      this.draftSurfaceHue = DEFAULT_SURFACE_HUE;
      this.draftSurfaceChroma = DEFAULT_SURFACE_CHROMA;
    } catch (e) {
      console.error('CustomThemeEditorPage: aboutToAppear failed', e);
    }
  }

  // ── 系统返回键: 弹层开着时先关弹层, 都没开才退出编辑器 ──
  onBackPress(): boolean | void {
    if (this.pickingRole.length > 0) {
      this.pickingRole = '';
      return true;
    }
    if (this.showDeleteConfirm) {
      this.showDeleteConfirm = false;
      return true;
    }
    return false;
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
      createdAt: Math.floor(Date.now() / 1000)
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
      const id: string = draft.id.length > 0 ? draft.id : util.generateRandomUUID();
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
      await WidgetUpdater.refreshAll();
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_saved')) });
      router.back();
    } catch (e) {
      console.error('CustomThemeEditorPage: save failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_save_failed')) });
    }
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
      if (this.appThemeKey === `${CUSTOM_KEY_PREFIX}${id}`) {
        AppPrefs.setThemeKey(KEY_DEFAULT);
        SleepyThemeContext.fromPrefs(this.isDark, KEY_DEFAULT);
      }
      await WidgetUpdater.refreshAll();
      this.showDeleteConfirm = false;
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_deleted')) });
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
          onBack: (): void => { router.back(); },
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
            // ── 命名 ──
            TextInput({ text: this.draftName, placeholder: $r('app.string.theme_custom_name_label') })
              .width('100%')
              .fontSize(15)
              .fontColor(colors(this.isDark).onSurface)
              .placeholderColor(colors(this.isDark).onSurfaceVariant)
              .backgroundColor(colors(this.isDark).surfaceContainerHighest)
              .borderRadius(12)
              .padding(16)
              .onChange((value: string) => { this.draftName = value; });

            // ── 实时预览: 迷你课表样例(顶栏条 + 胶囊 + 卡片)用草稿派生 scheme 渲染 ──
            this.DraftPreview();

            // ── 三动作区 ──
            Column({ space: CARD_GAP }) {
              this.ActionEntry($r('app.media.ic_palette'), $r('app.string.theme_editor_from_seed'),
                $r('app.string.theme_editor_from_seed_desc'), false, () => { this.openPicker(ROLE_SEED_PRIMARY); });

              this.ActionEntry($r('app.media.ic_auto_awesome'), $r('app.string.theme_editor_random'),
                $r('app.string.theme_editor_random_desc'), false, () => { this.randomizeDraft(); });

              Column() {
                this.ActionEntry($r('app.media.ic_tune'), $r('app.string.theme_editor_manual'),
                  $r('app.string.theme_editor_manual_desc'), this.manualExpanded,
                  () => { this.manualExpanded = !this.manualExpanded; });

                // AccordionContent(expanded = manualExpanded)
                if (this.manualExpanded) {
                  Column({ space: CARD_GAP }) {
                    this.RoleRow($r('app.string.theme_role_primary'), $r('app.string.theme_role_primary_desc'),
                      this.draftPrimary, () => { this.openPicker(ROLE_PRIMARY); });
                    this.RoleRow($r('app.string.theme_role_secondary'), $r('app.string.theme_role_secondary_desc'),
                      this.draftSecondary, () => { this.openPicker(ROLE_SECONDARY); });
                    this.RoleRow($r('app.string.theme_role_tertiary'), $r('app.string.theme_role_tertiary_desc'),
                      this.draftTertiary, () => { this.openPicker(ROLE_TERTIARY); });
                    this.RoleRow($r('app.string.theme_role_surface'), $r('app.string.theme_role_surface_desc'),
                      surfacePreviewHex(this.draftSurfaceHue, this.draftSurfaceChroma),
                      () => { this.openPicker(ROLE_SURFACE); });
                  }.margin({ top: CARD_GAP });
                }
              }
            }

            // ── 底部动作: 保存 ──
            Button($r('app.string.save'))
              .width('100%')
              .height(BUTTON_CTA_HEIGHT)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(16)
              .onClick(() => { this.saveTheme(); });

            // ── 删除区(仅微调既有主题时; errorContainer 整宽色块, 禁描边) ──
            if (this.isEditing) {
              Button() {
                Row({ space: 8 }) {
                  Image($r('app.media.ic_delete'))
                    .width(18).height(18).fillColor(colors(this.isDark).onErrorContainer);
                  Text($r('app.string.delete'))
                    .fontSize(14).fontColor(colors(this.isDark).onErrorContainer);
                }
                .justifyContent(FlexAlign.Center);
              }
              .width('100%')
              .height(BUTTON_REGULAR_HEIGHT)
              .backgroundColor(colors(this.isDark).errorContainer)
              .borderRadius(16)
              .margin({ top: CARD_GAP })
              .onClick(() => { this.showDeleteConfirm = true; });
            }
          }
          .width('100%')
          .padding({ left: PAGE_INSET, right: PAGE_INSET, bottom: 32 });
        }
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
        Text(title).fontSize(14).lineHeight(20).fontWeight(600).fontColor(colors(this.isDark).onSurface);
        Text(desc).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).margin({ left: 12 }).alignItems(HorizontalAlign.Start);

      if (expanded) {
        Image($r('app.media.ic_chevron_up')).width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
      } else {
        Image($r('app.media.ic_chevron_down')).width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
      }
    }
    .width('100%')
    .padding(CARD_INSET)
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .onClick(onClick);
  }

  // ═══════════════════════════════════════════════════════════
  //  角色行 — 角色名 + 说明 + 当前色块, 点击弹取色器
  // ═══════════════════════════════════════════════════════════
  @Builder
  RoleRow(title: ResourceStr, desc: ResourceStr, swatchHex: string, onClick: () => void) {
    Row() {
      Column({ space: DESCRIPTION_GAP }) {
        Text(title).fontSize(14).lineHeight(20).fontWeight(600).fontColor(colors(this.isDark).onSurface);
        Text(desc).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);

      Row()
        .width(32).height(32).borderRadius(16)
        .backgroundColor(safeColor(swatchHex, colors(this.isDark).surfaceVariant))
        .margin({ left: 12 });
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .borderRadius(12)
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
    .borderRadius(16)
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
          .fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.previewScheme().onSurface)
          .margin({ left: 8 });
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(this.previewScheme().surfaceContainer);

      Column({ space: 8 }) {
        // 当前周胶囊(primary 族)
        Text($r('app.string.schedule_week_prefix', 8))
          .fontSize(12)
          .fontColor(this.previewScheme().onPrimary)
          .padding({ left: 12, right: 12, top: 4, bottom: 4 })
          .borderRadius(50)
          .backgroundColor(this.previewScheme().primary);

        // 课程卡样例(secondaryContainer 底 + tertiary 节次 chip)
        Column() {
          Text($r('app.string.theme_editor_preview_card_title'))
            .fontSize(14)
            .fontColor(this.previewScheme().onSecondaryContainer);
          Row({ space: 6 }) {
            Text('1-2')
              .fontSize(11)
              .fontColor(this.previewScheme().onTertiary)
              .padding({ left: 8, right: 8, top: 1, bottom: 1 })
              .borderRadius(50)
              .backgroundColor(this.previewScheme().tertiary);
            Text($r('app.string.theme_editor_preview_card_room'))
              .fontSize(12)
              .fontColor(this.previewScheme().onSecondaryContainer);
          }.margin({ top: 2 });
        }
        .width('100%')
        .padding(10)
        .borderRadius(12)
        .backgroundColor(this.previewScheme().secondaryContainer);
      }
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
      Column() {
        Text($r('app.string.course_field_color'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 12 });

        Column() {
          this.SVPanel();
          this.HueSlider();

          // 预览 + Hex
          Row() {
            Row()
              .width(40).height(40).borderRadius(20)
              .backgroundColor(hsvToHex(this.pickerHue, this.pickerSaturation, this.pickerValue))
              .border({
                width: 1,
                color: colors(this.isDark).outlineVariant,
                style: BorderStyle.Solid
              });
            Text(hsvToArgbHex(this.pickerHue, this.pickerSaturation, this.pickerValue))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ left: 12 });
          }
          .width('100%')
          .margin({ top: 12 });

          Row() {
            Button($r('app.string.cancel'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .backgroundColor('transparent')
              .onClick(() => { this.pickingRole = ''; });

            Button($r('app.string.ok'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(16)
              .margin({ left: 16 })
              .onClick(() => { this.confirmPicker(); });
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
          .margin({ top: 16 });
        }
        .padding({ left: 20, right: 20, bottom: 20 });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('92%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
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
    .borderRadius(16);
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

  /** 色相滑条 — 360° 彩虹水平条 */
  @Builder
  HueSlider() {
    Column() {
      Canvas(this.hueCanvasContext)
        .width('100%')
        .borderRadius(18)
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
    .height(36)
    .borderRadius(18)
    .margin({ top: 12 });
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
  }

  // ═══════════════════════════════════════════════════════════
  //  删除确认 — errorContainer 语义的破坏性确认
  // ═══════════════════════════════════════════════════════════
  @Builder
  DeleteConfirmDialog() {
    Column() {
      Column() {
        Text($r('app.string.theme_editor_delete_confirm'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 24, right: 24, top: 24 });

        Text($r('app.string.theme_editor_delete_confirm_body'))
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 24, right: 24, top: 12 })
          .maxLines(3);

        Row({ space: 12 }) {
          Button($r('app.string.cancel'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDeleteConfirm = false; });

          Button($r('app.string.delete'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onErrorContainer)
            .backgroundColor(colors(this.isDark).errorContainer)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.deleteTheme(); });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('80%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.showDeleteConfirm = false; });
  }
}

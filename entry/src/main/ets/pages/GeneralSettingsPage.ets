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
import { applyHighRefreshRate, maxSupportedRefreshRate } from '../utils/HighRefreshRate';
import { SegmentedSwitcher } from '../components/NavigationComponents';
import { UndoManager, getUndoDepth, setUndoDepth } from '../model/UndoManager';

@Entry
@Component
struct GeneralSettingsPage {
  @State language: string = 'zh-CN';
  /** 高刷新率开关 — 对齐 Android GeneralSettingsScreen 的 highRefresh 开关 */
  @State highRefresh: boolean = true;
  /** 撤回深度 — -1 无限 / 0 关闭 / N 保留 N 步 (对齐 Android undoDepth state) */
  @State undoDepth: number = UndoManager.DEFAULT_MAX_DEPTH;
  /** 指定步数档的输入内容 — 对齐 Android customDepth state (非正数档兜底显示 "5") */
  @State customDepth: string = '5';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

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
    const applied = applyHighRefreshRate(value);
    if (value) {
      if (applied > 0) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_refresh_applied', applied)) });
      } else {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_refresh_unknown_keep')) });
      }
    } else {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_refresh_released')) });
    }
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
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.mine_general'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // ── 语言 ──
          Column() {
            // 卡片标题 — Android SettingsLayout.kt:28 headingStyle = titleSmall(14sp) + SemiBold
            Text($r('app.string.settings_language'))
              .fontSize(14).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface)
              .margin({ bottom: 4 });
            this.LangRow('zh-CN', '简体中文', 0, 5);
            this.LangRow('zh-TW', '繁體中文', 1, 5);
            this.LangRow('en', 'English', 2, 5);
            this.LangRow('ja', '日本語', 3, 5);
            this.LangRow('es', 'Español', 4, 5);
          }.width('100%').padding(16).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 性能 (对齐 Android GeneralSettingsScreen 的 settings_performance 板块) ──
          this.SectionHeader($r('app.string.pg_section_performance'));

          Column() {
            Row() {
              Column() {
                // 行文本 — Android SettingsLayout.kt:29 itemStyle = bodyMedium(14sp)
                Text($r('app.string.settings_high_refresh')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                Text(this.highRefreshSubtitle()).fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
              }.layoutWeight(1).alignItems(HorizontalAlign.Start);
              Toggle({ type: ToggleType.Switch, isOn: this.highRefresh })
                .onChange((on: boolean) => { this.setHighRefresh(on); })
                .selectedColor(colors(this.isDark).primary);
            }
            .width('100%').padding({ top: 8, bottom: 8, left: 4, right: 4 });
          }.width('100%').padding(16).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 编辑操作 (对齐 Android GeneralSettingsScreen 的 settings_editing 板块) ──
          this.SectionHeader($r('app.string.pg_section_editing'));

          Column() {
            // 板块头 — 对齐 Android heading(撤回保留步数) + description(实验功能)
            Column() {
              // 卡片标题 — Android SettingsLayout.kt:28 headingStyle = titleSmall(14sp) + SemiBold
              Text($r('app.string.settings_undo_depth')).fontSize(14).fontWeight(FontWeight.Bold)
                .fontColor(colors(this.isDark).onSurface);
              Text($r('app.string.pg_undo_exp_desc')).fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4 });
            }

            // 行文本 — Android SettingsLayout.kt:29 itemStyle = bodyMedium(14sp)
            Text($r('app.string.pg_undo_mode_label')).fontSize(14)
              .fontColor(colors(this.isDark).onSurface).margin({ top: 12 });

            // 三档分段选择器 — 对齐 Android SegmentedSwitcher(关闭 / 指定步数 / 无限)
            // (Builder 调用返回 void, 不能链属性 — 用 Column 包一层挂 margin)
            Column() {
              this.UndoModeSwitcher()
            }.margin({ top: 8 });

            // 指定步数档显示数字输入框 — 对齐 Android `if (undoDepth > 0) { TextField }`
            if (this.undoDepth > 0) {
              this.UndoDepthInput()
            }
          }.width('100%').padding(16).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  /** 高刷新率副标题 — 如实说明鸿蒙端的机制与效果边界 */
  private highRefreshSubtitle(): string {
    const max = maxSupportedRefreshRate();
    if (max <= 0) {
      return getContext(this).resourceManager.getStringSync($r('app.string.pg_refresh_unavailable'));
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.pg_high_refresh_sub', max));
  }

  /** 三档分段选择器 Builder — 对齐 Android SegmentedSwitcher(options) */
  @Builder
  UndoModeSwitcher() {
    SegmentedSwitcher({
      labels: [
        getContext(this).resourceManager.getStringSync($r('app.string.action_close')),
        getContext(this).resourceManager.getStringSync($r('app.string.pg_undo_mode_fixed')),
        getContext(this).resourceManager.getStringSync($r('app.string.pg_undo_mode_infinite'))
      ],
      selectedIndex: this.undoModeIndex(),
      isDark: this.isDark,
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
    });
  }

  /**
   * 指定步数数字输入框 — 对齐 Android TextField: 仅数字、最多 6 位、
   * 有效值即时落深度, 无效值红框 + 提示(对齐 Android isError)。
   */
  @Builder
  UndoDepthInput() {
    Column() {
      Text($r('app.string.settings_undo_depth_label')).fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant).margin({ bottom: 6 });

      TextInput({ text: this.customDepth })
        .type(InputType.Number)
        .maxLength(6)
        .onChange((value: string) => {
          // 对齐 Android onValueChange: 只留数字、最多 6 位; 解析为正数才落深度
          const chars: string[] = value.split('');
          let digits: string = '';
          for (let i = 0; i < chars.length; i++) {
            const ch: string = chars[i];
            if (ch >= '0' && ch <= '9') {
              digits += ch;
            }
          }
          if (digits.length > 6) {
            digits = digits.substring(0, 6);
          }
          this.customDepth = digits;
          const parsed: number = Number.parseInt(digits);
          if (!isNaN(parsed) && parsed > 0) {
            this.applyUndoDepth(parsed);
          }
        })
        .width('100%')
        .height(40)
        .borderRadius(12)
        .backgroundColor(colors(this.isDark).surfaceContainerHighest)
        .border({
          width: 1,
          color: this.undoDepthInputValid() ? colors(this.isDark).outlineVariant : colors(this.isDark).error
        });

      Text($r('app.string.pg_undo_depth_hint')).fontSize(12)
        .fontColor(this.undoDepthInputValid() ? colors(this.isDark).onSurfaceVariant : colors(this.isDark).error)
        .margin({ top: 6 });
    }.width('100%').margin({ top: 12 });
  }

  // 分组标题 — Android SettingsLayout.kt:28 headingStyle = titleSmall(14sp) + SemiBold
  @Builder SectionHeader(title: ResourceStr) {
    Text(title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onBackground)
      .width('100%').padding({ top: 8, left: 4 });
  }

  @Builder LangRow(code: string, display: string, idx: number, total: number) {
    Column() {
      Row() {
        // 行文本 — Android SettingsLayout.kt:29 itemStyle = bodyMedium(14sp)
        Text(display).fontSize(14)
          .fontColor(this.language === code ? colors(this.isDark).primary : colors(this.isDark).onSurface)
          .layoutWeight(1);
        if (this.language === code) {
          Text('✓').fontSize(16).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
        }
      }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 })
       .onClick(() => {
        this.language = code;
        AppPrefs.setLanguage(code);
        i18n.System.setAppPreferredLanguage(code);
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_lang_switched', display)) });
      });
      if (idx < total - 1) {
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
      }
    }
  }
}

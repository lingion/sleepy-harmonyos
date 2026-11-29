/**
 * GeneralSettingsPage — 通用设置
 * 完整翻译 GeneralSettingsScreen.kt (118L)
 * 决策 D1 L1 ⑤: 暂仅「语言」1 项。
 */
import { router, promptAction } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

@Entry
@Component
struct GeneralSettingsPage {
  @State language: string = 'zh-CN';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
    this.language = AppPrefs.getLanguage();
  }

  build() {
    Column() {
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text('通用')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column() {
          Column() {
            Text('语言 / Language')
              .fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface)
              .margin({ bottom: 4 });
            this.LangRow('zh-CN', '简体中文', 0, 5);
            this.LangRow('zh-TW', '繁體中文', 1, 5);
            this.LangRow('en', 'English', 2, 5);
            this.LangRow('ja', '日本語', 3, 5);
            this.LangRow('es', 'Español', 4, 5);
          }.width('100%').padding(16).borderRadius(20)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder LangRow(code: string, display: string, idx: number, total: number) {
    Column() {
      Row() {
        Text(display).fontSize(15)
          .fontColor(this.language === code ? colors(this.isDark).primary : colors(this.isDark).onSurface)
          .layoutWeight(1);
        if (this.language === code) {
          Text('✓').fontSize(16).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
        }
      }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 })
       .onClick(() => {
        this.language = code;
        AppPrefs.setLanguage(code);
        promptAction.showToast({ message: `语言已切换为${display}` });
      });
      if (idx < total - 1) {
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
      }
    }
  }
}

/**
 * AboutPage — 关于
 * 完整翻译 AboutScreen.kt (367L)
 * 保留: App 名 + 版本 + 版本信息卡 + 作者卡 + 源码卡 + 许可卡
 * 平台差异: Android 的「获取更新」卡依赖 APK 下载(UpdateManager 下载 GitHub/镜像 APK),
 *           HarmonyOS 无 APK 分发(经 AppGallery 更新), 故省略该卡。
 */
import { router } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { AppPrefs } from '../utils/AppPrefs';
import { getVersionName, getVersionCode } from '../utils/VersionUtils';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

@Entry
@Component
struct AboutPage {
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
  }

  private openLink(url: string): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.default'],
      uri: url
    };
    ctx.startAbility(want);
  }

  build() {
    Column() {
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text('关于')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // ── App 名 + 版本 ──
          Column() {
            Text('Sleepy 课程表')
              .fontSize(24).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Text(`v${getVersionName()}`)
              .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 4 });
          }
          .width('100%').alignItems(HorizontalAlign.Center).padding({ top: 8, bottom: 8 });

          // ── 版本信息卡 ──
          Column() {
            Row() {
              Image($r('sys.symbol.exclamationmark_circle')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text('版本信息')
                  .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
                Text(`版本 ${getVersionName()}（构建 ${getVersionCode()}）`)
                  .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
              }.margin({ left: 12 });
            }
          }
          .width('100%').padding(20).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer)
          .alignItems(HorizontalAlign.Start);

          // ── 作者卡 ──
          Column() {
            Row() {
              Image($r('sys.symbol.person')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text('作者')
                  .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
                Text('Lingion')
                  .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
              Image($r('sys.symbol.arrow_up_right')).width(20).height(20)
                .fillColor(colors(this.isDark).primary)
                .onClick(() => { this.openLink('https://github.com/lingion'); });
            }
          }
          .width('100%').padding(20).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 源码卡 ──
          Column() {
            Row() {
              Image($r('sys.symbol.list_bullet')).width(24).height(24).fillColor(colors(this.isDark).primary);
              Column() {
                Text('开源地址')
                  .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
                Text('github.com/lingion/sleepy')
                  .fontSize(13).fontColor(colors(this.isDark).primary).decoration({ type: TextDecorationType.Underline });
              }.margin({ left: 12 }).layoutWeight(1).alignItems(HorizontalAlign.Start);
              Image($r('sys.symbol.arrow_up_right')).width(20).height(20)
                .fillColor(colors(this.isDark).primary)
                .onClick(() => { this.openLink('https://github.com/lingion/sleepy'); });
            }
          }
          .width('100%').padding(20).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 许可卡 ──
          Column() {
            Text('开源声明')
              .fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface);
            Text('Sleepy 是一款开源的智能课表应用，源代码基于 GNU General Public License v3.0 协议发布。任何人都可以自由使用、修改和分发本软件。欢迎通过 GitHub 参与贡献。')
              .fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 8 })
              .lineHeight(20);
          }
          .width('100%').padding(20).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer)
          .alignItems(HorizontalAlign.Start);
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }
}

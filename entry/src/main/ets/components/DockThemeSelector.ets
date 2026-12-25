import { readPref, writePref, KEY_UI_STYLE, KEY_DOCK_THEME } from '../utils/AppPrefs';
import { SettingsChoiceControl } from './SettingsCards';
import { SettingsSectionTitle } from './SettingsLayout';

export const STORAGE_KEY_DOCK_THEME: string = 'sleepy_dock_theme';
export const DOCK_THEME_CLASSIC: string = 'classic';
export const DOCK_THEME_LIQUID_GLASS: string = 'liquid_glass';

/** 读取界面风格; 新键缺省时回退旧键 dock_theme, 与安卓 AppPrefs.getUiStyle 一致 */
function storedDockTheme(context: Context): string {
  return readPref<string>(context, KEY_UI_STYLE, readPref<string>(context, KEY_DOCK_THEME, DOCK_THEME_CLASSIC));
}

/** 把已保存的界面风格发布到 AppStorage。冷启动和恢复备份后都要调, 各页面只认 AppStorage。 */
export function publishDockThemePref(context: Context): void {
  AppStorage.setOrCreate<string>(STORAGE_KEY_DOCK_THEME, storedDockTheme(context));
}

@Component
export struct DockThemeSelector {
  @StorageLink(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  aboutToAppear(): void {
    this.dockTheme = storedDockTheme(getContext(this));
  }

  private selectTheme(index: number): void {
    const next: string = index === 1 ? DOCK_THEME_LIQUID_GLASS : DOCK_THEME_CLASSIC;
    if (next !== this.dockTheme) {
      writePref(getContext(this), KEY_UI_STYLE, next);
      this.dockTheme = next;
    }
  }

  build() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.appearance_section_dock_theme') });
      SettingsChoiceControl({
        labels: [
          getContext(this).resourceManager.getStringSync($r('app.string.dock_theme_classic')),
          getContext(this).resourceManager.getStringSync($r('app.string.dock_theme_liquid_glass'))
        ],
        badges: [
          '',
          getContext(this).resourceManager.getStringSync($r('app.string.dock_theme_experimental'))
        ],
        selectedIndex: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 1 : 0,
        onPage: true,
        onSelect: (index: number): void => { this.selectTheme(index); }
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

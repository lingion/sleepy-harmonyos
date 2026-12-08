import { readPref, writePref, KEY_UI_STYLE, KEY_DOCK_THEME } from '../utils/AppPrefs';
import { SegmentedSwitcher } from './SegmentedSwitcher';
import { SettingsLayout } from './SettingsLayout';
import { colors, STORAGE_KEY_IS_DARK } from '../theme/Theme';

export const STORAGE_KEY_DOCK_THEME: string = 'sleepy_dock_theme';
export const DOCK_THEME_CLASSIC: string = 'classic';
export const DOCK_THEME_LIQUID_GLASS: string = 'liquid_glass';

@Component
export struct DockThemeSelector {
  @StorageLink(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;

  aboutToAppear(): void {
    this.dockTheme = readPref<string>(getContext(this), KEY_UI_STYLE, readPref<string>(getContext(this), KEY_DOCK_THEME, DOCK_THEME_CLASSIC));
  }

  private selectTheme(index: number): void {
    const next: string = index === 1 ? DOCK_THEME_LIQUID_GLASS : DOCK_THEME_CLASSIC;
    if (next !== this.dockTheme) {
      writePref(getContext(this), KEY_UI_STYLE, next);
      this.dockTheme = next;
    }
  }

  build() {
    Column({ space: SettingsLayout.headerGap }) {
      Text($r('app.string.appearance_section_dock_theme'))
        .fontSize(SettingsLayout.headingStyle.fontSize)
        .lineHeight(SettingsLayout.headingStyle.lineHeight)
        .fontWeight(SettingsLayout.headingStyle.fontWeight)
        .fontColor(colors(this.isDark).onSurface)
      SegmentedSwitcher({
        labels: [
          getContext(this).resourceManager.getStringSync($r('app.string.dock_theme_classic')),
          getContext(this).resourceManager.getStringSync($r('app.string.dock_theme_liquid_glass'))
        ],
        badges: [
          '',
          getContext(this).resourceManager.getStringSync($r('app.string.dock_theme_experimental'))
        ],
        selectedIndex: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 1 : 0,
        isDark: this.isDark,
        onSelect: (index: number): void => { this.selectTheme(index); }
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

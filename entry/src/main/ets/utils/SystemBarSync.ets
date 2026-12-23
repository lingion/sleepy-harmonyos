/**
 * SystemBarSync — 状态栏文字与窗口底色跟随应用主题
 *
 * 应用能单独切深浅, 系统只按自己的深浅给状态栏上色; 不同步就会出现浅底白字或深底黑字。
 * 语义对照 Android Theme.kt: darkTheme 变化时按当前主题重新设置系统栏。
 */
import { window } from '@kit.ArkUI';
import { colors, setThemeAppliedListener, SleepyThemeContext } from '../theme/Theme';

let mainWindow: window.Window | null = null;

function applyToWindow(): void {
  const target: window.Window | null = mainWindow;
  if (target === null) {
    return;
  }
  const dark: boolean = SleepyThemeContext.isDark;
  try {
    target.setWindowSystemBarProperties({
      statusBarContentColor: dark ? '#FFFFFFFF' : '#FF000000'
    }).catch((e: Error): void => {
      console.error('SystemBarSync: set status bar failed', e);
    });
    target.setWindowBackgroundColor(colors(dark).background);
  } catch (e) {
    console.error('SystemBarSync: apply failed', e);
  }
}

/** 页面加载完成后调用: 立即套用一次, 之后主题每次变化都重新套用 */
export function startSystemBarSync(target: window.Window): void {
  mainWindow = target;
  setThemeAppliedListener(applyToWindow);
  applyToWindow();
}

export function stopSystemBarSync(): void {
  mainWindow = null;
  setThemeAppliedListener(null);
}

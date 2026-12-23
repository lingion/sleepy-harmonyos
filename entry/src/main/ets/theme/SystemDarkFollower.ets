/**
 * SystemDarkFollower — 系统深浅变化监听
 *
 * 对齐 Android MainActivity 的 isSystemInDarkTheme() 重算: 系统切换深浅时,
 * 跟随系统档立即重算界面颜色并刷新小组件。
 * 信号源用应用级 environment 回调 (EnvironmentCallback.onConfigurationUpdated),
 * 与页面生命周期无关, 停留在任何子页都能收到。
 */
import { application, Configuration, ConfigurationConstant, EnvironmentCallback, AbilityConstant } from '@kit.AbilityKit';

let registered: boolean = false;

/** 注册一次系统深浅监听; 重复调用不重复注册, 平台不支持时只记日志 */
export function startSystemDarkFollower(onChange: (systemDark: boolean) => void): void {
  if (registered) {
    return;
  }
  try {
    const callback: EnvironmentCallback = {
      onConfigurationUpdated(config: Configuration): void {
        const mode: ConfigurationConstant.ColorMode | undefined = config.colorMode;
        if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
          onChange(true);
        } else if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
          onChange(false);
        }
      },
      onMemoryLevel(level: AbilityConstant.MemoryLevel): void {
        console.info(`SystemDarkFollower: memory level ${level}`);
      }
    };
    application.getApplicationContext().on('environment', callback);
    registered = true;
  } catch (e) {
    console.error('SystemDarkFollower: register failed', e);
  }
}

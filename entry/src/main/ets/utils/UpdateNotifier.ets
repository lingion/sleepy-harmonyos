/**
 * UpdateNotifier — 冷启动静默检查更新 + 更新提醒状态。
 *
 * 与 Android 的差异: Android 查自己仓库的 GitHub Releases 并下载 APK;
 * 鸿蒙版由应用市场分发, 版本号也与 Android 不同步, 所以查询和安装都走应用市场的 updateManager。
 */
import { promptAction } from '@kit.ArkUI';
import { common, Context } from '@kit.AbilityKit';
import { updateManager } from '@kit.StoreKit';
import { isUpdateCheckEnabled, readPref, writePref, KEY_UPDATE_NOTICE_DISMISSED_VERSION } from './AppPrefs';

const TAG_KEY: string = 'sleepy_update_available_version';
const NOTICE_KEY: string = 'sleepy_update_notice_visible';

/** 向应用市场查新版: 有新版返回版本名, 没有返回空串; 查询失败抛出 */
export async function checkStoreUpdate(context: Context): Promise<string> {
  const result: updateManager.CheckUpdateResult =
    await updateManager.checkAppUpdate(context as common.UIAbilityContext);
  if (result.updateAvailable !== updateManager.UpdateAvailableCode.LATER_VERSION_EXIST) {
    return '';
  }
  // 版本名是可选字段, 缺失时退到版本号, 有新版就不能返回空串
  const name: string = result.versionName ?? '';
  return name.length > 0 ? name : `${result.versionCode ?? '?'}`;
}

/** 打开应用市场的更新弹窗; 打不开时给提示, 不让点击石沉大海 */
export async function showStoreUpdate(context: Context): Promise<void> {
  try {
    const code: updateManager.ShowUpdateResultCode =
      await updateManager.showUpdateDialog(context as common.UIAbilityContext);
    if (code === updateManager.ShowUpdateResultCode.SHOW_DIALOG_SUCCESS) {
      return;
    }
    console.error(`UpdateNotifier: showUpdateDialog returned ${code}`);
  } catch (e) {
    console.error(`UpdateNotifier: showUpdateDialog failed ${JSON.stringify(e)}`);
  }
  promptAction.showToast({
    message: context.resourceManager.getStringSync($r('app.string.about_update_store_failed'))
  });
}

/** 用户关掉提醒 — 记住已忽略的版本 */
export function dismissUpdateNotice(context: Context, version: string): void {
  writePref(context, KEY_UPDATE_NOTICE_DISMISSED_VERSION, version);
  AppStorage.setOrCreate<boolean>(NOTICE_KEY, false);
}

/** 关闭自动检查后清空状态 — 提醒立即消失 */
export function clearUpdateCache(): void {
  AppStorage.setOrCreate<string>(TAG_KEY, '');
  AppStorage.setOrCreate<boolean>(NOTICE_KEY, false);
}

/** 冷启动静默检查 — 同意隐私政策后调用; 关闭开关则不查; 失败由调用方记日志 */
export async function maybeCheckOnStart(context: Context): Promise<void> {
  if (!isUpdateCheckEnabled(context)) {
    return;
  }
  const version: string = await checkStoreUpdate(context);
  if (version.length > 0) {
    AppStorage.setOrCreate<string>(TAG_KEY, version);
    const dismissed: string = readPref(context, KEY_UPDATE_NOTICE_DISMISSED_VERSION, '');
    AppStorage.setOrCreate<boolean>(NOTICE_KEY, version !== dismissed);
  }
}

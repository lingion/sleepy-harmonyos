/**
 * PrivacyConsent — 首次启动隐私政策同意闸门
 *
 * 来由: AGC 审核 1.1.0 问题2「首次启动未明确提示用户阅读隐私政策」(《审核指南》7.5)。
 *
 * - 同意记录: AppPrefs `privacy_consent_version` = 已同意的政策版本号。政策有实质变更时把
 *   PRIVACY_POLICY_VERSION +1, 已同意旧版的用户下次启动会再次看到同意弹窗。
 * - 同意前不做需要事先告知的处理: 不初始化 AGConnect SDK、不联网检查更新、不申请通知权限、
 *   不推外部导入页、不执行卡片深链跳转; 用户点「同意」后由 MainPage 补跑。
 * - EntryAbility.onCreate 把「是否待同意」发布到 AppStorage, MainPage 首帧即可挂上弹窗,
 *   不会先露出可操作的界面。
 */
import { promptAction } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { initialize } from '@hw-agconnect/hmcore';
import { AGConnectConfig } from '../AGConnectConfig';
import { readPref, writePref } from './AppPrefs';
import { maybeCheckOnStart } from './UpdateNotifier';
import { preloadHolidayData } from './HolidayManager';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { ensureNotificationPermission, reconcileLiveCard } from './LiveCard';
import { openExternalImportPage } from '../entryability/ExternalImport';

const TAG = 'PrivacyConsent';
const DOMAIN = 0x0001;

/** 当前隐私政策版本 — 政策有实质变更时 +1。 */
export const PRIVACY_POLICY_VERSION: number = 1;
/** 隐私政策地址 — 必须与 AGC「隐私政策网址」登记值一致 (关于页与同意弹窗共用)。 */
export const PRIVACY_POLICY_URL: string = 'https://sleepy.qdp.qzz.io/privacy';
export const KEY_PRIVACY_CONSENT_VERSION: string = 'privacy_consent_version';
/** AppStorage 键: true = 尚未同意当前版本政策, MainPage 需挂载同意弹窗。 */
export const STORAGE_KEY_PRIVACY_CONSENT_PENDING: string = 'sleepy_privacy_consent_pending';

/** 是否已同意当前版本的隐私政策。 */
export function hasPrivacyConsent(context: Context): boolean {
  return readPref<number>(context, KEY_PRIVACY_CONSENT_VERSION, 0) >= PRIVACY_POLICY_VERSION;
}

/** 冷启动发布同意状态到 AppStorage, 返回是否已同意。 */
export function publishPrivacyConsentState(context: Context): boolean {
  const consented: boolean = hasPrivacyConsent(context);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_PRIVACY_CONSENT_PENDING, !consented);
  return consented;
}

/** 记录用户已同意当前版本政策, 并撤下同意弹窗。 */
export function recordPrivacyConsent(context: Context): void {
  writePref(context, KEY_PRIVACY_CONSENT_VERSION, PRIVACY_POLICY_VERSION);
  AppStorage.setOrCreate<boolean>(STORAGE_KEY_PRIVACY_CONSENT_PENDING, false);
}

/**
 * 只能在同意后执行的启动动作: AGConnect 初始化 + 启动静默检查更新 + 节假日预取
 * (检查更新开关关闭时内部不联网, 失败静默; 对齐 Android MainActivity.onCreate)。
 */
export function runConsentGatedStartup(context: common.UIAbilityContext): void {
  // AGConnect 初始化 — 配置文件字节与 AGC 下载文件一致, 初始化失败只降级日志。
  try {
    initialize(context, AGConnectConfig.load(context));
  } catch (e) {
    hilog.warn(DOMAIN, TAG, `AGConnect initialize failed: ${e}`);
  }
  maybeCheckOnStart(context).catch((e: Error): void => {
    hilog.warn(DOMAIN, TAG, `maybeCheckOnStart failed: ${e.message}`);
  });
  // 后台预取今明两年节假日 — 对齐 Android SleepyApp.onCreate 的 HolidayManager.preload
  preloadHolidayData(context).catch((e: Error): void => {
    hilog.warn(DOMAIN, TAG, `preloadHolidayData failed: ${e.message}`);
  });
}

/**
 * 用户刚点「同意」后补跑冷启动被闸住的动作: gated startup + 提醒排程 + 通知权限 +
 * 实况卡片对账 + 在途外部导入页。各步失败只记日志。
 */
export function runPostConsentStartup(context: common.UIAbilityContext): void {
  runConsentGatedStartup(context);
  new CourseNotificationScheduler(context).scheduleAll().catch((e: Error): void => {
    hilog.warn(DOMAIN, TAG, `scheduleAll failed: ${e.message}`);
  });
  ensureNotificationPermission(context).catch((e: Error): void => {
    hilog.warn(DOMAIN, TAG, `ensureNotificationPermission failed: ${e.message}`);
  });
  reconcileLiveCard(context).catch((e: Error): void => {
    hilog.warn(DOMAIN, TAG, `reconcileLiveCard failed: ${e.message}`);
  });
  openExternalImportPage(context).catch((e: Error): void => {
    hilog.warn(DOMAIN, TAG, `openExternalImportPage failed: ${e.message}`);
  });
}

/** 用系统浏览器打开隐私政策 (同意前也可查看; 打开失败只记日志)。 */
export function openPrivacyPolicy(context: common.UIAbilityContext): void {
  const want: Want = {
    action: 'ohos.want.action.viewData',
    entities: ['entity.system.default'],
    uri: PRIVACY_POLICY_URL
  };
  context.startAbility(want).catch((e: BusinessError): void => {
    hilog.warn(DOMAIN, TAG, `open privacy policy failed: ${e.code} ${e.message}`);
    try {
      promptAction.showToast({
        message: context.resourceManager.getStringSync($r('app.string.open_link_failed'))
      });
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'show open link failure failed');
    }
  });
}

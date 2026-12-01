/**
 * UpdateNotifier — 冷启动静默检查更新 + 通知横幅状态 (对齐 Android util/UpdateNotifier.kt
 * + UpdateNoticeCore.kt 的鸿蒙端等价物)。
 *
 * 与 Android 的差异 (如实):
 * - Android UpdateManager.fetchUpdateInfo 走 GitHub API + 镜像回退; 鸿蒙端 AboutPage 已有
 *   页面级取版链, 这里按同址镜像 release 页取 tag + 强制更新标记 (release body 渲染进
 *   页面 HTML, 含 SLEEPY_FORCE_UPDATE=true 即强制), 不再复制整条 UpdateManager。
 * - Android 横幅在 SleepyNavHost 全局; 鸿蒙端横幅挂在 MainPage 顶部 (同为全局壳层)。
 */
import { http } from '@kit.NetworkKit';
import { common, Want, Context } from '@kit.AbilityKit';
import { getVersionName, compareVersion } from './VersionUtils';
import {
  isUpdateCheckEnabled, readPref, writePref,
  KEY_UPDATE_NOTICE_DISMISSED_VERSION
} from './AppPrefs';

const MIRROR_RELEASE_PAGE: string =
  'https://gh.qdp.qzz.io/https://github.com/lingion/sleepy/releases/latest';
const DIRECT_RELEASE_PAGE: string = 'https://github.com/lingion/sleepy/releases/latest';
const TAG_KEY: string = 'sleepy_update_available_version';
const NOTICE_KEY: string = 'sleepy_update_notice_visible';
/** 强制更新标记 — Android util/UpdateInfo.kt FORCE_FLAG 同值 (release body 含此串即提示) */
const FORCE_FLAG: string = 'SLEEPY_FORCE_UPDATE=true';

/** 横幅可见性 — MainPage 订阅此键渲染/隐藏横幅 */
export function publishUpdateNotice(context: Context): void {
  const available: string = AppStorage.get<string>(TAG_KEY) ?? '';
  const dismissed: string = readPref(context, KEY_UPDATE_NOTICE_DISMISSED_VERSION, '');
  AppStorage.setOrCreate<string>(TAG_KEY, available);
  AppStorage.setOrCreate<boolean>(NOTICE_KEY, available.length > 0 && available !== dismissed);
}

/** 用户点横幅「不再提醒」— 记已忽略版本 (Android UpdateNotifier.dismiss 同款) */
export function dismissUpdateNotice(context: Context, version: string): void {
  writePref(context, KEY_UPDATE_NOTICE_DISMISSED_VERSION, version);
  AppStorage.setOrCreate<boolean>(NOTICE_KEY, false);
}

/** 用户点横幅 — 打开 release 页 (startAbility viewData Want, 鸿蒙无 Intent ACTION_VIEW);
 *  传 version 时精确跳 v<version> tag 页 (Android AboutScreen UpdateBanner 口径), 空串回 latest。 */
export function openReleasePage(context: Context, version: string = ''): void {
  try {
    const uri: string = version.length > 0
      ? 'https://github.com/lingion/sleepy/releases/tag/v' + version
      : DIRECT_RELEASE_PAGE;
    const want: Want = { action: 'ohos.want.action.viewData', uri: uri };
    (context as common.UIAbilityContext).startAbility(want);
  } catch (e) {
    console.error('UpdateNotifier: openReleasePage failed');
  }
}

/** 关闭开关后清空缓存 — 高亮立即消失 (Android UpdateNotifier.clearCache 同款) */
export function clearUpdateCache(): void {
  AppStorage.setOrCreate<string>(TAG_KEY, '');
  AppStorage.setOrCreate<boolean>(NOTICE_KEY, false);
}

/** 一次 release 检查结果 — Android UpdateInfo (version / isUpdateAvailable) 鸿蒙端投影 */
class ReleaseCheck {
  version: string;
  force: boolean;

  constructor(version: string, force: boolean) {
    this.version = version;
    this.force = force;
  }
}

/** 冷启动静默检查 — EntryAbility.onCreate 调用; 关闭开关则不拉远端; 失败静默 */
export async function maybeCheckOnStart(context: Context): Promise<void> {
  if (!isUpdateCheckEnabled(context)) {
    return;
  }
  const current: string = getVersionName();
  const info: ReleaseCheck = await fetchReleaseInfo();
  // Android UpdateInfo.kt:48-50: isUpdateAvailable = force || 版本更大
  // (同版本号带强制标记也提示); 横幅闸门另要求 version 非空且未被该版本 dismiss。
  if (info.version.length > 0 && (info.force || compareVersion(info.version, current) > 0)) {
    AppStorage.setOrCreate<string>(TAG_KEY, info.version);
    const dismissed: string = readPref(context, KEY_UPDATE_NOTICE_DISMISSED_VERSION, '');
    AppStorage.setOrCreate<boolean>(NOTICE_KEY, info.version !== dismissed);
  }
}

/** 取最新 release 信息 — 镜像页优先, 直连回退一次 (与 AboutPage.checkUpdate 同语义) */
async function fetchReleaseInfo(): Promise<ReleaseCheck> {
  const fromMirror: ReleaseCheck = await fetchTagAndForceFromPage(MIRROR_RELEASE_PAGE);
  if (fromMirror.version.length > 0) {
    return fromMirror;
  }
  return fetchTagAndForceFromPage(DIRECT_RELEASE_PAGE);
}

/** 拉 release 页提取 tag + 强制更新标记 — release body 渲染进页面 HTML, 含 FORCE_FLAG 即强制 */
async function fetchTagAndForceFromPage(url: string): Promise<ReleaseCheck> {
  try {
    const client = http.createHttp();
    const resp = await client.request(url, { method: http.RequestMethod.GET, connectTimeout: 8000, readTimeout: 8000 });
    client.destroy();
    const text: string = typeof resp.result === 'string' ? resp.result : '';
    return new ReleaseCheck(extractTag(text), text.indexOf(FORCE_FLAG) >= 0);
  } catch (e) {
    return new ReleaseCheck('', false);
  }
}

/** 手工字符扫描取 tag — 禁 regex 字面量, 找 "/releases/tag/v" 后的版本串 */
function extractTag(text: string): string {
  const marker: string = '/releases/tag/v';
  let idx: number = text.indexOf(marker);
  if (idx < 0) {
    return '';
  }
  let start: number = idx + marker.length;
  let out: string = '';
  while (start < text.length) {
    const ch: string = text.charAt(start);
    const isVer: boolean = (ch >= '0' && ch <= '9') || ch === '.';
    if (!isVer) {
      break;
    }
    out += ch;
    start++;
  }
  return out;
}

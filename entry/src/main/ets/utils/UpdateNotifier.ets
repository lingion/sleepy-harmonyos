import { promptAction } from '@kit.ArkUI';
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
  'https://gh.qdp.qzz.io/lingion/sleepy/releases/latest';
const DIRECT_RELEASE_PAGE: string = 'https://github.com/lingion/sleepy/releases/latest';
const TAG_KEY: string = 'sleepy_update_available_version';
const NOTICE_KEY: string = 'sleepy_update_notice_visible';
/** 强制更新标记 — Android util/UpdateInfo.kt FORCE_FLAG 同值 (release body 含此串即提示) */
const FORCE_FLAG: string = 'SLEEPY_FORCE_UPDATE=true';

// ── 镜像 release 页 changelog 提取 (Android util/UpdateInfo.kt:80-140 1:1 移植) ──
// Android UpdateManager.kt:67 镜像回退用 parseMirrorPage(page, tag) 从页面
// markdown-body 块提取 changelog; 鸿蒙镜像回退此前恒用内嵌文案, 这里补齐纯函数。
// 消费端: AboutPage.fetchFromMirrorPage (空串回退 EMBEDDED_CHANGELOG 保持既有兜底)。

/**
 * 从镜像 release 页 HTML 提取 changelog, 转成 Markdown。
 * GitHub release 页把正文放在 <div class="markdown-body ..."> 里 (渲染后的 HTML)。
 * 取第一个 markdown-body 块做块级/行内两级转换; 找不到块 (404/结构变化) 返回空串,
 * 调用方回退到内嵌文案而不是崩。
 * 已知局限 (与 Android 相同): markdown-body 内嵌套 <div> (如 <details>) 会在第一个
 * </div> 被截断; 纯文本+列表的 release notes (本项目情况) 不受影响。
 * [tag] 参数保留 Android 签名形态 (kt 实现未消费), 不参与提取。
 */
export function parseMirrorPage(pageHtml: string, tag: string): string {
  // 只认含 markdown-body 的 div 开标签 (GitHub 固定写法, 前面可能带 data-* 属性)
  const open: RegExpMatchArray | null =
    pageHtml.match(new RegExp('<div\\b[^>]*class="[^"]*markdown-body[^"]*"[^>]*>'));
  if (open === null || open.index === undefined) {
    return '';
  }
  const rest: string = pageHtml.substring(open.index + open[0].length);
  const close: number = rest.indexOf('</div>');
  if (close < 0) {
    return '';
  }
  return htmlToMarkdown(rest.substring(0, close)).trim();
}

/** 块级 + 行内两级 HTML→Markdown。只覆盖 GitHub release notes 用到的标签。 */
export function htmlToMarkdown(html: string): string {
  let s: string = html;
  // 块级: 标题、列表项、段落 → 前缀 + 换行
  s = replaceAllRegex(s, new RegExp('<h([1-6])[^>]*>([\\s\\S]*?)</h\\1>', 'g'),
    (m: RegExpExecArray): string => {
      const hashes: string = '#'.repeat(parseInt(m[1]));
      return '\n\n' + hashes + ' ' + m[2].trim() + '\n\n';
    });
  s = replaceAllRegex(s, new RegExp('<li[^>]*>([\\s\\S]*?)</li>', 'g'),
    (m: RegExpExecArray): string => {
      // Astro/marked wraps list-item contents in <p> when a list follows
      // other block content. Unwrap those paragraphs before emitting the
      // Markdown bullet; otherwise the result becomes a bare "-" paragraph
      // followed by a separate paragraph, breaking the mirror fallback.
      const content: string = m[1].replace(new RegExp('</?p\\b[^>]*>', 'g'), '').trim();
      return '\n- ' + content;
    });
  s = s.replace(new RegExp('</?[uo]l[^>]*>', 'g'), '\n');
  s = replaceAllRegex(s, new RegExp('<p[^>]*>([\\s\\S]*?)</p>', 'g'),
    (m: RegExpExecArray): string => {
      return '\n\n' + m[1].trim() + '\n\n';
    });
  // 行内: 加粗、斜体、代码、链接 (链接必须在其它行内标签之后, 避免 href 里的 ** 被误转)
  s = replaceAllRegex(s, new RegExp('<(strong|b)[^>]*>([\\s\\S]*?)</\\1>', 'g'),
    (m: RegExpExecArray): string => {
      return '**' + m[2].trim() + '**';
    });
  s = replaceAllRegex(s, new RegExp('<(em|i)[^>]*>([\\s\\S]*?)</\\1>', 'g'),
    (m: RegExpExecArray): string => {
      return '*' + m[2].trim() + '*';
    });
  s = replaceAllRegex(s, new RegExp('<code[^>]*>([\\s\\S]*?)</code>', 'g'),
    (m: RegExpExecArray): string => {
      return '`' + m[1].trim() + '`';
    });
  s = replaceAllRegex(s, new RegExp('<a\\b[^>]*href="([^"]*)"[^>]*>([\\s\\S]*?)</a>', 'g'),
    (m: RegExpExecArray): string => {
      return '[' + m[2].trim() + '](' + m[1] + ')';
    });
  // 剥掉剩余任何标签 (div/span/hr/br/img/svg...), 保留文本
  s = s.replace(new RegExp('<[^>]+>', 'g'), '');
  s = decodeEntities(s);
  // 压掉多余空行 (转换产生的 \n\n\n... 收敛到最多两个)
  return s.replace(new RegExp('\\n{3,}', 'g'), '\n\n');
}

/** Regex.replace(RegexOption.DOT_MATCHES_ALL) 的回调替换等价 — exec 循环拼接 */
function replaceAllRegex(input: string, pattern: RegExp,
  transform: (m: RegExpExecArray) => string): string {
  let out: string = '';
  let last: number = 0;
  let m: RegExpExecArray | null = pattern.exec(input);
  while (m !== null) {
    out += input.substring(last, m.index) + transform(m);
    last = m.index + m[0].length;
    if (m[0].length === 0) {
      // 空匹配防死循环: 原样带过一个字符再续扫 (Kotlin replace 同语义)
      if (last < input.length) {
        out += input.charAt(last);
        last++;
        pattern.lastIndex = last;
      } else {
        break;
      }
    }
    m = pattern.exec(input);
  }
  out += input.substring(last);
  return out;
}

/** HTML 实体解码 — Android UpdateInfo.kt:132-139 decodeEntities 逐项同序 */
function decodeEntities(s: string): string {
  return s
    .replace(new RegExp('&amp;', 'g'), '&')
    .replace(new RegExp('&lt;', 'g'), '<')
    .replace(new RegExp('&gt;', 'g'), '>')
    .replace(new RegExp('&quot;', 'g'), '"')
    .replace(new RegExp('&#39;', 'g'), "'")
    .replace(new RegExp('&apos;', 'g'), "'")
    .replace(new RegExp('&nbsp;', 'g'), ' ');
}

/** 镜像页强制更新判定 — 页面 HTML 含 FORCE_FLAG 即强制 (与 fetchTagAndForceFromPage 同口径) */
export function mirrorPageForceFlag(pageHtml: string): boolean {
  return pageHtml.indexOf(FORCE_FLAG) >= 0;
}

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

/** 设备上没有能打开链接的应用时给提示, 不让点击石沉大海 */
function reportOpenLinkFailed(context: Context): void {
  try {
    promptAction.showToast({
      message: context.resourceManager.getStringSync($r('app.string.open_link_failed'))
    });
  } catch (e) {
    console.error('UpdateNotifier: show open link failure failed');
  }
}

/** 用户点横幅 — 打开 release 页 (startAbility viewData Want, 鸿蒙无 Intent ACTION_VIEW);
 *  传 version 时精确跳 v<version> tag 页 (Android AboutScreen UpdateBanner 口径), 空串回 latest。 */
export function openReleasePage(context: Context, version: string = ''): void {
  try {
    const uri: string = version.length > 0
      ? 'https://github.com/lingion/sleepy/releases/tag/v' + version
      : DIRECT_RELEASE_PAGE;
    const want: Want = { action: 'ohos.want.action.viewData', uri: uri };
    (context as common.UIAbilityContext).startAbility(want).catch((e: Error): void => {
      console.error('UpdateNotifier: openReleasePage failed', e.message);
      reportOpenLinkFailed(context);
    });
  } catch (e) {
    console.error('UpdateNotifier: openReleasePage failed');
    reportOpenLinkFailed(context);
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
  const client = http.createHttp();
  try {
    const resp = await client.request(url, { method: http.RequestMethod.GET, connectTimeout: 8000, readTimeout: 8000 });
    const text: string = typeof resp.result === 'string' ? resp.result : '';
    return new ReleaseCheck(extractTag(text), text.indexOf(FORCE_FLAG) >= 0);
  } catch (e) {
    return new ReleaseCheck('', false);
  } finally {
    // 请求失败也要释放, 否则断网反复检查会耗尽请求对象上限
    client.destroy();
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

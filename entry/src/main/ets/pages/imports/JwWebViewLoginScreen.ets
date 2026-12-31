/**
 * 教务 WebView 登录页 — 重写自 JwWebViewLoginScreen.kt (471L)
 *
 * 实现细节（参考 dIT8Zv/WakeupSchedule_BUPT (Apache-2.0) WebViewLoginFragment.kt）：
 *   - 用 runJavaScript 触发 JS
 *   - registerJavaScriptProxy 把回调暴露给 JS
 *   - JS 把 HTML 通过 window.__sleepyBridge.onWiseduResult(json) 回调
 *   - 抓的是 document.documentElement.outerHTML（innerHTML 不够，frame/iframe 内容也合并）
 *
 * 流程：WebView 加载学校 URL → 用户输账号密码 + 验证码 → 导航到课表页 → 点"导入此页" → JS 抓 HTML → 回调 → 落库
 *
 * 所有函数完整保留：
 *   - WISEDU_FETCH_JS / CAPTURE_HTML_JS 常量
 *   - handleWiseduResult / captureHtml
 *   - JwWebViewLoginScreen (struct, 子组件)
 *   - CaptureBar
 */

import { JwSchoolInfo } from '../../jw/JwSchoolInfo';
import { JwProtocol } from '../../jw/JwProtocol';
import { initialDesktopUa } from '../../jw/ClassicEamsWebVpn';
import { webview } from '@kit.ArkWeb';
import { promptAction } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { util, url } from '@kit.ArkTS';
import { SleepyThemeContext, WakeUpColorScheme, SleepyTypography, SleepyShapes, STORAGE_KEY_IS_DARK } from '../../theme/Theme';
import { SchoolEntry, JwSgAssetBridge, quoteJsString } from '../../jw/JwSgAssetBridge';
import { JwSgAssetInteraction, SgDialogSnapshot, SG_KIND_PROMPT,
  SG_KIND_SELECTION } from '../../jw/JwSgAssetInteraction';
import { scriptForTreewise } from '../../jw/JwTreewiseJsonCapture';
import { scriptForPaged } from '../../jw/JwPagedSchoolCapture';
import { scriptForJson } from '../../jw/JwJsonSchoolCapture';
import { scriptForBuaa } from '../../jw/JwBuaaCapture';
import { scriptForUstc } from '../../jw/JwUstcCapture';
import { FETCH_JS as FDU_FETCH_JS } from '../../jw/JwFduCapture';
import { scriptForSchoolApi } from '../../jw/JwSchoolApiCapture';
import { JwChaoxingShareCapture } from '../../jw/JwChaoxingShareCapture';
import { WISEDU_FETCH_JS, NUIT_FETCH_JS, KUST_FETCH_JS, NEU_FETCH_JS,
  YETHAN_FETCH_JS, CQU_FETCH_JS, CHAOXING_FETCH_JS, QZ_APP_FETCH_JS,
  BOYA_PP_FETCH_JS, WHUT_FETCH_JS, EAMS5_FETCH_JS, CLASSIC_EAMS_FETCH_JS,
  BJTU_FETCH_JS, SEU_WISEDU_PATCH, STUDIP_FETCH_JS } from '../../jw/JwLoginFetchJs';
import { shouldUseZfNewFetch, scopeJwFetchScript } from '../../jw/JwFetchRouting';
import { ZF_NEW_FETCH_JS } from '../../jw/JwZfNewFetchJs';
import { CF_NEW_FETCH_JS } from '../../jw/JwCfNewFetchJs';
import { FETCH_JS as AHU_FETCH_JS } from '../../jw/JwAhuCapture';
import { eams5PathPrefixFor, EAMS5_PREFIX_PLACEHOLDER } from '../../jw/Eams5PathPrefix';
import { CAPTURE_FRAMES_JS } from '../../jw/JwFrameCaptureJs';
import { FrameCaptureStatus, NO_FRAME_HINT, WRONG_PAGE_HINT, FrameCaptureResult, FrameSnapshotList, FrameTraversalTree, RenderReadinessChecker, Readiness } from '../../jw/JwWebViewFrameCapture';
import { LIVE_HTML_JS, JwThuSemesterCapture } from '../../jw/JwThuSemesterCapture';
import { DIAGNOSTIC_NETWORK_INSTALL_JS } from '../../jw/JwDiagnosticJs';
import { JwThuCapturePayload } from '../../jw/JwThuparser';
import { jwErrorText } from '../../jw/JwErrorText';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../../components/DockThemeSelector';
import { withAlpha } from '../../utils/HolidayGrey';
import { DialogActionButtons } from '../../components/DialogActionButtons';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim, dialogTitleFontSize,
  dialogTitleLineHeight, dialogTitleWeight, dialogContentPadding, dialogShellBackground, dialogShellBlur,
  dialogBlurOptions
} from '../../components/GlassDialogShell';

// Android JwWebViewLoginScreen.kt:93/96 — sg_asset 专用超时: 拾光适配脚本逐周
// 请求可达 60s+, 20s 闸会误杀慢部署; 普通抓取保持 20s。
const FETCH_TIMEOUT_MS: number = 20000;

/** Android JSONTokener 等价: 字符串结果带外层引号时解开一层, 其余原样返回。 */
export function unwrapJsString(raw: string): string {
  if (raw === null || raw === undefined || raw.length < 2 || raw.charAt(0) !== '"'
    || raw.charAt(raw.length - 1) !== '"') {
    return raw;
  }
  try {
    const decoded: Object = JSON.parse(raw) as Object;
    return typeof decoded === 'string' ? decoded as string : raw;
  } catch (e) {
    return raw;
  }
}

/**
 * Android ConsoleMessage.MessageLevel.name (TIP/LOG/DEBUG/INFO/WARNING/ERROR) 对位。
 * ArkWeb MessageLevel 枚举序: Debug=0/Error=1/Info=2/Log=3/Warn=4 (web.d.ts:365-470),
 * String(枚举) 会落数字 — 排错包 console.txt 必须是 Android 同名级别文本。
 */
function consoleLevelName(level: number): string {
  switch (level) {
    case 0: return 'DEBUG';
    case 1: return 'ERROR';
    case 2: return 'INFO';
    case 3: return 'LOG';
    case 4: return 'WARNING';
    default: return 'LOG';
  }
}
const SG_ASSET_TIMEOUT_MS: number = 120000;
const DIAGNOSTIC_RING_LIMIT: number = 500;
const DIAGNOSTIC_SESSION_START_MS: number = 0;

// Android JwWebViewLoginScreen.kt:1454-1468 — SWJTU 标准作息兜底 (13 节)。
const YETHAN_FALLBACK_PERIODS: string[][] = [
  ['08:00', '08:45'], ['08:50', '09:35'], ['09:50', '10:35'], ['10:40', '11:25'], ['11:30', '12:15'],
  ['14:00', '14:45'], ['14:50', '15:35'], ['15:40', '16:25'], ['16:40', '17:25'], ['17:30', '18:15'],
  ['19:30', '20:15'], ['20:20', '21:05'], ['21:10', '21:55']
];

function copySchoolWith(school: JwSchoolInfo, type: string | null, url: string): JwSchoolInfo {
  return {
    sortKey: school.sortKey,
    name: school.name,
    url: url,
    type: type,
    status: school.status,
    aliases: school.aliases,
    sortKeyFull: school.sortKeyFull,
    enableFetch: school.enableFetch,
    catalogId: school.catalogId,
    cities: school.cities
  };
}


// Android JwWebViewLoginScreen.kt:99-101 — Chrome 121 / Windows 10 桌面 UA。
const DESKTOP_USER_AGENT: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/121.0.0.0 Safari/537.36';

// Android DESKTOP_VIEWPORT_JS — 桌面 UA 配合 1024px viewport，让响应式门户进入桌面布局。
const DESKTOP_VIEWPORT_JS: string =
  '(function(){var m=document.querySelector(\'meta[name="viewport"]\');' +
  'if(m){m.setAttribute(\'content\',\'width=1024\');}' +
  'else{m=document.createElement(\'meta\');m.setAttribute(\'name\',\'viewport\');' +
  'm.setAttribute(\'content\',\'width=1024\');document.head.appendChild(m);}' +
  'setTimeout(function(){window.scrollTo(0,0);},0);})()';

// ─── Period 类型 ────────────────────────────────────
export interface PeriodInfo {
  node: number;
  start: string;
  end: string;
}

// ─── SSL 错误处理器（AttributeModifier 版）──────────
// 对应 Android onReceivedSslError { handler.proceed() }（教务网站常过期证书）。
// 不能直接链 .onSslErrorEvent()：模拟器 ArkWeb 的 WebAttribute shim 缺这个
// API-12 方法 → 运行时 undefined is not callable（实测 2026-08-14 crash）。
// 用 attributeModifier（API-11 通用属性，模拟器必有）拿到 WebAttribute 实例后：
// 模拟器跳过、真机直接调 onSslErrorEvent → handleConfirm()（=proceed）。
class SslProceedWebModifier implements AttributeModifier<WebAttribute> {
  private isEmulator: boolean;
  constructor(isEmulator: boolean) {
    this.isEmulator = isEmulator;
  }
  applyNormalAttribute(instance: WebAttribute): void {
    if (this.isEmulator) {
      // 模拟器 shim 无 onSslErrorEvent，跳过 SSL proceed
      return;
    }
    instance.onSslErrorEvent((event: SslErrorEvent) => {
      if (event && event.handler) {
        // 完整保留 Kotlin: handler.proceed() → 信任教务站点证书继续加载
        event.handler.handleConfirm();
      }
    });
  }
}

// ─── Wisedu Fetch JS（完整保留原 Kotlin 逻辑）───────
const CAPTURE_HTML_JS = `
(function() {
    try {
        var ifrs = document.getElementsByTagName('iframe');
        var iframeContent = '';
        for (var i = 0; i < ifrs.length; i++) {
            try { iframeContent += ifrs[i].contentDocument.documentElement.outerHTML; } catch(e) {}
        }
        var frs = document.getElementsByTagName('frame');
        var frameContent = '';
        for (var i = 0; i < frs.length; i++) {
            try { frameContent += frs[i].contentDocument.documentElement.outerHTML; } catch(e) {}
        }
        var html = (document.documentElement && document.documentElement.outerHTML) || '';
        return JSON.stringify({ok:true, url:location.href, len:html.length+iframeContent.length+frameContent.length, html:html+iframeContent+frameContent});
    } catch(err) {
        return JSON.stringify({ok:false, err:String(err)});
    }
})();
`;

/** 排错包用的抓取摘要 — 只含状态码/计数/frame 路径/锚点名/页面位置(无 query), 不含 HTML 正文、Cookie、token。 */
export interface JwCaptureDiagnosticSummary {
  statusCode: number;
  courseCount: number;
  retryCount: number;
  maxDepthReached: number;
  matchedAnchors: string[];
  selectedFramePath: string;
  htmlLength: number;
  frameCount: number;
  blockedFrameCount: number;
  skippedFrameCount: number;
  userMessage: string;
  pageLocation: string;
}

export interface JwDiagnosticConsoleRow {
  elapsedMs: number; level: string; message: string; sourceId: string;
}

export interface JwDiagnosticRequestRow {
  elapsedMs: number; method: string; url: string; status: number; mime: string;
  requestHeaders: Record<string, string>; isRedirect: boolean; isMainFrame: boolean;
}

export interface JwDiagnosticCollector {
  diagnosticSessionId(): string;
  exportConsoleText(): string;
  exportNetlogText(): string;
  /** Android JwDiagnosticSession.exportJsNetwork — 页面 recorder 增量回调的 JSON 数组文本 */
  exportJsNetworkText(): string;
  mainDocumentHtml(): string;
  currentCookies(): Promise<string>;
  evaluateJsForDiagnostics(js: string): Promise<string | null>;
  /** 一次性 __sleepyDiagBridge.onReplayResult 桥 (网络重放/资源重取共用), 超时 ms。 */
  evaluateReplayJs(js: string, timeoutMs: number): Promise<string | null>;
  /** 下载元数据文本 (Android exportDownloads; ArkWeb 无实体字节, 头注释平台差异)。 */
  exportDownloadsText(): string;
}

// ─── 主组件（子组件，被 JwImportPage 使用）─────────────

@Component
export struct JwWebViewLoginScreen {
  @Prop school: JwSchoolInfo;
  /** 仅排错模式：抓取条改用不保存课表的说明。 */
  @Prop diagnosticOnly: boolean = false;
  /** Android LocalUiStyle == LiquidGlass 对位 (glasmioChromeEnabled: API31+ 且 LiquidGlass) */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  onHtmlCaptured: (html: string, school: JwSchoolInfo, periods: PeriodInfo[], termStartDate: string) => Promise<void> = () => {
    return Promise.resolve();
  };
  onBack: () => void = () => {};
  /** 抓取/页面错误上抛父页面 — 父页面统一弹窗 (确定 + 导出排查全量包); summary 为抓取失败时的摘要, 否则 null */
  onCaptureFailed: (message: string, summary: JwCaptureDiagnosticSummary | null) => void = () => {};
  /** 草稿里记下的拾光适配器编号, 空串表示没有 */
  @Prop initialSgAdapterId: string = '';
  onSgAdapterSelected: (adapterId: string) => void = () => {};
  /** 系统返回键只送达 @Entry 页面, 由父页面回调本组件逐层处理。 */
  registerBackHandler: (handler: () => boolean) => void = () => {};
  registerDiagnosticCollector: (collector: JwDiagnosticCollector) => void = () => {};
  onDiagnosticResult: (result: FrameCaptureResult) => void = () => {};
  /** Android onWebViewReady/onWebViewDisposed — 父页 dump 会话生命周期 */
  onWebViewReady: () => void = () => {};
  onWebViewDisposed: () => void = () => {};
  @State progress: number = 0;
  @State isWebReady: boolean = false;
  // 浮动玻璃控件拖拽状态 (Android JwGlassDragHostState 同构: 钳制在屏内, 松手驻留)
  @State private screenHeight: number = 0;
  @State private toolbarHeight: number = 0;
  @State private captureHeight: number = 0;
  @State private toolbarDy: number = 0;
  @State private captureDy: number = 0;
  private toolbarDragBase: number = 0;
  private captureDragBase: number = 0;
  @State webError: string = '';
  @State private editingUrl: boolean = false;
  @State private toolbarCollapsed: boolean = true;
  @State private desktopUa: boolean = false;
  /** Android wv.url 等价 — onPageBegin 持续跟踪, 路由链用 (AHU/zf_new 判定)。 */
  @State currentUrl: string = '';
  /** Android JwDiagnosticSession 对应的会话级证据; 导出后在页面上方父级打包。 */
  readonly diagnosticConsoleRows: JwDiagnosticConsoleRow[] = [];
  readonly diagnosticRequestRows: JwDiagnosticRequestRow[] = [];
  private diagnosticSessionState: string = '';
  private diagnosticSessionStartMs: number = DIAGNOSTIC_SESSION_START_MS;
  /** Web 组件的加载源; 与导航过程中回写的 currentUrl 分离，避免状态回写触发重载。 */
  private webSourceUrl: string = '';
  private urlDraft: string = '';
  /** THU 学期实况采集令牌 — deliverPageCapture 并发令牌闸 (Android thuCaptureToken)。 */
  private thuCaptureToken: number = 0;
  private isEmulator: boolean = false;
  /** 页面已离开, 之后才到的脚本结果一律忽略。 */
  private disposed: boolean = false;
  /** 系统默认浏览器标识, 切回手机版时还原。 */
  private defaultUserAgent: string = '';
  /** 页面抓取代次: 重新抓取、取消或离开页面后, 旧的延时重试结果作废。 */
  private captureSeq: number = 0;
  /** 正在显示的适配器询问编号, 只有换了一次询问才重置输入框。 */
  private sgInputRequestId: number = -1;
  private webController: webview.WebviewController = new webview.WebviewController();
  // ── sg_asset 分支状态(Android JwWebViewLoginScreen.kt:167-178 字段映射)──
  @State private sgChooserVisible: boolean = false;
  @State private sgDialog: SgDialogSnapshot | null = null;
  @State private sgInputText: string = '';
  @State private sgChooserIndex: number = -1;
  private sgAdapters: SchoolEntry[] = [];
  private sgAdapterChoice: SchoolEntry | null = null;
  private sgSessionId: string | null = null;
  private sgDocumentUsed: boolean = false;
  private sgInteraction: JwSgAssetInteraction | null = null;
  // ── 采集预算(Android JwFetchBudget 简化等价: 单在途 captureId + 定时闸)──
  private budgetCaptureId: string | null = null;
  private budgetTimer: number = -1;
  private budgetDeadline: number = 0;
  private budgetRemaining: number = 0;
  private budgetWaiting: boolean = false;
  /** 下载元数据 ring (Android JwDiagnosticSession.downloads; 实体字节 ArkWeb 不可得) */
  private diagnosticDownloadRows: string[] = [];
  /** 页面 recorder 增量回调 ring (Android JwDiagnosticSession.jsNetwork; 新条目在头) */
  private diagnosticJsNetworkRows: string[] = [];
  /** 一次性重放桥回调 — evaluateReplayJs 挂起期间有效 */
  private replayBridgeReply: ((json: string) => void) | null = null;

  aboutToAppear(): void {
    // 模拟器/预览器 ArkWeb 的 WebAttribute shim 缺 API-12 onSslErrorEvent（实测 crash）
    this.isEmulator = deviceInfo.productModel === 'emulator';
    this.resetDiagnosticSession();
    this.registerDiagnosticCollector(this);
    this.registerBackHandler((): boolean => this.handleBack());
    // Android onWebViewReady(wv): 父页登记 dump 会话并清旧快照
    this.onWebViewReady();
    this.currentUrl = this.school.url;
    this.webSourceUrl = this.school.url;
    this.urlDraft = this.school.url;
    this.desktopUa = initialDesktopUa(this.school);
    // Android JwWebViewLoginScreen.kt:173 — 按校取拾光适配清单条目。
    try {
      this.sgAdapters = JwSgAssetBridge.entries(getContext(this) as common.Context, this.school.name);
    } catch (e) {
      this.sgAdapters = [];
    }
    // Android JwWebViewLoginScreen.kt:877 — 交互状态机 + 预算联动。
    this.sgInteraction = new JwSgAssetInteraction(
      (js: string): void => {
        try {
          this.webController.runJavaScript(js);
        } catch (e) {
          console.error('[JwWebView] sg reply runJavaScript failed: ' + e);
        }
      },
      (waiting: boolean): void => {
        this.setBudgetWaiting(waiting);
      },
      (): void => {
        this.cancelCapture();
      });
    this.sgInteraction.onSnapshot = (snapshot: SgDialogSnapshot | null): void => {
      this.sgDialog = snapshot;
      if (snapshot === null) {
        this.sgInputRequestId = -1;
      } else if (snapshot.requestId !== this.sgInputRequestId) {
        // 提交中、校验失败也会推送快照, 此时必须保留用户已输入的内容。
        this.sgInputRequestId = snapshot.requestId;
        this.sgInputText = snapshot.defaultText;
      }
    };
    this.restoreSgAdapter();
  }

  /** Android restoreChoice: 草稿里的适配器或唯一适配器直接选中, 否则进页即弹选择。 */
  private restoreSgAdapter(): void {
    if (!this.isSg()) {
      return;
    }
    const choice: SchoolEntry | null = JwSgAssetBridge.restoreChoice(this.sgAdapters, this.initialSgAdapterId);
    this.sgAdapterChoice = choice;
    if (choice !== null) {
      this.webSourceUrl = choice.importUrl;
      this.currentUrl = choice.importUrl;
    } else if (this.sgAdapters.length > 0) {
      this.sgChooserVisible = true;
    }
    this.onSgAdapterSelected(choice !== null ? choice.adapterId : '');
  }

  /**
   * 控制器与 Web 组件绑定后的初始化。registerJavaScriptProxy、setCustomUserAgent 在绑定前调用
   * 会抛 17100001, 只有放在 onControllerAttached 里 (首个页面加载之前) 才能生效。
   */
  private onWebAttached(): void {
    // SDK 验证: registerJavaScriptProxy(object, name, methodList, asyncMethodList?, permission?)
    try {
      this.webController.registerJavaScriptProxy({
        onWiseduResult: (json: string) => {
          this.handleWiseduResult(json);
        },
        onSgInteraction: (json: string) => {
          if (this.sgInteraction !== null) {
            this.sgInteraction.handleRequest(json);
          }
        },
        onSgInteractionAcknowledged: (json: string) => {
          if (this.sgInteraction !== null) {
            this.sgInteraction.handleAcknowledged(json);
          }
        }
      }, '__sleepyBridge', ['onWiseduResult', 'onSgInteraction', 'onSgInteractionAcknowledged']);
      // Android DiagnosticReplayBridge (JwWebViewLoginScreen.kt:2588) —
      // __sleepyDiagBridge.onReplayResult 一次性回传网络重放/资源重取 JSON。
      this.webController.registerJavaScriptProxy({
        onReplayResult: (json: string) => {
          if (this.replayBridgeReply !== null) {
            const reply = this.replayBridgeReply;
            this.replayBridgeReply = null;
            reply(json);
          }
        }
      }, '__sleepyDiagBridge', ['onReplayResult']);
      // Android DiagnosticNetworkBridge (JwWebViewLoginScreen.kt:994/2578-2589) —
      // __sleepyNetworkBridge.onNetworkRecord 增量兼容钩子; 权威导出走 pull (SNAPSHOT_JS)。
      this.webController.registerJavaScriptProxy({
        onNetworkRecord: (json: string) => {
          this.recordJsNetwork(json);
        }
      }, '__sleepyNetworkBridge', ['onNetworkRecord']);
    } catch (e) {
      console.error('[JwWebView] registerJavaScriptProxy failed: ' + e);
    }
    try {
      this.defaultUserAgent = this.webController.getUserAgent();
      if (this.desktopUa) {
        this.webController.setCustomUserAgent(DESKTOP_USER_AGENT);
      }
    } catch (e) {
      console.error('[JwWebView] user agent setup failed: ' + e);
    }
    // Android enabled = webViewRef != null: 组件就绪即可改地址、刷新、切换标识, 不等页面加载完。
    this.isWebReady = true;
  }

  /** Android captureNavigationHint: THU、新青果、Stud.IP 显示专用动线 (对齐 43e56822c 之后的 github/main)。 */
  private captureNavigationHint(): string {
    if (this.school.type === JwProtocol.TYPE_STUDIP) {
      return getContext(this).resourceManager.getStringSync($r('app.string.jw_nav_hint_studip'));
    }
    if (this.school.type === JwProtocol.TYPE_THU) {
      return getContext(this).resourceManager.getStringSync($r('app.string.jw_nav_hint_thu'));
    }
    if (this.school.type === JwProtocol.TYPE_KINGO_NEW) {
      return getContext(this).resourceManager.getStringSync($r('app.string.jw_nav_hint_kingo_new'));
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.jw_nav_hint'));
  }

  private isSg(): boolean {
    return this.school.type === JwProtocol.TYPE_SG_ASSET;
  }

  aboutToDisappear(): void {
    // Android cancelCapture(dismissAdapter = true) + WebView 清理。
    this.disposed = true;
    this.cancelCapture();
    this.onWebViewDisposed();
    this.replayBridgeReply = null;
    try {
      this.webController.stop();
      this.webController.deleteJavaScriptRegister('__sleepyBridge');
      this.webController.deleteJavaScriptRegister('__sleepyDiagBridge');
      this.webController.deleteJavaScriptRegister('__sleepyNetworkBridge');
      this.webController.removeCache(false);
    } catch (e) {
      console.error('[JwWebView] cleanup failed: ' + e);
    }
  }

  // ── 采集预算(Android JwFetchBudget 等价)───────────────────────────
  private beginBudget(captureId: string, timeoutMs: number): void {
    this.cancelBudget();
    this.budgetCaptureId = captureId;
    this.budgetRemaining = timeoutMs;
    this.budgetWaiting = false;
    this.budgetDeadline = Date.now() + timeoutMs;
    this.armBudgetTimer();
  }

  private armBudgetTimer(): void {
    if (this.budgetCaptureId === null) {
      return;
    }
    if (this.budgetWaiting) {
      return;
    }
    const remaining: number = this.budgetDeadline - Date.now();
    if (remaining <= 0) {
      this.onBudgetTimeout();
      return;
    }
    this.budgetTimer = setTimeout((): void => {
      this.onBudgetTimeout();
    }, remaining);
  }

  private onBudgetTimeout(): void {
    const timeoutMessage: string = getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_timeout'));
    this.cancelCapture();
    const result: FrameCaptureResult = new FrameCaptureResult(null, '', [],
      FrameCaptureStatus.CONTAINER_EMPTY_AFTER_DELAY, 0, [], 0, 0, [], timeoutMessage, []);
    this.onCaptureFailed(timeoutMessage, this.captureDiagnosticSummary(result, timeoutMessage));
  }

  /** 结果到达/取消时核销预算; captureId 不匹配 = 上一代迟到结果, 丢弃。 */
  private completeBudget(captureId: string | null): boolean {
    if (this.budgetCaptureId === null) {
      // 无在途预算 = 非预算通路(既有 wisedu/HTML 抓取), 不拦截。
      return true;
    }
    if (captureId === null || captureId !== this.budgetCaptureId) {
      return false;
    }
    this.cancelBudget();
    return true;
  }

  private cancelBudget(): void {
    if (this.budgetTimer >= 0) {
      clearTimeout(this.budgetTimer);
      this.budgetTimer = -1;
    }
    this.budgetCaptureId = null;
    this.budgetRemaining = 0;
    this.budgetWaiting = false;
  }

  /** Android fetchBudget.setWaiting: 交互弹窗等待用户时暂停预算计时。 */
  private setBudgetWaiting(waiting: boolean): void {
    if (this.budgetCaptureId === null) {
      return;
    }
    if (waiting) {
      if (this.budgetWaiting) {
        return;
      }
      this.budgetRemaining = Math.max(0, this.budgetDeadline - Date.now());
      this.budgetWaiting = true;
      if (this.budgetTimer >= 0) {
        clearTimeout(this.budgetTimer);
        this.budgetTimer = -1;
      }
    } else {
      if (!this.budgetWaiting) {
        return;
      }
      this.budgetWaiting = false;
      this.budgetDeadline = Date.now() + this.budgetRemaining;
      this.armBudgetTimer();
    }
  }

  // ── sg_asset 采集生命周期(Android JwWebViewLoginScreen.kt:201-218)──
  /** Android cancelCapture: 预算取消 + (可选)关选择框 + 结束交互会话 + shim cancelSession。 */
  cancelCapture(dismissAdapter: boolean = true): void {
    this.cancelBudget();
    if (dismissAdapter) {
      this.captureSeq += 1;
      this.thuCaptureToken += 1;
      this.sgChooserVisible = false;
    }
    if (this.sgInteraction !== null) {
      this.sgInteraction.cancelSession();
    }
    if (this.sgSessionId !== null) {
      const sessionId: string = this.sgSessionId;
      try {
        this.webController.runJavaScript(
          'window.SleepySgShim && window.SleepySgShim.cancelSession(' + quoteJsString(sessionId) + ');');
      } catch (e) {
        // 页面可能已销毁, 取消只是尽力回传。
      }
    }
    this.sgSessionId = null;
  }

  /** Android submitUrl — http/https 校验、无 scheme 补 https、提交后退出编辑态。 */
  private submitUrl(): void {
    const raw: string = this.urlDraft.trim();
    if (raw.length === 0) {
      return;
    }
    const lower: string = raw.toLowerCase();
    const normalized: string = lower.startsWith('http://') || lower.startsWith('https://')
      ? raw : 'https://' + raw;
    if (!this.isValidHttpUrl(normalized)) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_url_invalid')) });
      return;
    }
    this.editingUrl = false;
    this.cancelCapture();
    this.webSourceUrl = normalized;
    this.currentUrl = normalized;
    try {
      this.webController.loadUrl(normalized);
    } catch (e) {
      console.error('[JwWebView] submit url failed: ' + e);
    }
  }

  /** Android reload action — 取消在途采集后刷新当前页面。 */
  private reloadPage(): void {
    this.cancelCapture();
    try {
      this.webController.refresh();
    } catch (e) {
      console.error('[JwWebView] refresh failed: ' + e);
    }
  }

  /**
   * Android BackHandler 等价: 先关弹窗与地址编辑, 再回退网页历史。
   * 返回 false 表示本页没有可回退的内容, 由父页面回到选校。
   */
  handleBack(): boolean {
    if (this.sgDialog !== null) {
      if (this.sgInteraction !== null) {
        this.sgInteraction.cancelFromDialog();
      }
      return true;
    }
    if (this.sgChooserVisible) {
      this.sgChooserVisible = false;
      return true;
    }
    if (this.editingUrl) {
      this.editingUrl = false;
      return true;
    }
    this.cancelCapture();
    try {
      if (this.webController.accessBackward()) {
        this.webController.backward();
        return true;
      }
    } catch (e) {
      console.error('[JwWebView] backward failed: ' + e);
    }
    return false;
  }

  /** Android UA toggle — 换标识后重新加载当前地址 (仅刷新时新标识不保证生效)。 */
  private toggleDesktopUa(): void {
    this.cancelCapture();
    const next: boolean = !this.desktopUa;
    try {
      this.webController.setCustomUserAgent(next ? DESKTOP_USER_AGENT : this.defaultUserAgent);
      this.desktopUa = next;
      this.webController.loadUrl(this.currentUrl.length > 0 ? this.currentUrl : this.school.url);
    } catch (e) {
      console.error('[JwWebView] toggle user agent failed: ' + e);
    }
  }

  /** Android chooseSgAdapter: 弹适配器选择; 确认后换登录 URL。 */
  chooseSgAdapter(): void {
    this.cancelCapture();
    this.sgChooserIndex = -1;
    this.sgChooserVisible = true;
  }

  /** 适配器选择确认 — Android: sgAdapterChoice = choice; wv.loadUrl(choice.importUrl)。 */
  private onAdapterChosen(entry: SchoolEntry): void {
    this.cancelCapture();
    this.sgAdapterChoice = entry;
    this.onSgAdapterSelected(entry.adapterId);
    this.sgChooserVisible = false;
    this.webSourceUrl = entry.importUrl;
    this.currentUrl = entry.importUrl;
    try {
      this.webController.loadUrl(entry.importUrl);
    } catch (e) {
      console.error('[JwWebView] load adapter importUrl failed: ' + e);
    }
  }

  /** Android Uri.parse(...).host 校验的鸿蒙等价: 只放行合法 HTTP(S) authority。 */
  private isValidHttpUrl(value: string): boolean {
    const schemeEnd: number = value.indexOf('://');
    if (schemeEnd !== 4 && schemeEnd !== 5) {
      return false;
    }
    const scheme: string = value.substring(0, schemeEnd).toLowerCase();
    if (scheme !== 'http' && scheme !== 'https') {
      return false;
    }
    let parsed: url.URL;
    try {
      parsed = url.URL.parseURL(value);
    } catch (e) {
      return false;
    }
    const serialized: string = parsed.toString();
    if (serialized.length === 0) {
      return false;
    }
    const rest: string = value.substring(schemeEnd + 3);
    let authorityEnd: number = rest.length;
    for (let i: number = 0; i < rest.length; i++) {
      const ch: string = rest.charAt(i);
      if (ch === '/' || ch === '?' || ch === '#') {
        authorityEnd = i;
        break;
      }
    }
    const authority: string = rest.substring(0, authorityEnd);
    if (authority.length === 0 || authority.indexOf('@') >= 0) {
      return false;
    }
    for (let i: number = 0; i < authority.length; i++) {
      const code: number = authority.charCodeAt(i);
      if (code <= 0x20 || code === 0x7f) {
        return false;
      }
    }
    let host: string = authority;
    let portText: string = '';
    if (authority.charAt(0) === '[') {
      const closing: number = authority.indexOf(']');
      if (closing <= 1) {
        return false;
      }
      host = authority.substring(0, closing + 1);
      const suffix: string = authority.substring(closing + 1);
      if (suffix.length > 0) {
        if (suffix.charAt(0) !== ':') {
          return false;
        }
        portText = suffix.substring(1);
      }
    } else {
      const colon: number = authority.lastIndexOf(':');
      if (colon >= 0) {
        host = authority.substring(0, colon);
        portText = authority.substring(colon + 1);
      }
      if (host.indexOf(':') >= 0) {
        return false;
      }
    }
    if (host.length === 0 || host === '[]') {
      return false;
    }
    if (host.charAt(0) === '[') {
      if (host.charAt(host.length - 1) !== ']') {
        return false;
      }
      let hasColon: boolean = false;
      for (let i: number = 1; i < host.length - 1; i++) {
        const code: number = host.charCodeAt(i);
        const ch: string = host.charAt(i);
        if (ch === ':') {
          hasColon = true;
        } else if (!((code >= 0x30 && code <= 0x39)
          || (code >= 0x41 && code <= 0x46)
          || (code >= 0x61 && code <= 0x66)
          || ch === '.')) {
          return false;
        }
      }
      if (!hasColon) {
        return false;
      }
    } else {
      for (let i: number = 0; i < host.length; i++) {
        const code: number = host.charCodeAt(i);
        const ch: string = host.charAt(i);
        if (!((code >= 0x30 && code <= 0x39)
          || (code >= 0x41 && code <= 0x5a)
          || (code >= 0x61 && code <= 0x7a)
          || ch === '-' || ch === '.')) {
          return false;
        }
      }
    }
    if (portText.length > 0) {
      const port: number = Number(portText);
      if (!Number.isInteger(port) || port < 0 || port > 65535) {
        return false;
      }
    } else if (authority.charAt(authority.length - 1) === ':') {
      return false;
    }
    return true;
  }

  /** sg 结果载荷包裹(Android JwWebViewLoginScreen.kt:292-300 同构)。 */
  private static wrapSgPayload(rawData: string, sgConfig: Record<string, Object> | null,
    comboSchedule: Object | null, adapter: SchoolEntry | null): string {
    const root: Record<string, Object> = {};
    root['sleepySgAsset'] = true;
    root['coursesJson'] = rawData;
    if (sgConfig !== null) {
      root['config'] = sgConfig as Object;
    }
    if (comboSchedule !== null) {
      root['comboSchedule'] = comboSchedule;
    }
    if (adapter !== null) {
      const adapterObj: Record<string, Object> = {};
      adapterObj['adapterId'] = adapter.adapterId;
      adapterObj['schoolId'] = adapter.schoolId;
      adapterObj['category'] = adapter.category;
      adapterObj['name'] = adapter.adapterName;
      adapterObj['importUrl'] = adapter.importUrl;
      root['adapter'] = adapterObj as Object;
    }
    return JSON.stringify(root);
  }

  // wisedu (金智) 协议：WebView 内 fetch 课表 JSON 的回调结果处理
  // 对齐 Android handleWiseduResult (JwWebViewLoginScreen.kt:284-345):
  // 预算闸 → sg 会话收尾 → sg 载荷包裹 → 分发 onHtmlCaptured。
  private handleWiseduResult(json: string): void {
    if (this.disposed) { return; }
    let obj: Record<string, Object> | null = null;
    try {
      obj = JSON.parse(json) as Record<string, Object>;
    } catch (e) {
      obj = null;
    }
    if (obj === null) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_format_error')) });
      return;
    }
    // Android: fetchBudget.complete(obj.optString("captureId")) — 迟到的上一代
    // 回调直接丢弃(预算不在途时放行, 兼容既有非预算通路)。
    const rawCaptureId: Object | undefined = obj['captureId'];
    const captureId: string | null =
      typeof rawCaptureId === 'string' ? rawCaptureId as string : null;
    if (!this.completeBudget(captureId)) {
      return;
    }
    // Android: sgInteraction?.cancelSession(); sgSessionId = null。
    if (this.sgInteraction !== null) {
      this.sgInteraction.cancelSession();
    }
    this.sgSessionId = null;
    if (obj['ok'] === true) {
      const rawData: string = typeof obj['data'] === 'string' ? obj['data'] as string : '';
      // 课程保持不透明字符串, 由 sg_asset 解析器唯一解码; 配置随同源载荷保存,
      // 使学期总周数也能经过草稿与确认页(Android JwWebViewLoginScreen.kt:292-300)。
      const sgConfigValue: Object | undefined = obj['sgConfig'];
      const sgConfig: Record<string, Object> | null =
        sgConfigValue !== null && sgConfigValue !== undefined
        && typeof sgConfigValue === 'object' && !Array.isArray(sgConfigValue)
          ? sgConfigValue as Record<string, Object> : null;
      let data: string = rawData;
      if (rawData.length > 0 && this.isSg() && sgConfig !== null) {
        const comboValue: Object | undefined = obj['comboSchedule'];
        const combo: Object | null = comboValue !== null && comboValue !== undefined
          ? comboValue as Object : null;
        data = JwWebViewLoginScreen.wrapSgPayload(rawData, sgConfig, combo, this.sgAdapterChoice);
      }
      if (data.length === 0) {
        this.cancelCapture();
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_failed_no_response')) });
        return;
      }
      const periods: PeriodInfo[] = [];
      const periodsValue: Object | undefined = obj['periods'];
      if (periodsValue !== undefined && periodsValue !== null && Array.isArray(periodsValue)) {
        const periodsArr: Object[] = periodsValue as Object[];
        for (let i: number = 0; i < periodsArr.length; i++) {
          const p: Record<string, Object> = periodsArr[i] as Record<string, Object>;
          const nodeValue: Object | undefined = p['node'];
          const startValue: Object | undefined = p['start'];
          const endValue: Object | undefined = p['end'];
          periods.push({
            node: typeof nodeValue === 'number' ? nodeValue as number : i + 1,
            start: typeof startValue === 'string' ? startValue as string : '',
            end: typeof endValue === 'string' ? endValue as string : ''
          });
        }
      }
      if (periods.length === 0 && this.school.type === JwProtocol.TYPE_CQU) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_no_courses')) });
      }
      let termStartDate: string = typeof obj['startDate'] === 'string' ? obj['startDate'] as string : '';
      if (periods.length === 0 && this.school.type === JwProtocol.TYPE_YETHAN) {
        const cfgValue: Object | undefined = obj['yethanConfig'];
        const cfg: Record<string, Object> | null = cfgValue !== null && cfgValue !== undefined
          && typeof cfgValue === 'object' && !Array.isArray(cfgValue) ? cfgValue as Record<string, Object> : null;
        const cfgDataValue: Object | undefined = cfg !== null ? cfg['data'] : undefined;
        const cfgData: Record<string, Object> | null = cfgDataValue !== null && cfgDataValue !== undefined
          && typeof cfgDataValue === 'object' && !Array.isArray(cfgDataValue) ? cfgDataValue as Record<string, Object> : null;
        if (cfgData !== null) {
          const lessonValue: Object | undefined = cfgData['termLessonStr'];
          if (typeof lessonValue === 'string') {
            const slots: string[][] = [];
            for (const seg of (lessonValue as string).split(',')) {
              const pair: string[] = seg.trim().split('-');
              if (pair.length === 2) {
                slots.push([pair[0].trim(), pair[1].trim()]);
              }
            }
            for (let i: number = 0; i < slots.length; i++) {
              periods.push({ node: i + 1, start: slots[i][0], end: slots[i][1] });
            }
          }
          const cfgStartValue: Object | undefined = cfgData['termStartDate'];
          if (termStartDate.trim().length === 0 && typeof cfgStartValue === 'string'
            && (cfgStartValue as string).trim().length > 0) {
            termStartDate = (cfgStartValue as string).trim();
          }
        }
        if (periods.length === 0) {
          for (let i: number = 0; i < YETHAN_FALLBACK_PERIODS.length; i++) {
            periods.push({ node: i + 1, start: YETHAN_FALLBACK_PERIODS[i][0], end: YETHAN_FALLBACK_PERIODS[i][1] });
          }
          promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_fallback_periods')) });
        }
      }
      console.log(`[JwWebView] wisedu fetched JSON len=${data.length} periods=${periods.length}`);
      let outSchool: JwSchoolInfo = this.school;
      const protocolValue: Object | undefined = obj['protocol'];
      const sgAdapter: SchoolEntry | null = this.sgAdapterChoice;
      if (typeof protocolValue === 'string' && protocolValue === JwProtocol.TYPE_CHAOXING_SHARE
        && JwChaoxingShareCapture.isShareUrl(this.currentUrl)) {
        outSchool = copySchoolWith(this.school, JwProtocol.TYPE_CHAOXING_SHARE, this.school.url);
      } else if (this.isSg() && sgAdapter !== null) {
        outSchool = copySchoolWith(this.school, this.school.type, sgAdapter.importUrl);
      }
      void this.onHtmlCaptured(data, outSchool, periods, termStartDate)
        .catch((captureError: Object) => {
          console.error(`[JwWebViewLoginScreen] onHtmlCaptured failed: ${String(captureError)}`);
        });
    } else {
      const err = (obj['err'] as string) || "";
      this.cancelCapture();
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_failed').id,
        err !== '' ? jwErrorText(err) : getContext(this).resourceManager.getStringSync($r('app.string.jw_page_not_loaded'))) });
    }
  }

  // 抓取当前页面 HTML — 完整保留 Kotlin capture bar onClick 逻辑
  private captureHtml(): void {
    if (!this.isWebReady) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_webview_not_ready')) });
      return;
    }

    if (this.school.type === JwProtocol.TYPE_CHAOXING_SHARE || JwChaoxingShareCapture.isShareUrl(this.currentUrl)) {
      this.evaluateFetch(JwChaoxingShareCapture.FETCH_JS, FETCH_TIMEOUT_MS);
      return;
    }

    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_fetching')) });

    const schoolType: string = this.school.type ?? '';

    // ── 协议级 fetch 路由链 (Android capture bar JwWebViewLoginScreen.kt:612-830 同序同构) ──
    const treewise: string | null = scriptForTreewise(schoolType);
    if (treewise !== null) { this.evaluateFetch(treewise, FETCH_TIMEOUT_MS); return; }
    const paged: string | null = scriptForPaged(schoolType);
    if (paged !== null) { this.evaluateFetch(paged, 65000); return; }
    const jsonSchool: string | null = scriptForJson(schoolType);
    if (jsonSchool !== null) { this.evaluateFetch(jsonSchool, 65000); return; }
    const buaaScript: string | null = scriptForBuaa(schoolType);
    if (buaaScript !== null) { this.evaluateFetch(buaaScript, FETCH_TIMEOUT_MS); return; }
    const ustcScript: string | null = scriptForUstc(schoolType);
    if (ustcScript !== null) { this.evaluateFetch(ustcScript, FETCH_TIMEOUT_MS); return; }
    if (this.school.type === JwProtocol.TYPE_FDU) { this.evaluateFetch(FDU_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    const schoolApi: string | null = scriptForSchoolApi(schoolType);
    if (schoolApi !== null) { this.evaluateFetch(schoolApi, FETCH_TIMEOUT_MS); return; }
    
    // sg_asset (拾光适配脚本通用通路, 上游 shiguang_warehouse MIT):
    // 按 vendor manifest 取该校拾光 JS, 前置桥接 shim 后整段 evaluate。
    // 解码唯一落点 = JwSgAssetParser (shim 只传输)。脚本可跑数十秒,
    // 超时闸放宽到 SG_ASSET_TIMEOUT_MS; manifest 无条目直接明错,
    // 不悄悄落 outerHTML 抓取 (避免把「没适配」伪装成「没课表」)。
    // 对齐 Android JwWebViewLoginScreen.kt:657-691。
    if (this.isSg()) {
      const inList: boolean = this.sgAdapterChoice !== null && this.sgAdapters.some(
        (entry: SchoolEntry): boolean => this.sgAdapterChoice !== null
          && this.sgAdapterChoice.sameAs(entry));
      if (!inList && this.sgAdapters.length > 0) {
        this.chooseSgAdapter();
        return;
      }
      if (this.sgDocumentUsed) {
        this.cancelCapture();
        this.sgDocumentUsed = false;
        try {
          this.webController.refresh();
        } catch (e) {
          console.error('[JwWebView] refresh failed: ' + e);
        }
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_reloading_page')) });
        return;
      }
      const captureId: string = util.generateRandomUUID(false);
      const js: string | null = JwSgAssetBridge.bridgeJs(
        getContext(this) as common.Context, this.school.name, captureId, this.sgAdapterChoice);
      if (js === null) {
        this.cancelCapture();
        this.onCaptureFailed(getContext(this).resourceManager.getStringSync($r('app.string.pg_no_shiguang_script')), null);
        return;
      }
      this.sgDocumentUsed = true;
      this.evaluateFetchWithTimeout(js, SG_ASSET_TIMEOUT_MS, captureId, true);
      return;
    }

    // wisedu (金智 jwapp)：课表在 JSON API — 预算 + captureId 封装注入 (Android 697-699 同构)
    if (this.school.type === JwProtocol.TYPE_WISEDU) {
      this.evaluateFetch(WISEDU_FETCH_JS, FETCH_TIMEOUT_MS);
      return;
    }

    if (this.school.type === JwProtocol.TYPE_NEU) { this.evaluateFetch(NEU_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 东南大学 (ehall.seu.edu.cn/jwapp 网关): WISEDU 模板双字面替换 (Android 700-714 同构)。
    if (this.school.type === JwProtocol.TYPE_SEU) {
      const seuJs: string = WISEDU_FETCH_JS
        .split("var pathOk = location.pathname.indexOf('/jwapp/') >= 0;").join(
          "var pathOk = location.pathname.indexOf('/jwapp/') >= 0 || location.hostname.toLowerCase() === 'ehall.seu.edu.cn';")
        .split("var selects = document.querySelectorAll('select');").join(SEU_WISEDU_PATCH);
      this.evaluateFetch(seuJs, FETCH_TIMEOUT_MS);
      return;
    }
    if (this.school.type === JwProtocol.TYPE_NUIT) { this.evaluateFetch(NUIT_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    if (this.school.type === JwProtocol.TYPE_KUST) { this.evaluateFetch(KUST_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // SWJTU YETHAN 逐专平台: cookie 取 ytoken (getItem 兜底), 同源 GET 课表 JSON; 不发送采集包中的真实 token。
    if (this.school.type === JwProtocol.TYPE_YETHAN) { this.evaluateFetch(YETHAN_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // CQU (重庆大学门户): JS 桥 fetch 四个 REST API, Bearer token 取自 localStorage。
    if (this.school.type === JwProtocol.TYPE_CQU) { this.evaluateFetch(CQU_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // Stud.IP (德语区高校): 同源 fetch 自身 user id 再 fetch 课表 JSON, 复用 onWiseduResult 桥。
    if (this.school.type === JwProtocol.TYPE_STUDIP) { this.evaluateFetch(STUDIP_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 新青果 NTSS: FullCalendar getCalendarWeekDatas JSON, 逐周并行 POST 1..22 周合并 (cf_new)。
    if (this.school.type === JwProtocol.TYPE_CF_NEW) { this.evaluateFetch(CF_NEW_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // WHUT: 金智 jwapp 变体 — kcbcxby 微应用三段 fetch。
    if (this.school.type === JwProtocol.TYPE_WHUT) { this.evaluateFetch(WHUT_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 超星综合教务: getMenuList 取学期 → queryKbForGrdb 个人课表 (无参, session 态);
    // 该接口缺失或拒绝学生时, 改走课表页 queryKbForXsd 取参数 + sdpkkbList (学生端路径带 /xsd)
    // → getZclistByXnxq 节次时间。(对齐安卓 43e56822c / PR #590)
    if (this.school.type === JwProtocol.TYPE_CHAOXING) { this.evaluateFetch(CHAOXING_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 博雅研究生平台: term 列表取学期+开学日 → setting/current 节次时间 → 逐周 byStudent。
    if (this.school.type === JwProtocol.TYPE_BOYA_PP) { this.evaluateFetch(BOYA_PP_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 强智移动教务 SPA: serverconfig.json 发现 ApiUrl + sessionStorage.Token POST 课表。
    if (this.school.type === JwProtocol.TYPE_QZ_APP) { this.evaluateFetch(QZ_APP_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 北交大 AA 平台 (issue #19): /course_selection/ 双端点 HTML 拼组合源, JwBjtuParser 切段。
    if (this.school.type === JwProtocol.TYPE_BJTU) { this.evaluateFetch(BJTU_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // NBCC 经典正方 EAMS 形态B: enableFetch 恒 false 的 48 校零影响。
    if (this.school.type === JwProtocol.TYPE_CLASSIC_EAMS && this.school.enableFetch) { this.evaluateFetch(CLASSIC_EAMS_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 合工大 EAMS5: 四段 fetch; supwisdom 前缀按校推断; 安大自建新教务走 AHU 变体。
    if (this.school.type === JwProtocol.TYPE_EAMS5) {
      const prefix: string = eams5PathPrefixFor(this.school.url);
      const hasAhu: boolean = this.school.url.toLowerCase().indexOf('ahu.edu.cn') >= 0 ||
        this.currentUrl.toLowerCase().indexOf('ahu.edu.cn') >= 0;
      const js5: string = hasAhu ? AHU_FETCH_JS : EAMS5_FETCH_JS;
      this.evaluateFetch(js5.split(EAMS5_PREFIX_PLACEHOLDER).join(prefix), FETCH_TIMEOUT_MS);
      return;
    }
    // T5: 新版正方 — WebView 内 fetch kbList JSON (显式 zf_new 或 /jwglxt/ 或 /kbcx/ 或 WebVPN 重写)。
    if (shouldUseZfNewFetch(schoolType, this.currentUrl)) {
      this.evaluateFetch(ZF_NEW_FETCH_JS, FETCH_TIMEOUT_MS);
      return;
    }
    
    // T7: DFS frame 抓取 + ready 重试, 决策在解析层 (Android capture bar JwWebViewLoginScreen.kt:807-829 同构)
    this.captureSeq += 1;
    this.captureWithRetry(0, schoolType, this.captureSeq, (r: FrameCaptureResult) => {
      console.log('[JwWebView] captured frame=' + (r.selectedFramePath === null ? 'null' : r.selectedFramePath.join('/'))
        + ' anchors=' + r.matchedAnchors.join(',') + ' status=' + r.status);
      // #18: UCAS 入口是 SEP 门户, 学生登录后常停在 SEP 应用列表页点导入
      // (还没跳到 xkgo 课表页) → hint 换成精确动线指引, WRONG_PAGE 且 hint 非空时优先展示
      let hint: string = r.diagnosticHint;
      if (hint === WRONG_PAGE_HINT || hint === NO_FRAME_HINT) {
        hint = jwErrorText(hint);
      }
      if (r.status === FrameCaptureStatus.WRONG_PAGE && this.school.type === JwProtocol.TYPE_THU) {
        hint = getContext(this).resourceManager.getStringSync($r('app.string.jw_err_thu_course_page'));
      } else if (r.status === FrameCaptureStatus.WRONG_PAGE && this.school.type === JwProtocol.TYPE_UCAS
        && this.currentUrl.indexOf('sep.ucas.ac.cn') >= 0) {
        hint = getContext(this).resourceManager.getStringSync($r('app.string.jw_err_ucas_sep_portal'));
      }
      this.onDiagnosticResult(r);
      if (r.status === FrameCaptureStatus.OK || r.status === FrameCaptureStatus.EMPTY_SEMESTER) {
        this.deliverPageCapture(r.html);
      } else {
        this.onCaptureError(r, hint);
      }
    });
  }

  // fetch JS 注入超时闸 — 对齐 Android evaluateFetchWithTimeout
  // (JwWebViewLoginScreen.kt:416-426): begin 预算; sg 会话登记; 整段注入。
  // evaluateJavascript/runJavaScript 返回仅代表同步段跑完, 只有桥回调核销预算。
  private evaluateFetchWithTimeout(js: string, timeoutMs: number,
    captureId: string, sgAsset: boolean): void {
    this.cancelCapture();
    this.beginBudget(captureId, timeoutMs);
    if (sgAsset) {
      this.sgSessionId = captureId;
      if (this.sgInteraction !== null) {
        this.sgInteraction.beginSession(captureId);
      }
    }
    try {
      this.webController.runJavaScript(sgAsset ? js : scopeJwFetchScript(js, captureId));
    } catch (e) {
      console.error('[JwWebView] runJavaScript fetch failed: ' + e);
    }
  }

  /** 路由链默认入口 — 默认 20s 预算 + 自动 captureId (Android evaluateFetchWithTimeout 默认参数)。 */
  private evaluateFetch(js: string, timeoutMs: number): void {
    this.evaluateFetchWithTimeout(js, timeoutMs, util.generateRandomUUID(false), false);
  }

  // ── T7 帧捕获流程 (Android captureOnce/captureWithRetry/deliverPageCapture 同构) ──

  /**
   * 单次抓取: runJavaScript(CAPTURE_FRAMES_JS) → FrameSnapshotList.fromJson → selectBestFrame。
   * 脚本返回 JSON 文本; 若运行时把字符串结果再包一层引号转义, 由 unwrapJsString 还原。
   * THU: LIVE_HTML_JS 替换模板中的 outerHTML 读取 (Android captureOnce 同款字面替换)。
   */
  private captureOnce(declaredType: string | null, onResult: (r: FrameCaptureResult) => void): void {
    let js: string = CAPTURE_FRAMES_JS;
    if (declaredType === JwProtocol.TYPE_THU) {
      js = js.split('win.document.documentElement.outerHTML').join(LIVE_HTML_JS);
    }
    try {
      this.webController.runJavaScript(js + '(8);')
        .then((raw: string) => {
          if (!raw || raw.length === 0 || raw === 'null') {
            onResult(new FrameCaptureResult(null, '', [], FrameCaptureStatus.WRONG_PAGE,
              0, [], 0, 0, [], 
              getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_failed_no_response')), []));
            return;
          }
          try {
            const list: FrameSnapshotList = FrameSnapshotList.fromJson(unwrapJsString(raw));
            onResult(FrameTraversalTree.selectBestFrame(list, 8, declaredType));
          } catch (parseErr) {
            console.error('[JwWebView] parse frame snapshot failed: ' + parseErr);
            onResult(new FrameCaptureResult(null, '', [], FrameCaptureStatus.UNKNOWN,
              0, [], 0, 0, [], '解析抓取结果失败: ' + parseErr, []));
          }
        })
        .catch((err: Error) => {
          console.error('[JwWebView] runJavaScript frames failed: ' + err.message);
          onResult(new FrameCaptureResult(null, '', [], FrameCaptureStatus.UNKNOWN,
            0, [], 0, 0, [], '解析抓取结果失败: ' + err.message, []));
        });
    } catch (e) {
      console.error('[JwWebView] captureOnce failed: ' + e);
      onResult(new FrameCaptureResult(null, '', [], FrameCaptureStatus.UNKNOWN,
        0, [], 0, 0, [], '解析抓取结果失败: ' + e, []));
    }
  }

  /** 带重试的抓取: 空壳 iframe / 延迟渲染容器按 1500ms 间隔重试, 至多 3 次。 */
  private captureWithRetry(retryCount: number, declaredType: string | null, seq: number,
    onResult: (r: FrameCaptureResult) => void): void {
    this.captureOnce(declaredType, (first: FrameCaptureResult) => {
      if (seq !== this.captureSeq) {
        return;
      }
      const readiness: Readiness = RenderReadinessChecker.checkResult(first, retryCount);
      if (readiness === Readiness.READY) {
        onResult(first);
        return;
      }
      if (readiness === Readiness.DELAY) {
        console.log('[JwWebView] frame not ready, retry #' + (retryCount + 1) + ' after 1500ms');
        setTimeout(() => {
          if (seq !== this.captureSeq) {
            return;
          }
          this.captureWithRetry(retryCount + 1, declaredType, seq, onResult);
        }, 1500);
        return;
      }
      // GIVE_UP 状态升格映射 (Android captureWithRetry GIVE_UP 分支)
      let status: FrameCaptureStatus = first.status;
      let hint: string = first.diagnosticHint;
      if (first.status === FrameCaptureStatus.SESSION_EXPIRED) {
        status = FrameCaptureStatus.SESSION_EXPIRED;
        hint = first.diagnosticHint;
      } else if (first.html.trim().length === 0 || RenderReadinessChecker.checkBlankShell(first.html)) {
        status = FrameCaptureStatus.IFRAME_NAV_PENDING;
        hint = getContext(this).resourceManager.getStringSync($r('app.string.jw_err_iframe_nav_pending'));
      } else {
        status = FrameCaptureStatus.CONTAINER_EMPTY_AFTER_DELAY;
        hint = getContext(this).resourceManager.getStringSync($r('app.string.jw_err_container_empty_after_delay'));
      }
      onResult(new FrameCaptureResult(first.selectedFramePath, first.html, first.matchedAnchors, status,
        first.courseCount, first.blockedFrames, retryCount, first.maxDepthReached, first.skippedFrames, hint, first.allFrames));
    });
  }

  /**
   * THU 学期实况交付闸 — Android deliverPageCapture 同构: 学期日历原生抓取 →
   * token + URL 稳定性 + captureOnce 复采 + sameSemester 双检, 通过才 onHtmlCaptured。
   * Android 另检 webViewRef !== wv; harmony 控制器生命周期同屏, 以 currentUrl 覆盖。
   */
  private deliverPageCapture(html: string): void {
    if (this.school.type !== JwProtocol.TYPE_THU) {
      void this.onHtmlCaptured(html, this.school, [], '')
        .catch((captureError: Object) => {
          console.error(`[JwWebViewLoginScreen] onHtmlCaptured failed: ${String(captureError)}`);
        });
      return;
    }
    const initialUrl: string = this.currentUrl;
    this.thuCaptureToken += 1;
    const token: number = this.thuCaptureToken;
    const fail = (message: string): void => {
      this.onCaptureError(new FrameCaptureResult(null, '', [], FrameCaptureStatus.UNKNOWN,
        0, [], 0, 0, [], message, []), jwErrorText(message));
    };
    JwThuSemesterCapture.capture(html).then((payload: string) => {
      if (token !== this.thuCaptureToken) {
        return;
      }
      if (this.currentUrl !== initialUrl) {
        fail('采集期间页面已改变，请在所选学期课表重新导入');
        return;
      }
      this.captureOnce(JwProtocol.TYPE_THU, (current: FrameCaptureResult): void => {
        if (token !== this.thuCaptureToken) {
          return;
        }
        const okStatus: boolean = current.status === FrameCaptureStatus.OK
          || current.status === FrameCaptureStatus.EMPTY_SEMESTER;
        if (this.currentUrl !== initialUrl || !okStatus || !JwThuCapturePayload.sameSemester(html, current.html)) {
          fail('采集期间学期或页面已改变，请重新导入');
        } else {
      void this.onHtmlCaptured(payload, this.school, [], '')
        .catch((captureError: Object) => {
          console.error(`[JwWebViewLoginScreen] onHtmlCaptured failed: ${String(captureError)}`);
        });
        }
      });
    }).catch((err: Error) => {
      if (token === this.thuCaptureToken) {
        fail(err.message !== undefined && err.message !== '' ? err.message : '解析抓取结果失败');
      }
    });
  }

  /**
   * 分级错误提示 — 逐分支对齐 Android JwImportActivity.kt 的 onCaptureError
   * (1256-1268 行 when(result.status)): 分支顺序 CROSS_DOMAIN → CONTAINER_EMPTY →
   * IFRAME_NAV_PENDING → WRONG_PAGE → SESSION_EXPIRED → else jw_parse_empty。
   * CONTAINER_EMPTY_AFTER_DELAY 同 Android 直取资源不吃 hint。WRONG_PAGE 用 Android
   * ifBlank 同口径 (全空白视为空), 保证 #18 UCAS 动线指引优先。
   * 统一上抛父页面弹窗 (Android 错误统一 AlertDialog), 不再落 toast。
   */
  private onCaptureError(result: FrameCaptureResult, hint: string): void {
    const rm = getContext(this).resourceManager;
    let message: string = rm.getStringSync($r('app.string.jw_parse_empty'));
    if (result.status === FrameCaptureStatus.CROSS_DOMAIN_IFRAME_BLOCKED) {
      message = rm.getStringSync($r('app.string.jw_err_cross_domain_iframe').id, hint);
    } else if (result.status === FrameCaptureStatus.CONTAINER_EMPTY_AFTER_DELAY) {
      // Android 该分支直取资源 (hint 不参与), 鸿蒙同口径
      message = rm.getStringSync($r('app.string.jw_err_container_empty_after_delay'));
    } else if (result.status === FrameCaptureStatus.IFRAME_NAV_PENDING) {
      message = rm.getStringSync($r('app.string.jw_err_iframe_nav_pending'));
    } else if (result.status === FrameCaptureStatus.WRONG_PAGE) {
      message = hint.trim().length > 0 ? hint : rm.getStringSync($r('app.string.jw_err_wrong_page'));
    } else if (result.status === FrameCaptureStatus.SESSION_EXPIRED) {
      message = rm.getStringSync($r('app.string.jw_err_session_expired'));
    }
    this.onCaptureFailed(message, this.captureDiagnosticSummary(result, message));
  }

  /** 排错包抓取摘要 — 不含 HTML 正文 / Cookie / token。 */
  private captureDiagnosticSummary(result: FrameCaptureResult, message: string): JwCaptureDiagnosticSummary {
    const framePath: string = result.selectedFramePath === null ? '' : result.selectedFramePath.join('/');
    return {
      statusCode: result.status,
      courseCount: result.courseCount,
      retryCount: result.retryCount,
      maxDepthReached: result.maxDepthReached,
      matchedAnchors: result.matchedAnchors,
      selectedFramePath: framePath,
      htmlLength: result.html.length,
      frameCount: result.allFrames.length,
      blockedFrameCount: result.blockedFrames.length,
      skippedFrameCount: result.skippedFrames.length,
      userMessage: message,
      pageLocation: this.pageLocation()
    };
  }

  /** 对齐 Android JwDiagnosticSession.resetSession: 切换 WebView 时开启新会话。 */
  private resetDiagnosticSession(): void {
    this.diagnosticConsoleRows.splice(0, this.diagnosticConsoleRows.length);
    this.diagnosticRequestRows.splice(0, this.diagnosticRequestRows.length);
    this.diagnosticDownloadRows.splice(0, this.diagnosticDownloadRows.length);
    this.diagnosticJsNetworkRows.splice(0, this.diagnosticJsNetworkRows.length);
    this.diagnosticSessionStartMs = Date.now();
    const now: Date = new Date();
    this.diagnosticSessionState = `${now.getFullYear()}${this.pad2(now.getMonth() + 1)}${this.pad2(now.getDate())}` +
      `-${this.pad2(now.getHours())}${this.pad2(now.getMinutes())}${this.pad2(now.getSeconds())}`;
  }

  private pad2(value: number): string {
    return value.toString().padStart(2, '0');
  }

  diagnosticSessionId(): string {
    return this.diagnosticSessionState;
  }

  /** Android JwDiagnosticSession.recordJsNetwork (kt:171-175): 空白丢弃, 单条截 512KiB, ring 500 */
  private recordJsNetwork(json: string): void {
    if (json.trim().length === 0) { return; }
    this.diagnosticJsNetworkRows.unshift(json.length > 512 * 1024 ? json.substring(0, 512 * 1024) : json);
    if (this.diagnosticJsNetworkRows.length > DIAGNOSTIC_RING_LIMIT) {
      this.diagnosticJsNetworkRows.splice(DIAGNOSTIC_RING_LIMIT,
        this.diagnosticJsNetworkRows.length - DIAGNOSTIC_RING_LIMIT);
    }
  }

  /** Android exportJsNetwork (kt:177): 时间序 JSON 数组文本 (新条目在头, 反转后拼接) */
  exportJsNetworkText(): string {
    const ordered: string[] = this.diagnosticJsNetworkRows.slice().reverse();
    return '[' + ordered.join(',') + ']';
  }

  exportConsoleText(): string {
    // Android JwDiagnosticSession.exportConsole (kt:200-208) — 头三行 + 空行 + 时间序行
    const rows: JwDiagnosticConsoleRow[] = this.diagnosticConsoleRows;
    const lines: string[] = [];
    lines.push('# Session: ' + this.diagnosticSessionState);
    lines.push('# Total: ' + String(rows.length) + ' console messages');
    lines.push('# Format: +offsetMs LEVEL sourceId:line:col  message');
    lines.push('');
    for (let i: number = 0; i < rows.length; i++) {
      const source: string = rows[i].sourceId.length > 0 ? rows[i].sourceId : '-';
      lines.push(`+${rows[i].elapsedMs}ms ${rows[i].level} ${source}: ${rows[i].message}`);
    }
    return lines.join('\n') + '\n';
  }

  exportNetlogText(): string {
    // Android JwDiagnosticSession.exportNetlog (kt:180-198) — 头三行 + 空行 +
    // "+offsetMs METHOD status mime [MAIN] [REDIRECT] url" + "  > " 请求头逐行。
    // 平台差异: ArkWeb onInterceptRequest 只给请求侧, status 恒 -1 → "unknown",
    // mime 空 → "-", 响应头不可得 (Android shouldInterceptRequest 的 response 参数)。
    const rows: JwDiagnosticRequestRow[] = this.diagnosticRequestRows;
    const lines: string[] = [];
    lines.push('# Session: ' + this.diagnosticSessionState);
    lines.push('# Total: ' + String(rows.length) + ' requests');
    lines.push('# Format: +offsetMs METHOD status mime [MAIN|sub] [REDIRECT] url');
    lines.push('');
    for (let i: number = 0; i < rows.length; i++) {
      const row: JwDiagnosticRequestRow = rows[i];
      let flags: string = '';
      if (row.isMainFrame) { flags += ' MAIN'; }
      if (row.isRedirect) { flags += ' REDIRECT'; }
      const status: string = row.status < 0 ? 'unknown' : String(row.status);
      const mime: string = row.mime.length > 0 ? row.mime : '-';
      lines.push(`+${row.elapsedMs}ms ${row.method} ${status} ${mime}${flags} ${row.url}`);
      const keys: string[] = Object.keys(row.requestHeaders);
      for (let k: number = 0; k < keys.length; k++) {
        lines.push(`  > ${keys[k]}: ${row.requestHeaders[keys[k]]}`);
      }
    }
    return lines.join('\n') + '\n';
  }

  mainDocumentHtml(): string {
    return '';
  }

  /** ArkWeb 当前页面 Cookie 快照, 只在用户主动导出时读取。 */
  currentCookies(): Promise<string> {
    try {
      return Promise.resolve(webview.WebCookieManager.fetchCookieSync(this.currentUrl) ?? '');
    } catch (error) {
      console.error('[JwWebView] fetch cookie failed: ' + String(error));
      return Promise.resolve('');
    }
  }

  /** WebView 内任意只读 JS, 仅供诊断收集器调用。 */
  evaluateJsForDiagnostics(js: string): Promise<string | null> {
    try {
      return this.webController.runJavaScript(js).then((result: string): string | null => {
        return unwrapJsString(result);
      }).catch((error: Error): string | null => {
        console.error('[JwWebView] diagnostic JS failed: ' + error.message);
        return null;
      });
    } catch (error) {
      console.error('[JwWebView] diagnostic JS setup failed: ' + String(error));
      return Promise.resolve(null);
    }
  }

  /**
   * 一次性 __sleepyDiagBridge 重放 (Android withTimeoutOrNull + DiagnosticReplayBridge)。
   * runJavaScript 不等 Promise; 结果由 JS 桥回调核销, 超时返回 null (Android 同语义)。
   */
  evaluateReplayJs(js: string, timeoutMs: number): Promise<string | null> {
    return new Promise<string | null>((resolve: (value: string | null) => void): void => {
      let settled: boolean = false;
      const timer: number = setTimeout((): void => {
        if (settled) {
          return;
        }
        settled = true;
        this.replayBridgeReply = null;
        resolve(null);
      }, timeoutMs);
      this.replayBridgeReply = (json: string): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        resolve(json);
      };
      try {
        this.webController.runJavaScript(js);
      } catch (error) {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          this.replayBridgeReply = null;
          console.error('[JwWebView] replay JS failed: ' + String(error));
          resolve(null);
        }
      }
    });
  }

  /** Android exportDownloads — 元数据文本; ArkWeb 无实体字节 (头注释平台差异)。 */
  exportDownloadsText(): string {
    let output: string = '# Download metadata\n';
    for (let i = 0; i < this.diagnosticDownloadRows.length; i++) {
      output += this.diagnosticDownloadRows[i] + '\n';
    }
    return output;
  }

  /** 当前页面地址去掉 query 与 fragment, 防止 token 随 URL 进入排错包。 */
  private pageLocation(): string {
    const cut: number = this.currentUrl.search(/[?#]/);
    return cut >= 0 ? this.currentUrl.substring(0, cut) : this.currentUrl;
  }

  /** 拖拽偏移钳制 — Android clampJwGlassDragOffset 同构: 钳制在屏内, 松手驻留不回弹。 */
  private clampDy(value: number, min: number, max: number): number {
    if (value < min) {
      return min;
    }
    if (value > max) {
      return max;
    }
    return value;
  }

  build() {
    Stack() {
      // ── 全屏 WebView 底层 (Android: WebView 撑满, 玻璃控件浮于其上) ──
      Column() {
      // ── WebView + Progress ──────────────────────
      Stack() {
        // sg_asset 进页用适配器 importUrl(Android JwWebViewLoginScreen.kt:866-870):
        // 未选适配器先落 about:blank, 选择确认后 loadUrl(importUrl)。
          Web({
            src: this.isSg() && this.sgAdapters.length > 0
              ? (this.sgAdapterChoice !== null
                ? (this.webSourceUrl.length > 0 ? this.webSourceUrl : this.sgAdapterChoice.importUrl)
                : 'about:blank')
              : (this.webSourceUrl.length > 0 ? this.webSourceUrl : (this.school.url || 'https://www.baidu.com')),
            controller: this.webController
          })
            .width('100%')
            .height('100%')
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .mixedMode(MixedMode.All)
            .zoomAccess(true)
            .overviewModeAccess(true)
            .onControllerAttached((): void => {
              this.onWebAttached();
            })
          // SDK 验证: onPageBegin(callback: Callback<OnPageBeginEvent>), event.url: string
          .onPageBegin((event) => {
            if (event && !this.editingUrl && event.url.length > 0) {
              this.currentUrl = event.url;
              console.log(`[JwWebView] onPageBegin url=${event.url}`);
            }
            // Android onPageStarted (JwWebViewLoginScreen.kt:873):
            // cancelCapture(收预算/结束 sg 会话, 不关适配器选择框) + 重置 sgDocumentUsed。
            this.cancelCapture(false);
            this.sgDocumentUsed = false;
            this.webError = '';
          })
          // SDK 验证: onPageEnd(callback: Callback<OnPageEndEvent>), event.url: string
          .onPageEnd((event) => {
            if (event) {
              console.log(`[JwWebView] onPageEnd url=${event.url}`);
            }
            // Android JwWebViewClientBuilder.onPageFinished 等价：页面完成后注入
            // viewport，且在 300ms 后重注入一次以覆盖延迟挂载的 meta 标签。
            try {
              this.webController.runJavaScript(DIAGNOSTIC_NETWORK_INSTALL_JS);
            } catch (installError) {
              console.error('[JwWebView] diagnostic network install failed: ' + String(installError));
            }
            if (this.desktopUa) {
              try {
                this.webController.runJavaScript(DESKTOP_VIEWPORT_JS);
                setTimeout((): void => {
                  if (!this.desktopUa) {
                    return;
                  }
                  try {
                    this.webController.runJavaScript(DESKTOP_VIEWPORT_JS);
                  } catch (e) {
                    console.error('[JwWebView] delayed desktop viewport failed: ' + e);
                  }
                }, 300);
              } catch (e) {
                console.error('[JwWebView] desktop viewport failed: ' + e);
              }
            }
          })
          // SDK 验证: onProgressChange(callback: Callback<OnProgressChangeEvent>), event.newProgress: number
          .onProgressChange((event) => {
            if (event) {
              this.progress = event.newProgress;
            }
          })
          // SDK 验证: onErrorReceive(callback: Callback<OnErrorReceiveEvent>)
          .onErrorReceive((event) => {
            if (event) {
              console.error(`[JwWebView] error: ${event?.error?.getErrorInfo()}`);
              // 子资源失败不影响页面使用, 只提示主页面打不开
              if (event.request.isMainFrame()) {
                this.webError = getContext(this).resourceManager.getStringSync($r('app.string.jw_web_load_failed'));
              }
            }
          })
            .onInterceptRequest((event: OnInterceptRequestEvent): WebResourceResponse | undefined => {
              const req: WebResourceRequest | undefined = event === undefined ? undefined : event.request;
              if (req === undefined) {
                return undefined;
              }
              const headerRows: Header[] = req.getRequestHeader();
              const headers: Record<string, string> = {};
              for (let i: number = 0; i < headerRows.length; i++) {
                headers[headerRows[i].headerKey] = headerRows[i].headerValue;
              }
              this.diagnosticRequestRows.push({
                elapsedMs: Date.now() - this.diagnosticSessionStartMs,
                method: req.getRequestMethod(), url: req.getRequestUrl(),
                status: -1, mime: '', requestHeaders: headers,
                isRedirect: req.isRedirect(), isMainFrame: req.isMainFrame()
              });
              if (this.diagnosticRequestRows.length > DIAGNOSTIC_RING_LIMIT) {
                this.diagnosticRequestRows.splice(0, this.diagnosticRequestRows.length - DIAGNOSTIC_RING_LIMIT);
              }
              return undefined;
            })
            .onConsole((event) => {
              if (event && event.message) {
                const message: ConsoleMessage = event.message;
                const source: string = message.getSourceId();
                this.diagnosticConsoleRows.push({
                  elapsedMs: Date.now() - this.diagnosticSessionStartMs,
                  level: consoleLevelName(message.getMessageLevel()), message: message.getMessage(), sourceId: source
                });
                if (this.diagnosticConsoleRows.length > DIAGNOSTIC_RING_LIMIT) {
                  this.diagnosticConsoleRows.splice(0, this.diagnosticConsoleRows.length - DIAGNOSTIC_RING_LIMIT);
                }
                console.log(`[JwWebView] console: ${message.getMessage()}`);
              }
              return true;
            })
            // Android setDownloadListener → JwDiagnosticSession.recordDownload。
            // ArkWeb 只给元数据; 实体字节走系统下载, 不落 ring (平台差异已在 dump 头注释记录)。
            .onDownloadStart((event) => {
              if (event && event.url && event.url.length > 0) {
                const elapsed: number = Date.now() - this.diagnosticSessionStartMs;
                this.diagnosticDownloadRows.push(
                  `+${elapsed}ms ${event.mimetype ?? ''} ${event.contentLength ?? 0} ${event.url}`);
                this.diagnosticDownloadRows.push(`  User-Agent: ${event.userAgent ?? ''}`);
                this.diagnosticDownloadRows.push(`  Content-Disposition: ${event.contentDisposition ?? ''}`);
                if (this.diagnosticDownloadRows.length > DIAGNOSTIC_RING_LIMIT * 3) {
                  this.diagnosticDownloadRows.splice(0, this.diagnosticDownloadRows.length - DIAGNOSTIC_RING_LIMIT * 3);
                }
              }
            })
            // Android javaScriptCanOpenWindowsAutomatically = true
            .allowWindowOpenMethod(true)
            .attributeModifier(new SslProceedWebModifier(this.isEmulator))
            .key('jw_web')

        // ── 主页面加载失败: 盖在网页区域上, 带重试 ──
        if (this.webError.length > 0) {
          Column({ space: 12 }) {
            Text(this.webError)
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(SleepyThemeContext.colors.error)
              .textAlign(TextAlign.Center)
            Button($r('app.string.pg_retry'))
              .fontColor(SleepyThemeContext.colors.onPrimary)
              .backgroundColor(SleepyThemeContext.colors.primary)
              .onClick((): void => {
                this.webError = '';
                this.reloadPage();
              })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .padding(24)
          .backgroundColor(SleepyThemeContext.colors.background)
        }

        // ── Progress Bar ───────────────────────────
        if (this.progress > 0 && this.progress < 100) {
          Row() {
            Progress({ value: this.progress, type: ProgressType.Linear })
              .width('100%')
              .height(3)
              .color(SleepyThemeContext.colors.primary)
              .style({ strokeWidth: 3 })
          }
          .width('100%')
          .position({ top: 0, left: 0 })
        }
      }
      .layoutWeight(1)
      .width('100%');
      }
      .width('100%')
      .height('100%')
      .backgroundColor(SleepyThemeContext.colors.background)
      .onAreaChange((oldArea: Area, newArea: Area): void => {
        this.screenHeight = newArea.height as number;
      })

      // ── 浮动玻璃工具栏 (Android JwImportGlassChrome 工具栏, 可拖拽驻留) ──
      Column() {
        Row() {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_arrow_back')).width(22).height(22).fillColor(SleepyThemeContext.colors.onSurface)
          }
          .width(48).height(48)
          .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
          .accessibilityText($r('app.string.back'))
          .onClick(() => {
            if (this.editingUrl) {
              this.editingUrl = false;
              return;
            }
            this.cancelCapture();
            this.onBack();
          })

          Column() {
            if (this.editingUrl) {
              TextInput({ text: this.urlDraft, placeholder: $r('app.string.jw_url_hint') })
                .width('100%')
                .fontColor(SleepyThemeContext.colors.onSurface)
                .placeholderColor(SleepyThemeContext.colors.onSurfaceVariant)
                .backgroundColor(SleepyThemeContext.colors.surfaceContainerHighest)
                .borderRadius(SleepyShapes.medium)
                .height(44)
                .enterKeyType(EnterKeyType.Go)
                .onChange((value: string) => {
                  this.urlDraft = value;
                })
                .onSubmit(() => {
                  this.submitUrl();
                })
            } else {
              Text(this.toolbarCollapsed ? this.school.name : this.currentUrl.length > 0 ? this.currentUrl : this.school.url)
                .fontSize(this.toolbarCollapsed ? SleepyTypography.titleSmall.fontSize : 15)
                .fontWeight(this.toolbarCollapsed ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(SleepyThemeContext.colors.onSurface)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .margin({ left: 8, right: 8 })
          .padding(this.toolbarCollapsed && !this.editingUrl
            ? { left: 12, right: 12, top: 8, bottom: 8 }
            : (this.editingUrl ? { left: 0, right: 0, top: 0, bottom: 0 }
              : { left: 14, right: 14, top: 11, bottom: 11 }))
          .constraintSize({ minHeight: this.toolbarCollapsed && !this.editingUrl ? 40 : 44 })
          .borderRadius(24)
          .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
          .onClick((): void => {
            if (!this.toolbarCollapsed && !this.editingUrl) {
              this.urlDraft = this.currentUrl.length > 0 ? this.currentUrl : this.school.url;
              this.editingUrl = true;
            }
          })

          if (!this.toolbarCollapsed || this.editingUrl) {
          Button({ type: ButtonType.Circle }) {
            Image($r(this.editingUrl ? 'app.media.ic_check' : 'app.media.ic_edit'))
              .width(22)
              .height(22)
              .fillColor(SleepyThemeContext.colors.onBackground)
          }
          .width(48)
          .height(48)
          .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
          .enabled(this.isWebReady)
          .accessibilityText(this.editingUrl ? $r('app.string.jw_url_submit') : $r('app.string.jw_edit_url'))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            if (this.editingUrl) {
              this.submitUrl();
            } else {
              this.urlDraft = this.currentUrl.length > 0 ? this.currentUrl : this.school.url;
              this.editingUrl = true;
            }
          })

          if (!this.editingUrl) {
            if (this.sgAdapters.length > 1) {
              Button({ type: ButtonType.Circle }) {
                Image($r('app.media.ic_school')).width(22).height(22)
                  .fillColor(SleepyThemeContext.colors.onSurface);
              }.width(48).height(48).margin({ left: 8 })
              .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
              .enabled(this.isWebReady)
              .onClick((): void => { this.chooseSgAdapter(); });
            }
            Button({ type: ButtonType.Circle }) {
              Image($r(this.desktopUa ? 'app.media.ic_phone' : 'app.media.ic_computer'))
                .width(22)
                .height(22)
                .fillColor(SleepyThemeContext.colors.onBackground)
            }
            .width(48)
            .height(48)
            .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
            .enabled(this.isWebReady)
            .margin({ left: 8 })
            .accessibilityText(this.desktopUa ? $r('app.string.jw_toggle_mobile_ua') : $r('app.string.jw_toggle_desktop_ua'))
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .onClick(() => {
              this.toggleDesktopUa();
            })

            Button({ type: ButtonType.Circle }) {
              Image($r('app.media.ic_refresh'))
                .width(22)
                .height(22)
                .fillColor(SleepyThemeContext.colors.onBackground)
            }
            .width(48)
            .height(48)
            .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
            .enabled(this.isWebReady)
            .margin({ left: 8 })
            .accessibilityText($r('app.string.jw_refresh'))
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .onClick(() => {
              this.reloadPage();
            })
          }
          }
          if (this.toolbarCollapsed && !this.editingUrl) {
            Button({ type: ButtonType.Circle }) {
              Image($r('app.media.ic_chevron_down')).width(22).height(22)
                .fillColor(SleepyThemeContext.colors.onSurface);
            }.width(48).height(48).backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
            .onClick((): void => { this.toolbarCollapsed = false; });
          }
        }
        .width('100%')
        .height(48)
        .alignItems(VerticalAlign.Center)
        if (!this.toolbarCollapsed || this.editingUrl) {
          Row({ space: 8 }) {
            Text(this.school.name).fontSize(SleepyTypography.titleSmall.fontSize)
              .fontWeight(FontWeight.Medium).fontColor(SleepyThemeContext.colors.onSurface)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .constraintSize({ minHeight: 40 }).borderRadius(24)
              .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
            Blank();
            Button({ type: ButtonType.Circle }) {
              Image($r('app.media.ic_chevron_up')).width(22).height(22)
                .fillColor(SleepyThemeContext.colors.onSurface);
            }.width(48).height(48).backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
            .onClick((): void => { this.toolbarCollapsed = true; this.editingUrl = false; });
          }.width('100%').height(48).margin({ top: 8 });
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8 })
      .position({ top: 0, left: 0 })
      .translate({ x: 0, y: this.toolbarDy })
      .onAreaChange((oldArea: Area, newArea: Area): void => {
        this.toolbarHeight = newArea.height as number;
      })
      .gesture(PanGesture({ direction: PanDirection.Vertical })
        .onActionStart((): void => {
          this.toolbarDragBase = this.toolbarDy;
        })
        .onActionUpdate((event: GestureEvent): void => {
          this.toolbarDy = this.clampDy(this.toolbarDragBase + event.offsetY, 0,
            this.screenHeight - this.toolbarHeight);
        }))

      // ── 浮动捕获条 (Android JwImportGlassCaptureBar: 提示卡 + 导入按钮, 可拖拽驻留) ──
      Column() {
        Row({ space: 12 }) {
          Column({ space: 2 }) {
            Text(this.diagnosticOnly ? $r('app.string.jw_diag_capture_hint') : $r('app.string.jw_after_login'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
            Text(this.captureNavigationHint())
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontWeight(FontWeight.Medium)
              .fontColor(SleepyThemeContext.colors.onSurface)
            Text($r('app.string.jw_glass_drag_hint'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(20)
          .backgroundColor(this.chromeBackground()).backgroundBlurStyle(this.chromeBlur(), dialogBlurOptions(this.isDark))
          .shadow({ radius: 12, color: '#33000000', offsetY: 4 })

          // kt JwImportGlassChrome.kt:836-861: glasmioChromeEnabled → GlasmioProminentActionButton
          // (Large50 / 17sp-18lh / W510 / h20 / spacedBy4 + Text start6 / Capsule, 字节码实证);
          // else GlassButton standalone (minBody33.5 / 16sp Normal / 胶囊 / h16v10 调用方覆盖)
          if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
            Button() {
              Row({ space: 4 }) {
                Image($r('app.media.ic_check_circle'))
                  .width(20)
                  .height(20)
                  .fillColor(SleepyThemeContext.colors.onPrimary)
                Text(this.diagnosticOnly ? $r('app.string.jw_diag_capture') : $r('app.string.jw_import_page'))
                  .fontSize(17)
                  .lineHeight(18)
                  .fontWeight(510)
                  .fontColor(SleepyThemeContext.colors.onPrimary)
                  .padding({ left: 6 })
              }
              .alignItems(VerticalAlign.Center)
            }
            .type(ButtonType.Capsule)
            .backgroundColor(SleepyThemeContext.colors.primary)
            .constraintSize({ minHeight: 50 })
            .padding({ left: 20, right: 20 })
            .onClick(() => this.captureHtml())
            .enabled(this.isWebReady)
          } else {
            Button() {
              Row() {
                Image($r('app.media.ic_check_circle'))
                  .width(20)
                  .height(20)
                  .fillColor(this.isWebReady ? SleepyThemeContext.colors.onPrimary
                    : withAlpha(SleepyThemeContext.colors.onSurface, 0.38))
                Text(this.diagnosticOnly ? $r('app.string.jw_diag_capture') : $r('app.string.jw_import_page'))
                  .fontSize(16)
                  .fontWeight(FontWeight.Normal)
                  .fontColor(this.isWebReady ? SleepyThemeContext.colors.onPrimary
                    : withAlpha(SleepyThemeContext.colors.onSurface, 0.38))
                  .padding({ left: 6 })
              }
              .alignItems(VerticalAlign.Center)
            }
            .type(ButtonType.Capsule)
            .backgroundColor(this.isWebReady ? SleepyThemeContext.colors.primary
              : withAlpha(SleepyThemeContext.colors.onSurface, 0.12))
            .constraintSize({ minHeight: 33.5 })
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .onClick(() => this.captureHtml())
            .enabled(this.isWebReady)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 8 })
      .position({ bottom: 0, left: 0 })
      .translate({ x: 0, y: this.captureDy })
      .onAreaChange((oldArea: Area, newArea: Area): void => {
        this.captureHeight = newArea.height as number;
      })
      // 长按后才进入拖动 (Android awaitLongPress 后跟手), 用顺序手势组把两段串起来。
      .gesture(GestureGroup(GestureMode.Sequence,
        LongPressGesture({ repeat: false }),
        PanGesture({ direction: PanDirection.Vertical })
          .onActionStart((): void => {
            this.captureDragBase = this.captureDy;
          })
          .onActionUpdate((event: GestureEvent): void => {
            this.captureDy = this.clampDy(this.captureDragBase + event.offsetY,
              -(this.screenHeight - this.captureHeight), 0);
          })))

      // ── sg_asset 适配器选择覆盖层(Android showJwSgAdapterChooser 等价)──
      if (this.sgChooserVisible) {
        this.SgAdapterChooserBuilder()
      }
      // ── sg_asset 交互弹窗覆盖层(Android JwSgAssetInteraction AlertDialog 等价)──
      if (this.sgDialog !== null) {
        this.SgInteractionDialogBuilder()
      }
    }
    .width('100%')
    .height('100%')
  }

  /** 单选列表覆盖层 — Android JwSgAdapterChooser.kt AlertDialog.setSingleChoiceItems 等价。 */
  private isGlass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  /** 浮动工具栏与提示卡的底色: 液态玻璃透明加背景模糊, 经典主题实色。 */
  private chromeBackground(): ResourceColor {
    return this.isGlass() ? Color.Transparent : SleepyThemeContext.colors.surfaceContainer;
  }

  private chromeBlur(): BlurStyle {
    return dialogShellBlur(this.isGlass());
  }

  /** 两个自绘弹窗的内容区留白; 动作区由 DialogActionButtons 单独排在下面。 */
  private sgDialogBodyPadding(): Padding {
    return this.isGlass() ? dialogContentPadding(true) : { left: 24, right: 24, top: 24, bottom: 16 };
  }

  @Builder
  SgAdapterChooserBuilder() {
    Column() {
      Column() {
        Column() {
        Text($r('app.string.jw_select_academic_adapter'))
          .fontSize(dialogTitleFontSize(this.isGlass()))
          .lineHeight(dialogTitleLineHeight(this.isGlass()))
          .fontWeight(dialogTitleWeight(this.isGlass()))
          .fontColor(SleepyThemeContext.colors.onSurface)
        List() {
          ForEach(this.sgAdapters, (entry: SchoolEntry, index: number) => {
            ListItem() {
              Row() {
                Column() {
                  Text(entry.adapterName)
                    .fontSize(SleepyTypography.bodyMedium.fontSize)
                    .fontColor(SleepyThemeContext.colors.onSurface)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(entry.importUrl)
                    .fontSize(SleepyTypography.labelSmall.fontSize)
                    .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Radio({ value: String(index), group: 'sgAdapterChooser' })
                  .checked(this.sgChooserIndex === index)
                  .onChange((isChecked: boolean) => {
                    if (isChecked) {
                      this.sgChooserIndex = index;
                    }
                  })
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .onClick(() => {
                this.sgChooserIndex = index;
              })
            }
          }, (entry: SchoolEntry) => entry.adapterId + entry.importUrl)
        }
        .width('100%')
        .constraintSize({ maxHeight: 300 })
        .scrollBar(BarState.Auto)

        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(this.sgDialogBodyPadding())

        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            confirmEnabled: this.sgChooserIndex >= 0,
            onConfirm: (): void => {
              if (this.sgChooserIndex >= 0 && this.sgChooserIndex < this.sgAdapters.length) {
                this.onAdapterChosen(this.sgAdapters[this.sgChooserIndex]);
              }
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => {
              this.sgChooserVisible = false;
            },
            isDark: this.isDark
          })
        }
        .width('100%')
        .padding(this.isGlass() ? { bottom: 0 } : { left: 24, right: 24, bottom: 24 })
      }
      .width(dialogShellWidth(this.isGlass()))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.isGlass()) })
      .margin(this.isGlass() ? { left: 24, right: 24 } : { left: 0, right: 0 })
      .borderRadius(dialogShellRadius(this.isGlass()))
      .backgroundColor(dialogShellBackground(this.isGlass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.isGlass()), dialogBlurOptions(this.isDark))
      // 卡片自己接住点击, 不让空白处的点击落到遮罩把选择框关掉。
      .onClick((): void => {})
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(dialogShellScrim(this.isGlass(), this.isDark))
    .onClick(() => {
      this.sgChooserVisible = false;
    })
  }

  /** sg 交互弹窗覆盖层 — Android JwSgAssetInteraction AlertDialog 三型等价
   *  (alert=消息, prompt=输入, selection=单选)。 */
  @Builder
  SgInteractionDialogBuilder() {
    Column() {
      Column() {
        Column() {
        Text(this.sgDialog !== null ? this.sgDialog.title : '')
          .fontSize(dialogTitleFontSize(this.isGlass()))
          .lineHeight(dialogTitleLineHeight(this.isGlass()))
          .fontWeight(dialogTitleWeight(this.isGlass()))
          .fontColor(SleepyThemeContext.colors.onSurface)
        if (this.sgDialog !== null && this.sgDialog.kind === 'alert') {
          Scroll() {
            Text(this.sgDialog.content)
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
              .width('100%')
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: 300 })
          .margin({ top: 8 })
        }
        if (this.sgDialog !== null && this.sgDialog.kind === 'prompt') {
          Text(this.sgDialog.tip)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
            .margin({ top: 8 })
          TextInput({ text: this.sgInputText })
            .width('100%')
            .fontColor(SleepyThemeContext.colors.onSurface)
            .placeholderColor(SleepyThemeContext.colors.onSurfaceVariant)
            .backgroundColor(SleepyThemeContext.colors.surfaceContainerHighest)
            .borderRadius(SleepyShapes.medium)
            .height(56)
            .margin({ top: 8 })
            .enabled(this.sgDialog !== null && !this.sgDialog.submitting)
            .onChange((value: string) => {
              this.sgInputText = value;
            })
        }
        if (this.sgDialog !== null && this.sgDialog.kind === SG_KIND_SELECTION) {
          List() {
            ForEach(this.sgDialog.items, (item: string, index: number) => {
              ListItem() {
                Row() {
                  Text(item)
                    .fontSize(SleepyTypography.bodyMedium.fontSize)
                    .fontColor(this.sgDialog !== null && this.sgDialog.selectedIndex === index
                      ? SleepyThemeContext.colors.primary : SleepyThemeContext.colors.onSurface)
                    .layoutWeight(1)
                  Radio({ value: item, group: 'sgInteractionDialog' })
                    .checked(this.sgDialog !== null && this.sgDialog.selectedIndex === index)
                    .onChange((isChecked: boolean) => {
                      if (isChecked && this.sgInteraction !== null) {
                        this.sgInteraction.selectIndex(index);
                      }
                    })
                }
                .width('100%')
                .padding({ top: 8, bottom: 8 })
                .onClick(() => {
                  if (this.sgInteraction !== null) {
                    this.sgInteraction.selectIndex(index);
                  }
                })
              }
            }, (item: string, index: number) => `${item}_${String(index)}`)
          }
          .width('100%')
          .constraintSize({ maxHeight: 260 })
          .scrollBar(BarState.Auto)
        }
        if (this.sgDialog !== null && this.sgDialog.errorVisible) {
          Text(this.sgDialog.error)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(SleepyThemeContext.colors.error)
            .margin({ top: 8 })
        }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(this.sgDialogBodyPadding())

        Column() {
          DialogActionButtons({
            confirmText: this.sgDialog !== null && this.sgDialog.confirmText.length > 0
              ? this.sgDialog.confirmText : getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            confirmEnabled: this.sgDialog !== null && !this.sgDialog.submitting
              && (this.sgDialog.kind !== SG_KIND_SELECTION || this.sgDialog.selectedIndex >= 0),
            onConfirm: (): void => {
              this.submitSgDialog();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => {
              if (this.sgInteraction !== null) {
                this.sgInteraction.cancelFromDialog();
              }
            },
            isDark: this.isDark
          })
        }
        .width('100%')
        .padding(this.isGlass() ? { bottom: 0 } : { left: 24, right: 24, bottom: 24 })
      }
      .width(dialogShellWidth(this.isGlass()))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.isGlass()) })
      .margin(this.isGlass() ? { left: 24, right: 24 } : { left: 0, right: 0 })
      .borderRadius(dialogShellRadius(this.isGlass()))
      .backgroundColor(dialogShellBackground(this.isGlass(), this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.isGlass()), dialogBlurOptions(this.isDark))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(dialogShellScrim(this.isGlass(), this.isDark))
  }

  /** 弹窗确认 — answer 按请求类型成形后交状态机(Android submit 等价)。 */
  private submitSgDialog(): void {
    const dialog: SgDialogSnapshot | null = this.sgDialog;
    const interaction: JwSgAssetInteraction | null = this.sgInteraction;
    if (dialog === null || interaction === null) {
      return;
    }
    if (dialog.submitting) {
      return;
    }
    if (dialog.kind === SG_KIND_SELECTION && dialog.selectedIndex < 0) {
      return;
    }
    if (dialog.kind === SG_KIND_PROMPT) {
      interaction.submit(this.sgInputText);
      return;
    }
    if (dialog.kind === SG_KIND_SELECTION) {
      interaction.submit(dialog.selectedIndex);
      return;
    }
    interaction.submit(true);
  }
}

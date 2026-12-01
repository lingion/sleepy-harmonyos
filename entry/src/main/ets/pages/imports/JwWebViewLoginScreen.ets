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
import { webview } from '@kit.ArkWeb';
import { promptAction } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { SleepyThemeContext, WakeUpColorScheme, SleepyTypography } from '../../theme/Theme';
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
import { WISEDU_FETCH_JS, NUIT_FETCH_JS, KUST_FETCH_JS, NEU_FETCH_JS,
  YETHAN_FETCH_JS, CQU_FETCH_JS, CHAOXING_FETCH_JS, QZ_APP_FETCH_JS,
  BOYA_PP_FETCH_JS, WHUT_FETCH_JS, EAMS5_FETCH_JS, CLASSIC_EAMS_FETCH_JS,
  BJTU_FETCH_JS, SEU_WISEDU_PATCH } from '../../jw/JwLoginFetchJs';
import { shouldUseZfNewFetch, scopeJwFetchScript } from '../../jw/JwFetchRouting';
import { ZF_NEW_FETCH_JS } from '../../jw/JwZfNewFetchJs';
import { CF_NEW_FETCH_JS } from '../../jw/JwCfNewFetchJs';
import { FETCH_JS as AHU_FETCH_JS } from '../../jw/JwAhuCapture';
import { eams5PathPrefixFor, EAMS5_PREFIX_PLACEHOLDER } from '../../jw/Eams5PathPrefix';
import { CAPTURE_FRAMES_JS } from '../../jw/JwFrameCaptureJs';
import { FrameCaptureStatus, FrameCaptureResult, FrameSnapshotList, FrameTraversalTree, RenderReadinessChecker, Readiness } from '../../jw/JwWebViewFrameCapture';
import { LIVE_HTML_JS, JwThuSemesterCapture } from '../../jw/JwThuSemesterCapture';
import { JwThuCapturePayload } from '../../jw/JwThuparser';

// Android JwWebViewLoginScreen.kt:93/96 — sg_asset 专用超时: 拾光适配脚本逐周
// 请求可达 60s+, 20s 闸会误杀慢部署; 普通抓取保持 20s。
const FETCH_TIMEOUT_MS: number = 20000;
const SG_ASSET_TIMEOUT_MS: number = 120000;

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

// ─── 主组件（子组件，被 JwImportPage 使用）─────────────

@Component
export struct JwWebViewLoginScreen {
  @Prop school: JwSchoolInfo;
  onHtmlCaptured: (html: string, school: JwSchoolInfo, periods: PeriodInfo[]) => void = () => {};
  onBack: () => void = () => {};
  @State progress: number = 0;
  @State isWebReady: boolean = false;
  @State webError: string = '';
  /** Android wv.url 等价 — onPageBegin 持续跟踪, 路由链用 (AHU/zf_new 判定)。 */
  private currentUrl: string = '';
  /** THU 学期实况采集令牌 — deliverPageCapture 并发令牌闸 (Android thuCaptureToken)。 */
  private thuCaptureToken: number = 0;
  private isEmulator: boolean = false;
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

  aboutToAppear(): void {
    // 模拟器/预览器 ArkWeb 的 WebAttribute shim 缺 API-12 onSslErrorEvent（实测 crash）
    this.isEmulator = deviceInfo.productModel === 'emulator';
    // Android JwWebViewLoginScreen.kt:173 — 按校取拾光适配清单条目。
    try {
      this.sgAdapters = JwSgAssetBridge.entries(getContext(this) as common.Context, this.school.name);
    } catch (e) {
      this.sgAdapters = [];
    }
    // 注册 JS 桥回调 — 必须在 Web 加载前注册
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
    } catch (e) {
      console.error('[JwWebView] registerJavaScriptProxy failed: ' + e);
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
      if (snapshot !== null) {
        this.sgInputText = snapshot.defaultText;
      }
    };
    // Android JwWebViewLoginScreen.kt:884-886 — 多适配器进页即弹选择。
    if (this.isSg() && this.sgAdapters.length > 0) {
      this.sgChooserVisible = true;
    }
  }

  private isSg(): boolean {
    return this.school.type === JwProtocol.TYPE_SG_ASSET;
  }

  aboutToDisappear(): void {
    // Android cancelCapture(dismissAdapter = true) + WebView 清理。
    this.cancelCapture();
    try {
      this.webController.stop();
      this.webController.deleteJavaScriptRegister('__sleepyBridge');
      this.webController.removeCache(false);
    } catch (e) {
      console.error('[JwWebView] cleanup failed: ' + e);
    }
  }

  // ── 采集预算(Android JwFetchBudget 等价)───────────────────────────
  private beginBudget(captureId: string, timeoutMs: number): void {
    this.cancelBudget();
    this.budgetCaptureId = captureId;
    this.budgetDeadline = Date.now() + timeoutMs;
    this.armBudgetTimer();
  }

  private armBudgetTimer(): void {
    if (this.budgetCaptureId === null) {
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
    this.cancelCapture();
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_fetch_timeout_short')) });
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
  }

  /** Android fetchBudget.setWaiting: 交互弹窗等待用户时暂停预算计时。 */
  private setBudgetWaiting(waiting: boolean): void {
    if (this.budgetCaptureId === null) {
      return;
    }
    if (waiting) {
      if (this.budgetTimer >= 0) {
        clearTimeout(this.budgetTimer);
        this.budgetTimer = -1;
      }
    } else {
      this.armBudgetTimer();
    }
  }

  // ── sg_asset 采集生命周期(Android JwWebViewLoginScreen.kt:201-218)──
  /** Android cancelCapture: 预算取消 + (可选)关选择框 + 结束交互会话 + shim cancelSession。 */
  cancelCapture(dismissAdapter: boolean = true): void {
    this.cancelBudget();
    if (dismissAdapter) {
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
    this.sgChooserVisible = false;
    try {
      this.webController.loadUrl(entry.importUrl);
    } catch (e) {
      console.error('[JwWebView] load adapter importUrl failed: ' + e);
    }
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
      console.log(`[JwWebView] wisedu fetched JSON len=${data.length} periods=${periods.length}`);
      this.onHtmlCaptured(data, this.school, periods);
    } else {
      const err = (obj['err'] as string) || "";
      this.cancelCapture();
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_fetch_failed',
        err !== '' ? err : getContext(this).resourceManager.getStringSync($r('app.string.jw_page_not_loaded')))) });
    }
  }

  // 抓取当前页面 HTML — 完整保留 Kotlin capture bar onClick 逻辑
  private captureHtml(): void {
    if (!this.isWebReady) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_webview_not_ready')) });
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
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_no_shiguang_script')) });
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
    // 新青果 NTSS: FullCalendar getCalendarWeekDatas JSON, 逐周并行 POST 1..22 周合并 (cf_new)。
    if (this.school.type === JwProtocol.TYPE_CF_NEW) { this.evaluateFetch(CF_NEW_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // WHUT: 金智 jwapp 变体 — kcbcxby 微应用三段 fetch。
    if (this.school.type === JwProtocol.TYPE_WHUT) { this.evaluateFetch(WHUT_FETCH_JS, FETCH_TIMEOUT_MS); return; }
    // 超星综合教务: getMenuList 取学期 → queryKbForGrdb 个人课表 → getZclistByXnxq 节次时间。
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
    this.captureWithRetry(0, schoolType, (r: FrameCaptureResult) => {
      console.log('[JwWebView] captured frame=' + (r.selectedFramePath === null ? 'null' : r.selectedFramePath.join('/'))
        + ' anchors=' + r.matchedAnchors.join(',') + ' status=' + r.status);
      // #18: UCAS 入口是 SEP 门户, 学生登录后常停在 SEP 应用列表页点导入
      // (还没跳到 xkgo 课表页) → hint 换成精确动线指引, WRONG_PAGE 且 hint 非空时优先展示
      let hint: string = r.diagnosticHint;
      if (r.status === FrameCaptureStatus.WRONG_PAGE && this.school.type === JwProtocol.TYPE_THU) {
        hint = getContext(this).resourceManager.getStringSync($r('app.string.jw_err_thu_course_page'));
      } else if (r.status === FrameCaptureStatus.WRONG_PAGE && this.school.type === JwProtocol.TYPE_UCAS
        && this.currentUrl.indexOf('sep.ucas.ac.cn') >= 0) {
        hint = getContext(this).resourceManager.getStringSync($r('app.string.jw_err_ucas_sep_portal'));
      }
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
   * harmony runJavaScript 直接回传脚本结果字符串(SDK 已解引号), 无需 Android JSONTokener 解引号层。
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
              0, [], 0, 0, [], 'WebView 未返回响应', []));
            return;
          }
          try {
            const list: FrameSnapshotList = FrameSnapshotList.fromJson(raw);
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
  private captureWithRetry(retryCount: number, declaredType: string | null, onResult: (r: FrameCaptureResult) => void): void {
    this.captureOnce(declaredType, (first: FrameCaptureResult) => {
      const readiness: Readiness = RenderReadinessChecker.checkResult(first, retryCount);
      if (readiness === Readiness.READY) {
        onResult(first);
        return;
      }
      if (readiness === Readiness.DELAY) {
        console.log('[JwWebView] frame not ready, retry #' + (retryCount + 1) + ' after 1500ms');
        setTimeout(() => {
          this.captureWithRetry(retryCount + 1, declaredType, onResult);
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
        hint = '课表框架尚未开始加载(重试 ' + retryCount + ' 次), 请等页面完全显示课表后再点导入';
      } else {
        status = FrameCaptureStatus.CONTAINER_EMPTY_AFTER_DELAY;
        hint = '课表容器存在但内容未填充(重试 ' + retryCount + ' 次), 请等待页面完全加载后再点导入';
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
      this.onHtmlCaptured(html, this.school, []);
      return;
    }
    const initialUrl: string = this.currentUrl;
    this.thuCaptureToken += 1;
    const token: number = this.thuCaptureToken;
    const fail = (message: string): void => {
      this.onCaptureError(new FrameCaptureResult(null, '', [], FrameCaptureStatus.UNKNOWN,
        0, [], 0, 0, [], message, []), message);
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
          this.onHtmlCaptured(payload, this.school, []);
        }
      });
    }).catch((err: Error) => {
      if (token === this.thuCaptureToken) {
        fail(err.message !== undefined && err.message !== '' ? err.message : '解析抓取结果失败');
      }
    });
  }

  // 分级错误提示 — Android JwImportActivity.kt:1130-1148 onCaptureError 同构 (status→资源串映射)
  private onCaptureError(result: FrameCaptureResult, hint: string): void {
    if (result.status === FrameCaptureStatus.CROSS_DOMAIN_IFRAME_BLOCKED) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_err_cross_domain_iframe', hint)) });
      return;
    }
    if (result.status === FrameCaptureStatus.CONTAINER_EMPTY_AFTER_DELAY) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_err_container_empty_after_delay')) });
      return;
    }
    if (result.status === FrameCaptureStatus.IFRAME_NAV_PENDING) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_err_iframe_nav_pending')) });
      return;
    }
    if (result.status === FrameCaptureStatus.WRONG_PAGE) {
      promptAction.showToast({ message: hint !== '' ? hint : getContext(this).resourceManager.getStringSync($r('app.string.jw_err_wrong_page')) });
      return;
    }
    if (result.status === FrameCaptureStatus.SESSION_EXPIRED) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_err_session_expired')) });
      return;
    }
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.jw_parse_empty')) });
  }

  build() {
    Stack() {
      Column() {
      // ── Top Bar ──────────────────────────────────
      Row() {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(22)
            .fontColor([SleepyThemeContext.colors.onBackground])
        }
        .width(40).height(40)
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          // Android BackHandler (JwWebViewLoginScreen.kt:453-461):
          // 结束在途采集 → WebView 能后退则后退, 否则退出本屏。
          this.cancelCapture();
          try {
            if (this.webController.accessBackward()) {
              this.webController.backward();
            } else {
              this.onBack();
            }
          } catch (e) {
            this.onBack();
          }
        })

        Column() {
          Text(this.school.name)
            .fontSize(SleepyTypography.titleMedium.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(SleepyThemeContext.colors.onBackground)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(JwProtocol.displayName(this.school.type))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 8 })
      }
      .width('100%')
      .height(56)
      .padding({ left: 4, right: 16 })
      .alignItems(VerticalAlign.Center)

      // ── WebView + Progress ──────────────────────
      Stack() {
        // sg_asset 进页用适配器 importUrl(Android JwWebViewLoginScreen.kt:866-870):
        // 未选适配器先落 about:blank, 选择确认后 loadUrl(importUrl)。
        Web({
          src: this.isSg() && this.sgAdapters.length > 0
            ? (this.sgAdapterChoice !== null ? this.sgAdapterChoice.importUrl : 'about:blank')
            : (this.school.url || 'https://www.baidu.com'),
          controller: this.webController
        })
          .width('100%')
          .height('100%')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .mixedMode(MixedMode.All)
          .zoomAccess(true)
          .overviewModeAccess(true)
          // SDK 验证: onPageBegin(callback: Callback<OnPageBeginEvent>), event.url: string
          .onPageBegin((event) => {
            if (event) {
          this.currentUrl = event.url;
              console.log(`[JwWebView] onPageBegin url=${event.url}`);
            }
            // Android onPageStarted (JwWebViewLoginScreen.kt:873):
            // cancelCapture(收预算/结束 sg 会话, 不关适配器选择框) + 重置 sgDocumentUsed。
            this.cancelCapture(false);
            this.sgDocumentUsed = false;
          })
          // SDK 验证: onPageEnd(callback: Callback<OnPageEndEvent>), event.url: string
          .onPageEnd((event) => {
            if (event) {
              console.log(`[JwWebView] onPageEnd url=${event.url}`);
            }
            this.isWebReady = true;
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
            }
          })
          // SDK 验证: onSslErrorEvent(callback: OnSslErrorEventCallback)
          // SslErrorEvent.handler 是 SslErrorHandler，有 handleConfirm() 和 handleCancel()
          // ⚠ 挂到 attributeModifier 里注册（见 SslProceedWebModifier）：模拟器
          // WebAttribute shim 缺 API-12 onSslErrorEvent，直接链会崩。
          // SDK 验证: onConsole(callback: Callback<OnConsoleEvent, boolean>)
          // OnConsoleEvent.message 是 ConsoleMessage，有 getMessage(): string
          .onConsole((event) => {
            if (event && event.message) {
              console.log(`[JwWebView] console: ${event.message.getMessage()}`);
            }
            return true;
          })
          .attributeModifier(new SslProceedWebModifier(this.isEmulator))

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
      if (this.webError) {
        Text(this.webError)
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(SleepyThemeContext.colors.error)
          .padding(12)
          .width('100%');
      }

      // ── Capture Bar（完整保留 Kotlin CaptureBar）──
      Row() {
        Column() {
          Text($r('app.string.jw_after_login'))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
          Text($r('app.string.jw_nav_hint'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(SleepyThemeContext.colors.onSurface)
        }
        .layoutWeight(1)

        Button() {
          Row() {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(14)
              .fontColor([SleepyThemeContext.colors.onPrimary])
              .margin({ right: 6 })
            Text($r('app.string.jw_import_page'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(SleepyThemeContext.colors.onPrimary)
          }
        }
        .type(ButtonType.Capsule)
        .backgroundColor(SleepyThemeContext.colors.primary)
        .borderRadius(24)
        .onClick(() => this.captureHtml())
        .enabled(this.isWebReady)
      }
      .width('100%')
      .padding(16)
      .backgroundColor(SleepyThemeContext.colors.surfaceContainer)
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(SleepyThemeContext.colors.background)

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
  @Builder
  SgAdapterChooserBuilder() {
    Column() {
      Column() {
        Text($r('app.string.pg_select_academic_adapter'))
          .fontSize(SleepyTypography.titleMedium.fontSize)
          .fontWeight(FontWeight.Bold)
          .fontColor(SleepyThemeContext.colors.onSurface)
        List() {
          ForEach(this.sgAdapters, (entry: SchoolEntry, index: number) => {
            ListItem() {
              Row() {
                Text(entry.adapterName)
                  .fontSize(SleepyTypography.bodyMedium.fontSize)
                  .fontColor(SleepyThemeContext.colors.onSurface)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(entry.importUrl)
                  .fontSize(SleepyTypography.labelSmall.fontSize)
                  .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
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
        .height('100%')
        .constraintSize({ maxHeight: 300 })
        .scrollBar(BarState.Auto)

        Row() {
          Text($r('app.string.cancel'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
            .onClick(() => {
              this.sgChooserVisible = false;
            })
          Text($r('app.string.ok'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.sgChooserIndex >= 0
              ? SleepyThemeContext.colors.primary : SleepyThemeContext.colors.onSurfaceVariant)
            .margin({ left: 24 })
            .onClick(() => {
              if (this.sgChooserIndex >= 0 && this.sgChooserIndex < this.sgAdapters.length) {
                this.onAdapterChosen(this.sgAdapters[this.sgChooserIndex]);
              }
            })
        }
        .margin({ top: 16 })
        .justifyContent(FlexAlign.End)
        .width('100%')
      }
      .padding(20)
      .borderRadius(16)
      .backgroundColor(SleepyThemeContext.colors.surfaceContainerHigh)
      .width('86%')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#99000000')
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
        Text(this.sgDialog !== null ? this.sgDialog.title : '')
          .fontSize(SleepyTypography.titleMedium.fontSize)
          .fontWeight(FontWeight.Bold)
          .fontColor(SleepyThemeContext.colors.onSurface)
        if (this.sgDialog !== null && this.sgDialog.kind === 'alert') {
          Text(this.sgDialog.content)
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
            .margin({ top: 8 })
        }
        if (this.sgDialog !== null && this.sgDialog.kind === 'prompt') {
          Text(this.sgDialog.tip)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
            .margin({ top: 8 })
          TextInput({ text: this.sgInputText })
            .width('100%')
            .height(40)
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
        Row() {
          Text($r('app.string.cancel'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
            .onClick(() => {
              if (this.sgInteraction !== null) {
                this.sgInteraction.cancelFromDialog();
              }
            })
          Text(this.sgDialog !== null && this.sgDialog.confirmText.length > 0
            ? this.sgDialog.confirmText : $r('app.string.ok'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.sgDialog !== null && !this.sgDialog.submitting
              && (this.sgDialog.kind !== SG_KIND_SELECTION || this.sgDialog.selectedIndex >= 0)
              ? SleepyThemeContext.colors.primary : SleepyThemeContext.colors.onSurfaceVariant)
            .margin({ left: 24 })
            .onClick(() => {
              this.submitSgDialog();
            })
        }
        .margin({ top: 16 })
        .justifyContent(FlexAlign.End)
        .width('100%')
      }
      .padding(20)
      .borderRadius(16)
      .backgroundColor(SleepyThemeContext.colors.surfaceContainerHigh)
      .width('86%')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#99000000')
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
    interaction.submit(true);
  }
}
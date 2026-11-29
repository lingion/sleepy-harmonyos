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
import { SleepyThemeContext, WakeUpColorScheme, SleepyTypography } from '../../theme/Theme';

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
const WISEDU_FETCH_JS = `
(function(){
  try {
    if (location.href.indexOf('/jwapp/') < 0) {
      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录并进入教务系统课表页面再点导入'}));
      return;
    }
    fetch('/jwapp/sys/wdkb/*default/index.do', {credentials:'include'})
    .then(function(){
      return fetch('/jwapp/sys/wdkb/modules/jshkcb/dqxnxq.do', {
        method:'POST',
        headers:{'X-Requested-With':'XMLHttpRequest'},
        credentials:'include'
      });
    })
    .then(function(r){ return r.json(); })
    .then(function(d){
      var xnxq = '';
      try { xnxq = d.datas.dqxnxq.rows[0].DM; } catch(e) {}
      if (!xnxq) throw new Error('无法获取当前学期');
      return fetch('/jwapp/sys/wdkb/modules/xskcb/xskcb.do', {
        method:'POST',
        headers:{'Content-Type':'application/x-www-form-urlencoded','X-Requested-With':'XMLHttpRequest'},
        body:'XNXQDM='+encodeURIComponent(xnxq),
        credentials:'include'
      }).then(function(r){ return r.text().then(function(txt){
        return {xnxq:xnxq, txt:txt};
      });});
    })
    .then(function(o){
      var periods = [];
      try {
        var nodes = document.querySelectorAll('[class*="jc"],[class*="jcdm"],[class*="jcbz"],[id*="node"],[id*="jc"]');
        var seen = {};
        for (var i = 0; i < nodes.length; i++) {
          var txt = (nodes[i].innerText || nodes[i].textContent || '').trim();
          var m = txt.match(/^([0-9]{1,2})[:\\s]+([0-2]?[0-9]:[0-5][0-9])[~～-]([0-2]?[0-9]:[0-5][0-9])$/);
          if (m && !seen[m[1]]) {
            seen[m[1]] = true;
            periods.push({node:parseInt(m[1],10), start:m[2], end:m[3]});
          }
        }
        if (periods.length === 0) {
          var allText = document.body.innerText || '';
          var re = /([0-9]{1,2})[:\\s]\\s*([0-2]?[0-9]:[0-5][0-9])[~～-]([0-2]?[0-9]:[0-5][0-9])/g;
          var mm;
          while ((mm = re.exec(allText)) !== null) {
            var n = parseInt(mm[1], 10);
            if (n >= 1 && n <= 20 && !seen[n]) {
              seen[n] = true;
              periods.push({node:n, start:mm[2], end:mm[3]});
            }
          }
        }
        periods.sort(function(a,b){ return a.node - b.node; });
      } catch(e) { periods = []; }
      window.__sleepyBridge.onWiseduResult(JSON.stringify({
        ok:true,
        data:o.txt,
        xnxq:o.xnxq,
        periods:periods
      }));
    })
    .catch(function(e){
      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));
    });
  } catch(err) {
    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));
  }
})();
`;

// ─── 普通 HTML 抓取 JS（完整保留原 Kotlin 逻辑）─────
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
  private isEmulator: boolean = false;
  private webController: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    // 模拟器/预览器 ArkWeb 的 WebAttribute shim 缺 API-12 onSslErrorEvent（实测 crash）
    this.isEmulator = deviceInfo.productModel === 'emulator';
    // 注册 JS 桥回调 — 必须在 Web 加载前注册
    // SDK 验证: registerJavaScriptProxy(object, name, methodList, asyncMethodList?, permission?)
    try {
      this.webController.registerJavaScriptProxy({
        onWiseduResult: (json: string) => {
          this.handleWiseduResult(json);
        }
      }, '__sleepyBridge', ['onWiseduResult']);
    } catch (e) {
      console.error('[JwWebView] registerJavaScriptProxy failed: ' + e);
    }
  }

  aboutToDisappear(): void {
    try {
      this.webController.stop();
      this.webController.deleteJavaScriptRegister('__sleepyBridge');
      this.webController.removeCache(false);
    } catch (e) {
      console.error('[JwWebView] cleanup failed: ' + e);
    }
  }

  // wisedu (金智) 协议：WebView 内 fetch 课表 JSON 的回调结果处理
  // 完整保留 Kotlin handleWiseduResult 逻辑
  private handleWiseduResult(json: string): void {
    try {
      const obj = JSON.parse(json) as Record<string, Object>;
      if (obj['ok'] === true) {
        const data = (obj['data'] as string) || "";
        if (!data) {
          promptAction.showToast({ message: '抓取失败：网页无响应（可能还在加载）' });
        } else {
          const periods: PeriodInfo[] = [];
          const periodsArr = obj['periods'] as PeriodInfo[] | undefined;
          if (periodsArr && Array.isArray(periodsArr)) {
            for (const p of periodsArr) {
              periods.push({
                node: typeof p.node === 'number' ? p.node : 0,
                start: typeof p.start === 'string' ? p.start : "",
                end: typeof p.end === 'string' ? p.end : ""
              });
            }
          }
          console.log(`[JwWebView] wisedu fetched JSON len=${data.length} periods=${periods.length}`);
          this.onHtmlCaptured(data, this.school, periods);
        }
      } else {
        const err = (obj['err'] as string) || "";
        promptAction.showToast({ message: `抓取失败: ${err || '页面尚未完全加载'}` });
      }
    } catch (e) {
      console.error('[JwWebView] parse wisedu result failed: ' + e);
      promptAction.showToast({ message: '抓取返回格式异常' });
    }
  }

  // 抓取当前页面 HTML — 完整保留 Kotlin capture bar onClick 逻辑
  private captureHtml(): void {
    if (!this.isWebReady) {
      promptAction.showToast({ message: 'WebView 未就绪' });
      return;
    }

    promptAction.showToast({ message: '正在抓取课表…' });

    // wisedu (金智 jwapp)：课表数据在 JSON API 不在页面 HTML，改用 fetch 拿 JSON
    if (this.school.type === JwProtocol.TYPE_WISEDU) {
      try {
        this.webController.runJavaScript(WISEDU_FETCH_JS);
      } catch (e) {
        console.error('[JwWebView] runJavaScript wisedu failed: ' + e);
      }
      return;
    }

    // 普通 HTML 抓取 — 使用 runJavaScript 返回 Promise<string>
    // SDK 验证: runJavaScript(script: string): Promise<string>
    try {
      this.webController.runJavaScript(CAPTURE_HTML_JS)
        .then((result: string) => {
          console.log(`[JwWebView] evaluateJavascript returned len=${result ? result.length : 0}`);
          if (!result || result === 'null' || result === '') {
            promptAction.showToast({ message: '抓取失败：网页无响应（可能还在加载）' });
            return;
          }
          try {
            const parsed = JSON.parse(result) as Record<string, Object>;
            const ok = parsed['ok'] === true;
            if (!ok || !parsed['html']) {
              const err = (parsed['err'] as string) || "";
              promptAction.showToast({ message: `抓取失败: ${err || '页面尚未完全加载'}` });
              return;
            }
            const html = parsed['html'] as string;
            console.log(`[JwWebView] captured html len=${html.length}`);
            this.onHtmlCaptured(html, this.school, []);
          } catch (parseErr) {
            console.error('[JwWebView] parse capture JSON failed: ' + parseErr);
            promptAction.showToast({ message: '抓取返回格式异常' });
          }
        })
        .catch((err: Error) => {
          console.error('[JwWebView] evaluateJavascript failed: ' + err.message);
          promptAction.showToast({ message: 'JS执行失败: ' + err.message });
        });
    } catch (e) {
      console.error('[JwWebView] captureHtml failed: ' + e);
    }
  }

  build() {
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
        .onClick(() => this.onBack())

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
        Web({ src: this.school.url || 'https://www.baidu.com', controller: this.webController })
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
              console.log(`[JwWebView] onPageBegin url=${event.url}`);
            }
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
          Text("完成登录后")
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(SleepyThemeContext.colors.onSurfaceVariant)
          Text("导航到「个人课表」页，再点右侧按钮")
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
            Text("导入此页")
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
  }
}
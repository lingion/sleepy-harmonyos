# WebView JS 注入脚本安全性审计报告

**审计文件**: `entry/src/main/ets/pages/imports/JwWebViewLoginScreen.ets`  
**审计范围**: WISEDU_FETCH_JS / CAPTURE_HTML_JS 的路径匹配、跨域访问、页面跳转检测  
**审计日期**: 2026-07-30

---

## 1. WISEDU_FETCH_JS（第 33-103 行）

### 1.1 路径匹配缺陷 — ⚠️ 中危

**位置**: 第 36 行
```javascript
if (location.href.indexOf('/jwapp/') < 0) {
```

**问题**: 使用 `indexOf` 做**子串匹配**而非路径前缀匹配。

- ❌ 一个恶意 URL 如 `https://evil.com/?fake=/jwapp/` 或 `https://evil.com/#/jwapp/` 会通过此检查。
- ❌ 没有任何 **origin/domain 校验** — 脚本不验证当前页面是否确实来自预期的学校域名。
- ❌ 与 `detectProtocolFromUrl()`（JwImportViewModel.ets:137）的检测逻辑一致，都是 `includes` 子串匹配，链路上无更强校验。

**风险**: 如果用户被诱导导航到钓鱼页面（如通过 WebView 内的链接跳转），只要 URL 包含 `/jwapp/` 子串，WISEDU_FETCH_JS 就会执行并向攻击者服务器发送带 cookie 的 fetch 请求。

**建议**:
```javascript
// 更严格的检查
var url = new URL(location.href);
if (url.pathname.indexOf('/jwapp/') !== 0 && !url.pathname.startsWith('/jwapp/')) {
  // 也检查 pathname 以 '/' 开头后跟 'jwapp/'
  // 拒绝
}
// 增加白名单域名校验
```

---

### 1.2 带凭据的 fetch — ⚠️ 中危

**位置**: 第 40, 45, 57 行
```javascript
fetch('/jwapp/sys/wdkb/*default/index.do', {credentials:'include'})
fetch('/jwapp/sys/wdkb/modules/jshkcb/dqxnxq.do', { ... credentials:'include' })
fetch('/jwapp/sys/wdkb/modules/xskcb/xskcb.do', { ... credentials:'include' })
```

**问题**:
- `credentials:'include'` 将 **cookies + HTTP Auth** 随请求发送。
- 一旦路径匹配被绕过（见 1.1），凭据直接泄露给攻击者控制的 origin。
- 请求使用相对路径，自动解析到 `location.origin`，完全依赖当前页 origin 的正确性。

**建议**: 在 WISEDU_FETCH_JS 中增加 origin 白名单：
```javascript
var ALLOWED_ORIGINS = ['https://jwgl.hrbeu.edu.cn', 'https://example.edu.cn'];
if (ALLOWED_ORIGINS.indexOf(location.origin) === -1) { /* reject */ }
```

---

### 1.3 JSON 解析无容错 / 数据完整性无校验 — ℹ️ 低危

**位置**: 第 49-51 行
```javascript
try { xnxq = d.datas.dqxnxq.rows[0].DM; } catch(e) {}
```

**问题**: 响应数据无完整性校验（无签名/HMAC），如果中间人篡改响应（与 MixedMode.All 组合），可能注入恶意数据。

---

## 2. CAPTURE_HTML_JS（第 106-125 行）

### 2.1 contentDocument 跨域访问 — ⚠️ 中危

**位置**: 第 109-118 行
```javascript
var ifrs = document.getElementsByTagName('iframe');
for (var i = 0; i < ifrs.length; i++) {
    try { iframeContent += ifrs[i].contentDocument.documentElement.outerHTML; } catch(e) {}
}
var frs = document.getElementsByTagName('frame');
for (var i = 0; i < frs.length; i++) {
    try { frameContent += frs[i].contentDocument.documentElement.outerHTML; } catch(e) {}
}
```

**问题**:

| 场景 | 行为 | 风险 |
|------|------|------|
| **同源 iframe** | `contentDocument` 可读，HTML 被捕获 | 如教务页面嵌入了同源小部件（成绩查询、个人信息等），敏感数据会被一并抓取 |
| **跨源 iframe** | `SecurityError`，被 `catch(e){}` 静默吞掉 | 无日志、无提示，用户/开发者不知道部分内容丢失 |

- **静默失败**: 跨域错误被完全吞掉，既不记录也不上报。`catch(e){}` 空块意味着即使合法的跨域 iframe（如第三方验证码、广告）导致捕获不完整，也毫无线索。
- **隐私泄露**: 同源 iframe 的全部 HTML（包括内嵌表单、token、个人信息）被拼接到 `html` 字段中，最终通过 `onHtmlCaptured` 回调传出。

**建议**:
```javascript
// 至少记录跨域失败
try { 
  iframeContent += ifrs[i].contentDocument.documentElement.outerHTML; 
} catch(e) { 
  console.warn('[CAPTURE] Cross-origin iframe skipped: ' + e.message);
  iframeContent += '<!-- cross-origin iframe skipped -->';
}

// 或更严格：只捕获来自已知同源域的 iframe
var allowedDomain = 'jwgl.hrbeu.edu.cn';
if (ifrs[i].src.indexOf(allowedDomain) >= 0) {
  // 允许捕获
}
```

---

## 3. 页面跳转/导航检测 — ⚠️ 中危

### 3.1 isWebReady 状态管理缺陷

**位置**: 第 135, 299 行

```typescript
@State isWebReady: boolean = false;

// onPageEnd 回调:
.onPageEnd((event) => {
    this.isWebReady = true;  // 只设 true，从不重置
})
```

**问题**:
- `isWebReady` 在首次 `onPageEnd` 后被设为 `true`，**此后永不重置为 `false`**。
- 用户在教务系统内点击链接跳转到其他页面时：
  - `onPageBegin` 触发（第 289 行，仅打日志）
  - `onPageEnd` 触发（第 295 行，设 `isWebReady = true` — 已经是 true，无变化）
  - **中间的加载状态无法被检测到**
- 用户在页面加载中途点击"导入此页"按钮，WISEDU_FETCH_JS 或 CAPTURE_HTML_JS 可能在**错误的页面/半加载状态**下执行。

**风险**:
1. 用户从教务首页登录 → 导航到课表页 → 此时按钮可点击
2. 用户在课表页内点击"成绩查询"链接 → WebView 开始加载成绩页
3. 加载期间用户点击"导入此页" → 捕获的是正在加载的成绩页（可能空白/残缺）或前一个课表页（取决于时机）

**建议**:
```typescript
.onPageBegin((event) => {
    this.isWebReady = false;   // 新导航开始，按钮应失效
    console.log(`[JwWebView] onPageBegin url=${event.url}`);
})
.onPageEnd((event) => {
    this.isWebReady = true;
    console.log(`[JwWebView] onPageEnd url=${event.url}`);
})
```

---

### 3.2 无 onLoadIntercept 拦截

**位置**: Web 组件配置（第 280-328 行），缺少 `onLoadIntercept`

**问题**: WebView 未设置 `onLoadIntercept` 回调，无法拦截/阻止 WebView 内的恶意跳转。用户可能被页面内链接或 JS `window.location` 重定向到非教务站点。

**建议**:
```typescript
.onLoadIntercept((event) => {
    const url = event?.data?.getRequestUrl() || '';
    // 仅允许同域或教务子域导航
    if (!url.startsWith(this.school.url)) {
      // 可选：弹窗确认或直接拒绝
      console.warn('[JwWebView] Blocked navigation to: ' + url);
      return true; // 拦截
    }
    return false;
})
```

---

### 3.3 无双重提交/防抖保护

**位置**: 第 192-243 行 `captureHtml()`

**问题**: 按钮通过 `enabled(this.isWebReady)` 禁用，但 `isWebReady` 在调用期间不变。用户可能：
- 快速双击 → 两次 `runJavaScript` → 两次 `handleWiseduResult` / `onHtmlCaptured` → 双份数据导入
- （ArkTS 按钮 click 通常有默认防抖，但不应依赖此假设）

**建议**: 增加 `isCapturing` 状态标志。

---

## 4. WebView 基础设施安全配置

### 4.1 MixedMode.All — ⚠️ 中危

**位置**: 第 285 行
```typescript
.mixedMode(MixedMode.All)
```

**问题**: 允许 HTTPS 页面中加载 HTTP 资源。如果学校教务服务器同时提供 HTTP/HTTPS（常见于老旧系统），攻击者可在同一网络下实施 SSL stripping。

**建议**: 改为 `MixedMode.Compatibility` 或完全禁用，至少对生产环境限制为 `MixedMode.None`。

---

### 4.2 SSL 错误处理不完整 — ℹ️ 低危

**位置**: 第 315-319 行
```typescript
.onSslErrorEvent((event) => {
    event.handler.handleCancel();
    this.webError = '教务网站证书验证失败，已停止加载';
})
```

**问题**: 
- 取消加载后用户仍停留在空白 WebView 上，无导航回退。
- 没有提供"忽略证书错误继续"的选项（某些校内自签名证书场景需要）。

---

### 4.3 无域名白名单 — ⚠️ 中危

**位置**: 第 280 行
```typescript
Web({ src: this.school.url || 'https://www.baidu.com', controller: this.webController })
```

**问题**:
- `this.school.url` 直接来自 `schools.json`（JwImportViewModel.ets:77），无运行时验证。
- 如果 `schools.json` 被篡改（供应链攻击、本地文件修改），可注入任意 URL。
- 降级 URL `https://www.baidu.com` 完全不相关，用户体验差且可能引发混淆。

**建议**:
```typescript
private isValidSchoolUrl(url: string): boolean {
  try {
    const u = new URL(url);
    return u.protocol === 'https:' && u.hostname.endsWith('.edu.cn');
  } catch { return false; }
}
```

---

### 4.4 无 CSP / 安全头 — ℹ️ 建议

WebView 未通过 `onInterceptRequest` 或配置注入 Content-Security-Policy 头。攻击者如果能在页面内注入脚本，可自由执行任意 JS（包括修改 `window.__sleepyBridge` 回调行为）。

---

## 5. 汇总

| # | 问题 | 位置 | 严重度 | 类型 |
|---|------|------|--------|------|
| 1 | `location.href.indexOf('/jwapp/')` 子串匹配 | WISEDU_FETCH_JS:36 | ⚠️ 中 | 路径匹配 |
| 2 | `fetch()` + `credentials:'include'` 无 origin 校验 | WISEDU_FETCH_JS:40-57 | ⚠️ 中 | 跨域/凭据 |
| 3 | `contentDocument` 无来源检查 + 静默吞错 | CAPTURE_HTML_JS:109-118 | ⚠️ 中 | 跨域 |
| 4 | `isWebReady` 只设 true 不重置 | JwWebViewLoginScreen:299 | ⚠️ 中 | 导航检测 |
| 5 | 缺少 `onLoadIntercept` 跳转拦截 | JwWebViewLoginScreen:280 | ⚠️ 中 | 导航检测 |
| 6 | `MixedMode.All` 允许降级 | JwWebViewLoginScreen:285 | ⚠️ 中 | 传输安全 |
| 7 | `school.url` 无域名白名单校验 | JwWebViewLoginScreen:280 | ⚠️ 中 | 输入校验 |
| 8 | 无双重提交防抖 | captureHtml():192 | ℹ️ 低 | TOCTOU |
| 9 | SSL 证书取消后无恢复路径 | JwWebViewLoginScreen:317 | ℹ️ 低 | UX/安全 |
| 10 | JSON 响应无完整性校验 | WISEDU_FETCH_JS:49-51 | ℹ️ 低 | 数据完整性 |

**总体评估**: 存在 **6 个中危**问题，主要集中在路径匹配不严谨导致的跨 origin 风险，以及导航状态管理缺失导致的 TOCTOU 风险。建议优先修复 #1-#6。所有问题均有明确的修复建议，改动量小且向后兼容。

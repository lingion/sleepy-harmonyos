/**
 * JwFetchRouting.ets — Android ui/screen/imports/JwFetchRouting.kt + JwFetchBudget.kt
 * scopeJwFetchScript 的移植。
 */

import { JwProtocol } from './JwProtocol';

/** Android WEBVPN_HTTP_HEX: /http/<小写 hex 4-8 位>/ 重写形态 (WebVPN)。 */
const WEBVPN_HTTP_HEX: RegExp = new RegExp('/http/[0-9a-f]{4,8}/');

/**
 * Android JwFetchRouting.kt shouldUseZfNewFetch 同构:
 * 专用校采集器都未命中后的最终 zf_new 判定。
 * isIeas = 显式 qz_ieas 或 URL 含 /ieas2.1/ (忽略大小写);
 * 命中 = 非 ieas 且 (显式 zf_new 或 /jwglxt/ 或 /kbcx/ 或 WebVPN 重写形态)。
 */
export function shouldUseZfNewFetch(schoolType: string, currentUrl: string): boolean {
  const isIeas: boolean = schoolType === JwProtocol.TYPE_QZ_IEAS ||
    currentUrl.toLowerCase().indexOf('/ieas2.1/') >= 0;
  return !isIeas && (schoolType === JwProtocol.TYPE_ZF_NEW ||
    currentUrl.toLowerCase().indexOf('/jwglxt/') >= 0 ||
    currentUrl.toLowerCase().indexOf('/kbcx/') >= 0 ||
    WEBVPN_HTTP_HEX.test(currentUrl));
}

/**
 * Android JwFetchBudget.kt scopeJwFetchScript 同构: 桥引用按词法捕获进闭包,
 * 回调信封注入本次 captureId, 脚本内的 window.__sleepyBridge 全量改指本地桥。
 * 迟到的上一代回调因此无法冒领新采集的 captureId (预算核销拦截)。
 */
export function scopeJwFetchScript(script: string, captureId: string): string {
  return '(function(__sleepyNativeBridge){\n' +
    '  var __sleepyCaptureBridge = {onWiseduResult:function(json){\n' +
    '    var payload;\n' +
    '    try { payload = JSON.parse(json); }\n' +
    "    catch(e) { payload = {ok:false,err:'教务响应格式无效'}; }\n" +
    '    if (!payload || typeof payload !== \'object\' || Array.isArray(payload)) {\n' +
    '      payload = {ok:false,err:\'教务响应格式无效\'};\n' +
    '    }\n' +
    '    payload.captureId = ' + JSON.stringify(captureId) + ';\n' +
    '    __sleepyNativeBridge.onWiseduResult(JSON.stringify(payload));\n' +
    '  }};\n' +
    script.split('window.__sleepyBridge').join('__sleepyCaptureBridge') + '\n})(window.__sleepyBridge);\n';
}

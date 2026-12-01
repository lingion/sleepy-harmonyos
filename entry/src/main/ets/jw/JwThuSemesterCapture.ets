import { JwThuCapturePayload } from './JwThuparser';
import { http } from '@kit.NetworkKit';
/**
 * JwThuSemesterCapture - Android ui/screen/imports/JwThuSemesterCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const LIVE_HTML_JS: string =
  "\n" +
  "(function() {\n" +
  "  var doc = win.document;\n" +
  "  var root = doc.documentElement.cloneNode(true);\n" +
  "  var live = doc.querySelectorAll('[name=p_xnxq]');\n" +
  "  var saved = root.querySelectorAll('[name=p_xnxq]');\n" +
  "  for (var i = 0; i < live.length; i++) {\n" +
  "    if (!saved[i]) throw new Error('semester snapshot mismatch');\n" +
  "    if (String(live[i].tagName).toLowerCase() === 'select') {\n" +
  "      for (var j = 0; j < live[i].options.length; j++) {\n" +
  "        if (live[i].options[j].selected) saved[i].options[j].setAttribute('selected', 'selected');\n" +
  "        else saved[i].options[j].removeAttribute('selected');\n" +
  "      }\n" +
  "    } else saved[i].setAttribute('value', String(live[i].value || ''));\n" +
  "  }\n" +
  "  return root.outerHTML;\n" +
  "})()\n" +
  "";

/** Android @kit.NetworkKit 原生 HTTP 等价 (JwThuSemesterCapture.kt capture)。 */

export class JwThuSemesterCapture {
  /**
   * Android JwThuSemesterCapture.capture — 公开学期日历原生抓取。
   * 15s 超时 + 2MB 响应上限 (Android 按字节, ArkTS 按字符, 上限等价) + 不携带任何 cookie。
   */
  static async capture(html: string): Promise<string> {
    const target: string | null = JwThuCapturePayload.calendarUrl(html);
    if (target === null) {
      throw new Error('请打开清华所选学期课表后再导入');
    }
    const req: http.HttpRequest = http.createHttp();
    try {
      const header: Record<string, string> = {};
      header['Accept'] = 'application/json';
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        connectTimeout: 15000,
        readTimeout: 15000,
        header: header,
      };
      const resp: http.HttpResponse = await req.request(target, options);
      if (resp.responseCode !== 200) {
        throw new Error('清华学期日历请求失败 HTTP ' + resp.responseCode);
      }
      const body: string = typeof resp.result === 'string' ? resp.result as string : '';
      if (body.length > 2 * 1024 * 1024) {
        throw new Error('清华学期日历响应过大');
      }
      return JwThuCapturePayload.wrap(html, body);
    } finally {
      req.destroy();
    }
  }
}

import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { jwErrorText } from './JwErrorText';
import { JwUcasParser, DETAIL_MARKER_OPEN, DETAIL_MARKER_CLOSE } from './JwUcasParser';

/** Android `suspend (String) -> String` fetch 回调等价(函数类型别名)。 */
export type DetailFetcher = (url: string) => Promise<string>;

/** Android `Pair<String, String>` 等价: (url, html)。 */
export interface DetailPageSource {
  url: string;
  html: string;
}

/**
 * 对应 Android data/jw/UcasDetailFetch.kt — UCAS (#18) 课程详情页抓取器。
 *
 * personSchedule 网格页 (xkgo.ucas.ac.cn:3000) 的课程格链接指向跨源详情站
 * xkcts.ucas.ac.cn:8443 — WebView 页面上下文 fetch 会被 CORS 拦 (采集器 v1.2
 * 也因此被迫走 tab 导航)。但详情页免登录 (issue #18 v1.2 采集包实测:
 * 无 cookie 直连 200 + 完整周次数据), 所以原生 HTTP 直抓即可, 无须会话凭证。
 *
 * 用法: 网格 HTML 进，完整课程详情组合源出。任一失败交给导入界面处理。
 */
export class UcasDetailFetch {
  private static readonly CONNECT_TIMEOUT_MS: number = 10000;
  private static readonly READ_TIMEOUT_MS: number = 10000;

  /** 详情页抓取上限 (实测一门课 11 页; 上限防异常网格撑爆导入流程) */
  private static readonly MAX_DETAILS: number = 50;

  private static readonly USER_AGENT: string =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/152.0.0.0 Safari/537.36';

  private constructor() {
  }

  /**
   * 主入口: 网格 HTML → 逐课抓详情 → 拼组合源。
   * 全部详情有明确课程安排后才返回组合源，不把失败页面当成空课表。
   */
  static async enrich(gridHtml: string): Promise<string> {
    return UcasDetailFetch.enrichWith(gridHtml,
      (url: string): Promise<string> => UcasDetailFetch.fetchOne(url));
  }

  static async enrichWith(gridHtml: string, fetch: DetailFetcher): Promise<string> {
    let urls: string[];
    try {
      urls = JwUcasParser.extractDetailUrls(gridHtml);
    } catch (e) {
      urls = [];
    }
    if (urls.length === 0) {
      return gridHtml;
    }
    if (urls.length > UcasDetailFetch.MAX_DETAILS) {
      throw new Error(jwErrorText('课程详情数量超过单次导入上限，无法完整导入'));
    }

    const details: DetailPageSource[] = [];
    for (const url of urls) {
      const html: string = await fetch(url);
      if (JwUcasParser.parseDetailPages(html).length === 0) {
        throw new Error(jwErrorText('课程详情未提供完整上课安排，请重新进入课表页后重试'));
      }
      const row: DetailPageSource = { url: url, html: html };
      details.push(row);
    }
    return UcasDetailFetch.combine(gridHtml, details);
  }

  /** 纯函数: 网格 + (url, html) 列表 → 带 DETAIL_MARKER_OPEN 分段的组合源。 */
  static combine(gridHtml: string, details: DetailPageSource[]): string {
    let out: string = gridHtml;
    for (const detail of details) {
      out += '\n' + DETAIL_MARKER_OPEN + detail.url + '-->\n' + detail.html
        + '\n' + DETAIL_MARKER_CLOSE + '\n';
    }
    return out;
  }

  /** Android contentType?.substringAfter("charset=", "")?.substringBefore(';')?.trim() 等价。 */
  private static charsetFromContentType(contentType: string): string {
    const marker: string = 'charset=';
    const idx: number = contentType.indexOf(marker);
    if (idx < 0) {
      return '';
    }
    let value: string = contentType.substring(idx + marker.length);
    const semi: number = value.indexOf(';');
    if (semi >= 0) {
      value = value.substring(0, semi);
    }
    return value.trim();
  }

  /** Android charset(name) 解析器选择等价: gbk/gb2312 由 gb18030 超集承载。 */
  private static decoderLabel(charset: string): string {
    const name: string = charset.toLowerCase();
    if (name === 'gbk' || name === 'gb2312' || name === 'gb18030') {
      return 'gb18030';
    }
    if (name === 'utf8') {
      return 'utf-8';
    }
    return charset;
  }

  /** 抓单个详情页；非 200、IO 异常或响应字符集不受支持使本次采集失败。 */
  private static async fetchOne(url: string): Promise<string> {
    const client: http.HttpRequest = http.createHttp();
    try {
      const header: Record<string, string> = {};
      header['User-Agent'] = UcasDetailFetch.USER_AGENT;
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        connectTimeout: UcasDetailFetch.CONNECT_TIMEOUT_MS,
        readTimeout: UcasDetailFetch.READ_TIMEOUT_MS,
        header: header,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
      };
      const response: http.HttpResponse = await client.request(url, options);
      const code: number = response.responseCode;
      if (code !== 200) {
        throw new Error('HTTP ' + code);
      }
      const headerObj = response.header as Record<string, string>;
      let contentType: string = '';
      const lowerKey: string | undefined = headerObj['content-type'];
      const upperKey: string | undefined = headerObj['Content-Type'];
      if (typeof lowerKey === 'string') {
        contentType = lowerKey as string;
      } else if (typeof upperKey === 'string') {
        contentType = upperKey as string;
      }
      let charset: string = UcasDetailFetch.charsetFromContentType(contentType);
      if (charset.length === 0) {
        charset = 'UTF-8';
      }
      let decoder: util.TextDecoder;
      try {
        decoder = util.TextDecoder.create(UcasDetailFetch.decoderLabel(charset));
      } catch (e) {
        // Android: UnsupportedCharsetException 使本次采集失败 — 同语义。
        throw new Error(getContext().resourceManager.getStringByNameSync('jwx_ucas_unsupported_charset', charset));
      }
      const buffer: ArrayBuffer = response.result as ArrayBuffer;
      return decoder.decodeToString(new Uint8Array(buffer));
    } finally {
      client.destroy();
    }
  }
}

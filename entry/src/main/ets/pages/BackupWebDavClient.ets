/**
 * BackupWebDavClient — WebDAV 客户端 (鸿蒙端)
 *
 * 真源: Android app/src/main/java/com/lingion/sleepy/data/backup/WebDavClient.kt
 *
 * 为什么用 HMS RemoteCommunicationKit(rcp) 而不是 @ohos.net.http:
 *   @ohos.net.http 的 RequestMethod 枚举只有 OPTIONS/GET/HEAD/POST/PUT/DELETE/TRACE/CONNECT,
 *   没有 PROPFIND / MKCOL, WebDAV 目录探测与建目录做不了。
 *   rcp 的 HttpMethod 类型是 'GET'|...|(string & NonNullable<unknown>), 支持任意方法字符串;
 *   Session.fetch(new Request(url, method, headers, content)) 返回 { statusCode, headers, body }。
 *   核对过的 SDK 文件:
 *     .../sdk/default/hms/ets/api/@hms.collaboration.rcp.d.ts
 *       HttpMethod:544 / Request:1860 / Response:2170 / Session:2574 / createSession:4364
 *
 * 与 Android 的差异:
 *   - Android 用 jsoup 解析 WebDAV 207 Multi-Status XML; 鸿蒙端没有 XML 解析器,
 *     这里用轻量正则提取 response 块里的 href / resourcetype / getcontentlength /
 *     getlastmodified, 字段口径与 Android 一致。
 *   - 备份文件仍沿用 Android 的 .sleepybackup 后缀与 100MB 上限。
 */
import { rcp } from '@kit.RemoteCommunicationKit';

/** WebDAV 配置 — 与 Android WebDavConfig 同字段 */
export class WebDavConfig {
  serverUrl: string = '';
  directory: string = 'Sleepy';
  username: string = '';

  constructor(serverUrl: string = '', directory: string = 'Sleepy', username: string = '') {
    this.serverUrl = serverUrl;
    this.directory = directory;
    this.username = username;
  }
}

/** 远端备份文件条目 — 与 Android WebDavRemoteBackup 同字段 */
export class WebDavRemoteBackup {
  fileName: string = '';
  sizeBytes: number = 0;
  lastModified: string = '';

  constructor(fileName: string = '', sizeBytes: number = 0, lastModified: string = '') {
    this.fileName = fileName;
    this.sizeBytes = sizeBytes;
    this.lastModified = lastModified;
  }
}

/** 失败类别 — 与 Android WebDavFailureKind 同枚举 */
export enum WebDavFailureKind {
  INVALID_CONFIGURATION = 0,
  HTTPS_REQUIRED = 1,
  AUTHENTICATION = 2,
  FORBIDDEN = 3,
  HTTP_STATUS = 4,
  FILE_TOO_LARGE = 5,
  INVALID_RESPONSE = 6,
  NETWORK = 7
}

/** WebDAV 失败 */
export class WebDavFailure extends Error {
  kind: WebDavFailureKind = WebDavFailureKind.NETWORK;
  statusCode: number = 0;

  constructor(kind: WebDavFailureKind, statusCode: number = 0) {
    super(`WebDAV request failed: kind=${kind} status=${statusCode}`);
    this.kind = kind;
    this.statusCode = statusCode;
  }
}

/** 解析出的 DAV 条目 */
class DavEntry {
  href: string = '';
  collection: boolean = false;
  sizeBytes: number = 0;
  lastModified: string = '';
}

/** WebDAV 目标地址集合 */
class DavTarget {
  directoryUrl: string = '';
  directoryPrefixes: string[] = [];
  username: string = '';
}

const MAX_BACKUP_BYTES: number = 100 * 1024 * 1024;
const MAX_XML_BYTES: number = 2 * 1024 * 1024;
const PROPFIND_BODY: string =
  '<?xml version="1.0" encoding="utf-8"?>' +
  '<d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getlastmodified/>' +
  '<d:getcontentlength/></d:prop></d:propfind>';

function utf8Bytes(s: string): number[] {
  const out: number[] = [];
  for (let i = 0; i < s.length; i++) {
    let code: number = s.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < s.length) {
      const next: number = s.charCodeAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (next - 0xDC00) + 0x10000;
        i++;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xC0 | (code >> 6));
      out.push(0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      out.push(0xE0 | (code >> 12));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    } else {
      out.push(0xF0 | (code >> 18));
      out.push(0x80 | ((code >> 12) & 0x3F));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    }
  }
  return out;
}

function basicAuth(username: string, password: string): string {
  const bytes: number[] = utf8Bytes(`${username}:${password}`);
  const chars: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let out: string = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0: number = bytes[i];
    const b1: number = i + 1 < bytes.length ? bytes[i + 1] : 0;
    const b2: number = i + 2 < bytes.length ? bytes[i + 2] : 0;
    out += chars.charAt(b0 >> 2);
    out += chars.charAt(((b0 & 0x03) << 4) | (b1 >> 4));
    out += i + 1 < bytes.length ? chars.charAt(((b1 & 0x0F) << 2) | (b2 >> 6)) : '=';
    out += i + 2 < bytes.length ? chars.charAt(b2 & 0x3F) : '=';
  }
  return `Basic ${out}`;
}

export class BackupWebDavClient {
  /** 测试连接: PROPFIND(目录存在则校验, 不存在则 MKCOL 建目录) */
  async testConnection(config: WebDavConfig, password: string): Promise<void> {
    const target: DavTarget = BackupWebDavClient.target(config, password);
    const initial: rcp.Response = await this.send(target, password, 'PROPFIND', target.directoryUrl,
      PROPFIND_BODY, 'application/xml; charset=utf-8', this.propfindHeaders('0'));
    if (initial.statusCode === 207) {
      const entries: DavEntry[] = BackupWebDavClient.parseMultiStatus(
        BackupWebDavClient.decodeUtf8(initial.body), target.directoryUrl);
      let found: boolean = false;
      for (const e of entries) {
        if (e.collection && BackupWebDavClient.samePath(e.href, target.directoryUrl)) {
          found = true;
          break;
        }
      }
      if (!found) {
        throw new WebDavFailure(WebDavFailureKind.INVALID_RESPONSE);
      }
      return;
    }
    if (initial.statusCode !== 404) {
      BackupWebDavClient.requireStatus(initial.statusCode, [207]);
    }
    for (const prefix of target.directoryPrefixes) {
      const resp: rcp.Response = await this.send(target, password, 'MKCOL', prefix, '', '', {});
      BackupWebDavClient.requireStatus(resp.statusCode, [201, 405]);
    }
    const verify: rcp.Response = await this.send(target, password, 'PROPFIND', target.directoryUrl,
      PROPFIND_BODY, 'application/xml; charset=utf-8', this.propfindHeaders('0'));
    BackupWebDavClient.requireStatus(verify.statusCode, [207]);
    const verifiedEntries: DavEntry[] = BackupWebDavClient.parseMultiStatus(
      BackupWebDavClient.decodeUtf8(verify.body), target.directoryUrl);
    if (!verifiedEntries.some((entry: DavEntry): boolean =>
      entry.collection && BackupWebDavClient.samePath(entry.href, target.directoryUrl))) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_RESPONSE);
    }
  }

  /** 上传备份文件 */
  async upload(config: WebDavConfig, password: string, fileName: string, bytes: Uint8Array): Promise<void> {
    BackupWebDavClient.validateFileName(fileName);
    if (bytes.length > MAX_BACKUP_BYTES) {
      throw new WebDavFailure(WebDavFailureKind.FILE_TOO_LARGE);
    }
    const target: DavTarget = BackupWebDavClient.target(config, password);
    const fileUrl: string = `${target.directoryUrl}/${encodeURIComponent(fileName)}`;
    const headers: rcp.RequestHeaders = {};
    headers['Content-Type'] = 'application/octet-stream';
    const resp: rcp.Response = await this.sendBytes(target, password, 'PUT', fileUrl, bytes, headers);
    BackupWebDavClient.requireStatus(resp.statusCode, [200, 201, 204]);
  }

  /** 列出远端备份 */
  async listBackups(config: WebDavConfig, password: string): Promise<WebDavRemoteBackup[]> {
    const target: DavTarget = BackupWebDavClient.target(config, password);
    const resp: rcp.Response = await this.send(target, password, 'PROPFIND', target.directoryUrl,
      PROPFIND_BODY, 'application/xml; charset=utf-8', this.propfindHeaders('1'));
    BackupWebDavClient.requireStatus(resp.statusCode, [207]);
    const entries: DavEntry[] = BackupWebDavClient.parseMultiStatus(
      BackupWebDavClient.decodeUtf8(resp.body), target.directoryUrl);
    const out: WebDavRemoteBackup[] = [];
    for (const entry of entries) {
      if (entry.collection) continue;
      if (!BackupWebDavClient.isChildOf(entry.href, target.directoryUrl)) continue;
      const name: string = BackupWebDavClient.lastSegment(entry.href);
      if (!BackupWebDavClient.isSafeBackupName(name)) continue;
      out.push(new WebDavRemoteBackup(name, entry.sizeBytes, entry.lastModified));
    }
    out.sort((a: WebDavRemoteBackup, b: WebDavRemoteBackup): number => {
      return BackupWebDavClient.parseTimestamp(b.lastModified) - BackupWebDavClient.parseTimestamp(a.lastModified);
    });
    return out;
  }

  /** 下载备份文件 */
  async download(config: WebDavConfig, password: string, fileName: string): Promise<Uint8Array> {
    BackupWebDavClient.validateFileName(fileName);
    const target: DavTarget = BackupWebDavClient.target(config, password);
    const fileUrl: string = `${target.directoryUrl}/${encodeURIComponent(fileName)}`;
    const resp: rcp.Response = await this.send(target, password, 'GET', fileUrl, '', '',
      {});
    BackupWebDavClient.requireStatus(resp.statusCode, [200]);
    if (resp.body === undefined) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_RESPONSE);
    }
    if (resp.body.byteLength > MAX_BACKUP_BYTES) {
      throw new WebDavFailure(WebDavFailureKind.FILE_TOO_LARGE);
    }
    return new Uint8Array(resp.body);
  }

  // ── 内部实现 ────────────────────────────────────────────────────────

  private propfindHeaders(depth: string): rcp.RequestHeaders {
    const headers: rcp.RequestHeaders = {};
    headers['Depth'] = depth;
    headers['Accept'] = 'application/xml';
    return headers;
  }

  private buildHeaders(target: DavTarget, password: string, extra: rcp.RequestHeaders): rcp.RequestHeaders {
    const headers: rcp.RequestHeaders = {};
    for (const key of Object.keys(extra)) {
      headers[key] = extra[key];
    }
    if (target.username.length > 0) {
      headers['Authorization'] = basicAuth(target.username, password);
    }
    return headers;
  }

  private async send(target: DavTarget, password: string, method: string, url: string, content: string,
    contentType: string, extra: rcp.RequestHeaders): Promise<rcp.Response> {
    const headers: rcp.RequestHeaders = this.buildHeaders(target, password, extra);
    if (contentType.length > 0 && headers['Content-Type'] === undefined) {
      headers['Content-Type'] = contentType;
    }
    let body: rcp.RequestContent | undefined = undefined;
    if (content.length > 0) {
      body = content;
    }
    return BackupWebDavClient.fetchOnce(new rcp.Request(url, method, headers, body));
  }

  private async sendBytes(target: DavTarget, password: string, method: string, url: string,
    bytes: Uint8Array, extra: rcp.RequestHeaders): Promise<rcp.Response> {
    const headers: rcp.RequestHeaders = this.buildHeaders(target, password, extra);
    const buffer: ArrayBuffer = new ArrayBuffer(bytes.byteLength);
    const view: Uint8Array = new Uint8Array(buffer);
    view.set(bytes);
    return BackupWebDavClient.fetchOnce(new rcp.Request(url, method, headers, buffer));
  }

  /**
   * 发一次请求并关闭会话: 系统限制同时存在的会话数 (createSession 1007900994),
   * 不关闭会在多次操作后全部失败。
   * 不跟随重定向、连接 15 秒、收发空闲 30 秒、整体 45 秒, 与安卓 defaultHttpClient 一致。
   */
  private static async fetchOnce(request: rcp.Request): Promise<rcp.Response> {
    const configuration: rcp.SessionConfiguration = {
      requestConfiguration: {
        transfer: {
          autoRedirect: false,
          timeout: { connectMs: 15000, inactivityMs: 30000, transferMs: 45000 }
        }
      }
    };
    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession(configuration);
      return await session.fetch(request);
    } catch (e) {
      console.error('BackupWebDavClient: request failed', e);
      throw new WebDavFailure(WebDavFailureKind.NETWORK);
    } finally {
      if (session !== undefined) {
        session.close();
      }
    }
  }

  private static decodeUtf8(buffer: ArrayBuffer | undefined): string {
    if (buffer === undefined) return '';
    if (buffer.byteLength > MAX_XML_BYTES) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_RESPONSE);
    }
    const bytes: Uint8Array = new Uint8Array(buffer);
    let out: string = '';
    let i: number = 0;
    while (i < bytes.length) {
      const b0: number = bytes[i];
      let codePoint: number = 0;
      let size: number = 1;
      if (b0 < 0x80) {
        codePoint = b0;
      } else if ((b0 & 0xE0) === 0xC0) {
        codePoint = b0 & 0x1F;
        size = 2;
      } else if ((b0 & 0xF0) === 0xE0) {
        codePoint = b0 & 0x0F;
        size = 3;
      } else if ((b0 & 0xF8) === 0xF0) {
        codePoint = b0 & 0x07;
        size = 4;
      }
      for (let k = 1; k < size; k++) {
        if (i + k >= bytes.length) break;
        codePoint = (codePoint << 6) | (bytes[i + k] & 0x3F);
      }
      i += size;
      if (codePoint > 0xFFFF) {
        const v: number = codePoint - 0x10000;
        out += String.fromCharCode(0xD800 + (v >> 10), 0xDC00 + (v & 0x3FF));
      } else {
        out += String.fromCharCode(codePoint);
      }
    }
    return out;
  }

  private static requireStatus(code: number, accepted: number[]): void {
    if (accepted.indexOf(code) >= 0) return;
    if (code === 401) throw new WebDavFailure(WebDavFailureKind.AUTHENTICATION, code);
    if (code === 403) throw new WebDavFailure(WebDavFailureKind.FORBIDDEN, code);
    if (code === 413) throw new WebDavFailure(WebDavFailureKind.FILE_TOO_LARGE, code);
    throw new WebDavFailure(WebDavFailureKind.HTTP_STATUS, code);
  }

  /** 计算目标 URL; 配置非法时抛 INVALID_CONFIGURATION / HTTPS_REQUIRED */
  private static target(config: WebDavConfig, password: string): DavTarget {
    const raw: string = config.serverUrl.trim();
    if (raw.length === 0) throw new WebDavFailure(WebDavFailureKind.INVALID_CONFIGURATION);
    if (!raw.toLowerCase().startsWith('https://')) {
      throw new WebDavFailure(WebDavFailureKind.HTTPS_REQUIRED);
    }
    if (raw.indexOf('?') >= 0 || raw.indexOf('#') >= 0) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_CONFIGURATION);
    }
    const authority: string = raw.substring(raw.indexOf('://') + 3).split('/')[0];
    if (authority.indexOf('@') >= 0) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_CONFIGURATION);
    }
    const username: string = config.username.trim();
    if (username.indexOf(':') >= 0 || BackupWebDavClient.hasControlChar(username)
      || (username.length === 0 && password.length > 0)) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_CONFIGURATION);
    }
    const directory: string = config.directory.trim().replace(/^\/+/, '').replace(/\/+$/, '');
    if (directory.length === 0 || BackupWebDavClient.hasControlChar(directory)) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_CONFIGURATION);
    }
    const segments: string[] = directory.split('/');
    for (const seg of segments) {
      if (seg.length === 0 || seg === '.' || seg === '..') {
        throw new WebDavFailure(WebDavFailureKind.INVALID_CONFIGURATION);
      }
    }
    // 地址里直接写的中文等字符按 UTF-8 百分号编码, 已编码的部分保持不动
    const base: string = raw.replace(/\/+$/, '')
      .replace(/[^\x21-\x7e]+/g, (text: string): string => encodeURIComponent(text));
    const prefixes: string[] = [];
    let prefix: string = base;
    for (const seg of segments) {
      prefix = `${prefix}/${encodeURIComponent(seg)}`;
      prefixes.push(prefix);
    }
    const t: DavTarget = new DavTarget();
    t.directoryUrl = prefix;
    t.directoryPrefixes = prefixes;
    t.username = username;
    return t;
  }

  private static parseMultiStatus(xml: string, directoryUrl: string): DavEntry[] {
    const out: DavEntry[] = [];
    const parts: string[] = xml.split(/<(?:[A-Za-z0-9_.-]+:)?response(?:\s[^>]*)?>/i);
    for (let i = 1; i < parts.length; i++) {
      const block: string = parts[i];
      const href: string = BackupWebDavClient.decodeEntities(BackupWebDavClient.extractTag(block, 'href')).trim();
      if (href.length === 0) continue;
      const resolved: string = BackupWebDavClient.canonicalUrl(BackupWebDavClient.resolveHref(href, directoryUrl));
      if (BackupWebDavClient.originOf(resolved)
        !== BackupWebDavClient.originOf(BackupWebDavClient.canonicalUrl(directoryUrl))) {
        continue;
      }
      const entry: DavEntry = new DavEntry();
      entry.href = resolved;
      const resType: string = BackupWebDavClient.extractTag(block, 'resourcetype');
      entry.collection = /<(?:[A-Za-z0-9_.-]+:)?collection[\s/>]/i.test(resType);
      const size: string = BackupWebDavClient.extractTag(block, 'getcontentlength');
      const sizeNum: number = parseInt(size, 10);
      entry.sizeBytes = isNaN(sizeNum) ? 0 : sizeNum;
      entry.lastModified = BackupWebDavClient.extractTag(block, 'getlastmodified').trim();
      out.push(entry);
    }
    return out;
  }

  /** 从 XML 片段里取 <prefix:tag>…</prefix:tag> 的内容 */
  private static extractTag(xml: string, tag: string): string {
    const re: RegExp = new RegExp(
      `<(?:[A-Za-z0-9_.-]+:)?${tag}(?:\\s[^>]*)?>([\\s\\S]*?)</(?:[A-Za-z0-9_.-]+:)?${tag}\\s*>`, 'i');
    const m: RegExpMatchArray | null = xml.match(re);
    if (m === null) return '';
    return m[1];
  }

  private static lastSegment(url: string): string {
    const withoutQuery: string = url.split('?')[0];
    const parts: string[] = withoutQuery.split('/');
    const raw: string = parts.length > 0 ? parts[parts.length - 1] : '';
    try {
      return decodeURIComponent(raw);
    } catch (e) {
      return raw;
    }
  }

  private static samePath(first: string, second: string): boolean {
    return BackupWebDavClient.trimSlash(BackupWebDavClient.canonicalUrl(first))
      === BackupWebDavClient.trimSlash(BackupWebDavClient.canonicalUrl(second));
  }

  private static trimSlash(url: string): string {
    let out: string = url;
    while (out.length > 0 && out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  private static isChildOf(url: string, directoryUrl: string): boolean {
    const prefix: string = `${BackupWebDavClient.trimSlash(BackupWebDavClient.canonicalUrl(directoryUrl))}/`;
    return BackupWebDavClient.canonicalUrl(url).startsWith(prefix);
  }

  /** 统一写法后再比较: 协议与主机小写、去掉默认端口、每段路径按同一规则重新编码 */
  private static canonicalUrl(url: string): string {
    const origin: string = BackupWebDavClient.originOf(url);
    const path: string = url.substring(origin.length);
    const encoded: string[] = path.split('/').map((segment: string): string => {
      try {
        return encodeURIComponent(decodeURIComponent(segment));
      } catch (e) {
        return segment;
      }
    });
    return origin.toLowerCase().replace(/^(https:\/\/.*):443$/, '$1') + encoded.join('/');
  }

  /** 还原 XML 里的字符实体 */
  private static decodeEntities(text: string): string {
    return text
      .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
      .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, '\'')
      .replace(/&#x([0-9a-fA-F]{1,6});/g, (all: string, hex: string): string =>
        BackupWebDavClient.codePoint(all, parseInt(hex, 16)))
      .replace(/&#([0-9]{1,7});/g, (all: string, dec: string): string =>
        BackupWebDavClient.codePoint(all, parseInt(dec, 10)))
      .replace(/&amp;/g, '&');
  }

  private static codePoint(fallback: string, code: number): string {
    return code > 0 && code <= 0x10FFFF ? String.fromCodePoint(code) : fallback;
  }

  /** 相对 href 按目录解析为绝对 URL; 绝对 URL 原样保留 (对齐 Android directoryUrl.resolve) */
  private static resolveHref(href: string, directoryUrl: string): string {
    const lower: string = href.toLowerCase();
    if (lower.startsWith('https://') || lower.startsWith('http://')) return href;
    if (href.startsWith('/')) return BackupWebDavClient.originOf(directoryUrl) + href;
    return `${BackupWebDavClient.trimSlash(directoryUrl)}/${href}`;
  }

  private static originOf(url: string): string {
    const schemeEnd: number = url.indexOf('://');
    if (schemeEnd < 0) return url;
    const pathStart: number = url.indexOf('/', schemeEnd + 3);
    return pathStart < 0 ? url : url.substring(0, pathStart);
  }

  /** 对齐 Android parseTimestamp: RFC 1123 解析失败按 0 排序 */
  private static parseTimestamp(value: string): number {
    const parsed: number = Date.parse(value);
    return isNaN(parsed) ? 0 : parsed;
  }

  private static hasControlChar(text: string): boolean {
    return /[\u0000-\u001f\u007f]/.test(text);
  }

  private static validateFileName(fileName: string): void {
    if (!BackupWebDavClient.isSafeBackupName(fileName)) {
      throw new WebDavFailure(WebDavFailureKind.INVALID_CONFIGURATION);
    }
  }

  private static isSafeBackupName(fileName: string): boolean {
    if (!fileName.toLowerCase().endsWith('.sleepybackup')) return false;
    const stem: string = fileName.substring(0, fileName.length - '.sleepybackup'.length);
    if (stem.length === 0 || stem.length > 180) return false;
    return /^[A-Za-z0-9._-]+$/.test(stem);
  }
}

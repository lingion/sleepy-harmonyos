import { JwSchoolInfo, isSchoolSupported, schoolCanImport, createJwSchoolInfo,
  JwSchoolInfoConstants } from './JwSchoolInfo';
import { JwParserRegistry } from './JwParserRegistry';

/** Android java.net.URI 解析面的最小等价(本仓库仅处理 http/https 教务地址)。 */
interface ParsedUrl {
  scheme: string;
  host: string;
  /** 显式端口, 无则 -1 (Java URI.port 语义)。 */
  port: number;
  rawPath: string;
  rawQuery: string | null;
  rawFragment: string | null;
}

/** Android matchSchool 的 catalog (school, URI) 对等价。 */
interface SchoolCandidate {
  school: JwSchoolInfo;
  uri: ParsedUrl;
}

/**
 * 对应 Android data/jw/SchoolDomainMatch.kt — issue #25。
 * 把 typed URL 映射回 schools.json 目录条目:
 * 解析 typed URL 的 host, 取注册域, 在目录条目中查找相同注册域的 supported+有 URL 条目。
 *
 * registrableDomain 与 WebView 侧 SslBypassRegistry.registrableDomain 委托同一实现
 * (避免两个独立实现飘移)。
 */

/**
 * Android parsed() 等价: scheme 必须 http/https(小写), host 非空, 不得携带
 * user info; 非法端口(非整数/越界)与 Java URI 构造失败同判为 null。
 */
function parseUrlOrNull(value: string): ParsedUrl | null {
  const text: string = value.trim();
  const schemeEnd: number = text.indexOf('://');
  if (schemeEnd <= 0) {
    return null;
  }
  const scheme: string = text.substring(0, schemeEnd).toLowerCase();
  if (scheme !== 'http' && scheme !== 'https') {
    return null;
  }
  const rest: string = text.substring(schemeEnd + 3);
  let authEnd: number = rest.length;
  for (let i: number = 0; i < rest.length; i++) {
    const ch: string = rest.charAt(i);
    if (ch === '/' || ch === '?' || ch === '#') {
      authEnd = i;
      break;
    }
  }
  const authority: string = rest.substring(0, authEnd);
  const afterAuth: string = rest.substring(authEnd);
  if (authority.includes('@')) {
    // Android: rawUserInfo == null 约束 — 携带用户信息的 URL 不参与目录映射。
    return null;
  }
  let rawFragment: string | null = null;
  let body: string = afterAuth;
  const hashIdx: number = body.indexOf('#');
  if (hashIdx >= 0) {
    rawFragment = body.substring(hashIdx + 1);
    body = body.substring(0, hashIdx);
  }
  let rawQuery: string | null = null;
  const queryIdx: number = body.indexOf('?');
  if (queryIdx >= 0) {
    rawQuery = body.substring(queryIdx + 1);
    body = body.substring(0, queryIdx);
  }
  const rawPath: string = body;
  let host: string = authority;
  let port: number = -1;
  const colonIdx: number = authority.lastIndexOf(':');
  if (colonIdx >= 0) {
    const portText: string = authority.substring(colonIdx + 1);
    host = authority.substring(0, colonIdx);
    const parsedPort: number = Number(portText);
    if (portText.length === 0 || !Number.isInteger(parsedPort)
      || parsedPort < 0 || parsedPort > 65535) {
      return null;
    }
    port = parsedPort;
  }
  if (host.trim().length === 0) {
    return null;
  }
  const out: ParsedUrl = {
    scheme: scheme, host: host, port: port,
    rawPath: rawPath, rawQuery: rawQuery, rawFragment: rawFragment,
  };
  return out;
}

/** Android sameEntry 的 port() 局部函数等价: 显式端口, 否则 https=443 / 其余 80。 */
function effectivePort(uri: ParsedUrl): number {
  if (uri.port >= 0) {
    return uri.port;
  }
  return uri.scheme.toLowerCase() === 'https' ? 443 : 80;
}

function sameEntry(a: ParsedUrl, b: ParsedUrl): boolean {
  const aPath: string = a.rawPath.length === 0 ? '/' : a.rawPath;
  const bPath: string = b.rawPath.length === 0 ? '/' : b.rawPath;
  return a.scheme.toLowerCase() === b.scheme.toLowerCase()
    && a.host.toLowerCase() === b.host.toLowerCase()
    && effectivePort(a) === effectivePort(b)
    && aPath === bPath
    && a.rawQuery === b.rawQuery
    && a.rawFragment === b.rawFragment;
}

/** Android supportedSingle 局部函数等价: 唯一命中且 supported+canImport 才放行。 */
function supportedSingle(matches: SchoolCandidate[]): JwSchoolInfo | null {
  if (matches.length !== 1) {
    return null;
  }
  const school: JwSchoolInfo = matches[0].school;
  if (!isSchoolSupported(school)) {
    return null;
  }
  if (!schoolCanImport(school, JwParserRegistry.supports(school.type))) {
    return null;
  }
  return school;
}

export class SchoolDomainMatch {
  private constructor() {
  }

  /**
   * UI selection boundary: an exact known URL keeps its status, including pending.
   * Shared URLs return every candidate for the user to choose; never silently select one.
   * Only unknown URLs may become a custom entry or use the supported-only domain fallback.
   */
  static selectionsForUrl(url: string, catalog: JwSchoolInfo[], protocolType: string | null,
    customName: string): JwSchoolInfo[] {
    const target: ParsedUrl | null = parseUrlOrNull(url);
    const exact: JwSchoolInfo[] = [];
    if (target !== null) {
      for (const school of catalog) {
        const parsed: ParsedUrl | null = parseUrlOrNull(school.url);
        if (parsed !== null && sameEntry(parsed, target)) {
          exact.push(school);
        }
      }
    }
    if (exact.length > 0) {
      return exact;
    }
    const matched: JwSchoolInfo | null = SchoolDomainMatch.matchSchool(url, catalog);
    const out: JwSchoolInfo[] = [];
    if (matched !== null) {
      out.push(matched);
      return out;
    }
    out.push(createJwSchoolInfo('', customName, url, protocolType,
      JwSchoolInfoConstants.STATUS_SUPPORTED, [], '', false, ''));
    return out;
  }

  /**
   * 注册域启发式 — 与 SslBypassRegistry.registrableDomain 一致。
   * 取末两段 (edu.cn / edu.hk / ac.uk / edu.tw / edu.jp 等多段后缀取末三段)。
   */
  static registrableDomain(host: string): string {
    const h: string = host.toLowerCase().trim().replace(/\.+$/, '');
    if (h.length === 0) {
      return '';
    }
    const parts: string[] = h.split('.');
    if (parts.length <= 2) {
      return h;
    }
    const secondLevel: string = parts[parts.length - 2];
    const tld: string = parts[parts.length - 1];
    if ((tld === 'cn' || tld === 'hk' || tld === 'uk' || tld === 'tw' || tld === 'jp')
      && (secondLevel === 'edu' || secondLevel === 'ac' || secondLevel === 'gov'
        || secondLevel === 'org')) {
      return parts.slice(parts.length - 3).join('.');
    }
    return parts.slice(parts.length - 2).join('.');
  }

  /** 抽 host: 处理 https?:// 前缀、尾部 /path、空白。空返回空串。 */
  static hostOf(url: string): string {
    let u: string = url.trim();
    if (u.length === 0) {
      return '';
    }
    const schemeMarker: number = u.indexOf('://');
    const schemeEnd: number = schemeMarker < 0 ? 0 : schemeMarker + 3;
    const rest: string = u.substring(schemeEnd);
    const slash: number = rest.indexOf('/');
    const hostAndPort: string = slash < 0 ? rest : rest.substring(0, slash);
    const colon: number = hostAndPort.indexOf(':');
    return colon < 0 ? hostAndPort : hostAndPort.substring(0, colon);
  }

  /** 是否 WebVPN 重写 host (不可见原 host, 不可参与目录映射)。 */
  static isVpnRewrite(host: string): boolean {
    if (host.length === 0) {
      return false;
    }
    return host.includes('/webvpn/')
      || host.includes('.webvpn.')
      || host.startsWith('webvpn.');
  }

  /**
   * 在 catalog 中查找: 同注册域, supported (含 grad_supported), 有 URL。
   * WebVPN / 未知域 / 空白 host → null。
   */
  static matchSchool(url: string, catalog: JwSchoolInfo[]): JwSchoolInfo | null {
    const target: ParsedUrl | null = parseUrlOrNull(url);
    if (target === null) {
      return null;
    }
    let host: string = target.host.toLowerCase();
    while (host.length > 0 && host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (SchoolDomainMatch.isVpnRewrite(host)) {
      return null;
    }
    // Pending and unverified entries must never redirect a typed URL automatically.
    const candidates: SchoolCandidate[] = [];
    for (const school of catalog) {
      const parsed: ParsedUrl | null = parseUrlOrNull(school.url);
      if (parsed !== null) {
        const candidate: SchoolCandidate = { school: school, uri: parsed };
        candidates.push(candidate);
      }
    }
    const exact: SchoolCandidate[] = [];
    for (const candidate of candidates) {
      if (sameEntry(candidate.uri, target)) {
        exact.push(candidate);
      }
    }
    if (exact.length > 0) {
      return supportedSingle(exact);
    }
    const sameHost: SchoolCandidate[] = [];
    for (const candidate of candidates) {
      if (candidate.uri.host.toLowerCase() === host && candidate.uri.port === target.port) {
        sameHost.push(candidate);
      }
    }
    if (sameHost.length > 0) {
      return supportedSingle(sameHost);
    }
    const domain: string = SchoolDomainMatch.registrableDomain(host);
    const sameDomain: SchoolCandidate[] = [];
    for (const candidate of candidates) {
      if (SchoolDomainMatch.registrableDomain(candidate.uri.host) === domain) {
        sameDomain.push(candidate);
      }
    }
    return supportedSingle(sameDomain);
  }
}

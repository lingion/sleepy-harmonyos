/**
 * 学校信息（教务入口元数据）
 *
 * 字段含义：
 *   - sortKey: 拼音首字母 / "#" 表示"我的学校"（最近用过）/ "通" 表示通用类型分组
 *   - name: 学校名（用户可见）
 *   - url: 教务入口 URL（WebView 直接打开此 URL）。status != "supported" 时为空
 *   - type: 协议类型（见 JwProtocol）。status != "supported" 时为 null
 *   - status: 支持状态
 *     - "supported"      已实现（本科）
 *     - "pending"        本科待适配
 *     - "grad_supported" 研究生已支持
 *     - "grad_pending"   研究生待适配
 *     - "legacy"         旧条目
 *   - aliases: 别名列表（用于搜索匹配）
 *   - sortKeyFull: 完整拼音排序键
 */
export interface JwSchoolInfo {
  sortKey: string;
  name: string;
  url: string;
  type: string | null;
  status: string;
  aliases: string[];
  sortKeyFull: string;
  enableFetch: boolean;
  catalogId: string;
  cities: string[];
}

/** 学校状态常量（对齐 Kotlin JwSchoolInfo.companion object） */
export class JwSchoolInfoConstants {
  static readonly STATUS_UNVERIFIED: string = "unverified";
  static readonly STATUS_GRAD_UNVERIFIED: string = "grad_unverified";
  static readonly STATUS_SUPPORTED: string = "supported";
  static readonly STATUS_PENDING: string = "pending";
  static readonly STATUS_GRAD_SUPPORTED: string = "grad_supported";
  static readonly STATUS_GRAD_PENDING: string = "grad_pending";
  static readonly STATUS_LEGACY: string = "legacy";

  /** Missing status keeps old assets compatible; unknown values never enable import. */
  static normalizeStatus(raw: string | null): string {
    if (raw === null || raw.length === 0 || raw === JwSchoolInfoConstants.STATUS_SUPPORTED) {
      return JwSchoolInfoConstants.STATUS_SUPPORTED;
    }
    switch (raw) {
      case JwSchoolInfoConstants.STATUS_GRAD_SUPPORTED:
      case JwSchoolInfoConstants.STATUS_GRAD_PENDING:
      case JwSchoolInfoConstants.STATUS_UNVERIFIED:
      case JwSchoolInfoConstants.STATUS_GRAD_UNVERIFIED:
      case JwSchoolInfoConstants.STATUS_LEGACY:
        return raw;
      default:
        return JwSchoolInfoConstants.STATUS_PENDING;
    }
  }
}

export function isSchoolUnverified(info: JwSchoolInfo): boolean {
  return info.status === JwSchoolInfoConstants.STATUS_UNVERIFIED ||
    info.status === JwSchoolInfoConstants.STATUS_GRAD_UNVERIFIED;
}

export function isSchoolSupported(info: JwSchoolInfo): boolean {
  return info.status === JwSchoolInfoConstants.STATUS_SUPPORTED ||
    info.status === JwSchoolInfoConstants.STATUS_GRAD_SUPPORTED;
}

export function isSchoolPending(info: JwSchoolInfo): boolean {
  return info.status === JwSchoolInfoConstants.STATUS_PENDING ||
    info.status === JwSchoolInfoConstants.STATUS_GRAD_PENDING;
}

/** 是否为研究生条目（对齐 Kotlin isGrad 属性） */
export function isSchoolGrad(info: JwSchoolInfo): boolean {
  return info.status === JwSchoolInfoConstants.STATUS_GRAD_SUPPORTED ||
    info.status === JwSchoolInfoConstants.STATUS_GRAD_PENDING ||
    info.status === JwSchoolInfoConstants.STATUS_GRAD_UNVERIFIED;
}

export function hasSchoolUrl(info: JwSchoolInfo): boolean {
  const lower = info.url.toLowerCase();
  if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
    return false;
  }
  const rest = info.url.substring(lower.indexOf('://') + 3);
  const host = rest.split(/[/?#]/)[0];
  return host.length > 0 && !host.includes('@');
}

export function schoolStableKey(info: JwSchoolInfo): string {
  return info.catalogId.length > 0 ? info.catalogId : `${info.sortKey}_${info.name}`;
}

export function schoolCanImport(info: JwSchoolInfo, protocolSupported: boolean): boolean {
  return (isSchoolSupported(info) || (isSchoolUnverified(info) && protocolSupported)) && hasSchoolUrl(info);
}

/** 创建 JwSchoolInfo 的工厂函数 */
export function createJwSchoolInfo(
  sortKey: string,
  name: string,
  url: string = '',
  type: string | null = null,
  status: string = JwSchoolInfoConstants.STATUS_SUPPORTED,
  aliases: string[] = [],
  sortKeyFull: string = '',
  enableFetch: boolean = false,
  catalogId: string = '',
  cities: string[] = []
): JwSchoolInfo {
  return {
    sortKey: sortKey,
    name: name,
    url: url,
    type: type,
    status: JwSchoolInfoConstants.normalizeStatus(status),
    aliases: aliases,
    sortKeyFull: sortKeyFull,
    enableFetch: enableFetch,
    catalogId: catalogId,
    cities: cities
  };
}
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
}

/** 学校状态常量（对齐 Kotlin JwSchoolInfo.companion object） */
export class JwSchoolInfoConstants {
  static readonly STATUS_SUPPORTED: string = "supported";
  static readonly STATUS_PENDING: string = "pending";
  static readonly STATUS_GRAD_SUPPORTED: string = "grad_supported";
  static readonly STATUS_GRAD_PENDING: string = "grad_pending";
  static readonly STATUS_LEGACY: string = "legacy";
}

/** 学校是否已支持导入（对齐 Kotlin isSupported 属性） */
export function isSchoolSupported(info: JwSchoolInfo): boolean {
  return info.status === JwSchoolInfoConstants.STATUS_SUPPORTED ||
    info.status === JwSchoolInfoConstants.STATUS_GRAD_SUPPORTED;
}

/** 是否为研究生条目（对齐 Kotlin isGrad 属性） */
export function isSchoolGrad(info: JwSchoolInfo): boolean {
  return info.status === JwSchoolInfoConstants.STATUS_GRAD_SUPPORTED ||
    info.status === JwSchoolInfoConstants.STATUS_GRAD_PENDING;
}

/** 创建 JwSchoolInfo 的工厂函数 */
export function createJwSchoolInfo(
  sortKey: string,
  name: string,
  url: string = '',
  type: string | null = null,
  status: string = JwSchoolInfoConstants.STATUS_SUPPORTED,
  aliases: string[] = [],
  sortKeyFull: string = ''
): JwSchoolInfo {
  return {
    sortKey: sortKey,
    name: name,
    url: url,
    type: type,
    status: status,
    aliases: aliases,
    sortKeyFull: sortKeyFull
  };
}
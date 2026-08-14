/**
 * 教务系统协议类型枚举。
 *
 * 基于 dIT8Zv/WakeupSchedule_BUPT (Apache-2.0) 的 Common.kt 协议类型常量
 * 简化而来，保留 sleepy v1.0.8 实际用到的子集：
 *   - QZ 强智 5 变体（HEU 用 QZ_CRAZY）
 *   - ZF 正方 3 变体
 *   - URP 2 变体
 *   - PKU 北大 / CF 青果 / BNUZ 北师珠
 *   - HELP / LOGIN / MAINTAIN 标记
 *   - WISEDU 金智微应用平台
 *
 * 完整 17 类 + 强智变体的语义见 https://github.com/dIT8Zv/WakeupSchedule_BUPT
 * 中 `app/src/main/java/com/suda/yzune/wakeupschedule/schedule_import/Common.kt`。
 */
export class JwProtocol {
  static readonly TYPE_HELP: string = "help";
  static readonly TYPE_ZF: string = "zf";
  static readonly TYPE_ZF_1: string = "zf_1";
  static readonly TYPE_ZF_NEW: string = "zf_new";
  static readonly TYPE_URP: string = "urp";
  static readonly TYPE_URP_NEW: string = "urp_new";
  static readonly TYPE_QZ: string = "qz";
  static readonly TYPE_QZ_OLD: string = "qz_old";
  static readonly TYPE_QZ_CRAZY: string = "qz_crazy";
  static readonly TYPE_QZ_BR: string = "qz_br";
  static readonly TYPE_QZ_WITH_NODE: string = "qz_with_node";
  static readonly TYPE_CF: string = "cf";
  static readonly TYPE_PKU: string = "pku";
  static readonly TYPE_BNUZ: string = "bnuz";
  static readonly TYPE_LOGIN: string = "login";
  static readonly TYPE_MAINTAIN: string = "maintain";

  /** 金智 Wisedu jwapp 微应用平台（JSON API 直连，非 HTML 解析）。如：哈尔滨工程大学 jwgl.hrbeu.edu.cn */
  static readonly TYPE_WISEDU: string = "wisedu";

  /**
   * 协议显示名（用于 UI 提示）
   */
  static displayName(type: string | null): string {
    switch (type) {
      case JwProtocol.TYPE_QZ:
      case JwProtocol.TYPE_QZ_OLD:
      case JwProtocol.TYPE_QZ_CRAZY:
      case JwProtocol.TYPE_QZ_BR:
      case JwProtocol.TYPE_QZ_WITH_NODE:
        return "强智教务";
      case JwProtocol.TYPE_ZF:
      case JwProtocol.TYPE_ZF_1:
      case JwProtocol.TYPE_ZF_NEW:
        return "正方教务";
      case JwProtocol.TYPE_URP:
      case JwProtocol.TYPE_URP_NEW:
        return "URP 教务";
      case JwProtocol.TYPE_CF:
        return "青果教务";
      case JwProtocol.TYPE_PKU:
        return "北京大学";
      case JwProtocol.TYPE_BNUZ:
        return "北师珠";
      case JwProtocol.TYPE_WISEDU:
        return "金智教务（直连）";
      case JwProtocol.TYPE_LOGIN:
        return "特殊登录（v1 暂不支持）";
      case JwProtocol.TYPE_HELP:
        return "如何选择教务类型";
      case JwProtocol.TYPE_MAINTAIN:
        return "维护中";
      default:
        return type ?? "";
    }
  }

  /**
   * 协议大类，用于 WebViewLogin UI 上的提示文案分类
   */
  static category(type: string | null): string {
    switch (type) {
      case JwProtocol.TYPE_QZ:
      case JwProtocol.TYPE_QZ_OLD:
      case JwProtocol.TYPE_QZ_CRAZY:
      case JwProtocol.TYPE_QZ_BR:
      case JwProtocol.TYPE_QZ_WITH_NODE:
        return "qz";
      case JwProtocol.TYPE_ZF:
      case JwProtocol.TYPE_ZF_1:
      case JwProtocol.TYPE_ZF_NEW:
        return "zf";
      case JwProtocol.TYPE_URP:
      case JwProtocol.TYPE_URP_NEW:
        return "urp";
      case JwProtocol.TYPE_WISEDU:
        return "wisedu";
      default:
        return "other";
    }
  }
}
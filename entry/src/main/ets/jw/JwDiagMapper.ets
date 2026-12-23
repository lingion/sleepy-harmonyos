import { resourceManager } from '@kit.LocalizationKit';
import { JwSchoolInfo } from './JwSchoolInfo';
import { JwProtocol } from './JwProtocol';
import {
  DIAG_SESSION_EXPIRED, DIAG_NO_TABLE_CONTAINER, DIAG_HEADER_NO_NODE,
  DIAG_IMAGE_OR_EMPTY_CELLS, DIAG_EMPTY_SEMESTER, DIAG_WRONG_PROTOCOL,
  DIAG_UNKNOWN_EMPTY
} from './JwParseDiagnostics';

/**
 * 对应 Android ui/screen/imports/JwImportActivity.kt 的 internal object DiagMapper
 * (1593-1680 行)。教务直连导入 0 课时的诊断结果 → 用户文案映射。
 *
 * 与 Android 一致的关键点 (逐条来自真源):
 * 1. 七个分类各取一个 strings 资源, 参数恒为学校名; UNKNOWN_EMPTY 额外带诊断特征。
 * 2. 校园网与强智提示在 Android 是 Kotlin 硬编码中文。这里改读 jw_diag_campus_vpn_hint /
 *    jw_diag_qz_vpn_hint 两个资源键, 简体值与 Kotlin 字面量逐字相同, 其他语言才有译文;
 *    取不到资源时退回字面量。
 * 3. UNKNOWN_EMPTY 的特征回显格式: 全角括号包裹、最多 5 条、"/" 连接; 该拼接结果整体作为
 *    jw_diag_unknown_empty 的第二个参数, 所以特征里的半角冒号是资源串自带、
 *    列表分隔符是代码追加 —— 两处都要保留。
 * 4. 外层调用方 (Android JwImportActivity 1126-1249 / 鸿蒙 captureAndParse) 的 try 覆盖
 *    诊断映射本身, classify 单独 try/catch, 映射抛错按异常文案兜底, 不回落到 jw_parse_empty。
 */
export class JwDiagMapper {
  /** Android mapImpl 的校园网/VPN 硬编码提示, 取不到资源时使用。 */
  static readonly CAMPUS_VPN_HINT: string = '该校教务系统仅校内可访问。若在校外，请先连接校园网或 VPN 后再试';
  /** Android mapImpl 的强智系硬编码提示, 取不到资源时使用。 */
  static readonly QZ_VPN_HINT: string = '若强智教务长时间无法加载，多为会话被踢或校外网络限制，请重新登录或换网络';

  /**
   * Android mapImpl 的 else 分支兜底模板 (context=null 的纯 JVM 单测路径同构)。
   * 注意 Android 的 jw_diag_unknown_empty 资源在运行时优先, 本函数只在资源读取失败时使用。
   */
  static fallbackUnknownEmpty(schoolName: string, features: string[]): string {
    return `${schoolName} 解析结果为空。诊断特征：${JwDiagMapper.featureText(features)}`;
  }

  /** Android: diag.matchedFeatures.take(5).joinToString("/") */
  static featureText(features: string[]): string {
    const take: string[] = features.length > 5 ? features.slice(0, 5) : features;
    return take.join('/');
  }

  /** Android 校园网限制学校域名名单 (21 条, 含四川大学整 URL 精确匹配)。 */
  static isCampusOnlySchool(schoolUrl: string): boolean {
    const substrings: string[] = [
      'jwgl.lyu.edu.cn', 'jwxt.lyu.edu.cn',            // 临沂大学
      'jwxt.neu.edu.cn',                                // 东北大学
      'newxk.urp.seu.edu.cn',                           // 东南大学
      'xsjw2018.jw.scut.edu.cn',                        // 华南理工大学
      'jxglstu.hfut.edu.cn',                            // 合肥工业大学
      'zdbk.zju.edu.cn',                                // 浙江大学
      'jw.ustc.edu.cn',                                 // 中国科学技术大学
      'jwms.bit.edu.cn', 'jxzxehallapp.bit.edu.cn',     // 北京理工大学 (legacy + 现行)
      'csujwc.its.csu.edu.cn',                          // 中南大学
      'jwxt.whut.edu.cn',                               // 武汉理工大学
      'jwxt.scnu.edu.cn',                               // 华南师范大学
      'hdjw.hnu.edu.cn',                                // 湖南大学
      'jw.ruc.edu.cn',                                  // 中国人民大学
      'jw.dhu.edu.cn',                                  // 东华大学
      'jw.ahu.edu.cn',                                  // 安徽大学
      'jwxt.cumtb.edu.cn',                              // 矿大北京
      'jwxt.ybu.edu.cn',                                // 延边大学
      'jwgl.shzu.edu.cn',                               // 石河子大学
      'eams.uestc.edu.cn',                              // 电子科技大学
      'eams.sufe.edu.cn',                               // 上海财经大学
      'jwglnew.hunnu.edu.cn',                           // 湖南师范大学
      'aao-eas.nuaa.edu.cn',                            // 南京航空航天大学
      'jwgl.gzhmu.edu.cn'                               // 广州医科大学
    ];
    if (schoolUrl === 'https://scu.edu.cn/') return true; // 四川大学: 条目 URL 即门户域, 精确匹配
    for (const needle of substrings) {
      if (schoolUrl.indexOf(needle) >= 0) return true;
    }
    return false;
  }

  /** Android: school.type in {QZ, QZ_CRAZY, QZ_BR, QZ_WITH_NODE, QZ_OLD} */
  static isQiangZhiFamily(type: string | null): boolean {
    if (type === null) return false;
    return type === JwProtocol.TYPE_QZ || type === JwProtocol.TYPE_QZ_CRAZY ||
      type === JwProtocol.TYPE_QZ_BR || type === JwProtocol.TYPE_QZ_WITH_NODE ||
      type === JwProtocol.TYPE_QZ_OLD;
  }

  /** 分类 → 资源键名 (Android catResId 的鸿蒙等价, 键均已在 6 语言 string.json 定义)。 */
  static categoryKey(category: string): string {
    if (category === DIAG_SESSION_EXPIRED) return 'jw_diag_session_expired';
    if (category === DIAG_NO_TABLE_CONTAINER) return 'jw_diag_no_container';
    if (category === DIAG_HEADER_NO_NODE) return 'jw_diag_header_no_node';
    if (category === DIAG_IMAGE_OR_EMPTY_CELLS) return 'jw_diag_image_cells';
    if (category === DIAG_EMPTY_SEMESTER) return 'jw_diag_empty_semester';
    if (category === DIAG_WRONG_PROTOCOL) return 'jw_diag_wrong_protocol';
    return 'jw_diag_unknown_empty';
  }

  /** 提示文字按当前语言取, 取不到时用中文字面量, 不影响前面的分类文案 */
  private static hint(rm: resourceManager.ResourceManager, key: string, fallback: string): string {
    try {
      const text: string = rm.getStringByNameSync(key);
      return text.length > 0 ? text : fallback;
    } catch (e) {
      console.error(`JwDiagMapper: missing ${key}`, e);
      return fallback;
    }
  }

  /**
   * Android DiagMapper.mapImpl 的鸿蒙等价实现 (rm 非空 = Android context 非空)。
   * 抛错时由调用方按 Android 外层 catch 形态兜底。
   */
  static map(rm: resourceManager.ResourceManager, category: string,
    matchedFeatures: string[], school: JwSchoolInfo): string {
    const key: string = JwDiagMapper.categoryKey(category);
    const features: string = JwDiagMapper.featureText(matchedFeatures);
    let base: string;
    if (category === DIAG_UNKNOWN_EMPTY) {
      base = rm.getStringByNameSync(key, school.name, features);
    } else {
      base = rm.getStringByNameSync(key, school.name);
    }
    let schoolHint: string = '';
    if (JwDiagMapper.isCampusOnlySchool(school.url)) {
      schoolHint = JwDiagMapper.hint(rm, 'jw_diag_campus_vpn_hint', JwDiagMapper.CAMPUS_VPN_HINT);
    } else if (JwDiagMapper.isQiangZhiFamily(school.type)) {
      schoolHint = JwDiagMapper.hint(rm, 'jw_diag_qz_vpn_hint', JwDiagMapper.QZ_VPN_HINT);
    }
    const hintPart: string = schoolHint.trim().length > 0 ? `\n\n${schoolHint}` : '';
    // Android mapImpl 对 UNKNOWN_EMPTY 额外用全角括号回显特征 (take(5) + "/" join)
    if (category === DIAG_UNKNOWN_EMPTY) {
      return `${base}（${features}）${hintPart}`;
    }
    return base + hintPart;
  }
}

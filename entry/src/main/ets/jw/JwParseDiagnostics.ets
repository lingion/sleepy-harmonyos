import { JwSchoolInfo } from './JwSchoolInfo';
import { JwProtocol } from './JwProtocol';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * 对应 Android data/jw/JwParseDiagnostics.kt — 教务直连导入失败诊断 (T9)。
 * 在 parser 调用之上做一次"分类嗅探": 区分会话过期 / 无课表容器 / 组头缺失 /
 * 图片课表 / 可信空课表 / 协议不匹配 / 兜底未知。
 * 关键约束: 绝不把学号 / 姓名 / Cookie / token / 完整 HTML 写入 userMessage 或日志。
 */
export type JwParseDiagnosticsCategory =
  | 'SESSION_EXPIRED'
  | 'NO_TABLE_CONTAINER'
  | 'HEADER_NO_NODE'
  | 'IMAGE_OR_EMPTY_CELLS'
  | 'EMPTY_SEMESTER'
  | 'WRONG_PROTOCOL'
  | 'UNKNOWN_EMPTY';

/** 失败分类逐值常量 (ArkTS 不支持 TS enum)。 */
export const DIAG_SESSION_EXPIRED: JwParseDiagnosticsCategory = 'SESSION_EXPIRED';
export const DIAG_NO_TABLE_CONTAINER: JwParseDiagnosticsCategory = 'NO_TABLE_CONTAINER';
export const DIAG_HEADER_NO_NODE: JwParseDiagnosticsCategory = 'HEADER_NO_NODE';
export const DIAG_IMAGE_OR_EMPTY_CELLS: JwParseDiagnosticsCategory = 'IMAGE_OR_EMPTY_CELLS';
export const DIAG_EMPTY_SEMESTER: JwParseDiagnosticsCategory = 'EMPTY_SEMESTER';
export const DIAG_WRONG_PROTOCOL: JwParseDiagnosticsCategory = 'WRONG_PROTOCOL';
export const DIAG_UNKNOWN_EMPTY: JwParseDiagnosticsCategory = 'UNKNOWN_EMPTY';

/** 单次 parser 尝试的结果快照 (Android data class ParserAttempt)。 */
export interface JwParserAttempt {
  parserName: string;
  courseCount: number;
  exception: string | null;
}

/** 完整诊断结果 (Android data class Result)。 */
export interface JwParseDiagnosticsResult {
  category: JwParseDiagnosticsCategory;
  attempts: JwParserAttempt[];
  matchedFeatures: string[];
  courseCount: number;
  userMessage: string;
}

/**
 * 老正方通用"登录态失效"硬指纹 — 整段 script 只含
 *   (window.)(parent|top).location(.href)?='logout.aspx'
 * 一条即判, 不走 score>=2 门槛。
 *
 * 设计原因 (JOU 2026-09-09 jw-cross-verify-sop Step 5.5):
 * 老正方 .aspx 协议惯用法 = HTTP 200 + 文档首行注入
 *   <script>window.parent.location.href='logout.aspx'</script>
 * 强制顶层跳回 logout.aspx。该形态:
 *  - 只 1 条硬指纹, 既有 LOGIN_FINGERPRINTS score<2 永远漏报;
 *  - 跳转前的 HTML 仍含真实 id="Table1" 骨架, 锚点会先命中,
 *    把过期页误判 OK/EMPTY_SEMESTER 而非 SESSION_EXPIRED。
 * → 必须在选帧 / 全帧排序中先于锚点 + 先于 looksLikeLoginPage。
 *
 * 形态约束 (拒误伤):
 *  - 必须整段 script 体只含此一句 (script 开闭间仅空白);
 *  - 必须 (parent|top).location(.href)?= 的赋值形态,
 *    拒绝 <a onclick="parent.location.href='logout.aspx'"> 菜单退出按钮;
 *  - script 体内含其他语句时不得误伤 (独立 script 块须自闭合)。
 *
 * Kotlin (?is) 内联旗标 = JS 'is' 双旗标 (大小写不敏感 + 点号跨行)。
 */
export const LOGOUT_REDIRECT_SRC: string =
  '<script[^>]*>\\s*(?:window\\.)?(?:parent|top)\\.location(?:\\.href)?\\s*=\\s*[\'"]logout\\.aspx[\'"]\\s*;?\\s*</script>';
export const LOGOUT_REDIRECT: RegExp = new RegExp(LOGOUT_REDIRECT_SRC, 'is');

/** 名字到正则的配对 (ArkTS 无 Pair, 用接口字面量)。 */
interface MarkerEntry {
  name: string;
  re: RegExp;
}

const LOGIN_MARKERS: MarkerEntry[] = [
  { name: 'logout-redirect', re: LOGOUT_REDIRECT },
  { name: 'login_slogin', re: new RegExp('login_slogin|csrfToken|csrftoken') },
  { name: '登录', re: new RegExp('用户登录|请输入密码|请输入账号|登录系统|统一身份认证登录|请重新登录') },
  { name: 'captcha', re: new RegExp('kaptcha|verifycode|RANDOMCODE|输入验证码|CheckCode') },
  { name: 'logon', re: new RegExp('Logon\\.do\\?method=logon|/jsxsd/xk/LoginToXk|Logon\\.do') },
  { name: 'cas', re: new RegExp('iaaa\\.pku\\.edu\\.cn|/cas/login|casAuth') },
  { name: 'viewstate', re: new RegExp('__VIEWSTATE|ASP\\.NET_SessionId') },
];

const EMPTY_SEMESTER_MARKERS: string[] = [
  '暂无课表', '暂无课程', '本学期暂无', '本学期无课',
  '尚未产生课表数据', '本学期暂无课表数据', '未查询到课表',
  '没有可选的课程', '未排课',
];

const CONTAINER_MARKERS: MarkerEntry[] = [
  { name: 'id=Table1', re: new RegExp('id\\s*=\\s*["\']Table1["\']', 'i') },
  { name: 'id=kbtable', re: new RegExp('id\\s*=\\s*["\']kbtable["\']', 'i') },
  { name: 'id=table1', re: new RegExp('id\\s*=\\s*["\']table1["\']', 'i') },
  { name: 'kbList', re: new RegExp('["\']kbList["\']') },
  { name: 'kbxx', re: new RegExp('var\\s+kbxx\\s*=|kbxx\\s*=\\s*\\[') },
  { name: 'kbgrid', re: new RegExp('kbgrid_table|kbgrid_view') },
  { name: 'kblist', re: new RegExp('kblist_table') },
  { name: 'dateList', re: new RegExp('["\']dateList["\']') },
  { name: 'datagrid', re: new RegExp('\\.datagrid\\b|class\\s*=\\s*["\'][^"\']*datagrid') },
  { name: 'displayTag', re: new RegExp('class\\s*=\\s*["\'][^"\']*displayTag') },
];

/** 第 N 节 行头指纹。 */
export const HAS_NODE_HEADER_SRC: string = '第\\s*[一二三四五六七八九十0-9]+\\s*节';
const HAS_NODE_HEADER: RegExp = new RegExp(HAS_NODE_HEADER_SRC);

export class JwParseDiagnostics {
  private constructor() {
  }

  private static hasAncestorTag(element: SimpleHtmlElement, tagName: string): boolean {
    let cursor: SimpleHtmlElement | null = element.parent;
    while (cursor !== null) {
      if (cursor.tag === tagName) {
        return true;
      }
      cursor = cursor.parent;
    }
    return false;
  }

  /**
   * Android doc.select("table img").size + doc.select("td img").size 等价:
   * Jsoup 两个 select 各自去重, 同一张 img 可被两式各计一次 (td 在 table 内)。
   * 这里对每张 img 分别判定"是否在 table 内"与"是否在 td 内"后求和。
   */
  private static countImgs(doc: SimpleHtmlElement): number {
    const imgs: SimpleHtmlElement[] = doc.getElementsByTag('img');
    let count: number = 0;
    for (const img of imgs) {
      if (JwParseDiagnostics.hasAncestorTag(img, 'table')) {
        count++;
      }
      if (JwParseDiagnostics.hasAncestorTag(img, 'td')) {
        count++;
      }
    }
    return count;
  }

  /**
   * 给一段 HTML 做"页面级嗅探"。
   * 优先级: SessionExpired > EmptySemester > NoContainer > HeaderNoNode >
   * ImageOrEmpty > WrongProtocol > UnknownEmpty。
   */
  static classify(html: string, url: string, school: JwSchoolInfo | null,
    parsersAttempted: JwParserAttempt[]): JwParseDiagnosticsResult {
    if (html.trim().length === 0) {
      throw new Error('html 不能为空');
    }
    const doc: SimpleHtmlElement = parseHtml(html);
    const bodyEl: SimpleHtmlElement | null = doc.body();
    const bodyText: string = bodyEl === null ? '' : bodyEl.text();
    const matched: string[] = [];

    // 1) 会话过期 / 登录页
    let loginHit: boolean = false;
    for (const marker of LOGIN_MARKERS) {
      if (marker.re.test(html)) {
        matched.push(marker.name);
        loginHit = true;
      }
    }
    const formAction: string = JwParseDiagnostics.firstFormAction(doc);
    const lowerAction: string = formAction.toLowerCase();
    const looksLikeLogin: boolean = loginHit
      || (formAction.trim().length > 0
        && (lowerAction.includes('login') || lowerAction.includes('logon')
          || lowerAction.includes('slogin'))
        && !lowerAction.includes('xskbcx')
        && !lowerAction.includes('xskb'));
    if (looksLikeLogin) {
      return JwParseDiagnostics.buildResult(DIAG_SESSION_EXPIRED, parsersAttempted, matched,
        0, '登录页与会话过期：检测到 ' + matched.join('/') + '，'
        + '请确认已完成登录并停留在「个人课表」页（而非登录页或首页）');
    }

    // 1.5) 可信空课表声明 — 优先于容器缺失判定（页面明确声明无课 → 不误报 NO_TABLE_CONTAINER）
    let emptyHit: string | null = null;
    for (const marker of EMPTY_SEMESTER_MARKERS) {
      if (bodyText.includes(marker)) {
        emptyHit = marker;
        break;
      }
    }
    if (emptyHit !== null) {
      matched.push(emptyHit);
      return JwParseDiagnostics.buildResult(DIAG_EMPTY_SEMESTER, parsersAttempted, matched,
        0, '页面声明本学期暂无课程："' + emptyHit + '"。请确认已选对学期，'
        + '或下学期开学后再导入');
    }

    // 2) 页面无课表容器
    const containerHits: string[] = [];
    for (const marker of CONTAINER_MARKERS) {
      if (marker.re.test(html)) {
        containerHits.push(marker.name);
      }
    }
    if (containerHits.length === 0) {
      matched.push('no_container');
      return JwParseDiagnostics.buildResult(DIAG_NO_TABLE_CONTAINER, parsersAttempted, matched,
        0, '未找到课表容器（Table1 / kbtable / kbList / dateList 均缺失）。'
        + '可能原因：①抓取协议与实际教务系统不匹配；②WebView 抓取时机过早，课表尚未加载；'
        + '③页面为图片课表或跨域 iframe');
    }
    for (const hit of containerHits) {
      matched.push(hit);
    }

    // 3) 有容器但组头无逐节行头
    const hasNodeHeader: boolean = HAS_NODE_HEADER.test(bodyText);
    let nonJsonContainer: boolean = false;
    for (const hit of containerHits) {
      if (hit !== 'kbList' && hit !== 'dateList' && hit !== 'kbxx') {
        nonJsonContainer = true;
      }
    }
    if (!hasNodeHeader && nonJsonContainer) {
      // 纯 JSON 协议（kbList/dateList/kbxx）不做行头检查 — 它本来就没有行头
      return JwParseDiagnostics.buildResult(DIAG_HEADER_NO_NODE, parsersAttempted, matched,
        0, '找到课表容器（' + containerHits.join('/') + '）但未识别到逐节行头。'
        + '可能原因：①该课表为图片截图，请改用 HTML/CSV 文件导入或手动添加；'
        + '②组头被合并（如\'第一节-第二节\'），请反馈开发者适配');
    }

    // 4) 容器在但课程格 <img> — 图片课表
    const imgInTable: number = JwParseDiagnostics.countImgs(doc);
    let imgWithLongAlt: number = 0;
    for (const img of doc.getElementsByTag('img')) {
      const alt: string = img.attributes['alt'] === undefined ? '' : img.attributes['alt'];
      if (alt.length >= 3) {
        imgWithLongAlt++;
      }
    }
    if (imgInTable >= 2 || imgWithLongAlt >= 1) {
      return JwParseDiagnostics.buildResult(DIAG_IMAGE_OR_EMPTY_CELLS, parsersAttempted, matched,
        0, '课表单元格为图片（检测到 ' + String(imgInTable) + ' 个 <img>），Sleepy 无法识别。'
        + '建议改用 HTML/CSV 文件导入，或手动添加课程');
    }

    // 6) 抓取协议不匹配
    const schoolType: string | null = school === null ? null : school.type;
    const expectedFamily: string[] | null = JwParseDiagnostics.expectedFamilyFor(schoolType);
    if (expectedFamily !== null) {
      let inFamily: boolean = false;
      for (const hit of containerHits) {
        if (expectedFamily.includes(hit)) {
          inFamily = true;
        }
      }
      if (!inFamily) {
        return JwParseDiagnostics.buildResult(DIAG_WRONG_PROTOCOL, parsersAttempted, matched,
          0, '抓取协议与学校配置不一致：学校标注 ' + (schoolType === null ? 'null' : schoolType)
          + '，但页面容器为 ' + containerHits.join('/') + '。'
          + '可能原因：①学校已切换教务系统，请反馈开发者更新 schools.json；'
          + '②抓取时机过早；③页面为图片课表');
      }
    }

    // 7) 兜底
    return JwParseDiagnostics.buildResult(DIAG_UNKNOWN_EMPTY, parsersAttempted, matched,
      0, '解析结果为空，但未找到明确原因。请尝试重新加载页面或反馈开发者。'
      + '（诊断特征：' + matched.slice(0, 5).join('/') + '）');
  }

  /** Android doc.select("form[action]").firstOrNull()?.attr("action") ?: "" 等价。 */
  private static firstFormAction(doc: SimpleHtmlElement): string {
    for (const form of doc.getElementsByTag('form')) {
      if (form.attributes['action'] !== undefined) {
        return form.attributes['action'];
      }
    }
    return '';
  }

  /** Android when(schoolType) expectedFamily 映射; null = 不做协议一致性检查。 */
  private static expectedFamilyFor(schoolType: string | null): string[] | null {
    if (schoolType === null) {
      return null;
    }
    if (schoolType === JwProtocol.TYPE_ZF || schoolType === JwProtocol.TYPE_ZF_1) {
      return ['id=Table1'];
    }
    if (schoolType === JwProtocol.TYPE_ZF_NEW) {
      return ['kbList', 'kbgrid', 'kblist'];
    }
    if (schoolType === JwProtocol.TYPE_QZ || schoolType === JwProtocol.TYPE_QZ_CRAZY
      || schoolType === JwProtocol.TYPE_QZ_BR || schoolType === JwProtocol.TYPE_QZ_WITH_NODE
      || schoolType === JwProtocol.TYPE_QZ_OLD) {
      return ['id=kbtable'];
    }
    if (schoolType === JwProtocol.TYPE_URP_NEW) {
      return ['dateList'];
    }
    if (schoolType === JwProtocol.TYPE_URP) {
      return ['displayTag'];
    }
    if (schoolType === JwProtocol.TYPE_CF) {
      return ['kbxx'];
    }
    if (schoolType === JwProtocol.TYPE_PKU) {
      return ['datagrid'];
    }
    if (schoolType === JwProtocol.TYPE_BNUZ) {
      return ['id=table1', 'id=Table1'];
    }
    return null;
  }

  /** Result 构造 (courseCount 恒 0 — 与 Android classify 的所有返回路径一致)。 */
  private static buildResult(category: JwParseDiagnosticsCategory, attempts: JwParserAttempt[],
    matched: string[], courseCount: number, userMessage: string): JwParseDiagnosticsResult {
    const result: JwParseDiagnosticsResult = {
      category: category,
      attempts: attempts,
      matchedFeatures: matched,
      courseCount: courseCount,
      userMessage: userMessage,
    };
    return result;
  }
}

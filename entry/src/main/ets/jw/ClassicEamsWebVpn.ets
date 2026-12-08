import { url } from '@kit.ArkTS';
import { JwSchoolInfo } from './JwSchoolInfo';
import { JwProtocol } from './JwProtocol';

/**
 * 对应 Android data/jw/ClassicEamsWebVpn.kt。
 * NBCC (宁波城市职业技术学院) 形态B抓取链共享常量与纯函数 — fix-design §4 单一真源。
 *
 * 协议族: 经典正方 EAMS (JwClassicEamsParser 同族, HPU/LIXIN/NWUPL/ZYIP 先例)。
 * WebView 内同源 fetch (复刻 EAMS5_FETCH_JS 骨架, HFUT 经验移植): 页面文本提参 →
 * 3 组候选体 POST 相对 endpoint → `new TaskActivity(` 判据即停, 解码唯一落点 parser
 * (JS 不解码, unitCount regex 不在 JS 出现 — SOP v1.9-② 口径)。
 *
 * 跨语言 invariant: 本文件 pattern 与 UI 层 fetch JS 模板内 regex literal 逐字符相等
 * (SOP 铁律3)。
 *
 * 双盐留档 (零代码引用 — 形态B 两盐均零落地):
 *   NBCC_URL_HEX_SALT = "wrdvpnisthebest!" — 深信服 webvpn URL hex 编解码盐 (AES-128-CFB,
 *     key=iv, segment128; 我方 dump 实解 + 调研 agent + 控制器复现三源锁定)。
 *     形态A(原生登录链)复活时接 URL 编解码; WebView 同源相对 fetch 不需要。
 *   NBCC_PORTAL_PWD_SALT = "wrdvpnisawesome!" — 新门户登录页 JS 提交前加密 password 字段盐
 *     (公开前端常量, 非凭据; 形态A 复活时接表单提交)。
 *   二者用途永不互换; 盐是按校部署常量, 禁跨校写死 (NEU 异盐先例)。
 */
export class ClassicEamsWebVpn {
  /** fetch endpoint (相对当前文档目录解析, 门户 hex 前缀 / vhost 直链均免盐保留前缀)。 */
  static readonly CLASSIC_EAMS_ACTION_PATH: string = 'courseTableForStd!courseTable.action';

  /** URL/表单 frame 指纹 (小写比较)。 */
  static readonly CLASSIC_EAMS_PAGE_ANCHOR: string = 'courseTableForStd';

  /**
   * 南开 (issue #236) 自动动线入口页路径 (相对当前文档解析, jxy18100 scrape_now.py +
   * zawnpn Dart 链双源实测 = 经典 EAMS 课表入口页, 含 addInput ids + semesterCalendar)。
   * 仅 host 命中 CLASSIC_EAMS_NANKAI_HOST_RE 时启用; NBCC 等其余校零影响。
   */
  static readonly CLASSIC_EAMS_ENTRY_PATH: string = 'courseTableForStd.action';

  /** 南开自动动线 host 判据 (镜像 fetch JS 内同名 regex literal)。 */
  static readonly CLASSIC_EAMS_NANKAI_HOST_RE: string = 'eamis\\.nankai\\.edu\\.cn';

  /** 成功判据 — 响应文本含此串即课表数据到达 (JwClassicEamsParser 状态机同锚)。 */
  static readonly CLASSIC_EAMS_TASK_ACTIVITY_NEEDLE: string = 'new TaskActivity(';

  /** 学号首选: bg.form.addInput(form,"ids","NNN") — 课表表单作用域内绑定 (Dart _entryIdsRe 实测形态)。 */
  static readonly CLASSIC_EAMS_IDS_RE: string = 'addInput\\(\\s*form\\s*,\\s*["\']ids["\']\\s*,\\s*["\'](\\d+)["\']';

  /** 学号隐藏域兜底; 字段名和值必须属于同一个 input, 属性顺序不限。 */
  static readonly CLASSIC_EAMS_IDS_INPUT_RE: string = '<input\\b(?=[^>]*\\sname\\s*=\\s*["\']ids["\'])(?=[^>]*\\svalue\\s*=\\s*["\'](\\d+)["\'])[^>]*>';

  /** 学期首选: semesterCalendar({...,value:"NNN"}) — 实测隐藏域常为空。 */
  static readonly CLASSIC_EAMS_SEMESTER_CAL_RE: string = 'semesterCalendar\\(\\{[^}]*["\']?\\bvalue["\']?\\s*:\\s*["\'](\\d+)["\']';

  /** 学期兜底。 */
  static readonly CLASSIC_EAMS_SEMESTER_INPUT_RE: string = '<input\\b(?=[^>]*\\sname\\s*=\\s*["\']semester\\.id["\'])(?=[^>]*\\svalue\\s*=\\s*["\'](\\d+)["\'])[^>]*>';

  /** 项目隐藏域。 */
  static readonly CLASSIC_EAMS_PROJECT_RE: string = '<input\\b(?=[^>]*\\sname\\s*=\\s*["\']project\\.id["\'])(?=[^>]*\\svalue\\s*=\\s*["\'](\\d+)["\'])[^>]*>';

  /** 候选体模板: 含 project 全形态 (去 project 变体由 buildCandidates 派生)。 */
  static readonly CLASSIC_EAMS_PARAM_TEMPLATE: string = 'ignoreHead=1&setting.kind=std&startWeek=&project.id=%s&semester.id=%s&ids=%s';

  /** project 缺省 (Dart defaultProjectId — NBCC 真实入口页 project select 无数值属性)。 */
  static readonly CLASSIC_EAMS_DEFAULT_PROJECT_ID: string = '1';

  /** 会话失效判据 (302 跟随后最终 URL)。 */
  static readonly CLASSIC_EAMS_LOGIN_URL_RE: string = '/login(\\?|$)|/users/sign_in';

  private static readonly idsRe: RegExp = new RegExp(ClassicEamsWebVpn.CLASSIC_EAMS_IDS_RE);
  private static readonly idsInputRe: RegExp = new RegExp(ClassicEamsWebVpn.CLASSIC_EAMS_IDS_INPUT_RE);
  private static readonly semesterCalRe: RegExp = new RegExp(ClassicEamsWebVpn.CLASSIC_EAMS_SEMESTER_CAL_RE);
  private static readonly semesterInputRe: RegExp = new RegExp(ClassicEamsWebVpn.CLASSIC_EAMS_SEMESTER_INPUT_RE);
  private static readonly projectRe: RegExp = new RegExp(ClassicEamsWebVpn.CLASSIC_EAMS_PROJECT_RE);
  private static readonly loginUrlRe: RegExp = new RegExp(ClassicEamsWebVpn.CLASSIC_EAMS_LOGIN_URL_RE);

  private constructor() {
  }

  /** 捕获第 1 组; 未命中返回 null。 */
  private static firstGroup(re: RegExp, text: string): string | null {
    const m: RegExpExecArray | null = re.exec(text);
    if (m === null) {
      return null;
    }
    return m.length > 1 ? m[1] : null;
  }

  /**
   * 学号提取: addInput 首选, name="ids" 隐藏域兜底。
   * 入参必须是课表表单作用域文本 (§3.1-② 反串表单纪律 — 实测教训:
   * 整段拼接取第一个 addInput 会抓到成绩查询表单的学号)。
   */
  static extractIds(scopeText: string): string | null {
    const viaAddInput: string | null = ClassicEamsWebVpn.firstGroup(ClassicEamsWebVpn.idsRe, scopeText);
    if (viaAddInput !== null) {
      return viaAddInput;
    }
    return ClassicEamsWebVpn.firstGroup(ClassicEamsWebVpn.idsInputRe, scopeText);
  }

  /** 学期提取: semesterCalendar 首选, name="semester.id" 隐藏域兜底 (真实页常为空值)。 */
  static extractSemesterId(scopeText: string): string | null {
    const viaCalendar: string | null = ClassicEamsWebVpn.firstGroup(ClassicEamsWebVpn.semesterCalRe, scopeText);
    if (viaCalendar !== null) {
      return viaCalendar;
    }
    return ClassicEamsWebVpn.firstGroup(ClassicEamsWebVpn.semesterInputRe, scopeText);
  }

  /** 学期隐藏域单源提取 (buildCandidates 第三候选专用, 不走 calendar 优先)。 */
  static extractSemesterHidden(scopeText: string): string | null {
    return ClassicEamsWebVpn.firstGroup(ClassicEamsWebVpn.semesterInputRe, scopeText);
  }

  /** 项目提取: name="project.id" 隐藏域, 缺省由 buildCandidates 落 CLASSIC_EAMS_DEFAULT_PROJECT_ID。 */
  static extractProjectId(scopeText: string): string | null {
    return ClassicEamsWebVpn.firstGroup(ClassicEamsWebVpn.projectRe, scopeText);
  }

  /**
   * 候选 3 组参数体, 与 Dart buildCourseTableParamsCandidates 同序 (设计 §3.1-③):
   *   slot1 = project + semesterCalendar 源   slot2 = 去 project + calendar 源
   *   slot3 = project + 隐藏域学期源          slot4 = 去 project + 隐藏域学期源
   * 去重后取前 3。ids 缺失 → 空列表 (不猜, §3.1-②); semester 双源皆空 → 空列表。
   */
  static buildCandidates(scopeText: string): string[] {
    const ids: string | null = ClassicEamsWebVpn.extractIds(scopeText);
    if (ids === null) {
      return [];
    }
    const semCal: string | null = ClassicEamsWebVpn.extractSemesterId(scopeText);
    const semHidden: string | null = ClassicEamsWebVpn.extractSemesterHidden(scopeText);
    const project: string = ClassicEamsWebVpn.extractProjectId(scopeText)
      ?? ClassicEamsWebVpn.CLASSIC_EAMS_DEFAULT_PROJECT_ID;
    const semesters: string[] = [];
    if (semCal !== null) {
      semesters.push(semCal);
    }
    if (semHidden !== null && semHidden !== semCal) {
      semesters.push(semHidden);
    }
    const out: string[] = [];
    for (const sem of semesters) {
      const withProject: string = ClassicEamsWebVpn.CLASSIC_EAMS_PARAM_TEMPLATE
        .replace('%s', project)
        .replace('%s', sem)
        .replace('%s', ids);
      if (!out.includes(withProject)) {
        out.push(withProject);
      }
      const withoutProject: string = ClassicEamsWebVpn.withoutProjectParam(sem, ids);
      if (!out.includes(withoutProject)) {
        out.push(withoutProject);
      }
    }
    return out.slice(0, 3);
  }

  /** PARAM_TEMPLATE 去 project 段变体 (§4 表内括注原文形态)。 */
  static withoutProjectParam(semesterId: string, ids: string): string {
    const stripped: string = ClassicEamsWebVpn.CLASSIC_EAMS_PARAM_TEMPLATE
      .split('project.id=%s&').join('');
    return stripped.replace('%s', semesterId).replace('%s', ids);
  }

  /** 会话失效判据 (镜像 CLASSIC_EAMS_LOGIN_URL_RE, fetch 每候选最终 URL 检查)。 */
  static isLoginUrl(value: string | null): boolean {
    if (value === null) {
      return false;
    }
    return ClassicEamsWebVpn.loginUrlRe.test(value);
  }

  /**
   * 桌面 UA 初值 (设计 §3.5): 判据 = type==classic_eams ∧ enableFetch ∧
   * hostOf(url)=="webvpn.nbcc.edu.cn" (门户 Q1 形态)。
   * Q2 直链 (jwgl.webvpn.nbcc.cn) 本身就是 PC 教务页, 无需桌面 UA 切换;
   * 其余 48 校 enableFetch 恒 false 或 host 不匹配 → false, 零影响。
   */
  static initialDesktopUa(school: JwSchoolInfo): boolean {
    return school.type === JwProtocol.TYPE_CLASSIC_EAMS && school.enableFetch
      && ClassicEamsWebVpn.hostOf(school.url) === 'webvpn.nbcc.edu.cn';
  }

  /** Android java.net.URI 同构: scheme 限 http/https 才取 host (小写), 其余 null。 */
  private static hostOf(value: string): string | null {
    try {
      const parsed: url.URL = url.URL.parseURL(value);
      const serialized: string = parsed.toString();
      const separator: number = serialized.indexOf('://');
      const scheme: string = separator >= 0 ? serialized.substring(0, separator).toLowerCase() : '';
      if (scheme !== 'http' && scheme !== 'https') {
        return null;
      }
      const remainder: string = serialized.substring(separator + 3);
      const authority: string = remainder.split('/')[0].split('?')[0].split('#')[0];
      const hostPort: string = authority.split('@').length > 1
        ? authority.substring(authority.lastIndexOf('@') + 1) : authority;
      let host: string = hostPort;
      if (hostPort.startsWith('[')) {
        const closing: number = hostPort.indexOf(']');
        host = closing >= 0 ? hostPort.substring(0, closing + 1) : hostPort;
      } else {
        const colon: number = hostPort.indexOf(':');
        host = colon >= 0 ? hostPort.substring(0, colon) : hostPort;
      }
      return host.length > 0 ? host.toLowerCase() : null;
    } catch (e) {
      return null;
    }
  }
}

/** 便捷入口 (照 Eams5PathPrefix.kt 风格)。 */
export function initialDesktopUa(school: JwSchoolInfo): boolean {
  return ClassicEamsWebVpn.initialDesktopUa(school);
}

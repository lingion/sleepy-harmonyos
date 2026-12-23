/**
 * Port of the Android JwWebViewFrameCapture.kt (T7).
 *
 * 分层: WebView 内 CAPTURE_FRAMES_JS 只负责把每个可达 frame 的 outerHTML + 路径 + 跨域标记
 * 按 JSON 回传(决策不在 JS); 本文件在 ArkTS 侧重建 frame 树、扫锚点、做登录页指纹判定、
 * ready-check 重试决策。
 */
import { LOGOUT_REDIRECT } from './JwParseDiagnostics';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { attr, regexAll } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject } from './JwParserSupport';
import { qzModernFeatures } from './JwQzWithNodeParser';
import { JwOldQzSuperParser } from './JwOldQzSuperParser';
import { JwChengFangParser } from './JwChengFangParser';
import { JwNewUrpSuperParser } from './JwNewUrpSuperParser';
import { JwParserRegistry } from './JwParserRegistry';
import { JwCourse } from './JwCourse';

/** 没找到课表页时的原因, 诊断包保留原文, 显示前经 jwErrorText 换成当前语言 */
export const NO_FRAME_HINT: string = '页面无可读 frame';
export const WRONG_PAGE_HINT: string = '当前页面未检测到课表容器';

/** Android FrameCaptureStatus — 8 态。 */
export enum FrameCaptureStatus {
  /** 命中含锚点 frame 且(调用方喂 parser 后)课程数 > 0 */
  OK,
  /** 命中含锚点 frame 但 0 门课 — 容器在, 真无课/学期选错 */
  EMPTY_SEMESTER,
  /** 所有可达 frame 均无锚点且无登录指纹 — 页面不是课表页/协议不匹配 */
  WRONG_PAGE,
  /** 存在跨域 frame 且其余 frame 均无锚点 — 课表在内层但同源策略阻挡 */
  CROSS_DOMAIN_IFRAME_BLOCKED,
  /** 延迟渲染容器存在但内容未填充, 重试 3 次仍空 */
  CONTAINER_EMPTY_AFTER_DELAY,
  /** 任意可达 frame 命中登录指纹 — 会话过期, 用户需重新登录 */
  SESSION_EXPIRED,
  /** iframe src 仍是 about:blank/空 且 body 空壳, 重试耗尽 — 课表框架还没开始导航 */
  IFRAME_NAV_PENDING,
  /** JS 回传解析失败等兜底 */
  UNKNOWN,
}

/** Android FrameCaptureResult。 */
export class FrameCaptureResult {
  selectedFramePath: string[] | null;
  html: string;
  matchedAnchors: string[];
  courseCount: number;
  status: FrameCaptureStatus;
  blockedFrames: string[];
  retryCount: number;
  maxDepthReached: number;
  skippedFrames: string[];
  diagnosticHint: string;
  /** 全部可达 frame 的 (路径名, outerHTML) — 每项 [pathJoined, html]。 */
  allFrames: string[][];

  constructor(selectedFramePath: string[] | null, html: string, matchedAnchors: string[],
    status: FrameCaptureStatus,
    courseCount: number = 0,
    blockedFrames: string[] = [],
    retryCount: number = 0,
    maxDepthReached: number = 0,
    skippedFrames: string[] = [],
    diagnosticHint: string = '',
    allFrames: string[][] = []) {
    this.selectedFramePath = selectedFramePath;
    this.html = html;
    this.matchedAnchors = matchedAnchors;
    this.courseCount = courseCount;
    this.status = status;
    this.blockedFrames = blockedFrames;
    this.retryCount = retryCount;
    this.maxDepthReached = maxDepthReached;
    this.skippedFrames = skippedFrames;
    this.diagnosticHint = diagnosticHint;
    this.allFrames = allFrames;
  }
}

/** Android FrameSnapshot。 */
export class FrameSnapshot {
  frameName: string | null;
  frameSrc: string | null;
  depth: number;
  parentPath: string[];
  outerHTML: string | null;
  blockedDomain: string | null;

  constructor(frameName: string | null, frameSrc: string | null, depth: number,
    parentPath: string[], outerHTML: string | null, blockedDomain: string | null) {
    this.frameName = frameName;
    this.frameSrc = frameSrc;
    this.depth = depth;
    this.parentPath = parentPath;
    this.outerHTML = outerHTML;
    this.blockedDomain = blockedDomain;
  }
}

/** Android FrameSnapshotList — CAPTURE_FRAMES_JS 回传 JSON 的解析结果。 */
export class FrameSnapshotList {
  url: string;
  declaredMaxDepth: number;
  frames: FrameSnapshot[];

  constructor(url: string, declaredMaxDepth: number, frames: FrameSnapshot[]) {
    this.url = url;
    this.declaredMaxDepth = declaredMaxDepth;
    this.frames = frames;
  }

  /**
   * 解析 CAPTURE_FRAMES_JS 回传 JSON。
   * 容错: ok=false / frames 缺失 / html null / blocked 非空都不抛异常。
   */
  static fromJson(json: string): FrameSnapshotList {
    if (json.trim().length === 0) {
      return new FrameSnapshotList('', 0, []);
    }
    try {
      const root: Object = JSON.parse(json) as Object;
      const obj: Record<string, Object> | null = asJsonObject(root);
      if (obj === null) {
        return new FrameSnapshotList('', 0, []);
      }
      const url: string = typeof obj['url'] === 'string' ? obj['url'] as string : '';
      const depth: number = typeof obj['depth'] === 'number' ? obj['depth'] as number : 0;
      const frames: FrameSnapshot[] = [];
      const rawFrames: Object[] | null = asJsonArray(obj['frames']);
      if (rawFrames !== null) {
        for (const rf of rawFrames) {
          const f: Record<string, Object> | null = asJsonObject(rf);
          if (f === null) {
            continue;
          }
          const htmlStr: string = typeof f['html'] === 'string' ? f['html'] as string : '';
          const blockedStr: string = typeof f['blocked'] === 'string' ? f['blocked'] as string : '';
          const pathArr: Object[] | null = asJsonArray(f['path']);
          const parentPath: string[] = [];
          if (pathArr !== null) {
            for (const p of pathArr) {
              if (typeof p === 'string') {
                parentPath.push(p as string);
              }
            }
          }
          let nm: string | null = null;
          if (typeof f['name'] === 'string' && (f['name'] as string).trim().length > 0) {
            nm = f['name'] as string;
          }
          let src: string | null = null;
          if (typeof f['src'] === 'string' && (f['src'] as string).trim().length > 0) {
            src = f['src'] as string;
          }
          frames.push(new FrameSnapshot(nm, src,
            typeof f['depth'] === 'number' ? f['depth'] as number : 0,
            parentPath,
            htmlStr.trim().length === 0 ? null : htmlStr,
            blockedStr.trim().length === 0 ? null : blockedStr));
        }
      }
      return new FrameSnapshotList(url, depth, frames);
    } catch (e) {
      return new FrameSnapshotList('', 0, []);
    }
  }
}

/** Android FrameTraversalTree object → 静态类。 */
export class FrameTraversalTree {
  /** 与 parser 容器选择器对齐; `_` 前缀 = 尾部子串锚点。 */
  static readonly ANCHORS: string[] = [
    'Table1', 'blacktab', 'kbtable', 'kbgrid_table_0', 'kblist_table', 'kbList', 'kbxx', 'timetable', '_dgdata', 'pageRpt', 'mytable', 'reportArea', 'xkinfo', 'kbDiv', 'sample-table-1',
    // 经典 EAMS 课表网格容器 (南开 #236; JwClassicEamsParser 95 分锚, NBCC 同族互证)。
    // 用户手点进课表页时 generic DFS 通路也能兜住; 空壳表页由 parser 置信度分层处理。
    'manualArrangeCourseTable', 'Table6', 'table_tb', 'kbgrid_table',
  ];

  /** THU 网格课程由页面脚本填入 aN_M 单元；需要完整脚本指纹，不能仅凭泛用 id 命中。 */
  private static readonly THU_SCRIPT_ANCHOR: string = 'thu-setInitValue-course-grid';

  private static readonly A_CELL_REGEX: RegExp = new RegExp(
    "getElementById\\('a[1-6]_[1-7]'\\)\\.innerHTML\\s*\\+=\\s*strHTML");

  private static readonly KB_ID_REGEX: RegExp = new RegExp("id=[\"'][1-5]-[1-7]-2[\"']");

  private static isThuCoursePage(html: string): boolean {
    if (!(html.indexOf('function setInitValue()') >= 0 && html.indexOf('Event.observe') >= 0)) {
      return false;
    }
    if (!(html.indexOf("class='mainHref'") >= 0 || html.indexOf("class='blue_red_none'") >= 0)) {
      return false;
    }
    return FrameTraversalTree.A_CELL_REGEX.test(html);
  }

  private static anchorNeedle(anchor: string): string[] {
    if (anchor.startsWith('_')) {
      // 尾部子串锚点 (ASP.NET 命名容器前缀): id="..._dgdata" — 引号内以锚点结尾即命中
      return [anchor + '"', anchor + "'"];
    }
    return ['id="' + anchor + '"', "id='" + anchor + "'", 'class="' + anchor + '"', "class='" + anchor + "'"];
  }

  /** 扫锚点: 返回 ANCHORS 的命中子集, 顺序保持 ANCHORS 原序(测试断言依赖稳定序)。 */
  static findAnchors(html: string): string[] {
    if (html.length === 0) {
      return [];
    }
    const lower: string = html.toLowerCase();
    const anchors: string[] = [];
    for (const anchor of FrameTraversalTree.ANCHORS) {
      const needles: string[] = FrameTraversalTree.anchorNeedle(anchor);
      let hit: boolean = false;
      for (const needle of needles) {
        if (lower.indexOf(needle.toLowerCase()) >= 0) {
          hit = true;
          break;
        }
      }
      if (hit) {
        anchors.push(anchor);
      }
    }
    let modernQzAnchors: string[] = anchors;
    if (lower.indexOf('qz-tooltipcontent') >= 0 || lower.indexOf('el-table__body') >= 0) {
      modernQzAnchors = anchors.concat(qzModernFeatures(parseHtml(html)));
    }
    let oldQzAnchors: string[] = modernQzAnchors;
    let kbIdHit: boolean = lower.indexOf('id="kb"') >= 0 || lower.indexOf("id='kb'") >= 0;
    if (!kbIdHit) {
      kbIdHit = regexAll(lower, FrameTraversalTree.KB_ID_REGEX).length > 0;
    }
    if (kbIdHit && new JwOldQzSuperParser(html).generateCourseList().length > 0) {
      oldQzAnchors = modernQzAnchors.concat(['old-qz-structural']);
    }
    let thuAnchors: string[] = oldQzAnchors;
    if (FrameTraversalTree.isThuCoursePage(html)) {
      thuAnchors = oldQzAnchors.concat([FrameTraversalTree.THU_SCRIPT_ANCHOR]);
    }
    // CF arrays may live in script-only frames. Validate the course schema
    // instead of accepting a variable name or a generic table.
    let cfAnchors: string[] = thuAnchors;
    if (!FrameTraversalTree.looksLikeLoginPage(html) && new JwChengFangParser(html).hasCourseData()) {
      cfAnchors = thuAnchors.concat(['cf-course-schema']);
    }
    // Some URP pages embed the timetable as a flat JSON array in a script,
    // without a table id/class. Validate its structure before selecting frame.
    if (html.indexOf('"skzc"') >= 0 && html.indexOf('"kcm"') >= 0 &&
      new JwNewUrpSuperParser(html).hasFlatArraySchema()) {
      return cfAnchors.concat(['new-urp-array']);
    }
    return cfAnchors;
  }

  /** 跨域 frame 列表: "frameName@domain" (frameName 缺省用 src 尾段)。 */
  static findBlockedFrames(snapshots: FrameSnapshotList): string[] {
    const out: string[] = [];
    for (const f of snapshots.frames) {
      if (f.blockedDomain === null) {
        continue;
      }
      let name: string = 'unknown';
      if (f.frameName !== null) {
        name = f.frameName;
      } else if (f.frameSrc !== null) {
        const src: string = f.frameSrc;
        const lastSlash: number = src.lastIndexOf('/');
        const tail: string = lastSlash >= 0 ? src.substring(lastSlash + 1) : src;
        if (tail.length > 0) {
          name = tail;
        }
      }
      out.push(name + '@' + FrameTraversalTree.shortDomain(f.blockedDomain));
    }
    return out;
  }

  /** Android URI(src).host 等价: 取 scheme:// 后到 /?# 的段。 */
  private static uriHost(src: string): string {
    const schemeIdx: number = src.indexOf('://');
    let rest: string = schemeIdx >= 0 ? src.substring(schemeIdx + 3) : src;
    let end: number = rest.length;
    const stops: string[] = ['/', '?', '#'];
    for (const ch of stops) {
      const i: number = rest.indexOf(ch);
      if (i >= 0 && i < end) {
        end = i;
      }
    }
    return rest.substring(0, end);
  }

  private static shortDomain(src: string): string {
    const host: string = FrameTraversalTree.uriHost(src);
    const cap: number = 80;
    if (host.length === 0) {
      return src.length > cap ? src.substring(0, cap) : src;
    }
    return host;
  }

  /** Android LOGIN_FINGERPRINTS — [关键词, 来源协议] 对, 小写包含即命中。 */
  static readonly LOGIN_FINGERPRINTS: string[][] = [
    ['__viewstate', 'zf/ASP.NET'],
    ['type="password"', 'zf/ASP.NET'],
    ['checkcode.aspx', 'zf'],
    ['logon.do', 'qz'],
    ['verifycode.servlet', 'qz'],
    ['logintoxk', 'qz'],
    ['login_slogin.html', 'zf_new'],
    ['/authserver/login', 'cf'],
    ['/iaaa/oauth.jsp', 'pku'],
    ['appid=syllabus', 'pku'],
    ['action="default.aspx"', 'bnuz'],
    ['j_spring_security_check', 'urp_new'],
    ['cas/login', 'sso-cas'],
    // 南开三代统一身份认证 = IAM 飞连登录页 (2026-10 #236 调研实锤: 输入框 id
    // password_account_input/password_password_input, host iam.nankai.edu.cn;
    // 二代 sso.nankai.edu.cn CAS 已由 cas/login 锚覆盖)。两指纹同页必齐 → score≥2。
    ['password_account_input', 'nankai-iam'],
    ['iam.nankai.edu.cn', 'nankai-iam'],
    ['请输入密码', '通用'],
    ['会话已超时', '通用'],
    ['请重新登录', '通用'],
    ['您的账号在其它地方登录', 'qz-顶号'],
  ];

  /**
   * 登录页判定: 对一份 frame HTML 独立打分。
   * "__viewstate" 与 "type=password" 是同族对, 同时命中合并记 2 分。
   * 返回 true 当 score >= 2。logout-redirect 硬指纹单条即判。
   */
  static looksLikeLoginPage(html: string): boolean {
    if (html.length === 0) {
      return false;
    }
    // 硬指纹 logout-redirect 单条即判 — 老正方 CAS 化部署惯用法,
    // 关键词打分<2 永远漏报, 必须先于 score≥2。
    if (LOGOUT_REDIRECT.test(html)) {
      return true;
    }
    const lower: string = html.toLowerCase();
    let passwordControl: boolean = lower.indexOf('password') >= 0;
    if (passwordControl) {
      const doc: SimpleHtmlElement = parseHtml(html);
      const inputs: SimpleHtmlElement[] = doc.getElementsByTag('input');
      passwordControl = false;
      for (const input of inputs) {
        if (attr(input, 'type').toLowerCase() === 'password') {
          passwordControl = true;
          break;
        }
      }
    }
    let score: number = 0;
    for (const pair of FrameTraversalTree.LOGIN_FINGERPRINTS) {
      const kw: string = pair[0];
      if (lower.indexOf(kw) >= 0 || (kw === 'type="password"' && passwordControl)) {
        score++;
      }
    }
    return score >= 2;
  }

  /**
   * 硬指纹 logout-redirect 帧搜索 — 单条即判。
   * 返回: 最深的可达 frame; null = 全部可达 frame 均无该指纹。
   */
  static findLogoutRedirectFrame(snapshots: FrameSnapshotList, maxDepth: number): FrameSnapshot | null {
    let best: FrameSnapshot | null = null;
    for (const f of snapshots.frames) {
      if (f.outerHTML !== null && f.depth <= maxDepth && LOGOUT_REDIRECT.test(f.outerHTML)) {
        if (best === null || f.depth > best.depth) {
          best = f;
        }
      }
    }
    return best;
  }

  /** Login state belongs to the capture, not just the frame that still holds cached courses. */
  private static sessionExpiredResult(snapshots: FrameSnapshotList, maxDepth: number): FrameCaptureResult | null {
    const reachable: FrameSnapshot[] = FrameTraversalTree.reachable(snapshots, maxDepth);
    let login: FrameSnapshot | null = null;
    for (const f of reachable) {
      if (FrameTraversalTree.looksLikeLoginPage(f.outerHTML as string)) {
        if (login === null || f.depth > login.depth) {
          login = f;
        }
      }
    }
    if (login === null) {
      return null;
    }
    return new FrameCaptureResult(
      FrameTraversalTree.withSelf(login.parentPath, login.frameName ?? ''),
      login.outerHTML as string,
      [],
      FrameCaptureStatus.SESSION_EXPIRED,
      0,
      FrameTraversalTree.findBlockedFrames(snapshots),
      0,
      FrameTraversalTree.maxDepthOf(snapshots),
      [],
      '检测到登录页/会话过期特征(frame=' + (login.frameName ?? '(top)') + ')，请重新登录后再点「导入此页」',
      FrameTraversalTree.allFramePairs(reachable),
    );
  }

  private static reachable(snapshots: FrameSnapshotList, maxDepth: number): FrameSnapshot[] {
    const out: FrameSnapshot[] = [];
    for (const f of snapshots.frames) {
      if (f.outerHTML !== null && f.depth <= maxDepth) {
        out.push(f);
      }
    }
    return out;
  }

  private static maxDepthOf(snapshots: FrameSnapshotList): number {
    let max: number = 0;
    for (const f of snapshots.frames) {
      if (f.depth > max) {
        max = f.depth;
      }
    }
    return max;
  }

  private static withSelf(parentPath: string[], selfName: string): string[] {
    const out: string[] = parentPath.slice();
    out.push(selfName);
    return out;
  }

  private static allFramePairs(reachable: FrameSnapshot[]): string[][] {
    const out: string[][] = [];
    for (const f of reachable) {
      out.push([FrameTraversalTree.withSelf(f.parentPath, f.frameName ?? '(top)').join('_'), f.outerHTML as string]);
    }
    return out;
  }

  /**
   * skippedFrames = 可达但无锚点、且不是任一候选 frame 的祖先(或本身)的 frame 名。
   * 祖先链 frame 是通往锚点容器的路径, 不算被跳过。
   */
  static computeSkipped(snapshots: FrameSnapshotList, maxDepth: number, candidates: FrameCandidate[]): string[] {
    const ancestorNames: Set<string> = new Set<string>();
    for (const c of candidates) {
      for (const nm of c.snapshot.parentPath) {
        ancestorNames.add(nm);
      }
    }
    const out: string[] = [];
    for (const f of FrameTraversalTree.reachable(snapshots, maxDepth)) {
      if (f.frameName === null) {
        continue;
      }
      if (ancestorNames.has(f.frameName)) {
        continue;
      }
      if (FrameTraversalTree.findAnchors(f.outerHTML as string).length > 0) {
        continue;
      }
      out.push(f.frameName);
    }
    return out;
  }

  /** ③ 候选排序: 锚点数降序 → 深度降序 → DOM 顺序升序。 */
  static rankedCandidates(snapshots: FrameSnapshotList, maxDepth: number = 8): FrameCandidate[] {
    const out: FrameCandidate[] = [];
    const frames: FrameSnapshot[] = snapshots.frames;
    for (let i = 0; i < frames.length; i++) {
      const f: FrameSnapshot = frames[i];
      if (f.outerHTML === null || f.depth > maxDepth) {
        continue;
      }
      const anchors: string[] = FrameTraversalTree.findAnchors(f.outerHTML);
      if (anchors.length === 0) {
        continue;
      }
      out.push(new FrameCandidate(f, anchors, i));
    }
    out.sort((a: FrameCandidate, b: FrameCandidate): number => {
      if (a.anchors.length !== b.anchors.length) {
        return b.anchors.length - a.anchors.length;
      }
      if (a.snapshot.depth !== b.snapshot.depth) {
        return b.snapshot.depth - a.snapshot.depth;
      }
      return a.order - b.order;
    });
    return out;
  }

  /**
   * 选择规则(优先级自上而下, 来自 11 份 case.json 的 frameStrategy 字段):
   *  ① 可达 = outerHTML != null 且 depth <= maxDepth(默认 8)。
   *  ② 任一可达 frame 命中登录指纹则拒绝缓存数据；已声明协议先由注册的解析器检查。
   *  ③ 其余候选按锚点数降序 → 深度降序 → DOM 顺序升序，排序第一名为初选。
   *  ④ 全部可达 frame 均无锚点: 跨域 > WRONG_PAGE。
   *  ⑤ 全部 frame 不可达(顶层都跨域): blocked 非空 → CROSS_DOMAIN_IFRAME_BLOCKED, 否则 WRONG_PAGE。
   */
  static selectBestFrame(snapshots: FrameSnapshotList, maxDepth: number = 8, declaredType: string | null = null): FrameCaptureResult {
    return FrameTraversalTree.selectFrame(snapshots, maxDepth, declaredType, true);
  }

  private static selectFrame(snapshots: FrameSnapshotList, maxDepth: number, declaredType: string | null, probeSchemas: boolean): FrameCaptureResult {
    const blocked: string[] = FrameTraversalTree.findBlockedFrames(snapshots);
    const reachable: FrameSnapshot[] = FrameTraversalTree.reachable(snapshots, maxDepth);
    const maxDepthReached: number = FrameTraversalTree.maxDepthOf(snapshots);
    const allFrames: string[][] = FrameTraversalTree.allFramePairs(reachable);
    // 硬指纹 logout-redirect 先于锚点 + 先于 looksLikeLoginPage 评分 (见 helper doc)
    const logoutFrame: FrameSnapshot | null = FrameTraversalTree.findLogoutRedirectFrame(snapshots, maxDepth);
    if (logoutFrame !== null) {
      return new FrameCaptureResult(
        FrameTraversalTree.withSelf(logoutFrame.parentPath, logoutFrame.frameName ?? ''),
        logoutFrame.outerHTML ?? '',
        [],
        FrameCaptureStatus.SESSION_EXPIRED,
        0, blocked, 0, maxDepthReached, [],
        '检测到登录页/会话过期特征(' + (logoutFrame.frameName ?? '(top)') + ' 含 logout.aspx 跳转脚本)，请重新登录后再点「导入此页」',
        allFrames,
      );
    }
    const expired: FrameCaptureResult | null = FrameTraversalTree.sessionExpiredResult(snapshots, maxDepth);
    if (expired !== null) {
      return expired;
    }
    // The registry already knows supported protocols. A second type/id whitelist
    // must not discard readable data before its parser gets to inspect it.
    if (JwParserRegistry.supports(declaredType)) {
      const dt: string = declaredType as string;
      const byDepth: FrameSnapshot[] = reachable.slice().sort((a: FrameSnapshot, b: FrameSnapshot): number => b.depth - a.depth);
      for (const frame of byDepth) {
        let count: number = 0;
        try {
          const parser = JwParserRegistry.parserFor(dt, frame.outerHTML as string);
          count = parser.generateCourseList().length;
        } catch (e) {
          count = 0;
        }
        if (count > 0) {
          return new FrameCaptureResult(
            FrameTraversalTree.withSelf(frame.parentPath, frame.frameName ?? ''),
            frame.outerHTML as string,
            ['declared-' + dt].concat(FrameTraversalTree.findAnchors(frame.outerHTML as string)),
            FrameCaptureStatus.OK,
            count, blocked, 0, maxDepthReached, [], '', allFrames,
          );
        }
      }
    } else if (probeSchemas && (declaredType === null || declaredType.trim().length === 0)) {
      const candidates: FrameCandidate[] = FrameTraversalTree.rankedCandidates(snapshots, maxDepth);
      const parsed: FrameCandidate | null = FrameTraversalTree.probeCourseFrames(snapshots, maxDepth, candidates,
        (html: string): number => FrameTraversalTree.selectBestCount(html));
      if (parsed !== null) {
        return new FrameCaptureResult(
          FrameTraversalTree.withSelf(parsed.snapshot.parentPath, parsed.snapshot.frameName ?? ''),
          parsed.snapshot.outerHTML as string,
          parsed.anchors,
          FrameCaptureStatus.OK,
          parsed.count, blocked, 0, maxDepthReached,
          FrameTraversalTree.computeSkipped(snapshots, maxDepth, candidates.concat([parsed])),
          '', allFrames,
        );
      }
    }
    // ②③ 候选
    const candidates: FrameCandidate[] = FrameTraversalTree.rankedCandidates(snapshots, maxDepth);
    const best: FrameCandidate | null = candidates.length > 0 ? candidates[0] : null;
    const skipped: string[] = FrameTraversalTree.computeSkipped(snapshots, maxDepth, candidates);
    if (best !== null) {
      return new FrameCaptureResult(
        FrameTraversalTree.withSelf(best.snapshot.parentPath, best.snapshot.frameName ?? ''),
        best.snapshot.outerHTML ?? '',
        best.anchors,
        FrameCaptureStatus.OK,
        0, blocked, 0, maxDepthReached, skipped, '', allFrames,
      );
    }

    // ②b UCAS personSchedule 网格页: 容器是通用 bootstrap class (table-striped…),
    //    无任何 id=/class= 锚点命中 ANCHORS 集 (case #18)。以页面双指纹识别:
    //    <title>个人课表 + 课程格详情链接 /course/coursetime/ — 与 JwUcasParser
    //    HTML 路径 confidence 锚一致。SEP 门户页无这两特征, 不误吸。
    let ucasFrame: FrameSnapshot | null = null;
    for (const f of reachable) {
      const html: string = f.outerHTML as string;
      const lower: string = html.toLowerCase();
      if (lower.indexOf('<title>个人课表</title>') >= 0 && lower.indexOf('/course/coursetime/') >= 0) {
        if (ucasFrame === null || f.depth > ucasFrame.depth) {
          ucasFrame = f;
        }
      }
    }
    if (ucasFrame !== null) {
      return new FrameCaptureResult(
        FrameTraversalTree.withSelf(ucasFrame.parentPath, ucasFrame.frameName ?? ''),
        ucasFrame.outerHTML ?? '',
        ['ucas-personSchedule'],
        FrameCaptureStatus.OK,
        0, blocked, 0, maxDepthReached, skipped, '', allFrames,
      );
    }

    // ④ 全部可达 frame 均无锚点: 存在 blocked frame → CROSS_DOMAIN_IFRAME_BLOCKED
    if (blocked.length > 0) {
      return new FrameCaptureResult(
        null, '', [],
        FrameCaptureStatus.CROSS_DOMAIN_IFRAME_BLOCKED,
        0, blocked, 0, maxDepthReached, skipped, blocked.join('、'), allFrames,
      );
    }
    //  - 否则 WRONG_PAGE (空壳 iframe 由调用方 captureWithRetry 按重试情况升格 IFRAME_NAV_PENDING)
    const firstReachable: FrameSnapshot | null = reachable.length > 0 ? reachable[0] : null;
    return new FrameCaptureResult(
      firstReachable === null ? null : FrameTraversalTree.withSelf(firstReachable.parentPath, firstReachable.frameName ?? ''),
      firstReachable === null ? '' : (firstReachable.outerHTML ?? ''),
      [],
      FrameCaptureStatus.WRONG_PAGE,
      0, blocked, 0, maxDepthReached, skipped,
      reachable.length === 0 ? NO_FRAME_HINT : WRONG_PAGE_HINT,
      allFrames,
    );
  }

  private static selectBestCount(html: string): number {
    const courses: JwCourse[] = JwParserRegistry.selectBest(html)[0];
    return courses.length;
  }

  private static probeCourseFrames(snapshots: FrameSnapshotList, maxDepth: number, candidates: FrameCandidate[],
    parse: (html: string) => number): FrameCandidate | null {
    let probes: FrameCandidate[] = candidates.slice();
    const frames: FrameSnapshot[] = snapshots.frames;
    for (let i = 0; i < frames.length; i++) {
      const f: FrameSnapshot = frames[i];
      if (f.outerHTML === null || f.depth > maxDepth) {
        continue;
      }
      let already: boolean = false;
      for (const c of candidates) {
        if (c.snapshot === f) {
          already = true;
          break;
        }
      }
      if (already) {
        continue;
      }
      probes.push(new FrameCandidate(f, ['parsed-course-data'], i));
    }
    // Android: 非候选 frame 按 depth 降序接在候选之后 (同课数取靠前者)
    probes = probes.slice(0, candidates.length).concat(
      probes.slice(candidates.length).sort((a: FrameCandidate, b: FrameCandidate): number => b.snapshot.depth - a.snapshot.depth));
    let bestCount: number = 0;
    let bestCandidate: FrameCandidate | null = null;
    for (const c of probes) {
      let count: number = 0;
      try {
        count = parse(c.snapshot.outerHTML as string);
      } catch (t) {
        count = 0;
      }
      if (count > bestCount) {
        bestCount = count;
        bestCandidate = c;
      }
    }
    if (bestCandidate !== null) {
      bestCandidate.count = bestCount;
    }
    return bestCandidate;
  }

  /**
   * 解析驱动的候选回退: 把锚点命中升级为锚点命中且 parser 产出大于 0 课。
   * 全部 0 课为 EMPTY_SEMESTER(锚点命中过)。Android rankAll。
   */
  static rankAll(snapshots: FrameSnapshotList, maxDepth: number,
    parse: (html: string) => number): FrameCaptureResult {
    const blocked: string[] = FrameTraversalTree.findBlockedFrames(snapshots);
    const maxDepthReached: number = FrameTraversalTree.maxDepthOf(snapshots);
    const logoutFrame: FrameSnapshot | null = FrameTraversalTree.findLogoutRedirectFrame(snapshots, maxDepth);
    if (logoutFrame !== null) {
      return new FrameCaptureResult(
        FrameTraversalTree.withSelf(logoutFrame.parentPath, logoutFrame.frameName ?? ''),
        logoutFrame.outerHTML ?? '',
        [],
        FrameCaptureStatus.SESSION_EXPIRED,
        0, blocked, 0, maxDepthReached, [],
        '检测到登录页/会话过期特征(' + (logoutFrame.frameName ?? '(top)') + ' 含 logout.aspx 跳转脚本)，请重新登录后再点「导入此页」',
        [],
      );
    }
    const expired: FrameCaptureResult | null = FrameTraversalTree.sessionExpiredResult(snapshots, maxDepth);
    if (expired !== null) {
      return expired;
    }
    const candidates: FrameCandidate[] = FrameTraversalTree.rankedCandidates(snapshots, maxDepth);
    const parsed: FrameCandidate | null = FrameTraversalTree.probeCourseFrames(snapshots, maxDepth, candidates, parse);
    const bestCandidate: FrameCandidate | null = parsed;
    const bestCount: number = bestCandidate === null ? 0 : bestCandidate.count;
    const skipped: string[] = FrameTraversalTree.computeSkipped(snapshots, maxDepth, candidates.concat(bestCandidate === null ? [] : [bestCandidate]));
    const first: FrameCandidate | null = candidates.length > 0 ? candidates[0] : null;
    if (bestCandidate !== null && bestCount > 0) {
      return new FrameCaptureResult(
        FrameTraversalTree.withSelf(bestCandidate.snapshot.parentPath, bestCandidate.snapshot.frameName ?? ''),
        bestCandidate.snapshot.outerHTML as string,
        bestCandidate.anchors,
        FrameCaptureStatus.OK,
        bestCount, blocked, 0, maxDepthReached, skipped, '', [],
      );
    }
    if (first !== null) {
      return new FrameCaptureResult(
        FrameTraversalTree.withSelf(first.snapshot.parentPath, first.snapshot.frameName ?? ''),
        first.snapshot.outerHTML ?? '',
        first.anchors,
        FrameCaptureStatus.EMPTY_SEMESTER,
        0, blocked, 0, maxDepthReached, skipped,
        '已尝试 ' + candidates.length + ' 个含课表容器的 frame, 均未解析出课程',
        [],
      );
    }
    return FrameTraversalTree.selectFrame(snapshots, maxDepth, null, false);
  }
}

/** Android internal Candidate → FrameCandidate。 */
export class FrameCandidate {
  snapshot: FrameSnapshot;
  anchors: string[];
  order: number;
  /** probeCourseFrames 产出的最佳课程数 (Android 返回 Pair(candidate, count) 等价)。 */
  count: number = 0;

  constructor(snapshot: FrameSnapshot, anchors: string[], order: number) {
    this.snapshot = snapshot;
    this.anchors = anchors;
    this.order = order;
  }
}

/** Android RenderReadinessChecker object → 静态类。 */
export class RenderReadinessChecker {
  static readonly DELAYED_CONTAINER_ANCHORS: string[] = [
    'Table1Wrap', 'kbgrid_table_0', 'kblist_table', 'kbcontent', 'timetable_con',
    'el-table__body', 'kbDataTd',
  ];

  static checkResult(result: FrameCaptureResult, retryCount: number): Readiness {
    if (result.status === FrameCaptureStatus.SESSION_EXPIRED ||
      (result.status === FrameCaptureStatus.OK && result.courseCount > 0)) {
      return Readiness.READY;
    }
    if (retryCount >= 3) {
      return Readiness.GIVE_UP;
    }
    if (RenderReadinessChecker.checkBlankShell(result.html)) {
      return Readiness.DELAY;
    }
    return RenderReadinessChecker.checkHtml(result.html, retryCount);
  }

  static checkHtml(html: string, retryCount: number): Readiness {
    if (retryCount >= 3) {
      return Readiness.GIVE_UP;
    }
    if (html.trim().length === 0) {
      return Readiness.DELAY;
    }
    const lower: string = html.toLowerCase();
    let hasDelayed: boolean = false;
    for (const it of RenderReadinessChecker.DELAYED_CONTAINER_ANCHORS) {
      if (lower.indexOf(it.toLowerCase()) >= 0) {
        hasDelayed = true;
        break;
      }
    }
    if (hasDelayed) {
      const loadingText: boolean = lower.indexOf('加载中') >= 0 || lower.indexOf('loading') >= 0
        || lower.indexOf('数据加载') >= 0 || lower.indexOf('暂无数据') >= 0;
      const gridEmpty: boolean = lower.indexOf('kbgrid_table_0') >= 0 && !(lower.indexOf('kbcontent') >= 0);
      const listEmpty: boolean = lower.indexOf('kblist_table') >= 0 && !(lower.indexOf('.title ') >= 0);
      if (loadingText || gridEmpty || listEmpty) {
        return Readiness.DELAY;
      }
    }
    return Readiness.READY;
  }

  static checkBlankShell(html: string): boolean {
    const stripped: string = html.replace(new RegExp('\\s', 'g'), '');
    if (stripped.length >= 60) {
      return false;
    }
    const lower: string = html.toLowerCase();
    if (!(lower.indexOf('<html') >= 0 || lower.indexOf('<body') >= 0)) {
      return false;
    }
    if (lower.indexOf('<table') >= 0 || lower.indexOf('<div') >= 0 || lower.indexOf('<form') >= 0) {
      return false;
    }
    return true;
  }

  static delayedStatus(retryCount: number): FrameCaptureStatus {
    return retryCount >= 3 ? FrameCaptureStatus.CONTAINER_EMPTY_AFTER_DELAY : FrameCaptureStatus.OK;
  }
}

/** Android RenderReadinessChecker.Readiness enum。 */
export enum Readiness {
  READY,
  DELAY,
  GIVE_UP,
}

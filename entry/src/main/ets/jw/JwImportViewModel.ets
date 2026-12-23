/**
 * JwImportViewModel — 教务直连导入 ViewModel
 * 对齐 Android data/jw/JwImportViewModel.kt 全量(T6 判型链 / T8 Registry 分发 / T9 诊断快照)。
 *
 * ArkTS 适配说明:
 *   - Android AndroidViewModel + StateFlow → 简单 class + 监听器回调(StateFlow 等价);
 *     schoolLocation 状态与 locateSchoolCity/cancelSchoolLocation 一并对齐,
 *     迟到的定位结果按 runId 丢弃(Android Job.cancel 同语义)。
 *   - schools.json / school_cities.json 由外部传入(resourceManager 读取);
 *     Android 侧 console data-ops 覆盖层 CatalogOverrideStore.applyTo 在 ArkTS 无
 *     console 基建, 不移植(无消费者)。
 *   - importAsNewTable(Room 事务落库)由页面层 ScheduleRepository 完成
 *     (pages/imports/JwImportPage.performImport), 本层只提供 toCourseEntities;
 *     Android toCourseEntities 的 groupId 在落库事务里按全库同名课认亲分配 UUID,
 *     ArkTS 页面流依赖 ViewModel 生成的确定性 groupId(勾选界面前于落库), 保留。
 *   - JVM 单测专用静态入口(tryAllParsersForTest 系列 / isRoutable / dispatchParser)
 *     不移植 — ArkTS 测试直接调 JwParserRegistry。
 */
import { JwSchoolInfo, JwSchoolInfoConstants } from './JwSchoolInfo';
import { JwCourse, jwCourseIsValidTimeRange } from './JwCourse';
import { JwProtocol } from './JwProtocol';
import { JwParser } from './JwParser';
import { JwParserRegistry, ParserAttempt, JwParseException } from './JwParserRegistry';
import { jwErrorText } from './JwErrorText';
import { localizedText } from '../utils/LocalizedText';
import { JwParserAttempt } from './JwParseDiagnostics';
import { JwScauParser } from './JwScauParser';
import { RE_COURSE_TABLE, RE_NEW_ACTIVITY_8 } from './JwEcuplScriptParser';
import { JwNewUrpSuperParser } from './JwNewUrpSuperParser';
import { JwChaoxingShareCapture } from './JwChaoxingShareCapture';
import { SchoolCityIndex } from './SchoolCityIndex';
import { SchoolCityLocator } from './SchoolCityLocator';
import { SchoolLocationState, LOC_STATE_IDLE, LOC_STATE_LOCATING, LOC_STATE_UNAVAILABLE }
  from './SchoolLocationLookup';
import { CourseEntity } from '../model/ScheduleData';
import { common } from '@kit.AbilityKit';

// ─── ImportState(对齐 Kotlin sealed class; ArkTS 页面已消费 Parsed/Imported 扩展)───

export class IdleImportState { kind: string = 'idle'; }
export class ParsedImportState { kind: string = 'parsed'; courses: JwCourse[] = []; }
export class ImportedImportState { kind: string = 'imported'; tableId: number = 0; }
export class ErrorImportState { kind: string = 'error'; message: string = ''; }
export type ImportState = IdleImportState | ParsedImportState | ImportedImportState | ErrorImportState;

export class ImportStates {
  static idle(): IdleImportState { return new IdleImportState(); }
  static parsed(courses: JwCourse[]): ParsedImportState { const state = new ParsedImportState(); state.courses = courses; return state; }
  static imported(tableId: number): ImportedImportState { const state = new ImportedImportState(); state.tableId = tableId; return state; }
  static error(message: string): ErrorImportState { const state = new ErrorImportState(); state.message = message; return state; }
}

/** 回调类型 */
type SchoolsListener = (schools: JwSchoolInfo[]) => void;
type ImportStateListener = (state: ImportState) => void;
type SchoolLocationListener = (state: SchoolLocationState) => void;

interface SchoolJsonRecord {
  sortKey?: string; name?: string; url?: string; type?: string | null;
  status?: string; aliases?: string[]; sortKeyFull?: string;
  enableFetch?: boolean; catalogId?: string; cities?: string[];
  _source?: string;
}

/**
 * Android parseZfNewBridgeResult 的 Triple(ok, payload, kind) 载体。
 */
export interface ZfNewBridgeResult {
  ok: boolean;
  payload: string;
  kind: string;
}

// ─── T6 判型 regex(Kotlin matches() 全串匹配 → ^...$ 锚; containsMatchIn → 裸 test)───

const RE_CAS_LOGIN_PAGE: RegExp = new RegExp('^.*/cas/login.*$');
const RE_AUTHSERVER_LOGIN_PAGE: RegExp = new RegExp('^.*/authserver/login.*$');
const RE_WEBVPN_HTTP_HEX: RegExp = new RegExp('/http/[0-9a-f]+/');
const RE_XTGL_BOUNDARY: RegExp = new RegExp('^.*/xtgl(/|$).*$');
const RE_JXD_BOUNDARY: RegExp = new RegExp('^.*/jxd(/|$).*$');
const RE_THU_XK_HOST: RegExp = new RegExp('^https?://zhjwxk\\.cic\\.tsinghua\\.edu\\.cn(/.*)?$');
const RE_CQU_MY_HOST: RegExp = new RegExp('^https?://my\\.cqu\\.edu\\.cn(/.*)?$');
const RE_SWJTU_YHXT_HOST: RegExp = new RegExp('^https?://yhxt\\.swjtu\\.edu\\.cn(/.*)?$');
const RE_XJU_YJSPY_HOST: RegExp = new RegExp('^https?://yjspy\\.xju\\.edu\\.cn(/.*)?$');
const RE_IEAS21_BOUNDARY: RegExp = new RegExp('^.*/ieas2\\.1(/|$).*$');
const RE_FOR_STD_BOUNDARY: RegExp = new RegExp('^.*/for-std(/|$).*$');
const RE_XSD_BOUNDARY: RegExp = new RegExp('^.*/xsd(/|$).*$');

// ─── 模块级辅助 ───────────────────────────────────────────

/** 从字符串生成稳定的短 groupId(确定性, 同名校+同教师 → 同一 groupId)。 */
function simpleGroupId(key: string): string {
  let hash = 0;
  for (let i = 0; i < key.length; i++) {
    hash = ((hash << 5) - hash) + key.charCodeAt(i);
    hash |= 0;
  }
  const h = Math.abs(hash).toString(36);
  return h;
}

function nullIfBlank(s: string): string | null {
  return s.trim().length > 0 ? s : null;
}

/** org.json JSONObject.optBoolean(key, fallback) 等价。 */
function optBooleanLike(value: Object | undefined, fallback: boolean): boolean {
  if (typeof value === 'boolean') {
    return value as boolean;
  }
  if (typeof value === 'string') {
    return (value as string).toLowerCase() === 'true';
  }
  return fallback;
}

/** org.json JSONObject.optString(key, fallback) 等价(非字符串值 toString, 缺失回退)。 */
function optStringLike(value: Object | undefined, fallback: string): string {
  if (typeof value === 'string') {
    return value as string;
  }
  if (typeof value === 'number' || typeof value === 'boolean') {
    return String(value);
  }
  if (value !== undefined && value !== null) {
    return JSON.stringify(value);
  }
  return fallback;
}

/** Android extractTitle: indexOf 大小写不敏感截窗, 不依赖 HTML 解析器。 */
function extractTitle(html: string): string {
  const open: RegExpExecArray | null = new RegExp('<title', 'i').exec(html);
  if (open === null) {
    return '';
  }
  const start: number = open.index;
  const openEnd: number = html.indexOf('>', start);
  if (openEnd < 0) {
    return '';
  }
  const closeRel: number = html.substring(openEnd + 1).search(new RegExp('</title>', 'i'));
  if (closeRel < 0) {
    return '';
  }
  return html.substring(openEnd + 1, openEnd + 1 + closeRel).trim();
}

// ─── JwImportViewModel ────────────────────────────────────

export class JwImportViewModel {
  private _schools: JwSchoolInfo[] = [];
  private _importState: ImportState = ImportStates.idle();
  private schoolsListeners: SchoolsListener[] = [];
  private importStateListeners: ImportStateListener[] = [];
  private _schoolLocation: SchoolLocationState = { state: LOC_STATE_IDLE, city: '' };
  private schoolLocationListeners: SchoolLocationListener[] = [];
  /** Android locationJob?.cancel(): 迟到的定位结果按代数丢弃。 */
  private locationRunId: number = 0;
  private readonly context?: common.Context;
  /** 选校页的搜索词: 进登录页再返回时页面会重建, 由这里保存 */
  schoolQuery: string = '';

  constructor(context?: common.Context) {
    this.context = context;
  }

  /** 学校列表 */
  get schools(): JwSchoolInfo[] {
    return this._schools;
  }

  /** 当前导入状态 */
  get importState(): ImportState {
    return this._importState;
  }

  /** 学校定位状态(Android StateFlow schoolLocation 等价)。 */
  get schoolLocation(): SchoolLocationState {
    return this._schoolLocation;
  }

  // ─── 学校列表加载（对齐 Kotlin parseSchoolsJson + loadSchools 的城市挂接与 URL 过滤）───

  /**
   * T12: 解析 schools.json 文本为学校列表。
   * 跳过任何键以 "_" 开头的审计块(元数据不是学校条目);
   * Missing status preserves historical entries; unknown status fails closed.
   */
  static parseSchoolsJson(text: string): JwSchoolInfo[] {
    if (text.trim().length === 0) {
      return [];
    }
    const arr: SchoolJsonRecord[] = JSON.parse(text) as SchoolJsonRecord[];
    const list: JwSchoolInfo[] = [];
    for (const obj of arr) {
      // 审计块过滤 — 任何键名以 "_" 开头的对象是元数据
      let hasMetaKey: boolean = false;
      const keys: string[] = Object.keys(obj);
      for (const key of keys) {
        if (key.startsWith('_')) {
          hasMetaKey = true;
          break;
        }
      }
      if (hasMetaKey) {
        continue;
      }
      list.push({
        sortKey: obj.sortKey ?? '', name: obj.name ?? '', url: obj.url ?? '',
        type: nullIfBlank(obj.type ?? ''),
        status: JwSchoolInfoConstants.normalizeStatus(obj.status ?? ''),
        aliases: obj.aliases ?? [], sortKeyFull: obj.sortKeyFull ?? '',
        enableFetch: obj.enableFetch === true, catalogId: obj.catalogId ?? '',
        cities: []
      });
    }
    return list;
  }

  /**
   * 从 schools.json 文本内容加载学校列表(可选携带 school_cities.json 文本)。
   * 对应 Kotlin loadSchools(): 城市索引解析失败绝不阻断目录加载(catch → 空 Map);
   * 城市按学校名挂接; 只显示有 URL 的学校。ArkTS 无 CatalogOverrideStore,
   * Android 的 console data-ops 覆盖层在调用方侧缺位(架构注记)。
   */
  loadSchoolsFromJson(jsonText: string, cityJsonText: string = ''): void {
    try {
      const list: JwSchoolInfo[] = JwImportViewModel.parseSchoolsJson(jsonText);
      let cityIndex: Map<string, string[]> = new Map<string, string[]>();
      if (cityJsonText.length > 0) {
        try {
          cityIndex = SchoolCityIndex.parse(cityJsonText);
        } catch (e) {
          // Missing/bad city data must never prevent loading the import directory.
          cityIndex = new Map<string, string[]>();
        }
      }
      const withCities: JwSchoolInfo[] = [];
      for (const school of list) {
        const cities: string[] | undefined = cityIndex.get(school.name);
        const copied: JwSchoolInfo = {
          sortKey: school.sortKey, name: school.name, url: school.url, type: school.type,
          status: school.status, aliases: school.aliases, sortKeyFull: school.sortKeyFull,
          enableFetch: school.enableFetch, catalogId: school.catalogId,
          cities: cities !== undefined ? cities : []
        };
        withCities.push(copied);
      }
      const visible: JwSchoolInfo[] =
        withCities.filter((s: JwSchoolInfo): boolean => s.url.trim().length > 0);
      this._schools = visible;
      this._notifySchools();
    } catch (e) {
      const err = e as Error;
      this._importState = ImportStates.error('加载学校列表失败: '
        + (err.message !== undefined && err.message !== null ? err.message : String(e)));
      this._notifyImportState();
    }
  }

  // ─── 学校定位(对齐 Kotlin locateSchoolCity / cancelSchoolLocation)──────────

  onSchoolsChanged(listener: SchoolsListener): void {
    this.schoolsListeners.push(listener);
    // ArkUI 子组件的 aboutToAppear 可能晚于父页面的异步资源加载。
    // 立即回调当前快照，避免 listener 注册后错过 schools.json 的加载通知，
    // 导入页最终停留在“空白学校列表”。
    listener([...this._schools]);
  }

  offSchoolsChanged(listener: SchoolsListener): void {
    this.schoolsListeners = this.schoolsListeners.filter((l: SchoolsListener): boolean => l !== listener);
  }

  offSchoolLocationChanged(listener: SchoolLocationListener): void {
    this.schoolLocationListeners =
      this.schoolLocationListeners.filter((l: SchoolLocationListener): boolean => l !== listener);
  }

  onImportStateChanged(listener: ImportStateListener): void {
    this.importStateListeners.push(listener);
  }

  onSchoolLocationChanged(listener: SchoolLocationListener): void {
    this.schoolLocationListeners.push(listener);
    listener(this._schoolLocation);
  }

  private _notifySchools(): void {
    for (const l of this.schoolsListeners) {
      l(this._schools);
    }
  }

  private _notifyImportState(): void {
    for (const l of this.importStateListeners) {
      l(this._importState);
    }
  }

  private _notifySchoolLocation(): void {
    for (const l of this.schoolLocationListeners) {
      l(this._schoolLocation);
    }
  }

  locateSchoolCity(): void {
    this.locationRunId += 1;
    const runId: number = this.locationRunId;
    this._schoolLocation = { state: LOC_STATE_LOCATING, city: '' };
    this._notifySchoolLocation();
    if (this.context === undefined) {
      // Android 传 Application context; ArkTS 页面侧未接 context 时等价于定位不可用。
      this._schoolLocation = { state: LOC_STATE_UNAVAILABLE, city: '' };
      this._notifySchoolLocation();
      return;
    }
    const locator: SchoolCityLocator = new SchoolCityLocator(this.context);
    locator.locate().then((value: SchoolLocationState): void => {
      // cancelSchoolLocation 之后到达的旧代结果不覆盖(Android Job.cancel 同语义)。
      if (this.locationRunId !== runId) {
        return;
      }
      this._schoolLocation = value;
      this._notifySchoolLocation();
    }).catch((e: Error): void => {
      if (this.locationRunId !== runId) {
        return;
      }
      this._schoolLocation = { state: LOC_STATE_UNAVAILABLE, city: '' };
      this._notifySchoolLocation();
    });
  }

  cancelSchoolLocation(): void {
    this.locationRunId += 1;
    if (this._schoolLocation.state === LOC_STATE_LOCATING) {
      this._schoolLocation = { state: LOC_STATE_IDLE, city: '' };
      this._notifySchoolLocation();
    }
  }

  // ─── HTML 解析(对齐 Kotlin parseHtml / parseHtmlStatic T8 重写)──────────

  /**
   * T8: parseHtml 分发表与 tryAllParsers 候选都走 JwParserRegistry。
   * T9: 尝试快照写入 lastAttempts 与 lastDiagAttempts。
   */
  parseHtml(html: string, protocolType: string): JwCourse[] {
    // jw_home = 登记型(URL 可信、无服务端协议指纹): 与空白协议同处理,
    // 登录后按实际页面自动检测已收录协议(selectBest run-all)。
    if (JwImportViewModel.isAutoDetectProtocol(protocolType)) {
      const outcome: [JwCourse[], ParserAttempt[]] =
        JwParserRegistry.selectBest(html, null);
      this.lastAttempts = outcome[1];
      this.lastDiagAttempts = JwImportViewModel.toDiagAttempts(outcome[1]);
      return outcome[0];
    }
    const outcome: [JwCourse[], ParserAttempt[]] =
      JwImportViewModel.parseHtmlStatic(html, protocolType);
    this.lastAttempts = outcome[1];
    this.lastDiagAttempts = JwImportViewModel.toDiagAttempts(outcome[1]);
    return outcome[0];
  }

  /**
   * T9: 最近一次 parseHtml 的尝试快照(诊断分类消费)。
   */
  lastDiagAttempts: JwParserAttempt[] = [];

  /**
   * 最近一次 parseHtml 的尝试快照(诊断分类消费)。
   */
  lastAttempts: ParserAttempt[] = [];

  /** Check registration without constructing a parser (aligned with JwParserRegistry.supports). */
  supportsProtocol(type: string | null): boolean {
    return JwParserRegistry.supports(type);
  }

  /** Registry.ParserAttempt → JwParseDiagnostics.JwParserAttempt(映射同 Android parseHtml)。 */
  private static toDiagAttempts(attempts: ParserAttempt[]): JwParserAttempt[] {
    const out: JwParserAttempt[] = [];
    for (const a of attempts) {
      const item: JwParserAttempt = {
        parserName: a.parserName,
        courseCount: a.courseCount,
        exception: a.exception.length > 0 ? a.exception : null
      };
      out.push(item);
    }
    return out;
  }

  /**
   * T8 核心: 显式分发的纯函数形式(不依赖页面 / 数据库)。
   * SCAU 与 ECUPL_SCRIPT 的目录登记纠偏分支先于 parserFor;
   * 已知 type 不在 FACTORIES 表 → JwParseException 包装给 T9 分类。
   */
  static parseHtmlStatic(html: string, protocolType: string): [JwCourse[], ParserAttempt[]] {
    // Older SCAU directory entries declare QZ, and their legacy URL may detect ZF.
    // Only a fully parsed pinned Element UI course-table shape can override them.
    if ((protocolType === JwProtocol.TYPE_QZ || protocolType === JwProtocol.TYPE_ZF
      || protocolType === JwProtocol.TYPE_ZF_1)
      && html.includes('el-table__body-wrapper') && html.includes('el-table__body')) {
      const scau: JwScauParser = new JwScauParser(html);
      if (scau.parseElementUiStrategy().length > 0) {
        return JwImportViewModel.parseHtmlStatic(html, JwProtocol.TYPE_SCAU);
      }
    }
    if (protocolType === JwProtocol.TYPE_CLASSIC_EAMS
      && RE_COURSE_TABLE.test(html)
      && RE_NEW_ACTIVITY_8.test(html)
      && html.includes('addActivityByTime(')) {
      return JwImportViewModel.parseHtmlStatic(html, JwProtocol.TYPE_ECUPL_SCRIPT);
    }
    let parser: JwParser;
    try {
      parser = JwParserRegistry.parserFor(protocolType, html);
    } catch (e) {
      // 已知 type 不在 FACTORIES 表: 包装 JwParseException 给 T9 分类
      const unknown: ParserAttempt = new ParserAttempt('<none>', protocolType, 0, 0, [], 'Error');
      throw new JwParseException(jwErrorText('协议 ' + protocolType + ' 暂不支持'), [unknown]);
    }
    try {
      const r: JwCourse[] = parser.generateCourseList();
      const attempt: ParserAttempt = new ParserAttempt(JwParserRegistry.nameForDiag(parser), protocolType,
        r.length, parser.confidence(), parser.matchedFeatures(), '');
      return [r, [attempt]];
    } catch (e) {
      if (e instanceof JwParseException) {
        // JwQzParser 找不到 #kbtable 的情况 — attempts 已带 NO_TABLE_CONTAINER_MARKER, 直接冒泡
        throw e as JwParseException;
      }
      const err: Error = e as Error;
      const detail: string = (err.message !== undefined && err.message !== null
        ? err.message : 'null').slice(0, 60);
      const attempt: ParserAttempt = new ParserAttempt(JwParserRegistry.nameForDiag(parser), protocolType,
        0, parser.confidence(), parser.matchedFeatures(), 'Error: ' + detail);
      throw new JwParseException(jwErrorText('parser 解析异常: Error: ' + detail), [attempt]);
    }
  }

  // ─── 协议检测(对齐 Kotlin detectProtocolFromUrl / detectProtocolFromHtml / detectProtocol)───

  /**
   * 从 URL 自动检测教务协议类型(T6: 大小写归一 + 空值保护)。
   */
  detectProtocolFromUrl(url: string): string | null {
    if (url.trim().length === 0) {
      return null;
    }
    return JwImportViewModel.detectProtocolFromUrlImpl(url.toLowerCase());
  }

  /**
   * T6: HTML 页面级协议识别(WebView 抓到的完整 HTML, 已由 T7 合并 iframe/frame)。
   */
  detectProtocolFromHtml(html: string): string | null {
    return JwImportViewModel.detectProtocolFromHtmlImpl(html);
  }

  /**
   * T6: URL + HTML 组合判型。URL 层命中(任何置信度)直接返回; 否则 HTML 层; 否则 null。
   */
  detectProtocol(html: string, url: string | null = null): string | null {
    if (url !== null && url.trim().length > 0) {
      const hit: string | null =
        JwImportViewModel.detectProtocolFromUrlImpl(url.toLowerCase());
      if (hit !== null) {
        return hit;
      }
    }
    return JwImportViewModel.detectProtocolFromHtmlImpl(html);
  }

  /**
   * 空白协议与 jw_home 登记型走同一条自动检测通路(run-all selectBest)。
   */
  static isAutoDetectProtocol(protocolType: string): boolean {
    return protocolType.trim().length === 0 || protocolType.trim() === JwProtocol.TYPE_JW_HOME;
  }

  /**
   * T6 ①: URL 高置信有序判型链。小写化后的 URL 进来。逐分支对齐 Android 原文。
   */
  static detectProtocolFromUrlImpl(u: string): string | null {
    if (JwChaoxingShareCapture.isShareUrl(u)) {
      return JwProtocol.TYPE_CHAOXING_SHARE;
    }
    // ⓪ CAS / authserver 统一身份认证网关页: 只是一跳中转, 不当任何协议指纹。
    //    service= 参数里常带 jwglxt 等业务路径, 不与业务锚点同判(fp.cas-gateway)。
    if (RE_CAS_LOGIN_PAGE.test(u) || RE_AUTHSERVER_LOGIN_PAGE.test(u)
      || u.includes('/cas/login') || u.includes('/authserver/login')) {
      return null;
    }
    // WebVPN 路径重写形态(/webvpn/<host>/、/http/<hex>/、hex-host.webvpn.):
    // host 段不可见, host 级与弱路径锚点在重写下不可靠 → 跳过对应分支
    if (u.includes('/webvpn/') || RE_WEBVPN_HTTP_HEX.test(u) || u.includes('.webvpn.')) {
      // NBCC Q2 直链形态: courseTableForStd 路径锚是 classic EAMS 唯一幸存信号。
      if (u.includes('coursetableforstd')) {
        return JwProtocol.TYPE_CLASSIC_EAMS;
      }
      if (u.includes('jw.nuit.edu.cn')) {
        return JwProtocol.TYPE_NUIT;
      }
      if (u.includes('i.kust.edu.cn') || u.includes('kust.edu.cn') || u.includes('kmust.edu.cn')) {
        return JwProtocol.TYPE_KUST;
      }
      if (u.includes('/jwapp/')) {
        return JwProtocol.TYPE_WISEDU;
      }
      if (u.includes('jwglxt') || RE_XTGL_BOUNDARY.test(u) || u.includes('/kbcx/')
        || u.includes('xskbcx_cx') || u.includes('/jwtottxuxsysb/')) {
        return JwProtocol.TYPE_ZF_NEW;
      }
      if (u.includes('default2.aspx') || u.includes('xskbcx.aspx')) {
        return JwProtocol.TYPE_ZF;
      }
      if (u.includes('/jsxsd/') || RE_JXD_BOUNDARY.test(u) || u.includes('logon.do')
        || u.includes('verifycode.servlet')) {
        return JwProtocol.TYPE_QZ;
      }
      // 超星泛雅按校租户域: /http/<hex>/ 重写后原 host 以明文留在 path, 子串锚仍可靠。
      if (u.includes('.jw.chaoxing.com') || u.includes('.fanya.chaoxing.com')) {
        return JwProtocol.TYPE_CHAOXING;
      }
      if (u.includes('xkaction.do') || u.includes('actiontype=6')) {
        return JwProtocol.TYPE_URP;
      }
      if (u.includes('thissemestercurriculum') || u.includes('courseselect')
        || u.includes('ajaxstudentschedule')) {
        return JwProtocol.TYPE_URP_NEW;
      }
      return null;
    }
    // ① WISEDU — 金智 jwapp 微应用, URL 唯一锚点, 优先级最高
    if (u.includes('jw.nuit.edu.cn')) {
      return JwProtocol.TYPE_NUIT;
    }
    if (u.includes('i.kust.edu.cn') || u.includes('kust.edu.cn') || u.includes('kmust.edu.cn')) {
      return JwProtocol.TYPE_KUST;
    }
    // ①a2 BUAA 新本研教务 byxt.buaa.edu.cn — 金智 jwapp homeapp 族, 复用 NEU parser;
    //    必须先于通用 /jwapp/ 分支(否则被吸进 TYPE_WISEDU 必空课表)。
    if (u.includes('byxt.buaa.edu.cn')) {
      return JwProtocol.TYPE_NEU;
    }
    // 清华选课系统独立主机; 仅业务域判型, oauth 门户页仍走上方网关守卫。
    if (RE_THU_XK_HOST.test(u)) {
      return JwProtocol.TYPE_THU;
    }
    if (u.includes('/jwapp/')) {
      return JwProtocol.TYPE_WISEDU;
    }
    // ①a classic EAMS — server-rendered course table entry points.
    if (u.includes('coursetableforstd') || u.includes('/edu/lesson/std/timetable')) {
      return JwProtocol.TYPE_CLASSIC_EAMS;
    }
    // ①b EAMS5 — supwisdom 平台(issue #25): host 三件套 + 路径级 /eams5-student/ + /for-std/。
    if (u.includes('jxglstu') || u.includes('/eams5-student') || u.includes('/for-std/')
      || RE_FOR_STD_BOUNDARY.test(u) || u.includes('jw.ahu.edu.cn')
      || u.includes('jwxt.cumtb.edu.cn')) {
      return JwProtocol.TYPE_EAMS5;
    }
    // ①b CQU — 重庆大学统一门户(host 锚点; 自建 REST, 非 jwapp)
    if (RE_CQU_MY_HOST.test(u)) {
      return JwProtocol.TYPE_CQU;
    }
    // ①c YETHAN — 西南交通大学逐专平台(host 唯一锚点, 自建 JSON API)
    if (RE_SWJTU_YHXT_HOST.test(u)) {
      return JwProtocol.TYPE_YETHAN;
    }
    // ①d XJU_POST — 新疆大学研究生培养管理信息系统(yjspy 子域专属)
    if (RE_XJU_YJSPY_HOST.test(u)) {
      return JwProtocol.TYPE_XJU_POST;
    }
    if (u.includes('xkgo.ucas.ac.cn') && u.includes('/course/personschedule')) {
      return JwProtocol.TYPE_UCAS;
    }
    // ②b QZ_IEAS — 必须先于通用 /kbcx/ 规则
    if (u.includes('/ieas2.1') || RE_IEAS21_BOUNDARY.test(u) || u.includes('jwxt.buaa.edu.cn')
      || u.includes('jwxt-7001.e2.buaa.edu.cn')) {
      return JwProtocol.TYPE_QZ_IEAS;
    }
    // ② ZF_NEW — 新版正方 jwglxt 全系锚点
    if (u.includes('jwglxt') || RE_XTGL_BOUNDARY.test(u) || u.includes('/kbcx/')
      || u.includes('xskbcx_cx') || u.includes('/jwtottxuxsysb/')) {
      return JwProtocol.TYPE_ZF_NEW;
    }
    // ③ ZF — 老版正方 default2.aspx / xskbcx.aspx
    if (u.includes('default2.aspx') || u.includes('xskbcx.aspx')) {
      return JwProtocol.TYPE_ZF;
    }
    // ④ QZ — 强智入口四件套(B2: 替代裸 qz)
    if (u.includes('/jsxsd/') || RE_JXD_BOUNDARY.test(u) || u.includes('logon.do')
      || u.includes('verifycode.servlet')) {
      return JwProtocol.TYPE_QZ;
    }
    // ⑤ URP — 老 URP TeachRA / displayTag, 精确锚点 xkAction.do(B3)
    if (u.includes('xkaction.do') || u.includes('actiontype=6')) {
      return JwProtocol.TYPE_URP;
    }
    // ⑥ URP_NEW — 课表接口入口(URL 层高置信)
    if (u.includes('thissemestercurriculum') || u.includes('courseselect')
      || u.includes('ajaxstudentschedule')) {
      return JwProtocol.TYPE_URP_NEW;
    }
    // ⑦ CF — 青果/乘方教务 URL 精确锚点
    if (u.includes('/xsgrkbcx') || u.includes('/new/xskb') || u.includes('jxfw.gdut')
      || u.includes('zhjw.smu') || u.includes('jxgl.wyu') || u.includes('jw.hbmu')) {
      return JwProtocol.TYPE_CF;
    }
    // ⑦a CF_NEW — 新青果 NTSS (FullCalendar 形态): /new/student/xsgrkb 唯一路径锚点
    if (u.includes('/new/student/xsgrkb')) {
      return JwProtocol.TYPE_CF_NEW;
    }
    // ⑦b CHAOXING — 超星综合教务(xsd path / 租户域, 带前导点防裸域误命中)
    if (RE_XSD_BOUNDARY.test(u) || u.includes('/xsd/pkgl/') || u.includes('querykbforgrdb')
      || u.includes('sdpkkblist') || u.includes('.jw.chaoxing.com')
      || u.includes('.fanya.chaoxing.com')) {
      return JwProtocol.TYPE_CHAOXING;
    }
    // ⑧ PKU — 北大 IAAA / elective
    if (u.includes('elective.pku') || u.includes('iaaa.pku')) {
      return JwProtocol.TYPE_PKU;
    }
    // ⑨ BNUZ — 北师珠 es.bnuz
    if (u.includes('es.bnuz')) {
      return JwProtocol.TYPE_BNUZ;
    }
    // ⑩ HNUST — 湖南科大 kdjw / xxjw(2026 起教务迁 .edu.cn 域, host 前缀不变)
    if (u.includes('kdjw.hnust') || u.includes('xxjw.hnust') || u.includes('jwgl.nepu')) {
      return JwProtocol.TYPE_HNUST;
    }
    // ⑪ 兜底 null — 触发 HTML 二次判定
    return null;
  }

  /**
   * T6 ②: HTML 页面级判型。大写原文传入, 内部一次性 lowercase。
   * CAS / authserver 网关页不设指纹(返回 null 走兜底)。
   */
  static detectProtocolFromHtmlImpl(html: string): string | null {
    if (html.trim().length === 0) {
      return null;
    }
    const lower: string = html.toLowerCase();
    const title: string = extractTitle(html);
    // ⓪ BNUZ 必须先于 ZF 判: 北师珠页同含 __VIEWSTATE/CheckCode.aspx,
    //    唯一次级锚点是 form action="default.aspx"(老正方是 default2.aspx)。
    if (((lower.includes('es.bnuz') || lower.includes('action="default.aspx"'))
      && !lower.includes('default2.aspx'))
      || title.includes('北师大珠海') || title.includes('珠海分校')) {
      return JwProtocol.TYPE_BNUZ;
    }
    // ① ZF_NEW — zftal-ui 资源 + 教学管理信息服务平台标题
    if (lower.includes('zftal-ui-') || title.includes('教学管理信息服务平台')
      || lower.includes('login_slogin.html')
      || (title.includes('统一身份认证') && lower.includes('csrftoken'))) {
      return JwProtocol.TYPE_ZF_NEW;
    }
    // ② ZF — 老正方指纹三件套(__VIEWSTATE / GBK title / CheckCode.aspx)
    if (lower.includes('__viewstate') || lower.includes('asp.net_sessionid')
      || title.includes('欢迎使用正方教务管理系统') || title.includes('正方教务管理系统')
      || lower.includes('checkcode.aspx')) {
      return JwProtocol.TYPE_ZF;
    }
    // ③ QZ — 强智资源路径 + 版权 + title
    if (lower.includes('/framework/') || lower.includes('verifycode.servlet')
      || lower.includes('qzdatasoft.com') || title.includes('强智')
      || title.includes('教学一体化服务平台') || lower.includes('logon.do')
      || lower.includes('randomcode')) {
      return JwProtocol.TYPE_QZ;
    }
    // ④ NUIT/KUST JSON portal fingerprints
    if (lower.includes('classdateandplace')) {
      return JwProtocol.TYPE_NUIT;
    }
    if (lower.includes('queryaweekschedule') || lower.includes('resultsjsonarr')) {
      return JwProtocol.TYPE_KUST;
    }
    // ⑤ WISEDU — 业务回调路径
    if (lower.includes('/jwapp/sys/')
      || (lower.includes('authserver/login') && lower.includes('execution='))) {
      return JwProtocol.TYPE_WISEDU;
    }
    // ⑤ URP_NEW_SUPER — SM3 加密资源 + URPNova 扁平数组形态
    if (lower.includes('"skzc"') && lower.includes('"kcm"')
      && new JwNewUrpSuperParser(html).hasFlatArraySchema()) {
      return JwProtocol.TYPE_NEW_URP_SUPER;
    }
    if (lower.includes('/js/sm3/') || lower.includes('sm3web.js') || lower.includes('urpnova')
      || lower.includes('/js/login/login.js')) {
      return JwProtocol.TYPE_URP_NEW;
    }
    // ⑦a CF_NEW — 新青果 NTSS: 课表页脚本路径特征, 必须先于 ⑦ CF
    if (lower.includes('/new/student/xsgrkb') || lower.includes('getcalendarweekdatas')
      || lower.includes('ntsscalendar')) {
      return JwProtocol.TYPE_CF_NEW;
    }
    // ⑥ URP — displayTag 老 URP
    if (lower.includes('displaytag') || lower.includes('/checkcode')
      || lower.includes('/js/xkaction.js')) {
      return JwProtocol.TYPE_URP;
    }
    // ⑦ CF — 青果关键字(乘方教务/乘方科技; 课表页页脚也有, 不限 title)
    if (lower.includes('乘方教务') || lower.includes('乘方科技')
      || lower.includes('/new/validatecode')) {
      return JwProtocol.TYPE_CF;
    }
    // ⑦b CHAOXING — 超星综合教务页脚 (Powered by ChaoXing)
    if (lower.includes('powered by chaoxing') || lower.includes('超星综合教务')) {
      return JwProtocol.TYPE_CHAOXING;
    }
    // ⑧ PKU — 北大 IAAA / elective(课表页 title 含 北京大学选课系统)
    if (lower.includes('iaaa.pku.edu.cn') || lower.includes('pku.edu.cn')
      || lower.includes('北京大学选课系统')
      || (lower.includes('oauth.jsp') && lower.includes('appid'))
      || (lower.includes('syllabus') && lower.includes('elective'))) {
      return JwProtocol.TYPE_PKU;
    }
    // ⑨ BNUZ — es.bnuz host(action=default.aspx 形态已在 ⓪ 判)
    if (lower.includes('es.bnuz')) {
      return JwProtocol.TYPE_BNUZ;
    }
    // ⑩ HNUST — 湖南科大(老域 hnust.cn / 新域 .edu.cn 统一登录页 form-new-hnkjdx)
    if (lower.includes('hnust.cn') || lower.includes('hnust.edu.cn')
      || lower.includes('form-new-hnkjdx')) {
      return JwProtocol.TYPE_HNUST;
    }
    return null;
  }

  /**
   * T6 诊断 API: 命中的指纹特征列表(T9 接到导入失败错误提示)。
   */
  static detectProtocolHitFeatures(html: string): string[] {
    if (html.trim().length === 0) {
      return [];
    }
    const lower: string = html.toLowerCase();
    const title: string = extractTitle(html);
    const hits: string[] = [];
    if (lower.includes('zftal-ui-')) {
      hits.push('zftal-ui-');
    }
    if (title.includes('教学管理信息服务平台')) {
      hits.push('title:教学管理信息服务平台');
    }
    if (lower.includes('__viewstate')) {
      hits.push('__VIEWSTATE');
    }
    if (lower.includes('asp.net_sessionid')) {
      hits.push('ASP.NET_SessionId');
    }
    if (lower.includes('verifycode.servlet')) {
      hits.push('verifycode.servlet');
    }
    if (lower.includes('/framework/')) {
      hits.push('/framework/');
    }
    if (lower.includes('qzdatasoft.com')) {
      hits.push('qzdatasoft.com');
    }
    if (lower.includes('/jwapp/sys/')) {
      hits.push('/jwapp/sys/');
    }
    if (lower.includes('/js/sm3/')) {
      hits.push('/js/sm3/');
    }
    if (lower.includes('urpnova')) {
      hits.push('URPNova');
    }
    if (lower.includes('displaytag')) {
      hits.push('displaytag');
    }
    if (lower.includes('/js/xkaction.js')) {
      hits.push('/js/xkAction.js');
    }
    if (lower.includes('/checkcode')) {
      hits.push('/checkCode');
    }
    if (lower.includes('乘方教务')) {
      hits.push('乘方教务');
    }
    if (lower.includes('乘方科技')) {
      hits.push('乘方科技');
    }
    if (lower.includes('/new/student/xsgrkb')) {
      hits.push('/new/student/xsgrkb');
    }
    if (lower.includes('getcalendarweekdatas')) {
      hits.push('getCalendarWeekDatas');
    }
    if (lower.includes('ntsscalendar')) {
      hits.push('ntsscalendar');
    }
    if (lower.includes('iaaa.pku.edu.cn')) {
      hits.push('iaaa.pku.edu.cn');
    }
    if (lower.includes('pku.edu.cn')) {
      hits.push('pku.edu.cn');
    }
    if (lower.includes('北京大学选课系统')) {
      hits.push('北京大学选课系统');
    }
    if (lower.includes('es.bnuz')) {
      hits.push('es.bnuz');
    }
    if (title.includes('北师大珠海') || title.includes('珠海分校')) {
      hits.push('title:北师大珠海');
    }
    if (lower.includes('action="default.aspx"')) {
      hits.push('form action=default.aspx');
    }
    if (lower.includes('hnust.cn')) {
      hits.push('hnust.cn');
    }
    if (lower.includes('hnust.edu.cn')) {
      hits.push('hnust.edu.cn');
    }
    if (lower.includes('form-new-hnkjdx')) {
      hits.push('form-new-hnkjdx');
    }
    return hits;
  }

  /**
   * T5: 解析 ZF_NEW_FETCH_JS 的回调 raw。
   * ok=true → payload 是喂 JwNewZfParser 的源(kbList 纯 JSON 字符串);
   * ok=false → kind 属于 SESSION_EXPIRED / EMPTY_SEMESTER / FORMAT_ERROR / NOT_ON_TIMETABLE / OTHER。
   * 任何 JSON 解析异常都返回 ok=false, kind=FORMAT_ERROR(不抛)。
   */
  static parseZfNewBridgeResult(raw: string): ZfNewBridgeResult {
    try {
      const obj: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      if (optBooleanLike(obj['ok'], false)) {
        const data: string = optStringLike(obj['data'], '');
        if (optStringLike(obj['format'], '') !== 'zf_new') {
          const other: ZfNewBridgeResult = { ok: false, payload: '', kind: 'OTHER' };
          return other;
        }
        if (data.trim().length === 0) {
          const formatError: ZfNewBridgeResult =
            { ok: false, payload: '', kind: 'FORMAT_ERROR' };
          return formatError;
        }
        const good: ZfNewBridgeResult = { ok: true, payload: data, kind: '' };
        return good;
      }
      const kind: string = optStringLike(obj['kind'], 'OTHER');
      const err: string = optStringLike(obj['err'], '');
      const failure: ZfNewBridgeResult = { ok: false, payload: err, kind: kind };
      return failure;
    } catch (e) {
      const err: Error = e as Error;
      const message: string = err.message !== undefined && err.message !== null
        ? err.message : 'parse failed';
      const parseError: ZfNewBridgeResult =
        { ok: false, payload: message, kind: 'FORMAT_ERROR' };
      return parseError;
    }
  }

  // ─── JwCourse → CourseEntity 转换(对齐 Kotlin toCourseEntities)─────────

  /**
   * 把 JwCourse 列表转成 CourseEntity 列表(用于数据库落库)。
   * Android require 校验(非法即抛, 不静默钳位); ownTime/isIrregularTime/
   * startTime/endTime/credit/note 全字段对齐。
   * groupId: ArkTS 页面流(勾选界面前于落库)依赖 ViewModel 生成的确定性 groupId;
   * Android 在 importAsNewTable 落库事务里按全库同名课认亲分配 UUID。
   */
  toCourseEntities(
    courses: JwCourse[],
    tableId: number,
    defaultColor: string
  ): CourseEntity[] {
    const groupMap = new Map<string, string>();
    const output: CourseEntity[] = [];
    for (const jw of courses) {
      const startTime: string = jw.startTime === undefined ? '' : jw.startTime;
      const endTime: string = jw.endTime === undefined ? '' : jw.endTime;
      if (!(jw.day >= 1 && jw.day <= 7 && jw.startNode >= 1
        && jw.endNode >= jw.startNode && jw.startWeek >= 1
        && jw.endWeek >= jw.startWeek && jw.type >= 0 && jw.type <= 2)) {
        throw new Error(localizedText('jw_reason_course_slot', '课程的星期、节次或周次无效：' + jw.name, jw.name));
      }
      if (!((startTime.length === 0 && endTime.length === 0)
        || jwCourseIsValidTimeRange(startTime, endTime))) {
        throw new Error(localizedText('jw_reason_course_time', '课程起止时间无效：' + jw.name, jw.name));
      }
      const courseName: string =
        jw.name.trim().length === 0 ? '未命名' : jw.name;
      const teacher: string = jw.teacher;
      // ── 课程分组: 按 (courseName + teacher) 生成 groupId ─────
      const key: string = courseName + '|' + teacher;
      let gid: string | undefined = groupMap.get(key);
      if (gid === undefined) {
        gid = simpleGroupId(key);
        groupMap.set(key, gid);
      }
      const item = new CourseEntity();
      item.id = 0;
      item.groupId = gid;
      item.tableId = tableId;
      item.courseName = courseName;
      item.teacher = teacher;
      item.room = jw.room;
      item.day = jw.day;
      item.startNode = jw.startNode;
      item.step = jw.endNode - jw.startNode + 1;
      item.startWeek = jw.startWeek;
      item.endWeek = jw.endWeek;
      item.type = jw.type;
      item.color = defaultColor;
      // Android JwCourse.hasActualTime getter 等价 + toCourseEntities 全字段。
      const hasActualTime: boolean = startTime.length > 0 && endTime.length > 0;
      item.ownTime = hasActualTime;
      item.isIrregularTime = hasActualTime;
      item.startTime = startTime;
      item.endTime = endTime;
      item.credit = jw.credit === undefined ? 0 : jw.credit;
      item.note = jw.note === undefined ? '' : jw.note;
      output.push(item);
    }
    return output;
  }
}

// ─── 课程实体接口（对齐 Kotlin CourseEntity）─────────────────

/** 课程实体（供数据库使用） */
export class JwCourseEntity {
  id: number = 0; groupId: string = ''; tableId: number = 0; courseName: string = ''; teacher: string = ''; room: string = ''; day: number = 1; startNode: number = 1; step: number = 1; startWeek: number = 1; endWeek: number = 1; type: number = 0; color: string = '';
}

/**
 * JwImportViewModel — 教务直连导入 ViewModel
 * 完整对齐 Kotlin 原版 JwImportViewModel 所有函数
 *
 * ArkTS 适配说明：
 *   - 原版使用 AndroidViewModel + Room + Coroutines + StateFlow
 *   - ArkTS 版使用简单 class + 回调模式替代 StateFlow
 *   - schools.json 由外部传入（resourceManager 读取）
 *   - 数据库操作由调用方自行处理
 */
import { JwSchoolInfo, JwSchoolInfoConstants } from './JwSchoolInfo';
import { JwCourse } from './JwCourse';
import { JwParser } from './JwParser';
import { JwProtocol } from './JwProtocol';
import { JwQzParser } from './JwQzParser';
import { CourseEntity } from '../model/ScheduleData';
import { JwQzCrazyParser } from './JwQzCrazyParser';
import { JwNewUrpParser } from './JwNewUrpParser';
import { JwNewZfParser } from './JwNewZfParser';
import { JwUrpParser } from './JwUrpParser';
import { JwWiseduParser } from './JwWiseduParser';

// ─── ImportState 枚举（对齐 Kotlin sealed class ImportState）───────────────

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

interface SchoolJsonRecord {
  sortKey?: string; name?: string; url?: string; type?: string | null;
  status?: string; aliases?: string[]; sortKeyFull?: string;
  enableFetch?: boolean; catalogId?: string; cities?: string[];
  _source?: string;
}

// ─── JwImportViewModel ────────────────────────────────────

export class JwImportViewModel {
  private _schools: JwSchoolInfo[] = [];
  private _importState: ImportState = ImportStates.idle();
  private schoolsListeners: SchoolsListener[] = [];
  private importStateListeners: ImportStateListener[] = [];

  /** 学校列表 */
  get schools(): JwSchoolInfo[] {
    return this._schools;
  }

  /** 当前导入状态 */
  get importState(): ImportState {
    return this._importState;
  }

  // ─── 学校列表加载（对齐 Kotlin loadSchools + parseSchoolsJson）───────────

  /**
   * 从 schools.json 文本内容加载学校列表
   * 对应 Kotlin loadSchools() + parseSchoolsJson()
   */
  loadSchoolsFromJson(jsonText: string): void {
    try {
      const arr: SchoolJsonRecord[] = JSON.parse(jsonText) as SchoolJsonRecord[];
      const list: JwSchoolInfo[] = [];
      for (const obj of arr) {
        if (obj._source !== undefined) {
          continue;
        }
        list.push({
          sortKey: obj.sortKey ?? '', name: obj.name ?? '', url: obj.url ?? '',
          type: nullIfBlank(obj.type ?? ''),
          status: JwSchoolInfoConstants.normalizeStatus(obj.status ?? ''),
          aliases: obj.aliases ?? [], sortKeyFull: obj.sortKeyFull ?? '',
          enableFetch: obj.enableFetch === true, catalogId: obj.catalogId ?? '',
          cities: obj.cities ?? []
        });
      }
      this._schools = list;
      this._notifySchools();
    } catch (e) {
      console.error('JwImportViewModel: loadSchools failed', e);
      this._importState = ImportStates.error('加载学校列表失败: ' + String(e));
      this._notifyImportState();
    }
  }

  // ─── 监听器管理 ────────────────────────────────────────

  onSchoolsChanged(listener: SchoolsListener): void {
    this.schoolsListeners.push(listener);
    // ArkUI 子组件的 aboutToAppear 可能晚于父页面的异步资源加载。
    // 立即回调当前快照，避免 listener 注册后错过 schools.json 的加载通知，
    // 导入页最终停留在“空白学校列表”。
    listener([...this._schools]);
  }

  onImportStateChanged(listener: ImportStateListener): void {
    this.importStateListeners.push(listener);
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

  // ─── HTML 解析（对齐 Kotlin parseHtml）─────────────────────────

  /**
   * 解析 HTML 源码，返回课程列表（不入库）
   * 对应 Kotlin parseHtml()
   */
  parseHtml(html: string, protocolType: string): JwCourse[] {
    const trimmed = protocolType.trim();
    if (trimmed.length === 0) {
      // 未知协议（URL 直接登录）：尝试所有 parser，取课程数最多的结果
      return tryAllParsers(html);
    }
    const parser = createParser(html, trimmed);
    return parser.generateCourseList();
  }

  /** Check registration without constructing a parser (aligned with JwParserRegistry.supports). */
  supportsProtocol(type: string | null): boolean {
    if (type === null || type.trim().length === 0) {
      return false;
    }
    switch (type.trim()) {
      case JwProtocol.TYPE_QZ:
      case JwProtocol.TYPE_QZ_OLD:
      case JwProtocol.TYPE_QZ_BR:
      case JwProtocol.TYPE_QZ_WITH_NODE:
      case JwProtocol.TYPE_QZ_CRAZY:
      case JwProtocol.TYPE_URP:
      case JwProtocol.TYPE_URP_NEW:
      case JwProtocol.TYPE_WISEDU:
      case JwProtocol.TYPE_ZF:
      case JwProtocol.TYPE_ZF_NEW:
      case JwProtocol.TYPE_ZF_1:
        return true;
      default:
        return false;
    }
  }

  // ─── 协议检测（对齐 Kotlin detectProtocolFromUrl）────────────────────

  /**
   * 从 URL 自动检测教务协议类型
   * 对应 Kotlin detectProtocolFromUrl()
   */
  detectProtocolFromUrl(url: string): string | null {
    const u = url.toLowerCase();
    if (u.includes('jwapp/sys/') || u.includes('/jwapp/')) {
      return JwProtocol.TYPE_WISEDU;
    }
    if (u.includes('jwglxt') || u.includes('/xtgl/')) {
      return JwProtocol.TYPE_ZF_NEW;
    }
    if (u.includes('/jwtottxuxsysb/')) {
      return JwProtocol.TYPE_ZF_NEW;
    }
    if (u.includes('qz') || u.includes('strongdesk')) {
      return JwProtocol.TYPE_QZ;
    }
    if (u.includes('urp')) {
      return JwProtocol.TYPE_URP_NEW;
    }
    return null;
  }

  // ─── JwCourse → CourseEntity 转换（对齐 Kotlin toCourseEntities + groupByCourseName）─────────

  /**
   * 把 JwCourse 列表转成 CourseEntity 列表（用于数据库落库）
   * 对应 Kotlin toCourseEntities()
   *
   * 原版逻辑：同一门课（相同课程名+教师）的所有节次共享同一个 groupId，
   * 保证编辑/删除时可以整组操作。
   *
   * 返回的对象结构与 CourseEntity 接口一致，由调用方入库。
   */
  toCourseEntities(
    courses: JwCourse[],
    tableId: number,
    defaultColor: string
  ): CourseEntity[] {
      // ── 课程分组：按 (courseName + teacher) 生成 groupId ─────
      const groupMap = new Map<string, string>();
      const getGroupId = (name: string, teacher: string): string => {
        const key = `${name}|${teacher}`;
        let gid = groupMap.get(key);
        if (!gid) {
          // 用 key 的简单 hash 加上时间戳生成确定性 groupId
          gid = simpleGroupId(key);
          groupMap.set(key, gid);
        }
        return gid;
      };

      const output: CourseEntity[] = [];
      for (const jw of courses) {
        const courseName = (jw.name || '').trim().length > 0 ? jw.name.trim() : '未命名';
        const teacher = jw.teacher || '';
        const groupId = getGroupId(courseName, teacher);
        const step = Math.max(jw.endNode - jw.startNode + 1, 1);
        const item = new CourseEntity();
        item.id = 0;
        item.groupId = groupId;
        item.tableId = tableId;
        item.courseName = courseName;
        item.teacher = teacher;
        item.room = jw.room || '';
        item.day = clamp(jw.day, 1, 7);
        item.startNode = Math.max(jw.startNode, 1);
        item.step = step;
        item.startWeek = Math.max(jw.startWeek, 1);
        item.endWeek = Math.max(jw.endWeek, jw.startWeek);
        item.type = jw.type;
        item.color = defaultColor;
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

// ─── Parser 工厂（对齐 Kotlin parseHtml 中的 when 分支）─────────────────

function createParser(html: string, protocolType: string): JwParser {
  switch (protocolType) {
    case JwProtocol.TYPE_QZ:
    case JwProtocol.TYPE_QZ_OLD:
    case JwProtocol.TYPE_QZ_BR:
    case JwProtocol.TYPE_QZ_WITH_NODE:
      return new JwQzParser(html);
    case JwProtocol.TYPE_QZ_CRAZY:
      return new JwQzCrazyParser(html);
    case JwProtocol.TYPE_URP:
      return new JwUrpParser(html);
    case JwProtocol.TYPE_URP_NEW:
      return new JwNewUrpParser(html);
    case JwProtocol.TYPE_WISEDU:
      return new JwWiseduParser(html);
    case JwProtocol.TYPE_ZF:
    case JwProtocol.TYPE_ZF_NEW:
    case JwProtocol.TYPE_ZF_1:
      return new JwNewZfParser(html);
    default:
      throw new Error('协议 ' + protocolType + ' 暂不支持');
  }
}

/** 未知协议时，尝试所有 parser，取课程数最多的结果（对齐 Kotlin tryAllParsers） */
function tryAllParsers(html: string): JwCourse[] {
  const candidates: JwParser[] = [
    new JwWiseduParser(html),
    new JwNewUrpParser(html),
    new JwNewZfParser(html),
    new JwQzParser(html),
    new JwQzCrazyParser(html),
    new JwUrpParser(html)
  ];
  let best: JwCourse[] = [];
  for (const p of candidates) {
    try {
      const r = p.generateCourseList();
      if (r.length > best.length) {
        best = r;
      }
    } catch (e) {
      console.error('JwImportViewModel: parser failed, trying next', e);
    }
  }
  return best;
}

// ─── 辅助函数 ─────────────────────────────────────────────

/** 从字符串生成稳定的短 groupId（确定性，同名校+同教师 → 同一 groupId） */
function simpleGroupId(key: string): string {
  let hash = 0;
  for (let i = 0; i < key.length; i++) {
    hash = ((hash << 5) - hash) + key.charCodeAt(i);
    hash |= 0; // 转 32bit 整数
  }
  // 取绝对值作纯确定性 hash 字符串
  const h = Math.abs(hash).toString(36);
  return h;
}
function nullIfBlank(s: string): string | null {
  return s.trim().length > 0 ? s : null;
}

function clamp(n: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, n));
}
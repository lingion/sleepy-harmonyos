import { JwSchoolInfo, isSchoolUnverified, schoolCanImport, createJwSchoolInfo }
  from './JwSchoolInfo';
import { JwParserRegistry } from './JwParserRegistry';
import { JwCourse, jwCourseIsValidTimeRange } from './JwCourse';
import { JwShsmuCaptureCalendar } from './JwShsmuCaptureCalendar';
import { JwSgSourceMetadata } from './JwSgSourceMetadata';
import { CalendarDate, jsonHas, jsonIsNull, jsonOptString, jsonString, jsonOptText,
  parseJsonOrNull, asJsonObject, asJsonArray, jsonOptObject, jsonOptArray }
  from './JwParserSupport';

/**
 * 对应 Android data/jw/JwImportDraft.kt — 教务导入确认流程的可续做草稿。
 * 刻意独立于持久化与 UI 生命周期, 未来的页面/持久化适配器可直接消费。
 *
 * ArkTS 无 data class 计算属性: requiresSchoolConfirmation 以独立函数导出,
 * 字段结构与其余语义逐字段对齐 Android。
 */

/** Android enum class JwImportDraftPhase → 字符串常量 + 联合类型。 */
export const DRAFT_PHASE_WEBVIEW_LOGIN: string = 'WEBVIEW_LOGIN';
export const DRAFT_PHASE_CONFIGURE_CONFIRM: string = 'CONFIGURE_CONFIRM';
export type JwImportDraftPhase = string;

/** 导入页写库成功后置位, 打开草稿的添加页据此关闭。 */
export const STORAGE_KEY_JW_IMPORT_WRITTEN: string = 'jwImportWritten';

/** Android data class JwImportDraftPeriod。 */
export interface JwImportDraftPeriod {
  node: number;
  start: string;
  end: string;
}

/** Android data class JwImportDraftSnapshot (字段名与 Android 逐一对应)。 */
export interface JwImportDraftSnapshot {
  school: JwSchoolInfo;
  courses: JwCourse[];
  periods: JwImportDraftPeriod[];
  termStartDate: string;
  tableName: string;
  /** Serialized SmartPeriodConfig; kept opaque to avoid coupling this contract to UI/entity classes. */
  smartConfigJson: string;
  phase: JwImportDraftPhase;
  /** Explicit semester length, including weeks without courses; zero means unknown. */
  termWeekCount: number;
  /** Original calendar used to turn single-date SHSMU lessons into course weeks. */
  datedCourseOrigin: string;
  importSourceJson: string;
  /** May be set before any courses have been captured; revalidate against the current manifest. */
  selectedSgAdapterId: string;
  /** Raw editable semester text; null means a legacy draft without editor state. */
  termWeekText: string | null;
  /** Optional source-provided date-aware timetable combination. */
  comboScheduleJson: string;
  /** 导入目标课表; 0 表示新建课表。 */
  targetTableId: number;
}

/** LocalDate.toString() 形态的 "YYYY-MM-DD"。 */
function formatCalendarDate(date: CalendarDate): string {
  const year: string = String(date.year).padStart(4, '0');
  const month: string = String(date.month).padStart(2, '0');
  const day: string = String(date.day).padStart(2, '0');
  return year + '-' + month + '-' + day;
}

/** Reopening a login draft never skips the school admission confirmation. */
export function requiresSchoolConfirmation(snapshot: JwImportDraftSnapshot): boolean {
  return snapshot.phase === DRAFT_PHASE_WEBVIEW_LOGIN
    && (!schoolCanImport(snapshot.school, JwParserRegistry.supports(snapshot.school.type))
      || isSchoolUnverified(snapshot.school));
}

/** org.json optBoolean 同构: boolean 直取, 字符串按 Boolean.parseBoolean 语义。 */
function optBooleanOf(obj: Record<string, Object>, key: string, fallback: boolean): boolean {
  const value: Object = obj[key];
  if (value === undefined || value === null) {
    return fallback;
  }
  if (typeof value === 'boolean') {
    return value as boolean;
  }
  if (typeof value === 'string') {
    return (value as string).toLowerCase() === 'true';
  }
  return fallback;
}

/** org.json optDouble 同构: 数字直取, 数字字符串 parseFloat, 其余回退。 */
function optDoubleOf(obj: Record<string, Object>, key: string, fallback: number): number {
  const value: Object = obj[key];
  if (typeof value === 'number') {
    return value as number;
  }
  if (typeof value === 'string') {
    const parsed: number = parseFloat(value as string);
    return isNaN(parsed) ? fallback : parsed;
  }
  return fallback;
}

/** org.json optInt 同构: 数字直取, 整数字符串解析, 其余回退。 */
function optIntOf(obj: Record<string, Object>, key: string, fallback: number): number {
  const value: Object = obj[key];
  if (typeof value === 'number') {
    const n: number = value as number;
    return Number.isInteger(n) ? n : fallback;
  }
  if (typeof value === 'string') {
    const parsed: number = parseInt(value as string, 10);
    return isNaN(parsed) ? fallback : parsed;
  }
  return fallback;
}

/** Kotlin String.toIntOrNull 严格形态: 全串十进制整数才可解析。 */
function strictIntOrNull(text: string): number | null {
  const re: RegExp = new RegExp('^[0-9]+$');
  if (!re.test(text)) {
    return null;
  }
  const parsed: number = Number(text);
  return isNaN(parsed) ? null : parsed;
}

/** Versioned JSON boundary for JwImportDraftSnapshot。 */
export class JwImportDraftCodec {
  static readonly SCHEMA_VERSION: number = 1;
  private static readonly SCHOOL_SOURCE_SCHEMA_VERSION: number = 1;

  private constructor() {
  }

  static toJson(snapshot: JwImportDraftSnapshot): string {
    const root: Record<string, Object> = {};
    root['schemaVersion'] = JwImportDraftCodec.SCHEMA_VERSION;
    root['phase'] = snapshot.phase;
    root['school'] = JwImportDraftCodec.schoolToJson(snapshot.school);
    const courseItems: Object[] = [];
    for (const course of snapshot.courses) {
      courseItems.push(JwImportDraftCodec.courseToJson(course));
    }
    root['courses'] = courseItems;
    const periodItems: Object[] = [];
    for (const period of snapshot.periods) {
      periodItems.push(JwImportDraftCodec.periodToJson(period));
    }
    root['periods'] = periodItems;
    root['termStartDate'] = snapshot.termStartDate;
    root['termWeekCount'] = snapshot.termWeekCount;
    if (snapshot.termWeekText !== null) {
      root['termWeekText'] = snapshot.termWeekText;
    }
    root['datedCourseOrigin'] = snapshot.datedCourseOrigin;
    root['tableName'] = snapshot.tableName;
    root['smartConfigJson'] = snapshot.smartConfigJson;
    root['importSourceJson'] = snapshot.importSourceJson;
    root['selectedSgAdapterId'] = snapshot.selectedSgAdapterId;
    root['comboScheduleJson'] = snapshot.comboScheduleJson;
    if (snapshot.targetTableId > 0) {
      root['targetTableId'] = snapshot.targetTableId;
    }
    return JSON.stringify(root);
  }

  /** 恢复备份后课表换了编号; 找不到对应课表时去掉目标, 按新建导入。 */
  static remapTargetTable(json: string, tableIds: Map<number, number>): string {
    try {
      const parsed: Object | null = parseJsonOrNull(json);
      if (parsed === null) {
        return json;
      }
      const root: Record<string, Object> | null = asJsonObject(parsed);
      if (root === null) {
        return json;
      }
      const target: number = optIntOf(root, 'targetTableId', 0);
      if (target <= 0) {
        return json;
      }
      const mapped: number | undefined = tableIds.get(target);
      // ArkTS 禁用 delete, 去掉键只能另建对象
      const out: Record<string, Object> = {};
      for (const key of Object.keys(root)) {
        if (key !== 'targetTableId') {
          out[key] = root[key];
        }
      }
      if (mapped !== undefined) {
        out['targetTableId'] = mapped;
      }
      return JSON.stringify(out);
    } catch (e) {
      return json;
    }
  }

  /** Returns null for an unsupported schema or any invalid/incomplete external payload. */
  static fromJson(json: string): JwImportDraftSnapshot | null {
    try {
      const parsed: Object | null = parseJsonOrNull(json);
      if (parsed === null) {
        return null;
      }
      const root: Record<string, Object> | null = asJsonObject(parsed);
      if (root === null) {
        return null;
      }
      const schemaVersion: number = optIntOf(root, 'schemaVersion', -1);
      if (schemaVersion !== JwImportDraftCodec.SCHEMA_VERSION) {
        return null;
      }
      const phaseText: string = jsonHas(root, 'phase')
        ? jsonString(root, 'phase') : DRAFT_PHASE_CONFIGURE_CONFIRM;
      let phase: string;
      if (phaseText === DRAFT_PHASE_WEBVIEW_LOGIN) {
        phase = DRAFT_PHASE_WEBVIEW_LOGIN;
      } else if (phaseText === DRAFT_PHASE_CONFIGURE_CONFIRM) {
        phase = DRAFT_PHASE_CONFIGURE_CONFIRM;
      } else {
        return null;
      }
      const schoolJson: Record<string, Object> | null = jsonOptObject(root, 'school');
      if (schoolJson === null) {
        return null;
      }
      const school: JwSchoolInfo | null = JwImportDraftCodec.schoolFromJson(schoolJson);
      if (school === null) {
        return null;
      }
      const coursesJson: Object[] | null = jsonOptArray(root, 'courses');
      if (coursesJson === null) {
        return null;
      }
      const courses: JwCourse[] = [];
      for (const item of coursesJson) {
        const courseObj: Record<string, Object> | null = asJsonObject(item);
        if (courseObj === null) {
          return null;
        }
        const course: JwCourse | null = JwImportDraftCodec.courseFromJson(courseObj);
        if (course === null) {
          return null;
        }
        courses.push(course);
      }
      const periodsJson: Object[] | null = jsonOptArray(root, 'periods');
      if (periodsJson === null) {
        return null;
      }
      const periods: JwImportDraftPeriod[] = [];
      for (const item of periodsJson) {
        const periodObj: Record<string, Object> | null = asJsonObject(item);
        if (periodObj === null) {
          return null;
        }
        const period: JwImportDraftPeriod | null = JwImportDraftCodec.periodFromJson(periodObj);
        if (period === null) {
          return null;
        }
        periods.push(period);
      }

      let termWeekCount: number = 0;
      if (jsonHas(root, 'termWeekCount')) {
        const parsed: number | null = strictIntOrNull(jsonOptText(root, 'termWeekCount'));
        if (parsed === null || parsed < 0 || parsed > 366) {
          return null;
        }
        termWeekCount = parsed;
      }
      let termWeekText: string | null = null;
      if (jsonHas(root, 'termWeekText')) {
        const value: Object = root['termWeekText'];
        if (typeof value !== 'string') {
          return null;
        }
        termWeekText = value as string;
      }
      let datedCourseOrigin: string = jsonString(root, 'datedCourseOrigin');
      if (datedCourseOrigin.length > 0) {
        const monday: CalendarDate | null = JwShsmuCaptureCalendar.monday(datedCourseOrigin);
        const mondayText: string = monday === null ? '' : formatCalendarDate(monday);
        if (mondayText !== datedCourseOrigin) {
          return null;
        }
      }
      const importSourceJson: string = jsonString(root, 'importSourceJson');
      if (importSourceJson.length > 0 && JwSgSourceMetadata.read(importSourceJson) === null) {
        return null;
      }
      const snapshot: JwImportDraftSnapshot = {
        school: school,
        courses: courses,
        periods: periods,
        termStartDate: jsonString(root, 'termStartDate'),
        tableName: jsonString(root, 'tableName'),
        smartConfigJson: jsonString(root, 'smartConfigJson'),
        phase: phase,
        termWeekCount: termWeekCount,
        termWeekText: termWeekText,
        datedCourseOrigin: datedCourseOrigin,
        importSourceJson: importSourceJson,
        selectedSgAdapterId: jsonString(root, 'selectedSgAdapterId'),
        comboScheduleJson: jsonString(root, 'comboScheduleJson'),
        targetTableId: Math.max(0, optIntOf(root, 'targetTableId', 0)),
      };
      return snapshot;
    } catch (e) {
      return null;
    }
  }

  /** Stable snapshot of the exact school entry used to create a timetable. */
  static toSchoolSourceJson(school: JwSchoolInfo): string {
    const root: Record<string, Object> = {};
    root['schemaVersion'] = JwImportDraftCodec.SCHOOL_SOURCE_SCHEMA_VERSION;
    root['sourceType'] = 'jw';
    root['school'] = JwImportDraftCodec.schoolToJson(school);
    return JSON.stringify(root);
  }

  /** Resolve a database source only when the timetable was verified by the in-app JW import flow. */
  static schoolFromSourceJson(json: string, catalog: JwSchoolInfo[],
    sourceVerified: boolean): JwSchoolInfo | null {
    if (!sourceVerified) {
      return null;
    }
    const snapshot: JwSchoolInfo | null = JwImportDraftCodec.parseSchoolSourceJson(json);
    if (snapshot === null) {
      return null;
    }
    const matches: JwSchoolInfo[] = [];
    if (snapshot.catalogId.trim().length > 0) {
      for (const entry of catalog) {
        if (entry.catalogId === snapshot.catalogId) {
          matches.push(entry);
        }
      }
    } else {
      for (const entry of catalog) {
        if (entry.sortKey === snapshot.sortKey && entry.name === snapshot.name
          && entry.url === snapshot.url && entry.type === snapshot.type) {
          matches.push(entry);
        }
      }
    }
    let catalogMatch: JwSchoolInfo | null = null;
    if (matches.length === 1) {
      const candidate: JwSchoolInfo = matches[0];
      if (schoolCanImport(candidate, JwParserRegistry.supports(candidate.type))
        && snapshot.sortKey === candidate.sortKey && snapshot.name === candidate.name
        && snapshot.type === candidate.type) {
        catalogMatch = candidate;
      }
    }
    if (catalogMatch !== null || matches.length > 0) {
      return catalogMatch;
    }
    if (snapshot.catalogId.trim().length > 0 || snapshot.sortKey.trim().length > 0) {
      return null;
    }

    // A confirmed in-app import may use a school outside the bundled directory. Keep its
    // exact URL for the next update. Backup and schedule-file imports never set sourceVerified.
    const outOfCatalogOk: boolean =
      schoolCanImport(snapshot, JwParserRegistry.supports(snapshot.type))
      && JwImportDraftCodec.isSupportedSchool(snapshot);
    return outOfCatalogOk ? snapshot : null;
  }

  /** Invalid, unsupported, or non-JW payloads cannot resolve to a directory entry. */
  private static parseSchoolSourceJson(json: string): JwSchoolInfo | null {
    try {
      const parsed: Object | null = parseJsonOrNull(json);
      if (parsed === null) {
        return null;
      }
      const root: Record<string, Object> | null = asJsonObject(parsed);
      if (root === null) {
        return null;
      }
      if (optIntOf(root, 'schemaVersion', -1) !== JwImportDraftCodec.SCHOOL_SOURCE_SCHEMA_VERSION
        || jsonString(root, 'sourceType') !== 'jw') {
        return null;
      }
      const schoolJson: Record<string, Object> | null = jsonOptObject(root, 'school');
      if (schoolJson === null) {
        return null;
      }
      const school: JwSchoolInfo | null = JwImportDraftCodec.schoolFromJson(schoolJson);
      if (school === null) {
        return null;
      }
      if (!schoolCanImport(school, JwParserRegistry.supports(school.type))) {
        return null;
      }
      return school;
    } catch (e) {
      return null;
    }
  }

  /** Android isSupported 计算属性等价。 */
  private static isSupportedSchool(school: JwSchoolInfo): boolean {
    return school.status === 'supported' || school.status === 'grad_supported';
  }

  private static schoolToJson(school: JwSchoolInfo): Record<string, Object> {
    const out: Record<string, Object> = {};
    out['sortKey'] = school.sortKey;
    out['name'] = school.name;
    out['url'] = school.url;
    out['type'] = school.type as Object;
    out['status'] = school.status;
    const aliases: Object[] = [];
    for (const alias of school.aliases) {
      aliases.push(alias);
    }
    out['aliases'] = aliases;
    out['sortKeyFull'] = school.sortKeyFull;
    out['enableFetch'] = school.enableFetch;
    out['catalogId'] = school.catalogId;
    return out;
  }

  private static schoolFromJson(json: Record<string, Object>): JwSchoolInfo | null {
    const sortKey: string = jsonString(json, 'sortKey');
    const name: string = jsonString(json, 'name');
    if (name.trim().length === 0) {
      return null;
    }
    const aliasesJson: Object[] | null = jsonOptArray(json, 'aliases');
    const aliases: string[] = [];
    if (aliasesJson !== null) {
      for (const item of aliasesJson) {
        if (typeof item !== 'string') {
          return null;
        }
        const alias: string = item as string;
        if (alias.trim().length === 0) {
          return null;
        }
        aliases.push(alias);
      }
    }
    const catalogId: string = jsonString(json, 'catalogId');
    if (sortKey.trim().length === 0 && catalogId.trim().length > 0) {
      return null;
    }
    let type: string | null = null;
    if (!jsonIsNull(json, 'type')) {
      const typeText: string = jsonOptString(json, 'type');
      type = typeText.trim().length === 0 ? null : typeText;
    }
    return createJwSchoolInfo(
      sortKey,
      name,
      jsonString(json, 'url'),
      type,
      jsonString(json, 'status'),
      aliases,
      jsonString(json, 'sortKeyFull'),
      optBooleanOf(json, 'enableFetch', false),
      catalogId,
    );
  }

  private static courseToJson(course: JwCourse): Record<string, Object> {
    const out: Record<string, Object> = {};
    out['name'] = course.name;
    out['room'] = course.room;
    out['teacher'] = course.teacher;
    out['day'] = course.day;
    out['startNode'] = course.startNode;
    out['endNode'] = course.endNode;
    out['startWeek'] = course.startWeek;
    out['endWeek'] = course.endWeek;
    out['type'] = course.type;
    const startTime: string = course.startTime === undefined ? '' : course.startTime;
    const endTime: string = course.endTime === undefined ? '' : course.endTime;
    const credit: number = course.credit === undefined ? 0 : course.credit;
    const note: string = course.note === undefined ? '' : course.note;
    out['startTime'] = startTime;
    out['endTime'] = endTime;
    out['credit'] = credit;
    out['note'] = note;
    return out;
  }

  private static courseFromJson(json: Record<string, Object>): JwCourse | null {
    const credit: number = optDoubleOf(json, 'credit', 0.0);
    const startTime: string = jsonString(json, 'startTime');
    const endTime: string = jsonString(json, 'endTime');
    const name: string = jsonString(json, 'name');
    const day: number = optIntOf(json, 'day', 0);
    const startNode: number = optIntOf(json, 'startNode', 0);
    const endNode: number = optIntOf(json, 'endNode', 0);
    const startWeek: number = optIntOf(json, 'startWeek', 0);
    const endWeek: number = optIntOf(json, 'endWeek', 0);
    const type: number = optIntOf(json, 'type', 0);
    const valid: boolean = name.trim().length > 0
      && day >= 1 && day <= 7
      && startNode >= 1 && endNode >= startNode
      && startWeek >= 1 && endWeek >= startWeek
      && type >= 0 && type <= 2
      && isFinite(credit)
      && ((startTime.length === 0 && endTime.length === 0)
        || jwCourseIsValidTimeRange(startTime, endTime));
    if (!valid) {
      return null;
    }
    const course: JwCourse = {
      name: name,
      room: jsonString(json, 'room'),
      teacher: jsonString(json, 'teacher'),
      day: day,
      startNode: startNode,
      endNode: endNode,
      startWeek: startWeek,
      endWeek: endWeek,
      type: type,
      startTime: startTime,
      endTime: endTime,
      credit: credit,
      note: jsonString(json, 'note'),
    };
    return course;
  }

  private static periodToJson(period: JwImportDraftPeriod): Record<string, Object> {
    const out: Record<string, Object> = {};
    out['node'] = period.node;
    out['start'] = period.start;
    out['end'] = period.end;
    return out;
  }

  private static periodFromJson(json: Record<string, Object>): JwImportDraftPeriod | null {
    const node: number = optIntOf(json, 'node', 0);
    const start: string = jsonString(json, 'start');
    const end: string = jsonString(json, 'end');
    // 未填完或颠倒的时间是编辑中的输入, 确认页写库前才校验
    if (node < 1) {
      return null;
    }
    const period: JwImportDraftPeriod = { node: node, start: start, end: end };
    return period;
  }
}

import { SourcePeriodRow } from './JwExplicitScheduleBounds';
import { JwProtocol } from './JwProtocol';
import { JwAhuSourcePeriods } from './JwAhuParser';
import { JwEcuplSourcePeriods } from './JwEcuplSourcePeriods';
import { JwPostgradSourcePeriods } from './JwPostgradSourcePeriods';
import { JwUndergradCSourcePeriods } from './JwUndergradCSourcePeriods';
import { JwNwpuPostSourceMetadata } from './JwNwpuPostSourceMetadata';
import { JwEcuplParser, RE_LIST_TABLE } from './JwEcuplParser';
import { JwEcuplScriptParser, EcuplPeriod } from './JwEcuplScriptParser';
import { JwSuesParser, SuesPeriod } from './JwSuesParser';
import { JwUndergradBHtmlParser } from './JwUndergradBHtmlParser';
import { SHSMU_PERIODS } from './JwUndergradClockParser';

/**
 * 对应 Android data/jw/JwSourcePeriods.kt (object)。
 * Optional source-declared period defaults for the editable import confirmation screen.
 */
export class JwSourcePeriods {
  private constructor() {
  }

  /** Keep the complete source timetable even when the current courses use fewer periods. */
  static confirmationRows(courseMaxNode: number, sourcePeriods: SourcePeriodRow[]): SourcePeriodRow[] {
    const periodMap: Map<number, SourcePeriodRow> = new Map<number, SourcePeriodRow>();
    let sourceMax: number = 0;
    for (const row of sourcePeriods) {
      periodMap.set(row.node, row);
      if (row.node > sourceMax) {
        sourceMax = row.node;
      }
    }
    const maxNode: number = courseMaxNode > sourceMax ? courseMaxNode : sourceMax;
    const out: SourcePeriodRow[] = [];
    for (let node = 1; node <= maxNode; node++) {
      const filled: SourcePeriodRow | undefined = periodMap.get(node);
      const row: SourcePeriodRow = {
        node: node,
        start: filled !== undefined ? filled.start : '',
        end: filled !== undefined ? filled.end : '',
      };
      out.push(row);
    }
    return out;
  }

  static resolve(source: string, type: string | null, schoolName: string,
    captured: SourcePeriodRow[]): SourcePeriodRow[] {
    if (captured.length > 0) {
      return captured;
    }
    const declaredType: string = type === null ? '' : type;
    if (declaredType === JwProtocol.TYPE_EAMS5 && schoolName.includes('安徽大学')) {
      return JwAhuSourcePeriods.resolve(source);
    }
    if (declaredType === JwProtocol.TYPE_ECUPL_SCRIPT || declaredType === JwProtocol.TYPE_ECUPL ||
      declaredType === JwProtocol.TYPE_ECUPL_SUPER || declaredType === JwProtocol.TYPE_CLASSIC_EAMS) {
      const annualSelected: boolean =
        (declaredType === JwProtocol.TYPE_ECUPL || declaredType === JwProtocol.TYPE_ECUPL_SUPER) &&
        new JwEcuplParser(source).hasAnnualScheduleData() &&
        RE_LIST_TABLE.test(source) &&
        JwSourcePeriods.tryGenerateEcupl(source);
      if (!annualSelected) {
        const scriptPeriods: EcuplPeriod[] = JwEcuplScriptParser.sourcePeriods(source);
        if (scriptPeriods.length > 0) {
          return JwSourcePeriods.fromEcupl(scriptPeriods);
        }
      }
    }
    if (declaredType === JwProtocol.TYPE_ECUPL || declaredType === JwProtocol.TYPE_ECUPL_SUPER) {
      // Android 此分支无条件 return (即使为空也终止后续判定)。
      return JwEcuplSourcePeriods.resolve(source);
    }
    if (declaredType === JwProtocol.TYPE_NWPU_POST) {
      return JwNwpuPostSourceMetadata.periods(source);
    }
    if (declaredType === JwProtocol.TYPE_SUES) {
      return JwSourcePeriods.fromSues(JwSuesParser.PERIODS);
    }
    if (declaredType === JwProtocol.TYPE_SHU2024) {
      return JwUndergradBHtmlParser.shuPeriods();
    }
    const undergradC: SourcePeriodRow[] = JwUndergradCSourcePeriods.resolve(declaredType);
    if (undergradC.length > 0) {
      return undergradC;
    }
    const postgrad: SourcePeriodRow[] = JwPostgradSourcePeriods.resolve(declaredType);
    if (postgrad.length > 0) {
      return postgrad;
    }
    if (declaredType === JwProtocol.TYPE_SHSMU) {
      return JwSourcePeriods.fromShsmuTable();
    }
    return JwSourcePeriods.resolveFallbackTables(declaredType, schoolName, source);
  }

  private static fromShsmuTable(): SourcePeriodRow[] {
    const out: SourcePeriodRow[] = [];
    for (let index = 0; index < SHSMU_PERIODS.length; index++) {
      const row: SourcePeriodRow = {
        node: index + 1,
        start: SHSMU_PERIODS[index][0],
        end: SHSMU_PERIODS[index][1],
      };
      out.push(row);
    }
    return out;
  }

  /** Android runCatching { generateCourseList().isNotEmpty() }.getOrDefault(false) 等价。 */
  private static tryGenerateEcupl(source: string): boolean {
    try {
      return new JwEcuplParser(source).generateCourseList().length > 0;
    } catch (e) {
      return false;
    }
  }

  private static resolveFallbackTables(declaredType: string, schoolName: string,
    source: string): SourcePeriodRow[] {
    let times: string[] = [];
    if (declaredType === JwProtocol.TYPE_WIST) {
      if (!schoolName.includes('武汉船舶职业技术学院')) {
        return [];
      }
      times = ['08:10-08:55', '09:05-09:50', '10:10-10:55', '11:05-11:50',
        '12:30-13:10', '13:20-14:00', '14:00-14:45', '14:55-15:40', '16:00-16:45',
        '16:55-17:40', '19:00-19:45', '19:55-20:40'];
    } else if (declaredType === 'qz_fspt') {
      times = ['08:40-09:20', '09:25-10:05', '10:25-11:05', '11:10-11:50',
        '14:00-14:40', '14:45-15:25', '15:45-16:25', '16:30-17:10',
        '19:00-19:40', '19:45-20:25', '20:35-21:15', '21:20-22:00'];
    } else if (declaredType === JwProtocol.TYPE_GDBH) {
      times = ['08:25-09:10', '09:20-10:05', '10:25-11:10', '11:20-12:05',
        '15:00-15:45', '15:55-16:40', '17:00-17:45', '17:55-18:40', '19:40-20:25', '20:35-21:20'];
    } else if (declaredType === JwProtocol.TYPE_FSTVC) {
      return JwSourcePeriods.resolveFstvc(schoolName, source);
    } else {
      return [];
    }
    return JwSourcePeriods.rowsFromRanges(times);
  }

  private static resolveFstvc(schoolName: string, source: string): SourcePeriodRow[] {
    if (schoolName !== '福州软件职业技术学院') {
      return [];
    }
    const classes: string[] = [];
    try {
      const rows: Object | null = JSON.parse(source) as Object | null;
      if (Array.isArray(rows)) {
        const list: Object[] = rows;
        for (const entry of list) {
          if (entry === null || typeof entry !== 'object') {
            continue;
          }
          const obj: Record<string, Object> = entry as Record<string, Object>;
          const name: Object | undefined = obj['skbjmc'];
          if (typeof name === 'string' && name.trim().length > 0) {
            classes.push(name);
          }
        }
      }
    } catch (e) {
      return [];
    }
    if (classes.length === 0) {
      return [];
    }
    // Android: classes.map { ... }.distinct() — 保序全局去重, 非相邻去重。
    const batches: boolean[] = [];
    for (const name of classes) {
      const firstBatch: boolean = JwSourcePeriods.isFirstBatchMajor(name);
      if (!batches.includes(firstBatch)) {
        batches.push(firstBatch);
      }
    }
    if (batches.length !== 1) {
      return [];
    }
    let morning: string[];
    if (batches[0]) {
      morning = ['08:25-09:10', '09:15-10:00', '10:10-10:55', '11:00-11:45'];
    } else {
      morning = ['08:45-09:30', '09:35-10:20', '10:30-11:15', '11:20-12:05'];
    }
    const rest: string[] = ['13:50-14:35', '14:40-15:25', '15:35-16:20', '16:25-17:10',
      '18:30-19:15', '19:25-20:10', '20:20-21:05', '21:15-22:00'];
    return JwSourcePeriods.rowsFromRanges(morning.concat(rest));
  }

  private static isFirstBatchMajor(name: string): boolean {
    for (const major of JwSourcePeriods.FIRST_BATCH_MAJORS) {
      if (name.includes(major)) {
        return true;
      }
    }
    return false;
  }

  private static rowsFromRanges(times: string[]): SourcePeriodRow[] {
    const out: SourcePeriodRow[] = [];
    for (let index = 0; index < times.length; index++) {
      const time: string = times[index];
      const dash: number = time.indexOf('-');
      const row: SourcePeriodRow = {
        node: index + 1,
        start: dash < 0 ? time : time.substring(0, dash),
        end: dash < 0 ? '' : time.substring(dash + 1),
      };
      out.push(row);
    }
    return out;
  }

  private static fromSues(periods: SuesPeriod[]): SourcePeriodRow[] {
    const out: SourcePeriodRow[] = [];
    for (const p of periods) {
      const row: SourcePeriodRow = { node: p.node, start: p.start, end: p.end };
      out.push(row);
    }
    return out;
  }

  private static fromEcupl(periods: EcuplPeriod[]): SourcePeriodRow[] {
    const out: SourcePeriodRow[] = [];
    for (const p of periods) {
      const row: SourcePeriodRow = { node: p.node, start: p.start, end: p.end };
      out.push(row);
    }
    return out;
  }

  private static readonly FIRST_BATCH_MAJORS: string[] = ['软件技术', '移动互联应用技术', '信息安全技术应用', '智能产品开发与应用',
    '人工智能技术应用', '建设工程管理', '建筑室内设计', '工程造价', '建筑智能化工程技术', '智能建造技术',
    '现代通信技术', '现代移动通信技术', '智能互联网络技术', '网络规划与优化技术', '大数据技术', '区块链技术应用',
    '云计算技术应用', '工业软件开发技术'];
}

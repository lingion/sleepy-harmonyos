import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { JwCourseRecord } from './JwExplicitScheduleBounds';
import { JwScriptSource } from './JwParserSupport';
import { JwClassicEamsParser } from './JwClassicEamsParser';
import { JwEcuplScriptParser, ecuplDetails, EcuplDetail } from './JwEcuplScriptParser';

/**
 * Port of the Android JwEcuplParser.kt.
 *
 * ECUPL (华东政法大学) main parser — wakeup-parity-ecupl-super-2026-10-06 SOP v1.11
 *
 * ECUPL annual TaskActivity timetable. marshalTable supplies the academic week
 * origin; the detail table supplies course names, teachers, credits and notes.
 * A time-script page is handled by the separate HHmm/decimal-bitmap branch.
 * Source semantics were verified against the user's local WakeUp 6.6.2 APK.
 */

/** R1: 主表 class="listTable" 容器 */
export const RE_LIST_TABLE: RegExp = /<table[^>]*class="listTable"[^>]*>/;
/** R3: 课程名模糊匹配 — 课程单元格含学科关键词 */
const RE_COURSE_NAME: RegExp = /<td[^>]*>([^<]*(?:法|律|学|课)[^<]*)<\/td>/;
/** R4: 教师单元格 */
const RE_TEACHER: RegExp = /<td[^>]*>([^<]*(?:教授|老师|讲师|[一-龥]{2,4})[^<]*)<\/td>/;
/** R9: 周次段解析 — "1-16" / "1-8单" / "1-8双" / "1-16每周" */
const RE_WEEK_RANGE: RegExp = /(\d+)\s*[-~]\s*(\d+)\s*(?:(单|双)|每周)?/;
/** R10: 节次单元格 — "1-2节" */
const RE_SECTION: RegExp = /(\d+)\s*[-~]\s*(\d+)\s*节?/;
/** new TaskActivity( 出现 */
const RE_TASK_ACTIVITY: RegExp = /new\s+TaskActivity\s*\(/;
/** new CourseTable(year, n) 出现 */
const RE_COURSE_TABLE: RegExp = new RegExp('new\\s+CourseTable\\s*\\(\\s*(\\d{4})\\s*,\\s*\\d+\\s*\\)');
/** new CourseTable(year, n) 出现 (指纹判别) */
const RE_COURSE_TABLE_SHAPE: RegExp = new RegExp('new\\s+CourseTable\\s*\\(\\s*\\d{4}\\s*,\\s*\\d+\\s*\\)');

/** ECUPL 默认总周数 (WakeUp 默认) */
const DEFAULT_WEEK_COUNT: number = 20;

export class JwEcuplParser extends JwParser {

  override nameForDiag(): string {
    return 'JwEcuplParser';
  }

  private scriptSource: JwScriptSource | null = null;
  private annualMarshal: number[] | null = null;
  private annualLoaded: boolean = false;

  private script(): JwScriptSource {
    if (this.scriptSource === null) {
      this.scriptSource = new JwScriptSource(this.source);
    }
    return this.scriptSource;
  }

  private marshal(): number[] | null {
    if (!this.annualLoaded) {
      this.annualLoaded = true;
      this.annualMarshal = this.script().marshalArguments();
    }
    return this.annualMarshal;
  }

  hasAnnualScheduleData(): boolean {
    return this.script().matches(RE_TASK_ACTIVITY).length > 0 && this.marshal() !== null;
  }

  override generateCourseList(): JwCourse[] {
    // Coordinates still come from TaskActivity/index; metadata never creates a slot.
    if (!this.hasAnnualScheduleData() || !RE_LIST_TABLE.test(this.source)) {
      return new JwEcuplScriptParser(this.source).generateCourseList();
    }
    const marshal: number[] | null = this.marshal();
    if (marshal === null) {
      return [];
    }
    const origin: number = marshal[0];
    if (origin < 2 || origin > 54) {
      return [];
    }
    const weekCount: number = marshal[2];
    if (weekCount < 1 || weekCount > 64) {
      return [];
    }
    const yearMatch: RegExpExecArray | null = this.script().matches(RE_COURSE_TABLE)[0] ?? null;
    if (yearMatch === null) {
      return [];
    }
    const year: number = parseInt(yearMatch[1], 10);
    if (isNaN(year)) {
      return [];
    }
    // 6.6.2 ECUPLParser.OooOOo0 has a distinct year-wrap branch. The helper
    // returns ISO weekday numbers, so the extra week condition is Saturday (6).
    const yearOffset: number = JwEcuplParser.isSaturday(year, 12, 31) ? 55 : 54;
    const courses: JwCourseRecord[] = this.annualCourses(origin, weekCount, yearOffset);
    const details: Map<string, EcuplDetail> = ecuplDetails(this.source);
    const output: JwCourseRecord[] = [];
    for (const course of courses) {
      const code: string = JwEcuplParser.codeOf(course.name);
      const detail: EcuplDetail | undefined = details.get(code);
      if (detail === undefined) {
        output.push(course);
        continue;
      }
      output.push({
        name: detail.name,
        room: course.room,
        teacher: detail.teacher,
        day: course.day,
        startNode: course.startNode,
        endNode: course.endNode,
        startWeek: course.startWeek,
        endWeek: course.endWeek,
        type: course.type,
        startTime: course.startTime,
        endTime: course.endTime,
        credit: detail.credit,
        note: detail.note
      });
    }
    return output;
  }

  /** The annual TaskActivity courses with the ECUPL week-origin transform applied. */
  private annualCourses(origin: number, weekCount: number, yearOffset: number): JwCourseRecord[] {
    const parser: JwEcuplClassicParser = new JwEcuplClassicParser(this.source, (bitmap: string): string =>
      JwEcuplParser.transformBitmap(bitmap, origin, weekCount, yearOffset));
    return parser.generateCourseList() as JwCourseRecord[];
  }

  private static transformBitmap(bitmap: string, origin: number, weekCount: number,
    yearOffset: number): string {
    for (let index = 0; index < bitmap.length; index++) {
      const ch: string = bitmap.charAt(index);
      if (ch !== '0' && ch !== '1') {
        return '';
      }
    }
    if (bitmap.length < origin - 1) {
      return '';
    }
    const head: string = bitmap.substring(0, origin - 1);
    if (head.indexOf('1') < 0) {
      return bitmap.substring(origin - 2, origin - 2 + weekCount + 1);
    }
    const padded: string = JwEcuplParser.repeat('0', yearOffset - origin) + bitmap;
    return padded.substring(0, weekCount + 1);
  }

  private static repeat(text: string, count: number): string {
    let result: string = '';
    for (let index = 0; index < count; index++) {
      result += text;
    }
    return result;
  }

  /** The course code is the text after the last "(" with a trailing ")" removed. */
  private static codeOf(name: string): string {
    const open: number = name.lastIndexOf('(');
    const code: string = open < 0 ? '' : name.substring(open + 1);
    return code.endsWith(')') ? code.substring(0, code.length - 1) : code;
  }

  /** Whether the given date lands on a Saturday (ISO weekday 6). */
  private static isSaturday(year: number, month: number, day: number): boolean {
    const js: Date = new Date(Date.UTC(year, month - 1, day));
    return js.getUTCDay() === 6;
  }

  override confidence(): number {
    if (RE_LIST_TABLE.test(this.source) && this.hasAnnualScheduleData() &&
      this.script().matches(RE_COURSE_TABLE_SHAPE).length > 0) {
      return 100;
    }
    let hits: number = 0;
    // R1: 主表锚点
    if (RE_LIST_TABLE.test(this.source)) {
      hits += 3;
    }
    // R3: 课程名锚点
    if (RE_COURSE_NAME.test(this.source)) {
      hits += 2;
    }
    // R4: 教师锚点
    if (RE_TEACHER.test(this.source)) {
      hits += 1;
    }
    // R9: 周次段锚点
    if (RE_WEEK_RANGE.test(this.source)) {
      hits += 2;
    }
    if (hits >= 7) {
      return 95;
    }
    if (hits >= 5) {
      return 80;
    }
    if (hits >= 3) {
      return 60;
    }
    if (hits >= 1) {
      return 30;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.hasAnnualScheduleData()) {
      result.push('ecupl:annual-week-origin');
    }
    if (RE_LIST_TABLE.test(this.source)) {
      result.push('ecupl:r1-listTable');
    }
    if (RE_COURSE_NAME.test(this.source)) {
      result.push('ecupl:r3-courseName');
    }
    if (RE_TEACHER.test(this.source)) {
      result.push('ecupl:r4-teacher');
    }
    if (RE_WEEK_RANGE.test(this.source)) {
      result.push('ecupl:r9-weekRange');
    }
    if (RE_SECTION.test(this.source)) {
      result.push('ecupl:r10-section');
    }
    if (result.length === 0) {
      result.push('guard:no-ecupl-markers');
    }
    return result;
  }
}

/**
 * The classic EAMS parser with an injected week-bitmap transform.
 *
 * The Android variant passes the transform as a constructor lambda; ArkTS has no
 * function-typed constructor parameter on the shared base, so the subclass
 * overrides the protected hook instead.
 */
export class JwEcuplClassicParser extends JwClassicEamsParser {
  private readonly transform: (bitmap: string) => string;

  constructor(source: string, transform: (bitmap: string) => string) {
    super(source);
    this.transform = transform;
  }

  protected override transformWeekBitmap(bitmap: string): string {
    return this.transform(bitmap);
  }
}

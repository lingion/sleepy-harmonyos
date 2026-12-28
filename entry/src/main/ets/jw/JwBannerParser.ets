import { JwCourse } from './JwCourse';
import { jwCourseIsValidTimeRange } from './JwCourse';
import { JwParser } from './JwParser';
import {
  JwCourseRecord,
  createCourse,
  distinctCourses,
  parseFloatOrNull,
  elementText,
  elementChildren,
  selectAll,
  selectFirstOf,
  closestTable,
  attr,
  descendants
} from './JwExplicitScheduleBounds';
import { SimpleHtmlElement, parseHtml } from './SimpleHtml';

/**
 * Ellucian Banner（美/加高校自助服务）个人课表解析器。
 *
 * 对齐安卓 JwBannerParser.kt（PR #579）。按厂商固定的 table[summary] 锚点
 * 定位课程表，支持 8/10 列两种课程详情格式，按 M/T/W/R/F/S/U 星期字母码
 * 拆分多天课节，按实际时钟时间换算（Banner 无节次概念，startNode/endNode
 * 固定占位为 1/2）。
 *
 * 字段语义核实自三份独立实现交叉印证同一字段布局，代码为独立实现，未转抄：
 *   - minervaclient/minervaclient (BSD-2-Clause)
 *   - Glavin001/Self-Service (MIT)
 *   - ralacher/banner-notifications (MIT)
 *
 * ArkTS 没有 Jsoup/DOM，复用本仓 SimpleHtml.ets 的最小 HTML 解析器与
 * JwExplicitScheduleBounds.ets 的选择器/日期工具，不新增第三方依赖。
 */

const COURSE_DETAIL_FRAGMENT: string = 'schedule course detail';
const MEETING_TIMES_FRAGMENT: string = 'scheduled meeting times';
const WEEKDAYS: string = 'MTWRFSU';
const MAX_WEEKS: number = 366;

const CLOCK_PATTERN: RegExp = /^(\d{1,2}):([0-5]\d)\s*(am|pm)$/i;
const DAY_FIRST_PATTERN: RegExp = /^(\d{1,2})-([A-Za-z]{3})-(\d{4})$/;
const MONTH_FIRST_PATTERN: RegExp = /^([A-Za-z]{3})\s+(\d{1,2}),\s*(\d{4})$/;

const MONTH_INDEX: Record<string, number> = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12
};

interface BannerCourseDetail {
  title: string;
  teacher: string;
  credits: number;
}

interface BannerMeeting {
  course: BannerCourseDetail;
  rangeStartEpoch: number;
  rangeEndEpoch: number;
  firstEpoch: number;
  lastEpoch: number;
  startTime: string;
  endTime: string;
  location: string;
  meetingType: string;
  teacher: string;
}

interface BannerDate {
  year: number;
  month: number;
  day: number;
}

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

/** 自 1970-01-01 起的整日数（本地无关，UTC 口径，仅用于内部算术）。 */
function epochOf(year: number, month: number, day: number): number {
  return Math.floor(Date.UTC(year, month - 1, day) / 86400000);
}

function dateOf(epoch: number): BannerDate {
  const date: Date = new Date(epoch * 86400000);
  const result: BannerDate = { year: date.getUTCFullYear(), month: date.getUTCMonth() + 1, day: date.getUTCDate() };
  return result;
}

/** ISO 星期：1=周一 .. 7=周日。 */
function dowOfEpoch(epoch: number): number {
  const js: number = new Date(epoch * 86400000).getUTCDay();
  return js === 0 ? 7 : js;
}

/** java.time TemporalAdjusters.previousOrSame(MONDAY) 等价。 */
function previousOrSameMonday(epoch: number): number {
  const dow: number = dowOfEpoch(epoch);
  return epoch - (dow - 1);
}

/** java.time TemporalAdjusters.nextOrSame(day) 等价。 */
function nextOrSameDow(epoch: number, targetDow: number): number {
  const dow: number = dowOfEpoch(epoch);
  const diff: number = (targetDow - dow + 7) % 7;
  return epoch + diff;
}

/** java.time TemporalAdjusters.previousOrSame(day) 等价。 */
function previousOrSameDow(epoch: number, targetDow: number): number {
  const dow: number = dowOfEpoch(epoch);
  const diff: number = (dow - targetDow + 7) % 7;
  return epoch - diff;
}

function isValidCalendarDate(year: number, month: number, day: number): boolean {
  const check: Date = new Date(Date.UTC(year, month - 1, day));
  return check.getUTCFullYear() === year && check.getUTCMonth() === month - 1 && check.getUTCDate() === day;
}

function monthFromAbbrev(abbrev: string): number | null {
  const key: string = abbrev.toLowerCase();
  const month: number | undefined = MONTH_INDEX[key];
  return month === undefined ? null : month;
}

/** 对齐 Kotlin parseClock：(?i)(\d{1,2}):([0-5]\d)\s*(am|pm)，整串匹配。 */
function parseClock(raw: string): string | null {
  const match: RegExpExecArray | null = CLOCK_PATTERN.exec(raw.trim());
  if (match === null) {
    return null;
  }
  const hour: number = parseInt(match[1], 10);
  if (hour < 1 || hour > 12) {
    return null;
  }
  const isPm: boolean = match[3].toLowerCase() === 'pm';
  const hour24: number = (hour % 12) + (isPm ? 12 : 0);
  return pad2(hour24) + ':' + match[2];
}

/** 对齐 Kotlin parseDate：含 '-' 走 d-MMM-uuuu，否则走 MMM d, uuuu；ResolverStyle.STRICT。 */
function parseBannerDate(text: string): number | null {
  const trimmed: string = text.trim();
  let year: number = 0;
  let month: number = 0;
  let day: number = 0;
  if (trimmed.indexOf('-') >= 0) {
    const match: RegExpExecArray | null = DAY_FIRST_PATTERN.exec(trimmed);
    if (match === null) {
      return null;
    }
    day = parseInt(match[1], 10);
    const parsedMonth: number | null = monthFromAbbrev(match[2]);
    if (parsedMonth === null) {
      return null;
    }
    month = parsedMonth;
    year = parseInt(match[3], 10);
  } else {
    const match: RegExpExecArray | null = MONTH_FIRST_PATTERN.exec(trimmed);
    if (match === null) {
      return null;
    }
    const parsedMonth: number | null = monthFromAbbrev(match[1]);
    if (parsedMonth === null) {
      return null;
    }
    month = parsedMonth;
    day = parseInt(match[2], 10);
    year = parseInt(match[3], 10);
  }
  if (year < 1 || year > 9999) {
    return null;
  }
  if (!isValidCalendarDate(year, month, day)) {
    return null;
  }
  return epochOf(year, month, day);
}

/** 对齐 Kotlin parseDetail：caption 取标题，8/10 列直属 td，状态须为 Registered/Web Registered。 */
function parseDetail(table: SimpleHtmlElement): BannerCourseDetail | null {
  const captionEl: SimpleHtmlElement | null = selectFirstOf(table, 'caption');
  const captionText: string = captionEl === null ? '' : elementText(captionEl);
  const titleRaw: string = captionText.split(' - ')[0].trim();
  const title: string = titleRaw.replace(/\.$/, '').trim();
  if (title.length === 0) {
    return null;
  }
  const allTds: SimpleHtmlElement[] = selectAll(table, 'td');
  const cells: SimpleHtmlElement[] = allTds.filter((td: SimpleHtmlElement) => closestTable(td) === table);
  if (cells.length !== 8 && cells.length !== 10) {
    return null;
  }
  const statusRaw: string = elementText(cells[2]);
  const statusCut: number = statusRaw.indexOf(' on ');
  const statusRawCut: string = statusCut >= 0 ? statusRaw.substring(0, statusCut) : statusRaw;
  const status: string = statusRawCut.replace(/^[* ]+|[* ]+$/g, '');
  const statusLower: string = status.toLowerCase();
  if (statusLower !== 'registered' && statusLower !== 'web registered') {
    return null;
  }
  const teacherCellText: string = elementText(cells[cells.length - 5]);
  const creditText: string = elementText(cells[cells.length - 3]);
  const parsedCredits: number | null = parseFloatOrNull(creditText);
  const detail: BannerCourseDetail = {
    title: title,
    teacher: teacherCellText,
    credits: parsedCredits === null ? 0 : parsedCredits
  };
  return detail;
}

/** 对齐 Kotlin parseRow：6/7 列两种偏移，拆分多天课节，整体日期越界直接丢弃整行。 */
function parseRow(course: BannerCourseDetail, cells: string[]): BannerMeeting[] {
  const empty: BannerMeeting[] = [];
  if (cells.length < 6 || cells.length > 7) {
    return empty;
  }
  const offset: number = cells.length - 6;
  const timesParts: string[] = cells[offset].split('-');
  if (timesParts.length !== 2) {
    return empty;
  }
  const startTime: string | null = parseClock(timesParts[0]);
  const endTime: string | null = parseClock(timesParts[1]);
  if (startTime === null || endTime === null) {
    return empty;
  }
  if (!jwCourseIsValidTimeRange(startTime, endTime)) {
    return empty;
  }
  const daysUpper: string = cells[offset + 1].toUpperCase();
  let days: string = '';
  for (let i = 0; i < daysUpper.length; i++) {
    const ch: string = daysUpper.charAt(i);
    if (ch !== ' ' && ch !== '\t' && ch !== '\n' && ch !== '\r') {
      days += ch;
    }
  }
  for (let i = 0; i < days.length; i++) {
    if (WEEKDAYS.indexOf(days.charAt(i)) < 0) {
      return empty;
    }
  }
  const dateParts: string[] = cells[offset + 3].split(' - ');
  if (dateParts.length !== 2) {
    return empty;
  }
  const startEpoch: number | null = parseBannerDate(dateParts[0]);
  const endEpoch: number | null = parseBannerDate(dateParts[1]);
  if (startEpoch === null || endEpoch === null) {
    return empty;
  }
  if (endEpoch < startEpoch) {
    return empty;
  }
  const sanityBound: number = previousOrSameMonday(startEpoch) + MAX_WEEKS * 7;
  if (endEpoch >= sanityBound) {
    return empty;
  }
  const teacherCell: string = cells[offset + 5];
  const teacherRaw: string = teacherCell.trim().length === 0 ? course.teacher : teacherCell;
  const teacher: string = teacherRaw.split('(P)').join('').trim();
  const result: BannerMeeting[] = [];
  for (let i = 0; i < days.length; i++) {
    const code: string = days.charAt(i);
    const dow: number = WEEKDAYS.indexOf(code) + 1;
    const firstEpoch: number = nextOrSameDow(startEpoch, dow);
    if (firstEpoch > endEpoch) {
      continue;
    }
    const lastEpoch: number = previousOrSameDow(endEpoch, dow);
    const meeting: BannerMeeting = {
      course: course,
      rangeStartEpoch: startEpoch,
      rangeEndEpoch: endEpoch,
      firstEpoch: firstEpoch,
      lastEpoch: lastEpoch,
      startTime: startTime,
      endTime: endTime,
      location: cells[offset + 2],
      meetingType: cells[offset + 4],
      teacher: teacher
    };
    result.push(meeting);
  }
  return result;
}

/** 表格 summary 是否含指定片段；与安卓 Jsoup 的 [attr*=val] 一致，不区分大小写。 */
function summaryContains(node: SimpleHtmlElement, fragment: string): boolean {
  return attr(node, 'summary').toLowerCase().indexOf(fragment) >= 0;
}

function hasSummaryTable(doc: SimpleHtmlElement, fragment: string): boolean {
  return selectAll(doc, 'table').some((table: SimpleHtmlElement) => summaryContains(table, fragment));
}

/** 对齐 Kotlin readMeetings：按文档序遍历 course-detail / meeting-times 两种表。 */
function readMeetings(doc: SimpleHtmlElement): BannerMeeting[] {
  const meetings: BannerMeeting[] = [];
  let current: BannerCourseDetail | null = null;
  const allNodes: SimpleHtmlElement[] = descendants(doc);
  for (const node of allNodes) {
    if (node.tag !== 'table') {
      continue;
    }
    if (summaryContains(node, COURSE_DETAIL_FRAGMENT)) {
      current = parseDetail(node);
      continue;
    }
    if (!summaryContains(node, MEETING_TIMES_FRAGMENT)) {
      continue;
    }
    if (current === null) {
      continue;
    }
    const course: BannerCourseDetail = current;
    const allRows: SimpleHtmlElement[] = selectAll(node, 'tr');
    for (const row of allRows) {
      if (closestTable(row) !== node) {
        continue;
      }
      const directChildren: SimpleHtmlElement[] = elementChildren(row);
      const cellTexts: string[] = [];
      for (const child of directChildren) {
        if (child.tag === 'td') {
          cellTexts.push(elementText(child));
        }
      }
      const parsed: BannerMeeting[] = parseRow(course, cellTexts);
      for (const meeting of parsed) {
        meetings.push(meeting);
      }
    }
  }
  return meetings;
}

/** 对齐 Kotlin referenceMonday：全体课节最早开始日所在周一，且全体结束日须在其后 366 周内。 */
function computeReferenceMondayEpoch(meetings: BannerMeeting[]): number | null {
  if (meetings.length === 0) {
    return null;
  }
  let minStart: number = meetings[0].rangeStartEpoch;
  for (const meeting of meetings) {
    if (meeting.rangeStartEpoch < minStart) {
      minStart = meeting.rangeStartEpoch;
    }
  }
  const monday: number = previousOrSameMonday(minStart);
  const bound: number = monday + MAX_WEEKS * 7;
  for (const meeting of meetings) {
    if (meeting.rangeEndEpoch >= bound) {
      return null;
    }
  }
  return monday;
}

export class JwBannerParser extends JwParser {
  private documentCache: SimpleHtmlElement | null = null;
  private meetingsCache: BannerMeeting[] | null = null;
  private mondayComputed: boolean = false;
  private mondayEpochCache: number | null = null;

  nameForDiag(): string {
    return 'banner';
  }

  private document(): SimpleHtmlElement {
    if (this.documentCache === null) {
      this.documentCache = parseHtml(this.source);
    }
    return this.documentCache;
  }

  private meetings(): BannerMeeting[] {
    if (this.meetingsCache === null) {
      this.meetingsCache = readMeetings(this.document());
    }
    return this.meetingsCache;
  }

  private referenceMondayEpoch(): number | null {
    if (!this.mondayComputed) {
      this.mondayEpochCache = computeReferenceMondayEpoch(this.meetings());
      this.mondayComputed = true;
    }
    return this.mondayEpochCache;
  }

  /** 对齐 Kotlin termStartDate：LocalDate.toString() 的 uuuu-MM-dd 格式，无命中为空串。 */
  get termStartDate(): string {
    const epoch: number | null = this.referenceMondayEpoch();
    if (epoch === null) {
      return '';
    }
    const date: BannerDate = dateOf(epoch);
    return date.year.toString() + '-' + pad2(date.month) + '-' + pad2(date.day);
  }

  confidence(): number {
    const doc: SimpleHtmlElement = this.document();
    const hasCourse: boolean = hasSummaryTable(doc, COURSE_DETAIL_FRAGMENT);
    const hasMeeting: boolean = hasSummaryTable(doc, MEETING_TIMES_FRAGMENT);
    if (hasCourse && hasMeeting) {
      return 90;
    }
    if (hasCourse || hasMeeting) {
      return 55;
    }
    return 0;
  }

  matchedFeatures(): string[] {
    const doc: SimpleHtmlElement = this.document();
    const features: string[] = [];
    if (hasSummaryTable(doc, COURSE_DETAIL_FRAGMENT)) {
      features.push('banner:course-detail-table');
    }
    if (hasSummaryTable(doc, MEETING_TIMES_FRAGMENT)) {
      features.push('banner:meeting-times-table');
    }
    return features;
  }

  generateCourseList(): JwCourse[] {
    const mondayEpoch: number | null = this.referenceMondayEpoch();
    if (mondayEpoch === null) {
      return [];
    }
    const built: JwCourseRecord[] = [];
    for (const meeting of this.meetings()) {
      const day: number = dowOfEpoch(meeting.firstEpoch);
      const startWeek: number = Math.floor((meeting.firstEpoch - mondayEpoch) / 7) + 1;
      const endWeek: number = Math.floor((meeting.lastEpoch - mondayEpoch) / 7) + 1;
      const course: JwCourseRecord = createCourse(
        meeting.course.title,
        meeting.location,
        meeting.teacher,
        day,
        1,
        2,
        startWeek,
        endWeek,
        0,
        meeting.startTime,
        meeting.endTime,
        meeting.course.credits,
        meeting.meetingType
      );
      built.push(course);
    }
    return distinctCourses(built);
  }
}

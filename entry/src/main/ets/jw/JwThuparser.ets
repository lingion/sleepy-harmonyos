import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, schoolWeekRanges, selectAll, elementText
} from './JwExplicitScheduleBounds';
import {
  JwScriptSource, JS_IDENTIFIER, JS_IDENTIFIER_PATH, scriptBlocks, isValidTimeRange
} from './JwParserSupport';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { asJsonObject } from './JwParserSupport';

/**
 * Port of the Android JwThuparser.kt (+ JwThuScriptParser.kt + JwThuCapturePayload.kt).
 *
 * 清华大学 (THU) 教务解析器 — zhjwxk.cic.tsinghua.edu.cn
 *
 * 以下协议指纹来自 Starrah/THUCourseHelper 固定源码；fixture 为人工构造，未经登录实测：
 *  1. `<form action="/syxk.vsyxkKcapb.do">` + `name="p_xnxq"` 学期字段
 *  2. `<script>` 块内 `function setInitValue() {` + `Event.observe(...)`
 *  3. `strHTML += "<a class='mainHref' href='.*?;([0-9A-Z]{8})'.*?>"` 课程链接
 *  4. `strHTML += "<b>课程名</b>"` 课程名 (复用 WakeUp C1 模板)
 *  5. `strHTML1 += "；教师"；课程类型"；周次"；地点"` 4 行连续 (C1 模式, 中文分号 ；)
 *  6. `getElementById('a{big}_{day}').innerHTML += strHTML` 网格坐标
 *  + C2 模式 `strHTML = "<a class='blue_red_none' ...><b><font color='blue'>...</font></b></a><font color='blue'>...</font>";`
 *
 *  - Starrah/THUCourseHelper THUCourseDataSouce.kt @ 64a543518f9007e2b5a615582bd049acf5d2ada9 (MIT): C1/C2 脚本及整体课表入口。
 *
 * 与 Starrah 的课程字段正则保持同形；Sleepy 的 WebView 只抓当前页面 HTML，
 * 不在 JS 中另写协议正则。
 */

/** 学期字段 `name="p_xnxq" value="..."` — 跨仓印证协议指纹 1。 */
const RE_SEMESTER: RegExp = /name="p_xnxq" value="([\d\-]+?)"/;
/** setInitValue 函数定义 (定位 JS 块起点)。 */
const RE_SET_INIT_VALUE: RegExp = /function setInitValue\(\)/;
/** Event.observe (定位 JS 块终点)。 */
const RE_EVENT_OBSERVE: RegExp = /Event\.observe/;
/** The capture envelope marker. */
const CAPTURE_MARKER: string = 'sleepyThuCapture';


/**
 * Port of the Android JwThuScriptParser.kt.
 *
 * THU script records. Optional semester JSON must have been captured separately
 * by the caller.
 */

/** The coordinate sink of a grid cell. */
const COORDINATE: RegExp = new RegExp(
  '(?:document\\s*\\.\\s*)?getElementById\\s*\\(\\s*[\'"]a([1-6])_([1-7])[\'"]\\s*\\)\\s*\\.\\s*innerHTML\\s*\\+=\\s*(' +
  JS_IDENTIFIER_PATH + ')');
/** The big-period to start-node map. */
const STARTS: number[] = [0, 1, 3, 6, 8, 10, 12];
/** The big-period to end-node map. */
const ENDS: number[] = [0, 2, 5, 7, 9, 11, 14];
/** The course kinds that may precede the teacher in the detail fields. */
const COURSE_KINDS: string[] = [
  '任选', '专必', '通必', '公共基础必修课', '学科基础必修课', '公共基础选修课', '学科基础选修课',
  '限选', '实践', '实践选修', '必修课', '选修课', '必修', '选修', '专基', '专选', '公必', '公选', '义修', '选', '必', '主干',
  '专限', '公基', '值班', '通选', '思政必', '思政选', '自基必', '自基选', '语技必', '语技选', '体育必', '体育选', '专业基础课',
  '双创必', '双创选', '新生必', '新生选', '学科必修', '学科选修', '通识必修', '通识选修', '公共基础', '第二课堂', '学科实践',
  '专业实践', '专业必修', '辅修', '专业选修', '外语', '方向', '专业必修课', '全选', '专业', '学必', '学选'
];
/** The course identifier of a link. */
const RE_IDENTIFIER: RegExp = /(?:;|[?&]p_id=)([0-9A-Z]{8})(?=['"&#?<>]|$)/;
/** The array literal marker of a metadata schema. */
const RE_ARRAY_START: RegExp = new RegExp('=\\s*\\["');
/** The course name column marker. */
const RE_COLUMN_NAME: RegExp = /课程名/;
/** The teacher column marker. */
const RE_COLUMN_TEACHER: RegExp = /任课教师/;
/** The note column marker. */
const RE_COLUMN_NOTE: RegExp = /选课文字说明/;

/** A rescheduled week and day. */
interface ThuMove {
  week: number;
  day: number;
  targetWeek: number;
  targetDay: number;
}

/** The captured semester: the week count and the reschedule moves. */
interface ThuSemester {
  weeks: number;
  moves: ThuMove[];
}

/** One metadata record of a course. */
interface ThuMetadata {
  name: string;
  id: string;
  teacher: string;
  note: string;
}

/** The pending course state of a grid cell. */
interface ThuPending {
  id: string;
  name: string;
  params: string[];
  room: string;
  weeks: string;
  time: string;
  special: boolean;
}

/** A week segment: first..last plus the parity marker. */
interface ThuWeekRun {
  first: number;
  last: number;
  type: number;
}

export class JwThuScriptParser extends JwParser {

  private semesterDataJson: string | null = null;
  private scriptSources: JwScriptSource[] = [];
  private scriptsLoaded: boolean = false;
  skippedCourseCount: number = 0;

  constructor(source: string, semesterDataJson: string | null = null) {
    super(source);
    this.semesterDataJson = semesterDataJson;
  }

  /** The scripts of the document. */
  private scripts(): JwScriptSource[] {
    if (!this.scriptsLoaded) {
      this.scriptsLoaded = true;
      if (this.source.trimStart().startsWith('<')) {
        const blocks: string[] = scriptBlocks(this.source);
        for (const block of blocks) {
          this.scriptSources.push(new JwScriptSource(block));
        }
      } else {
        this.scriptSources.push(new JwScriptSource(this.source));
      }
    }
    return this.scriptSources;
  }

  /** Whether the document declares the grid coordinate schema. */
  hasCoordinateSchema(): boolean {
    for (const script of this.scripts()) {
      if (script.matches(COORDINATE).length > 0) {
        return true;
      }
    }
    return false;
  }

  /** Whether the captured semester JSON is usable. */
  hasSemesterData(): boolean {
    return this.semester() !== null;
  }

  override confidence(): number {
    return this.hasCoordinateSchema() ? 100 : 0;
  }

  override generateCourseList(): JwCourse[] {
    this.skippedCourseCount = 0;
    const semester: ThuSemester | null = this.semester();
    if (semester === null) {
      return [];
    }
    const metadata: ThuMetadata[] = this.metadata();
    const result: JwCourseRecord[] = [];
    for (const script of this.scripts()) {
      const found: Map<string, ThuPending> = new Map<string, ThuPending>();
      let from: number = 0;
      for (const sink of script.matches(COORDINATE)) {
        const main: string = sink[3].replace(/\s+/g, '');
        const operations: ThuOperation[] = [];
        for (const assignment of script.assignments) {
          if (assignment.start >= from && assignment.start < sink.index) {
            operations.push({
              target: assignment.target,
              operator: assignment.operator,
              expression: assignment.expression,
              start: assignment.start
            });
          }
        }
        from = sink.index + sink[0].length - 1;
        const detailGroups: Map<string, ThuOperation[]> = new Map<string, ThuOperation[]>();
        for (const operation of operations) {
          if (operation.target === main) {
            continue;
          }
          const value: string | null = JwThuScriptParser.decode(operation.expression);
          if (value === null) {
            continue;
          }
          const trimmed: string = value.trimStart();
          if (trimmed.charAt(0) !== '；' && trimmed.charAt(0) !== ';') {
            continue;
          }
          const list: ThuOperation[] | undefined = detailGroups.get(operation.target);
          if (list === undefined) {
            detailGroups.set(operation.target, [operation]);
          } else {
            list.push(operation);
          }
        }
        const referenced: string[] = [];
        for (const operation of operations) {
          if (operation.target === main && referenced.indexOf(operation.expression.trim()) < 0) {
            referenced.push(operation.expression.trim());
          }
        }
        const withWeeks: string[] = [];
        for (const target of Array.from(detailGroups.keys())) {
          const list: ThuOperation[] = detailGroups.get(target) as ThuOperation[];
          let hasWeeks: boolean = false;
          for (const item of list) {
            const value: string | null = JwThuScriptParser.decode(item.expression);
            if (value === null) {
              continue;
            }
            const text: string = JwThuScriptParser.text(value).replace(/^[；;]\s*/, '').trim();
            if (JwThuScriptParser.knownWeeks(text, semester.weeks) !== null) {
              hasWeeks = true;
              break;
            }
          }
          if (hasWeeks) {
            withWeeks.push(target);
          }
        }
        const detail: string | null = JwThuScriptParser.pickDetail(detailGroups, referenced, withWeeks);
        let pending: ThuPending = JwThuScriptParser.emptyPending();
        let active: boolean = false;
        let inherited: boolean = false;
        for (const item of operations) {
          const value: string | null = JwThuScriptParser.decode(item.expression);
          if (value === null) {
            continue;
          }
          if (item.target === detail) {
            if (pending.name.trim().length > 0) {
              if (inherited) {
                pending.params = [];
                inherited = false;
              }
              pending.params.push(JwThuScriptParser.text(value).replace(/^[；;]\s*/, '').trim());
            }
            continue;
          }
          if (item.target !== main) {
            continue;
          }
          if (value.indexOf('blue_red_none') >= 0) {
            if (active) {
              this.skippedCourseCount++;
            }
            pending = JwThuScriptParser.specialPending(value);
            active = true;
            inherited = false;
            if (pending.name.length === 0) {
              active = false;
            }
          } else if (value.indexOf('<a ') >= 0) {
            if (active) {
              this.skippedCourseCount++;
            }
            const id: string = JwThuScriptParser.identifier(value);
            const existing: ThuPending | undefined = found.get(id);
            pending = JwThuScriptParser.emptyPending();
            pending.id = id;
            if (existing !== undefined) {
              pending.params = existing.params.slice();
            }
            active = true;
            inherited = existing !== undefined;
          } else if (value.indexOf('<b>') >= 0) {
            pending.name = JwThuScriptParser.boldText(value);
          } else if (item.operator === '=' && value.trim().length === 0) {
            if (active) {
              this.skippedCourseCount++;
            }
            pending = JwThuScriptParser.emptyPending();
            active = false;
          }
        }
        if (active) {
          const emitted: JwCourseRecord[] | null = JwThuScriptParser.emit(
            pending, parseInt(sink[1], 10), parseInt(sink[2], 10), metadata, semester);
          if (emitted === null) {
            this.skippedCourseCount++;
          } else {
            for (const course of emitted) {
              result.push(course);
            }
            if (pending.id.trim().length > 0) {
              const stored: ThuPending = JwThuScriptParser.copyPending(pending);
              found.set(pending.id, stored);
            }
          }
        }
      }
      const mains: string[] = [];
      for (const sink of script.matches(COORDINATE)) {
        const value: string = sink[3].replace(/\s+/g, '');
        if (mains.indexOf(value) < 0) {
          mains.push(value);
        }
      }
      let truncated: boolean = false;
      for (const item of script.assignments) {
        if (item.start < from || mains.indexOf(item.target) < 0) {
          continue;
        }
        const value: string | null = JwThuScriptParser.decode(item.expression);
        if (value === null) {
          continue;
        }
        if (value.indexOf('<a ') >= 0) {
          if (truncated) {
            this.skippedCourseCount++;
          }
          truncated = true;
        } else if (item.operator === '=' && value.trim().length === 0) {
          if (truncated) {
            this.skippedCourseCount++;
          }
          truncated = false;
        }
      }
      if (truncated) {
        this.skippedCourseCount++;
      }
    }
    return JwThuScriptParser.distinct(result);
  }

  /** The detail target of a grid cell. */
  private static pickDetail(detailGroups: Map<string, ThuOperation[]>, referenced: string[],
    withWeeks: string[]): string | null {
    const keys: string[] = Array.from(detailGroups.keys());
    const shared: string[] = [];
    for (const key of keys) {
      if (referenced.indexOf(key) >= 0) {
        shared.push(key);
      }
    }
    if (shared.length === 1) {
      return shared[0];
    }
    if (withWeeks.length === 1) {
      return withWeeks[0];
    }
    if (keys.length === 1) {
      return keys[0];
    }
    return null;
  }

  /** The emitted courses of a grid cell. */
  private static emit(pending: ThuPending, big: number, day: number, metadata: ThuMetadata[],
    semester: ThuSemester): JwCourseRecord[] | null {
    if (pending.name.trim().length === 0) {
      return null;
    }
    const byId: ThuMetadata[] = [];
    const byName: ThuMetadata[] = [];
    for (const item of metadata) {
      if (pending.id.trim().length > 0 && item.id === pending.id) {
        byId.push(item);
      }
      if (item.name === pending.name) {
        byName.push(item);
      }
    }
    const distinctById: ThuMetadata[] = JwThuScriptParser.distinctMetadata(byId);
    const distinctByName: ThuMetadata[] = JwThuScriptParser.distinctMetadata(byName);
    let info: ThuMetadata = { name: '', id: '', teacher: '', note: '' };
    if (distinctById.length === 1) {
      info = distinctById[0];
    } else if (distinctByName.length === 1) {
      info = distinctByName[0];
    }
    let teacher: string = info.teacher;
    let room: string = pending.room;
    let weekText: string = pending.weeks;
    if (!pending.special) {
      let weekIndex: number = -1;
      for (let index = 0; index < pending.params.length; index++) {
        if (JwThuScriptParser.knownWeeks(pending.params[index], semester.weeks) !== null) {
          weekIndex = index;
        }
      }
      if (weekIndex < 0) {
        return null;
      }
      weekText = pending.params[weekIndex];
      const rooms: string[] = [];
      for (let index = weekIndex + 1; index < pending.params.length; index++) {
        if (pending.params[index].trim().length > 0) {
          rooms.push(pending.params[index]);
        }
      }
      room = rooms.join('；');
      const before: string[] = [];
      for (let index = 0; index < weekIndex; index++) {
        const value: string = pending.params[index];
        if (COURSE_KINDS.indexOf(value) < 0 && value.trim().length > 0) {
          before.push(value);
        }
      }
      if (before.length > 0) {
        teacher = before.join('；');
      }
    }
    const weeks: number[] | null = JwThuScriptParser.knownWeeks(weekText, semester.weeks);
    if (weeks === null) {
      return null;
    }
    let startTime: string = '';
    let endTime: string = '';
    if (pending.time.trim().length > 0) {
      const time: string = pending.time.replace(/：/g, ':').replace(/～/g, '-').replace(/~/g, '-').trim();
      const parts: string[] = time.split('-');
      if (parts.length !== 2) {
        return null;
      }
      const first: string | null = JwThuScriptParser.clock(parts[0]);
      if (first === null) {
        return null;
      }
      const last: string | null = JwThuScriptParser.clock(parts[1]);
      if (last === null) {
        return null;
      }
      if (!isValidTimeRange(first, last)) {
        return null;
      }
      startTime = first;
      endTime = last;
    }
    if (semester.moves.length === 0) {
      const slots: ThuWeekRun[] | null = JwThuScriptParser.weekSlots(weekText, semester.weeks);
      if (slots === null) {
        return null;
      }
      const result: JwCourseRecord[] = [];
      for (const slot of slots) {
        result.push(createCourse(pending.name, room, teacher, day,
          STARTS[big], ENDS[big], slot.first, slot.last, slot.type,
          startTime, endTime, 0, info.note));
      }
      return result;
    }
    const original: string[] = [];
    for (const week of weeks) {
      original.push(week + ':' + day);
    }
    const destinations: string[] = [];
    for (const move of semester.moves) {
      if (move.targetWeek > 0) {
        destinations.push(move.targetWeek + ':' + move.targetDay);
      }
    }
    const moves: Map<string, ThuMove> = new Map<string, ThuMove>();
    for (const move of semester.moves) {
      moves.set(move.week + ':' + move.day, move);
    }
    const occurrences: string[] = [];
    for (const key of original) {
      if (destinations.indexOf(key) < 0 && !moves.has(key)) {
        occurrences.push(key);
      }
    }
    for (const key of original) {
      const move: ThuMove | undefined = moves.get(key);
      if (move !== undefined && move.targetWeek > 0) {
        occurrences.push(move.targetWeek + ':' + move.targetDay);
      }
    }
    const byDay: Map<number, number[]> = new Map<number, number[]>();
    for (const key of occurrences) {
      const parts: string[] = key.split(':');
      const weekday: number = parseInt(parts[1], 10);
      const week: number = parseInt(parts[0], 10);
      const list: number[] | undefined = byDay.get(weekday);
      if (list === undefined) {
        byDay.set(weekday, [week]);
      } else if (list.indexOf(week) < 0) {
        list.push(week);
      }
    }
    const days: number[] = Array.from(byDay.keys());
    days.sort((left: number, right: number): number => left - right);
    const result: JwCourseRecord[] = [];
    for (const weekday of days) {
      const values: number[] = (byDay.get(weekday) as number[]).slice()
        .sort((left: number, right: number): number => left - right);
      for (const range of JwThuScriptParser.contiguous(values)) {
        // The source mistakenly derives credit from the last digit of the course identifier.
        result.push(createCourse(pending.name, room, teacher, weekday,
          STARTS[big], ENDS[big], range.first, range.last, 0,
          startTime, endTime, 0, info.note));
      }
    }
    return result;
  }

  /** The week segments of a week text. */
  private static weekSlots(raw: string, count: number): ThuWeekRun[] | null {
    const trimmed: string = raw.trim();
    let slots: ThuWeekRun[] = [];
    if (trimmed === '全周') {
      slots = [{ first: 1, last: count, type: 0 }];
    } else if (trimmed === '前八周') {
      slots = [{ first: 1, last: Math.min(8, count), type: 0 }];
    } else if (trimmed === '后八周') {
      slots = count >= 9 ? [{ first: 9, last: count, type: 0 }] : [];
    } else if (trimmed === '单周') {
      slots = [{ first: 1, last: count, type: 1 }];
    } else if (trimmed === '双周') {
      slots = count >= 2 ? [{ first: 2, last: count, type: 2 }] : [];
    } else {
      const ranges = schoolWeekRanges(trimmed, true);
      if (ranges.length === 0) {
        return null;
      }
      slots = [];
      for (const range of ranges) {
        slots.push({ first: range.first, last: range.last, type: range.parity });
      }
    }
    const result: ThuWeekRun[] = [];
    for (const slot of slots) {
      const adjusted: number = slot.type !== 0 && slot.first % 2 !== slot.type % 2 ? slot.first + 1 : slot.first;
      if (adjusted <= slot.last) {
        result.push({ first: adjusted, last: slot.last, type: slot.type });
      }
    }
    return result.length > 0 ? result : null;
  }

  /** The known week set of a week text. */
  private static knownWeeks(raw: string, count: number): number[] | null {
    const text: string = raw.trim();
    if (text === '全周') {
      return JwThuScriptParser.range(1, count);
    }
    if (text === '前八周') {
      return JwThuScriptParser.range(1, Math.min(8, count));
    }
    if (text === '后八周') {
      return JwThuScriptParser.range(9, count);
    }
    if (text === '单周') {
      const result: number[] = [];
      for (let week = 1; week <= count; week += 2) {
        result.push(week);
      }
      return result;
    }
    if (text === '双周') {
      const result: number[] = [];
      for (let week = 2; week <= count; week += 2) {
        result.push(week);
      }
      return result;
    }
    const ranges = schoolWeekRanges(text, true);
    if (ranges.length === 0) {
      return null;
    }
    const weeks: number[] = [];
    for (const range of ranges) {
      for (let week = range.first; week <= range.last; week++) {
        if (range.parity === 0 || week % 2 === range.parity) {
          if (weeks.indexOf(week) < 0) {
            weeks.push(week);
          }
        }
      }
    }
    weeks.sort((left: number, right: number): number => left - right);
    return weeks;
  }

  /** The inclusive number range. */
  private static range(start: number, end: number): number[] {
    const result: number[] = [];
    for (let value = start; value <= end; value++) {
      result.push(value);
    }
    return result;
  }

  /** The adjacent week segments of a week set. */
  private static contiguous(values: number[]): ThuWeekRun[] {
    const result: ThuWeekRun[] = [];
    const sorted: number[] = [];
    for (const value of values) {
      if (sorted.indexOf(value) < 0) {
        sorted.push(value);
      }
    }
    sorted.sort((left: number, right: number): number => left - right);
    for (const value of sorted) {
      const last: ThuWeekRun | undefined = result.length > 0 ? result[result.length - 1] : undefined;
      if (last !== undefined && last.last + 1 === value) {
        result[result.length - 1] = { first: last.first, last: value, type: 0 };
      } else {
        result.push({ first: value, last: value, type: 0 });
      }
    }
    return result;
  }

  /** The captured semester; null when the captured calendar is unusable. */
  private semester(): ThuSemester | null {
    const empty: ThuSemester = { weeks: 16, moves: [] };
    if (this.semesterDataJson === null) {
      return empty;
    }
    try {
      const root: Object = JSON.parse(this.semesterDataJson) as Object;
      if (typeof root !== 'object' || root === null || Array.isArray(root)) {
        return null;
      }
      const source: Record<string, Object> = root as Record<string, Object>;
      let count: number = 16;
      const weekCount: Object = source['weekCount'];
      if (weekCount !== undefined && weekCount !== null) {
        const parsed: number | null = JwThuScriptParser.integer(weekCount);
        if (parsed === null || parsed < 1 || parsed > 366) {
          return null;
        }
        count = parsed;
      }
      const rows: Object = source['reschedule'];
      if (rows === undefined || rows === null) {
        return { weeks: count, moves: [] };
      }
      if (!Array.isArray(rows)) {
        return null;
      }
      const moves: ThuMove[] = [];
      for (const element of rows as Object[]) {
        if (!Array.isArray(element)) {
          return null;
        }
        const row: Object[] = element as Object[];
        if (row.length !== 2 && row.length !== 4) {
          return null;
        }
        const week: number | null = JwThuScriptParser.integer(row[0]);
        const day: number | null = JwThuScriptParser.integer(row[1]);
        if (week === null || day === null || week < 1 || week > 366 || day < 1 || day > 7) {
          return null;
        }
        if (row.length === 2) {
          moves.push({ week: week, day: day, targetWeek: 0, targetDay: 0 });
        } else {
          const targetWeek: number | null = JwThuScriptParser.integer(row[2]);
          const targetDay: number | null = JwThuScriptParser.integer(row[3]);
          if (targetWeek === null || targetDay === null) {
            return null;
          }
          const valid: boolean = (targetWeek === 0 && targetDay === 0) ||
            (targetWeek >= 1 && targetWeek <= 366 && targetDay >= 1 && targetDay <= 7);
          if (!valid) {
            return null;
          }
          moves.push({ week: week, day: day, targetWeek: targetWeek, targetDay: targetDay });
        }
      }
      const keys: string[] = [];
      for (const move of moves) {
        const key: string = move.week + ':' + move.day;
        if (keys.indexOf(key) < 0) {
          keys.push(key);
        }
      }
      if (keys.length !== moves.length) {
        return null;
      }
      return { weeks: count, moves: moves };
    } catch (error) {
      console.error('JwThuScriptParser: semester JSON parse failed', error);
      return null;
    }
  }

  /** An integral JSON value. */
  private static integer(value: Object): number | null {
    if (typeof value !== 'number') {
      return null;
    }
    const number: number = value as number;
    if (Math.floor(number) !== number) {
      return null;
    }
    return number;
  }

  /** The clock text of a time part. */
  private static clock(raw: string): string | null {
    const parts: string[] = raw.trim().split(':');
    if (parts.length !== 2) {
      return null;
    }
    for (const part of parts) {
      if (part.length === 0 || !/^[0-9]+$/.test(part)) {
        return null;
      }
    }
    const hour: number = parseInt(parts[0], 10);
    const minute: number = parseInt(parts[1], 10);
    if (isNaN(hour) || isNaN(minute) || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }
    return hour.toString().padStart(2, '0') + ':' + minute.toString().padStart(2, '0');
  }

  /** The course identifier of a link. */
  static identifier(value: string): string {
    const match: RegExpExecArray | null = RE_IDENTIFIER.exec(value);
    return match === null ? '' : match[1];
  }

  /** The metadata records of the document. */
  private metadata(): ThuMetadata[] {
    const arrays: string[][] = [];
    for (const script of this.scripts()) {
      for (const match of script.matches(RE_ARRAY_START)) {
        const args: string[] | null = script.arguments(match.index + match[0].length - 1);
        if (args !== null) {
          arrays.push(args);
        }
      }
    }
    const schemas: string[][] = [];
    for (const columns of arrays) {
      let hasName: boolean = false;
      let hasTeacher: boolean = false;
      for (const column of columns) {
        const decoded: string | null = JwThuScriptParser.decode(column);
        if (decoded === null) {
          continue;
        }
        if (decoded.indexOf('课程名') >= 0) {
          hasName = true;
        }
        if (decoded.indexOf('任课教师') >= 0 || decoded.indexOf('选课文字说明') >= 0) {
          hasTeacher = true;
        }
      }
      if (hasName && hasTeacher) {
        schemas.push(columns);
      }
    }
    const rows: string[] = [];
    for (const entry of arrays) {
      for (const value of entry) {
        rows.push(value);
      }
    }
    const result: ThuMetadata[] = [];
    for (const columns of schemas) {
      let name: number = -1;
      let teacher: number = -1;
      let note: number = -1;
      for (let index = 0; index < columns.length; index++) {
        const decoded: string | null = JwThuScriptParser.decode(columns[index]);
        if (decoded === null) {
          continue;
        }
        if (name < 0 && decoded.indexOf('课程名') >= 0) {
          name = index;
        }
        if (teacher < 0 && decoded.indexOf('任课教师') >= 0) {
          teacher = index;
        }
        if (note < 0 && decoded.indexOf('选课文字说明') >= 0) {
          note = index;
        }
      }
      for (const row of rows) {
        const trimmed: string = row.trim();
        if (!trimmed.startsWith('[') || !trimmed.endsWith(']')) {
          continue;
        }
        const fields: string[] = [];
        for (const piece of JwThuScriptParser.split(trimmed.substring(1, trimmed.length - 1))) {
          const decoded: string | null = JwThuScriptParser.decode(piece.trim());
          fields.push(decoded === null ? piece.trim() : decoded);
        }
        if (fields.length !== columns.length) {
          continue;
        }
        const key: string = name >= 0 && name < fields.length ? fields[name] : '';
        if (key.trim().length === 0) {
          continue;
        }
        const record: ThuMetadata = {
          name: key,
          id: JwThuScriptParser.identifier(key),
          teacher: teacher >= 0 && teacher < fields.length ? fields[teacher] : '',
          note: note >= 0 && note < fields.length ? fields[note] : ''
        };
        result.push(record);
      }
    }
    return JwThuScriptParser.distinctMetadata(result);
  }

  /** The distinct metadata records. */
  private static distinctMetadata(items: ThuMetadata[]): ThuMetadata[] {
    const result: ThuMetadata[] = [];
    const keys: string[] = [];
    for (const item of items) {
      const key: string = item.name + '' + item.id + '' + item.teacher + '' + item.note;
      if (keys.indexOf(key) >= 0) {
        continue;
      }
      keys.push(key);
      result.push(item);
    }
    return result;
  }

  /** The distinct courses, keeping the first occurrence of each. */
  private static distinct(courses: JwCourseRecord[]): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const keys: string[] = [];
    for (const course of courses) {
      const key: string = course.name + '' + course.room + '' + course.teacher + '' +
        course.day.toString() + '' + course.startNode.toString() + '' + course.endNode.toString() +
        '' + course.startWeek.toString() + '' + course.endWeek.toString() + '' + course.type.toString() +
        '' + course.startTime + '' + course.endTime + '' + course.note;
      if (keys.indexOf(key) >= 0) {
        continue;
      }
      keys.push(key);
      result.push(course);
    }
    return result;
  }

  /** The visible text of an HTML fragment. */
  private static text(value: string): string {
    const doc: SimpleHtmlElement = parseHtml(value);
    return elementText(doc).trim();
  }

  /** The bold text of an HTML fragment. */
  private static boldText(value: string): string {
    const doc: SimpleHtmlElement = parseHtml(value);
    const bold: SimpleHtmlElement | null = selectAll(doc, 'b')[0] ?? null;
    return bold === null ? '' : elementText(bold);
  }

  /** The blue font texts of an HTML fragment. */
  private static blueFonts(value: string): string[] {
    const doc: SimpleHtmlElement = parseHtml(value);
    const result: string[] = [];
    for (const font of selectAll(doc, 'font[color=blue]')) {
      result.push(elementText(font));
    }
    return result;
  }

  /** The pending state of a C2 special course. */
  private static specialPending(value: string): ThuPending {
    const pending: ThuPending = JwThuScriptParser.emptyPending();
    pending.special = true;
    pending.id = JwThuScriptParser.identifier(value);
    const fonts: string[] = JwThuScriptParser.blueFonts(value);
    pending.name = fonts.length > 0 ? fonts[0] : '';
    if (fonts.length < 2) {
      return pending;
    }
    const detail: string = fonts[1].replace(/（/g, '(').replace(/）/g, ')');
    if (detail.indexOf('(') < 0 || !detail.endsWith(')')) {
      pending.name = '';
      return pending;
    }
    const prefix: string = detail.substring(0, detail.indexOf('(')).trim();
    const inner: string = detail.substring(detail.indexOf('(') + 1, detail.length - 1);
    const rooms: string[] = [];
    for (const piece of inner.split(/[；;]/)) {
      const trimmed: string = piece.trim();
      if (trimmed.indexOf('周') >= 0) {
        pending.weeks = trimmed;
      } else if (trimmed.startsWith('时间：') || trimmed.startsWith('时间:')) {
        pending.time = trimmed.substring(3);
      } else if (trimmed.length > 0) {
        rooms.push(trimmed);
      }
    }
    pending.room = rooms.join('；') + (prefix.length > 0 ? '(' + prefix + ')' : '');
    return pending;
  }

  /** An empty pending state. */
  private static emptyPending(): ThuPending {
    return { id: '', name: '', params: [], room: '', weeks: '', time: '', special: false };
  }

  /** A copy of a pending state. */
  private static copyPending(pending: ThuPending): ThuPending {
    return {
      id: pending.id,
      name: pending.name,
      params: pending.params.slice(),
      room: pending.room,
      weeks: pending.weeks,
      time: pending.time,
      special: pending.special
    };
  }

  /** The decoded value of a JavaScript string literal. */
  static decode(value: string): string | null {
    if (value.length < 2) {
      return null;
    }
    const quote: string = value.charAt(0);
    if (quote !== '"' && quote !== '\'') {
      return null;
    }
    if (value.charAt(value.length - 1) !== quote) {
      return null;
    }
    let result: string = '';
    let index: number = 1;
    while (index < value.length - 1) {
      const c: string = value.charAt(index++);
      if (c !== '\\') {
        result += c;
        continue;
      }
      if (index >= value.length - 1) {
        return null;
      }
      const next: string = value.charAt(index++);
      if (next === 'n') {
        result += '\n';
      } else if (next === 'r') {
        result += '\r';
      } else if (next === 't') {
        result += '\t';
      } else if (next === '\\' || next === '"' || next === '\'' || next === '/') {
        result += next;
      } else if (next === 'u') {
        if (index + 4 > value.length - 1) {
          return null;
        }
        const code: number = parseInt(value.substring(index, index + 4), 16);
        if (isNaN(code)) {
          return null;
        }
        result += String.fromCharCode(code);
        index += 4;
      } else {
        return null;
      }
    }
    return result;
  }

  /** The comma separated parts of an array literal body. */
  static split(value: string): string[] {
    const result: string[] = [];
    let start: number = 0;
    let depth: number = 0;
    let quote: string = '';
    let escape: boolean = false;
    for (let index = 0; index < value.length; index++) {
      const c: string = value.charAt(index);
      if (quote.length > 0) {
        if (escape) {
          escape = false;
        } else if (c === '\\') {
          escape = true;
        } else if (c === quote) {
          quote = '';
        }
        continue;
      }
      if (c === '\'' || c === '"') {
        quote = c;
        continue;
      }
      if (c === '[' || c === '{') {
        depth++;
        continue;
      }
      if (c === ']' || c === '}') {
        depth--;
        continue;
      }
      if (c === ',' && depth === 0) {
        result.push(value.substring(start, index));
        start = index + 1;
      }
    }
    result.push(value.substring(start));
    return result;
  }
}

/** One assignment of a script. */
interface ThuOperation {
  target: string;
  operator: string;
  expression: string;
  start: number;
}

/**
 * The THU capture payload (port of JwThuCapturePayload.kt).
 *
 * Carries one explicitly selected semester's public calendar alongside the captured HTML.
 */
export class JwThuCapturePayload {

  /** The selected semester of a captured page. */
  static semester(html: string): string | null {
    const values: string[] = [];
    const pattern: RegExp = /name="p_xnxq"\s+value="([^"]*)"/g;
    let match: RegExpExecArray | null = pattern.exec(html);
    while (match !== null) {
      const value: string = match[1].trim();
      if (value.length > 0 && values.indexOf(value) < 0) {
        values.push(value);
      }
      match = pattern.exec(html);
    }
    if (values.length !== 1) {
      return null;
    }
    return /[0-9]+(?:-[0-9]+)*/.test(values[0]) ? values[0] : null;
  }

  /** Android JwThuCapturePayload.wrap — 采集信封: 学期 + 已校验日历 JSON + HTML。 */
  static wrap(html: string, semesterJson: string): string {
    const selected: string | null = JwThuCapturePayload.semester(html);
    if (selected === null) {
      throw new Error('未找到唯一的清华学期字段');
    }
    let calendar: Record<string, Object> | null = null;
    try {
      calendar = asJsonObject(JSON.parse(semesterJson) as Object);
    } catch (e) {
      calendar = null;
    }
    if (calendar === null || !JwThuCapturePayload.validCalendar(calendar)) {
      throw new Error('清华学期日历数据无效');
    }
    const envelope: Record<string, Object> = {};
    envelope[CAPTURE_MARKER] = true;
    envelope['semester'] = selected;
    envelope['html'] = html;
    envelope['semesterData'] = calendar as Object;
    return JSON.stringify(envelope);
  }

  /** Whether two captures declare the same semester. */
  static sameSemester(before: string, after: string): boolean {
    const value: string | null = JwThuCapturePayload.semester(before);
    return value !== null && value === JwThuCapturePayload.semester(after);
  }

  /** The public calendar URL of a captured semester. */
  static calendarUrl(html: string): string | null {
    const value: string | null = JwThuCapturePayload.semester(html);
    return value === null ? null : 'https://schedule-data.netlify.app/' + value + '.json';
  }

  /** The captured HTML of a capture envelope, or the source itself. */
  static htmlOrOriginal(source: string): string {
    let root: Record<string, Object> | null = null;
    try {
      root = asJsonObject(JSON.parse(source) as Object);
    } catch (error) {
      return source;
    }
    if (root === null || root[CAPTURE_MARKER] !== true) {
      return source;
    }
    const payload: Record<string, Object> | null = asJsonObject(root['semesterData']);
    if (payload === null) {
      return '';
    }
    const htmlValue: Object = root['html'];
    if (typeof htmlValue !== 'string') {
      return '';
    }
    const html: string = htmlValue as string;
    const selected: string | null = JwThuCapturePayload.semester(html);
    if (selected === null || root['semester'] !== selected) {
      return '';
    }
    return html;
  }

  /** The captured semester JSON of a capture envelope. */
  static semesterJson(source: string): string | null {
    let root: Record<string, Object> | null = null;
    try {
      root = asJsonObject(JSON.parse(source) as Object);
    } catch (error) {
      return null;
    }
    if (root === null || root[CAPTURE_MARKER] !== true) {
      return null;
    }
    const payload: Record<string, Object> | null = asJsonObject(root['semesterData']);
    if (payload === null) {
      return null;
    }
    const htmlValue: Object = root['html'];
    if (typeof htmlValue !== 'string') {
      return null;
    }
    const selected: string | null = JwThuCapturePayload.semester(htmlValue as string);
    if (selected === null || root['semester'] !== selected) {
      return null;
    }
    if (!JwThuCapturePayload.validCalendar(payload)) {
      return null;
    }
    return JSON.stringify(payload);
  }

  /** Whether the calendar payload declares a usable semester. */
  private static validCalendar(payload: Record<string, Object>): boolean {
    if (payload['weekCount'] === undefined && payload['reschedule'] === undefined) {
      return false;
    }
    const parser: JwThuScriptParser = new JwThuScriptParser('', JSON.stringify(payload));
    return parser.hasSemesterData();
  }
}

/**
 * Port of the Android JwThuparser.kt.
 */
export class JwThuparser extends JwParser {

  override nameForDiag(): string {
    return 'JwThuparser';
  }

  private semesterDataJson: string | null = null;
  private skipped: number = 0;

  /** 课程类型识别 (教务统计 XKTYPE_LIST, Starrah 实证)。 */
  private readonly xkTypeList: string[] = ['必修', '限选', '任选'];

  constructor(source: string) {
    super(JwThuCapturePayload.htmlOrOriginal(source));
    this.semesterDataJson = JwThuCapturePayload.semesterJson(source);
  }

  override generateCourseList(): JwCourse[] {
    const parser: JwThuScriptParser = new JwThuScriptParser(this.source, this.semesterDataJson);
    const courses: JwCourse[] = parser.generateCourseList();
    this.skipped = parser.skippedCourseCount;
    return courses;
  }

  override confidence(): number {
    if (new JwThuScriptParser(this.source).hasCoordinateSchema()) {
      return 95;
    }
    let hits: number = 0;
    if (RE_SEMESTER.test(this.source)) {
      hits++;
    }
    if (RE_SET_INIT_VALUE.test(this.source)) {
      hits++;
    }
    if (this.source.indexOf('strHTML += "<a class=\'mainHref\'') >= 0) {
      hits++;
    }
    if (this.source.indexOf('strHTML += "<b>') >= 0) {
      hits++;
    }
    if (this.source.indexOf('getElementById(\'a') >= 0 &&
      this.source.indexOf(').innerHTML += strHTML') >= 0) {
      hits++;
    }
    if (this.source.indexOf('strHTML1 +=') >= 0) {
      hits++;
    }
    if (hits >= 6) {
      return 95;
    }
    if (hits >= 5) {
      return 80;
    }
    if (hits >= 4) {
      return 70;
    }
    if (hits >= 3) {
      return 50;
    }
    if (hits >= 2) {
      return 30;
    }
    if (hits >= 1) {
      return 10;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const out: string[] = [];
    if (new JwThuScriptParser(this.source).hasCoordinateSchema()) {
      out.push('thu:coordinate-schema');
    }
    if (this.skipped > 0) {
      out.push('thu:skipped-unsupported=' + this.skipped.toString());
    }
    if (this.source.indexOf('zhjwxk') >= 0 || this.source.indexOf('cic.tsinghua') >= 0) {
      out.push('thu:login-or-sso-marker');
    }
    if (RE_SEMESTER.test(this.source)) {
      out.push('thu:p_xnxq-form');
    }
    if (RE_SET_INIT_VALUE.test(this.source)) {
      out.push('thu:setInitValue-block');
    }
    if (this.source.indexOf('strHTML += "<a class=\'mainHref\'') >= 0) {
      out.push('thu:strHTML-course-link');
    }
    if (this.source.indexOf('getElementById(\'a') >= 0 &&
      this.source.indexOf(').innerHTML += strHTML') >= 0) {
      out.push('thu:aN_M-innerHTML');
    }
    for (const kind of this.xkTypeList) {
      if (this.source.indexOf(kind) >= 0) {
        out.push('thu:xktype-必修/限选/任选');
        break;
      }
    }
    if (this.source.indexOf('strHTML1 +=') >= 0) {
      out.push('thu:week-text-grammar');
    }
    if (out.length === 0) {
      out.push('guard:login-only-no-setInitValue');
    }
    return out;
  }
}

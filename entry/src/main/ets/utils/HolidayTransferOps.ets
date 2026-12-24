/**
 * HolidayTransferOps — 调休映射纯函数集 + JSON 编解码。
 * 1:1 移植 Android util/HolidayRange.kt 的 object HolidayTransferOps (:135-245),
 * 模型 HolidayTransferEntry 定义在 utils/WeekDisplayResolver.ets (两端同构字段:
 * sourceDate / targetDate / segmentId)。
 *
 * 日期口径: Android 用 java.time.LocalDate; 鸿蒙端一律用 'yyyy-MM-dd' 字符串
 * (与 CourseEntity.fixedDate / WeekDisplayResolver.HolidayTransferEntry 同口径),
 * 周几/周次经 Date 转 DateUtils 计算。
 *
 * 编解码 (encodeTransfers/decodeTransfers) 与 Android 逐字符同构:
 *   JSON 数组 [{sourceDate, targetDate, segmentId}]; 坏行跳过;
 *   同 sourceDate 只留最后一条; 解析失败返回空数组。
 */

import { CourseEntity } from '../model/ScheduleData';
import { DateUtils, SemesterStatus } from './DateUtils';
import { HolidayTransferEntry } from './WeekDisplayResolver';

// ─── 日期小工具 (与 WeekDisplayResolver.ets 同款私有助手) ────

/** 'yyyy-MM-dd' → 本地日历日; 非法 → null (对应 Kotlin LocalDate.parse 抛异常分支) */
function parseYmd(text: string): Date | null {
  const parts: string[] = text.split('-');
  if (parts.length !== 3) {
    return null;
  }
  const y: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  const d: number = Number(parts[2]);
  if (isNaN(y) || isNaN(m) || isNaN(d)) {
    return null;
  }
  return new Date(y, m - 1, d);
}

/** Date → 'yyyy-MM-dd' (零填充) */
export function fmtTransferDate(date: Date): string {
  const y: number = date.getFullYear();
  const m: string = String(date.getMonth() + 1).padStart(2, '0');
  const d: string = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** 星期几 (1=周一 ... 7=周日) */
function dowOf(date: Date): number {
  const js: number = date.getDay();
  return js === 0 ? 7 : js;
}

/** 换一列显示用的副本 (保留类方法) */
function withDay(c: CourseEntity, day: number): CourseEntity {
  return new CourseEntity({
    id: c.id, groupId: c.groupId, tableId: c.tableId,
    courseName: c.courseName, teacher: c.teacher, room: c.room,
    note: c.note, alias: c.alias, day: day, startNode: c.startNode, step: c.step,
    startWeek: c.startWeek, endWeek: c.endWeek, type: c.type,
    color: c.color, colorMode: c.colorMode, ownTime: c.ownTime,
    isIrregularNode: c.isIrregularNode, isIrregularTime: c.isIrregularTime,
    startTime: c.startTime, endTime: c.endTime, credit: c.credit, level: c.level,
    fixedDate: c.fixedDate, selectedWeeks: c.selectedWeeks
  });
}

// ─── HolidayTransferOps — 对齐 Android object HolidayTransferOps ──

export class HolidayTransferOps {
  /** 某放假日是否已有映射; 有 → 该 entry (Android 取 last), 无 → null */
  static transferFor(date: string, transfers: HolidayTransferEntry[]): HolidayTransferEntry | null {
    let hit: HolidayTransferEntry | null = null;
    for (const t of transfers) {
      if (t.sourceDate === date) {
        hit = t;
      }
    }
    return hit;
  }

  /**
   * 某天应"按星期几取课": 命中映射 → targetDate 的自然星期; 未命中 → 当天自然星期。
   * 对齐 Android effectiveDayOfWeek (:145-148)。
   */
  static effectiveDayOfWeek(date: string, transfers: HolidayTransferEntry[]): number {
    const hit: HolidayTransferEntry | null = HolidayTransferOps.transferFor(date, transfers);
    const d: Date | null = parseYmd(date);
    if (d === null) {
      return 1;
    }
    if (hit !== null) {
      const t: Date | null = parseYmd(hit.targetDate);
      if (t !== null) {
        return dowOf(t);
      }
    }
    return dowOf(d);
  }

  /** Reverse one-step lookup — 对齐 Android courseDateForDate (:151-155) */
  static courseDateForDate(date: string, transfers: HolidayTransferEntry[]): string | null {
    let hit: HolidayTransferEntry | null = null;
    for (const t of transfers) {
      if (t.targetDate === date) {
        hit = t;
      }
    }
    if (hit !== null) {
      return hit.sourceDate;
    }
    for (const t of transfers) {
      if (t.sourceDate === date) {
        return null;
      }
    }
    return date;
  }

  /** 对齐 Android courseDayForDate (:157-158) */
  static courseDayForDate(date: string, transfers: HolidayTransferEntry[]): number | null {
    const source: string | null = HolidayTransferOps.courseDateForDate(date, transfers);
    if (source === null) {
      return null;
    }
    const d: Date | null = parseYmd(source);
    return d === null ? null : dowOf(d);
  }

  /**
   * 某天的课 — 对齐 Android HolidayTransferOps.coursesForDate (:161-171):
   * fixedDate 精确命中的课拼在后, 自然命中的课按映射源日取 (内容跟源日,
   * 显示与提醒时间保持目标日); 源日不在学期内 → 只回 fixedDate 命中。
   */
  static coursesForDate(date: string, startDate: string, maxWeek: number,
    courses: CourseEntity[], transfers: HolidayTransferEntry[]): CourseEntity[] {
    const fixed: CourseEntity[] = courses.filter((c: CourseEntity): boolean => c.fixedDate === date);
    const source: string | null = HolidayTransferOps.courseDateForDate(date, transfers);
    if (source === null) {
      return fixed;
    }
    const sourceDate: Date | null = parseYmd(source);
    if (sourceDate === null) {
      return fixed;
    }
    if (DateUtils.semesterStatus(startDate, maxWeek, sourceDate) !== SemesterStatus.IN_RANGE) {
      return fixed;
    }
    const week: number = DateUtils.currentWeek(startDate, sourceDate);
    const sourceDow: number = dowOf(sourceDate);
    const natural: CourseEntity[] = courses.filter((c: CourseEntity): boolean => {
      if (c.fixedDate !== null && c.fixedDate !== undefined) {
        return false;
      }
      return c.day === sourceDow && c.inWeek(week);
    });
    return natural.concat(fixed);
  }

  /**
   * 周视图一周的课: 每一列按该列实际日期取课, day 写成该列星期 — 对齐 Android
   * ScheduleScreen renderCourses (逐日 coursesForDate, 跨周补班取来源周的课)。
   * 没有调休涉及的日期沿用按周次过滤。只生成显示用副本, 不写库。
   */
  static coursesForWeek(week: number, startDate: string, maxWeek: number,
    courses: CourseEntity[], transfers: HolidayTransferEntry[]): CourseEntity[] {
    if (transfers.length === 0) {
      return courses.filter((c: CourseEntity): boolean => c.inWeek(week));
    }
    let output: CourseEntity[] = [];
    for (let day = 1; day <= 7; day++) {
      const date: string = fmtTransferDate(DateUtils.dateOfWeek(startDate, week, day));
      const touched: boolean = transfers.some((t: HolidayTransferEntry): boolean =>
        t.sourceDate === date || t.targetDate === date);
      if (!touched) {
        output = output.concat(courses.filter((c: CourseEntity): boolean => c.day === day && c.inWeek(week)));
        continue;
      }
      for (const course of HolidayTransferOps.coursesForDate(date, startDate, maxWeek, courses, transfers)) {
        output.push(course.day === day ? course : withDay(course, day));
      }
    }
    return output;
  }

  /** 互斥写入 — 对齐 Android withTargetExclusivity (:203-209), 按 sourceDate 升序 */
  static withTargetExclusivity(existing: HolidayTransferEntry[],
    newEntry: HolidayTransferEntry): HolidayTransferEntry[] {
    const kept: HolidayTransferEntry[] = existing.filter((t: HolidayTransferEntry): boolean => {
      if (t.targetDate === newEntry.targetDate || t.sourceDate === newEntry.sourceDate) {
        return false;
      }
      return true;
    });
    kept.push(newEntry);
    kept.sort((a: HolidayTransferEntry, b: HolidayTransferEntry): number => {
      if (a.sourceDate < b.sourceDate) {
        return -1;
      }
      return a.sourceDate > b.sourceDate ? 1 : 0;
    });
    return kept;
  }

  /** 失效判定 — 对齐 Android isOrphanFor (:215-216): sourceDate 不在当年放假日集合 */
  static isOrphanFor(entry: HolidayTransferEntry, yearHolidayDates: Set<string>): boolean {
    return !yearHolidayDates.has(entry.sourceDate);
  }

  /** 映射列表 → JSON 数组 — 对齐 Android encodeTransfers (:219-230) */
  static encodeTransfers(transfers: HolidayTransferEntry[]): string {
    const items: string[] = [];
    for (const t of transfers) {
      const src: string = JSON.stringify(t.sourceDate);
      const dst: string = JSON.stringify(t.targetDate);
      const seg: string = JSON.stringify(t.segmentId);
      items.push(`{"sourceDate":${src},"targetDate":${dst},"segmentId":${seg}}`);
    }
    return `[${items.join(',')}]`;
  }

  /** JSON → 映射列表(坏行跳过; 同 sourceDate 只留最后一条; 解析失败返回空) */
  static decodeTransfers(json: string): HolidayTransferEntry[] {
    const out: HolidayTransferEntry[] = [];
    let arr: Object[] = [];
    try {
      arr = JSON.parse(json) as Object[];
    } catch (e) {
      return out;
    }
    if (!Array.isArray(arr)) {
      return out;
    }
    // 同 sourceDate 只留最后一条 — 对齐 Android linkedMapOf 覆盖语义
    const bySource: Map<string, HolidayTransferEntry> = new Map<string, HolidayTransferEntry>();
    for (const item of arr) {
      const obj: Record<string, Object> = item as Record<string, Object>;
      const srcRaw: string = (obj['sourceDate'] as string) ?? '';
      const dstRaw: string = (obj['targetDate'] as string) ?? '';
      const seg: string = (obj['segmentId'] as string) ?? '';
      if (!isValidYmd(srcRaw) || !isValidYmd(dstRaw)) {
        continue;
      }
      bySource.set(srcRaw, new HolidayTransferEntry(srcRaw, dstRaw, seg));
    }
    bySource.forEach((v: HolidayTransferEntry): void => {
      out.push(v);
    });
    out.sort((a: HolidayTransferEntry, b: HolidayTransferEntry): number => {
      if (a.sourceDate < b.sourceDate) {
        return -1;
      }
      return a.sourceDate > b.sourceDate ? 1 : 0;
    });
    return out;
  }
}

/** 'yyyy-MM-dd' 严格形状 + 数值合法性 (对齐 Android LocalDate.parse 的抛错分支) */
function isValidYmd(text: string): boolean {
  if (parseYmd(text) === null) {
    return false;
  }
  const parts: string[] = text.split('-');
  return parts[0].length === 4 && parts[1].length === 2 && parts[2].length === 2;
}

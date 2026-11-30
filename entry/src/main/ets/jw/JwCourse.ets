/**
 * 解析中间结构：教务系统 HTML 解析后的一条课程记录
 *
 * 此结构是 wakeup (Apache-2.0) `Course` 数据类的精简复刻。
 * 字段名/语义与 wakeup 原版保持一致，方便直接喂给 JwParser 的子类
 * （如 JwQzParser / JwQzCrazyParser）。
 *
 * 后续通过 JwImportViewModel.toCourseEntities 转成 CourseEntity
 */
export interface JwCourse {
  name: string;
  room: string;
  teacher: string;
  /** 星期：1=周一 .. 7=周日 */
  day: number;
  /** 开始节次（1-based） */
  startNode: number;
  /** 结束节次（1-based），startNode <= endNode */
  endNode: number;
  /** 开始周（1-based） */
  startWeek: number;
  /** 结束周（1-based），startWeek <= endWeek */
  endWeek: number;
  /** 0=每周 1=单周 2=双周 */
  type: number;
  /** Actual clock times supplied by the school; empty for period-only schedules. */
  startTime?: string;
  endTime?: string;
  /** 学分 — Android Float; undefined 与 Android 默认 0f 等价。 */
  credit?: number;
  note?: string;
}

/**
 * 创建 JwCourse 的工厂函数，提供默认值。
 * 必填字段：name, day, startNode, endNode, startWeek, endWeek
 */
export function createJwCourse(
  name: string,
  day: number,
  startNode: number,
  endNode: number,
  startWeek: number,
  endWeek: number,
  type: number = 0,
  room: string = '',
  teacher: string = '',
  startTime: string = '',
  endTime: string = '',
  credit: number = 0,
  note: string = ''
): JwCourse {
  return {
    name: name,
    room: room,
    teacher: teacher,
    day: day,
    startNode: startNode,
    endNode: endNode,
    startWeek: startWeek,
    endWeek: endWeek,
    type: type,
    startTime: startTime,
    endTime: endTime,
    credit: credit,
    note: note
  };
}

/** Android JwCourse.hasActualTime 等价。 */
export function jwCourseHasActualTime(course: JwCourse): boolean {
  const startTime: string = course.startTime === undefined ? '' : course.startTime;
  const endTime: string = course.endTime === undefined ? '' : course.endTime;
  return startTime.length > 0 && endTime.length > 0;
}

/** Android JwCourse.isValidTimeRange 逐字符同 regex (matchEntire → ^...$ 锚定)。 */
const CLOCK_TIME_SRC: string = '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$';

export function jwCourseIsValidTimeRange(start: string, end: string): boolean {
  const clockTime: RegExp = new RegExp(CLOCK_TIME_SRC);
  return clockTime.test(start) && clockTime.test(end) && start < end;
}

/**
 * 从 JSON 对象构造 JwCourse（对应 Kotlin data class 构造 + 字段名映射）。
 *
 * 使用方式：
 *   const json = JSON.parse(source) as Record<string, Object>;
 *   const course = fromJsonJwCourse(json);
 *
 * 支持多种教务系统字段名（正方/wisedu/URP 通用字段映射）。
 */
export function fromJsonJwCourse(obj: Record<string, Object>): JwCourse | null {
  const name = firstStr(obj, 'KCM', 'kcmc', 'kcm', 'kc_mc', 'courseName', 'rlkcmc', 'jxbmc');
  if (name.trim().length === 0) {
    return null;
  }
  const day = firstInt(obj, 'SKXQ', 'kcxq', 'xq', 'xqj', 'classDay', 'skxq');
  if (day === null) {
    return null;
  }
  const startNode = firstInt(obj, 'KSJC', 'ksjcsd', 'ksjc', 'jc', 'classSessions', 'ksjcd');
  if (startNode === null) {
    return null;
  }
  const endNodeRaw = firstInt(obj, 'JSJC', 'jsjcsd', 'jsjc', 'jsjssd', 'continuingSession');
  const endNode = endNodeRaw !== null
    ? (endNodeRaw < startNode ? startNode : endNodeRaw)
    : (startNode + 1);
  const teacher = firstStr(obj, 'SKJS', 'jsxm', 'jsmc', 'teacher', 'attendClassTeacher', 'skjs');
  const room = firstStr(obj, 'JASMC', 'jasmc', 'classroomName', 'jxlh', 'jasdm');
  return createJwCourse(
    name,
    clamp(day, 1, 7),
    Math.max(startNode, 1),
    Math.max(endNode, startNode),
    1, 20, 0, // startWeek/endWeek/type 由调用方按周次字段单独计算
    room, teacher
  );
}

// ─── fromJson 内部辅助函数 ───────────────────────────────

function firstStr(o: Record<string, Object>, ...keys: string[]): string {
  for (const k of keys) {
    const v = o[k];
    if (v !== undefined && v !== null) {
      const s = String(v).trim();
      if (s.length > 0) {
        return s;
      }
    }
  }
  return '';
}

function firstInt(o: Record<string, Object>, ...keys: string[]): number | null {
  for (const k of keys) {
    const v = o[k];
    if (v === undefined || v === null) {
      continue;
    }
    if (typeof v === 'number') {
      return v as number;
    }
    const s = String(v).trim();
    if (s.length > 0) {
      const n = parseInt(s, 10);
      if (!isNaN(n)) {
        return n;
      }
    }
  }
  return null;
}

function clamp(n: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, n));
}
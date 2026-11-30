/**
 * ImportSelectionGroup — 导入勾选分组 (1:1 翻译 Android ui/screen/imports/CourseSelectionSheet.kt)
 *
 * 分组键口径 (Android importCourseGroupKey):
 *   - groupId 权威非空 → 直接用 groupId 原值 (不 trim, 与 Android ifBlank 语义一致)
 *   - groupId 为空白 → 回落到 "name:" + trim(课程名) + "|" + trim(教师)
 * 保证解析产物在「勾选」与「按勾选过滤」两侧得到同一稳定键 (纯函数, 不依赖对象身份)。
 *
 * 分组聚合口径 (Android groupCoursesForImportSelection):
 *   - 地点列表 = 所有行的 room 去空白 → 去重 → 升序
 *   - 组标题/教师取该组第一行
 *   - 组之间按课程名忽略大小写升序
 */

import { CourseEntity } from '../model/ScheduleData';

/** 一组待勾选的课程 — 对齐 Android ImportCourseGroup */
export class ImportCourseGroup {
  /** 分组键 (importCourseGroupKey 的值), 勾选与过滤两侧共用 */
  id: string = '';
  /** 课程名 (取该组第一行) */
  courseName: string = '';
  /** 教师 (取该组第一行) */
  teacher: string = '';
  /** 上课地点 (去重升序) */
  rooms: string[] = [];
  /** 该组的全部上课安排 */
  rows: CourseEntity[] = [];

  constructor(id: string = '', courseName: string = '', teacher: string = '',
    rooms: string[] = [], rows: CourseEntity[] = []) {
    this.id = id;
    this.courseName = courseName;
    this.teacher = teacher;
    this.rooms = rooms;
    this.rows = rows;
  }
}

/**
 * 导入勾选的分组键 — 对齐 Android importCourseGroupKey。
 *
 * groupId 权威非空时按 groupId; 空 groupId 按 (课程名+教师) 兜底。
 */
export function importCourseGroupKey(course: CourseEntity): string {
  if (course.groupId.trim().length > 0) {
    return course.groupId;
  }
  return 'name:' + course.courseName.trim() + '|' + course.teacher.trim();
}

/**
 * 把解析产物按导入勾选口径分组 — 对齐 Android groupCoursesForImportSelection。
 */
export function groupCoursesForImportSelection(courses: CourseEntity[]): ImportCourseGroup[] {
  const buckets: Map<string, CourseEntity[]> = new Map<string, CourseEntity[]>();
  const order: string[] = [];
  for (const c of courses) {
    const key: string = importCourseGroupKey(c);
    let bucket: CourseEntity[] | undefined = buckets.get(key);
    if (bucket === undefined) {
      bucket = [];
      buckets.set(key, bucket);
      order.push(key);
    }
    bucket.push(c);
  }

  const groups: ImportCourseGroup[] = [];
  for (const key of order) {
    const rows: CourseEntity[] | undefined = buckets.get(key);
    if (rows === undefined || rows.length === 0) {
      continue;
    }
    // 地点: trim → 去重 → 升序 (Android: map{trim}.filter{非空}.distinct().sorted())
    const roomSet: Map<string, boolean> = new Map<string, boolean>();
    for (const row of rows) {
      const room: string = row.room.trim();
      if (room.length === 0) {
        continue;
      }
      if (!roomSet.has(room)) {
        roomSet.set(room, true);
      }
    }
    const rooms: string[] = Array.from(roomSet.keys()).sort();
    groups.push(new ImportCourseGroup(key, rows[0].courseName, rows[0].teacher, rooms, rows));
  }

  // 按课程名排序 (Android: sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER)))
  groups.sort((a: ImportCourseGroup, b: ImportCourseGroup): number => {
    const x: string = a.courseName.toLowerCase();
    const y: string = b.courseName.toLowerCase();
    if (x < y) {
      return -1;
    }
    if (x > y) {
      return 1;
    }
    return 0;
  });
  return groups;
}

/**
 * 按勾选结果过滤课程 — 对齐 Android 调用点
 * `parseResult.courses.filter { importCourseGroupKey(it) in selectedKeys }`。
 */
export function filterCoursesBySelectedKeys(courses: CourseEntity[], selectedKeys: string[]): CourseEntity[] {
  const result: CourseEntity[] = [];
  for (const c of courses) {
    if (selectedKeys.indexOf(importCourseGroupKey(c)) >= 0) {
      result.push(c);
    }
  }
  return result;
}

/**
 * ImportGroupPolicy — 导入分组策略 (1:1 翻译 Android data/repository/NewTableImport.kt)
 *
 * 三条口径, 缺一不可:
 *   1. 认亲(spec §2.4): 全库同名课继承旧 groupId, 颜色跨导入/跨表不变。
 *   2. 行自带 gid: 解析端已生成的 groupId(sleepy-v1 token 分区)在认亲未命中时原样保留,
 *      不能再按课名归并(否则同名不同 token 的分区会被静默合并, 分区往返被破坏)。
 *   3. 新 UUID: 认亲没命中、行也没带 gid 时, 生成一个新的 groupId。
 *
 * 命中优先级: 全库名册 > 行自带 gid > 新 UUID。
 */

import { CourseEntity } from '../model/ScheduleData';

/**
 * 认亲/分组共用的身份 key — trim + 空白折叠 + 小写。
 * 对齐 Android NewTableImport.importNameKey。
 */
export function importNameKey(courseName: string): string {
  return courseName.trim().replace(new RegExp('\\s+', 'g'), ' ').toLowerCase();
}

/**
 * 全库 (规范化课程名 → groupId) 名册 — 认亲输入。
 * 同名冲突取首个(调用方按 id 升序喂 getAll(), 结果确定)。
 * 对齐 Android NewTableImport.knownNameToGroupId。
 */
export function knownNameToGroupId(existingRows: CourseEntity[]): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  for (const row of existingRows) {
    if (row.groupId.trim().length === 0) continue;
    const key: string = importNameKey(row.courseName);
    if (key.length > 0 && !map.has(key)) {
      map.set(key, row.groupId);
    }
  }
  return map;
}

/** 新 groupId 生成器 — 注入以便测试确定性 */
export type GroupIdFactory = () => string;

/**
 * 给导入的课程分组 — 对齐 Android NewTableImport.normalizedImportGroups。
 *
 * 每一行的 groupId 依次取:
 *   认亲名册命中 → 行自带 gid(非空时) → 新 UUID。
 * 认亲未命中且行自带 gid 为空时, 同名课程共享本次导入内生成的那个 UUID。
 *
 * @param courses 待分组的课程
 * @param knownNameToGroup 认亲名册 (全库同名课 → 旧 groupId)
 * @param newGroupId 新 groupId 生成器
 */
export function normalizedImportGroups(
  courses: CourseEntity[],
  knownNameToGroup: Map<string, string> = new Map<string, string>(),
  newGroupId: GroupIdFactory
): CourseEntity[] {
  const nameToGroupId: Map<string, string> = new Map<string, string>();
  const result: CourseEntity[] = [];
  for (const c of courses) {
    const key: string = importNameKey(c.courseName);
    let gid: string = '';
    const known: string | undefined = knownNameToGroup.get(key);
    if (known !== undefined && known.length > 0) {
      gid = known;
    } else if (c.groupId.trim().length > 0) {
      gid = c.groupId;
    } else {
      const cached: string | undefined = nameToGroupId.get(key);
      if (cached !== undefined) {
        gid = cached;
      } else {
        gid = newGroupId();
        nameToGroupId.set(key, gid);
      }
    }
    result.push(withGroupId(c, gid));
  }
  return result;
}

/**
 * 复制课程并替换 groupId — 保持不可变语义(不改动调用方传入的实体)。
 */
export function withGroupId(course: CourseEntity, groupId: string): CourseEntity {
  return new CourseEntity({
    id: course.id,
    groupId: groupId,
    tableId: course.tableId,
    courseName: course.courseName,
    teacher: course.teacher,
    room: course.room,
    note: course.note,
    alias: course.alias,
    day: course.day,
    startNode: course.startNode,
    step: course.step,
    startWeek: course.startWeek,
    endWeek: course.endWeek,
    type: course.type,
    selectedWeeks: course.selectedWeeks,
    color: course.color,
    colorMode: course.colorMode,
    ownTime: course.ownTime,
    isIrregularNode: course.isIrregularNode,
    isIrregularTime: course.isIrregularTime,
    startTime: course.startTime,
    endTime: course.endTime,
    credit: course.credit,
    level: course.level,
    fixedDate: course.fixedDate
  });
}

/**
 * 导入课程改绑到新表时的 groupId 重映射 — 对齐 Android appendImportedCourses 的 prepared 构造。
 *
 * 导入进来的组不能和目标表里已有的组合并:
 *   - 原 groupId 为空 → 新 UUID
 *   - 原 groupId 非空 → 按原 groupId 映射出一个新 UUID(保留分组结构, 不保留字面 gid)
 */
export function remapImportedGroups(courses: CourseEntity[], newGroupId: GroupIdFactory): CourseEntity[] {
  const groups: Map<string, string> = new Map<string, string>();
  const result: CourseEntity[] = [];
  for (const c of courses) {
    let gid: string = '';
    if (c.groupId.trim().length === 0) {
      gid = newGroupId();
    } else {
      const existing: string | undefined = groups.get(c.groupId);
      if (existing !== undefined) {
        gid = existing;
      } else {
        gid = newGroupId();
        groups.set(c.groupId, gid);
      }
    }
    result.push(withGroupId(c, gid));
  }
  return result;
}

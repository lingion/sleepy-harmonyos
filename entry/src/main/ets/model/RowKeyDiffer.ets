/**
 * RowKeyDiffer — 行级 diff/patch, 课程编辑器保存路径核心。
 *
 * 移植自 Android 真源:
 *   data/diff/RowKey.kt        (行身份键)
 *   RowKeyDiffer.kt            (diff 算法)
 *
 * 算法 (issue#22):
 *   1. 按 groupId 分桶 (server / draft 双侧)
 *   Android: server.groupBy { it.groupId } / drafts.groupBy { it.groupId }
 *   2. 每桶内用 RowKey 比对
 *      - draft 有 server 匹配 → update (保留 server 的 id)
 *      - draft 无 server 匹配 → insert (id=0 自增)
 *      - server 无 draft 匹配 → delete (server.id)
 *   3. groupId="" 走兜底: draft 全 insert, server 全 delete (RowKeyDiffer.kt:32-39)
 *
 * 附: 实体等值比较器段 — Android data class 结构化 equals 的鸿蒙对应物,
 * saveCourseDraft 的 expected 快照校验用它逐字段比对 (Room/Compose 侧
 * 比较的是数据类 equals, 鸿蒙实体是无 equals 的普通类, 必须显式比较)。
 */

import { CourseEntity, TimeTableEntity } from './ScheduleData';
import { PeriodTableEntity } from './PeriodTableData';

/**
 * 行身份键 — 区分「是不是同一行」的最小集合。
 * room/teacher 进 key — 同名课不同地点/老师视为不同行;
 * colorMode/color/note 不进 key — 改字段原地 update, 不能删+插 (Android RowKey.kt:8-10)。
 */
export class RowKey {
  day: number;
  startNode: number;
  step: number;
  startWeek: number;
  endWeek: number;
  type: number;
  room: string;
  teacher: string;
  fixedDate: string | null;

  constructor(day: number, startNode: number, step: number, startWeek: number,
    endWeek: number, type: number, room: string, teacher: string, fixedDate: string | null) {
    this.day = day;
    this.startNode = startNode;
    this.step = step;
    this.startWeek = startWeek;
    this.endWeek = endWeek;
    this.type = type;
    this.room = room;
    this.teacher = teacher;
    this.fixedDate = fixedDate;
  }

  /** Android RowKey.of(c) (RowKey.kt:24-34) */
  static of(c: CourseEntity): RowKey {
    return new RowKey(c.day, c.startNode, c.step, c.startWeek, c.endWeek,
      c.type, c.room, c.teacher, c.fixedDate);
  }

  /** data-class equals 对应物 — 逐字段 */
  equals(o: RowKey): boolean {
    return this.day === o.day && this.startNode === o.startNode && this.step === o.step
      && this.startWeek === o.startWeek && this.endWeek === o.endWeek && this.type === o.type
      && this.room === o.room && this.teacher === o.teacher && this.fixedDate === o.fixedDate;
  }

  /** ArkTS Map 键需值语义 — 九字段 JSON 序列化, Kotlin data class 结构化 equals 的无损对应物
   *  (旧竖线拼接存在 room/teacher 携竖线碰撞与 fixedDate null/空串折叠两个有损域, 已修正并记档) */
  keyString(): string {
    return JSON.stringify([this.day, this.startNode, this.step, this.startWeek, this.endWeek,
      this.type, this.room, this.teacher, this.fixedDate]);
  }
}

/** diff 三件: 新增行 / 更新行 (已带 server id) / 待删行 id (RowKeyDiffer.kt:20 返回类型) */
export class DiffResult {
  toInsert: CourseEntity[];
  toUpdate: CourseEntity[];
  toDelete: number[];

  constructor(toInsert: CourseEntity[], toUpdate: CourseEntity[], toDelete: number[]) {
    this.toInsert = toInsert;
    this.toUpdate = toUpdate;
    this.toDelete = toDelete;
  }
}

/** 比较除 id/groupId/RowKey 包含字段外的其他字段是否相同 (RowKeyDiffer.kt:73-87) */
function fieldsDiffer(a: CourseEntity, b: CourseEntity): boolean {
  if (a.courseName !== b.courseName) return true;
  // 别名是展示数据不进 key, 改别名仍需 update (RowKeyDiffer.kt:75)
  if (a.alias !== b.alias) return true;
  if (a.note !== b.note) return true;
  if (a.color !== b.color) return true;
  if (a.colorMode !== b.colorMode) return true;
  if (a.ownTime !== b.ownTime) return true;
  if (a.startTime !== b.startTime) return true;
  if (a.endTime !== b.endTime) return true;
  if (a.credit !== b.credit) return true;
  if (a.level !== b.level) return true;
  if (a.tableId !== b.tableId) return true;
  // 自选周首尾不变、只改中间周时身份键完全相同, 不比这里就会被当成没有改动而丢掉
  if (a.selectedWeeks !== b.selectedWeeks) return true;
  if (a.isIrregularNode !== b.isIrregularNode) return true;
  if (a.isIrregularTime !== b.isIrregularTime) return true;
  return false;
}

/**
 * 行级 diff (RowKeyDiffer.kt:20-70)。drafts 为保存调用每次新建的实体,
 * 原地改 id 与 Kotlin copy(id=) 语义等价。
 */
export function diff(drafts: CourseEntity[], server: CourseEntity[]): DiffResult {
  const inserts: CourseEntity[] = [];
  const updates: CourseEntity[] = [];
  const deletes: number[] = [];

  // 按 groupId 分桶 (RowKeyDiffer.kt:26-27)
  const serverByGroup: Map<string, CourseEntity[]> = new Map();
  for (const c of server) {
    const bucket: CourseEntity[] | undefined = serverByGroup.get(c.groupId);
    if (bucket === undefined) { serverByGroup.set(c.groupId, [c]); } else { bucket.push(c); }
  }
  const draftByGroup: Map<string, CourseEntity[]> = new Map();
  for (const c of drafts) {
    const bucket: CourseEntity[] | undefined = draftByGroup.get(c.groupId);
    if (bucket === undefined) { draftByGroup.set(c.groupId, [c]); } else { bucket.push(c); }
  }

  // 全部组 id 并集 (Android: serverByGroup.keys + draftByGroup.keys)
  const allGroups: string[] = [];
  serverByGroup.forEach((_v: CourseEntity[], k: string): void => {
    allGroups.push(k);
  });
  for (const k of draftByGroup.keys()) {
    if (!allGroups.includes(k)) { allGroups.push(k); }
  }

  for (const gid of allGroups) {
    if (gid.trim().length === 0) {
      // 旧 groupId="" 兜底: 整组 insert + 整组 delete (RowKeyDiffer.kt:32-39)
      const s = serverByGroup.get(gid) ?? [];
      const d = draftByGroup.get(gid) ?? [];
      for (const row of d) { row.id = 0; inserts.push(row); }
      for (const row of s) { deletes.push(row.id); }
      continue;
    }

    const s = serverByGroup.get(gid) ?? [];
    const d = draftByGroup.get(gid) ?? [];

    const sKeys: Map<string, CourseEntity> = new Map();
    for (const row of s) { sKeys.set(RowKey.of(row).keyString(), row); }
    const dKeys: Map<string, CourseEntity> = new Map();
    for (const row of d) { dKeys.set(RowKey.of(row).keyString(), row); }

    // Android RowKeyDiffer.kt:49 遍历的是 dKeyToCourse 去重映射 (associateBy 同键后写覆盖前写):
    // 每键至多一行 insert/update, 内容取该键最后一次出现的草稿行; 遍历原始列表会把同键重复行双写入库。
    dKeys.forEach((row: CourseEntity, key: string): void => {
      const serverCourse: CourseEntity | undefined = sKeys.get(key);
      if (serverCourse === undefined) {
        row.id = 0;
        inserts.push(row);
      } else if (fieldsDiffer(serverCourse, row)) {
        row.id = serverCourse.id;
        updates.push(row);
      }
      // else 完全相同 → 跳过 (RowKeyDiffer.kt:56)
    });
    sKeys.forEach((serverCourse: CourseEntity, keyStr: string): void => {
      if (!dKeys.has(keyStr)) { deletes.push(serverCourse.id); }
    });
  }

  return new DiffResult(inserts, updates, deletes);
}

// ═══════════════════════════════════════════════════════
//  实体等值比较器 — Android data class equals 对应物
// ═══════════════════════════════════════════════════════

/** CourseEntity 逐字段等值 (含 id) — Android data class equals */
export function courseEquals(a: CourseEntity, b: CourseEntity): boolean {
  return a.id === b.id && a.groupId === b.groupId && a.tableId === b.tableId
    && a.courseName === b.courseName && a.teacher === b.teacher && a.room === b.room
    && a.note === b.note && a.alias === b.alias && a.day === b.day
    && a.startNode === b.startNode && a.step === b.step
    && a.startWeek === b.startWeek && a.endWeek === b.endWeek && a.type === b.type
    && a.selectedWeeks === b.selectedWeeks
    && a.color === b.color && a.colorMode === b.colorMode && a.ownTime === b.ownTime
    && a.isIrregularNode === b.isIrregularNode && a.isIrregularTime === b.isIrregularTime
    && a.startTime === b.startTime && a.endTime === b.endTime
    && a.credit === b.credit && a.level === b.level && a.fixedDate === b.fixedDate;
}

/** 列表逐位等值 — Android List<CourseEntity> equals (两侧同排序则逐位同) */
export function courseListEquals(a: CourseEntity[], b: CourseEntity[]): boolean {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) {
    if (!courseEquals(a[i], b[i])) return false;
  }
  return true;
}

/** TimeTableEntity 逐字段等值 (含 id/createdAt) — Android data class equals */
export function tableEquals(a: TimeTableEntity, b: TimeTableEntity): boolean {
  return a.id === b.id && a.name === b.name && a.startDate === b.startDate
    && a.maxWeek === b.maxWeek && a.nodesPerDay === b.nodesPerDay
    && a.timeJson === b.timeJson && a.color === b.color && a.isDefault === b.isDefault
    && a.smartConfigJson === b.smartConfigJson && a.createdAt === b.createdAt
    && a.periodTableId === b.periodTableId
    && a.preBindSnapshotJson === b.preBindSnapshotJson
    && a.reminderEnabled === b.reminderEnabled
    && a.reminderOverride === b.reminderOverride
    && a.importSourceJson === b.importSourceJson
    && a.jwSchoolSourceJson === b.jwSchoolSourceJson
    && a.jwSchoolSourceVerified === b.jwSchoolSourceVerified;
}

/**
 * 保存校验用的课表等值。绑定作息后, 课表行自带的节次数/时间表/智能配置只是兼容旧值,
 * 页面传来的是套用作息后的值, 逐字段比必然不等; 这三项由 periodEquals 比作息行负责。
 */
export function tableEqualsForSave(live: TimeTableEntity, expected: TimeTableEntity): boolean {
  if (live.periodTableId === null) return tableEquals(live, expected);
  return tableEquals(live,
    expected.withPeriodFields(live.nodesPerDay, live.timeJson, live.smartConfigJson));
}

/** PeriodTableEntity 逐字段等值 — 保存校验覆盖绑定作息的并发改动 */
export function periodEquals(a: PeriodTableEntity, b: PeriodTableEntity): boolean {
  return a.id === b.id && a.name === b.name && a.nodesPerDay === b.nodesPerDay
    && a.timeJson === b.timeJson && a.smartConfigJson === b.smartConfigJson
    && a.comboScheduleJson === b.comboScheduleJson && a.createdAt === b.createdAt
    && a.updatedAt === b.updatedAt;
}
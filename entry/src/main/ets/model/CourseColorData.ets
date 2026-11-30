/**
 * CourseColorData — 课程持久色相实体
 *
 * 移植自 Android `data/entity/CourseColorEntity.kt`
 * (spec docs/architecture/spec-course-color-harmony-2026-10-18.md §3.1)。
 *
 * 颜色绑定 groupId(课程身份标识), 跨导入/改名稳定 —— 重导入经认亲继承旧
 * groupId 即命中旧 hue; 改名同 row 同 gid 不动。
 *
 * tableKey 现阶段恒为 GLOBAL_TABLE_KEY: hue 跟课组走、与课表无关;
 * 主键保留该维度, 未来「每课表独立配色」直接启用, 不动 schema。
 */

export interface CourseColorInit {
  tableKey?: string;
  groupId?: string;
  hue?: number;
}

/** 全局配色表键 — hue 与课表无关时的固定维度值 */
export const GLOBAL_TABLE_KEY: string = '__global__';

export class CourseColorEntity {
  tableKey: string = GLOBAL_TABLE_KEY;
  /** 课程组 ID */
  groupId: string = '';
  /** 色相角 (0..360) */
  hue: number = 0;

  constructor(init?: CourseColorInit) {
    if (init) {
      if (init.tableKey !== undefined) this.tableKey = init.tableKey;
      if (init.groupId !== undefined) this.groupId = init.groupId;
      if (init.hue !== undefined) this.hue = init.hue;
    }
  }

  /** 从关系型数据库行构造 */
  static fromRow(row: Record<string, Object>): CourseColorEntity {
    return new CourseColorEntity({
      tableKey: (row['tableKey'] as string) || GLOBAL_TABLE_KEY,
      groupId: (row['groupId'] as string) || '',
      hue: (row['hue'] as number) ?? 0
    });
  }
}

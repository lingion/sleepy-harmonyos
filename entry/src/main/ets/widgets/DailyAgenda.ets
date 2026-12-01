/**
 * DailyAgenda — 每日摘要的多表议程聚合(Android #143)
 *
 * 移植自 Android 真源 widget/notification/DailyAgenda.kt:
 *   DailyAgendaItem / DailyAgenda / buildDailyAgenda / notificationLine / notificationSources。
 * Android 侧 DailyAgendaLoader 用它把"所有开启提醒的课表"当天的课聚合、去重、
 * 排序、来源标注, 供每日摘要/明日预告通知消费; 鸿蒙端由 CourseNotificationScheduler
 * 的 buildSummaryContent 消费同一套逻辑。
 *
 * Android 的 Identity 合并语义(1:1):
 *   同一日期内, 开始/结束时间、课名、教室、老师完全一致且字段完整(end>start,
 *   name/room 非空)的课次合并为一组; 组内不重复收同一张表的课;
 *   字段不完整(缺时间或缺课名/教室)的行永不合并。
 */

import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';

/** 一条议程条目的单表来源 — 对齐 Android DailyScheduleEntry 的消费面(table + course + 时间) */
export class DailyAgendaSource {
  table: TimeTableEntity;
  course: CourseEntity;
  /** 冗余承载 table.id — ArkTS 类成员须显式声明 */
  tableId: number;
  /** "HH:mm", 空串 = 时间待定 */
  startTime: string;
  /** "HH:mm", 空串 = 取不到 */
  endTime: string;

  constructor(table: TimeTableEntity, course: CourseEntity, startTime: string, endTime: string) {
    this.table = table;
    this.course = course;
    this.tableId = table.id;
    this.startTime = startTime;
    this.endTime = endTime;
  }
}

/** 一个合并后的议程条目 — 对齐 Android DailyAgendaItem */
export class DailyAgendaItem {
  sources: DailyAgendaSource[] = [];

  /** 通知行 — 对齐 Android DailyAgendaItem.notificationLine(unknownTime/unknownRoom/sourceLabels) */
  notificationLine(unknownTime: string, unknownRoom: string, sourceLabels: Map<number, string>): string {
    const first: DailyAgendaSource | undefined = this.sources[0];
    if (first === undefined) return '';
    const start: string = first.startTime !== '' ? first.startTime : unknownTime;
    const room: string = first.course.room.trim() !== '' ? first.course.room : unknownRoom;
    const sourceParts: string[] = [];
    for (const s of this.sources) {
      const label: string | undefined = sourceLabels.get(s.tableId);
      if (label !== undefined) sourceParts.push(label);
    }
    const line: string = `${start} · ${first.course.courseName} · ${room}`;
    return sourceParts.length > 0 ? `${line}〔${sourceParts.join('／')}〕` : line;
  }
}

/** 聚合后的当日议程 — 对齐 Android DailyAgenda */
export class DailyAgenda {
  items: DailyAgendaItem[] = [];
  /** 参与来源的表(开启提醒的全部表, 供标注) — 对齐 Android sourceTables */
  sourceTables: TimeTableEntity[] = [];

  /** 条目涉及的不同表数 — 对齐 Android DailyAgenda.tableCount */
  get tableCount(): number {
    const ids: Set<number> = new Set<number>();
    for (const item of this.items) {
      for (const s of item.sources) {
        ids.add(s.tableId);
      }
    }
    return ids.size;
  }
}

/**
 * 议程聚合 — 对齐 Android buildDailyAgenda(date, summary, sourceTables)。
 *
 * @param courses 当日全部候选课次(来自各提醒课表, 已按表取课)
 * @param starts 与 courses 同序的开始 "HH:mm"(空串 = 时间待定)
 * @param ends   与 courses 同序的结束 "HH:mm"(空串 = 取不到)
 * @param tables  来源表列表(写入 agenda.sourceTables)
 * @param tableByCourseId course.id → 所属表
 */
export function buildDailyAgenda(
  courses: CourseEntity[],
  starts: string[],
  ends: string[],
  tables: TimeTableEntity[],
  tableByCourseId: Map<number, TimeTableEntity>
): DailyAgenda {
  const agenda: DailyAgenda = new DailyAgenda();
  agenda.sourceTables = tables;
  const items: DailyAgendaItem[] = [];
  // identityKey → 已建组下标列表 — 对齐 Android identities: MutableMap<Identity, MutableList<Int>>
  const identities: Map<string, number[]> = new Map<string, number[]>();
  for (let i = 0; i < courses.length; i++) {
    const course: CourseEntity = courses[i];
    const start: string = starts[i];
    const end: string = ends[i];
    const table: TimeTableEntity | undefined = tableByCourseId.get(course.id);
    if (table === undefined) continue;
    // Identity 完整性守卫 — 对齐 Android: start/end/名称/教室全齐才可能合并
    const identityKey: string =
      `${start}|${end}|${course.courseName}|${course.room}|${course.teacher}`;
    const complete: boolean = start !== '' && end !== '' && end > start &&
      course.courseName.trim() !== '' && course.room.trim() !== '';
    let mergedIndex: number = -1;
    if (complete) {
      const candidates: number[] | undefined = identities.get(identityKey);
      if (candidates !== undefined) {
        for (const idx of candidates) {
          const item: DailyAgendaItem = items[idx];
          let hasSameTable: boolean = false;
          for (const s of item.sources) {
            if (s.tableId === table.id) {
              hasSameTable = true;
              break;
            }
          }
          if (!hasSameTable) {
            mergedIndex = idx;
            break;
          }
        }
      }
    }
    if (mergedIndex >= 0) {
      items[mergedIndex].sources.push(new DailyAgendaSource(table, course, start, end));
    } else {
      const item: DailyAgendaItem = new DailyAgendaItem();
      item.sources.push(new DailyAgendaSource(table, course, start, end));
      if (complete) {
        const list: number[] | undefined = identities.get(identityKey);
        if (list === undefined) {
          identities.set(identityKey, [items.length]);
        } else {
          list.push(items.length);
        }
      }
      items.push(item);
    }
  }
  agenda.items = items;
  return agenda;
}

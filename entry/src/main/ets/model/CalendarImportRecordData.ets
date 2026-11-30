/**
 * CalendarImportRecordData — 系统日历导入记录实体
 *
 * 移植自 Android `data/entity/CalendarImportRecordEntity.kt`。
 *
 * 只记录由 Sleepy 创建的日历事件, 便于后续同步时避免重复创建。
 */

export interface CalendarImportRecordInit {
  id?: number;
  tableId?: number;
  courseId?: number;
  eventDate?: string;
  calendarId?: number;
  eventId?: number;
  batchId?: string;
  fingerprint?: string;
  alarmRequested?: boolean;
  createdAt?: number;
}

export class CalendarImportRecordEntity {
  id: number = 0;
  /** 所属课表 ID */
  tableId: number = 0;
  /** 所属课程 ID */
  courseId: number = 0;
  /** 事件日期 yyyy-MM-dd */
  eventDate: string = '';
  /** 系统日历 ID */
  calendarId: number = 0;
  /** 系统日历事件 ID */
  eventId: number = 0;
  /** 导入批次 ID */
  batchId: string = '';
  /** 事件指纹 */
  fingerprint: string = '';
  /** 是否已请求课前闹钟 */
  alarmRequested: boolean = false;
  createdAt: number = Date.now();

  constructor(init?: CalendarImportRecordInit) {
    if (init) {
      if (init.id !== undefined) this.id = init.id;
      if (init.tableId !== undefined) this.tableId = init.tableId;
      if (init.courseId !== undefined) this.courseId = init.courseId;
      if (init.eventDate !== undefined) this.eventDate = init.eventDate;
      if (init.calendarId !== undefined) this.calendarId = init.calendarId;
      if (init.eventId !== undefined) this.eventId = init.eventId;
      if (init.batchId !== undefined) this.batchId = init.batchId;
      if (init.fingerprint !== undefined) this.fingerprint = init.fingerprint;
      if (init.alarmRequested !== undefined) this.alarmRequested = init.alarmRequested;
      if (init.createdAt !== undefined) this.createdAt = init.createdAt;
    }
  }

  /** 从关系型数据库行构造 */
  static fromRow(row: Record<string, Object>): CalendarImportRecordEntity {
    return new CalendarImportRecordEntity({
      id: row['id'] as number,
      tableId: row['tableId'] as number,
      courseId: row['courseId'] as number,
      eventDate: (row['eventDate'] as string) || '',
      calendarId: row['calendarId'] as number,
      eventId: row['eventId'] as number,
      batchId: (row['batchId'] as string) || '',
      fingerprint: (row['fingerprint'] as string) || '',
      alarmRequested: Number(row['alarmRequested']) === 1,
      createdAt: (row['createdAt'] as number) ?? 0
    });
  }
}

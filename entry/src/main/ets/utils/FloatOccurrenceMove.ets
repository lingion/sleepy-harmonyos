/**
 * FloatOccurrenceMove — 网格拖拽换位的判定与编辑副本, 对齐 Android FloatOccurrenceHandler.move。
 * 只算不写: 确认弹窗、冲突审批与落库由页面依次执行。
 */
import { CourseEntity, TimeSlotRow, TimeTableEntity } from '../model/ScheduleData';
import { CourseOccurrence, CourseOccurrences, copyCourse } from '../model/CourseOccurrence';
import { dateOfWeek, fullDate } from './DateUtils';
import { parseTimeSlotRows } from './TimeTableUtils';
import { HolidayTransferEntry } from './WeekDisplayResolver';

export class FloatMovePlan {
  /** 库中原行 */
  original: CourseEntity;
  /** 被拖的那一次课, 按起拖周取 */
  occurrence: CourseOccurrence;
  /** 原行按当前作息归一后的显示节次 */
  displayed: CourseEntity;
  /** 换好节次与时间的副本, 日期尚未落定 */
  edited: CourseEntity;
  targetDate: string = '';
  crossWeek: boolean = false;
  /** 位置有无变化; 无变化时不弹窗也不写库 */
  changed: boolean = false;
  /** 同一格只改持续节次 */
  spanOnly: boolean = false;

  constructor(original: CourseEntity, occurrence: CourseOccurrence, displayed: CourseEntity, edited: CourseEntity) {
    this.original = original;
    this.occurrence = occurrence;
    this.displayed = displayed;
    this.edited = edited;
  }
}

/**
 * table 传水合后的表 (节次时间按绑定作息); week 为松手周, sourceWeek 为起拖周。
 * 返回 null: 课已不在库中、当天被调休挪走, 或目标节次不在作息里。
 */
export function planFloatMove(snapshot: CourseEntity[], projected: CourseEntity, table: TimeTableEntity,
  transfers: HolidayTransferEntry[], week: number, sourceWeek: number,
  day: number, node: number, step: number): FloatMovePlan | null {
  const original: CourseEntity | undefined =
    snapshot.find((c: CourseEntity): boolean => c.id === projected.id);
  if (original === undefined || table.startDate === '' || node < 1 || step < 1) {
    return null;
  }
  const displayDate: string = fullDate(dateOfWeek(table.startDate, sourceWeek, projected.day));
  const occurrence: CourseOccurrence | null = CourseOccurrences.resolve(original, displayDate, transfers);
  if (occurrence === null) {
    return null;
  }
  const rows: TimeSlotRow[] = parseTimeSlotRows(table.timeJson);
  for (let n = node; n < node + step; n++) {
    if (!rows.some((r: TimeSlotRow): boolean => r.node === n)) {
      return null;
    }
  }
  const first: TimeSlotRow | undefined = rows.find((r: TimeSlotRow): boolean => r.node === node);
  const last: TimeSlotRow | undefined = rows.find((r: TimeSlotRow): boolean => r.node === node + step - 1);
  // 自定义时间的显示节次可能与存储节次不同, 原位判断按显示节次
  const displayed: CourseEntity = original.normalizeNode(table.timeJson);
  const custom: boolean = original.ownTime || original.isIrregularTime;
  const draft: CourseEntity = copyCourse(original);
  draft.startNode = node;
  draft.step = step;
  draft.ownTime = custom;
  draft.isIrregularTime = custom;
  draft.isIrregularNode = first !== undefined && first.edgeClass !== '';
  draft.startTime = custom && first !== undefined ? first.start : '';
  draft.endTime = custom && last !== undefined ? last.end : '';
  const plan: FloatMovePlan = new FloatMovePlan(original, occurrence, displayed, draft.normalizeNode(table.timeJson));
  plan.targetDate = fullDate(dateOfWeek(table.startDate, week, day));
  plan.crossWeek = week !== sourceWeek;
  plan.changed = plan.crossWeek || day !== projected.day
    || node !== displayed.startNode || step !== displayed.step;
  plan.spanOnly = !plan.crossWeek && day === projected.day && node === displayed.startNode;
  return plan;
}

import { CourseEntity, TimeSlotRow } from '../model/ScheduleData';
import { parseTimeSlotRows } from './TimeTableUtils';

function remapCourseNodes(startNode: number, step: number, oldTimeJson: string,
  newTimeJson: string): [number, number] {
  if (startNode < 1 || step < 1) {
    return [startNode, step];
  }
  const oldRows: TimeSlotRow[] = parseTimeSlotRows(oldTimeJson)
    .slice().sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  const newRows: TimeSlotRow[] = parseTimeSlotRows(newTimeJson)
    .slice().sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  const oldStartRow: TimeSlotRow | undefined =
    oldRows.find((row: TimeSlotRow): boolean => row.node === startNode);
  const oldEndRow: TimeSlotRow | undefined =
    oldRows.find((row: TimeSlotRow): boolean => row.node === startNode + step - 1);
  if (oldStartRow === undefined || oldEndRow === undefined ||
    oldStartRow.start.trim().length === 0 || oldEndRow.end.trim().length === 0) {
    return [startNode, step];
  }
  const firstIndex: number = newRows.findIndex(
    (row: TimeSlotRow): boolean => row.end > oldStartRow.start);
  if (firstIndex < 0) {
    return [startNode, step];
  }
  let lastIndex: number = -1;
  for (let index = newRows.length - 1; index >= 0; index--) {
    if (newRows[index].start < oldEndRow.end) {
      lastIndex = index;
      break;
    }
  }
  if (lastIndex < firstIndex) {
    return [startNode, step];
  }
  const firstNode: number = newRows[firstIndex].node;
  const lastNode: number = newRows[lastIndex].node;
  return [firstNode, lastNode - firstNode + 1];
}

export function remapRenumberedEdgeCourses(courses: CourseEntity[], oldTimeJson: string,
  newTimeJson: string): CourseEntity[] {
  const oldEdges: TimeSlotRow[] = parseTimeSlotRows(oldTimeJson)
    .filter((row: TimeSlotRow): boolean => row.edgeClass.length > 0);
  if (oldEdges.length === 0) {
    return courses;
  }
  const newEdges: TimeSlotRow[] = parseTimeSlotRows(newTimeJson)
    .filter((row: TimeSlotRow): boolean => row.edgeClass.length > 0);
  const identities: Map<number, number> = new Map<number, number>();
  for (const direction of ['before', 'after']) {
    const previous: TimeSlotRow[] = oldEdges
      .filter((row: TimeSlotRow): boolean => row.edgeClass === direction)
      .sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
    const next: TimeSlotRow[] = newEdges
      .filter((row: TimeSlotRow): boolean => row.edgeClass === direction)
      .sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
    if (previous.length === next.length) {
      for (let index = 0; index < previous.length; index++) {
        identities.set(previous[index].node, next[index].node);
      }
    } else {
      for (const oldEdge of previous) {
        let exactCount: number = 0;
        let match: TimeSlotRow | undefined = undefined;
        for (const edge of next) {
          if (edge.start === oldEdge.start && edge.end === oldEdge.end) {
            exactCount++;
            match = edge;
          }
        }
        if (exactCount === 1 && match !== undefined) identities.set(oldEdge.node, match.node);
      }
    }
  }
  return courses.map((course: CourseEntity): CourseEntity => {
    if (!course.isIrregularNode || course.step < 1) {
      return course;
    }
    const start: number | undefined = identities.get(course.startNode);
    if (start === undefined) {
      return course;
    }
    const end: number | undefined = identities.get(course.startNode + course.step - 1);
    if (end === undefined || end - start + 1 !== course.step) {
      return course;
    }
    return new CourseEntity({
      id: course.id, groupId: course.groupId, tableId: course.tableId,
      courseName: course.courseName, teacher: course.teacher, room: course.room,
      note: course.note, alias: course.alias, day: course.day,
      startNode: start, step: course.step, startWeek: course.startWeek,
      endWeek: course.endWeek, type: course.type, selectedWeeks: course.selectedWeeks,
      color: course.color, colorMode: course.colorMode, ownTime: course.ownTime,
      isIrregularNode: course.isIrregularNode, isIrregularTime: course.isIrregularTime,
      startTime: course.startTime, endTime: course.endTime, credit: course.credit,
      level: course.level, fixedDate: course.fixedDate
    });
  });
}

export { remapCourseNodes };

import { CourseEntity } from './ScheduleData';

export class CourseUpdateChanged {
  old: CourseEntity;
  fresh: CourseEntity;

  constructor(old: CourseEntity, fresh: CourseEntity) {
    this.old = old;
    this.fresh = fresh;
  }
}

export class CourseUpdateDiff {
  added: CourseEntity[];
  changed: CourseUpdateChanged[];
  removed: CourseEntity[];
  merged: CourseEntity[];

  constructor(added: CourseEntity[], changed: CourseUpdateChanged[],
    removed: CourseEntity[], merged: CourseEntity[]) {
    this.added = added;
    this.changed = changed;
    this.removed = removed;
    this.merged = merged;
  }
}

function identityKey(course: CourseEntity): string {
  return [
    course.courseName.trim().toLowerCase(), String(course.day), String(course.startNode),
    String(course.step), String(course.startWeek), String(course.endWeek), String(course.type)
  ].join('|');
}

function cloneCourse(course: CourseEntity): CourseEntity {
  return new CourseEntity({
    id: course.id, groupId: course.groupId, tableId: course.tableId,
    courseName: course.courseName, teacher: course.teacher, room: course.room,
    note: course.note, alias: course.alias, day: course.day,
    startNode: course.startNode, step: course.step, startWeek: course.startWeek,
    endWeek: course.endWeek, type: course.type, selectedWeeks: course.selectedWeeks,
    color: course.color, colorMode: course.colorMode, ownTime: course.ownTime,
    isIrregularNode: course.isIrregularNode, isIrregularTime: course.isIrregularTime,
    startTime: course.startTime, endTime: course.endTime,
    credit: course.credit, level: course.level, fixedDate: course.fixedDate
  });
}

function courseEqualsForDiff(left: CourseEntity, right: CourseEntity): boolean {
  return left.id === right.id && left.groupId === right.groupId
    && left.tableId === right.tableId && left.courseName === right.courseName
    && left.teacher === right.teacher && left.room === right.room
    && left.note === right.note && left.alias === right.alias
    && left.day === right.day && left.startNode === right.startNode
    && left.step === right.step && left.startWeek === right.startWeek
    && left.endWeek === right.endWeek && left.type === right.type
    && left.selectedWeeks === right.selectedWeeks && left.color === right.color
    && left.colorMode === right.colorMode && left.ownTime === right.ownTime
    && left.isIrregularNode === right.isIrregularNode
    && left.isIrregularTime === right.isIrregularTime
    && left.startTime === right.startTime && left.endTime === right.endTime
    && left.credit === right.credit && left.level === right.level
    && left.fixedDate === right.fixedDate;
}

function fallbackKey(course: CourseEntity): string {
  return course.courseName.trim().toLowerCase() + '|' + String(course.day);
}

export function diffImportedCourses(existing: CourseEntity[],
  incoming: CourseEntity[]): CourseUpdateDiff {
  const remaining: CourseEntity[] = existing.slice();
  const matches: Map<number, CourseEntity> = new Map<number, CourseEntity>();
  for (let index = 0; index < incoming.length; index++) {
    const fresh = incoming[index];
    const exactIndex = remaining.findIndex(
      (candidate: CourseEntity): boolean => identityKey(candidate) === identityKey(fresh));
    if (exactIndex >= 0) {
      matches.set(index, remaining[exactIndex]);
      remaining.splice(exactIndex, 1);
    }
  }

  const unmatchedGroups: Map<string, number[]> = new Map<string, number[]>();
  for (let index = 0; index < incoming.length; index++) {
    if (matches.has(index)) {
      continue;
    }
    const key = fallbackKey(incoming[index]);
    const group = unmatchedGroups.get(key);
    if (group) {
      group.push(index);
    } else {
      unmatchedGroups.set(key, [index]);
    }
  }
  unmatchedGroups.forEach((indices: number[], key: string): void => {
    if (indices.length !== 1) {
      return;
    }
    const candidates = remaining.filter(
      (candidate: CourseEntity): boolean => fallbackKey(candidate) === key);
    if (candidates.length === 1) {
      const candidateIndex = remaining.findIndex(
        (candidate: CourseEntity): boolean => fallbackKey(candidate) === key);
      matches.set(indices[0], remaining[candidateIndex]);
      remaining.splice(candidateIndex, 1);
    }
  });

  const groupsByName: Map<string, CourseEntity[]> = new Map<string, CourseEntity[]>();
  for (const course of existing) {
    const key = course.courseName.trim().toLowerCase();
    const rows = groupsByName.get(key);
    if (rows) {
      rows.push(course);
    } else {
      groupsByName.set(key, [course]);
    }
  }

  const added: CourseEntity[] = [];
  const changed: CourseUpdateChanged[] = [];
  const merged: CourseEntity[] = [];
  for (let index = 0; index < incoming.length; index++) {
    const fresh = incoming[index];
    const candidate = matches.get(index);
    if (candidate === undefined) {
      const groupRows = groupsByName.get(fresh.courseName.trim().toLowerCase()) || [];
      let inherited: CourseEntity | null = null;
      if (groupRows.length > 0) {
        const firstGroupId = groupRows[0].groupId;
        if (firstGroupId.trim().length > 0
          && groupRows.every((row: CourseEntity): boolean => row.groupId === firstGroupId)) {
          inherited = groupRows[0];
        }
      }
      const newRow = cloneCourse(fresh);
      newRow.id = 0;
      newRow.groupId = inherited !== null ? inherited.groupId : fresh.groupId;
      newRow.alias = inherited !== null ? inherited.alias : fresh.alias;
      const groupColorRow = inherited !== null
        ? groupRows.find((row: CourseEntity): boolean => row.colorMode === 0)
        : undefined;
      newRow.color = groupColorRow !== undefined ? groupColorRow.color : fresh.color;
      added.push(newRow);
      merged.push(newRow);
      continue;
    }

    const preserved = cloneCourse(fresh);
    preserved.id = candidate.id;
    preserved.groupId = candidate.groupId;
    preserved.alias = candidate.alias;
    preserved.note = candidate.note;
    preserved.color = candidate.color;
    preserved.colorMode = candidate.colorMode;
    preserved.ownTime = candidate.ownTime;
    preserved.isIrregularNode = candidate.isIrregularNode;
    preserved.isIrregularTime = candidate.isIrregularTime;
    preserved.startTime = candidate.startTime;
    preserved.endTime = candidate.endTime;
    preserved.credit = candidate.credit;
    preserved.level = candidate.level;
    preserved.fixedDate = candidate.fixedDate;
    merged.push(preserved);
    if (!courseEqualsForDiff(candidate, preserved)) {
      changed.push(new CourseUpdateChanged(candidate, preserved));
    }
  }
  return new CourseUpdateDiff(added, changed, remaining, merged);
}

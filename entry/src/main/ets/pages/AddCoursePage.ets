/**
 * AddCoursePage — 完整翻译 AddCourseScreen.kt (1255行)
 * 保留所有：MeetingBlockDraft / initialMeetingBlock / buildCourseEntity /
 *   validateCourseDraft / blockRangeMinutes / parseNodeMinuteMap / parseHm /
 *   ValidationCard / CardSection / MeetingBlockEditor / IrregularOptionsSection /
 *   MultiDayPicker / NumberField / TimeField / AutoColorDot / CustomColorDot /
 *   ColorPickerDialog / SVPanel / HueSlider
 */
import { router, promptAction } from '@kit.ArkUI';
import { CourseEntity, TimeTableEntity, encodeSelectedWeeks } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { hasCustomColorHex, COURSE_COLOR_MODE_GROUP, COURSE_COLOR_MODE_AUTO,
  COURSE_COLOR_MODE_COURSE_CUSTOM } from '../utils/CourseColorUtil';
import { importNameKey } from '../utils/ImportGroupPolicy';
import { CourseOccurrences } from '../model/CourseOccurrence';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { AppPrefs, getHolidayTransfers } from "../utils/AppPrefs";
import { DateUtils } from '../utils/DateUtils';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { OccurrenceSaveDialogs } from '../utils/OccurrenceSaveDialogs';
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { TimeTableUtils, parseTimeSlotRows, maxStandardNode, insertEdgeNode, updateEdgeNodeTimes,
  edgeCandidates, EdgeCandidate, effectiveCourseTime, timeToNode } from '../utils/TimeTableUtils';
import { TimeSlotRow } from '../model/ScheduleData';
import { SegmentedSwitcher } from '../components/SegmentedSwitcher';

interface ImportTimeSlotRow { node: number; start: string; end: string; }

// 本地化星期全名(周一..周日/Mon..) — 读 day_names 数组资源, 对齐 Android DateUtils.localizedDay
function localDayNames(ctx: Context): string[] {
  return ctx.resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
}

const DEFAULT_TIME_JSON: string = TimeTableUtils.DEFAULT_TIME_JSON;

// ─── MeetingBlockDraft ──────────────────────────────────
// Kotlin: private class MeetingBlockDraft(val id, val days: SnapshotStateList<Int>, ...)
interface MeetingBlockDraftInit {
  id: number;
  days: number[];
  startNode: number;
  step: number;
  startTime: string;
  endTime: string;
  /** 周次类型 (Android #491): 0=每周 1=单周 2=双周 3=按周次 */
  weekType: number;
  /** 每时段独立周次 (Android #22) */
  startWeek: number;
  endWeek: number;
  /** 按周次模式 (weekType=3) 的显式周集合; 其余模式忽略。 */
  selectedWeeks: Set<number>;
  /** 每时段独立内容字段 (Android #22 同名多地点独立编辑) */
  teacher: string;
  room: string;
  note: string;
  /** 每时段独立颜色; 空串 = 自动(默认紫) */
  color: string;
  /** issue#23 逐卡: 非常规节次开关 — true 时位置=selectedEdgeNode, step 锁 1 */
  isIrregularNode?: boolean;
  /** issue#23 逐卡: 绑定的边缘槽位号 (0/-1/N+1...) */
  selectedEdgeNode?: number;
  /** issue#23 逐卡: 本卡覆盖起止时间 (与落库 ownTime 同值, §5 契约) */
  isIrregularTime?: boolean;
  /** 固定日期行 (单次课) — 12 字段分组键之一, 回填不并卡、落库还原 */
  fixedDate?: string | null;
  /** 色彩模式 (Android colorModeState) — AUTO 落库 color 留空 */
  colorMode?: number;
  /** Android IntRangeSlider ghost baseline; 0 means no original value. */
  initialStartNode?: number;
  initialStep?: number;
  initialStartWeek?: number;
  initialEndWeek?: number;
  /** 源 CourseEntity id 列表 — groupSlotsForEdit 切出的同组所有行 (Android sourceIds,
   *  落地跳转按 PK 唯一匹配 editingCourse.id, 单凭 day+startNode 跨组有歧义) */
  sourceIds?: number[];
  /** 整卡折叠态: 编辑回填卡=false 全收起; 新建首卡/新增时段新卡=true (用户定令 2026-11-09) */
  expanded?: boolean;
}
// ArkTS: plain class with direct mutation (matches existing codebase pattern)
@Observed
class MeetingBlockDraft {
  id: number;
  days: number[];
  startNode: number;
  step: number;
  startTime: string;
  endTime: string;
  /** 周次类型 (Android #491): 0=每周 1=单周 2=双周 3=按周次 */
  weekType: number;
  /** 每时段独立周次 (Android #22) */
  startWeek: number;
  endWeek: number;
  /** 按周次显式选中的周; 为空且处于按周次时从起止周派生。 */
  selectedWeeks: Set<number>;
  /** 每时段独立内容字段 (Android #22) */
  teacher: string;
  room: string;
  note: string;
  /** 每时段独立颜色; 空串 = 自动(默认紫) */
  color: string;
  /** issue#23 逐卡: 绑定边缘槽位; true 时位置=selectedEdgeNode, step 锁 1 */
  isIrregularNode: boolean;
  selectedEdgeNode: number;
  /** issue#23 逐卡: 本卡覆盖起止 (与落库 ownTime 同值) */
  isIrregularTime: boolean;
  /** issue#23 §2.4 B 规则: 持续时长(分钟) — 改起止重算, 改时长反推结束 */
  durationText: string = '';
  /** 非常规选项折叠栏: 编辑已启用任一项的卡时自动展开, 否则默认收起 */
  irregularOptionsExpanded: boolean;
  /** 固定日期行 (单次课) */
  fixedDate: string | null;
  /** 色彩模式 — AUTO 落库 color 留空 */
  colorMode: number;
  /** Android IntRangeSlider ghost baseline; 0 means no original value. */
  initialStartNode: number;
  initialStep: number;
  initialStartWeek: number;
  initialEndWeek: number;

  /** 新建出来的卡刚建好时保存会写出的行 (Android blankRows)。null = 用户填的内容,
   *  「在同名课程基础上修改」靠它认出没动过的空白卡, 这样的卡不带进已有的课。 */
  blankRows: CourseEntity[] | null = null;
  /** 源 CourseEntity id 列表 (Android sourceIds) — 落地跳转按 PK 匹配 */
  sourceIds: number[];
  /** 整卡折叠态 (用户定令 2026-11-09): 编辑回填卡=false; 新建首卡/新增时段新卡=true */
  expanded: boolean;

  constructor(init: MeetingBlockDraftInit) {
    this.id = init.id;
    this.days = [...init.days];  // defensive copy
    this.startNode = init.startNode;
    this.step = init.step;
    this.startTime = init.startTime;
    this.endTime = init.endTime;
    this.weekType = init.weekType;
    this.startWeek = init.startWeek;
    this.endWeek = init.endWeek;
    this.selectedWeeks = new Set<number>(init.selectedWeeks);
    if (this.selectedWeeks.size === 0 && this.weekType === 3) {
      this.selectedWeeks = weeksFromRange(this.startWeek, this.endWeek,
        Math.min(Math.max(this.endWeek, 1), 30));
    }
    this.teacher = init.teacher;
    this.room = init.room;
    this.note = init.note;
    this.color = init.color;
    this.isIrregularNode = init.isIrregularNode !== undefined ? init.isIrregularNode : false;
    this.selectedEdgeNode = init.selectedEdgeNode !== undefined ? init.selectedEdgeNode : 0;
    this.isIrregularTime = init.isIrregularTime !== undefined ? init.isIrregularTime : false;
    this.irregularOptionsExpanded = this.isIrregularNode || this.isIrregularTime;
    this.fixedDate = init.fixedDate !== undefined ? init.fixedDate : null;
    this.colorMode = init.colorMode !== undefined ? init.colorMode : 0;
    this.initialStartNode = init.initialStartNode !== undefined ? init.initialStartNode : 0;
    this.initialStep = init.initialStep !== undefined ? init.initialStep : 0;
    this.initialStartWeek = init.initialStartWeek !== undefined ? init.initialStartWeek : 0;
    this.initialEndWeek = init.initialEndWeek !== undefined ? init.initialEndWeek : 0;
    this.sourceIds = init.sourceIds !== undefined ? init.sourceIds : [];
    this.expanded = init.expanded !== undefined ? init.expanded : false;
  }

  /** 深拷贝本卡 — updateMeetingBlock 的不可变更新基础; 克隆必须带上落地跳转与
   *  adopt 依赖的隐藏状态 (sourceIds/blankRows/expanded), 否则一次键入就断 */
  clone(): MeetingBlockDraft {
    const copy: MeetingBlockDraft = new MeetingBlockDraft({
      id: this.id, days: this.days, startNode: this.startNode,
      step: this.step, startTime: this.startTime, endTime: this.endTime,
      weekType: this.weekType, startWeek: this.startWeek, endWeek: this.endWeek,
      selectedWeeks: new Set<number>(this.selectedWeeks),
      teacher: this.teacher, room: this.room, note: this.note, color: this.color,
      isIrregularNode: this.isIrregularNode, selectedEdgeNode: this.selectedEdgeNode,
      isIrregularTime: this.isIrregularTime,
      fixedDate: this.fixedDate, colorMode: this.colorMode,
      initialStartNode: this.initialStartNode, initialStep: this.initialStep,
      initialStartWeek: this.initialStartWeek, initialEndWeek: this.initialEndWeek,
      sourceIds: [...this.sourceIds], expanded: this.expanded
    });
    copy.blankRows = this.blankRows;
    copy.durationText = this.durationText;
    copy.irregularOptionsExpanded = this.irregularOptionsExpanded;
    return copy;
  }

  /** §3.3 契约: 本卡生效起止 = 覆盖值 / 槽位默认 / 标准节次时间, 单一出口 (Android effectiveRange) */
  effectiveRange(timeJson: string): [string, string] | null {
    return effectiveCourseTime(
      this.isIrregularTime,
      this.startTime,
      this.endTime,
      this.isIrregularNode ? this.selectedEdgeNode : this.startNode,
      this.isIrregularNode ? 1 : this.step,
      timeJson
    );
  }
}

// ─── ValidationIssue ────────────────────────────────────
// Kotlin: private data class ValidationIssue(val blockId: Int?, val message: String)
interface ValidationIssue {
  blockId: number | null;
  message: string;
}

/** issue#23 逐卡: 卡片勾「非常规节次」新建槽位时暂存, 落库前不污染 timeJson,
 *  保存时串接 insertEdgeNode 一次性写回; ownerBlockId = 创建它的卡片 id */
class PendingEdgeInsert {
  edgeClass: string;
  node: number;
  start: string;
  end: string;
  ownerBlockId: number;
  constructor(edgeClass: string, node: number, start: string, end: string, ownerBlockId: number) {
    this.edgeClass = edgeClass;
    this.node = node;
    this.start = start;
    this.end = end;
    this.ownerBlockId = ownerBlockId;
  }
}

/** issue#23 逐卡: 已有槽位默认时间编辑 — 保存时串接 updateEdgeNodeTimes 写回课表 */
class EdgeSlotEdit {
  node: number;
  start: string;
  end: string;
  constructor(node: number, start: string, end: string) {
    this.node = node;
    this.start = start;
    this.end = end;
  }
}

/** §2.4 B 规则: 起止时间差(分钟)文本, 解析失败返回空串 */
function minutesBetween(startStr: string, endStr: string): string {
  const a: [number, number] | null = parseHm(startStr);
  const b: [number, number] | null = parseHm(endStr);
  if (a === null || b === null) {
    return '';
  }
  const diff: number = (b[0] * 60 + b[1]) - (a[0] * 60 + a[1]);
  return String(diff);
}

// ═══════════════════════════════════════════════════════════
//  KOTLIN → ARKTS 辅助函数 (lines 509-657)
// ═══════════════════════════════════════════════════════════

/** Kotlin initialMeetingBlock (line 509/1062) — id 可指定 (adopt 带过来的卡接着编) */
function initialMeetingBlock(course: CourseEntity | null, id: number = 1): MeetingBlockDraft {
  if (course === null) {
    const init: MeetingBlockDraftInit = {
      id: id, days: [1], startNode: 1, step: 2,
      startTime: '08:00', endTime: '09:40', weekType: 0,
      startWeek: 1, endWeek: 16, selectedWeeks: new Set<number>(),
    initialStartNode: 0, initialStep: 0, initialStartWeek: 0, initialEndWeek: 0,
      teacher: '', room: '', note: '', color: '',
      isIrregularNode: false, selectedEdgeNode: 0, isIrregularTime: false,
      // 新建课首卡 = 用户此刻要填的表单 — 展开 (编辑课走默认折叠, 由跳转命中再展开)
      expanded: true
    };
    return new MeetingBlockDraft(init);
  }
  const init: MeetingBlockDraftInit = {
    id: 1,
    days: [course.day],
    isIrregularNode: false,
    selectedEdgeNode: 0,
    isIrregularTime: course.ownTime,
    startNode: course.startNode,
    step: course.step,
    startTime: ifBlank(course.startTime, '08:00'),
    endTime: ifBlank(course.endTime, '09:40'),
    weekType: course.type,
    startWeek: course.startWeek,
    endWeek: course.endWeek,
    selectedWeeks: course.explicitWeeks() ?? new Set<number>(),
    initialStartNode: course.startNode,
    initialStep: course.step,
    initialStartWeek: course.startWeek,
    initialEndWeek: course.endWeek,
    teacher: course.teacher,
    room: course.room,
    note: course.note,
    color: (course.color === '#FF6750A4' || !course.color) ? '' : course.color,
    fixedDate: course.fixedDate !== null && course.fixedDate !== undefined ? course.fixedDate : null,
    colorMode: course.colorMode
  };
  return new MeetingBlockDraft(init);
}

/** Kotlin buildCourseEntity — issue#22/#23: 内容/周次/非常规逐卡取; timeJson 供 ownTime 反算 */
function buildCourseEntity(
  tableId: number, groupId: string, courseName: string,
  day: number, block: MeetingBlockDraft, alias: string = '',
  timeJson: string = ''
): CourseEntity {
  // issue#23 逐卡: 边缘槽位卡 → startNode=槽位号, step 锁 1;
  // 覆盖时间卡 → ownTime=isIrregularTime 且起止为覆盖值 (§5 同值契约)
  const rawStartNode: number = block.isIrregularNode ? block.selectedEdgeNode : block.startNode;
  const rawStep: number = block.isIrregularNode ? 1 : block.step;
  // ownTime 反算: 时间可解析且非边缘卡 → 真实节点; 失败/边缘卡保持原值
  let finalNode: number = rawStartNode;
  let finalStep: number = rawStep;
  if (block.isIrregularTime && !block.isIrregularNode && timeJson.length > 0) {
    const mapped: [number, number] | null =
      timeToNode(block.startTime.trim(), block.endTime.trim(), timeJson);
    if (mapped !== null) {
      finalNode = mapped[0];
      finalStep = mapped[1];
  }
  }
  // issue#22: color/colorMode 从 block 取; AUTO 模式 color 留空(渲染时按 hash 取)
  let finalColor: string;
  if (block.colorMode === 1) {
    finalColor = '';
  } else {
    finalColor = block.color.length > 0 ? block.color : '#FF6750A4';
  }
  return new CourseEntity({
    groupId: groupId,
    tableId: tableId,
    courseName: courseName,
    alias: alias.trim(),
    fixedDate: block.fixedDate,
    teacher: block.teacher.trim(),
    room: block.room.trim(),
    note: block.note.trim(),
    day: day,
    startNode: finalNode,
    step: finalStep,
    startWeek: weekBoundsForSave(block)[0],
    endWeek: weekBoundsForSave(block)[1],
    selectedWeeks: block.weekType === 3 ? encodeSelectedWeeks(block.selectedWeeks) : '',
    type: block.weekType,
    color: finalColor,
    colorMode: block.colorMode,
    isIrregularNode: block.isIrregularNode,
    isIrregularTime: block.isIrregularTime,
    ownTime: block.isIrregularTime,
    startTime: block.isIrregularTime ? block.startTime.trim() : '',
    endTime: block.isIrregularTime ? block.endTime.trim() : ''
  });
}

/** Kotlin freshBlockId (line 1000): 新卡编号接着当前最后一张往下编, 编号不能重复 */
function freshBlockId(blocks: MeetingBlockDraft[]): number {
  let max: number = 0;
  for (const b of blocks) {
    if (b.id > max) {
      max = b.id;
    }
  }
  return max + 1;
}

/** Kotlin savedRowsOf (line 1004): 这张卡现在保存会写出的行。
 *  课表/课名/别名取固定值 — 只用来比较同一张卡前后是不是一样。 */
function savedRowsOf(block: MeetingBlockDraft): CourseEntity[] {
  const sorted: number[] = [...block.days].sort((a: number, b: number): number => a - b);
  return sorted.map((day: number): CourseEntity => buildCourseEntity(0, '', '', day, block));
}

/** CourseEntity 草稿行逐字段比较 (savedRowsOf 前后对照用) */
function rowsEqual(a: CourseEntity, b: CourseEntity): boolean {
  return a.groupId === b.groupId && a.tableId === b.tableId && a.courseName === b.courseName
    && a.alias === b.alias && a.teacher === b.teacher && a.room === b.room
    && a.note === b.note && a.day === b.day && a.startNode === b.startNode
    && a.step === b.step && a.startWeek === b.startWeek && a.endWeek === b.endWeek
    && a.type === b.type && a.color === b.color && a.colorMode === b.colorMode
    && a.selectedWeeks === b.selectedWeeks
    && a.ownTime === b.ownTime && a.startTime === b.startTime && a.endTime === b.endTime
    && a.isIrregularNode === b.isIrregularNode && a.isIrregularTime === b.isIrregularTime
    && a.fixedDate === b.fixedDate;
}

/** Kotlin isUntouchedBlankCard (line 1008): 用户新建课时没动过的空白卡 — 刚建出来
 *  是什么样现在还是什么样。它不算填过的时段, adopt 时不带进已有的课。 */
function isUntouchedBlankCard(block: MeetingBlockDraft): boolean {
  const blank: CourseEntity[] | null = block.blankRows;
  if (blank === null) {
    return false;
  }
  const now: CourseEntity[] = savedRowsOf(block);
  if (now.length !== blank.length) {
    return false;
  }
  for (let i: number = 0; i < now.length; i++) {
    if (!rowsEqual(now[i], blank[i])) {
      return false;
    }
  }
  return true;
}

/** 按周次跨度: 只计 1..maxWeek 内的选中周。 */
function weekSpanOf(weeks: Set<number>, maxWeek: number): [number, number] | null {
  let low: number = Number.MAX_SAFE_INTEGER;
  let high: number = Number.MIN_SAFE_INTEGER;
  for (const week of weeks) {
    if (week >= 1 && week <= maxWeek) {
      low = Math.min(low, week);
      high = Math.max(high, week);
    }
  }
  return low <= high ? [low, high] : null;
}

/** 切换一周, 返回新集合。 */
function toggleWeek(selected: Set<number>, week: number): Set<number> {
  const next: Set<number> = new Set<number>(selected);
  if (next.has(week)) {
    next.delete(week);
  } else {
    next.add(week);
  }
  return next;
}

/** 首次切到按周次时的初值。 */
function weeksFromRange(startWeek: number, endWeek: number, maxWeek: number): Set<number> {
  const weeks: Set<number> = new Set<number>();
  const first: number = Math.max(startWeek, 1);
  const last: number = Math.min(endWeek, maxWeek);
  for (let week: number = first; week <= last; week++) {
    weeks.add(week);
  }
  return weeks;
}

/** 保存写入的起止周。 */
function weekBoundsForSave(block: MeetingBlockDraft): [number, number] {
  if (block.weekType !== 3 || block.selectedWeeks.size === 0) {
    return [block.startWeek, block.endWeek];
  }
  return weekSpanOf(block.selectedWeeks, Number.MAX_SAFE_INTEGER) ?? [block.startWeek, block.endWeek];
}

/** Kotlin findSameNameCourse (line 1016): 当前课表里与课名同名的那门课 (取 id 最小行);
 *  没有同名课或课名为空时返回 null。同名口径与导入归组一致 (importNameKey):
 *  忽略大小写、首尾空格和连续空格的数量, 中间有没有空格算不同名。 */
function findSameNameCourse(existing: CourseEntity[], courseName: string): CourseEntity | null {
  if (courseName.trim().length === 0) {
    return null;
  }
  const wanted: string = importNameKey(courseName);
  let best: CourseEntity | null = null;
  for (const row of existing) {
    if (importNameKey(row.courseName) === wanted && (best === null || row.id < best.id)) {
      best = row;
    }
  }
  return best;
}

/** Kotlin validateCourseDraft (line 567) */
function validateCourseDraft(
  courseName: string, blocks: MeetingBlockDraft[],
  startWeek: number, endWeek: number, timeJson: string, ctx: Context
): ValidationIssue[] {
  const issues: ValidationIssue[] = [];

  // Kotlin line 576: courseName blank check — course_name_empty
  if (courseName.trim().length === 0) {
    issues.push({ blockId: null, message: ctx.resourceManager.getStringByNameSync('course_name_empty') });
  }
  // Kotlin line 577: positive week check — week_must_be_positive
  if (startWeek <= 0 || endWeek <= 0) {
    issues.push({ blockId: null, message: ctx.resourceManager.getStringByNameSync('week_must_be_positive') });
  }
  // 生效时间表唯一依据: 候选/展示/校验/落库全走 effectiveTimeJson
  const rows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
  const maxStd: number = maxStandardNode(timeJson);

  // Kotlin lines 579-598: per-block validation
  blocks.forEach((block: MeetingBlockDraft, i: number): void => {
    const idx: number = i + 1;
    // Kotlin line 580-582: at least one day — slot_at_least_one_day
    if (block.days.length === 0) {
      issues.push({ blockId: block.id, message: ctx.resourceManager.getStringByNameSync('slot_at_least_one_day', idx) });
    }
    // Kotlin lines 583-597: mode-specific
    // issue#22: 每卡周次顺序校验 (Android slot_week_order)
    if (block.startWeek > block.endWeek) {
      issues.push({ blockId: block.id, message: ctx.resourceManager.getStringByNameSync('slot_week_order', idx) });
    }
    if (block.weekType === 3 && block.selectedWeeks.size === 0) {
      issues.push({ blockId: block.id,
        message: ctx.resourceManager.getStringByNameSync('slot_weeks_required', idx) });
    }
    // issue#23 逐卡: 非常规节次卡 → 槽位必须真实存在于生效时间表;
    // 标准卡 → 1..maxStd 越界拒绝。时间格式/顺序只对勾了「非常规时间」的卡检查。
    if (block.isIrregularNode) {
      const row: TimeSlotRow | undefined = rows.find((r: TimeSlotRow): boolean =>
        r.node === block.selectedEdgeNode && r.edgeClass.length > 0);
      if (row === undefined) {
        issues.push({ blockId: block.id, message: ctx.resourceManager.getStringByNameSync('irregular_node_required', idx) });
      }
    } else {
      if (block.startNode < 1) {
        issues.push({ blockId: block.id, message: ctx.resourceManager.getStringByNameSync('slot_start_node_positive', idx) });
      }
      if (block.step <= 0) {
        issues.push({ blockId: block.id, message: ctx.resourceManager.getStringByNameSync('slot_step_positive', idx) });
      }
      // issue#9: startNode+step-1 越过标准 1..maxStd 段上界时拒绝保存(边缘槽位不受此限)
      const endNode: number = block.startNode + block.step - 1;
      if (endNode > maxStd) {
        issues.push({ blockId: block.id,
          message: ctx.resourceManager.getStringByNameSync('slot_step_exceeds_max', idx, block.startNode, endNode, maxStd) });
      }
    }
    if (block.isIrregularTime) {
      const startParsed: [number, number] | null = parseHm(block.startTime);
      const endParsed: [number, number] | null = parseHm(block.endTime);
      if (startParsed === null || endParsed === null) {
        issues.push({ blockId: block.id, message: ctx.resourceManager.getStringByNameSync('irregular_time_format') });
      } else {
        const startMin: number = startParsed[0] * 60 + startParsed[1];
        const endMin: number = endParsed[0] * 60 + endParsed[1];
        if (startMin >= endMin) {
          issues.push({ blockId: block.id, message: ctx.resourceManager.getStringByNameSync('irregular_time_order') });
        }
      }
    }
  });

  // Android 重叠确认移到保存流程按实际日期核 (conflictDetails), 校验层不再有草稿重叠环
  return issues;
}

/** Kotlin parseHm (line 653): returns [hour, minute] or null */
function parseHm(value: string): [number, number] | null {
  const trimmed: string = value.trim();
  const m: RegExpExecArray | null = /^(\d{1,2}):(\d{2})$/.exec(trimmed);
  if (m === null) {
    return null;
  }
  const h: number = parseInt(m[1], 10);
  const min: number = parseInt(m[2], 10);
  if (isNaN(h) || isNaN(min) || h < 0 || h > 23 || min < 0 || min > 59) {
    return null;
  }
  return [h, min];
}

/** Kotlin ifBlank → 空白字符串回退 */
function ifBlank(s: string, fallback: string): string {
  return s.trim().length > 0 ? s : fallback;
}

/**
 * 单次课紧凑表单的排课摘要行 — 对齐 Android AddCourseScreen:!showFullEditor 分支
 * (日期 · 星期 · 节次)。返回空串 = 课表未就绪。星期与节次文案走资源 (day_names /
 * course_node_format), 对齐 Android localizedDay + R.string.course_node_format。
 */
function singleOccurrenceSummary(table: TimeTableEntity | null, startWeek: number,
  block: MeetingBlockDraft | null, ctx: Context): string {
  if (table === null || block === null || block.days.length === 0) {
    return '';
  }
  const day: number = block.days[0];
  const date: Date = DateUtils.dateOfWeek(table.startDate, startWeek, day);
  const nodes: string = block.step === 1
    ? `${block.startNode}`
    : `${block.startNode}-${block.startNode + block.step - 1}`;
  const dayNames: string[] = localDayNames(ctx);
  const dayLabel: string = (day >= 1 && day <= 7) ? dayNames[day - 1] : '';
  const nodeLabel: string = ctx.resourceManager.getStringByNameSync('course_node_format', nodes);
  return `${DateUtils.fullDate(date)} · ${dayLabel} · ${nodeLabel}`;
}

/** Android AddCourseScreen.kt:379-380 / CourseColorUtil.kt:473-480: 组色源 = 同组 colorMode=GROUP
 *  中 id 最小行的 color; 无 GROUP 行回落组内 id 最小行 (与 ScheduleData.pickGroupSource 同构) */
function groupSourceHexOf(groupRows: CourseEntity[]): string {
  let source: CourseEntity | null = null;
  for (const r of groupRows) {
    if (r.colorMode === COURSE_COLOR_MODE_GROUP && (source === null || r.id < source.id)) {
      source = r;
    }
  }
  if (source === null) {
    for (const r of groupRows) {
      if (source === null || r.id < source.id) {
        source = r;
      }
    }
  }
  return source !== null ? source.color : '';
}

/** Android AddCourseScreen.kt:1110-1123 applyGroupColorDraft: 改组色草稿只写跟随组色的行 (GROUP 模式)。
 *  AUTO 行色相输入即组色源不需写; CUSTOM 行独立色不跟组。null = 本次没改组色, 原样返回。
 *  drafts 为保存调用每次新建的对象, 原地改写与 Kotlin copy 语义等价。 */
function applyGroupColorDraft(drafts: CourseEntity[], groupColorHex: string | null): void {
  if (groupColorHex === null) {
    return;
  }
  for (const d of drafts) {
    if (d.colorMode === COURSE_COLOR_MODE_GROUP) {
      d.color = groupColorHex;
    }
  }
}

/** Android AddCourseScreen.kt:1129-1143 applySavedGroupColorToUncoloredRows: 编辑已有课程时,
 *  给「跟随组色却没有颜色值」的待保存行补上已落库组色 (新增时段卡默认跟组不带色值)。
 *  带色值 GROUP 行 / AUTO 行 / CUSTOM 行原样; null = 不处理。 */
function applySavedGroupColorToUncoloredRows(drafts: CourseEntity[], groupColorHex: string | null): void {
  if (groupColorHex === null) {
    return;
  }
  for (const d of drafts) {
    const uncolored: boolean = d.colorMode === COURSE_COLOR_MODE_GROUP && !hasCustomColorHex(d.color);
    if (uncolored) {
      d.color = groupColorHex;
    }
  }
}

/** HSV → "#AARRGGBB" 8-digit hex (带 Alpha=FF) */
function hsvToHex(h: number, s: number, v: number): string {
  const c: number = v * s;
  const x: number = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m: number = v - c;
  let r: number = 0, g: number = 0, b: number = 0;
  if (h < 60) { r = c; g = x; }
  else if (h < 120) { r = x; g = c; }
  else if (h < 180) { g = c; b = x; }
  else if (h < 240) { g = x; b = c; }
  else if (h < 300) { r = x; b = c; }
  else { r = c; b = x; }
  const toHex = (n: number): string =>
    Math.round((n + m) * 255).toString(16).padStart(2, '0').toUpperCase();
  return `#FF${toHex(r)}${toHex(g)}${toHex(b)}`;
}

/** "#AARRGGBB" 8-digit hex → [h, s, v] */
function hexToHsv(hex: string): [number, number, number] {
  const clean: string = hex.replace('#', '');
  // Parse as ARGB (Kotlin: android.graphics.Color.parseColor)
  const a: number = parseInt(clean.substring(0, 2), 16) / 255;
  const r: number = parseInt(clean.substring(2, 4), 16) / 255;
  const g: number = parseInt(clean.substring(4, 6), 16) / 255;
  const b: number = parseInt(clean.substring(6, 8), 16) / 255;
  const max: number = Math.max(r, g, b);
  const min: number = Math.min(r, g, b);
  const d: number = max - min;
  let h: number = 0;
  if (d !== 0) {
    if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) * 60;
    else if (max === g) h = ((b - r) / d + 2) * 60;
    else h = ((r - g) / d + 4) * 60;
  }
  const s: number = max === 0 ? 0 : d / max;
  const v: number = max;
  return [h, s, v];
}

// ═══════════════════════════════════════════════════════════
//  ADD COURSE PAGE — 主界面 (Kotlin AddCourseScreen line 104)
// ═══════════════════════════════════════════════════════════
@Entry
@Component
struct AddCoursePage {
  // ── Kotlin state variables (lines 130-143) ──
  @State courseName: string = '';
  /** 别名(可选) — 展示名, 空 = 原名; 不参与身份/匹配。对齐 Android course_alias */
  @State courseAlias: string = '';
  // issue#22: teacher/room/note/color 下沉到 MeetingBlockDraft(每时段独立)
  @State startWeek: number = 1;
  @State endWeek: number = 16;
  @State validationIssues: ValidationIssue[] = [];
  @State showColorPicker: boolean = false;
  /** 取色器目标卡 id — 颜色逐卡独立后, 确认时写回发起弹窗的那张卡 */
  @State colorPickerTargetBlockId: number = 0;
  /** Android AddCourseScreen.kt:329-343: 组色草稿四态 — 取色器 sentinel -1 = 组色目标 */
  @State savedGroupColorHex: string = '';
  @State draftGroupColorHex: string | null = null;
  @State pendingGroupColorHex: string | null = null;
  /** saveCourseDraft 预期快照 — 绑定作息行装载期捕获 (鸿蒙无水合链的记档差异) */
  @State expectedPeriod: PeriodTableEntity | null = null;
  @State hasChanges: boolean = false;
  /** Android saving (AddCourseScreen.kt:495/:546): 保存防重入闸, 两个保存按钮共同禁用 */
  @State saving: boolean = false;
  /** Android saveError AlertDialog (AddCourseScreen.kt:548-555). */
  @State saveErrorMessage: string = '';
  @State meetingBlocks: MeetingBlockDraft[] = [];
  /** 当前课表全部课程 — 同名课程检测用 (Android state.courses) */
  @State courses: CourseEntity[] = [];
  // Kotlin ColorPickerDialog HSV state (lines 1072-1074)
  @State hue: number = 267;
  @State saturation: number = 0.5;
  @State valueLevel: number = 0.65;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';


  private editingCourse: CourseEntity | null = null;
  private repo: ScheduleRepository | null = null;
  private tableId: number = 0;
  /** Android initialSlot.tableId, supplied by quick-add callers when available. */
  private initialSlotTableId: number = 0;
  private timeJson: string = DEFAULT_TIME_JSON;
  private nextBlockId: number = 2;
  /** 单次课紧凑表单 (对齐 Android: 无初始槽位 → 完整编辑器, 有初始槽位 → 紧凑态) */
  @State showFullEditor: boolean = true;
  /** 所属课表 (摘要行取 startDate 用) */
  private table: TimeTableEntity | null = null;
  /** 落地守卫: 已落到过的卡 id — Android autoExpandedBlock 对象身份的等价代理
   *  (ArkTS 克隆式更新换对象, id 在克隆间稳定; 回填重编后清守卫重新落) */
  private autoExpandedBlockId: number = -1;
  /** 「在同名课程基础上修改」带过来的时段卡 — 落地目标 (Android carried) */
  private carriedBlocks: MeetingBlockDraft[] = [];
  /** 完整编辑器列表 scroller — 落地跳转 scrollToIndex 用 */
  private listScroller: Scroller = new Scroller();
  /** Android NewEditorDestination.kt:59-63 禁固定时长导航延迟: 滚动改由布局就绪触发 */
  private listReady: boolean = false;
  /** 待执行落地滚动的 List 下标 (-1 = 无), 由首个 block ListItem onAppear 放行 */
  private landingPendingIndex: number = -1;
  /** issue#23: 新建槽位暂存 (保存时 insertEdgeNode 串接写回, 落库前不污染 timeJson) */
  private pendingEdgeInserts: PendingEdgeInsert[] = [];
  /** issue#23: 已有槽位默认时间编辑暂存 (保存时 updateEdgeNodeTimes 写回) */
  private pendingEdgeEdits: EdgeSlotEdit[] = [];
  /** issue#23 逐卡: 三个弹层目标 — 顶层持状态, 内容按卡片渲染 */
  @State edgePickTargetBlockId: number = -1;
  @State newSlotBlockId: number = -1;
  @State newSlotNode: number = 0;
  @State newSlotEdgeClass: string = '';
  @State newSlotStart: string = '';
  @State newSlotEnd: string = '';
  @State slotEditNode: number = -1;
  @State slotEditStart: string = '';
  @State slotEditEnd: string = '';

  // ── Kotlin LaunchedEffect (line 149) → aboutToAppear ──
  async aboutToAppear(): Promise<void> {
    try {
      const params: Record<string, Object> = router.getParams() as Record<string, Object>;
      this.tableId = (params?.['tableId'] as number) ?? 0;
      this.initialSlotTableId = (params?.['initialSlotTableId'] as number) ?? 0;
      this.timeJson = (params?.['timeJson'] as string) || DEFAULT_TIME_JSON;
      const quickAddDay: number = (params?.['quickAddDay'] as number) ?? 0;
      const quickAddNode: number = (params?.['quickAddNode'] as number) ?? 0;
      const quickAddStep: number = (params?.['quickAddStep'] as number) ?? 0;
      const quickAddWeek: number = (params?.['quickAddWeek'] as number) ?? 0;

      await AppPrefs.init(getContext(this));

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      this.nextBlockId = 1;
      if (this.tableId > 0) {
        this.table = await this.repo.getTable(this.tableId);
        if (this.table !== null) {
          this.timeJson = this.table.timeJson;
          // saveCourseDraft 预期快照 — 绑定作息行在装载期捕获 (Android 水合进表格快照;
          // 鸿蒙无水合链, 单独捕获, 签名差异已记档)
          this.expectedPeriod = this.table.periodTableId !== null
            ? await this.repo.getPeriodTable(this.table.periodTableId)
            : null;
        }
        // 同名课程检测的数据源 (Android state.courses)
        this.courses = await this.repo.getCourses(this.tableId);
      }

      const editingId: number = (params?.['editingCourseId'] as number) ?? 0;
      if (editingId > 0) {
        this.editingCourse = await this.repo.getCourse(editingId);
      if (this.editingCourse) {
        // Kotlin lines 132-138: init from editing course — issue#22 后页面级只留 name/alias/weeks
        this.courseName = this.editingCourse.courseName;
        this.courseAlias = this.editingCourse.alias;
        this.startWeek = this.editingCourse.startWeek;
        this.endWeek = this.editingCourse.endWeek;

        // Kotlin lines 149-177: fill blocks from group courses (回填逻辑抽成 backfillGroup,
        // adopt「在同名课程基础上修改」复用同一条回填管线)
        await this.backfillGroup(this.editingCourse.groupId, []);

        // Initialize HSV from editing course color
        if (this.editingCourse.color && this.editingCourse.color !== '#FF6750A4') {
          const hsv: [number, number, number] = hexToHsv(this.editingCourse.color);
          this.hue = hsv[0];
          this.saturation = hsv[1];
          this.valueLevel = hsv[2];
        }
      }
    }

    // Kotlin line 144: default block
    if (this.meetingBlocks.length === 0) {
      const hasSlot: boolean = this.editingCourse === null
        && quickAddDay >= 1 && quickAddDay <= 7 && quickAddNode !== 0;
      if (hasSlot) {
        const step: number = quickAddStep >= 1 ? quickAddStep : 1;
        const week: number = Math.min(Math.max(quickAddWeek >= 1 ? quickAddWeek : 1, 1), this.maxWeekClamped());
        const maxStd: number = maxStandardNode(this.timeJson);
        const block: MeetingBlockDraft = new MeetingBlockDraft({
          id: 1, days: [quickAddDay], startNode: quickAddNode,
          step: step, startTime: '08:00', endTime: '09:40', weekType: 0,
          startWeek: week, endWeek: week,
          selectedWeeks: new Set<number>(),
          isIrregularNode: quickAddNode < 1 || quickAddNode > maxStd,
          selectedEdgeNode: quickAddNode,
          teacher: '', room: '', note: '',
          color: '', colorMode: 0, expanded: true
        });
        this.meetingBlocks = [block];
        this.startWeek = week;
        this.endWeek = week;
      } else {
        this.meetingBlocks = [initialMeetingBlock(this.editingCourse)];
        // 从「添加课程」进来的空白卡: 记下它刚建出来的样子 (Android blankRows)
        if (this.editingCourse === null) {
          this.meetingBlocks[0].blankRows = savedRowsOf(this.meetingBlocks[0]);
        }
      }
    }
    // Android AddCourseScreen.kt:299: showFullEditor = initialSlot == null || editingCourse != null
    this.showFullEditor = this.editingCourse !== null
      || !(quickAddDay >= 1 && quickAddDay <= 7 && quickAddNode !== 0);
    } catch (e) {
      console.error('AddCoursePage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  /** Kotlin 回填 (LaunchedEffect editingCourse?.groupId) — 编辑模式查同 groupId 全部课程,
   *  按 groupSlotsForEdit 完整特征分组回填多卡; carried 是 adopt 带过来的卡, 保留原编号、
   *  回填卡接着往下编, 回填完成后排在已有时段之后 (Android carriedBlocks 追加)。 */
  private async backfillGroup(groupId: string, carried: MeetingBlockDraft[]): Promise<void> {
    if (!this.repo || groupId.length === 0) {
      return;
    }
    const group: CourseEntity[] = await this.repo.getGroupCourses(this.tableId, groupId);
    // Android AddCourseScreen.kt:379-380: 组色源 = 同组 colorMode=GROUP 中 id 最小行的 color
    this.savedGroupColorHex = groupSourceHexOf(group);
    if (group.length === 0) {
      return;
    }
    // issue#23 §4.3: 边缘槽位号集合 — startNode 命中 → 点亮该卡「非常规节次」
    const edgeNodes: Set<number> = new Set<number>();
    for (const r of parseTimeSlotRows(this.table !== null ? this.table.timeJson : DEFAULT_TIME_JSON)) {
      if (r.edgeClass.length > 0) {
        edgeNodes.add(r.node);
      }
    }
    // issue#22 v4 (Android groupSlotsForEdit): 完整特征分组 key —
    // day|ownTime|startNode|step|startTime|endTime|startWeek|endWeek|type|room|teacher|fixedDate,
    // 特征不同的行不并卡 (同名多地点/多老师/不同周次各自独立)。
    const slotMap: Map<string, CourseEntity[]> = new Map();
    for (const c of group) {
      const key: string = `${c.day}|${c.ownTime ? 1 : 0}|${c.startNode}|${c.step}|${c.startTime}|${c.endTime}|${c.startWeek}|${c.endWeek}|${c.type}|${c.selectedWeeks}|${c.room}|${c.teacher}|${c.fixedDate !== null && c.fixedDate !== undefined ? c.fixedDate : ''}`;
      if (!slotMap.has(key)) {
        slotMap.set(key, []);
      }
      slotMap.get(key)!.push(c);
    }
    const blocks: MeetingBlockDraft[] = [];
    let bid: number = this.nextBlockId;
    for (const entry of slotMap.entries()) {
      const courses: CourseEntity[] = entry[1];
      const first: CourseEntity = courses[0];
      const daySet: Set<number> = new Set<number>();
      for (const course of courses) daySet.add(course.day);
      const days: number[] = Array.from(daySet).sort((a: number, b: number): number => a - b);
      const isEdge: boolean = edgeNodes.has(first.startNode);
      const init: MeetingBlockDraftInit = {
        id: bid++,
        days: days,
        startNode: first.startNode,
        step: first.step,
        startTime: first.startTime ? first.startTime : '08:00',
        endTime: first.endTime ? first.endTime : '09:40',
        // issue#23 §4.3: startNode 落在边缘槽位 → 点亮「非常规节次」; ownTime → 「非常规时间」
        isIrregularNode: isEdge,
        selectedEdgeNode: isEdge ? first.startNode : 0,
        isIrregularTime: first.ownTime,
        weekType: first.type,
        startWeek: first.startWeek,
        endWeek: first.endWeek,
        selectedWeeks: first.explicitWeeks() ?? new Set<number>(),
        initialStartNode: first.startNode,
        initialStep: first.step,
        initialStartWeek: first.startWeek,
        initialEndWeek: first.endWeek,
        teacher: first.teacher,
        room: first.room,
        note: first.note,
        color: (first.color === '#FF6750A4' || !first.color) ? '' : first.color,
        fixedDate: first.fixedDate !== null && first.fixedDate !== undefined ? first.fixedDate : null,
        colorMode: first.colorMode,
        // 落地跳转按 PK 唯一匹配: 本卡记下切出的同组所有行 id (Android sourceIds)
        sourceIds: courses.map((c: CourseEntity): number => c.id)
      };
      blocks.push(new MeetingBlockDraft(init));
      // §2.4: 覆盖时间的卡补派生时长文本
      const lastBlock: MeetingBlockDraft = blocks[blocks.length - 1];
      if (lastBlock.isIrregularTime) {
        lastBlock.durationText = minutesBetween(lastBlock.startTime, lastBlock.endTime);
      }
    }
    this.meetingBlocks = carried.length > 0 ? [...carried, ...blocks] : blocks;
    this.nextBlockId = freshBlockId(this.meetingBlocks);
    // 回填出来的卡是新对象 (Android 同), 落地守卫清掉重新落; 本课只有一个时段时
    // 回填前后卡数不变, 所以不靠卡数, 单独在这里清守卫
    this.autoExpandedBlockId = -1;
    this.tryLandingJump();
  }

  /** Kotlin sameNameCourse (line 471): 新建时课名与当前课表已有课同名 → 那门课。
   *  编辑已有课程时不查 (editingCourse 非空恒 null)。 */
  private sameNameCourse(): CourseEntity | null {
    if (this.editingCourse !== null) {
      return null;
    }
    return findSameNameCourse(this.courses, this.courseName);
  }

  /** Kotlin canSave (line 473): 同名时「创建课程」不可点, 两个保存按钮都受它管 */
  private canSave(): boolean {
    return this.courseName.trim().length > 0 && this.meetingBlocks.length > 0
      && this.sameNameCourse() === null;
  }

  /** Android AddCourseScreen.kt:310: maxWeek = currentTable?.maxWeek?.coerceIn(1, 30) ?: 30 */
  private maxWeekClamped(): number {
    const mw: number = this.table !== null ? this.table.maxWeek : 30;
    return Math.min(Math.max(mw, 1), 30);
  }

  private pageWeekRangeStart(): number {
    return Math.max(1, Math.min(this.startWeek, this.maxWeekClamped()));
  }

  private pageWeekRangeEnd(): number {
    return Math.max(this.pageWeekRangeStart(), Math.min(this.endWeek, this.maxWeekClamped()));
  }

  private blockPeriodRangeStart(block: MeetingBlockDraft): number {
    const maxStd: number = this.maxStd();
    return Math.max(1, Math.min(block.startNode, maxStd));
  }

  private blockPeriodRangeEnd(block: MeetingBlockDraft): number {
    const maxStd: number = this.maxStd();
    const shownStart: number = this.blockPeriodRangeStart(block);
    return Math.max(shownStart, Math.min(block.startNode + block.step - 1, maxStd));
  }

  private blockWeekRangeStart(block: MeetingBlockDraft): number {
    return Math.max(1, Math.min(block.startWeek, this.maxWeekClamped()));
  }

  private blockWeekRangeEnd(block: MeetingBlockDraft): number {
    return Math.max(this.blockWeekRangeStart(block),
      Math.min(block.endWeek, this.maxWeekClamped()));
  }

  /** 点「改名」光标回课名框 (Android nameFocus.requestFocus) */
  private focusCourseName(): void {
    this.getUIContext().getFocusController().requestFocus('addCourseNameInput');
  }

  /** issue#23/9: 生效时间表 = 课表 timeJson + 本次会话暂存的新建槽位 + 槽位时间编辑。
   *  候选集合/槽位时间展示/校验/落库全部以它为唯一依据。 */
  private effectiveTimeJson(): string {
    let base: string = this.table !== null ? this.table.timeJson : DEFAULT_TIME_JSON;
    for (const ins of this.pendingEdgeInserts) {
      base = insertEdgeNode(base, ins.edgeClass, ins.start, ins.end);
    }
    for (const edit of this.pendingEdgeEdits) {
      base = updateEdgeNodeTimes(base, edit.node, edit.start, edit.end);
    }
    return base;
  }

  /** 标准 1..N 连续节次上界 (edge 行不参与) — 标准卡 startNode/step 的取值范围 */
  private maxStd(): number {
    return maxStandardNode(this.effectiveTimeJson());
  }

  /** Kotlin adoptExisting (line 518): 「在同名课程基础上修改」— 本页填过的时段卡带过去
   *  (没动过的空白卡不带, isUntouchedBlankCard), 页面原地转成那门课的编辑态并回填整组。 */
  private async adoptExisting(existing: CourseEntity): Promise<void> {
    const carried: MeetingBlockDraft[] =
      this.meetingBlocks.filter((b: MeetingBlockDraft): boolean => !isUntouchedBlankCard(b));
    this.editingCourse = existing;
    this.courseName = existing.courseName;
    this.courseAlias = existing.alias;
    this.startWeek = existing.startWeek;
    this.endWeek = existing.endWeek;
    this.validationIssues = [];
    this.errorMessage = '';
    this.hasChanges = true;
    this.showFullEditor = true;
    // 带过来的卡保留原编号, 回填卡接着往下编 (Android freshBlockId(carriedBlocks));
    // 占位卡 id 同号, 回填时被整组替换
    this.nextBlockId = freshBlockId(carried);
    this.carriedBlocks = carried;
    this.meetingBlocks = [initialMeetingBlock(existing, this.nextBlockId), ...carried];
    // 组色初值来源: 编辑课的颜色 (页面级取色器初值)
    if (existing.color && existing.color !== '#FF6750A4') {
      const hsv: [number, number, number] = hexToHsv(existing.color);
      this.hue = hsv[0];
      this.saturation = hsv[1];
      this.valueLevel = hsv[2];
    }
    await this.backfillGroup(existing.groupId, carried);
    // 回填被跳过 (无 groupId/无组) 时也要落到带过来的第一张卡
    this.tryLandingJump();
  }

  /** Kotlin landingBlockIndex (line 989): 带着草稿转进来时落带过来的第一张卡,
   *  否则落点开的那一行 (editingCourse.id in block.sourceIds, PK 唯一) */
  private landingBlockIndex(): number {
    if (this.carriedBlocks.length > 0) {
      const firstCarriedId: number = this.carriedBlocks[0].id;
      return this.meetingBlocks.findIndex((b: MeetingBlockDraft): boolean => b.id === firstCarriedId);
    }
    const eg: CourseEntity | null = this.editingCourse;
    if (eg === null) {
      return -1;
    }
    return this.meetingBlocks.findIndex((b: MeetingBlockDraft): boolean => b.sourceIds.includes(eg.id));
  }

  /** 展开命中卡 — 不经 updateMeetingBlock (那会置 hasChanges, 落地不是用户改动) */
  private setBlockExpanded(id: number): void {
    this.meetingBlocks = this.meetingBlocks.map((item: MeetingBlockDraft): MeetingBlockDraft => {
      if (item.id !== id) {
        return item;
      }
      const next: MeetingBlockDraft = item.clone();
      next.expanded = true;
      return next;
    });
  }

  /** Kotlin LaunchedEffect 落地跳转 (lines 439-465): 命中卡默认展开, 其余保持折叠;
   *  守卫 autoExpandedBlockId 记「已经落到过的那张卡」, 同一张卡不重复展开和滚动。
   *  LaunchedEffect 换成三个显式触发点: 回填完成 / adopt 完成 / 新增时段。 */
  private tryLandingJump(): void {
    if (!this.showFullEditor) {
      return;
    }
    const targetIdx: number = this.landingBlockIndex();
    if (targetIdx < 0) {
      return;
    }
    const target: MeetingBlockDraft = this.meetingBlocks[targetIdx];
    if (this.autoExpandedBlockId === target.id) {
      return;
    }
    this.autoExpandedBlockId = target.id;
    this.setBlockExpanded(target.id);
    // LazyColumn 前面有 Spacer、基础信息、周次范围、时段标题 4 个 item + 校验卡(有则 +1);
    // targetIdx 是 meetingBlocks 下标, 不能直接当 List 下标
    const headerItemCount: number = 4 + (this.validationIssues.length > 0 ? 1 : 0);
    const listIndex: number = headerItemCount + targetIdx;
    this.landingPendingIndex = listIndex;
    this.performLandingJumpIfReady();
  }

  /** 布局就绪才执行滚动; 未就绪则暂存, 由 block ListItem onAppear 放行 (禁固定时长延迟) */
  private performLandingJumpIfReady(): void {
    if (this.landingPendingIndex < 0 || !this.listReady) {
      return;
    }
    const idx: number = this.landingPendingIndex;
    this.landingPendingIndex = -1;
    this.listScroller.scrollToIndex(idx, true, ScrollAlign.START);
  }

  // ── Kotlin save logic (lines 384-438) ──
  async save(): Promise<void> {
    // Android performSave 入口 (AddCourseScreen.kt:495): if (saving) return
    if (this.saving) {
      return;
    }
    this.saving = true;
    this.saveErrorMessage = '';
    try {
      const draftTimeJson: string = this.effectiveTimeJson();
      const issues: ValidationIssue[] = validateCourseDraft(
      this.courseName, this.meetingBlocks, this.startWeek, this.endWeek, draftTimeJson, getContext(this)
    );
    this.validationIssues = issues;
    if (issues.length > 0) {
      return;
    }
    // Android AddCourseScreen.kt:503-506 — a quick-add slot cannot be
    // saved into a different timetable than the one it originated from.
    if (this.initialSlotTableId > 0 && this.initialSlotTableId !== this.tableId) {
      this.saveErrorMessage =
        getContext(this).resourceManager.getStringSync($r('app.string.occurrence_table_changed'));
      return;
    }

    // issue#22: 周次随卡走 — 页面级 startWeek/endWeek 只作「应用到所有时段」的源
    // Kotlin lines 399-415: build drafts — 内容字段/周次逐卡取
    const drafts: CourseEntity[] = [];
    // Android AddCourseScreen.kt:503 — 编辑路径草稿行必须携带被编辑组的 groupId 才能进 RowKeyDiffer 同组桶做增量 diff (未变行 id 稳定);
    // 新建路径传空串由 assignGroupIds 分配组 id (Android 草稿带的新 UUID 同样被 assignGroupIds 覆写, 净效果一致)。
    const draftGid: string = this.editingCourse !== null ? this.editingCourse.groupId : '';
    for (const block of this.meetingBlocks) {
      const sortedDays: number[] = [...block.days].sort((a: number, b: number): number => a - b);
      for (const day of sortedDays) {
        // Android performSave: 固定日期行保真 — 固定日期卡必须单日单周, 否则报错中断
        if (block.fixedDate !== null && this.table !== null) {
          if (block.startWeek !== block.endWeek || block.days.length !== 1) {
            this.saveErrorMessage =
              getContext(this).resourceManager.getStringByNameSync('occurrence_fixed_single_day');
            return;
          }
        }
        const row: CourseEntity = buildCourseEntity(
          this.tableId, draftGid, this.courseName.trim(), day, block, this.courseAlias.trim(), draftTimeJson
        );
        // Android AddCourseScreen.kt:514-520: row.copy(fixedDate = dateOfWeek(...)) 只盖本卡本日新建的行,
        // 固定日期 = 表首日 + 本卡周次 + 该星期几推算 (单日单周守卫已保证该卡当日唯一)。
        if (block.fixedDate !== null && this.table !== null) {
          row.fixedDate = DateUtils.fullDate(DateUtils.dateOfWeek(this.table.startDate, block.startWeek, day));
        }
        drafts.push(row);
      }
    }

    // Android AddCourseScreen.kt:495-545 performSave 组色管线: 先改组色草稿只写 GROUP 行,
    // 再给「跟组却无色值」的 GROUP 行补已落库组色 (仅编辑已有课程且其组色源有自定义色时)
    applyGroupColorDraft(drafts, this.draftGroupColorHex);
    applySavedGroupColorToUncoloredRows(drafts,
      this.editingCourse !== null && this.draftGroupColorHex === null && hasCustomColorHex(this.savedGroupColorHex)
        ? this.savedGroupColorHex
        : null);

    if (!this.repo) {
      this.saveErrorMessage =
        getContext(this).resourceManager.getStringSync($r('app.string.pg_db_not_init'));
      return;
    }

    // 冲突闸门 — 对齐 Android AddCourseScreen.kt:536-541: 保存前 CourseOccurrences.conflictDetails
    // (整学期日历口径), 有冲突先弹「仍然保存 / 返回修改」, 返回修改即中断。
    // 组编辑沿用既有映射语义; 新建课才走调休询问链 — 对齐 Android :531/:535。
    // 生效时间表 (timeJson + 暂存槽位) 的副本参与冲突判定与调休询问, 与 Android
    // performSave 的 table = base.copy(timeJson = draftTimeJson) 同构。
    let resolved: CourseEntity[] = drafts;
    // Android AddCourseScreen.kt:529-532: base=页面快照回落新读; transfers/snapshot 保存时新读
    const base: TimeTableEntity | null = this.table ?? await this.repo.getTable(this.tableId);
    if (base === null) {
      return;
    }
    this.table = base;
    const transfers: HolidayTransferEntry[] = getHolidayTransfers(getContext(this), this.tableId);
    const snapshot: CourseEntity[] = await this.repo.getCourses(this.tableId);
    const editingGid: string | null =
      this.editingCourse !== null ? this.editingCourse.groupId : null;
    const tableCopy: TimeTableEntity | null = this.tableCopyWithTimeJson(draftTimeJson);
    if (tableCopy !== null) {
      if (this.editingCourse === null) {
        const chosen: CourseEntity[] | null = await OccurrenceSaveDialogs.destinations(
          getContext(this), drafts, tableCopy, transfers);
        if (chosen === null) {
          return;
        }
        resolved = chosen;
      }
      // Android kt:537: 冲突明细排除正在编辑的组
      const existing: CourseEntity[] =
        snapshot.filter((c: CourseEntity): boolean => c.groupId !== editingGid);
      const lines: string[] = CourseOccurrences.conflictDetails(resolved, existing, tableCopy, transfers);
      if (lines.length > 0) {
        const res: promptAction.ShowDialogSuccessResponse = await promptAction.showDialog({
          title: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_title')),
          message: lines.join('\n'),
          buttons: [
            { text: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_go_back')), color: colors(this.isDark).primary },
            { text: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_save_anyway')), color: colors(this.isDark).primary }
          ]
        });
        if (res.index !== 1) {
          return;
        }
      }
    }

    // Android AddCourseScreen.kt:541-542: saveCourseDraft — 预期快照校验+差异写+边缘槽位回收,
    // timeJson 变化在 repo 内落 period/table 行 (替代旧 updateCourseGroup/insertCourses+updateTable)
    const saved: boolean = await this.repo.saveCourseDraft(
      resolved, editingGid, snapshot, base, this.effectiveTimeJson(), transfers, this.expectedPeriod);
    if (!saved) {
      this.saveErrorMessage =
        getContext(this).resourceManager.getStringSync($r('app.string.occurrence_draft_stale'));
      return;
    }
    this.hasChanges = false;
    router.back();
    } catch (e) {
      console.error('AddCoursePage: error', e);
      const message: string = e instanceof Error ? e.message : '';
      this.saveErrorMessage = message.length > 0
        ? message
        : getContext(this).resourceManager.getStringSync($r('app.string.occurrence_save_failed'));
    } finally {
      // Android AddCourseScreen.kt:546 finally { saving = false }
      this.saving = false;
    }
  }

  // ── Kotlin delete logic (lines 452-489) ──
  async deleteCourse(): Promise<void> {
    try {
      if (!this.editingCourse || !this.repo) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_course_not_deletable')));
      }
      await this.repo.deleteCourseGroup(this.tableId, this.editingCourse.groupId);
      router.back();
    } catch (e) {
      console.error('AddCoursePage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  /** 生效时间表副本 — Android base.copy(timeJson = draftTimeJson) 等价 (浅拷贝换 timeJson) */
  private tableCopyWithTimeJson(effJson: string): TimeTableEntity | null {
    const t: TimeTableEntity | null = this.table;
    if (t === null) {
      return null;
    }
    const copy: TimeTableEntity = new TimeTableEntity();
    copy.id = t.id;
    copy.name = t.name;
    copy.startDate = t.startDate;
    copy.maxWeek = t.maxWeek;
    copy.nodesPerDay = t.nodesPerDay;
    copy.timeJson = effJson;
    copy.color = t.color;
    copy.isDefault = t.isDefault;
    copy.smartConfigJson = t.smartConfigJson;
    copy.createdAt = t.createdAt;
    copy.periodTableId = t.periodTableId;
    copy.preBindSnapshotJson = t.preBindSnapshotJson;
    copy.reminderEnabled = t.reminderEnabled;
    copy.reminderOverride = t.reminderOverride;
    copy.importSourceJson = t.importSourceJson;
    copy.jwSchoolSourceJson = t.jwSchoolSourceJson;
    copy.jwSchoolSourceVerified = t.jwSchoolSourceVerified;
    return copy;
  }

  private updateMeetingBlock(id: number, update: (block: MeetingBlockDraft) => void): void {
    this.hasChanges = true;
    const updated: MeetingBlockDraft[] = this.meetingBlocks.map((item: MeetingBlockDraft) => {
      if (item.id !== id) return item;
      const next: MeetingBlockDraft = item.clone();
      update(next);
      return next;
    });
    this.meetingBlocks = updated;
  }

  /** Android AddCourseScreen.kt:329-343: 当前组色源 = 本次改组色草稿优先, 无草稿回落已落库组色源 */
  private groupSourceHex(): string {
    return this.draftGroupColorHex ?? this.savedGroupColorHex;
  }

  /** 折叠开关 — 不置 hasChanges (Android onToggle 直接写 expanded, 不算用户改动) */
  private toggleBlockExpanded(id: number): void {
    this.meetingBlocks = this.meetingBlocks.map((item: MeetingBlockDraft): MeetingBlockDraft => {
      if (item.id !== id) return item;
      const next: MeetingBlockDraft = item.clone();
      next.expanded = !next.expanded;
      return next;
    });
  }

  private toggleMeetingDay(block: MeetingBlockDraft, day: number): void {
    this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
      if (next.days.includes(day)) {
        next.days = next.days.filter((value: number): boolean => value !== day);
      } else {
        next.days = [...next.days, day];
      }
    });
  }

  private toggleMeetingWeek(block: MeetingBlockDraft, week: number): void {
    const maxWeek: number = this.maxWeekClamped();
    this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
      next.selectedWeeks = toggleWeek(next.selectedWeeks, week);
      const span: [number, number] | null = weekSpanOf(next.selectedWeeks, maxWeek);
      if (span !== null) {
        next.startWeek = span[0];
        next.endWeek = span[1];
      }
    });
  }

  // ═══════════════════════════════════════════════════════
  //  BUILD
  // ═══════════════════════════════════════════════════════
  build() {
    Stack() {
      if (!this.showFullEditor) {
        // 单次课紧凑表单 — 对齐 Android SingleOccurrenceCourseForm
        // (新建默认态: 摘要 + 基础字段 + 保存/更多; 完整编辑器走「更多」)
        this.SingleOccurrenceLayout();
      } else {
      Column() {
      if (this.errorMessage) {
        Text(this.errorMessage).fontSize(13).fontColor(colors(this.isDark).error).padding(16);
      }
      // ── Kotlin TopAppBar (lines 183-197) ──
      Row() {
        Image($r('app.media.ic_arrow_back'))
          .width(24).height(24)
          .fillColor(colors(this.isDark).onBackground)
          .onClick(() => { router.back(); });

        Text(this.editingCourse ? $r('app.string.edit_course') : $r('app.string.create_course'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 })
          .layoutWeight(1);

        if (this.editingCourse) {
          Image($r('app.media.ic_delete'))
            .width(22).height(22)
            .fillColor(colors(this.isDark).error)
            .onClick(() => { this.deleteCourseConfirm(); });
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .backgroundColor(colors(this.isDark).background);

      // ── Kotlin LazyColumn (lines 200-492) — ArkUI List 等价 (落地跳转 scrollToIndex) ──
      List({ scroller: this.listScroller }) {
        // Kotlin line 207: spacer
        ListItem() {
          Row() {}.height(2);
        }

        // Kotlin lines 209-213: ValidationCard
        if (this.validationIssues.length > 0) {
          ListItem() {
            this.ValidationCard(this.validationIssues);
          }
        }

        // Kotlin lines 215-289: 基本信息卡片
        ListItem() {
          this.CardSection(0, $r('app.string.course_basic_info'), $r('app.string.course_basic_info_sub'));
        }

        // Kotlin lines 291-320: 周范围卡片
        ListItem() {
          this.CardSection(1, $r('app.string.week_range'), $r('app.string.week_range_sub'));
        }

        // Kotlin lines 323-339: 上课时段标题
        ListItem() {
          Column() {
            Text($r('app.string.meeting_slots'))
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Text($r('app.string.meeting_slots_sub'))
              .fontSize(12)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ top: 2 });
          }
          .width('100%')
          .padding({ left: 4, right: 4, top: 8, bottom: 4 });
        }

        // Kotlin lines 342-353: MeetingBlockEditor per block
        ForEach(this.meetingBlocks, (block: MeetingBlockDraft, index: number) => {
          ListItem() {
            this.MeetingBlockEditor(block, index, this.getBlockIssues(block),
              this.meetingBlocks.length > 1);
          }
          .onAppear((): void => {
            // 首个 block 项出现 = List 完成首轮布局 (Android 首帧组合后即滚)
            this.listReady = true;
            this.performLandingJumpIfReady();
          })
        }, (block: MeetingBlockDraft) => block.id.toString());

        // Kotlin lines 356-379: 新增时段按钮
        ListItem() {
          Button($r('app.string.add_slot'))
            .width('100%')
            .height(46)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(16)
            .margin({ top: 8 })
            .onClick(() => {
              this.hasChanges = true;
              // Android: 新时段沿用上一张卡的老师/地点, 减少重复输入;
              // 时间、星期、周次仍采用新卡默认值, 避免误复制上一卡的时段。
              const previous: MeetingBlockDraft | null =
                this.meetingBlocks.length > 0 ? this.meetingBlocks[this.meetingBlocks.length - 1] : null;
              const init: MeetingBlockDraftInit = {
                id: this.nextBlockId,
                days: [2],
                isIrregularNode: false,
                selectedEdgeNode: 0,
                isIrregularTime: false,
                startNode: 3,
                step: 2,
                startTime: '10:00',
                endTime: '11:40',
                weekType: 0,
                startWeek: 1,
                endWeek: 16,
                selectedWeeks: new Set<number>(),
                teacher: previous !== null ? previous.teacher : '',
                room: previous !== null ? previous.room : '',
                note: '',
                color: '',
                // 新卡立刻要填 — 展开, 不等用户再点一次 (Android expanded = true)
                expanded: true
              };
              const newBlock: MeetingBlockDraft = new MeetingBlockDraft(init);
              // 新卡刚建出来的样子记下来 — adopt「在同名课程基础上修改」时不带没动过的空白卡
              newBlock.blankRows = savedRowsOf(newBlock);
              this.meetingBlocks = [...this.meetingBlocks, newBlock];
              this.nextBlockId += 1;
              // Android LaunchedEffect(meetingBlocks.size) 语义: 新卡加入时若命中卡
              // 还没落过, 也要落 (守卫拦住已落过的, 不强撑开用户收起的卡)
              this.tryLandingJump();
            });
        }

        // Kotlin lines 381-450: 保存按钮
        ListItem() {
          Button(this.editingCourse ? $r('app.string.save_course') : $r('app.string.create_course_btn'))
            .width('100%')
            .height(54)
            .fontSize(16)
            .fontColor('#FFFFFF')
            .backgroundColor('#FF6750A4')
            .borderRadius(18)
            .margin({ top: 20 })
            .enabled(this.canSave() && !this.saving)
            .opacity(this.canSave() && !this.saving ? 1 : 0.5)
            .onClick(() => { this.save(); });
        }

        // Kotlin lines 452-489: 删除按钮（编辑模式）
        if (this.editingCourse) {
          ListItem() {
            Button($r('app.string.delete_course'))
              .width('100%')
              .height(48)
              .fontSize(15)
              .fontColor(colors(this.isDark).onErrorContainer)
              .backgroundColor(colors(this.isDark).errorContainer)
              .borderRadius(18)
              .margin({ top: 12 })
              .onClick(() => { this.showDeleteDialog = true; });
          }
        }

        // Kotlin line 491: spacer
        ListItem() {
          Row() {}.height(32);
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      .layoutWeight(1)
      .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%')
      .backgroundColor(colors(this.isDark).background);
      } // ── else (完整编辑器) ──

    // ── Kotlin ColorPickerDialog (lines 494-503) ──
    if (this.showColorPicker) {
      this.ColorPickerDialog();
    }

    // ── 改组色确认弹窗 (Android kt:572-605): pendingGroupColorHex 非空时弹, 确认进草稿 ──
    if (this.pendingGroupColorHex !== null) {
      this.GroupColorConfirmDialog();
    }

    // ── issue#23 弹层挂载: 候选 / 新建槽位 / 槽位默认时间编辑 ──
    if (this.edgePickTargetBlockId >= 0) {
      this.EdgeCandidatePickerDialog();
    }
    if (this.newSlotBlockId >= 0) {
      this.NewEdgeSlotDialog();
    }
    if (this.slotEditNode >= 0) {
      this.SlotEditDialog();
    }

    // ── Kotlin delete confirm AlertDialog (lines 467-487) ──
    if (this.showDeleteDialog) {
      this.DeleteConfirmDialog();
    }
    if (this.saveErrorMessage.length > 0) {
      this.SaveErrorDialog();
    }

    // ── 放弃更改确认对话框 ──
    }
    .width('100%')
    .height('100%');
  }

  // ── 删除确认状态 ──
  @State showDeleteDialog: boolean = false;

  /**
   * 单次课紧凑表单 — 对齐 Android SingleOccurrenceCourseForm (128L):
   * 摘要行 + 校验红字 + 名称/别名/教师/教室/备注/颜色, 底部「保存课程」+
   * 「更多」(展开完整编辑器)。保存走与完整编辑器同一条 save() 管线。
   */
  @Builder
  SingleOccurrenceLayout() {
    Column() {
      // TopAppBar — 标题对齐 Android occurrence_add_title「添加单次课」
      Row() {
        Image($r('app.media.ic_arrow_back'))
          .width(24).height(24)
          .fillColor(colors(this.isDark).onBackground)
          .onClick(() => { router.back(); });
        Text($r('app.string.occurrence_add_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 })
          .layoutWeight(1);
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .backgroundColor(colors(this.isDark).background);

      Scroll() {
        Column() {
          Blank().height(2);
          if (this.validationIssues.length > 0) {
            this.ValidationCard(this.validationIssues);
          }
          Column() {
            Text(this.compactSummary())
              .fontSize(13)
              .fontColor(colors(this.isDark).onSurfaceVariant);
            if (this.errorMessage.length > 0) {
              Text(this.errorMessage)
                .fontSize(13)
                .fontColor(colors(this.isDark).error)
                .margin({ top: 6 });
            }
            TextInput({ text: this.courseName, placeholder: $r('app.string.course_name_required') })
              .id('addCourseNameInputEditor')
              .width('100%')
              .height(48)
              .borderRadius(18)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .margin({ top: 12 })
              .onChange((value: string): void => { this.courseName = value; this.hasChanges = true; });
            // 同名课程提示: 紧跟课名输入框下方 (Android SingleOccurrenceCourseForm 同款)
            if (this.sameNameCourse() !== null) {
              this.SameNameCoursePrompt();
            }
            TextInput({ text: this.courseAlias, placeholder: $r('app.string.course_alias') })
              .width('100%')
              .height(48)
              .borderRadius(18)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .margin({ top: 10 })
              .onChange((value: string): void => { this.courseAlias = value; this.hasChanges = true; });
            TextInput({ text: this.compactTeacher(), placeholder: $r('app.string.course_teacher') })
              .width('100%')
              .height(48)
              .borderRadius(18)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .margin({ top: 10 })
              .onChange((value: string): void => {
                this.updateCompactBlock((next: MeetingBlockDraft): void => { next.teacher = value; });
              });
            TextInput({ text: this.compactRoom(), placeholder: $r('app.string.course_room') })
              .width('100%')
              .height(48)
              .borderRadius(18)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .margin({ top: 10 })
              .onChange((value: string): void => {
                this.updateCompactBlock((next: MeetingBlockDraft): void => { next.room = value; });
              });
            TextInput({ text: this.compactNote(), placeholder: $r('app.string.course_note') })
              .width('100%')
              .height(80)
              .borderRadius(18)
              .backgroundColor(colors(this.isDark).surfaceContainerLowest)
              .margin({ top: 10 })
              .maxLines(4)
              .onChange((value: string): void => {
                this.updateCompactBlock((next: MeetingBlockDraft): void => { next.note = value; });
              });
            // 颜色行 — 绑定首卡 (Android #22: 紧凑表单共用逐卡颜色); 卡未就绪时不渲染
            if (this.meetingBlocks.length > 0) {
              this.ColorRow(this.meetingBlocks[0]);
            }
          }
          .width('100%')
          .padding(16)
          .borderRadius(24)
          .backgroundColor(colors(this.isDark).surfaceContainer);
          Blank().height(16);
        }
        .width('100%')
        .padding({ left: 16, right: 16 });
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off);

      // 底部动作区 — 对齐 SingleOccurrenceCourseForm bottomBar
      Column() {
        Button($r('app.string.save_course'))
          .width('100%')
          .height(50)
          .fontSize(16)
          .fontColor('#FFFFFF')
          .backgroundColor('#FF6750A4')
          .borderRadius(18)
          .enabled(this.canSave() && this.table !== null && !this.saving)
          .opacity(this.canSave() && this.table !== null && !this.saving ? 1 : 0.5)
          .onClick(() => { this.save(); });
        Button($r('app.string.occurrence_add_more'))
          .width('100%')
          .height(46)
          .fontSize(14)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(18)
          .margin({ top: 8 })
          .onClick(() => { this.showFullEditor = true; });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 12 });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  deleteCourseConfirm(): void {
    this.showDeleteDialog = true;
  }

  // ═══════════════════════════════════════════════════════
  //  @BUILDER 组件 — 等价 Kotlin @Composable 私有函数
  // ═══════════════════════════════════════════════════════

  // ── Kotlin ValidationCard (line 659) ──
  @Builder
  ValidationCard(issues: ValidationIssue[]) {
    Column() {
      Text($r('app.string.fix_issues_first'))
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(colors(this.isDark).onErrorContainer);

      ForEach(issues.slice(0, 4), (issue: ValidationIssue): void => {
        Text(`• ${issue.message}`)
          .fontSize(12)
          .fontColor(colors(this.isDark).onErrorContainer)
          .margin({ top: 4 });
      }, (_: ValidationIssue, idx: number) => `vi-${idx}`);

      // Kotlin line 682: more indicator
      if (issues.length > 4) {
        Text($r('app.string.more_unexpanded', issues.length - 4))
          .fontSize(11)
          .fontColor(colors(this.isDark).onErrorContainer)
          .margin({ top: 2 });
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(20)
    .backgroundColor(colors(this.isDark).errorContainer)
    .margin({ bottom: 16 });
  }

  private getBlockIssues(block: MeetingBlockDraft): string[] {
    const result: string[] = [];
    for (const issue of this.validationIssues) {
      if (issue.blockId === block.id) {
        result.push(issue.message);
      }
    }
    return result;
  }

  // ── Kotlin CardSection (line 692) ──
  @Builder
  CardSection(kind: number, title: Resource, subtitle: Resource) {
    Column() {
      Column() {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle)
          .fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ top: 2 });
      }.margin({ bottom: 8 });

      if (kind === 0) {
        this.BasicInfoFields();
      } else {
        this.WeekRangeRow();
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(24)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .margin({ bottom: 16 });
  }

  // ── Kotlin 基本信息内容 (lines 220-287) ──
  @Builder
  BasicInfoFields() {
    Column() {
      // Kotlin lines 221-229: 课程名称
      TextInput({ text: this.courseName, placeholder: $r('app.string.course_name_required') })
        .id('addCourseNameInput')
        .width('100%')
        .height(48)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .onChange((value: string): void => { this.courseName = value; this.hasChanges = true; });

      // Android AddCourseScreen.kt:760-790 — same-name prompt is between
      // course name and alias.
      if (this.sameNameCourse() !== null) {
        this.SameNameCoursePrompt();
      }

      // issue#26: 别名输入(可选) — 空 = 原名; 语义是"展示名", 不参与身份/匹配。
      // 位置对齐 Android: 紧跟课程名称输入框之后。
      TextInput({ text: this.courseAlias, placeholder: $r('app.string.course_alias') })
        .width('100%')
        .height(48)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .margin({ top: 10 })
        .onChange((value: string): void => { this.courseAlias = value; this.hasChanges = true; });

      // Android AddCourseScreen.kt:2049-2094 GroupColorSection: 课程级「组色」卡 — 显示组色源色样,
      // 点按打开取色器 (sentinel -1 = 组色目标), 确认后进 pending 确认弹窗。
      this.GroupColorSection();

      // issue#22: teacher/room/note/color 已下沉到每张时段卡 (见 MeetingBlockEditor)
    };
  }

  /** Kotlin SameNameCoursePrompt (line 1026): 单段红字 + 两按钮; 「改名」永远在前,
   *  「在同名课程基础上修改」永远在后。点「改名」光标回课名框。 */
  @Builder
  SameNameCoursePrompt() {
    Column() {
      Text($r('app.string.course_name_exists'))
        .fontSize(12)
        .fontColor(colors(this.isDark).error)
        .width('100%');
      Row() {
        Button($r('app.string.course_name_rename'))
          .height(40)
          .fontSize(13)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(16)
          .onClick(() => { this.focusCourseName(); });
        Button($r('app.string.course_name_modify_existing'))
          .height(40)
          .fontSize(13)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(16)
          .margin({ left: 8 })
          .onClick(() => {
            const existing: CourseEntity | null = this.sameNameCourse();
            if (existing !== null) {
              this.adoptExisting(existing);
            }
          });
      }
      .width('100%')
      .margin({ top: 8 });
    }
    .width('100%')
    .margin({ top: 8 });
  }

  // ── Kotlin 周范围行 (lines 296-319) ──
  @Builder
  WeekRangeRow() {
    IntRangeSlider({
      summary: this.pageWeekRangeStart() === this.pageWeekRangeEnd()
        ? getContext(this).resourceManager.getStringByNameSync(
          'slot_summary_week_single', this.pageWeekRangeStart())
        : getContext(this).resourceManager.getStringByNameSync(
          'slot_summary_week_range', this.pageWeekRangeStart(), this.pageWeekRangeEnd()),
      minValue: 1,
      maxValue: this.maxWeekClamped(),
      startValue: this.pageWeekRangeStart(),
      endValue: this.pageWeekRangeEnd(),
      initialStart: this.editingCourse !== null ? this.editingCourse.startWeek : 0,
      initialEnd: this.editingCourse !== null ? this.editingCourse.endWeek : 0,
      isDark: this.isDark,
      onValueChange: (start: number, end: number): void => {
        this.startWeek = start;
        this.endWeek = end;
        this.hasChanges = true;
      }
    })
      .width('100%');
    // issue#22: 显式应用 — 周次随卡走后, 页面级周次一键覆盖所有时段
    Button($r('app.string.apply_to_all_slots'))
      .width('100%')
      .height(46)
      .fontSize(14)
      .fontColor(colors(this.isDark).onSecondaryContainer)
      .backgroundColor(colors(this.isDark).secondaryContainer)
      .borderRadius(16)
      .margin({ top: 10 })
      .onClick(() => { this.applyWeeksToAllBlocks(); });
  }

  /** 「应用到所有时段」— 把页面级周次写进每张卡 (Android apply_to_all_slots) */
  private applyWeeksToAllBlocks(): void {
    this.hasChanges = true;
    const s: number = this.startWeek;
    const e: number = this.endWeek;
    this.meetingBlocks = this.meetingBlocks.map((item: MeetingBlockDraft): MeetingBlockDraft => {
      const next: MeetingBlockDraft = item.clone();
      next.startWeek = s;
      next.endWeek = e;
      return next;
    });
  }

  // ── Kotlin MeetingBlockEditor (line 724) ──
  @Builder
  MeetingBlockEditor(block: MeetingBlockDraft, index: number,
                     issues: string[], canRemove: boolean) {
    Column() {
      // Kotlin lines 748-770: Title row with close button
      Row() {
        Column() {
          Text($r('app.string.slot_n', index + 1))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface);
          // Android MeetingBlockSummary 两行可扫读摘要
          Text(this.blockCalendarSummary(block))
            .fontSize(11)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
          Text(this.blockDetailSummary(block))
            .fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 2 })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .layoutWeight(1);

        if (canRemove) {
          Image($r('app.media.ic_close'))
            .width(20).height(20)
            .fillColor(colors(this.isDark).onSurfaceVariant)
            .accessibilityDescription($r('app.string.delete_slot'))
            .onClick(() => {
              this.hasChanges = true;
              this.meetingBlocks = this.meetingBlocks.filter(
                (b: MeetingBlockDraft): boolean => b.id !== block.id
              );
            });
        }

        // 折叠箭头 — AccordionHeader 开关 (用户定令 2026-11-09)
        Image($r('app.media.ic_chevron_down'))
          .width(20).height(20)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .rotate({ x: 0, y: 0, z: 1, angle: block.expanded ? 180 : 0 })
          .margin({ left: canRemove ? 10 : 0 });
      }
      .width('100%')
      .onClick(() => { this.toggleBlockExpanded(block.id); });

      // AccordionContent: 展开才渲染 (收起态只留 标题+摘要+删除叉+箭头)
      if (block.expanded) {
      // Kotlin line 773: MultiDayPicker
      this.MultiDayPicker(block);

      // 标准卡: 第 startNode..startNode+step-1 节 (1..maxStd 与课表网格同源);
      // 非常规节次卡走槽位选择, 不渲染节次输入 (Android if (!block.isIrregularNode))
      if (!block.isIrregularNode) {
        if (this.maxStd() >= 1) {
          IntRangeSlider({
            summary: this.blockPeriodRangeStart(block) === this.blockPeriodRangeEnd(block)
              ? getContext(this).resourceManager.getStringByNameSync(
                'slot_summary_period_single', this.blockPeriodRangeStart(block))
              : getContext(this).resourceManager.getStringByNameSync(
                'slot_summary_period_range', this.blockPeriodRangeStart(block),
                this.blockPeriodRangeEnd(block),
                this.blockPeriodRangeEnd(block) - this.blockPeriodRangeStart(block) + 1),
            minValue: 1,
            maxValue: this.maxStd(),
            startValue: this.blockPeriodRangeStart(block),
            endValue: this.blockPeriodRangeEnd(block),
            initialStart: block.initialStartNode,
            initialEnd: block.initialStartNode > 0 && block.initialStep > 0
              ? block.initialStartNode + block.initialStep - 1 : 0,
            isDark: this.isDark,
            onValueChange: (start: number, end: number): void => {
              this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
                next.startNode = start;
                next.step = end - start + 1;
              });
            }
          })
            .width('100%');
        }
      }

      // issue#23: 非常规选项折叠栏 — 节次开关→候选弹层 / 时间开关→覆盖时间三输入
      this.IrregularOptionsSection(block);

      // issue#22: 周次 — 每时段独立; 按周次模式由 MultiWeekPicker 提供权威数据。
      if (block.weekType !== 3) {
        IntRangeSlider({
          summary: this.blockWeekRangeStart(block) === this.blockWeekRangeEnd(block)
            ? getContext(this).resourceManager.getStringByNameSync(
              'slot_summary_week_single', this.blockWeekRangeStart(block))
            : getContext(this).resourceManager.getStringByNameSync(
              'slot_summary_week_range', this.blockWeekRangeStart(block), this.blockWeekRangeEnd(block)),
          minValue: 1,
          maxValue: this.maxWeekClamped(),
          startValue: this.blockWeekRangeStart(block),
          endValue: this.blockWeekRangeEnd(block),
          initialStart: block.initialStartWeek,
          initialEnd: block.initialEndWeek,
          isDark: this.isDark,
          onValueChange: (start: number, end: number): void => {
            this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
              next.startWeek = start;
              next.endWeek = end;
            });
          }
        })
          .width('100%')
          .margin({ top: 10 });
      }

      // 单双周/按周次 — 4 态 SegmentedSwitcher (Android #491):
      // 0=每周 1=单周 2=双周 3=按周次列实际指定的周。落库 type = block.weekType。
      SegmentedSwitcher({
        labels: this.weekTypeLabels(),
        selectedIndex: block.weekType >= 0 && block.weekType <= 3 ? block.weekType : 0,
        isDark: this.isDark,
        onSelect: (idx: number): void => {
          this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
            if (idx === 3 && next.selectedWeeks.size === 0) {
              next.selectedWeeks = weeksFromRange(next.startWeek, next.endWeek, this.maxWeekClamped());
            }
            next.weekType = idx;
          });
        }
      })
        .margin({ top: 10 });

      if (block.weekType === 3) {
        this.MultiWeekPicker(block);
      }

      // issue#22: 老师/地点/备注下沉到每时段独立编辑 — 同名同周次不同地点时不再相互覆盖
      TextInput({ text: block.teacher, placeholder: $r('app.string.course_teacher') })
        .width('100%')
        .height(48)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .margin({ top: 10 })
        .onChange((value: string): void => {
          this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.teacher = value; });
        });
      TextInput({ text: block.room, placeholder: $r('app.string.course_room') })
        .width('100%')
        .height(48)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .margin({ top: 10 })
        .onChange((value: string): void => {
          this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.room = value; });
        });
      TextInput({ text: block.note, placeholder: $r('app.string.course_note') })
        .width('100%')
        .height(80)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .margin({ top: 10 })
        .maxLines(4)
        .onChange((value: string): void => {
          this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.note = value; });
        });

      // 颜色 — 每时段独立 (Android #22 ColorSection): 自动(默认紫) / 自定义色
      this.ColorRow(block);

      // Kotlin lines 820-830: per-block issues
      if (issues.length > 0) {
        Column() {
          ForEach(issues, (msg: string): void => {
            Text(msg)
              .fontSize(11)
              .fontColor(colors(this.isDark).error)
              .margin({ top: 2 });
          }, (_: string, idx: number) => `msg-${idx}`);
        }
        .margin({ top: 6 });
      }
      } // ── if (block.expanded) — AccordionContent ──
    }
    .width('100%')
    .padding(16)
    .borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainerHigh)
    .border({
      width: issues.length > 0 ? 1.5 : 0,
      color: colors(this.isDark).error,
      style: BorderStyle.Solid
    })
    .margin({ bottom: 16 });
  }

  private formatSelectedDays(block: MeetingBlockDraft): string {
    const names: string[] = localDayNames(getContext(this));
    const sortedDays: number[] = block.days.slice().sort((a: number, b: number): number => a - b);
    const labels: string[] = [];
    for (const day of sortedDays) {
      labels.push(names[day - 1]);
    }
    return labels.join(' / ');
  }

  /** 卡头摘要第一行: 星期 · 周次 · 单双周 (Android MeetingBlockSummary) */
  private blockCalendarSummary(block: MeetingBlockDraft): string {
    const ctx: Context = getContext(this);
    const daysText: string = block.days.length === 0
      ? ctx.resourceManager.getStringByNameSync('select_at_least_one_day')
      : this.formatSelectedDays(block);
    const weekText: string = block.startWeek === block.endWeek
      ? ctx.resourceManager.getStringByNameSync('slot_summary_week_single', block.startWeek)
      : ctx.resourceManager.getStringByNameSync('slot_summary_week_range', block.startWeek, block.endWeek);
    const labels: string[] = this.weekTypeLabels();
    const wt: number = block.weekType >= 0 && block.weekType <= 3 ? block.weekType : 0;
    return `${daysText} · ${weekText} · ${labels[wt]}`;
  }

  /** 卡头摘要第二行: 节次/时间 · 老师 · 地点 (Android MeetingBlockSummary) */
  private blockDetailSummary(block: MeetingBlockDraft): string {
    const ctx: Context = getContext(this);
    const effective: [string, string] | null =
      effectiveCourseTime(block.isIrregularTime, block.startTime, block.endTime,
        block.isIrregularNode ? block.selectedEdgeNode : block.startNode,
        block.isIrregularNode ? 1 : block.step,
        this.effectiveTimeJson());
    let timingText: string;
    if (block.isIrregularTime) {
      timingText = ctx.resourceManager.getStringByNameSync('slot_summary_time_range',
        block.startTime.length > 0 ? block.startTime : '--:--',
        block.endTime.length > 0 ? block.endTime : '--:--');
    } else if (block.isIrregularNode) {
      const nodeText: string = ctx.resourceManager.getStringByNameSync('edge_node_label', block.selectedEdgeNode);
      timingText = effective === null
        ? nodeText
        : `${nodeText} · ${ctx.resourceManager.getStringByNameSync('slot_summary_time_range', effective[0], effective[1])}`;
    } else if (block.step <= 1) {
      timingText = ctx.resourceManager.getStringByNameSync('slot_summary_period_single', block.startNode);
    } else {
      timingText = ctx.resourceManager.getStringByNameSync('slot_summary_period_range',
        block.startNode, block.startNode + block.step - 1, block.step);
    }
    const parts: string[] = [timingText];
    if (block.teacher.trim().length > 0) {
      parts.push(ctx.resourceManager.getStringByNameSync('slot_summary_teacher', block.teacher.trim()));
    }
    if (block.room.trim().length > 0) {
      parts.push(ctx.resourceManager.getStringByNameSync('slot_summary_room', block.room.trim()));
    }
    return parts.join(' · ');
  }

  /** 单双周切换器标签 — Android #491 四档: 每周/单周/双周/按周次 */
  private weekTypeLabels(): string[] {
    const ctx: Context = getContext(this);
    return [
      ctx.resourceManager.getStringByNameSync('week_every'),
      ctx.resourceManager.getStringByNameSync('week_odd'),
      ctx.resourceManager.getStringByNameSync('week_even'),
      ctx.resourceManager.getStringByNameSync('week_custom')
    ];
  }

  /** 紧凑表单绑定首卡 (Android #22: SingleOccurrenceCourseForm 绑 block 字段) */
  private firstBlock(): MeetingBlockDraft | null {
    return this.meetingBlocks.length > 0 ? this.meetingBlocks[0] : null;
  }

  private compactTeacher(): string {
    const fb: MeetingBlockDraft | null = this.firstBlock();
    return fb !== null ? fb.teacher : '';
  }

  private compactRoom(): string {
    const fb: MeetingBlockDraft | null = this.firstBlock();
    return fb !== null ? fb.room : '';
  }

  private compactNote(): string {
    const fb: MeetingBlockDraft | null = this.firstBlock();
    return fb !== null ? fb.note : '';
  }

  private compactColor(): string {
    const fb: MeetingBlockDraft | null = this.firstBlock();
    return fb !== null ? fb.color : '';
  }

  /** 紧凑表单摘要 — 周次取首卡 (对齐 Android block.startWeek 口径) */
  private compactSummary(): string {
    const fb: MeetingBlockDraft | null = this.firstBlock();
    const week: number = fb !== null ? fb.startWeek : this.startWeek;
    return singleOccurrenceSummary(this.table, week, fb, getContext(this));
  }

  private updateCompactBlock(mutate: (next: MeetingBlockDraft) => void): void {
    const fb: MeetingBlockDraft | null = this.firstBlock();
    if (fb !== null) {
      this.updateMeetingBlock(fb.id, mutate);
    }
  }

  /** 多日选择器的星期标签 — day_names 数组资源, 对齐 Android MultiDayPicker */
  private multiDayLabels(): string[] {
    return localDayNames(getContext(this));
  }

  // ═══════════════════════════════════════════════════════
  //  issue#23 非常规选项折叠栏 (Android IrregularOptionsSection)
  // ═══════════════════════════════════════════════════════
  @Builder
  IrregularOptionsSection(block: MeetingBlockDraft) {
    Column() {
      // 栏头: 标题 + 摘要 + 箭头, 整行可点 (AccordionHeader 等价)
      Row() {
        Column() {
          Text($r('app.string.irregular_options_section'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSurface);
          Text(this.irregularHeaderSummary(block))
            .fontSize(11)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 2 })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        Image($r('app.media.ic_chevron_down'))
          .width(18).height(18)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .rotate({ x: 0, y: 0, z: 1, angle: block.irregularOptionsExpanded ? 180 : 0 });
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .onClick(() => { this.toggleIrregularExpanded(block); });

      // AccordionContent: 展开才渲染
      if (block.irregularOptionsExpanded) {
        Column() {
          // 开关一 — 非常规节次 (§4 逐卡开关, 行为原样保留)
          this.SwitchRow($r('app.string.irregular_node_switch'), $r('app.string.irregular_node_switch_sub'),
            block.isIrregularNode, (on: boolean): void => { this.onIrregularNodeToggle(block, on); });

          if (block.isIrregularNode) {
            // 非常规节次卡: 槽位摘要 + 默认时间编辑入口
            Row() {
              Text(this.edgeSlotSummary(block))
                .fontSize(13)
                .fontColor(colors(this.isDark).onSurface)
                .layoutWeight(1);
              if (this.edgeSlotIsExisting(block)) {
                Text($r('app.string.irregular_slot_edit_title'))
                  .fontSize(13)
                  .fontColor(colors(this.isDark).primary)
                  .onClick(() => {
                    const cand: EdgeCandidate | null = this.edgeSlotCandidate(block);
                    if (cand !== null) {
                      this.slotEditNode = cand.node;
                      this.slotEditStart = cand.start;
                      this.slotEditEnd = cand.end;
                    }
                  });
              }
            }
            .width('100%')
            .margin({ top: 10 });
          }

          // 开关二 — 非常规时间
          this.SwitchRow($r('app.string.irregular_time_switch'), $r('app.string.irregular_time_switch_sub'),
            block.isIrregularTime, (on: boolean): void => { this.onIrregularTimeToggle(block, on); });

          if (block.isIrregularTime) {
            // §2.4 B 规则: 起止/时长三输入, 最后编辑的输入对为权威
            Row() {
              this.TimeField($r('app.string.start_time'), block.startTime, (v: string): void => {
                this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
                  next.startTime = v;
                  next.durationText = minutesBetween(v, block.endTime);
                });
              });
              Text('～')
                .fontSize(14)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .margin({ left: 6, right: 6 });
              this.TimeField($r('app.string.end_time'), block.endTime, (v: string): void => {
                this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
                  next.endTime = v;
                  next.durationText = minutesBetween(block.startTime, v);
                });
              });
            }
            .width('100%')
            .margin({ top: 10 });
            // 时长(分钟) — 改时长反推结束时间; 跨午夜翻日回退清空交由校验报错
            Row() {
              Text($r('app.string.irregular_duration_label'))
                .fontSize(13)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width(96);
              TextInput({ text: block.durationText, placeholder: '' })
                .layoutWeight(1)
                .height(40)
                .borderRadius(14)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .type(InputType.Number)
                .onChange((value: string): void => {
                  this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
                    const mins: number = parseInt(value, 10);
                    if (isNaN(mins) || mins <= 0 || mins > 24 * 60) {
                      return;
                    }
                    next.durationText = String(mins);
                    const sParsed: [number, number] | null = parseHm(block.startTime);
                    if (sParsed === null) {
                      return;
                    }
                    const total: number = sParsed[0] * 60 + sParsed[1] + mins;
                    if (total >= 24 * 60) {
                      // 跨午夜回退清空交由校验报错 (Android plusMinutes 跨日回退)
                      next.endTime = '';
                      next.durationText = '';
                      return;
                    }
                    const hh: string = String(Math.floor(total / 60)).padStart(2, '0');
                    const mm: string = String(total % 60).padStart(2, '0');
                    next.endTime = `${hh}:${mm}`;
                  });
                });
            }
            .width('100%')
            .margin({ top: 10 });
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 12 });
      }
    }
    .width('100%')
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest)
    .margin({ top: 10 });
  }

  /** 折叠栏头摘要 — 收起但已启用选项时露出启用了什么 (Android irregularOptionsSummary) */
  private irregularHeaderSummary(block: MeetingBlockDraft): string {
    const ctx: Context = getContext(this);
    const parts: string[] = [];
    if (block.isIrregularNode) {
      const nodeLabel: string = ctx.resourceManager.getStringByNameSync('irregular_node_switch');
      if (block.selectedEdgeNode !== 0) {
        parts.push(`${nodeLabel} · ${ctx.resourceManager.getStringByNameSync('edge_node_label', block.selectedEdgeNode)}`);
      } else {
        parts.push(nodeLabel);
      }
    }
    if (block.isIrregularTime) {
      const timeLabel: string = ctx.resourceManager.getStringByNameSync('irregular_time_switch');
      if (block.startTime.length > 0 && block.endTime.length > 0) {
        parts.push(`${timeLabel} · ${block.startTime}–${block.endTime}`);
      } else {
        parts.push(timeLabel);
      }
    }
    if (parts.length === 0) {
      return ctx.resourceManager.getStringByNameSync('irregular_options_section_sub');
    }
    return parts.join(' / ');
  }

  /** 槽位摘要: 已有槽位显示 第N节 · start–end, 否则只显示 第N节 (Android edge_node_range) */
  private edgeSlotSummary(block: MeetingBlockDraft): string {
    const ctx: Context = getContext(this);
    const cand: EdgeCandidate | null = this.edgeSlotCandidate(block);
    if (cand !== null && cand.exists) {
      return ctx.resourceManager.getStringByNameSync('edge_node_range', cand.node, cand.start, cand.end);
    }
    return ctx.resourceManager.getStringByNameSync('edge_node_label', block.selectedEdgeNode);
  }

  private edgeSlotCandidate(block: MeetingBlockDraft): EdgeCandidate | null {
    return edgeCandidates(this.effectiveTimeJson()).find((c: EdgeCandidate): boolean =>
      c.node === block.selectedEdgeNode) ?? null;
  }

  private edgeSlotIsExisting(block: MeetingBlockDraft): boolean {
    const cand: EdgeCandidate | null = this.edgeSlotCandidate(block);
    return cand !== null && cand.exists;
  }

  /** 开关行 — Android SwitchRow 等价 (label + sub + Toggle) */
  @Builder
  SwitchRow(label: Resource, sub: Resource, checked: boolean, onChange: (on: boolean) => void) {
    Row() {
      Column() {
        Text(label)
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurface);
        Text(sub)
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ top: 2 });
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);

      Toggle({ type: ToggleType.Switch, isOn: checked })
        .onChange((on: boolean): void => { onChange(on); });
    }
    .width('100%')
    .margin({ top: 12 });
  }

  /** 非常规节次开关 — 开: 弹候选; 关: 回收本卡无他卡引用的 owned 暂存槽位 (§2.3) */
  private onIrregularNodeToggle(block: MeetingBlockDraft, on: boolean): void {
    if (on) {
      this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
        next.isIrregularNode = true;
      });
      this.edgePickTargetBlockId = block.id;
    } else {
      const released: number = block.selectedEdgeNode;
      this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
        next.isIrregularNode = false;
        next.selectedEdgeNode = 0;
      });
      // 无他卡引用的 owned 暂存槽位回收
      this.pendingEdgeInserts = this.pendingEdgeInserts.filter((ins: PendingEdgeInsert): boolean => {
        if (!(ins.ownerBlockId === block.id && ins.node === released)) {
          return true;
        }
        const referenced: boolean = this.meetingBlocks.some((o: MeetingBlockDraft): boolean =>
          o.id !== block.id && o.isIrregularNode && o.selectedEdgeNode === released);
        return referenced;
      });
    }
  }

  /** 非常规时间开关 — 开: 预填生效时间 + 派生时长; 关: 回落槽位默认 (清起止与时长) */
  private onIrregularTimeToggle(block: MeetingBlockDraft, on: boolean): void {
    if (on) {
      this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
        next.isIrregularTime = true;
        if (next.startTime.length === 0 || next.endTime.length === 0) {
          const r: [string, string] | null = next.effectiveRange(this.effectiveTimeJson());
          if (r !== null) {
            next.startTime = r[0];
            next.endTime = r[1];
          }
        }
        if (next.durationText.length === 0) {
          next.durationText = minutesBetween(next.startTime, next.endTime);
        }
      });
    } else {
      // 用户报障 2026-10-08: 漏置 false 会表现为「无法关闭」
      this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
        next.isIrregularTime = false;
        next.startTime = '';
        next.endTime = '';
        next.durationText = '';
      });
    }
  }

  /** toggleIrregularExpanded — 折叠栏开关 */
  private toggleIrregularExpanded(block: MeetingBlockDraft): void {
    this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
      next.irregularOptionsExpanded = !next.irregularOptionsExpanded;
    });
  }

  // ═══════════════════════════════════════════════════════
  //  issue#23 弹层: 候选 / 新建槽位 / 槽位默认时间编辑
  // ═══════════════════════════════════════════════════════

  /** 候选弹层 — Before 组升序 + After 组升序, 已有槽位带默认时间, 新建候选进新建弹层 */
  @Builder
  EdgeCandidatePickerDialog() {
    Column() {
      Column() {
        Text($r('app.string.irregular_node_pick'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 12 });
        Column() {
          ForEach(edgeCandidates(this.effectiveTimeJson()), (c: EdgeCandidate): void => {
            Row() {
              Text(c.exists
                ? getContext(this).resourceManager.getStringByNameSync('edge_node_range', c.node, c.start, c.end)
                : getContext(this).resourceManager.getStringByNameSync('irregular_node_new', c.node))
                .fontSize(14)
                .fontColor(c.exists ? colors(this.isDark).onSecondaryContainer : colors(this.isDark).onSurface);
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(12)
            .backgroundColor(c.exists ? colors(this.isDark).secondaryContainer : colors(this.isDark).surfaceContainerHighest)
            .margin({ bottom: 4 })
            .onClick(() => {
              if (c.exists) {
                this.updateMeetingBlock(this.edgePickTargetBlockId, (next: MeetingBlockDraft): void => {
                  next.isIrregularNode = true;
                  next.selectedEdgeNode = c.node;
                });
                this.edgePickTargetBlockId = -1;
              } else {
                this.newSlotBlockId = this.edgePickTargetBlockId;
                this.newSlotNode = c.node;
                this.newSlotEdgeClass = c.edgeClass;
                this.edgePickTargetBlockId = -1;
              }
            });
          }, (c: EdgeCandidate) => `${c.node}-${c.exists ? 1 : 0}`);
        }
        .width('100%');

        Button($r('app.string.cancel'))
          .width('100%')
          .height(42)
          .fontSize(14)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(16)
          .margin({ top: 8 })
          .onClick(() => { this.edgePickTargetBlockId = -1; });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('92%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.edgePickTargetBlockId = -1; });
  }

  /** 新建槽位弹层 — 输入起止时间后进 pendingEdgeInserts, 保存时写回课表 */
  @Builder
  NewEdgeSlotDialog() {
    Column() {
      Column() {
        Text(getContext(this).resourceManager.getStringByNameSync('irregular_node_new_title', this.newSlotNode))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 12 });
        Column() {
          this.TimeField($r('app.string.edge_insert_start_label'), this.newSlotStart, (v: string): void => {
            this.newSlotStart = v;
          });
          this.TimeField($r('app.string.edge_insert_end_label'), this.newSlotEnd, (v: string): void => {
            this.newSlotEnd = v;
          });
        }
        .width('100%')
        .padding({ left: 20, right: 20 });

        Row() {
          Button($r('app.string.cancel'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .onClick(() => { this.newSlotBlockId = -1; });

          Button($r('app.string.edge_insert_ok'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(16)
            .margin({ left: 16 })
            .enabled(parseHm(this.newSlotStart) !== null && parseHm(this.newSlotEnd) !== null)
            .onClick(() => {
              this.pendingEdgeInserts = [...this.pendingEdgeInserts,
                new PendingEdgeInsert(this.newSlotEdgeClass, this.newSlotNode, this.newSlotStart, this.newSlotEnd, this.newSlotBlockId)];
              this.updateMeetingBlock(this.newSlotBlockId, (next: MeetingBlockDraft): void => {
                next.isIrregularNode = true;
                next.selectedEdgeNode = this.newSlotNode;
                next.durationText = minutesBetween(this.newSlotStart, this.newSlotEnd);
              });
              this.newSlotBlockId = -1;
              this.newSlotStart = '';
              this.newSlotEnd = '';
            });
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 20, right: 20, bottom: 20, top: 12 });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('92%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.newSlotBlockId = -1; });
  }

  /** 槽位默认时间编辑弹层 — 保存时 updateEdgeNodeTimes 写回, 全局生效于引用该槽位的课程 */
  @Builder
  SlotEditDialog() {
    Column() {
      Column() {
        Text(getContext(this).resourceManager.getStringByNameSync('irregular_slot_edit_title', this.slotEditNode))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 12 });
        Column() {
          this.TimeField($r('app.string.edge_insert_start_label'), this.slotEditStart, (v: string): void => {
            this.slotEditStart = v;
          });
          this.TimeField($r('app.string.edge_insert_end_label'), this.slotEditEnd, (v: string): void => {
            this.slotEditEnd = v;
          });
        }
        .width('100%')
        .padding({ left: 20, right: 20 });

        Row() {
          Button($r('app.string.cancel'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .onClick(() => { this.slotEditNode = -1; });

          Button($r('app.string.edge_insert_ok'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(16)
            .margin({ left: 16 })
            .enabled(parseHm(this.slotEditStart) !== null && parseHm(this.slotEditEnd) !== null)
            .onClick(() => {
              // 同节点旧编辑项覆盖 (最新一次编辑为准)
              this.pendingEdgeEdits = this.pendingEdgeEdits.filter(
                (e: EdgeSlotEdit): boolean => e.node !== this.slotEditNode);
              this.pendingEdgeEdits = [...this.pendingEdgeEdits,
                new EdgeSlotEdit(this.slotEditNode, this.slotEditStart, this.slotEditEnd)];
              this.slotEditNode = -1;
            });
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 20, right: 20, bottom: 20, top: 12 });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('92%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.slotEditNode = -1; });
  }
  // ── Kotlin MultiDayPicker (line 887) ──
  @Builder
  MultiDayPicker(block: MeetingBlockDraft) {
    Column() {
      // Kotlin line 894: row 1: days 1-4
      Row() {
        ForEach(this.multiDayLabels().slice(0, 4), (dayLabel: string, di: number) => {
          Text(dayLabel)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(block.days.includes(di + 1) ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface)
            .height(42)
            .borderRadius(14)
            .backgroundColor(block.days.includes(di + 1) ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHighest)
            .border({
              width: block.days.includes(di + 1) ? 0 : 1,
              color: colors(this.isDark).outlineVariant,
              style: BorderStyle.Solid
            })
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .margin({ right: di < 3 ? 8 : 0 })
            .onClick(() => { this.toggleMeetingDay(block, di + 1); });
        }, (dayLabel: string, di: number) => `d1-${di}`);
      }
      .width('100%');

      // Kotlin line 894: row 2: days 5-7
      Row() {
        ForEach(this.multiDayLabels().slice(4, 7), (dayLabel: string, di: number) => {
          Text(dayLabel)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(block.days.includes(di + 5) ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface)
            .height(42)
            .borderRadius(14)
            .backgroundColor(block.days.includes(di + 5) ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHighest)
            .border({
              width: block.days.includes(di + 5) ? 0 : 1,
              color: colors(this.isDark).outlineVariant,
              style: BorderStyle.Solid
            })
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .margin({ right: di < 2 ? 8 : 0 })
            .onClick(() => { this.toggleMeetingDay(block, di + 5); });
        }, (dayLabel: string, di: number) => `d2-${di}`);

        // Kotlin line 922: spacer for the missing 4th slot
        Row().layoutWeight(1);
      }
      .width('100%')
      .margin({ top: 8 });
    }
    .margin({ top: 10 });
  }

  @Builder
  MultiWeekPicker(block: MeetingBlockDraft) {
    Column() {
      Text(getContext(this).resourceManager.getStringByNameSync(
        'week_pick_summary', this.selectedWeekCount(block)))
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ bottom: 8 });
      ForEach(this.weekRows(), (row: number[], rowIndex: number) => {
        Row() {
          ForEach(row, (week: number, weekIndex: number) => {
            Text(week.toString())
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(block.selectedWeeks.has(week)
                ? colors(this.isDark).onPrimary
                : colors(this.isDark).onSurface)
              .height(40)
              .borderRadius(12)
              .backgroundColor(block.selectedWeeks.has(week)
                ? colors(this.isDark).primary
                : colors(this.isDark).surfaceContainerHighest)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .margin({ right: weekIndex < row.length - 1 ? 6 : 0 })
              .onClick(() => { this.toggleMeetingWeek(block, week); });
          }, (week: number) => `w-${block.id}-${week}`);
          if (row.length < 7) {
            Row().layoutWeight(7 - row.length);
          }
        }
        .width('100%')
        .margin({ top: rowIndex > 0 ? 6 : 0 });
      }, (row: number[]) => row.join('-'));
    }
    .width('100%')
    .margin({ top: 10 });
  }

  private selectedWeekCount(block: MeetingBlockDraft): number {
    const maxWeek: number = this.maxWeekClamped();
    let count: number = 0;
    for (const week of block.selectedWeeks) {
      if (week >= 1 && week <= maxWeek) {
        count++;
      }
    }
    return count;
  }

  private weekRows(): number[][] {
    const maxWeek: number = this.maxWeekClamped();
    const rows: number[][] = [];
    for (let week: number = 1; week <= maxWeek; week += 7) {
      const row: number[] = [];
      for (let value: number = week; value < week + 7 && value <= maxWeek; value++) {
        row.push(value);
      }
      rows.push(row);
    }
    return rows;
  }

  // ── Kotlin NumberField as TextInput (line 930) ──
  // Note: Kotlin uses LaunchedEffect to sync. In ArkTS we use
  // a separate @Component with @Link for full control.
  // The NumberStepper (buttons) is used for UX simplicity.
  // For a pure text-input match, see NumberTextField below.

  // ── Kotlin TimeField (line 974) ──
  @Builder
  TimeField(label: Resource, value: string, onChange: (v: string) => void) {
    Column() {
      Text(label)
        .fontSize(11)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ bottom: 4 });
      TextInput({ text: value, placeholder: 'HH:mm' })
        .height(40)
        .borderRadius(14)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .type(InputType.Number)
        .maxLength(5)
        .layoutWeight(1)
        .onChange((v: string): void => {
          // Kotlin: filtered = txt.take(5)
          const filtered: string = v.replace(/[^0-9:]/g, '').substring(0, 5);
          onChange(filtered);
        });
    };
  }

  /** 颜色行三态 (Android ColorSection kt:2097-2207):
   *  GROUP(默认): 开关关, 色值留空, 渲染按组色源统一色; 显示组色色样+hex/自动(黄金角)。
   *  AUTO: 开关开, 色相按块序号黄金角发散; AUTO 圆点选中。
   *  CUSTOM: 开关开, 取色器固定 hex; 自定义圆点显示色值。
   *  开关左侧文案固定「自定义颜色」(只描述开=什么, 不随开关态变)。 */
  @Builder
  ColorRow(block: MeetingBlockDraft) {
    Row() {
      Text($r('app.string.course_field_color'))
        .fontSize(13)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .layoutWeight(1)
        .padding({ right: 8 });
      Row() {
        Text($r('app.string.color_custom_switch'))
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ right: 8 });
        Toggle({ type: ToggleType.Switch, isOn: block.colorMode !== COURSE_COLOR_MODE_GROUP })
          .selectedColor(colors(this.isDark).primary)
          .onChange((on: boolean): void => {
            this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
              next.colorMode = on ? COURSE_COLOR_MODE_AUTO : COURSE_COLOR_MODE_GROUP;
            });
          });
      }
      .alignItems(VerticalAlign.Center);
    }
    .width('100%')
    .margin({ top: 12 })
    .alignItems(VerticalAlign.Center);

    if (block.colorMode === COURSE_COLOR_MODE_GROUP) {
      // OFF = 跟随组色: 仅显示组色 (改组色入口在基础信息卡组色节)
      Row() {
        this.GroupColorSwatch(this.groupSourceHex());
        Text(hasCustomColorHex(this.groupSourceHex())
          ? this.groupSourceHex()
          : $r('app.string.color_group_auto'))
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ left: 8 });
      }
      .width('100%')
      .margin({ top: 8 })
      .alignItems(VerticalAlign.Center);
    }
    if (block.colorMode !== COURSE_COLOR_MODE_GROUP) {
      Row() {
        this.AutoColorDot(block.colorMode === COURSE_COLOR_MODE_AUTO, (): void => {
          this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => {
            next.colorMode = COURSE_COLOR_MODE_AUTO;
            next.color = '';
          });
        });
        this.CustomColorDot(
          block.color.length > 0 && block.colorMode === COURSE_COLOR_MODE_COURSE_CUSTOM ? block.color : null,
          (): void => {
            // Android AddCourseScreen.kt:2199 initialHex = block.colorState.ifBlank { "#FF6750A4" }:
            // 每次打开都从当前卡色值出发, 无自定义色时从哨兵紫出发 (Android 弹层关闭即销毁 HSV 状态, 不遗留)
            const seedHex: string =
              block.colorMode === COURSE_COLOR_MODE_COURSE_CUSTOM && block.color.length > 0 ? block.color : '#FF6750A4';
            const hsv: [number, number, number] = hexToHsv(seedHex);
            this.hue = hsv[0];
            this.saturation = hsv[1];
            this.valueLevel = hsv[2];
            this.colorPickerTargetBlockId = block.id;
            this.showColorPicker = true;
          });
        if (block.colorMode === COURSE_COLOR_MODE_COURSE_CUSTOM && block.color.length > 0) {
          Text(block.color)
            .fontSize(11)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ left: 6 });
        }
      }
      .width('100%')
      .margin({ top: 8 })
      .alignItems(VerticalAlign.Center);
    }
  }

  /** GROUP 模式组色色样 (Android GroupColorSwatch kt:2212-2226): 20dp 圆,
   *  有自定义组色显示色值, 无则 surfaceVariant 中性色 */
  @Builder
  GroupColorSwatch(hex: string) {
    Column() {
    }
    .width(20)
    .height(20)
    .borderRadius(10)
    .backgroundColor(hasCustomColorHex(hex)
      ? hex
      : colors(this.isDark).surfaceVariant);
  }

  /** Android AddCourseScreen.kt:2049-2094 GroupColorSection: 基础信息卡课程级组色节 —
   *  组色色样 + 当前组色描述 + 「改组色」按钮 (取色器 sentinel -1 = 组色目标)。 */
  @Builder
  GroupColorSection() {
    Column({ space: 8 }) {
      Row() {
        this.GroupColorSwatch(this.groupSourceHex());
        Column() {
          Text($r('app.string.course_group_color'))
            .fontSize(13)
            .fontColor(colors(this.isDark).onSurface);
          Text(hasCustomColorHex(this.groupSourceHex())
            ? this.groupSourceHex()
            : $r('app.string.color_group_auto'))
            .fontSize(11)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 2 });
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 10 });
      }
      .width('100%')
      .alignItems(VerticalAlign.Center);

      Row({ space: 8 }) {
        if (hasCustomColorHex(this.groupSourceHex())) {
          Button($r('app.string.reset_group_color'))
            .height(32)
            .fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .borderRadius(16)
            .border({ width: 0.5, color: colors(this.isDark).outlineVariant, style: BorderStyle.Solid })
            .onClick((): void => { this.pendingGroupColorHex = ''; });
        }
        Button($r('app.string.change_group_color'))
          .height(32)
          .fontSize(12)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(16)
          .onClick((): void => {
            const cur: string = this.groupSourceHex();
            const seedHex: string = cur.length > 0 ? cur : '#FF6750A4';
            const hsv: [number, number, number] = hexToHsv(seedHex);
            this.hue = hsv[0];
            this.saturation = hsv[1];
            this.valueLevel = hsv[2];
            this.colorPickerTargetBlockId = -1;
            this.showColorPicker = true;
          });
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center);
    }
    .width('100%')
    .margin({ top: 12 });
  }

  // ── Kotlin AutoColorDot (line 1005) ──
  @Builder
  AutoColorDot(selected: boolean, onClick: () => void) {
    Row() {
      Text($r('app.string.pg_auto_short'))
        .fontSize(11)
        .fontColor(colors(this.isDark).onSurfaceVariant);
    }
    .width(32)
    .height(32)
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceVariant)
    .justifyContent(FlexAlign.Center)
    .border({
      width: selected ? 2.5 : 0.5,
      color: selected ? colors(this.isDark).primary : colors(this.isDark).outlineVariant,
      style: BorderStyle.Solid
    })
    .onClick(onClick);
  }

  // ── Kotlin CustomColorDot (line 1027) ──
  @Builder
  CustomColorDot(hex: string | null, onClick: () => void) {
    Row() {
      if (hex === null) {
        Image($r('app.media.ic_add'))
          .width(16).height(16)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
    }
    .width(32)
    .height(32)
    .borderRadius(16)
    .backgroundColor(hex || colors(this.isDark).surfaceVariant)
    .justifyContent(FlexAlign.Center)
    .border({
      width: 0.5,
      color: colors(this.isDark).outlineVariant,
      style: BorderStyle.Solid
    })
    .margin({ left: 8 })
    .onClick(onClick);
  }

  // ═══════════════════════════════════════════════════════
  //  COLOR PICKER — Kotlin ColorPickerDialog (line 1054)
  // ═══════════════════════════════════════════════════════

  @Builder
  ColorPickerDialog() {
    Column() {
      Column() {
        // Kotlin line 1082-1084: title
        Text($r('app.string.pg_select_color'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 12 });

        Column() {
          // Kotlin lines 1091-1103: SV面板
          this.SVPanel();

          // Kotlin lines 1106-1113: 色相滑条
          this.HueSlider();

          // Kotlin lines 1116-1133: 预览 + Hex
          Row() {
            Row()
              .width(40)
              .height(40)
              .borderRadius(20)
              .backgroundColor(hsvToHex(this.hue, this.saturation, this.valueLevel))
              .border({
                width: 1,
                color: colors(this.isDark).outlineVariant,
                style: BorderStyle.Solid
              });

            Text(hsvToHex(this.hue, this.saturation, this.valueLevel))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ left: 12 });
          }
          .width('100%')
          .margin({ top: 12 });

          // Kotlin lines 1136-1145: buttons
          Row() {
            Button($r('app.string.cancel'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .backgroundColor('transparent')
              .onClick(() => { this.showColorPicker = false; });

            Button($r('app.string.ok'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(16)
              .margin({ left: 16 })
              .onClick(() => {
                this.hasChanges = true;
                // Android AddCourseScreen.kt:2197-2206: 取色器确认 — sentinel -1 = 组色目标, 进 pending 确认弹窗
                if (this.colorPickerTargetBlockId === -1) {
                  this.pendingGroupColorHex = hsvToHex(this.hue, this.saturation, this.valueLevel);
                  this.showColorPicker = false;
                  return;
                }
                // issue#22: 颜色写入打开取色器的那张时段卡 (colorPickerTargetBlockId)
                this.updateMeetingBlock(this.colorPickerTargetBlockId,
                  (next: MeetingBlockDraft): void => {
                  next.color = hsvToHex(this.hue, this.saturation, this.valueLevel);
                  next.colorMode = COURSE_COLOR_MODE_COURSE_CUSTOM;
                });
                this.showColorPicker = false;
              });
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
          .margin({ top: 16 });
        }
        .padding({ left: 20, right: 20, bottom: 20 });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('92%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.showColorPicker = false; });
  }

  // ── Kotlin SVPanel (line 1149) ──
  private svCanvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  private hueCanvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();

  @Builder
  SVPanel() {
    Column() {
      Canvas(this.svCanvasContext)
        .width('100%')
        .height(200)
        .onReady(() => { this.createSVCanvas(this.svCanvasContext); })
        .onTouch((event: TouchEvent) => {
          const touch = event.touches[0];
          if (touch && (event.type === TouchType.Down || event.type === TouchType.Move)) {
            const width: number = this.svCanvasContext.width;
            const height: number = this.svCanvasContext.height;
            if (width <= 0 || height <= 0) return;
            this.saturation = Math.max(0, Math.min(1, touch.x / width));
            this.valueLevel = Math.max(0, Math.min(1, 1 - touch.y / height));
            this.createSVCanvas(this.svCanvasContext);
          }
        });
    }
    .width('100%')
    .height(200)
    .borderRadius(16);
  }

  private createSVCanvas(context: CanvasRenderingContext2D): void {
    const w: number = context.width;
    const h: number = context.height;

    // Pure hue background
    const hueHex: string = hsvToHex(this.hue, 1.0, 1.0);
    context.fillStyle = hueHex;
    context.fillRect(0, 0, w, h);

    // White horizontal gradient (left→right)
    const whiteGrad: CanvasGradient = context.createLinearGradient(0, 0, w, 0);
    whiteGrad.addColorStop(0, 'rgba(255, 255, 255, 1)');
    whiteGrad.addColorStop(1, 'rgba(255, 255, 255, 0)');
    context.fillStyle = whiteGrad;
    context.fillRect(0, 0, w, h);

    // Black vertical gradient (top→bottom)
    const blackGrad: CanvasGradient = context.createLinearGradient(0, 0, 0, h);
    blackGrad.addColorStop(0, 'rgba(0, 0, 0, 0)');
    blackGrad.addColorStop(1, 'rgba(0, 0, 0, 1)');
    context.fillStyle = blackGrad;
    context.fillRect(0, 0, w, h);

    // Indicator (Kotlin: cx = saturation * width, cy = (1 - value) * height)
    const cx: number = this.saturation * w;
    const cy: number = (1 - this.valueLevel) * h;

    // Outer white circle
    context.beginPath();
    context.arc(cx, cy, 10, 0, Math.PI * 2);
    context.fillStyle = '#FFFFFF';
    context.fill();

    // Inner dark ring
    context.beginPath();
    context.arc(cx, cy, 10, 0, Math.PI * 2);
    context.strokeStyle = 'rgba(0, 0, 0, 0.3)';
    context.lineWidth = 2;
    context.stroke();
  }

  // ── Kotlin HueSlider (line 1206) ──
  @Builder
  HueSlider() {
    Column() {
      Canvas(this.hueCanvasContext)
        .width('100%')
        .borderRadius(18)
        .onReady(() => { this.createHueCanvas(this.hueCanvasContext); })
        .onTouch((event: TouchEvent) => {
          const touch = event.touches[0];
          if (touch && (event.type === TouchType.Down || event.type === TouchType.Move)) {
            const width: number = this.hueCanvasContext.width;
            if (width <= 0) return;
            this.hue = Math.max(0, Math.min(360, touch.x / width * 360));
            this.createHueCanvas(this.hueCanvasContext);
            this.createSVCanvas(this.svCanvasContext);
          }
        });
    }
    .width('100%')
    .height(36)
    .borderRadius(18);
  }

  private createHueCanvas(context: CanvasRenderingContext2D): void {
    const w: number = context.width;
    const h: number = context.height;
    const colors: string[] = [
      hsvToHex(0, 1, 1),
      hsvToHex(60, 1, 1),
      hsvToHex(120, 1, 1),
      hsvToHex(180, 1, 1),
      hsvToHex(240, 1, 1),
      hsvToHex(300, 1, 1),
      hsvToHex(360, 1, 1)
    ];

    const gradient: CanvasGradient = context.createLinearGradient(0, 0, w, 0);
    for (let i: number = 0; i < colors.length; i++) {
      gradient.addColorStop(i / (colors.length - 1), colors[i]);
    }
    context.fillStyle = gradient;
    context.fillRect(0, 0, w, h);

    // Indicator (Kotlin line 1245)
    const cx: number = (this.hue / 360) * w;
    const cy: number = h / 2;

    // White outer circle
    context.beginPath();
    context.arc(cx, cy, 10, 0, Math.PI * 2);
    context.fillStyle = '#FFFFFF';
    context.fill();

    // Current hue inner circle (Kotlin line 1248-1252)
    const currentHueHex: string = hsvToHex(this.hue, 1, 1);
    context.beginPath();
    context.arc(cx, cy, 8, 0, Math.PI * 2);
    context.fillStyle = currentHueHex;
    context.fill();
  }

  // ── Kotlin delete confirm AlertDialog (line 467) ──
  @Builder
  DeleteConfirmDialog() {
    Column() {
      Column() {
        Text($r('app.string.confirm_delete'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 8 });

        Text($r('app.string.delete_course_confirm', this.courseName))
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 20, right: 20, bottom: 16 });

        Row() {
          Button($r('app.string.cancel'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .onClick(() => { this.showDeleteDialog = false; });

          Button($r('app.string.delete'))
            .fontSize(14)
            .fontColor(colors(this.isDark).error)
            .backgroundColor('transparent')
            .margin({ left: 16 })
            .onClick(() => {
              this.showDeleteDialog = false;
              this.deleteCourse();
            });
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 20, right: 20, bottom: 20 });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('84%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.showDeleteDialog = false; });
  }

  /** Android saveError AlertDialog (AddCourseScreen.kt:548-555). */
  @Builder
  SaveErrorDialog() {
    Column() {
      Column() {
        Text($r('app.string.occurrence_save_error_title'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 8 });
        Text(this.saveErrorMessage)
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 20, right: 20, bottom: 16 });
        Row() {
          Button($r('app.string.ok'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(16)
            .onClick((): void => { this.saveErrorMessage = ''; });
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 20, right: 20, bottom: 20 });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('84%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.saveErrorMessage = ''; });
  }

  /** 改组色确认弹窗 (Android AddCourseScreen.kt:572-605): 色样+hex+影响说明,
   *  确认进草稿 (draftGroupColorHex), 不保存直接退出就丢弃; 取消清 pending。 */
  @Builder
  GroupColorConfirmDialog() {
    Column() {
      Column() {
        Text($r('app.string.group_color_confirm_title'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 8 });

        Row() {
          this.GroupColorSwatch(this.pendingGroupColorHex ?? '');
          Text((this.pendingGroupColorHex ?? '').length > 0
            ? this.pendingGroupColorHex ?? ''
            : $r('app.string.color_group_auto'))
            .fontSize(13)
            .fontColor(colors(this.isDark).onSurface)
            .margin({ left: 8 });
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 8 })
        .alignItems(VerticalAlign.Center);

        Text($r('app.string.group_color_confirm_msg'))
          .fontSize(13)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 20, right: 20, bottom: 16 });

        Row() {
          Button($r('app.string.cancel'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .onClick((): void => { this.pendingGroupColorHex = null; });

          Button($r('app.string.action_confirm'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(16)
            .margin({ left: 16 })
            .onClick((): void => {
              this.draftGroupColorHex = this.pendingGroupColorHex;
              this.pendingGroupColorHex = null;
            });
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 20, right: 20, bottom: 20 });
      }
      .backgroundColor(colors(this.isDark).surface)
      .borderRadius(20)
      .width('84%')
      .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.pendingGroupColorHex = null; });
  }
}

// ═══════════════════════════════════════════════════════
//  INT RANGE SLIDER — ArkUI currently exposes a single-thumb Slider.
//  This Canvas implementation keeps two integer thumbs on one track, matching
//  Android IntRangeSlider's non-crossing start/end behavior.
// ═══════════════════════════════════════════════════════
function sliderGhostColor(color: string, alpha: string): string {
  const normalized: string = color.toUpperCase();
  if (normalized.length === 9 && normalized.startsWith('#')) {
    return '#' + alpha + normalized.slice(3);
  }
  if (normalized.length === 7 && normalized.startsWith('#')) {
    return '#' + alpha + normalized.slice(1);
  }
  return color;
}

@Component
struct IntRangeSlider {
  @Prop summary: string = '';
  @Prop @Watch('syncValues') minValue: number = 1;
  @Prop @Watch('syncValues') maxValue: number = 30;
  @Prop @Watch('syncValues') startValue: number = 1;
  @Prop @Watch('syncValues') endValue: number = 1;
  /** Android initialStart/initialEnd; zero means a new card with no baseline. */
  @Prop @Watch('syncValues') initialStart: number = 0;
  @Prop @Watch('syncValues') initialEnd: number = 0;
  @Prop isDark: boolean = false;
  @State internalStart: number = 1;
  @State internalEnd: number = 1;
  @State trackWidth: number = 0;
  @State draggingThumb: number = 0;
  private canvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  onValueChange?: (start: number, end: number) => void;

  aboutToAppear(): void {
    this.syncValues();
  }

  private syncValues(): void {
    const min: number = Math.min(this.minValue, this.maxValue);
    const max: number = Math.max(this.minValue, this.maxValue);
    const shownStart: number = Math.max(min, Math.min(this.startValue, max));
    const shownEnd: number = Math.max(shownStart, Math.min(this.endValue, max));
    this.internalStart = shownStart;
    this.internalEnd = shownEnd;
    this.draw();
  }

  private trackLeft(): number {
    return 18;
  }

  private trackRight(): number {
    return Math.max(this.trackLeft(), this.trackWidth - 18);
  }

  private valueToX(value: number): number {
    const min: number = this.minValue;
    const max: number = this.maxValue;
    if (max <= min) {
      return this.trackLeft();
    }
    const fraction: number = (value - min) / (max - min);
    return this.trackLeft() + Math.max(0, Math.min(1, fraction))
      * (this.trackRight() - this.trackLeft());
  }

  private xToValue(x: number): number {
    const left: number = this.trackLeft();
    const right: number = this.trackRight();
    if (right <= left || this.maxValue <= this.minValue) {
      return this.minValue;
    }
    const fraction: number = Math.max(0, Math.min(1, (x - left) / (right - left)));
    return Math.round(this.minValue + fraction * (this.maxValue - this.minValue));
  }

  private emitValues(start: number, end: number): void {
    const boundedStart: number = Math.max(this.minValue, Math.min(Math.round(start), this.maxValue));
    const boundedEnd: number = Math.max(
      boundedStart,
      Math.min(Math.round(end), this.maxValue)
    );
    this.internalStart = boundedStart;
    this.internalEnd = boundedEnd;
    if (this.onValueChange !== undefined) {
      this.onValueChange(boundedStart, boundedEnd);
    }
    this.draw();
  }

  private handleTouch(event: TouchEvent): void {
    if (event.touches.length === 0) {
      return;
    }
    const touch = event.touches[0];
    const touchValue: number = this.xToValue(touch.x);
    if (event.type === TouchType.Down) {
      const startDistance: number = Math.abs(touch.x - this.valueToX(this.internalStart));
      const endDistance: number = Math.abs(touch.x - this.valueToX(this.internalEnd));
      this.draggingThumb = startDistance <= endDistance ? 1 : 2;
      this.updateFromTouch(touchValue);
    } else if (event.type === TouchType.Move) {
      this.updateFromTouch(touchValue);
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.updateFromTouch(touchValue);
      this.draggingThumb = 0;
    }
  }

  private updateFromTouch(value: number): void {
    if (this.draggingThumb === 1) {
      this.emitValues(Math.min(value, this.internalEnd), this.internalEnd);
    } else if (this.draggingThumb === 2) {
      this.emitValues(this.internalStart, Math.max(value, this.internalStart));
    }
  }

  private draw(): void {
    const width: number = this.canvasContext.width;
    const height: number = this.canvasContext.height;
    if (width <= 0 || height <= 0) {
      return;
    }
    const min: number = Math.min(this.minValue, this.maxValue);
    const max: number = Math.max(this.minValue, this.maxValue);
    const y: number = height / 2;
    const startX: number = this.valueToX(this.internalStart);
    const endX: number = this.valueToX(this.internalEnd);
    const palette: WakeUpColorScheme = colors(this.isDark);
    this.canvasContext.clearRect(0, 0, width, height);
    this.canvasContext.lineCap = 'round';
    this.canvasContext.lineWidth = 6;
    this.canvasContext.strokeStyle = palette.surfaceContainerHighest;
    this.canvasContext.beginPath();
    this.canvasContext.moveTo(this.trackLeft(), y);
    this.canvasContext.lineTo(this.trackRight(), y);
    this.canvasContext.stroke();
    this.canvasContext.strokeStyle = palette.primary;
    this.canvasContext.beginPath();
    this.canvasContext.moveTo(startX, y);
    this.canvasContext.lineTo(endX, y);
    this.canvasContext.stroke();
    this.canvasContext.fillStyle = palette.primary;
    this.canvasContext.beginPath();
    this.canvasContext.arc(startX, y, 9, 0, Math.PI * 2);
    this.canvasContext.fill();
    this.canvasContext.beginPath();
    this.canvasContext.arc(endX, y, 9, 0, Math.PI * 2);
    this.canvasContext.fill();

    // Android IntRangeSlider's original-value ghost: clamp with the same
    // display rules, then hide it when the current range returns to baseline.
    if (this.initialStart > 0 && this.initialEnd > 0) {
      const ghostStart: number = Math.max(min, Math.min(this.initialStart, max));
      const ghostEnd: number = Math.max(ghostStart, Math.min(this.initialEnd, max));
      if (ghostStart !== this.internalStart || ghostEnd !== this.internalEnd) {
        const ghostStartX: number = this.valueToX(ghostStart);
        const ghostEndX: number = this.valueToX(ghostEnd);
        this.canvasContext.strokeStyle = sliderGhostColor(palette.primary, '40');
        this.canvasContext.lineWidth = 6;
        if (Math.abs(ghostEndX - ghostStartX) >= 1) {
          this.canvasContext.beginPath();
          this.canvasContext.moveTo(ghostStartX, y);
          this.canvasContext.lineTo(ghostEndX, y);
          this.canvasContext.stroke();
        }
        this.canvasContext.fillStyle = sliderGhostColor(palette.primary, '66');
        this.canvasContext.beginPath();
        this.canvasContext.arc(ghostStartX, y, 9, 0, Math.PI * 2);
        this.canvasContext.fill();
        this.canvasContext.beginPath();
        this.canvasContext.arc(ghostEndX, y, 9, 0, Math.PI * 2);
        this.canvasContext.fill();
      }
    }
  }

  build() {
    Column() {
      Text(this.summary)
        .fontSize(13)
        .fontColor(colors(this.isDark).onSurface)
        .width('100%')
        .margin({ bottom: 2 });
      Row() {
        Text(String(this.internalStart))
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .width(28);
        Canvas(this.canvasContext)
          .layoutWeight(1)
          .height(44)
          .accessibilityDescription(this.summary)
          .onAreaChange((_oldArea: Area, newArea: Area): void => {
            this.trackWidth = Number(newArea.width);
            this.draw();
          })
          .onReady((): void => {
            this.trackWidth = Number(this.canvasContext.width);
            this.draw();
          })
          .onTouch((event: TouchEvent): void => {
            this.handleTouch(event);
          });
        Text(String(this.internalEnd))
          .fontSize(11)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .width(28)
          .textAlign(TextAlign.End);
      }
      .width('100%')
      .alignItems(VerticalAlign.Center);
    }
    .width('100%');
  }
}

// ═══════════════════════════════════════════════════════
//  NUMBER STEPPER — 可复用数字步进器
//  等价 Kotlin NumberField 中的 ↑↓ 操作 (line 930)
// ═══════════════════════════════════════════════════════
@Component
struct NumberStepper {
  @Prop label: string = '';
  @Prop min: number = 1;
  @Prop max: number = 30;
  @Prop value: number = 1;
  @Prop isDark: boolean = false;
  onValueChange?: (v: number) => void;

  build() {
    Row() {
      Text(this.label)
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .margin({ right: 6 });

      Text(`${this.value}`)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(colors(this.isDark).onSurface);

      Column() {
        Image($r('app.media.ic_chevron_up'))
          .width(14)
          .height(14)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .onClick(() => {
            if (this.value < this.max) {
              const nextValue: number = this.value + 1;
              if (this.onValueChange) {
                this.onValueChange(nextValue);
              }
            }
          });

        Image($r('app.media.ic_chevron_down'))
          .width(14)
          .height(14)
          .fillColor(colors(this.isDark).onSurfaceVariant)
          .margin({ top: 2 })
          .onClick(() => {
            if (this.value > this.min) {
              const nextValue: number = this.value - 1;
              if (this.onValueChange) {
                this.onValueChange(nextValue);
              }
            }
          });
      }
      .margin({ left: 6 });
    }
    .height(44)
    .padding({ left: 12, right: 12 })
    .borderRadius(18)
    .backgroundColor(colors(this.isDark).surfaceContainerLowest)
    .border({
      width: 1,
      color: colors(this.isDark).outlineVariant,
      style: BorderStyle.Solid
    });
  }
}

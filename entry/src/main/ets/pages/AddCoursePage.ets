/**
 * AddCoursePage — 完整翻译 AddCourseScreen.kt (1255行)
 * 保留所有：MeetingBlockDraft / initialMeetingBlock / buildCourseEntity /
 *   validateCourseDraft / blockRangeMinutes / parseNodeMinuteMap / parseHm /
 *   ValidationCard / CardSection / MeetingBlockEditor / IrregularOptionsSection /
 *   MultiDayPicker / NumberField / TimeField / AutoColorDot / CustomColorDot /
 *   ColorPickerDialog / SVPanel / HueSlider
 */
import { router, LengthMetrics, display } from '@kit.ArkUI';
import { CourseEntity, TimeTableEntity, encodeSelectedWeeks } from '../model/ScheduleData';
import { PeriodTableEntity, hydrateTable } from '../model/PeriodTableData';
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
import { WakeUpColorScheme, SleepyThemeContext, SleepyShapes, SleepyTypography, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { DialogActionButtons } from '../components/DialogActionButtons';
import { TimePickerField } from '../components/DateTimePickers';
import { SleepyFilledTextField } from '../components/SleepyFilledTextField';
import { TimeTableUtils, parseTimeSlotRows, maxStandardNode, insertEdgeNode, updateEdgeNodeTimes,
  edgeCandidates, EdgeCandidate, effectiveCourseTime, timeToNode } from '../utils/TimeTableUtils';
import { TimeSlotRow } from '../model/ScheduleData';
import { SettingsChoiceControl } from '../components/SettingsCards';
import { SettingsLayout } from '../components/SettingsLayout';
import { IntRangeSlider } from '../components/IntRangeSlider';
import { DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  dialogShellBackground, dialogShellBlur, dialogActionsInConfirmSlot,
  dialogBlurOptions
} from '../components/GlassDialogShell';
import { withAlpha } from '../utils/HolidayGrey';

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
    id: id,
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
  // 旧数据与导入数据里有不带透明度的六位色值, 补成八位再拆
  const raw: string = hex.replace('#', '');
  const clean: string = raw.length === 6 ? 'FF' + raw : raw;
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

/**
 * glass 动作槽单键 — NativeGlassAlertActionButton (GlassOverlayContent.kt:331-377):
 * min48 胶囊 CircleShape(r24) + actionColor@0.12 底 + actionColor 字 17/21 Medium + h12v8。
 * issue#23 候选/新建/槽位编辑弹窗的裸 GlassButton 在 confirm/dismiss 槽
 * (LocalGlassAlertAction=true, GlassButtons.kt:249-256) 收敛到此形态;
 * 组几何 NativeGlassAlertActionGroup: inset16 / gap8 / 两键等宽横排 (kt:264-325)。
 * colors=Unspecified 的取消键 actionColor 也取 primary (kt:344)。
 */
/**
 * 时段卡各段的参数只传卡编号, 内容一律从 @State meetingBlocks 现取。
 * 卡片每次改动都会换成新对象, 传对象会让列表项一直拿着旧的那份。
 */
interface MeetingBlockParams {
  blockId: number;
}

interface ColorDotParams {
  selected: boolean;
  onClick: () => void;
}

interface CustomColorDotParams {
  hex: string | null;
  onClick: () => void;
}

/** 组色色样参数 */
interface GroupSwatchParams {
  hex: string;
}

/** 开关行参数 — ArkTS 显式 interface */
interface AddCourseSwitchRowParams {
  label: Resource;
  sub: Resource;
  checked: boolean;
  onChange: (on: boolean) => void;
}

@Component
struct EdgeGlassAction {
  @Prop label: string = '';
  @Prop actionColor: string = '';
  @Prop btnEnabled: boolean = true;
  onTap?: () => void;

  build() {
    Button() {
      Text(this.label)
        .fontSize(17)
        .lineHeight(21)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.actionColor)
    }
    .constraintSize({ minHeight: 48 })
      .backgroundColor(withAlpha(this.actionColor, 0.12))
      .borderRadius(24)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .enabled(this.btnEnabled)
      .onClick((): void => {
        if (this.onTap) {
          this.onTap();
        }
      })
  }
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
  /** 已经开始退出本页 */
  private leaving: boolean = false;
  /** Android saveError AlertDialog (AddCourseScreen.kt:548-555). */
  @State saveErrorMessage: string = '';
  @State meetingBlocks: MeetingBlockDraft[] = [];
  /** 当前课表全部课程 — 同名课程检测用 (Android state.courses) */
  @State courses: CourseEntity[] = [];
  // Kotlin ColorPickerDialog HSV state (lines 1072-1074)
  @State hue: number = 267;
  @State saturation: number = 0.5;
  @State valueLevel: number = 0.65;
  /** Android hueBaseline = 打开取色弹窗时刻的色相 (initialHSV remember) — 幽灵基线 */
  @State hueBaseline: number = 267;
  @State errorMessage: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) private dockTheme: string = 'classic';
  private currentThemeKey: string = 'default';


  /** @State — 标题/保存按钮/全量编辑器开关都读它; private 字段在 aboutToAppear 异步赋值后
   *  不触发重渲染, 编辑态会停留在首帧的「手动创建课程」(Android editingCourse 是 remember 态)。 */
  @State editingCourse: CourseEntity | null = null;
  private repo: ScheduleRepository | null = null;
  private tableId: number = 0;
  /** Android initialSlot.tableId, supplied by quick-add callers when available. */
  private initialSlotTableId: number = 0;
  private timeJson: string = DEFAULT_TIME_JSON;
  private nextBlockId: number = 2;
  /** 单次课紧凑表单 (对齐 Android: 无初始槽位 → 完整编辑器, 有初始槽位 → 紧凑态) */
  @State showFullEditor: boolean = true;
  /** 所属课表 (摘要行取 startDate 用) */
  /** @State — 保存按钮 enabled/底色在 build 读它, 异步装载后必须触发重渲染 */
  @State table: TimeTableEntity | null = null;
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
  @State pendingEdgeInserts: PendingEdgeInsert[] = [];
  /** issue#23: 已有槽位默认时间编辑暂存 (保存时 updateEdgeNodeTimes 写回) */
  @State pendingEdgeEdits: EdgeSlotEdit[] = [];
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
    // 路由参数与组件 context 必须在首个 await 之前同步捕获:
    // router.getParams() 依赖当前路由栈顶 UI context, await 之后再调用会抛
    // 100001 "UI execution context not found" (Previewer 与真机同口径)。
    const pageContext: Context = getContext(this);
    const params: Record<string, Object> = router.getParams() as Record<string, Object>;
    try {
      this.tableId = (params?.['tableId'] as number) ?? 0;
      this.initialSlotTableId = (params?.['initialSlotTableId'] as number) ?? 0;
      this.timeJson = (params?.['timeJson'] as string) || DEFAULT_TIME_JSON;
      const quickAddDay: number = (params?.['quickAddDay'] as number) ?? 0;
      const quickAddNode: number = (params?.['quickAddNode'] as number) ?? 0;
      const quickAddStep: number = (params?.['quickAddStep'] as number) ?? 0;
      const quickAddWeek: number = (params?.['quickAddWeek'] as number) ?? 0;

      await AppPrefs.init(pageContext);

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      const db: SleepyDatabase = await SleepyDatabase.init(pageContext);
      this.repo = new ScheduleRepository(db);
      this.nextBlockId = 1;
      if (this.tableId > 0) {
        await this.loadTable(this.repo);
        if (this.table !== null) {
          this.timeJson = this.table.timeJson;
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
    // 紧凑表单与完整编辑器各有课名框 (Android 同一 nameFocus); 按当前形态回焦
    this.getUIContext().getFocusController().requestFocus(
      this.showFullEditor ? 'addCourseNameInput' : 'addCourseNameInputEditor');
  }

  /**
   * 载入课表并套用绑定的作息 — 对齐 Android effectiveCurrentTable。
   * 编辑器的节次时间必须来自作息行: 课表自带的时间列是绑定前的旧值,
   * 拿它做底稿保存会把旧时间写回作息表。
   */
  private async loadTable(repo: ScheduleRepository): Promise<void> {
    const raw: TimeTableEntity | null = await repo.getTable(this.tableId);
    this.expectedPeriod = raw !== null && raw.periodTableId !== null
      ? await repo.getPeriodTable(raw.periodTableId) : null;
    this.table = raw === null ? null : hydrateTable(raw, this.expectedPeriod);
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
    if (this.saving || this.leaving) {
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
      // 提示卡在列表最上面, 保存按钮在最下面: 不滚回去就像点了没反应
      if (this.showFullEditor) {
        this.listScroller.scrollToIndex(0, true);
      }
      return;
    }
    // Android AddCourseScreen.kt:503-506 — a quick-add slot cannot be
    // saved into a different timetable than the one it originated from.
    if (this.initialSlotTableId > 0 && this.initialSlotTableId !== this.tableId) {
      this.saveErrorMessage =
        getContext(this).resourceManager.getStringSync($r('app.string.occurrence_table_changed'));
      return;
    }

    if (!this.repo) {
      this.saveErrorMessage =
        getContext(this).resourceManager.getStringSync($r('app.string.pg_db_not_init'));
      return;
    }
    // 还没有任何课表时先建一张再落课 (Android createEmptyTable)
    if (this.tableId <= 0) {
      await this.createFirstTable(this.repo);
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

    // 冲突闸门 — 对齐 Android AddCourseScreen.kt:536-541: 保存前 CourseOccurrences.conflictDetails
    // (整学期日历口径), 有冲突先弹「仍然保存 / 返回修改」, 返回修改即中断。
    // 组编辑沿用既有映射语义; 新建课才走调休询问链 — 对齐 Android :531/:535。
    // 生效时间表 (timeJson + 暂存槽位) 的副本参与冲突判定与调休询问, 与 Android
    // performSave 的 table = base.copy(timeJson = draftTimeJson) 同构。
    let resolved: CourseEntity[] = drafts;
    // Android AddCourseScreen.kt:529-532: base=页面快照回落新读; transfers/snapshot 保存时新读
    if (this.table === null) {
      await this.loadTable(this.repo);
    }
    const base: TimeTableEntity | null = this.table;
    if (base === null) {
      this.saveErrorMessage =
        getContext(this).resourceManager.getStringSync($r('app.string.edit_table_not_found'));
      return;
    }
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
        // 按返回键或点弹窗外面等于「返回修改」, 不能当成保存失败报错
        const choice: number | null = await OccurrenceSaveDialogs.ask(getContext(this),
          getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_title')),
          lines.join('\n'),
          [
            getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_go_back')),
            getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_save_anyway'))
          ]);
        if (choice !== 1) {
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
    this.leavePage();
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

  /** 没有课表 id 时新建一张空课表并载入, 名称与起始日同安卓 createEmptyTable */
  private async createFirstTable(repo: ScheduleRepository): Promise<void> {
    const tables: TimeTableEntity[] = await repo.getAllTables();
    const names: string[] = tables.map((t: TimeTableEntity): string => t.name);
    let index: number = tables.length + 1;
    let name: string = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
    while (names.includes(name)) {
      index++;
      name = getContext(this).resourceManager.getStringSync($r('app.string.default_table_with_num').id, index);
    }
    this.tableId = await repo.insertTable(new TimeTableEntity({
      name: name,
      startDate: DateUtils.fullDate(DateUtils.lastMonday()),
      isDefault: tables.length === 0,
      timeJson: DEFAULT_TIME_JSON
    }));
    await this.loadTable(repo);
  }

  // ── Kotlin delete logic (lines 452-489) ──
  async deleteCourse(): Promise<void> {
    if (this.saving || this.leaving) {
      return;
    }
    this.saving = true;
    try {
      if (!this.editingCourse || !this.repo) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_course_not_deletable')));
      }
      await this.repo.deleteCourseGroup(this.tableId, this.editingCourse.groupId);
      this.leavePage();
    } catch (e) {
      console.error('AddCoursePage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    } finally {
      this.saving = false;
    }
  }

  /** 只离开一次: 退场动画期间再点保存或返回, 不能重复写库或多退一页 */
  private leavePage(): void {
    if (this.leaving) {
      return;
    }
    this.leaving = true;
    router.back();
  }

  /** 用户发起的离开 (顶栏返回与系统返回/侧滑): 有未保存修改先确认 */
  private requestLeave(): void {
    if (this.saving || this.leaving) {
      return;
    }
    if (this.hasChanges) {
      this.showDiscardDialog = true;
      return;
    }
    this.leavePage();
  }

  /** 系统返回键: 保存中不退页; 有弹窗时只关最上层那个 (顺序与 build 里的叠放相反) */
  onBackPress(): boolean {
    if (this.saving || this.leaving) {
      return true;
    }
    if (this.showDiscardDialog) {
      this.showDiscardDialog = false;
      return true;
    }
    if (this.saveErrorMessage.length > 0) {
      this.saveErrorMessage = '';
      return true;
    }
    if (this.showDeleteDialog) {
      this.showDeleteDialog = false;
      return true;
    }
    if (this.slotEditNode >= 0) {
      this.slotEditNode = -1;
      return true;
    }
    if (this.newSlotBlockId >= 0) {
      this.newSlotBlockId = -1;
      return true;
    }
    if (this.edgePickTargetBlockId >= 0) {
      this.edgePickTargetBlockId = -1;
      return true;
    }
    if (this.pendingGroupColorHex !== null) {
      this.pendingGroupColorHex = null;
      return true;
    }
    if (this.showColorPicker) {
      this.showColorPicker = false;
      return true;
    }
    if (this.hasChanges) {
      this.showDiscardDialog = true;
      return true;
    }
    return false;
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
      // ── Kotlin TopAppBar (kt:701-719) — M3 默认: h64 + 返回48盒/24图标 +
      // 标题 titleLarge22/28 Normal; 删除入口在列表底部按钮 (kt:940-957), 顶栏无动作 ──
      Row() {
        Stack() {
          Image($r('app.media.ic_arrow_back'))
            .width(24).height(24)
            .fillColor(colors(this.isDark).onBackground)
            .accessibilityText($r('app.string.back'))
        }
        .width(48).height(48)
        .enabled(!this.saving)
        .opacity(this.saving ? 0.38 : 1)
        .onClick(() => { this.requestLeave(); });

        Text(this.editingCourse ? $r('app.string.edit_course') : $r('app.string.create_course'))
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .lineHeight(SleepyTypography.titleLarge.lineHeight)
          .fontWeight(FontWeight.Normal)
          .fontColor(colors(this.isDark).onBackground)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);
      }
      .width('100%')
      .height(64)
      .padding({ left: 4, right: 4 })
      .backgroundColor(colors(this.isDark).background);

      if (this.errorMessage) {
        Text(this.errorMessage).fontSize(12).fontColor(colors(this.isDark).error).padding(16);
      }

      // ── Kotlin LazyColumn (lines 200-492) — ArkUI List 等价 (落地跳转 scrollToIndex) ──
      List({ scroller: this.listScroller, space: 14 }) {
        // Kotlin line 207: spacer
        ListItem() {
          Row() {}.height(2);
        }

        // Kotlin lines 209-213: ValidationCard
        if (this.validationIssues.length > 0) {
          ListItem() {
            this.ValidationCard();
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
          // 分组标题样式; 左内缩与卡内文字对齐
          Column({ space: SettingsLayout.descriptionGap }) {
            Text($r('app.string.meeting_slots'))
              .fontSize(SettingsLayout.headingStyle.fontSize)
              .lineHeight(SettingsLayout.headingStyle.lineHeight)
              .fontWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS
                ? FontWeight.Medium : SettingsLayout.headingStyle.fontWeight)
              .fontColor(SettingsLayout.secondaryContentColor(this.isDark));
            Text($r('app.string.meeting_slots_sub'))
              .fontSize(SettingsLayout.descriptionStyle.fontSize)
              .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant);
          }
          .width('100%')
          .padding({ left: SettingsLayout.cardInset, right: SettingsLayout.cardInset })
          .alignItems(HorizontalAlign.Start);
        }

        // Kotlin lines 342-353: MeetingBlockEditor per block
        ForEach(this.meetingBlocks, (block: MeetingBlockDraft) => {
          ListItem() {
            this.MeetingBlockEditor({ blockId: block.id });
          }
          .onAppear((): void => {
            // 首个 block 项出现 = List 完成首轮布局 (Android 首帧组合后即滚)
            this.listReady = true;
            this.performLandingJumpIfReady();
          })
          // 键只用编号: 卡片内容由 blockById 从 @State 现取, 改动只刷新用到的属性。
          // 键里带内容会让每打一个字、滑杆每走一格都重建整张卡, 输入框失焦收键盘, 拖动中断。
        }, (block: MeetingBlockDraft) => `block-${block.id}`);

        // Kotlin lines 356-379: 新增时段按钮
        ListItem() {
          // Android SleepyGlassActionButton(tonal): FilledTonalButton min40 + large16 +
          // Icon(Add) + Spacer8 + labelLarge14
          Row({ space: 8 }) {
            Image($r('app.media.ic_add'))
              .width(24).height(24)
              .fillColor(colors(this.isDark).onSecondaryContainer);
            Text($r('app.string.add_slot'))
              .fontSize(14).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSecondaryContainer);
          }
          .width('100%')
          .constraintSize({ minHeight: 40 })
          .justifyContent(FlexAlign.Center)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .borderRadius(16)
          .backgroundColor(colors(this.isDark).secondaryContainer)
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
          // Android SleepyGlassActionButton: Icon(Check) + Spacer8 + labelLarge
          Row({ space: 8 }) {
            Image($r('app.media.ic_check'))
              .width(24).height(24)
              .fillColor(this.canSave() && !this.saving
              ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface);
            Text(this.editingCourse ? $r('app.string.save_course') : $r('app.string.create_course_btn'))
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.canSave() && !this.saving
              ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface);
          }
          .width('100%')
          .constraintSize({ minHeight: 40 })
          .justifyContent(FlexAlign.Center)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .borderRadius(SleepyShapes.large)
          .backgroundColor(this.canSave() && !this.saving
            ? colors(this.isDark).primary : colors(this.isDark).onSurface)
          .enabled(this.canSave() && !this.saving)
          .opacity(this.canSave() && !this.saving ? 1 : 0.38)
          .onClick(() => { this.save(); });
        }

        // Kotlin lines 452-489: 删除按钮（编辑模式）
        if (this.editingCourse) {
          ListItem() {
            Row({ space: 8 }) {
              Image($r('app.media.ic_delete'))
                .width(24).height(24)
                .fillColor(colors(this.isDark).onErrorContainer);
              Text($r('app.string.delete_course'))
                .fontSize(SleepyTypography.labelLarge.fontSize)
                .fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).onErrorContainer);
            }
            .width('100%')
            .constraintSize({ minHeight: 40 })
            .justifyContent(FlexAlign.Center)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .borderRadius(SleepyShapes.large)
            .backgroundColor(colors(this.isDark).errorContainer)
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
    if (this.showDiscardDialog) {
      this.DiscardChangesDialog();
    }
    }
    .width('100%')
    .height('100%');
  }

  // ── 删除确认状态 ──
  @State showDeleteDialog: boolean = false;
  @State showDiscardDialog: boolean = false;

  /**
   * 单次课紧凑表单 — 对齐 Android SingleOccurrenceCourseForm (128L):
   * 摘要行 + 校验红字 + 名称/别名/教师/教室/备注/颜色, 底部「保存课程」+
   * 「更多」(展开完整编辑器)。保存走与完整编辑器同一条 save() 管线。
   */
  @Builder
  SingleOccurrenceLayout() {
    Column() {
      // TopAppBar — Android SingleOccurrenceCourseForm.kt:60-74: M3 默认 h64 +
      // 返回48盒/24图标 + 标题 titleLarge22/28 Normal (saving 时返回禁用)
      Row() {
        Stack() {
          Image($r('app.media.ic_arrow_back'))
            .width(24).height(24)
            .fillColor(colors(this.isDark).onBackground)
            .accessibilityText($r('app.string.back'))
        }
        .width(48).height(48)
        .enabled(!this.saving)
        .opacity(this.saving ? 0.38 : 1)
        .onClick(() => { this.requestLeave(); });
        Text($r('app.string.occurrence_add_title'))
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .lineHeight(SleepyTypography.titleLarge.lineHeight)
          .fontWeight(FontWeight.Normal)
          .fontColor(colors(this.isDark).onBackground)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);
      }
      .width('100%')
      .height(64)
      .padding({ left: 4, right: 4 })
      .backgroundColor(colors(this.isDark).background);

      Scroll() {
        Column() {
          // Android SingleOccurrenceCourseForm.kt:104-135: 外层 padding16 +
          // 单卡 extraLarge28 surfaceContainer padding16 + spacedBy12;
          // 摘要 bodyMedium14 + 校验红字 (joinToString 换行, 默认 bodyMedium),
          // 无独立 ValidationCard (那是完整编辑器的形态)
          Column({ space: 12 }) {
            Text(this.compactSummary())
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .lineHeight(SleepyTypography.bodyMedium.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant);
            if (this.validationIssues.length > 0) {
              Text(this.validationIssues.map((i: ValidationIssue): string => i.message).join('\n'))
                .fontColor(colors(this.isDark).error)
                .width('100%');
            }
            SleepyFilledTextField({
              value: this.courseName,
              label: $r('app.string.course_name_required'),
              isDark: this.isDark,
              fieldEnabled: !this.saving,
              fieldId: 'addCourseNameInputEditor',
              onValueChange: (value: string): void => { this.courseName = value; this.hasChanges = true; }
            })
            // 同名课程提示: 紧跟课名输入框下方 (Android SingleOccurrenceCourseForm 同款)
            if (this.sameNameCourse() !== null) {
              this.SameNameCoursePrompt();
            }
            SleepyFilledTextField({
              value: this.courseAlias,
              label: $r('app.string.course_alias'),
              isDark: this.isDark,
              fieldEnabled: !this.saving,
              onValueChange: (value: string): void => { this.courseAlias = value; this.hasChanges = true; }
            })
            SleepyFilledTextField({
              value: this.compactTeacher(),
              label: $r('app.string.course_teacher'),
              isDark: this.isDark,
              fieldEnabled: !this.saving,
              onValueChange: (value: string): void => {
                this.updateCompactBlock((next: MeetingBlockDraft): void => { next.teacher = value; });
              }
            })
            SleepyFilledTextField({
              value: this.compactRoom(),
              label: $r('app.string.course_room'),
              isDark: this.isDark,
              fieldEnabled: !this.saving,
              onValueChange: (value: string): void => {
                this.updateCompactBlock((next: MeetingBlockDraft): void => { next.room = value; });
              }
            })
            SleepyFilledTextField({
              value: this.compactNote(),
              label: $r('app.string.course_note'),
              isDark: this.isDark,
              multiline: true,
              fieldEnabled: !this.saving,
              onValueChange: (value: string): void => {
                this.updateCompactBlock((next: MeetingBlockDraft): void => { next.note = value; });
              }
            })
            // 颜色行 — 绑定首卡 (Android #22: 紧凑表单共用逐卡颜色); 卡未就绪时不渲染
            if (this.meetingBlocks.length > 0) {
              this.ColorRow({ blockId: this.meetingBlocks[0].id });
            }
          }
          .width('100%')
          .padding(16)
          .borderRadius(28)
          .backgroundColor(colors(this.isDark).surfaceContainer);
        }
        .width('100%')
        .padding(16);
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .scrollBar(BarState.Off);

      // 底部动作区 — Android SingleOccurrenceCourseForm.kt:76-90 bottomBar:
      // navigationBarsPadding + h16v8 + spacedBy8; saving 时文案 occurrence_busy,
      // 「更多」saving 禁用; disabled M3 0.12/0.38
      Column({ space: 8 }) {
        Button(this.saving ? $r('app.string.occurrence_busy') : $r('app.string.save_course'))
          .width('100%')
          .constraintSize({ minHeight: 40 })
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.canSave() && this.table !== null && !this.saving
            ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface)
          .backgroundColor(this.canSave() && this.table !== null && !this.saving
            ? colors(this.isDark).primary : colors(this.isDark).onSurface)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .borderRadius(SleepyShapes.large)
          .enabled(this.canSave() && this.table !== null && !this.saving)
          .opacity(this.canSave() && this.table !== null && !this.saving ? 1 : 0.38)
          .onClick(() => { this.save(); });
        Button($r('app.string.occurrence_add_more'))
          .width('100%')
          .constraintSize({ minHeight: 40 })
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.saving ? colors(this.isDark).onSurface : colors(this.isDark).onSecondaryContainer)
          .backgroundColor(this.saving ? colors(this.isDark).onSurface : colors(this.isDark).secondaryContainer)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .borderRadius(SleepyShapes.large)
          .enabled(!this.saving)
          .opacity(this.saving ? 0.38 : 1)
          .onClick(() => { this.showFullEditor = true; });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  // ═══════════════════════════════════════════════════════
  //  @BUILDER 组件 — 等价 Kotlin @Composable 私有函数
  // ═══════════════════════════════════════════════════════

  // ── Kotlin ValidationCard (line 659) ──
  @Builder
  ValidationCard() {
    // Android ValidationCard (kt:659-690): large16/LG26 + errorContainer + padding14 +
    // spacedBy4; 标题为卡片标题 14 半粗; 条目 bodySmall12; more labelSmall11
    Column({ space: SettingsLayout.descriptionGap }) {
      Text($r('app.string.fix_issues_first'))
        .fontSize(SettingsLayout.cardTitleStyle.fontSize)
        .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
        .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
        .fontColor(colors(this.isDark).onErrorContainer);

      ForEach(this.validationIssues.slice(0, 4), (issue: ValidationIssue): void => {
        Text(`• ${issue.message}`)
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .lineHeight(SleepyTypography.bodySmall.lineHeight)
          .fontColor(colors(this.isDark).onErrorContainer);
      }, (issue: ValidationIssue, idx: number) => `vi-${idx}-${issue.message}`);

      // Kotlin line 682: more indicator
      if (this.validationIssues.length > 4) {
        Text(getContext(this).resourceManager.getStringSync($r('app.string.more_unexpanded').id, this.validationIssues.length - 4))
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .lineHeight(SleepyTypography.labelSmall.lineHeight)
          .fontColor(colors(this.isDark).onErrorContainer);
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.large)
    .backgroundColor(colors(this.isDark).errorContainer);
  }

  /** 按编号现取时段卡; 卡刚被删时列表项还会再算一次, 给一张收起的占位卡 */
  private blockById(id: number): MeetingBlockDraft {
    const found: MeetingBlockDraft | undefined =
      this.meetingBlocks.find((b: MeetingBlockDraft): boolean => b.id === id);
    if (found !== undefined) {
      return found;
    }
    const placeholder: MeetingBlockDraft = initialMeetingBlock(null, id);
    placeholder.expanded = false;
    return placeholder;
  }

  private blockIndex(id: number): number {
    return this.meetingBlocks.findIndex((b: MeetingBlockDraft): boolean => b.id === id);
  }

  private blockIssues(id: number): string[] {
    return this.validationIssues
      .filter((issue: ValidationIssue): boolean => issue.blockId === id)
      .map((issue: ValidationIssue): string => issue.message);
  }

  // ── Kotlin CardSection (line 692) ──
  @Builder
  CardSection(kind: number, title: Resource, subtitle: Resource) {
    // Android CardSection (kt:1375-1402): extraLarge28 + surfaceContainer + padding16 +
    // spacedBy12; 标题为卡片标题 14 半粗, 副标题说明 12, 标题组 spacedBy4
    Column({ space: 12 }) {
      Column({ space: SettingsLayout.descriptionGap }) {
        Text(title)
          .fontSize(SettingsLayout.cardTitleStyle.fontSize)
          .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
          .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle)
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }.width('100%').alignItems(HorizontalAlign.Start);

      if (kind === 0) {
        this.BasicInfoFields();
      } else {
        this.WeekRangeRow();
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(SleepyShapes.extraLarge)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }

  // ── Kotlin 基本信息内容 (lines 220-287) ──
  @Builder
  BasicInfoFields() {
    // Android kt:756-793: Column spacedBy12 + TextField(label 浮动) ×2 + 组色节
    Column({ space: 12 }) {
      // Kotlin lines 221-229: 课程名称 — TextField label 浮动 (非 placeholder)
      SleepyFilledTextField({
        value: this.courseName,
        label: $r('app.string.course_name_required'),
        isDark: this.isDark,
        fieldId: 'addCourseNameInput',
        onValueChange: (value: string): void => { this.courseName = value; this.hasChanges = true; }
      })

      // Android AddCourseScreen.kt:760-790 — same-name prompt is between
      // course name and alias.
      if (this.sameNameCourse() !== null) {
        this.SameNameCoursePrompt();
      }

      // issue#26: 别名输入(可选) — 空 = 原名; 语义是"展示名", 不参与身份/匹配。
      // 位置对齐 Android: 紧跟课程名称输入框之后。
      SleepyFilledTextField({
        value: this.courseAlias,
        label: $r('app.string.course_alias'),
        isDark: this.isDark,
        onValueChange: (value: string): void => { this.courseAlias = value; this.hasChanges = true; }
      })

      // Android AddCourseScreen.kt:2049-2094 GroupColorSection: 课程级「组色」卡 — 显示组色源色样,
      // 点按打开取色器 (sentinel -1 = 组色目标), 确认后进 pending 确认弹窗。
      this.GroupColorSection();

      // issue#22: teacher/room/note/color 已下沉到每张时段卡 (见 MeetingBlockEditor)
    }
    .width('100%');
  }

  /** Kotlin SameNameCoursePrompt (line 1026): 单段红字 + 两按钮; 「改名」永远在前,
   *  「在同名课程基础上修改」永远在后。点「改名」光标回课名框。 */
  @Builder
  SameNameCoursePrompt() {
    // Android kt:1068-1103: Column spacedBy8 { bodySmall error 文案;
    // FlowRow spacedBy8 { FilledTonalButton h48 large16 labelLarge ×2 } }
    Column({ space: 8 }) {
      Text($r('app.string.course_name_exists'))
        .fontSize(SleepyTypography.bodySmall.fontSize)
        .lineHeight(SleepyTypography.bodySmall.lineHeight)
        .fontColor(colors(this.isDark).error)
        .width('100%');
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        Button($r('app.string.course_name_rename'))
          .height(48)
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(SleepyShapes.large)
          .onClick(() => { this.focusCourseName(); });
        Button($r('app.string.course_name_modify_existing'))
          .height(48)
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(SleepyShapes.large)
          .onClick(() => {
            const existing: CourseEntity | null = this.sameNameCourse();
            if (existing !== null) {
              this.adoptExisting(existing);
            }
          });
      }
      .width('100%');
    }
    .width('100%');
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
      .width('100%')
      // Android kt:821: Modifier.padding(top = 8.dp)
      .margin({ top: 8 });
    // issue#22: 显式应用 — 周次随卡走后, 页面级周次一键覆盖所有时段
    // Android kt:824-835: FilledTonalButton fillMaxWidth + height(regularHeight 48) +
    // shape large16; 无外置 margin (间距由 CardSection spacedBy12 提供)
    Button($r('app.string.apply_to_all_slots'))
      .width('100%')
      .height(48)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(colors(this.isDark).onSecondaryContainer)
      .backgroundColor(colors(this.isDark).secondaryContainer)
      .borderRadius(16)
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
  MeetingBlockEditor($$: MeetingBlockParams) {
    // Android kt:1459-1509: 卡 large16 + padding14 + spacedBy12;
    // 卡头 AccordionHeader(contentPadding=0, min48, spacedBy8) +
    // 标题组 spacedBy3 (titleSmall14 SemiBold + labelSmall/bodySmall 摘要);
    // 动作簇 48dp IconButton 包 24dp 图标 (kt:1475-1494 + AccordionControls)
    Column({ space: 12 }) {
      // Kotlin lines 748-770: Title row with close button
      Row({ space: 8 }) {
        Column({ space: SettingsLayout.descriptionGap }) {
          Text(getContext(this).resourceManager.getStringSync($r('app.string.slot_n').id, this.blockIndex($$.blockId) + 1))
            .fontSize(SettingsLayout.cardTitleStyle.fontSize)
            .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
            .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface);
          // Android MeetingBlockSummary 两行可扫读摘要
          Text(this.blockCalendarSummary(this.blockById($$.blockId)))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .lineHeight(SleepyTypography.labelSmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
          Text(this.blockDetailSummary(this.blockById($$.blockId)))
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .lineHeight(SleepyTypography.bodySmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        if (this.meetingBlocks.length > 1) {
          Stack() {
            Image($r('app.media.ic_close'))
              .width(24).height(24)
              .fillColor(colors(this.isDark).onSurfaceVariant)
              .accessibilityText($r('app.string.delete_slot'))
          }
          .width(48).height(48)
          .onClick(() => {
            this.hasChanges = true;
            this.meetingBlocks = this.meetingBlocks.filter(
              (b: MeetingBlockDraft): boolean => b.id !== $$.blockId
            );
          });
        }

        // 折叠箭头 — AccordionIconButton 48 盒包 24 图标 (用户定令 2026-11-09)
        Stack() {
          Image($r('app.media.ic_chevron_down'))
            .width(24).height(24)
            .fillColor(colors(this.isDark).onSurfaceVariant)
            .rotate({ x: 0, y: 0, z: 1, angle: this.blockById($$.blockId).expanded ? 180 : 0 })
            .accessibilityText(this.blockById($$.blockId).expanded ? $r('app.string.collapse') : $r('app.string.expand'))
        }
        .width(48).height(48);
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => { this.toggleBlockExpanded($$.blockId); });

      // AccordionContent: 展开才渲染 (收起态只留 标题+摘要+删除叉+箭头)
      // Android kt:1508-1509: AccordionContent{Column spacedBy12} — 展开区显式 12 间距
      if (this.blockById($$.blockId).expanded) {
      Column({ space: 12 }) {
      // Kotlin line 773: MultiDayPicker
      this.MultiDayPicker({ blockId: $$.blockId });

      // 标准卡: 第 startNode..startNode+step-1 节 (1..maxStd 与课表网格同源);
      // 非常规节次卡走槽位选择, 不渲染节次输入 (Android if (!this.blockById($$.blockId).isIrregularNode))
      if (!this.blockById($$.blockId).isIrregularNode) {
        if (this.maxStd() >= 1) {
          IntRangeSlider({
            summary: this.blockPeriodRangeStart(this.blockById($$.blockId)) === this.blockPeriodRangeEnd(this.blockById($$.blockId))
              ? getContext(this).resourceManager.getStringByNameSync(
                'slot_summary_period_single', this.blockPeriodRangeStart(this.blockById($$.blockId)))
              : getContext(this).resourceManager.getStringByNameSync(
                'slot_summary_period_range', this.blockPeriodRangeStart(this.blockById($$.blockId)),
                this.blockPeriodRangeEnd(this.blockById($$.blockId)),
                this.blockPeriodRangeEnd(this.blockById($$.blockId)) - this.blockPeriodRangeStart(this.blockById($$.blockId)) + 1),
            minValue: 1,
            maxValue: this.maxStd(),
            startValue: this.blockPeriodRangeStart(this.blockById($$.blockId)),
            endValue: this.blockPeriodRangeEnd(this.blockById($$.blockId)),
            initialStart: this.blockById($$.blockId).initialStartNode,
            initialEnd: this.blockById($$.blockId).initialStartNode > 0 && this.blockById($$.blockId).initialStep > 0
              ? this.blockById($$.blockId).initialStartNode + this.blockById($$.blockId).initialStep - 1 : 0,
            isDark: this.isDark,
            onValueChange: (start: number, end: number): void => {
              this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
                next.startNode = start;
                next.step = end - start + 1;
              });
            }
          })
            .width('100%')
            // Android kt:1547: Modifier.padding(top = 4.dp)
            .margin({ top: 4 });
        }
      }

      // issue#23: 非常规选项折叠栏 — 节次开关→候选弹层 / 时间开关→覆盖时间三输入
      this.IrregularOptionsSection({ blockId: $$.blockId });

      // issue#22: 周次 — 每时段独立; 按周次模式由 MultiWeekPicker 提供权威数据。
      if (this.blockById($$.blockId).weekType !== 3) {
        IntRangeSlider({
          summary: this.blockWeekRangeStart(this.blockById($$.blockId)) === this.blockWeekRangeEnd(this.blockById($$.blockId))
            ? getContext(this).resourceManager.getStringByNameSync(
              'slot_summary_week_single', this.blockWeekRangeStart(this.blockById($$.blockId)))
            : getContext(this).resourceManager.getStringByNameSync(
              'slot_summary_week_range', this.blockWeekRangeStart(this.blockById($$.blockId)), this.blockWeekRangeEnd(this.blockById($$.blockId))),
          minValue: 1,
          maxValue: this.maxWeekClamped(),
          startValue: this.blockWeekRangeStart(this.blockById($$.blockId)),
          endValue: this.blockWeekRangeEnd(this.blockById($$.blockId)),
          initialStart: this.blockById($$.blockId).initialStartWeek,
          initialEnd: this.blockById($$.blockId).initialEndWeek,
          isDark: this.isDark,
          onValueChange: (start: number, end: number): void => {
            this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
              next.startWeek = start;
              next.endWeek = end;
            });
          }
        })
          .width('100%')
          // Android kt:1583: Modifier.padding(top = 4.dp)
          .margin({ top: 4 });
      }

      // 单双周/按周次 — 4 态分段控件 (Android #491):
      // 0=每周 1=单周 2=双周 3=按周次列实际指定的周。落库 type = this.blockById($$.blockId).weekType。
      SettingsChoiceControl({
        labels: this.weekTypeLabels(),
        selectedIndex: this.blockById($$.blockId).weekType >= 0 && this.blockById($$.blockId).weekType <= 3 ? this.blockById($$.blockId).weekType : 0,
        onSelect: (idx: number): void => {
          this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
            if (idx === 3 && next.selectedWeeks.size === 0) {
              next.selectedWeeks = weeksFromRange(next.startWeek, next.endWeek, this.maxWeekClamped());
            }
            next.weekType = idx;
          });
        }
      })
        .width('100%');

      if (this.blockById($$.blockId).weekType === 3) {
        this.MultiWeekPicker({ blockId: $$.blockId });
      }

      // issue#22: 老师/地点/备注下沉到每时段独立编辑 — 同名同周次不同地点时不再相互覆盖
      // Android kt:1616-1646: TextField label 浮动 ×3 (note minLines2 maxLines4)
      SleepyFilledTextField({
        value: this.blockById($$.blockId).teacher,
        label: $r('app.string.course_teacher'),
        isDark: this.isDark,
        onValueChange: (value: string): void => {
          this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => { next.teacher = value; });
        }
      })
      SleepyFilledTextField({
        value: this.blockById($$.blockId).room,
        label: $r('app.string.course_room'),
        isDark: this.isDark,
        onValueChange: (value: string): void => {
          this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => { next.room = value; });
        }
      })
      SleepyFilledTextField({
        value: this.blockById($$.blockId).note,
        label: $r('app.string.course_note'),
        isDark: this.isDark,
        multiline: true,
        onValueChange: (value: string): void => {
          this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => { next.note = value; });
        }
      })

      // 颜色 — 每时段独立 (Android #22 ColorSection): 自动(默认紫) / 自定义色
      this.ColorRow({ blockId: $$.blockId });
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start);
      } // ── if (this.blockById($$.blockId).expanded) — AccordionContent ──

      // 校验错误永远可见 — 卡收起也要看得见 (kt:1655-1666):
      // Column spacedBy4 + labelSmall error, 在 AccordionContent 之外
      if (this.blockIssues($$.blockId).length > 0) {
        Column({ space: 4 }) {
          ForEach(this.blockIssues($$.blockId), (msg: string): void => {
            Text(msg)
              .fontSize(SleepyTypography.labelSmall.fontSize)
              .lineHeight(SleepyTypography.labelSmall.lineHeight)
              .fontColor(colors(this.isDark).error)
              .width('100%');
          }, (msg: string, idx: number) => `msg-${idx}-${msg}`);
        }
        .width('100%');
      }
    }
    .width('100%')
    .padding(14)
    // Android kt:1462: LiquidGlass FlClashGlassShape(26f) / 其余 SleepyTheme.shapes.large
    .borderRadius(this.meetingCardRadius())
    .backgroundColor(this.blockIssues($$.blockId).length > 0 ? colors(this.isDark).errorContainer : colors(this.isDark).surfaceContainerHigh);
  }

  private meetingCardRadius(): number {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.large;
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
  IrregularOptionsSection($$: MeetingBlockParams) {
    // Android kt:1774-1815: 卡 medium12 + Highest 底; 栏头 AccordionHeader
    // h12v8 min48 + 标题组 spacedBy2 (bodyMedium14 SemiBold + labelSmall11);
    // chevron 48 盒 24 图标; 展开区 padding(12,12,0,12) spacedBy12
    Column() {
      // 栏头: 标题 + 摘要 + 箭头, 整行可点 (AccordionHeader 等价)
      Row({ space: 8 }) {
        Column({ space: SettingsLayout.descriptionGap }) {
          Text($r('app.string.irregular_options_section'))
            .fontSize(SettingsLayout.cardTitleStyle.fontSize)
            .lineHeight(SettingsLayout.cardTitleStyle.lineHeight)
            .fontWeight(SettingsLayout.cardTitleStyle.fontWeight)
            .fontColor(colors(this.isDark).onSurface);
          Text(this.irregularHeaderSummary(this.blockById($$.blockId)))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .lineHeight(SleepyTypography.labelSmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        Stack() {
          Image($r('app.media.ic_chevron_down'))
            .width(24).height(24)
            .fillColor(colors(this.isDark).onSurfaceVariant)
            .rotate({ x: 0, y: 0, z: 1, angle: this.blockById($$.blockId).irregularOptionsExpanded ? 180 : 0 })
            .accessibilityText(this.blockById($$.blockId).irregularOptionsExpanded ? $r('app.string.collapse') : $r('app.string.expand'))
        }
        .width(48).height(48);
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .onClick(() => { this.toggleIrregularExpanded(this.blockById($$.blockId)); });

      // AccordionContent: 展开才渲染
      if (this.blockById($$.blockId).irregularOptionsExpanded) {
        Column({ space: 12 }) {
          // 开关一 — 非常规节次 (§4 逐卡开关, 行为原样保留)
          this.SwitchRow({ label: $r('app.string.irregular_node_switch'), sub: $r('app.string.irregular_node_switch_sub'),
            checked: this.blockById($$.blockId).isIrregularNode, onChange: (on: boolean): void => { this.onIrregularNodeToggle(this.blockById($$.blockId), on); } });

          if (this.blockById($$.blockId).isIrregularNode) {
            // 非常规节次卡: 槽位摘要 bodyMedium + 编辑 IconButton48/24 (kt:1836-1882)
            Row({ space: 10 }) {
              Text(this.edgeSlotSummary(this.blockById($$.blockId)))
                .fontSize(SleepyTypography.bodyMedium.fontSize)
                .lineHeight(SleepyTypography.bodyMedium.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .layoutWeight(1);
              if (this.edgeSlotIsExisting(this.blockById($$.blockId))) {
                Stack() {
                  Image($r('app.media.ic_edit'))
                    .width(24).height(24)
                    .fillColor(colors(this.isDark).onSurfaceVariant)
                    .accessibilityText($r('app.string.irregular_slot_edit_title'))
                }
                .width(48).height(48)
                .onClick(() => {
                  const cand: EdgeCandidate | null = this.edgeSlotCandidate(this.blockById($$.blockId));
                  if (cand !== null) {
                    this.slotEditNode = cand.node;
                    this.slotEditStart = cand.start;
                    this.slotEditEnd = cand.end;
                  }
                });
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center);
          }

          // 开关二 — 非常规时间
          this.SwitchRow({ label: $r('app.string.irregular_time_switch'), sub: $r('app.string.irregular_time_switch_sub'),
            checked: this.blockById($$.blockId).isIrregularTime, onChange: (on: boolean): void => { this.onIrregularTimeToggle(this.blockById($$.blockId), on); } });

          if (this.blockById($$.blockId).isIrregularTime) {
            // §2.4 B 规则: 起止/时长三输入, 最后编辑的输入对为权威
            // Android kt:1918-1940: Row spacedBy12 + TimePickerField(weight1) ×2,
            // 非 compact 禁手输字段, 无「～」分隔符 (Android 无此元素)
            Row({ space: 12 }) {
              Column() {
                TimePickerField({
                  value: this.blockById($$.blockId).startTime,
                  label: getContext(this).resourceManager.getStringSync($r('app.string.start_time')),
                  isDark: this.isDark,
                  onValueChange: (v: string): void => {
                    this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
                      next.startTime = v;
                      next.durationText = minutesBetween(v, next.endTime);
                    });
                  }
                });
              }.layoutWeight(1);
              Column() {
                TimePickerField({
                  value: this.blockById($$.blockId).endTime,
                  label: getContext(this).resourceManager.getStringSync($r('app.string.end_time')),
                  isDark: this.isDark,
                  onValueChange: (v: string): void => {
                    this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
                      next.endTime = v;
                      next.durationText = minutesBetween(next.startTime, v);
                    });
                  }
                });
              }.layoutWeight(1);
            }
            .width('100%')
            .alignItems(VerticalAlign.Center);
            // 时长(分钟) — Android NumberField(fillMaxWidth, label 浮动, Number 键盘,
            // min1 max1440); 改时长反推结束时间, 跨午夜翻日回退清空交由校验报错
            SleepyFilledTextField({
              value: this.blockById($$.blockId).durationText,
              label: $r('app.string.irregular_duration_label'),
              isDark: this.isDark,
              numeric: true,
              onValueChange: (value: string): void => {
                this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
                  const mins: number = parseInt(value, 10);
                  if (isNaN(mins) || mins <= 0 || mins > 24 * 60) {
                    return;
                  }
                  next.durationText = String(mins);
                  const sParsed: [number, number] | null = parseHm(next.startTime);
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
              }
            })
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 12 });
      }
    }
    .width('100%')
    // Android kt:1776: LiquidGlass FlClashGlassShape(12f) / 其余 SleepyTheme.shapes.medium
    .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 12 : SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest);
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
  SwitchRow($$: AddCourseSwitchRowParams) {
    // Android kt:1407-1438: Row SpaceBetween 垂直居中; 文本列 weight1 + end12 + spacedBy2;
    // 行标题 14 / 说明 12; 无外置 margin (间距由父 Column spacedBy12 提供)
    Row() {
      Column({ space: SettingsLayout.descriptionGap }) {
        Text($$.label)
          .fontSize(SettingsLayout.itemStyle.fontSize)
          .lineHeight(SettingsLayout.itemStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurface);
        Text($$.sub)
          .fontSize(SettingsLayout.descriptionStyle.fontSize)
          .lineHeight(SettingsLayout.descriptionStyle.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .layoutWeight(1)
      .padding({ right: 12 })
      .alignItems(HorizontalAlign.Start);

      Toggle({ type: ToggleType.Switch, isOn: $$.checked })
        .selectedColor(colors(this.isDark).primary)
        .onChange((on: boolean): void => { $$.onChange(on); });
    }
    .width('100%')
    .alignItems(VerticalAlign.Center);
  }

  /** 非常规节次开关 — 开: 弹候选; 关: 回收本卡无他卡引用的 owned 暂存槽位 (§2.3) */
  private onIrregularNodeToggle(block: MeetingBlockDraft, on: boolean): void {
    if (block.isIrregularNode === on) {
      return;
    }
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
    if (block.isIrregularTime === on) {
      return;
    }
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
    this.meetingBlocks = this.meetingBlocks.map((item: MeetingBlockDraft): MeetingBlockDraft => {
      if (item.id !== block.id) return item;
      const next: MeetingBlockDraft = item.clone();
      next.irregularOptionsExpanded = !next.irregularOptionsExpanded;
      return next;
    });
  }

  // ═══════════════════════════════════════════════════════
  //  issue#23 弹层: 候选 / 新建槽位 / 槽位默认时间编辑
  // ═══════════════════════════════════════════════════════

  /** 候选弹层 — Before 组升序 + After 组升序, 已有槽位带默认时间, 新建候选进新建弹层 */
  @Builder
  EdgeCandidatePickerDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (kt:1981-2032): confirmButton=裸 GlassButton(cancel, colors=null→primary)
        // → NativeGlassAlertActionButton 单键组自持 inset16 (kt:257-262);
        // 行圆角 glass FlClashGlassShape(12) (kt:1994); 行文字保留 caller bodyMedium
        Column() {
          Column() {
            Text($r('app.string.irregular_node_pick'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              Column({ space: 8 }) {
                ForEach(edgeCandidates(this.effectiveTimeJson()), (c: EdgeCandidate): void => {
                  Row() {
                    Text(c.exists
                      ? getContext(this).resourceManager.getStringByNameSync('edge_node_range', c.node, c.start, c.end)
                      : getContext(this).resourceManager.getStringByNameSync('irregular_node_new', c.node))
                      .fontSize(SleepyTypography.bodyMedium.fontSize)
                      .lineHeight(SleepyTypography.bodyMedium.lineHeight)
                      .fontColor(c.exists ? colors(this.isDark).onSecondaryContainer : colors(this.isDark).onSurface);
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 48 })
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  .borderRadius(12)
                  .backgroundColor(c.exists ? colors(this.isDark).secondaryContainer : colors(this.isDark).surfaceContainerHighest)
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
            }
            .constraintSize({ maxHeight: 360 })
            .scrollBar(BarState.Off)
            .align(Alignment.TopStart);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          // 单键原生组: 组补 inset16 (NativeGlassAlertActionGroup kt:264-325)
          Column() {
            EdgeGlassAction({
              label: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              actionColor: colors(this.isDark).primary,
              onTap: (): void => { this.edgePickTargetBlockId = -1; }
            })
              .width('100%');
          }
          .width('100%')
          .padding(16);
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          // M3 AlertDialog: 标题 headlineSmall24/32 + TitlePadding 底16;
          // 壳 DialogPadding24 + TextPadding 水平24 (kt:1981-2032)
          Text($r('app.string.irregular_node_pick'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: 16 });
          // Android text = Column heightIn(max360) + verticalScroll + spacedBy8
          Scroll() {
          Column({ space: 8 }) {
            ForEach(edgeCandidates(this.effectiveTimeJson()), (c: EdgeCandidate): void => {
              Row() {
                Text(c.exists
                  ? getContext(this).resourceManager.getStringByNameSync('edge_node_range', c.node, c.start, c.end)
                  : getContext(this).resourceManager.getStringByNameSync('irregular_node_new', c.node))
                  .fontSize(SleepyTypography.bodyMedium.fontSize)
                  .lineHeight(SleepyTypography.bodyMedium.lineHeight)
                  .fontColor(c.exists ? colors(this.isDark).onSecondaryContainer : colors(this.isDark).onSurface);
              }
              .width('100%')
              .constraintSize({ minHeight: 48 })
              .alignItems(VerticalAlign.Center)
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .borderRadius(SleepyShapes.medium)
              .backgroundColor(c.exists ? colors(this.isDark).secondaryContainer : colors(this.isDark).surfaceContainerHighest)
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
          }
          .constraintSize({ maxHeight: 360 })
          .scrollBar(BarState.Off)
          .align(Alignment.TopStart);

          // Android confirmButton = Button(secondaryContainer/onSecondaryContainer,
          // Buttons.shape16, min40, h24v8) — 按钮槽 FlowRow 尾对齐;
          // rc01 字节码: 正文 TextPadding 仅水平24, 标题 TitlePadding 底16,
          // 正文与按钮槽之间无额外 spacer → 取消键紧贴列表
          Button($r('app.string.cancel'))
            .constraintSize({ minHeight: 40 })
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(SleepyShapes.large)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .onClick(() => { this.edgePickTargetBlockId = -1; });
        }
        .padding(24)
        .alignItems(HorizontalAlign.End)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => { this.edgePickTargetBlockId = -1; });
  }

  /** 新建槽位弹层 — 输入起止时间后进 pendingEdgeInserts, 保存时写回课表 */
  @Builder
  NewEdgeSlotDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (kt:2046-2085): dismiss/confirm 双裸 GlassButton 均收敛
        // NativeGlassAlertActionButton (primary@0.12), equalCells inset16 gap8 等宽横排,
        // 槽序 dismiss→confirm (kt:246-254); confirm enabled=parseHm 双非null (kt:2066)
        Column() {
          Column() {
            Text(getContext(this).resourceManager.getStringByNameSync('irregular_node_new_title', this.newSlotNode))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 12 }) {
              TimePickerField({
                value: this.newSlotStart,
                label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_start_label')),
                isDark: this.isDark,
                onValueChange: (v: string): void => { this.newSlotStart = v; }
              });
              TimePickerField({
                value: this.newSlotEnd,
                label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_end_label')),
                isDark: this.isDark,
                onValueChange: (v: string): void => { this.newSlotEnd = v; }
              });
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          Row({ space: 8 }) {
            EdgeGlassAction({
              label: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              actionColor: colors(this.isDark).primary,
              onTap: (): void => { this.newSlotBlockId = -1; }
            })
              .layoutWeight(1)
            EdgeGlassAction({
              label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_ok')),
              actionColor: colors(this.isDark).primary,
              btnEnabled: parseHm(this.newSlotStart) !== null && parseHm(this.newSlotEnd) !== null,
              onTap: (): void => {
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
              }
            })
              .layoutWeight(1)
          }
          .width('100%')
          .padding(16);
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          // M3 AlertDialog: 标题 headlineSmall24/32 底16 + 壳 padding24 (kt:2043-2085)
          Text(getContext(this).resourceManager.getStringByNameSync('irregular_node_new_title', this.newSlotNode))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: 16 });
          // Android text = Column spacedBy12 + TimePickerField(fillMaxWidth) ×2 禁手输
          Column({ space: 12 }) {
            TimePickerField({
              value: this.newSlotStart,
              label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_start_label')),
              isDark: this.isDark,
              onValueChange: (v: string): void => { this.newSlotStart = v; }
            });
            TimePickerField({
              value: this.newSlotEnd,
              label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_end_label')),
              isDark: this.isDark,
              onValueChange: (v: string): void => { this.newSlotEnd = v; }
            });
          }
          .width('100%');

          // Android: 两键都是裸 M3 Button(min40 + Buttons.shape16 + h24v8);
          // cancel secondaryContainer; 按钮槽 FlowRow mainAxisSpacing8 尾对齐
          Row({ space: 8 }) {
            Button($r('app.string.cancel'))
              .constraintSize({ minHeight: 40 })
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSecondaryContainer)
              .backgroundColor(colors(this.isDark).secondaryContainer)
              .borderRadius(SleepyShapes.large)
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .onClick(() => { this.newSlotBlockId = -1; });

            Button($r('app.string.edge_insert_ok'))
              .constraintSize({ minHeight: 40 })
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(SleepyShapes.large)
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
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
          .justifyContent(FlexAlign.End);
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => { this.newSlotBlockId = -1; });
  }

  /** 槽位默认时间编辑弹层 — 保存时 updateEdgeNodeTimes 写回, 全局生效于引用该槽位的课程 */
  @Builder
  SlotEditDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (kt:2097-2133): 同 NewEdgeSlotDialog — 双键 NativeGlassAlertActionButton,
        // equalCells inset16 gap8; confirm enabled=parseHm 双非null (kt:2118)
        Column() {
          Column() {
            Text(getContext(this).resourceManager.getStringByNameSync('irregular_slot_edit_title', this.slotEditNode))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 12 }) {
              TimePickerField({
                value: this.slotEditStart,
                label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_start_label')),
                isDark: this.isDark,
                onValueChange: (v: string): void => { this.slotEditStart = v; }
              });
              TimePickerField({
                value: this.slotEditEnd,
                label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_end_label')),
                isDark: this.isDark,
                onValueChange: (v: string): void => { this.slotEditEnd = v; }
              });
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          Row({ space: 8 }) {
            EdgeGlassAction({
              label: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              actionColor: colors(this.isDark).primary,
              onTap: (): void => { this.slotEditNode = -1; }
            })
              .layoutWeight(1)
            EdgeGlassAction({
              label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_ok')),
              actionColor: colors(this.isDark).primary,
              btnEnabled: parseHm(this.slotEditStart) !== null && parseHm(this.slotEditEnd) !== null,
              onTap: (): void => {
                // 同节点旧编辑项覆盖 (最新一次编辑为准)
                this.hasChanges = true;
                this.pendingEdgeEdits = this.pendingEdgeEdits.filter(
                  (e: EdgeSlotEdit): boolean => e.node !== this.slotEditNode);
                this.pendingEdgeEdits = [...this.pendingEdgeEdits,
                  new EdgeSlotEdit(this.slotEditNode, this.slotEditStart, this.slotEditEnd)];
                this.slotEditNode = -1;
              }
            })
              .layoutWeight(1)
          }
          .width('100%')
          .padding(16);
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          // M3 AlertDialog: 标题 headlineSmall24/32 底16 + 壳 padding24 (kt:2087-2133)
          Text(getContext(this).resourceManager.getStringByNameSync('irregular_slot_edit_title', this.slotEditNode))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: 16 });
          // Android text = Column spacedBy12 + TimePickerField(fillMaxWidth) ×2 禁手输
          Column({ space: 12 }) {
            TimePickerField({
              value: this.slotEditStart,
              label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_start_label')),
              isDark: this.isDark,
              onValueChange: (v: string): void => { this.slotEditStart = v; }
            });
            TimePickerField({
              value: this.slotEditEnd,
              label: getContext(this).resourceManager.getStringSync($r('app.string.edge_insert_end_label')),
              isDark: this.isDark,
              onValueChange: (v: string): void => { this.slotEditEnd = v; }
            });
          }
          .width('100%');

          // Android: 两键都是裸 M3 Button(min40 + Buttons.shape16 + h24v8);
          // cancel secondaryContainer; 按钮槽 FlowRow mainAxisSpacing8 尾对齐
          Row({ space: 8 }) {
            Button($r('app.string.cancel'))
              .constraintSize({ minHeight: 40 })
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSecondaryContainer)
              .backgroundColor(colors(this.isDark).secondaryContainer)
              .borderRadius(SleepyShapes.large)
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .onClick(() => { this.slotEditNode = -1; });

            Button($r('app.string.edge_insert_ok'))
              .constraintSize({ minHeight: 40 })
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(SleepyShapes.large)
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .enabled(parseHm(this.slotEditStart) !== null && parseHm(this.slotEditEnd) !== null)
              .onClick(() => {
                // 同节点旧编辑项覆盖 (最新一次编辑为准)
                this.hasChanges = true;
                this.pendingEdgeEdits = this.pendingEdgeEdits.filter(
                  (e: EdgeSlotEdit): boolean => e.node !== this.slotEditNode);
                this.pendingEdgeEdits = [...this.pendingEdgeEdits,
                  new EdgeSlotEdit(this.slotEditNode, this.slotEditStart, this.slotEditEnd)];
                this.slotEditNode = -1;
              });
          }
          .width('100%')
          .justifyContent(FlexAlign.End);
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .onClick(() => { this.slotEditNode = -1; });
  }
  // ── Kotlin MultiDayPicker (line 2404-2442): h40 + medium12 无 border +
  // labelLarge14 Medium, 行/列 spacedBy8, 第二行补 Spacer weight1 ──
  @Builder
  MultiDayPicker($$: MeetingBlockParams) {
    // kt:2404-2442: Column spacedBy8; Box weight1 h40 clip(medium12/LG12) +
    // labelLarge14 Medium 居中; 行 spacedBy8; 第二行补 1 个 Spacer weight1
    Column({ space: 8 }) {
      // row 1: days 1-4
      Row({ space: 8 }) {
        ForEach(this.multiDayLabels().slice(0, 4), (dayLabel: string, di: number) => {
          Text(dayLabel)
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .lineHeight(SleepyTypography.labelLarge.lineHeight)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.blockById($$.blockId).days.includes(di + 1) ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface)
            .height(40)
            .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 12 : SleepyShapes.medium)
            .backgroundColor(this.blockById($$.blockId).days.includes(di + 1) ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHighest)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .onClick(() => { this.toggleMeetingDay(this.blockById($$.blockId), di + 1); });
        }, (dayLabel: string, di: number) => `d1-${di}`);
      }
      .width('100%');

      // row 2: days 5-7 + 4th slot spacer
      Row({ space: 8 }) {
        ForEach(this.multiDayLabels().slice(4, 7), (dayLabel: string, di: number) => {
          Text(dayLabel)
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .lineHeight(SleepyTypography.labelLarge.lineHeight)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.blockById($$.blockId).days.includes(di + 5) ? colors(this.isDark).onPrimary : colors(this.isDark).onSurface)
            .height(40)
            .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 12 : SleepyShapes.medium)
            .backgroundColor(this.blockById($$.blockId).days.includes(di + 5) ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHighest)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .onClick(() => { this.toggleMeetingDay(this.blockById($$.blockId), di + 5); });
        }, (dayLabel: string, di: number) => `d2-${di}`);

        // Kotlin line 2440: repeat(4 - row.size) Spacer weight1
        Row().layoutWeight(1);
      }
      .width('100%');
    }
    .width('100%');
  }

  @Builder
  MultiWeekPicker($$: MeetingBlockParams) {
    // kt:2357-2400: Column spacedBy8; 摘要 labelMedium12; 每行 7 个 spacedBy6;
    // Box weight1 h40 clip(medium12/LG12) + labelLarge14 Medium; 尾行补 Spacer
    Column({ space: 8 }) {
      Text(getContext(this).resourceManager.getStringByNameSync(
        'week_pick_summary', this.selectedWeekCount(this.blockById($$.blockId))))
        .fontSize(SleepyTypography.labelMedium.fontSize)
        .lineHeight(SleepyTypography.labelMedium.lineHeight)
        .fontColor(colors(this.isDark).onSurfaceVariant);
      ForEach(this.weekRows(), (row: number[], rowIndex: number) => {
        Row({ space: 6 }) {
          ForEach(row, (week: number) => {
            Text(week.toString())
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .lineHeight(SleepyTypography.labelLarge.lineHeight)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.blockById($$.blockId).selectedWeeks.has(week)
                ? colors(this.isDark).onPrimary
                : colors(this.isDark).onSurface)
              .height(40)
              .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 12 : SleepyShapes.medium)
              .backgroundColor(this.blockById($$.blockId).selectedWeeks.has(week)
                ? colors(this.isDark).primary
                : colors(this.isDark).surfaceContainerHighest)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .onClick(() => { this.toggleMeetingWeek(this.blockById($$.blockId), week); });
          }, (week: number) => `w-${$$.blockId}-${week}`);
          if (row.length < 7) {
            // kt:2396: repeat(7 - row.size) Spacer(weight 1f) — 6 间距与实格同构
            ForEach(this.spacerSlots(7 - row.length), (_: number, si: number): void => {
              Row().layoutWeight(1);
            }, (_: number, si: number) => `sp-${rowIndex}-${si}`);
          }
        }
        .width('100%');
      }, (row: number[]) => row.join('-'));
    }
    .width('100%');
  }

  private spacerSlots(count: number): number[] {
    const slots: number[] = [];
    for (let i = 0; i < count; i++) {
      slots.push(i);
    }
    return slots;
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

  // 时间字段统一走共享 TimePickerField (DateTimePickers.ets, 禁手输点击弹选择器,
  // 对齐 Android TimePickerField); 旧页内手输 TimeField 已删 (Android 无手输形态)。

  /** 颜色行三态 (Android ColorSection kt:2097-2207):
   *  GROUP(默认): 开关关, 色值留空, 渲染按组色源统一色; 显示组色色样+hex/自动(黄金角)。
   *  AUTO: 开关开, 色相按块序号黄金角发散; AUTO 圆点选中。
   *  CUSTOM: 开关开, 取色器固定 hex; 自定义圆点显示色值。
   *  开关左侧文案固定「自定义颜色」(只描述开=什么, 不随开关态变)。 */
  @Builder
  ColorRow($$: MeetingBlockParams) {
    // Android ColorSection kt:2201-2296: Column spacedBy8 { SpaceBetween 行
    // (labelLarge 标题 weight1 + labelSmall 开关文案 + Switch); OFF 组色行 /
    // ON 圆点行 spacedBy10 }; 标题键 = course_color (与 Android 同键)
    Column({ space: 8 }) {
    Row() {
      Text($r('app.string.course_color'))
        .fontSize(SleepyTypography.labelLarge.fontSize)
        .lineHeight(SleepyTypography.labelLarge.lineHeight)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .layoutWeight(1)
        .padding({ right: 8 });
      Row({ space: 8 }) {
        Text($r('app.string.color_custom_switch'))
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .lineHeight(SleepyTypography.labelSmall.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .maxLines(1);
        Toggle({ type: ToggleType.Switch, isOn: this.blockById($$.blockId).colorMode !== COURSE_COLOR_MODE_GROUP })
          .selectedColor(colors(this.isDark).primary)
          .onChange((on: boolean): void => {
            // 程序改值也会走到这里: 状态没变就不动, 否则自定义色会被改回自动
            if (on === (this.blockById($$.blockId).colorMode !== COURSE_COLOR_MODE_GROUP)) {
              return;
            }
            this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
              next.colorMode = on ? COURSE_COLOR_MODE_AUTO : COURSE_COLOR_MODE_GROUP;
            });
          });
      }
      .alignItems(VerticalAlign.Center);
    }
    .width('100%')
    .alignItems(VerticalAlign.Center);

    if (this.blockById($$.blockId).colorMode === COURSE_COLOR_MODE_GROUP) {
      // OFF = 跟随组色: 仅显示组色 (改组色入口在基础信息卡组色节)
      Row() {
        this.GroupColorSwatch({ hex: this.groupSourceHex() });
        Text(hasCustomColorHex(this.groupSourceHex())
          ? this.groupSourceHex()
          : $r('app.string.color_group_auto'))
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .lineHeight(SleepyTypography.labelSmall.lineHeight)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ left: 8 });
      }
      .width('100%')
      .alignItems(VerticalAlign.Center);
    }
    if (this.blockById($$.blockId).colorMode !== COURSE_COLOR_MODE_GROUP) {
      Row({ space: 10 }) {
        this.AutoColorDot({ selected: this.blockById($$.blockId).colorMode === COURSE_COLOR_MODE_AUTO, onClick: (): void => {
          this.updateMeetingBlock($$.blockId, (next: MeetingBlockDraft): void => {
            next.colorMode = COURSE_COLOR_MODE_AUTO;
            next.color = '';
          });
        } });
        this.CustomColorDot({ hex: this.blockById($$.blockId).color.length > 0 && this.blockById($$.blockId).colorMode === COURSE_COLOR_MODE_COURSE_CUSTOM ? this.blockById($$.blockId).color : null, onClick: (): void => {
            // Android AddCourseScreen.kt:2199 initialHex = this.blockById($$.blockId).colorState.ifBlank { "#FF6750A4" }:
            // 每次打开都从当前卡色值出发, 无自定义色时从哨兵紫出发 (Android 弹层关闭即销毁 HSV 状态, 不遗留)
            const seedHex: string =
              this.blockById($$.blockId).colorMode === COURSE_COLOR_MODE_COURSE_CUSTOM && this.blockById($$.blockId).color.length > 0 ? this.blockById($$.blockId).color : '#FF6750A4';
            const hsv: [number, number, number] = hexToHsv(seedHex);
            this.hue = hsv[0];
            this.saturation = hsv[1];
            this.valueLevel = hsv[2];
            this.hueBaseline = hsv[0];
            this.colorPickerTargetBlockId = $$.blockId;
            this.showColorPicker = true;
          } });
        if (this.blockById($$.blockId).colorMode === COURSE_COLOR_MODE_COURSE_CUSTOM && this.blockById($$.blockId).color.length > 0) {
          Text(this.blockById($$.blockId).color)
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .lineHeight(SleepyTypography.labelSmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center);
    }
    }
    .width('100%');
  }

  /** GROUP 模式组色色样 (Android GroupColorSwatch kt:2212-2226): 20dp 圆,
   *  有自定义组色显示色值, 无则 surfaceVariant 中性色 */
  @Builder
  GroupColorSwatch($$: GroupSwatchParams) {
    Column() {
    }
    .width(20)
    .height(20)
    .borderRadius(10)
    .backgroundColor(hasCustomColorHex($$.hex)
      ? $$.hex
      : colors(this.isDark).surfaceVariant);
  }

  /** Android AddCourseScreen.kt:2049-2094 GroupColorSection: 基础信息卡课程级组色节 —
   *  组色色样 + 当前组色描述 + 「改组色」按钮 (取色器 sentinel -1 = 组色目标)。 */
  @Builder
  GroupColorSection() {
    // Android kt:2141-2191: Column spacedBy8 { labelLarge 标题;
    // FlowRow SpaceBetween { 色样+8+labelSmall hex/自动; 按钮组 spacedBy8 } }
    Column({ space: 8 }) {
      Text($r('app.string.course_group_color'))
        .fontSize(SleepyTypography.labelLarge.fontSize)
        .lineHeight(SleepyTypography.labelLarge.lineHeight)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%');

      Flex({
        wrap: FlexWrap.Wrap,
        justifyContent: FlexAlign.SpaceBetween,
        alignItems: ItemAlign.Center,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
      }) {
        Row() {
          this.GroupColorSwatch({ hex: this.groupSourceHex() });
          Text(hasCustomColorHex(this.groupSourceHex())
            ? this.groupSourceHex()
            : $r('app.string.color_group_auto'))
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .lineHeight(SleepyTypography.labelSmall.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ left: 8 });
        }
        .alignItems(VerticalAlign.Center);

        Row({ space: 8 }) {
        if (hasCustomColorHex(this.groupSourceHex())) {
          // Android OutlinedButton(shape=medium12, M3 默认 min40 h24v8, labelMedium)
          Button($r('app.string.reset_group_color'))
            .constraintSize({ minHeight: 40 })
            .fontSize(SleepyTypography.labelMedium.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).primary)
            .backgroundColor('transparent')
            .borderRadius(SleepyShapes.medium)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .border({ width: 1, color: colors(this.isDark).outline, style: BorderStyle.Solid })
            .onClick((): void => { this.pendingGroupColorHex = ''; });
        }
        // Android Button(secondaryContainer, shape=medium12, min40 h24v8, labelMedium)
        Button($r('app.string.change_group_color'))
          .constraintSize({ minHeight: 40 })
          .fontSize(SleepyTypography.labelMedium.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(SleepyShapes.medium)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .onClick((): void => {
            const cur: string = this.groupSourceHex();
            const seedHex: string = cur.length > 0 ? cur : '#FF6750A4';
            const hsv: [number, number, number] = hexToHsv(seedHex);
            this.hue = hsv[0];
            this.saturation = hsv[1];
            this.valueLevel = hsv[2];
            this.hueBaseline = hsv[0];
            this.colorPickerTargetBlockId = -1;
            this.showColorPicker = true;
          });
        }
        .alignItems(VerticalAlign.Center);
      }
      .width('100%');
    }
    .width('100%');
  }

  // ── Kotlin AutoColorDot (line 1005) ──
  @Builder
  AutoColorDot($$: ColorDotParams) {
    // Android kt:2493-2514: IconButton(48 触达) 包 32dp 圆;
    // $$.selected = primaryContainer 底 + onPrimaryContainer「自」, 无描边
    Stack() {
      Row() {
        Text($r('app.string.pg_auto_short'))
          .fontSize(11)
          .fontColor($$.selected ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant);
      }
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor($$.selected ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceVariant)
      .justifyContent(FlexAlign.Center);
    }
    .width(48)
    .height(48)
    .onClick($$.onClick);
  }

  // ── Kotlin CustomColorDot (line 1027) ──
  @Builder
  CustomColorDot($$: CustomColorDotParams) {
    // Android kt:2516-2543: IconButton(48 触达) 包 32dp 圆; 未选色显示「＋」16sp
    // 文本 (非图标), 无描边; 行间距由 ColorRow space10 提供
    Stack() {
      Row() {
        if ($$.hex === null) {
          Text('＋')
            .fontSize(16)
            .fontColor(colors(this.isDark).onSurfaceVariant);
        }
      }
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor($$.hex || colors(this.isDark).surfaceVariant)
      .justifyContent(FlexAlign.Center);
    }
    .width(48)
    .height(48)
    .onClick($$.onClick);
  }

  // ═══════════════════════════════════════════════════════
  //  COLOR PICKER — Kotlin ColorPickerDialog (line 1054)
  // ═══════════════════════════════════════════════════════

  @Builder
  ColorPickerDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (ColorPickerDialog.kt:80-150): NativeGlassAlertContent 几何,
        // actions 在 confirm 槽 (kt:148), text 尾不再渲染 (kt:145 if(!nativeActions))
        Column() {
          Scroll() {
            Column() {
              Text($r('app.string.course_color'))
                .fontSize(dialogTitleFontSize(true))
                .lineHeight(dialogTitleLineHeight(true))
                .fontWeight(dialogTitleWeight(true))
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .margin({ bottom: dialogTitleGap(true) });
              Column({ space: 12 }) {
                this.SVPanel();
                this.HueSlider();
                Row() {
                  Row()
                    .width(40)
                    .height(40)
                    .borderRadius(20)
                    .backgroundColor(hsvToHex(this.hue, this.saturation, this.valueLevel));
                  Text(hsvToHex(this.hue, this.saturation, this.valueLevel))
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .lineHeight(SleepyTypography.labelLarge.lineHeight)
                    .fontColor(colors(this.isDark).onSurfaceVariant)
                    .margin({ left: 12 });
                }
                .width('100%')
                .alignItems(VerticalAlign.Center);
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start);
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(dialogContentPadding(true));
          }
          .constraintSize({ maxHeight: this.pickerMaxHeight(128) })
          .scrollBar(BarState.Off);
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            onConfirm: (): void => {
              if (this.colorPickerTargetBlockId === -1) {
                this.pendingGroupColorHex = hsvToHex(this.hue, this.saturation, this.valueLevel);
                this.showColorPicker = false;
                return;
              }
              this.updateMeetingBlock(this.colorPickerTargetBlockId,
                (next: MeetingBlockDraft): void => {
                next.color = hsvToHex(this.hue, this.saturation, this.valueLevel);
                next.colorMode = COURSE_COLOR_MODE_COURSE_CUSTOM;
              });
              this.showColorPicker = false;
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showColorPicker = false; },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          Scroll() {
            Column() {
              // Android ColorPickerDialog title = course_color, M3 AlertDialog 标题
              // 统一 titleLarge22/28 + TitlePadding 底16;
              // 壳 DialogPadding 24 四边 + TextPadding 水平24 (非 precision-pointer)
              Text($r('app.string.course_color'))
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .lineHeight(SleepyTypography.titleLarge.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .padding({ bottom: 16 });

              Column({ space: 12 }) {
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
                    .backgroundColor(hsvToHex(this.hue, this.saturation, this.valueLevel));

                  Text(hsvToHex(this.hue, this.saturation, this.valueLevel))
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .lineHeight(SleepyTypography.labelLarge.lineHeight)
                    .fontColor(colors(this.isDark).onSurfaceVariant)
                    .margin({ left: 12 });
                }
                .width('100%')
                .alignItems(VerticalAlign.Center);
              }
            }
            .width('100%');
          }
          .constraintSize({ maxHeight: this.pickerMaxHeight(200) })
          .scrollBar(BarState.Off)
          .margin({ bottom: 12 });

          // Android actions = DialogActionButtons(ok/cancel)
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            onConfirm: (): void => {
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
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showColorPicker = false; },
            isDark: this.isDark
          })
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.showColorPicker = false; });
  }

  /** 取色器内容区高度上限: 屏高扣掉弹窗留白与固定的动作区, 横屏时内容滚动而按钮可见 */
  private pickerMaxHeight(reserved: number): number {
    let limit: number = 568;
    try {
      const d = display.getDefaultDisplaySync();
      limit = d.height / d.densityPixels - reserved;
    } catch (e) {
      limit = 568;
    }
    return Math.max(limit, 160);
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
        .borderRadius(SleepyShapes.large)
        .onReady(() => { this.createSVCanvas(this.svCanvasContext); })
        .gesture(PanGesture({ distance: 1 }))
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
    .borderRadius(SleepyShapes.large)
    .clip(true);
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
        .height(48)
        .onReady(() => { this.createHueCanvas(this.hueCanvasContext); })
        .gesture(PanGesture({ distance: 1 }))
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
    .height(48);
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

    // Android HueSlider ghost: singleSliderGhostVisible(hue, initialHue, 0.5) →
    // 基线刻度双描条: 黑@0.85 宽(2vp+2×1vp) + 白@0.95 宽2vp 满高
    if (Number.isFinite(this.hue) && Number.isFinite(this.hueBaseline) &&
      Math.abs(this.hue - this.hueBaseline) > 0.5) {
      const bx: number = (Math.max(0, Math.min(360, this.hueBaseline)) / 360) * w;
      const coreW: number = 2;
      const strokeW: number = 1;
      context.fillStyle = 'rgba(0, 0, 0, 0.85)';
      context.fillRect(bx - coreW / 2 - strokeW, 0, coreW + 2 * strokeW, h);
      context.fillStyle = 'rgba(255, 255, 255, 0.95)';
      context.fillRect(bx - coreW / 2, 0, coreW, h);
    }
  }

  // ── Kotlin delete confirm AlertDialog (kt:979-993) ──
  @Builder
  DeleteConfirmDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (kt:979-993): actions 在 confirm 槽 (kt:991),
        // text 尾 Spacer12+actions 仅 classic (kt:985 if(!nativeActions))
        Column() {
          Column() {
            Text($r('app.string.confirm_delete'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 8 }) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.delete_course_confirm').id, this.courseName))
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
            onConfirm: (): void => {
              this.showDeleteDialog = false;
              this.deleteCourse();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDeleteDialog = false; },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          // M3 AlertDialog: 标题 headlineSmall24/32 底16 + 壳 padding24
          Text($r('app.string.confirm_delete'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: 16 });

          // Android text = Column spacedBy8 { body; Spacer12; deleteActions }
          Column({ space: 8 }) {
            Text(getContext(this).resourceManager.getStringSync($r('app.string.delete_course_confirm').id, this.courseName))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .lineHeight(SleepyTypography.bodyMedium.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');

            Row().height(12);
            // Android deleteActions = DialogActionButtons(destructive)
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
              onConfirm: (): void => {
                this.showDeleteDialog = false;
                this.deleteCourse();
              },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.showDeleteDialog = false; },
              destructive: true,
              isDark: this.isDark
            })
          }
          .width('100%');
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.showDeleteDialog = false; });
  }

  /** 放弃更改确认 — 双风格壳与本页删除确认、教务导入页退出确认同款 */
  @Builder
  DiscardChangesDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        Column() {
          Column() {
            Text($r('app.string.pg_discard_changes'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Text($r('app.string.pg_discard_confirm_body'))
              .fontSize(dialogBodyFontSize(true))
              .lineHeight(dialogBodyLineHeight(true))
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.pg_discard')),
            onConfirm: (): void => { this.discardAndLeave(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDiscardDialog = false; },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.pg_discard_changes'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%');
          Text($r('app.string.pg_discard_confirm_body'))
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .lineHeight(SleepyTypography.bodyMedium.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%')
            .margin({ top: 16 });
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.pg_discard')),
            onConfirm: (): void => { this.discardAndLeave(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDiscardDialog = false; },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%')
            .margin({ top: 24 });
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.showDiscardDialog = false; });
  }

  private discardAndLeave(): void {
    this.showDiscardDialog = false;
    this.leavePage();
  }

  /** Android saveError AlertDialog (AddCourseScreen.kt:569-576). */
  @Builder
  SaveErrorDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (kt:570-576): confirm=DialogActionButtons(ok, 无 dismiss) 独占
        // confirm 槽 → NativeGlassAlertActionGroup 单组自持 inset16 (kt:257-262)
        Column() {
          Column() {
            Text($r('app.string.occurrence_save_error_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Text(this.saveErrorMessage)
              .fontSize(dialogBodyFontSize(true))
              .lineHeight(dialogBodyLineHeight(true))
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            onConfirm: (): void => { this.saveErrorMessage = ''; },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          // M3 AlertDialog: 标题 headlineSmall24/32 底16 + 壳 padding24
          Text($r('app.string.occurrence_save_error_title'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: 16 });
          // Android text = Text(message) 默认 bodyMedium/onSurfaceVariant
          Text(this.saveErrorMessage)
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .lineHeight(SleepyTypography.bodyMedium.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');
          // Android confirmButton = DialogActionButtons(ok, 无 dismiss)
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.ok')),
            onConfirm: (): void => { this.saveErrorMessage = ''; },
            isDark: this.isDark
          })
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.saveErrorMessage = ''; });
  }

  /** 改组色确认弹窗 (Android AddCourseScreen.kt:572-605): 色样+hex+影响说明,
   *  确认进草稿 (draftGroupColorHex), 不保存直接退出就丢弃; 取消清 pending。 */
  @Builder
  GroupColorConfirmDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (kt:605-629): actions 在 confirm 槽 (kt:608),
        // text 尾 Spacer12+actions 仅 classic (kt:622); 色样行/msg 保留 caller bodySmall
        Column() {
          Column() {
            Text($r('app.string.group_color_confirm_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: 8 }) {
              Row() {
                this.GroupColorSwatch({ hex: this.pendingGroupColorHex ?? '' });
                Text(hasCustomColorHex(this.pendingGroupColorHex ?? '')
                  ? this.pendingGroupColorHex ?? ''
                  : $r('app.string.color_group_auto'))
                  .fontSize(SleepyTypography.bodySmall.fontSize)
                  .lineHeight(SleepyTypography.bodySmall.lineHeight)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .margin({ left: 8 });
              }
              .width('100%')
              .alignItems(VerticalAlign.Center);

              Text($r('app.string.group_color_confirm_msg'))
                .fontSize(SleepyTypography.bodySmall.fontSize)
                .lineHeight(SleepyTypography.bodySmall.lineHeight)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.action_confirm')),
            onConfirm: (): void => {
              this.draftGroupColorHex = this.pendingGroupColorHex;
              this.hasChanges = true;
              this.pendingGroupColorHex = null;
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.pendingGroupColorHex = null; },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          // M3 AlertDialog: 标题 headlineSmall24/32 底16 + 壳 padding24 (kt:605-629)
          Text($r('app.string.group_color_confirm_title'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: 16 });

          // Android text = Column spacedBy8 { 色样行(bodySmall); msg(bodySmall);
          // Spacer12; DialogActionButtons(action_confirm/cancel) }
          Column({ space: 8 }) {
            Row() {
              this.GroupColorSwatch({ hex: this.pendingGroupColorHex ?? '' });
              Text(hasCustomColorHex(this.pendingGroupColorHex ?? '')
                ? this.pendingGroupColorHex ?? ''
                : $r('app.string.color_group_auto'))
                .fontSize(SleepyTypography.bodySmall.fontSize)
                .lineHeight(SleepyTypography.bodySmall.lineHeight)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .margin({ left: 8 });
            }
            .width('100%')
            .alignItems(VerticalAlign.Center);

            Text($r('app.string.group_color_confirm_msg'))
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .lineHeight(SleepyTypography.bodySmall.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');

            Row().height(12);
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.action_confirm')),
              onConfirm: (): void => {
                this.draftGroupColorHex = this.pendingGroupColorHex;
                this.hasChanges = true;
                this.pendingGroupColorHex = null;
              },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.pendingGroupColorHex = null; },
              isDark: this.isDark
            })
          }
          .width('100%');
        }
        .padding(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(SleepyShapes.extraLarge)
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .onClick((): void => {});
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.pendingGroupColorHex = null; });
  }
}

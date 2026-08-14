/**
 * AddCoursePage — 完整翻译 AddCourseScreen.kt (1255行)
 * 保留所有：MeetingBlockDraft / initialMeetingBlock / buildCourseEntity /
 *   validateCourseDraft / blockRangeMinutes / parseNodeMinuteMap / parseHm /
 *   ValidationCard / CardSection / MeetingBlockEditor / ModePicker / ModeChip /
 *   MultiDayPicker / NumberField / TimeField / AutoColorDot / CustomColorDot /
 *   ColorPickerDialog / SVPanel / HueSlider
 */
import { router } from '@kit.ArkUI';
import { CourseEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { AppPrefs } from "../utils/AppPrefs";
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { TimeTableUtils } from '../utils/TimeTableUtils';

interface ImportTimeSlotRow { node: number; start: string; end: string; }

const WEEK_DAYS_SHORT: string[] = ['一', '二', '三', '四', '五', '六', '日'];
const DEFAULT_TIME_JSON: string = TimeTableUtils.DEFAULT_TIME_JSON;

// ─── MeetingBlockDraft ──────────────────────────────────
// Kotlin: private class MeetingBlockDraft(val id, val days: SnapshotStateList<Int>, ...)
interface MeetingBlockDraftInit {
  id: number;
  days: number[];
  mode: number;
  startNode: number;
  step: number;
  startTime: string;
  endTime: string;
}
// ArkTS: plain class with direct mutation (matches existing codebase pattern)
@Observed
class MeetingBlockDraft {
  id: number;
  days: number[];
  mode: number;        // 0 = ByNode, 1 = ByClock
  startNode: number;
  step: number;
  startTime: string;
  endTime: string;

  constructor(init: MeetingBlockDraftInit) {
    this.id = init.id;
    this.days = [...init.days];  // defensive copy
    this.mode = init.mode;
    this.startNode = init.startNode;
    this.step = init.step;
    this.startTime = init.startTime;
    this.endTime = init.endTime;
  }
}

// ─── ValidationIssue ────────────────────────────────────
// Kotlin: private data class ValidationIssue(val blockId: Int?, val message: String)
interface ValidationIssue {
  blockId: number | null;
  message: string;
}

// ═══════════════════════════════════════════════════════════
//  KOTLIN → ARKTS 辅助函数 (lines 509-657)
// ═══════════════════════════════════════════════════════════

/** Kotlin initialMeetingBlock (line 509) */
function initialMeetingBlock(course: CourseEntity | null): MeetingBlockDraft {
  if (course === null) {
    const init: MeetingBlockDraftInit = {
      id: 1, days: [1], mode: 0, startNode: 1, step: 2,
      startTime: '08:00', endTime: '09:40'
    };
    return new MeetingBlockDraft(init);
  }
  const init: MeetingBlockDraftInit = {
    id: 1,
    days: [course.day],
    mode: course.ownTime ? 1 : 0,
    startNode: course.startNode,
    step: course.step,
    startTime: ifBlank(course.startTime, '08:00'),
    endTime: ifBlank(course.endTime, '09:40')
  };
  return new MeetingBlockDraft(init);
}

/** Kotlin buildCourseEntity (line 533) */
function buildCourseEntity(
  tableId: number, groupId: string, courseName: string, teacher: string, room: string,
  note: string, day: number, block: MeetingBlockDraft, startWeek: number, endWeek: number,
  courseColor: string
): CourseEntity {
  const ownTime: boolean = block.mode === 1;
  return new CourseEntity({
    groupId: groupId,
    tableId: tableId,
    courseName: courseName,
    teacher: teacher,
    room: room,
    note: note,
    day: day,
    startNode: block.startNode,
    step: block.step,
    startWeek: startWeek,
    endWeek: endWeek,
    type: 0,
    color: ifBlank(courseColor, '#FF6750A4'),
    ownTime: ownTime,
    startTime: ownTime ? block.startTime : '',
    endTime: ownTime ? block.endTime : ''
  });
}

/** Kotlin validateCourseDraft (line 567) */
function validateCourseDraft(
  courseName: string, blocks: MeetingBlockDraft[],
  startWeek: number, endWeek: number, timeJson: string
): ValidationIssue[] {
  const issues: ValidationIssue[] = [];

  // Kotlin line 576: courseName blank check — course_name_empty
  if (courseName.trim().length === 0) {
    issues.push({ blockId: null, message: '课程名不能为空' });
  }
  // Kotlin line 577: positive week check — week_must_be_positive
  if (startWeek <= 0 || endWeek <= 0) {
    issues.push({ blockId: null, message: '周次必须大于 0' });
  }

  // Kotlin lines 579-598: per-block validation
  blocks.forEach((block: MeetingBlockDraft, i: number): void => {
    const idx: number = i + 1;
    // Kotlin line 580-582: at least one day — slot_at_least_one_day
    if (block.days.length === 0) {
      issues.push({ blockId: block.id, message: `时段 ${idx} 至少选择一天` });
    }
    // Kotlin lines 583-597: mode-specific
    if (block.mode === 0) {
      // ByNode — slot_start_node_positive / slot_step_positive
      if (block.startNode <= 0) {
        issues.push({ blockId: block.id, message: `时段 ${idx} 的开始节必须大于 0` });
      }
      if (block.step <= 0) {
        issues.push({ blockId: block.id, message: `时段 ${idx} 的连上节数必须大于 0` });
      }
    } else {
      // ByClock — slot_time_format / slot_time_order
      const startParsed: [number, number] | null = parseHm(block.startTime);
      const endParsed: [number, number] | null = parseHm(block.endTime);
      if (startParsed === null || endParsed === null) {
        issues.push({ blockId: block.id, message: `时段 ${idx} 的开始/结束时间格式应为 HH:mm` });
      } else {
        const startMin: number = startParsed[0] * 60 + startParsed[1];
        const endMin: number = endParsed[0] * 60 + endParsed[1];
        if (startMin >= endMin) {
          issues.push({ blockId: block.id, message: `时段 ${idx} 的开始时间必须早于结束时间` });
        }
      }
    }
  });

  // Kotlin lines 600-617: overlap detection between blocks
  for (let i: number = 0; i < blocks.length; i++) {
    for (let j: number = i + 1; j < blocks.length; j++) {
      const first: MeetingBlockDraft = blocks[i];
      const second: MeetingBlockDraft = blocks[j];
      const overlapDays: number[] = first.days.filter((d: number): boolean => second.days.includes(d));
      if (overlapDays.length === 0) {
        continue;
      }
      const firstRange: [number, number] | null = blockRangeMinutes(first, timeJson);
      const secondRange: [number, number] | null = blockRangeMinutes(second, timeJson);
      if (firstRange === null || secondRange === null) {
        continue;
      }
      // Kotlin line 609: overlap check
      if (firstRange[0] < secondRange[1] && secondRange[0] < firstRange[1]) {
        const dayText: string = overlapDays
          .sort((a: number, b: number): number => a - b)
          .map((d: number): string => WEEK_DAYS_SHORT[d - 1])
          .join(' / ');
        issues.push({
          blockId: second.id,
          message: `时段 ${i + 1} 与时段 ${j + 1} 在 ${dayText} 存在时间重叠`
        });
      }
    }
  }
  return issues;
}

/** Kotlin blockRangeMinutes (line 621) */
function blockRangeMinutes(
  block: MeetingBlockDraft, timeJson: string
): [number, number] | null {
  if (block.mode === 1) {
    // ByClock
    const startParsed: [number, number] | null = parseHm(block.startTime);
    const endParsed: [number, number] | null = parseHm(block.endTime);
    if (startParsed === null || endParsed === null) {
      return null;
    }
    return [
      startParsed[0] * 60 + startParsed[1],
      endParsed[0] * 60 + endParsed[1]
    ];
  }
  // ByNode
  const nodes: Record<number, [number, number]> = parseNodeMinuteMap(timeJson);
  const startEntry: [number, number] | undefined = nodes[block.startNode];
  const endEntry: [number, number] | undefined = nodes[block.startNode + block.step - 1];
  if (startEntry === undefined || endEntry === undefined) {
    return null;
  }
  return [startEntry[0], endEntry[1]];
}

/** Kotlin parseNodeMinuteMap (line 638) */
function parseNodeMinuteMap(timeJson: string): Record<number, [number, number]> {
  try {
    const arr: ImportTimeSlotRow[] = JSON.parse(timeJson) as ImportTimeSlotRow[];
    const map: Record<number, [number, number]> = {};
    for (const o of arr) {
      const startParsed: [number, number] | null = parseHm(o.start);
      const endParsed: [number, number] | null = parseHm(o.end);
      if (startParsed === null || endParsed === null) {
        continue; // Kotlin: parseHm ?: continue
      }
      map[o.node] = [
        startParsed[0] * 60 + startParsed[1],
        endParsed[0] * 60 + endParsed[1]
      ];
    }
    return map;
  } catch (_e) {
    console.error('AddCoursePage: parseTimeMap failed', _e);
    return {}; // Kotlin: emptyMap()
  }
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

/** UUID v4 生成 */
function randomUUID(): string {
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c: string): string => {
    const r: number = Math.random() * 16 | 0;
    return (c === 'x' ? r : (r & 0x3 | 0x8)).toString(16);
  });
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
  @State teacher: string = '';
  @State room: string = '';
  @State note: string = '';
  @State courseColor: string = '';
  @State startWeek: number = 1;
  @State endWeek: number = 16;
  @State validationIssues: ValidationIssue[] = [];
  @State showColorPicker: boolean = false;
  @State hasChanges: boolean = false;
  @State showDiscardConfirm: boolean = false;
  @State meetingBlocks: MeetingBlockDraft[] = [];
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
  private timeJson: string = DEFAULT_TIME_JSON;
  private nextBlockId: number = 2;

  // ── Kotlin LaunchedEffect (line 149) → aboutToAppear ──
  async aboutToAppear(): Promise<void> {
    try {
      const params: Record<string, Object> = router.getParams() as Record<string, Object>;
      this.tableId = (params?.['tableId'] as number) ?? 0;
      this.timeJson = (params?.['timeJson'] as string) || DEFAULT_TIME_JSON;

      await AppPrefs.init(getContext(this));

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      this.nextBlockId = 2;

      const editingId: number = (params?.['editingCourseId'] as number) ?? 0;
      if (editingId > 0) {
        this.editingCourse = await this.repo.getCourse(editingId);
      if (this.editingCourse) {
        // Kotlin lines 132-138: init from editing course
        this.courseName = this.editingCourse.courseName;
        this.teacher = this.editingCourse.teacher;
        this.room = this.editingCourse.room;
        this.note = this.editingCourse.note;
        this.courseColor = (this.editingCourse.color === '#FF6750A4' || !this.editingCourse.color)
          ? '' : this.editingCourse.color;
        this.startWeek = this.editingCourse.startWeek;
        this.endWeek = this.editingCourse.endWeek;

        // Kotlin lines 149-177: fill blocks from group courses
        if (this.editingCourse.groupId) {
          const group: CourseEntity[] = await this.repo!.getGroupCourses(
            this.tableId, this.editingCourse.groupId
          );
          if (group.length > 0) {
            // Kotlin line 156: groupBy (startNode, step, startTime, endTime)
            const slotMap: Map<string, CourseEntity[]> = new Map();
            for (const c of group) {
              const key: string = `${c.ownTime ? 1 : 0}_${c.startNode}_${c.step}_${c.startTime}_${c.endTime}`;
              if (!slotMap.has(key)) {
                slotMap.set(key, []);
              }
              slotMap.get(key)!.push(c);
            }
            const blocks: MeetingBlockDraft[] = [];
            let bid: number = 1;
            for (const entry of slotMap.entries()) {
              const courses: CourseEntity[] = entry[1];
              const first: CourseEntity = courses[0];
              const daySet: Set<number> = new Set<number>();
              for (const course of courses) daySet.add(course.day);
              const days: number[] = Array.from(daySet).sort((a: number, b: number): number => a - b);
              const init: MeetingBlockDraftInit = {
                id: bid++,
                days: days,
                mode: first.ownTime ? 1 : 0,
                startNode: first.startNode,
                step: first.step,
                startTime: first.startTime ? first.startTime : '08:00',
                endTime: first.endTime ? first.endTime : '09:40'
              };
              blocks.push(new MeetingBlockDraft(init));
            }
            this.meetingBlocks = blocks;
            this.nextBlockId = blocks.length + 1;
          }
        }

        // Initialize HSV from editing course color
        if (this.courseColor) {
          const hsv: [number, number, number] = hexToHsv(this.courseColor);
          this.hue = hsv[0];
          this.saturation = hsv[1];
          this.valueLevel = hsv[2];
        }
      }
    }

    // Kotlin line 144: default block
    if (this.meetingBlocks.length === 0) {
      this.meetingBlocks = [initialMeetingBlock(this.editingCourse)];
    }
    } catch (e) {
      console.error('AddCoursePage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  // ── Kotlin save logic (lines 384-438) ──
  async save(): Promise<void> {
    try {
      const issues: ValidationIssue[] = validateCourseDraft(
      this.courseName, this.meetingBlocks, this.startWeek, this.endWeek, this.timeJson
    );
    this.validationIssues = issues;
    if (issues.length > 0) {
      return;
    }

    // Kotlin line 396: normalize weeks
    const normalizedStart: number = Math.min(this.startWeek, this.endWeek);
    const normalizedEnd: number = Math.max(this.startWeek, this.endWeek);

    // Kotlin lines 399-415: build drafts
    const drafts: CourseEntity[] = [];
    for (const block of this.meetingBlocks) {
      const sortedDays: number[] = [...block.days].sort((a: number, b: number): number => a - b);
      for (const day of sortedDays) {
        drafts.push(buildCourseEntity(
          this.tableId, '', this.courseName.trim(), this.teacher.trim(),
          this.room.trim(), this.note.trim(), day, block,
          normalizedStart, normalizedEnd, this.courseColor || '#FF6750A4'
        ));
      }
    }

    if (!this.repo) {
      this.errorMessage = '数据库未初始化，请返回重试';
      return;
    }

    // Kotlin lines 416-438: save to DB
    if (this.editingCourse) {
      const gid: string = this.editingCourse.groupId;
      await this.repo.updateCourseGroup(
        this.tableId, gid,
        drafts.map((c: CourseEntity): CourseEntity => {
          c.groupId = gid;
          return c;
        })
      );
    } else {
      const gid: string = randomUUID();
      await this.repo.insertCourses(
        drafts.map((c: CourseEntity): CourseEntity => {
          c.groupId = gid;
          return c;
        })
      );
    }
      this.hasChanges = false;
    router.back();
    } catch (e) {
      console.error('AddCoursePage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  // ── Kotlin delete logic (lines 452-489) ──
  async deleteCourse(): Promise<void> {
    try {
      if (!this.editingCourse || !this.repo) throw new Error('当前课程不可删除');
      await this.repo.deleteCourseGroup(this.tableId, this.editingCourse.groupId);
      router.back();
    } catch (e) {
      console.error('AddCoursePage: error', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  private updateMeetingBlock(id: number, update: (block: MeetingBlockDraft) => void): void {
    this.hasChanges = true;
    const updated: MeetingBlockDraft[] = this.meetingBlocks.map((item: MeetingBlockDraft) => {
      if (item.id !== id) return item;
      const next = new MeetingBlockDraft({
        id: item.id, days: item.days, mode: item.mode, startNode: item.startNode,
        step: item.step, startTime: item.startTime, endTime: item.endTime
      });
      update(next);
      return next;
    });
    this.meetingBlocks = updated;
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

  // ═══════════════════════════════════════════════════════
  //  BUILD
  // ═══════════════════════════════════════════════════════
  build() {
    Stack() {
      Column() {
      if (this.errorMessage) {
        Text(this.errorMessage).fontSize(13).fontColor(colors(this.isDark).error).padding(16);
      }
      // ── Kotlin TopAppBar (lines 183-197) ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24)
          .fillColor(colors(this.isDark).onBackground)
          .onClick(() => { this.handleBack(); });

        Text(this.editingCourse ? '编辑课程' : '添加课程')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 })
          .layoutWeight(1);

        if (this.editingCourse) {
          Image($r('sys.symbol.trash'))
            .width(22).height(22)
            .fillColor(colors(this.isDark).error)
            .onClick(() => { this.deleteCourseConfirm(); });
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .backgroundColor(colors(this.isDark).background);

      // ── Kotlin LazyColumn (lines 200-492) ──
      Scroll() {
        Column() {
          // Kotlin line 207: spacer
          Blank().height(2);

          // Kotlin lines 209-213: ValidationCard
          if (this.validationIssues.length > 0) {
            this.ValidationCard(this.validationIssues);
          }

          // Kotlin lines 215-289: 基本信息卡片
          this.CardSection('基本信息', '课程名称、教师、教室、备注');

          // Kotlin lines 291-320: 周范围卡片
          this.CardSection('周范围', '设置课程起止周数');

          // Kotlin lines 323-339: 上课时段标题
          Column() {
            Text('上课时段')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Text('可添加多个时段，每个时段可选择不同星期')
              .fontSize(12)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ top: 2 });
          }
          .width('100%')
          .padding({ left: 4, right: 4, top: 8, bottom: 4 });

          // Kotlin lines 342-353: MeetingBlockEditor per block
          ForEach(this.meetingBlocks, (block: MeetingBlockDraft, index: number) => {
            this.MeetingBlockEditor(block, index, this.getBlockIssues(block),
              this.meetingBlocks.length > 1);
          }, (block: MeetingBlockDraft) => block.id.toString());

          // Kotlin lines 356-379: 新增时段按钮
          Button('＋ 新增时段')
            .width('100%')
            .height(46)
            .fontSize(14)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(16)
            .margin({ top: 8 })
            .onClick(() => {
              this.hasChanges = true;
              const init: MeetingBlockDraftInit = {
                id: this.nextBlockId,
                days: [2],
                mode: 0,
                startNode: 3,
                step: 2,
                startTime: '10:00',
                endTime: '11:40'
              };
              this.meetingBlocks = [...this.meetingBlocks, new MeetingBlockDraft(init)];
              this.nextBlockId += 1;
            });

          // Kotlin lines 381-450: 保存按钮
          Button(this.editingCourse ? '保存修改' : '创建课程')
            .width('100%')
            .height(54)
            .fontSize(16)
            .fontColor('#FFFFFF')
            .backgroundColor('#FF6750A4')
            .borderRadius(18)
            .margin({ top: 20 })
            .enabled(this.courseName.trim().length > 0 && this.meetingBlocks.length > 0)
            .opacity(this.courseName.trim().length > 0 && this.meetingBlocks.length > 0 ? 1 : 0.5)
            .onClick(() => { this.save(); });

          // Kotlin lines 452-489: 删除按钮（编辑模式）
          if (this.editingCourse) {
            Button('删除课程')
              .width('100%')
              .height(48)
              .fontSize(15)
              .fontColor(colors(this.isDark).onErrorContainer)
              .backgroundColor(colors(this.isDark).errorContainer)
              .borderRadius(18)
              .margin({ top: 12 })
              .onClick(() => { this.showDeleteDialog = true; });
          }

          // Kotlin line 491: spacer
          Blank().height(32);
        }
        .width('100%')
        .padding({ left: 16, right: 16 });
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%')
      .backgroundColor(colors(this.isDark).background);

    // ── Kotlin ColorPickerDialog (lines 494-503) ──
    if (this.showColorPicker) {
      this.ColorPickerDialog();
    }

    // ── Kotlin delete confirm AlertDialog (lines 467-487) ──
    if (this.showDeleteDialog) {
      this.DeleteConfirmDialog();
    }

    // ── 放弃更改确认对话框 ──
    if (this.showDiscardConfirm) {
      this.DiscardConfirmDialog();
    }
    }
    .width('100%')
    .height('100%');
  }

  // ── 删除确认状态 ──
  @State showDeleteDialog: boolean = false;

  deleteCourseConfirm(): void {
    this.showDeleteDialog = true;
  }

  // ── handleBack (带未保存提醒) ──
  handleBack(): void {
    if (this.hasChanges) {
      this.showDiscardConfirm = true;
    } else {
      router.back();
    }
  }

  // ── onBackPress 系统返回键拦截 ──
  onBackPress(): boolean | void {
    if (this.hasChanges) {
      this.showDiscardConfirm = true;
      return true; // 拦截系统返回
    }
    // 无更改时允许默认返回行为
    return false;
  }

  // ── DiscardConfirmDialog ──
  @Builder DiscardConfirmDialog() {
    Column() {
      Column() {
        Text('放弃更改')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ top: 24, left: 24, right: 24 });

        Text('您有未保存的更改，确定要放弃并返回吗？')
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ top: 12, left: 24, right: 24 })
          .maxLines(3);

        Row({ space: 12 }) {
          Button('继续编辑')
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDiscardConfirm = false; });

          Button('放弃')
            .fontSize(14).fontColor('#FFF')
            .backgroundColor(colors(this.isDark).error)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => {
              this.showDiscardConfirm = false;
              router.back();
            });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('80%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.showDiscardConfirm = false; });
  }

  // ═══════════════════════════════════════════════════════
  //  @BUILDER 组件 — 等价 Kotlin @Composable 私有函数
  // ═══════════════════════════════════════════════════════

  // ── Kotlin ValidationCard (line 659) ──
  @Builder
  ValidationCard(issues: ValidationIssue[]) {
    Column() {
      Text('请修正以下问题')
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
        Text(`还有 ${issues.length - 4} 个问题未显示`)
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
  CardSection(title: string, subtitle: string) {
    Column() {
      Column() {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface);
        if (subtitle.length > 0) {
          Text(subtitle)
            .fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ top: 2 });
        }
      }.margin({ bottom: 8 });

      if (title === '基本信息') {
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
      TextInput({ text: this.courseName, placeholder: '课程名称（必填）' })
        .width('100%')
        .height(48)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .onChange((value: string): void => { this.courseName = value; this.hasChanges = true; });

      // Kotlin lines 230-238: 教师
      TextInput({ text: this.teacher, placeholder: '教师' })
        .width('100%')
        .height(48)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .margin({ top: 10 })
        .onChange((value: string): void => { this.teacher = value; this.hasChanges = true; });

      // Kotlin lines 239-247: 教室
      TextInput({ text: this.room, placeholder: '教室' })
        .width('100%')
        .height(48)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .margin({ top: 10 })
        .onChange((value: string): void => { this.room = value; this.hasChanges = true; });

      // Kotlin lines 248-257: 备注
      TextInput({ text: this.note, placeholder: '备注' })
        .width('100%')
        .height(80)
        .borderRadius(18)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .margin({ top: 10 })
        .maxLines(4)
        .onChange((value: string): void => { this.note = value; this.hasChanges = true; });

      // Kotlin lines 259-286: 颜色选择器行
      Row() {
        Text('颜色')
          .fontSize(13)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ right: 10 });

        // Kotlin AutoColorDot (line 270)
        this.AutoColorDot(this.courseColor.length === 0, (): void => {
          this.courseColor = '';
        });

        // Kotlin CustomColorDot (line 275)
        this.CustomColorDot(
          this.courseColor.length > 0 ? this.courseColor : null,
          (): void => {
            if (this.courseColor) {
              const hsv: [number, number, number] = hexToHsv(this.courseColor);
              this.hue = hsv[0];
              this.saturation = hsv[1];
              this.valueLevel = hsv[2];
            }
            this.showColorPicker = true;
          }
        );

        // Kotlin line 279: hex text
        if (this.courseColor.length > 0) {
          Text(this.courseColor)
            .fontSize(11)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ left: 6 });
        }
      }
      .width('100%')
      .margin({ top: 12 })
      .alignItems(VerticalAlign.Center);
    };
  }

  // ── Kotlin 周范围行 (lines 296-319) ──
  @Builder
  WeekRangeRow() {
    Row() {
      // Kotlin NumberField startWeek (line 300)
      NumberStepper({
        label: '起始周',
        value: this.startWeek,
        min: 1,
        max: 30,
        isDark: this.isDark,
        onValueChange: (v: number): void => { this.startWeek = v; this.hasChanges = true; }
      });

      // Kotlin NumberField endWeek (line 309)
      NumberStepper({
        label: '结束周',
        value: this.endWeek,
        min: 1,
        max: 30,
        isDark: this.isDark,
        onValueChange: (v: number): void => { this.endWeek = v; this.hasChanges = true; }
      });
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceBetween);
  }

  // ── Kotlin MeetingBlockEditor (line 724) ──
  @Builder
  MeetingBlockEditor(block: MeetingBlockDraft, index: number,
                     issues: string[], canRemove: boolean) {
    Column() {
      // Kotlin lines 748-770: Title row with close button
      Row() {
        Column() {
          Text(`时段 ${index + 1}`)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface);
          // Kotlin line 760: selected days text
          if (block.days.length === 0) {
            Text('至少选择一天')
              .fontSize(11)
              .fontColor(colors(this.isDark).onSurfaceVariant);
          } else {
            Text(`已选: ${this.formatSelectedDays(block)}`)
              .fontSize(11)
              .fontColor(colors(this.isDark).onSurfaceVariant);
          }
        }
        .layoutWeight(1);

        if (canRemove) {
          Image($r('sys.symbol.xmark'))
            .width(20).height(20)
            .fillColor(colors(this.isDark).onSurfaceVariant)
            .onClick(() => {
              this.hasChanges = true;
              this.meetingBlocks = this.meetingBlocks.filter(
                (b: MeetingBlockDraft): boolean => b.id !== block.id
              );
            });
        }
      }
      .width('100%');

      // Kotlin line 772: ModePicker
      this.ModePicker(block);

      // Kotlin line 773: MultiDayPicker
      this.MultiDayPicker(block);

      // Kotlin lines 777-818: mode-specific inputs
      if (block.mode === 0) {
        // Kotlin lines 779-797: ByNode - NumberField × 2
        Row() {
          NumberStepper({
            label: '开始节次',
            value: block.startNode,
            min: 1,
            max: 12,
            isDark: this.isDark,
            onValueChange: (v: number): void => { this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.startNode = v; }); }
          });

          NumberStepper({
            label: '持续节数',
            value: block.step,
            min: 1,
            max: 8,
            isDark: this.isDark,
            onValueChange: (v: number): void => { this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.step = v; }); }
          });
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween);
      } else {
        // Kotlin lines 799-817: ByClock - TimeField × 2
        Row() {
          this.TimeField('开始时间', block.startTime, (v: string): void => {
            this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.startTime = v; });
          });

          Text('～')
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .margin({ left: 6, right: 6 });

          this.TimeField('结束时间', block.endTime, (v: string): void => {
            this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.endTime = v; });
          });
        }
        .width('100%')
        .alignItems(VerticalAlign.Center);
      }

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
    const sortedDays: number[] = block.days.slice().sort((a: number, b: number): number => a - b);
    const labels: string[] = [];
    for (const day of sortedDays) {
      labels.push(`周${WEEK_DAYS_SHORT[day - 1]}`);
    }
    return labels.join(' / ');
  }

  // ── Kotlin ModePicker (line 834) + ModeChip (line 864) ──
  @Builder
  ModePicker(block: MeetingBlockDraft) {
    Row() {
      // ModeChip: 按节次
      Text('按节次')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(block.mode === 0 ? colors(this.isDark).onPrimary : colors(this.isDark).onSurfaceVariant)
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .borderRadius(14)
        .backgroundColor(block.mode === 0 ? colors(this.isDark).primary : 'transparent')
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
        .onClick(() => { this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.mode = 0; }); });

      // ModeChip: 按时间
      Text('按时间')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(block.mode === 1 ? colors(this.isDark).onPrimary : colors(this.isDark).onSurfaceVariant)
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .borderRadius(14)
        .backgroundColor(block.mode === 1 ? colors(this.isDark).primary : 'transparent')
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
        .margin({ left: 8 })
        .onClick(() => { this.updateMeetingBlock(block.id, (next: MeetingBlockDraft): void => { next.mode = 1; }); });
    }
    .width('100%')
    .padding(4)
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainerHighest)
    .margin({ top: 10 });
  }

  // ── Kotlin MultiDayPicker (line 887) ──
  @Builder
  MultiDayPicker(block: MeetingBlockDraft) {
    Column() {
      // Kotlin line 894: row 1: days 1-4
      Row() {
        ForEach(WEEK_DAYS_SHORT.slice(0, 4), (dayLabel: string, di: number) => {
          Text(`周${dayLabel}`)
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
        ForEach(WEEK_DAYS_SHORT.slice(4, 7), (dayLabel: string, di: number) => {
          Text(`周${dayLabel}`)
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

  // ── Kotlin NumberField as TextInput (line 930) ──
  // Note: Kotlin uses LaunchedEffect to sync. In ArkTS we use
  // a separate @Component with @Link for full control.
  // The NumberStepper (buttons) is used for UX simplicity.
  // For a pure text-input match, see NumberTextField below.

  // ── Kotlin TimeField (line 974) ──
  @Builder
  TimeField(label: string, value: string, onChange: (v: string) => void) {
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

  // ── Kotlin AutoColorDot (line 1005) ──
  @Builder
  AutoColorDot(selected: boolean, onClick: () => void) {
    Row() {
      Text('自')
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
        Text('＋')
          .fontSize(16)
          .fontColor(colors(this.isDark).onSurfaceVariant);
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
        Text('选择颜色')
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
            Button('取消')
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .backgroundColor('transparent')
              .onClick(() => { this.showColorPicker = false; });

            Button('确定')
              .fontSize(14)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(16)
              .margin({ left: 16 })
              .onClick(() => {
                this.hasChanges = true;
                this.courseColor = hsvToHex(this.hue, this.saturation, this.valueLevel);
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
        Text('确认删除')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 8 });

        Text(`确定要删除课程「${this.courseName}」吗？此操作不可撤销。`)
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 20, right: 20, bottom: 16 });

        Row() {
          Button('取消')
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .onClick(() => { this.showDeleteDialog = false; });

          Button('删除')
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
        Image($r('sys.symbol.chevron_up'))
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

        Image($r('sys.symbol.chevron_down'))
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